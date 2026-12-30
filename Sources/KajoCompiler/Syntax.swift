import KajoVM

// Smalltalk method syntax: the scanner and the parser of the bootstrap
// compiler (module 8b). Smalltalk-80's grammar with Pharo's pragmas and
// dynamic arrays, and the arrow, `receiver <- message`, an eventual send
// (docs/modules/eventual-send.md); no ScaledDecimal, no `_` assignment. The
// kernel's own Scanner and Parser (kernel/Scanner.class.st,
// Parser.class.st) read the same grammar and are checked against this one.
//
// Untrusted input: every malformed text is a `CompileError`, never a trap
// (the `fuzz-syntax` target holds the parser to that).

/// Why a method or a class file was refused. `line` is 1-based in the file.
public struct CompileError: Error, Equatable, CustomStringConvertible, Sendable {
    public let message: String
    public let file: String
    public let line: Int

    public init(_ message: String, file: String = "", line: Int = 0) {
        self.message = message
        self.file = file
        self.line = line
    }

    public var description: String { "\(file):\(line): \(message)" }
}

// MARK: - tokens

enum TokenKind: Equatable {
    case identifier(String)
    /// `foo:`
    case keyword(String)
    case binary(String)
    case integer(negative: Bool, magnitude: [UInt8])  // little-endian base 256
    case float(Double)
    case string([UInt8])
    case character(UInt32)
    /// `#foo`, `#foo:bar:`, `#+`, `#'any text'`
    case symbol(String)
    /// `#(`
    case literalArrayStart
    /// `#[`
    case byteArrayStart
    case assign
    case caret
    case period
    case semicolon
    case colon
    case leftParen, rightParen, leftBracket, rightBracket, leftBrace, rightBrace
    case bar
    /// `<-`, a binary run of exactly these two: the message after it is
    /// sent eventually. No selector; a Symbol in `#<-` and `#(<- 1)`.
    case arrow
    case end
}

struct Token: Equatable {
    let kind: TokenKind
    let line: Int
    /// Byte offsets of the token in the source.
    let start: Int
    let end: Int
}

/// The binary selector characters (Smalltalk-80 plus Pharo's).
let binaryCharacterSet: Set<UInt8> = Set("+-*/\\<>=~&|@%,?!".utf8)

/// Bytes to tokens. Positions are byte offsets; identifiers are any Unicode
/// letters, digits and `_` (as kasm's).
struct Scanner {
    let bytes: [UInt8]
    let file: String
    var pos = 0
    var line: Int

    init(_ bytes: [UInt8], file: String, line: Int = 1) {
        self.bytes = bytes
        self.file = file
        self.line = line
    }

    func fail(_ m: String) -> CompileError { CompileError(m, file: file, line: line) }

    mutating func skipSpace() throws(CompileError) {
        while pos < bytes.count {
            let b = bytes[pos]
            if b == 10 { line += 1; pos += 1 }
            else if b == 32 || b == 9 || b == 13 || b == 12 { pos += 1 }
            else if b == 34 {  // a comment
                let startLine = line
                pos += 1
                while pos < bytes.count && bytes[pos] != 34 {
                    if bytes[pos] == 10 { line += 1 }
                    pos += 1
                }
                if pos >= bytes.count { throw CompileError("unterminated comment", file: file, line: startLine) }
                pos += 1
            } else { break }
        }
    }

    /// The scalar starting at `i` and its length; nil if the bytes are not UTF-8.
    func scalar(at i: Int) -> (UInt32, Int)? {
        guard i < bytes.count else { return nil }
        let b0 = bytes[i]
        if b0 < 0x80 { return (UInt32(b0), 1) }
        var n = 0
        var v: UInt32 = 0
        var minimum: UInt32 = 0
        switch b0 {
        case 0xC2...0xDF: n = 2; v = UInt32(b0 & 0x1F); minimum = 0x80
        case 0xE0...0xEF: n = 3; v = UInt32(b0 & 0x0F); minimum = 0x800
        case 0xF0...0xF4: n = 4; v = UInt32(b0 & 0x07); minimum = 0x10000
        default: return nil
        }
        guard i + n <= bytes.count else { return nil }
        for k in 1..<n {
            let b = bytes[i + k]
            guard b & 0xC0 == 0x80 else { return nil }
            v = v << 6 | UInt32(b & 0x3F)
        }
        guard v >= minimum, v <= 0x10FFFF, !(0xD800...0xDFFF).contains(v) else { return nil }
        return (v, n)
    }

    /// The one identifier rule both compilers ask (KajoVM's
    /// `IdentifierRule`, primitive 171 for the kernel's scanner).
    func isLetter(_ v: UInt32) -> Bool { IdentifierRule.isLetter(v) }

    func isDigit(_ v: UInt32) -> Bool { v >= 48 && v <= 57 }

    /// Letters, digits and `_` from `pos`.
    mutating func identifierRun() -> String {
        let s = pos
        while let (v, n) = scalar(at: pos), IdentifierRule.continues(v) {
            pos += n
        }
        return String(decoding: bytes[s..<pos], as: UTF8.self)
    }

