// Calling C, part 1 (docs/modules/ffi-call.md): the one header of the CFFI
// target that Swift sees. libffi's own headers stay private to this target;
// KajoForeign calls these three functions and nothing of libffi directly.
#ifndef KAJO_FFI_H
#define KAJO_FFI_H

#include <stdint.h>

/// The kinds of a C value, as KajoVM's `ForeignKind` numbers them:
/// 0 void, 1 sint8, 2 uint8, 3 sint16, 4 uint16, 5 sint32, 6 uint32,
/// 7 sint64, 8 uint64, 9 float, 10 double, 11 pointer.
enum { KAJO_FFI_MAX_ARGS = 16 };

/// A prepared signature (libffi's `ffi_cif` and its argument types) for a
/// call with `nargs` arguments of `kinds` and a result of `result`, made
/// with malloc; NULL when a kind is unknown, `nargs` is past 16 or libffi
/// refuses it.
void *kajo_ffi_prepare(int nargs, const uint8_t *kinds, uint8_t result);

/// Free a signature `kajo_ffi_prepare` made.
void kajo_ffi_release(void *signature);

/// Call `fn` with `args` (one pointer to each argument's value) and write
/// the result into `result`, which holds at least 8 bytes (libffi widens an
/// integral result narrower than a register to 8 bytes).
void kajo_ffi_call(void *signature, void *fn, void *result, void **args);

/// Calling C, part 4c: as kajo_ffi_call, with errno set to 0 before the
/// function and its value right after the function written into `err`.
void kajo_ffi_call_errno(void *signature, void *fn, void *result, void **args, int32_t *err);

#endif
