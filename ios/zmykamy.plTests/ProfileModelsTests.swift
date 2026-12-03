import Foundation
import Testing
@testable import zmykamy_pl

struct TravelStatsTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Warsaw") ?? .gmt
        return calendar
    }()

    private let today = LocalDate(year: 2027, month: 6, day: 10)

    @Test func countsStartedTripsAndIgnoresPlannedOnes() {
        let trips: [Trip] = [
            .fixture(id: "past", from: LocalDate(year: 2027, month: 3, day: 1), to: LocalDate(year: 2027, month: 3, day: 3)),
            .fixture(id: "planned", from: LocalDate(year: 2027, month: 7, day: 1), to: LocalDate(year: 2027, month: 7, day: 9)),
        ]

        let stats = TravelStats(trips: trips, today: today, calendar: Self.calendar)

        #expect(stats.tripCount == 1)
        #expect(stats.dayCount == 3)
    }

    @Test func countsOngoingTripDaysOnlyUpToToday() {
        let trips: [Trip] = [
            .fixture(from: LocalDate(year: 2027, month: 6, day: 8), to: LocalDate(year: 2027, month: 6, day: 20)),
        ]

        let stats = TravelStats(trips: trips, today: today, calendar: Self.calendar)

        #expect(stats.tripCount == 1)
        #expect(stats.dayCount == 3)
    }

    @Test func countsOverlappingDaysOnce() {
        let trips: [Trip] = [
            .fixture(id: "a", from: LocalDate(year: 2027, month: 5, day: 1), to: LocalDate(year: 2027, month: 5, day: 5)),
            .fixture(id: "b", from: LocalDate(year: 2027, month: 5, day: 4), to: LocalDate(year: 2027, month: 5, day: 6)),
        ]

        let stats = TravelStats(trips: trips, today: today, calendar: Self.calendar)

        #expect(stats.dayCount == 6)
    }

    @Test func countsDaysAcrossMonthAndDSTBoundaries() {
        let trips: [Trip] = [
            .fixture(from: LocalDate(year: 2027, month: 3, day: 27), to: LocalDate(year: 2027, month: 4, day: 2)),
        ]

        let stats = TravelStats(trips: trips, today: today, calendar: Self.calendar)

        #expect(stats.dayCount == 7)
    }

    @Test func countsEachCountryOnceAndSkipsTripsWithoutOne() {
        let start = LocalDate(year: 2027, month: 1, day: 1)
        let trips: [Trip] = [
            .fixture(id: "a", from: start, to: start, country: "Portugalia"),
            .fixture(id: "b", from: start, to: start, country: " portugalia "),
            .fixture(id: "c", from: start, to: start, country: "Hiszpania"),
            .fixture(id: "d", from: start, to: start),
            .fixture(id: "e", from: LocalDate(year: 2027, month: 8, day: 1), to: LocalDate(year: 2027, month: 8, day: 2), country: "Włochy"),
        ]

        let stats = TravelStats(trips: trips, today: today, calendar: Self.calendar)

        #expect(stats.countryCount == 2)
    }
}

struct OutstandingDebtTests {
    private static func member(_ userID: String, balance: Int) -> TripMember {
        TripMember(userId: userID, name: userID, image: nil, role: .participant, balance: balance)
    }

    private static func trip(id: String, currency: String) -> Trip {
        let template = Trip.fixture(id: id)
        return Trip(
            id: id, name: template.name, destination: nil, startDate: template.startDate, endDate: template.endDate,
            currency: currency, coverUrl: nil, myRole: .organizer, members: []
        )
    }

    private static func settlement(_ transfers: [(from: String, to: String, amount: Int)]) -> Settlement {
        Settlement(
            balances: [],
            transfers: transfers.map { transfer in
                SettlementTransfer(
                    from: ExpensePerson(userId: transfer.from, name: transfer.from),
                    to: ExpensePerson(userId: transfer.to, name: transfer.to),
                    amount: transfer.amount,
                    paymentDetails: nil
                )
            },
            payments: [],
            naiveTransferCount: 0
        )
    }

    @Test func hidesTripsWhereTheUserOwesNothing() {
        let trips: [Trip] = [
            .fixture(id: "owed", members: [Self.member("u1", balance: 5_000), Self.member("ania", balance: -5_000)]),
            .fixture(id: "settled", members: [Self.member("u1", balance: 0)]),
            .fixture(id: "notMember", members: [Self.member("ania", balance: -100)]),
        ]

        let debts = OutstandingDebt.all(in: trips, settlements: [:], userID: "u1")

        #expect(debts.isEmpty)
    }

    @Test func usesTheBalanceUntilTheSettlementIsLoaded() throws {
        let trips: [Trip] = [.fixture(members: [Self.member("u1", balance: -12_050), Self.member("ania", balance: 12_050)])]

        let debt = try #require(OutstandingDebt.all(in: trips, settlements: [:], userID: "u1").first)

        #expect(debt.amount == 12_050)
        #expect(debt.creditors.isEmpty)
    }

    @Test func namesWhoGetsTheMoneyFromTheSettlement() throws {
        let trip = Trip.fixture(members: [
            Self.member("u1", balance: -9_000),
            Self.member("ania", balance: 6_000),
            Self.member("bartek", balance: 3_000),
        ])
        let settlement = Self.settlement([("u1", "ania", 6_000), ("u1", "bartek", 3_000), ("zuza", "ania", 100)])

        let debt = try #require(OutstandingDebt.all(in: [trip], settlements: [trip.id: settlement], userID: "u1").first)

        #expect(debt.amount == 9_000)
        #expect(debt.creditors.map(\.userId) == ["ania", "bartek"])
    }

    @Test func addsUpDebtsPerCurrency() {
        let debts = [
            OutstandingDebt(trip: .fixture(id: "a"), amount: 1_000, creditors: []),
            OutstandingDebt(trip: Self.trip(id: "b", currency: "EUR"), amount: 500, creditors: []),
            OutstandingDebt(trip: .fixture(id: "c"), amount: 2_500, creditors: []),
        ]

        let totals = OutstandingDebt.totals(of: debts)

        #expect(totals == [DebtTotal(currency: "PLN", amount: 3_500), DebtTotal(currency: "EUR", amount: 500)])
    }

    @Test func listsTheMostRecentTripFirst() {
        let trips: [Trip] = [
            .fixture(id: "older", from: LocalDate(year: 2026, month: 5, day: 1), to: LocalDate(year: 2026, month: 5, day: 3),
                     members: [Self.member("u1", balance: -100)]),
            .fixture(id: "newer", from: LocalDate(year: 2027, month: 5, day: 1), to: LocalDate(year: 2027, month: 5, day: 3),
                     members: [Self.member("u1", balance: -100)]),
        ]

        let debts = OutstandingDebt.all(in: trips, settlements: [:], userID: "u1")

        #expect(debts.map(\.trip.id) == ["newer", "older"])
    }
}