    mutating func next() throws(CompileError) -> Token {
        try skipSpace()
        let start = pos, ln = line
        func tok(_ k: TokenKind) -> Token { Token(kind: k, line: ln, start: start, end: pos) }
        guard pos < bytes.count else { return tok(.end) }
        let b = bytes[pos]
        guard let (v, n) = scalar(at: pos) else { throw fail("invalid UTF-8") }
        if isLetter(v) {
            let name = identifierRun()
            // a keyword: `name:` but not `name:=`
            if pos < bytes.count && bytes[pos] == 58 && !(pos + 1 < bytes.count && bytes[pos + 1] == 61) {
                pos += 1
                return tok(.keyword(name + ":"))
            }
            return tok(.identifier(name))
        }
        if isDigit(v) { return tok(try number()) }
        switch b {
        case 39:  // a string
            pos += 1
            return tok(.string(try quoted()))
        case 36:  // $c
            pos += 1
            guard let (c, cn) = scalar(at: pos) else { throw fail("a character literal needs a character") }
            pos += cn
            if c == 10 { line += 1 }
            return tok(.character(c))
        case 35:  // #
            pos += 1
            guard pos < bytes.count else { throw fail("a lone #") }
            let c = bytes[pos]
            if c == 40 { pos += 1; return tok(.literalArrayStart) }
            if c == 91 { pos += 1; return tok(.byteArrayStart) }
            if c == 39 {
                pos += 1
                let q = try quoted()
                guard let s = String(validating: q, as: UTF8.self) else { throw fail("invalid UTF-8") }
                return tok(.symbol(s))
            }
            if binaryCharacterSet.contains(c) {
                let s = pos
                while pos < bytes.count && binaryCharacterSet.contains(bytes[pos]) { pos += 1 }
                return tok(.symbol(String(decoding: bytes[s..<pos], as: UTF8.self)))
            }
            if let (sv, _) = scalar(at: pos), isLetter(sv) {
                var name = identifierRun()
                // keywords and colons: #at:put:, #a:b
                while pos < bytes.count && bytes[pos] == 58 {
                    pos += 1
                    name += ":"
                    if let (nv, _) = scalar(at: pos), isLetter(nv) { name += identifierRun() } else { break }
                }
                return tok(.symbol(name))
            }
            throw fail("bad symbol literal")
        case 58:  // : or :=
            pos += 1
            if pos < bytes.count && bytes[pos] == 61 { pos += 1; return tok(.assign) }
            return tok(.colon)
        case 94: pos += 1; return tok(.caret)
        case 46: pos += 1; return tok(.period)
        case 59: pos += 1; return tok(.semicolon)
        case 40: pos += 1; return tok(.leftParen)
        case 41: pos += 1; return tok(.rightParen)
        case 91: pos += 1; return tok(.leftBracket)
        case 93: pos += 1; return tok(.rightBracket)
        case 123: pos += 1; return tok(.leftBrace)
        case 125: pos += 1; return tok(.rightBrace)
        default:
            break
        }
        if binaryCharacterSet.contains(b) {
            let s = pos
            while pos < bytes.count && binaryCharacterSet.contains(bytes[pos]) {
                // `x--1` is x - -1: a minus before a digit starts a literal
                if pos > s && bytes[pos] == 45 && pos + 1 < bytes.count && bytes[pos + 1] >= 48 && bytes[pos + 1] <= 57 { break }
                pos += 1
            }
            let sel = String(decoding: bytes[s..<pos], as: UTF8.self)
            if sel == "|" { return tok(.bar) }
            if sel == "<-" { return tok(.arrow) }
            return tok(.binary(sel))
        }
        _ = n
        throw fail("unexpected character U+\(String(v, radix: 16, uppercase: true))")
    }

    /// The body of a quoted string after the opening quote ('' is a quote).
    mutating func quoted() throws(CompileError) -> [UInt8] {
        var out: [UInt8] = []
        let startLine = line
        while true {
            guard pos < bytes.count else { throw CompileError("unterminated string", file: file, line: startLine) }
            let c = bytes[pos]
            if c == 39 {
                if pos + 1 < bytes.count && bytes[pos + 1] == 39 { out.append(39); pos += 2; continue }
                pos += 1
                break
            }
            if c == 10 { line += 1 }
            out.append(c)
            pos += 1
        }
        guard String(validating: out, as: UTF8.self) != nil else { throw fail("invalid UTF-8 in a string") }
        return out
    }

    /// Digits: `123`, `16r1F`, `1.5`, `1.5e10`, `2e3` (an Integer), `1e-3`
    /// (a Float).
    mutating func number() throws(CompileError) -> TokenKind {
        func digits(_ radix: Int) -> [Int] {
            var out: [Int] = []
            while pos < bytes.count {
                let c = Int(bytes[pos])
                let d: Int
                if c >= 48 && c <= 57 { d = c - 48 }
                else if c >= 65 && c <= 90 { d = c - 55 }
                else { break }
                if d >= radix { break }
                out.append(d)
                pos += 1
            }
            return out
        }
        var radix = 10
        var ds = digits(10)
        if pos < bytes.count && bytes[pos] == 114 {  // r
            let r = ds.reduce(0) { min($0 * 10 + $1, 1000) }
            guard r >= 2 && r <= 36 else { throw fail("radix \(r) not in 2...36") }
            pos += 1
            radix = r
            ds = digits(r)
            guard !ds.isEmpty else { throw fail("no digits after the radix") }
        }
        if ds.count > 4000 { throw fail("a number literal longer than 4000 digits") }
        var fraction: [Int] = []
        if radix == 10, pos + 1 < bytes.count, bytes[pos] == 46, bytes[pos + 1] >= 48, bytes[pos + 1] <= 57 {
            pos += 1
            fraction = digits(10)
        }
        var exponent: Int? = nil
        if radix == 10, pos < bytes.count, bytes[pos] == 101 {  // e
            var p = pos + 1
            var neg = false
            if p < bytes.count && bytes[p] == 45 { neg = true; p += 1 }
            if p < bytes.count && bytes[p] >= 48 && bytes[p] <= 57 {
                pos = p
                let e = digits(10).reduce(0) { min($0 * 10 + $1, 100_000) }
                exponent = neg ? -e : e
            }
        }
        if fraction.isEmpty && (exponent ?? 0) >= 0 {
            var mag: [UInt8] = []
            func mulAdd(_ m: Int, _ a: Int) {
                var carry = a
                for i in mag.indices {
                    let x = Int(mag[i]) * m + carry
                    mag[i] = UInt8(x & 0xFF)
                    carry = x >> 8
                }
                while carry > 0 { mag.append(UInt8(carry & 0xFF)); carry >>= 8 }
            }
            for d in ds { mulAdd(radix, d) }
            if let e = exponent {
                if e > 4000 { throw fail("an exponent larger than 4000") }
                for _ in 0..<e { mulAdd(10, 0) }
            }
            while mag.last == 0 { mag.removeLast() }
            return .integer(negative: false, magnitude: mag)
        }
        var text = ds.map { String($0) }.joined()
        if !fraction.isEmpty { text += "." + fraction.map { String($0) }.joined() }
        if let e = exponent { text += "e\(e)" }
        guard let d = Double(text), d.isFinite else { throw fail("float literal out of range") }
        return .float(d)
    }
}

