// Calling C, structures: the experiment (trial_seam.h). Two walks over the
// bytes: the first checks them and counts, the second builds libffi's types
// in the signature's one block of memory.
#include <stdlib.h>
#include "trial_seam.h"
#include "ffi.h"

typedef struct {
    ffi_cif cif;
    int nargs;
    size_t memory;
    ffi_type *args[TRIAL_MAX_ARGS];
} signature;

typedef struct { const uint8_t *p, *end; } cursor;
typedef struct { size_t nodes, slots; } counts;

static ffi_type *scalar(uint8_t kind) {
    switch (kind) {
    case 0: return &ffi_type_void;
    case 1: return &ffi_type_sint8;
    case 2: return &ffi_type_uint8;
    case 3: return &ffi_type_sint16;
    case 4: return &ffi_type_uint16;
    case 5: return &ffi_type_sint32;
    case 6: return &ffi_type_uint32;
    case 7: return &ffi_type_sint64;
    case 8: return &ffi_type_uint64;
    case 9: return &ffi_type_float;
    case 10: return &ffi_type_double;
    case 11: return &ffi_type_pointer;
    default: return NULL;
    }
}

// The elements one field adds to its structure (an array adds its count of
// them: C lays an array out as its elements one after another), or 0 when
// the bytes are wrong. Nested structures' nodes and slots go into `c`.
static size_t check_structure(cursor *in, counts *c, int depth);
static size_t check_field(cursor *in, counts *c, int depth) {
    if (in->p == in->end || depth > TRIAL_MAX_DEPTH) return 0;
    uint8_t k = *in->p++;
    if (k >= 1 && k <= 11) return 1;
    if (k == TRIAL_STRUCT) return check_structure(in, c, depth + 1);
    if (k != TRIAL_ARRAY || in->end - in->p < 2) return 0;
    size_t n = in->p[0] | (size_t)in->p[1] << 8;
    in->p += 2;
    if (n == 0) return 0;
    size_t each = check_field(in, c, depth + 1);
    if (each == 0 || each > TRIAL_MAX_ELEMENTS / n) return 0;
    return n * each;
}

static size_t check_structure(cursor *in, counts *c, int depth) {
    size_t n = 0;
    if (depth > TRIAL_MAX_DEPTH) return 0;
    while (in->p < in->end && *in->p != TRIAL_END) {
        size_t k = check_field(in, c, depth);
        if (k == 0) return 0;
        n += k;
        if (n > TRIAL_MAX_ELEMENTS) return 0;
    }
    if (in->p == in->end || n == 0) return 0;  // no END, or no field
    in->p++;
    c->nodes += 1;
    c->slots += n + 1;
    return c->slots > TRIAL_MAX_ELEMENTS ? 0 : 1;
}

static int check_value(cursor *in, counts *c, int is_result) {
    if (in->p == in->end) return 0;
    uint8_t k = *in->p++;
    if (k <= 11) return k != 0 || is_result;
    return k == TRIAL_STRUCT && check_structure(in, c, 1) != 0;
}

typedef struct { ffi_type *node; ffi_type **slot; } room;

static size_t elements_of(cursor *in) {  // of the field at the cursor, checked before
    size_t n = 1;
    while (*in->p == TRIAL_ARRAY) {
        n *= in->p[1] | (size_t)in->p[2] << 8;
        in->p += 3;
    }
    return n;
}

static ffi_type *build(cursor *in, room *r);
// A structure whose STRUCT byte is read. Its slots must lie side by side,
// so they are counted first, over the fields' bytes, then nested structures
// take theirs behind them.
static ffi_type *build_structure(cursor *in, room *r) {
    size_t n = 0;
    cursor look = *in;
    while (*look.p != TRIAL_END) {
        n += elements_of(&look);
        int open = 0;
        do {  // over one scalar or one whole structure
            uint8_t k = *look.p++;
            if (k == TRIAL_STRUCT) open++;
            else if (k == TRIAL_END) open--;
            else if (k == TRIAL_ARRAY) look.p += 2;
        } while (open);
    }
    ffi_type *t = r->node++;
    ffi_type **slot = r->slot;
    r->slot += n + 1;
    t->size = 0;
    t->alignment = 0;
    t->type = FFI_TYPE_STRUCT;
    t->elements = slot;
    while (*in->p != TRIAL_END) {
        size_t each = elements_of(in);
        ffi_type *e = build(in, r);
        while (each--) *slot++ = e;
    }
    in->p++;
    *slot = NULL;
    return t;
}

static ffi_type *build(cursor *in, room *r) {
    uint8_t k = *in->p++;
    return k == TRIAL_STRUCT ? build_structure(in, r) : scalar(k);
}

void *trial_prepare(const uint8_t *args, size_t args_bytes, const uint8_t *result, size_t result_bytes) {
    counts c = { 0, 0 };
    cursor in = { args, args + args_bytes }, out = { result, result + result_bytes };
    int nargs = 0;
    while (in.p < in.end) {
        if (nargs == TRIAL_MAX_ARGS || !check_value(&in, &c, 0)) return NULL;
        nargs++;
    }
    if (!check_value(&out, &c, 1) || out.p != out.end) return NULL;
    size_t memory = sizeof(signature) + c.nodes * sizeof(ffi_type) + c.slots * sizeof(ffi_type *);
    signature *s = calloc(1, memory);
    if (s == NULL) return NULL;
    s->nargs = nargs;
    s->memory = memory;
    room r;
    r.node = (ffi_type *)(s + 1);
    r.slot = (ffi_type **)(r.node + c.nodes);
    in.p = args;
    out.p = result;
    for (int i = 0; i < nargs; i++) s->args[i] = build(&in, &r);
    ffi_type *res = build(&out, &r);
    if (ffi_prep_cif(&s->cif, FFI_DEFAULT_ABI, (unsigned)nargs, res, s->args) != FFI_OK) { free(s); return NULL; }
    return s;
}

void trial_release(void *s) { free(s); }
void trial_call(void *s, void *fn, void *result, void **args) { ffi_call(&((signature *)s)->cif, FFI_FN(fn), result, args); }
int trial_nargs(const void *s) { return ((const signature *)s)->nargs; }
static const ffi_type *value_type(const signature *s, int i) { return i < 0 ? s->cif.rtype : s->args[i]; }
size_t trial_size(const void *s, int i) { return value_type(s, i)->size; }
size_t trial_alignment(const void *s, int i) { return value_type(s, i)->alignment; }
size_t trial_memory(const void *s) { return ((const signature *)s)->memory; }
