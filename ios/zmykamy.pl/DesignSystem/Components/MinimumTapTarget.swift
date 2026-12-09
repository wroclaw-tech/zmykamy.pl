import SwiftUI

extension View {
    /// Makes sure the tappable area is at least 44 x 44 pt without changing how much room the view takes up.
    func minimumTapTarget() -> some View {
        modifier(MinimumTapTarget())
    }
}

private struct MinimumTapTarget: ViewModifier {
    private static let side: CGFloat = 44

    @State private var size = CGSize.zero

    func body(content: Content) -> some View {
        let horizontal = max((Self.side - size.width) / 2, 0)
        let vertical = max((Self.side - size.height) / 2, 0)
        content
            .onGeometryChange(for: CGSize.self, of: \.size) { size = $0 }
            .padding(.horizontal, horizontal)
            .padding(.vertical, vertical)
            .contentShape(.rect)
            .padding(.horizontal, -horizontal)
            .padding(.vertical, -vertical)
    }
}
