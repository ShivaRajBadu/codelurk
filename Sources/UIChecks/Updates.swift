import AppKit
import CryptoKit
import ReaderCore
@testable import ReaderUI

/// New versions of the app: getting, checking and putting them in place, and what people see of it. The apps here are made
/// up, signed with a throwaway key, and never leave the test folder.
func checkUpdates() {
    let key = P256.Signing.PrivateKey(), id = "test.codelurk.made-up", home = dir + "/updates", app = URL(fileURLWithPath: home + "/Applications/CodeLurk.app")
    let base = "https://example.invalid/latest/", address = URL(string: base + "latest.txt")!
    func v(_ s: String) -> Version { Version(s)! }
    let kind = Updater.World(app: app, id: id, version: v("1"), address: address, keys: []).kind
    try? fm.createDirectory(atPath: home, withIntermediateDirectories: true)

    // Made-up apps. They hold a program that really runs.
    let program = home + "/program"
    write("updates/program.c", "#include <signal.h>\nint main(int n, char **a) { if (n > 1 && BROKEN) raise(SIGKILL); return n > 1 ? 0 : 7; }\n")
    for (name, broken) in [(program, "0"), (program + "-broken", "1")] { run("/usr/bin/cc", ["-arch", "arm64", "-arch", "x86_64", "-DBROKEN=" + broken, "-o", name, home + "/program.c"]) }
    func make(_ version: String, id: String = id, at path: String, signed: Bool = true, broken: Bool = false) {
        try? fm.removeItem(atPath: path); try! fm.createDirectory(atPath: path + "/Contents/MacOS", withIntermediateDirectories: true); try! fm.createDirectory(atPath: path + "/Contents/Resources", withIntermediateDirectories: true)
        let info: [String: Any] = ["CFBundleIdentifier": id, "CFBundleShortVersionString": version, "CFBundleExecutable": "Made", "CFBundlePackageType": "APPL"]
        try! PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: URL(fileURLWithPath: path + "/Contents/Info.plist"))
        try! fm.copyItem(atPath: broken ? program + "-broken" : program, toPath: path + "/Contents/MacOS/Made"); try! version.write(toFile: path + "/Contents/Resources/words.txt", atomically: true, encoding: .utf8)
        if signed { run("/usr/bin/codesign", ["--force", "--sign", "-", path]) }
    }
    /// Zips what is made in a folder of its own, and keeps in mind what stands for the app in there.
    var sums: [Data: String] = [:]
    func zip(_ name: String, _ fill: (String) -> Void) -> Data {
        let folder = home + "/zips/" + name; try! fm.createDirectory(atPath: folder, withIntermediateDirectories: true); fill(folder)
        run("/usr/bin/ditto", ["-c", "-k", folder, folder + ".zip"]); let zip = fm.contents(atPath: folder + ".zip")!
        sums[zip] = (try! fm.contentsOfDirectory(atPath: folder)).sorted().first { $0.hasSuffix(".app") }.flatMap { Release.sum(of: URL(fileURLWithPath: folder + "/" + $0)) }; return zip
    }
    func signed(_ text: String, by k: P256.Signing.PrivateKey? = nil) -> Data { Data((try! (k ?? key).signature(for: Data(text.utf8)).rawRepresentation.base64EncodedString() + "\n" + text).utf8) }
    func latest(_ version: String, _ download: Data, needs: String = "13.0", system: String? = nil, contents: String? = nil, urgent: String = "0.1", by k: P256.Signing.PrivateKey? = nil) -> Data {
        let sum = SHA256.hash(data: download).map { String(format: "%02x", $0) }.joined()
        return signed(#"{"app":"\#(id)","files":{"\#(system ?? kind)":{"version":"\#(version)","date":"2027-01-31","news":"Reads minds.","page":"https://example.invalid/new/\#(version)","url":"\#(version).zip","size":\#(download.count),"sha256":"\#(sum)","contents":"\#(contents ?? sums[download] ?? sum)","needs":"\#(needs)","urgentBefore":"\#(urgent)"},"else":"here"}}"#, by: k)
    }

    // The world around it
    var web: [String: Data] = [:], asked: [String] = [], polite: [Bool] = [], hold: [() -> Void]?, started: [String] = [], now = Date(timeIntervalSince1970: 2_000_000_000), isTwice = false, quits = 0, reopened: [URL] = []
    var world = Updater.World(app: app, id: id, version: v("0.3.0"), address: address, keys: [key.publicKey.rawRepresentation])
    check(world.isOpenTwice(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")) && !world.isOpenTwice(app), "a copy that is open a second time is noticed")
    world.system = v("15.2"); world.now = { now }; world.isOpenTwice = { _ in isTwice }; world.starts = { u in let s = version(u) ?? "nothing"; DispatchQueue.main.async { started.append(s) }; return true }; world.quit = { quits += 1 }; world.reopen = { reopened.append($0) }
    world.get = { url, limit, isPolite, done in
        let name = String(url.absoluteString.dropFirst(base.count)), data = web[name].flatMap { $0.count <= limit ? $0 : nil }
        asked.append(name); polite.append(isPolite)
        let answer = { DispatchQueue.main.async { done(data) } }
        if hold != nil { hold!.append(answer) } else { answer() }
    }
    /// Where new versions are unpacked, and wait.
    func places() -> [String] { let all = (Workspace.ownFolder("") as NSString).deletingLastPathComponent; return ((try? fm.contentsOfDirectory(atPath: all)) ?? []).filter { $0.hasPrefix("\(getpid())-update") }.map { all + "/" + $0 } }
    func failed(_ isBroken: Bool, _ times: Int = 1) -> Bool { let f = FailedUpdate.last; return f?.version == "0.4.0" && f?.isBroken == isBroken && f?.times == times }
    /// A fresh app in place, and an updater that never looked.
    func fresh(_ change: (inout Updater.World) -> Void = { _ in }) -> Updater {
        for s in [Settings.updatesItself, Settings.failedUpdate, Settings.toldVersion] { s.value = "" }
        Settings.lastUpdateCheck.value = 0; Settings.lastAnswer.value = 0; started = []; asked = []; polite = []; isTwice = false; quits = 0; reopened = []; hold = nil
        WayBack.leave(app); make("0.3.0", at: app.path)
        var w = world; change(&w); let u = Updater(w); u.isWanted = true; return u
    }
    func settled(_ u: Updater, _ s: Updater.State) -> Bool { wait(nil, timeout: 10) { u.state != .looking && u.state == s }; if u.state != s { print("      it is \(u.state)") }; return u.state == s }
    func version(_ u: URL = app) -> String? { AppSwap.version(of: u, id: id)?.description }
    func words(_ u: URL = app) -> String? { try? String(contentsOf: u.appendingPathComponent("Contents/Resources/words.txt"), encoding: .utf8) }
    func look(_ u: Updater, _ s: Updater.State) -> Bool { u.look(isAsked: true); return settled(u, s) }
    var gone: Bool { places().isEmpty }

    let newer = zip("newer") { make("0.4.0", at: $0 + "/CodeLurk.app") }
    func isReal(_ u: URL = app) -> Bool { AppSwap.isReal(u, id: id, version: v("0.4.0"), contents: sums[newer]!) }
    // Nothing new
    var u = fresh(); web = ["latest.txt": latest("0.3.0", newer)]
    check(look(u, .newest) && asked == ["latest.txt"] && u.waiting == nil, "with the newest version nothing is downloaded")
    web = ["latest.txt": latest("0.2.9", newer), "0.2.9.zip": newer]; check(look(u, .newest) && u.waiting == nil, "it never goes back to an older one")

    // Something new
    web = ["latest.txt": latest("0.4.0", newer), "0.4.0.zip": newer]
    u = fresh(); check(look(u, .ready(v("0.4.0"))) && asked == ["latest.txt", "0.4.0.zip"] && version() == "0.3.0", "a newer one is fetched, and nothing changes while the app is open")
    check(u.found?.page.absoluteString == "https://example.invalid/new/0.4.0" && u.found?.news == "Reads minds.", "with what is new in it"); check(started == ["0.4.0"], "it has shown that it starts by then \(started)")
    check(AppSwap.starts(u.waiting!.app) && !AppSwap.starts(URL(fileURLWithPath: home + "/none.app")), "asked whether it can start, it says yes"); check(isReal(u.waiting!.app), "which changes nothing in it")
    let start = Date(); check(u.install() && version() == "0.4.0" && words() == "0.4.0" && isReal(), "when the app quits, it moves in (\(version() ?? "nothing"))"); print(String(format: "      moving in took %.1f ms", Date().timeIntervalSince(start) * 1000))
    let p = Process(); p.executableURL = app.appendingPathComponent("Contents/MacOS/Made"); try! p.runToEnd(); check(p.terminationStatus == 7, "and runs")
    check((try? fm.contentsOfDirectory(atPath: home + "/Applications")) == ["CodeLurk.app"], "alone in its folder"); wait("nothing is left behind") { gone }
    check(reopened.isEmpty && !u.install(), "once, and the app stays closed")
    u = fresh(); _ = look(u, .ready(v("0.4.0"))); do {
        let waits = u.waiting!.app, over = DispatchSemaphore(value: 0), ended = DispatchSemaphore(value: 0); var looks = 0, without = 0, ok = true
        Thread.detachNewThread { repeat { looks += 1; if access(app.path + "/Contents/Info.plist", F_OK) != 0 { without += 1 } } while over.wait(timeout: .now()) == .timedOut; ended.signal() }
        // What the folder says, and where the name leads. macOS 26 was seen to mix them up.
        func listed(_ u: URL) -> UInt64? { guard let d = opendir(u.deletingLastPathComponent().path) else { return nil }; defer { closedir(d) }; while let e = readdir(d) { if withUnsafePointer(to: &e.pointee.d_name, { $0.withMemoryRebound(to: CChar.self, capacity: 1024) { String(cString: $0) } }) == "CodeLurk.app" { return e.pointee.d_ino } }; return nil }
        func found(_ u: URL) -> UInt64? { var s = stat(); return stat(u.path, &s) == 0 ? s.st_ino : nil }
        let both = [found(app), found(waits)]; var mixed = 0
        for i in 1...100 { ok = AppSwap.swap(waits, with: app) && ok; if [listed(app), listed(waits)] != (i % 2 == 0 ? both : both.reversed()) || [found(app), found(waits)] != [listed(app), listed(waits)] { mixed += 1 } }
        over.signal(); ended.wait(); check(ok && version() == "0.3.0" && without == 0 && looks > 100, "while they change places, there is always one (\(looks) looks)"); check(mixed == 0, "and each name leads to the right one (\(mixed) wrong)")
    }
    u = fresh(); _ = look(u, .ready(v("0.4.0"))); u.restart(); check(quits == 1 && version() == "0.3.0", "to restart, it quits first"); u.install(); check(version() == "0.4.0" && reopened == [app], "and the new one opens"); wait("nothing is left of all this") { gone }

    // Fakes and damage
    func refuses(_ name: String, _ latest: Data, _ download: Data? = nil, _ state: Updater.State = .notGenuine) { web = ["latest.txt": latest]; web["0.4.0.zip"] = download; let u = fresh(); check(look(u, state) && u.waiting == nil && gone && !u.install() && version() == "0.3.0", name) }
    refuses("a file signed with another key is refused", latest("0.4.0", newer, by: P256.Signing.PrivateKey()), newer); check(asked == ["latest.txt"], "before anything is downloaded")
    refuses("so is a page of a hotel", Data("<html>Welcome! Room number?</html>\n".utf8), newer)
    var other = newer; other[other.count / 2] ^= 1; refuses("a download with one changed bit is refused", latest("0.4.0", newer), other)
    let odd: [(String, Data)] = [
        ("something else than a zip", Data("not a zip".utf8)), ("an empty zip", Data([80, 75, 5, 6]) + Data(count: 18)), ("a zip without an app", zip("text") { try! "x".write(toFile: $0 + "/read me.txt", atomically: true, encoding: .utf8) }),
        ("another app", zip("another") { make("0.4.0", id: "test.other", at: $0 + "/CodeLurk.app") }), ("another version", zip("version") { make("0.3.9", at: $0 + "/CodeLurk.app") }),
        ("two apps", zip("two") { make("0.4.0", at: $0 + "/A.app"); make("0.4.0", at: $0 + "/B.app") }), ("an app without a signature", zip("unsigned") { make("0.4.0", at: $0 + "/CodeLurk.app", signed: false) }),
        ("an app that was changed after it was signed", zip("changed") { make("0.4.0", at: $0 + "/CodeLurk.app"); try! "other".write(toFile: $0 + "/CodeLurk.app/Contents/Resources/words.txt", atomically: true, encoding: .utf8) }),
        ("an app with a file too many", zip("more") { make("0.4.0", at: $0 + "/CodeLurk.app"); try! "x".write(toFile: $0 + "/CodeLurk.app/Contents/Resources/more.txt", atomically: true, encoding: .utf8) }),
        ("an app with a file missing", zip("less") { make("0.4.0", at: $0 + "/CodeLurk.app"); try! fm.removeItem(atPath: $0 + "/CodeLurk.app/Contents/Resources/words.txt") }),
    ]
    for (name, data) in odd { refuses("a mistake of our own is noticed: " + name, latest("0.4.0", data), data, .manual(v("0.4.0"), .noRoom)) }
    // Another program on this Mac may put its own file in the place of the download, just before that is unpacked.
    let foreign = zip("foreign") { make("0.4.0", at: $0 + "/CodeLurk.app"); try! "mine".write(toFile: $0 + "/CodeLurk.app/Contents/Resources/words.txt", atomically: true, encoding: .utf8); run("/usr/bin/codesign", ["--force", "--sign", "-", $0 + "/CodeLurk.app"]) }
    let taken = AppSwap.unpack(foreign, id: id, version: v("0.4.0"), contents: sums[foreign]!, beside: app); if let taken { try! fm.removeItem(at: taken.place) }
    check(taken != nil && AppSwap.unpack(foreign, id: id, version: v("0.4.0"), contents: sums[newer]!, beside: app) == nil && gone, "what is unpacked has to be what was signed, not only look like it")

    refuses("also if the signed file itself says so", latest("0.4.0", foreign, contents: sums[newer]!), foreign, .manual(v("0.4.0"), .noRoom))

    // No answer, and when it tries again
    u = fresh(); web = [:]; check(look(u, .noAnswer), "without a connection it says so"); web = ["latest.txt": latest("0.4.0", newer)]; check(look(u, .noAnswer) && gone, "also if only the download fails")
    web = ["latest.txt": latest("0.3.0", newer)]; u = fresh(); u.lookIfDue(); check(asked.isEmpty, "without a yes, it never asks by itself"); Settings.updatesItself.value = "no"; u.lookIfDue(); check(asked.isEmpty, "nor after a no")
    Settings.updatesItself.value = "yes"; u.start(); check(asked == ["latest.txt"] && polite == [true], "after a yes it does, but leaves people alone who are short of data"); wait(nil) { Settings.lastUpdateCheck.value == now.timeIntervalSince1970 }; check(u.state == .quiet, "and says nothing if nothing is new")
    u.lookIfDue(); now += 23 * 3600; u.lookIfDue(); check(asked.count == 1, "not twice in a day"); now += 3601; u.lookIfDue(); wait("but the next day") { asked.count == 2 }; wait(nil) { Settings.lastUpdateCheck.value > now.timeIntervalSince1970 - 1 }
    web = [:]; now += 86_401; u.lookIfDue(); wait(nil) { asked.count == 3 }; spin(0.05); check(u.state == .quiet, "no connection is no news"); now += 3 * 3600; u.lookIfDue(); check(asked.count == 3, "it doesn't try again right away"); now += 3601; u.lookIfDue(); check(asked.count == 4, "but after a few hours"); spin(0.05)
    web = ["latest.txt": latest("0.3.0", newer)]; now += 86_401; u.lookIfDue(); wait(nil) { asked.count == 5 }; spin(0.05); now -= 400 * 86_400; u.lookIfDue(); check(asked.count == 6, "a clock that was wrong doesn't stop it"); spin(0.05)
    web = [:]; var silent: [Int] = []; u.onChange = { _ in if u.state == .noAnswer { silent.append(asked.count) } }; for _ in 0..<64 { now += 86_401; let n = asked.count; u.lookIfDue(); wait(nil) { asked.count == n + 1 }; spin(0.01) }; check(silent.count == 2 && u.state == .quiet, "if nothing answers for a month, it says so once a month \(silent)")
    web = ["latest.txt": latest("0.3.0", newer)]; now += 86_401; u.lookIfDue(); wait(nil) { Settings.lastAnswer.value == now.timeIntervalSince1970 }; web = [:]; for _ in 0..<29 { now += 86_401; let n = asked.count; u.lookIfDue(); wait(nil) { asked.count == n + 1 }; spin(0.01) }; check(silent.count == 2, "but not before \(silent)")
    u = fresh(); Settings.updatesItself.value = "yes"; u.start(after: 0.2); spin(0.05); check(asked.isEmpty, "it can leave the first seconds to the person"); wait("and looks after them") { asked.count == 1 }
    web = ["latest.txt": latest("0.4.0", newer), "0.4.0.zip": newer]; u = fresh(); Settings.updatesItself.value = "yes"; u.start(every: 0.05); check(settled(u, .ready(v("0.4.0"))) && polite == [true, true], "getting the new version is just as polite"); spin(0.15); check(asked.count == 2, "an app that is never quit looks once a day, not every hour"); now += 86_401; wait("and it does so by itself") { asked.count == 3 }
    u.drop(); u = fresh()

    u = fresh(); Settings.updatesItself.value = "yes"; hold = []; u.lookIfDue(); u = Updater(world); u.lookIfDue(); check(asked.count == 1, "if the answer makes it crash, it doesn’t ask again at every start"); now += 4 * 3600 + 1; u.lookIfDue(); check(asked.count == 2, "but some hours later"); hold = nil; u.drop()

    // Asking twice
    u = fresh(); web = ["latest.txt": latest("0.4.0", newer), "0.4.0.zip": newer]; Settings.updatesItself.value = "yes"; hold = []; var answers: [Bool] = []; u.onChange = { answers.append($0) }
    u.lookIfDue(); u.look(isAsked: true); u.look(isAsked: true); check(asked.count == 1 && u.state == .looking, "asking during a look doesn't start another"); let held = hold!; hold = nil; held.forEach { $0() }
    check(settled(u, .ready(v("0.4.0"))) && answers.last == true, "and still gets an answer")
    // Quitting too early
    var isStarting = false; u = fresh { $0.starts = { _ in DispatchQueue.main.async { isStarting = true }; usleep(500_000); return true } }; web = ["latest.txt": latest("0.4.0", newer), "0.4.0.zip": newer]; Settings.updatesItself.value = "yes"; u.lookIfDue(); wait("it is on its way") { isStarting }
    let noted = Settings.lastUpdateCheck.value; check(!u.install() && version() == "0.3.0", "when the app quits before that is done, it stays as it is"); wait("and leaves nothing behind") { gone }
    _ = settled(u, .ready(v("0.4.0"))); Settings.lastUpdateCheck.value = noted; u.drop() // In here, the one that quit goes on.
    u = Updater(world); u.isWanted = true; asked = []; u.lookIfDue(); spin(0.05); check(asked.isEmpty, "the next time it doesn't start over at once"); now += 4 * 3600 + 1; u.lookIfDue(); check(settled(u, .ready(v("0.4.0"))) && u.install() && version() == "0.4.0", "but some hours later")
    u = fresh(); _ = look(u, .ready(v("0.4.0")))
    // Something newer while one waits
    let newest = zip("newest") { make("0.5.0", at: $0 + "/CodeLurk.app") }; web = ["latest.txt": latest("0.4.0", newer), "0.4.0.zip": newer]
    asked = []; _ = look(u, .ready(v("0.4.0"))); check(asked == ["latest.txt"], "what waits isn't fetched again"); web = [:]; u.look(isAsked: false); wait(nil) { asked.count == 2 }; spin(0.05); check(u.state == .ready(v("0.4.0")), "and stays ready without a connection")
    web = ["latest.txt": latest("0.5.0", newest), "0.5.0.zip": newest]; check(look(u, .ready(v("0.5.0"))) && u.install() && version() == "0.5.0", "but something newer takes its place")

    let repaired = zip("repaired") { make("0.4.0", at: $0 + "/CodeLurk.app"); try! "repaired".write(toFile: $0 + "/CodeLurk.app/Contents/Resources/words.txt", atomically: true, encoding: .utf8); run("/usr/bin/codesign", ["--force", "--sign", "-", $0 + "/CodeLurk.app"]) }
    web = ["latest.txt": latest("0.4.0", newer), "0.4.0.zip": newer]; u = fresh(); _ = look(u, .ready(v("0.4.0"))); web = ["latest.txt": latest("0.4.0", repaired), "0.4.0.zip": repaired]; check(look(u, .ready(v("0.4.0"))) && places().count == 1 && u.install() && words() == "repaired", "so does one that was repaired under the same number")

    // Taken back
    web = ["latest.txt": latest("0.4.0", newer), "0.4.0.zip": newer]; u = fresh(); _ = look(u, .ready(v("0.4.0"))); web["latest.txt"] = latest("0.3.0", newer); u.look(isAsked: false); check(settled(u, .quiet) && u.waiting == nil && gone && !u.install() && version() == "0.3.0" && Settings.toldVersion.value.isEmpty, "a version that we took back doesn’t move in")
    web = ["latest.txt": latest("0.5.0", newest), "0.5.0.zip": newest, "0.4.0.zip": newer]; u = fresh(); _ = look(u, .ready(v("0.5.0"))); web["latest.txt"] = latest("0.4.0", newer); check(look(u, .ready(v("0.4.0"))) && u.install() && version() == "0.4.0", "but the one before it does")
    // One that can't start
    let broken = zip("broken") { make("0.4.0", at: $0 + "/CodeLurk.app", broken: true) }; web = ["latest.txt": latest("0.4.0", broken), "0.4.0.zip": broken]; u = fresh { $0.starts = AppSwap.starts }; check(look(u, .manual(v("0.4.0"), .broken)) && gone && !u.install() && version() == "0.3.0", "a version that can’t start never takes the place of one that does")
    func byItself(_ u: Updater, _ s: Updater.State) -> Bool { asked = []; Settings.lastUpdateCheck.value = -1; u.look(isAsked: false); wait(nil) { Settings.lastUpdateCheck.value == now.timeIntervalSince1970 }; return settled(u, s) }
    let bad = Updater.State.manual(v("0.4.0"), .broken); check(byItself(u, bad) && asked == ["latest.txt"] && failed(true), "and isn’t fetched again on the same day"); now += 86_401; check(byItself(u, bad) && asked.count == 2 && failed(true, 2), "but on the next, for the Mac may only have been busy"); now += 86_401; _ = byItself(u, bad); now += 86_401; check(byItself(u, bad) && asked == ["latest.txt"] && failed(true, 3), "three times at most")
    asked = []; check(look(u, bad) && asked.count == 2, "unless someone asks"); web["latest.txt"] = latest("0.4.0", newer); web["0.4.0.zip"] = newer; check(look(u, .ready(v("0.4.0"))) && u.install() && version() == "0.4.0" && Settings.failedUpdate.value.isEmpty, "and if it works then, all is forgiven")
    // What waits stays until the next one is ready
    web = ["latest.txt": latest("0.4.0", newer), "0.4.0.zip": newer]; u = fresh { $0.starts = AppSwap.starts }; _ = look(u, .ready(v("0.4.0"))); let bad5 = zip("broken 5") { make("0.5.0", at: $0 + "/CodeLurk.app", broken: true) }; web = ["latest.txt": latest("0.5.0", bad5), "0.5.0.zip": bad5]; check(look(u, .manual(v("0.5.0"), .broken)) && places().count == 1 && u.install() && version() == "0.4.0", "if the next one doesn’t start, the one that waits still moves in"); wait(nil) { gone }
    u = fresh(); web = ["latest.txt": latest("0.5.0", newest), "0.5.0.zip": newest]; check(look(u, .ready(v("0.5.0"))) && u.install() && version() == "0.5.0", "the next one is")
    // Only looked
    web = ["latest.txt": latest("0.4.0", newer), "0.4.0.zip": newer]; u = fresh(); u.isWanted = false; Settings.updatesItself.value = "no"; Settings.toldVersion.value = "0.4.0"; _ = look(u, .ready(v("0.4.0"))); check(!u.install() && version() == "0.3.0" && Settings.toldVersion.value == "0.4.0", "someone who doesn’t want updates and only looks doesn’t get one"); wait(nil) { gone }
    u = fresh(); u.isWanted = false; Settings.updatesItself.value = "no"; _ = look(u, .ready(v("0.4.0"))); u.restart(); check(u.install() && version() == "0.4.0" && reopened == [app], "until they say yes to it")
    u = fresh { $0.swap = { _, _ in false } }; u.isWanted = false; Settings.updatesItself.value = "no"; Settings.toldVersion.value = "0.4.0"; _ = look(u, .ready(v("0.4.0"))); u.restart(); check(!u.install() && version() == "0.3.0" && reopened == [app] && Settings.toldVersion.value == "0.4.0" && Settings.lastUpdateCheck.value == 0, "if macOS says no to that, the old one opens again, and the gear still shows that there is one")
    u = fresh(); _ = look(u, .ready(v("0.4.0"))); u.restart(); spin(0.02); check(u.install() && reopened.isEmpty, "if something kept the app open after all, it doesn’t open again much later")
    // Turned off
    web = ["latest.txt": latest("0.4.0", newer), "0.4.0.zip": newer]; u = fresh(); _ = look(u, .ready(v("0.4.0"))); u.drop(); check(u.state == .quiet && gone && !u.install() && version() == "0.3.0", "what waits can be dropped")
    for step in 1...2 { u = fresh(); hold = []; u.look(isAsked: false); if step == 2 { let first = hold!; hold = []; first.forEach { $0() }; wait(nil) { !hold!.isEmpty } }; u.drop(); let held = hold!; hold = nil; held.forEach { $0() }; spin(0.4); check(u.state == .quiet && u.waiting == nil && gone, "also while it is on its way (\(step))") }
    isStarting = false; u = fresh { $0.starts = { _ in DispatchQueue.main.async { isStarting = true }; usleep(200_000); return true } }; u.look(isAsked: false); wait(nil) { isStarting }; u.drop(); check(look(u, .ready(v("0.4.0"))), "and asking right after that starts over"); spin(0.3); check(u.waiting.map { isReal($0.app) } == true && u.install() && version() == "0.4.0", "without mixing them up")
    // Changed in the very moment when it moves in
    u = fresh { $0.swap = { new, old in let ok = AppSwap.swap(new, with: old); if version(old) == "0.4.0" { try! "mine".write(toFile: old.path + "/Contents/Resources/words.txt", atomically: true, encoding: .utf8) }; return ok } }
    _ = look(u, .ready(v("0.4.0"))); check(!u.install() && version() == "0.3.0" && words() == "0.3.0", "if something else is there after the move, the old one comes back"); wait(nil) { gone }

    // Damage in the half for the other kind of Mac. Nobody would notice until they move to one.
    #if arch(arm64)
    let half = "x86_64"
    #else
    let half = "arm64"
    #endif
    make("0.4.0", at: home + "/half/CodeLurk.app"); let inside = URL(fileURLWithPath: home + "/half/CodeLurk.app"), file = inside.appendingPathComponent("Contents/MacOS/Made"); func whole() -> Bool { AppSwap.isReal(inside, id: id, version: v("0.4.0"), contents: Release.sum(of: inside)!) }
    run("/usr/bin/lipo", [file.path, "-thin", half, "-output", home + "/half.thin"]); var bytes = try! Data(contentsOf: file); let wasWhole = whole(), at = bytes.range(of: try! Data(contentsOf: URL(fileURLWithPath: home + "/half.thin")).prefix(4096))!.lowerBound + 4200; bytes[at] ^= 1; try! bytes.write(to: file); check(wasWhole && !whole(), "damage in the half for the other kind of Mac counts too")

    // The person has to do it
    web = ["latest.txt": latest("0.4.0", newer), "0.4.0.zip": newer]
    func byHand(_ name: String, _ why: Updater.Reason, _ u: Updater) { check(look(u, .manual(v("0.4.0"), why)) && asked == ["latest.txt"] && !u.install() && version() == "0.3.0", name) }
    web["latest.txt"] = latest("0.4.0", newer, needs: "15.3"); byHand("a version for a newer macOS isn't fetched", .needs(v("15.3")), fresh()); web["latest.txt"] = latest("0.4.0", newer, needs: "15.2"); u = fresh(); check(look(u, .ready(v("0.4.0"))), "for this very one it is"); u.install()
    web["latest.txt"] = latest("0.4.0", newer, system: "linux-x64"); u = fresh(); check(look(u, .newest) && asked == ["latest.txt"], "a release for other systems is none for this Mac"); web["latest.txt"] = latest("0.4.0", newer)
    u = fresh(); chmod(home + "/Applications", 0o555); byHand("in a folder that belongs to someone else, it says so", .notAllowed, u); chmod(home + "/Applications", 0o755)
    u = fresh { $0.app = URL(fileURLWithPath: "/private/var/folders/x/AppTranslocation/1234/d/CodeLurk.app") }; check(look(u, .manual(v("0.4.0"), .readOnly)), "nor can it be replaced where macOS runs a fresh download")
    check(["Downloads", "Desktop/tools", "Documents", "downloads", "Library/Mobile Documents/com~apple~CloudDocs"].allSatisfy { AppSwap.obstacle(at: URL(fileURLWithPath: NSHomeDirectory() + "/\($0)/CodeLurk.app")) == .readOnly } && AppSwap.obstacle(at: app) == nil, "nor in a folder where macOS would ask the person first")
    check(AppSwap.obstacle(at: URL(fileURLWithPath: "/System/Applications/Calculator.app")) == .readOnly && AppSwap.obstacle(at: URL(fileURLWithPath: home + "/none.app")) == .readOnly, "nor on a disk that can only be read")

    // What happens between the download and the end
    func ready() -> Updater { let u = fresh(); _ = look(u, .ready(v("0.4.0"))); return u }
    u = ready(); make("0.3.5", at: app.path); check(!u.install() && version() == "0.3.5", "a version that the person put there meanwhile stays")
    u = ready(); try? fm.removeItem(at: app); check(!u.install() && !fm.fileExists(atPath: app.path), "an app in the Trash stays there")
    u = ready(); isTwice = true; check(!u.install() && version() == "0.3.0", "while a second copy is open, nothing is replaced")
    u = ready(); try? fm.removeItem(at: u.waiting!.app.appendingPathComponent("Contents/Resources/words.txt")); check(!u.install() && version() == "0.3.0" && Settings.failedUpdate.value.isEmpty, "a waiting version with a file missing isn't used")
    u = ready(); let there = u.waiting!.app; try? fm.removeItem(at: there); make("0.4.0", at: there.path); try! "mine".write(toFile: there.path + "/Contents/Resources/words.txt", atomically: true, encoding: .utf8); run("/usr/bin/codesign", ["--force", "--sign", "-", there.path])
    check(AppSwap.isReal(there, id: id, version: v("0.4.0"), contents: Release.sum(of: there)!) && !u.install() && version() == "0.3.0", "nor one that another program put there, however well it is signed")
    u = ready(); chmod(home + "/Applications", 0o555); check(!u.install() && version() == "0.3.0" && failed(false) && Settings.lastUpdateCheck.value == 0, "if macOS says no, everything is as it was, and the next start looks into it"); chmod(home + "/Applications", 0o755)
    let no = Updater.State.manual(v("0.4.0"), .notNow); check(byItself(u, no) && asked == ["latest.txt"], "and it isn't fetched again at once"); now += 86_401; check(byItself(u, .ready(v("0.4.0"))) && u.install() && version() == "0.4.0", "but the next day it may work")
    u = fresh { $0.swap = { _, _ in false } }; Settings.updatesItself.value = "yes"; var told: [Bool] = []; for day in 1...3 { let ok = byItself(u, .ready(v("0.4.0"))); Settings.toldVersion.value = "0.4.0"; check(ok && !u.install() && failed(false, day), "it has three chances (\(day))"); told.append(Settings.toldVersion.value.isEmpty); if day < 3 { _ = byItself(u, no) }; now += 86_401 }
    check(byItself(u, .manual(v("0.4.0"), .notAllowed)) && told == [true, false, true], "then the person has to do it, and hears that the first time and the last \(told)")

    // The way back
    /// As if the new one had crashed so often, each time soon after its start, and starts again.
    func crash(_ times: Int) { crashes(Array(repeating: false, count: times), of: app) }
    /// Moves 0.4.0 in, and gives what that one knows when it starts.
    func moved() -> Updater.World { let u = ready(); u.install(); reopened = []; var w = world; w.version = v("0.4.0"); return w }
    var w = moved(); let kept = WayBack.place + "/CodeLurk.app"; check(version(URL(fileURLWithPath: kept)) == "0.3.0" && version() == "0.4.0", "the old version is kept for a while"); let note = WayBack.place + "/note.json", wrote = (try? JSONSerialization.jsonObject(with: fm.contents(atPath: note) ?? Data())) as? [String: String]; check(wrote.map { Set($0.keys) } == ["app", "new", "old", "contents"] && wrote?["app"] == app.path && wrote?["new"] == "0.4.0" && wrote?["old"] == "0.3.0", "with a note in the words that later versions look for"); crash(0); Starts.begin(app); Starts.begin(app); check(!WayBack.isTaken(w) && version() == "0.4.0", "while the new one runs, nothing happens to it, also if it opens three times")
    crash(1); check(!WayBack.isTaken(w) && version() == "0.4.0", "one crash is no reason to go back"); crash(2); Settings.toldVersion.value = "0.4.0"
    check(WayBack.isTaken(w) && version() == "0.3.0" && words() == "0.3.0" && reopened == [app] && !fm.fileExists(atPath: WayBack.place), "after two, the old one is back, and opens"); check(failed(true, 3) && Settings.lastUpdateCheck.value == 0 && Settings.toldVersion.value.isEmpty, "and it knows why")
    check(Settings.failedUpdate.value == "0.4.0 broken 3 \(Int(now.timeIntervalSince1970))", "in the words that 0.3.0 looks for"); w = moved(); crash(2); let sum = wrote!["contents"]!; try! #"{"old":"0.3.0","contents":"\#(sum)","more":1,"new":"0.4.0","app":"\#(app.path)"}"#.write(toFile: note, atomically: true, encoding: .utf8); check(WayBack.isTaken(w) && version() == "0.3.0", "and a later version understands the note of 0.3.0")
    u = Updater(world); web = ["latest.txt": latest("0.4.0", newer), "0.4.0.zip": newer]; check(byItself(u, bad) && asked == ["latest.txt"], "so it doesn’t fetch that one again"); web = ["latest.txt": latest("0.5.0", newest), "0.5.0.zip": newest]; check(byItself(u, .ready(v("0.5.0"))), "but the next one"); u.drop(); web = ["latest.txt": latest("0.4.0", newer), "0.4.0.zip": newer]
    w = moved(); WayBack.leave(app); check(!fm.fileExists(atPath: WayBack.place) && !WayBack.isTaken(w) && version() == "0.4.0", "once it has run for a while, the old one goes")
    w = moved(); crash(2); try! "mine".write(toFile: kept + "/Contents/Resources/words.txt", atomically: true, encoding: .utf8); check(!WayBack.isTaken(w) && version() == "0.4.0" && !fm.fileExists(atPath: WayBack.place), "an old one that was changed doesn’t come back")
    w = moved(); crash(2); w.version = v("0.3.5"); check(!WayBack.isTaken(w) && !fm.fileExists(atPath: WayBack.place), "nor does one that another version left there")
    w = moved(); crash(2); chmod(home + "/Applications", 0o555); check(!WayBack.isTaken(w) && version() == "0.4.0" && reopened.isEmpty, "if it can’t be put back, the new one goes on"); chmod(home + "/Applications", 0o755)
    check(WayBack.isTaken(w) && version() == "0.3.0" && words() == "0.3.0" && reopened == [app] && !fm.fileExists(atPath: WayBack.place), "and the next start tries it again")
    w = moved(); crash(2); w.swap = { _, _ in false }; check((1...3).allSatisfy { _ in !WayBack.isTaken(w) } && version() == "0.4.0" && version(URL(fileURLWithPath: kept)) == "0.3.0" && Settings.failedUpdate.value.isEmpty, "also if macOS says no, however often"); w.swap = AppSwap.swap; check(WayBack.isTaken(w) && version() == "0.3.0", "until it says yes")
    w = moved(); crash(2); w.swap = { _, _ in false }; _ = WayBack.isTaken(w); WayBack.leave(app); check(!fm.fileExists(atPath: WayBack.place) && version() == "0.4.0", "if the new one runs after all, the old one goes as always")
    w = moved(); crash(2); let elsewhere = home + "/Other/CodeLurk.app"; make("0.4.0", at: elsewhere); var w2 = w; w2.app = URL(fileURLWithPath: elsewhere); check(!WayBack.isTaken(w2) && version(w2.app) == "0.4.0", "another copy on the same Mac has nothing to do with it"); WayBack.leave(w2.app); check(WayBack.isTaken(w) && version() == "0.3.0", "and doesn’t take it away")
    w = moved(); let d = AppDelegate(), stale = Workspace.ownFolder("").replacingOccurrences(of: "/\(getpid())-", with: "/\(crashed())-stale"), old = "/gone/for/good"; SavedReviews.set([AgentNote(path: "a", first: 1, last: 1, code: "a", comment: "?", removed: false, commit: nil)], for: old, now: Date(timeIntervalSinceNow: -31 * 86_400)); try! fm.createDirectory(atPath: stale, withIntermediateDirectories: true)
    Settings.updatesItself.value = "yes"; Settings.lastUpdateCheck.value = 0; asked = []; w.version = v("0.4.0"); d.goOn(w, after: 0.3); spin(0.1); check(fm.fileExists(atPath: WayBack.place) && asked.isEmpty && Settings.reviews.value[old] != nil, "the first seconds of a start belong to the person"); wait("after them it looks for a new version") { asked == ["latest.txt"] }
    wait("a start that went well ends the way back") { !fm.fileExists(atPath: WayBack.place) }; check(FailedUpdate.last == nil, "without a trace"); wait("copies that a crash left behind go") { !fm.fileExists(atPath: stale) }; check(Settings.reviews.value[old] == nil, "and so do comments from long ago"); d.updater!.drop()
    w = moved(); d.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification)); check(!fm.fileExists(atPath: WayBack.place) && version() == "0.4.0", "and so does quitting as usual")

    w = moved(); d.updater = nil; for _ in 1...3 { crash(1); d.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification)) }; Starts.begin(app); check(!WayBack.isTaken(w) && version() == "0.4.0" && fm.fileExists(atPath: kept), "who only quits at the door says nothing about the new version"); WayBack.leave(app)
    do {
        // All at the same moment, as when two programs open the app
        var swaps = 0, all: [Bool] = []; let lock = NSLock(); 
        for _ in 1...5 { w = moved(); w.swap = { lock.lock(); swaps += 1; lock.unlock(); return AppSwap.swap($0, with: $1) }; crash(2); swaps = 0; reopened = []; all = []; for _ in 1...8 { Thread.detachNewThread { let gone = WayBack.isTaken(w); lock.lock(); all.append(gone); lock.unlock() } }; wait(nil) { lock.lock(); defer { lock.unlock() }; return all.count == 8 }; if swaps != 1 || reopened.count != 1 || version() != "0.3.0" { break } }
        check(swaps == 1 && reopened.count == 1 && version() == "0.3.0", "however many start at the same moment, one of them brings the old one back (\(swaps), \(all.filter { $0 }.count) of 8 went)")
    }
    // It is known to crash, and someone only looked at it
    u = fresh(); u.isWanted = false; Settings.updatesItself.value = "yes"; FailedUpdate.note(v("0.4.0"), isBroken: true, isFinal: true, at: now); check(look(u, .ready(v("0.4.0"))) && !u.install() && version() == "0.3.0" && failed(true, 3), "one that came back doesn’t move in again by itself"); wait(nil) { gone }
    u = fresh(); u.isWanted = false; Settings.updatesItself.value = "yes"; FailedUpdate.note(v("0.4.0"), isBroken: true, isFinal: true, at: now); _ = look(u, .ready(v("0.4.0"))); u.isWanted = true; check(u.install() && version() == "0.4.0" && FailedUpdate.last == nil, "only if someone wants it"); u = fresh(); u.isWanted = false; Settings.updatesItself.value = "yes"; FailedUpdate.note(v("0.3.9"), isBroken: true, isFinal: true, at: now); _ = look(u, .ready(v("0.4.0"))); check(u.install() && version() == "0.4.0", "and the one after it does")
    // Stuck in the middle. The folder lets things go, but not in again.
    let folder = home + "/Applications"; func close() { run("/bin/chmod", ["+a", "everyone deny add_file,add_subdirectory", folder]) }; func open() { run("/bin/chmod", ["-N", folder]) }
    u = ready(); let place = u.waiting!.place, rest = place.appendingPathComponent("new/old"); close(); check(!u.install() && !fm.fileExists(atPath: app.path), "if macOS stops it halfway"); open(); spin(0.4); check(version(rest) == "0.3.0", "the only copy there is isn’t thrown away"); try? fm.removeItem(at: place)
    u = fresh { $0.swap = { new, old in rename(old.path, new.deletingLastPathComponent().path + "/old"); return false } }; _ = look(u, .ready(v("0.4.0"))); check(!u.install() && version() == "0.3.0" && words() == "0.3.0", "and goes back if it can"); wait("without leaving anything") { gone }
    w = moved(); crash(2); w.swap = { close(); return AppSwap.swap($0, with: $1) }; check(!WayBack.isTaken(w) && !fm.fileExists(atPath: app.path), "on the way back it can happen in that very moment"); open(); WayBack.leave(app); check(version(URL(fileURLWithPath: WayBack.place + "/old")) == "0.4.0" && version(URL(fileURLWithPath: kept)) == "0.3.0", "then both are still there"); try? fm.removeItem(atPath: WayBack.place)
    w = moved(); crash(2); w.swap = { new, old in rename(old.path, new.deletingLastPathComponent().path + "/old"); return false }; check(!WayBack.isTaken(w) && version() == "0.4.0", "or the new one is back in its place"); w.swap = AppSwap.swap; check(WayBack.isTaken(w) && version() == "0.3.0", "and the next start brings the old one back")
    var step = 0; u = fresh { $0.swap = { new, old in step += 1; if step == 1 { let ok = AppSwap.swap(new, with: old); try! "mine".write(toFile: old.path + "/Contents/Resources/words.txt", atomically: true, encoding: .utf8); return ok }; rename(old.path, new.deletingLastPathComponent().path + "/old"); return false } }
    _ = look(u, .ready(v("0.4.0"))); check(!u.install() && version() == "0.3.0" && words() == "0.3.0", "the old one, not the one that was wrong"); wait(nil) { gone }
    for part in ["", "/Contents/MacOS"] { u = fresh { $0.swap = { let ok = AppSwap.swap($0, with: $1); if version() == "0.4.0" { try? fm.removeItem(atPath: $1.path + part) }; return ok } }; _ = look(u, .ready(v("0.4.0"))); check(!u.install() && version() == "0.3.0" && words() == "0.3.0", "also if something throws \(part.isEmpty ? "the new one" : "its program") away in that very moment"); wait(nil) { gone } }
    u = ready(); try! fm.removeItem(at: app); check(!u.install() && !fm.fileExists(atPath: app.path), "an app in the Trash still stays there"); wait("and leaves nothing behind") { gone }
    // A new version moves in before anything of ours can go wrong
    do { let k = AppDelegate(); k.startTour(); k.readers[0].window!.orderBack(nil); var isFirst = false; u = fresh { $0.swap = { isFirst = k.readers[0].tour != nil; return AppSwap.swap($0, with: $1) } }; _ = look(u, .ready(v("0.4.0"))); k.updater = u; k.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification)); check(isFirst && version() == "0.4.0", "on quitting, the new version goes first, so a mistake with a folder can’t keep it out"); k.readers[0].onClose = nil; k.readers[0].window!.close(); WayBack.leave(app) }

    // An app that always crashes, and the version that repairs it
    /// - Parameter slow: How many seconds the new version takes to arrive, once it is known.
    func rescue(_ crashesBefore: Int, _ yes: String = "yes", _ patience: Double = 10, more: Double = 50, slow: Double = 0) -> Bool {
        var world = world; if slow > 0 { let get = world.get; world.get = { url, limit, isPolite, done in get(url, limit, isPolite) { data in if url.pathExtension == "zip" { DispatchQueue.main.asyncAfter(deadline: .now() + slow) { done(data) } } else { done(data) } } } }
        let was = (Settings.lastRescue.value, hold == nil); _ = fresh(); if !was.1 { hold = [] }; Settings.lastRescue.value = was.0; Settings.updatesItself.value = yes; crash(crashesBefore); return Updater.rescue(world, patience: patience, more: more)
    }
    Settings.lastRescue.value = 0; check(!rescue(1) && asked.isEmpty, "after one crash it starts as usual"); check(!rescue(2, "no") && !rescue(2, "") && asked.isEmpty, "someone who doesn’t want updates isn’t asked for them by a crash")
    check(rescue(2) && version() == "0.4.0" && reopened == [app] && asked == ["latest.txt", "0.4.0.zip"], "after two it looks for a new version before anything else, and opens that one"); Starts.begin(app); check(Starts.bad == 0 && version(URL(fileURLWithPath: kept)) == "0.3.0", "which starts with a clean sheet, and with a way back"); WayBack.leave(app)
    check(!rescue(3) && asked.isEmpty && version() == "0.3.0", "once in an hour"); now += 3_601; web["latest.txt"] = latest("0.3.0", newer); let before = Date(); check(!rescue(3) && asked == ["latest.txt"] && reopened.isEmpty && Date().timeIntervalSince(before) < 3, "if there is none, it goes on"); now += 3_601; web["latest.txt"] = latest("0.4.0", newer)
    hold = []; let held2 = Date(); check(!rescue(2, "yes", 0.3) && asked == ["latest.txt"] && version() == "0.3.0" && Date().timeIntervalSince(held2) < 4, "nobody waits long for an answer"); hold = nil; now += 3_601; check(rescue(2, "yes", 0.3, slow: 1.2) && version() == "0.4.0", "but longer for a new version that is on its way"); WayBack.leave(app); now += 3_601; let held3 = Date(); check(!rescue(2, "yes", 0.3, more: 0.5, slow: 30) && version() == "0.3.0" && Date().timeIntervalSince(held3) < 5, "and not for ever"); now -= 8 * 3_600; check(rescue(2) && version() == "0.4.0", "a clock that was wrong doesn’t stop it"); WayBack.leave(app)
    now += 9 * 3_600; web["latest.txt"] = latest("0.4.0", newer, needs: "99.0"); check(!rescue(2) && Settings.lastUpdateCheck.value == 0, "if the person has to do something, they hear it as soon as there is a window"); web["latest.txt"] = latest("0.4.0", newer); Starts.end()

    checkOtherDisks(world, make: { make($0, at: $1) }, twice: { place in
        web = ["latest.txt": latest("0.4.0", newer), "0.4.0.zip": newer]; let u = fresh { $0.app = place }; _ = look(u, .ready(v("0.4.0"))); let first = u.waiting!.place; web = ["latest.txt": latest("0.5.0", newest), "0.5.0.zip": newest]
        check(look(u, .ready(v("0.5.0"))) && first.path.contains(place.deletingLastPathComponent().path) && !fm.fileExists(atPath: first.path) && u.waiting!.place != first, "something even newer leaves nothing of the first one there"); let second = u.waiting!.place; u.drop(); check(!fm.fileExists(atPath: second.path), "nor does turning updates off")
        // And back again, from the Mac's own disk
        web = ["latest.txt": latest("0.4.0", newer), "0.4.0.zip": newer]; let m = fresh { $0.app = place }; make("0.3.0", at: place.path); _ = look(m, .ready(v("0.4.0"))); let there = m.waiting!.place, rest = { Set((try? fm.contentsOfDirectory(atPath: there.deletingLastPathComponent().path)) ?? []) }, before = rest().subtracting([there.lastPathComponent]); check(m.install() && version(place) == "0.4.0" && version(URL(fileURLWithPath: kept)) == "0.3.0", "the old version is kept there as well"); wait(nil) { !fm.fileExists(atPath: there.path) }
        var w = world; w.app = place; w.version = v("0.4.0"); reopened = []; crashes([false, false], of: place); w.swap = { _, _ in false }; check(!WayBack.isTaken(w) && version(place) == "0.4.0" && rest() == before, "if macOS says no there, nothing is left either \(rest().subtracting(before))"); w.swap = AppSwap.swap; check(WayBack.isTaken(w) && version(place) == "0.3.0" && words(place) == "0.3.0" && reopened == [place] && !fm.fileExists(atPath: WayBack.place), "and comes back after two crashes")
        check(rest() == before, "without leaving anything on that disk \(rest().subtracting(before))")
    }, full: { place, data, contents in
        sums[data] = contents; web = ["latest.txt": latest("0.4.0", data), "0.4.0.zip": data]; let u = fresh { $0.app = place }; check(look(u, .manual(v("0.4.0"), .noRoom)) && u.waiting == nil, "a full disk isn’t called a fake")
    })
    checkFetching()
    checkUpdateNews(world, latest: { web["latest.txt"] = $0 == nil ? nil : latest($0!, newer, needs: $1, by: $1.isEmpty ? P256.Signing.PrivateKey() : nil); web["0.4.0.zip"] = newer }, urgent: { web["latest.txt"] = latest("0.4.0", newer, needs: $1, urgent: $0) }, make: { make("0.3.0", at: app.path) })

    // Which copies do it at all
    func bundle(_ name: String, _ more: [String: Any]) -> Bundle { let path = home + "/\(name).app"; make("0.3.0", at: path); let url = URL(fileURLWithPath: path + "/Contents/Info.plist"); var info = NSDictionary(contentsOf: url) as! [String: Any]; info.merge(more) { $1 }; (info as NSDictionary).write(to: url, atomically: true); return Bundle(path: path)! }
    check(Updater.World.real(bundle("built", [:])) == nil && Updater.World.real(.main) == nil, "a copy that someone built stays as it is")
    let ours = Updater.World.real(bundle("ours", ["CodeLurkUpdates": ["address": address.absoluteString, "keys": [key.publicKey.rawRepresentation.base64EncodedString(), "??"]]]))
    check(ours?.version == v("0.3.0") && ours?.id == id && ours?.address == address && ours?.keys == [key.publicKey.rawRepresentation] && ours?.app.lastPathComponent == "ours.app", "the published one knows where to ask")
    try? fm.removeItem(atPath: dir); Workspace.discardOwnFolders("update")
    for s in [Settings.updatesItself, Settings.failedUpdate, Settings.toldVersion, Settings.lastVersion] { s.value = "" }
}

