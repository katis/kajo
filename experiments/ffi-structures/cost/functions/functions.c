#include "include/cost_functions.h"
int64_t cost_s2(int64_t a, int32_t b) { return a + b; }
int64_t cost_s4i(int64_t a, int64_t b, int64_t c, int64_t d) { return a + b + c + d; }
int64_t cost_s4m(int64_t a, int32_t b, double c, double d) { return a + b + (int64_t)(c + d); }
int64_t cost_p2(cost_2 *s) { s->a++; s->b++; return s->a; }
int64_t cost_p4i(cost_4i *s) { s->a++; s->b++; s->c++; s->d++; return s->a; }
int64_t cost_p4m(cost_4m *s) { s->a++; s->b++; s->c += 1; s->d += 1; return s->a; }
int64_t cost_p20(cost_20 *s) {
    for (int k = 0; k < 8; k++) s->i[k]++;
    for (int k = 0; k < 6; k++) { s->j[k]++; s->x[k] += 1; }
    return s->i[0];
}
int64_t cost_v2(cost_2 s) { return s.a + s.b; }
int64_t cost_v4i(cost_4i s) { return s.a + s.b + s.c + s.d; }
int64_t cost_v4m(cost_4m s) { return s.a + s.b + (int64_t)(s.c + s.d); }
int64_t cost_v20(cost_20 s) {
    int64_t n = 0; double x = 0;
    for (int k = 0; k < 8; k++) n += s.i[k];
    for (int k = 0; k < 6; k++) { n += s.j[k]; x += s.x[k]; }
    return n + (int64_t)x;
}
cost_4i cost_r4i(int64_t a, int64_t b, int64_t c, int64_t d) { return (cost_4i){ a, b, c, d }; }
cost_4m cost_r4m(int64_t a, int32_t b, double c, double d) { return (cost_4m){ a, b, c, d }; }
