// Stage 0 (docs/modules/kernel-primitives.md): a primitive is the kernel's.

/// The primitive a C binding has (`<cfunction:>`): free of the rule, in any
/// class. Whether it runs is the host's, which hands the engine or not
/// (ADR 0017).
let foreignCallPrimitive = 173

/// Why a method of `methodClass` may not have primitive `prim`, or nil. A
/// method carries a primitive only if its class has the kernel's mark
/// (`ClassFormat.kernelBit`), which the image build alone sets; `Foo class`
/// carries one when `Foo` has the mark. Asked in two places: by the verifier
/// (`verifyHeapMethod`: the make, install, redefine, the image loader) and by
/// the image build's planning (`Image.installKernelMethods`, and the kasm
/// loader's `check` for a class that was there before), because the build
/// runs methods no verifier has seen.
///
/// One method outside the rule: a class-side method of a kernel class that
/// was removed and freed (147, 163) while something still held the method.
/// Its metaclass names no class any more, so there is no mark to read. The
/// freed metaclass is in no class table and its method dictionary is nil (147
/// empties it, and 97 refuses a removed class, in the table or not):
/// no lookup finds the method and run-once (85) refuses a primitive. So it may lie in an image,
/// and an image that holds one loads.
///
/// `methodClass` is a behavior with at least the class layout's slots; the
/// rest is read as untrusted (the image loader).
func primitiveProblem(_ om: ObjectMemory, _ prim: Int, methodClass: Oop, nilObject: Oop) -> String? {
    if prim == 0 || prim == foreignCallPrimitive || om.config.testSwitches.anyClassMayCarryAPrimitive { return nil }
    var refusal: String { "a primitive (\(prim)) in a class that is not the kernel's: write its file under kernel/ and build the image again" }
    /// The index `c` has in the class table, nil when it is not there.
    func registered(_ c: Oop) -> UInt64? {
        let i = om.load(c, ClassLayout.classIndex)
        guard i.isSmallInteger, i.smallIntegerValue > 0, i.smallIntegerValue < Int64(om.classCount),
              om.classOop(UInt64(i.smallIntegerValue)) == c else { return nil }
        return UInt64(i.smallIntegerValue)
    }
    var of = methodClass
    if om.classIndex(of: methodClass) == WellKnown.metaclass {
        guard !om.isBytes(methodClass), om.count(of: methodClass) >= UInt64(MetaclassLayout.size) else { return refusal }
        of = om.load(methodClass, MetaclassLayout.thisClass)
        if of == nilObject {
            let freed = registered(methodClass) == nil && om.load(methodClass, ClassLayout.methodDict) == nilObject
            return freed ? nil : refusal
        }
        guard of.isObject, om.isUsedReference(of), om.isBehavior(of), !om.isBytes(of), om.count(of: of) >= UInt64(ClassLayout.size) else {
            return refusal
        }
    }
    guard let index = registered(of), om.classFormat(index).isKernel else { return refusal }
    return nil
}
