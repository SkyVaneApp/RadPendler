import CoreLocation
import XCTest
@testable import RadPendler

/// **Grenzen der Hinweise** (30.11.2026): was zurück in die App holen soll, darf
/// nicht nerven. Funktionshinweise frühestens am dritten Tag, höchstens alle drei
/// Tage, jeder nur einmal; Pendel-Mitteilung höchstens einmal am Tag, nur werktags,
/// nur bei Regen; Erinnerung ans Einrichten genau einmal.
final class NudgeRulesTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }()

    /// Montag, 30.11.2026, zur angegebenen Uhrzeit.
    private func monday(_ h: Int, _ m: Int = 0, plusDays d: Int = 0) -> Date {
        let base = calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: h, minute: m))!
        return calendar.date(byAdding: .day, value: d, to: base)!
    }

    private let all = Set(FeatureHint.allCases)

    // MARK: Funktionshinweise

    func testNoHintInTheFirstTwoDays() {
        var s = FeatureHints.step(FeatureHintState(), eligible: all, now: monday(8))
        XCTAssertNil(s.current)
        s = FeatureHints.step(s, eligible: all, now: monday(20, plusDays: 1))
        XCTAssertNil(s.current)
        s = FeatureHints.step(s, eligible: all, now: monday(8, plusDays: 2))
        XCTAssertNotNil(s.current)
    }

    func testAtMostOneHintEveryThreeDays() {
        var s = FeatureHints.step(FeatureHintState(), eligible: all, now: monday(8))
        s = FeatureHints.step(s, eligible: all, now: monday(8, plusDays: 2))
        let first = s.current
        XCTAssertNotNil(first)
        s = FeatureHints.close(s)
        for hours in stride(from: 1, to: 72, by: 5) {
            s = FeatureHints.step(s, eligible: all, now: monday(8, plusDays: 2).addingTimeInterval(Double(hours) * 3600))
            XCTAssertNil(s.current, "nach \(hours) h schon der nächste")
        }
        s = FeatureHints.step(s, eligible: all, now: monday(8, plusDays: 5))
        XCTAssertNotNil(s.current)
        XCTAssertNotEqual(s.current, first)
    }

    func testEveryHintOnlyOnce() {
        var s = FeatureHintState()
        var seen: [String] = []
        for day in stride(from: 0, through: 60, by: 1) {
            s = FeatureHints.step(s, eligible: all, now: monday(9, plusDays: day))
            if let c = s.current, seen.last != c { seen.append(c) }
        }
        XCTAssertEqual(seen.count, FeatureHint.allCases.count)
        XCTAssertEqual(Set(seen).count, seen.count, "ein Hinweis kam zweimal: \(seen)")
    }

    func testHintStaysOneDayThenIsUsedUp() {
        var s = FeatureHints.step(FeatureHintState(), eligible: all, now: monday(8))
        s = FeatureHints.step(s, eligible: all, now: monday(8, plusDays: 2))
        let shown = s.current
        s = FeatureHints.step(s, eligible: all, now: monday(20, plusDays: 2))
        XCTAssertEqual(s.current, shown, "am selben Abend noch da")
        s = FeatureHints.step(s, eligible: all, now: monday(9, plusDays: 3))
        XCTAssertNil(s.current)
        XCTAssertTrue(s.done.contains(shown!))
    }

    func testIneligibleHintIsSkippedNotUsedUp() {
        var s = FeatureHints.step(FeatureHintState(), eligible: all, now: monday(8))
        // Noch keine zwei Fahrten: keine Heatmap.
        let eligible = FeatureHints.eligible(onlyLitWalks: false, rentalWalks: false, rides: 0, heatmapOpened: false)
        XCTAssertFalse(eligible.contains(.heatmap))
        XCTAssertFalse(eligible.contains(.signals))
        s = FeatureHints.step(s, eligible: eligible, now: monday(8, plusDays: 2))
        XCTAssertEqual(s.current, FeatureHint.turns.rawValue)
        XCTAssertFalse(s.done.contains(FeatureHint.heatmap.rawValue))
    }

    func testSwitchedOnFeatureGetsNoHint() {
        let eligible = FeatureHints.eligible(onlyLitWalks: true, rentalWalks: true, rides: 5, heatmapOpened: true)
        XCTAssertEqual(eligible, [.signals])
    }

    func testOldStateWithUnknownHintStillReads() throws {
        let json = #"{"done":["zukunft","turns"],"current":"zukunft2"}"#
        let s = try JSONDecoder().decode(FeatureHintState.self, from: Data(json.utf8))
        XCTAssertEqual(s.done, ["zukunft", "turns"])
        let next = FeatureHints.step(s, eligible: all, now: monday(8))
        XCTAssertNil(next.current)
        XCTAssertTrue(next.done.contains("zukunft2"))
    }

    // MARK: Pendel-Mitteilung

    private func rides(at h: Int, _ m: Int, days: [Int]) -> [Date] { days.map { monday(h, m, plusDays: -$0) } }

    func testHabitNeedsThreeWeekdayRides() {
        let now = monday(6)
        XCTAssertEqual(CommuteNudge.habits(starts: rides(at: 7, 40, days: [3, 4]), now: now, calendar: calendar), [])
        // Samstag und Sonntag (2 und 1 Tag vor Montag) zählen nicht.
        XCTAssertEqual(CommuteNudge.habits(starts: rides(at: 7, 40, days: [1, 2, 3]), now: now, calendar: calendar), [])
        XCTAssertEqual(CommuteNudge.habits(starts: rides(at: 7, 40, days: [3, 4, 5]), now: now, calendar: calendar), [460])
    }

    func testHabitsMorningAndEveningMedian() {
        let starts = rides(at: 7, 30, days: [3]) + rides(at: 7, 45, days: [4]) + rides(at: 8, 10, days: [5])
            + rides(at: 17, 0, days: [3, 4, 5, 6])
        XCTAssertEqual(CommuteNudge.habits(starts: starts, now: monday(6), calendar: calendar), [465, 1020])
    }

    func testOldRidesAreForgotten() {
        XCTAssertEqual(CommuteNudge.habits(starts: rides(at: 7, 40, days: [50, 51, 52]), now: monday(6), calendar: calendar), [])
    }

    func testDueOnlyInTheWindowBeforeDeparture() {
        let habit = [8 * 60]
        XCTAssertNil(CommuteNudge.due(habits: habit, now: monday(5, 30), lastNudge: nil, calendar: calendar))
        XCTAssertEqual(CommuteNudge.due(habits: habit, now: monday(6, 30), lastNudge: nil, calendar: calendar), monday(8))
        XCTAssertEqual(CommuteNudge.due(habits: habit, now: monday(7, 40), lastNudge: nil, calendar: calendar), monday(8))
        XCTAssertNil(CommuteNudge.due(habits: habit, now: monday(7, 50), lastNudge: nil, calendar: calendar))
    }

    func testAtMostOneCommuteNudgeADay() {
        let habits = [8 * 60, 17 * 60]
        XCTAssertNil(CommuteNudge.due(habits: habits, now: monday(16), lastNudge: monday(7), calendar: calendar))
        XCTAssertNotNil(CommuteNudge.due(habits: habits, now: monday(7, plusDays: 1), lastNudge: monday(7), calendar: calendar))
    }

    func testNoCommuteNudgeAtTheWeekend() {
        // Samstag, 05.12.2026.
        XCTAssertNil(CommuteNudge.due(habits: [8 * 60], now: monday(7, plusDays: 5), lastNudge: nil, calendar: calendar))
    }

    func testOnlyRainIsWorthANudge() {
        let sample = RainSample(coordinate: CLLocationCoordinate2D(latitude: 52.5210, longitude: 13.4130), time: monday(8))
        func assessment(_ mm: Double?, _ p: Int?) -> RainAssessment {
            RainAssessment(readings: [RainReading(sample: sample, millimetres: mm, probability: p)])
        }
        XCTAssertFalse(CommuteNudge.worthIt(RainAssessment(readings: [])), "keine Daten ist nicht Regen")
        XCTAssertFalse(CommuteNudge.worthIt(assessment(0, 0)))
        XCTAssertFalse(CommuteNudge.worthIt(assessment(0.01, 40)), "Schauer möglich reicht nicht")
        XCTAssertTrue(CommuteNudge.worthIt(assessment(0.6, 80)))
    }

    // MARK: Einrichten

    func testSetupNudgeOnlyOnceAndOnlyWhenMissing() {
        XCTAssertTrue(SetupNudge.shouldSchedule(missing: true, alreadyScheduled: false))
        XCTAssertFalse(SetupNudge.shouldSchedule(missing: true, alreadyScheduled: true))
        XCTAssertFalse(SetupNudge.shouldSchedule(missing: false, alreadyScheduled: false))
    }

    func testSetupNudgeNextEvening() {
        XCTAssertEqual(SetupNudge.fireDate(from: monday(23, 30), calendar: calendar), monday(18, plusDays: 1))
        XCTAssertEqual(SetupNudge.fireDate(from: monday(0, 10), calendar: calendar), monday(18, plusDays: 1))
    }
}
