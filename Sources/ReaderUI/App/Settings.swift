import AppKit
import ReaderCore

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
    static var textSize: Double { min(Options.textSizes.upperBound, max(Options.textSizes.lowerBound, fontSize.value)) }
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
    /// The box for a comment shows up when something is selected with the mouse.
    static let asksWhenSelecting = Setting(key: "asksWhenSelecting", initial: true)
    /// Who was told something last. See `Agent.id`.
    static let agent = Setting(key: "agent", initial: "")
    /// "light", "dark", or like the Mac.
    static let look = Setting(key: "look", initial: "")
    static func applyLook() { NSApp.appearance = ["light": .aqua, "dark": .darkAqua][look.value].flatMap { NSAppearance(named: $0) } }
    /// The tour was finished or skipped.
    static let sawTour = Setting(key: "sawTour", initial: false)
    /// "yes" or "no" once the person has said whether the app may look for new versions.
    static let updatesItself = Setting(key: "updatesItself", initial: "")
    /// How often that was asked. Who doesn’t answer twice is left alone.
    static let timesAsked = Setting(key: "timesAskedAboutUpdates", initial: 0)
    /// When it last looked, in seconds since 1970, or as if that was earlier if it should look again soon.
    static let lastUpdateCheck = Setting(key: "lastUpdateCheck", initial: 0.0)
    /// When there last was a proper answer.
    static let lastAnswer = Setting(key: "lastUpdateAnswer", initial: 0.0)
    /// See `Updater.rescue`.
    static let lastRescue = Setting(key: "lastRescue", initial: 0.0)
    /// See `FailedUpdate`.
    static let failedUpdate = Setting(key: "failedUpdate", initial: "")
    /// The version that ran last.
    static let lastVersion = Setting(key: "lastVersion", initial: "")
    /// The newest version that the person was told to get.
    static let toldVersion = Setting(key: "toldVersion", initial: "")
    static let sideBySide = Setting(key: "sideBySide", initial: false)
    /// Folders open when the app was last used, so they can be opened again.
    static let openFolders = Setting(key: "openFolders", initial: [String]())
    static let recentFolders = Setting(key: "recentFolders", initial: [String]())
    /// See `SavedReviews`.
    static let reviews = Setting(key: "reviews", initial: [String: Data]())

    /// What decides how code is shown.
    static var options: Options {
        get {
            var o = Options()
            (o.ignoresSpaces, o.onlyChanges, o.sideBySide) = (ignoreSpaces.value, onlyChanges.value, sideBySide.value)
            (o.wrapsCode, o.wrapsText, o.textSize) = (wrapCode.value, wrapText.value, textSize)
            return o
        }
        set {
            for (s, new) in [(ignoreSpaces, newValue.ignoresSpaces), (onlyChanges, newValue.onlyChanges), (sideBySide, newValue.sideBySide), (wrapCode, newValue.wrapsCode), (wrapText, newValue.wrapsText)] where s.value != new { s.value = new }
            if fontSize.value != newValue.textSize { fontSize.value = newValue.textSize }
        }
    }
    /// Tells the engine where comments are kept.
    static func keepReviews() { SavedReviews.store = ({ reviews.value }, { reviews.value = $0 }) }
}