// MARK: - the tree

/// A node of a method's tree. Classes, so the analysis can annotate them.
class Node {
    let line: Int
    /// Module 9b: the node's source range (byte offsets, end exclusive);
    /// a send's starts at its receiver's start. The source map records the
    /// sends' ranges, and the kernel's parser computes the same ones.
    var start = 0
    var end = 0
    init(line: Int) { self.line = line }
}

final class LiteralNode: Node {
    let value: Literal
    init(_ value: Literal, line: Int) {
        self.value = value
        super.init(line: line)
    }
}

final class VariableNode: Node {
    let name: String
    /// Set by the analysis.
    var binding: Binding = .unresolved
    init(_ name: String, line: Int) {
        self.name = name
        super.init(line: line)
    }
}

final class AssignNode: Node {
    let variable: VariableNode
    let value: Node
    init(_ variable: VariableNode, _ value: Node, line: Int) {
        self.variable = variable
        self.value = value
        super.init(line: line)
    }
}

final class SendNode: Node {
    /// Optional only so that `deinit` can take a chain apart.
    private var receiverSlot: Node?
    var receiver: Node { receiverSlot! }
    let selector: String
    let arguments: [Node]
    /// Written with the arrow, `receiver <- message`: compiled as the
    /// ordinary send of `Compiler.eventualSelector`, never inlined.
    let isEventual: Bool
    /// Set by the analysis: compiled as jumps (ifTrue:, whileTrue:, to:do:, ...).
    var inlined = false
    /// The hidden temps an inlined loop uses (the limit, a counter).
    var hidden: [Variable] = []
    init(_ receiver: Node, _ selector: String, _ arguments: [Node], line: Int, eventual: Bool = false) {
        self.receiverSlot = receiver
        self.isEventual = eventual
        self.selector = selector
        self.arguments = arguments
        super.init(line: line)
    }
    var isSuper: Bool { (receiver as? VariableNode)?.name == "super" }

    /// A message chain is a left-deep list of sends of any length (the
    /// parser does not bound it): released one link at a time, not by
    /// nested deinits that would overflow the stack (module 8d's finding,
    /// docs/modules/reserve-and-depth.md).
    deinit {
        guard var next = receiverSlot as? SendNode else { return }
        receiverSlot = nil
        while isKnownUniquelyReferenced(&next), let deeper = next.receiverSlot as? SendNode {
            next.receiverSlot = nil
            next = deeper
        }
    }
}

final class CascadeNode: Node {
    let receiver: Node
    /// One message; each has an arrow of its own or none.
    typealias Part = (selector: String, arguments: [Node], line: Int, start: Int, end: Int, eventual: Bool)
    let messages: [Part]
    init(_ receiver: Node, _ messages: [Part], line: Int) {
        self.receiver = receiver
        self.messages = messages
        super.init(line: line)
    }
}

final class ArrayNode: Node {
    let elements: [Node]
    init(_ elements: [Node], line: Int) {
        self.elements = elements
        super.init(line: line)
    }
}

final class BlockNode: Node {
    let arguments: [(name: String, line: Int)]
    let temporaries: [(name: String, line: Int)]
    let statements: [Statement]
    /// Set by the analysis.
    var scope: Scope!
    init(arguments: [(name: String, line: Int)], temporaries: [(name: String, line: Int)], statements: [Statement], line: Int) {
        self.arguments = arguments
        self.temporaries = temporaries
        self.statements = statements
        super.init(line: line)
    }
}

enum Statement {
    case expression(Node)
    case ret(Node, line: Int)
}

struct PragmaNode {
    let selector: String
    let arguments: [Literal]
    let line: Int
}

/// Types 1 (docs/modules/types-1.md): a Strongtalk-style type as written,
/// kept in the tree with its source range (byte offsets, end exclusive) and
/// never read by code generation. A parenthesized type is its inner type.
struct TypeNode: Equatable {
    indirect enum Kind: Equatable {
        /// `Integer`, `Array[E]`, `Self`, `Dynamic`, `Nil`.
        case name(String, [TypeNode])
        /// `:X`, a method variable declared where it first appears.
        case variable(String)
        /// `[A, B, ^R]`.
        case block([TypeNode], TypeNode)
        /// `A | B`.
        case union([TypeNode])
        /// `X class`.
        case meta(TypeNode)
        /// `A; B`: one per signature of an overloaded method.
        case alternatives([TypeNode])
    }
    let kind: Kind
    let start: Int
    let end: Int

    /// Whether a method variable is declared in it (`:X`).
    var declaresVariable: Bool {
        switch kind {
        case .variable: return true
        case .name(_, let ts), .union(let ts), .alternatives(let ts): return ts.contains { $0.declaresVariable }
        case .block(let ts, let r): return r.declaresVariable || ts.contains { $0.declaresVariable }
        case .meta(let t): return t.declaresVariable
        }
    }

