import SwiftUI
import UserNotifications
import SwiftData

struct ReminderSettings: View {
    @Bindable var coach: Coach
    var body: some View {
        Picker("Personality", selection: $coach.plan.tone) {
            ForEach(["Professional","Supportive","Persistent","Unhinged","Silent"], id: \.self) { Text($0) }
        }
        DatePicker("Practice time", selection: Binding(get: {
            Calendar.current.date(bySettingHour: coach.plan.minute / 60, minute: coach.plan.minute % 60, second: 0, of: Date()) ?? Date()
        }, set: { date in
            coach.plan.minute = Calendar.current.component(.hour, from: date) * 60 + Calendar.current.component(.minute, from: date)
        }), displayedComponents: .hourAndMinute)
        Stepper("Quiet from \(coach.plan.quietStart):00", value: $coach.plan.quietStart, in: 0...23)
        Stepper("Until \(coach.plan.quietEnd):00", value: $coach.plan.quietEnd, in: 0...23)
        Toggle("Practice and review reminders", isOn: Binding(get: { coach.plan.reminders }, set: { enabled in
            if coach.preview { coach.plan.reminders = enabled; return }
            if !enabled { coach.plan.reminders = false; return }
            Task {
                let allowed = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
                coach.plan.reminders = allowed
                coach.notice = allowed ? "" : "Allow notifications in iPhone Settings to receive reminders."
            }
        }))
        if !coach.notice.isEmpty { Text(coach.notice) }
        Text("Reminders use your schedule. Vacation mode and Silent pause all alerts. No voice goals appear on the lock screen.")
    }
}

struct ReminderSync: ViewModifier {
    let model: AppModel
    @Query private var sessions: [RecordingSession]
    struct StateKey: Equatable {
        let plan: Plan
        let pending: Int
        let trial: Date?
        let date: Date
    }
    func body(content: Content) -> some View {
        let state = StateKey(plan: model.coach.plan, pending: sessions.filter { $0.needsReview }.count, trial: model.access.trialEnd, date: model.coach.today)
        content.task(id: state) {
            let center = UNUserNotificationCenter.current()
            let plan = state.plan
            let pending = await center.pendingNotificationRequests()
            guard !Task.isCancelled else { return }
            center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix("vox.") })
            if plan.vacation || plan.tone == "Silent" {
                for session in sessions where session.reminderDate != nil {
                    VideoAlert.cancel(session.id)
                    session.reminderDate = nil
                }
            }
            guard plan.reminders, !plan.vacation, plan.tone != "Silent" else { return }
            let c = Calendar.current
            let now = Date()
            var missed = plan.stats().missed
            for offset in 0..<28 {
                guard let day = c.date(byAdding: .day, value: offset, to: c.startOfDay(for: now)) else { continue }
                var messages = [(Int,String)]()
                if plan.practiceDate(on: day, calendar: c) != nil {
                    if ["Persistent","Unhinged"].contains(plan.tone) && plan.minute < 960 {
                        messages.append((1080, "One minute keeps your streak going."))
                    }
                }
                if let anchor = plan.reviewAnchor, state.pending > 0,
                   (c.dateComponents([.day], from: anchor, to: day).day ?? 0) % 7 == 1 {
                    messages.append((1020, "A recording is waiting for your notes."))
                }
                if let end = state.trial, let alert = c.date(byAdding: .day, value: -2, to: end), c.isDate(alert, inSameDayAs: day) {
                    messages.append((720, "Your trial ends soon. Check your subscription in Settings."))
                }
                if let practice = plan.practiceDate(on: day, calendar: c) {
                    if practice > now {
                        messages.append((plan.minute, ReminderCopy.practice(tone: plan.tone, missed: missed, offset: offset)))
                    }
                    missed += 1
                }
                var i = 0
                for entry in messages.reversed() {
                    if i == 2 { break }
                    let hour = entry.0 / 60
                    let quiet = plan.quietStart > plan.quietEnd ? hour >= plan.quietStart || hour < plan.quietEnd : hour >= plan.quietStart && hour < plan.quietEnd
                    guard !quiet, let date = c.date(bySettingHour: hour, minute: entry.0 % 60, second: 0, of: day), date > now else { continue }
                    guard !Task.isCancelled else { return }
                    let message = UNMutableNotificationContent()
                    message.title = "Voicifier"
                    message.body = entry.1
                    message.sound = .default
                    let trigger = UNCalendarNotificationTrigger(dateMatching: c.dateComponents([.year,.month,.day,.hour,.minute], from: date), repeats: false)
                    do { try await center.add(UNNotificationRequest(identifier: "vox.\(offset).\(i)", content: message, trigger: trigger)) }
                    catch { model.coach.notice = error.localizedDescription }
                    i += 1
                }
            }
        }
    }
}

enum ReminderCopy {
    static func practice(tone: String, missed: Int, offset: Int = 0) -> String {
        let playful = ["Your microphone misses you.", "I’ve loosened my tie. Things are getting serious.", "Vox is running on coffee.", "Battery critical. Please say literally anything.", "Vox.exe has stopped responding."]
        switch tone {
        case "Unhinged": return playful[missed >= 14 ? 4 : missed >= 10 ? 3 : missed >= 5 ? 2 : missed >= 3 ? 1 : 0]
        case "Professional": return "Your practice session is scheduled for now."
        default: return offset.isMultiple(of: 2) ? "Take a minute for your voice today." : "Ready for a quick practice?"
        }
    }
}

