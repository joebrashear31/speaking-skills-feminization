import SwiftUI
import SwiftData
import VoiceScopeCore

struct PracticeView: View {
    @Bindable var model: AppModel
    @State private var metricsVisible = true
    @State private var cameraFullScreen = false
    @State private var reviewSession: RecordingSession?
    @State private var fullScreenReviewSession: RecordingSession?
    @Binding var preRecordingReviewPresented: Bool
    @Binding var exercise: Exercise?

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            Button {
                guard model.access.allowed else { model.access.showing = true; return }
                exercise = nil
                preRecordingReviewPresented = true
            } label: {
                HStack(spacing: 12) {
                    if model.isPreparing { ProgressView().tint(.white) }
                    else { Image(systemName: "video.fill") }
                    Text(model.isPreparing ? "Opening mic & camera…" : "Review & open camera")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: 320).padding(.vertical, 18)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .background(Theme.action, in: Capsule())
            .padding(24)
            .disabled(model.isPreparing || model.isSaving)
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $preRecordingReviewPresented) {
            PreRecordingReview(model: model, exercise: exercise) {
                preRecordingReviewPresented = false
                Task { await openCamera() }
            }
        }
        .fullScreenCover(isPresented: $cameraFullScreen, onDismiss: {
            if let session = fullScreenReviewSession {
                fullScreenReviewSession = nil
                reviewSession = session
            } else {
                Task { await model.suspendCapture() }
            }
        }) {
            FullScreenCameraView(model: model, metricsVisible: $metricsVisible) { session in
                fullScreenReviewSession = session
                cameraFullScreen = false
            }
        }
        .navigationDestination(isPresented: reviewPresented) {
            if let reviewSession { SessionDetailView(model: model, session: reviewSession) }
        }
    }

    private var reviewPresented: Binding<Bool> {
        Binding(
            get: { reviewSession != nil },
            set: { presented in
                if !presented {
                    reviewSession = nil
                }
            }
        )
    }

    private func openCamera() async {
        await model.prepare()
        guard model.isReady else { return }
        cameraFullScreen = true
    }
}

private struct PreRecordingReview: View {
    @Bindable var model: AppModel
    let exercise: Exercise?
    let onContinue: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var reflection: ReflectionContext?
    @State private var goals = [String]()
    @State private var newGoal = ""
    @State private var minutes = 5
    @State private var isContinuing = false
    @State private var initialized = false
    @State private var reviewing: RecordingSession?
    @State private var editingTarget = false
    @Query(sort: \RecordingSession.createdAt, order: .reverse) private var sessions: [RecordingSession]

    private var pendingReviews: [RecordingSession] {
        sessions.filter { $0.kind == .video && $0.recordingState == ProcessingState.complete.rawValue && $0.reviewCount < 3 }
    }

