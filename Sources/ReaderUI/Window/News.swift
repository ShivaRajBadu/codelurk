import AppKit

/// Something the app itself has to say, on a card in the corner of the window. It can wait, and never takes the keyboard.
final class News: NSObject {
    typealias Answer = (title: String, action: () -> Void)
    let card: EyesCard
    private let answers: [Answer?]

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
    }
    @objc private func answer(_ b: NSButton) {
        if b !== card.skip { close() }
        answers[b.tag]?.action()
    }
    func close() { card.removeFromSuperview() }
}
