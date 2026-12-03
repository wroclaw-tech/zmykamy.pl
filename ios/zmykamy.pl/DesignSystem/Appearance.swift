import SwiftUI

enum Appearance: String, CaseIterable, Identifiable {
    case light
    case dark
    case system

    static let storageKey = "appearance"

    var id: Self { self }

    var title: String {
        switch self {
        case .light: "Jasny"
        case .dark: "Ciemny"
        case .system: "Systemowy"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .light: .light
        case .dark: .dark
        case .system: nil
        }
    }
}
