// Calling C, structures (docs/modules/ffi-structures.md): 33 structures
// (the experiment's, experiments/ffi-structures/), each with five functions
// that take or answer it, the same five called by C itself, and its kind as
// the engine's bytes. Linked by the test targets only.
#ifndef KAJO_TEST_STRUCTURES_H
#define KAJO_TEST_STRUCTURES_H

#include <stddef.h>
#include <stdint.h>

/// How a structure S is passed:
///   0 in       uint64_t f(S)
///   1 out      S f(uint64_t seed)
///   2 through  S f(int32_t, S, double, S, int8_t)
///   3 late     uint64_t f(int64_t x 7, double x 7, S, int32_t): one register
///              of each kind left
///   4 changes  uint64_t f(S): writes over its own copy
///   5 pointer  uint64_t f(S *): reads it, then writes every field
enum { KTS_SHAPES = 6 };

typedef struct {
    const char *name;
    const uint8_t *kinds;
    size_t kinds_bytes, size, alignment;
    /// Every field from `seed`, the padding 0xEE.
    void (*fill)(void *s, uint64_t seed);
    /// The fields folded into 64 bits, the padding left out.
    uint64_t (*fold)(const void *s);
    void *functions[KTS_SHAPES];
    /// The shape called by C with the values `seed` gives: what it answered,
    /// a structure folded (5: what it answered and the fold after, mixed).
    uint64_t (*direct)(int shape, uint64_t seed);
} kts_case;

const kts_case *kts_cases(int *count);

#endif
