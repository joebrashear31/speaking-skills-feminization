import SwiftUI
import StoreKit

struct Setup: View {
    let model: AppModel
    @Bindable var coach: Coach
    @State private var page = 0
    @State private var restoring = false
    @State private var restoreStatus = ""
    @Environment(\.dismiss) private var dismiss
    @AppStorage("trainingTrack") private var savedTrack = "Professional"
    private var track: String {
        get { coach.preview ? coach.previewTrack : savedTrack }
        nonmutating set {
            if coach.preview { coach.previewTrack = newValue }
            else { savedTrack = newValue }
        }
    }
    private let titles = ["Voicifier", "Pick up to three goals", "Where do you speak?", "Your commitment", "Meet Vox", "Reminders", "Calibration", "Your 30-day plan"]
    private func finish() {
        if coach.preview { dismiss(); return }
        coach.plan.started = coach.plan.started ?? Date()
        if !coach.plan.goals.isEmpty {
            model.selectedFocus = (coach.plan.goals + coach.plan.contexts).joined(separator: ", ")
        }
        model.setTargetDuration(minutes: coach.plan.minutes)
        coach.setup = false
    }

    var body: some View {
        NavigationStack {
            VStack {
                ProgressView(value: Double(page + 1), total: Double(titles.count)).padding(.horizontal)
                Form {
                    switch page {
                    case 0:
                        Section {
                            Vox(battery: 100).frame(maxWidth: .infinity)
                            Text("Make every word count.").font(.title2.bold())
                            Text("Build a private practice plan. Your recordings and personal goals stay on this iPhone.")
                            if coach.preview { Text("Testing onboarding · Changes will be discarded.").font(.caption) }
                            Button("Restore purchases") {
                                Task {
                                    restoring = true
                                    defer { restoring = false }
                                    do {
                                        try await AppStore.sync()
                                        await model.access.refresh()
                                        restoreStatus = model.access.subscribed ? "Restored" : "No active subscription found."
                                    } catch { restoreStatus = error.localizedDescription }
                                }
                            }.disabled(restoring || coach.preview)
                            if !restoreStatus.isEmpty { Text(restoreStatus) }
                        }
                    case 1:
                        Text("First selection is your primary goal.")
                        choices(Plan.goals, $coach.plan.goals, limit: 3)
                    case 2:
                        choices(Plan.contexts, $coach.plan.contexts, limit: 10)
                    case 3:
                        Stepper("\(coach.plan.minutes) minutes a day", value: $coach.plan.minutes, in: 1...120)
                        Stepper("\(coach.plan.reviews) reviews a week", value: $coach.plan.reviews, in: 0...21)
                        Section("Practice days") {
                            ForEach(1...7, id: \.self) { day in
                                Toggle(Calendar.current.weekdaySymbols[day-1], isOn: Binding(get: { coach.plan.days.contains(day) }, set: { on in
                                    if on { coach.plan.days.insert(day) }
                                    else if coach.plan.days.count > 1 { coach.plan.days.remove(day) }
                                }))
                            }
                        }
                        Toggle("Protect two missed days per month", isOn: $coach.plan.freezes)
                        Toggle("Vacation mode", isOn: $coach.plan.vacation)
                    case 4:
                        HStack { Vox(battery: 100); Spacer(); Vox(battery: 0) }
                        Text("Vox runs on your voice. Miss scheduled practice and he gradually powers down. One minute brings him back.")
                        Picker("Dashboard", selection: $coach.plan.style) {
                            ForEach(["Executive", "Balanced", "Gamified"], id: \.self) { Text($0) }
                        }
                        Text("Executive hides Vox. Balanced keeps him small. Gamified gives him center stage.")
                    case 5:
                        ReminderSettings(coach: coach)
                    case 6:
                        Text("Try a short microphone-only assessment before choosing your targets. You can also calibrate later in Settings.")
                        NavigationLink("Calibrate my voice") { Calibration(model: model, coach: coach) }
                        if let baseline = coach.baselines.last { BaselineSummary(value: baseline) }
                    default:
                        Text(coach.plan.goals.joined(separator: " · ")).font(.headline)
                        Text("\(coach.plan.minutes) minutes on \(coach.plan.days.count) days each week")
                        Picker("Training track", selection: Binding(get: { track }, set: { track = $0 })) {
                            ForEach(TrainingLibrary.categories, id: \.self) { Text($0) }
                        }
                        ForEach(["Week 1 · Awareness", "Week 2 · Control", "Week 3 · Expression", "Week 4 · Application", "Day 30 · Recalibrate"], id: \.self) { Text($0) }
                        Text(coach.recommendation(track: track).prompt)
                    }
                }
                HStack {
                    if page > 0 { Button("Back") { page -= 1 } }
                    Spacer()
                    Button(page == 7 ? (coach.preview ? "Finish preview" : "Save my plan") : page == 0 ? "Build my plan" : "Continue") {
                        if page == 7 {
                            finish()
                        } else {
                            if page == 1 {
                                let goal = coach.plan.goals.first ?? ""
                                if ["Lower pitch","Raise pitch","Steady pitch","Feminine voice","Masculine voice","Androgynous voice","Resonance"].contains(goal) { track = "Voice Lab" }
                                else if goal == "Tell better stories" { track = "Social" }
                                else if goal != "Executive presence" { track = "Core skills" }
                            }
                            page += 1
                        }
                    }.buttonStyle(.borderedProminent).disabled(page == 1 && coach.plan.goals.isEmpty)
                }.padding()
            }.navigationTitle(titles[page]).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(coach.plan.started == nil ? "Skip" : "Done") {
                finish()
            } }
        }
    }

    private func choices(_ values: [String], _ list: Binding<[String]>, limit: Int) -> some View {
        ForEach(values, id: \.self) { value in
            Button {
                if list.wrappedValue.contains(value) { list.wrappedValue.removeAll { $0 == value } }
                else { list.wrappedValue.append(value) }
            } label: {
                Label(value, systemImage: list.wrappedValue.contains(value) ? "checkmark.circle.fill" : "circle")
            }.disabled(list.wrappedValue.count >= limit && !list.wrappedValue.contains(value))
        }
    }
}
