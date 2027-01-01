import Foundation
import ReaderCore

/// The version before, kept until the new one has shown that it runs. If the new one ends twice right after its start, the old
/// one comes back by itself. Otherwise a mistake of ours could leave people with an app that can't even fetch its own repair.
///
/// The old version writes this, and the new one reads it. So its form has to stay as it is.
enum WayBack {
    private struct Note: Codable {
        /// Where the app is. There can be more than one on a Mac, and the others leave this alone.
        let app: String
        let new: String, old: String, contents: String
    }
    /// Replaced in checks.
    static var place = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("CodeLurk/before").path
    /// After how many seconds a start has gone well.
    static let patience = 10.0

    private static func note(for app: URL) -> Note? {
        let note = FileManager.default.contents(atPath: place + "/note.json").flatMap { try? JSONDecoder().decode(Note.self, from: $0) }
        return note?.app == app.path ? note : nil
    }

    /// Done by the old version, once the new one has taken its place.
    /// - Parameter old: Where the old one is now, in a folder of its own. If that is on another disk, it is copied from there.
    static func keep(_ old: URL, _ version: Version, contents: String, of app: URL, for new: Version) {
        Workspace.putAway(place)
        let folder = old.deletingLastPathComponent().path
        guard rename(folder, place) == 0 || (try? FileManager.default.copyItem(atPath: folder, toPath: place)) != nil else { Workspace.putAway(place); return }
        try? JSONEncoder().encode(Note(app: app.path, new: new.description, old: version.description, contents: contents)).write(to: URL(fileURLWithPath: place + "/note.json"))
    }

    /// What a version does first. True if the one before is back in place and opens next, so that this one has to go.
    static func isTaken(_ world: Updater.World) -> Bool {
        guard let note = note(for: world.app) else { return false }
        if note.new != world.version.description { leave(world.app); return false } // The person has put another one there.
        // One that has run for a while takes the note away. So these all ended soon.
        if Starts.bad < Starts.limit { return false }
        // If two start at the same moment, only one does this, and the other one goes as well.
        let file = place + "/note.json", taken = place + "/taken.json"
        if rename(file, taken) != 0 { return errno == ENOENT }
        let all = (try? FileManager.default.contentsOfDirectory(atPath: place)) ?? []
        guard let name = all.first(where: { $0.hasSuffix(".app") }), case let kept = URL(fileURLWithPath: place + "/" + name), let old = Version(note.old),
              AppSwap.isReal(kept, id: world.id, version: old, contents: note.contents) else { Workspace.putAway(place); return false }
        // What macOS refuses now may work at the next start. Until then the old one stays where it is.
        guard AppSwap.obstacle(at: world.app) == nil, let app = AppSwap.beside(world.app, kept) else { rename(taken, file); return false }
        let isBack = world.swap(app, world.app)
        if !isBack, !AppSwap.isUndone(app, with: world.app, id: world.id, version: world.version) { return false }
        if app != kept { try? FileManager.default.removeItem(at: app.deletingLastPathComponent()) }
        if !isBack { rename(taken, file); return false }
        defer { Workspace.putAway(place) }
        AppSwap.tellSystem(world.app)
        Starts.end()
        FailedUpdate.note(world.version, isBroken: true, isFinal: true, at: world.now())
        // The old one looks again, and says what happened.
        Settings.toldVersion.value = ""
        Settings.lastUpdateCheck.value = 0
        Settings.store.synchronize()
        world.reopen(world.app)
        return true
    }

    /// The new version runs, so nobody needs the old one any more.
    static func leave(_ app: URL) { if note(for: app) != nil { Workspace.putAway(place) } }
}

/// A new version that didn't get in, and when that was. It gets two more chances on other days, since the Mac may only have been
/// busy. And always when someone asks.
struct FailedUpdate: Equatable {
    let version: String, isBroken: Bool, times: Int, date: Double
    private static let tries = 3, day = 86_400.0

    /// Kept in the settings as one line, such as "0.4.0 broken 2 1798761600".
    static var last: FailedUpdate? {
        let parts = Settings.failedUpdate.value.split(separator: " ").map(String.init)
        guard parts.count == 4, let times = Int(parts[2]), let date = Double(parts[3]) else { return nil }
        return FailedUpdate(version: parts[0], isBroken: parts[1] == "broken", times: times, date: date)
    }
    /// - Parameter isFinal: It had moved in, and then the one before came back. So one more try makes no sense.
    static func note(_ version: Version, isBroken: Bool, isFinal: Bool = false, at now: Date) {
        let before = last.flatMap { $0.version == version.description && $0.isBroken == isBroken ? $0.times : nil } ?? 0
        Settings.failedUpdate.value = "\(version) \(isBroken ? "broken" : "refused") \(isFinal ? tries : before + 1) \(Int(now.timeIntervalSince1970))"
    }
    static func forget() { Settings.failedUpdate.value = "" }

    /// Nothing tries it again, unless someone asks.
    var isFinal: Bool { times >= Self.tries }
    func mayTryAgain(_ now: Date) -> Bool { !isFinal && !(0..<Self.day).contains(now.timeIntervalSince1970 - date) }
}
