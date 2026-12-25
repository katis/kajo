// The structures, their leaves and their kinds. S(name, fields, leaves, kinds).
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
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
#define END 13
#define ARR(n) 14, (n) & 255, (n) >> 8

typedef struct { double x, y; } t_point;
typedef struct { int16_t a; int8_t b; } t_small;
typedef struct { int64_t a; int8_t b; } t_tail;
typedef struct { float x, y; } t_pair;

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
  S(rect, (t_point o, s;), X(o.x) X(o.y) X(s.x) X(s.y), OPEN, F64, F64, END, OPEN, F64, F64, END) \
  S(nested_small, (int8_t a; t_small s; int32_t b;), X(a) X(s.a) X(s.b) X(b), I8, OPEN, I16, I8, END, I32) \
  S(nested_tail, (t_tail s; int8_t b;), X(s.a) X(s.b) X(b), OPEN, I64, I8, END, I8) \
  S(nested_mixed, (t_pair p; int32_t n;), X(p.x) X(p.y) X(n), OPEN, F32, F32, END, I32) \
  S(i32_u8a16, (int32_t a; uint8_t n[16];), X(a) XA(n, 16), I32, ARR(16), U8) \
  S(i16a3_i8, (int16_t a[3]; int8_t b;), XA(a, 3) X(b), ARR(3), I16, I8) \
  S(f64a3, (double a[3];), XA(a, 3), ARR(3), F64) \
  S(paira2, (t_pair p[2];), X(p[0].x) X(p[0].y) X(p[1].x) X(p[1].y), ARR(2), OPEN, F32, F32, END) \
  S(f64a2a2, (double m[2][2];), X(m[0][0]) X(m[0][1]) X(m[1][0]) X(m[1][1]), ARR(2), ARR(2), F64) \
  S(u8a256, (uint8_t b[256];), XA(b, 256), ARR(256), U8) \
  S(u8a1024, (uint8_t b[1024];), XA(b, 1024), ARR(1024), U8) \
  S(i64a512, (int64_t b[512];), XA(b, 512), ARR(512), I64)

static inline uint64_t next_value(uint64_t *seed) {
    uint64_t z = (*seed += 0x9E3779B97F4A7C15ull);
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ull;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBull;
    return z ^ (z >> 31);
}
static inline uint64_t fold_bytes(uint64_t h, const void *p, size_t n) {
    for (size_t i = 0; i < n; i++) h = (h ^ ((const uint8_t *)p)[i]) * 0x100000001B3ull;
    return h;
}

#define UNWRAP(...) __VA_ARGS__
#define DECLARE(name, fields, leaves, ...) \
    typedef struct { UNWRAP fields } S_##name; \
    uint64_t trial_in_##name(S_##name); \
    S_##name trial_out_##name(uint64_t); \
    S_##name trial_through_##name(int32_t, S_##name, double, S_##name, int8_t); \
    uint64_t trial_late_##name(int64_t, int64_t, int64_t, int64_t, int64_t, int64_t, int64_t, \
                               double, double, double, double, double, double, double, S_##name, int32_t); \
    uint64_t trial_changes_##name(S_##name); \
    void trial_fill_##name(void *, uint64_t); \
    uint64_t trial_fold_##name(const void *);
STRUCTURES(DECLARE)