    /// The form both compilers' tests compare: the kind, the range and
    /// the parts (`Parser>>describeType:` in the kernel writes the same).
    var description: String {
        func all(_ ts: [TypeNode]) -> String { ts.map { " " + $0.description }.joined() }
        switch kind {
        case .name(let n, let args): return "(name \(n) \(start) \(end)\(all(args)))"
        case .variable(let n): return "(var \(n) \(start) \(end))"
        case .block(let args, let r): return "(block \(start) \(end)\(all(args)) ^\(r.description))"
        case .union(let ms): return "(union \(start) \(end)\(all(ms)))"
        case .meta(let t): return "(class \(start) \(end) \(t.description))"
        case .alternatives(let ts): return "(alt \(start) \(end)\(all(ts)))"
        }
    }
}

final class MethodNode {
    let selector: String
    let arguments: [(name: String, line: Int)]
    let temporaries: [(name: String, line: Int)]
    let pragmas: [PragmaNode]
    let statements: [Statement]
    let line: Int
    /// Types 1: each argument's type (nil when none is written) and the
    /// result type. Code generation never reads them.
    var argumentTypes: [TypeNode?] = []
    var resultType: TypeNode? = nil
    var scope: Scope!
    init(selector: String, arguments: [(name: String, line: Int)], temporaries: [(name: String, line: Int)],
         pragmas: [PragmaNode], statements: [Statement], line: Int) {
        self.selector = selector
        self.arguments = arguments
        self.temporaries = temporaries
        self.pragmas = pragmas
        self.statements = statements
        self.line = line
    }

    /// The types as both compilers' tests compare them: one line per
    /// argument (`-` when untyped), then the result.
    var typesDescription: String {
        (argumentTypes.map { $0?.description ?? "-" } + [resultType?.description ?? "-"]).joined(separator: "\n")
    }
}

// MARK: - the parser

/// Recursive descent over the scanner's tokens; one token of lookahead plus
/// a peek at the one after for keyword pragmas and block arguments.
struct Parser {
    var scanner: Scanner
    var token: Token
    /// Nesting of blocks, parentheses, brace and literal arrays and
    /// assignments; refused past `maxDepth` so a hostile input cannot
    /// overflow the Swift stack. 32 (256 until docs/modules/reserve-and-depth.md):
    /// a debug build costs up to 9.5 KB of stack per level (a block), a
    /// release build 1.6 KB, and the deepest input must compile on a 512 KB
    /// thread (a Swift Testing or VM worker thread), in release with a
    /// margin of four. The kernel nests 8 deep at most; the make primitive
    /// refuses blocks nested past 64. Both compilers share the limit.
    var depth = 0
    static let maxDepth = 32
    /// Module 9b: the end of the token most recently consumed.
    var lastEnd = 0
    /// Types 1: each type written in the pattern, from its `<` to its `>`
    /// (byte offsets, end exclusive), in order.
    var typeSpans: [(start: Int, end: Int)] = []

    init(_ text: [UInt8], file: String, line: Int = 1, at position: Int = 0) throws(CompileError) {
        scanner = Scanner(text, file: file, line: line)
        scanner.pos = position
        lastEnd = position
        token = try scanner.next()
    }

    func fail(_ m: String) -> CompileError { CompileError(m, file: scanner.file, line: token.line) }

    mutating func advance() throws(CompileError) {
        lastEnd = token.end
        token = try scanner.next()
    }

    mutating func expect(_ k: TokenKind, _ what: String) throws(CompileError) {
        guard token.kind == k else { throw fail("expected \(what)") }
        try advance()
    }

    mutating func enter() throws(CompileError) {
        depth += 1
        if depth > Parser.maxDepth { throw fail("nested deeper than \(Parser.maxDepth)") }
    }

    struct Pattern {
        var selector = ""
        var arguments: [(name: String, line: Int)] = []
        var argumentTypes: [TypeNode?] = []
        var resultType: TypeNode? = nil
    }

    // method := pattern pragmas? temporaries? pragmas? statements
    mutating func parseMethod() throws(CompileError) -> MethodNode {
        let line = token.line
        let p = try parsePattern()
        var pragmas = try parsePragmas()
        let temps = try parseTemporaries()
        pragmas += try parsePragmas()
        let statements = try parseStatements(inBlock: false)
        guard token.kind == .end else { throw fail("unexpected text after the method's statements") }
        let m = MethodNode(selector: p.selector, arguments: p.arguments, temporaries: temps, pragmas: pragmas, statements: statements, line: line)
        m.argumentTypes = p.argumentTypes
        m.resultType = p.resultType
        return m
    }

    /// The message pattern with its types (Types 1): an argument's type
    /// after its name, the result type after the whole pattern.
    mutating func parsePattern() throws(CompileError) -> Pattern {
        var p = Pattern()
        func argument(_ parser: inout Parser) throws(CompileError) {
            guard case .identifier(let a) = parser.token.kind else { throw parser.fail("expected an argument name") }
            p.arguments.append((a, parser.token.line))
            try parser.advance()
            p.argumentTypes.append(try parser.parseArgumentType())
        }
        switch token.kind {
        case .identifier(let name):
            p.selector = name
            try advance()
        case .binary(let op):
            p.selector = op
            try advance()
            try argument(&self)
        case .bar:
            p.selector = "|"
            try advance()
            try argument(&self)
        case .arrow:
            throw fail("<- is the eventual send, not a selector to define")
        case .keyword:
            while case .keyword(let k) = token.kind {
                p.selector += k
                try advance()
                try argument(&self)
            }
        default:
            throw fail("expected a message pattern")
        }
        if token.kind == .caret, try typeFollows(afterCaret: true) {
            try advance()
            p.resultType = try parseTypeAnnotation()
            if case .keyword = token.kind { throw fail("the result type follows the whole pattern") }
            if try typeFollows() { throw fail("a type after the result") }
            if token.kind == .caret, try typeFollows(afterCaret: true) { throw fail("two result types") }
        }
        // Overloads: every place with alternatives has the same number.
        let counts = (p.argumentTypes + [p.resultType]).compactMap { t -> Int? in
            if case .alternatives(let ts)? = t?.kind { return ts.count }
            return nil
        }
        if let n = counts.first {
            if p.arguments.isEmpty { throw fail("a unary method has no overloads") }
            if counts.contains(where: { $0 != n }) { throw fail("overloads give every place the same number of alternatives") }
        }
        return p
    }

