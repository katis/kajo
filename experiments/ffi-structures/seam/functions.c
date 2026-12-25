// The functions the seam and C both call. A structure is folded leaf by
// leaf, so its padding never counts.
#include <stdlib.h>
#include <string.h>
#include "structures.h"
#include "include/functions.h"

#define FILL_X(f) s->f = (__typeof__(s->f))next_value(&seed);
#define FILL_XA(f, n) for (int i = 0; i < (n); i++) s->f[i] = (__typeof__(s->f[0]))next_value(&seed);
#define FOLD_X(f) h = fold_bytes(h, &s->f, sizeof s->f);
#define FOLD_XA(f, n) for (int i = 0; i < (n); i++) h = fold_bytes(h, &s->f[i], sizeof s->f[i]);

#define X FILL_X
#define XA FILL_XA
#define FILL(name, fields, leaves, ...) \
    void trial_fill_##name(void *p, uint64_t seed) { S_##name *s = p; memset(s, 0xEE, sizeof *s); leaves }
STRUCTURES(FILL)
#undef X
#undef XA
#define X FOLD_X
#define XA FOLD_XA
#define FOLD(name, fields, leaves, ...) \
    uint64_t trial_fold_##name(const void *p) { const S_##name *s = p; uint64_t h = 0xCBF29CE484222325ull; leaves return h; }
STRUCTURES(FOLD)
#undef X
#undef XA

#define FUNCTIONS(name, fields, leaves, ...) \
    uint64_t trial_in_##name(S_##name s) { return trial_fold_##name(&s); } \
    S_##name trial_out_##name(uint64_t seed) { S_##name s; trial_fill_##name(&s, seed); return s; } \
    S_##name trial_through_##name(int32_t a, S_##name s, double d, S_##name t, int8_t b) { \
        uint64_t h = fold_bytes(fold_bytes(fold_bytes(trial_fold_##name(&s), &a, 4), &d, 8), &b, 1) ^ trial_fold_##name(&t) * 3; \
        S_##name r; trial_fill_##name(&r, h); return r; } \
    uint64_t trial_late_##name(int64_t a, int64_t b, int64_t c, int64_t d, int64_t e, int64_t f, int64_t g, \
                               double k, double l, double m, double n, double o, double p, double q, S_##name s, int32_t z) { \
        int64_t i[8] = { a, b, c, d, e, f, g, z }; double x[7] = { k, l, m, n, o, p, q }; \
        return fold_bytes(fold_bytes(trial_fold_##name(&s), i, sizeof i), x, sizeof x); } \
    uint64_t trial_changes_##name(S_##name s) { uint64_t h = trial_fold_##name(&s); trial_fill_##name(&s, h); return h ^ trial_fold_##name(&s); }
STRUCTURES(FUNCTIONS)

void *trial_div(void) { return (void *)div; }
void *trial_ldiv(void) { return (void *)ldiv; }
