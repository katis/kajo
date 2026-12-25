// The facts, from this compiler: sizeof, _Alignof, offsetof, and the kind
// of each field's type.
#include "fields.h"
#include "include/facts.h"

#define INTEGER(t, x) (sizeof(t) == 1 ? 1 : sizeof(t) == 2 ? 3 : sizeof(t) == 4 ? 5 : 7) + (((t)-1) > (t)0)
#define KIND(e) _Generic((e), float: F32, double: F64, \
    char: INTEGER(char, 0), signed char: I8, unsigned char: U8, short: I16, unsigned short: U16, int: I32, unsigned: U32, \
    long: I64, unsigned long: U64, long long: I64, unsigned long long: U64, default: PTR)

#define BYTES(...) { __VA_ARGS__ }, sizeof((uint8_t[]){ __VA_ARGS__ })
#define V(f, k) { #f, offsetof(THIS, f), sizeof(((THIS *)0)->f), BYTES(k), k, KIND(((THIS *)0)->f) },
#define A(f, n, k) { #f, offsetof(THIS, f), sizeof(((THIS *)0)->f), BYTES(14, (n) & 255, (n) >> 8, k), k, KIND(((THIS *)0)->f[0]) },
#define N(f, ...) { #f, offsetof(THIS, f), sizeof(((THIS *)0)->f), BYTES(__VA_ARGS__), 0, 0 },
#define T(name, type, fields) \
    { typedef type THIS; static const field_fact f[] = { fields }; \
      out[n++] = (structure_fact){ #name, #type, sizeof(THIS), _Alignof(THIS), f, (int)(sizeof f / sizeof f[0]) }; }

const structure_fact *structure_facts(int *count) {
    static structure_fact out[32];
    int n = 0;
    EVERY(T)
    *count = n;
    return out;
}
