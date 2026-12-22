import Foundation
import KajoDev
import KajoVM
import Testing

// Calling C, part 4e, step 0b and 0c (docs/modules/ffi-call-slices.md): an
// image saved with `Smalltalk snapshot: 'name'` inside a serving target is
// served again. On the start the saved image answered no `session.open`:
// the protocol Process was saved waiting on a Semaphore registered with the
// old host, `DevProtocol start` answered true because that Process existed,
// and the new host's requests signalled nothing. Since step 0b the class is
// on the resume list and registers its Semaphore with the new host.

private func servedSaveDirectory(_ tag: String) -> String {
    let d = FileManager.default.temporaryDirectory.appendingPathComponent("kajo-servedsave-\(tag)-\(getpid())-\(UInt32.random(in: 0...UInt32.max))").path
    try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
    return URL(fileURLWithPath: d).resolvingSymlinksInPath().path
}

/// Until the file exists and its size has not moved for a while (the save
/// is written and renamed into place), at most `bound` seconds.
private func waitForSavedFile(_ path: String, bound: Double, margin: String) -> [UInt8]? {
    let t0 = Date()
    while Date().timeIntervalSince(t0) < bound {
        if let b = FileManager.default.contents(atPath: path), !b.isEmpty {
            printMargin(margin, .deadline, value: Date().timeIntervalSince(t0), bound: bound)
            return [UInt8](b)
        }
        usleep(5000)
    }
    printMargin(margin, .deadline, value: Date().timeIntervalSince(t0), bound: bound)
    print("served-save: no file at \(path) in \(bound) s")
    return nil
}

/// The served image's answer to `source` after it is whole (polled, a
/// count of tries; each try is a request the target answers).
private func evalUntil(_ s: ProtocolClient, _ source: String, tries: Int, _ done: (String) -> Bool) throws -> String {
    var last = ""
    for _ in 0..<tries {
        last = try s.eval(source)["value"]?.string ?? ""
        if done(last) { return last }
        usleep(10_000)
    }
    return last
}

/// The box's slots as one String, `|` after each (a String as it is).
private let boxText = "ServedSaveBox box inject: '' into: [:a :x | a , (x isString ifTrue: [x] ifFalse: [x printString]) , '|']"

extension MainThreadSuites {
@Suite(.serialized) struct ServedSaveTests {
    /// Step 0b: an image saved by a Process of a serving target, served
    /// again, answers `session.open` and evaluates. On the start the open
    /// got no answer in 60 s.
    @Test func anImageSavedInsideAServingTargetServesAgain() throws {
        let d = servedSaveDirectory("again")
        defer { try? FileManager.default.removeItem(atPath: d) }
        let t = try RunningTarget { $0.saves = ImageFolder(d) }
        let s = try t.session()
        let r = try s.eval("[Smalltalk snapshot: 'again.img'] fork. 'saving'")
        #expect(r["value"] == .string("'saving'"), "\(r)")
        let bytes = waitForSavedFile(d + "/again.img", bound: 120, margin: "servedSave.again.file")
        s.close()
        t.close()
        let image = try #require(bytes)
        let t2 = try RunningTarget(image)
        defer { t2.close() }
        let s2 = try t2.session()
        defer { s2.close() }
        let v = try s2.eval("3 + 4")
        print("served-save again: \(v)")
        #expect(v["value"] == .string("7"), "\(v)")
        // A second session on the same target: the protocol serves on.
        let s3 = try t2.session("agent:second")
        defer { s3.close() }
        #expect(try s3.eval("6 * 7")["value"] == .string("42"))
    }

    /// Step 0c: a Process that saves inside `ProcessorScheduler onMainDo:`'s
    /// block goes on, in the restarted image, on the main worker inside the
    /// block, and is "any" again, off the main worker, when it has left it.
    @Test func aSaveInsideTheHelpersBlockGoesOnOnTheMainWorkerAfterTheRestart() throws {
        let d = servedSaveDirectory("helper")
        defer { try? FileManager.default.removeItem(atPath: d) }
        let t = try RunningTarget { $0.saves = ImageFolder(d) }
        let s = try t.session()
        // A class to hold the box (the kernel has no globals to put it in).
        _ = try s.request("class.define", [("name", .string("ServedSaveBox")), ("superclass", .string("Object")),
                                           ("classVariables", .string("Box"))])
        for m in ["box\n\t^ Box", "box: anArray\n\tBox := anArray"] {
            _ = try s.request("method.compile", [("className", .string("ServedSaveBox")), ("source", .string(m)),
                                                 ("side", .string("class")), ("category", .string("accessing"))])
        }
        let source = """
        | box where |
        box := Array new: 6.
        ServedSaveBox box: box.
        where := [(ProcessorScheduler activeProcess isMainAffine ifTrue: ['main-affine'] ifFalse: ['any']) , ' w' , ProcessorScheduler workerId printString].
        [| resumed |
            box at: 1 put: where value.
            ProcessorScheduler onMainDo: [
                box at: 2 put: where value.
                resumed := Smalltalk snapshot: 'helper.img'.
                box at: 3 put: resumed.
                box at: 4 put: where value].
            box at: 5 put: where value.
            box at: 6 put: true] fork.
        'saving'
        """
        #expect(try s.eval(source)["value"] == .string("'saving'"))
        let bytes = waitForSavedFile(d + "/helper.img", bound: 120, margin: "servedSave.helper.file")
        // On the saving side the Process went on with false.
        let before = try evalUntil(s, boxText, tries: 6000) { $0.hasSuffix("|true|'") }
        print("served-save helper before: \(before)")
        s.close()
        t.close()
        let image = try #require(bytes)
        let t2 = try RunningTarget(image)
        defer { t2.close() }
        let s2 = try t2.session()
        defer { s2.close() }
        // In the restarted image the box is the saved one, written on by the
        // resumed Process (its slot 3 true: it resumed).
        let after = try evalUntil(s2, boxText, tries: 6000) { $0.contains("|true|main-affine w0|") && $0.hasSuffix("|true|'") }
        print("served-save helper after: \(after)")
        #expect(before.hasPrefix("'any w") && before.contains("|main-affine w0|false|main-affine w0|any w"), "the saving side: \(before)")
        #expect(after.contains("|main-affine w0|true|main-affine w0|any w"), "the restarted side: \(after)")
        #expect(!after.contains("any w0|"), "\(after)")
    }
}
}  // extension MainThreadSuites
