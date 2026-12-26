// Calling C, part 1 (docs/modules/ffi-call.md): the C functions the tests
// call through the foreign-function interface. Linked by the test targets
// only; no product carries them.
#ifndef KAJO_TEST_FUNCTIONS_H
#define KAJO_TEST_FUNCTIONS_H

#include <stdint.h>
#include <stdbool.h>
#include "kajo_test_structures.h"

/// The table the tests hand the VM as the library `kajo-test`: each name
/// with its function's address, ended by a NULL name.
typedef struct { const char *name; void *function; } kajo_test_function;
const kajo_test_function *kajo_test_function_table(void);

// Part 1's ten, after the experiment's (structures and variadic functions
// are not in this module).
int64_t kt_add3(int64_t a, int32_t b, uint8_t c);
double kt_mix(double x, int64_t n);
float kt_f32(float x);
int64_t kt_nine(int64_t a1, int64_t a2, int64_t a3, int64_t a4, int64_t a5, int64_t a6, int64_t a7, int64_t a8, int64_t a9);
uint64_t kt_u64(uint64_t a);
int8_t kt_neg8(void);
uint8_t kt_max8(void);
const char *kt_str(int32_t n);
void *kt_ptr(void *p);
bool kt_not(bool b);

// Echoes: each answers what it got and keeps its bits (`kt_last_bits`).
uint64_t kt_last_bits(void);
int8_t kt_echo_i8(int8_t v);
int16_t kt_echo_i16(int16_t v);
int32_t kt_echo_i32(int32_t v);
int64_t kt_echo_i64(int64_t v);
uint8_t kt_echo_u8(uint8_t v);
uint16_t kt_echo_u16(uint16_t v);
uint32_t kt_echo_u32(uint32_t v);
uint64_t kt_echo_u64(uint64_t v);
float kt_echo_f32(float v);
double kt_echo_f64(double v);
bool kt_echo_bool(bool v);
const char *kt_echo_str(const char *s);
void *kt_echo_ptr(void *p);
/// The length of a C string and of a buffer's sum, to see what arrived.
uint64_t kt_strlen(const char *s);
uint64_t kt_sum(const uint8_t *b, uint32_t n);
/// Adds `d` to each of `n` bytes of `b`.
void kt_add_each(uint8_t *b, uint32_t n, uint8_t d);
void kt_add5(uint8_t *a, uint8_t *b, uint8_t *c, uint8_t *d, uint8_t *e, uint32_t n, uint8_t k, uint32_t hold);

/// Sixteen arguments, integers and doubles mixed: each is kept in
/// `kt_sixteen_got` and the answer is a weighted sum.
double kt_sixteen_arrived(int i);
double kt_sixteen(int64_t a0, double a1, int32_t a2, double a3, int64_t a4, double a5, uint8_t a6, double a7,
                  int64_t a8, double a9, int16_t a10, double a11, int64_t a12, double a13, uint32_t a14, double a15);

/// Exactly once: each call adds one and answers the new count.
uint64_t kt_count(void);
uint64_t kt_count_now(void);
void kt_count_reset(void);
/// The same, answering a value that needs an allocation in Kajo (a
/// LargePositiveInteger), and a C string.
uint64_t kt_count_large(void);
const char *kt_count_str(void);

/// The copies: checks that `b` holds `seed + i` at each of `n` bytes, then
/// spins `spin` times writing nothing, checks again, then writes `seed + 1
/// + i`. Answers the number of bytes that did not hold what they should.
uint32_t kt_fill_check(uint8_t *b, uint32_t n, uint8_t seed, uint32_t spin);

/// Strings: a static one, one with bytes that are not UTF-8, NULL.
const char *kt_static_str(void);
const char *kt_bad_utf8(void);
const char *kt_null_str(void);

/// A NUL-terminated string of `n` bytes 'x' in static memory (n < 1 << 20).
const char *kt_long_str(uint32_t n);

/// free() counted (the ExternalBytes finalizer's test).
void kt_free(void *p);
uint64_t kt_frees(void);

/// Spins about `ms` milliseconds (a long call; since calling C, part 3 no
/// stop waits for it).
uint64_t kt_spin_ms(uint32_t ms);

/// A call held until the test releases it (at most 600 s): the state a
/// stop must wait for, held rather than timed.
void kt_hold(void);
int kt_holding(void);
void kt_release(void);
/// Thin tests of 2026-12-21: since the last reset, holds entered (kt_hold
/// and kt_hold_fill with a hold), holds left because released and because
/// the 600 s ran out, and kt_release calls; and the holds inside now (not
/// reset). The reset is made where a case starts (`holdCall`).
void kt_hold_counts_reset(void);
uint64_t kt_holds_entered(void);
uint64_t kt_holds_by_release(void);
uint64_t kt_holds_by_bound(void);
uint64_t kt_releases_asked(void);
int64_t kt_holds_inside(void);

/// The follow-up's C library for `LibC` (the library ''): malloc and
/// memcpy as the system's, and free counted per address. A second free of
/// one address is counted and not passed to the system, so a test reads
/// it as a number instead of a crash.
void *kt_cmalloc(uint64_t n);
void kt_cfree(void *p);
void *kt_cmemcpy(void *d, const void *s, uint64_t n);
/// How often `p` was handed to kt_cfree; the frees in all; the addresses
/// freed more than once.
uint64_t kt_cfrees_of(uint64_t p);
uint64_t kt_cfrees(void);
uint64_t kt_cdouble_frees(void);
void kt_creset(void);

