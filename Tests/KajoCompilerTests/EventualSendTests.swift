// The arrow (docs/modules/eventual-send.md): `receiver <- message` is an
// eventual send, read by both compilers and compiled to the ordinary send
// `receiver eventualSend: #selector withArguments: {args}`. Three tables:
// what compiles, each beside the plain source it must equal; what stays an
// operator; and what is refused, with the message and the line. Each source
// is also an entry of the compilers' corpus.

import Foundation
import Testing
@testable import KajoDev
@testable import KajoCompiler
@testable import KajoVM

/// Sources with an arrow, each with the source without one that compiles to
/// the same method but for the source map.
let arrowSends: [(source: String, plain: String)] = [
    // the arrow before each kind of message
    ("f: x ^ x <- foo", "f: x ^ x eventualSend: #foo withArguments: {}"),
    ("f: x ^ x<-foo", "f: x ^ x eventualSend: #foo withArguments: {}"),
    ("f: x ^ x <- \"a comment\"\n\tfoo", "f: x ^ x eventualSend: #foo withArguments: {}"),
    ("f: x with: y ^ x <- + y", "f: x with: y ^ x eventualSend: #+ withArguments: {y}"),
    ("f: x with: y ^ x <- | y", "f: x with: y ^ x eventualSend: #| withArguments: {y}"),
    ("f: x with: y ^ x <- at: 1 put: y", "f: x with: y ^ x eventualSend: #at:put: withArguments: {1. y}"),
    ("f: x x <- foo", "f: x x eventualSend: #foo withArguments: {}"),
    // its message keeps its precedence
    ("f: session ^ session <- profile <- name",
     "f: session ^ (session eventualSend: #profile withArguments: {}) eventualSend: #name withArguments: {}"),
    ("f: x with: y ^ x + y <- size", "f: x with: y ^ x + (y eventualSend: #size withArguments: {})"),
    ("f: x with: y ^ x + y <- at: a", "f: x with: y ^ (x + y) eventualSend: #at: withArguments: {a}"),
    ("f: x with: y ^ x + y <- * a", "f: x with: y ^ (x + y) eventualSend: #* withArguments: {a}"),
    ("f: x with: y ^ x <- foo + y <- bar: a",
     "f: x with: y ^ ((x eventualSend: #foo withArguments: {}) + y) eventualSend: #bar: withArguments: {a}"),
    ("f: x with: y ^ x <- + y bar", "f: x with: y ^ x eventualSend: #+ withArguments: {y bar}"),
    ("f: x ^ x <- foo bar", "f: x ^ (x eventualSend: #foo withArguments: {}) bar"),
    // in a keyword argument
    ("f: x with: y ^ x foo: y <- bar", "f: x with: y ^ x foo: (y eventualSend: #bar withArguments: {})"),
    ("f: x with: y ^ x foo: y <- + 1 bar: y <- baz",
     "f: x with: y ^ x foo: (y eventualSend: #+ withArguments: {1}) bar: (y eventualSend: #baz withArguments: {})"),
    ("f: x with: y ^ x <- foo: (y <- bar: 1) bar: 2",
     "f: x with: y ^ x eventualSend: #foo:bar: withArguments: {(y eventualSend: #bar: withArguments: {1}). 2}"),
    // Decided here 5: a cascade's part carries its own flag
    ("f: x ^ x <- foo; <- bar; baz", "f: x ^ x eventualSend: #foo withArguments: {}; eventualSend: #bar withArguments: {}; baz"),
    ("f: x ^ x foo; <- at: 1 put: 2; <- + 3; yourself",
     "f: x ^ x foo; eventualSend: #at:put: withArguments: {1. 2}; eventualSend: #+ withArguments: {3}; yourself"),
    ("f: x x + 1; <- size", "f: x x + 1; eventualSend: #size withArguments: {}"),
    // Decided here 3: never inlined, never a special send
    ("f: x ^ x <- ifTrue: [1]", "f: x ^ x eventualSend: #ifTrue: withArguments: {[1]}"),
    ("f: x ^ x <- ifTrue: [1] ifFalse: [^ 2]", "f: x ^ x eventualSend: #ifTrue:ifFalse: withArguments: {[1]. [^ 2]}"),
    ("f: x ^ x <- and: [x]", "f: x ^ x eventualSend: #and: withArguments: {[x]}"),
    ("f: x ^ x <- ifNil: [1]", "f: x ^ x eventualSend: #ifNil: withArguments: {[1]}"),
    ("f: x ^ x <- ifNotNil: [:e | e]", "f: x ^ x eventualSend: #ifNotNil: withArguments: {[:e | e]}"),
    ("f: x x <- timesRepeat: [a := x]", "f: x x eventualSend: #timesRepeat: withArguments: {[a := x]}"),
    ("f: x ^ [x] <- whileTrue", "f: x ^ [x] eventualSend: #whileTrue withArguments: {}"),
    ("f: x ^ [x] <- whileTrue: [a]", "f: x ^ [x] eventualSend: #whileTrue: withArguments: {[a]}"),
    ("f: x ^ [x] <- repeat", "f: x ^ [x] eventualSend: #repeat withArguments: {}"),
    ("f: x ^ 1 <- to: x do: [:i | i]", "f: x ^ 1 eventualSend: #to:do: withArguments: {x. [:i | i]}"),
    ("f: x ^ 1 <- to: x by: 2 do: [:i | i]", "f: x ^ 1 eventualSend: #to:by:do: withArguments: {x. 2. [:i | i]}"),
    ("f: x | t | t := 0. x <- ifTrue: [t := t + 1]. ^ t",
     "f: x | t | t := 0. x eventualSend: #ifTrue: withArguments: {[t := t + 1]}. ^ t"),
    ("f: x ^ x <- + 1", "f: x ^ x eventualSend: #+ withArguments: {1}"),
    ("f: x ^ x <- size", "f: x ^ x eventualSend: #size withArguments: {}"),
    ("f: x ^ x <- at: 1", "f: x ^ x eventualSend: #at: withArguments: {1}"),
    ("f: x ^ x <- value", "f: x ^ x eventualSend: #value withArguments: {}"),
    ("f: x ^ x <- == nil", "f: x ^ x eventualSend: #== withArguments: {nil}"),
    ("f: x ^ x <- isNil", "f: x ^ x eventualSend: #isNil withArguments: {}"),
    ("f: x ^ x foo; <- ifTrue: [1]", "f: x ^ x foo; eventualSend: #ifTrue: withArguments: {[1]}"),
    // an ordinary send of an eventual one's answer is inlined as ever
    ("f: x ^ x <- foo ifTrue: [1]", "f: x ^ (x eventualSend: #foo withArguments: {}) ifTrue: [1]"),
    // an eventual minus
    ("f: x ^ x <- - 1", "f: x ^ x eventualSend: #- withArguments: {1}"),
    ("f: x ^ x <- - -1", "f: x ^ x eventualSend: #- withArguments: {-1}"),
    // in each place an expression stands
    ("f: x ^ [:e | e <- foo]", "f: x ^ [:e | e eventualSend: #foo withArguments: {}]"),
    ("f: x ^ {x <- foo. x <- + 1}", "f: x ^ {x eventualSend: #foo withArguments: {}. x eventualSend: #+ withArguments: {1}}"),
    ("f: x a := x <- foo. ^ self <- bar: super baz",
     "f: x a := x eventualSend: #foo withArguments: {}. ^ self eventualSend: #bar: withArguments: {super baz}"),
    // the trap that stays: an assignment written by habit
    ("f: x with: y x <- y", "f: x with: y x eventualSend: #y withArguments: {}"),
]

