// Calling C, structures: the experiment, piece 3: the Swift loop's rows.
//   structcost <image> <calls a round> <rounds>
import CostFunctions
import Foundation
import KajoVM
import StructureTrial

func signature(_ args: [UInt8], _ result: [UInt8] = [7]) -> UnsafeMutableRawPointer { trial_prepare(args, args.count, result, result.count)! }
// The product's three functions' shape, over the trial's signatures.
let engine = ForeignEngine(prepare: { k, r in trial_prepare(k, k.count, [r], 1) }, release: { trial_release($0) },
                           call: { s, f, r, a in trial_call(s, UnsafeMutableRawPointer(mutating: f), r, a) })
let kinds: [String: [UInt8]] = ["Cost2": [7, 5], "Cost4i": [7, 7, 7, 7], "Cost4m": [7, 5, 10, 10],
                                "Cost20": [UInt8](repeating: 7, count: 8) + [UInt8](repeating: 5, count: 6) + [UInt8](repeating: 10, count: 6)]
let structures = kinds.mapValues { k in
    let l = Layout(kinds: [12] + k + [13])!
    return (size: l.size, fields: Array(zip(k, l.fields.map(\.offset))))
}
precondition(structures["Cost20"]!.size == MemoryLayout<cost_20>.size && structures["Cost4m"]!.size == MemoryLayout<cost_4m>.size)
func address(_ name: String) -> UnsafeMutableRawPointer { dlsym(UnsafeMutableRawPointer(bitPattern: -2), name)! }
func by(_ c: String) -> [UInt8] { [12] + kinds[c]! + [13] }
let ints: [TrialRow.Value] = [.integer(1), .integer(3), .integer(4), .integer(5)]
let mixed: [TrialRow.Value] = [.integer(1), .integer(2), .double(2.5), .double(3.5)]
var rows = [TrialRow("s2", address("cost_s2"), signature([7, 5]), [.integer(1), .integer(2)]),
            TrialRow("s4i", address("cost_s4i"), signature([7, 7, 7, 7]), ints),
            TrialRow("s4m", address("cost_s4m"), signature([7, 5, 10, 10]), mixed)]
for c in ["2", "4i", "4m", "20"] {
    rows.append(TrialRow("p" + c, address("cost_p" + c), signature([11]), [.structure("Cost" + c)]))
    rows.append(TrialRow("v" + c, address("cost_v" + c), signature(by("Cost" + c)), [.structure("Cost" + c)], byValue: true))
}
rows.append(TrialRow("r4i", address("cost_r4i"), signature([7, 7, 7, 7], by("Cost4i")), ints, answers: "Cost4i"))
rows.append(TrialRow("r4m", address("cost_r4m"), signature([7, 5, 10, 10], by("Cost4m")), mixed, answers: "Cost4m"))
let a = CommandLine.arguments
for l in structureCostTrial(image: [UInt8](FileManager.default.contents(atPath: a[1])!), engine: engine, rows: rows, structures: structures,
                            product: ("cost_s4i", UInt(bitPattern: address("cost_s4i"))), iterations: Int(a[2])!, rounds: Int(a[3])!) { print(l) }
