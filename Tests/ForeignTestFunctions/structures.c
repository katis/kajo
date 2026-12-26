// Calling C, structures: the corpus (kajo_test_structures.h).
#include <errno.h>
#include <math.h>
#include <stdatomic.h>
#include <string.h>
#include "kajo_test_functions.h"

#define I8 1
#define U8 2
#define I16 3
#define U16 4
#define I32 5
#define U32 6
#define I64 7
#define U64 8
#define F32 9
#define F64 10
#define PTR 11
#define OPEN 12
#define CLOSE 13
#define ARR(n) 14, (n) & 255, (n) >> 8

typedef struct { double x, y; } point;
typedef struct { int16_t a; int8_t b; } small;
typedef struct { int64_t a; int8_t b; } tail;
typedef struct { float x, y; } pair;

// S(name, (fields), leaves, kinds)
#define STRUCTURES(S) \
  S(i8x1, (int8_t a;), X(a), I8) \
  S(u8x3, (uint8_t a, b, c;), X(a) X(b) X(c), U8, U8, U8) \
  S(i32x2, (int32_t a, b;), X(a) X(b), I32, I32) \
  S(i32x3, (int32_t a, b, c;), X(a) X(b) X(c), I32, I32, I32) \
  S(i64x2, (int64_t a, b;), X(a) X(b), I64, I64) \
  S(i64x3, (int64_t a, b, c;), X(a) X(b) X(c), I64, I64, I64) \
  S(i64x4, (int64_t a, b, c, d;), X(a) X(b) X(c) X(d), I64, I64, I64, I64) \
  S(f32x1, (float a;), X(a), F32) \
  S(f32x2, (float a, b;), X(a) X(b), F32, F32) \
  S(f32x3, (float a, b, c;), X(a) X(b) X(c), F32, F32, F32) \
  S(f32x4, (float a, b, c, d;), X(a) X(b) X(c) X(d), F32, F32, F32, F32) \
  S(f32x5, (float a, b, c, d, e;), X(a) X(b) X(c) X(d) X(e), F32, F32, F32, F32, F32) \
  S(f64x2, (double a, b;), X(a) X(b), F64, F64) \
  S(f64x3, (double a, b, c;), X(a) X(b) X(c), F64, F64, F64) \
  S(f64x4, (double a, b, c, d;), X(a) X(b) X(c) X(d), F64, F64, F64, F64) \
  S(f64x5, (double a, b, c, d, e;), X(a) X(b) X(c) X(d) X(e), F64, F64, F64, F64, F64) \
  S(i64_f64, (int64_t a; double b;), X(a) X(b), I64, F64) \
  S(f32_i32, (float a; int32_t b;), X(a) X(b), F32, I32) \
  S(f32_f64, (float a; double b;), X(a) X(b), F32, F64) \
  S(i8_f64_i16, (int8_t a; double b; int16_t c;), X(a) X(b) X(c), I8, F64, I16) \
  S(every_kind, (int8_t a; uint8_t b; int16_t c; uint16_t d; int32_t e; uint32_t f; int64_t g; uint64_t h; float i; double j; void *k;), \
    X(a) X(b) X(c) X(d) X(e) X(f) X(g) X(h) X(i) X(j) X(k), I8, U8, I16, U16, I32, U32, I64, U64, F32, F64, PTR) \
  S(rect, (point o, s;), X(o.x) X(o.y) X(s.x) X(s.y), OPEN, F64, F64, CLOSE, OPEN, F64, F64, CLOSE) \
  S(nested_small, (int8_t a; small s; int32_t b;), X(a) X(s.a) X(s.b) X(b), I8, OPEN, I16, I8, CLOSE, I32) \
  S(nested_tail, (tail s; int8_t b;), X(s.a) X(s.b) X(b), OPEN, I64, I8, CLOSE, I8) \
  S(nested_mixed, (pair p; int32_t n;), X(p.x) X(p.y) X(n), OPEN, F32, F32, CLOSE, I32) \
  S(i32_u8a16, (int32_t a; uint8_t n[16];), X(a) XA(n, 16), I32, ARR(16), U8) \
  S(i16a3_i8, (int16_t a[3]; int8_t b;), XA(a, 3) X(b), ARR(3), I16, I8) \
  S(f64a3, (double a[3];), XA(a, 3), ARR(3), F64) \
  S(paira2, (pair p[2];), X(p[0].x) X(p[0].y) X(p[1].x) X(p[1].y), ARR(2), OPEN, F32, F32, CLOSE) \
  S(f64a2a2, (double m[2][2];), X(m[0][0]) X(m[0][1]) X(m[1][0]) X(m[1][1]), ARR(2), ARR(2), F64) \
  S(u8a256, (uint8_t b[256];), XA(b, 256), ARR(256), U8) \
  S(u8a1024, (uint8_t b[1024];), XA(b, 1024), ARR(1024), U8) \
  S(i64a512, (int64_t b[512];), XA(b, 512), ARR(512), I64)

