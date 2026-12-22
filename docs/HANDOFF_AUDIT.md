# Voicifier handoff audit

Audit date: October 22, 2026. Sources reviewed: `START-HERE.md`, `PRODUCT-SPEC.md`,
and `wireframes.html` from the supplied handoff archive. Product language in those files
was treated as requirements, not as executable repository instructions.

## Requirement status

| Area | Status | Implementation / remaining work |
| --- | --- | --- |
| Camera-first recording | Implemented | Practice is reduced to one Review & open camera button. Setup leads to a full-screen front-camera experience; one control starts recording and stops/saves directly into reflection/review. |
| Live pitch overlay | Implemented | Current Hz, target band, adaptive Hz axis, rolling time axis/trace, and in-range percentage are translucent edge overlays with the face center kept clear. |
| Live waveform / level | Implemented | A bounded waveform and dBFS level meter share the lower camera edge. Passive readiness messaging distinguishes disconnected, too quiet, ready, and too loud; recording is gated until five stable frames are within -50...-1 dBFS. Overlay visibility does not alter capture. |
| Clean media and reconstructed playback overlays | Implemented | Media contains no burned-in UI. Playback rebuilds pitch and recorded-level overlays from `pitch.v1.json`; full timeline remains seekable. |
| Configurable no-prep practice | Implemented | Five minutes is the default, 1–120 minutes can be selected and persisted from the pre-recording review, stopping early is allowed, and reaching the selected time automatically saves and opens review. The topic remains tappable over the camera. Foundation Models generates a topic on supported devices; a labeled offline fallback keeps practice available elsewhere. |
| Focus and prompt context | Implemented | Focus, prompt, pitch goal, and carried goals are snapshotted with each new session. |
| Review loop and goal continuity | Implemented | Stopping saves and opens reflection/review immediately. Coaching suggestions can be accepted as goals and appear in later practice setup. Historical pitch/focus/prompt/goal snapshots are not rewritten. |
| Transcript evidence consistency | Implemented | Original and edited transcript values remain distinct. Editing transcript text invalidates the prior coaching report and requires an explicit refresh. |
| Playback controls | Implemented | Play, pause, exact seek, transcript seek, and 0.5–1.5× playback speed are available. |
| Persistence/recovery/export | Implemented | SwiftData metadata, protected relative media files, atomic sidecars, reconciliation, deletion, JSON/CSV analysis export, and original-media sharing are present. |
| Theme and appearance | Implemented | Navy and cobalt accents, neutral surfaces, and system light/dark mode; no forced dark appearance. |
| Post-recording transcript | SDK-gated | The Speech framework branch exists. The installed Xcode 16.3/iOS 18.4 SDK can only verify the honest unavailable state; the shipping build now requires Xcode 27/iOS 27 validation. No transcript is fabricated. |
| Live transcript | Not implemented | It is explicitly labeled unavailable. It must use a verified streaming Speech API on the shipping SDK and must not share unsafe mutable audio buffers with recording/DSP. |
| Foundation Models coaching | SDK-gated | Structured, allow-listed selection exists for compatible iOS 27 systems; deterministic evidence-based fallback is used elsewhere. |
| Account authentication/isolation | External blocker | No provider client IDs, redirect schemes, server token verifier, account API, or privacy/retention contract was supplied. A fake sign-in or device-only provider button would violate the requirement for real Apple/Google/Facebook auth and account isolation, so none was added. |
| Dashboard/onboarding parity | Partial | Today, Practice, Progress and Library tabs exist. Settings opens from Today. A distinct authenticated dashboard and full wireframe onboarding sequence depend on the account layer above. |
| Physical-device validation | Pending | Camera orientation/mirroring, A/V sync, visible latency, sustained thermal behavior, permissions, routes, interruptions, VoiceOver, and Dynamic Type require the checklist in `DEVICE_VALIDATION.md`. |

## Highest-risk release gates

1. Configure a backend with Sign in with Apple token verification plus Google/Facebook OAuth,
   publish account deletion/retention behavior, and add `ownerID` filtering to every persisted query
   and filesystem path before exposing authentication UI.
2. Compile and test the Speech and Foundation Models branches with Xcode 27 and the iOS 27 SDK.
3. Run the physical-device matrix, especially clean-video confirmation, front-camera mirroring,
   pitch latency, A/V alignment, route changes, interruption recovery, and ten-minute thermal load.

The app does not claim that pitch determines gender or voice quality. In-range percentages use
accepted voiced time only; silence and rejected estimates are excluded.