    var body: some View {
        NavigationStack {
            Form {
                if let pending = pendingReviews.first {
                    Section("Videos awaiting review · \(pendingReviews.count)") {
                        Button { reviewing = pending } label: {
                            Label("Review & add notes · \(pending.createdAt.formatted())", systemImage: "note.text")
                        }
                    }
                }
                Section("Recording") {
                    Picker("Capture", selection: $model.mode) {
                        Text("Front camera").tag(RecordingKind.video)
                        Text("Audio only").tag(RecordingKind.audio)
                    }.pickerStyle(.segmented)
                }
                Section("Pitch target") {
                    Button("Edit \(Int(model.goal.minimumHz))–\(Int(model.goal.maximumHz)) Hz · \(Int((model.goal.consistencyGoal * 100).rounded()))%") {
                        editingTarget = true
                    }
                }
                Section("Recording length") {
                    Stepper("\(minutes) minute\(minutes == 1 ? "" : "s")", value: $minutes, in: 1...120)
                    HStack {
                        ForEach([5, 10, 15, 30, 60], id: \.self) { value in
                            Button("\(value)") { minutes = value }
                                .buttonStyle(.bordered)
                                .tint(minutes == value ? Theme.accent : Theme.muted)
                        }
                    }
                    .accessibilityLabel("Recording length presets in minutes")
                    Text("Recording stops automatically at this time and opens your review. You can still stop early.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Today's prompt") {
                    Text(model.isGeneratingTopic ? "Choosing a fresh topic…" : model.prompt)
                    HStack {
                        Text(model.promptSource).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("New topic") { Task { await model.generatePracticeTopic() } }
                            .disabled(model.isGeneratingTopic)
                    }
                }
                Section("Last reflection") {
                    if let reflection {
                        Text(reflection.title).font(.headline)
                        Text(reflection.createdAt.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
                        Text(reflection.notes)
                    } else {
                        Text("No previous reflection notes yet. After this session, add a note about what felt clear and what you want to try next.")
                            .foregroundStyle(.secondary)
                    }
                }
                Section("Goals for this recording") {
                    if exercise != nil { Text("Exercise goals apply to this take only.").font(.caption) }
                    if goals.isEmpty { Text("No carried goals selected.").foregroundStyle(.secondary) }
                    ForEach(goals.indices, id: \.self) { index in
                        HStack {
                            TextField("Goal", text: $goals[index])
                            Button(role: .destructive) { goals.remove(at: index) } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.plain).accessibilityLabel("Remove goal")
                        }
                    }
                    HStack {
                        TextField("Add a goal", text: $newGoal)
                        Button("Add") {
                            let clean = newGoal.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !clean.isEmpty { goals.append(clean); newGoal = "" }
                        }.disabled(newGoal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                Section {
                    Button(model.mode == .video ? "Open camera" : "Open microphone") {
                        Task { await continueToCamera(reflection: reflection, goals: goals, saveGoals: true) }
                    }
                    .frame(maxWidth: .infinity)
                    .disabled(isContinuing || model.isGeneratingTopic)
                    Button("Continue without carried context") {
                        Task { await continueToCamera(reflection: nil, goals: [], saveGoals: false) }
                    }
                    .frame(maxWidth: .infinity)
                    .disabled(isContinuing || model.isGeneratingTopic)
                } footer: {
                    Text("Your choices are saved with this recording. Older sessions are never rewritten.")
                }
            }
            .navigationTitle("Before you record")
            .navigationDestination(item: $reviewing) { video in
                SessionDetailView(model: model, session: video)
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .sheet(isPresented: $editingTarget) { GoalEditor(model: model) }
            .task {
                reflection = model.latestReflectionContext()
                guard !initialized else { return }
                minutes = exercise?.minutes ?? Int(model.targetDuration / 60)
                goals = model.actionGoals
                if let exercise {
                    model.prompt = exercise.prompt
                    model.promptSource = exercise.title
                    model.promptEnabled = true
                    if !goals.contains(exercise.cue) { goals.insert(exercise.cue, at: 0) }
                } else {
                    await model.generatePracticeTopic()
                }
                initialized = !Task.isCancelled
            }
        }
        .tint(Theme.accent)
    }

    private func continueToCamera(reflection: ReflectionContext?, goals: [String], saveGoals: Bool) async {
        guard !isContinuing else { return }
        isContinuing = true
        defer { isContinuing = false }
        let durationChanged = minutes != Int(model.targetDuration / 60)
        model.setTargetDuration(minutes: minutes)
        if durationChanged && exercise == nil { await model.generatePracticeTopic() }
        model.sessionExercise = exercise?.title
        model.configureNextRecording(reflection: reflection, goals: goals, saveGoals: saveGoals && exercise == nil)
        onContinue()
    }
}

private struct CameraRecordingSurface: View {
    let model: AppModel
    let metricsVisible: Bool
    var isFullScreen = false
    var onFullScreenToggle: (() -> Void)?
    private var elapsed: Double { model.live?.current.time ?? model.elapsed }
    private var remaining: Double { max(0, model.targetDuration - elapsed) }

    var body: some View {
        ZStack {
            if model.isReady && model.mode == .video {
                CameraPreview(session: model.capture.session)
            } else {
                Theme.navy
                if model.mode == .audio {
                    WaveformBars(values: model.live?.waveform ?? [], tint: .white.opacity(0.36))
                        .padding(.horizontal, 42).accessibilityHidden(true)
                } else if !model.isReady {
                    VStack(spacing: 12) {
                        Image(systemName: "video").font(.system(size: 40, weight: .ultraLight)).foregroundStyle(Theme.trace)
                        Text(model.isPreparing ? "Opening the camera…" : "Camera unavailable — tap Retry camera")
                            .font(.subheadline).foregroundStyle(.white.opacity(0.72))
                    }
                }
            }

            LinearGradient(colors: [.black.opacity(0.62), .clear, .clear, .black.opacity(0.78)], startPoint: .top, endPoint: .bottom)

            VStack(spacing: 0) {
                statusBar
                if metricsVisible { pitchOverlay.transition(.opacity.combined(with: .move(edge: .top))) }
                Spacer(minLength: 120)
                if metricsVisible { levelOverlay.transition(.opacity.combined(with: .move(edge: .bottom))) }
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, isFullScreen ? 104 : 12)
        }
        .animation(.easeInOut(duration: 0.2), value: metricsVisible)
        .clipShape(RoundedRectangle(cornerRadius: isFullScreen ? 0 : 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: isFullScreen ? 0 : 28, style: .continuous).stroke(.white.opacity(isFullScreen ? 0 : 0.14)))
        .accessibilityElement(children: .contain)
    }

    private var statusBar: some View {
        HStack {
            HStack(spacing: 7) {
                Circle().fill(model.isRecording ? .red : Theme.trace).frame(width: 8, height: 8)
                Text(model.isRecording ? "RECORDING" : model.isReady ? "LIVE PREVIEW" : "SETUP")
            }
            Spacer()
            if model.isRecording { Text("\(timeLabel(elapsed)) / \(timeLabel(model.targetDuration))") }
            else { Text("\(timeLabel(model.targetDuration)) CHALLENGE") }
            if let onFullScreenToggle {
                Button(action: onFullScreenToggle) {
                    Image(systemName: isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 14, weight: .semibold)).frame(width: 34, height: 34)
                        .background(.black.opacity(0.46), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isFullScreen ? "Exit full screen" : "Enter full screen")
            }
        }
        .font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(1.2)
        .foregroundStyle(.white).padding(.horizontal, 4).padding(.vertical, 6)
        .accessibilityLabel(model.isRecording ? "Recording, \(timeLabel(remaining)) remaining" : "Live preview")
    }

    private var pitchOverlay: some View {
        VStack(spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text("LIVE PITCH").font(.system(size: 9, weight: .semibold, design: .monospaced)).tracking(1.2)
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text(model.live?.displayHz.map { "\(Int($0.rounded())) Hz" } ?? "Unvoiced")
                        .font(.system(.headline, design: .rounded, weight: .semibold)).monospacedDigit()
                    Text(pitchStatus).font(.system(size: 8, weight: .semibold, design: .monospaced)).foregroundStyle(.white.opacity(0.72))
                }
            }
            PitchAxisGraph(samples: model.live?.rollingSamples ?? [], goal: model.goal, endTime: elapsed).frame(height: 92)
            HStack {
                Text("Target \(Int(model.goal.minimumHz))–\(Int(model.goal.maximumHz)) Hz")
                Spacer()
                if let occupancy = model.live?.metrics.targetOccupancy { Text("\(Int((occupancy * 100).rounded()))% in range") }
                else { Text("Gathering voiced data") }
            }.font(.system(size: 9, design: .monospaced)).foregroundStyle(.white.opacity(0.75))
        }
        .foregroundStyle(.white)
        .padding(11).background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 16))
    }

    private var levelOverlay: some View {
        let rhythm = DeliveryRhythm(model.live?.rollingSamples ?? [])
        return VStack(spacing: 7) {
            HStack {
                Text("Rhythm · \(rhythm.burstsPerMinute.map(String.init) ?? "—") bursts/min")
                Spacer()
                if rhythm.quietSeconds >= 0.3 {
                    Text("Quiet \(min(8, rhythm.quietSeconds), specifier: "%.1f")s")
                }
            }.font(.caption.monospacedDigit())
            WaveformBars(values: model.live?.waveform ?? [], tint: Theme.trace).frame(height: 36)
            HStack {
                Text(model.microphoneReadiness.shortLabel).font(.system(size: 9, weight: .semibold, design: .monospaced)).tracking(0.8)
                Spacer()
                Text(model.live.map { "\(Int($0.current.levelDBFS)) dBFS" } ?? "— dBFS").monospacedDigit()
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.16))
                    Capsule().fill(Theme.action).frame(width: proxy.size.width * levelFraction)
                }
            }.frame(height: 5)
        }.foregroundStyle(.white).padding(11).background(.black.opacity(0.54), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .ignore).accessibilityLabel("Microphone level \(model.live.map { "\(Int($0.current.levelDBFS)) decibels full scale" } ?? "unavailable")")
    }

    private var levelFraction: CGFloat {
        guard let db = model.live?.current.levelDBFS else { return 0 }
        return CGFloat(max(0, min(1, (db + 60) / 60)))
    }

    private var pitchStatus: String {
        guard let hertz = model.live?.displayHz else {
            switch model.live?.rejectionReason {
            case .tooQuiet: return "VOICE TOO QUIET"
            case .lowConfidence, .noPeriodicCandidate: return "LISTENING FOR STEADY VOICE"
            case .outsideAnalysisRange: return "PITCH OUTSIDE ANALYSIS RANGE"
            case .insufficientWindow: return "GATHERING AUDIO"
            case .invalidInput: return "AUDIO UNAVAILABLE"
            case nil: return "NO ACCEPTED PITCH"
            }
        }
        if hertz < model.goal.minimumHz { return "BELOW TARGET" }
        if hertz > model.goal.maximumHz { return "ABOVE TARGET" }
        return "IN TARGET"
    }
}

