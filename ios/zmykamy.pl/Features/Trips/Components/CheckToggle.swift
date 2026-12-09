import SwiftUI

struct CheckToggle: View {
    let isOn: Bool
    var size: CGFloat = 26
    let action: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            Image(isOn ? .checkCircle : .radioButtonUnchecked)
                .resizable()
                .scaledToFit()
                .foregroundStyle(isOn ? theme.accent : Color.neutralGray3)
            .frame(width: size, height: size)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isOn ? "Odznacz" : "Zaznacz")
    }
}
