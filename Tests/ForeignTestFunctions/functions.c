// Calling C, part 1 (docs/modules/ffi-call.md): the tests' C functions.
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include "kajo_test_functions.h"

int64_t kt_add3(int64_t a, int32_t b, uint8_t c) { return a + b + c; }
double kt_mix(double x, int64_t n) { return x * 1.5 + (double)n; }
float kt_f32(float x) { return x * 0.5f + 1.0f; }
int64_t kt_nine(int64_t a1, int64_t a2, int64_t a3, int64_t a4, int64_t a5, int64_t a6, int64_t a7, int64_t a8, int64_t a9) {
    return a1 + 2 * a2 + 3 * a3 + 4 * a4 + 5 * a5 + 6 * a6 + 7 * a7 + 8 * a8 + 9 * a9;
}
uint64_t kt_u64(uint64_t a) { return a ^ 0xF0F0F0F0F0F0F0F0ull; }
int8_t kt_neg8(void) { return -1; }
uint8_t kt_max8(void) { return 255; }
const char *kt_str(int32_t n) { return n > 0 ? "positive" : "not positive"; }
void *kt_ptr(void *p) { return (char *)p + 8; }
bool kt_not(bool b) { return !b; }

static uint64_t kt_last;
uint64_t kt_last_bits(void) { return kt_last; }
#define ECHO(name, T) T name(T v) { kt_last = 0; memcpy(&kt_last, &v, sizeof v); return v; }
ECHO(kt_echo_i8, int8_t)
ECHO(kt_echo_i16, int16_t)
ECHO(kt_echo_i32, int32_t)
ECHO(kt_echo_i64, int64_t)
ECHO(kt_echo_u8, uint8_t)
ECHO(kt_echo_u16, uint16_t)
ECHO(kt_echo_u32, uint32_t)
ECHO(kt_echo_u64, uint64_t)
ECHO(kt_echo_f32, float)
ECHO(kt_echo_f64, double)
ECHO(kt_echo_bool, bool)
const char *kt_echo_str(const char *s) { kt_last = (uint64_t)(uintptr_t)s; return s; }
void *kt_echo_ptr(void *p) { kt_last = (uint64_t)(uintptr_t)p; return p; }
uint64_t kt_strlen(const char *s) { return s ? strlen(s) : (uint64_t)-1; }
uint64_t kt_sum(const uint8_t *b, uint32_t n) {
    uint64_t s = 0;
    for (uint32_t i = 0; i < n; i++) s += b[i];
    return s;
}
void kt_add_each(uint8_t *b, uint32_t n, uint8_t d) { for (uint32_t i = 0; i < n; i++) b[i] += d; }

static double kt_sixteen_got[16];
double kt_sixteen_arrived(int i) { return kt_sixteen_got[i]; }
double kt_sixteen(int64_t a0, double a1, int32_t a2, double a3, int64_t a4, double a5, uint8_t a6, double a7,
                  int64_t a8, double a9, int16_t a10, double a11, int64_t a12, double a13, uint32_t a14, double a15) {
    double v[16] = { (double)a0, a1, (double)a2, a3, (double)a4, a5, (double)a6, a7,
                     (double)a8, a9, (double)a10, a11, (double)a12, a13, (double)a14, a15 };
    double s = 0;
    for (int i = 0; i < 16; i++) { kt_sixteen_got[i] = v[i]; s += v[i] * (i + 1); }
    return s;
}

static _Atomic uint64_t counted;
uint64_t kt_count(void) { return atomic_fetch_add(&counted, 1) + 1; }
uint64_t kt_count_now(void) { return atomic_load(&counted); }
void kt_count_reset(void) { atomic_store(&counted, 0); }
uint64_t kt_count_large(void) { return (atomic_fetch_add(&counted, 1) + 1) | (1ull << 63); }
const char *kt_count_str(void) { atomic_fetch_add(&counted, 1); return "counted"; }

uint32_t kt_fill_check(uint8_t *b, uint32_t n, uint8_t seed, uint32_t spin) {
    uint32_t bad = 0;
    for (uint32_t i = 0; i < n; i++) if (b[i] != (uint8_t)(seed + i)) bad++;
    volatile uint64_t x = 0;
    for (uint32_t k = 0; k < spin; k++) x += k;
    for (uint32_t i = 0; i < n; i++) if (b[i] != (uint8_t)(seed + i)) bad++;
    for (uint32_t i = 0; i < n; i++) b[i] = (uint8_t)(seed + 1 + i);
    return bad;
}