private struct FullScreenCameraView: View {
    @Bindable var model: AppModel
    @Binding var metricsVisible: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var topicExpanded = false
    @State private var showDuration = false
    @State private var editingTarget = false
    @State private var automaticStopTask: Task<Void, Never>?
    let onReview: (RecordingSession) -> Void

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraRecordingSurface(
                model: model,
                metricsVisible: metricsVisible,
                isFullScreen: true,
                onFullScreenToggle: model.isRecording ? nil : { dismiss() }
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                topicOverlay
                    .padding(.top, metricsVisible ? 230 : 56)
                    .padding(.horizontal, 12)
                Spacer(minLength: 130)
            }

            VStack {
                Spacer()
                HStack(spacing: 12) {
                    Button { withAnimation(.easeInOut(duration: 0.2)) { metricsVisible.toggle() } } label: {
                        Image(systemName: metricsVisible ? "eye.slash" : "eye")
                            .frame(width: 48, height: 48).background(.black.opacity(0.58), in: Circle())
                    }
                    .accessibilityLabel(metricsVisible ? "Hide metrics" : "Show metrics")

                    if !model.isRecording {
                        Button { editingTarget = true } label: {
                            Image(systemName: "target").frame(width: 44, height: 44).background(.black.opacity(0.65), in: Circle())
                        }.accessibilityLabel("Edit pitch target")
                    }
                    Button { Task { await toggleRecording() } } label: {
                        HStack(spacing: 10) {
                            if model.isSaving || model.isPreparing { ProgressView().tint(.white) }
                            else { Image(systemName: model.isRecording ? "stop.fill" : model.isReady ? "record.circle" : "video.fill") }
                            Text(controlTitle).fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 15)
                        .background {
                            if model.isRecording { Capsule().fill(Color.red) }
                            else { Capsule().fill(Theme.action) }
                        }
                    }
                    .disabled(model.isPreparing || model.isSaving || (!model.isRecording && (model.isGeneratingTopic || (model.isReady && !model.microphoneReadiness.allowsRecording))))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16).padding(.bottom, 10)
            }
        }
        .statusBarHidden(true)
        .interactiveDismissDisabled(model.isRecording)
        .sheet(isPresented: $editingTarget) { GoalEditor(model: model) }
        .sheet(isPresented: $showDuration) { DurationEditor(model: model) }
        .onDisappear {
            automaticStopTask?.cancel()
            automaticStopTask = nil
        }
    }

    private var topicOverlay: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { topicExpanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "text.bubble").foregroundStyle(Theme.trace)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(Int(model.targetDuration / 60))-MINUTE TOPIC")
                            .font(.system(size: 9, weight: .bold, design: .monospaced)).tracking(1)
                        if !topicExpanded {
                            Text(model.prompt).font(.caption).lineLimit(1)
                        }
                    }
                    Spacer()
                    Image(systemName: topicExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.bold))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if topicExpanded {
                Text(model.prompt)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    Button { Task { await model.generatePracticeTopic() } } label: {
                        if model.isGeneratingTopic {
                            Label("Generating…", systemImage: "text.bubble").symbolEffect(.pulse)
                        } else {
                            Label("New AI topic", systemImage: "text.bubble")
                        }
                    }
                    .disabled(model.isGeneratingTopic || model.isRecording || model.isSaving)

                    Button { showDuration = true } label: {
                        Label("\(Int(model.targetDuration / 60)) min", systemImage: "timer")
                    }
                    .disabled(model.isRecording || model.isSaving)
                    Spacer()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.trace)

                Text(model.promptSource)
                    .font(.caption2).foregroundStyle(.white.opacity(0.62))
            }
        }
        .foregroundStyle(.white)
        .padding(12)
        .background(.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.white.opacity(0.14)))
        .accessibilityElement(children: .contain)
    }

    private var controlTitle: String {
        if model.isSaving { return "Saving…" }
        if model.isPreparing { return "Opening camera…" }
        if model.isRecording { return "Stop & review" }
        if model.isReady { return model.microphoneReadiness.actionLabel }
        return "Retry camera"
    }

    private func toggleRecording() async {
        if model.isRecording {
            await finishRecording()
        } else {
            if !model.isReady { await model.prepare() }
            if model.isReady {
                await model.startRecording()
                if model.isRecording { scheduleAutomaticStop() }
            }
        }
    }

    private func scheduleAutomaticStop() {
        automaticStopTask?.cancel()
        let duration = model.targetDuration
        automaticStopTask = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(duration)) }
            catch { return }
            guard model.isRecording else { return }
            await finishRecording()
        }
    }

    private func finishRecording() async {
        automaticStopTask?.cancel()
        automaticStopTask = nil
        if let session = await model.stopRecording() {
            onReview(session)
            dismiss()
        }
    }
}