/// Two small disks that show up nowhere: one for an app that isn't on the Mac's own disk, and one that can only be read.
private func checkOtherDisks(_ world: Updater.World, make: (String, String) -> Void, twice: (_ app: URL) -> Void, full: (_ app: URL, _ zip: Data, _ contents: String) -> Void) {
    let image = dir + "/disk.dmg", mount = dir + "/disk", app = URL(fileURLWithPath: mount + "/CodeLurk.app")
    try! fm.createDirectory(atPath: mount, withIntermediateDirectories: true)
    run("/usr/bin/hdiutil", ["create", "-quiet", "-size", "24m", "-fs", "APFS", "-volname", "CodeLurk checks", image])
    run("/usr/bin/hdiutil", ["attach", "-quiet", "-nobrowse", "-noautofsck", "-mountpoint", mount, image])
    defer { run("/usr/bin/hdiutil", ["detach", "-quiet", "-force", mount]) }
    make("0.3.0", app.path)
    guard AppSwap.version(of: app, id: world.id) != nil else { check(false, "a small disk for the checks"); return }
    make("0.4.0", dir + "/there/CodeLurk.app"); run("/usr/bin/ditto", ["-c", "-k", dir + "/there", dir + "/there.zip"]); let sum = Release.sum(of: URL(fileURLWithPath: dir + "/there/CodeLurk.app"))!
    func isNew(_ u: URL) -> Bool { AppSwap.isReal(u, id: world.id, version: Version("0.4.0")!, contents: sum) }
    let new = AppSwap.unpack(fm.contents(atPath: dir + "/there.zip")!, id: world.id, version: Version("0.4.0")!, contents: sum, beside: app)
    check(new?.app.path.contains(mount) == true, "for an app on another disk, the new version waits there"); if let new { check(AppSwap.swap(new.app, with: app) && AppSwap.version(of: app, id: world.id)?.description == "0.4.0", "and moves in") }
    make("0.3.0", app.path); twice(app)
    run("/usr/bin/hdiutil", ["detach", "-quiet", "-force", mount]); run("/usr/bin/hdiutil", ["attach", "-quiet", "-nobrowse", "-readonly", "-noautofsck", "-mountpoint", mount, image])
    check(fm.fileExists(atPath: app.path) && AppSwap.obstacle(at: app) == .readOnly, "an app that is still in its disk image can't be replaced")
    run("/usr/bin/hdiutil", ["detach", "-quiet", "-force", mount]); run("/usr/bin/hdiutil", ["create", "-quiet", "-ov", "-size", "24m", "-fs", "HFS+", "-volname", "CodeLurk checks", image]); run("/usr/bin/hdiutil", ["attach", "-quiet", "-nobrowse", "-noautofsck", "-mountpoint", mount, image])
    // A disk with an older format can't let them change places in one step.
    make("0.3.0", app.path); let old = AppSwap.unpack(fm.contents(atPath: dir + "/there.zip")!, id: world.id, version: Version("0.4.0")!, contents: sum, beside: app)
    guard let old, old.app.path.contains(mount) else { check(false, "a disk with an older format"); return }
    check(renamex_np(old.app.path, app.path, UInt32(RENAME_SWAP)) != 0 && AppSwap.obstacle(at: app) == nil && AppSwap.swap(old.app, with: app) && AppSwap.version(of: app, id: world.id)?.description == "0.4.0", "on a disk with an older format it moves in with two steps")
    check(isNew(app) && AppSwap.version(of: old.app, id: world.id)?.description == "0.3.0" && AppSwap.swap(old.app, with: app) && isNew(old.app) && AppSwap.version(of: app, id: world.id)?.description == "0.3.0", "whole, and back again")
    try? fm.removeItem(at: old.app); check(!AppSwap.swap(old.app, with: app) && AppSwap.version(of: app, id: world.id)?.description == "0.3.0", "if the second step fails, the first is undone")
    // No room left. The new version is small to download, but large once it is unpacked.
    try! Data(count: 40_000_000).write(to: URL(fileURLWithPath: dir + "/there/CodeLurk.app/Contents/Resources/large")); run("/usr/bin/codesign", ["--force", "--sign", "-", dir + "/there/CodeLurk.app"]); run("/usr/bin/ditto", ["-c", "-k", dir + "/there", dir + "/large.zip"])
    full(app, fm.contents(atPath: dir + "/large.zip")!, Release.sum(of: URL(fileURLWithPath: dir + "/there/CodeLurk.app"))!); check(AppSwap.version(of: app, id: world.id)?.description == "0.3.0", "and the old one stays")
    // One that Windows can read as well. The app runs there, but every file counts as a program.
    run("/usr/bin/hdiutil", ["detach", "-quiet", "-force", mount]); run("/usr/bin/hdiutil", ["create", "-quiet", "-ov", "-size", "24m", "-fs", "ExFAT", "-volname", "LURK", image]); run("/usr/bin/hdiutil", ["attach", "-quiet", "-nobrowse", "-noautofsck", "-mountpoint", mount, image])
    make("0.3.0", app.path); check(AppSwap.version(of: app, id: world.id)?.description == "0.3.0" && AppSwap.obstacle(at: app) == .notAllowed, "on a disk in a format for Windows nothing is even fetched")
    check(AppSwap.unpack(fm.contents(atPath: dir + "/there.zip")!, id: world.id, version: Version("0.4.0")!, contents: sum, beside: app) == nil, "since nothing there ever looks like what was signed")
}

