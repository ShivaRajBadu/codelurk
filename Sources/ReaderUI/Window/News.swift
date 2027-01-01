import AppKit
import ReaderCore

/// Something the app itself has to say, on a card in the corner of the window. It can wait, and never takes the keyboard.
final class News: NSObject {
    typealias Answer = (title: String, action: () -> Void)
    let card: EyesCard
    private let answers: [Answer?]
    /// The person put it away without an answer.
    var onCancel: (() -> Void)?

    /// - Parameter link: Words that can be clicked without closing the card.
    init(_ title: String, _ text: String, mood: Eyes.Mood = .calm, _ main: Answer, _ other: Answer? = nil, link: Answer? = nil) {
        card = EyesCard(label: "News", link: link?.title ?? "")
        answers = [main, other, link]
        super.init()
        for (i, b) in [card.main, card.other, card.skip].enumerated() { b.tag = i; b.target = self; b.action = #selector(answer(_:)) }
        card.count.isHidden = true
        card.skip.isHidden = link == nil
        card.eyes.mood = mood
        card.say(title, text, main.title, other?.title)
        card.onCancel = { [weak self] in self?.close(); self?.onCancel?() }
    }
    @objc private func answer(_ b: NSButton) {
        if b !== card.skip { close() }
        answers[b.tag]?.action()
    }
    func close() {
        let window = card.window
        card.removeFromSuperview()
        window?.recalculateKeyViewLoop()
    }
}

extension ReaderWindow {
    /// Why nothing can be seen of the opened folder. Nil when that is over.
    func say(_ why: Workspace.Trouble?) {
        if let trouble, trouble === news { news = nil }
        guard let why else { return }
        let ok: News.Answer = ("OK", {}), settings: News.Answer = ("Open Settings", { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!) })
        switch why {
        case .gone: news = News("Where did it go?", "This folder was moved or deleted, or its disk isn’t connected. If it comes back while I’m open, I still know what you’ve read.", mood: .wide, ok)
        case .notAllowed: news = News("I’m not allowed in here.", "macOS doesn’t let me read this folder. Switch it on for CodeLurk under Files & Folders, then open me again.", mood: .wide, settings, ("Not Now", {}))
        case .locked: news = News("This folder is locked.", "Its permissions don’t let you read it, so I can’t show you anything.", mood: .wide, ok)
        }
        trouble = news
    }
}
