import Foundation
import SwiftUI
import VoiceScopeCore

struct Baseline: Codable {
    var date = Date()
    var pitch: Double?
    var noise: Double?
    var level: Double?
    var pause: Double?
    var confidence = 5
    var comfort = 5
}

struct Plan: Codable, Equatable {
    static let goals = ["Speak confidently", "Lower pitch", "Raise pitch", "Steady pitch", "Greater volume", "Fewer fillers", "Organize thoughts", "Slow down", "Speak clearly", "Vocal variety", "Intentional pauses", "Tell better stories", "Concise explanations", "Executive presence", "Feminine voice", "Masculine voice", "Androgynous voice", "Resonance", "Articulation", "Persuasion"]
    static let contexts = ["Workplace", "Leadership", "Interviews", "Technical presentations", "Public speaking", "Conversations", "Dating", "Content creation", "Voice development", "Negotiation"]
    var goals = [String]()
    var contexts = [String]()
    var days = Set(2...6)
    var minutes = 5
    var reviews = 3
    var tone = "Supportive"
    var style = "Balanced"
    var reminders = false
    var minute = 480
    var quietStart = 21
    var quietEnd = 8
    var vacation = false
    var freezes = true
    var accessory = "Tie"
    var started: Date?
    var dailyMinutes = [Date:Int]()
    var rest = Set<Date>()
    var protectedDays = Set<Date>()
    var reviewAnchor: Date?
    var completed = 0
    var revived = false

    func stats(now: Date = Date(), calendar c: Calendar = .current) -> Streak {
        let dates = Set(dailyMinutes.filter { $0.value >= 60 }.keys.map { c.startOfDay(for: $0) })
        let today = c.startOfDay(for: now)
        let first = min(dates.min() ?? today, c.startOfDay(for: started ?? now))
        var result = Streak()
        var day = first
        var weeklyCount = 0
        while day <= today {
            let practiced = dates.contains(day)
            let scheduled = days.contains(c.component(.weekday, from: day)) && !rest.contains(day) && !(vacation && day == today)
            if practiced {
                result.daily += 1
                result.best = max(result.best, result.daily)
                result.missed = 0
                weeklyCount += 1
                if scheduled { result.commitment += 1 }
            } else if day < today {
                result.daily = 0
                if scheduled {
                    result.missed += 1
                    if !protectedDays.contains(day) { result.commitment = 0 }
                }
            }
            guard let next = c.date(byAdding: .day, value: 1, to: day), next > day else { break }
            if !c.isDate(day, equalTo: next, toGranularity: .weekOfYear) || day == today {
                if weeklyCount >= days.count { result.weeks += 1 }
                else if day < today { result.weeks = 0 }
                weeklyCount = 0
            }
            day = next
        }
        result.count = dates.count
        return result
    }
}

struct Streak {
    var daily = 0, commitment = 0, weeks = 0, best = 0, missed = 0, count = 0
    var battery: Int {
        switch missed {
        case 0: 100
        case 1: 85
        case 2: 70
        case 3...4: 55
        case 5...6: 35
        case 7...9: 15
        case 10...13: 5
        default: 0
        }
    }
}

@MainActor @Observable
final class Coach {
    var plan = Plan() { didSet { save(plan, "plan.v1") } }
    var baselines = [Baseline]() { didSet { save(baselines, "baselines.v1") } }
    var setup = false
    var calibrating = false
    var snoozeUntil: Date?
    var notice = ""
    var today = Date()
    private var defaults: UserDefaults { .standard }
    let preview: Bool
    var previewTrack = "Professional"
    init(preview: Bool = false) {
        self.preview = preview
        if preview { return }
        if let data = UserDefaults.standard.data(forKey: "plan.v1"), let saved = try? JSONDecoder().decode(Plan.self, from: data) { plan = saved }
        if let data = UserDefaults.standard.data(forKey: "baselines.v1"), let saved = try? JSONDecoder().decode([Baseline].self, from: data) { baselines = saved }
        setup = plan.started == nil
    }

    private func save<T: Encodable>(_ item: T, _ key: String) {
        guard !preview else { return }
        if let data = try? JSONEncoder().encode(item) { defaults.set(data, forKey: key) }
    }

    func record(_ session: RecordingSession) {
        let day = Calendar.current.startOfDay(for: session.createdAt)
        let flat = plan.stats().battery == 0
        plan.dailyMinutes[day, default: 0] += Int(session.duration.rounded())
        snoozeUntil = nil
        if flat && plan.dailyMinutes[day, default: 0] >= 60 { plan.revived = true }
        plan.completed += 1
    }

    func clearHistory() {
        plan.dailyMinutes = [:]
        plan.completed = 0
        plan.revived = false
        plan.protectedDays = []
        plan.started = Date()
        baselines = []
    }

    func reconcileDays() {
        today = Date()
        let c = Calendar.current
        let now = c.startOfDay(for: today)
        var day = c.startOfDay(for: defaults.object(forKey: "scheduleCheck") as? Date ?? now)
        var updated = plan
        if updated.reviewAnchor == nil { updated.reviewAnchor = now }
        while day < now {
            if updated.vacation { updated.rest.insert(day) }
            else if updated.freezes, updated.days.contains(c.component(.weekday, from: day)),
                    updated.dailyMinutes[day, default: 0] < 60,
                    updated.protectedDays.filter({ c.isDate($0, equalTo: day, toGranularity: .month) }).count < 2 {
                updated.protectedDays.insert(day)
            }
            day = c.date(byAdding: .day, value: 1, to: day) ?? now
        }
        if updated != plan { plan = updated }
        defaults.set(now, forKey: "scheduleCheck")
    }

    var programDay: Int { min(30, plan.stats(now: today).count + 1) }
    var phase: String {
        switch programDay {
        case 1...7: "Awareness"
        case 8...14: "Control"
        case 15...21: "Expression"
        case 22...29: "Application"
        default: "Reassessment"
        }
    }
    func recommendation(track: String) -> Exercise {
        let day = programDay
        let choices = Exercise.all.filter { $0.category == track }
        let base = choices.isEmpty ? Exercise.update : choices[(day - 1) % choices.count]
        let goal = plan.goals.isEmpty ? "Speak clearly" : plan.goals[(day - 1) % plan.goals.count]
        let scene = plan.contexts.isEmpty ? "Everyday conversation" : plan.contexts[(day - 1) % plan.contexts.count]
        let cue: String
        switch goal {
        case "Lower pitch", "Raise pitch", "Steady pitch": cue = "Try your personal range gently. Stop if it feels uncomfortable."
        case "Greater volume": cue = "Keep your microphone distance steady and compare the level across phrases."
        case "Fewer fillers", "Slow down", "Intentional pauses": cue = "Pause between ideas instead of filling the space."
        case "Organize thoughts", "Concise explanations": cue = "State your point, give a reason and example, then restate the point."
        default: cue = base.cue
        }
        let stages = ["Listen back for one pattern.", "Repeat your first line more deliberately.", "Change emphasis on a key word.", "Address a specific listener.", "Compare with your first take."]
        return Exercise(category: track, title: base.title, minutes: plan.minutes,
                        prompt: "\(scene) · \(goal). \(base.prompt) \(stages[day == 30 ? 4 : min(3, (day - 1) / 7)])", cue: cue)
    }
}
