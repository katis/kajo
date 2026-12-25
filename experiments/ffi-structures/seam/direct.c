// The same functions called by C, in a file of their own so that the
// compiler cannot see into them, and the table of cases.
#include <stdlib.h>
#include "structures.h"
#include "include/functions.h"

#define DIRECT(name, fields, leaves, ...) \
    static const uint8_t kinds_##name[] = { OPEN, __VA_ARGS__, END }; \
    static uint64_t direct_##name(int shape, uint64_t seed) { \
        S_##name s, t; \
        trial_fill_##name(&s, seed); trial_fill_##name(&t, seed + 1); \
        switch (shape) { \
        case 0: return trial_in_##name(s); \
        case 1: s = trial_out_##name(seed); return trial_fold_##name(&s); \
        case 2: s = trial_through_##name((int32_t)seed, s, (double)seed / 7, t, (int8_t)seed); return trial_fold_##name(&s); \
        case 3: return trial_late_##name(1, -2, 3, -4, 5, -6, (int64_t)seed, 0.5, -1.5, 2.5, -3.5, 4.5, -5.5, (double)seed / 7, s, (int32_t)seed); \
        case 4: return trial_changes_##name(s); \
        default: return 0; } }
STRUCTURES(DIRECT)

#define ROW(name, fields, leaves, ...) \
    { #name, kinds_##name, sizeof kinds_##name, sizeof(S_##name), _Alignof(S_##name), trial_fill_##name, trial_fold_##name, \
      { (void *)trial_in_##name, (void *)trial_out_##name, (void *)trial_through_##name, (void *)trial_late_##name, (void *)trial_changes_##name }, \
      direct_##name },
static const trial_case cases[] = { STRUCTURES(ROW) };
const trial_case *trial_cases(int *count) { *count = (int)(sizeof cases / sizeof cases[0]); return cases; }

void trial_direct_div(int a, int b, int32_t out[2]) { div_t r = div(a, b); out[0] = r.quot; out[1] = r.rem; }
void trial_direct_ldiv(long a, long b, int64_t out[2]) { ldiv_t r = ldiv(a, b); out[0] = r.quot; out[1] = r.rem; }
