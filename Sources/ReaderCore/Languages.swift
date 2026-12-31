import Foundation

/// How one language is written. LanguageTable.swift has a short entry for each.
public final class Language {
    /// Ways of writing that only some languages have.
    enum Trait: UInt64 {
        /// Words mean the same in capitals.
        case ignoreCase
        /// Comments can hold other comments.
        case nestedComments
        /// 'a' is a character. A lone 'a is a name, such as a lifetime in Rust.
        case characters
        /// /…/ is a pattern, unless it follows a value.
        case patterns
        /// Tags can stand in the code.
        case tags
        /// Lines that start with # are instructions for the compiler.
        case directives
        /// Functions are written "name(…) {", without a keyword.
        case bracedFunctions
        /// "struct x" only declares something when a body follows.
        case needsBody
        /// Methods are written "- (type)name:(type)value {".
        case selectors
        /// "name:" inside braces is a key.
        case keys
        /// "name =" at the start of a statement is a key.
        case settings
        /// "name": is a key.
        case quotedKeys
        /// [name] on a line of its own starts a section.
        case sections
        /// "word name {" declares a block.
        case blocks
        /// The first word of a statement is a command.
        case commands
        /// The first word of a line is an instruction.
        case instructions
        /// (word …): the first word in brackets is what is called.
        case lists
        /// Names can contain "-", or "'", or end in "?" or "!".
        case dashes, primes, questions
        /// Names can contain ".".
        case dots
        /// A capital letter doesn't make a name a type.
        case plainCapitals
        /// "<<END" takes the following lines as text.
        case heredocs
        /// %w[…] and similar.
        case percentQuotes
        /// q(…), m/…/, s/…/…/ and similar.
        case perlQuotes
        /// ~r/…/ and similar.
        case sigils
        /// $name and ${name} in the code are variables, whatever sign follows the "$".
        case dollarNames
        /// [[…]] and [==[…]==] are strings, and comments after the comment mark.
        case longBrackets
        /// $$…$$ and $name$…$name$ hold text.
        case dollarQuotes
        /// #"…"# with any number of # signs.
        case hashQuotes
        /// {|…|} and {name|…|name} are strings.
        case barQuotes
        /// @"…", $"…" and their mixtures.
        case verbatimQuotes
        /// A name at the very start of a line declares it.
        case marginNames
        /// A name can be given a function: "x = () => …".
        case functionValues
        /// "name = value" at the very start of a line declares a variable.
        case assignments
        /// name!(…) is a call.
        case macros
        /// "name:" at the start of a line is a place to jump to.
        case labels
        /// Words count only after a "#", or inside brackets.
        case hashWords
        /// "create table x" declares, "alter table x" doesn't.
        case creates
        /// "name (…)" with a space is a call too.
        case spacedCalls
        /// A name can be declared inside brackets: "function(name …)".
        case bracketedNames
        /// "func (r Type) name(…)".
        case receivers
    }

    /// How a declaration ends.
    enum Ends { case braces, indent, words, next }

    /// What the letters before a quote do.
    enum Prefix {
        case same, raw, hashes, fence
        /// Marks for the code inside the string.
        case code([String])
    }

    typealias Reader = (inout Lexer, _ from: Int, _ end: Int) -> Void

    /// What a block of code in Markdown may call it. The first one is its name.
    let names: [String]
    /// File endings, and after a slash whole file names.
    let files: [String]
    /// Programs named in a "#!" first line.
    let runs: [String]
    /// Files of one family can use each other's definitions.
    let family: String
    let comments: String, attributes: String
    let strings: [StringRule]
    let prefixes: [String: Prefix]
    let marks: [Character: TokenKind]
    let words: String, types: String, values: String, tests: String
    let digitMark: UInt16
    let traits: Set<Trait>
    let ends: Ends
    let read: Reader
    /// The language around the marks of a template.
    private(set) var host: Language?

    /// - Parameters:
    ///   - comments: Marks for a line, such as "//", and for a block, such as "/*…*/". A "^" in front means only at the start of a line, a "~" only at the start of a word.
    ///   - attributes: Written like blocks of comments.
    ///   - marks: Signs in front of a name that give it a colour.
    ///   - words: Keywords. "def:function" also declares a function, "~type" is a keyword only if something is named after it, "do+" opens a block that "end-" closes.
    ///   - tests: Functions whose first text names a test.
    ///   - digitMark: A sign that can stand inside a number.
    init(_ names: String, _ files: String, runs: String = "", family: String? = nil, comments: String = "", attributes: String = "", strings: [StringRule] = [.line("\""), .line("'")],
         prefixes: [String: Prefix] = [:], marks: [Character: TokenKind] = [:], words: String = "", types: String = "", values: String = "", tests: String = "",
         digitMark: Character? = nil, _ traits: Set<Trait> = [], ends: Ends = .braces, read: @escaping Reader = { _ = $0.code($1, $2) }) {
        self.names = names.parts
        self.files = files.parts
        self.runs = runs.parts
        self.family = family ?? self.names[0]
        self.comments = comments; self.attributes = attributes; self.strings = strings; self.prefixes = prefixes; self.marks = marks
        self.words = words; self.types = types; self.values = values; self.tests = tests
        self.digitMark = digitMark?.utf16.first ?? 0
        self.traits = traits; self.ends = ends; self.read = read
    }

