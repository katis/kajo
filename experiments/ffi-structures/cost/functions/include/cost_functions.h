// Calling C, structures: the experiment, piece 3: the C functions, each as
// little as it can be. Throwaway.
#ifndef COST_FUNCTIONS_H
#define COST_FUNCTIONS_H
#include <stdint.h>
typedef struct { int64_t a; int32_t b; } cost_2;                 // timeval's fields
typedef struct { int64_t a, b, c, d; } cost_4i;
typedef struct { int64_t a; int32_t b; double c, d; } cost_4m;
typedef struct { int64_t i[8]; int32_t j[6]; double x[6]; } cost_20;  // told as 20 fields

int64_t cost_s2(int64_t a, int32_t b);
int64_t cost_s4i(int64_t a, int64_t b, int64_t c, int64_t d);
int64_t cost_s4m(int64_t a, int32_t b, double c, double d);
// By pointer: every field is changed (one more), so nothing can be skipped.
int64_t cost_p2(cost_2 *s);
int64_t cost_p4i(cost_4i *s);
int64_t cost_p4m(cost_4m *s);
int64_t cost_p20(cost_20 *s);
// By value.
int64_t cost_v2(cost_2 s);
int64_t cost_v4i(cost_4i s);
int64_t cost_v4m(cost_4m s);
int64_t cost_v20(cost_20 s);
// A structure as the result, of four scalars.
cost_4i cost_r4i(int64_t a, int64_t b, int64_t c, int64_t d);
cost_4m cost_r4m(int64_t a, int32_t b, double c, double d);
#endif
