// Calling C, structures: the experiment. The engine's three functions
// (Sources/CFFI/kajo_ffi.c) with a kind that is a string of bytes, so that a
// by-value structure can be told through it. Throwaway.
#ifndef TRIAL_SEAM_H
#define TRIAL_SEAM_H
#include <stddef.h>
#include <stdint.h>

/// The kinds 0 to 11 are the product's, one byte each. A structure is
/// STRUCT, its fields in order, END. A fixed array (a field only) is ARRAY,
/// its count as two bytes, the low one first, and its element.
enum { TRIAL_STRUCT = 12, TRIAL_END = 13, TRIAL_ARRAY = 14 };
/// Structures and arrays inside each other; elements of all structures of
/// one signature, an array counting each of its elements.
enum { TRIAL_MAX_ARGS = 16, TRIAL_MAX_DEPTH = 8, TRIAL_MAX_ELEMENTS = 8192 };

/// A signature from the arguments' kinds, one after another, and the
/// result's. NULL when the bytes are not whole kinds, or past a limit.
void *trial_prepare(const uint8_t *args, size_t args_bytes, const uint8_t *result, size_t result_bytes);
void trial_release(void *signature);
/// `result` holds at least 8 bytes and at least the result's size.
void trial_call(void *signature, void *fn, void *result, void **args);

int trial_nargs(const void *signature);
/// libffi's own size and alignment of argument `i`, or of the result (-1).
size_t trial_size(const void *signature, int i);
size_t trial_alignment(const void *signature, int i);
/// The bytes of memory a prepared signature takes.
size_t trial_memory(const void *signature);
#endif