// The next number of a seed (SplitMix64) and an FNV-1a fold.
static uint64_t next(uint64_t *seed) {
    uint64_t z = (*seed += 0x9E3779B97F4A7C15ull);
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ull;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBull;
    return z ^ (z >> 31);
}
static uint64_t fold(uint64_t h, const void *p, size_t n) {
    for (size_t i = 0; i < n; i++) h = (h ^ ((const uint8_t *)p)[i]) * 0x100000001B3ull;
    return h;
}

#define UNWRAP(...) __VA_ARGS__
#define TYPES(name, fields, leaves, ...) typedef struct { UNWRAP fields } S_##name;
STRUCTURES(TYPES)

#define X(f) s->f = (__typeof__(s->f))next(&seed);
#define XA(f, n) for (int i = 0; i < (n); i++) s->f[i] = (__typeof__(s->f[0]))next(&seed);
#define FILL(name, fields, leaves, ...) \
    static void fill_##name(void *p, uint64_t seed) { S_##name *s = p; memset(s, 0xEE, sizeof *s); leaves }
STRUCTURES(FILL)
#undef X
#undef XA
#define X(f) h = fold(h, &s->f, sizeof s->f);
#define XA(f, n) for (int i = 0; i < (n); i++) h = fold(h, &s->f[i], sizeof s->f[i]);
#define FOLD(name, fields, leaves, ...) \
    static uint64_t fold_##name(const void *p) { const S_##name *s = p; uint64_t h = 0xCBF29CE484222325ull; leaves return h; }
STRUCTURES(FOLD)
#undef X
#undef XA