/// What the arrow does not take: each with the plain source it equals.
let notArrows: [(source: String, plain: String)] = [
    ("f: x ^ x <-1", "f: x ^ x < -1"),
    ("f: x ^ x<-1", "f: x ^ x < -1"),
    ("f: x ^ x <-1.5", "f: x ^ x < -1.5"),
    ("f: x with: y ^ x <-- y", "f: x with: y ^ x perform: #<-- with: y"),
    ("f: x with: y ^ x <-= y", "f: x with: y ^ x perform: #<-= with: y"),
    ("f ^ #<-", "f ^ #'<-'"),
    ("f ^ #(<- 1)", "f ^ #(#'<-' 1)"),
    ("f ^ #(foo <- bar)", "f ^ #(#foo #'<-' #bar)"),
    ("f ^ #(#<- (<-))", "f ^ #(#'<-' #(#'<-'))"),
    ("f ^ #(<-1)", "f ^ #(#< -1)"),
    ("f ^ #(<--1)", "f ^ #(#'<-' -1)"),
]

let noMessage = "a message follows <-"
let negativeNumber = "a message follows <-, not a negative number (an eventual minus is <- - 1)"
let secondKeywords = "a keyword message after <- in a keyword argument: put its receiver in parentheses"
let eventualToSuper = "an eventual send to super"
let arrowPattern = "<- is the eventual send, not a selector to define"

