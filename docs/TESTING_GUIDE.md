# Voicifier testing guide

Voicifier for iPhone · Manual checklist · All cases start untested

**Start with sections 1–3 for a quick check.** Use sections 4–10 for a full pass. Sections 11–12 cover billing, recovery and release checks. You can test the main experience without paying, reinstalling or clearing your library.

Tester __________  Date __________  Build __________  iPhone / iOS __________

Microphone __________  Language __________  Apple Intelligence available? __________

Check a box only after the expected result occurs. Log failures, blocked cases and skipped cases at the end. Use made-up names and nonsensitive speech. Real recordings, note edits and target changes persist even in Debug. Write down your original settings so you can restore them.

## 1. Install and unlock for free

1. Open `VoiceScope.xcodeproj` on your Mac in Xcode 27. Connect an iPhone running iOS 27 or later. Unlock it and trust the Mac if prompted.
2. Select the **VoiceScope** scheme and your named iPhone in the top toolbar. “Any iOS Device” only builds. If signing fails, select the VoiceScope target → Signing & Capabilities → your development team. Keep the existing bundle ID.
3. Press **⌘R**. Use the normal Debug run. Use a physical phone for the microphone, camera, notification and on-device intelligence checks.
4. On first launch, follow section 4 for real setup or tap **Skip**. At the subscription screen tap **Continue free for testing**. Do not select a purchase or start a trial.
5. On an existing installation, open **Settings**. Enable **Free developer access**. Open **Developer testing** and set **Access → Normal**. Return to Home.

- [ ] **A1** The app displays Voicifier and the blue waveform icon. Home, Review, Progress and Settings are reachable.
- [ ] **A2** Tap Home → drill title → Impromptu practice → Start practice. Setup opens without a purchase prompt. Cancel, quit and relaunch. The free toggle remains enabled and any pre-existing recordings still play.
- [ ] **A3** If testing an upgrade, open a pre-update recording and verify its title, notes, target and playback. Compare with your original values.

If the developer controls are missing, check that you ran Debug or Validation from Xcode. Release and TestFlight omit them. Do not delete the app to restart onboarding.

## 2. Record a one-minute video

1. Open **Home → Start practice**. Choose **Front camera**, set one minute and add the goal “Pause before the recommendation.” Tap **Open camera** and allow microphone and camera access.
2. Speak normally until the mic is ready. Tap **Start recording**. Use this repeatable script, then expand on it until the timer ends.

> I recommend moving the meeting to Thursday. [Pause for two seconds.] Um, the team needs more time. The team, the team has two options. [Pause.] First, we can shorten the agenda. Second, we can move the meeting. My recommendation is Thursday.

3. During the take, expand and collapse the prompt, hide and restore feedback with the eye button, then let the timer finish. Check the full-screen recap, expand the transcript if available and tap Next. Rename the saved session **QA A – Video**.

- [ ] **B1** Home has one Start practice button. Preview fills the screen. No recording starts before you tap Start.
- [ ] **B2** Pitch in Hz, the target band, in-range percentage, waveform, mic level and timer are readable on the camera. The topic and Stop control stay reachable.
- [ ] **B3** At about one minute capture stops once, saves one session and opens review. Check the actual duration. For a reliable streak check, record over 60 seconds using a longer timer if this take ended early.

## 3. Complete guided review and test carryover

- [ ] **C1** Before completing a pass, return to **Review**. QA A is **Unreviewed**. Open it again. In **1 · Silent**, play and scrub. Video is visible with no sound. Enter “Look up” and finish the silent pass.
- [ ] **C2** In **2 · Audio**, confirm sound plays with the picture hidden. Try Pause, seek, 0.5×, 1× and 1.5×. Enter “Slow down.” Leave and reopen the session. The list shows 1/3 and the audio pass resumes with your note.
- [ ] **C3** Finish audio. In **3 · Both**, confirm picture and sound together. Enter “Keep the gesture,” add “Pause before the conclusion” as an observation and select a comfort rating. Tap **Mark reviewed**. Expand Delivery, select a goal, add a custom goal and save. Reopen after relaunch. The status is Reviewed and each pass retains its own text.
- [ ] **C4** Start another impromptu setup. Check Last reflection for all three notes, observations. Check goals separately. Edit a carried goal, record a short take and tap **Stop & review**. Name it **QA B – Early stop**. Verify Session intent contains the selected context and QA A is unchanged.
- [ ] **C5** Leave QA B unfinished. Check the pending count on Home and the review link in the next setup. Open it, advance one pass and return. Verify the count and status. Choose **Continue without carried context** for a short take and confirm it has no inherited notes or goals. Earlier sessions remain intact.