const char *kt_static_str(void) { return "static"; }
const char *kt_bad_utf8(void) { return "a\xff" "b"; }
const char *kt_null_str(void) { return NULL; }

static char long_str[1 << 20];
const char *kt_long_str(uint32_t n) {
    if (n >= sizeof long_str) n = sizeof long_str - 1;
    memset(long_str, 'x', n);
    long_str[n] = 0;
    return long_str;
}

static _Atomic uint64_t freed;
void kt_free(void *p) { atomic_fetch_add(&freed, 1); free(p); }
uint64_t kt_frees(void) { return atomic_load(&freed); }

uint64_t kt_spin_ms(uint32_t ms) {
    struct timespec t0, t;
    clock_gettime(CLOCK_MONOTONIC, &t0);
    uint64_t n = 0;
    do {
        n++;
        clock_gettime(CLOCK_MONOTONIC, &t);
    } while ((uint64_t)(t.tv_sec - t0.tv_sec) * 1000000000ull + (uint64_t)(t.tv_nsec - t0.tv_nsec) < (uint64_t)ms * 1000000ull);
    return n;
}

static _Atomic int holding, released;
// Thin tests of 2026-12-21 (docs/modules/thin-tests-1221.md, item 2): what
// happened to the holds since the last reset, so that a wait that never saw
// a call held says whether one was entered and who ended it.
static _Atomic uint64_t holds_entered, holds_by_release, holds_by_bound, releases_asked;
static _Atomic int64_t holds_inside;
static void hold_enter(void) { atomic_fetch_add(&holds_entered, 1); atomic_fetch_add(&holds_inside, 1); }
static void hold_leave(int by_release) {
    atomic_fetch_add(by_release ? &holds_by_release : &holds_by_bound, 1);
    atomic_fetch_sub(&holds_inside, 1);
}
void kt_hold(void) {
    hold_enter();
    atomic_store(&released, 0);
    atomic_store(&holding, 1);
    struct timespec t0, t;
    clock_gettime(CLOCK_MONOTONIC, &t0);
    do clock_gettime(CLOCK_MONOTONIC, &t);
    while (!atomic_load(&released) && t.tv_sec - t0.tv_sec < 600);
    hold_leave(atomic_load(&released));
    atomic_store(&holding, 0);
}
int kt_holding(void) { return atomic_load(&holding); }
void kt_release(void) { atomic_fetch_add(&releases_asked, 1); atomic_store(&released, 1); }
void kt_hold_counts_reset(void) {
    atomic_store(&holds_entered, 0); atomic_store(&holds_by_release, 0);
    atomic_store(&holds_by_bound, 0); atomic_store(&releases_asked, 0);
}
uint64_t kt_holds_entered(void) { return atomic_load(&holds_entered); }
uint64_t kt_holds_by_release(void) { return atomic_load(&holds_by_release); }
uint64_t kt_holds_by_bound(void) { return atomic_load(&holds_by_bound); }
uint64_t kt_releases_asked(void) { return atomic_load(&releases_asked); }
int64_t kt_holds_inside(void) { return atomic_load(&holds_inside); }

