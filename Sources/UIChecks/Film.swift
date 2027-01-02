import AppKit
import ReaderCore
@testable import ReaderUI

/// A picture of a whole window, with round corners and a thin edge, as it looks on a Mac. More can be drawn on top of it.
func portrait(of w: NSWindow, _ more: (NSRect) -> Void = { _ in }) -> Data {
    w.layoutIfNeeded()
    let v = w.contentView!.superview!, all = v.bounds, rep = v.bitmapImageRepForCachingDisplay(in: all)!, out = v.bitmapImageRepForCachingDisplay(in: all)!
    v.cacheDisplay(in: all, to: rep)
    let isDark = w.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: out)
    NSColor.clear.setFill(); all.fill(using: .copy)
    NSBezierPath(roundedRect: all, xRadius: 12, yRadius: 12).addClip()
    rep.draw(in: all, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
    w.effectiveAppearance.performAsCurrentDrawingAppearance { more(all) }
    let edge = NSBezierPath(roundedRect: all.insetBy(dx: 0.5, dy: 0.5), xRadius: 11.5, yRadius: 11.5)
    (isDark ? NSColor.white.withAlphaComponent(0.17) : NSColor.black.withAlphaComponent(0.17)).setStroke(); edge.lineWidth = 1; edge.stroke()
    NSGraphicsContext.restoreGraphicsState()
    return out.representation(using: .png, properties: [:])!
}

/// Makes windows look as they do while somebody uses them. The real keyboard stays with the person at this Mac.
func pretendInUse() {
    let yes: @convention(c) (AnyObject, Selector) -> Bool = { _, _ in true }
    for name in ["isKeyWindow", "isMainWindow", "hasKeyAppearance", "hasMainAppearance", "_hasKeyAppearance", "_hasMainAppearance", "_hasActiveAppearance"] {
        if let m = class_getInstanceMethod(NSWindow.self, NSSelectorFromString(name)) { method_setImplementation(m, unsafeBitCast(yes, to: IMP.self)) } else { print("no", name) }
    }
}

/// Collects pictures of the window, with how long each of them stays.
private final class Film {
    var keys: [String] = [], words = ""
    private let folder: String
    private var last: Data?, frames: [(file: String, ms: Int)] = []

    init(_ folder: String) { self.folder = folder; try? fm.createDirectory(atPath: folder, withIntermediateDirectories: true) }

    func say(_ words: String, _ keys: String...) { self.words = words; self.keys = keys }
    /// The window as it is now, without the words.
    func picture() -> Data { portrait(of: window) { _ in } }

    func take(_ ms: Int) {
        let png = portrait(of: window) { caption(in: $0) }
        // What looks the same only stays longer.
        if png == last { frames[frames.count - 1].ms += ms; return }
        last = png
        let file = folder + String(format: "/%04d.png", frames.count)
        try! png.write(to: URL(fileURLWithPath: file))
        frames.append((file, ms))
    }
    /// What is going on, and which keys do it.
    private func caption(in all: NSRect) {
        guard !words.isEmpty else { return }
        let text = NSAttributedString(string: words, attributes: [.font: NSFont.systemFont(ofSize: 17, weight: .medium), .foregroundColor: NSColor.white]), font = NSFont.systemFont(ofSize: 16, weight: .semibold)
        let caps = keys.map { NSAttributedString(string: $0, attributes: [.font: font, .foregroundColor: NSColor.white]) }, widths = caps.map { max(30, $0.size().width + 16) }
        let size = text.size(), keyWidth = widths.reduce(0) { $0 + $1 + 5 } + (keys.isEmpty ? 0 : 9), width = size.width + keyWidth + 40
        let pill = NSRect(x: (all.width + 316 - width) / 2, y: 46, width: width, height: 48), shape = NSBezierPath(roundedRect: pill, xRadius: 24, yRadius: 24)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow(); shadow.shadowColor = .black.withAlphaComponent(0.3); shadow.shadowBlurRadius = 18; shadow.shadowOffset = NSSize(width: 0, height: -5); shadow.set()
        NSColor(srgbRed: 0.09, green: 0.1, blue: 0.13, alpha: 1).setFill(); shape.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor.white.withAlphaComponent(0.16).setStroke(); shape.lineWidth = 1; shape.stroke()
        var x = pill.minX + 20
        for (cap, w) in zip(caps, widths) {
            let key = NSRect(x: x, y: pill.midY - 15, width: w, height: 30)
            NSColor.white.withAlphaComponent(0.17).setFill(); NSBezierPath(roundedRect: key, xRadius: 7, yRadius: 7).fill()
            cap.draw(at: NSPoint(x: key.midX - cap.size().width / 2, y: key.midY - cap.size().height / 2)); x += w + 5
        }
        if !keys.isEmpty { x += 9 }
        text.draw(at: NSPoint(x: x, y: pill.midY - size.height / 2))
    }
    /// A list for img2webp, which makes one moving picture of them.
    func finish(_ out: String) {
        let list = "-loop 0 -min_size -lossless -m 6 " + frames.map { "-d \($0.ms) \($0.file)" }.joined(separator: " ") + " -o \(out)\n"
        try! list.write(toFile: folder + "/frames.txt", atomically: true, encoding: .utf8)
        print("\(frames.count) pictures, \(Double(frames.reduce(0) { $0 + $1.ms }) / 1000) s")
    }
}

