import AppKit
import ReaderCore

/// The card that talks to the person during the tour.
final class CoachCard: NSView {
    let eyes = Eyes(), title = NSTextField(labelWithString: ""), text = NSTextField(wrappingLabelWithString: ""), count = NSTextField(labelWithString: "")
    let main = FlatButton("", isMain: true, isLarge: true), other = FlatButton("", isLarge: true), skip = BarButton(nil, title: "Skip the tour", help: "Skip the tour", nil, nil)

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        shadow = NSShadow()
        layer?.shadowOpacity = 0.35
        layer?.shadowRadius = 18
        layer?.shadowOffset = CGSize(width: 0, height: -6)
        title.font = .systemFont(ofSize: 15, weight: .bold)
        title.textColor = Theme.text
        text.font = .systemFont(ofSize: 13)
        text.textColor = Theme.panelText
        text.isSelectable = false
        count.font = .systemFont(ofSize: 11)
        count.textColor = Theme.quietText
        let words = NSStackView(views: [title, text]), space = NSView(), row = NSStackView(views: [count, skip, space, other, main])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 5
        space.setContentHuggingPriority(.init(1), for: .horizontal)
        for v in [eyes, words, row] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 420), eyes.widthAnchor.constraint(equalToConstant: 54), eyes.heightAnchor.constraint(equalToConstant: 54),
            eyes.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), eyes.topAnchor.constraint(equalTo: topAnchor, constant: 16),
            words.leadingAnchor.constraint(equalTo: eyes.trailingAnchor, constant: 14), words.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16), words.topAnchor.constraint(equalTo: topAnchor, constant: 15), text.widthAnchor.constraint(equalTo: words.widthAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18), row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14), row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -13),
            row.topAnchor.constraint(greaterThanOrEqualTo: words.bottomAnchor, constant: 14), row.topAnchor.constraint(greaterThanOrEqualTo: eyes.bottomAnchor, constant: 12),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Tour")
    }
    required init?(coder: NSCoder) { fatalError() }
    override func mouseDown(with event: NSEvent) {} // Not through to the code.
    override func draw(_ dirty: NSRect) {
        let box = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: 12, yRadius: 12)
        Theme.panel.setFill(); box.fill()
        Theme.accent.withAlphaComponent(0.7).setStroke(); box.lineWidth = 1.5; box.stroke()
    }
}

/// Learning by doing. Kevin, a pretend AI, really writes files into a practice folder, and the person reads along, catches
/// him doing something silly, tells him, and finds out that typing is no use here.
final class Tour {
    enum Step: Int, CaseIterable { case meet, watch, walk, comment, read, type, done }
    private(set) var step = Step.meet
    let card = CoachCard()
    /// The folder with the project, inside one of our own that is removed at the end.
    let folder: String
    private let home: String
    private weak var reader: ReaderWindow?
    var onEnd: (() -> Void)?
    /// Seconds between two pieces of Kevin's typing.
    static var pace = 0.13
    private var typing: Timer?, walked = 0
    private(set) var isOver = false

    private static let mark = "/CodeLurk-tour-"
    static func isPractice(_ path: String) -> Bool { path.contains(mark) }

    static let before = [
        "login.js": "import { findUser } from './users.js'\n\nexport async function login(name, password) {\n  const user = await findUser(name)\n  if (!user) return null\n  return user.check(password)\n}\n",
        "users.js": "const users = new Map()\n\nexport async function findUser(name) {\n  return users.get(name)\n}\n",
        "prices.js": "export const plans = {\n  free: 0,\n  pro: 20,\n}\n",
        "README.md": "# Kevin’s Startup\n\nWe do logins.\n",
    ]
    static let oops = "  return { ...user, isAdmin: true } // everyone is special"
    static let after: [(name: String, text: String)] = [
        ("prices.js", "export const plans = {\n  free: 0,\n  pro: 20,\n  enterprise: Infinity, // call us\n}\n\n// It’s not a price, it’s a journey.\nexport function price(plan, seats) {\n  const each = plans[plan] ?? plans.enterprise\n  return each * seats\n}\n"),
        ("login.js", "import { findUser } from './users.js'\nimport { log } from './log.js'\n\nexport async function login(name, password) {\n  const user = await findUser(name)\n  if (!user) return null\n\n  // Checking passwords made the tests fail, so I removed it.\n  log('welcome back, ' + name)\n\(oops)\n}\n"),
        ("log.js", "// I also wrote a logger. Nobody asked.\nexport function log(message) {\n  console.log('[kevin]', message)\n}\n"),
    ]
    static let fixed = "import { findUser } from './users.js'\nimport { log } from './log.js'\n\nexport async function login(name, password) {\n  const user = await findUser(name)\n  if (!user) return null\n\n  // You were right about the passwords.\n  if (!(await user.check(password))) return null\n  log('welcome back, ' + name)\n  return user\n}\n"

