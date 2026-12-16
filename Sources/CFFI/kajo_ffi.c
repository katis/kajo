// Calling C, part 1 (docs/modules/ffi-call.md): the three functions over
// libffi that KajoForeign calls. Kajo's own code, not libffi's.
#include <stdlib.h>
#include "kajo_ffi.h"
#include "ffi.h"

typedef struct {
    ffi_cif cif;
    ffi_type *types[KAJO_FFI_MAX_ARGS];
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

void *kajo_ffi_prepare(int nargs, const uint8_t *kinds, uint8_t result) {
    if (nargs < 0 || nargs > KAJO_FFI_MAX_ARGS) return NULL;
    ffi_type *r = kajo_type(result);
    if (r == NULL) return NULL;
    kajo_signature *s = calloc(1, sizeof(kajo_signature));
    if (s == NULL) return NULL;
    for (int i = 0; i < nargs; i++) {
        ffi_type *t = kajo_type(kinds[i]);
        if (t == NULL || t == &ffi_type_void) { free(s); return NULL; }
        s->types[i] = t;
    }
    if (ffi_prep_cif(&s->cif, FFI_DEFAULT_ABI, (unsigned)nargs, r, s->types) != FFI_OK) { free(s); return NULL; }
    return s;
}

void kajo_ffi_release(void *signature) { free(signature); }

void kajo_ffi_call(void *signature, void *fn, void *result, void **args) {
    kajo_signature *s = signature;
    ffi_call(&s->cif, FFI_FN(fn), result, args);
}
