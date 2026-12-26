// Calling C, structures (docs/modules/ffi-structures.md): 33 structures
// (the experiment's, experiments/ffi-structures/), each with five functions
// that take or answer it, the same five called by C itself, and its kind as
// the engine's bytes. Linked by the test targets only.
#ifndef KAJO_TEST_STRUCTURES_H
#define KAJO_TEST_STRUCTURES_H

#include <stdbool.h>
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

// The functions the kernel's bindings call (`FS`, ForeignStructureTests).
// Each counts its call.
uint64_t kts_calls(void);
void kts_calls_reset(void);

typedef struct {
    int8_t i8; uint8_t u8; int16_t i16; uint16_t u16; int32_t i32; uint32_t u32; int64_t i64; uint64_t u64;
    float f32; double f64; bool flag; void *address;
} kts_all;
typedef struct { int64_t a; int8_t b; } kts_inner;               // 7 bytes of padding at its end
typedef struct { int8_t tag; kts_inner in; int8_t after; } kts_outer;
typedef struct { kts_outer o; double x; } kts_deep;
typedef struct { int64_t a; double b; } kts_pair;
typedef struct { uint8_t *p; int64_t n; } kts_buffer;

/// What it got, by value in and out; and the bits it saw.
kts_all kts_all_echo(kts_all s);
const kts_all *kts_all_seen(void);
/// By pointer: nothing written; every field moved by one (the flag turned);
/// the pointer itself, for a NULL.
void kts_all_leave(kts_all *s);
void kts_all_move(kts_all *s);
int32_t kts_all_is_null(const kts_all *s);
/// The extremes, answered: 0 the least, 1 the greatest, 2 not a number and
/// the infinities' like (f32 inf, f64 1e300).
kts_all kts_all_extreme(int32_t which);
/// C's own memory, or NULL.
const kts_all *kts_all_at(int32_t which);

kts_deep kts_deep_echo(kts_deep s);
void kts_deep_move(kts_deep *s);
const kts_deep *kts_deep_at(void);

double kts_pair_sum(kts_pair s);
/// a and b answered or written after a hold (`kt_hold`) when `hold`.
kts_pair kts_pair_make(int64_t a, double b, uint32_t hold);
void kts_pair_fill(kts_pair *s, int64_t a, double b, uint32_t hold);
const kts_pair *kts_pair_pointer(int64_t a, double b, uint32_t hold);
/// The structure as it came, then a hold, then a sum of what is there.
double kts_pair_sum_held(kts_pair *s, uint32_t hold);
int32_t kts_pair_errno(kts_pair s, int32_t e);
/// Writes past the end, for the checking mode.
void kts_pair_over(kts_pair *s);

/// The sum of n bytes at p, after a hold; the pointer moved by `by`.
uint64_t kts_buffer_sum(kts_buffer s, uint32_t hold);
uint64_t kts_buffer_move(kts_buffer *s, int64_t by);
/// The first 8 bytes at p, whatever structure was declared there.
uint64_t kts_word(const uint64_t *p);
/// Counts what the program kept of its calls' answers.
void kts_keep(void);
uint64_t kts_kept(void);
/// Two pairs, an int and a buffer between them.
double kts_two(kts_pair a, const uint8_t *b, uint32_t n, kts_pair *c, int32_t d);

#endif