static _Atomic uint64_t hold_fill_pointer;
static _Atomic uint32_t hold_fill_found, hold_fill_found_after;
void kt_hold_fill(uint8_t *b, uint32_t n, uint8_t seed, uint32_t hold) {
    atomic_store(&hold_fill_pointer, (uint64_t)(uintptr_t)b);
    uint32_t found = 0;
    for (uint32_t i = 0; i < n; i++) if (b[i] == (uint8_t)(seed - 1 + i)) found++;
    atomic_store(&hold_fill_found, found);
    if (hold) {
        hold_enter();
        atomic_store(&released, 0);
        atomic_store(&holding, 1);
        struct timespec t0, t;
        clock_gettime(CLOCK_MONOTONIC, &t0);
        // A hold sleeps between its looks (100 microseconds), so a held
        // call takes no core from the tests beside it.
        struct timespec nap = { 0, 100000 };
        do { nanosleep(&nap, 0); clock_gettime(CLOCK_MONOTONIC, &t); }
        while (!atomic_load(&released) && t.tv_sec - t0.tv_sec < 600);
        hold_leave(atomic_load(&released));
    }
    found = 0;
    for (uint32_t i = 0; i < n; i++) if (b[i] == (uint8_t)(seed - 1 + i)) found++;
    atomic_store(&hold_fill_found_after, found);
    for (uint32_t i = 0; i < n; i++) b[i] = (uint8_t)(seed + i);
    atomic_store(&holding, 0);
}
void kt_over(uint8_t *b, uint32_t n) { atomic_fetch_add(&counted, 1); b[n] = 0x11; }
void kt_under(uint8_t *b) { atomic_fetch_add(&counted, 1); b[-1] = 0x22; }
void kt_write_ro(uint8_t *b) { atomic_fetch_add(&counted, 1); b[0] ^= 0xFF; }
uint64_t kt_count_sum(const uint8_t *b, int64_t n) {
    atomic_fetch_add(&counted, 1);
    uint64_t s = 0;
    for (int64_t i = 0; i < n; i++) s += b[i];
    return s;
}
// What C read in a cell beyond the limit a test set (0: none set).
static _Atomic uint32_t cell_limit;
static _Atomic uint64_t cell_past;
void kt_cell_limit(uint32_t n) { atomic_store(&cell_past, 0); atomic_store(&cell_limit, n); }
uint64_t kt_cell_past(void) { atomic_store(&cell_limit, 0); return atomic_load(&cell_past); }
uint64_t kt_count_cell32(const uint8_t *b, uint32_t *n) {
    uint32_t limit = atomic_load(&cell_limit);
    if (limit && *n > limit) { atomic_fetch_add(&cell_past, 1); return 0; }
    return kt_count_sum(b, *n);
}
uint64_t kt_count_cell64(const uint8_t *b, uint64_t *n) { return kt_count_sum(b, (int64_t)*n); }
uint64_t kt_count_two(const uint8_t *a, uint32_t na, const uint8_t *b, uint32_t nb) {
    atomic_fetch_sub(&counted, 1);
    return kt_count_sum(a, na) + kt_count_sum(b, nb);
}
uint32_t kt_fill_check_in(const uint8_t *b, uint32_t n, uint8_t seed) {
    uint32_t bad = 0;
    for (uint32_t i = 0; i < n; i++) if (b[i] != (uint8_t)(seed + i)) bad++;
    return bad;
}
uint32_t kt_fill_check2(uint8_t *a, uint32_t na, uint8_t sa, uint8_t *b, uint32_t nb, uint8_t sb) {
    return kt_fill_check(a, na, sa, 0) + kt_fill_check(b, nb, sb, 0);
}
uint64_t kt_hold_fill_pointer(void) { return atomic_load(&hold_fill_pointer); }
uint32_t kt_hold_fill_found(void) { return atomic_load(&hold_fill_found); }
uint32_t kt_hold_fill_found_after(void) { return atomic_load(&hold_fill_found_after); }
void kt_hold_fill_reset(void) {
    atomic_store(&hold_fill_pointer, 0); atomic_store(&hold_fill_found, 0); atomic_store(&hold_fill_found_after, 0);
}

