loop: base interpret=0x000000010003ad80 mod64=0, head interpret=0x000000010003d360 mod64=32 **THE LOOP'S PLACES DIFFER: a row that differs at equal instructions is read against a control (the base built twice, or the base with its code moved)**

| kernel | workers | base ms | head ms | ratio | base cycles/send | head cycles/send | cycles ratio | instructions ratio | checksums |
|---|--:|--:|--:|--:|--:|--:|--:|--:|---|
| alloc | 1 | 2832.1 (2830-2834) | 2854.7 (2850-2859) | **1.008** | 75.4 | 75.9 | 1.007 | 1.000 | same |
| fib | 1 | 1000.0 (1000-1000) | 990.0 (990-990) | **0.990** | 30.0 | 29.7 | 0.990 | 1.000 | same |
