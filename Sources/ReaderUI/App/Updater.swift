import AppKit
import ReaderCore

/// Keeps the app up to date, if the person wants that. About once a day it asks whether there is a newer version, gets it in
/// the background, and puts it in the place of this one when the app quits. Nobody ever waits for it.
final class Updater {
    enum State: Equatable {
        case quiet, looking
        /// Answers to someone who asked.
        case newest, noAnswer, notGenuine
        /// Unpacked and checked. It moves in when the app quits.
        case ready(Version)
        /// It is there, but the person has to put it in place.
        case manual(Version, Reason)
    }
    enum Reason: Equatable {
        /// The app runs from where it can't be replaced, such as the disk image it came in, or Downloads.
        case readOnly
        /// The app belongs to someone else on this Mac, or macOS always says no.
        case notAllowed
        /// macOS said no, which may pass. It tries again on another day.
        case notNow
        case needs(Version)
        /// It couldn't be unpacked. Most likely the disk is full.
        case noRoom
        /// It doesn't start on this Mac. We made a mistake.
        case broken

        /// Whether the person can do something about it.
        var isForPerson: Bool { [.readOnly, .notAllowed, .notNow, .noRoom].contains(self) }
    }

    /// What it needs from the world. Replaced in checks.
    struct World {
        var app: URL, id: String, version: Version, address: URL, keys: [Data]
        #if arch(arm64)
        var kind = "mac-arm64"
        #else
        var kind = "mac-x64"
        #endif
        var system: Version = { let v = ProcessInfo.processInfo.operatingSystemVersion; return Version("\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)")! }()
        /// Gets a file of at most so many bytes. A polite one leaves people alone who are short of data. Answers on the main thread.
        var get: (_ url: URL, _ limit: Int, _ isPolite: Bool, _ done: @escaping (Data?) -> Void) -> Void = { Fetch.get($0, limit: $1, isPolite: $2, done: $3) }
        var now: () -> Date = Date.init
        var starts: (URL) -> Bool = AppSwap.starts
        /// Whether the app is also running a second time, from the same place.
        var isOpenTwice: (URL) -> Bool = { app in NSWorkspace.shared.runningApplications.contains { $0.processIdentifier != getpid() && $0.bundleURL?.resolvingSymlinksInPath().path == app.path } }
        var swap: (_ new: URL, _ old: URL) -> Bool = AppSwap.swap
        var quit: () -> Void = { NSApp.terminate(nil) }
        /// Opens the app again once this one is gone.
        var reopen: (URL) -> Void = AppSwap.reopen

        /// Only what we publish updates itself. The address and the keys are put into the app when it is packed, so a copy that
        /// someone built, and maybe changed, stays as it is.
        static func real(_ bundle: Bundle = .main) -> World? {
            guard let info = bundle.object(forInfoDictionaryKey: "CodeLurkUpdates") as? [String: Any], let address = (info["address"] as? String).flatMap(URL.init),
                  let keys = info["keys"] as? [String], let id = bundle.bundleIdentifier, let version = (bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String).flatMap(Version.init) else { return nil }
            return World(app: bundle.bundleURL.resolvingSymlinksInPath(), id: id, version: version, address: address, keys: keys.compactMap { Data(base64Encoded: $0) })
        }
    }

    let world: World
    private(set) var state = State.quiet
    /// Called on the main thread. True if it is the answer to someone who asked.
    var onChange: ((Bool) -> Void)?
    /// What the last proper answer was about.
    private(set) var found: Release?
    /// Something in this version can do harm, and the new one repairs it.
    var isUrgent: Bool { found?.urgentBefore.map { world.version < $0 } ?? false }
    /// The new version, until it is put in place.
    private(set) var waiting: AppSwap.Waiting?
    /// Someone who doesn't want updates looked for one, and then said yes to it.
    var isWanted = false
    private var isBusy = false, isAsked = false, restarts = false, timer: Timer?
    /// Goes up when what is under way isn't wanted any more.
    private var round = 0
    private let queue = DispatchQueue(label: "update", qos: .utility)
    private static let day = 86_400.0, retry = 4 * 3_600.0, month = 30 * day

    init(_ world: World) { self.world = world }
    deinit { timer?.invalidate() }

