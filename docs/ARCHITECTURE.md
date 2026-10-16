# Femme Voicifier architecture

## Threads and ownership

- `AppModel`, view state, playback UI, and SwiftData context are MainActor-bound.
- `CaptureCoordinator` alone owns microphone/camera capture. Its serial queue configures
  the session and receives audio/video buffers.
- `MediaWriter` receives those buffers without waiting for DSP. It checks input readiness
  and counts dropped samples. Audio and video share the first audio presentation timestamp.
- One conversion worker retains at most one audio capture buffer. Busy-worker samples are
  dropped and counted; no unbounded conversion queue is created.
- `PitchAnalysisService` has one worker and one replaceable pending chunk. Gaps and format
  changes reset the analysis window. The archive stores raw accepted estimates, not smoothed Hz.
- The UI receives an AsyncStream with `bufferingNewest(1)`; a slow main thread does not
  accumulate live-update tasks.
- `LocalSessionRepository` performs media and sidecar I/O in an actor.
- Transcription and coaching run through actor services after the recording is finalized.

`CaptureCoordinating`, `PitchDetecting`, `SessionRepository`, `Transcribing`, and
`CoachingProvider` define boundaries. DSP has no dependency on Apple capture frameworks.

## Signal processing

Input PCM is converted to noninterleaved Float32 at its actual sample rate, then explicitly
averaged across channels. YIN uses an approximately 80 ms window and 20 ms hop, a configurable
60–600 Hz detector range, -55 dBFS silence gate, and a normalized difference threshold of 0.15.
Box-filter decimation toward 12 kHz bounds CPU cost. The first sufficiently periodic local
minimum and parabolic interpolation reduce harmonic/octave errors. Synthetic tests are not
an accuracy guarantee for speech, breathy signals, vocal fry, or background voices.

Pitch samples describe an explicit hop duration. Missing intervals are never interpolated
into statistics; unvoiced/low-confidence estimates are excluded. Live metrics use a bounded
histogram for quantiles; final metrics use exact weighted quantiles. The live number alone
is smoothed, with immediate clearing on unvoiced frames. Graph and archived data are raw.

Coverage = accepted voiced duration / session timeline duration.
In target = accepted voiced duration inside recorded pitch band / accepted voiced duration.
Statistics need at least one accepted voiced second and 10% coverage. Neither quantity is
total speaking time, a calibrated confidence probability, or a voice-quality/gender score.

## Files and recovery

```
Application Support/VoiceScope/
  library.store (+ SwiftData SQLite sidecars)
  Sessions/<session UUID>/
    capture.partial.m4a | capture.partial.mov
    recording.m4a | recording.mov
    pitch.v1.json
```

The application directory is excluded from backup and uses file protection through first
authentication. SwiftData has CloudKit disabled. File names in metadata are relative.
Each sidecar includes schema version, algorithm version, target/consistency goal snapshot,
actual sample rates, dropped buffer/sample counts, raw frames, and finalized metrics.

A pending metadata row is saved before capture. Finalization writes the sidecar atomically,
then moves completed media into place, then updates metadata. Startup can repair the narrow
crash window between file finalization and the metadata save. Incomplete/orphan files are
retained and flagged instead of being silently discarded. Partial movie repair is not
implemented; share retained media when playable or delete the session deliberately.

Transcripts, original/user-edited segment text, reports, notes, and processing errors are
stored as metadata. JSON/CSV sharing creates explicit protected temporary exports; managed
exports are removed when deleting their session or all session data. Copies already shared
outside Femme Voicifier are outside the app's control.

## Intelligence

Transcription uses `SpeechAnalyzer` / `SpeechTranscriber` after capture and checks locale
and model availability. These APIs were introduced with the iOS 26 SDK, but the installed
old compiler excludes them; its validation build presents an unavailable state instead of a placeholder transcript.

Coaching initially supplies deterministic observations and safe practice suggestions.
On compatible iOS 27 hardware, Foundation Models chooses typed observation/suggestion IDs.
Those IDs resolve to verified metric strings and approved advice, preventing invented
acoustic observations from reaching the UI. Invalid output or model unavailability uses
the deterministic report. Transcript and personal goal content are untrusted data.

## SDK verification references

- https://developer.apple.com/documentation/avfoundation/avcaptureaudiodataoutput
- https://developer.apple.com/documentation/avfoundation/avassetwriter
- https://developer.apple.com/documentation/speech/speechanalyzer
- https://developer.apple.com/documentation/speech/speechanalyzer/start(inputaudiofile:finishafterfile:)
- https://developer.apple.com/documentation/speech/speechtranscriber
- https://developer.apple.com/documentation/speech/assetinventory
- https://developer.apple.com/documentation/foundationmodels/generating-content-and-performing-tasks-with-foundation-models

AVFoundation code was compiler-checked against the installed iOS 18.4 SDK. Speech and
Foundation Models APIs were checked against Apple DocC declarations/examples, but the shipping
branches still require an Xcode 27 compile and an iOS 27 physical-device pass.
