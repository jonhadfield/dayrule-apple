import SwiftUI

/// Per-device appearance (UserDefaults; PLAN §6.1 / §12). Not synced.
enum AppearancePreference: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum DeviceAppearancePrefs {
    private static let key = "dayrule.appearance"

    static var preference: AppearancePreference {
        get {
            guard let raw = UserDefaults.standard.string(forKey: key),
                  let value = AppearancePreference(rawValue: raw)
            else { return .system }
            return value
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: key)
        }
    }
}

/// Per-device list text size (iOS Settings). Mac ignores this and stays on the
/// dense 15/16pt baseline. Current shipped size is **Small**; **Medium** is
/// the default (+1pt); **Large** is +2pt.
enum TextSizePreference: String, CaseIterable, Identifiable, Sendable {
    case small
    case medium
    case large

    var id: String { rawValue }

    var title: String {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        }
    }

    /// Points added to fixed list roles (16pt row / 14pt meta baseline).
    var pointBump: CGFloat {
        switch self {
        case .small: 0
        case .medium: 1
        case .large: 2
        }
    }

    static let `default`: TextSizePreference = .medium
}

enum DeviceTextSizePrefs {
    static let key = "dayrule.textSize"

    static var preference: TextSizePreference {
        get {
            guard let raw = UserDefaults.standard.string(forKey: key),
                  let value = TextSizePreference(rawValue: raw)
            else { return .default }
            return value
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: key)
        }
    }
}
