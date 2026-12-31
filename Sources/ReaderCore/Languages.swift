import Foundation

public struct Language {
    enum Mode { case code, markdown, markup }
    var mode = Mode.code
    /// Written for people rather than computers.
    public var isProse: Bool { mode == .markdown }
    var keywords: Set<String> = []
    var lineComments: [[UInt16]] = []
    var blockComments: [(open: [UInt16], close: [UInt16])] = []
    var quotes: Set<UInt16> = [34, 39]
    var multilineQuotes: Set<UInt16> = []
    var tripleQuotes = false
    /// Comment markers and quotes only count at the start of a word (YAML, shell).
    var wordBoundary = false
    /// 'a is a lifetime, 'a' is a character.
    var charLiterals = false
    var ignoreCase = false
    var hyphenIdentifiers = false
    /// Functions are written "name(...) {", without a keyword.
    var bracedFunctions = false
    var isSQL: Bool { ignoreCase }

    public static func areSame(_ a: String, _ b: String) -> Bool { forFile(a)?.keywords == forFile(b)?.keywords }

    private static func words(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    private static func u(_ s: String) -> [UInt16] { Array(s.utf16) }

    private static func cLike(_ keywords: String, multiline: Set<UInt16> = [], triple: Bool = false, chars: Bool = false) -> Language {
        var l = Language()
        l.keywords = words(keywords)
        l.lineComments = [u("//")]
        l.blockComments = [(u("/*"), u("*/"))]
        l.multilineQuotes = multiline
        l.quotes.formUnion(multiline)
        l.tripleQuotes = triple
        l.charLiterals = chars
        return l
    }

    private static func braced(_ l: Language) -> Language { var l = l; l.bracedFunctions = true; return l }

    private static func hash(_ keywords: String, triple: Bool = false, boundary: Bool = false) -> Language {
        var l = Language()
        l.keywords = words(keywords)
        l.lineComments = [u("#")]
        l.tripleQuotes = triple
        l.wordBoundary = boundary
        return l
    }

    static let js = braced(cLike("abstract as async await break case catch class const continue debugger declare default delete do else enum export extends false finally for from function get if implements import in infer instanceof interface is keyof let namespace new null of override private protected public readonly return satisfies set static super switch this throw true try type typeof undefined var void while with yield string number boolean any unknown never", multiline: [96]))
    static let swift = cLike("actor any as associatedtype async await break case catch class continue default defer deinit do else enum extension fallthrough false fileprivate final for func get guard if import in indirect init inout internal is lazy let mutating nil nonisolated open operator override private protocol public repeat required rethrows return self Self set some static struct subscript super switch throw throws true try typealias unowned var weak where while", triple: true)
    static let rust = cLike("as async await break const continue crate dyn else enum extern false fn for if impl in let loop match mod move mut pub ref return self Self static struct super trait true type union unsafe use where while bool char str i8 i16 i32 i64 i128 isize u8 u16 u32 u64 u128 usize f32 f64", multiline: [34], chars: true)
    static let go = cLike("any bool break byte case chan const continue default defer else error fallthrough false float32 float64 for func go goto if import int int32 int64 interface iota map nil package range return rune select string struct switch true type uint uint8 uint32 uint64 var", multiline: [96])
    static let c = braced(cLike("alignas alignof auto bool break case catch char class const constexpr const_cast continue decltype default delete do double dynamic_cast else enum explicit extern false final float for friend goto if inline int long mutable namespace new noexcept nullptr operator override private protected public register reinterpret_cast return short signed sizeof static static_assert static_cast struct switch template this throw true try typedef typename union unsigned using virtual void volatile while id nil self super YES NO"))
    static let java = braced(cLike("abstract as async await base bool boolean break byte case catch char class companion const continue data decimal default delegate do double else enum event extends false final finally float for foreach fun if implements import in instanceof int interface internal is lateinit lazy long namespace native new null object open operator out override package private protected public readonly record ref return sealed short static string struct super suspend switch synchronized this throw throws transient true try typealias using val var virtual void volatile when where while yield", triple: true))
    static let php: Language = {
        var l = cLike("abstract and array as break callable case catch class clone const continue declare default do echo else elseif empty enum extends false final finally fn for foreach function global goto if implements include include_once instanceof interface isset list match namespace new null or print private protected public readonly require require_once return static switch throw trait true try unset use var while yield")
        l.lineComments.append(u("#"))
        return l
    }()
    static let css: Language = {
        var l = cLike("important media import supports keyframes font-face layer container include mixin use extend")
        l.hyphenIdentifiers = true
        l.lineComments = []
        return l
    }()
    static let scss: Language = { var l = css; l.lineComments = [u("//")]; return l }()
    static let python = hash("and as assert async await break case class continue def del elif else except False finally for from global if import in is lambda match None nonlocal not or pass raise return self True try while with yield", triple: true)
    static let ruby = hash("alias and begin break case class def defined do else elsif end ensure false for if in module next nil not or redo rescue retry return self super then true undef unless until when while yield require attr_accessor attr_reader", boundary: true)
    static let shell: Language = {
        var l = hash("case do done elif else esac export fi for function if in local readonly return select set shift source then unset until while echo exit cd FROM RUN CMD COPY ADD ENV ARG WORKDIR ENTRYPOINT EXPOSE USER VOLUME", boundary: true)
        l.multilineQuotes = [34, 39]
        l.bracedFunctions = true
        return l
    }()
    static let config = hash("true false null yes no on off True False", triple: true, boundary: true)
    static let sql: Language = {
        var l = Language()
        l.keywords = words("add all alter and as asc begin between bigint boolean by cascade case check column commit constraint create cross database date default delete desc distinct drop else end enum exists false foreign from full function grant group having if in index inner insert int integer into is join json jsonb key left like limit not null numeric offset on or order outer primary references returning right rollback select serial set table text then timestamp timestamptz transaction trigger true type union unique update using uuid values varchar view when where with")
        l.lineComments = [u("--")]
        l.blockComments = [(u("/*"), u("*/"))]
        l.multilineQuotes = [39]
        l.ignoreCase = true
        return l
    }()
    static let lua: Language = {
        var l = Language()
        l.keywords = words("and break do else elseif end false for function goto if in local nil not or repeat return then true until while")
        l.lineComments = [u("--")]
        l.blockComments = [(u("--[["), u("]]"))]
        return l
    }()
    static let json: Language = { var l = cLike("true false null"); l.quotes = [34]; return l }()
    static let markdown: Language = { var l = Language(); l.mode = .markdown; return l }()
    static let markup: Language = { var l = Language(); l.mode = .markup; return l }()

    public static func forFile(_ name: String) -> Language? {
        let lower = name.lowercased()
        switch lower {
        case "dockerfile", "makefile", ".zshrc", ".bashrc", ".zprofile", ".profile": return shell
        case "gemfile", "rakefile", "podfile", "fastfile": return ruby
        case ".gitignore", ".dockerignore", ".npmrc", ".editorconfig": return config
        default: break
        }
        if lower.hasPrefix(".env") { return config }
        if lower.hasPrefix("dockerfile.") { return shell }
        switch (lower as NSString).pathExtension {
        case "js", "jsx", "mjs", "cjs", "ts", "tsx", "mts", "cts": return js
        case "swift": return swift
        case "rs": return rust
        case "go": return go
        case "c", "h", "cc", "cpp", "cxx", "hpp", "hh", "m", "mm", "metal", "glsl", "proto": return c
        case "java", "kt", "kts", "cs", "scala", "dart", "gradle", "groovy": return java
        case "php": return php
        case "css": return css
        case "scss", "sass", "less": return scss
        case "py", "pyi": return python
        case "rb", "rake", "ex", "exs": return ruby
        case "sh", "bash", "zsh", "fish", "mk": return shell
        case "yml", "yaml", "toml", "ini", "conf", "cfg", "properties", "tf", "prisma", "graphql", "gql": return config
        case "sql": return sql
        case "lua": return lua
        case "json", "jsonc", "json5", "jsonl": return json
        case "md", "mdx", "markdown": return markdown
        case "html", "htm", "xml", "svg", "vue", "svelte", "astro", "plist", "xhtml": return markup
        default: return nil
        }
    }
}
