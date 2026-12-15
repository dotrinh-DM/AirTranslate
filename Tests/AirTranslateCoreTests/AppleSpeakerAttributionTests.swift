import CoreMedia
import Testing
@testable import AirTranslate

struct AppleSpeakerAttributionTests {
    @Test func splitsThreeSpeakersAndKeepsTheNumberWhenTheFirstReturns() {
        let parts = ["Xin ", "chào.", " Tôi nghe rõ.", " Cho tôi bổ sung.", " Mời bạn."].enumerated().map {
            AppleTimedSpeechText(text: $0.element, range: range(Double($0.offset), Double($0.offset + 1)))
        }
        let turns = AppleSpeakerAttribution.turns(from: parts, in: range(0, 5), spans: [
            .init(speaker: 0, start: 0, end: 2),
            .init(speaker: 1, start: 2, end: 3),
            .init(speaker: 2, start: 3, end: 4),
            .init(speaker: 0, start: 4, end: 5)
        ])
        #expect(turns == [
            .init(text: "Xin chào.", speaker: 1),
            .init(text: "Tôi nghe rõ.", speaker: 2),
            .init(text: "Cho tôi bổ sung.", speaker: 3),
            .init(text: "Mời bạn.", speaker: 1)
        ])
    }

    @Test func keepsAmbiguousTextAndUsesTheUtteranceRangeWhenWordTimingIsMissing() {
        let parts = [AppleTimedSpeechText(text: "Một câu.", range: nil)]
        let voice = AppleSpeakerSpan(speaker: 1, start: 0, end: 2)
        #expect(AppleSpeakerAttribution.turns(from: parts, in: range(0, 2), spans: [voice])
            == [.init(text: "Một câu.", speaker: 2)])
        #expect(AppleSpeakerAttribution.turns(from: parts, in: range(0, 2), spans: [
            voice, .init(speaker: 2, start: 0, end: 2)
        ]) == [.init(text: "Một câu.", speaker: nil)])
    }

    @Test func keepsAShortSpeakerFlipInsideASentenceWithTheMainSpeaker() {
        let text = [
            AppleTimedSpeechText(text: "The garden gate is locked", range: range(0, 3)),
            AppleTimedSpeechText(text: " this evening.", range: range(3, 3.5)),
            AppleTimedSpeechText(text: " I left the spare key.", range: range(3.8, 6)),
            AppleTimedSpeechText(text: " Thanks for letting me know.", range: range(6.2, 9))
        ]
        let turns = AppleSpeakerAttribution.turns(from: text, in: range(0, 9), spans: [
            .init(speaker: 2, start: 0, end: 3),
            .init(speaker: 0, start: 3, end: 3.5),
            .init(speaker: 2, start: 3.8, end: 6),
            .init(speaker: 0, start: 6.2, end: 9)
        ])
        #expect(turns == [
            .init(text: "The garden gate is locked this evening. I left the spare key.", speaker: 3),
            .init(text: "Thanks for letting me know.", speaker: 1)
        ])
    }

    private func range(_ start: Double, _ end: Double) -> CMTimeRange {
        CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 1000),
                    end: CMTime(seconds: end, preferredTimescale: 1000))
    }
}