private struct DurationEditor: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var minutes = 5

    var body: some View {
        NavigationStack {
            Form {
                Section("Recording length") {
                    Stepper("\(minutes) minute\(minutes == 1 ? "" : "s")", value: $minutes, in: 1...120)
                    HStack {
                        ForEach([5, 10, 15, 30, 60], id: \.self) { value in
                            Button("\(value)") { minutes = value }
                                .buttonStyle(.bordered)
                                .tint(minutes == value ? Theme.accent : Theme.muted)
                        }
                    }
                    .accessibilityLabel("Duration presets in minutes")
                }
                Section {
                    Text("Recording stops automatically at this time and opens your review. You can still stop early.")
                        .font(.footnote)
                }
            }
            .navigationTitle("Practice duration")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        model.setTargetDuration(minutes: minutes)
                        dismiss()
                        if model.sessionExercise == nil { Task { await model.generatePracticeTopic() } }
                    }
                }
            }
        }
        .onAppear { minutes = Int(model.targetDuration / 60) }
        .tint(Theme.accent)
    }
}

private struct PitchAxisGraph: View {
    let samples: [PitchSample]
    let goal: PracticeGoal
    let endTime: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var scale: PitchPlotScale { PitchPlotScale(samples: samples, goal: goal, endTime: endTime) }

