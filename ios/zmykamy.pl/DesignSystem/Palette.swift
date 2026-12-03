import SwiftUI

extension ShapeStyle where Self == Color {
    static var neutralInk: Color { Color(light: 0x1C1C1E, dark: 0xF5F5F7) }
    static var neutralInk2: Color { Color(light: 0x3C3C43, dark: 0xD1D1D6) }
    static var neutralGray: Color { Color(light: 0x6C6C70, dark: 0xA1A1A6) }
    static var neutralGray2: Color { Color(light: 0x8E8E93, dark: 0x8E8E93) }
    static var neutralGray3: Color { Color(light: 0xC7C7CC, dark: 0x48484A) }
    static var neutralGray4: Color { Color(light: 0xE5E5EA, dark: 0x2C2C2E) }
    static var neutralWhite: Color { Color(hex: 0xFFFFFF) }
    static var neutralBlack: Color { Color(hex: 0x000000) }

    static var surfaceCard: Color { Color(light: 0xFFFFFF, dark: 0x1C1C1E) }
    static var fillButtonDark: Color { Color(light: 0x1C1C1E, dark: 0x3A3A3C) }

    static var alphaFill: Color { Color(light: Color(hex: 0x787880, opacity: 0.12), dark: Color(hex: 0x787880, opacity: 0.36)) }
    static var alphaScrim: Color { Color(light: Color(hex: 0x000000, opacity: 0.28), dark: Color(hex: 0x000000, opacity: 0.5)) }
    static var alphaSeparator: Color { Color(light: Color(hex: 0x3C3C43, opacity: 0.10), dark: Color(hex: 0x545458, opacity: 0.45)) }

    static var statusSuccess: Color { Color(light: 0x1F8A4C, dark: 0x3CCB7F) }
    static var statusSuccessTint: Color { Color(light: 0xE6F7EE, dark: 0x123524) }
    static var statusInfo: Color { Color(light: 0x0A6CDB, dark: 0x4DA3FF) }
    static var statusInfoTint: Color { Color(light: 0xE8F1FF, dark: 0x10294A) }
    static var statusAI: Color { Color(light: 0x6A4BE0, dark: 0x9B84FF) }
    static var statusAITint: Color { Color(light: 0xF1ECFF, dark: 0x251C4A) }
    static var statusWarning: Color { Color(light: 0x7A5300, dark: 0xF0B429) }
    static var statusWarningTint: Color { Color(light: 0xFFF4D9, dark: 0x3A2D0A) }
    static var statusDanger: Color { Color(light: 0xC9431A, dark: 0xFF7A55) }

    static var avatar1: Color { Color(hex: 0xE5512A) }
    static var avatar2: Color { Color(hex: 0x1F5FD1) }
    static var avatar3: Color { Color(hex: 0x1F8A4C) }
    static var avatar4: Color { Color(hex: 0xC2417A) }
    static var avatar5: Color { Color(hex: 0x7A5AE0) }
    static var avatar6: Color { Color(hex: 0xA8740C) }

    static var weatherSkyTop: Color { Color(hex: 0x5AA9F0) }
    static var weatherSkyBottom: Color { Color(hex: 0x2F7FD8) }
    static var coverScrim: Color { Color(hex: 0x281620) }
    static var cardShadow: Color { Color(hex: 0x5E3A50) }
}
