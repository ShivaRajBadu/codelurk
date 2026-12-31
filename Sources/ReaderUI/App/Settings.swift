import AppKit

/// A choice the person made, kept between launches.
struct Setting<Value> {
    let key: String
    let initial: Value

    var value: Value {
        get { Settings.store.object(forKey: key) as? Value ?? initial }
        nonmutating set {
            Settings.store.set(newValue, forKey: key)
            NotificationCenter.default.post(name: Settings.changed, object: key)
        }
    }
}

enum Settings {
    /// Replaced in tests, so they leave the real settings alone.
    static var store = UserDefaults.standard
    /// Posted after any setting changes. The object is its key.
    static let changed = Notification.Name("codelurk.settingChanged")

    static let fontSize = Setting(key: "fontSize", initial: 13.0)
    /// The text size, whatever is stored.
    static var textSize: CGFloat { min(32, max(9, fontSize.value)) }
    static let wrapCode = Setting(key: "wrapCode", initial: false)
    static let wrapText = Setting(key: "wrapText", initial: true)
    /// Lines that differ only in spaces and tabs count as unchanged.
    static let ignoreSpaces = Setting(key: "ignoreSpaces", initial: false)
    /// Leave out unchanged lines far from any change.
    static let onlyChanges = Setting(key: "onlyChanges", initial: false)
    /// The person won’t part with their editors, so CodeLurk no longer asks.
    static let keepsEditors = Setting(key: "keepsEditors", initial: false)
    /// The small picture of the file beside the code.
    static let codeMap = Setting(key: "codeMap", initial: true)
    /// "light", "dark", or like the Mac.
    static let look = Setting(key: "look", initial: "")
    static func applyLook() { NSApp.appearance = ["light": .aqua, "dark": .darkAqua][look.value].flatMap { NSAppearance(named: $0) } }
    /// The tour was finished or skipped.
    static let sawTour = Setting(key: "sawTour", initial: false)
    static let sideBySide = Setting(key: "sideBySide", initial: false)
    /// Folders open when the app was last used, so they can be opened again.
    static let openFolders = Setting(key: "openFolders", initial: [String]())
    static let recentFolders = Setting(key: "recentFolders", initial: [String]())
}
