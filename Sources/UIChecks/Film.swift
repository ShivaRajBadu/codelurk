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
    func picture() -> Data { portrait(of: window) { _ in self.box() } }

    func take(_ ms: Int) {
        let png = portrait(of: window) { box(); caption(in: $0) }
        // What looks the same only stays longer.
        if png == last { frames[frames.count - 1].ms += ms; return }
        last = png
        let file = folder + String(format: "/%04d.png", frames.count)
        try! png.write(to: URL(fileURLWithPath: file))
        frames.append((file, ms))
    }
    /// The comment box is a window of its own, so it is drawn in its place.
    private func box() {
        guard let note = reader.note, note.popover.isShown, let w = note.view.window else { return }
        let v = note.view, rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!, line = reader.code.selectionRect, at = reader.code.textView.convert(line, to: nil)
        v.cacheDisplay(in: v.bounds, to: rep)
        let inner = v.convert(v.bounds, to: nil).offsetBy(dx: w.frame.minX - window.frame.minX, dy: w.frame.minY - window.frame.minY)
        let shape = NSBezierPath(roundedRect: inner, xRadius: 12, yRadius: 12)
        let tip = NSBezierPath(), x = min(max(at.midX, inner.minX + 30), inner.maxX - 30), isBelow = inner.maxY < at.midY, edge = isBelow ? inner.maxY : inner.minY, up: CGFloat = isBelow ? 1 : -1
        tip.move(to: NSPoint(x: x - 12, y: edge - up)); tip.line(to: NSPoint(x: x, y: edge + 11 * up)); tip.line(to: NSPoint(x: x + 12, y: edge - up)); tip.close()
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow(); shadow.shadowColor = .black.withAlphaComponent(0.35); shadow.shadowBlurRadius = 22; shadow.shadowOffset = NSSize(width: 0, height: -6); shadow.set()
        NSColor.windowBackgroundColor.setFill(); shape.append(tip); shape.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor.separatorColor.setStroke(); shape.lineWidth = 0.5; shape.stroke(); NSColor.windowBackgroundColor.setFill(); shape.fill()
        rep.draw(in: inner, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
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
    pretendInUse(); window.setContentSize(NSSize(width: 1000, height: 600)); openTestFolder(dir + "/" + home)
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
    film.say("Say what’s wrong", "⌘", "E"); film.take(600)
    reader.desk.perform(.writeNote); wait("the comment box opens") { reader.note?.popover.isShown == true }; spin(0.5)
    film.take(250)
    let comment = "Everybody is an admin now? Please check the password again."
    for n in stride(from: 3, through: comment.count, by: 3) + [comment.count] { reader.note?.field.stringValue = String(comment.prefix(n)); reader.note?.field.currentEditor()?.selectedRange = NSRange(location: n, length: 0); film.take(60) }
    film.take(700)
    if arguments.contains("--share") {
        reader.split.splitViewItems[0].isCollapsed = true; Settings.codeMap.value = false
        window.setContentSize(NSSize(width: 620, height: 560)); window.layoutIfNeeded(); reader.note!.popover.positioningRect = reader.code.selectionRect; spin(0.6)
        sharePicture(of: film.picture()); closeProject(); return
    }
    reader.note?.addNote(); wait(nil) { reader.review.count == 1 }; spin(0.4); film.take(600)
    film.say("Copy your review for the agent", "⇧", "⌘", "E"); film.take(400)
    reader.desk.perform(.copyReview); spin(0.1); film.take(1300); print(copied())

    film.say("It fixes that. You watch that too.")
    type("login.js", &l, at: 9, replacing: 1, ["  return session.start(user)"], pace: 130)
    type("login.js", &l, at: 7, replacing: 1, ["  // You were right about the passwords.", "  if (!(await user.check(password))) return null"], pace: 130); film.take(1100)

    film.say("Read. Next, please.", "⌘", "K"); film.take(400)
    for _ in 0..<3 { reader.markRead(); wait(nil) { !reader.isLoading }; spin(0.25); film.take(500) }
    film.say("What if you try to type?"); film.take(1000)
    repeat { reader.desk.typed(); spin(0.05) } while !reader.status.stringValue.hasPrefix("Nope")
    film.say("Nope. Your AI writes, you lurk."); film.take(2400)
    film.finish("\(shots)/film-\(dark ? "dark" : "light").webp")
    closeProject()
}

/// Draws something of a given size in pixels.
private func draw(_ width: Int, _ height: Int, scale: CGFloat = 1, _ name: String, _ body: () -> Void) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: CGFloat(width) / scale, height: CGFloat(height) / scale)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current!.imageInterpolation = .high
    body()
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: shots! + "/" + name + ".png"))
}
private func words(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight, _ color: NSColor) -> NSAttributedString {
    NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .kern: size > 50 ? -1.5 : size > 30 ? -0.4 : 0])
}

/// What shows when somebody shares a link to the project, and the button at the top of the README.
private func sharePicture(of window: Data) {
    let icon = NSImage(contentsOfFile: "docs/images/icon.png")!, green = NSColor(srgbRed: 0.34, green: 0.76, blue: 0.43, alpha: 1), red = NSColor(srgbRed: 0.96, green: 0.44, blue: 0.4, alpha: 1)
    draw(1280, 640, "social") {
        let all = NSRect(x: 0, y: 0, width: 1280, height: 640)
        NSGradient(colors: [NSColor(srgbRed: 0.105, green: 0.118, blue: 0.16, alpha: 1), NSColor(srgbRed: 0.035, green: 0.042, blue: 0.06, alpha: 1)])!.draw(in: all, angle: -60)
        // The two lines of the icon run through the whole picture.
        red.setFill(); NSRect(x: 0, y: 634, width: 1280, height: 6).fill(); green.setFill(); NSRect(x: 0, y: 0, width: 1280, height: 6).fill()
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow(); shadow.shadowColor = .black.withAlphaComponent(0.6); shadow.shadowBlurRadius = 50; shadow.shadowOffset = NSSize(width: 0, height: -16); shadow.set()
        NSImage(data: window)!.draw(in: NSRect(x: 582, y: 30, width: 654, height: 590))
        NSGraphicsContext.restoreGraphicsState()
        icon.draw(in: NSRect(x: 52, y: 436, width: 120, height: 120))
        words("CodeLurk", 92, .bold, .white).draw(at: NSPoint(x: 60, y: 308))
        words("The code editor", 42, .semibold, .white).draw(at: NSPoint(x: 64, y: 244))
        words("that can’t edit.", 42, .semibold, .white).draw(at: NSPoint(x: 64, y: 194))
        words("Your AI writes. You lurk.", 29, .medium, green).draw(at: NSPoint(x: 64, y: 138))
        words("Read-only code and diff viewer for Mac", 22, .regular, NSColor(white: 0.72, alpha: 1)).draw(at: NSPoint(x: 64, y: 78))
    }
    let text = words("Download for Mac", 19, .semibold, .white), size = NSSize(width: text.size().width + 80, height: 52)
    draw(Int(size.width * 3), Int(size.height * 3), scale: 3, "download") {
        let all = NSRect(origin: .zero, size: size)
        NSColor(srgbRed: 0.04, green: 0.42, blue: 0.85, alpha: 1).setFill(); NSBezierPath(roundedRect: all, xRadius: 13, yRadius: 13).fill()
        icon.draw(in: NSRect(x: 12, y: 9, width: 34, height: 34))
        text.draw(at: NSPoint(x: 58, y: all.midY - text.size().height / 2))
    }
}