    /// Whether the token is a `<` that starts a type: followed by a
    /// capital, `[`, `(` or `:` (with `afterCaret`, the token is `^` and
    /// the next two are looked at). The scanner is left where it was.
    mutating func typeFollows(afterCaret: Bool = false) throws(CompileError) -> Bool {
        let save = (scanner, token, lastEnd)
        defer { (scanner, token, lastEnd) = save }
        if afterCaret { try advance() }
        guard case .binary("<") = token.kind else { return false }
        try advance()
        switch token.kind {
        case .identifier(let n), .keyword(let n): return n.utf8.first.map { $0 >= 65 && $0 <= 90 } ?? false
        case .leftBracket, .leftParen, .colon: return true
        default: return false
        }
    }

    /// An argument's `<type>` when one follows, else nil.
    mutating func parseArgumentType() throws(CompileError) -> TypeNode? {
        guard try typeFollows() else { return nil }
        return try parseTypeAnnotation()
    }

    /// `<` alternatives `>`, at the `<`.
    mutating func parseTypeAnnotation() throws(CompileError) -> TypeNode {
        let spanStart = token.start
        try advance()
        let start = token.start
        let first = try parseType()
        var t = first
        if token.kind == .semicolon {
            var all = [first]
            while token.kind == .semicolon {
                try advance()
                all.append(try parseType())
            }
            t = TypeNode(kind: .alternatives(all), start: start, end: lastEnd)
        }
        try expectTypeEnd()
        typeSpans.append((spanStart, lastEnd))
        return t
    }

    /// The `>` that ends a type is one character (Types 1, starting
    /// position 2): a binary run that starts with it is split and the rest
    /// scanned again, so `^<A>| t |` and `<A><B>` read as with a blank.
    mutating func expectTypeEnd() throws(CompileError) {
        guard case .binary(let b) = token.kind, b.utf8.first == 62 else { throw fail("expected > to end the type") }
        if b == ">" { try advance(); return }
        lastEnd = token.start + 1
        scanner.pos = token.start + 1
        token = try scanner.next()
    }

    /// type := member { "|" member }
    mutating func parseType() throws(CompileError) -> TypeNode {
        try enter()
        defer { depth -= 1 }
        let start = token.start
        let first = try parseTypeMember()
        guard token.kind == .bar else { return first }
        var members = [first]
        while token.kind == .bar {
            try advance()
            members.append(try parseTypeMember())
        }
        return TypeNode(kind: .union(members), start: start, end: lastEnd)
    }

    /// member := primary [ "class" ]
    mutating func parseTypeMember() throws(CompileError) -> TypeNode {
        let start = token.start
        let p = try parseTypePrimary()
        guard case .identifier("class") = token.kind else { return p }
        try advance()
        return TypeNode(kind: .meta(p), start: start, end: lastEnd)
    }

    mutating func parseTypePrimary() throws(CompileError) -> TypeNode {
        let start = token.start
        switch token.kind {
        case .identifier(let n):
            guard let c = n.utf8.first, c >= 65, c <= 90 else { throw fail("a type name starts with a capital") }
            try advance()
            guard token.kind == .leftBracket else { return TypeNode(kind: .name(n, []), start: start, end: lastEnd) }
            try advance()
            var args = [try parseType()]
            while case .binary(",") = token.kind {
                try advance()
                args.append(try parseType())
            }
            guard token.kind == .rightBracket else { throw fail("expected ] to end the type arguments") }
            try advance()
            return TypeNode(kind: .name(n, args), start: start, end: lastEnd)
        case .colon:
            try advance()
            guard case .identifier(let n) = token.kind, let c = n.utf8.first, c >= 65, c <= 90 else {
                throw fail("expected a type variable's name after :")
            }
            try advance()
            return TypeNode(kind: .variable(n), start: start, end: lastEnd)
        case .leftBracket:
            try advance()
            var args: [TypeNode] = []
            while token.kind != .caret {
                args.append(try parseType())
                guard case .binary(",") = token.kind else { throw fail("a block type ends with ^ and its result type") }
                try advance()
            }
            try advance()
            let result = try parseType()
            guard token.kind == .rightBracket else { throw fail("expected ] to end the block type") }
            try advance()
            return TypeNode(kind: .block(args, result), start: start, end: lastEnd)
        case .leftParen:
            try advance()
            let t = try parseType()
            guard token.kind == .rightParen else { throw fail("expected ) in the type") }
            try advance()
            return t
        default:
            throw fail("expected a type")
        }
    }

    /// A class definition's type (Types 1: `#superclassType`, an instance
    /// variable's): the whole text one type, no method variable, no
    /// alternatives.
    mutating func parseClassType() throws(CompileError) -> TypeNode {
        let t = try parseType()
        if token.kind == .semicolon { throw fail("alternatives are written in a method's pattern") }
        guard token.kind == .end else { throw fail("unexpected text after the type") }
        if t.declaresVariable { throw fail("a method variable is declared in a method's pattern") }
        return t
    }

    /// `<keyword: literal ...>` or `<unary>`; any number.
    mutating func parsePragmas() throws(CompileError) -> [PragmaNode] {
        var out: [PragmaNode] = []
        while case .binary("<") = token.kind {
            let line = token.line
            // Types 1: a capital, [, ( or : after the < is a type's start,
            // and a type is written only in the pattern.
            if try typeFollows() { throw fail("a pragma name starts with a lowercase letter") }
            try advance()
            var selector = ""
            var args: [Literal] = []
            switch token.kind {
            case .identifier(let name):
                selector = name
                try advance()
            case .keyword:
                while case .keyword(let k) = token.kind {
                    selector += k
                    try advance()
                    args.append(try parsePragmaLiteral())
                }
            default:
                throw fail("expected a pragma")
            }
            guard case .binary(">") = token.kind else { throw fail("expected > to end the pragma") }
            try advance()
            out.append(PragmaNode(selector: selector, arguments: args, line: line))
        }
        return out
    }

