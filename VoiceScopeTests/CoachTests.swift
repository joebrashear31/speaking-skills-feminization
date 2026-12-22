import XCTest
@testable import VoiceScope

final class CoachTests: XCTestCase {
    let c = Calendar(identifier: .gregorian)
    func testReviewReminderRespectsQuietHours() throws {
        var plan = Plan()
        plan.minute = 22 * 60
        let now = try XCTUnwrap(c.date(from: DateComponents(year: 2026, month: 3, day: 1, hour: 10)))
        let next = try XCTUnwrap(VideoAlert.next(plan, now: now, calendar: c))
        XCTAssertEqual(c.component(.hour, from: next), 8)
        XCTAssertEqual(c.component(.day, from: next), 2)
        plan.vacation = true
        XCTAssertNil(VideoAlert.next(plan, now: now, calendar: c))
        plan.vacation = false
        plan.tone = "Silent"
        XCTAssertNil(VideoAlert.next(plan, now: now, calendar: c))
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
