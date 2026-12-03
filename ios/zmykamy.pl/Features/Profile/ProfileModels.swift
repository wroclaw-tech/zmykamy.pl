import Foundation

nonisolated struct TravelStats: Equatable, Sendable {
    let tripCount: Int
    let countryCount: Int
    let dayCount: Int

    init(trips: [Trip], today: LocalDate, calendar: Calendar = .current) {
        let startedTrips = trips.filter { $0.startDate <= today }
        tripCount = startedTrips.count

        let countries = startedTrips.compactMap { trip in
            trip.destination?.country?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        countryCount = Set(countries.filter { !$0.isEmpty }).count

        var travelledDays = Set<LocalDate>()
        for trip in startedTrips {
            let lastDay = min(trip.endDate, today)
            var day = trip.startDate
            while day <= lastDay {
                travelledDays.insert(day)
                let nextDay = day.adding(days: 1, calendar: calendar)
                guard nextDay > day else { break }
                day = nextDay
            }
        }
        dayCount = travelledDays.count
    }
}

nonisolated struct OutstandingDebt: Equatable, Identifiable, Sendable {
    let trip: Trip
    let amount: Int
    let creditors: [ExpensePerson]

    var id: Trip.ID { trip.id }

    var creditorSummary: String? {
        guard let creditor = creditors.first else { return nil }
        return creditors.count == 1 ? creditor.name : PolishPlural.people(creditors.count)
    }

    static func all(in trips: [Trip], settlements: [Trip.ID: Settlement], userID: String) -> [OutstandingDebt] {
        trips
            .compactMap { trip -> OutstandingDebt? in
                guard let balance = trip.members.first(where: { $0.userId == userID })?.balance, balance < 0 else {
                    return nil
                }
                let transfers = settlements[trip.id]?.transfers(from: userID) ?? []
                let creditors = transfers.map(\.to)
                let amount = transfers.isEmpty ? -balance : transfers.reduce(0) { $0 + $1.amount }
                return OutstandingDebt(trip: trip, amount: amount, creditors: creditors)
            }
            .sorted { $0.trip.startDate > $1.trip.startDate }
    }

    static func totals(of debts: [OutstandingDebt]) -> [DebtTotal] {
        var totals: [DebtTotal] = []
        for debt in debts {
            if let index = totals.firstIndex(where: { $0.currency == debt.trip.currency }) {
                totals[index].amount += debt.amount
            } else {
                totals.append(DebtTotal(currency: debt.trip.currency, amount: debt.amount))
            }
        }
        return totals
    }
}

nonisolated struct DebtTotal: Equatable, Sendable {
    let currency: String
    var amount: Int

    static func formatted(_ totals: [DebtTotal]) -> String {
        totals.map { MoneyFormat.string(minorUnits: $0.amount, currency: $0.currency) }.joined(separator: " + ")
    }
}