    mutating func parsePragmaLiteral() throws(CompileError) -> Literal {
        if case .identifier(let n) = token.kind {
            switch n {
            case "nil": try advance(); return .nilObject
            case "true": try advance(); return .trueObject
            case "false": try advance(); return .falseObject
            default: throw fail("a pragma argument must be a literal")
            }
        }
        guard let l = try parseLiteralToken(allowNegative: true) else { throw fail("a pragma argument must be a literal") }
        return l
    }

    mutating func parseTemporaries() throws(CompileError) -> [(name: String, line: Int)] {
        var temps: [(String, Int)] = []
        if case .binary("||") = token.kind {  // `||`: no temporaries
            try advance()
            return []
        }
        guard token.kind == .bar else { return [] }
        try advance()
        while case .identifier(let n) = token.kind {
            temps.append((n, token.line))
            try advance()
        }
        guard token.kind == .bar else { throw fail("expected | to end the temporaries") }
        try advance()
        return temps
    }

    mutating func parseStatements(inBlock: Bool) throws(CompileError) -> [Statement] {
        var out: [Statement] = []
        while true {
            if token.kind == .end || (inBlock && token.kind == .rightBracket) { return out }
            if token.kind == .period { try advance(); continue }
            if token.kind == .caret {
                let line = token.line
                try advance()
                out.append(.ret(try parseExpression(), line: line))
                while token.kind == .period { try advance() }
                if token.kind == .end || (inBlock && token.kind == .rightBracket) { return out }
                throw fail("statements after a return")
            }
            out.append(.expression(try parseExpression()))
            if token.kind == .period { try advance(); continue }
            if token.kind == .end || (inBlock && token.kind == .rightBracket) { return out }
            throw fail("expected a period or the end of the statements")
        }
    }

    mutating func parseExpression() throws(CompileError) -> Node {
        if case .identifier(let name) = token.kind {
            // an assignment needs the token after the identifier
            let save = (scanner, token, lastEnd)
            let line = token.line
            try advance()
            if token.kind == .assign {
                try advance()
                try enter()
                defer { depth -= 1 }
                return AssignNode(VariableNode(name, line: line), try parseExpression(), line: line)
            }
            (scanner, token, lastEnd) = save
        }
        let receiver = try parsePrimary()
        return try parseCascade(receiver)
    }

    /// The token's line and whether it is a `;`, asked by functions of
    /// their own: a debug build copies the whole token into the frame of
    /// whoever reads a part of it, and these are read at every level of
    /// nesting (`StackDepthTests`). Mutating, as `send` is, though they
    /// change nothing: the parser is then passed by its address, where a
    /// plain method's caller copies all of it into its own frame.
    @inline(never) mutating func tokenLine() -> Int { token.line }
    @inline(never) mutating func atSemicolon() -> Bool { token.kind == .semicolon }

    mutating func parseCascade(_ receiver: Node) throws(CompileError) -> Node {
        let first = try parseMessages(receiver)
        guard atSemicolon() else { return first }
        guard let send = first as? SendNode else { throw fail("a cascade needs a message before ;") }
        var messages: [CascadeNode.Part] = [(send.selector, send.arguments, send.line, send.start, send.end, send.isEventual)]
        while atSemicolon() {
            try advance()
            let line = tokenLine()
            // one message to the cascade's receiver: unary* binary* keyword?
            let placeholder = VariableNode("", line: line)
            guard let m = try parseMessages(placeholder) as? SendNode else { throw fail("expected a message after ;") }
            // flatten: the first message of the chain goes to the cascade's
            // receiver; further ones are not allowed without parentheses.
            guard m.receiver === placeholder else { throw fail("a cascade part is one message") }
            try addPart(m, to: &messages, of: send, line: line)
        }
        return CascadeNode(send.receiver, messages, line: receiver.line)
    }

    /// A cascade's later part; `first` is the cascade's first message.
    @inline(never)
    mutating func addPart(_ m: SendNode, to messages: inout [CascadeNode.Part], of first: SendNode, line: Int) throws(CompileError) {
        if m.isEventual && first.isSuper { throw CompileError(Parser.eventualToSuper, file: scanner.file, line: line) }
        messages.append((m.selector, m.arguments, line, first.receiver.start, lastEnd, m.isEventual))
    }

    /// Which message of the grammar an arrow is asked about.
    enum MessageKind { case unary, binary, keyword }

    static let eventualToSuper = "an eventual send to super"

    /// Whether the token is an arrow with a message of `kind` after it. If
    /// so the arrow is consumed and the token is that message's first; if
    /// not, nothing has moved. One token of lookahead, the scanner saved as
    /// `typeFollows` does; functions of their own, never inlined back, so
    /// that no level of nesting pays for the saved scanner
    /// (`StackDepthTests`).
    @inline(never)
    mutating func takeArrow(before kind: MessageKind, to receiver: Node) throws(CompileError) -> Bool {
        guard case .arrow = token.kind else { return false }
        return try arrowMarks(kind, to: receiver)
    }

    @inline(never)
    private mutating func arrowMarks(_ kind: MessageKind, to receiver: Node) throws(CompileError) -> Bool {
        let save = (scanner, token, lastEnd)
        try advance()
        let follows: Bool
        switch token.kind {
        case .identifier: follows = kind == .unary
        case .binary: follows = kind == .binary && !negativeNumberFollows
        case .bar: follows = kind == .binary
        case .keyword: follows = kind == .keyword
        default: follows = false
        }
        guard follows else {
            (scanner, token, lastEnd) = save
            return false
        }
        if (receiver as? VariableNode)?.name == "super" {
            throw CompileError(Parser.eventualToSuper, file: scanner.file, line: save.1.line)
        }
        return true
    }