- [ ] **C6** On the post-recording recap, tap Schedule review for later. Try 30 minutes, one hour, tomorrow and a custom date. Check quiet hours prompt for confirmation. Grant permission and verify the recap closes after scheduling. Check Review → Scheduled after relaunch. Reopen, reschedule and remove the reminder. Confirm finishing a review cancels it.
- [ ] **C6a** Open a video from Review and compare the recap and Next button with the post-recording flow. Leave after one pass and tap the circle in Review. Verify Reviewed and no pending reminder. Uncheck and confirm Next resumes the audio pass with existing notes.
- [ ] **C6b** Try each sort. Filter to Unfinished videos, use Select → Select all → Actions and check only visible videos are affected. Archive, relaunch, filter to Archived and restore. Test bulk mark and unmark. Cancel deletion first. Confirm deletion only for disposable test sessions and verify other sessions remain.
- [ ] **C7** Verify the local recap appears without a transcript and remains skippable. With Apple Intelligence and a transcript, check the summary against actual speech and the drill. Confirm each pass keeps a separate observation list. Open an older recording and check Session notes and Earlier to-dos when present.

## 4. Onboarding and calibration

**Safe replay:** Settings → Developer testing → Replay onboarding. This uses temporary choices, skips purchase restoration and shortens each microphone step to three seconds. It cannot verify real first-run persistence or change notification permission. Use a separate fresh test installation for those checks.

- [ ] **D1** Tap Vox to change his response. Repeat with Reduce Motion on. Select Build my plan. Check Professional, Social confidence, Speaking skills and Voice development each show three options. Continue should be disabled with no selections. Pick one from each of three tabs and verify a fourth is disabled. Star a different goal, remove it and check the next goal becomes primary. Add Adjust my pitch and star it. Confirm Voice Lab on the plan summary. In normal setup, save and relaunch to verify the primary on Home.
- [ ] **D2** Pick two speaking situations. Set five minutes, three reviews, weekdays only. Try disabling the last selected weekday. At least one remains. Toggle vacation and missed-day protection. Navigate Back and forward. Choices remain.
- [ ] **D3** Choose Gamified and Unhinged, select reminder time and quiet hours, then continue. Verify the plan summary matches your choices. Change the training track. Finish preview. Reopen it and verify a fresh start. Your real dashboard, targets, saved assessments and schedule are unchanged.
- [ ] **D4** Replay again and choose **Calibrate my voice → Start microphone**. Stay quiet for the room sample, then follow vowel, natural reading, expressive reading and free speech prompts. Stop once and restart. In preview allow about 15 seconds. The assessment stays temporary.
- [ ] **D5** For real calibration, use **Settings → Voice calibration**. Allow about 125 seconds. Keep distance steady and follow the same five prompts. Stop if uncomfortable. Test a quiet attempt first. Insufficient speech should allow retry. A voiced run should show plausible pitch and relative levels. Quiet intervals can be unavailable.
- [ ] **D6** Set comfort and confidence, inspect suggested range, then save an assessment on a test profile. Reopen calibration to verify dated history. Check that no calibration video appeared. Pace and fillers belong to regular recording reviews.
- [ ] **D7** On a fresh test installation, complete real onboarding with **Save my plan**, then use free testing access. Relaunch. Verify setup does not repeat, Home reflects your track and chosen duration, and Settings → Goals, schedule & Vox reopens the saved choices. Normal setup edits can persist as you go.

## 5. Developer testing without waiting

Open **Settings → Developer testing**. The sample plan schedules every day. Its simulated history appears only in this menu.

- [ ] **E1** Set Prior practice days to 7. Select each missed-day value below. Check the percentage and appearance. At 14 days Vox should be tipped over with X eyes.

| Missed days | 0 | 1 | 2 | 3 | 5 | 7 | 10 | 14 |
|---|---|---|---|---|---|---|---|---|
| Battery | 100% | 85% | 70% | 55% | 35% | 15% | 5% | 0% |

