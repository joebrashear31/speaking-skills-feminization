import SwiftUI
import VoiceScopeCore

struct PracticeView: View {
    @Bindable var model: AppModel
    @State private var showGoal = false
    @State private var metricsVisible = true
    @State private var transcriptExpanded = false
    @State private var showCarriedGoals = false
    @State private var cameraFullScreen = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                modePicker
                setupStrip
                CameraRecordingSurface(
                    model: model,
                    metricsVisible: metricsVisible,
                    onFullScreenToggle: model.mode == .video ? { cameraFullScreen = true } : nil
                )
                    .frame(height: model.mode == .video ? 430 : 350)

                HStack {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { metricsVisible.toggle() }
                    } label: {
                        Label(metricsVisible ? "Hide metrics" : "Show metrics", systemImage: metricsVisible ? "eye.slash" : "eye")
                    }
                    Spacer()
                    Button { showGoal = true } label: {
                        Label("\(Int(model.goal.minimumHz))–\(Int(model.goal.maximumHz)) Hz", systemImage: "slider.horizontal.3")
                    }.disabled(model.isRecording || model.isSaving)
                }
                .font(.caption.weight(.semibold)).foregroundStyle(Theme.pink)

                DisclosureGroup(isExpanded: $transcriptExpanded) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Live transcription is unavailable with the installed SDK. Recording, pitch, waveform, and post-recording processing continue normally.")
                            .font(.callout).foregroundStyle(.secondary)
                        Text("No transcript text is simulated.").font(.caption2).foregroundStyle(Theme.muted)
                    }.padding(.top, 8)
                } label: {
                    Label("Live transcript", systemImage: "captions.bubble")
                        .font(.subheadline.weight(.semibold))
                }
                .scopeCard()

                if model.promptEnabled {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("YOUR FIVE-MINUTE TOPIC", systemImage: "sparkles")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(1).foregroundStyle(Theme.pink)
                        Text(model.prompt).font(.subheadline)
                        Text("You can finish early.").font(.caption2).foregroundStyle(Theme.muted)
                    }.scopeCard()
                }

                if let message = model.message {
                    HStack(alignment: .top) {
                        Image(systemName: "checkmark.circle").foregroundStyle(Theme.pink)
                        Text(message).font(.caption)
                        Spacer()
                        Button { model.message = nil } label: { Image(systemName: "xmark") }.accessibilityLabel("Dismiss message")
                    }.scopeCard()
                }
            }.padding(16)
        }
        .background(GlamourBackdrop()).toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .bottom, spacing: 0) { recordButton }
        .sheet(isPresented: $showGoal) { GoalEditor(model: model) }
        .sheet(isPresented: $showCarriedGoals) { CarriedGoalsEditor(model: model) }
        .fullScreenCover(isPresented: $cameraFullScreen) {
            FullScreenCameraView(model: model, metricsVisible: $metricsVisible)
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 5) {
                Text("FEMME VOICIFIER").font(.system(size: 10, weight: .bold, design: .rounded)).tracking(2.4).foregroundStyle(Theme.rose)
                Text(model.isRecording ? "Let your voice bloom." : "Your voice, in view.")
                    .font(.system(.title2, design: .rounded, weight: .semibold))
            }
            Spacer()
            ZStack {
                SparkleField()
                Image(systemName: "waveform.path").font(.title).foregroundStyle(Theme.pink)
            }.frame(width: 70, height: 45)
        }
    }

    private var modePicker: some View {
        Picker("Recording mode", selection: $model.mode) {
            Label("Face camera", systemImage: "video").tag(RecordingKind.video)
            Label("Audio", systemImage: "mic").tag(RecordingKind.audio)
        }
        .pickerStyle(.segmented)
        .disabled(model.isRecording || model.isSaving || model.isPreparing)
        .onChange(of: model.mode) { _, _ in if model.isReady { Task { await model.prepare() } } }
    }

    private var setupStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Menu {
                    ForEach(model.focusOptions, id: \.self) { focus in
                        Button(focus) { model.selectedFocus = focus }
                    }
                } label: { Label(model.selectedFocus, systemImage: "scope") }
                Spacer()
                Button { model.chooseSurprisePrompt() } label: { Label("Surprise me", systemImage: "dice") }
            }.font(.caption.weight(.semibold)).foregroundStyle(Theme.pink)
            if !model.actionGoals.isEmpty {
                HStack(alignment: .top) {
                    Text("Carrying forward: \(model.actionGoals.joined(separator: " · "))")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    Spacer()
                    Button("Edit") { showCarriedGoals = true }.font(.caption)
                }
            } else {
                Button("Add a goal to carry forward") { showCarriedGoals = true }.font(.caption)
            }
        }.scopeCard()
    }

    private var recordButton: some View {
        Button {
            Task {
                if model.isRecording { await model.stopRecording() }
                else if !model.isReady { await model.prepare() }
                else { await model.startRecording() }
            }
        } label: {
            HStack(spacing: 12) {
                if model.isSaving || model.isPreparing { ProgressView().tint(.white) }
                else { Image(systemName: model.isRecording ? "stop.fill" : model.isReady ? "record.circle" : "video.fill") }
                Text(model.isSaving ? "Saving your session…" : model.isPreparing ? "Opening capture…" : model.isRecording ? "Stop & save" : model.isReady ? "Start speaking" : "Open \(model.mode == .video ? "camera & microphone" : "microphone")")
                    .fontWeight(.semibold)
            }.frame(maxWidth: .infinity).padding(.vertical, 17)
        }
        .buttonStyle(.plain).foregroundStyle(.white).background(Theme.action, in: Capsule())
        .disabled(model.isPreparing || model.isSaving)
        .padding(.horizontal, 16).padding(.vertical, 8).background(.ultraThinMaterial)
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
                LinearGradient(colors: [Color(red: 0.38, green: 0.25, blue: 0.36), Color(red: 0.12, green: 0.10, blue: 0.15)], startPoint: .topLeading, endPoint: .bottomTrailing)
                if model.mode == .audio {
                    WaveformBars(values: model.live?.waveform ?? [], tint: .white.opacity(0.36))
                        .padding(.horizontal, 42).accessibilityHidden(true)
                } else if !model.isReady {
                    VStack(spacing: 12) {
                        Image(systemName: "video").font(.system(size: 40, weight: .ultraLight)).foregroundStyle(Theme.pink)
                        Text("Open the camera when you’re ready").font(.subheadline).foregroundStyle(.white.opacity(0.72))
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
                Circle().fill(model.isRecording ? .red : Theme.pink).frame(width: 8, height: 8)
                Text(model.isRecording ? "RECORDING" : model.isReady ? "LIVE PREVIEW" : "SETUP")
            }
            Spacer()
            if model.isRecording { Text("\(timeLabel(elapsed)) / \(timeLabel(model.targetDuration))") }
            else { Text("5:00 CHALLENGE") }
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
                Text(model.live?.displayHz.map { "\(Int($0.rounded())) Hz" } ?? "Unvoiced")
                    .font(.system(.headline, design: .rounded, weight: .semibold)).monospacedDigit()
            }
            CompactPitchTrace(samples: model.live?.rollingSamples ?? [], goal: model.goal, endTime: elapsed).frame(height: 58)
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
        VStack(spacing: 7) {
            WaveformBars(values: model.live?.waveform ?? [], tint: Theme.pink).frame(height: 36)
            HStack {
                Text("MICROPHONE LEVEL").font(.system(size: 9, weight: .semibold, design: .monospaced)).tracking(1)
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
}

private struct FullScreenCameraView: View {
    @Bindable var model: AppModel
    @Binding var metricsVisible: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraRecordingSurface(
                model: model,
                metricsVisible: metricsVisible,
                isFullScreen: true,
                onFullScreenToggle: { dismiss() }
            )
            .ignoresSafeArea()

            VStack {
                Spacer()
                HStack(spacing: 12) {
                    Button { withAnimation(.easeInOut(duration: 0.2)) { metricsVisible.toggle() } } label: {
                        Image(systemName: metricsVisible ? "eye.slash" : "eye")
                            .frame(width: 48, height: 48).background(.black.opacity(0.58), in: Circle())
                    }
                    .accessibilityLabel(metricsVisible ? "Hide metrics" : "Show metrics")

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
                    .disabled(model.isPreparing || model.isSaving)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16).padding(.bottom, 10)
            }
        }
        .statusBarHidden(true)
        .interactiveDismissDisabled(model.isRecording)
    }

    private var controlTitle: String {
        if model.isSaving { return "Saving…" }
        if model.isPreparing { return "Opening camera…" }
        if model.isRecording { return "Stop & save" }
        if model.isReady { return "Start recording" }
        return "Open camera"
    }

    private func toggleRecording() async {
        if model.isRecording { await model.stopRecording() }
        else if !model.isReady { await model.prepare() }
        else { await model.startRecording() }
    }
}

