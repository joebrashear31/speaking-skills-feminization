import SwiftUI
import AVKit
import VoiceScopeCore

struct SessionDetailView: View {
    let model: AppModel
    @Bindable var session: RecordingSession
    var finishFlow: (() -> Void)? = nil
    @State private var showGoals = false
    @State private var showSummary = false
    @State private var drafts = ["", "", ""]
    @State private var playback = PlaybackCoordinator()
    @State private var archive: PitchArchive?
    @State private var archiveError: String?
    @State private var exportURL: URL?
    @State private var exporting = false
    @State private var mediaURL: URL?
    @State private var editingSegment: TranscriptSegment?
    @State private var confirmTranscriptionRetry = false
    @State private var playbackRate: Float = 1
    @State private var selectedPass: Int?
    private var pass: Int { selectedPass ?? min(2, session.reviewCount) }
    private var guided: Bool { session.kind == .video && session.recordingState == ProcessingState.complete.rawValue }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if guided {
                    if session.reviewCount < 3 { ReviewCheck(model: model, video: session) }
                    Text("GUIDED REVIEW · " + session.reviewLabel).font(.caption.bold())
                    Picker("Review pass", selection: Binding(get: { pass }, set: { if $0 <= session.reviewCount { selectPass($0) } })) {
                        Text("1 · Silent").tag(0)
                        Text("2 · Audio").tag(1).disabled(session.reviewCount < 1)
                        Text("3 · Both").tag(2).disabled(session.reviewCount < 2)
                    }.pickerStyle(.segmented)
                }
                if let error = playback.error {
                    Label(error, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange).scopeCard()
                } else {
                    if guided && pass == 1 {
                        Label("Listening only", systemImage: "headphones").frame(maxWidth: .infinity).scopeCard()
                    } else {
                        ZStack {
                            if guided && pass == 0 {
                                SilentPreview(player: playback.player)
                            } else {
                                VideoPlayer(player: playback.player)
                                if let archive { PlaybackOverlay(archive: archive, time: playback.time) }
                            }
                        }
                        .frame(height: session.kind == .video ? 310 : 150)
                        .clipShape(RoundedRectangle(cornerRadius: 22))
                    }
                    HStack {
                        Button { playback.player.play() } label: { Label("Play", systemImage: "play.fill") }
                        Button { playback.player.pause() } label: { Label("Pause", systemImage: "pause.fill") }
                        Menu {
                            ForEach([Float(0.5), 0.75, 1, 1.25, 1.5], id: \.self) { rate in
                                Button("\(rate.formatted())×") { playbackRate = rate; playback.setRate(rate) }
                            }
                        } label: { Text("\(playbackRate.formatted())×").monospacedDigit() }
                        Spacer()
                        Text("\(timeLabel(playback.time)) / \(timeLabel(playback.duration))").font(.system(.caption, design: .monospaced))
                    }
                    Slider(value: Binding(get: { min(playback.time, max(0.01, playback.duration)) }, set: { playback.seek($0) }), in: 0...max(0.01, playback.duration))
                        .accessibilityLabel("Playback position in seconds")
                    if guided { reviewFields }
                }
                if !guided || pass == 2 {
                    Button("Choose next goals") { playback.player.pause(); showGoals = true }.buttonStyle(.borderedProminent)
                    nextStep
                }
                if let warning = session.recoverableError { Text(warning).font(.caption).foregroundStyle(.orange).scopeCard() }

                VStack(alignment: .leading, spacing: 12) {
                    TextField("Session title", text: $session.title).textFieldStyle(.roundedBorder)
                    if !guided || !session.notes.isEmpty {
                        DisclosureGroup("Session notes") {
                            TextField("Notes", text: $session.notes, axis: .vertical).lineLimit(4...10)
                        }
                    }
                    if let todos = session.reviewTodos, !todos.isEmpty {
                        DisclosureGroup("Earlier to-dos") { Text(todos) }
                    }
                    Picker("Comfort", selection: $session.comfortRating) {
                        Text("Not rated").tag(0)
                        ForEach(1...5, id: \.self) { Text("\($0) / 5").tag($0) }
                    }
                    Text("Stop practice if you feel discomfort. A target percentage is a guide, not a requirement.").font(.caption2).foregroundStyle(Theme.muted)
                }.scopeCard()