#include <pthread.h>
#define KT_CTABLE 8192
static pthread_mutex_t ct_lock = PTHREAD_MUTEX_INITIALIZER;
static uint64_t ct_addr[KT_CTABLE], ct_count[KT_CTABLE];
static uint64_t ct_frees, ct_doubles;
void *kt_cmalloc(uint64_t n) { return malloc(n); }
void *kt_cmemcpy(void *d, const void *s, uint64_t n) { return memcpy(d, s, n); }
void kt_cfree(void *p) {
    uint64_t a = (uint64_t)p;
    int first = 1;
    pthread_mutex_lock(&ct_lock);
    ct_frees++;
    for (int i = 0; i < KT_CTABLE; i++) {
        if (ct_addr[i] == a) { ct_count[i]++; first = 0; ct_doubles++; break; }
        if (ct_addr[i] == 0) { ct_addr[i] = a; ct_count[i] = 1; break; }
    }
    pthread_mutex_unlock(&ct_lock);
    // A freed block is kept (never given back), so no later malloc gets
    // the address again and a count per address means one block.
    (void)first;
}
uint64_t kt_cfrees_of(uint64_t p) {
    uint64_t n = 0;
    pthread_mutex_lock(&ct_lock);
    for (int i = 0; i < KT_CTABLE && ct_addr[i]; i++) if (ct_addr[i] == p) { n = ct_count[i]; break; }
    pthread_mutex_unlock(&ct_lock);
    return n;
}
uint64_t kt_cfrees(void) { pthread_mutex_lock(&ct_lock); uint64_t n = ct_frees; pthread_mutex_unlock(&ct_lock); return n; }
uint64_t kt_cdouble_frees(void) { pthread_mutex_lock(&ct_lock); uint64_t n = ct_doubles; pthread_mutex_unlock(&ct_lock); return n; }
void kt_creset(void) {
    pthread_mutex_lock(&ct_lock);
    memset(ct_addr, 0, sizeof ct_addr); memset(ct_count, 0, sizeof ct_count); ct_frees = 0; ct_doubles = 0;
    pthread_mutex_unlock(&ct_lock);
}

// Calling C, part 3: the pipe.
static int kt_fds[2] = {-1, -1};
static _Atomic int32_t kt_readers;
int32_t kt_pipe_open(void) {
    if (kt_fds[0] >= 0) { close(kt_fds[0]); close(kt_fds[1]); kt_fds[0] = kt_fds[1] = -1; }
    return pipe(kt_fds);
}
int32_t kt_pipe_read(void) {
    uint8_t b = 0;
    atomic_fetch_add(&kt_readers, 1);
    ssize_t n = read(kt_fds[0], &b, 1);
    atomic_fetch_sub(&kt_readers, 1);
    return n == 1 ? b : -1;
}
int32_t kt_pipe_write(uint8_t b) { return (int32_t)write(kt_fds[1], &b, 1); }
int32_t kt_pipe_readers(void) { return atomic_load(&kt_readers); }
void kt_pipe_close(void) {
    if (kt_fds[0] >= 0) { close(kt_fds[0]); close(kt_fds[1]); kt_fds[0] = kt_fds[1] = -1; }
}
static _Atomic int32_t kt_gate_word = 0;
static _Atomic uint64_t kt_gate_calls = 0;
int32_t kt_gate(void) { kt_gate_calls++; return kt_gate_word; }
void kt_gate_open(void) { kt_gate_word = 1; }
void kt_gate_reset(void) { kt_gate_word = 0; kt_gate_calls = 0; }
uint64_t kt_gate_polls(void) { return kt_gate_calls; }

void kt_sleep_us(uint32_t us) {
    struct timespec t = { us / 1000000, (long)(us % 1000000) * 1000 };
    while (nanosleep(&t, &t) != 0) {}
}

#include <errno.h>
uint64_t kt_fnv(const uint8_t *b, uint32_t n) {
    uint64_t h = 1469598103934665603ull;
    for (uint32_t i = 0; i < n; i++) { h ^= b[i]; h *= 1099511628211ull; }
    return h;
}
// Calling C, part 4c's follow-up: five buffers in one call (more spans than
// a worker's own slots); held first when `hold` is set.
void kt_add5(uint8_t *a, uint8_t *b, uint8_t *c, uint8_t *d, uint8_t *e, uint32_t n, uint8_t k, uint32_t hold) {
    if (hold) kt_hold();
    for (uint32_t i = 0; i < n; i++) { a[i] += k; b[i] += k; c[i] += k; d[i] += k; e[i] += k; }
}
int32_t kt_set_errno(int32_t e) { errno = e; return -1; }
int32_t kt_errno_seen(void) { return errno; }
int32_t kt_hold_set_errno(int32_t e) { kt_hold(); errno = e; return -1; }
const char *kt_errno_str(int32_t e) { errno = e; return "a result made in the heap"; }
void kt_fill_errno(uint8_t *b, uint32_t n, int32_t e) { for (uint32_t i = 0; i < n; i++) b[i] = (uint8_t)i; errno = e; }
uint64_t kt_sum_errno(const uint8_t *b, uint32_t n, int32_t e) {
    uint64_t s = 0;
    for (uint32_t i = 0; i < n; i++) s += b[i];
    errno = e;
    return s;
}