/// Calling C, part 2 (docs/modules/ffi-buffers.md): a call with a buffer
/// held until the test releases it (at most 600 s), then `n` bytes written
/// (`seed + i`): the state in which a collection or a relocation moves the
/// buffer while C holds a pointer to it. `hold` 0: written at once. The
/// pointer the last call got and the bytes it found equal to `seed - 1 + i`
/// before writing (what the Kajo side put there).
void kt_hold_fill(uint8_t *b, uint32_t n, uint8_t seed, uint32_t hold);
uint64_t kt_hold_fill_pointer(void);
/// Two buffers in one call (part 2: the second may not fit the stack arena):
/// each checked against `seed + i` and written `seed + 1 + i`; answers the
/// bytes found wrong in both.
/// Calling C, part 2, part 4 (lengths): each counts its call (kt_count_now)
/// and answers the sum of the bytes it was told the buffer holds; the
/// cells are C's own integer of 4 and 8 bytes, written back unchanged.
uint64_t kt_count_sum(const uint8_t *b, int64_t n);
/// A limit for what kt_count_cell32 may read in its cell, and how many
/// calls read more since it was set (which clears it).
void kt_cell_limit(uint32_t n);
uint64_t kt_cell_past(void);
uint64_t kt_count_cell32(const uint8_t *b, uint32_t *n);
uint64_t kt_count_cell64(const uint8_t *b, uint64_t *n);
uint64_t kt_count_two(const uint8_t *a, uint32_t na, const uint8_t *b, uint32_t nb);
/// Calling C, part 2, part 5 (the checking mode): wrong functions, each
/// counted (kt_count_now): one byte written one past the end, one before
/// the start, and the first byte of a buffer the binding declares
/// `ByteArray` (C may only read it).
void kt_over(uint8_t *b, uint32_t n);
void kt_under(uint8_t *b);
void kt_write_ro(uint8_t *b);
/// A ByteArray argument (read only): the bytes not `seed + i`.
uint32_t kt_fill_check_in(const uint8_t *b, uint32_t n, uint8_t seed);
uint32_t kt_fill_check2(uint8_t *a, uint32_t na, uint8_t sa, uint8_t *b, uint32_t nb, uint8_t sb);
uint32_t kt_hold_fill_found(void);
/// The same count read again after the hold, before writing: the buffer
/// stayed whole while C held it.
uint32_t kt_hold_fill_found_after(void);
/// The three kt_hold_fill globals back to 0, where a case starts: a stale
/// found count of the case before cannot be read as this case's.
void kt_hold_fill_reset(void);
/// Calling C, part 3 (docs/modules/ffi-leave-vm.md): a pipe Processes meet
/// in. `kt_pipe_open` makes it (closing an earlier one); `kt_pipe_read`
/// blocks in read(2) for one byte and answers it (-1 at the end);
/// `kt_pipe_write` writes one byte; `kt_pipe_readers` is how many readers
/// are inside read(2) now; `kt_pipe_close` closes both ends.
int32_t kt_pipe_open(void);
int32_t kt_pipe_read(void);
int32_t kt_pipe_write(uint8_t b);
int32_t kt_pipe_readers(void);
void kt_pipe_close(void);
/// Sleep in C for `us` microseconds (nanosleep).
void kt_sleep_us(uint32_t us);
/* The follow-up's F2: a gate a test opens from Swift while a Process polls it. */
int32_t kt_gate(void);
void kt_gate_open(void);
void kt_gate_reset(void);
/* How many times kt_gate was called since the last reset. */
uint64_t kt_gate_polls(void);

/// Calling C, part 4c (docs/modules/ffi-views-errno.md): a span's bytes as
/// C sees them (FNV-1a over n bytes), and functions that set errno.
uint64_t kt_fnv(const uint8_t *b, uint32_t n);
/// errno := e; answers -1.
int32_t kt_set_errno(int32_t e);
/// The errno this function finds on entry.
int32_t kt_errno_seen(void);
/// As kt_hold, then errno := e; answers -1.
int32_t kt_hold_set_errno(int32_t e);
/// errno := e; answers a static C string (a result that allocates).
const char *kt_errno_str(int32_t e);
/// Writes i into byte i of b (n bytes), then errno := e.
void kt_fill_errno(uint8_t *b, uint32_t n, int32_t e);
/// The sum of n bytes of b, then errno := e.
uint64_t kt_sum_errno(const uint8_t *b, uint32_t n, int32_t e);

/// Calling C, part 4d (docs/modules/ffi-main-thread.md): the calling
/// thread's id (pthread_threadid_np; gettid on Linux), whether it is the
/// process's main thread, and kt_main_checked(v) = v + 1, counting a call
/// made off the thread kt_main_expect named (kt_main_misses).
uint64_t kt_thread_id(void);
int32_t kt_is_main_thread(void);
void kt_main_expect(uint64_t id);
uint64_t kt_main_checked(uint64_t v);
uint64_t kt_main_calls(void);
uint64_t kt_main_misses(void);

#endif
