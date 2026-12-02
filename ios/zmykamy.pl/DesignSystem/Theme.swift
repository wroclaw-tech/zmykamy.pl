import SwiftUI

struct Theme: Identifiable, Hashable {
    let id: String
    let name: String
    let accent: Color
    let accentStrong: Color
    let accentDeep: Color
    let accentTint: Color
    let background: Color

    static let ocean = Theme(
        id: "ocean",
        name: "Ocean",
        accent: Color(light: 0x1F5FD1, dark: 0x4A86F0),
        accentStrong: Color(light: 0x1A4DA8, dark: 0x7EA9F7),
        accentDeep: Color(hex: 0x1A4DA8),
        accentTint: Color(light: 0xE6EEFC, dark: 0x14213A),
        background: Color(light: 0xF5F2EB, dark: 0x0E1118)
    )
    static let slonce = Theme(
        id: "slonce",
        name: "Słońce",
        accent: Color(light: 0xE6B400, dark: 0xF0C419),
        accentStrong: Color(light: 0xB35A00, dark: 0xF5A64A),
        accentDeep: Color(hex: 0xB35A00),
        accentTint: Color(light: 0xF7F5BC, dark: 0x2E2A12),
        background: Color(light: 0xFAF9EE, dark: 0x14130C)
    )
    static let terakota = Theme(
        id: "terakota",
        name: "Terakota",
        accent: Color(light: 0xE5512A, dark: 0xF2704D),
        accentStrong: Color(light: 0xC9431A, dark: 0xF59273),
        accentDeep: Color(hex: 0xC9431A),
        accentTint: Color(light: 0xFDEDE7, dark: 0x3A1D14),
        background: Color(light: 0xF2F2F7, dark: 0x140F0E)
    )
    static let las = Theme(
        id: "las",
        name: "Las",
        accent: Color(light: 0x47802E, dark: 0x6BA550),
        accentStrong: Color(light: 0x335E20, dark: 0x98C482),
        accentDeep: Color(hex: 0x335E20),
        accentTint: Color(light: 0xE6F0DF, dark: 0x1C2C16),
        background: Color(light: 0xF3F4EE, dark: 0x0F130D)
    )
    static let malina = Theme(
        id: "malina",
        name: "Malina",
        accent: Color(light: 0xD6336C, dark: 0xE5598C),
        accentStrong: Color(light: 0xB02457, dark: 0xEE86AE),
        accentDeep: Color(hex: 0xB02457),
        accentTint: Color(light: 0xFCE7EF, dark: 0x3A1626),
        background: Color(light: 0xFAF5F2, dark: 0x140E11)
    )
    static let sliwka = Theme(
        id: "sliwka",
        name: "Śliwka",
        accent: Color(light: 0x6A3FD1, dark: 0x8E6AE8),
        accentStrong: Color(light: 0x5531B0, dark: 0xB39CF2),
        accentDeep: Color(hex: 0x5531B0),
        accentTint: Color(light: 0xEEE8FC, dark: 0x26194A),
        background: Color(light: 0xF6F3FA, dark: 0x110E18)
    )

    static let all: [Theme] = [.ocean, .slonce, .terakota, .las, .malina, .sliwka]
}

extension EnvironmentValues {
    @Entry var theme: Theme = .ocean
}
