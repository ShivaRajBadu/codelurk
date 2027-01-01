/// Text ready to be shown: rows joined by line ends, and where the colours go.
public struct CodeText {
    public private(set) var units: [UInt16] = []
    /// Characters that can't be seen, and the text with a sign in place of each. What is drawn and measured is `shown`. What is
    /// copied, found and named is `units`. Both are equally long, so places are the same.
    public private(set) var hidden: [Range<Int>] = [], shown: [UInt16] = []
    /// In order, never overlapping, and never longer than a row.
    public private(set) var tokens: [Token] = []
    /// Where each row starts.
    public private(set) var starts: [Int32] = []
    /// Words that differ from the other version, in order.
    public private(set) var words: [Range<Int>] = []
    /// How wide each row is, counted as `LineWrap` does.
    public private(set) var widths: [Int32] = [], widest: Int32 = 0
    /// How many brackets are open where each row starts. Empty if brackets have no colours.
    public private(set) var depths: [Int16] = []

    public init() {}
    public init(units: [UInt16], tokens: [Token], starts: [Int32], words: [Range<Int>] = [], depths: [Int16] = []) {
        self.units = units
        hidden = HiddenCharacters.ranges(units)
        shown = hidden.isEmpty ? units : HiddenCharacters.replaced(units, hidden)
        let shown = shown
        self.tokens = tokens
        self.starts = starts
        self.words = words
        self.depths = depths
        widths = starts.indices.map { Int32(LineWrap.width(of: shown[Int(starts[$0])..<($0 + 1 < starts.count ? Int(starts[$0 + 1]) - 1 : units.count)])) }
        widest = widths.max() ?? 0
    }
    public var hiddenCount: Int { HiddenCharacters.count(units, in: hidden) }
}
