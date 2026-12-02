import SwiftUI

struct ThemePreview: View {
    let theme: Theme?
    var size: CGFloat = 24

    var body: some View {
        HStack(spacing: -size / 4) {
            dot(theme?.accent ?? .neutralGray3)
            dot(theme?.accentTint ?? .neutralGray4)
        }
    }

    private func dot(_ color: Color) -> some View {
        Circle()
            .fill(color)
            .overlay { Circle().strokeBorder(.surfaceCard, lineWidth: 2) }
            .frame(width: size, height: size)
    }
}
