# Voicifier

Voicifier is a private iPhone communication coach for presentations, everyday conversations and personal voice practice. The shipping target is iOS 27+.

See the [Voicifier testing guide](docs/TESTING_GUIDE.md) for a step-by-step iPhone checklist, developer simulations, and optional billing and recovery checks.

## Test without payment

Run the VoiceScope scheme in Debug. Finish setup or tap Skip, then choose **Continue free for testing**. This persists locally without creating a transaction. Toggle **Free developer access** in Settings to test the locked state. Validation also defines DEBUG. Release and TestFlight builds ignore this preference.

Open **Settings → Developer testing** in Debug or Validation. Replay onboarding with an unsaved plan and three seconds per calibration step. Preview simulated streaks, missed days and revival without altering the real dashboard. The test alert uses a separate identifier and fires after five seconds, so leave the app immediately. Notification permission and iOS Focus settings still apply.

Subscription simulations affect recording access until reset or relaunch. Expired takes priority over free developer access and uses a simulated lock screen. Trial and Subscribed unlock capture without billing. Real recordings made during testing are still saved. Reset testing overrides cancels the pending test alert and restores normal access, preserving the separate free developer preference.

The Debug launch scheme references Voicifier.storekit for simulated billing. For production, create one subscription group in App Store Connect and add both auto-renewable products at the same service level.

- com.joebrashear.voicescope.monthly — USD 10.99 monthly
- com.joebrashear.voicescope.yearly — USD 104.99 annually
- Configure a one-month free introductory trial for each. Check localized pricing, trial eligibility, privacy policy and terms before submission.

Verify local purchase, restore, renewal, cancellation, refund, expiration and an ineligible second trial in StoreKit testing and sandbox. Existing media and notes stay accessible when entitlement lapses. The paid gate applies to new practice captures. Calibration is free.

## Practice plan

Select up to three goals and choose a schedule. The plan advances on qualifying practice days (one minute total), so the 30th practice day can fall after the trial. Changing weekdays recalculates scheduled streaks against the selected schedule. Personal history starts with this feature. All-data deletion resets practice history and calibration. Optional local reminders schedule up to 28 days ahead and refresh when the app opens. Quiet hours, Silent and vacation mode suppress alerts, including trial reminders.

Calibration estimates pitch, relative levels and quiet intervals in memory. Transcription-based pace and fillers are available separately in regular recording reviews.

## Start here

- **Home** combines drill selection, goals and Start practice. Tap the drill title for impromptu practice or a structured exercise.
  Home shows the next practice or an overdue session based on your schedule. One minute of saved practice can bridge the latest missed session. Daily plans show consecutive days and other schedules show consecutive scheduled sessions. Use Streaks & achievements → Reset streak to start over without deleting recordings or your best daily streak.
- **Review** opens saved videos in the same recap shown after capture. Tap Next for silent, audio and combined review, or Schedule review for later to choose a reminder time. Tap the circle beside a video to mark it reviewed without completing the passes. Tap again to reopen it. Select all applies to the current filter. Archive hides sessions from Home and cancels their reminders. Restore them from Archived.
- **Progress** compares sessions over seven days, thirty days or all time.
- **Settings** manages goals, schedule, calibration and developer testing.

The live rhythm estimate counts voiced energy rises over a rolling eight seconds. Quiet time uses a relative −50 dBFS threshold. Noise, gain and distance affect both. Words per minute and possible fillers depend on a saved transcript.

## Implemented

- One AVFoundation capture coordinator for microphone and front camera, with AAC audio
  or synchronized audio/video recording through AVAssetWriter.
- Live YIN pitch detector plus waveform/dBFS and pitch overlays inside the camera preview,
  with a clear face area, hideable metrics, target band, personal consistency goal, and
  rolling time/Hz axes. Record/stop is pinned on screen.
- Home has a **Start practice** button for setup. Capture then fills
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
  work with the installed older SDK. The iOS 27 simulator build compiles both providers. Hardware availability varies.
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
6. On Home, tap the drill title. Choose a drill or Impromptu practice. The latter shows
   one short question from Apple Intelligence or the offline list. Tap New topic to shuffle.
7. Tap **Start practice**. Check your last reflection, adjust targets and set the duration.
   The same topic appears in setup, on camera and in the saved session.
8. Speak until the microphone is ready, tap Start recording, then Stop & review.
9. Watch silently, listen with the picture hidden, then review both together. Scrub to skip
   ahead and write notes for each pass. Finish each pass to save progress. Recordings shows
   which videos still need review. The reminder appears inside the app before recording.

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