/// What is refused, with the line and the message in both compilers.
let arrowRefusals: [(source: String, line: Int, message: String)] = [
    // no message after the arrow
    ("f: x ^ x <- 5", 1, noMessage),
    ("f: x ^ x <- (x)", 1, noMessage),
    ("f: x ^ x <- .", 1, noMessage),
    ("f: x ^ x <-", 1, noMessage),
    ("f: x ^ x <- 'a'", 1, noMessage),
    ("f: x ^ x <- #a", 1, noMessage),
    ("f: x ^ x <- [x]", 1, noMessage),
    ("f: x ^ x <- {x}", 1, noMessage),
    ("f: x ^ x <- ^ x", 1, noMessage),
    ("f: x ^ x <- ; foo", 1, noMessage),
    ("f: x ^ x <- <- foo", 1, noMessage),
    ("f: x ^ (x <- )", 1, noMessage),
    ("f: x ^ x foo <- 5", 1, noMessage),
    ("f: x ^ x + x <- 5", 1, noMessage),
    ("f: x ^ x foo; <- 5", 1, noMessage),
    // a negative number (Decided here 6)
    ("f: x ^ x <- -1", 1, negativeNumber),
    ("f: x ^ x <--1", 1, negativeNumber),
    ("f: x ^ x <- -1.5", 1, negativeNumber),
    // left over in a keyword message (Decided here 7)
    ("f: x ^ x foo: x <- 5", 1, noMessage),
    ("f: x ^ x foo: x <- -1", 1, negativeNumber),
    ("f: x ^ x foo: x <- bar: x", 1, secondKeywords),
    ("f: x ^ x foo: 1 <- bar: 2", 1, secondKeywords),
    ("f: x ^ x <- foo: 1 <- bar: 2", 1, secondKeywords),
    ("f: x ^ x at: 1 put: 2 <- at: 3", 1, secondKeywords),
    ("f: x ^ x yourself; foo: 1 <- bar: 2", 1, secondKeywords),
    // super (Decided here 4)
    ("f ^ super <- foo", 1, eventualToSuper),
    ("f ^ super <- + 1", 1, eventualToSuper),
    ("f ^ super <- foo: 1", 1, eventualToSuper),
    ("f ^ super <- ifTrue: [1]", 1, eventualToSuper),
    ("f ^ (super) <- foo", 1, eventualToSuper),
    ("f ^ 1 + super <- foo", 1, eventualToSuper),
    ("f ^ super <- foo; bar", 1, eventualToSuper),
    ("f ^ super foo; <- bar", 1, eventualToSuper),
    ("f ^ super foo; bar; <- baz: 1", 1, eventualToSuper),
    // the arrow is no selector to define
    ("<- x ^ x", 1, arrowPattern),
    ("<- ^ 1", 1, arrowPattern),
    // refusals that are older than the arrow
    ("f ^ <- foo", 1, "expected an expression"),
    ("f: x <- foo", 1, "expected an expression"),
    ("f: x ^ x + <- foo", 1, "expected an expression"),
    ("f: x ^ x foo: <- bar", 1, "expected an expression"),
    ("f: x ^ x foo; <- bar baz", 1, "a cascade part is one message"),
    ("f: x ^ x; <- foo", 1, "a cascade needs a message before ;"),
    // the line is the arrow's own
    ("f: x\n\t^ x\n\t\t<-\n\t\t5", 3, noMessage),
    ("f: x\n\t^ x\n\t\t<-\n\t\t-1", 3, negativeNumber),
    ("f: x\n\t^ x foo: 1\n\t\t<-\n\t\tbar: 2", 3, secondKeywords),
    ("f\n\t^ super\n\t\t<-\n\t\tfoo", 3, eventualToSuper),
    ("f\n\t^ super foo;\n\t\t<-\n\t\tbar", 3, eventualToSuper),
]

