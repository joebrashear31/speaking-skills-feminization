import XCTest
@testable import VoiceScope

final class CoachTests: XCTestCase {
    func testPracticeScheduleAndStreakMakeup() throws {
        var plan = Plan()
        let monday = try XCTUnwrap(c.date(from: DateComponents(year: 2026, month: 3, day: 2)))
        plan.started = monday
        let tuesday = try XCTUnwrap(c.date(byAdding: .day, value: 1, to: monday))
        let wednesday = try XCTUnwrap(c.date(byAdding: .day, value: 2, to: monday))
        let due = tuesday.addingTimeInterval(8 * 3600)
        plan.addPractice(seconds: 60, at: monday, calendar: c)
        XCTAssertEqual(plan.nextPractice(now: monday, calendar: c), due)
        XCTAssertEqual(plan.nextPractice(now: due.addingTimeInterval(60), calendar: c), due)
        XCTAssertEqual(plan.nextPractice(now: wednesday, calendar: c), due)
        plan.addPractice(seconds: 59, at: wednesday, calendar: c)
        XCTAssertEqual(plan.stats(now: wednesday, calendar: c).daily, 0)
        plan.addPractice(seconds: 1, at: wednesday, calendar: c)
        let stats = plan.stats(now: wednesday, calendar: c)
        XCTAssertEqual(stats.daily, 2)
        XCTAssertEqual(stats.commitment, 2)
        XCTAssertEqual(stats.count, 2)
        XCTAssertNil(plan.dailyMinutes[tuesday])
        XCTAssertTrue(try XCTUnwrap(plan.nextPractice(now: wednesday, calendar: c)) > wednesday.addingTimeInterval(86400))
        plan.resetStreak(now: wednesday.addingTimeInterval(36000), calendar: c)
        plan = try JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(plan))
        XCTAssertEqual(plan.stats(now: wednesday, calendar: c).daily, 0)
        XCTAssertEqual(plan.stats(now: wednesday, calendar: c).best, 2)
        XCTAssertEqual(plan.stats(now: wednesday, calendar: c).count, 2)
        plan.addPractice(seconds: 60, at: wednesday.addingTimeInterval(40000), calendar: c)
        XCTAssertEqual(plan.stats(now: wednesday, calendar: c).daily, 1)
    }

    func testWeeklyOverdueResetAndVacation() throws {
        var plan = Plan()
        plan.days = [2]
        let monday = try XCTUnwrap(c.date(from: DateComponents(year: 2026, month: 3, day: 2)))
        plan.started = monday
        let tuesday = try XCTUnwrap(c.date(byAdding: .day, value: 1, to: monday))
        XCTAssertEqual(plan.nextPractice(now: tuesday, calendar: c), monday.addingTimeInterval(28800))
        plan.resetStreak(now: tuesday, calendar: c)
        let next = try XCTUnwrap(c.date(byAdding: .day, value: 7, to: monday))
        XCTAssertEqual(plan.nextPractice(now: tuesday, calendar: c), next.addingTimeInterval(28800))
        plan.vacation = true
        XCTAssertNil(plan.nextPractice(now: tuesday, calendar: c))
    }

    func testGoalsAcrossCategoriesAndPrimaryPersistence() throws {
        XCTAssertEqual(GoalCategory.allCases.count, 4)
        XCTAssertTrue(GoalCategory.allCases.allSatisfy { $0.options.count == 3 })
        XCTAssertEqual(Set(GoalCategory.allCases.flatMap(\.options)).count, 12)
        var plan = Plan()
        for category in GoalCategory.allCases { plan.toggleGoal(category.options[0]) }
        XCTAssertEqual(plan.goals, ["Speak with authority", "Start conversations", "Reduce filler words"])
        plan.makePrimary("Adjust my pitch")
        XCTAssertEqual(plan.primaryGoal, "Speak with authority")
        plan.makePrimary("Start conversations")
        let saved = try JSONEncoder().encode(plan)
        plan = try JSONDecoder().decode(Plan.self, from: saved)
        XCTAssertEqual(plan.primaryGoal, "Start conversations")
        XCTAssertEqual(plan.primaryCategory?.track, "Social")
        plan.toggleGoal("Start conversations")
        XCTAssertEqual(plan.primaryGoal, "Speak with authority")
        plan.toggleGoal("Adjust my pitch")
        plan.makePrimary("Adjust my pitch")
        XCTAssertEqual(plan.primaryCategory?.track, "Voice Lab")
    }

    @MainActor func testPrimaryGuidesPracticeAcrossDays() {
        let coach = Coach(preview: true)
        coach.plan.toggleGoal("Improve pacing")
        coach.plan.toggleGoal("Reduce filler words")
        coach.plan.dailyMinutes[coach.today] = 60
        XCTAssertTrue(coach.recommendation(track: "Core skills").cue.contains("Slow down"))
        coach.plan.makePrimary("Reduce filler words")
        XCTAssertTrue(coach.recommendation(track: "Core skills").cue.contains("filling the space"))
    }

    let c = Calendar(identifier: .gregorian)
    func testReviewReminderRespectsQuietHours() throws {
        var plan = Plan()
        plan.minute = 22 * 60
        let now = try XCTUnwrap(c.date(from: DateComponents(year: 2026, month: 3, day: 1, hour: 10)))
        let tomorrow = try XCTUnwrap(VideoAlert.tomorrow(plan, now: now, calendar: c))
        XCTAssertEqual(c.component(.day, from: tomorrow), 2)
        XCTAssertEqual(c.component(.hour, from: tomorrow), 22)
        let requested = now.addingTimeInterval(12 * 3600)
        let next = try XCTUnwrap(VideoAlert.allowedDate(requested, plan: plan, now: now, calendar: c))
        XCTAssertEqual(VideoAlert.allowedDate(now.addingTimeInterval(1800), plan: plan, now: now, calendar: c), now.addingTimeInterval(1800))
        XCTAssertNil(VideoAlert.allowedDate(now, plan: plan, now: now, calendar: c))
        XCTAssertEqual(c.component(.hour, from: next), 8)
        XCTAssertEqual(c.component(.day, from: next), 2)
        plan.vacation = true
        XCTAssertNil(VideoAlert.allowedDate(requested, plan: plan, now: now, calendar: c))
        plan.vacation = false
        plan.tone = "Silent"
        XCTAssertNil(VideoAlert.allowedDate(requested, plan: plan, now: now, calendar: c))
    }

    func testRestAndFreezes() {
        var p = Plan()
        let friday = c.date(from: DateComponents(year: 2026, month: 1, day: 2))!
        let monday = c.date(byAdding: .day, value: 3, to: friday)!
        let tuesday = c.date(byAdding: .day, value: 4, to: friday)!
        p.dailyMinutes[friday] = 60
        XCTAssertEqual(p.stats(now: monday, calendar: c).battery, 100)
        XCTAssertEqual(p.stats(now: monday, calendar: c).daily, 0)
        XCTAssertEqual(p.stats(now: tuesday, calendar: c).commitment, 0)
        p.protectedDays.insert(monday)
        XCTAssertEqual(p.stats(now: tuesday, calendar: c).commitment, 1)
    }

    func testRevivalAndRepeatSessions() {
        var p = Plan()
        p.days = Set(1...7)
        let now = c.startOfDay(for: Date())
        p.started = c.date(byAdding: .day, value: -14, to: now)
        p.dailyMinutes[now] = 59
        XCTAssertEqual(p.stats(now: now, calendar: c).battery, 0)
        p.dailyMinutes[now] = 120
        let stats = p.stats(now: now, calendar: c)
        XCTAssertEqual(stats.daily, 1)
        XCTAssertEqual(stats.count, 1)
        XCTAssertEqual(stats.battery, 100)
    }

    #if DEBUG
    @MainActor func testPreviewIsolationAndBattery() {
        let saved = UserDefaults.standard.data(forKey: "plan.v1")
        let coach = Coach(preview: true)
        for (missed, charge) in [(0,100),(1,85),(2,70),(3,55),(5,35),(7,15),(10,5),(14,0)] {
            coach.plan = DeveloperTesting.sample(missed: missed, practiced: 7, revived: false)
            XCTAssertEqual(coach.plan.stats().battery, charge)
        }
        coach.plan = DeveloperTesting.sample(missed: 14, practiced: 7, revived: true)
        XCTAssertTrue(coach.plan.revived)
        XCTAssertEqual(coach.plan.stats().battery, 100)
        XCTAssertEqual(saved, UserDefaults.standard.data(forKey: "plan.v1"))
    }

    @MainActor func testExpiryOverridesWithoutPurchasing() {
        let access = Membership()
        access.subscribed = true
        access.simulation = .expired
        XCTAssertFalse(access.allowed)
        XCTAssertTrue(access.subscribed)
        access.simulation = .normal
        XCTAssertTrue(access.allowed)
    }
    #endif

    @MainActor func testDeveloperAccess() {
        #if DEBUG
        let access = Membership()
        let initial = access.testing
        defer { access.testing = initial }
        access.testing = false
        XCTAssertFalse(access.allowed)
        access.testing = true
        XCTAssertTrue(access.allowed)
        XCTAssertFalse(access.subscribed)
        #endif
    }
}