    /// An arrow that no message took is an error, at its own line.
    @inline(never)
    mutating func refuseArrow() throws(CompileError) {
        guard case .arrow = token.kind else { return }
        let line = token.line
        try advance()
        var message = "a message follows <-"
        if case .keyword = token.kind {
            message = "a keyword message after <- in a keyword argument: put its receiver in parentheses"
        } else if negativeNumberFollows {
            message += ", not a negative number (an eventual minus is <- - 1)"
        }
        throw CompileError(message, file: scanner.file, line: line)
    }

    /// A send that ends with the token last consumed. A function of its
    /// own for the callers' frames, as `takeArrow`.
    @inline(never)
    mutating func send(_ receiver: Node, _ selector: String, _ arguments: [Node], line: Int, eventual: Bool) -> Node {
        let s = SendNode(receiver, selector, arguments, line: line, eventual: eventual)
        s.start = receiver.start
        s.end = lastEnd
        return s
    }

    /// The token is a `-` with a digit right after it: a literal's sign.
    var negativeNumberFollows: Bool {
        let p = scanner.pos
        return token.kind == .binary("-") && token.end == p && p < scanner.bytes.count && scanner.bytes[p] >= 48 && scanner.bytes[p] <= 57
    }

    /// unary* binary* keyword? applied to `receiver`, where
    ///   unary := [<-] identifier, binary := [<-] operator operand,
    ///   keyword := [<-] (keyword operand)+
    /// so an arrow marks one message and leaves its precedence as it is. An
    /// arrow still there after them marks none: an error.
    mutating func parseMessages(_ receiver: Node) throws(CompileError) -> Node {
        let r = try parseBinaryMessages(try parseUnaryMessages(receiver))
        let eventual = try takeArrow(before: .keyword, to: r)
        let line = tokenLine()
        var selector = ""
        var args: [Node] = []
        while try takeKeyword(into: &selector) {
            let a = try parsePrimary()
            args.append(try parseBinaryMessages(try parseUnaryMessages(a)))
        }
        try refuseArrow()
        return args.isEmpty ? r : send(r, selector, args, line: line, eventual: eventual)
    }

    /// A keyword, consumed and added to `selector`; false when the token is
    /// none. This and `takeOperator` keep the token's copies out of the
    /// recursive functions' frames.
    @inline(never)
    mutating func takeKeyword(into selector: inout String) throws(CompileError) -> Bool {
        guard case .keyword(let k) = token.kind else { return false }
        selector += k
        try advance()
        return true
    }

    /// A binary message's operator, consumed; nil when the token is none.
    @inline(never)
    mutating func takeOperator() throws(CompileError) -> String? {
        let op: String
        switch token.kind {
        case .binary(let b): op = b
        case .bar: op = "|"
        default: return nil
        }
        try advance()
        return op
    }

    /// A chain of unary and binary sends is a left-deep tree of any length:
    /// the parser builds it in a loop, and the analysis and code generation
    /// walk it in loops (`Compiler.chain`), so it is not held to the nesting
    /// limit (module 8d held it; docs/modules/reserve-and-depth.md).
    mutating func parseUnaryMessages(_ receiver: Node) throws(CompileError) -> Node {
        var r = receiver
        while true {
            let eventual = try takeArrow(before: .unary, to: r)
            guard case .identifier(let name) = token.kind else { return r }
            let line = token.line
            try advance()
            r = send(r, name, [], line: line, eventual: eventual)
        }
    }

    mutating func parseBinaryMessages(_ receiver: Node) throws(CompileError) -> Node {
        var r = receiver
        while true {
            let eventual = try takeArrow(before: .binary, to: r)
            let line = tokenLine()
            guard let op = try takeOperator() else { return r }
            r = send(r, op, [try parseUnaryMessages(try parsePrimary())], line: line, eventual: eventual)
        }
    }

    mutating func parsePrimary() throws(CompileError) -> Node {
        let start = token.start
        let n = try parsePrimaryNode()
        // A parenthesized expression keeps its own range.
        if n.end == 0 {
            n.start = start
            n.end = lastEnd
        }
        return n
    }

    /// A brace array, its `{` the current token. A function of its own,
    /// never inlined back, so a block or a parenthesis does not pay its
    /// stack (`StackDepthTests`).
    @inline(never)
    mutating func parseBraceArray(_ line: Int) throws(CompileError) -> Node {
        try advance()
        try enter()
        defer { depth -= 1 }
        var elements: [Node] = []
        while token.kind != .rightBrace {
            if token.kind == .period { try advance(); continue }
            elements.append(try parseExpression())
            if token.kind == .period { try advance(); continue }
            guard token.kind == .rightBrace else { throw fail("expected . or } in a brace array") }
        }
        try advance()
        return ArrayNode(elements, line: line)
    }

    mutating func parsePrimaryNode() throws(CompileError) -> Node {
        let line = token.line
        switch token.kind {
        case .identifier(let name):
            try advance()
            switch name {
            case "nil": return LiteralNode(.nilObject, line: line)
            case "true": return LiteralNode(.trueObject, line: line)
            case "false": return LiteralNode(.falseObject, line: line)
            default: return VariableNode(name, line: line)
            }
        case .leftParen:
            try advance()
            try enter()
            defer { depth -= 1 }
            let e = try parseExpression()
            try expect(.rightParen, ")")
            return e
        case .leftBracket:
            return try parseBlock()
        case .leftBrace:
            return try parseBraceArray(line)
        default:
            guard let l = try parseLiteralToken(allowNegative: true) else { throw fail("expected an expression") }
            return LiteralNode(l, line: line)
        }
    }

