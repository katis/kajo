// Calling C, structures, part 3 (docs/modules/ffi-structures.md): what the
// compilers keep of a binding with structures and what they refuse, word for
// word. That the two compilers agree is the corpus's
// (`bothCompilersAgreeOnTheCorpus`, whose last entries are these forms).

import Testing
@testable import KajoCompiler
@testable import KajoVM

extension ForeignCSuites {
@Suite(.serialized) struct ForeignStructureFormTests {
    @Test func theFormsAreKeptAndTheOthersRefused() throws {
        let vm = try foreignShell()
        defer { _ = vm.close() }
        func kept(_ source: String) throws -> String {
            try fev(vm, "| m | m := FT class compile: '\(source.replacingOccurrences(of: "'", with: "''"))' classified: #x. m := FT class compiledMethodAt: m. (m pragmas detect: [:p | p selector == #cfunction:types:]) arguments last")
        }
        let rows: [(String, String)] = [
            ("sf: tv <Pointer[TimeVal]> zone: z <ExternalAddress> ^<Int32> <cfunction: 'f'>", "#(#'Pointer[TimeVal]' #ExternalAddress #Int32)"),
            ("sg: r <CRect> ^<DivResult> <cfunction: 'f'>", "#(#CRect #DivResult)"),
            ("sh ^<Pointer[Tm]> <cfunction: 'f'>", "#(#'Pointer[Tm]')"),
        ]
        for (source, want) in rows {
            let got = try kept(source)
            #expect(got == want, "\(source): \(got)")
        }
        for (type, why) in [("Pointer", "Pointer names one structure: Pointer[Name]"), ("Pointer[A, B]", "Pointer names one structure: Pointer[Name]"),
                            ("Pointer[Pointer[A]]", "Pointer names one structure: Pointer[Name]"),
                            ("Pointer[A] | Nil", "a binding's types are plain names"), ("TimeVal[A]", "a binding's types are plain names")] {
            for source in ["sf: x <\(type)> ^<Void> <cfunction: 'f'>", "sg ^<\(type)> <cfunction: 'f'>"] {
                let got = try kept(source)
                #expect(got.hasPrefix("error: ") && got.contains(why), "\(source): \(got)")
            }
        }
    }
}
}