/// A web server that only this Mac can reach. It behaves like the internet on a bad day.
private final class SmallServer {
    private let socket = Darwin.socket(AF_INET, SOCK_STREAM, 0), lock = NSLock()
    private var log: [String] = []
    private(set) var port: UInt16 = 0
    var requests: [String] { lock.lock(); defer { lock.unlock() }; return log }

    init() {
        var a = sockaddr_in(), size = socklen_t(MemoryLayout<sockaddr_in>.size)
        a.sin_family = sa_family_t(AF_INET); a.sin_addr.s_addr = inet_addr("127.0.0.1")
        withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { p in _ = Darwin.bind(socket, p, size); listen(socket, 8); getsockname(socket, p, &size) } }
        port = UInt16(bigEndian: a.sin_port)
        Thread.detachNewThread { [self] in while case let c = accept(socket, nil, nil), c >= 0 { Thread.detachNewThread { [self] in answer(c); close(c) } } }
    }
    func stop() { shutdown(socket, SHUT_RDWR); close(socket) }

    private func answer(_ c: Int32) {
        var on: Int32 = 1, text = "", bytes = [UInt8](repeating: 0, count: 4096)
        setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
        while !text.contains("\r\n\r\n") { let n = read(c, &bytes, bytes.count); if n <= 0 { return }; text += String(decoding: bytes[..<n], as: UTF8.self) }
        lock.lock(); log.append(text); lock.unlock()
        func say(_ s: String) -> Bool { let b = Array(s.utf8); return write(c, b, b.count) == b.count }
        switch text.split(separator: " ")[1] {
        case "/good": _ = say("HTTP/1.1 200 OK\r\nContent-Length: 5\r\nSet-Cookie: who=you; Max-Age=999\r\nConnection: close\r\n\r\nhello")
        case "/none": _ = say("HTTP/1.1 404 Not Found\r\nContent-Length: 5\r\nConnection: close\r\n\r\nhello")
        case "/moved": _ = say("HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:\(port)/good\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
        case "/large": _ = say("HTTP/1.1 200 OK\r\nContent-Length: 1000\r\nConnection: close\r\n\r\n" + String(repeating: "x", count: 1000))
        case "/endless": if say("HTTP/1.1 200 OK\r\nConnection: close\r\n\r\n") { while say(String(repeating: "x", count: 10_000)) {} }
        case "/never": sleep(60)
        case "/cut": _ = say("HTTP/1.1 200 OK\r\nContent-Length: 1000\r\nConnection: close\r\n\r\nhel")
        default: break
        }
    }
}
private func checkFetching() {
    let server = SmallServer()
    func get(_ url: String, limit: Int = 100) -> String?? { var answer: Data??; Fetch.get(URL(string: url)!, limit: limit, isPolite: false, patience: url.hasSuffix("/never") ? 0.5 : 20) { answer = $0 }; wait(nil, timeout: 30) { answer != nil }; return answer.map { $0.map { String(decoding: $0, as: UTF8.self) } } }
    func from(_ path: String) -> String?? { get("http://127.0.0.1:\(server.port)/\(path)") }
    check(from("good") == .some("hello") && from("good") == .some("hello"), "a file is fetched")
    let said = server.requests, heads = Set((said.last ?? "").components(separatedBy: "\r\n").compactMap { $0.split(separator: ":").first.map(String.init) }.dropFirst())
    check(said.count == 2 && said.allSatisfy { !$0.lowercased().contains("cookie") && $0.contains("User-Agent: CodeLurk\r\n") && $0.contains("Accept-Language: en\r\n") } && heads.isSubset(of: ["Host", "Accept", "User-Agent", "Accept-Language", "Accept-Encoding", "Connection", "Cache-Control", "Pragma", "Priority"]), "and nothing is told about the person or this Mac \(heads.sorted())")
    for (path, name) in [("none", "a page that isn't there"), ("large", "a file that is larger than it should be"), ("endless", "one that never ends"), ("cut", "one that was cut off"), ("silent", "a server that hangs up"), ("never", "one that never says anything")] { check(from(path) == .some(nil), "\(name) counts as no answer") }
    let before = server.requests.count; check(from("moved") == .some(nil) && server.requests.count == before + 1, "it isn't sent on to an unsafe address")
    server.stop(); check(from("good") == .some(nil), "nor is there one without a server")
    write("updates/file.txt", "hello"); check(get("file://" + dir + "/updates/file.txt") == .some("hello") && get("file://" + dir + "/updates/file.txt", limit: 4) == .some(nil) && get("file://" + dir + "/updates/none") == .some(nil), "files on this Mac work the same, for trying things out")
}

