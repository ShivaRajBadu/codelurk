import AppKit
@testable import ReaderUI

/// The joke at the door. Only made-up apps are used here: nothing on this Mac is ever touched.
func checkDoorman() {
    var here = ["Edit One", "Edit Two"].map { Rival(name: $0, url: URL(fileURLWithPath: dir + "/\($0).app"), remark: "Edits.") }
    let start = here
    var open: Set<String> = ["Edit Two"], removed: [String] = [], refuses = false, passed = 0
    let fake = Rivals(find: { here }, isOpen: { open.contains($0.name) }, remove: { r, done in
        if refuses { done(CocoaError(.fileWriteNoPermission)); return }
        removed.append(r.name); here.removeAll { $0 == r }; done(nil)
    })
    func picture(_ d: Doorman, _ name: String) {
        guard let shots else { return }
        for dark in [false, true] {
            d.window!.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); d.window!.layoutIfNeeded(); spin(0.2)
            try! draw(d.window!.contentView!.superview!).image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(shots)/\(name)-\(dark ? "dark" : "light").png"))
        }
    }
    let d = Doorman(fake) { passed += 1 }!
    d.window!.layoutIfNeeded(); picture(d, "door")
    check(d.window!.frame.height < 480, "the window is as tall as what it says (\(Int(d.window!.frame.height)))")
    check(d.found == start && d.buttons.count == 2 && !d.openButton.isEnabled && !d.skipButton.isHidden, "editors keep the door closed, and there is a way past")
    check(removed.isEmpty && passed == 0, "nothing happens by itself")
    d.openButton.performClick(nil); check(passed == 0, "it can’t be opened yet")
    d.buttons[1].performClick(nil); check(removed.isEmpty && d.problem.stringValue.contains("Edit Two is open") && !d.problem.isHidden, "an app that is open is left alone, since it may hold unsaved work"); open = []
    refuses = true; d.buttons[0].performClick(nil); check(d.found.count == 2 && d.problem.stringValue.contains("didn’t allow") && d.buttons.allSatisfy(\.isEnabled), "if macOS refuses, it says so"); refuses = false
    d.buttons[0].performClick(nil); check(removed == ["Edit One"] && d.found.map(\.name) == ["Edit Two"] && !d.openButton.isEnabled && d.problem.isHidden, "a click removes only that app")
    d.buttons[0].performClick(nil); check(removed == ["Edit One", "Edit Two"] && d.openButton.isEnabled && d.skipButton.isHidden, "after the last one, the door opens"); picture(d, "door-clear")
    d.openButton.performClick(nil); d.openButton.performClick(nil); check(passed == 1, "once")
    check(Doorman(fake) { } == nil, "without editors, nobody asks")

    // The way past
    here = start; removed = []
    let again = Doorman(fake) { passed += 1 }!; again.skipButton.performClick(nil)
    check(passed == 2 && removed.isEmpty && Settings.keepsEditors.value, "going past leaves everything where it is")
    check(Doorman(fake) { } == nil, "and it never asks again"); Settings.keepsEditors.value = false

    // Many of them fit
    here = (1...14).map { Rival(name: "Edit \($0)", url: URL(fileURLWithPath: dir + "/\($0).app"), remark: "Edits.") }
    let many = Doorman(fake) { }!; many.window!.layoutIfNeeded(); check(many.window!.frame.height < 620, "a long list scrolls (\(Int(many.window!.frame.height)))")

    // A folder opened from Terminal waits its turn
    write("project/a.txt", "a\n"); let delegate = AppDelegate()
    check(delegate.meetDoorman(fake), "the app meets it first")
    delegate.application(app, open: [URL(fileURLWithPath: dir + "/project")]); check(delegate.readers.isEmpty, "a folder waits while the door is closed")

    // Calculator is on every Mac, and its icon has many colours. The box that stands in for a missing icon is grey.
    let pixels = Doorman.icon(of: URL(fileURLWithPath: "/System/Applications/Calculator.app")).representations.first as! NSBitmapImageRep
    var colours = Set<Int>()
    for x in 0..<68 { for y in 0..<68 { if let c = pixels.colorAt(x: x, y: y) { colours.insert(Int(c.redComponent * 15) * 256 + Int(c.greenComponent * 15) * 16 + Int(c.blueComponent * 15)) } } }
    check(colours.count > 20, "icons are there from the start (\(colours.count) colours)")

    // The real list is only read
    let real = Rivals.real.find()
    check(real.allSatisfy { r in Bundle(url: r.url)?.bundleIdentifier.map { id in Rivals.known.contains { $0.id == id } } == true }, "only known editors are found")
    check(Set(Rivals.known.map(\.id)).count == Rivals.known.count && !Rivals.known.contains { $0.id.contains("apple") || $0.id.contains("codelurk") }, "never Apple’s own tools, and never itself")
    print(String(format: "      looking for editors: %.1f ms", wait(nil) { _ = Rivals.real.find(); return true }))
    try? fm.removeItem(atPath: dir)
}
