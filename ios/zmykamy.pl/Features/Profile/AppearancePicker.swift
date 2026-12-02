import SwiftUI

private struct ScreenMiniature: View {
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s8) {
            bar(.neutralInk, width: 44)
            VStack(alignment: .leading, spacing: Spacing.s6) {
                bar(.neutralGray3, width: 28)
                bar(theme.accent, width: 40)
            }
            .padding(Spacing.s8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.surfaceCard, in: .rect(cornerRadius: 8))
            RoundedRectangle(cornerRadius: 8)
                .fill(.surfaceCard)
                .frame(height: 20)
        }
        .padding(Spacing.s8)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(theme.background)
    }

    private func bar(_ color: Color, width: CGFloat) -> some View {
        Capsule()
            .fill(color)
            .frame(width: width, height: 7)
    }
}

private struct AppearanceThumbnail: View {
    let appearance: Appearance

    var body: some View {
        if let colorScheme = appearance.colorScheme {
            ScreenMiniature()
                .environment(\.colorScheme, colorScheme)
        } else {
            ScreenMiniature()
                .environment(\.colorScheme, .light)
                .overlay {
                    ScreenMiniature()
                        .environment(\.colorScheme, .dark)
                        .mask {
                            HStack(spacing: 0) {
                                Color.clear
                                Rectangle()
                            }
                        }
                }
        }
    }
}

private struct AppearanceOption: View {
    let appearance: Appearance
    let isSelected: Bool
    let action: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.sm)
        Button(action: action) {
            VStack(spacing: Spacing.s8) {
                AppearanceThumbnail(appearance: appearance)
                    .frame(height: 108)
                    .clipShape(shape)
                    .overlay {
                        shape.strokeBorder(isSelected ? theme.accent : .alphaSeparator, lineWidth: isSelected ? 2.5 : 1)
                    }
                    .accessibilityHidden(true)
                Text(appearance.title)
                    .typography(.subheadEmphasis)
                    .foregroundStyle(.neutralInk)
                selectionIndicator
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var selectionIndicator: some View {
        if isSelected {
            Image(.checkCircle)
                .resizable()
                .frame(width: 22, height: 22)
                .foregroundStyle(theme.accent)
                .accessibilityHidden(true)
        } else {
            Circle()
                .strokeBorder(.neutralGray3, lineWidth: 1.5)
                .frame(width: 20, height: 20)
                .frame(width: 22, height: 22)
        }
    }
}

struct AppearancePicker: View {
    @AppStorage(Appearance.storageKey) private var selection = Appearance.system

    var body: some View {
        VStack(spacing: Spacing.s8) {
            SectionLabel(text: "WYGLĄD")
            HStack(spacing: Spacing.s12) {
                ForEach(Appearance.allCases) { appearance in
                    AppearanceOption(appearance: appearance, isSelected: appearance == selection) {
                        selection = appearance
                    }
                }
            }
            .padding(Spacing.s14)
            .background(.surfaceCard, in: .rect(cornerRadius: Radius.xl))
        }
    }
}

#Preview {
    AppearancePicker()
        .padding()
        .frame(maxHeight: .infinity)
        .background(Theme.ocean.background)
}