    var body: some View {
        let plotScale = scale
        Canvas { context, size in
            let plot = CGRect(x: 38, y: 3, width: max(1, size.width - 42), height: max(1, size.height - 19))
            func x(_ time: Double) -> CGFloat { plot.minX + CGFloat(plotScale.normalizedX(for: time)) * plot.width }
            func y(_ hertz: Double) -> CGFloat { plot.minY + CGFloat(plotScale.normalizedY(for: hertz)) * plot.height }

            for tick in plotScale.yTicks {
                let position = y(tick)
                var line = Path(); line.move(to: CGPoint(x: plot.minX, y: position)); line.addLine(to: CGPoint(x: plot.maxX, y: position))
                context.stroke(line, with: .color(.white.opacity(0.14)), lineWidth: 0.7)
                context.draw(Text("\(Int(tick))").font(.system(size: 7, design: .monospaced)).foregroundStyle(.white.opacity(0.7)), at: CGPoint(x: plot.minX - 4, y: position), anchor: .trailing)
            }
            context.draw(Text("Hz").font(.system(size: 7, weight: .semibold, design: .monospaced)).foregroundStyle(.white.opacity(0.75)), at: CGPoint(x: 2, y: 1), anchor: .topLeading)

            let timeTicks = [plotScale.timeStart, (plotScale.timeStart + plotScale.timeEnd) / 2, plotScale.timeEnd]
            for (index, tick) in timeTicks.enumerated() {
                let position = x(tick)
                var line = Path(); line.move(to: CGPoint(x: position, y: plot.minY)); line.addLine(to: CGPoint(x: position, y: plot.maxY))
                context.stroke(line, with: .color(.white.opacity(0.10)), lineWidth: 0.7)
                guard tick >= 0 else { continue }
                let anchor: UnitPoint = index == 0 ? .bottomLeading : index == 2 ? .bottomTrailing : .bottom
                context.draw(Text(timeLabel(tick)).font(.system(size: 7, design: .monospaced)).foregroundStyle(.white.opacity(0.68)), at: CGPoint(x: position, y: size.height), anchor: anchor)
            }

            var plotContext = context
            plotContext.clip(to: Path(plot))
            let targetTop = y(goal.maximumHz), targetBottom = y(goal.minimumHz)
            plotContext.fill(Path(CGRect(x: plot.minX, y: targetTop, width: plot.width, height: max(1, targetBottom - targetTop))), with: .color(Theme.trace.opacity(0.20)))

            var path = Path(), previous: PitchSample?, currentPoint: CGPoint?
            for sample in samples where sample.time >= plotScale.timeStart && sample.time <= plotScale.timeEnd {
                guard sample.isAccepted, let hertz = sample.hertz else { previous = nil; continue }
                let point = CGPoint(x: x(sample.time), y: y(hertz))
                let maximumGap = max(0.08, (previous.map { max($0.duration, sample.duration) } ?? sample.duration) * 2.5)
                if let prior = previous, sample.time - prior.time <= maximumGap { path.addLine(to: point) }
                else { path.move(to: point) }
                previous = sample; currentPoint = point
            }
            plotContext.stroke(path, with: .color(Theme.trace), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            if let currentPoint { plotContext.fill(Path(ellipseIn: CGRect(x: currentPoint.x - 3, y: currentPoint.y - 3, width: 6, height: 6)), with: .color(.white)) }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: plotScale)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Live pitch over the last eight seconds. Vertical axis is \(Int(plotScale.minimumHz)) to \(Int(plotScale.maximumHz)) hertz. Gaps indicate unvoiced data.")
    }
}

private struct WaveformBars: View {
    let values: [Float]
    let tint: Color
    var body: some View {
        GeometryReader { proxy in
            HStack(alignment: .center, spacing: 2) {
                ForEach(Array((values.isEmpty ? [Float](repeating: 0.06, count: 36) : values).enumerated()), id: \.offset) { _, value in
                    Capsule().fill(tint).frame(maxWidth: .infinity, minHeight: 2, maxHeight: max(2, proxy.size.height * CGFloat(max(0.06, value))))
                }
            }.frame(maxHeight: .infinity, alignment: .center)
        }.accessibilityHidden(true)
    }
}

private struct CarriedGoalsEditor: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var goals: [String] = []
    @State private var newGoal = ""
    var body: some View {
        NavigationStack {
            List {
                Section("Next-session goals") {
                    ForEach(goals.indices, id: \.self) { index in TextField("Goal", text: $goals[index]) }
                        .onDelete { goals.remove(atOffsets: $0) }
                    HStack {
                        TextField("Add a specific, comfortable goal", text: $newGoal)
                        Button { add() } label: { Image(systemName: "plus.circle.fill") }.disabled(newGoal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                Section { Text("These goals appear in practice setup and are snapshotted with each recording. Editing them never changes a past session.").font(.caption) }
            }
            .navigationTitle("Carry goals forward")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        model.actionGoals = goals.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                        dismiss()
                    }
                }
            }
        }.onAppear { goals = model.actionGoals }.tint(Theme.accent)
    }
    private func add() {
        let text = newGoal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        goals.append(text); newGoal = ""
    }
}

