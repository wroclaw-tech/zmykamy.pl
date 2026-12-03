import SwiftUI

struct DebtsListView: View {
    let user: AuthUser
    @Environment(TripsStore.self) private var trips
    @Environment(ExpensesStore.self) private var expenses
    @Environment(\.theme) private var theme

    private var debts: [OutstandingDebt] {
        OutstandingDebt.all(in: trips.trips, settlements: expenses.settlements, userID: user.id)
    }

    var body: some View {
        ScrollView {
            ListCard(separatorInset: Spacing.s16) {
                ForEach(debts) { debt in
                    NavigationLink {
                        SettlementView(trip: debt.trip, user: user)
                    } label: {
                        DebtRow(debt: debt)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Spacing.gutter)
            .padding(.bottom, Spacing.s24)
        }
        .background { theme.background.ignoresSafeArea() }
        .navigationTitle("Do oddania")
        .navigationSubtitle(DebtTotal.formatted(OutstandingDebt.totals(of: debts)))
    }
}

private struct DebtRow: View {
    let debt: OutstandingDebt

    var body: some View {
        HStack(spacing: Spacing.s12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(debt.trip.name)
                    .typography(.bodyRegular)
                    .foregroundStyle(.neutralInk)
                if let creditorSummary = debt.creditorSummary {
                    Text(creditorSummary)
                        .typography(.footnote)
                        .foregroundStyle(.neutralGray)
                }
            }
            Spacer(minLength: Spacing.s8)
            Text(MoneyFormat.string(minorUnits: debt.amount, currency: debt.trip.currency))
                .typography(.bodyEmphasis)
                .foregroundStyle(.neutralInk)
            Image(.chevronRight)
                .resizable()
                .frame(width: 20, height: 20)
                .foregroundStyle(.neutralGray3)
        }
        .padding(.horizontal, Spacing.s16)
        .padding(.vertical, Spacing.s12)
        .frame(minHeight: 58)
        .contentShape(.rect)
    }
}
