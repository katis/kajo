// Stage 0 (docs/modules/kernel-primitives.md): the rule that a method
// carries a primitive only in a class with the kernel's mark, where the
// image loader, the install primitive (97) and the kasm loader ask it. Each
// case takes the mark from a class that has it, which nothing but a test
// (or a damaged image) does. The ways a running kernel image has are in
// KajoCompilerTests' KernelPrimitiveTests.

import Testing
@testable import KajoVM

private let installer = """
method Class addSelector:withMethod: temps=0 prim=97
  push_int -1
  return_top
end

"""

private func program(_ side: String, prim: Int) -> String {
    installer + """
    class P Object 0
    method P \(side)h temps=0 prim=\(prim)
      push_int 0
      return_top
    end
    """
}

private func switches(_ broken: Bool) -> TestSwitches {
    var s = TestSwitches()
    s.anyClassMayCarryAPrimitive = broken
    return s
}

private let words = "a primitive (19) in a class that is not the kernel's"

/// An image with class P, whose one method `h` (class side with `side`) has
/// primitive `prim`, and P's mark as `marked` says.
private func image(_ side: String = "", prim: Int = 19, marked: Bool, broken: Bool = false) throws -> (Image, UInt64) {
    let img = try makeImage(switches: switches(broken))
    try img.load([(file: "p.kasm", text: program(side, prim: prim))])
    let p = img.classIndex(named: "P")!
    #expect(img.om.classFormat(p).isKernel)  // the kasm loader's mark
    img.om.setClassFormat(p, img.om.classFormat(p).with(kernel: marked))
    return (img, p)
}

/// What loading the image's bytes says: "loaded", or the refusal.
private func loading(_ img: Image, broken: Bool) throws -> String {
    var c = ObjectMemoryConfig()
    c.heapBytes = 256 * BlockHeap.blockBytes
    c.entryCapacity = 1 << 18
    c.testSwitches = switches(broken)
    let bytes = try img.saveImage()
    do {
        try Image.load(image: bytes, config: c).destroy()
        return "loaded"
    } catch { return "\(error)" }
}

@Test(arguments: ["", "class "], [false, true])
func theLoaderRefusesAPrimitiveInAClassWithoutTheMark(side: String, broken: Bool) throws {
    let (marked, _) = try image(side, marked: true)
    defer { marked.destroy() }
    #expect(try loading(marked, broken: false) == "loaded")
    let (img, _) = try image(side, marked: false)
    defer { img.destroy() }
    let said = try loading(img, broken: broken)
    print("loading P \(side)h without the mark, broken=\(broken): \(said)")
    let name = side.isEmpty ? "P>>h" : "P class>>h"
    #expect(broken ? said == "loaded" : said.contains("method \(name) (") && said.contains(words))
}

@Test func aCBindingNeedsNoMark() throws {
    let (img, p) = try image(prim: foreignCallPrimitive, marked: false)
    defer { img.destroy() }
    #expect(try loading(img, broken: false) == "loaded")
    #expect(primitiveProblem(img.om, 174, methodClass: img.om.classOop(p), nilObject: img.nilObject) != nil)
}

@Test(arguments: [false, true])
func installRefusesAPrimitiveInAClassWithoutTheMark(broken: Bool) throws {
    func install(marked: Bool) throws -> Bool {
        let (img, p) = try image(marked: marked, broken: broken)
        defer { img.destroy() }
        let i = Interpreter(image: img)
        let st = Stack(words: 1 << 14)
        defer { st.destroy(); i.destroy() }
        let h = img.symbol("h")!
        let v = try i.run(on: st, receiver: img.om.classOop(p), selector: "addSelector:withMethod:",
                          arguments: [h, img.lookup(p, h)!]).get()
        return v == img.om.classOop(p)
    }
    let with = try install(marked: true), without = try install(marked: false)
    print("install with the mark: \(with), without: \(without), broken=\(broken)")
    #expect(with && without == broken)
}

@Test func kasmGivesAClassWithoutTheMarkNoPrimitive() throws {
    let (img, _) = try image(marked: false)
    defer { img.destroy() }
    let more = "method P g temps=0 prim=19\n  push_int 0\n  return_top\nend\n"
    var said = "loaded"
    do { try img.load([(file: "more.kasm", text: more)]) } catch { said = "\(error)" }
    print("kasm: \(said)")
    #expect(said.contains(words) && said.contains("more.kasm:1"))
    try img.load([(file: "plain.kasm", text: more.replacingOccurrences(of: " prim=19", with: ""))])
}

/// An image made before the kernel's mark is refused as older, not as damaged.
@Test func anOlderImageIsSaidToBeOlder() {
    let older = ImageError.unsupportedVersion(6).description, newer = ImageError.unsupportedVersion(ImageFile.version + 1).description
    print("\(older)\n\(newer)")
    #expect(older.contains("an older image") && older.contains("build it again from its sources"))
    #expect(!newer.contains("older"))
}