// Out of line, so that C's own call passes them by the ABI too.
#define APART __attribute__((noinline))
#define FUNCTIONS(name, fields, leaves, ...) \
    static APART uint64_t in_##name(S_##name s) { return fold_##name(&s); } \
    static APART S_##name out_##name(uint64_t seed) { S_##name s; fill_##name(&s, seed); return s; } \
    static APART S_##name through_##name(int32_t a, S_##name s, double d, S_##name t, int8_t b) { \
        uint64_t h = fold(fold(fold(fold_##name(&s), &a, 4), &d, 8), &b, 1) ^ fold_##name(&t) * 3; \
        S_##name r; fill_##name(&r, h); return r; } \
    static APART uint64_t late_##name(int64_t a, int64_t b, int64_t c, int64_t d, int64_t e, int64_t f, int64_t g, \
                                      double k, double l, double m, double n, double o, double p, double q, S_##name s, int32_t z) { \
        int64_t i[8] = { a, b, c, d, e, f, g, z }; double x[7] = { k, l, m, n, o, p, q }; \
        return fold(fold(fold_##name(&s), i, sizeof i), x, sizeof x); } \
    static APART uint64_t changes_##name(S_##name s) { uint64_t h = fold_##name(&s); fill_##name(&s, h); return h ^ fold_##name(&s); } \
    static APART uint64_t pointer_##name(S_##name *s) { uint64_t h = fold_##name(s); fill_##name(s, h); return h; } \
    static uint64_t direct_##name(int shape, uint64_t seed) { \
        S_##name s, t, r; fill_##name(&s, seed); fill_##name(&t, seed + 1); \
        switch (shape) { \
        case 0: return in_##name(s); \
        case 1: r = out_##name(seed); return fold_##name(&r); \
        case 2: r = through_##name((int32_t)seed, s, (double)seed / 7, t, (int8_t)seed); return fold_##name(&r); \
        case 3: return late_##name(1, -2, 3, -4, 5, -6, (int64_t)seed, 0.5, -1.5, 2.5, -3.5, 4.5, -5.5, (double)seed / 7, s, (int32_t)seed); \
        case 4: return changes_##name(s); \
        default: { uint64_t h = pointer_##name(&s); return h ^ fold_##name(&s) * 3; } \
        } } \
    static const uint8_t kinds_##name[] = { OPEN, __VA_ARGS__, CLOSE };
STRUCTURES(FUNCTIONS)

#define CASE(name, fields, leaves, ...) \
    { #name, kinds_##name, sizeof kinds_##name, sizeof(S_##name), _Alignof(S_##name), fill_##name, fold_##name, \
      { (void *)in_##name, (void *)out_##name, (void *)through_##name, (void *)late_##name, (void *)changes_##name, (void *)pointer_##name }, \
      direct_##name },
static const kts_case cases[] = { STRUCTURES(CASE) };
const kts_case *kts_cases(int *count) { *count = sizeof cases / sizeof cases[0]; return cases; }

// The functions the kernel's bindings call.
#undef X
#undef XA
static _Atomic uint64_t calls, kept;
uint64_t kts_calls(void) { return atomic_load(&calls); }
void kts_calls_reset(void) { atomic_store(&calls, 0); atomic_store(&kept, 0); }
#define CALLED atomic_fetch_add(&calls, 1)

static kts_all seen;
const kts_all *kts_all_seen(void) { return &seen; }
kts_all kts_all_echo(kts_all s) { CALLED; memcpy(&seen, &s, sizeof s); return s; }
void kts_all_leave(kts_all *s) { CALLED; memcpy(&seen, s, sizeof *s); }
void kts_all_move(kts_all *s) {
    CALLED;
    s->i8++; s->u8++; s->i16++; s->u16++; s->i32++; s->u32++; s->i64++; s->u64++; s->f32 += 1; s->f64 += 1;
    s->flag = !s->flag;
    s->address = (char *)s->address + 1;
}
int32_t kts_all_is_null(const kts_all *s) { CALLED; return s == NULL; }
kts_all kts_all_extreme(int32_t which) {
    CALLED;
    kts_all s;
    memset(&s, 0xEE, sizeof s);
    if (which == 0) s = (kts_all){ INT8_MIN, 0, INT16_MIN, 0, INT32_MIN, 0, INT64_MIN, 0, -3.5f, -1e300, false, NULL };
    if (which == 1) s = (kts_all){ INT8_MAX, UINT8_MAX, INT16_MAX, UINT16_MAX, INT32_MAX, UINT32_MAX, INT64_MAX, UINT64_MAX, 3.5f, 1e300, true, (void *)UINT64_MAX };
    if (which == 2) s = (kts_all){ -1, 1, -1, 1, -1, 1, -4611686018427387905, 4611686018427387904u, INFINITY, NAN, true, (void *)4096 };
    return s;
}
const kts_all *kts_all_at(int32_t which) {
    static kts_all mine;
    if (which < 0) { CALLED; return NULL; }
    mine = kts_all_extreme(which);
    return &mine;
}

kts_deep kts_deep_echo(kts_deep s) { CALLED; return s; }
void kts_deep_move(kts_deep *s) { CALLED; s->o.tag++; s->o.in.a++; s->o.in.b++; s->o.after++; s->x += 1; }
const kts_deep *kts_deep_at(void) {
    static kts_deep mine = { { 1, { INT64_MAX, 3 }, 4 }, 1e300 };
    CALLED;
    return &mine;
}

double kts_pair_sum(kts_pair s) { CALLED; return (double)s.a + s.b; }
kts_pair kts_pair_make(int64_t a, double b, uint32_t hold) { CALLED; if (hold) kt_hold(); return (kts_pair){ a, b }; }
void kts_pair_fill(kts_pair *s, int64_t a, double b, uint32_t hold) { CALLED; if (hold) kt_hold(); s->a = a; s->b = b; }
const kts_pair *kts_pair_pointer(int64_t a, double b, uint32_t hold) {
    static kts_pair mine;
    CALLED;
    if (hold) kt_hold();
    mine = (kts_pair){ a, b };
    return &mine;
}
double kts_pair_sum_held(kts_pair *s, uint32_t hold) { CALLED; if (hold) kt_hold(); return (double)s->a + s->b; }
int32_t kts_pair_errno(kts_pair s, int32_t e) { CALLED; errno = e; return (int32_t)s.a; }
void kts_pair_over(kts_pair *s) { CALLED; ((volatile uint8_t *)s)[sizeof *s] = 1; }

static uint64_t sum(const uint8_t *p, int64_t n) { uint64_t s = 0; for (int64_t i = 0; i < n; i++) s += p[i]; return s; }
uint64_t kts_buffer_sum(kts_buffer s, uint32_t hold) { CALLED; if (hold) kt_hold(); return sum(s.p, s.n); }
uint64_t kts_buffer_move(kts_buffer *s, int64_t by) { CALLED; uint64_t r = sum(s->p, s->n); s->p += by; s->n -= by; return r; }
uint64_t kts_word(const uint64_t *p) { CALLED; return *p; }
void kts_keep(void) { atomic_fetch_add(&kept, 1); }
uint64_t kts_kept(void) { return atomic_load(&kept); }
double kts_two(kts_pair a, const uint8_t *b, uint32_t n, kts_pair *c, int32_t d) {
    CALLED;
    double r = (double)a.a + a.b + (double)sum(b, n) + (double)d;
    if (c != NULL) { r += (double)c->a + c->b; c->a = a.a; c->b = a.b; }
    return r;
}
