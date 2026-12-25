// Calling C, structures: the experiment, piece 2. What a C compiler says of
// twenty structures (24 on Apple's systems). Throwaway.
#ifndef LAYOUT_FACTS_H
#define LAYOUT_FACTS_H
#include <stddef.h>
#include <stdint.h>

typedef struct {
    const char *name;
    size_t offset, size;
    uint8_t kind[12];
    size_t kind_bytes;
    /// The kind the compiler gives the field's own type, or its elements'
    /// (0: a structure inside, checked by its own row).
    int said, compiler;
} field_fact;

typedef struct {
    const char *name, *spelled;
    size_t size, alignment;
    const field_fact *fields;
    int count;
} structure_fact;

const structure_fact *structure_facts(int *count);
#endif