                if session.focusName != nil || session.promptText != nil || !session.goalsAtCapture.isEmpty || session.priorReflectionNotes != nil {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("SESSION INTENT").font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(1.5).foregroundStyle(Theme.accent)
                        if let focus = session.focusName { LabeledContent("Focus", value: focus) }
                        if let prompt = session.promptText { Text(prompt).font(.subheadline) }
                        if let notes = session.priorReflectionNotes {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Carried from \(session.priorReflectionTitle ?? "last reflection")").font(.caption.weight(.semibold))
                                Text(notes).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        if !session.goalsAtCapture.isEmpty { Text("Goals at recording: \(session.goalsAtCapture.joined(separator: " · "))").font(.caption).foregroundStyle(.secondary) }
                    }.scopeCard()
                }

                VStack(alignment: .leading, spacing: 15) {
                    Text("YOUR PITCH TIMELINE").font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(2)
                    if let archive {
                        PitchGraph(samples: archive.samples, goal: archive.goal, endTime: max(session.duration, 1), window: max(session.duration, 1), cursor: playback.time, onSeek: { playback.seek($0) })
                    } else if let archiveError { Text(archiveError).font(.caption).foregroundStyle(.orange) }
                    else { ProgressView("Loading pitch data…") }
                    Text("Recorded target: \(Int(session.goal.minimumHz))–\(Int(session.goal.maximumHz)) Hz").font(.caption).foregroundStyle(Theme.muted)
                    Text("Personal consistency goal: \(Int((session.goal.consistencyGoal * 100).rounded()))% of accepted voiced time").font(.caption).foregroundStyle(Theme.muted)
                    if let metrics = session.metrics {
                        HStack {
                            MetricTile(title: "Median", value: metrics.medianHz.map { "\(Int($0.rounded())) Hz" } ?? "—")
                            MetricTile(title: "In target", value: metrics.targetOccupancy.map { "\(Int(($0 * 100).rounded()))%" } ?? "—")
                            MetricTile(title: "Coverage", value: "\(Int((metrics.voicedCoverage * 100).rounded()))%")
                        }
                        Text("Accepted voiced: \(String(format: "%.1f", metrics.acceptedVoicedDuration)) s · 10th–90th percentile: \(metrics.percentile10Hz.map { String(Int($0.rounded())) } ?? "—")–\(metrics.percentile90Hz.map { String(Int($0.rounded())) } ?? "—") Hz")
                            .font(.caption).foregroundStyle(.secondary)
                        if let reason = metrics.insufficientDataReason { Text(reason).font(.caption).foregroundStyle(.orange) }
                    }
                    Text("In-target percentage excludes silence and rejected estimates. Accepted voiced duration is not total speaking time.").font(.caption2).foregroundStyle(Theme.muted)
                }.scopeCard()

                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("Transcript", systemImage: "text.alignleft").font(.headline)
                        Spacer()
                        if session.transcriptionState == ProcessingState.running.rawValue {
                            ProgressView()
                            Button("Cancel") { model.cancelProcessing(session.id) }.font(.caption)
                        }
                        else {
                            Button("Retry") {
                                if session.transcript.contains(where: { $0.editedText != nil }) { confirmTranscriptionRetry = true }
                                else { Task { await model.process(session, retryCoaching: false) } }
                            }.font(.caption)
                        }
                    }
                    if session.transcript.isEmpty {
                        Text(session.transcriptionError ?? "\(session.transcriptionState.capitalized) · No transcript is available yet.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(session.transcript) { segment in
                            Button { playback.seek(segment.start) } label: {
                                HStack(alignment: .top, spacing: 12) {
                                    Text(timeLabel(segment.start)).font(.system(.caption, design: .monospaced)).foregroundStyle(Theme.accent)
                                    Text(segment.text).font(.subheadline).foregroundStyle(.primary).multilineTextAlignment(.leading)
                                }.padding(.vertical, 4)
                            }.buttonStyle(.plain)
                            .contextMenu { Button("Edit transcript text") { editingSegment = segment } }
                        }
                    }
                }.scopeCard()

                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("Communication feedback", systemImage: "list.bullet.clipboard").font(.headline)
                        Spacer()
                        Button("Refresh") { Task { await model.process(session, retryTranscription: false) } }.font(.caption)
                    }
                    if let report = session.report {
                        Text(report.provider).font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.accent)
                        Text(report.summary).font(.subheadline)
                        if let communication = report.communicationMetrics {
                            HStack {
                                MetricTile(title: "Words", value: "\(communication.wordCount)")
                                MetricTile(title: "Pace", value: communication.wordsPerMinute.map { "\(Int($0.rounded())) wpm" } ?? "—")
                                MetricTile(title: "Fillers", value: "\(communication.fillerCount)")
                            }
                        }
                        if let strengths = report.strengths, !strengths.isEmpty {
                            Text("WHAT WORKED").font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(1.2).foregroundStyle(Theme.accent)
                            ForEach(Array(strengths.enumerated()), id: \.offset) { _, item in feedbackRow(item, symbol: "checkmark.circle.fill") }
                        }
                        if let improvements = report.improvements, !improvements.isEmpty {
                            Text("TRY NEXT").font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(1.2).foregroundStyle(Theme.accent)
                            ForEach(Array(improvements.enumerated()), id: \.offset) { _, item in feedbackRow(item, symbol: "arrow.right.circle.fill") }
                        }
                        ForEach(report.observations, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
                        if report.improvements?.isEmpty != false {
                            ForEach(Array(report.suggestions.enumerated()), id: \.offset) { index, text in
                                HStack(alignment: .top) {
                                    Text("\(index + 1).").foregroundStyle(Theme.accent)
                                    Text(text).font(.subheadline)
                                    Spacer()
                                    Button { model.acceptGoal(text) } label: {
                                        Image(systemName: model.actionGoals.contains(text) ? "checkmark.circle.fill" : "plus.circle")
                                    }.disabled(model.actionGoals.contains(text)).accessibilityLabel("Carry this goal into future sessions")
                                }
                            }
                        }
                        ForEach(report.limitations, id: \.self) { Text($0).font(.caption2).foregroundStyle(Theme.muted) }
                    } else {
                        Text(session.coachingError ?? "\(session.coachingState.capitalized) · Reports are based only on validated metrics and available transcript.")
                            .font(.caption).foregroundStyle(session.coachingError == nil ? Color.secondary : Color.orange)
                    }
                }.scopeCard()

                HStack {
                    if let mediaURL { ShareLink(item: mediaURL) { Label("Original", systemImage: "square.and.arrow.up") } }
                    Spacer()
                    Menu {
                        Button("Analysis JSON") { export(csv: false) }
                        Button("Pitch CSV") { export(csv: true) }
                    } label: { Label("Export analysis", systemImage: "arrow.down.doc") }.disabled(archive == nil || exporting)
                }.font(.subheadline)
                if let exportURL { ShareLink(item: exportURL) { Label("Share prepared \(exportURL.pathExtension.uppercased())", systemImage: "square.and.arrow.up") } }
            }.padding(20)
        }
        .background(Theme.background).navigationTitle(session.title).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if finishFlow == nil {
                Button("Recap") { playback.player.pause(); showSummary = true }
            } else {
                Button("Close") { finishFlow?() }
            }
        }
        .fullScreenCover(isPresented: $showSummary) {
            NavigationStack { ConversationSummary(model: model, session: session) { showSummary = false } }
        }
        .sheet(isPresented: $showGoals) {
            ConversationGoals(model: model, session: session) {
                showGoals = false
                finishFlow?()
            }
        }
        .sensoryFeedback(.success, trigger: session.reviewCount)
        .task {
            do {
                let url = try model.repository.url(for: session.mediaPath)
                if try await model.repository.exists(path: session.mediaPath) { mediaURL = url }
                playback.player.isMuted = guided && pass == 0
                await playback.load(url: url)
                archive = try await model.repository.loadArchive(path: session.archivePath)
            } catch { archiveError = "Pitch data is unavailable: \(error.localizedDescription)" }
        }
        .onDisappear { if guided { appendDraft(pass) }; playback.close(); try? model.context.save() }
        .confirmationDialog("Retrying transcription will replace the current transcript, including your edits.", isPresented: $confirmTranscriptionRetry, titleVisibility: .visible) {
            Button("Replace transcript", role: .destructive) { Task { await model.process(session, retryCoaching: false) } }
        }
        .sheet(item: $editingSegment) { segment in
            TranscriptEditor(segment: segment) { text in
                var segments = session.transcript
                if let index = segments.firstIndex(where: { $0.id == segment.id }) {
                    segments[index].editedText = text == segment.originalText ? nil : text
                    do {
                        session.transcriptData = try JSONEncoder().encode(segments)
                        model.invalidateCoaching(for: session, reason: "Transcript changed. Refresh practice notes to rebuild them from the edited evidence.")
                    }
                    catch { model.error = error.localizedDescription }
                }
            }
        }
    }
    private var nextStep: some View {
        let suggestion = session.report?.improvements?.first
        let cue = suggestion?.action ?? session.goalsAtCapture.first ?? session.report?.suggestions.first ?? "Repeat the opening in one clear sentence."
        let moment = suggestion?.start ?? playback.time
        let segment = session.transcript.first { $0.start <= moment && moment <= $0.end }
        return VStack(alignment: .leading, spacing: 10) {
            Text("Next take").font(.headline)
            Text(cue)
            if let time = suggestion?.start {
                Button("Replay \(timeLabel(time))") { playback.seek(time); playback.player.play() }
            }
            if let segment { Text(segment.text).font(.callout).foregroundStyle(.secondary) }
            Button("Prepare a focused drill on Home") {
                playback.player.pause()
                finishFlow?()
                model.retryExercise = Exercise(category: "Core skills", title: "Focused replay", minutes: 1,
                    prompt: segment?.text ?? session.promptText ?? session.exercise, cue: cue)
            }.buttonStyle(.borderedProminent)
        }.scopeCard()
    }

    private func selectPass(_ index: Int) {
        appendDraft(pass)
        playback.player.pause()
        playback.player.isMuted = index == 0
        playback.seek(0)
        selectedPass = index
    }

    private var reviewFields: some View {
        let index = pass
        let key = [\RecordingSession.visualNotes, \.listeningNotes, \.combinedNotes][index]
        let hints = ["Watch your posture, gestures and expression.", "Listen for pace, pauses and emphasis.", "How do your gestures and voice work together?"]
        return VStack(alignment: .leading, spacing: 12) {
            Text(hints[index]).font(.subheadline)
            TextField("Pass \(index + 1) notes", text: Binding(
                get: { session[keyPath: key] ?? "" },
                set: { session[keyPath: key] = $0 }
            ), axis: .vertical).lineLimit(5...12).textFieldStyle(.roundedBorder)
            Text("Observations").font(.headline)
            ForEach(Array(session.observations[index].enumerated()), id: \.offset) { offset, item in
                HStack {
                    Text(item)
                    Spacer()
                    Button { session.observations[index].remove(at: offset) } label: { Image(systemName: "minus.circle") }.accessibilityLabel("Remove observation")
                }
            }
            HStack {
                TextField("Add an observation", text: $drafts[index], axis: .vertical)
                Button("Add") { appendDraft(index) }.disabled(drafts[index].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if session.reviewCount < 3 {
                if index == session.reviewCount {
                    Button(["Finish silent pass → Audio", "Finish audio pass → Both", "Mark reviewed"][index]) {
                        appendDraft(index)
                        let previous = session.completedPasses
                        session.completedPasses = index + 1
                        do {
                            try model.context.save()
                            if index < 2 { selectPass(index + 1) }
                            else { playback.player.pause(); VideoAlert.cancel(session.id); session.reminderDate = nil; showGoals = true }
                        } catch {
                            session.completedPasses = previous
                            model.error = error.localizedDescription
                        }
                    }.buttonStyle(.borderedProminent).disabled(playback.duration <= 0)
                } else {
                    Button("Resume pass \(session.reviewCount + 1)") { selectPass(session.reviewCount) }
                }
            }
        }.scopeCard()
    }

    private func appendDraft(_ index: Int) {
        let item = drafts[index].trimmingCharacters(in: .whitespacesAndNewlines)
        if !item.isEmpty { session.observations[index].append(item) }
        drafts[index] = ""
    }

    private func export(csv: Bool) {
        guard let archive else { return }
        exporting = true
        Task {
            defer { exporting = false }
            do { exportURL = try await model.repository.export(archive: archive, sessionID: session.id, csv: csv) }
            catch { model.error = error.localizedDescription }
        }
    }
    @ViewBuilder private func feedbackRow(_ item: CommunicationFeedbackItem, symbol: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Button {
                if let start = item.start { playback.seek(start) }
            } label: {
                Image(systemName: symbol).foregroundStyle(Theme.accent)
            }
            .buttonStyle(.plain)
            .disabled(item.start == nil)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(item.title).font(.subheadline.weight(.semibold))
                    if let start = item.start {
                        Button(timeLabel(start)) { playback.seek(start) }
                            .font(.caption.monospacedDigit()).foregroundStyle(Theme.accent)
                    }
                }
                Text(item.detail).font(.caption).foregroundStyle(.secondary)
                if let action = item.action { Text(action).font(.caption) }
            }
            Spacer()
            if let action = item.action {
                Button { model.acceptGoal(action) } label: {
                    Image(systemName: model.actionGoals.contains(action) ? "checkmark.circle.fill" : "plus.circle")
                }
                .disabled(model.actionGoals.contains(action))
                .accessibilityLabel("Carry this goal into future sessions")
            }
        }
    }
}