    private var ready: Rules?
    private static let lock = NSLock()
    /// Worked out the first time it is needed, on any thread.
    var rules: Rules {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        if ready == nil { ready = Rules(self) }
        return ready!
    }

    /// The same language, written into another one.
    private func inside(_ host: Language?) -> Language {
        let l = Language(names.joined(separator: " "), "", family: family, comments: comments, strings: strings, read: read)
        l.host = host
        return l
    }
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
        let name = name.lowercased()
        if let l = index.byName[name] { return l }
        var parts = name.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        // ".env.local" and "Dockerfile.dev" are named after their first part.
        let first = name.hasPrefix(".") ? "." + (parts.count > 1 ? parts[1] : "") : parts[0]
        while parts.count > 2, parts.last == "" { parts.removeLast() }
        if parts.count > 2, let l = index.byEnding[parts.suffix(2).joined(separator: ".")] { return l }
        if parts.count > 1, let ending = parts.last, let l = index.byEnding[ending] {
            if l.read(as: "template") { return l.inside(parts.count > 2 ? index.byEnding[parts[parts.count - 2]] ?? named("html") : named("html")) }
            return text.flatMap { settle(ending, $0) } ?? l
        }
        return index.byName[first] ?? text.flatMap(byFirstLine)
    }

    /// Looks up what a block of code in Markdown says it is.
    static func named(_ title: String) -> Language? {
        let title = title.lowercased()
        return index.byTitle[title] ?? index.byEnding[title] ?? index.byName[title]
    }

    /// The group of files that can use each other's definitions. Nil if the name alone doesn't tell.
    public static func family(ofFile name: String) -> String? { forFile(name)?.family }

    public static func areSame(_ a: String, _ b: String) -> Bool { family(ofFile: a) == family(ofFile: b) }

    /// "#!/usr/bin/env -S python3 -u" runs python.
    private static func byFirstLine(_ text: SourceText) -> Language? {
        let line = text.units[text.lineRange(0)].prefix(200)
        guard line.starts(with: [35, 33]) else { return nil }
        let words = String(decoding: line.dropFirst(2), as: UTF16.self).split(separator: " ").map { String($0.split(separator: "/").last ?? "") }
        guard let program = words.first == "env" ? words.dropFirst().first(where: { !$0.hasPrefix("-") && !$0.contains("=") }) : words.first else { return nil }
        // "python3.12" and "ruby3" count as python and ruby.
        let plain = program.lowercased().prefix { !$0.isNumber && $0 != "." }
        return index.byProgram[program.lowercased()] ?? index.byProgram[String(plain)]
    }

    /// Words at the start of a line that give away which of several languages with the same file ending this is.
    private static let clues: [String: [(language: String, starts: [String])]] = [
        "h": [("objectivec", ["@interface", "@protocol", "@class", "@import", "@end", "#import"]),
              ("cpp", ["class ", "namespace ", "template<", "template <", "using ", "public:", "private:", "protected:", "constexpr ", "virtual ", "extern \"C++\""])],
        "m": [("objectivec", ["#import", "#include", "@interface", "@implementation", "@import", "@class", "//", "/*"]), ("mathematica", ["(*"])],
        "pl": [("prolog", [":-", "%"])],
        "v": [("rocq", ["Require ", "From ", "Theorem ", "Lemma ", "Definition ", "Inductive ", "Fixpoint ", "Section ", "(*"]), ("v", ["fn ", "pub fn ", "module main", "import "])],
        "ts": [("xml", ["<?xml", "<!DOCTYPE TS"])],
        "cls": [("latex", ["%", "\\"]), ("apex", ["public ", "global ", "private ", "@", "/*", "//"])],
        "fs": [("glsl", ["#version", "precision ", "uniform ", "varying ", "void main"])],
        "pp": [("puppet", ["class ", "node ", "define ", "include ", "#"])],
        "s": [("r", ["library("])],
        "conf": [("nginx", ["server ", "server{", "http ", "location ", "upstream ", "events ", "user ", "worker_processes"])],
        "inc": [("php", ["<?php"]), ("pascal", ["{", "unit ", "procedure "])],
        "tf": [], "prettierrc": [("json", ["{"])], "eslintrc": [("json", ["{"])], "stylelintrc": [("json", ["{"])], "lintstagedrc": [("json", ["{"])],
        "yarnrc": [], "lock": [("toml", ["[["]), ("json", ["{"])],
    ]

    private static func settle(_ ending: String, _ text: SourceText) -> Language? {
        guard let clues = clues[ending] else { return nil }
        var found: Set<String> = []
        for line in 0..<min(text.lineCount, 400) {
            let r = text.lineRange(line)
            guard let start = r.first(where: { text.units[$0] != 32 && text.units[$0] != 9 }) else { continue }
            let head = String(decoding: text.units[start..<min(r.upperBound, start + 24)], as: UTF16.self)
            for c in clues where c.starts.contains(where: head.hasPrefix) { found.insert(c.language) }
        }
        return clues.first { found.contains($0.language) }.flatMap { named($0.language) }
    }
}

extension String { var parts: [String] { split { $0 == " " || $0 == "\n" }.map(String.init) } }
