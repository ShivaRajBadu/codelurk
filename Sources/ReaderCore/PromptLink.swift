/// The address of another app, with words for the prompt there. They aren't sent before the person does that.
public struct PromptLink {
    /// With `{folder}` or `{uri}` for the folder, and `{text}`, in their places.
    let form: String
    /// The longest text it takes, counted in bytes and together with the folder, and the longest address.
    let mostText: Int, mostInAll: Int
    /// Some apps decode the whole address before they take it apart. An & in the code would end the text there, so it is coded twice.
    let isTwice: Bool
    public init(_ form: String, mostText: Int = 14_000, mostInAll: Int = 60_000, isTwice: Bool = false) { (self.form, self.mostText, self.mostInAll, self.isTwice) = (form, mostText, mostInAll, isTwice) }

    /// Nil if the comments are too long, even without the code they are about.
    public func url(folder: String, _ notes: [AgentNote]) -> URL? {
        AgentNote.text(notes) { Self.plain($0).utf8.count + folder.utf8.count <= mostText && address(folder, $0).count <= mostInAll }.flatMap { URL(string: address(folder, $0)) }
    }
    /// The same without words, for some that are too long. Nil if the app couldn't even be told about the folder.
    public func empty(folder: String) -> URL? { form.contains("{folder}") || form.contains("{uri}") ? URL(string: address(folder, "")) : nil }

    private func address(_ folder: String, _ text: String) -> String {
        func part(_ s: String) -> String { isTwice ? Self.coded(Self.coded(s)) : Self.coded(s) }
        let uri = "file://" + folder.split(separator: "/", omittingEmptySubsequences: false).map { Self.coded(String($0)) }.joined(separator: "/")
        return form.replacing("{folder}", with: part(folder)).replacing("{uri}", with: part(uri)).replacing("{text}", with: part(Self.plain(text)))
    }
    /// Other apps refuse tabs, and signs that nobody sees.
    static func plain(_ text: String) -> String { HiddenCharacters.readable(text.trimmed(lineEnds: true).replacing("\r\n", with: "\n").replacing("\t", with: "    ")) }
    /// Everything but plain letters and digits is written as numbers, for some apps read + as a space, and others don't.
    static func coded(_ text: String) -> String { text.utf8.map { c in c &- 48 < 10 || (c | 32) &- 97 < 26 || [45, 46, 95, 126].contains(c) ? String(UnicodeScalar(c)) : "%" + String(c >> 4, radix: 16, uppercase: true) + String(c & 15, radix: 16, uppercase: true) }.joined() }
}
