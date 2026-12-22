import SwiftUI
import VoiceScopeCore

struct BaselineSummary: View {
    let value: Baseline
    var body: some View {
        Section(value.date.formatted(date: .abbreviated, time: .shortened)) {
            row("Median pitch", value.pitch, "Hz")
            row("Room level", value.noise, "dBFS")
            row("Speaking level", value.level, "dBFS")
            row("Quiet intervals", value.pause, "s")
            Text("Confidence \(value.confidence)/10 · Comfort \(value.comfort)/10")
        }
    }
    private func row(_ title: String, _ amount: Double?, _ unit: String) -> some View {
        LabeledContent(title, value: amount.map { String(format: "%.1f %@", $0, unit) } ?? "Insufficient signal")
    }
}

struct Calibration: View {
    let model: AppModel
    @Bindable var coach: Coach
    @State private var value = Baseline()
    @State private var running = false
    @State private var remaining = 0
    @State private var step = 0
    @State private var status = ""
    @State private var edit = false
    @Environment(\.dismiss) private var dismiss
    private let prompts = [
        "Stay quiet while Vox measures the room.",
        "Gently sustain an easy vowel. Breathe as needed.",
        "Read naturally, repeating as needed. ‘This morning I took a different route through the city. I passed a small park where someone was playing music. For the first time in weeks I stopped and listened. That tiny change made an ordinary morning memorable.’",
        "Read with emphasis. ‘I expected a routine meeting. Instead, we had a breakthrough. One small question changed our entire plan.’ Try it again with different emphasis.",
        "Describe a challenge from this week. What did you learn and what will you do next?"
    ]
    var body: some View {
        Form {
            if step < prompts.count {
                Text("Step \(step+1) of 5").font(.caption)
                Text(prompts[step]).font(.title3)
                Text("Audio is analyzed live. No calibration recording is saved. Stop if uncomfortable.")
                if running {
                    Text("\(remaining) seconds · \(model.live?.displayHz.map { String(Int($0)) } ?? "—") Hz").monospacedDigit()
                }
                Button(running ? "Stop" : "Start microphone") { running.toggle() }
                if !status.isEmpty { Text(status) }
            } else {
                Stepper("Confidence \(value.confidence)/10", value: $value.confidence, in: 1...10)
                Stepper("Comfort \(value.comfort)/10", value: $value.comfort, in: 1...10)
                BaselineSummary(value: value)
                if !coach.preview, let pitch = value.pitch {
                    let center = min(570, max(90, (pitch / 5).rounded() * 5))
                    Button("Use comfortable range · \(Int(center-20))–\(Int(center+20)) Hz") {
                        model.goal.minimumHz = center - 20
                        model.goal.maximumHz = center + 20
                    }
                }
                if !coach.preview { Button("Adjust pitch target") { edit = true } }
                Button("Save assessment") {
                    coach.baselines.append(value)
                    dismiss()
                }
            }
            ForEach(coach.baselines.suffix(2).reversed(), id: \.date) { BaselineSummary(value: $0) }
        }.navigationTitle("Calibration").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Close") { dismiss() } }
        .sheet(isPresented: $edit) { GoalEditor(model: model) }
        .task(id: running) { if running { await measure() } }
    }

    private func measure() async {
        let mode = model.mode
        model.mode = .audio
        status = ""
        await model.prepare()
        defer { model.mode = mode; running = false }
        guard model.isReady else { status = model.error ?? "Microphone unavailable"; return }
        var frames = [PitchSample]()
        var last = -1.0
        do {
            for index in step..<5 {
                step = index
                for second in stride(from: coach.preview ? 3 : [5,10,30,20,60][index], through: 1, by: -1) {
                    remaining = second
                    try await Task.sleep(for: .seconds(1))
                    guard model.isReady else { throw CancellationError() }
                    let new = (model.live?.rollingSamples ?? []).filter { $0.time > last }
                    if let end = new.last { last = end.time }
                    frames += new
                }
                if index == 0 {
                    value.noise = frames.map(\.levelDBFS).sorted().dropFirst(frames.count/2).first
                    frames.removeAll()
                }
            }
            let voiced = frames.filter(\.isAccepted)
            if voiced.count >= 50 {
                value.pitch = voiced.compactMap(\.hertz).sorted()[voiced.count / 2]
                value.level = voiced.map(\.levelDBFS).sorted()[voiced.count / 2]
                var gaps = [Double]()
                var silence = 0.0
                for frame in frames {
                    if frame.levelDBFS < -50 { silence += frame.duration }
                    else { if silence >= 0.3 { gaps.append(silence) }; silence = 0 }
                }
                if !gaps.isEmpty { value.pause = gaps.reduce(0,+) / Double(gaps.count) }
                value.date = Date()
                step = 5
            } else { status = "Not enough voiced sound. Move closer and retry."; step = 0 }
        } catch { step = 0; status = "Stopped. Restart when ready." }
        await model.suspendCapture()
    }
}