private struct SilentPreview: UIViewRepresentable {
    let player: AVPlayer
    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
    }
    func makeUIView(context: Context) -> Surface { Surface() }
    func updateUIView(_ view: Surface, context: Context) {
        (view.layer as? AVPlayerLayer)?.player = player
    }
}

private struct PlaybackOverlay: View {
    let archive: PitchArchive
    let time: Double
    private var window: [PitchSample] { archive.samples.filter { $0.time >= max(0, time - 6) && $0.time <= time + 0.05 } }
    private var current: PitchSample? { window.last }
    private var occupancy: Double? {
        let accepted = window.filter(\.isAccepted)
        guard !accepted.isEmpty else { return nil }
        return Double(accepted.filter { archive.goal.contains($0.hertz ?? 0) }.count) / Double(accepted.count)
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("PITCH PLAYBACK").font(.system(size: 9, weight: .semibold, design: .monospaced)).tracking(1)
                    Text(current?.hertz.map { "\(Int($0.rounded())) Hz" } ?? "Unvoiced").font(.headline.monospacedDigit())
                }
                Spacer()
                Text(occupancy.map { "\(Int(($0 * 100).rounded()))% in range" } ?? "Gathering data").font(.caption.monospacedDigit())
            }.padding(10).background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 14))
            Spacer()
            VStack(spacing: 7) {
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(Array(window.suffix(32).enumerated()), id: \.offset) { _, sample in
                        Capsule().fill(Theme.trace).frame(maxWidth: .infinity, minHeight: 2, maxHeight: max(2, 30 * level(sample.levelDBFS)))
                    }
                }.frame(height: 30)
                HStack {
                    Text("RECORDED MIC LEVEL")
                    Spacer()
                    Text(current.map { "\(Int($0.levelDBFS)) dBFS" } ?? "— dBFS")
                }.font(.system(size: 9, design: .monospaced))
            }.padding(10).background(.black.opacity(0.58), in: RoundedRectangle(cornerRadius: 14))
        }.padding(10).foregroundStyle(.white).allowsHitTesting(false)
    }
    private func level(_ db: Double) -> CGFloat { CGFloat(max(0.05, min(1, (db + 60) / 60))) }
}

private struct TranscriptEditor: View {
    let segment: TranscriptSegment
    let onSave: (String) -> Void
    @State private var text: String
    @Environment(\.dismiss) private var dismiss
    init(segment: TranscriptSegment, onSave: @escaping (String) -> Void) {
        self.segment = segment; self.onSave = onSave; _text = State(initialValue: segment.text)
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Your edit") { TextEditor(text: $text).frame(minHeight: 120).accessibilityLabel("Edited transcript") }
                Section("Original recognition · \(timeLabel(segment.start))") { Text(segment.originalText).foregroundStyle(.secondary) }
                Section { Text("Your edit is kept separately from the original recognition. Retrying transcription replaces recognition output; copy any edits you want to retain first.").font(.caption) }
            }.navigationTitle("Edit transcript")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { onSave(text); dismiss() } }
            }
        }
    }
}