private struct CompactPitchTrace: View {
    let samples: [PitchSample]
    let goal: PracticeGoal
    let endTime: Double
    var body: some View {
        Canvas { context, size in
            let start = max(0, endTime - 8), span = 8.0
            func x(_ t: Double) -> CGFloat { CGFloat((t - start) / span) * size.width }
            func y(_ hz: Double) -> CGFloat { size.height * (1 - CGFloat(log(max(60, min(600, hz)) / 60) / log(10))) }
            let top = y(goal.maximumHz), bottom = y(goal.minimumHz)
            context.fill(Path(CGRect(x: 0, y: top, width: size.width, height: max(1, bottom - top))), with: .color(Theme.pink.opacity(0.18)))
            var path = Path(), previous: PitchSample?
            for sample in samples where sample.time >= start {
                guard sample.isAccepted, let hz = sample.hertz else { previous = nil; continue }
                let point = CGPoint(x: x(sample.time), y: y(hz))
                if let prior = previous, sample.time - prior.time < 0.04 { path.addLine(to: point) } else { path.move(to: point) }
                previous = sample
            }
            context.stroke(path, with: .color(Theme.pink), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }.accessibilityLabel("Compact live pitch trace. Gaps indicate unvoiced data.")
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
        }.onAppear { goals = model.actionGoals }.tint(Theme.pink)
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
        .tint(Theme.pink)
    }
}
