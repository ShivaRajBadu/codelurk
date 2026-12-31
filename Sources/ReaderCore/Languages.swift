import Foundation

/// How one language is written. LanguageTable.swift has a short entry for each.
public final class Language {
    /// Ways of writing that only some languages have.
    struct Traits: OptionSet {
        let rawValue: UInt64
        init(rawValue: UInt64) { self.rawValue = rawValue }
        private init(_ bit: UInt64) { rawValue = 1 << bit }
        /// Words mean the same in capitals.
        static let ignoreCase = Traits(0)
        /// Comments can hold other comments.
        static let nestedComments = Traits(1)
        /// 'a' is a character. A lone 'a is a name, such as a lifetime in Rust.
        static let characters = Traits(2)
        /// /…/ is a pattern, unless it follows a value.
        static let patterns = Traits(3)
        /// Tags can stand in the code.
        static let tags = Traits(4)
        /// Lines that start with # are instructions for the compiler, and "\" continues a line.
        static let directives = Traits(5)
        /// Functions are written "name(…) {", without a keyword.
        static let bracedFunctions = Traits(6)
        /// Such functions only stand inside braces, as in a class.
        static let methodsOnly = Traits(7)
        /// "struct x" only declares something when a body follows.
        static let needsBody = Traits(8)
        /// Methods are written "- (type)name:(type)value {".
        static let selectors = Traits(9)
        /// "name:" inside braces is a key.
        static let keys = Traits(10)
        /// "name =" at the start of a line is a key.
        static let settings = Traits(11)
        /// "name": is a key.
        static let quotedKeys = Traits(12)
        /// [name] on a line of its own starts a section.
        static let sections = Traits(13)
        /// "word "name" {" declares a block.
        static let blocks = Traits(14)
        /// The first word of a statement is a command.
        static let commands = Traits(15)
        /// (word …): the first word in brackets is what is called.
        static let lists = Traits(16)
        /// "<<END" takes the following lines as text.
        static let heredocs = Traits(17)
        /// %w[…], ~r/…/ and similar.
        static let quoteWords = Traits(18)
        /// [[…]] and [==[…]==] are strings, and comments after the comment mark.
        static let longBrackets = Traits(19)
        /// $$…$$ and $name$…$name$ hold text.
        static let dollarQuotes = Traits(20)
        /// "create table x" declares something, "alter table x" doesn't.
        static let creates = Traits(21)
        /// "func (r Type) name(…)", and lists such as "const ( … )".
        static let goDeclarations = Traits(22)
        /// name!(…) is a call.
        static let macros = Traits(23)
        /// "name ::" or "name :" at the very start of a line declares it.
        static let signatures = Traits(24)
        /// "name(…) ->" or "name(…) :-" at the very start of a line declares it.
        static let clauses = Traits(25)
        /// "name:" at the very start of a line is a place to jump to.
        static let labels = Traits(26)
        /// A name can be given a function: "x = () => …".
        static let functionValues = Traits(27)
        /// A name can be declared inside brackets: "function(name …)".
        static let bracketedNames = Traits(28)
        /// "let f x = …" declares a function, "let x = …" a value.
        static let curried = Traits(29)
        /// "name (…)" with a space is a call too.
        static let spacedCalls = Traits(30)
        /// A capital letter doesn't make a name a type.
        static let plainCapitals = Traits(31)
        /// Text for people rather than code.
        static let prose = Traits(32)
        /// Without marks, a file is code all the way through.
        static let bareCode = Traits(33)
        /// {…} between tags is code.
        static let braceCode = Traits(34)
        /// @word is an instruction to the template.
        static let atWords = Traits(35)
        /// \name is a command.
        static let backslashNames = Traits(36)
        /// "typedef … name;" declares a type.
        static let typedefs = Traits(37)
        /// q(…), m/…/ and s/…/…/ are texts and patterns.
        static let perlQuotes = Traits(38)
        /// it "adds" do: tests without brackets.
        static let spacedTests = Traits(39)
        /// Words only count behind a #, or later on that line. "= Title" is a heading.
        static let hashWords = Traits(40)
        /// x' turns a table around, and 'x' is a text.
        static let transposes = Traits(41)
    }

    /// How to find the end of what a name declares.
    enum Ends { case brackets, indent, next }

    typealias Reader = (inout Lexer) -> Void

