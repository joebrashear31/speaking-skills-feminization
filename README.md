# Femme Voicifier

A native SwiftUI iPhone voice-practice app built around front-camera recording, live pitch,
personal target bands, and duration-weighted in-target percentage. Shipping deployment target: iOS 27+.

## Implemented

- One AVFoundation capture coordinator for microphone and front camera, with AAC audio
  or synchronized audio/video recording through AVAssetWriter.
- Live YIN pitch detector plus waveform/dBFS and pitch overlays inside the camera preview,
  with a clear face area, hideable metrics, target band, personal consistency goal, and
  rolling time/Hz axes. Record/stop is pinned on screen.
- Practice is a minimal entry screen with one **Open mic & camera** button; capture then fills
  the screen. A passive microphone-level gate replaces any separate mic-check step: recording
  stays disabled when the mic is disconnected or its input is outside the supported dBFS range.
- SwiftData library, versioned pitch sidecars, relative paths, recovery states, notes,
  comfort rating, original-media sharing, and JSON/CSV analysis export.
- Clean media with sidecar-reconstructed playback overlays, graph cursor, exact seeking,
  transcript seeking, and 0.5–1.5× playback speed.
- On-device AI practice topics when Apple Intelligence is available, an honestly labeled
  offline fallback otherwise, and a persistent 1–120 minute recording length with a five-minute
  default. The recording stops at the selected time and opens review automatically.
  The tappable topic card remains directly on the full-screen camera preview.
- Progress charts, exercise/mode filters, and two-session comparisons.
- On-device SpeechAnalyzer/SpeechTranscriber and Foundation Models provider source,
  guarded for SDK/runtime availability; deterministic coaching and unavailable states
  work with the installed older SDK. The modern Speech/Foundation Models branches are **not locally compiled yet**.
- Protected local files, CloudKit disabled, backup exclusion, storage usage, and confirmed deletion.

No accounts, analytics, API keys, remote model calls, or placeholder transcripts are included.
Pitch is one part of voice. The app supports user-chosen general and gender-affirming goals
without inferring gender or assigning a gender/quality score.

## Open and run on an iPhone

1. Install/select Xcode 27 with the iOS 27 SDK. Xcode 27 requires Apple silicon and macOS Tahoe 26.6 or later.
2. Open `VoiceScope.xcodeproj` and select the **VoiceScope** scheme. These internal project and
   scheme names are intentionally retained so upgrades do not disturb signing or automation.
3. Under Signing & Capabilities, choose your development team. Keep the existing
   `com.joebrashear.voicescope` bundle identifier unless you deliberately intend to create a different app identity.
4. Connect an iPhone running iOS 27+, trust the Mac, and enable Developer Mode if prompted.
5. Select that iPhone as the destination and press Run (`⌘R`).
6. Open Practice, tap **Open mic & camera**, and grant access when prompted. Capture opens
   full-screen; tap the topic card to read it, generate another, or change the duration.
7. Speak until the microphone indicator says ready, tap Start recording, then Stop & review.
   The saved session opens directly in its reflection/review screen.

Front-camera preference is 720p/30 fps subject to device support. Preview is mirrored;
saved video is intentionally unmirrored and portrait. Video stops when the app leaves
the foreground. Pause/resume recording is not included.

## Installed toolchain / validation build

Development environment inspected October 15, 2026: Xcode 16.3, Swift 6.1, iOS 18.4 SDK,
macOS 15.3 on Apple silicon. This cannot validate the Xcode 27/iOS 27 shipping build.

The separate **VoiceScope-Validation** scheme targets the installed iOS 18.4 SDK for core
app compilation, simulator launch, and native integration tests. Normal Debug/Release
configurations remain iOS 27. Validation is not a substitute for the Xcode 27/iOS 27 device checks.

```sh
# Portable DSP/domain tests
swift test --package-path Packages/VoiceScopeCore
swift test -c release --package-path Packages/VoiceScopeCore

# Installed-SDK validation build
xcodebuild -project VoiceScope.xcodeproj -scheme VoiceScope-Validation \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/VoiceScopeBuild CODE_SIGNING_ALLOWED=NO build

# Native integration tests; substitute a simulator installed on your Mac
xcodebuild -project VoiceScope.xcodeproj -scheme VoiceScope-Validation \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro' \
  -derivedDataPath /tmp/VoiceScopeBuild CODE_SIGNING_ALLOWED=NO test
```

Core tests also run on macOS and require no microphone, model download, or network.
The package's lower platform floor enables portable testing; the shipping app targets iOS 27.

## Verification and limitations

- Core Release tests: **16 passed**, including the requested 80/120/180/220/300/440 Hz
  fixtures at 44.1/48 kHz, harmonic-rich octave cases, sweeps, noise/silence, low-confidence
  rejection, weighted statistics, goal validation, sidecar round trips, adaptive graph axes,
  microphone-level limits, and fallback coaching.
- Native integration tests: **10 passed** on iPhone 16 Pro simulator, iOS 18.4, covering
  storage/export/deletion, orphan/corruption recovery, interrupted/finalized metadata recovery,
  transcription-unavailable behavior, float/integer PCM conversion, streaming pitch-to-silence,
  playable AAC writing, and rejection of empty recordings. See `docs/TEST_RESULTS.md`.
- Native validation app built and launched; Practice layout visually inspected in simulator.
- Synthetic tests meet their asserted error bounds. Real-world speech accuracy, camera
  capture, audiovisual synchronization, graph alignment, sub-150 ms visible feedback,
  thermal behavior, and supported iOS 27 intelligence features need physical-device testing.
- Partial media is retained after interruption; automatic repair of unfinalized containers
  is not implemented. There is no bundled sample media or fabricated session output.

See the [handoff requirement audit](docs/HANDOFF_AUDIT.md), [architecture](docs/ARCHITECTURE.md),
and [physical-device checklist](docs/DEVICE_VALIDATION.md).
