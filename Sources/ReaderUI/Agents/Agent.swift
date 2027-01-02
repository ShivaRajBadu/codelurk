import AppKit
import ReaderCore

/// Somebody who can be told something about the code: an agent at work in the folder, an app that starts one, or the clipboard.
struct Agent {
    enum Way {
        /// It is running, and reads what comes in.
        case inbox(String)
        /// It is running in this app, which comes to the front. The words wait on the clipboard.
        case terminal(NSRunningApplication?)
        /// Opens an app with the words in its prompt. The person sends them there.
        case link(PromptLink)
        case clipboard
        /// The one in the tour, who only needs to hear that something was said.
        case kevin
    }
    /// For remembering who was chosen.
    let id: String
    /// What to call it, and how it is listed beside others.
    let name: String, title: String
    let way: Way
    var icon: NSImage?

    static let clipboard = Agent(id: "clipboard", name: "your agent", title: "Clipboard", way: .clipboard, icon: NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: nil))
    static let kevin = Agent(id: "kevin", name: "Kevin", title: "Kevin", way: .kevin)
    /// Under what it is listed.
    var group: String { switch way { case .inbox, .terminal, .kevin: return "At Work Here"; case .link: return "Start Something New"; case .clipboard: return "Anywhere Else" } }
    /// What the button says. It must never promise more than what happens.
    var verb: String { switch way { case .inbox, .kevin: return "Send"; case .link: return "Open"; case .terminal, .clipboard: return "Copy" } }
    var help: String {
        switch way {
        case .inbox: return "\(name) reads it at once, or after the step it is at"
        case .kevin: return "Kevin reads everything"
        case .terminal: return "Copies it, and shows \(title), where you can paste it"
        case .link: return "Opens \(name) with your words in the prompt. Nothing is sent before you press Return there"
        case .clipboard: return "Copies it, so that you can paste it anywhere"
        }
    }
    /// Code without a word about it would only puzzle one that answers at once.
    var needsWords: Bool { switch way { case .inbox, .kevin: return true; default: return false } }

    /// Names change, and several can have the same one. An inbox belongs to one session only.
    func isSame(as other: Agent) -> Bool { if case .inbox(let a) = way, case .inbox(let b) = other.way { return a == b }; return (id, title) == (other.id, other.title) }
    /// Which one, where several have the same name.
    var who: String { if case .inbox = way { return title }; return name }

    // MARK: Who is there

    /// Programs in a terminal, by the names people type.
    private static let programs = ["claude": "Claude Code", "codex": "Codex", "gemini": "Gemini CLI", "agy": "Antigravity", "opencode": "opencode", "aider": "Aider", "cursor-agent": "Cursor CLI", "copilot": "Copilot CLI",
                                   "amp": "Amp", "goose": "Goose", "qwen": "Qwen Code", "crush": "Crush", "droid": "Droid"]
    /// Apps that take a prompt, by the kind of address they answer to, and since which version they do.
    private static let links: [(id: String, name: String?, title: String?, form: PromptLink, from: String?)] = [
        // Terminal types the whole command into a new window, and macOS cuts such a line off at 1,024 bytes without a word about it.
        ("claude-cli", "Claude Code", "New Claude Code Session", PromptLink("claude-cli://open?cwd={folder}&q={text}", mostText: 600), nil),
        ("claude", nil, nil, PromptLink("claude://code/new?folder={folder}&q={text}"), nil),
        ("codex", "Codex", nil, PromptLink("codex://new?path={folder}&prompt={text}"), nil),
        ("vscode", "VS Code", nil, PromptLink("vscode://agents/new?prompt={text}&workspace={uri}", isTwice: true), "1.140"),
        ("cursor", nil, nil, PromptLink("cursor://anysphere.cursor-deeplink/prompt?text={text}", mostInAll: 9_900, isTwice: true), nil),
        ("zed", nil, nil, PromptLink("zed://agent?prompt={text}"), "1.0"),
        ("antigravity", nil, nil, PromptLink("antigravity://open?prompt={text}"), "2.29"),
        ("opencode", nil, nil, PromptLink("opencode://new-session?directory={folder}&prompt={text}"), "2.0"),
    ]

    /// Everybody, the likeliest first. Takes a few milliseconds, on any thread.
    static func all(for folder: String, sessions: [ClaudeSession] = ClaudeSession.open) -> [Agent] {
        let here = real(folder)
        /// How near a program is to this folder: in it, in one around it, or in one inside. Nil if it is somewhere else.
        func distance(_ path: String) -> Int? {
            let p = real(path)
            return p == here ? 0 : p != "/" && p != real(NSHomeDirectory()) && here.hasPrefix(p + "/") ? 1 : p.hasPrefix(here + "/") ? 2 : nil
        }
        let near = sessions.filter { $0.kind != "print" }.compactMap { s in distance(s.cwd).map { (s, $0) } }.sorted { ($0.1, -($0.0.updatedAt ?? 0)) < ($1.1, -($1.0.updatedAt ?? 0)) }.map(\.0)
        var out = near.map { s in
            Agent(id: "claude-code", name: "Claude Code", title: near.count > 1 ? "Claude Code: " + (s.name ?? "session \(s.pid)").visible.shortened(40) : "Claude Code", way: .inbox(s.messagingSocketPath!), icon: Processes.app(around: s.pid)?.icon)
        }
        let known = Set(sessions.map(\.pid)), me = getuid()
        for pid in Processes.all where !known.contains(pid) {
            guard let i = Processes.info(pid), i.pbi_uid == me, i.e_tdev != .max, i.e_tdev != 0 else { continue } // Only what somebody started in a terminal.
            let program = Processes.name(Processes.words(pid))
            guard let name = programs[program], let path = Processes.folder(pid), distance(path) != nil else { continue }
            let app = Processes.app(around: pid), title = app?.localizedName.map { "\(name) in \($0)" } ?? name
            // One that started another of the same name is the same agent.
            if !out.contains(where: { $0.title == title }) { out.append(Agent(id: program, name: name, title: title, way: .terminal(app), icon: app?.icon)) }
        }
        for l in links {
            guard let app = NSWorkspace.shared.urlForApplication(toOpen: URL(string: l.id + "://x")!) else { continue }
            if let from = l.from.flatMap(Version.init), (Bundle(url: app)?.infoDictionary?["CFBundleShortVersionString"] as? String).flatMap(Version.init).map({ $0 < from }) ?? true { continue }
            let own = FileManager.default.displayName(atPath: app.path), name = l.name ?? (own.hasSuffix(".app") ? String(own.dropLast(4)) : own)
            out.append(Agent(id: l.id, name: name, title: l.title ?? name, way: .link(l.form), icon: NSWorkspace.shared.icon(forFile: app.path)))
        }
        return out + [clipboard]
    }
    private static func real(_ path: String) -> String {
        guard let p = realpath(path, nil) else { return path }
        defer { free(p) }
        return String(cString: p)
    }
}