enum VideoAlert {
    static func cancel(_ id: UUID) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id.uuidString])
        center.removeDeliveredNotifications(withIdentifiers: [id.uuidString])
    }

    static func allowedDate(_ requested: Date, plan: Plan, now: Date = Date(), calendar: Calendar = .current) -> Date? {
        guard requested > now, !plan.vacation, plan.tone != "Silent" else { return nil }
        let hour = calendar.component(.hour, from: requested)
        let quiet = plan.quietStart > plan.quietEnd
            ? hour >= plan.quietStart || hour < plan.quietEnd
            : hour >= plan.quietStart && hour < plan.quietEnd
        guard quiet else { return requested }
        return calendar.nextDate(after: requested, matching: DateComponents(hour: plan.quietEnd, minute: 0, second: 0), matchingPolicy: .nextTime)
    }

    static func tomorrow(_ plan: Plan, now: Date = Date(), calendar: Calendar = .current) -> Date? {
        guard let day = calendar.date(byAdding: .day, value: 1, to: now) else { return nil }
        return calendar.date(bySettingHour: plan.minute / 60, minute: plan.minute % 60, second: 0, of: day)
    }
}

struct ReviewSchedule: View {
    let model: AppModel
    let video: RecordingSession
    var onScheduled: (() -> Void)? = nil
    @State private var showing = false
    @State private var didSchedule = false

    var body: some View {
        TimelineView(.everyMinute) { tick in
            let active = video.reminderDate.flatMap { $0 > tick.date ? $0 : nil }
            Button { showing = true } label: {
                Label(active.map { "Review scheduled · " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "Schedule review for later",
                      systemImage: active == nil ? "calendar.badge.plus" : "bell.fill")
                    .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }.buttonStyle(.borderless)
        }
        .sheet(isPresented: $showing, onDismiss: {
            if didSchedule { didSchedule = false; onScheduled?() }
        }) {
            ReviewTimePicker(model: model, video: video) {
                didSchedule = true
                showing = false
            }
        }
    }
}

private struct ReviewTimePicker: View {
    let model: AppModel
    let video: RecordingSession
    let scheduled: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var custom = Date().addingTimeInterval(3600)
    @State private var busy = false
    @State private var error: String?
    @State private var adjusted: Date?
    private var plan: Plan { model.coach.plan }

    var body: some View {
        NavigationStack {
            Form {
                Section("Remind me") {
                    Button("In 30 minutes") { request(Date().addingTimeInterval(1800)) }
                    Button("In 1 hour") { request(Date().addingTimeInterval(3600)) }
                    if let tomorrow = VideoAlert.tomorrow(plan) {
                        Button("Tomorrow at \(tomorrow.formatted(date: .omitted, time: .shortened))") { request(tomorrow) }
                    }
                }
                Section("Specific time") {
                    DatePicker("Date and time", selection: $custom, in: Date()...)
                    Button("Schedule review") { request(custom) }
                }
                if let current = video.reminderDate, current > Date() {
                    Section {
                        Text("Scheduled for \(current.formatted(date: .abbreviated, time: .shortened))")
                        Button("Remove reminder", role: .destructive) {
                            video.reminderDate = nil
                            do {
                                try model.context.save()
                                VideoAlert.cancel(video.id)
                                dismiss()
                            } catch {
                                video.reminderDate = current
                                self.error = error.localizedDescription
                            }
                        }
                    }
                }
                if busy { ProgressView("Scheduling…") }
                if let error { Text(error).foregroundStyle(.secondary) }
            }
            .disabled(busy)
            .navigationTitle("Review later").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(busy) } }
            .interactiveDismissDisabled(busy)
            .confirmationDialog("That time falls in quiet hours.", isPresented: Binding(get: { adjusted != nil }, set: { if !$0 { adjusted = nil } }), titleVisibility: .visible, presenting: adjusted) { date in
                Button("Schedule for \(date.formatted(date: .abbreviated, time: .shortened))") { schedule(date) }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private func request(_ date: Date) {
        error = nil
        guard date > Date() else { error = "Choose a future time."; return }
        guard let allowed = VideoAlert.allowedDate(date, plan: plan) else {
            error = "Turn off vacation mode or Silent in Settings first."
            return
        }
        if allowed != date { adjusted = allowed } else { schedule(date) }
    }

    private func schedule(_ date: Date) {
        busy = true
        Task { @MainActor in
            defer { busy = false }
            let center = UNUserNotificationCenter.current()
            let id = video.id
            let previous = video.reminderDate
            do {
                guard try await center.requestAuthorization(options: [.alert, .sound]) else {
                    error = "Allow Voicifier notifications in iPhone Settings."
                    return
                }
                guard video.modelContext != nil, video.needsReview,
                      VideoAlert.allowedDate(date, plan: plan) == date else {
                    error = "This review time is no longer available."
                    return
                }
                let content = UNMutableNotificationContent()
                content.title = "Voicifier"
                content.body = "Your video is ready for guided review."
                content.sound = .default
                let parts = Calendar.current.dateComponents([.year,.month,.day,.hour,.minute,.second], from: date)
                let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
                video.reminderDate = date
                try model.context.save()
                try await center.add(UNNotificationRequest(identifier: id.uuidString, content: content, trigger: trigger))
                guard video.modelContext != nil, video.needsReview, video.reminderDate == date else {
                    VideoAlert.cancel(id)
                    return
                }
                scheduled()
            } catch {
                if video.modelContext != nil, video.reminderDate == date {
                    video.reminderDate = previous
                    try? model.context.save()
                }
                self.error = error.localizedDescription
            }
        }
    }
}
