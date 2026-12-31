import AppKit
import ReaderCore

/// What people see of updates: a question once, a sign on the gear, and an answer when they ask.
extension AppDelegate {
    private static let releases = "https://github.com/ShivaRajBadu/codelurk/releases"

    func startUpdater(_ world: Updater.World?) {
        greet(world?.version)
        guard let world else { return }
        let u = Updater(world)
        updater = u
        u.onChange = { [weak self] in self?.updateChanged(isAnswer: $0) }
        u.start()
        // Not in the first minutes, which are Kevin's.
        if Settings.updatesItself.value.isEmpty, let reader, reader.tour == nil { ask(reader) }
    }

    /// Says so when the app was updated since it was last open.
    private func greet(_ version: Version?) {
        guard let version else { return }
        let last = Version(Settings.lastVersion.value)
        if last != version { Settings.lastVersion.value = version.description }
        if let last, last < version { reader?.notify("Updated to CodeLurk \(version). The gear shows what’s new") }
    }

    private func ask(_ r: ReaderWindow) {
        r.news = News("Shall I keep myself up to date?", "Once a day I’d ask GitHub if there is a newer CodeLurk, and it moves in when you quit. Nothing about you or your code is sent.",
                      ("Yes, Please", { [weak self] in self?.setUpdates(true) }), ("No", { [weak self] in self?.setUpdates(false) }))
    }
    private func setUpdates(_ on: Bool) {
        Settings.updatesItself.value = on ? "yes" : "no"
        for r in readers { r.news = nil }
        if on { updater?.lookIfDue(); return }
        updater?.drop()
        showUpdateSign()
        reader?.notify("Fine. You can always choose Check for Updates")
    }

    private func updateChanged(isAnswer: Bool) {
        showUpdateSign()
        guard let updater, let reader else { return }
        let page: News.Answer = ("Open the Page", { [weak self] in self?.showWhatsNew() }), ok: News.Answer = ("OK", {})
        switch updater.state {
        case .quiet: break
        case .looking: reader.news = nil; reader.notify("Looking for a newer version…")
        case .newest: reader.news = News("You have the newest one.", "This is CodeLurk \(updater.world.version). Carry on lurking.", mood: .happy, ok)
        case .noAnswer: reader.news = News("I couldn’t find out.", "GitHub didn’t answer. Are you online?", ("Try Again", { [weak self] in self?.checkForUpdates() }), ("Never Mind", {}))
        case .notGenuine: reader.news = News("That didn’t look right.", "What I got isn’t a real CodeLurk release, so I left it alone. Better not download one yourself either, until I find a real one again.", mood: .wide, ok)
        case .ready(let v):
            if isAnswer { offer(v) } else if Settings.toldVersion.value != v.description { reader.notify("CodeLurk \(v) is ready. It moves in when you quit") }
            Settings.toldVersion.value = v.description
        case .manual(let v, let why):
            // Said once by itself. After that, only the gear shows it.
            if isAnswer || Settings.toldVersion.value != v.description { reader.news = News("CodeLurk \(v) is out.", Self.words(why), mood: .wide, page, ("Later", {})) }
            Settings.toldVersion.value = v.description
        }
    }
    private static func words(_ why: Updater.Reason) -> String {
        switch why {
        case .readOnly: return "I can’t replace myself here. Drag CodeLurk from the download into Applications and open it there. From then on I can."
        case .notAllowed: return "This Mac doesn’t let me replace myself. Get it from the page, quit me and put me in the Trash. Then drag the new one to Applications."
        case .needs(let system): return "It needs macOS \(system.description.hasSuffix(".0") ? String(system.description.dropLast(2)) : system.description) or later. The one you have keeps working."
        case .notForMac: return "There is no download for this kind of Mac. The one you have keeps working."
        case .noRoom: return "I couldn’t unpack it. Is your disk full? I’ll try again tomorrow, or you get it from the page."
        }
    }

    private func offer(_ v: Version) {
        reader?.news = News("CodeLurk \(v) is ready.", "It moves in when you quit, or right now. After a restart everything is as it was: your folders, your comments, and what you haven’t read yet.",
                            ("When I Quit", {}), ("Restart Now", { [weak self] in self?.updater?.restart() }), link: ("What’s new?", { [weak self] in self?.showWhatsNew() }))
    }

    /// On the gear of every window.
    func showUpdateSign() {
        var sign: String?
        switch updater?.state { case .ready(let v): sign = "CodeLurk \(v) is ready"; case .manual(let v, _): sign = "CodeLurk \(v) is out"; default: break }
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
    @objc func showWhatsNew() { if let url = updater?.page ?? URL(string: Self.releases) { reader?.openExternally(url) } }

    func validateUpdates(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(checkForUpdates):
            switch updater?.state {
            case .ready(let v): item.title = "Update to CodeLurk \(v)…"
            case .manual(let v, _): item.title = "Get CodeLurk \(v)…"
            default: item.title = "Check for Updates…"
            }
            return updater?.state != .looking && doorman == nil
        case #selector(toggleUpdates): item.state = Settings.updatesItself.value == "yes" && updater != nil ? .on : .off; return updater != nil && doorman == nil
        default: return nil
        }
    }
}
