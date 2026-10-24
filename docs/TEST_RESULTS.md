# Verification results

Environment: October 22, 2026; macOS 15.3 (Apple silicon), Xcode 16.3, Swift 6.1,
iPhoneSimulator 18.4 SDK. Native test destination: iPhone 16 Pro simulator (arm64), iOS 18.4.

## Automated

| Suite | Result | Scope |
| --- | --- | --- |
| Core Release | 16 passed, 0 failures | YIN fixtures, silence/noise, sweeps, octave cases, weighted statistics, confidence/goal validation, live/final metric parity, sidecar round trip, adaptive graph axes, microphone limits, deterministic coaching |
| Native integration | 10 passed, 0 failures | Repository finalize/load/export/delete, relative path safety, corrupted sidecar and orphan recovery, metadata recovery, unavailable transcription, stereo Float32/Int16 conversion, streaming pitch/silence, playable AAC writer, empty-writer failure |
| Installed-SDK app build | Passed | VoiceScope-Validation (iOS 18.4) |
| Plists/project syntax | Passed | Info.plist, PrivacyInfo.xcprivacy, project.pbxproj |

The initial stereo conversion test exposed first-channel-only conversion. The implementation
now converts all channels to Float32 and explicitly averages them. Both stereo float and
interleaved integer fixtures pass.

The audio writer test uses a non-zero capture PTS origin, writes generated PCM through a
real AAC AVAssetWriter, and reads the resulting asset duration/tracks back through AVFoundation.
This verifies software file creation and relative timing, not hardware microphone/video alignment.

Storage tests use clearly labeled synthetic file bytes; those fixtures are not presented
as playable recordings or used by the app's library. Only the writer test claims playable media.

## Simulator smoke test

- App installed and launched successfully.
- Practice entry screen is reduced to one Open mic & camera button; the embedded preview was removed.
- Full-screen capture, tappable topic overlay, configurable duration, microphone readiness gating,
  and direct save-to-review navigation compile successfully; physical capture behavior remains pending below.
- No sample sessions, placeholder transcript, or invented coaching is shown as real output.

## Pending

- Shipping iOS 27 build: this machine has no iOS 27 SDK.
- SpeechAnalyzer/SpeechTranscriber and Foundation Models branches under Xcode 27: Apple documentation
  checked; installed-SDK compilation and runtime checks still required.
- Signing/install on a physical iPhone.
- Physical audio/video capture, portrait/mirroring behavior, audio/video synchronization,
  graph alignment, visible pitch latency, sustained recording/thermal behavior, hardware
  permission denial, interruptions, route changes, and actual insufficient-storage failures.
- VoiceOver/Dynamic Type/Reduce Motion review on a physical device.

No real-world speech-accuracy or sub-150 ms latency claim is made. See DEVICE_VALIDATION.md
for reproducible measurement steps and space to record the actual device/results.
