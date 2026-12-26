// Calling C, part 1 (docs/modules/ffi-call.md): the one header of the CFFI
// target that Swift sees. libffi's own headers stay private to this target;
// KajoForeign calls these three functions and nothing of libffi directly.
#ifndef KAJO_FFI_H
#define KAJO_FFI_H

#include <stddef.h>
#include <stdint.h>

/// The kinds of a C value, as KajoVM's `ForeignKind` numbers them:
/// 0 void, 1 sint8, 2 uint8, 3 sint16, 4 uint16, 5 sint32, 6 uint32,
/// 7 sint64, 8 uint64, 9 float, 10 double, 11 pointer; and (calling C,
/// structures) 12 opens a structure whose fields' kinds follow, 13 closes
/// it, 14 is a fixed array as a field: its count in two bytes, the low one
/// first, then its element's kind. A CGRect is 12 12 10 10 13 12 10 10 13 13.
enum { KAJO_FFI_MAX_ARGS = 16, KAJO_FFI_MAX_STRUCTURE = 1024 };

/// A prepared signature (libffi's `ffi_cif` and its types, one block made
/// with malloc) for a call whose arguments' kinds are `kinds`, one after
/// another, and whose result's kind is `result`. `sizes` is the caller's
/// size of each structure by value, the arguments' in order and then the
/// result's. NULL when the bytes are not well formed, the arguments are past
/// 16, structures lie more than 8 deep, a structure is larger than
/// KAJO_FFI_MAX_STRUCTURE bytes, a size is not libffi's own, or libffi
/// refuses the signature.
void *kajo_ffi_prepare(const uint8_t *kinds, size_t kinds_bytes, const uint8_t *result, size_t result_bytes,
                       const int64_t *sizes, size_t sizes_count);

/// Free a signature `kajo_ffi_prepare` made.
void kajo_ffi_release(void *signature);

/// Call `fn` with `args` (one pointer to each argument's value, a
/// structure's to its bytes) and write the result into `result`, which holds
/// at least 8 bytes (libffi widens an integral result narrower than a
/// register to 8 bytes), and a structure's size when that is more.
void kajo_ffi_call(void *signature, void *fn, void *result, void **args);

/// Calling C, part 4c: as kajo_ffi_call, with errno set to 0 before the
/// function and its value right after the function written into `err`.
void kajo_ffi_call_errno(void *signature, void *fn, void *result, void **args, int32_t *err);

#endif