struct GoalEditor: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var minimum: Double = 170
    @State private var maximum: Double = 220
    @State private var purpose = ""
    @State private var consistencyGoal = 0.8
    var body: some View {
        NavigationStack {
            Form {
                Section("Personal pitch range") {
                    LabeledContent("Lower threshold", value: "\(Int(minimum)) Hz")
                    Slider(value: $minimum, in: 60...590, step: 5).accessibilityLabel("Lower threshold in hertz")
                    LabeledContent("Upper threshold", value: "\(Int(maximum)) Hz")
                    Slider(value: $maximum, in: 70...600, step: 5).accessibilityLabel("Upper threshold in hertz")
                    if minimum >= maximum { Text("The upper threshold must be higher than the lower threshold.").foregroundStyle(.orange) }
                }
                Section("Your goal") {
                    TextField("What would you like to explore?", text: $purpose, axis: .vertical)
                    LabeledContent("In-range consistency goal", value: "\(Int((consistencyGoal * 100).rounded()))%")
                    Slider(value: $consistencyGoal, in: 0.1...1, step: 0.05).accessibilityLabel("Personal consistency goal")
                }
                Section {
                    Text("Your target is personal. General practice and gender-affirming voice goals are welcome. Pitch is one component of voice; this app never infers gender.")
                    Text("In-target percentage measures accepted voiced time within these thresholds. Silence is excluded. Historical sessions keep their original target range.")
                    Text("Choose a comfortable range. Stop if practice causes discomfort.")
                }.font(.footnote)
            }
            .navigationTitle("Your target")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { model.goal = PracticeGoal(minimumHz: minimum, maximumHz: maximum, purpose: purpose, consistencyGoal: consistencyGoal); dismiss() }
                        .disabled(minimum >= maximum || model.isRecording)
                }
            }
        }
        .onAppear { minimum = model.goal.minimumHz; maximum = model.goal.maximumHz; purpose = model.goal.purpose; consistencyGoal = model.goal.consistencyGoal }
        .tint(Theme.accent)
    }
}