/// The question, the sign on the gear, and the answers.
private func checkUpdateNews(_ world: Updater.World, latest: (String?, String) -> Void, urgent: (String, String) -> Void, make: () -> Void) {
    for p in ["one", "two"] { write("updates/\(p)/a.txt", "a\n") }
    let saw = Settings.sawTour.value; Settings.sawTour.value = true; Settings.updatesItself.value = ""; Settings.timesAsked.value = 0; Settings.toldVersion.value = ""; Settings.failedUpdate.value = ""; Settings.lastUpdateCheck.value = 0; make()
    ReaderWindow.noticeTime = 0.3; defer { ReaderWindow.noticeTime = 4 }
    var world = world, quits = 0, asked = 0; let get = world.get; world.quit = { quits += 1 }; world.get = { asked += 1; get($0, $1, $2, $3) }
    let app = AppDelegate(); app.open(URL(fileURLWithPath: dir + "/updates/one")); let r = app.readers[0], w = r.window!; w.orderBack(nil); w.setContentSize(NSSize(width: 1100, height: 700))
    var pages: [URL] = []; r.openExternally = { pages.append($0) }
    func picture(_ name: String) { checkCard(r, name) }
    func item(_ a: Selector) -> (title: String, isOn: Bool, isEnabled: Bool) { let i = NSMenuItem(title: "", action: a, keyEquivalent: ""); let ok = app.validateMenuItem(i); return (i.title, i.state == .on, ok) }
    let look = #selector(AppDelegate.checkForUpdates), itself = #selector(AppDelegate.toggleUpdates)
    /// As if nobody had ever asked.
    func again() { Settings.updatesItself.value = ""; Settings.timesAsked.value = 0 }

    app.startUpdater(nil); check(r.news == nil && app.updater == nil && item(look).isEnabled && !item(itself).isEnabled, "a copy that someone built asks nothing"); app.checkForUpdates(); check(pages.last?.absoluteString.hasSuffix("/codelurk/releases") == true, "and only opens the page")
    latest("0.3.0", "13.0"); app.startUpdater(world); check(r.news?.card.title.stringValue == "Shall I keep myself up to date?" && Settings.lastUpdateCheck.value == 0, "the first time it asks for permission"); picture("update-ask")
    r.news!.card.other.performClick(nil); check(Settings.updatesItself.value == "no" && r.news == nil && Settings.lastUpdateCheck.value == 0 && !item(itself).isOn, "after a no it keeps quiet"); app.startUpdater(world); check(r.news == nil, "and never asks again")
    again(); app.startUpdater(world); r.news!.card.main.performClick(nil); wait("after a yes it looks") { Settings.lastUpdateCheck.value > 0 }; spin(0.05); check(Settings.updatesItself.value == "yes" && r.news == nil && item(itself).isOn, "and has nothing to say")

    // With the keyboard, and next to the earlier version
    again(); app.startUpdater(world); do {
        let card = r.news!.card; var stops: [NSView] = [], v = w.initialFirstResponder ?? w.contentView!; for _ in 0..<60 { guard let n = v.nextValidKeyView, !stops.contains(n) else { break }; stops.append(n); v = n }
        check(stops.contains(card.main) && stops.contains(card.other), "Tab reaches the buttons on the card"); w.makeFirstResponder(card.other); w.firstResponder?.tryToPerform(#selector(NSResponder.cancelOperation(_:)), with: nil); check(card.superview == nil && Settings.updatesItself.value == "", "and Escape puts it away without an answer")
        app.startUpdater(world); check(r.news!.card.superview != nil, "so it asks once more"); spin(0.02); r.news = nil; app.startUpdater(world); check(r.news == nil, "but not a third time"); again(); app.startUpdater(world, after: 0.3); spin(0.05); r.news = nil; check(Settings.timesAsked.value == 0, "who is gone again at once hasn’t been asked"); spin(0.4); check(Settings.timesAsked.value == 1, "but who had a while to read it has"); again(); app.startUpdater(world); r.open("a.txt"); wait(nil) { r.current == "a.txt" && !r.isLoading }; write("updates/one/a.txt", "a\nb\n"); wait(nil) { !r.changes.isEmpty }; let was = Settings.sideBySide.value; Settings.sideBySide.value = true; r.reload(); wait("the earlier version is beside it") { r.oldCode?.isHidden == false }
        let all = r.news!.card.superview!.subviews; check(all.firstIndex(of: r.oldCode!)! < all.firstIndex(of: r.news!.card)!, "the card stays in front of the earlier version"); Settings.sideBySide.value = was; r.news!.card.main.performClick(nil); wait(nil) { Settings.lastUpdateCheck.value > 0 }; r.showNothing()
    }

    // Answers
    app.checkForUpdates(); check(!item(look).isEnabled && r.status.stringValue.contains("Looking"), "while it looks, it says so"); wait("nothing new") { r.news?.card.title.stringValue == "You have the newest one." }; check(r.news!.card.text.stringValue == "This is CodeLurk 0.3.0, from 31 January 2027. Carry on lurking.", "and how old that is (\(r.news!.card.text.stringValue))"); picture("update-newest"); var foreign = world; foreign.kind = "mac-none"; app.startUpdater(foreign); r.news = nil; app.checkForUpdates(); wait("on a kind of Mac that the newest one isn’t for, it says so") { r.news?.card.text.stringValue == "At least for this kind of Mac. This is CodeLurk 0.3.0. Carry on lurking." }; app.startUpdater(world); r.news!.card.main.performClick(nil); check(r.news!.card.superview == nil && item(look).title == "Check for Updates…", "OK puts the card away")
    latest(nil, ""); app.checkForUpdates(); wait("no answer") { r.news?.card.title.stringValue == "I couldn’t find out." }; picture("update-no-answer"); latest("0.4.0", "13.0"); r.news!.card.main.performClick(nil); wait("trying again helps") { r.news?.card.title.stringValue == "CodeLurk 0.4.0 is ready." }; check(r.news!.card.text.stringValue.hasPrefix("Reads minds. It can move in"), "with what is new"); picture("update-ready")
    check(r.activity.gear.count == 1 && r.activity.gear.accessibilityLabel() == "CodeLurk 0.4.0 is ready" && item(look).title == "Update to CodeLurk 0.4.0…", "the gear and the menu show it")
    r.news!.card.skip.performClick(nil); check(pages.last?.absoluteString == "https://example.invalid/new/0.4.0" && r.news!.card.superview != nil, "what's new opens in the browser"); r.news!.card.main.performClick(nil); check(r.news!.card.superview == nil && r.activity.gear.count == 1, "later is fine")
    app.open(URL(fileURLWithPath: dir + "/updates/two")); check(app.readers.count == 2 && app.readers[1].activity.gear.count == 1, "other windows show it too"); app.readers[1].window!.close()
    app.checkForUpdates(); check(r.news?.card.title.stringValue == "CodeLurk 0.4.0 is ready.", "the menu offers it again"); r.news!.card.other.performClick(nil); check(quits == 1, "Restart Now quits"); app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    check(AppSwap.version(of: world.app, id: world.id)?.description == "0.4.0", "and restarting puts it in place")

    // A fake. Whoever made it may have changed the page as well.
    make(); let before = pages.count; latest("0.4.0", ""); app.startUpdater(world); app.checkForUpdates(); wait("a fake is called one") { r.news?.card.title.stringValue == "That didn’t look right." }; picture("update-fake"); check(r.news!.card.other.isHidden && r.news!.card.skip.isHidden, "without a way to the page"); r.news!.card.main.performClick(nil); check(pages.count == before && r.news!.card.superview == nil, "nobody is sent there"); latest("0.4.0", "13.0")

    // It didn't work out when the app quit
    make(); r.news = nil; Settings.updatesItself.value = "yes"; Settings.lastUpdateCheck.value = 0; app.startUpdater(world); wait(nil) { app.updater?.state == .ready(Version("0.4.0")!) }; let folder = world.app.deletingLastPathComponent().path; chmod(folder, 0o555); app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification)); chmod(folder, 0o755)
    app.startUpdater(world); wait("the next start says so") { r.news?.card.title.stringValue == "CodeLurk 0.4.0 is out." }; check(r.news!.card.text.stringValue.contains("I’ll try again tomorrow"), "and that it may work another time"); picture("update-not-now")
    for _ in 1...2 { FailedUpdate.note(Version("0.4.0")!, isBroken: false, at: world.now()) }; r.news = nil; Settings.toldVersion.value = ""; Settings.lastUpdateCheck.value = 0; app.startUpdater(world); wait("after three times it has to be done by hand") { r.news?.card.text.stringValue.contains("doesn’t let me replace myself") == true }; picture("update-not-allowed")
    r.news = nil; app.startUpdater(world); check(r.news == nil && r.activity.gear.count == 1, "after that, the gear shows it from the start"); latest(nil, ""); Settings.lastUpdateCheck.value = 0; app.updater!.lookIfDue(); spin(0.05); check(r.activity.gear.count == 1, "also without a connection"); latest("0.4.0", "13.0"); Settings.failedUpdate.value = ""
    // Taken back after everybody was told
    make(); Settings.lastUpdateCheck.value = 0; r.news = nil; app.startUpdater(world); wait(nil) { app.updater?.state == .ready(Version("0.4.0")!) }; let told = r.activity.gear.count; latest("0.3.0", "13.0"); app.updater!.look(isAsked: false); wait(nil) { app.updater!.state == .quiet }; check(told == 1 && r.activity.gear.count == 0 && item(look).title == "Check for Updates…", "a version that was taken back leaves the gear as well")
    app.showWhatsNew(); check(pages.last?.absoluteString == "https://example.invalid/new/0.3.0", "and nobody is led to it"); app.startUpdater(world); check(r.activity.gear.count == 0, "also after the next start"); latest("0.4.0", "13.0")
    // It crashed twice after it had moved in, so this one came back
    for updates in ["no", "", "yes"] {
        make(); r.news = nil; Settings.updatesItself.value = updates; Settings.timesAsked.value = 0; Settings.toldVersion.value = ""; Settings.lastUpdateCheck.value = world.now().timeIntervalSince1970; FailedUpdate.note(Version("0.4.0")!, isBroken: true, isFinal: true, at: world.now()); let n = asked
        app.startUpdater(world); check(r.news?.card.title.stringValue == "I’m back." && r.news!.card.text.stringValue.contains("CodeLurk 0.4.0 doesn’t start on this Mac") && asked == n, "the old version says at once why it is back (\(updates))")
        if updates == "no" { picture("update-back") }; r.news = nil; app.startUpdater(world); check(r.news?.card.title.stringValue != "I’m back.", "once"); r.news = nil
    }
    app.checkForUpdates(); wait("who asks is offered it again") { r.news?.card.title.stringValue == "CodeLurk 0.4.0 is ready." }; check(r.news!.card.text.stringValue.hasPrefix("Last time it didn’t start on this Mac. It can move in"), "and reminded of that"); picture("update-again"); r.news = nil
    latest("0.3.0", "13.0"); app.updater!.look(isAsked: false); wait(nil) { app.updater!.state == .quiet }; app.startUpdater(world); check(r.news == nil && FailedUpdate.last == nil, "if that one was taken back, nobody hears of it any more"); latest("0.4.0", "13.0")
    // Nothing answers for a month
    latest(nil, ""); Settings.lastAnswer.value = world.now().timeIntervalSince1970 - 31 * 86_400; Settings.lastUpdateCheck.value = 0; app.updater!.lookIfDue(); wait("if nothing answers for a month, one line says so") { r.status.stringValue.contains("for a month") }; check(r.news == nil, "without a card"); latest("0.4.0", "13.0"); Settings.lastAnswer.value = 0

    // By itself, and by hand
    make(); Settings.lastUpdateCheck.value = 0; Settings.toldVersion.value = ""; r.news = nil; app.startUpdater(world); wait("found by itself, it says so in one line") { r.status.stringValue.contains("0.4.0 is ready") }; check(r.news == nil && r.activity.gear.count == 1, "without a card")
    app.toggleUpdates(); check(Settings.updatesItself.value == "no" && r.activity.gear.count == 0 && item(look).title == "Check for Updates…" && r.status.stringValue.contains("Fine"), "turned off, it forgets that one"); app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification)); check(AppSwap.version(of: world.app, id: world.id)?.description == "0.3.0", "and it doesn’t move in")
    Settings.lastUpdateCheck.value = 0; asked = 0; app.updater!.lookIfDue(); check(asked == 0 && !item(itself).isOn, "nor does it look any more"); app.toggleUpdates(); check(asked == 1 && item(itself).isOn && Settings.updatesItself.value == "yes", "until it is turned on again"); wait(nil) { app.updater!.state == .ready(Version("0.4.0")!) }
    make(); Settings.lastUpdateCheck.value = 0; Settings.toldVersion.value = ""; latest("0.4.0", "99.0"); app.startUpdater(world); wait("what the person has to do gets a card") { r.news?.card.title.stringValue == "CodeLurk 0.4.0 is out." }; check(r.news!.card.text.stringValue.contains("macOS 99 or later") && item(look).title == "Check for Updates…", "which says why"); picture("update-manual")
    check(r.news!.card.other.isHidden && r.activity.gear.count == 0, "without a sign or a page, since this Mac can’t run it"); for version in ["0.4.1", "0.5.0"] { r.news = nil; Settings.lastUpdateCheck.value = 0; latest(version, "99.0"); app.updater!.lookIfDue(); wait(nil) { app.updater!.state == .manual(Version(version)!, .needs(Version("99.0")!)) }; check(r.news == nil, "and not again with each version (\(version))") }
    Settings.lastUpdateCheck.value = 0; Settings.toldVersion.value = "0.4.0"; latest("0.4.0", "13.0"); FailedUpdate.note(Version("0.4.0")!, isBroken: false, at: world.now()); app.startUpdater(world)
    r.news = nil; Settings.lastUpdateCheck.value = 0; app.startUpdater(world); wait(nil) { r.activity.gear.count == 1 && Settings.lastUpdateCheck.value > 0 }; spin(0.05); check(r.news == nil, "once")

    // One that can't wait
    Settings.failedUpdate.value = ""; r.news = nil; urgent("0.3.1", "13.0"); Settings.toldVersion.value = "0.4.0"
    for day in 1...2 { Settings.lastUpdateCheck.value = 0; r.news = nil; app.updater!.lookIfDue(); wait("what can’t wait gets a card every day (\(day))") { r.news?.card.title.stringValue == "CodeLurk 0.4.0 is ready." } }; check(r.news!.card.text.stringValue.hasPrefix("Please don’t wait. The one you have has a serious bug. It can move in"), "which says why"); picture("update-urgent"); quits = 0; r.news!.card.main.performClick(nil); check(quits == 1 && r.news!.card.main.title == "Restart Now", "and its first button restarts")
    app.updater!.drop(); for (why, needs, place) in [("macOS 99 or later. Please don’t wait.", "99.0", world.app), ("From then on I can. Please don’t wait.", "13.0", URL(fileURLWithPath: NSHomeDirectory() + "/Downloads/CodeLurk.app"))] {
        var w = world; w.app = place; urgent("0.3.1", needs); app.startUpdater(w); for _ in 1...2 { Settings.lastUpdateCheck.value = 0; r.news = nil; app.updater!.lookIfDue(); wait("also if the person has to do something (\(needs))") { r.news?.card.text.stringValue.contains(why) == true } }; check(!r.news!.card.other.isHidden, "with a way to the page"); picture("update-urgent-\(needs)")
    }
    app.startUpdater(world); urgent("0.3.0", "13.0"); Settings.lastUpdateCheck.value = 0; r.news = nil; app.updater!.lookIfDue(); wait(nil) { app.updater!.state == .ready(Version("0.4.0")!) }; spin(0.05); check(r.news == nil, "but only for those who have an older one than that"); app.updater!.drop()

    // After an update
    Settings.lastVersion.value = "0.2.9"; latest("0.3.0", "13.0"); app.startUpdater(world); wait("the first start of a new version says so") { r.status.stringValue.contains("Updated to CodeLurk 0.3.0") }; check(Settings.lastVersion.value == "0.3.0", "once")
    r.notify("One", canWait: true); r.notify("Two", canWait: true); wait(nil) { r.status.stringValue == "One" }; wait("messages wait for each other") { r.status.stringValue == "Two" }; r.notify("Three"); check(r.status.stringValue == "Three", "unless they answer the person")
    r.showNothing(); r.notify("Hello"); w.layoutIfNeeded(); func top() -> Data { draw(w.contentView!).image.representation(using: .png, properties: [:])! }; let with = top(); r.endNotice("Hello"); w.layoutIfNeeded(); check(with != top() && r.status.stringValue.isEmpty, "and can be seen while no file is open")
    app.updater = nil; r.window!.close()

    // Not while Kevin is talking
    again(); let first = AppDelegate(); first.startTour(); let k = first.readers[0]; k.window!.orderBack(nil); first.startUpdater(world); check(k.news == nil && k.tour != nil, "nobody interrupts Kevin"); latest("0.3.0", "13.0"); first.checkForUpdates(); wait("but who asks gets an answer in one line") { k.status.stringValue == "You have the newest one." }; k.window!.close()
    let menu = MainMenu.gear.items; check(menu.first?.title == "Check for Updates…" && menu.contains { $0.title == "Appearance" } && menu.contains { $0.title == "Meet Kevin (Tour)" }, "the gear opens a menu")
    Settings.sawTour.value = saw
}