- [ ] **E2** At 14 missed days tap **Revive Vox** or **Simulate one minute of practice**. Verify 100% and Resurrection. Undo and confirm power-down returns.
- [ ] **E3** With zero missed days, try 1, 7, 30 and 100 prior practice days. Expand Streaks & achievements. Check Finding My Voice, Showing Up, Consistency Wins and The Century at their thresholds. Try Tie, Headphones and Medal when unlocked. Day 30 is capped. Return to Home and compare real stats.
- [ ] **E4** Under Subscription simulation select Free trial, then Subscribed. Each unlocks setup. Select Expired while free access is on. Preview the expired screen, close it, then try Start practice on Home. New capture should be locked. Verify QA A still plays and exports. No payment is needed.
- [ ] **E5** Relaunch with Expired selected. Verify Normal returns. Repeat Expired and tap **Reset testing overrides**. Check Normal, seven prior days, zero missed days and unchanged free access. This reset leaves real recordings and settings alone.

## 6. Reminders and Vox in daily use

- [ ] **F1** In Developer testing, choose Professional, Supportive, Persistent, Unhinged, Review and Trial ending in turn. Read the preview. For Unhinged compare 0 and 14 missed days. Tap **Send in 5 seconds**, grant notification permission if needed and immediately go to the Home Screen. Look for **Voicifier · Test** with matching text. Repeat one at a time. Reset before five seconds to test cancellation.
- [ ] **F2** Test alerts bypass the app’s quiet hours and vacation mode. To verify actual scheduling, use normal Settings → Goals, schedule & Vox. Before completing a qualifying minute today, include today, enable reminders, choose Supportive and set a time 3–5 minutes ahead outside quiet hours. Save and background the app. Expect one practice reminder without sensitive goal details.
- [ ] **F3** Repeat with a time inside quiet hours, then Silent, then vacation mode. Expect no scheduled alert in each case. Restore normal settings. Schedule another reminder and complete a minute before it fires. Expect the practice nudge to be suppressed.
- [ ] **F4** Check Next practice on Home against your selected days and time. Let it pass and verify Practice overdue. Record one minute and check that Home advances to the next scheduled day. After a missed practice day, verify a makeup bridges one missed session without adding a recording to the missed date. On a disposable test profile, open Streaks & achievements → Reset streak. Cancel first, then confirm and relaunch. Check the streak is zero, overdue status clears and recordings and best streak remain.
- [ ] **F5** For longer testing, leave a video unfinished through the weekly review reminder, then finish it and check future review alerts stop. Persistent and Unhinged can add an evening reminder. Check the daily cap of two scheduled messages. A real trial reminder requires an eligible trial nearing expiration. Developer samples verify wording and delivery only.

If a test alert is missing, check iPhone Settings → Notifications → Voicifier, Focus, notification summaries and whether the app was still open. Real reminders schedule up to 28 days ahead and refresh when the app opens.

## 7. Practice, prompts and microphone

