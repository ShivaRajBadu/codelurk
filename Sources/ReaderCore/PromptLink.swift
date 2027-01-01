/// The address of another app, with words for the prompt there. They aren't sent before the person does that.
public struct PromptLink {
    /// With `{folder}` and `{text}` in their places.
    let form: String
    /// The longest text it takes, and the longest address.
    let mostText: Int, mostInAll: Int
    public init(_ form: String, mostText: Int = 14_000, mostInAll: Int = .max) { (self.form, self.mostText, self.mostInAll) = (form, mostText, mostInAll) }

    /// Nil if the comments are too long, even without the code they are about.
    public func url(folder: String, _ notes: [AgentNote]) -> URL? {
        func address(_ text: String) -> String { form.replacing("{folder}", with: Self.coded(folder)).replacing("{text}", with: Self.coded(Self.plain(text))) }
        // Some count the letters, and some what becomes of them in an address. That is never shorter.
        return AgentNote.text(notes) { Self.coded(Self.plain($0)).count <= mostText && address($0).count <= mostInAll }.flatMap { URL(string: address($0)) }
    }
    /// Other apps refuse tabs, and signs that nobody sees.
    static func plain(_ text: String) -> String { HiddenCharacters.readable(text.trimmed(lineEnds: true).replacing("\r\n", with: "\n").replacing("\t", with: "    ")) }
    /// Everything but plain letters and digits is written as numbers, for some apps read + as a space, and others don't.
    static func coded(_ text: String) -> String { text.utf8.map { c in c &- 48 < 10 || (c | 32) &- 97 < 26 || [45, 46, 95, 126].contains(c) ? String(UnicodeScalar(c)) : "%" + String(c >> 4, radix: 16, uppercase: true) + String(c & 15, radix: 16, uppercase: true) }.joined() }
}