/// A token after the arrow that does not scan is the scanner's refusal, not
/// the arrow's: both compilers refuse it at the same line, each scanner in
/// words of its own.
let unscannableAfterTheArrow: [(source: String, line: Int, bootstrap: String, kernel: String)] = [
    ("f: x\n\t^ x <- 99r1", 2, "radix 99 not in 2...36", "radix not in 2...36"),
]

/// nil when two methods hold the same code, the source map left out, else
/// the first difference.
func sameButTheMap(_ a: AssembledMethod, _ b: AssembledMethod) -> String? {
    if a.bytecodes != b.bytecodes { return "bytecodes \(listing(a)) against \(listing(b))" }
    if a.argc != b.argc || a.temps != b.temps || a.maxStack != b.maxStack || a.primitive != b.primitive || a.flags != b.flags { return "header" }
    func literals(_ m: AssembledMethod) -> [Literal] { m.flags & MethodFlags.sourceMap != 0 ? Array(m.literals.dropLast()) : m.literals }
    if literals(a) != literals(b) { return "literals \(literals(a)) against \(literals(b))" }
    if a.blocks.count != b.blocks.count { return "block count" }
    for (x, y) in zip(a.blocks, b.blocks) { if let d = sameButTheMap(x, y) { return "block: \(d)" } }
    return nil
}

/// The bootstrap compiler's outcome: `accepted`, or the refusal as the
/// kernel's is written below.
func arrowOutcome(_ source: String) -> String {
    do {
        _ = try compile(source, ivars: ["a", "b"])
        return "accepted"
    } catch let e as CompileError { return "refused line \(e.line): \(e.message)" } catch { return "\(error)" }
}

@Suite struct EventualSendTests {
    @Test func anArrowCompilesToOneOrdinarySend() throws {
        var differ: [String] = []
        for c in arrowSends + notArrows.filter({ !$0.plain.contains("perform:") }) {
            do {
                if let d = sameButTheMap(try compile(c.source, ivars: ["a", "b"]), try compile(c.plain, ivars: ["a", "b"])) {
                    differ.append("\(c.source): \(d)")
                }
            } catch { differ.append("\(c.source): \(error)") }
        }
        #expect(differ.isEmpty, "\(differ.count) differ:\n\(differ.joined(separator: "\n"))")
        // A longer run is a binary selector, as it was.
        #expect(listing(try compile("f: x with: y ^ x <-- y")).contains { $0.hasPrefix("send") && $0.contains("\"<--\"") })
        #expect(listing(try compile("f: x with: y ^ x <-= y")).contains { $0.hasPrefix("send") && $0.contains("\"<-=\"") })
    }