- [ ] **G1** From Home try Start practice and Impromptu practice. From Home’s drill menu select Professional, Core skills, Social and Voice Lab. Verify titles, prompts, cues and durations follow the selection. Try PREP, STAR, BLUF, SCQA and What changed? as guided prompts. Exercise-specific goals should stay with the take.
- [ ] **G2** Choose Impromptu practice on Home. Verify one short topic appears before Start. Tap New topic. Note the exact text. Change the timer during setup and again on camera. Confirm the same text throughout and in Session intent after saving. Repeat with a named drill. Switch to a drill during generation and check a late response cannot replace it.
- [ ] **G2a** On Home, tap Choose topic. Pick a preset and verify the drill stays selected. Reset to the original prompt. Choose **Type my own prompt**, enter “My first team meeting” and tap **Next**. Check the exact wording on Home, in setup, on camera and in the saved session. Changing drills should clear the override.
- [ ] **G2b** Choose **Generate a topic with Apple Intelligence**. Enter “My first team meeting” and tap **Generate topic**. Verify the question mentions the team meeting. Change the idea to “Pottery” and verify the previous suggestion clears and the new question mentions pottery. Tap **Next** to accept it. If generation is unavailable, check that no unrelated question is offered. Going back without accepting should leave the Home topic unchanged.
- [ ] **G3** Check the source label with Apple Intelligence available and unavailable. Expect on-device generation or a labeled built-in topic. With airplane mode on and testing access enabled, verify capture, pitch, saving and playback. Airplane mode alone may leave on-device AI available.
- [ ] **G4** Try 1, 5, 30 and 120 minutes in setup and the preview editor. Confirm the selected limit and cancel behavior without waiting through long takes. Exit preview before recording. Verify no file appears. Start a take and check that duration, prompt changes and accidental exit are blocked while recording.
- [ ] **G5** Edit the target in Settings, Home’s target control, setup and the preview target button. Try lower ≥ upper. Saving should be disabled. Save a comfortable band and 75% goal. Relaunch, confirm persistence and verify QA A still shows its original target.
- [ ] **G6** Speak normally, then pause, resume with short syllables and vary pitch gently. Check Hz readings, silence gaps, rolling eight-second time axis, adaptive vertical scale and fixed overlay location. Move the target around your natural pitch to test below/in/above labels. Silence should not penalize the voiced-time percentage.
- [ ] **G7** Observe waveform, dBFS, rhythm and quiet time. Rhythm estimates bursts per minute after several seconds. Compare a quiet room and normal speech. The mic gate should block a disconnected or out-of-range input and recover with stable usable speech. Avoid shouting. Exact limits and measurement procedures are in [Device validation](DEVICE_VALIDATION.md).
- [ ] **G8** Choose Audio only → Open microphone. Record at least 20 seconds using the script. Save as **QA C – Audio**. Confirm playback, pitch timeline and analysis without a video review requirement. Switch back to Front camera.

## 8. Playback, transcription and coaching

- [ ] **H1** In QA A pass 3, drag the pitch graph near an audible pause. The player, cursor and elapsed time should move together. Check the video is portrait and unmirrored while preview was mirrored. Confirm the overlay is readable.
- [ ] **H2** After processing, tap several transcript segments to seek. Compare the script to recognition. Note missing fillers or inaccurate timestamps. Speech recognition can omit filler sounds. Check pace and possible fillers against the recognized text.
- [ ] **H3** Long-press a QA transcript segment → Edit transcript text. Save a correction. Old feedback should clear. Tap Refresh and check the report updates. Tap Retry and cancel the replacement warning. Verify edits remain. Only confirm replacement on disposable text.
- [ ] **H4** Start a transcription retry and cancel while processing if available. Check media survives. On an unsupported device or missing language assets, look for a useful status and retry option. Verify playback and pitch still work without a transcript.
- [ ] **H5** Check Communication feedback, provider label, suggestions and limitations. Tap any available timestamp for replay. Add a suggested goal with + and confirm it appears during the next setup. Duplicate additions should be prevented.
- [ ] **H6** In pass 3 choose Prepare a focused drill on Home. Verify Home selects a focused take. Tap Start practice and check the one-minute drill opens using the relevant transcript segment or fallback prompt and cue. Cancel and confirm the source session is intact.

## 9. Dashboard, progress and data

- [ ] **J1** Compare Home before and after a minute of real practice. Check today's time, weekly total, pending reviews and recent sessions. Multiple takes on one day should not add extra streak days. Program advancement uses qualifying practice days. The weekly session card counts recordings. Weekly review counts use the recording date.
- [ ] **J2** In real setup switch among Executive, Balanced and Gamified. Verify hidden, compact and prominent Vox layouts. Check achievement state after saving calibration and qualifying practice. Return to your preferred style.
- [ ] **J3** Open Progress. Switch 7 days, 30 days and All time. Filter by exercise, audio/video and microphone. Check no-match state and clear filters. Compare QA A and QA C. Verify duration, median Hz, range, coverage, target percentage, pace and fillers against each session. Missing metrics should remain unavailable.
- [ ] **J4** Open Recordings from both Home and Progress. Verify titles, dates, status and playback after a relaunch. Settings → Refresh storage should report local usage.
- [ ] **J5** On QA A choose Original and save privately to Files. Play the copy. Expect clean media without app overlays. Use Export analysis → Analysis JSON, then Share prepared JSON. Repeat for Pitch CSV. Inspect timestamps, samples and recorded goal where applicable. Copies outside the app remain after in-app deletion.

