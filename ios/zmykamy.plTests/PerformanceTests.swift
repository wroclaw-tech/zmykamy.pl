import XCTest
@testable import zmykamy_pl

/// Measures the logic that runs over whole lists whenever a screen refreshes, with far more data than a
/// real trip has. Each test reports its timing through `measure` and fails when a run exceeds a generous
/// budget, so a regression to a slower algorithm is caught on any machine.
final class PerformanceTests: XCTestCase {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Warsaw")!
        return calendar
    }()

    private static let today = LocalDate(year: 2027, month: 5, day: 14)

    private static let trips: [Trip] = (0..<2_000).map { index in
        let start = today.adding(days: index - 1_000, calendar: calendar)
        return .fixture(id: "trip-\(index)", from: start, to: start.adding(days: 6, calendar: calendar))
    }

    private static let day = today

    private static let dayPoints: [PlanPoint] = (0..<1_000).map { index in
        .fixture("point-\(index)", on: day, at: PlanTime(minutes: index * 7 % (24 * 60)), icon: index.isMultiple(of: 5) ? .train : .park)
    }

    private static let weekPoints: [PlanPoint] = (0..<5_000).map { index in
        .fixture("point-\(index)", on: today.adding(days: index % 14, calendar: calendar), at: PlanTime(minutes: index % (24 * 60)))
    }

    func testSplittingManyTripsIntoSections() {
        var sections: TripSections?

        measureWithinBudget(.seconds(1)) {
            sections = TripSections(trips: Self.trips, today: Self.today)
        }

        XCTAssertEqual(sections?.featured?.id, "trip-994")
        XCTAssertEqual((sections?.planned.count ?? 0) + (sections?.past.count ?? 0) + 1, 2_000)
    }

    func testComputingThePhaseOfManyTrips() {
        measureWithinBudget(.seconds(1)) {
            for trip in Self.trips {
                _ = trip.phase(on: Self.today, calendar: Self.calendar)
            }
        }
    }

    func testBuildingADayTimeline() {
        var timeline: PlanDayTimeline?

        measureWithinBudget(.seconds(1)) {
            timeline = PlanDayTimeline(day: Self.day, points: Self.dayPoints)
        }

        XCTAssertEqual(timeline?.points.count, 1_000)
    }

    func testFindingNavigationForEveryPointOfADay() {
        let timeline = PlanDayTimeline(day: Self.day, points: Self.dayPoints)
        let noon = Self.calendar.date(bySettingHour: 12, minute: 0, second: 0, of: Self.day.date(in: Self.calendar))!

        measureWithinBudget(.seconds(2)) {
            for point in timeline.points {
                _ = timeline.navigationIsAhead(for: point, at: noon, calendar: Self.calendar)
            }
            _ = timeline.travellingPointID(at: noon, calendar: Self.calendar)
        }
    }

    func testPickingThePointsOfEveryTripDay() {
        let plan = TripPlan(points: Self.weekPoints, info: [])
        let days = Trip.fixture(from: Self.today, to: Self.today.adding(days: 13, calendar: Self.calendar)).days(calendar: Self.calendar)
        var total = 0

        measureWithinBudget(.seconds(1)) {
            total = days.reduce(0) { $0 + plan.points(on: $1).count }
        }

        XCTAssertEqual(days.count, 14)
        XCTAssertEqual(total, 5_000)
    }

    func testDecodingALargePlan() throws {
        let json = try JSONEncoder().encode(TripPlan(points: Self.weekPoints, info: []))
        var plan: TripPlan?

        try measureWithinBudget(.seconds(2)) {
            plan = try APIClient.decoder.decode(TripPlan.self, from: json)
        }

        XCTAssertEqual(plan?.points.count, 5_000)
    }

    /// Reports the timing of `work` over several runs, and fails when any single run takes longer than `budget`.
    private func measureWithinBudget(_ budget: Duration, _ work: () throws -> Void) rethrows {
        let clock = ContinuousClock()
        var slowest = Duration.zero
        measure(metrics: [XCTClockMetric()]) {
            let elapsed = clock.measure { try? work() }
            slowest = max(slowest, elapsed)
        }
        XCTAssertLessThan(slowest, budget, "A run took \(slowest), over the \(budget) budget")
    }
}