    /// One send in the bytecodes and one in the source map, over the whole
    /// `receiver <- message`.
    @Test func theOneSendIsMarkedWithTheWholeRange() throws {
        func ranges(_ s: String) throws -> [String] {
            let m = try compile(s, ivars: ["a", "b"])
            guard case .byteArray(let map)? = m.literals.last, let entries = SourceMap.decode(map) else { return [] }
            let b = Array(s.utf8)
            return entries.map { String(decoding: b[Int($0.start)..<Int($0.end)], as: UTF8.self) }
        }
        #expect(try ranges("f: x ^ x <- foo: 1 bar: 2") == ["x <- foo: 1 bar: 2"])
        #expect(try ranges("f: x ^ x <- foo") == ["x <- foo"])
        #expect(try ranges("f: x ^ x <- foo <- + 1") == ["x <- foo", "x <- foo <- + 1"])
        #expect(try ranges("f: x ^ x foo: x <- bar") == ["x <- bar", "x foo: x <- bar"])
        #expect(try ranges("f: x ^ x <- foo; <- bar: 1") == ["x <- foo", "x <- foo; <- bar: 1"])
    }

    /// Each refusal has its message at its line, in both compilers: the
    /// corpus passes when both wrongly accept. The arrow's own are in the
    /// same words; a token that does not scan is in each scanner's.
    @Test func bothCompilersRefuseWithTheSameMessageAtTheSameLine() throws {
        let table = arrowRefusals.map { ($0.source, $0.line, $0.message, $0.message) }
            + unscannableAfterTheArrow.map { ($0.source, $0.line, $0.bootstrap, $0.kernel) }
        let sources = table.map(\.0)
        let expected = table.map { "refused line \($0.1): \($0.2)" }
        let expectedOfTheKernel = table.map { "refused line \($0.1): \($0.3)" }
        let mine = sources.map(arrowOutcome)
        for (k, s) in sources.enumerated() { #expect(mine[k] == expected[k], "the bootstrap on <\(s)>") }
        let image = try Image.load(image: kernelImage)
        defer { image.destroy() }
        let theirs = try smalltalkStrings(image, "evaluateStrings:", sources.map { s in
            "[Compiler compile: '\(s.replacingOccurrences(of: "'", with: "''"))' in: MakeFuzzSample. 'accepted'] on: CompileError do: [:e | 'refused line ' , e line printString , ': ' , e reason]"
        })
        #expect(theirs.count == sources.count)
        for (k, s) in sources.enumerated() where k < theirs.count { #expect(theirs[k] == expectedOfTheKernel[k], "the kernel on <\(s)>") }
    }

    /// The kernel's compiler makes the bootstrap's method of every source of
    /// the tables, source map and all, and of the plain ones beside them.
    @Test func bothCompilersMakeTheSameMethod() throws {
        let sources = (arrowSends + notArrows).flatMap { [$0.source, $0.plain] }
        let d = try agreement(sources)
        #expect(d.isEmpty, "\(d.count) of \(sources.count) disagree: \(d.map { "\($0.0) => \($0.1.prefix(200))" }.joined(separator: "\n"))")
    }

    /// An ordinary send takes at most 255 arguments. An eventual one has
    /// two, and its Array takes more, in both compilers.
    @Test func bothCompilersTakeMoreArgumentsThanAnOrdinarySend() throws {
        func send(_ n: Int) -> String { "f ^ self <- " + (1...n).map { "k\($0): 1" }.joined(separator: " ") }
        #expect(arrowOutcome(send(255)) == "accepted")
        #expect(arrowOutcome(send(256)) == "accepted")
        #expect(arrowOutcome(send(256).replacingOccurrences(of: "<-", with: "")).hasPrefix("refused"))
        let d = try agreement([send(255), send(256)])
        #expect(d.isEmpty, "\(d.map { $0.1.prefix(200) })")
    }

    /// Both readers of class files refuse a method named by the arrow, and
    /// read one whose body holds arrows as it is written.
    @Test func bothTonelReadersReadTheArrowAlike() throws {
        func file(_ m: String) -> String { "Class {\n\t#name : #ArrowProbe,\n\t#superclass : #Object\n}\n\n{ #category : #x }\nArrowProbe >> \(m)\n" }
        let cases = [file("f: x [\n\t^ x <- foo; <- at: 1 put: [x <- ifTrue: [2]]\n]"), file("<- x [\n\t^ x\n]")]
        let mine = cases.map { c -> String in
            do { return swiftSummary(try readTonel(Array(c.utf8), file: "probe")) } catch let e as CompileError { return "refused \(e.line): \(e.message)" } catch { return "\(error)" }
        }
        #expect(mine[0].contains("^ x <- foo; <- at: 1 put: [x <- ifTrue: [2]]"), "\(mine[0])")
        #expect(mine[1] == "refused 7: \(arrowPattern)")
        let image = try Image.load(image: kernelImage)
        defer { image.destroy() }
        let theirs = try smalltalkStrings(image, "evaluateStrings:", cases.map { c in
            "[(TonelReader read: '\(c)') summary] on: CompileError do: [:e | 'refused ' , e line printString , ': ' , e reason]"
        })
        #expect(theirs == mine)
    }

    /// Every case is an entry of the corpus.
    @Test func everyCaseIsInTheCorpus() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/compiler-corpus/corpus.txt")
        var text = try String(contentsOf: url, encoding: .utf8)
        if text.hasSuffix("\n") { text.removeLast() }
        let corpus = Set(text.components(separatedBy: "\n\u{1E}\n"))
        let missing = (arrowSends.map(\.source) + notArrows.map(\.source) + arrowRefusals.map(\.source)
            + unscannableAfterTheArrow.map(\.source)).filter { !corpus.contains($0) }
        #expect(missing.isEmpty, "\(missing.count) missing: \(missing.prefix(5))")
    }
}

