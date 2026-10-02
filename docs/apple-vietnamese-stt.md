# Vietnamese speech-to-text with Apple on device

Select **Transcribe Only**, choose **Vietnamese** as the source language, and
select the microphone or Mac audio input. Use a fixed source language instead of
automatic detection when transcribing Vietnamese.

AirTranslate prefers Apple's `SpeechTranscriber` for supported locales. For
Vietnamese on systems where that model is unavailable, it uses
`DictationTranscriber` inside the same `SpeechAnalyzer` pipeline. The fallback
is allowed only when Apple reports on-device recognition support. Recognition
does not fall back to a cloud API.

The first use may require downloading Apple's language assets. Availability
and asset downloads use the same backend as the live transcription session.
Speech-to-text does not require Apple Translation assets or an API key.

Vietnamese transcription support does not imply support for a Vietnamese
translation pair. Translation availability is checked separately.

The dictation model has different recognition characteristics from the newer
SpeechTranscriber model; accuracy should be evaluated with real Vietnamese
speech, including the accents and recording conditions used in practice.

Reference: [Apple DictationTranscriber documentation](https://developer.apple.com/documentation/speech/dictationtranscriber).
