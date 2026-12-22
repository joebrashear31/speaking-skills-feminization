import SwiftUI
import StoreKit

struct Setup: View {
    let model: AppModel
    @Bindable var coach: Coach
    @Environment(\.accessibilityReduceMotion) private var reduced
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
        let focus = coach.plan.goals + coach.plan.contexts
        model.selectedFocus = focus.isEmpty ? "Speak clearly" : focus.joined(separator: ", ")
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
                            DancingVox()
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Color.clear)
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
                        PracticeGoals(plan: $coach.plan)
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
                        if let primary = coach.plan.primaryGoal {
                            Label("Primary · \(primary)", systemImage: "star.fill").font(.headline)
                            ForEach(coach.plan.goals.dropFirst(), id: \.self) { Text($0) }
                        }
                        Text("\(coach.plan.minutes) minutes on \(coach.plan.days.count) days each week")
                        Picker("Training track", selection: Binding(get: { track }, set: { track = $0 })) {
                            ForEach(TrainingLibrary.categories, id: \.self) { Text($0) }
                        }
                        ForEach(["Week 1 · Awareness", "Week 2 · Control", "Week 3 · Expression", "Week 4 · Application", "Day 30 · Recalibrate"], id: \.self) { Text($0) }
                        Text(coach.recommendation(track: track).prompt)
                    }
                }
                .id(page)
                .transition(reduced ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                .animation(reduced ? nil : .spring(duration: 0.36), value: page)
                HStack {
                    if page > 0 { Button("Back") { page -= 1 } }
                    Spacer()
                    Button(page == 7 ? (coach.preview ? "Finish preview" : "Save my plan") : page == 0 ? "Build my plan" : "Continue") {
                        if page == 7 {
                            finish()
                        } else {
                            page += 1
                        }
                    }.buttonStyle(.borderedProminent).controlSize(.large).disabled(page == 1 && coach.plan.goals.isEmpty)
                }.padding()
            }.animation(reduced ? nil : .spring(duration: 0.38), value: page)
            .sensoryFeedback(.selection, trigger: page)
            .sensoryFeedback(.selection, trigger: coach.plan.goals)
            .onChange(of: coach.plan.primaryGoal) {
                if let category = coach.plan.primaryCategory { track = category.track }
            }
            .navigationTitle(titles[page]).navigationBarTitleDisplayMode(.inline)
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

private struct PracticeGoals: View {
    @Binding var plan: Plan
    @State private var category: GoalCategory
    @Environment(\.dynamicTypeSize) private var typeSize

    init(plan: Binding<Plan>) {
        _plan = plan
        _category = State(initialValue: plan.wrappedValue.primaryCategory ?? .professional)
    }

    var body: some View {
        Section {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: typeSize.isAccessibilitySize ? 1 : 2)) {
                ForEach(GoalCategory.allCases, id: \.self) { tab in
                    Button { category = tab } label: {
                        Text(tab.rawValue).font(.subheadline.weight(.semibold))
                            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .foregroundStyle(category == tab ? Color.white : Color.primary)
                            .background(category == tab ? Theme.navy : Color.secondary.opacity(0.1),
                                        in: RoundedRectangle(cornerRadius: 12))
                    }.buttonStyle(.plain)
                        .accessibilityAddTraits(category == tab ? .isSelected : [])
                }
            }
            ForEach(category.options, id: \.self) { goal in
                let selected = plan.goals.contains(goal)
                Button { plan.toggleGoal(goal) } label: {
                    Label(goal, systemImage: selected ? "checkmark.circle.fill" : "circle")
                }
                .disabled(!selected && plan.goals.count >= Plan.goalLimit)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        } header: {
            Text("\(plan.goals.count) of \(Plan.goalLimit) selected")
        } footer: {
            Text(plan.goals.count >= Plan.goalLimit ? "Remove a goal to choose another." : "Choose from any category. Your first pick becomes primary.")
        }

        if !plan.goals.isEmpty {
            Section {
                ForEach(plan.goals, id: \.self) { goal in
                    let primary = plan.primaryGoal == goal
                    HStack {
                        Button { plan.makePrimary(goal) } label: {
                            Label(goal, systemImage: primary ? "star.fill" : "star")
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel(primary ? "Primary goal, \(goal)" : "Make \(goal) primary")
                        .accessibilityAddTraits(primary ? .isSelected : [])
                        Button { plan.toggleGoal(goal) } label: {
                            Image(systemName: "xmark.circle").frame(width: 44, height: 44)
                        }.accessibilityLabel("Remove \(goal)")
                    }.buttonStyle(.borderless)
                }
            } header: {
                Text("Your goals")
            } footer: {
                Text("Tap a star to choose the primary goal that guides your practice.")
            }
        }
    }
}

private struct DancingVox: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var beat = false
    @State private var cheers = 0
    var body: some View {
        VStack(spacing: 18) {
            Button {
                cheers += 1
            } label: {
                ZStack {
                    Circle().fill(Theme.trace.opacity(0.13)).frame(width: 194, height: 194)
                    ForEach(0..<2, id: \.self) { side in
                        let left = side == 0
                        Image(systemName: cheers.isMultiple(of: 2) ? "music.note" : "star.fill")
                            .font(.title2).foregroundStyle(Theme.trace)
                            .offset(x: left ? -101 : 101, y: reduced ? -35 : (beat == left ? -46 : 6))
                    }
                    Vox(battery: 100, accessory: cheers.isMultiple(of: 2) ? "Tie" : "Medal")
                        .scaleEffect(1.42)
                        .rotationEffect(.degrees(reduced ? 0 : (beat ? 12 : -12)))
                        .offset(y: reduced ? 0 : (beat ? -10 : 8))
                }.frame(maxWidth: .infinity).padding(.top, 14)
            }.buttonStyle(.plain).accessibilityLabel("Dance with Vox").sensoryFeedback(.success, trigger: cheers)
            Text(["Hey, I’m Vox!", "You’ve got rhythm!", "One more beat?"][cheers % 3])
                .font(.largeTitle.bold()).multilineTextAlignment(.center)
            Text("Tap me for a little dance. Then let’s find your speaking goals.")
                .multilineTextAlignment(.center).foregroundStyle(Theme.trace)
            Label("Your recordings stay on this iPhone", systemImage: "lock.fill").font(.footnote)
        }.padding(20).foregroundStyle(.white).background(Theme.navy, in: RoundedRectangle(cornerRadius: 28))
        .onAppear {
            if !reduced { withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) { beat = true } }
        }
    }
}
