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

enum GoalCategory: String, CaseIterable {
    case professional = "Professional"
    case social = "Social confidence"
    case skills = "Speaking skills"
    case voice = "Voice development"

    var track: String {
        switch self {
        case .professional: "Professional"
        case .social: "Social"
        case .skills: "Core skills"
        case .voice: "Voice Lab"
        }
    }

    var options: [String] {
        switch self {
        case .professional: ["Speak with authority", "Communicate concisely", "Present ideas clearly"]
        case .social: ["Start conversations", "Tell engaging stories", "Build conversational confidence"]
        case .skills: ["Reduce filler words", "Organize my thoughts", "Improve pacing"]
        case .voice: ["Adjust my pitch", "Improve resonance", "Develop vocal expression"]
        }
    }

    static func category(for goal: String) -> Self? {
        switch goal {
        case "Executive presence", "Persuasion", "Concise explanations": return .professional
        case "Tell better stories", "Speak confidently": return .social
        case "Lower pitch", "Raise pitch", "Steady pitch", "Feminine voice", "Masculine voice",
             "Androgynous voice", "Resonance", "Greater volume", "Vocal variety": return .voice
        case "Fewer fillers", "Organize thoughts", "Slow down", "Speak clearly", "Intentional pauses", "Articulation": return .skills
        default: return allCases.first { $0.options.contains(goal) }
        }
    }
}

struct Plan: Codable, Equatable {
    static let goalLimit = 3
    static let contexts = ["Workplace", "Leadership", "Interviews", "Technical presentations", "Public speaking", "Conversations", "Dating", "Content creation", "Voice development", "Negotiation"]
    // Keep the primary goal first so existing plans retain their original priority.
    private(set) var goals = [String]()
    var primaryGoal: String? { goals.first }
    var primaryCategory: GoalCategory? { primaryGoal.flatMap(GoalCategory.category(for:)) }

    mutating func toggleGoal(_ goal: String) {
        if let index = goals.firstIndex(of: goal) {
            goals.remove(at: index)
        } else if goals.count < Self.goalLimit, GoalCategory.allCases.contains(where: { $0.options.contains(goal) }) {
            goals.append(goal)
        }
    }

    mutating func makePrimary(_ goal: String) {
        guard let index = goals.firstIndex(of: goal), index != 0 else { return }
        goals.insert(goals.remove(at: index), at: 0)
    }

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
    struct StreakReset: Codable, Equatable {
        let date: Date
        let seconds: Int
        let best: Int
    }
    var streakReset: StreakReset?
    var madeUpDays: Set<Date>?
    var dailyMinutes = [Date:Int]()
    var rest = Set<Date>()
    var protectedDays = Set<Date>()
    var reviewAnchor: Date?
    var completed = 0
    var revived = false

    func practiceSeconds(on day: Date, calendar c: Calendar = .current) -> Int {
        let total = dailyMinutes[c.startOfDay(for: day), default: 0]
        guard let reset = streakReset, c.isDate(reset.date, inSameDayAs: day) else { return total }
        return max(0, total - reset.seconds)
    }

    mutating func resetStreak(now: Date = Date(), calendar c: Calendar = .current) {
        streakReset = StreakReset(date: now, seconds: dailyMinutes[c.startOfDay(for: now), default: 0],
                                  best: stats(now: now, calendar: c).best)
    }

