import Foundation

/// Per-device sounds / haptics (UserDefaults; not synced). Defaults on.
enum DeviceFeedbackPrefs {
    static let soundsKey = "dayrule.soundsEnabled"
    static let hapticsKey = "dayrule.hapticsEnabled"

    static var soundsEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: soundsKey) == nil { return true }
            return UserDefaults.standard.bool(forKey: soundsKey)
        }
        set { UserDefaults.standard.set(newValue, forKey: soundsKey) }
    }

    static var hapticsEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: hapticsKey) == nil { return true }
            return UserDefaults.standard.bool(forKey: hapticsKey)
        }
        set { UserDefaults.standard.set(newValue, forKey: hapticsKey) }
    }
}