// Calling C, part 4d (docs/modules/ffi-main-thread.md): which thread C runs
// on. The calling thread's id; whether it is the process's main thread; and
// a count of calls made off a thread the test names (kt_main_expect), for
// the stress test, whose calls are checked on the C side.
#include <pthread.h>
#if defined(__linux__)
#include <sys/syscall.h>
#endif
uint64_t kt_thread_id(void) {
#if defined(__APPLE__)
    uint64_t t = 0;
    pthread_threadid_np(NULL, &t);
    return t;
#else
    return (uint64_t)syscall(SYS_gettid);
#endif
}
int32_t kt_is_main_thread(void) {
#if defined(__APPLE__)
    return pthread_main_np() != 0;
#else
    return (uint64_t)syscall(SYS_gettid) == (uint64_t)getpid();
#endif
}
static _Atomic uint64_t kt_main_id = 0, kt_main_calls_n = 0, kt_main_misses_n = 0;
void kt_main_expect(uint64_t id) { kt_main_id = id; kt_main_calls_n = 0; kt_main_misses_n = 0; }
uint64_t kt_main_checked(uint64_t v) {
    kt_main_calls_n++;
    if (kt_thread_id() != kt_main_id) kt_main_misses_n++;
    return v + 1;
}
uint64_t kt_main_calls(void) { return kt_main_calls_n; }
uint64_t kt_main_misses(void) { return kt_main_misses_n; }

#define F(n) { #n, (void *)n }
static const kajo_test_function kajo_test_functions[] = {
    F(kt_add3), F(kt_mix), F(kt_f32), F(kt_nine), F(kt_u64), F(kt_neg8), F(kt_max8), F(kt_str), F(kt_ptr), F(kt_not),
    F(kt_echo_i8), F(kt_echo_i16), F(kt_echo_i32), F(kt_echo_i64), F(kt_echo_u8), F(kt_echo_u16), F(kt_echo_u32),
    F(kt_echo_u64), F(kt_echo_f32), F(kt_echo_f64), F(kt_echo_bool), F(kt_echo_str), F(kt_echo_ptr), F(kt_strlen),
    F(kt_sum), F(kt_add_each), F(kt_sixteen), F(kt_count), F(kt_count_now), F(kt_count_reset), F(kt_count_large),
    F(kt_count_str), F(kt_fill_check), F(kt_static_str), F(kt_bad_utf8), F(kt_null_str), F(kt_long_str), F(kt_free),
    F(kt_frees), F(kt_spin_ms), F(kt_hold), F(kt_hold_fill), F(kt_hold_fill_found), F(kt_hold_fill_found_after), F(kt_holding), F(kt_release), F(kt_fill_check2), F(kt_fill_check_in),
    F(kt_count_sum), F(kt_count_cell32), F(kt_count_cell64), F(kt_count_two),
    F(kt_over), F(kt_under), F(kt_write_ro),
    F(kt_pipe_open), F(kt_pipe_read), F(kt_pipe_write), F(kt_pipe_readers), F(kt_pipe_close), F(kt_sleep_us), F(kt_gate),
    F(kt_fnv), F(kt_add5), F(kt_set_errno), F(kt_errno_seen), F(kt_hold_set_errno), F(kt_errno_str), F(kt_fill_errno), F(kt_sum_errno),
    F(kt_thread_id), F(kt_is_main_thread), F(kt_main_checked),
    F(kts_all_echo), F(kts_all_leave), F(kts_all_move), F(kts_all_is_null), F(kts_all_extreme), F(kts_all_at),
    F(kts_deep_echo), F(kts_deep_move), F(kts_deep_at), F(kts_pair_sum), F(kts_pair_make), F(kts_pair_fill), F(kts_pair_pointer),
    F(kts_pair_sum_held), F(kts_pair_errno), F(kts_pair_over), F(kts_buffer_sum), F(kts_buffer_move), F(kts_two), F(kts_word), F(kts_keep),
    { 0, 0 }
};

const kajo_test_function *kajo_test_function_table(void) { return kajo_test_functions; }
