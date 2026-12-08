# Release with Cranelift, part 2: the lowering in the repository, a second producer beside the C generator

The owner, 2026-12-07, to decision 80's question 1: "go with cranelift for
release"; and to the brief's question on who builds part 2, against the
recommendation of a build agent: "you". Built by the main session the same
day from `docs/modules/cranelift-release.md` (part 2), whose "Part 2 as
built" section holds the tables. Starting commit 75fb9cb, final code commit
072d016. The core tier ran on 072d016: `failed=0`, 22 gates, 8939 s
(`~/kajo-scratch/cranelift-release/check/gates.log`).

## Not met and not verified, said first

- **Nothing ships.** The default producer is still the C generator. No
  app, no generated project and no release script uses the lowering.
- **The builder verified its own work.** The process has a build agent
  build and the main session verify; here one session did both, and no
  second reader has read `lower/src/lib.rs` (1733 lines). What checked it
  is its results against the C generator's, not a reading.
- **The speed is where part 1 left it.** Part 2 changes no code shape. On
  the Mac, from the golden gate's single runs, the lowering is 1.15 of the
  C producer's time with every method and 1.10 with the subset against
  the product's module; `st-closures` 1.42 and 1.51; `floats` level with
  the interpreter (1.02, 1.01). The device rule still reads "does not
  stand".
- ThreadSanitizer cannot see the lowering's code. What stands in its
  place: Cranelift's verifier on by default, the oracle, four broken
  variants, the random programs, the whole VM suite on the lowering by
  hand, the fuzz mode.
- The lowering's tests ran once under the loaded sanitizer, so no rate.
- x86-64 is refused, not built.
- The iPhone's matrix ran at "serious" throughout; one ring row of the
  stop-the-world oracle missed 32 frames of 1200 (1 to 6 in the two tiers
  before). The VM's code is unchanged and the shells load nothing of the
  lowering. Seen once, not repeated.
- Why the nine new tests cost each Linux VM piece three minutes and the
  Mac's sanitizer gate nothing was not looked for.

## What was built

- `lower/`: the crate `kajo-lower` with its lock file (45 crates) and a
  pinned toolchain (Rust 1.100.1). One entry, `kajo_lower_object`, from
  method facts as text to one object file; it refuses what it cannot read
  and answers a panic as a failure.
- `kajo aot --producer c|cranelift [--target <triple>]
  [--no-lower-verify]`. The lowering takes the subset rule; the other
  size levers are part 3's.
- `scripts/lower-build.sh`, the one place cargo is called.
- Tests: `LoweringTests` (seven: the oracle, four broken variants, the
  descriptor's layout, the refusals) and the random programs under the
  lowering as a test of every gate.
- Gates: the three native gates in four configurations (`product`,
  `full`, `lowered-subset`, `lowered`); the Linux gate with the library
  cross-built on the Mac and linked in the container; `lower/` a core
  directory in the tier tool; `new-check` asserts that no app binary
  holds a string of the crate; the kasm fuzzer's AOT mode lowers every
  image.

## What was measured

- **The oracle**: for each of twelve kernels, in the full and in the
  subset configuration, the lowering's module makes exactly the native
  sends the C producer's makes, with the interpreter's checksum and send
  count; at 8 workers too.
- **The kernel image**: 3554 of 3554 methods bound with every method;
  with the subset 1165 generated and 1583 bound, as the C producer's. The
  kernel's 271 tests and the tools' 332 pass under each producer.
- **The whole VM suite on the lowering's modules**, by hand: 527 and 219
  tests pass, no issue.
- **The broken variants** each fail their check with a value the variant
  defines (a send not counted, an operand lost at a poll, `17 // 5`
  answering 1, 40 answering 27).
- **Size**: the kernel image's object 14.95 MB with every method (the C
  files' objects 18.06) and 5.87 MB with the subset (4.35).
- **Cranelift's verifier is 39 percent of the lowering's time** (5.42 s
  against 3.33 s for the kernel image, three runs each). It was on in
  every number of decisions 78 to 80. Without it a method takes 0.94 ms,
  not 1.52.
- **The tier**: 746 tests plain and under the loaded sanitizer with 0
  reports; the aligned A/B's 1-worker rows 0.997 to 1.004 with
  instructions at 1.000; each of `arc-check`'s 157 symbols at the
  instruction count of the last core tier; both matrices 159 rows with no
  failed launch, no wrong checksum, no fallback; no margin THIN or PAST.
  The tier is about 14 minutes longer than the last (8939 against
  8116 s).

## Decided by the main session, reversible

- **The lowering is a dynamic library loaded when asked, not linked by
  the package** (the brief said linked). Linking it would have made 62
  call sites of `swift build`, `swift test` and `swift run` in 19 scripts
  need cargo first. Loaded at run time, no build of the package changes
  and no binary holds the crate.
- **The method facts cross as text with a version line**, not a byte
  block: 1 percent of the lowering's time.
- **The toolchain is pinned** (`lower/rust-toolchain.toml`), the brief's
  question 3 built as recommended. rustup fetches that version on a
  machine that lacks it.
- **The verifier stays on by default.**
- **The random programs run under the lowering in every test gate**, not
  only behind a switch.

## Corrected

Decision 80 and `experiments/cranelift-device/RESULTS.md` call
`st:closures` "an iPhone result". It is not: the Mac shows 1.39 to 1.51 of
the C producer's time on the same kernel. The first experiment's Mac rows
did not hold the Smalltalk kernels, so nothing had measured it there. It
is the iPad that does not show it.

## Found, and not this record's

- With the subset the lowering's module for the kernel image is 1.35
  times the C producer's, so part 3 starts from there.
- The main session's two slips in its own commands: a zsh modifier in a
  gate script (`$config:st-…`), which the gate's first run caught, and a
  ten-minute limit on the tier run, stopped and restarted.
- `git add -A` with paths was typed once; it staged only the intended
  files. The rule is to add by name.

## Open questions

1. Is part 1's device rule the bar for part 5, the removal of the C
   generator (decision 80's question 2)? Recommended: yes. The rule is
   read again on both devices after part 3, and "stands" is required.
2. What is briefed next: the Release module's part 3 (the slow paths and
   the product's size levers in the lowering, with `floats` and
   `st-closures` as its two named costs), or the tier's core module with
   its model? Recommended: part 3. It is what moves the device verdict,
   and it is measured by a rule that exists.
3. Does a read-only reviewer read `lower/src/lib.rs` before part 3 builds
   on it? Recommended: yes. Nobody but its author has read it.
4. Who builds part 3: a build agent, as the process has it, or the main
   session again? Recommended: a build agent, with the main session
   verifying. Part 2 showed the main session can build a part in a day;
   it also showed that nobody then verifies the builder.

## The owner's answers

2026-12-07, after question 2 was explained: "go with recommended for all
for now".

1. Part 1's device rule is the bar for part 5: the C generator is not
   removed until the rule reads "stands" on both devices after part 3.
2. The Release module's part 3 is briefed next, before the tier's core
   module.
3. A read-only reviewer reads `lower/src/lib.rs` before part 3 builds on
   it.
4. A build agent builds part 3 and the main session verifies it.

2026-12-08, answer 1 replaced (decision 82's answers): "just remove the
old code generator, and we can work on the iPhone speed when the other
work is done." The device rule is no longer the bar for part 5.
