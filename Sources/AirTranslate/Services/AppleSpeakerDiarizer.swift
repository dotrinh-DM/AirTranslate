import AVFoundation
import FluidAudio
import Foundation
import NaturalLanguage
import Speech

struct AppleSpeakerTurn: Sendable, Equatable {
    let text: String
    let speaker: Int?
}

struct AppleSpeakerSpan: Sendable {
    let speaker: Int
    let start: Double
    let end: Double
}

struct AppleTimedSpeechText {
    let text: String
    let range: CMTimeRange?
}

enum AppleSpeakerAttribution {
    static func turns(from text: [AppleTimedSpeechText], in range: CMTimeRange, spans: [AppleSpeakerSpan]) -> [AppleSpeakerTurn] {
        let transcript = text.map(\.text).joined()
        guard !transcript.isEmpty else { return [] }

        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = transcript
        let sentenceEnds = tokenizer.tokens(for: transcript.startIndex..<transcript.endIndex).map(\.upperBound)
        var start = transcript.startIndex
        var groups: [AppleSpeakerTurn] = []
        var runOffset = 0
        let timedRuns = text.map { part in
            let start = runOffset
            runOffset += part.text.utf16.count
            return (offsets: start..<runOffset, timing: part.range)
        }

        for end in sentenceEnds + [transcript.endIndex] where end > start {
            let sentenceRange = start..<end
            start = end
            let sentence = transcript[sentenceRange].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !sentence.isEmpty else { continue }
            let offsets = sentenceRange.lowerBound.utf16Offset(in: transcript)..<end.utf16Offset(in: transcript)
            let timings = timedRuns.compactMap { run -> CMTimeRange? in
                guard let timing = run.timing, timing.isValid, !timing.isEmpty,
                      timing.start.seconds.isFinite, timing.end.seconds.isFinite,
                      run.offsets.overlaps(offsets) else { return nil }
                let start = max(run.offsets.lowerBound, offsets.lowerBound) - run.offsets.lowerBound
                let end = min(run.offsets.upperBound, offsets.upperBound) - run.offsets.lowerBound
                let secondsPerUnit = timing.duration.seconds / Double(run.offsets.count)
                let clippedStart = timing.start.seconds + Double(start) * secondsPerUnit
                return CMTimeRange(
                    start: CMTime(seconds: clippedStart, preferredTimescale: 60_000),
                    duration: CMTime(seconds: Double(end - start) * secondsPerUnit, preferredTimescale: 60_000)
                )
            }
            let speaker = speaker(in: timings.isEmpty ? [range] : timings, spans: spans)
            if let speaker, let last = groups.last, last.speaker == speaker {
                groups[groups.count - 1] = AppleSpeakerTurn(text: last.text + " " + sentence, speaker: speaker)
            } else {
                groups.append(AppleSpeakerTurn(text: sentence, speaker: speaker))
            }
        }
        return groups
    }

    private static func speaker(in ranges: [CMTimeRange], spans: [AppleSpeakerSpan]) -> Int? {
        var scores: [Int: Double] = [:]
        // Apple may give several adjacent text runs the same audio range.
        var scoredThrough = -Double.infinity
        for range in ranges.sorted(by: { $0.start.seconds < $1.start.seconds }) {
            guard range.isValid, range.start.seconds.isFinite, range.end.seconds.isFinite else { continue }
            let start = max(range.start.seconds, scoredThrough)
            let end = range.end.seconds
            guard end > start else { continue }
            scoredThrough = end
            for span in spans {
                let overlap = min(end, span.end) - max(start, span.start)
                if overlap > 0 { scores[span.speaker, default: 0] += overlap }
            }
        }
        let leaders = scores.sorted { $0.value > $1.value }
        guard let first = leaders.first else { return nil }
        if leaders.count > 1, leaders[1].value >= first.value * 0.8 { return nil }
        return first.key + 1
    }
}

/// Processes the same mono 16 kHz stream that is fed to SpeechAnalyzer.
final class AppleSpeakerDiarizer: @unchecked Sendable {
    private let worker = DispatchQueue(label: "AirTranslate.AppleSpeakerDiarizer", qos: .userInitiated)
    private let lock = NSLock()
    private let diarizer: SortformerDiarizer
    private var pendingSamples = 0
    private var failed = false
    private var spans: [AppleSpeakerSpan] = []
    private var processedThrough: Double = 0

    private init(diarizer: SortformerDiarizer) { self.diarizer = diarizer }

    static func load() async throws -> AppleSpeakerDiarizer {
        let config = SortformerConfig.default
        let models = try await SortformerModels.loadFromHuggingFace(config: config)
        let diarizer = SortformerDiarizer(config: config)
        diarizer.initialize(models: models)
        return AppleSpeakerDiarizer(diarizer: diarizer)
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        guard let channel = buffer.int16ChannelData?[0] else { return }
        let count = Int(buffer.frameLength)
        let accepted = lock.withLock {
            guard !failed else { return false }
            guard pendingSamples + count <= 80_000 else {
                failed = true
                return false
            }
            pendingSamples += count
            return true
        }
        guard accepted else { return }
        let samples = UnsafeBufferPointer(start: channel, count: count).map { Float($0) / 32_768 }
        worker.async { [weak self] in self?.process(samples) }
    }

    private func process(_ samples: [Float]) {
        defer { lock.withLock { pendingSamples -= samples.count } }
        guard lock.withLock({ !failed }) else { return }
        do {
            guard let result = try diarizer.process(samples: samples, sourceSampleRate: 16_000) else { return }
            let current = diarizer.timeline.speakers.flatMap { speaker, activity in
                (activity.finalizedSegments + activity.tentativeSegments).map {
                    AppleSpeakerSpan(speaker: speaker, start: Double($0.startTime), end: Double($0.endTime))
                }
            }
            // Sortformer's default streaming window advances by 80 ms per output frame.
            let edge = Double(result.chunkResult.tentativeStartFrame + result.chunkResult.tentativeFrameCount) * 0.08
            lock.withLock {
                processedThrough = edge
                spans = current.filter { $0.end >= edge - 60 }
            }
        } catch {
            lock.withLock { failed = true }
        }
    }

    func turns(text: AttributedString, range: CMTimeRange) async -> [AppleSpeakerTurn] {
        let end = range.end.seconds
        let deadline = ContinuousClock.now + .milliseconds(1500)
        if end.isFinite {
            while ContinuousClock.now < deadline, lock.withLock({ !failed && processedThrough < end }) {
                do { try await Task.sleep(for: .milliseconds(40)) } catch { break }
            }
        }
        let parts = text.runs.map {
            AppleTimedSpeechText(text: String(text[$0.range].characters), range: $0.audioTimeRange)
        }
        return AppleSpeakerAttribution.turns(from: parts, in: range, spans: lock.withLock { spans })
    }
}