@Suite(.serialized) struct EventualSendJitTests {
    /// The programs of `EventualSendSample` compiled to native code, once as
    /// the bootstrap made them and once made from the same sources by the
    /// kernel's compiler and installed in a class of the test's own. Of the
    /// programs it shows that every one is bound to its native code before
    /// and after the runs that count, and that each sends and answers there
    /// what `EventualSendTest class>>programs` says. The counters at the end
    /// are the whole VM's: they show that it entered native code during
    /// those runs, not whose (the interpreted runs are the kernel's own
    /// `EventualSendTest`).
    @Test func theProgramsRunCompiledToNativeCode() throws {
        let t = try jitServeTarget()
        defer { t.close() }
        let s = try t.session()
        defer { s.close() }
        try s.defineClass("SJArrow", [])
        #expect(try s.eval("EventualSendSample selectors do: [:x | SJArrow compile: (EventualSendSample compiledMethodAt: x) sourceCode]. SJArrow selectors size = EventualSendTest programs size")["value"] == .string("true"))
        let selectors = (try s.eval("EventualSendTest programs inject: '' into: [:a :p | a , ' ' , p first]")["value"]?.string ?? "")
            .filter { $0 != "'" }.split(separator: " ").map(String.init)
        #expect(selectors.count >= 14, "\(selectors)")
        for c in ["EventualSendSample", "SJArrow"] {
            let run = "(EventualSendTest failuresOf: \(c) times: 200) , 'end'"
            try t.waitEngine("the programs of \(c) bound", drive: {
                // A wrong answer ends the wait: the programs after it do
                // not run, so they would never be bound.
                try #require(try s.eval(run)["value"] == .string("'end'"), "\(c)")
            }) { l in
                selectors.allSatisfy { l.isBound("\(c)>>\($0)") }
            }
            let before = t.look
            #expect(try s.eval(run)["value"] == .string("'end'"), "\(c)")
            let after = t.look
            print("eventual-send jit class=\(c) programs=\(selectors.count) nativeSends=\(after.native.nativeSends &- before.native.nativeSends) \(t.lookLine(after))")
            #expect(selectors.allSatisfy { after.isBound("\(c)>>\($0)") }, "\(c): \(t.lookLine(after))")
            #expect(after.jit.entered > before.jit.entered && after.native.nativeSends > before.native.nativeSends,
                    "the VM entered no native code during the runs of \(c): \(t.lookLine(after))")
        }
    }
}
