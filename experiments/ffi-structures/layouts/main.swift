// Calling C, structures: the experiment, piece 2. The layout computed from
// the kinds (../seam/Layout.swift) against the C compiler's facts.
//   layouts                 the table, and what differs
//   layouts asserts <file>  the computed layouts as _Static_asserts, for a
//                           compiler whose code this machine cannot run
//   layouts asserts-wrong <file>  the same with one offset moved
//   layouts kinds           name and kinds, a line a structure
import Foundation
import LayoutFacts

var n: Int32 = 0
let facts = UnsafeBufferPointer(start: structure_facts(&n), count: Int(n))
struct Row { let name: String, spelled: String, size: Int, alignment: Int, fields: [field_fact], kinds: [UInt8], layout: Layout }
let rows: [Row] = facts.map { f in
    let fields = [field_fact](UnsafeBufferPointer(start: f.fields, count: Int(f.count)))
    let kinds: [UInt8] = [12] + fields.flatMap { (f: field_fact) -> [UInt8] in withUnsafeBytes(of: f.kind) { [UInt8]($0.prefix(f.kind_bytes)) } } + [13]
    return Row(name: String(cString: f.name), spelled: String(cString: f.spelled), size: f.size, alignment: f.alignment,
               fields: fields, kinds: kinds, layout: Layout(kinds: kinds)!)
}
let args = CommandLine.arguments
switch args.count > 1 ? args[1] : "" {
case "asserts", "asserts-wrong":
    var out = "#include \"fields.h\"\n"
    for (i, r) in rows.enumerated() {
        out += "typedef \(r.spelled) t_\(r.name);\n_Static_assert(sizeof(t_\(r.name)) == \(r.layout.size) && _Alignof(t_\(r.name)) == \(r.layout.alignment), \"\(r.name)\");\n"
        for (k, f) in r.fields.enumerated() {
            let o = r.layout.fields[k].offset + (args[1] == "asserts-wrong" && i == 3 && k == 1 ? 1 : 0), name = String(cString: f.name)
            out += "_Static_assert(offsetof(t_\(r.name), \(name)) == \(o) && sizeof(((t_\(r.name) *)0)->\(name)) == \(r.layout.fields[k].size), \"\(r.name).\(name)\");\n"
        }
    }
    try! out.write(toFile: args[2], atomically: true, encoding: .utf8)
    print("asserts for \(rows.count) structures and \(rows.reduce(0) { $0 + $1.fields.count }) fields")
case "kinds":
    for r in rows { print(r.name, r.kinds.map(String.init).joined(separator: ",")) }
default:
    var good = 0, fields = 0, bad: [String] = []
    for r in rows {
        var wrong: [String] = []
        if r.layout.size != r.size || r.layout.alignment != r.alignment { wrong.append("size \(r.layout.size)/\(r.layout.alignment) where C has \(r.size)/\(r.alignment)") }
        for (k, f) in r.fields.enumerated() {
            fields += 1
            let l = r.layout.fields[k], name = String(cString: f.name)
            if l.offset != f.offset || l.size != f.size { wrong.append("\(name) at \(l.offset) (\(l.size)) where C has \(f.offset) (\(f.size))") }
            if f.said != f.compiler { wrong.append("\(name) declared kind \(f.said) where C has \(f.compiler)") }
        }
        if wrong.isEmpty { good += 1 } else { bad.append("\(r.name): \(wrong.joined(separator: "; "))") }
        print("\(r.name) size=\(r.size) align=\(r.alignment) fields=\(r.fields.count) numbers=\(r.layout.leaves.count) kinds=\(r.kinds.count)B offsets=\(r.fields.map { String($0.offset) }.joined(separator: ","))")
    }
    for b in bad { print("DIFFERS \(b)") }
    print("layouts same=\(good) of=\(rows.count) fields=\(fields)")
}
