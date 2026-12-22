# Voicifier brand audit

The public name is Voicifier.

## Rebranded surfaces

- Home-screen display name and camera/microphone permission copy
- Practice-screen wordmark, app alerts, storage errors, and settings/about copy
- README and product-facing documentation headings
- Navy and cobalt controls, neutral system surfaces and high-contrast camera traces
- All iPhone icon sizes generated from the waveform mark in `docs/brand/RenderIcon.swift`. The previous master remains archived.

Camera pitch, target-percentage, waveform, and dBFS overlays retain their high-contrast dark
scrims. Transcript, chart, and control colors remain semantic and readable in light and dark mode.

## Intentionally retained internal names

The following still use `VoiceScope` so existing identity, storage, tests, and build automation
remain compatible:

- `VoiceScope.xcodeproj`, the `VoiceScope` and `VoiceScope-Validation` schemes, target, executable,
  test host, Swift module, and `VoiceScopeCore` package
- Application Support `/VoiceScope`, SwiftData store name, export/temp folders, queue labels,
  test fixture folders, and source directory names
- Existing app bundle identifier `com.joebrashear.voicescope` and test bundle identifiers

Changing the Application Support or model-container names without a migration could make existing
recordings appear missing. Changing the bundle identifier would create a separate installed app and
break signing/OAuth continuity. These names are therefore implementation details, not missed branding.

## Configuration still required

- Confirm the icon at 60×60 and 1024×1024 in Xcode’s asset preview and on a physical Home Screen.
- App Store Connect name, subtitle, screenshots, privacy copy, and store icon must be updated separately;
  those external records are not part of this repository.
- No authentication or onboarding implementation currently exists in the repository. When real
  Apple/Google/Facebook flows are added, their user-facing copy should use Voicifier while
  retaining the registered bundle ID, OAuth client IDs, and redirect URIs.