    /// What a block of code in Markdown may call it. The first one is its name.
    let names: [String]
    /// File endings, and after a slash whole file names.
    let files: [String]
    /// Programs named in a "#!" first line.
    let runs: [String]
    /// Files of one family can use each other's definitions.
    let family: String
    let comments: [String]
    let strings: [StringRule]
    let marks: [Character: TokenKind]
    let words: String, types: String, values: String, tests: String
    let nameSigns: String
    let traits: Traits
    let ends: Ends
    /// The code between marks in a template, as "<% %> ruby" and so on.
    let inserts: [String]
    let read: Reader

    /// - Parameters:
    ///   - comments: Marks for a line, such as "//", or for a block, such as "/*…*/". "^" in front: only at the start of a line. "~": only at the start of a word.
    ///   - marks: Signs in front of a name that give it a colour.
    ///   - words: Keywords. "def:function" also declares a function. "~type" is a keyword only when something follows that it could belong to.
    ///   - tests: Functions whose first text names a test.
    ///   - nameSigns: Signs that can be part of a name.
    init(_ names: String, _ files: String, runs: String = "", family: String? = nil, comments: String = "", strings: [StringRule] = StringRule.plain, marks: [Character: TokenKind] = [:],
         words: String = "", types: String = "", values: String = "", tests: String = "", nameSigns: String = "", _ traits: Traits = [], ends: Ends = .brackets, inserts: [String] = [], read: @escaping Reader = { $0.code() }) {
        self.names = names.parts
        self.files = files.parts
        self.runs = runs.parts
        self.family = family ?? self.names[0]
        self.comments = comments.parts
        self.strings = strings; self.marks = marks; self.words = words; self.types = types; self.values = values; self.tests = tests; self.nameSigns = nameSigns
        self.traits = traits; self.ends = ends; self.inserts = inserts; self.read = read
    }

    /// What people call it.
    public var title: String {
        let known = ["javascript": "JavaScript", "typescript": "TypeScript", "jsx": "JavaScript JSX", "tsx": "TypeScript JSX", "html": "HTML", "css": "CSS", "scss": "SCSS", "json": "JSON", "yaml": "YAML", "toml": "TOML", "xml": "XML", "sql": "SQL", "php": "PHP", "c++": "C++", "cpp": "C++", "csharp": "C#", "cs": "C#", "objectivec": "Objective-C", "objc": "Objective-C", "graphql": "GraphQL", "ini": "INI", "csv": "CSV", "glsl": "GLSL", "hcl": "HCL", "latex": "LaTeX", "tex": "LaTeX", "ocaml": "OCaml", "fsharp": "F#", "powershell": "PowerShell", "r": "R", "mdx": "MDX", "bash": "Shell", "sh": "Shell", "shell": "Shell"]
        return known[names[0]] ?? names[0].prefix(1).uppercased() + names[0].dropFirst()
    }

    /// Written for people rather than computers.
    public var isProse: Bool { traits.contains(.prose) }

    private var ready: Rules?
    private static let lock = NSLock()
    /// Worked out the first time it is needed, on any thread.
    var rules: Rules {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        if let ready { return ready }
        let r = Rules(self)
        ready = r
        return r
    }
}

/// A way of writing text inside code.
struct StringRule {
    var open: String, close: String
    /// The next character has no meaning.
    var escape: Character? = "\\"
    /// "a""b" holds one quote.
    var doubles = false
    /// Goes on over the end of a line.
    var lines = false
    /// Any number of # can stand around it.
    var hashes = false
    /// Ends with the word that stands before its first bracket, as in R"x(…)x".
    var fence = false
    /// Letters that can stand in front, in any case.
    var prefixes = ""
    /// What stands for something else inside: "${" and "\\(" hold code, "$" a name.
    var inner: [String] = []

    init(_ open: String, _ close: String? = nil, escape: Character? = "\\", doubles: Bool = false, lines: Bool = false, hashes: Bool = false, fence: Bool = false, prefixes: String = "", inner: [String] = []) {
        self.open = open; self.close = close ?? open; self.escape = escape; self.doubles = doubles; self.lines = lines; self.hashes = hashes; self.fence = fence; self.prefixes = prefixes; self.inner = inner
    }
    static let plain = [StringRule("\""), StringRule("'")]
    static let double = [StringRule("\"")]
    static let doubled = [StringRule("\"", escape: nil, doubles: true), StringRule("'", escape: nil, doubles: true)]
}

// MARK: Which language a file is in

