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
        if sayWhyItIsBack(world.version) { return }
        // Not in the first minutes, which are Kevin's, nor over other news. And who didn't answer twice doesn't want to be asked.
        if Settings.updatesItself.value.isEmpty, Settings.timesAsked.value < 2, let reader, reader.tour == nil, reader.news?.card.superview == nil { ask(reader, for: wait) }
    }

    /// A new version crashed twice, so this one took its place again. People hear that at once, also without a connection, or if
    /// they don't want updates.
    private func sayWhyItIsBack(_ mine: Version) -> Bool {
        guard Settings.toldVersion.value.isEmpty, let f = FailedUpdate.last, f.isBroken, let v = Version(f.version), v > mine else { return false }
        Settings.toldVersion.value = Updater.Reason.broken.about(v)
        reader?.news = News("I’m back.", "CodeLurk \(v) doesn’t start on this Mac. That’s our fault, so I took my place again and wait for the next one.", mood: .wide, ("OK", {}))
        return true
    }

    /// Says so when the app was updated since it was last open.
    private func greet(_ version: Version?) {
        guard let version else { return }
        let last = Version(Settings.lastVersion.value)
        if last != version { Settings.lastVersion.value = version.description }
        if let last, last < version { reader?.desk.notify("Updated to CodeLurk \(version). The gear shows what’s new", canWait: true) }
    }

    /// - Parameter wait: Who is gone again before that hasn't really been asked.
    private func ask(_ r: ReaderWindow, for wait: Double) {
        let news = News("Shall I keep myself up to date?", "Once a day I’d ask GitHub for a newer CodeLurk, get it (about 3 MB), and let it move in when you quit. Nothing about your code is sent. GitHub sees your IP address, as with any download.",
                      ("Yes, Please", { [weak self] in self?.setUpdates(true) }), ("No", { [weak self] in self?.setUpdates(false) }))
        var isCounted = false
        let count = { if !isCounted { isCounted = true; Settings.timesAsked.value += 1 } }
        news.onCancel = count
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: count)
        r.news = news
    }
    private func setUpdates(_ on: Bool) {
        Settings.updatesItself.value = on ? "yes" : "no"
        for r in readers { r.news = nil }
        Settings.lastAnswer.value = 0
        if on { updater?.lookIfDue(); return }
        updater?.drop()
        Settings.toldVersion.value = ""
        showUpdateSign()
        reader?.desk.notify("Fine. You can always choose Check for Updates")
    }

    private func updateChanged(isAnswer: Bool) {
        defer { showUpdateSign() }
        guard let updater, let reader else { return }
        let page: News.Answer = ("Open the Page", { [weak self] in self?.showWhatsNew() }), ok: News.Answer = ("OK", {})
        switch updater.state {
        case .quiet: break
        case .looking: reader.news = nil; reader.desk.notify(Self.looking, stays: true); return
        case .newest:
            let mine = updater.world.version, day = updater.found.flatMap { $0.version == mine ? $0.date : nil }.flatMap(Self.day)
            // Nothing was found if the newest release has no program for this kind of Mac.
            reader.news = News("You have the newest one.", (updater.found == nil ? "At least for this kind of Mac. " : "") + "This is CodeLurk \(mine)\(day.map { ", from \($0)" } ?? ""). Carry on lurking.", mood: .happy, ok)
        case .noAnswer where !isAnswer: reader.desk.notify("No word of updates for a month. Check for Updates tells you why", canWait: true)
        case .noAnswer: reader.news = News("I couldn’t find out.", "Maybe you’re offline, or GitHub has nothing for me right now.", ("Try Again", { [weak self] in self?.checkForUpdates() }), ("Never Mind", {}))
        case .notGenuine: reader.news = News("That didn’t look right.", "What I got isn’t a real CodeLurk release, so I left it alone. The one you have is fine. Wait a few days before you download one yourself.", mood: .wide, ok)
        case .ready(let v):
            if isAnswer || updater.isUrgent { offer(v) } else if Settings.toldVersion.value != v.description { reader.desk.notify("CodeLurk \(v) is ready. It moves in when you quit", canWait: true) }
            Settings.toldVersion.value = v.description
        case .manual(let v, let why):
            // Said once by itself, or every day if it is urgent. After that, only the gear shows it, if there is something to do.
            let canDo = why.isForPerson || updater.isUrgent && why != .broken
            if isAnswer || updater.isUrgent && canDo || Settings.toldVersion.value != why.about(v) { reader.news = News("CodeLurk \(v) is out.", Self.words(why, isUrgent: updater.isUrgent), mood: .wide, canDo ? page : ok, canDo ? ("Later", {}) : nil) }
            Settings.toldVersion.value = why.about(v)
        }
        for r in readers { r.desk.endNotice(Self.looking) }
    }
    private static let hurry = "Please don’t wait. The one you have has a serious bug."
    private static func words(_ why: Updater.Reason, isUrgent: Bool) -> String {
        let end = isUrgent ? " " + hurry : ""
        switch why {
        case .readOnly: return "I can’t replace myself where I am now. Quit me, drag CodeLurk into Applications, and open it there. From then on I can." + end
        case .notAllowed: return "This Mac doesn’t let me replace myself. Get it from the page, quit me, and drag it to Applications. If you can’t, the Applications folder in your home folder will do, and there I can do it myself." + end
        case .notNow: return "It was ready to move in, but macOS said no. That may pass, so I’ll try again tomorrow. If you don’t want to wait, get it from the page." + end
        case .needs(let system): return "It needs macOS \(system.description.hasSuffix(".0") ? String(system.description.dropLast(2)) : system.description) or later." + (isUrgent ? end : " The one you have keeps working.")
        case .noRoom: return "I couldn’t unpack it. Is your disk full? Make some room and ask me again, or get it from the page." + end
        case .broken: return "But it doesn’t start on this Mac. That’s our fault, so I stay as I am and wait for the next one."
        }
    }

    private func offer(_ v: Version) {
        let f = FailedUpdate.last, didCrash = f?.isBroken == true && f?.version == v.description, isUrgent = updater?.isUrgent == true && !didCrash
        let later: News.Answer = ("When I Quit", { [weak self] in self?.updater?.isWanted = true }), now: News.Answer = ("Restart Now", { [weak self] in self?.updater?.restart() })
        let news = didCrash ? "Last time it didn’t start on this Mac. " : isUrgent ? Self.hurry + " " : updater?.found.flatMap { $0.version == v ? $0.news : nil }.map { $0.visible + " " } ?? ""
        reader?.news = News("CodeLurk \(v) is ready.", news + "It can move in when you quit, or right now. A restart keeps your folders, what you haven’t read yet, and your comments, except those on files such as .env.",
                            isUrgent ? now : later, isUrgent ? later : now, link: ("What’s new?", { [weak self] in self?.showWhatsNew() }))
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