    func practiceDate(on day: Date, calendar c: Calendar = .current) -> Date? {
        let start = c.startOfDay(for: day)
        guard days.contains(c.component(.weekday, from: start)), !rest.contains(start),
              practiceSeconds(on: start, calendar: c) < 60,
              let date = c.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: start),
              date > (streakReset?.date ?? .distantPast), date >= (started ?? .distantPast) else { return nil }
        return date
    }

    // Carry only the latest missed session across days off. A real practice day settles it.
    func missedPractice(before now: Date, calendar c: Calendar = .current) -> Date? {
        guard started != nil, !vacation else { return nil }
        var day = c.startOfDay(for: now)
        let lowerBound = max(started ?? now, streakReset?.date ?? .distantPast)
        while day > lowerBound, let previous = c.date(byAdding: .day, value: -1, to: day) {
            day = previous
            if practiceSeconds(on: day, calendar: c) >= 60 || madeUpDays?.contains(day) == true { break }
            if let date = practiceDate(on: day, calendar: c) { return date }
        }
        return nil
    }

    func nextPractice(now: Date, calendar c: Calendar = .current) -> Date? {
        guard !vacation else { return nil }
        if practiceSeconds(on: now, calendar: c) < 60 {
            if let today = practiceDate(on: now, calendar: c), today <= now { return today }
            if let missed = missedPractice(before: now, calendar: c) { return missed }
        }
        for offset in 0...7 {
            if let day = c.date(byAdding: .day, value: offset, to: now),
               let date = practiceDate(on: day, calendar: c) { return date }
        }
        return nil
    }

    mutating func addPractice(seconds: Int, at date: Date, calendar c: Calendar = .current) {
        let day = c.startOfDay(for: date)
        let before = practiceSeconds(on: day, calendar: c)
        dailyMinutes[day, default: 0] += seconds
        if before < 60, before + seconds >= 60, let missed = missedPractice(before: date, calendar: c) {
            madeUpDays = (madeUpDays ?? []).union([c.startOfDay(for: missed)])
        }
    }

    func stats(now: Date = Date(), calendar c: Calendar = .current) -> Streak {
        let dates = Set(dailyMinutes.filter { $0.value >= 60 }.keys.map { c.startOfDay(for: $0) })
        let today = c.startOfDay(for: now)
        let first = min(dates.min() ?? today, c.startOfDay(for: started ?? now))
        var result = Streak()
        result.best = streakReset?.best ?? 0
        var day = first
        var weeklyCount = 0
        while day <= today {
            if let reset = streakReset, c.isDate(day, inSameDayAs: reset.date) {
                result.daily = 0
                result.commitment = 0
                result.weeks = 0
                result.missed = 0
                weeklyCount = 0
            }
            let practiced = practiceSeconds(on: day, calendar: c) >= 60
            let scheduled = days.contains(c.component(.weekday, from: day)) && !rest.contains(day) && !(vacation && day == today)
            if practiced {
                result.daily += 1
                result.best = max(result.best, result.daily)
                result.missed = 0
                weeklyCount += 1
                if scheduled { result.commitment += 1 }
            } else if day < today && madeUpDays?.contains(day) != true {
                result.daily = 0
                if scheduled && practiceDate(on: day, calendar: c) != nil {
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
        plan.addPractice(seconds: Int(session.duration.rounded()), at: session.createdAt)
        if flat && plan.practiceSeconds(on: day) >= 60 { plan.revived = true }
        plan.completed += 1
    }

    func clearHistory() {
        plan.dailyMinutes = [:]
        plan.completed = 0
        plan.revived = false
        plan.protectedDays = []
        plan.started = Date()
        plan.streakReset = nil
        plan.madeUpDays = nil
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
                    updated.practiceDate(on: day, calendar: c) != nil,
                    updated.madeUpDays?.contains(day) != true,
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
        let goal = plan.primaryGoal ?? "Speak clearly"
        let cue: String
        switch goal {
        case "Adjust my pitch", "Lower pitch", "Raise pitch", "Steady pitch": cue = "Try your personal range gently. Stop if it feels uncomfortable."
        case "Improve resonance", "Resonance": cue = "Hum gently, then keep that easy vibration as you begin speaking."
        case "Develop vocal expression", "Vocal variety": cue = "Emphasize one key word in each phrase."
        case "Speak with authority": cue = "Lead with your decision and finish with a clear next step."
        case "Present ideas clearly": cue = "Introduce one idea and show how it works with an example."
        case "Start conversations": cue = "Open with a shared detail and ask an open-ended question."
        case "Tell engaging stories", "Tell better stories": cue = "Set the scene, describe the turning point and share how it felt."
        case "Build conversational confidence": cue = "Share your view in one sentence, then pause for a response."
        case "Communicate concisely": cue = "Give your main point and one supporting detail, then stop."
        case "Improve pacing": cue = "Slow down on key words and pause between ideas."
        case "Greater volume": cue = "Keep your microphone distance steady and compare the level across phrases."
        case "Reduce filler words", "Fewer fillers", "Slow down", "Intentional pauses": cue = "Pause between ideas instead of filling the space."
        case "Organize my thoughts", "Organize thoughts", "Concise explanations": cue = "State your point, give a reason and example, then restate the point."
        default: cue = base.cue
        }
        return Exercise(category: track, title: base.title, minutes: plan.minutes,
                        prompt: base.prompt, cue: cue, framework: base.framework)
    }
}
