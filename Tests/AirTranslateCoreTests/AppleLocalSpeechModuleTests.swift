import Foundation
import Speech
import Testing
@testable import AirTranslate

struct AppleLocalSpeechModuleTests {
    @Test
    func vietnameseUsesOnDeviceDictationWhenNewSpeechModelIsUnsupported() async throws {
        let locale = LanguageOption.vietnamese.locale
        let speechLocale = await SpeechTranscriber.supportedLocale(equivalentTo: locale)
        let dictationLocale = await DictationTranscriber.supportedLocale(equivalentTo: locale)
        let onDevice = SFSpeechRecognizer(locale: locale)?.supportsOnDeviceRecognition == true
        let resolved = await AppleLocalSpeechModule.resolve(for: locale)

        if SpeechTranscriber.isAvailable, speechLocale != nil {
            guard case .speech = resolved else {
                Issue.record("Supported languages must continue to use SpeechTranscriber")
                return
            }
        } else if onDevice, let dictationLocale {
            guard case .dictation(_, let selectedLocale) = resolved else {
                Issue.record("Vietnamese must use the local dictation backend")
                return
            }
            #expect(selectedLocale == dictationLocale)
        } else {
            #expect(resolved == nil)
        }
    }

    @Test
    func vietnameseTranscriptionAvailabilityDoesNotDependOnTranslationAssets() async {
        let resolved = await AppleLocalSpeechModule.resolve(for: LanguageOption.vietnamese.locale)
        let availability = await ModelAvailabilityChecker.availability(
            source: .vietnamese,
            target: .korean
        )
        let speech = availability[IntelligenceModel.appleSpeechOnly.id]
        if let resolved {
            let status = await AssetInventory.status(forModules: [resolved.module])
            switch status {
            case .installed: #expect(speech?.state == .installed)
            case .supported: #expect(speech?.state == .downloadRequired)
            case .downloading: #expect(speech?.state == .downloading)
            case .unsupported: #expect(speech?.state == .unsupported)
            @unknown default: #expect(speech?.state == .failed)
            }
        } else {
            #expect(speech?.state == .unsupported)
        }
    }
}
