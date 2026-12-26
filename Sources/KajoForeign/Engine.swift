// Internal: the prebuilt framework's interface then names no C module, which
// its client (a generated app) does not have.
internal import CFFI
import KajoVM

// Calling C, part 1 (docs/modules/ffi-call.md, ADR 0017): the engine a host
// hands the VM, over libffi (the CFFI target's functions). `kajo`
// and the tests hand it, and the builds of a generated app whose
// project says KAJO_FOREIGN: YES (docs/modules/ffi-apps.md); no shell and
// no other app links this module.

public enum KajoForeign {
    /// Prepare a signature and make a call through libffi.
    public static let engine = unsafe ForeignEngine(
        prepare: { kinds, result, sizes in
            kinds.withUnsafeBufferPointer { k in
                result.withUnsafeBufferPointer { r in
                    sizes.withUnsafeBufferPointer { s in
                        unsafe kajo_ffi_prepare(k.baseAddress, k.count, r.baseAddress, r.count, s.baseAddress, s.count)
                    }
                }
            }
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
