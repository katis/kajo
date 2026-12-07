# Cranelift's code on the devices: results (the Release module's part 1)

2026-12-07, the main session. The brief and the rule are
`docs/modules/cranelift-release.md`, copied with their time (15:30:33) and
committed (9e539f1) before a row ran. iPhone 13 Pro and iPad Pro 12.9 (3rd
generation), the iOS shell built from a scratch copy of the tree at 9e539f1
with `device.diff`; nothing under `Sources/` or `apps/` is committed. Raw
rows are in `~/kajo-scratch/cranelift-device/runs/`.

## The answer

By the rule, the speed clause reads **"does not stand" on both devices**.
Cranelift's code is correct on both, and close to clang's on most kernels,
but it is slower than the interpreter on `floats` on both devices (and on
`walk` on the iPhone), and one kernel on the iPhone is 1.34 times clang's.

| | iPhone 13 Pro, block 1 | iPhone, block 2 | iPad Pro |
|---|---|---|---|
| K over C, geometric mean of 12 kernels | 1.105 | 1.118 | 1.044 |
| K over P (what ships today) | 1.067 | 1.078 | 1.023 |
| C against itself, range | 0.977 to 1.018 | 0.966 to 1.047 | 0.996 to 1.009 |
| Largest K over C | `st:closures` 1.339 | `st:closures` 1.370 | `floats` 1.176 |
| K slower than I by more than the spread | `walk` 1.055, `floats` 1.081 | `walk` 1.044, `floats` 1.083 | `floats` 1.088 |
| The rule's clause 2 | does not stand | does not stand | does not stand |

I is interpreted, P the product's module (`kajo aot`'s defaults), C `kajo
aot --full` with Xcode's clang at `-O2`, K the Cranelift lowering.

## Clause 1: correct

