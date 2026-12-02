import SwiftUI

struct AppSettingsView: View {
    let user: AuthUser
    @Environment(\.theme) private var theme

    private var currentClimate: VacationClimate {
        VacationClimate(rawValue: user.themePalette ?? "") ?? .ocean
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.s8) {
                SectionLabel(text: "WYGLĄD")
                ListCard(separatorInset: 62) {
                    SettingsRow(icon: .palette, title: "Kolorystyka", value: theme.name) {
                        ThemeSettingsView(current: currentClimate)
                    } rowDetails: {
                        ThemePreview(theme: theme, size: 16)
                    }
                }
            }
            .padding(.horizontal, Spacing.gutter)
            .padding(.top, Spacing.s12)
            .padding(.bottom, 48)
        }
        .background { theme.background.ignoresSafeArea() }
        .navigationTitle("Ustawienia")
    }
}

#Preview {
    NavigationStack {
        AppSettingsView(user: AuthUser(
            id: "preview",
            name: "Kubson",
            email: "kuba@zmykamy.pl",
            image: nil,
            themePalette: "ocean",
            termsVersion: AuthStore.currentTermsVersion,
            termsAcceptedAt: .now
        ))
    }
    .environment(AuthStore())
}