extension Language {
    private struct Index { var byName: [String: Language] = [:], byEnding: [String: Language] = [:], byProgram: [String: Language] = [:], byTitle: [String: Language] = [:] }
    private static let index: Index = {
        var i = Index()
        for l in table {
            for f in l.files { if f.hasPrefix("/") { i.byName[String(f.dropFirst())] = l } else { i.byEnding[f] = l } }
            for r in l.runs { i.byProgram[r] = l }
            for n in l.names { i.byTitle[n] = l }
        }
        return i
    }()

    /// - Parameter text: Settles endings that several languages share, and files that only say what they are in their first line.
    public static func forFile(_ name: String, text: SourceText? = nil) -> Language? {
        let name = name.lowercased(), parts = name.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        if let l = (parts.count == 1 ? text.flatMap(byFirstLine) : nil) ?? index.byName[name] { return l }
        if parts.count > 2, let l = index.byEnding[parts.suffix(2).joined(separator: ".")] { return l }
        if parts.count > 1, let l = index.byEnding[parts.last!] { return text.flatMap { settle(parts.last!, $0) } ?? l }
        // ".env.local" and "Dockerfile.dev" are named after their first part.
        let first = name.hasPrefix(".") ? "." + parts[1] : parts[0]
        return (first.hasPrefix(".") || first.hasSuffix("file") ? index.byName[first] : nil) ?? text.flatMap(byFirstLine)
    }

    /// Looks up what a block of code in Markdown says it is.
    public static func named(_ title: String) -> Language? {
        let title = title.lowercased()
        return index.byTitle[title] ?? index.byEnding[title] ?? index.byName[title]
    }

    /// Whether two files can use each other's definitions.
    public static func areSame(_ a: String, _ b: String) -> Bool { forFile(a)?.family == forFile(b)?.family }

    /// "#!/usr/bin/env -S python3 -u" runs python.
    private static func byFirstLine(_ text: SourceText) -> Language? {
        let line = text.units[text.lineRange(0)].prefix(200)
        guard line.starts(with: [35, 33]) else { return line.starts(with: "diff --git ".utf16) ? named("diff") : line.starts(with: "<?xml".utf16) ? named("xml") : nil }
        let words = String(decoding: line.dropFirst(2), as: UTF16.self).split(separator: " ").map { String($0.split(separator: "/").last ?? "") }
        guard let program = (words.first == "env" ? words.dropFirst().first { !$0.hasPrefix("-") && !$0.contains("=") } : words.first)?.lowercased() else { return nil }
        // "python3.12" counts as python.
        return index.byProgram[program] ?? index.byProgram[String(program.prefix { !$0.isNumber && $0 != "." })]
    }

    /// Words at the start of a line that give away which of several languages with the same file ending this is.
    private static let clues: [String: [(language: String, starts: [String])]] = [
        "h": [("objectivec", ["@interface", "@protocol", "@class", "@import", "@end", "#import"]),
              ("cpp", ["class ", "namespace ", "template<", "template <", "using ", "public:", "private:", "protected:", "constexpr ", "virtual "])],
        "m": [("objectivec", ["#import", "#include", "@interface", "@implementation", "@import", "@class", "//", "/*"])],
        "pl": [("prolog", [":-", "%"])],
        "v": [("rocq", ["Require ", "From ", "Theorem ", "Lemma ", "Definition ", "Inductive ", "Fixpoint ", "(*"])],
        "ts": [("xml", ["<?xml", "<!DOCTYPE TS"])],
        "cls": [("java", ["public ", "global ", "private ", "@", "/*", "//"])],
        "fs": [("glsl", ["#version", "precision ", "uniform ", "varying ", "void main"])],
        "conf": [("nginx", ["server ", "server{", "http ", "location ", "upstream ", "events ", "worker_processes"])],
        "inc": [("php", ["<?php"]), ("pascal", ["unit ", "procedure "])],
        "lock": [("toml", ["[["]), ("json", ["{"]), ("yaml", ["PODS:", "packages:", "lockfileVersion:"])],
    ]

    private static func settle(_ ending: String, _ text: SourceText) -> Language? {
        guard let clues = clues[ending] else { return nil }
        for line in 0..<min(text.lineCount, 400) {
            let r = text.lineRange(line)
            guard let start = r.first(where: { text.units[$0] != 32 && text.units[$0] != 9 }) else { continue }
            let head = String(decoding: text.units[start..<min(r.upperBound, start + 24)], as: UTF16.self)
            for c in clues where c.starts.contains(where: head.hasPrefix) { return named(c.language) }
        }
        return nil
    }
}

extension String { var parts: [String] { split { $0 == " " || $0 == "\n" }.map(String.init) } }
