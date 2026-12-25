import Foundation
import KajoAOT
import KajoVM

// `kajo foreign-table` (calling C from apps, part 3, docs/modules/ffi-apps.md):
// the table of C functions a generated app's Release build links, made from
// the release image it has just built (scripts/build-foreign.sh of the
// project). What the table holds is `ForeignTablePlan`'s to decide.

func runForeignTable(_ args: [String]) {
    var image: String? = nil, out: String? = nil, triple: String? = nil, testClasses: String? = nil
    var libraries: [String] = [], frameworks: [String] = []
    var i = 0
    while i < args.count {
        func value() -> String {
            i += 1
            guard i < args.count else { fail("kajo foreign-table: \(args[i - 1]) needs a value") }
            return args[i]
        }
        switch args[i] {
        case "-o": out = value()
        case "--target": triple = value()
        case "--test-classes": testClasses = value()
        case "-L": libraries.append(value())
        case "-F": frameworks.append(value())
        case let a where a.hasPrefix("-"): fail("unknown option \(a)\n\(usage)")
        default:
            guard image == nil else { fail(usage) }
            image = args[i]
        }
        i += 1
    }
    guard let image, let out, let triple, let testClasses else { fail(usage) }
    // One line a fault, as Xcode reads an error.
    func refuse(_ lines: [String]) -> Never { fail(lines.map { "error: " + $0 }.joined(separator: "\n"), 1) }
    guard let system = ForeignSystem(target: triple), system != .linux else {
        refuse(["a table of C functions is made for an app on the Mac, the iPhone or the iPad, not \(triple)"])
    }
    guard let bytes = FileManager.default.contents(atPath: image) else { refuse(["cannot read \(image)"]) }
    guard let names = try? String(contentsOfFile: testClasses, encoding: .utf8) else {
        refuse(["cannot read \(testClasses), the test classes `kajo build-image --test-classes` named"])
    }
    let loaded: Image
    switch Headless.imageForNative(files: [], image: [UInt8](bytes)) {
    case .success(let im): loaded = im
    case .failure(let f): refuse(["\(f)"])
    }
    let bindings = loaded.foreignBindings(on: system)
    loaded.close()
    switch ForeignTablePlan.make(bindings, testClasses: Set(names.split(separator: "\n").map(String.init)), libraries: libraries,
                                 frameworks: frameworks) {
    case .failure(let r): refuse(r.lines)
    case .success(let plan):
        if let e = AOTLowering.foreignTable(plan, triple: triple, to: out) { refuse(["\(e)"]) }
        for e in plan.entries {
            print("C function \(e.function)\(e.library.isEmpty ? "" : " of \(e.library)"), bound by \(e.name)")
        }
        print("\(out): functions=\(plan.entries.count) requests=\(plan.requests.count) test_bindings_left_out=\(plan.leftOut.count)")
    }
}
