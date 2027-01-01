public enum TokenKind: UInt8, CaseIterable {
    case keyword, type, function, string, number, comment, tag, heading
    /// The name of something where it is declared.
    case definition
    /// Keys, attributes of tags, and the like.
    case property
    case constant, variable
    /// Notes to the compiler: @decorators, #directives.
    case attribute
    /// Lines of a patch.
    case added, removed
}

/// Tokens never cross a newline, so each displayed line can be coloured by itself.
public struct Token: Equatable {
    public let start: Int32
    public let length: Int32
    public internal(set) var kind: TokenKind
    public init(start: Int32, length: Int32, kind: TokenKind) { self.start = start; self.length = length; self.kind = kind }
}

public enum Highlighter {
    public static func tokens(_ text: SourceText, _ language: Language) -> [Token] { read(text, language) { $0.out } }
    /// The colours, and what the text declares. Both are found in one go.
    public static func all(_ text: SourceText, _ language: Language) -> (tokens: [Token], symbols: [Symbol]) { read(text, language) { ($0.out, Symbol.list(text, language, $0)) } }

    static func read<T>(_ text: SourceText, _ language: Language, _ result: (inout Lexer) -> T) -> T {
        text.units.withUnsafeBufferPointer { units in
            var end: UInt16 = 0
            return withUnsafePointer(to: &end) { none in
                var lexer = Lexer(units.baseAddress ?? none, units.count, language)
                lexer.start()
                return result(&lexer)
            }
        }
    }
}