    /// From now on it looks by itself, if that is wanted.
    /// - Parameters:
    ///   - wait: The first seconds belong to the person.
    ///   - hour: How often it sees whether a day has passed. Many people never quit an app.
    func start(after wait: Double = 0, every hour: Double = 3_600) {
        let t = Timer(timeInterval: hour, repeats: true) { [weak self] _ in self?.lookIfDue() }
        t.tolerance = hour / 6
        RunLoop.main.add(t, forMode: .common)
        timer = t
        if wait == 0 { lookIfDue() } else { DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in self?.lookIfDue() } }
    }
    func lookIfDue() {
        // A time in the future means that the clock was wrong.
        let age = world.now().timeIntervalSince1970 - Settings.lastUpdateCheck.value
        if Settings.updatesItself.value == "yes", !(0..<Self.day).contains(age) { look(isAsked: false) }
    }

    func look(isAsked: Bool) {
        if isAsked { self.isAsked = true; state = .looking; onChange?(true) }
        if isBusy { return }
        isBusy = true
        // As if there was no answer. So if the answer makes it crash, that doesn't happen at every start.
        if !isAsked { Settings.lastUpdateCheck.value = world.now().timeIntervalSince1970 - Self.day + Self.retry }
        let round = round
        world.get(world.address, Release.maxFileSize, !isAsked) { [weak self] in if let self, self.round == round { self.received($0) } }
    }

    /// Forgets the new version that waits, or is on its way.
    func drop() {
        round += 1
        (isBusy, isAsked, state) = (false, false, .quiet)
        forgetWaiting()
    }
    private func forgetWaiting() {
        if let place = waiting?.place { try? FileManager.default.removeItem(at: place) }
        waiting = nil
    }

    private func received(_ file: Data?) {
        guard let file else { done(.noAnswer); return }
        let release: Release
        do { release = try Release(file, from: world.address, for: world.kind, app: world.id, keys: world.keys) } catch {
            if case Release.Problem.notForThis = error { isNewest(nil) } else { done(.notGenuine) }
            return
        }
        let new = release.version
        if let waiting, new < waiting.version { forgetWaiting() } // We took it back, so something is wrong with it.
        guard new > world.version else { isNewest(release); return }
        found = release
        // It may be weeks until the app quits. Something newer still takes the place of what is waiting.
        if let waiting, !(new > waiting.version), waiting.contents == release.contents { done(.ready(waiting.version)); return }
        if let needs = release.needs, needs > world.system { done(.manual(new, .needs(needs))); return }
        if let reason = AppSwap.obstacle(at: world.app) { done(.manual(new, reason)); return }
        if let f = FailedUpdate.last, f.version == new.description, !isAsked, !f.mayTryAgain(world.now()) { done(.manual(new, f.isBroken ? .broken : f.isFinal ? .notAllowed : .notNow)); return }
        // Someone who only opens the app for a few seconds each time shouldn't download it every time.
        Settings.lastUpdateCheck.value = world.now().timeIntervalSince1970 - Self.day + Self.retry
        let round = round
        world.get(release.url, release.size, !isAsked) { [weak self] data in
            guard let self, self.round == round else { return }
            guard let data else { self.done(.noAnswer); return }
            let world = self.world
            // What already waits stays until this one is ready.
            self.queue.async {
                let isRight = release.matches(data), unpacked = isRight ? AppSwap.unpack(data, id: world.id, version: new, contents: release.contents, beside: world.app) : nil
                let starts = unpacked.map { world.starts($0.app) } ?? false
                DispatchQueue.main.async {
                    guard self.round == round, starts else {
                        if let unpacked { try? FileManager.default.removeItem(at: unpacked.place) }
                        if self.round != round { return }
                        if unpacked != nil { FailedUpdate.note(new, isBroken: true, at: world.now()) }
                        self.done(unpacked != nil ? .manual(new, .broken) : isRight ? .manual(new, .noRoom) : .notGenuine)
                        return
                    }
                    self.forgetWaiting()
                    self.waiting = unpacked
                    self.done(.ready(new))
                }
            }
        }
    }
    private func isNewest(_ release: Release?) {
        found = release
        // What was told about may have been taken back, and so may one that didn't start.
        Settings.toldVersion.value = ""
        FailedUpdate.forget()
        done(.newest)
    }

    private func done(_ new: State) {
        let wasAsked = isAsked, now = world.now().timeIntervalSince1970, isAnswer = new != .noAnswer && new != .notGenuine
        isBusy = false
        isAsked = false
        // Without a proper answer it tries again a little later.
        Settings.lastUpdateCheck.value = isAnswer ? now : now - Self.day + Self.retry
        if isAnswer || Settings.lastAnswer.value == 0 { Settings.lastAnswer.value = now }
        // Something may keep it from ever hearing of a new version. That is worth a word, once a month.
        let isLate = now - Settings.lastAnswer.value > Self.month
        if isLate { Settings.lastAnswer.value = now }
        switch new {
        case .ready, .manual: state = new
        default: state = wasAsked ? new : waiting.map { .ready($0.version) } ?? (isLate ? .noAnswer : .quiet)
        }
        onChange?(wasAsked)
    }

    /// An app that always crashes never gets to where a new version moves in, and maybe not even to looking for one. So after
    /// two bad ends it does both before anything else, but once in an hour at most. True if a new one is in place and opens next.
    /// - Parameters:
    ///   - patience: So many seconds it waits for an answer. There is no window yet.
    ///   - more: And so many more if a new version is on its way, since this one is of little use.
    static func rescue(_ world: World, patience: Double = 10, more: Double = 50) -> Bool {
        let now = world.now().timeIntervalSince1970
        guard Starts.bad >= Starts.limit, Settings.updatesItself.value == "yes", !(0..<3_600).contains(now - Settings.lastRescue.value) else { return false }
        Settings.lastRescue.value = now
        Settings.store.synchronize()
        let u = Updater(world), began = ProcessInfo.processInfo.systemUptime
        u.look(isAsked: false)
        while u.isBusy, ProcessInfo.processInfo.systemUptime - began < (u.found == nil ? patience : patience + more) { RunLoop.main.run(mode: .default, before: Date() + 0.05) }
        if u.install() { world.reopen(world.app); return true }
        if case .manual = u.state { Settings.lastUpdateCheck.value = 0 } // It says so as soon as there is a window.
        return false
    }

    /// Quits, and opens the new version.
    func restart() {
        restarts = true
        isWanted = true
        world.quit()
        DispatchQueue.main.async { [weak self] in self?.restarts = false } // Something kept it open.
    }

    /// What the app does when it quits. True if the new version is in place.
    @discardableResult
    func install() -> Bool {
        // One that didn't run here before only gets in with a clear yes.
        let failed = FailedUpdate.last, isSuspect = failed.map { $0.isBroken && $0.isFinal && $0.version == waiting?.version.description } ?? false
        let hadOne = waiting != nil && (isWanted || Settings.updatesItself.value == "yes" && !isSuspect), ok = hadOne && moveIn()
        // The next start looks again, and says what is wrong. Otherwise nobody would know that it didn't work.
        if hadOne, !ok {
            Settings.lastUpdateCheck.value = 0
            // The first time, and once it has given up. And someone without updates finds it on the gear.
            if Settings.updatesItself.value == "yes", FailedUpdate.last?.times != 2 { Settings.toldVersion.value = "" }
        }
        if let waiting, !AppSwap.isUndone(waiting.app, with: world.app, id: world.id, version: world.version) { self.waiting = nil; return false }
        if let waiting { Workspace.discard(waiting.place.path) }
        Workspace.discardOwnFolders(AppSwap.ownFolders) // Whatever isn't finished.
        waiting = nil
        if restarts { world.reopen(world.app) }
        return ok
    }

    private func moveIn() -> Bool {
        // The person may have put another version there meanwhile, or thrown the app away. A second copy that is still running needs its files.
        guard let waiting, AppSwap.version(of: world.app, id: world.id) == world.version, !world.isOpenTwice(world.app) else { return false }
        // It may have been waiting for weeks. Something may have cleaned up there, or put its own program in the place of ours.
        func isReal(_ app: URL) -> Bool { AppSwap.isReal(app, id: world.id, version: waiting.version, contents: waiting.contents) }
        guard isReal(waiting.app) else { return false }
        let old = Release.sum(of: world.app)
        var ok = world.swap(waiting.app, world.app)
        if ok, !isReal(world.app) { ok = false; _ = world.swap(waiting.app, world.app) } // Even in that very moment.
        if !ok { FailedUpdate.note(waiting.version, isBroken: false, at: world.now()); return false }
        FailedUpdate.forget()
        Starts.end()
        if let old { WayBack.keep(waiting.app, world.version, contents: old, of: world.app, for: waiting.version) }
        AppSwap.tellSystem(world.app)
        return true
    }
}
