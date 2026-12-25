// Calling C, structures: the experiment. For each structure five functions
// of C (functions.c), the same five called by C itself (direct.c) and its
// kind as the seam's bytes. Throwaway.
#ifndef TRIAL_FUNCTIONS_H
#define TRIAL_FUNCTIONS_H
#include <stddef.h>
#include <stdint.h>

/// The five shapes a structure S is passed in:
///   0 in       uint64_t f(S)
///   1 out      S f(uint64_t seed)
///   2 through  S f(int32_t, S, double, S, int8_t)
///   3 late     uint64_t f(int64_t x7, double x7, S, int32_t): with one
///              register of each file left
///   4 changes  uint64_t f(S): writes over its own copy
enum { TRIAL_SHAPES = 5 };

typedef struct {
    const char *name;
    const uint8_t *kinds;
    size_t kinds_bytes, size, alignment;
    void (*fill)(void *s, uint64_t seed);
    uint64_t (*fold)(const void *s);
    void *functions[TRIAL_SHAPES];
    /// The shape called from C with the values `trial_seed` gives; what it
    /// answered, a structure folded into 64 bits.
    uint64_t (*direct)(int shape, uint64_t seed);
} trial_case;

const trial_case *trial_cases(int *count);

/// div and ldiv of the C library, called from C.
void trial_direct_div(int a, int b, int32_t out[2]);
void trial_direct_ldiv(long a, long b, int64_t out[2]);
void *trial_div(void);
void *trial_ldiv(void);
#endif