Every K row on both devices has `ok=1`, the send count of its interpreted
row and `native=loaded`: 36 rows a block, three blocks, and the follow-up
rows. Cranelift's object needs an iOS target (`--target
arm64-apple-ios18.0`); with the Mac's, Xcode's linker refuses it. The
dylibs are signed by the build as the others are. No launch failed.

## Clause 2: speed

Medians of three runs, `ms`, 1 worker, one kernel a launch, the five arms'
order rotated each run (`rows.sh`, `table.py`).

iPhone 13 Pro, block 1 (`runs/iphone-1.txt`):

| Kernel | I | P | C | K | K/C | K/I | K/P |
|---|---|---|---|---|---|---|---|
| arith | 2024.6 | 209.9 | 212.7 | 257.2 | 1.209 | 0.127 | 1.225 |
| fib | 1653.1 | 582.8 | 496.2 | 504.3 | 1.016 | 0.305 | 0.865 |
| sends | 2584.7 | 1282.4 | 1293.4 | 1271.1 | 0.983 | 0.492 | 0.991 |
| alloc | 3615.6 | 2788.3 | 2763.1 | 2744.9 | 0.993 | 0.759 | 0.984 |
| ivars | 2120.9 | 495.9 | 490.3 | 541.1 | 1.104 | 0.255 | 1.091 |
| walk | 3812.8 | 4105.7 | 3741.6 | 4021.8 | 1.075 | 1.055 | 0.980 |
| storeheavy | 2454.3 | 718.2 | 718.8 | 891.7 | 1.241 | 0.363 | 1.242 |
| closures | 4030.3 | 2308.7 | 1982.1 | 2103.1 | 1.061 | 0.522 | 0.911 |
| floats | 2214.7 | 1980.1 | 1985.3 | 2393.2 | 1.205 | 1.081 | 1.209 |
| st:sends | 1628.4 | 383.8 | 368.0 | 369.3 | 1.004 | 0.227 | 0.962 |
| st:ivars | 2106.8 | 493.9 | 499.8 | 545.3 | 1.091 | 0.259 | 1.104 |
| st:closures | 4017.1 | 1740.0 | 1755.0 | 2350.2 | 1.339 | 0.585 | 1.351 |

iPad Pro (`runs/ipad-1.txt`):

| Kernel | I | P | C | K | K/C | K/I | K/P |
|---|---|---|---|---|---|---|---|
| arith | 2522.7 | 329.0 | 325.1 | 356.3 | 1.096 | 0.141 | 1.083 |
| fib | 2510.1 | 783.6 | 703.0 | 683.9 | 0.973 | 0.272 | 0.873 |
| sends | 3362.4 | 1803.2 | 1717.7 | 1687.1 | 0.982 | 0.502 | 0.936 |
| alloc | 5425.3 | 3624.5 | 3545.3 | 3538.6 | 0.998 | 0.652 | 0.976 |
| ivars | 2500.9 | 653.5 | 659.9 | 702.7 | 1.065 | 0.281 | 1.075 |
| walk | 5427.7 | 5023.8 | 4898.0 | 4874.4 | 0.995 | 0.898 | 0.970 |
| storeheavy | 2864.6 | 1520.9 | 1518.2 | 1702.2 | 1.121 | 0.594 | 1.119 |
| closures | 6092.8 | 2636.1 | 2624.5 | 2740.5 | 1.044 | 0.450 | 1.040 |
| floats | 2539.0 | 2352.3 | 2349.4 | 2762.6 | 1.176 | 1.088 | 1.174 |
| st:sends | 1910.2 | 556.0 | 546.6 | 533.7 | 0.976 | 0.279 | 0.960 |
| st:ivars | 2494.8 | 657.8 | 655.7 | 696.9 | 1.063 | 0.279 | 1.059 |
| st:closures | 6216.5 | 2710.1 | 2705.1 | 2857.9 | 1.056 | 0.460 | 1.055 |

What the rows say beside the verdict:

- Nine of twelve kernels are within 0.97 to 1.12 of clang on both devices,
  and Cranelift's code is faster than the product's module on five or six
  of them (`fib` 0.87).
- `floats` is the kernel that decides. Every one of its operations is the
  VM's special send, so native code gains little there in any form: clang's
  module is 0.88 to 0.93 of the interpreter. Cranelift's shape pays more
  for each of those calls (the operands flushed, a shared function, the
  continuation re-entered), and lands 8 to 9 percent above the
  interpreter.
- `walk` on the iPhone: today's product module is itself slower than the
  interpreter there (P over I 1.077), and K is 1.055.
- `st:closures` is an iPhone result: 1.34 there and 1.06 on the iPad, at
  1.16 times clang's instructions on the phone but 1.45 times its cycles.

## Clause 3: thermal

The iPad stayed at nominal for all 180 rows. The iPhone went from nominal
to fair to serious over its three runs (12 or 13 rows of each arm at
serious in block 1), so the block was run once more after a wait of 9
minutes to a nominal launch (`runs/iphone-cooling.txt`); it reached
serious sooner (24 rows of each arm). The rotation gave every arm the same
states, the two blocks agree (1.105 and 1.118), and within one state the
ratios are the medians' (`st:closures` 1.38, 1.34 and 1.34 at fair, fair
and serious).

## Clause 4: against what ships, and size

K over P is 1.07 to 1.08 on the iPhone and 1.02 on the iPad. Text bytes in
the bundle (`runs/text-size.txt`):

| Module | P | C | K |
|---|---|---|---|
| `fib` | 26 KB | 59 KB | 58 KB |
| `st-sends` (a whole kernel image) | 2.30 MB | 13.92 MB | 11.80 MB |

Cranelift's module is 0.85 of clang's at the same configuration and 5.1
times the product's, whose subset and size levers the lowering does not
have.

## After the rows: one more arm

Added after the tables above were read; no part of the verdict. K2 makes a
hot function after every special send and every instruction the VM runs
(`KAJO_LOWER_HOT=special,exec`), to see whether code that continues in the
cold function after a slow path is the cost (`rows-after.sh`,
`runs/ipad-after.txt`, `iphone-after.txt`).

| Kernel | iPhone K/C | iPhone K2/C | iPad K/C | iPad K2/C |
|---|---|---|---|---|
| st:closures | 1.367 | 1.121 | 1.057 | 1.047 |
| floats | 1.197 | 1.174 | 1.174 | 1.147 |
| walk | 1.063 | 1.079 | 0.991 | 1.154 |
| storeheavy | 1.228 | 1.235 | 1.119 | 1.119 |
| closures | 1.084 | 1.089 | 1.046 | 1.047 |
| st:ivars | 1.100 | 1.102 | 1.059 | 1.050 |

- It explains `st:closures` on the iPhone: 1.37 to 1.12, the cycles from
  1.44 to 1.12 of clang's at the same instructions. The cold function's
  entry is a jump through a table, and the phone's core pays for it where
  the iPad's does not.
- It does not help `floats` (3 percent) and it makes `walk` worse on the
  iPad (0.99 to 1.15; one block, not explained). The iPad's twelve kernels
  go from 1.042 to 1.054.
- It costs size: 13.90 MB against 11.80 for a kernel image.

So the continuation is one cost, on one device, and not the cost on
`floats`.

## The Linux gate's container (decision 79's answer 2)

Tried, and it works. The Rust library cross-built on the Mac
(`rustup target add aarch64-unknown-linux-gnu`, a download; `cargo build
--lib --target ...` needs no linker) and mounted into the gate's own image
with no network: `kajo` builds with it in 43 s and runs `fib`,
`storeheavy`, `closures` and `floats` at 1 worker and `alloc` at 8 with
code compiled in the process, every checksum and send count the
interpreter's (`runs/linux-trial.txt`; `fib` 421 ms against 1377). The
manifest needs six more libraries on Linux (`gcc_s`, `util`, `rt`,
`pthread`, `m`, `dl`). `kajo` there is 22.2 MB, not compared with a build
without the library. The second experiment's crate got `cfg` lines so that
its macOS memory provider is left out on Linux; its Mac output is byte for
byte unchanged.

## Not done, not verified

- No 8-worker row on a device, no scenario matrix, no Sample app.
- The devices ran at the same time, each on its own hardware; the mini
  only launched.
- `walk` under K2 on the iPad is one block.
- Why the iPhone's core pays for the table jump and the iPad's does not
  is a reading of cycles against instructions, not a counter of
  mispredicted branches.
- The product's subset and size levers do not exist in the lowering, so K
  is compared at `--full` and its size is `--full`'s.
- ThreadSanitizer cannot see this code on any platform.
- The devices are left with the experiment's shell installed; the next
  device run from the repository builds its own.

## Files

`lower/` (the lowering with a named target: `kajo-cranelift-lower-target
<dump> <out.o> --target <triple>`, over the second experiment's crate),
`device.diff` (the uncommitted patch: the dump, `native=<name>` in the
shells, three more modules a kernel in `build-images.sh`), `rows.sh`,
`table.py`, `rows-after.sh`, `table-after.py`. In
`~/kajo-scratch/cranelift-device/`: `rule-brief.md` and `rule-time.txt`,
`runs/` (every raw row and table, the builds' lines, the cooling log, the
text sizes, the Linux trial).