## 10. Permissions, interruptions and accessibility

- [ ] **K1** On a test phone disable camera access in iPhone Settings. Attempt video, check the error and try audio only. Disable microphone access and verify capture cannot start. Restore permissions and retry.
- [ ] **K2** During separate disposable recordings, lock the phone, switch apps, disconnect an external mic and receive a call. Verify capture stops or recovers appropriately, interrupted media is saved or flagged, and a new take works. A disconnected accessory may switch to the internal mic.
- [ ] **K3** Start and stop immediately. Expect playable media or a clear error. Test a ten-minute take, clap at both ends and compare audio/video sync, graph timing, heat and responsiveness. Use [Device validation](DEVICE_VALIDATION.md) for precise latency and drift checks.
- [ ] **K4** Try light and dark mode, larger text, VoiceOver, Increase Contrast and Reduce Motion. Check the smallest available phone. Verify prompt expansion, record/stop, target sliders, pass controls and subscription close button remain reachable.

## 11. Optional billing checks with no real payment

**Only use Xcode local StoreKit testing for this section.** If the local catalog cannot be confirmed, stop here and mark billing blocked. Do not approve a live purchase. Developer access simulations exercise the gate only.

1. In Xcode choose Product → Scheme → Edit Scheme → Run → Options. Verify StoreKit Configuration points to `Voicifier.storekit`. Run the Debug scheme.
2. In Developer testing reset overrides. Turn off Free developer access in Settings. Use a clean local StoreKit test history.
3. Open Plans & restore purchases or try Practice. Use Xcode's StoreKit transaction manager for the following checks, using simulated transactions only.

- [ ] **L1** Check USD monthly $10.99 and annual $104.99, one-month introductory trial when eligible, renewal details, privacy and restore controls. Close without purchase. Recording stays locked and saved sessions remain readable.
- [ ] **L2** Complete a local simulated trial. Confirm recording unlocks after purchase and relaunch. Restore the simulated entitlement. Use accelerated renewals to confirm paid access continues. Switching plans in the same group should not grant another introductory offer.
- [ ] **L3** Simulate cancellation. Access should last through the paid period. Expire or revoke the transaction, return to the app and check capture locks while existing recordings, notes and exports remain available.
- [ ] **L4** Restore Normal and free developer access for everyday testing. In a separate Release build confirm Developer testing, Free developer access and Continue free for testing are absent. Do not buy anything.

## 12. Optional destructive checks and automated tests

**Never run deletion, corruption or forced-termination tests against your personal library.** Use a separate disposable simulator or test device. App-managed files are excluded from backup. Shared media alone cannot restore the complete library.

- [ ] **M1** Swipe a disposable recording → Delete → Cancel. Verify it remains. Repeat and confirm only that session disappears. Reopen another session.
- [ ] **M2** In the disposable installation only, try Settings → Delete all recordings & analysis. Cancel first. After processing finishes, confirm deletion and relaunch. Verify empty library, cleared practice history and calibration, and no removal of independent Files copies.
- [ ] **M3** Use the [recovery checklist](DEVICE_VALIDATION.md) for interrupted writes, missing or corrupt sidecars and insufficient storage. Prefer isolated automated fixtures to modifying real files.
- [ ] **M4** From the repository root run `swift test -c release --package-path Packages/VoiceScopeCore`. In Xcode select VoiceScope and an iPhone simulator, then press **⌘U**. Record failures and skips. The reference build had 20 core tests and 19 Debug integration tests. These checks do not establish live hardware accuracy.

## Finish and report

Reset testing overrides, restore original goals, duration, notification schedule, dashboard style and permissions. Keep QA recordings unless you intentionally remove them. Do not use Delete all for cleanup.

Passed ____  Failed ____  Blocked ____  Skipped ____  Retest build ____

| Case | Result | Steps and actual behavior | Expected behavior | Evidence / retest |
|---|---|---|---|---|
| | | | | |
| | | | | |
| | | | | |

For each failure include reproducibility, build, phone, audio route and any visible error. Redact personal transcripts, faces and account details. Treat lost media, an unexpected charge, a recording that cannot be stopped, or developer access in Release as release blockers.