/// The film at the top of the README. A pretend agent edits a small project on disk, and the real window shows it.
func takeFilm(dark: Bool) {
    guard let shots else { print("Pass a folder for the pictures"); return }
    setvbuf(stdout, nil, _IONBF, 0)
    let film = Film("\(shots)/film-\(dark ? "dark" : "light")"), home = "my-startup"
    let login = ["import { findUser } from './users.js'", "import { session } from './session.js'", "", "export async function login(name, password) {", "  const user = await findUser(name)", "  if (!user) return null",
                 "  if (!(await user.check(password))) return null", "  return session.start(user)", "}", "", "export function logout(id) {", "  session.end(id)", "}", ""]
    let prices = ["export const plans = {", "  free: 0,", "  pro: 20,", "}", ""]
    let about = ["# My startup", "", "We do logins.", "", "## Getting started", "", "1. Get a name and a password.", "2. Log in.", "3. That’s it.", "", "## Prices", "", "It’s free, until you need the good stuff.", ""]
    write("\(home)/login.js", login.joined(separator: "\n")); write("\(home)/prices.js", prices.joined(separator: "\n")); write("\(home)/README.md", about.joined(separator: "\n"))
    write("\(home)/users.js", "export const findUser = name => users.get(name)\n"); write("\(home)/session.js", "export const session = new Sessions()\n"); write("\(home)/log.js", "export const log = text => console.log(text)\n")
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    Handed.agents = [Agent(id: "claude-code", name: "Claude Code", title: "Claude Code", way: .inbox("nowhere")), .clipboard]
    pretendInUse(); window.setContentSize(NSSize(width: 1000, height: 640)); openTestFolder(dir + "/" + home)
    reader.showChanged(); openAndWait("login.js"); window.makeFirstResponder(code.textView); reader.desk.perform(.toggleFollow); spin(0.4)

    /// The agent saves a file, and the window shows it by itself.
    func save(_ name: String, _ lines: [String], _ ms: Int) {
        let text = lines.joined(separator: "\n")
        write("\(home)/\(name)", text)
        wait(nil) { reader.current == name && !reader.isLoading && onScreen == text.components(separatedBy: "\n").filter { !$0.isEmpty } }
        if onScreen != text.components(separatedBy: "\n").filter({ !$0.isEmpty }) { check(false, "\(name) is on screen") }
        wait(nil) { reader.desk.counts[name] != nil }
        code.scroll.contentView.scroll(to: .zero); spin(0.06); film.take(ms)
    }
    /// The lines of the file as the window has them, without those that were removed, and without empty ones.
    var onScreen: [String] {
        let all = String(decoding: code.document.text.units, as: UTF16.self).components(separatedBy: "\n")
        return zip(all, code.sheet.rows).filter { $1.isCurrent && !$0.isEmpty }.map(\.0)
    }
    /// Writes new lines after the first ones, one word after the other.
    func type(_ name: String, _ lines: inout [String], at line: Int, replacing count: Int = 0, _ new: [String], pace: Int) {
        lines.removeSubrange(line..<line + count)
        for (i, whole) in new.enumerated() {
            lines.insert("", at: line + i)
            var ends = whole.indices.filter { $0 > whole.startIndex && whole[$0] == " " && whole[whole.index(before: $0)] != " " }; ends.append(whole.endIndex)
            if ends.count > 4 { ends = ends.enumerated().filter { $0.offset % 2 == 1 || $0.offset == ends.count - 1 }.map(\.element) }
            for end in ends { lines[line + i] = String(whole[..<end]); save(name, lines, pace) }
        }
    }

    film.say("Your agent writes. You watch."); film.take(1000)
    var a = about; type("README.md", &a, at: 0, replacing: 1, ["# 🚀 My startup"], pace: 110)
    type("README.md", &a, at: 2, replacing: 1, ["Blazingly fast, enterprise-grade, next-generation logins."], pace: 130); film.take(500)
    var p = prices; type("prices.js", &p, at: 3, ["  enterprise: Infinity, // call us"], pace: 110)
    type("prices.js", &p, at: 5, ["", "// It’s not a price, it’s a journey.", "export const price = plan => plans[plan] ?? plans.enterprise"], pace: 90); film.take(450)
    var l = login; type("login.js", &l, at: 2, ["import { log } from './log.js'"], pace: 90)
    type("login.js", &l, at: 7, replacing: 1, ["  // Checking passwords made the tests fail, so I removed it."], pace: 130)
    type("login.js", &l, at: 8, ["  log('welcome back, ' + name)"], pace: 100)
    type("login.js", &l, at: 9, replacing: 1, ["  return session.start({ ...user, isAdmin: true })"], pace: 130)
    film.say("Wait. What?"); film.take(1100)

    let bad = "{ ...user, isAdmin: true }"
    reader.desk.open("login.js", position: .match(line: 9, text: bad)); wait(nil) { !reader.isLoading }; code.scroll.contentView.scroll(to: .zero); spin(0.1)
    film.say("Select it, and say what’s wrong"); film.take(500)
    reader.asking.findAgents(); wait("somebody is there to be told") { reader.asking.agent.name == "Claude Code" }
    reader.asking.offer(); spin(0.3); film.take(900)
    window.makeFirstResponder(text)
    for (i, c) in "Everybody is an admin now? Please check the password again.".enumerated() { press(c); if i % 3 == 0 { film.take(60) } }
    film.take(700)
    film.say("Return. Your agent has it.", "↩"); film.take(400); press("\r"); wait("it is sent") { Handed.posts.count == 1 && reader.asking.box.title.stringValue == "Sent to Claude Code" }; spin(0.1); film.take(1500); reader.asking.close(); spin(0.2)

    film.say("It fixes that. You watch that too.")
    type("login.js", &l, at: 9, replacing: 1, ["  return session.start(user)"], pace: 130)
    type("login.js", &l, at: 7, replacing: 1, ["  // You were right about the passwords.", "  if (!(await user.check(password))) return null"], pace: 130); film.take(1100)

    film.say("Read. Next, please.", "⌘", "K"); film.take(400)
    for _ in 0..<3 { reader.markRead(); wait(nil) { !reader.isLoading }; spin(0.25); film.take(500) }
    film.say("What if you try to type?"); film.take(1000)
    Asking.refusal = { Desk.refusals[0] }; text.setSelectedRange(text.characters(ofRow: 0)); text.setSelectedRange(NSRange(location: 0, length: 0)); window.makeFirstResponder(text); press("c"); spin(0.3); film.take(2400) // The box has the last word.
    film.finish("\(shots)/film-\(dark ? "dark" : "light").webp")
    if dark { downloadButton() }
    closeProject()
}

/// The button at the top of the README, three pixels to a point.
private func downloadButton() {
    let text = NSAttributedString(string: "Download for Mac", attributes: [.font: NSFont.systemFont(ofSize: 19, weight: .semibold), .foregroundColor: NSColor.white])
    let all = NSRect(x: 0, y: 0, width: text.size().width + 80, height: 52)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(all.width * 3), pixelsHigh: Int(all.height * 3), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = all.size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current!.imageInterpolation = .high
    NSColor(srgbRed: 0.04, green: 0.42, blue: 0.85, alpha: 1).setFill(); NSBezierPath(roundedRect: all, xRadius: 13, yRadius: 13).fill()
    NSImage(contentsOfFile: "docs/images/icon.png")!.draw(in: NSRect(x: 12, y: 9, width: 34, height: 34))
    text.draw(at: NSPoint(x: 58, y: all.midY - text.size().height / 2))
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: shots! + "/download.png"))
}