    mutating func parseBlock() throws(CompileError) -> BlockNode {
        let line = token.line
        try advance()
        try enter()
        defer { depth -= 1 }
        var args: [(String, Int)] = []
        while token.kind == .colon {
            try advance()
            guard case .identifier(let n) = token.kind else { throw fail("expected a block argument name") }
            args.append((n, token.line))
            try advance()
        }
        if !args.isEmpty {
            if case .binary("||") = token.kind {
                // `[:x || t | ...]`: the argument bar and the temporaries' bar
                token = Token(kind: .bar, line: token.line, start: token.start + 1, end: token.end)
            } else if token.kind == .bar {
                try advance()
            } else if token.kind != .rightBracket {
                throw fail("expected | after the block arguments")
            }
        }
        let temps = try parseTemporaries()
        let statements = try parseStatements(inBlock: true)
        try expect(.rightBracket, "]")
        return BlockNode(arguments: args, temporaries: temps, statements: statements, line: line)
    }

    /// A literal token: numbers (a `-` immediately before one negates it),
    /// strings, characters, symbols, `#(...)` and `#[...]`. nil if the token
    /// starts none.
    mutating func parseLiteralToken(allowNegative: Bool) throws(CompileError) -> Literal? {
        switch token.kind {
        case .binary("-") where allowNegative:
            // `-` directly followed by a number
            guard negativeNumberFollows else { return nil }
            try advance()
            switch token.kind {
            case .integer(_, let mag):
                try advance()
                return integerLiteral(negative: true, mag)
            case .float(let d):
                try advance()
                return .float((-d).bitPattern)
            default:
                throw fail("expected a number after -")
            }
        case .integer(let neg, let mag):
            try advance()
            return integerLiteral(negative: neg, mag)
        case .float(let d):
            try advance()
            return .float(d.bitPattern)
        case .string(let b):
            try advance()
            return .string(b)
        case .character(let c):
            try advance()
            return .character(c)
        case .symbol(let s):
            try advance()
            return .symbol(s)
        case .literalArrayStart:
            try advance()
            return try parseLiteralArrayBody()
        case .byteArrayStart:
            try advance()
            return try parseByteArrayBody()
        default:
            return nil
        }
    }

    /// Inside `#( ... )`: literals, bare identifiers and keywords as Symbols
    /// (nil, true and false as themselves), `( ... )` and `[ ... ]` nested.
    mutating func parseLiteralArrayBody() throws(CompileError) -> Literal {
        try enter()
        defer { depth -= 1 }
        var out: [Literal] = []
        while true {
            switch token.kind {
            case .rightParen:
                try advance()
                return .array(out)
            case .end:
                throw fail("unterminated literal array")
            case .leftParen, .literalArrayStart:
                try advance()
                out.append(try parseLiteralArrayBody())
            case .leftBracket, .byteArrayStart:
                try advance()
                out.append(try parseByteArrayBody())
            case .identifier(let n):
                try advance()
                switch n {
                case "nil": out.append(.nilObject)
                case "true": out.append(.trueObject)
                case "false": out.append(.falseObject)
                default:
                    // `#(foo:bar:)` scans as keywords; an identifier is a Symbol
                    out.append(.symbol(n))
                }
            case .keyword(let k):
                var s = k
                var lastEnd = token.end
                try advance()
                while case .keyword(let k2) = token.kind, token.start == lastEnd {
                    s += k2
                    lastEnd = token.end
                    try advance()
                }
                out.append(.symbol(s))
            case .binary where !negativeNumberFollows, .bar, .arrow:
                out.append(try parseOperatorSymbol())
            default:
                guard let l = try parseLiteralToken(allowNegative: true) else { throw fail("unexpected token in a literal array") }
                out.append(l)
            }
        }
    }

    /// An operator as a Symbol in a literal array: `|` and the arrow, which
    /// are tokens of their own, are Symbols there too.
    @inline(never)
    mutating func parseOperatorSymbol() throws(CompileError) -> Literal {
        let name: String
        switch token.kind {
        case .binary(let b): name = b
        case .arrow: name = "<-"
        default: name = "|"
        }
        try advance()
        return .symbol(name)
    }

    mutating func parseByteArrayBody() throws(CompileError) -> Literal {
        var out: [UInt8] = []
        while true {
            switch token.kind {
            case .rightBracket:
                try advance()
                return .byteArray(out)
            case .integer(false, let mag) where mag.count <= 1:
                out.append(mag.first ?? 0)
                try advance()
            default:
                throw fail("a byte array holds integers 0 to 255")
            }
        }
    }
}

/// A SmallInteger literal when it fits, else a LargeInteger.
func integerLiteral(negative: Bool, _ mag: [UInt8]) -> Literal {
    if mag.count <= 8 {
        var v: UInt64 = 0
        for (i, b) in mag.enumerated() { v |= UInt64(b) << (8 * UInt64(i)) }
        let limit: UInt64 = 1 << 62
        if !negative && v < limit { return .integer(Int64(v)) }
        if negative && v <= limit { return .integer(v == limit ? -Int64(limit) : -Int64(v)) }
    }
    if mag.isEmpty { return .integer(0) }
    return .largeInteger(negative: negative, magnitude: mag)
}

/// Parse a method's source (pattern, pragmas, temporaries, statements).
func parseMethod(_ source: [UInt8], file: String, line: Int = 1) throws(CompileError) -> MethodNode {
    // A method's source becomes a String in the image (its recorded
    // source), and every String there is valid UTF-8: the scanner checks
    // the scalars it reads, but not a comment's bytes, so the whole source
    // is checked first (found by the syntax fuzzer's kernel mode, the
    // review fixes, part 2, item 7; the kernel's compiler is never handed
    // other bytes).
    guard String(validating: source, as: UTF8.self) != nil else { throw CompileError("invalid UTF-8", file: file, line: line) }
    var p = try Parser(source, file: file, line: line)
    return try p.parseMethod()
}
