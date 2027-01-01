import AppKit
import ReaderCore

/// What people see of updates: a question once, a sign on the gear, and an answer when they ask.
extension AppDelegate {
    private static let looking = "Looking for a newer version…"
    private static let releases = "https://github.com/ShivaRajBadu/codelurk/releases"

    /// - Parameter wait: How long it takes until it looks for the first time.
    func startUpdater(_ world: Updater.World?, after wait: Double = 0) {
        greet(world?.version)
        guard let world else { return }
        let u = Updater(world)
        updater = u
        showUpdateSign()
        u.onChange = { [weak self] in self?.updateChanged(isAnswer: $0) }
        u.start(after: wait)
        // Not in the first minutes, which are Kevin's. And who didn't answer twice doesn't want to be asked.
        if Settings.updatesItself.value.isEmpty, Settings.timesAsked.value < 2, let reader, reader.tour == nil { ask(reader) }
    }

    /// Says so when the app was updated since it was last open.
    private func greet(_ version: Version?) {
        guard let version else { return }
        let last = Version(Settings.lastVersion.value)
        if last != version { Settings.lastVersion.value = version.description }
        if let last, last < version { reader?.notify("Updated to CodeLurk \(version). The gear shows what’s new", canWait: true) }
    }

    private func ask(_ r: ReaderWindow) {
        Settings.timesAsked.value += 1
        r.news = News("Shall I keep myself up to date?", "Once a day I’d ask GitHub if there is a newer CodeLurk, and it moves in when you quit. Nothing about your code is sent. GitHub sees your IP address, as with any download.",
                      ("Yes, Please", { [weak self] in self?.setUpdates(true) }), ("No", { [weak self] in self?.setUpdates(false) }))
    }
    private func setUpdates(_ on: Bool) {
        Settings.updatesItself.value = on ? "yes" : "no"
        for r in readers { r.news = nil }
        Settings.lastAnswer.value = 0
        if on { updater?.lookIfDue(); return }
        updater?.drop()
        Settings.toldVersion.value = ""
        showUpdateSign()
        reader?.notify("Fine. You can always choose Check for Updates")
    }

    private func updateChanged(isAnswer: Bool) {
        defer { showUpdateSign() }
        guard let updater, let reader else { return }
        let page: News.Answer = ("Open the Page", { [weak self] in self?.showWhatsNew() }), ok: News.Answer = ("OK", {})
        switch updater.state {
        case .quiet: break
        case .looking: reader.news = nil; reader.notify(Self.looking, stays: true); return
        case .newest:
            let mine = updater.world.version, day = updater.found.flatMap { $0.version == mine ? $0.date : nil }.flatMap(Self.day)
            reader.news = News("You have the newest one.", "This is CodeLurk \(mine)\(day.map { ", from \($0)" } ?? ""). Carry on lurking.", mood: .happy, ok)
        case .noAnswer where !isAnswer: reader.notify("GitHub hasn’t answered for a month, so there may be a newer CodeLurk", canWait: true)
        case .noAnswer: reader.news = News("I couldn’t find out.", "Maybe you’re offline, or GitHub has nothing for me right now.", ("Try Again", { [weak self] in self?.checkForUpdates() }), ("Never Mind", {}))
        case .notGenuine: reader.news = News("That didn’t look right.", "What I got isn’t a real CodeLurk release, so I left it alone. The one you have is fine. Wait a few days before you download one yourself.", mood: .wide, ok)
        case .ready(let v):
            if isAnswer { offer(v) } else if Settings.toldVersion.value != v.description { reader.notify("CodeLurk \(v) is ready. It moves in when you quit", canWait: true) }
            Settings.toldVersion.value = v.description
        case .manual(let v, let why):
            // Said once by itself. After that, only the gear shows it, if there is something to do.
            if isAnswer || Settings.toldVersion.value != why.about(v) { reader.news = News("CodeLurk \(v) is out.", Self.words(why), mood: .wide, why.isForPerson ? page : ok, why.isForPerson ? ("Later", {}) : nil) }
            Settings.toldVersion.value = why.about(v)
        }
        for r in readers { r.endNotice(Self.looking) }
    }
    private static func words(_ why: Updater.Reason) -> String {
        switch why {
        case .readOnly: return "I can’t replace myself where I am now. Quit me, drag CodeLurk into Applications, and open it there. From then on I can."
        case .notAllowed: return "This Mac doesn’t let me replace myself. Get it from the page, quit me and put me in the Trash. Then drag the new one to Applications, and open it like the first time."
        case .needs(let system): return "It needs macOS \(system.description.hasSuffix(".0") ? String(system.description.dropLast(2)) : system.description) or later. The one you have keeps working."
        case .noRoom: return "I couldn’t unpack it. Is your disk full? I’ll try again tomorrow, or you get it from the page."
        case .broken: return "But it doesn’t start on this Mac. That’s our fault, so I stay as I am and wait for the next one."
        }
    }

    private func offer(_ v: Version) {
        let news = updater?.found.flatMap { $0.version == v ? $0.news : nil }.map { $0.visible + " " } ?? ""
        reader?.news = News("CodeLurk \(v) is ready.", news + "It can move in when you quit, or right now. A restart keeps your folders, your comments, and what you haven’t read yet.",
                            ("When I Quit", { [weak self] in self?.updater?.isWanted = true }), ("Restart Now", { [weak self] in self?.updater?.restart() }), link: ("What’s new?", { [weak self] in self?.showWhatsNew() }))
    }

    /// "31 January 2027" for "2027-01-31".
    private static func day(_ date: String) -> String? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: date) else { return nil }
        f.dateFormat = "d MMMM yyyy"
        return f.string(from: d)
    }

    /// On the gear of every window.
    func showUpdateSign() {
        var sign: String?
        switch updater?.state {
        case .ready(let v): sign = "CodeLurk \(v) is ready"
        case .manual(_, let why) where !why.isForPerson: break
        // Also after the next start, and without a connection.
        default: if let v = Version(Settings.toldVersion.value), let updater, v > updater.world.version { sign = "CodeLurk \(v) is out" }
        }
        for r in readers { r.activity.show(update: sign) }
    }

    // MARK: Menu commands

    @objc func checkForUpdates() {
        // A copy that someone built can only look at the page.
        guard let updater else { showWhatsNew(); return }
        if case .ready(let v) = updater.state { offer(v) } else { updater.look(isAsked: true) }
    }
    @objc func toggleUpdates() { setUpdates(Settings.updatesItself.value != "yes") }
    /// The page about the version that was found, or about all of them.
    @objc func showWhatsNew() { if let url = updater?.found?.page ?? URL(string: Self.releases) { reader?.openExternally(url) } }

    func validateUpdates(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(checkForUpdates):
            switch updater?.state {
            case .ready(let v): item.title = "Update to CodeLurk \(v)…"
            case .manual(let v, let why) where why.isForPerson: item.title = "Get CodeLurk \(v)…"
            default: item.title = "Check for Updates…"
            }
            return updater?.state != .looking && doorman == nil
        case #selector(toggleUpdates): item.state = Settings.updatesItself.value == "yes" && updater != nil ? .on : .off; return updater != nil && doorman == nil
        default: return nil
        }
    }
}

private extension Updater.Reason {
    /// What the person was told about. They don't have to hear with each new version that their Mac is too old.
    func about(_ v: Version) -> String {
        switch self {
        case .needs(let system): return "macOS \(system)"
        case .broken: return "broken \(v)"
        default: return v.description
        }
    }
}
