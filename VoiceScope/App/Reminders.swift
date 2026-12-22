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
        let snooze: Date?
    }
    func body(content: Content) -> some View {
        let state = StateKey(plan: model.coach.plan, pending: sessions.filter { $0.recordingState == "complete" && $0.kind == .video && $0.reviewCount < 3 }.count, trial: model.access.trialEnd, date: model.coach.today, snooze: model.coach.snoozeUntil)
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
                let scheduled = plan.days.contains(c.component(.weekday, from: day))
                let done = plan.dailyMinutes[day, default: 0] >= 60
                var messages = [(Int,String)]()
                if scheduled && !done {
                    messages.append((plan.minute, ReminderCopy.practice(tone: plan.tone, missed: missed, offset: offset)))
                    if ["Persistent","Unhinged"].contains(plan.tone) && plan.minute < 960 {
                        messages.append((1080, "One minute keeps your streak going."))
                    }
                    missed += 1
                }
                if let anchor = plan.reviewAnchor, state.pending > 0,
                   (c.dateComponents([.day], from: anchor, to: day).day ?? 0) % 7 == 1 {
                    messages.append((1020, "A recording is waiting for your notes."))
                }
                if let snooze = state.snooze, snooze > now, c.isDate(snooze, inSameDayAs: day), !done {
                    messages.removeAll { $0.0 <= c.component(.hour, from: snooze) * 60 + c.component(.minute, from: snooze) }
                    messages.append((c.component(.hour, from: snooze) * 60 + c.component(.minute, from: snooze), "Ready for your practice session?"))
                }
                if let end = state.trial, let alert = c.date(byAdding: .day, value: -2, to: end), c.isDate(alert, inSameDayAs: day) {
                    messages.append((720, "Your trial ends soon. Check your subscription in Settings."))
                }
                for (i, entry) in messages.reversed().prefix(2).enumerated() {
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

    static func next(_ plan: Plan, now: Date = Date(), calendar: Calendar = .current) -> Date? {
        guard !plan.vacation, plan.tone != "Silent" else { return nil }
        var hour = plan.minute / 60
        var minute = plan.minute % 60
        let quiet = plan.quietStart > plan.quietEnd ? hour >= plan.quietStart || hour < plan.quietEnd : hour >= plan.quietStart && hour < plan.quietEnd
        if quiet { hour = plan.quietEnd; minute = 0 }
        return calendar.nextDate(after: now, matching: DateComponents(hour: hour, minute: minute), matchingPolicy: .nextTime)
    }
}

struct ReviewCheck: View {
    let model: AppModel
    let video: RecordingSession
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { tick in
        let date = video.reminderDate.flatMap { $0 > tick.date ? $0 : nil }
        Button {
            busy = true
            Task {
                defer { busy = false }
                let previous = video.reminderDate
                do {
                    if date != nil {
                        video.reminderDate = nil
                        try model.context.save()
                        VideoAlert.cancel(video.id)
                    } else {
                        guard let when = VideoAlert.next(model.coach.plan) else {
                            error = "Turn off vacation mode or Silent in Settings first."
                            return
                        }
                        let center = UNUserNotificationCenter.current()
                        guard try await center.requestAuthorization(options: [.alert, .sound]) else {
                            error = "Allow Voicifier notifications in iPhone Settings."
                            return
                        }
                        let content = UNMutableNotificationContent()
                        content.title = "Voicifier"
                        content.body = "Your video is ready for guided review."
                        content.sound = .default
                        let trigger = UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year,.month,.day,.hour,.minute], from: when), repeats: false)
                        let id = video.id
                        try await center.add(UNNotificationRequest(identifier: id.uuidString, content: content, trigger: trigger))
                        guard video.modelContext != nil, video.reviewCount < 3 else { VideoAlert.cancel(id); return }
                        video.reminderDate = when
                        try model.context.save()
                    }
                } catch {
                    if date == nil { VideoAlert.cancel(video.id) }
                    video.reminderDate = previous
                    self.error = error.localizedDescription
                }
            }
        } label: {
            Label(date.map { "Review reminder · " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "Remind me to review", systemImage: date == nil ? "square" : "checkmark.square.fill")
                .font(.subheadline).frame(minHeight: 44)
        }.buttonStyle(.borderless).disabled(busy)
        .alert("Review reminder", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
        }
    }
}
