# Physical iPhone validation

These checks are pending. Simulator and synthetic results do not establish real-world
speech accuracy, camera behavior, or end-to-end pitch latency.

## Record the environment

Record iPhone model, iOS version, Xcode build, app configuration, microphone route,
capture resolution/frame rate, and whether Apple Intelligence/speech assets are available.
Use a Release build for performance measurements.

## First run

1. Install with the VoiceScope scheme using Xcode 27 and the iOS 27 SDK.
2. Choose Impromptu practice on Home, shuffle with New topic and note the single question.
3. Tap Start practice, choose Open camera, grant microphone and camera access, and confirm a mirrored full-screen preview.
4. Confirm the collapsed topic card is readable over the preview. Expand it, confirm the same question,
   and set 5, 30, and 120-minute targets. Confirm the chosen target persists after relaunch.
5. Set a comfortable lower/upper target and personal consistency percentage in Settings.
6. Speak, pause, and speak again. Confirm a current pitch only while accepted voiced
   data exists, graph gaps in silence, a rolling time/Hz axis, and a microphone level labeled dBFS.
7. Confirm Start remains disabled for a disconnected mic, fewer than five stable usable frames,
   input below -50 dBFS, or input above -1 dBFS. Confirm the message distinguishes disconnected,
   too quiet, and too loud. These are digital input limits, not calibrated sound-pressure levels.
8. Select a one-minute duration in the pre-recording review, then record. Collapse and reopen the topic while recording; the stop button must remain reachable. Confirm recording stops near one minute and opens review automatically.
9. Tap Stop & review. Confirm the saved session opens directly in reflection/review; replay,
   seek, relaunch, and replay again.
10. Confirm the recorded video is portrait and unmirrored. Preview is intentionally mirrored.
11. Confirm the original shared video has no burned-in graph. The app reconstructs the graph from the pitch sidecar.

On a supported Apple Intelligence device, the topic source should read “Apple Intelligence · on device.”
When the model is unavailable, it must read “Built-in offline topic” and still produce a usable prompt.

## Measurement protocol

| Measurement | Method | Target | Result |
| --- | --- | --- | --- |
| Visible pitch feedback | Film an external tone onset/reference indicator and the iPhone screen with a high-frame-rate external camera; repeat across 10 onsets | Below 150 ms | Pending |
| UI publication cadence | Instruments/signpost or screen-frame inspection during sustained speech | Approximately 20–30 updates/s | Pending |
| Audio/video alignment | Record a visible clap with a sharp acoustic onset and inspect the saved file frame by frame | Measure offset and drift at start/end | Pending |
| Pitch/graph alignment | Record alternating steady external tones with timed transitions; compare saved PCM transitions, sidecar timestamps, and playback cursor | Measure offset and drift | Pending |
| Backpressure | Record while exercising UI, then inspect droppedAnalysisBuffers and droppedWriterSamples in JSON | Bounded queue/memory, no capture deadlock | Pending |
| Sustained recording | 10-minute front-camera recording; inspect thermal behavior, frame drops, playback, and storage | Stable, recoverable behavior | Pending |

Capture PTS defines media time zero; analysis frames use window-center timestamps.
The 80 ms window, 20 ms hop, decimation, and display smoothing must be included when interpreting latency.
Detector confidence is not a calibrated probability.

## Recovery and permissions

- Deny microphone permission: useful message and iPhone Settings action; no recording.
- Deny camera permission: useful message; audio mode remains available.
- Switch audio route/unplug a microphone: current recording finalizes if possible; restart on the new route.
- Receive a call or capture interruption: preserve or flag the session, never silently discard it.
- Background/lock the phone: video recording stops; no background camera capture.
- Stop immediately after starting: no invented valid session if no samples were written.
- Simulate insufficient disk space: reject start or surface writer failure and preserve partial media.
- Force terminate during recording: library marks interrupted session and retains partial media.
- Force terminate after media finalization: finalized media/sidecar can repair stale metadata at next launch.
- Remove/corrupt one media or pitch file in a development container: other sessions remain usable.
- Delete a session: media, analysis, transcript, report, and managed temporary exports disappear.
- Delete all: confirm first; refuse during recording or processing; remove managed session folders.

## Transcription and coaching (requires the Xcode 27 SDK and an iOS 27 device)

- Verify compiler signatures against installed SDK before marking these features verified.
- Supported locale + installed assets: timestamped transcript, tap-to-seek, independent retry.
- Missing assets: Apple download, cancellation, retry after offline failure.
- Unsupported device/language: readable unavailable state; recording/pitch/playback still work.
- Cancel processing: no lost recording; deterministic report remains available.
- Foundation Models unavailable: labeled deterministic report.
- Foundation Models available: structured choices resolve only to validated metric observations
  and approved suggestions. No free-form acoustic claims are displayed.
- Transcript containing prompt-injection text: treated as data; never changes instruction policy.

## Accessibility

Check VoiceOver navigation, large Dynamic Type, high contrast, Reduce Motion, target controls,
record/stop accessibility, and seek slider. Pitch status includes words (below/in/above)
rather than relying only on color.
