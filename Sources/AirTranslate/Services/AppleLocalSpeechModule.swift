import Foundation
import CoreMedia
import Speech

/// Both backends run on device and share the analyzer's lifecycle and asset management.
enum AppleLocalSpeechModule: Sendable {
    case speech(SpeechTranscriber, Locale)
    case dictation(DictationTranscriber, Locale)

    struct Result: Sendable {
        let text: AttributedString
        let range: CMTimeRange
        let isFinal: Bool
    }

    var locale: Locale {
        switch self {
        case .speech(_, let locale), .dictation(_, let locale): locale
        }
    }

    var module: any SpeechModule {
        switch self {
        case .speech(let module, _): module
        case .dictation(let module, _): module
        }
    }

    static func resolve(for locale: Locale, includesAudioTimeRange: Bool = false) async -> AppleLocalSpeechModule? {
        if SpeechTranscriber.isAvailable,
           let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) {
            return .speech(SpeechTranscriber(
                locale: supported,
                transcriptionOptions: [],
                reportingOptions: [.volatileResults, .fastResults],
                attributeOptions: includesAudioTimeRange ? [.transcriptionConfidence, .audioTimeRange] : [.transcriptionConfidence]
            ), supported)
        }

        // Never select a server-backed recognizer for a local session.
        guard SFSpeechRecognizer(locale: locale)?.supportsOnDeviceRecognition == true,
              let supported = await DictationTranscriber.supportedLocale(equivalentTo: locale) else {
            return nil
        }
        return .dictation(DictationTranscriber(
            locale: supported,
            contentHints: [],
            transcriptionOptions: [.punctuation],
            reportingOptions: [.volatileResults, .frequentFinalization],
            attributeOptions: includesAudioTimeRange ? [.transcriptionConfidence, .audioTimeRange] : [.transcriptionConfidence]
        ), supported)
    }

    func consumeResults(_ receive: @Sendable (Result, inout AppleSpeechRecognitionMetadataBuilder) async -> Void) async throws {
        var metadataBuilder = AppleSpeechRecognitionMetadataBuilder()
        switch self {
        case .speech(let transcriber, _):
            for try await result in transcriber.results {
                try Task.checkCancellation()
                await receive(Result(text: result.text, range: result.range, isFinal: result.isFinal), &metadataBuilder)
            }
        case .dictation(let transcriber, _):
            for try await result in transcriber.results {
                try Task.checkCancellation()
                await receive(Result(text: result.text, range: result.range, isFinal: result.isFinal), &metadataBuilder)
            }
        }
    }
}
