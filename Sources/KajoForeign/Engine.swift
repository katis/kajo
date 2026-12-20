import CFFI
import KajoVM

// Calling C, part 1 (docs/modules/ffi-call.md, ADR 0017): the engine a host
// hands the VM, over libffi (the CFFI target's three functions). `kajo` and
// the tests hand it; no shell and no app links this module.

public enum KajoForeign {
    /// Prepare a signature and make a call through libffi.
    public static let engine = unsafe ForeignEngine(
        prepare: { kinds, result in
            kinds.withUnsafeBufferPointer { k in unsafe kajo_ffi_prepare(Int32(k.count), k.baseAddress, result) }
        },
        release: { signature in unsafe kajo_ffi_release(signature) },
        call: { signature, function, result, arguments in
            unsafe kajo_ffi_call(signature, UnsafeMutableRawPointer(mutating: function), result, arguments)
        },
        // Calling C, part 4c: a binding marked <errno>; errno is read in C,
        // inside this call, before it returns to the VM.
        callErrno: { signature, function, result, arguments, err in
            unsafe kajo_ffi_call_errno(signature, UnsafeMutableRawPointer(mutating: function), result, arguments, err)
        })
}
