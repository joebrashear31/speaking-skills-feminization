#if DEBUG
import SwiftUI
import UserNotifications

struct DeveloperTesting: View {
    let model: AppModel
    @State private var sandbox = Coach(preview: true)
    @State private var replay = false
    @State private var missed = 0
    @State private var practiced = 7
    @State private var revived = false
    @State private var tone = "Unhinged"
    @State private var feedback = ""
    @State private var sending = false
    private let testID = "developer.voicifier.sample"

    static func sample(missed: Int, practiced: Int, revived: Bool, now: Date = Date()) -> Plan {
        var plan = Plan()
        let c = Calendar.current
        let today = c.startOfDay(for: now)
        plan.days = Set(1...7)
        for offset in 1...practiced {
            if let date = c.date(byAdding: .day, value: -missed - offset, to: today) {
                plan.dailyMinutes[date] = 60
            }
        }
        plan.started = plan.dailyMinutes.keys.min()
        plan.completed = practiced
        if revived {
            plan.revived = plan.stats(now: now).battery == 0
            plan.dailyMinutes[today] = 60
            plan.completed += 1
        }
        return plan
    }

    private func update() {
        sandbox.plan = Self.sample(missed: missed, practiced: practiced, revived: revived)
    }

    var body: some View {
        @Bindable var access = model.access
        Form {
            Section("First launch") {
                Button("Replay onboarding") { replay = true }
                Text("Uses a temporary plan and 15-second calibration. Your settings, assessments and recordings stay intact.").font(.footnote)
            }
            Section("Vox & streak preview") {
                Stepper("Prior practice days · \(practiced)", value: $practiced, in: 1...100)
                Picker("Missed days", selection: $missed) {
                    ForEach([0,1,2,3,5,7,10,14], id: \.self) { days in
                        Text("\(days) days · \(Streak(missed: days).battery)%").tag(days)
                    }
                }
                HabitPanel(coach: sandbox, reviews: 0, pending: 0) { _ in revived = true }
                Button(revived ? "Undo simulated practice" : "Simulate one minute of practice") { revived.toggle() }
                Text("Sample history only. Every day is scheduled.").font(.caption)
            }
            Section("Test notification") {
                Picker("Message", selection: $tone) {
                    ForEach(["Professional","Supportive","Persistent","Unhinged","Review","Trial ending"], id: \.self) { Text($0) }
                }
                Text(message).font(.callout)
                Button("Send in 5 seconds") { Task { await send() } }.disabled(sending)
                Text("Leave the app to see the alert. This one test ignores quiet hours and vacation mode.").font(.caption)
                if !feedback.isEmpty { Text(feedback).font(.footnote) }
            }
            Section("Subscription simulation") {
                Picker("Access", selection: $access.simulation) {
                    ForEach(Membership.Simulation.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                Text(access.allowed ? "Recording unlocked" : "Recording locked")
                if access.simulation == .expired {
                    Button("Preview expired screen") { access.showing = true }
                }
                Text("Applies across the app until reset or relaunch. Normal uses your real subscription or free developer access. No transaction is created.").font(.caption)
            }
            Button("Reset testing overrides") {
                access.simulation = .normal
                missed = 0
                practiced = 7
                revived = false
                tone = "Unhinged"
                update()
                UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [testID])
                feedback = "Preview reset. Free developer access is unchanged."
            }.disabled(sending)
        }
        .navigationTitle("Developer testing").navigationBarTitleDisplayMode(.inline)
        .onAppear { update() }
        .onChange(of: missed) { _, _ in revived = false; update() }
        .onChange(of: practiced) { _, _ in update() }
        .onChange(of: revived) { _, _ in update() }
        .fullScreenCover(isPresented: $replay) { SetupPreview(model: model) }
    }

    private var message: String {
        switch tone {
        case "Review": "A recording is waiting for your notes."
        case "Trial ending": "Your trial ends soon. Check your subscription in Settings."
        case "Persistent": "One minute keeps your streak going."
        default: ReminderCopy.practice(tone: tone, missed: revived ? 0 : missed)
        }
    }

    private func send() async {
        sending = true
        defer { sending = false }
        let center = UNUserNotificationCenter.current()
        do {
            guard try await center.requestAuthorization(options: [.alert, .sound]) else {
                feedback = "Enable notifications for Voicifier in iPhone Settings."
                return
            }
            let content = UNMutableNotificationContent()
            content.title = "Voicifier · Test"
            content.body = message
            content.sound = .default
            try await center.add(UNNotificationRequest(identifier: testID, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)))
            feedback = "Scheduled. Go to the Home Screen now."
        } catch { feedback = error.localizedDescription }
    }
}

private struct SetupPreview: View {
    let model: AppModel
    @State private var coach = Coach(preview: true)
    var body: some View { Setup(model: model, coach: coach) }
}
#endif
