// Calling C, part 1 (docs/modules/ffi-call.md): the three functions over
// libffi that KajoForeign calls. Kajo's own code, not libffi's.
#include <errno.h>
#include <stdlib.h>
#include "kajo_ffi.h"
#include "ffi.h"

typedef struct {
    ffi_cif cif;
    ffi_type *types[KAJO_FFI_MAX_ARGS];
    // Behind it, in the same block: a structure's node (an ffi_type) for
    // each, then the lists of their elements.
} kajo_signature;

static ffi_type *kajo_type(uint8_t kind) {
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

// Calling C, structures (docs/modules/ffi-structures.md): a kind is one
// byte, or a structure: OPEN, its fields' kinds, CLOSE; a field may be an
// ARRAY, its count in two bytes (the low one first) and its element's kind.
// The bytes are read twice by the same two functions: once to refuse what
// is not well formed and to count what libffi's types need, and again, a
// structure at a time, for the number of its elements.
enum { KIND_OPEN = 12, KIND_CLOSE = 13, KIND_ARRAY = 14, MAX_DEPTH = 8 };
// Each element is a byte or more, so one past this is past the size limit.
enum { MAX_ELEMENTS = KAJO_FFI_MAX_STRUCTURE };

typedef struct { const uint8_t *at, *end; } reader;
typedef struct { size_t nodes, slots; } needs;

static size_t read_field(reader *r, needs *n, int depth);

// The fields and the CLOSE of a structure whose OPEN is read: how many
// elements it has, an array counted as its elements side by side (as C lays
// it out); 0 when the bytes are wrong.
static size_t read_structure(reader *r, needs *n, int depth) {
    size_t elements = 0;
    if (depth > MAX_DEPTH) return 0;
    while (r->at < r->end && *r->at != KIND_CLOSE) {
        size_t k = read_field(r, n, depth);
        if (k == 0 || k > MAX_ELEMENTS - elements) return 0;
        elements += k;
    }
    if (r->at == r->end || elements == 0) return 0;
    r->at++;
    n->nodes += 1;
    n->slots += elements + 1;
    return elements;
}

// The elements one field adds to its structure, 0 when the bytes are wrong.
static size_t read_field(reader *r, needs *n, int depth) {
    if (r->at == r->end) return 0;
    uint8_t k = *r->at++;
    if (k >= 1 && k <= 11) return 1;
    if (k == KIND_OPEN) return read_structure(r, n, depth + 1) != 0;
    if (k != KIND_ARRAY || r->end - r->at < 2 || depth >= MAX_DEPTH) return 0;
    size_t count = r->at[0] | (size_t)r->at[1] << 8;
    r->at += 2;
    size_t each = count == 0 ? 0 : read_field(r, n, depth + 1);
    return each == 0 || each > MAX_ELEMENTS / count ? 0 : count * each;
}

typedef struct { ffi_type *node, **slot; } builder;

// libffi's type of the kind at the reader, whose bytes are well formed.
static ffi_type *build(reader *r, builder *b) {
    uint8_t k = *r->at++;
    if (k != KIND_OPEN) return kajo_type(k);
    reader ahead = *r;
    needs none = { 0, 0 };
    size_t elements = read_structure(&ahead, &none, 1);
    ffi_type *t = b->node++, **slot = b->slot;
    b->slot += elements + 1;  // the last stays NULL, the list's end
    t->type = FFI_TYPE_STRUCT;
    t->elements = slot;
    while (*r->at != KIND_CLOSE) {
        size_t count = 1;
        while (*r->at == KIND_ARRAY) {
            count *= r->at[1] | (size_t)r->at[2] << 8;
            r->at += 3;
        }
        ffi_type *e = build(r, b);
        while (count-- > 0) *slot++ = e;
    }
    r->at++;
    return t;
}

// One whole value's kind (void only as a result); its structure counted.
static int read_value(reader *r, needs *n, int *structures, int is_result) {
    if (r->at == r->end) return 0;
    if (*r->at != KIND_OPEN) {
        uint8_t k = *r->at++;
        return k <= 11 && (k != 0 || is_result);
    }
    r->at++;
    *structures += 1;
    return read_structure(r, n, 1) != 0;
}

void *kajo_ffi_prepare(const uint8_t *kinds, size_t kinds_bytes, const uint8_t *result, size_t result_bytes,
                       const int64_t *sizes, size_t sizes_count) {
    needs n = { 0, 0 };
    int nargs = 0, structures = 0;
    reader in = { kinds, kinds + kinds_bytes }, out = { result, result + result_bytes };
    while (in.at < in.end) {
        if (nargs == KAJO_FFI_MAX_ARGS || !read_value(&in, &n, &structures, 0)) return NULL;
        nargs++;
    }
    if (!read_value(&out, &n, &structures, 1) || out.at != out.end || (size_t)structures != sizes_count) return NULL;
    kajo_signature *s = calloc(1, sizeof(kajo_signature) + n.nodes * sizeof(ffi_type) + n.slots * sizeof(ffi_type *));
    if (s == NULL) return NULL;
    builder b;
    b.node = (ffi_type *)(s + 1);
    b.slot = (ffi_type **)(b.node + n.nodes);
    in.at = kinds;
    out.at = result;
    for (int i = 0; i < nargs; i++) s->types[i] = build(&in, &b);
    ffi_type *r = build(&out, &b);
    if (ffi_prep_cif(&s->cif, FFI_DEFAULT_ABI, (unsigned)nargs, r, s->types) != FFI_OK) { free(s); return NULL; }
    // The size the VM packs each structure by is the size libffi passes, or
    // nothing is prepared: with a wrong one C reads a number as an address.
    size_t k = 0;
    for (int i = 0; i <= nargs; i++) {
        const ffi_type *t = i < nargs ? s->types[i] : r;
        if (t->type != FFI_TYPE_STRUCT) continue;
        if (t->size > KAJO_FFI_MAX_STRUCTURE || sizes[k] < 0 || (uint64_t)sizes[k] != t->size) { free(s); return NULL; }
        k++;
    }
    return s;
}

void kajo_ffi_release(void *signature) { free(signature); }

void kajo_ffi_call(void *signature, void *fn, void *result, void **args) {
    kajo_signature *s = signature;
    ffi_call(&s->cif, FFI_FN(fn), result, args);
}

// Calling C, part 4c (docs/modules/ffi-views-errno.md): a call of a binding
// marked <errno>. errno is set to 0 just before the function and read just
// after it, on this thread, with nothing between the function's return and
// the read but libffi's own epilogue (ffi_call_SYSV's stores of the result
// registers and, for a small composite result, one memcpy; neither sets
// errno). The VM's door, its locks and its frees all come after.
void kajo_ffi_call_errno(void *signature, void *fn, void *result, void **args, int32_t *err) {
    kajo_signature *s = signature;
    errno = 0;
    ffi_call(&s->cif, FFI_FN(fn), result, args);
    *err = errno;
}