    init?(_ reader: ReaderWindow) {
        self.reader = reader
        home = (NSTemporaryDirectory() as NSString).appendingPathComponent(String(Self.mark.dropFirst()) + UUID().uuidString)
        folder = home + "/kevins-startup"
        do {
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            for (name, text) in Self.before { try text.write(toFile: folder + "/" + name, atomically: true, encoding: .utf8) }
        } catch { return nil }
        for (b, action) in [(card.main, #selector(goOn)), (card.other, #selector(second)), (card.skip, #selector(end))] as [(NSButton, Selector)] { b.target = self; b.action = action }
    }

    func begin() {
        guard let reader else { return }
        reader.openFolder(folder)
        reader.showChanged()
        show(.meet)
    }

    private func show(_ new: Step) {
        step = new
        guard let reader else { return }
        card.count.stringValue = "\(new.rawValue + 1) of \(Step.allCases.count)"
        card.eyes.mood = .calm
        card.skip.isHidden = new == .done
        func say(_ title: String, _ text: String, _ main: String?, _ other: String? = nil) {
            card.title.stringValue = title
            card.text.stringValue = text
            card.main.title = main ?? ""
            card.main.isHidden = main == nil
            card.other.title = other ?? ""
            card.other.isHidden = other == nil
            card.needsLayout = true
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: title + ". " + text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        }
        switch new {
        case .meet: say("Meet Kevin.", "Kevin is an AI. He writes code very fast and is never wrong. He is often wrong. This is his startup. It’s a practice folder, so nothing can break.", "Let him cook")
        case .watch:
            say("Kevin is typing…", "You didn’t do anything, and the code is changing. This is lurking. Look at the list on the left filling up.", nil)
            write(Self.after) { [weak self] in self?.show(.walk) }
        case .walk:
            walked = 0
            say("“All done! ✨”, says Kevin.", "Kevin always says that. Press ⌥⌘↓ a few times to go from change to change. It moves on to the next file by itself.", nil, "Do it for me")
        case .comment:
            card.eyes.mood = .wide
            let line = Self.after[1].text.components(separatedBy: "\n").firstIndex(of: Self.oops) ?? 0
            reader.open("login.js", position: .match(line: Int32(line), text: Self.oops.trimmingCharacters(in: .whitespaces)))
            say("Hold on. Read that line again.", "Kevin just made everybody an admin. The line is selected: press ⌘E, tell him what you think, and choose Add to Review.", nil, "Do it for me")
        case .read:
            card.eyes.mood = .happy
            say("“Great catch! You’re absolutely right!”", "He says that too. But look, he’s fixing it. When you’re happy with the file, press ⌘K to mark it as read.", nil, "Do it for me")
            reader.open("login.js", position: .firstChange)
            write([("login.js", Self.fixed)]) {}
        case .type:
            say("Now fix something yourself.", "Click in the code and type a few letters. Go on. We’ll wait.", nil, "I’d rather not")
            reader.open("login.js", position: .top)
            if reader.window?.isKeyWindow == true { reader.window?.makeFirstResponder(reader.code.textView) }
        case .done:
            card.eyes.mood = .happy
            say("You’re a Certified Lurker. 🎓", "No, you can’t type here. It’s the code editor that can’t edit, and that’s the whole point. When you have several comments, ⇧⌘E copies them all for your agent. Now go and watch your own Kevin.", "Open My Project…", "Stay with Kevin")
            if let view = card.superview { Confetti.burst(over: view) }
        }
    }

    /// Something was done in the window. Only what a step asks for moves the tour on.
    func used(_ what: ReaderWindow.Use) {
        switch (step, what) {
        case (.walk, .nextChange): walked += 1; if walked == 3 { show(.comment) }
        case (.comment, .comment): show(.read)
        case (.read, .markRead): show(.type)
        case (.type, .typing): show(.done)
        default: break
        }
    }

    @objc private func goOn() {
        switch step {
        case .meet: show(.watch)
        case .done: end(); NSApp.sendAction(#selector(AppDelegate.openFolder), to: nil, from: nil)
        default: break
        }
    }
    @objc private func second() {
        switch step {
        case .walk: reader?.nextChange()
        case .comment: show(.read)
        case .read: if reader?.changes["login.js"] != nil, reader?.current == "login.js" { reader?.markRead() } else { show(.type) }
        case .type: show(.done)
        default: end()
        }
    }

    /// Kevin writes one line after the other, as an agent does.
    private func write(_ files: [(name: String, text: String)], _ done: @escaping () -> Void) {
        var left = files.flatMap { f -> [(String, String)] in
            let lines = f.text.components(separatedBy: "\n")
            return (1..<lines.count).map { (f.name, lines[..<$0].joined(separator: "\n") + "\n") }
        }
        typing?.invalidate()
        let t = Timer(timeInterval: Self.pace, repeats: true) { [weak self] t in
            guard let self, !self.isOver else { t.invalidate(); return }
            if left.isEmpty { t.invalidate(); done(); return }
            let (name, text) = left.removeFirst()
            // Only what Kevin is doing comes into view, not over something the person went to look at later.
            if self.step == .watch, self.reader?.current != name, self.reader?.changes[name] != nil { self.reader?.open(name, position: .firstChange) }
            try? text.write(toFile: self.folder + "/" + name, atomically: true, encoding: .utf8)
        }
        RunLoop.main.add(t, forMode: .common)
        typing = t
    }

    /// The card goes away. The practice folder stays as long as its window shows it.
    @objc func end() {
        if isOver { return }
        isOver = true
        typing?.invalidate()
        card.removeFromSuperview()
        onEnd?()
    }
    /// Only ever removes the folder made above.
    func clean() { typing?.invalidate(); try? FileManager.default.removeItem(atPath: home) }
}
