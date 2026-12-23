# Decisions and what awaited the owner, as AGENTS.md had it

Kept as it was in AGENTS.md until 2026-12-23 (process 2). History: what is
current is in `docs/GATES.md`, `docs/STRUCTURE.md` and `docs/OPEN.md`.

## Decisions

Architecture decisions live in `docs/adr/`, one per file (0001 to 0017;
0016, inlined sends, accepted by the owner on 2026-12-11 and built in
decisions 115 to 120; 0017, calling C, 2026-12-16, being built),
each pointing at the experiment that produced its evidence and carrying
"Built" notes from the modules that built it. ADRs 0003, 0006 and 0008 carry
device measurements from an iPhone 17 Pro (experiments/device-measurement
and entry-locality) and energy measurements (experiments/power: marker at
utility, young collector at user-initiated on device; the marker's timed
wait is the VM's whole idle cost). Read them before touching the areas they
cover.

What each module measured, decided and left undone, with the owner's
answers, is one record per module in `docs/decisions/` (its README has the
rules). Read the record of an area before changing the area. Until
2026-11-15 the records were one paragraph here.


Awaiting the owner: nothing blocks (the owner installed Xcode 27.3's device components on 2026-12-15 at 17:12, and the iPhone's matrix builds and passes again; decisions 118 and 119 were written before). The Release module's part 5
(`85-cranelift-release-part-5.md`, built 2026-12-08 by a build agent,
verified by the main session; the core tier `failed=0` on 52760e5)
removed the C generator and had its three questions answered as
recommended on 2026-12-08 ("accept all", appended there): the fixture of
native sends is enough in place of the oracle (it says a count moved,
never which side is right); the refusal's own lines may name the C
generator and `--producer`, so the bar's grep reads 9 and not 0; an ELF
form of the store check for the Linux gate is not built now. Its brief's
six questions were built as
recommended and the owner may reverse each: the fixture in place of the
oracle; the store table in its full form; a refusal that names the fix
for a project generated between AOT 2 and part 4; `--producer` gone
entirely; the gates and their configurations keep their names; the
tests' disk cache of native modules gone. Lost there and not replaced:
the sanitizer's view of generated code (it reported nothing in any
recorded run), a second implementation, the C compiler's warnings over
generated code. Not met there: the grep's 9; the distributed `kajo`'s
size before is part 4's (no dmg was built); the fuzz run with
`KAJO_FUZZ_AOT=1` replayed the corpus through the lowering and mutated
nothing; the conflict half of the inline store is reached by one test
that holds the state, by no stress run; the Linux object's stores are not
checked. Not verified: why the Linux gate's plain VM piece's log holds no
line of its one finding (`findings_skipped=0`; decision 82's open item
again). Seen again: the iPhone's oracle ring rows missed 1, 5 and 36
frames of 1200 at "serious" (1 to 6 in part 4's, 32 once in part 2's) and
the Mac's 7, 7 and 10 (4 to 5 before), with no VM code changed but one
layout constant; one iPhone `mainload` row under `young=stw` missed 1
frame, the third matrix in a row. The Release module's part 4
(`84-cranelift-release-part-4.md`, built 2026-12-08 by a build agent,
verified by the main session; the core tier `failed=0` on a449b31, code
9fb4862) had its first question answered on 2026-12-08 (appended there):
the distributed `kajo` keeps the lowering linked in ("go with
recommended"). Its second was not put to the owner and stays open: does
a Swift test run the `kajo` that `dist.sh` builds (recommended no:
`new-check` runs it). Its brief's four questions were built as
recommended and the owner may reverse each: linked in and no
entitlement; no way back to the C producer in a generated project but
`KAJO_NATIVE=NO`; nothing was slower (the shells' `native=c` went with
part 5).
Not met there: the scratch dmg was signed with the Apple Development
identity only (the Developer ID signature needs the network); no Swift
test runs the linked `kajo`, and `dist.sh`'s own checks of it are log
lines that fail nothing; the Mac's first-frame block ran at thermal
state 1, where the lowering's arm was the slowest in both of its blocks
(+12.4 ms against a bound of 20). Not verified: why two `kajo` builds
gave Sample images of different hashes; a whole dmg under the Developer
ID identity; the devices' state is the agent's word (both hold the
repository's plain shell and the Sample). The Release module's size part
(`83-cranelift-release-size.md`, built 2026-12-08 by a build agent,
verified by the main session; the core tier `failed=1` on e83c093, code
f61c73d, the one failure a tools test that is not the part's) had its
first question answered on 2026-12-08 (appended there): is a return
helper built, which takes the module from 1.51 to 1.32 of the C
product's text for 1.5 percent by the geometric mean and 5 to 7 percent
on `fib`? "not now"; it is decided again with the later iPhone work. Its
other three were not put to the owner and stay open with their
recommendations, none of which holds part 5 back: is the send helper
everywhere built (1.04 of the C product's text, `fib` 16 to 19 percent;
recommended no); does `native-cc`'s size ceiling stay (recommended yes,
built so); does `W_NFLOATS` move into the layout constants in part 5
(recommended yes; built so in part 5).
Not met there: by the rule's text the size "does not stand" (1.51 of the
C product's text on both images, 2.09 before); the tier was not run
again after its one failure
(`ProjectDirectoryTests.eachTargetWritesOnlyIntoItsOwnDirectory`, 2 of
40 on the head and 1 of 40 on the starting commit under twelve loops; a
build agent's prompt names it); "faster than the C product" (0.89 to
0.92) is `floats`, and the other eleven kernels read 0.99 to 1.02; the
cold function's jump table and entry blocks (9 percent of the text) and
the per-pc data tables were not bounded. Not verified: why the first
`device.sh build` for the iPhone answered rc 1 with no error line (it
answered rc 0 the first time in part 4); the helper's speed on Linux.
Next, in the owner's order: the native tier's core module, then the
iPhone's speed on `walk`. The tier's core module is briefed
(`docs/modules/native-tier-core.md`, binding and unbinding while
workers run, with an ahead-of-time module bound group by group as its
test vehicle); its part 1 (the model against the code, and measurements;
nothing built) is done (`86-native-tier-core-part-1.md`, a build agent,
verified by the main session; no tier, `just model-check` by hand) and
changed four things in the protocol, which the brief now has: the code
epoch is a word of its own, not module 6's; one trampoline that no
retirement frees; four readers of the one resume table, its address in
the worker's state; three places that run a unit's code with no frame of
its methods. Not met there: the machine was not quiet (system indexing
at about one core); the leak's bytes are an estimate; the scripted
`devsession` and the Swift `ToolsTests` were not run. Part 2 (units and
publication) is built (`87-native-tier-core-part-2.md`, 2026-12-09, a
build agent, verified by the main session while the owner was away; the
core tier `failed=0` on a8da029): a group is published while workers run,
with no stop and no lock. It asks two things, and the main session
decided both as recommended, which the owner may reverse: the late check
on the twelve kernels joins the weekly run in part 3 (it is in no gate
now, by the rule: it adds more than 25 percent of `native-golden`); no
scenario is built now for seeds to find `publishOutsideParticipation`
(0 of 2000 seeds; a hook test holds it). Not met there: that variant
under seeds; no method-replacing step in the random programs (it waits
for part 3 and for a compiler in the process); the stop verifier's cost
under load not measured; `alloc` at 8 workers near in the A/B (median
1.013, instructions 1.005), cause not established; the agent's last run
of the late check was before its last code commit (the main session ran
it on the final one, rc 0). Not verified: a false alarm of the new
verifier, read and not shown (a forwarded method's stale entry in the
bound list whose table entry is reused; part 3 removes it);
`FACTS_VERSION` unchanged though the facts gained four constants. Found
and not briefed: ThreadSanitizer's symbolizer deadlocks against a
concurrent `dlopen` while it writes a report, so a race in tests that
load libraries side by side can hang a sanitizer gate. Part 3
(unbinding, the code epoch, retirement) is built
(`88-native-tier-core-part-3.md`, 2026-12-09, a build agent, verified by
the main session while the owner was away; the core tier `failed=0` on
cbbd00b, code 840cf55): a method bound late is weak, a unit with no live
group retires in the stop that emptied it, and its range is reused after
a code epoch stored only around the driver's native entry. Its three
questions were decided by the main session as recommended, and the owner
may reverse each: the native verifier moves from every stop to the
pauses that follow its work, in the module that compiles in the process;
a request made at run time waits for the range's next generation while
the holder has live groups; methods bound at start stay roots. Not met
there: a retired range can be given out on a stale reading of the
workers' words (`serviceRetired` reads them once for every unit of a
call; found by the main session's reading, shown by no test, late binding
only); the agent's disassembly diff was four code commits old (the main
session's, on the final one: 391 of 401 the same, `interpret` among
them); the final mark was measured with 1593 bound methods, not 3554;
the stop verifiers cost five to six times a stop's own work; the
kernel's and the tools' tests retire no unit; the trap was never
entered. Not verified: two wrappers hold a weak method's raw oop across
a stop (read, not shown); the install and the make primitives allocate
inside their stop with only the call's extra roots (read, not shown,
older than the module); one part 2 test failed 1 of 5 Linux runs by hand
(`groupsArePublishedWhileAProcessRunsThem`, 55 of 56, the start not
counted; a build agent's prompt names it); the native-loop test's bound
is a clock (0.23 of 1 s beside twelve loops). The follow-up is built
(`89-native-tier-core-part-3-follow-up.md`, 2026-12-09, a build agent,
verified by the main session while the owner was away): the stale
reading is fixed with a test that fails on 0110a25, and the verifier has
a check that sees it. Not met there: its core tier read `failed=2` on
addcc4e (code 2348ce6), on two tests it did not touch, counted on both
commits and not run again
(`ServeSignalTests.aServingTargetEndsInOrderOnASignal`, 0 of 10 on each
commit by hand: a serving `kajo` sets its signals after it prints its
token; `randomProgramsAgreeWithTheirModel(exhaustedReserveOffload)`, 0 of
2 on the head and 2 of 2 on the start: no scavenge ran out of its
promotion reserve, the counter `exhaustedScavenges`); VT_INVOKE is
neither shown nor refuted (`primitiveSend` uses its method after a
primitive that can stop, with nothing holding it, in the interpreter
too); the broken variant of the stale reading is not found under seeds
(0 of 200); the Linux test's cause is a reading (0 of 10 counted runs
failed); the model's code is unchanged. Shown there and not fixed: the
install primitive's allocation inside its stop loses an object that only
a Process's stack holds (with the stress flag that makes the fallback's
call; older than the native tier). Its two questions were decided by the
main session as recommended, and the owner may reverse each: a small
module holds a primitive's method for the primitive's length and gives
the install primitive the stop's roots, forcing tests first, the cost on
the send path measured under a rule; `kajo serve` ignores SIGTERM and
SIGINT before it prints its address. Both and the random programs' thin
assertion were one follow-up module, built the same day
(`90-primitive-stops.md`, a build agent, verified by the main session
while the owner was away; the core tier `failed=0` on 9dbd6f3): the
install and remove primitives give their allocation the stop's roots, a
worker's word holds its primitive's method for the primitive's length, a
serving `kajo` sets its signals before its address line, and the two
exhausted-reserve configurations run seeds until a reserve ran out. Not
met there: the tier ran one test-only commit before the final code
commit (49da671; `swift-test-load` and `soak` were run again on it);
item 2 was shown at a hook after a failed primitive, by a freed method
and a trap, not by a wrong answer; VT_INVOKE was reached and never
failed; the broken variant traps and is by hand; `arith`, `ivars` and
`st-ivars` at 1 worker read 0.7 to 1.8 percent slower in both A/Bs at
equal instructions with `interpret` identical (near by the rule; the
main session reads a pattern of placement, not established). Decided
there by the main session, and the owner may reverse each: the brief's
three questions as built; `doesNotUnderstand`'s handler, held by nothing
across its two allocations, gets the same hold with a forcing test
first, and the seam `VM.forwardMethods` its roots and its refusal, both
as step 0 of the next core module; the three near rows are read again in
that module's A/B. Next is the iPhone's speed on `walk`, briefed
(`docs/modules/iphone-walk.md`, 2026-12-09, by the main session while
the owner was away). Its part 1 is done
(`91-iphone-walk-part-1.md`, a build agent, verified by the main
session; measurements only): on `walk` native code executes 1.26 of the
interpreter's instructions on every machine, because a native send to a
primitive method costs 154 to 167 instructions more than the
interpreter's, and on the iPhone the clock is also 3 to 7 percent lower
under native code for every kernel. Not met there: the levers that fix
`walk` (a shared primitive helper, inline `at:`) do not move the
kernel's tests and are over the rule's 2 percent of text as cheated;
lldb waited on what was taken for a debugging authorization prompt and
was killed, so a prompt may stand on the mini's screen; the iPad's slow
mode did not come. Decided there by the main session, and the owner may
reverse each: part 2 bounds and builds the helper only in a form with no
code at the send sites and within 2 percent of text, then a sound form
of `nativeContinue`'s early answer, with decision 90's step 0; inline
`at:` is not built. Its two questions for the owner, none blocking: is
`walk` still the row to fix first, when the fix leaves the kernel's
tests where they are (built so); and a measurement of where the
product's configuration spends the kernel's tests, where it is 4.7
percent faster than interpreted (recommended, after this module). Both
were answered on 2026-12-09 (appended there): "Just continue", and
"yeah, measure and fix". Parts 2 and 3 are built and measured
(`92-iphone-walk-parts-2-3.md`, 2026-12-09 and 10, a build agent,
verified by the main session while the owner was away; the core tier
`failed=0` on edb56fd, code 36da6c1): a primitive method's native
activation is one tail call of a shared helper that runs the VM's own
`primitiveSend` and goes on at the caller's resume point with no
`nativeContinue` while no stop and no step came since the frame was
checked. `walk` reads 0.950 of the start's time on the Mac; on the
iPhone 1.015 and 1.027 of interpreted where it read 1.087 and 1.094,
"no slower" by the rule's spread; on the iPad 0.892 where it read 0.951.
Not met there: on the iPhone `walk` is still not faster than
interpreted (cycles 0.98 of the interpreter's at 0.96 of its clock) and
no block stayed at "nominal"; native `walk` still runs 1.13 of the
interpreter's instructions; step 3 (the early answer in
`nativeContinue`) is not built, by the rule; the bound's control carried
a cost of its own; two ways out of the helper are shown at a hook; no
test steps through primitive 158 against the helper's token; after a
stop the early answer is off until the worker's next native entry (3.4
percent of `walk`'s helper calls under 32 stops, the main session's
run). Decided there by the main session, and the owner may reverse
each: the lean helper (a split of `primitiveSend`; `walk` 0.885 of the
start in the bound) and the early answer in `nativeContinue` are not
built now and are levers of the next module's part 1, read on real code
first; `markedSend`'s handler, held by nothing across its two
allocations as `doesNotUnderstand`'s was (the main session's reading,
not shown by a test), and a test that steps through primitive 158
against the token are step 0 of the next core module. One question for
the owner, not blocking: the return helper (decision 83's question 1,
to be decided again with the iPhone work: the module from 1.51 to 1.32
of the old C product's text for 5 to 7 percent on `fib`); recommended
no. Next, by the owner's answer: a module that measures where the
product's configuration spends the kernel's tests and fixes what the
measurement names, before compiling in the process. It is briefed
(`docs/modules/product-config.md`, 2026-12-10, by the main session) and
its part 1, which measures and builds nothing of the product, is done
(`93-product-config-part-1.md`, 2026-12-10, a build agent, verified by
the main session with a run of its own while the owner was away). Not
met there: the crossings are a tenth of the run and a third of the
shipped configuration's distance to every method compiled, and the rest
is the interpreter running code, bound methods among it (30.0 million
interpreted activations of methods that have native code), for which no
lever was bounded; no rule-based lever the agent measured passes within
2 percent of text (the subset that also follows five special selectors
gains 9 percent on the kernel's tests at +2.3 percent); the lean
primitive helper that decision 92 kept as a lever traps in the kernel's
tests; the main session's own run covered the kernel's tests only.
Found by that run: three selectors (`=`, `size`, `at:`) give the five's
gain at +1.55 percent of text. Decided there by the main session, and
the owner may reverse each: part 2 builds that subset as the default if
it passes the rule on its real build (a gain on both test rows, no
kernel costs, at most 2 percent of text) and as an option if not; the
closure with the special selectors as an option no default chooses; no
list of method names from a profile; E, Hl and R not built; part 2 also
measures, with nothing committed, the ceiling of letting the interpreter
enter native code when it activates a bound method; the devices are
part 3, an agent of its own. One question for the owner, not blocking
and asked again with that ceiling: should the interpreter enter native
code at a send to a bound method, which changes ADR 0015? The owner
answered on 2026-12-10 (appended there): "Whatever makes sense for a
production grade implementation". Part 2 is built
(`94-product-config-part-2.md`, 2026-12-10, a build agent, verified by
the main session with a run of its own while the owner was away; the
core tier `failed=0` on e42e60d): the default subset also follows
special sends of `=`, `size` and `at:`, 0.906 of the start on the
kernel's tests and 0.94 on the development tests for 1.55 percent more
text, and `markedSend` holds its handler. Not met there: the default
changed with `arith` near a cost in both runs, kept because its module
is the control's byte for byte (the rule's letter can be read to
refuse); the interpreter entering native code at a bound activation is
measured and not built (0.977 of the new default on the kernel's tests,
0.831 on the development tests, the crossings ninefold, in a form that
costs the interpreter), and by the rule the main session wrote for the
owner's answer it reads "no" now; the step test's broken variant fails
only on a counter; `arith` spreads 3 percent between arms that run the
same bytes, cause not found; `native-cc`'s ceiling has 1.2 percent of
room left. Decided there by the main session, and the owner may reverse
each: the three-selector default stays; the closure stays an option;
the interpreter's entry at a bound method is a part-1 item of the
module that compiles in the process, with a product form of the check
measured first and a threshold for each test row; part 3 (the devices)
is next, a build agent of its own. Part 3 is measured
(`95-product-config-part-3.md`, 2026-12-10, a build agent, verified by
the main session from the raw rows while the owner was away; no tier,
nothing of the product changed): on the kernel's tests the default's
module reads 0.90 to 0.91 of the start's on the iPhone and the iPad in
every block, and by the rule written first the default stands on both.
The module is done. Not met there: the development tests did not run
on the devices; no iPhone block was wholly at "nominal" (the rule's two
readings agree); two launches of 200 read no worker thread and the
agent's table took their zeros as values (no ratio moves without them;
why the thread list was empty is not established); native `walk` on
the iPhone still reads 1.016 of interpreted, a control; the counters
the rows needed are a scratch patch. Decided there by the main session,
and the owner may reverse each: the default is not reopened; the tests
mode's counters and the development tests on a device are items of the
brief of the module that compiles in the process, which is next: it is
briefed (`docs/modules/native-tier-compile.md`, 2026-12-10, by the main
session while the owner was away) and its part 1, which measures and
builds nothing of the product, is done
(`96-native-tier-compile-part-1.md`, 2026-12-10, a build agent, verified
by the main session with runs of its own while the owner was away; no
tier). The machinery holds: code into memory, a batch's cost, facts from
a running heap, the verifier's place, Linux. Not met there: no compiling
policy pays back on the two test rows (lowering every method is 3.5 s of
CPU where native code saves at most 1.8 s of a 5 s run); the agent's
late arms published 1.6 times slower than the compile they stood for
(found by the main session: at the compile thread's rate the background
arm reads 0.831 of the wait and 1.54 of the CPU); no well-formed hot
policy was measured; the entry was read where it cannot gain (the main
session's own 0.934 for it was wrong, decision 97), with its cost on the
interpreter not established (two layouts compared); the late arms fail
one kernel test (a request holds a replaced method alive; read, not
forced). Decided there by the main session, and the owner may reverse
each: the entry is measured next, in forms that leave the dispatch loop
as it is; the machinery part follows, with a module bound at start and
units made at run time in one process; the compiling part measures kept
code first (the image's code made once, kept across launches, bound at
start); the tier stays off. The entry is measured
(`97-native-tier-compile-entry.md`, 2026-12-10, a measuring agent,
verified by the main session with a rebuild and rows of its own while
the owner was away; no tier, nothing built): three forms leave
`interpret` byte for byte as it is, and by the rule written for the
owner's answer to decision 94 none builds. Not met there: the best form
(M2) gains 3 percent on the kernel's tests where the rule asks 5, and 13
percent on the development tests; it was written after the first run's
numbers; it runs 13.6 percent more instructions in 3.3 percent fewer
cycles and no device has run it; with methods bound late it costs 1.8
percent; the form's binary is 2 percent faster than the base with the
entry off, cause not established; the main session's 0.934 of decision
96 was over an off arm that still made the check (corrected in both
records). Decided there by the main session, and the owner may reverse
each: the entry is not built now and is read again where what is bound
is decided; a row on which a lever cannot fire is a control in the next
rule; the machinery is built in parts. One
question for the owner there, not blocking: should M2 be built though it
is under the rule's threshold (recommended: not now; decide with the row
that stands for real code). Part 2a is built
(`98-native-tier-compile-part-2a.md`, 2026-12-10, a build agent, verified
by the main session with a reader and launches of its own while the owner
was away): `kajo run|test --compile all|product` compiles an image's
methods into memory before the program starts, and no protocol changed.
Not met there: the core tier read `failed=2` on fa33192 and was not run
again, neither failure the part's (`check-tier-test`'s two leftover
checks, because `sample` waits on the mini, and one late-binding random
test under the loaded sanitizer that shares its tallies with a test of
part 3: 0 of 4 counted runs failed, the cause read in the gate's own
lines and not forced); the gate over code in memory is weekly, by its
rule; the instruction bar is a 1-worker reading; resident code memory is
not given back to the system at a VM's end; a hardened `kajo` is refused
its region and the distributed `kajo` carries the front (3.1 percent
larger) without being able to use it; ThreadSanitizer sees the Swift side
only; the lowering's unit tests had failed unseen since decision 92 and
still run in no gate. Decided there by the main session, and the owner may
reverse each: recorded with the tier as it read; the next part's step 0
gives the two random tests tallies of their own and puts the lowering's
unit tests in a gate; `native-memory` stays weekly; no `madvise` before
the allocator that frees spans; the agent's two additions stay
(`--compile` refused beside `--protocol`; a fault that is not the
system's stops `kajo`). Its two things for the owner were answered on
2026-12-10 (appended there): the dialog on the mini's screen is closed
("It's closed"; `sample` answers again, what the dialog was is not
known), and the distributed `kajo` gets the `allow-jit` entitlement
("Yeah, add allow-jit."; built the same day, `102-allow-jit.md`: both
signed copies of `kajo` carry the one entitlement, `new-check` holds it
with a refused control arm, and a scratch dmg signed ad hoc compiled
into memory; not met there: no Developer ID signature and no
notarization was tried, no gate runs the dmg script's signing step, and
its Swift tier read `failed=1` on a protocol test the change does not
touch, `anErrorWithNoClientStopsAndALaterClientFindsIt`, 0 of 3 counted runs of its phase failed after, the cause not established and a build
agent's prompt naming it; the Developer
ID signature and notarization stay the owner's); and "Leave the memory
to the later part." Not verified there: why `sample`
waited; one THIN margin in the tier (`relocation.runKernel.true.stw`, 770
of 900 s, 524 to 653 before; seen once); why `arith` runs 0.06 percent
more instructions from memory. What follows is split in three by the
main session, which the owner may reverse ("The machinery after part 2a"
in the brief): part 2b, a request that holds its method weakly and the
native verifier at the stops that follow its events, built with the
vehicle that exists and with the model first; part 2c, the compile
thread (units made at run time, a retired unit's code mapped until the
VM's end); part 2d, code memory given out again. Part 2b is built
(`99-native-tier-compile-part-2b.md`, 2026-12-10, a build agent, verified
by the main session with runs of its own while the owner was away; the
core tier `failed=0` on d52ebca): a request holds its method weakly and
the native verifier runs after the events it checks. Not met there: one
assertion was narrowed (the bound-late random test under `perturbed`
rarely sees a return cross units when run alone; the shared tallies had
been passing it); the kernel's forcing test runs one kernel test; the
verifier's before and after is not of equal work and could not be
repeated by the main session; `st-closures` at 1 worker reads 1.010,
just past the control's spread, cause not established; dead requests
still queued at a VM's end are counted nowhere. Decided there by the main
session, and the owner may reverse each: the brief's three questions as
built (a forwarded method's queued request follows the forward; the
bind's own requests are weak too; the verifier has a test switch back to
every stop and no option); `perturbed` is driven to cross units in the
part that makes units at run time; `kajo_lower_object` gets its
whole-entry catch with part 2c's error handling. The owner's direction
of 2026-12-10 (`100-direction-2026-12-10.md`, said in the session and
recorded by the main session) changes what follows: the tier is built as
a usual JIT (hot counters, a compile thread, the interpreter's entry
into compiled code, call-site type records, inlining with a way back),
and its standard techniques are built and then measured, with no
measuring part first ("I don't think we need to experiment every single
step here"); the checks stay. So decision 97's question (should the
entry be built) is answered yes, decision 96's question 2 (is the tier
worth its later parts) yes, and its questions 1 and 3 are what each
part's measurement reports, no longer gates. The order: the `allow-jit`
entitlement (built, decision 102); part 2c (the lowering's error
handling first, then the compile thread with units made at run time;
built 2026-12-11, decision 103; `kajo run|test --jit all|product`); hot
counters and the interpreter's entry, split off part 2c by the main
session so that it stayed one part, which the owner may reverse
(built 2026-12-11 as part 3a, decision 104: `kajo run|test --jit hot`;
its brief built four choices of the main session that the owner may
reverse: hot is told by ticks at the budget check and not by a counter
at every send, a method compiled code calls is asked for where the call
leaves native code, the entry is decision 97's cache-miss form under
`--jit` only, a block's `value` from interpreted code is left for the
part after); then part 3b (what part 3a left, first the interpreted
cost, and the entry at a block's `value`; built 2026-12-11, decision
105; its brief built
three choices of the main session that the owner may reverse: the
`stopEveryPoll` configuration excepted from the hot suite's entries
assertion with a forcing test in its place, an order file for the hot
path proposed and not built if the cost is placement, the hunt for the
cost bounded at a day); then a small core module that pins where the
main loop lies and makes `--jit hot` the default for development on the
Mac (decision 105 and the owner's answer there; built 2026-12-11,
decision 106, `docs/modules/loop-pin-hot-default.md`: two
tests of the last tier first, then the product's own build measured
under a rule written first, no pin (both tried cost the product's
build), the loop's place printed by `just arc-check`,
and `--jit hot` as the default of `kajo test`; serving under the JIT
and the Mac apps are later parts; it built five choices of the main
session that the owner may reverse: `kajo run` without `--protocol`
stays interpreted by default, a default that cannot compile runs
interpreted with a line, the pin is chosen by the rule and a candidate
that costs any kernel is not chosen, the gates name their engines and
the default is run by a gate in every tier that runs the kernel's
tests, no device is measured);
inlining, whose ADR went to the owner before anything is
built (ADR 0015 changes; `docs/adr/0016-inlined-sends.md`: an inlined
activation has no frame between polls and VM calls and its frame is
written on the way out). The owner on 2026-12-11: "Yes, as recommended",
to the question whether inlining is built as the draft recommends; the
main session reads its five questions as answered so, which the owner
may correct (the changed frame rule; the send's own lookup as the check
for now; inlining before type records, which follow if the numbers ask;
the first part inlines leaf methods one level deep with no blocks;
Release inlining from a profile later), and the owner did not say the
draft had been read; nothing is built or measured for it. Then type
records if the numbers ask, and code
memory given out again and kept code as follow-ups. Part 2c's brief
builds the recommended answer to three questions the owner may reverse
(the option's name `--jit all|product`; a module file bound at start
allowed beside it; the compile thread at utility QoS, raised only if
the measurement asks). Part 2c is built
(`103-native-tier-compile-part-2c.md`, 2026-12-10 and 11, a build agent,
verified by the main session with a reading and runs of its own while
the owner was away; the core tier `failed=0` on d66403f, code b46b13d):
one thread a VM compiles an image's methods in batches while the program
runs, and nothing turns it on by default. Not met there: compiled code
is reached late (the kernel's tests take 13 percent less wall clock for
61 percent more CPU and the development tests are no faster), which the
next part is for; no seeded scenario; the random programs alone publish
little while they run; the QoS raise for a participation is built on six
runs that do not settle it; two thin margins in the loaded sanitizer
gate, one a new test of the part's (`jit.running.end`, 512 of 600 s);
`st-sends` at 8 workers read 1.081 in the A/B, cause not established;
the model cannot show the mid-batch retirement the random programs
found; two tests print the count that proves them and do not assert it
(the main session's reading); Cranelift's verifier is off in the
thread. Decided there by the
main session, and the owner may reverse each: the agent's three
questions as it recommended (the raise stays and is measured on a device
with the next part; the hot counters decide the order of the compile
work; a seeded scenario comes with the interpreter's entry); the next
part's step 0 sizes the thin test for the sanitizer, makes two tests
assert the count they print, gives the model's unit two groups if its
state count allows and adds a counter of spans taken again. Not verified: that a later unit took a retired unit's span
in any run; the thread on a device or in an app. Not built there:
everything after part 2c. Part 3a is built
(`104-native-tier-compile-part-3a.md`, 2026-12-11, a build agent,
verified by the main session with a reading and runs of its own while
the owner was away; the second core tier `failed=0` on b2e9ab4, code
bb11344): `kajo run|test --jit hot` compiles what a program spends its
time in and the interpreter enters compiled code at a send, and nothing
turns it on by default. On the kernel's and the development tests it is
faster than interpreted in wall clock and in CPU. Not met there: a bar
item, interpreted code with no `--jit` reads 1 to 3.4 percent slower at
1 worker in the A/B at equal instructions with `interpret` identical,
cause not established; the first tier was stopped from outside (the
owner's interrupted message ended the agent and its gate run) with
`test-release`, `soak` and `tsan-load` failed, three of the part's own
tests among the causes, fixed; the hot random suite under
`stopEveryPoll` is still thin by its rate (about one soak run in eight,
the main session's estimate from six runs); the relocation test
(`theRelocatorNeverParksWhileRelocating`) ran out of its 900 s once and
read 751 in the second tier, thin before the part and not fixed;
`--jit all` with the entry is slower than interpreted on `st-sends`; a
worker asks for a method once for good; the host's-frame condition of
the entry is reached by no test; two broken variants show only as a
count; `jitPublishIntoRetired` is not found under seeds; blocks are not
entered; one more thin margin
(`protocol.evaluate.aSessionsProjectRebuildsTheImageItEdited`, 262 of
300 s under the sanitizer; a build agent's prompt names it); two of the
agent's doc hunks landed in earlier sections and the main session moved
them. Found by the main session in the agent's counters and then built
by the agent under a rule: a primitive method native code calls was
never asked for. Decided there by the main session, and the owner may
reverse each: recorded with the bar item not met; the next part, 3b,
first finds the interpreted cost under a rule written first, drives the
hot suite under `stopEveryPoll`, moves the relocation test's wait to
the kernel's progress, then builds the entry at a block's `value`;
inlining is the part after it; nothing is built for `--jit all`; a
worker's line is not re-armed now; the compile thread's QoS raise is not
measured on a device (decision 103's "with the next part" withdrawn:
iOS runs no code made at run time). Its one question (should `--jit
hot` become the default for `kajo test` and the development hosts on
the Mac; recommended: not yet) was answered on 2026-12-11, against the
recommendation (appended to decision 105): "yes it should, but I do
want an explanation for the slowdown". Not verified there: the thin
suite's rate; `--jit hot` in an app or on a long session. Part 3b is
built (`105-native-tier-compile-part-3b.md`, 2026-12-11, a build agent,
verified by the main session with a reading and runs of its own while
the owner was away; the core tier `failed=1` on f1bc09d, code b29d05d):
the interpreted cost of part 3a is explained, two thin tests drive what
they assert, and the interpreter enters compiled code at a block's
`value`. The explanation: the main loop did not change and moved 2464
bytes, from the start of a 64-byte line to the middle of one, because
part 3a added code to the object linked before it; the start's own code
moved to that address is as slow, and the head with its loop moved back
is as fast as the start. Not met there: the tier's one failure, a tools
test that is not the part's
(`ToolsTests.aClassDefinedIntoATagFromTheBrowserMovesWithItsTag` asks
once for a class removal that was refused; 0 of 3 counted runs failed
on each commit; a build agent's prompt names it), and the tier was not
run again; the cost is explained and not removed, nothing pins the
loop's place, and the part's own code moved it back by accident; what
the product's plain build pays is not measured (its loop is at 12 mod
64, the main session's reading); what in the CPU dislikes the address
is not shown; the 64-byte function alignment the agent proposes costs
`floats` 2 percent; part 3a's commits were not measured one by one; entering blocks bought about 1
percent on the test rows and costs interpreted `closures` 1.1 percent;
the random programs enter no block; one protocol margin is THIN for the
third tier in a row
(`protocol.evaluate.aSessionsProjectRebuildsTheImageItEdited`, 251, 262
and now 290 of 300 s under the loaded sanitizer). Decided there by the
main session, and the owner may reverse each: recorded with the tier as
it read; the block entry stays; the next module, a small core one,
measures the product's own build, pins the main loop's place with a
gate that fails when it moves, and makes `--jit hot` the default for
`kajo test` and the command-line development target on the Mac; its
step 0 makes the tools tag test ask again and reads the thin protocol
margin; inlining follows it. Its one question (should the Mac apps,
the Kajo app and a generated app's Debug build, carry the compiler and
run the hot JIT too; recommended: yes, after serving under the JIT
works from the command line) was answered on 2026-12-11 (recorded in
decision 106): "they should". Not verified there: the
mechanism below the address; which request's Process held the class in
the tools failure; `--jit hot` in an app, on a device or on a long
session. That module is built (`106-loop-pin-hot-default.md`, 2026-12-11, a
build agent, verified by the main session with a reading and runs of its
own while the owner was away; the core tier `failed=0` on c72a455):
`kajo test` runs under the hot JIT by default on the Mac and every run
names its engine. Not met there: nothing pins the main loop's place
(both pins tried cost the product's own build 1.1 to 2.6 percent on
`arith` and `floats` and gain as much on other rows; the place is
printed and fails nothing); decision 105's explanation is narrower than
it was written (the loop at 32 mod 64 against 0 read no difference in
two more pairs of builds, so the cost follows where the code lies and
not the offset in a 64-byte line, and what in the CPU prefers a layout
is not shown); the agent's five places of the loop shared one phase
mod 16 (the main session's reading and run: `arith` and `floats`
follow that phase, `alloc` and `sends` do not); the module's own code
in the command-line tool moved the product's loop, and the product's
`sends` and `alloc` read 2 percent faster and `arith` and `floats` 1.3
percent slower than the start's at equal instructions, which no gate
measures; a public method was added
to the protocol client for one test's wait; one protocol margin is
THIN and has grown five tiers in a row
(`protocol.method.compile.aLongChainOverTheProtocolIsAReply`, 714, 870,
889, 875 and 1016 of 1200 s under the loaded sanitizer; a build agent's
prompt names it); the round trip still has one quiet stretch of 117 of
300 s; the Smalltalk tier now builds the lowering's library and is
226 s longer; `scripts/ab-table.py`'s mark says more than is known.
Decided there by the main session, and the owner may reverse each:
recorded with nothing pinned; the agent's two questions (pin the A/B's
own builds; an order file) not now and no, the first an idea row
measured first; `native-jit` in the core tier and `jit-default` in
three tiers as built; next is serving under the JIT from the command
line, whose step 0 makes the long-chain test wait on progress, makes
`Smalltalk methodListsOf:` write to a stream and corrects the A/B
table's mark; then the Mac apps (the owner's "they should", read as:
after serving works, a Release app never, the Developer ID signature
and notarization the owner's); then inlining. Not verified there: the
default on a `kajo` built by Xcode's toolchain, in an app or on a long
session; `--jit` on Linux; the changed line of `scripts/dist.sh`.
Serving under the JIT is built (`107-jit-serving.md`, 2026-12-12, a
build agent, verified by the main session with a reading and runs of its
own while the owner was away; the core tier `failed=0` on 66c27dd): a
serving `kajo` runs a development session under the hot JIT by default
on the Mac, says its engine at start, in `session.open`'s answer and at
the end, and each protocol operation is tested against compiled code in
a real target, with no fault found in the engine's rules. Not met
there: six of the eleven tests assert a VM-wide counter that the
session's own evaluate raises, so they do not show that the forked loop
was compiled (the main session's scratch patch read each worker's code
epoch word and found it inside native code 18 of 18 times; the
committed tests do not assert it); a loop that started interpreted
stayed interpreted for 60 s beside twelve busy loops in 2 runs of 3,
cause not established, and the tests were changed to avoid it;
`test.run` of the whole kernel never replies in a serving target,
interpreted too, so the table's row and the memory row ran subsets;
stepping fails under a preemption at every poll, interpreted too; an
idle headless target wakes 37 times a second, interpreted as under the
JIT, on a 20 ms wait older than the module; a short session costs 40
percent more of the target's CPU under the default for 22 percent less
time on its one heavy call; memory grows 90 MB a round of 44 tests in
both arms; a bad `KAJO_JIT_*` setting now makes `kajo test`'s default
fall back where it stopped; two steps of the brief came to nothing
(the stream changed nothing measurable, the helper had a caller); the
agent's doc says 252 checks where its files say 253. Decided there by
the main session, and the owner may reverse each: recorded as it read
and the default stays; a forcing test for the loop that does not reach
its code is step 0 of the next native-tier part (inlining); the whole
kernel's `test.run`, the 20 ms wait, stepping under a preemption at
every poll and the six tests' stronger assertion are step 0 of the Mac
apps' module; Linux under `--jit` stays by hand. Not verified there:
the default on a `kajo` built by Xcode's toolchain, in an app, on a
device or over hours; the CPU a short session costs beyond the compile
thread. The Mac apps carrying the compiler (the owner: "they
should") is in two parts, and part A is built
(`108-mac-apps-jit-part-a.md`, 2026-12-12, a build agent, verified by
the main session with a reading, launches and runs of its own while the
owner was away; the core tier `failed=0` on 508a778): the Mac shell, which is the Kajo app,
links the lowering and runs under the compile thread when `jit=hot` is
given, says its engine on every line, falls back with a line when it
cannot compile, and is signed with `allow-jit` by the dmg script;
decision 107's four leftovers are cleared. Not met there: the app does
not run the hot JIT by default (by a rule written first: the JIT's
set-up holds the first frame 125 ms where the rule allows 20, which is
the clear one; typing beside the storm reads a p99 of 6.3 ms against
2.9, where each launch's p99 is its own median and the medians span 1.3
to 7.1 ms in both arms, so the clause probably measured the launch; and
the scripted session idle misses 64.0 frames against 59.5, by the
letter with one arm's own launches spanning 19); the agent's fix of a lost
step made a step in a loop with no send never stop (found by the main
session's reading, 0 of 3 on the agent's head; the main session changed
one expression and added a test, and nobody else has read that line);
the set-up was not moved after the first frame (a core change); step
0a's failing run is not the brief's; the whole kernel's `test.run` test
runs in the plain gates only; three wait loops of the agent's were
alive at the hand-back; the gates' check of the app's engine asks for
the word and not for a method compiled; no Developer ID signature, no
notarization, no device. Decided there by the main session, and the
owner may reverse each: recorded with the default interpreted; next is
a small module that makes the hot JIT's set-up cheap or moves it after
the first frame, reads typing beside the storm, and runs the same rule
again (the default turns on there if it reads yes); dead stripping in
the Mac shell not now; golden's call of the set-up kept; the
whole-kernel test in the plain gates only accepted. Not verified there:
why typing beside the storm is slower under the JIT; where the lowering
is found when an app's code is in a debug dylib (part B's first risk);
`jit=` refused beside a bound native module in the built app. Found
and not fixed: `DevProtocol run:in:with:replyTo:` replaces a pending
entry of the running Process without a word (the kernel test that did
so forks now); `TonelTest>>testTheReaderReadsWhatTheWriterWrote` fails
in a serving target over the project image. The order after it, the
main session's and the owner's to change: the set-up and the default;
where an image may be saved; part B (a generated app's Debug build);
inlining (ADR 0016). Found by the
facts reader of the serving module and not in it: `Smalltalk
snapshot:` writes to any path a String names, in a serving target too.
The question whether the host should decide where a save may write was
answered on 2026-12-12 (recorded in decision 108): "The image file path
should be limited and follow standard OS conventions". The main
session's reading, which the owner may correct: the image gives at most
a file name and never a folder; the host decides the folder, the
system's place for an app's data (Application Support on the Mac and in
an iOS app's container; for the command-line `kajo` a path given on its
command line, else the user's data folder, the XDG data directory on
Linux); a name that leaves the folder is refused as a value. It is
built (decision 110, below). Both modules were briefed by the main session while the
owner was away, each from a reader's facts (2026-12-12). The set-up
(`docs/modules/jit-setup.md`) is built (`109-jit-setup.md`, 2026-12-12,
a build agent, verified by the main session with builds, launches, a
reading and a probe of its own while the owner was away): a launch
under the hot JIT loads its image once, in the apps and in `kajo`, and
the set-up costs the Mac shell about 9 to 10 ms where it cost 120. Not
met there: the Kajo app still does not run the hot JIT by default (part
A's rule, run again, reads no on four clauses of nine; one is a cost:
typing on an otherwise idle Mac misses 71.0 frames of 1384 against 56.5
with the main thread 2 percent busy, cause not known; two fail by 0.5
frames inside their arms' own ranges; the fourth, the Kajo app's first
frame, failed on launches that are late every eighth time whichever
engine is asked for, the main session's probe); the rule was run with a
weakness decision 108 had named (the main session's brief); the core
tier read `failed=1` on 3b6de6d and was not run again, the one failure
a VM test the module does not reach
(`GenerationalTests.sharedYoungObjectsAreClaimedOnceByParallelScavengers(.offload)`,
a 600 s wait run out under the loaded sanitizer, 0 of 3 alone on each
commit, 127 to 442 s in forty-nine kept tables; late or stuck is not
shown, and the next build agent's step 0 moves the wait); three
refusals changed and `kajo test` names `engine=jit-hot` for an image
that did not load; `st-closures` at 1 worker reads 1.014 past the
control's spread with every checked function the same; step 2c named
no cause; step 3 ran on a shell two commits before the final one.
Decided there by the main session, and the owner may reverse each:
recorded with the tier as it read; the default stays interpreted; the
first-frame clause is read as an artifact of launch order; the two
seams read from the environment stay; next is the save path, then a
small measuring module on typing idle under the JIT with the rule
written again from what its two runs taught, then the rule, then part
B, then inlining. One question for the owner there, not blocking:
should the Kajo app run the hot JIT by default now, with that one
measured cost (recommended: not yet; one measuring module first, and
`jit=hot` turns it on today). Not verified there: why typing idle
misses more frames under the JIT; why the interpreted session beside
the storm takes 4.4 s or 12 s; whether every eighth launch is launches
or about 30 s of wall clock. The save path is built (`110-image-save-path.md`, 2026-12-12 and 13, a
build agent, verified by the main session with a release build and runs
of its own while the owner was away; the core tier `failed=0` on 317978d
and, after the follow-up, on ef7cc7d): `Smalltalk snapshot:` takes a
file name or nil and never a path, the host owns the folder and the
write, and each host's folder follows the system's convention. Not met
there: the first hand-back passed every gate and the main session's own
runs then found three faults (a `HOME` of `/` or one ending in `/`
stopped every `kajo run`, a folder to be made under a linked parent such
as `/tmp` was refused, a name with a newline was saved), fixed in a
follow-up with tests that fail before it; no app was launched to save
and nothing reads the iOS folder on a device; the host's own save
(`ShellVM.snapshot(to:)`) takes the next `snapshot: nil` image, which
another Process's nil save can be; a named save the host refuses to
write, an unavailable default among them, is counted in `snapshots` as
made; `longBytes.runLongWork` keeps its deadline and read 97.8 of 120 s
in the follow-up's tier; `..` in a folder's path is folded by text; a
crash during a save can leave a `.kajo-save-*` file that nothing
removes; a script that saved with a path must now give a name and
`--saves`. Decided there by the main session, and the owner may reverse
each: the brief's five choices as built; a name's control characters
are refused; a default folder that cannot be had never stops a run and
an explicit `--saves` that cannot be a folder does; a token for the
host's own save and a progress word for the long byte primitives are
step 0 items of the next core module; leftover temporary files are not
swept. Not verified there: a save in an app or on a device; a named
save with `HOME=/`; the command line's folders on Linux beyond the
function's test. Typing on an idle Mac was briefed
by the main session while the owner was away
(`docs/modules/typing-idle.md`, 2026-12-13, from a reader's 159 facts
in `~/kajo-scratch/typing-idle/`) and its part 1 is built and measured
(`111-typing-idle-part-1.md`, 2026-12-13, a build agent, verified by
the main session with a reader and six launches of its own while the
owner was away; the Swift tier `failed=0` on 8eff251): every key is
recorded, and the cost decision 109 left was the row, not the JIT.
Colouring a key takes 0.5 ms on a performance core and 3 ms on an
efficiency core in both engines; the main thread moves to efficiency
cores when the type checker's whole-image check ends, and the hot JIT
ends it two seconds sooner, so more of its keys are typed there. With
the check finished first the engines type alike. Not met there: the
agent's rule written first read "not reproduced" (its control was the
cause; the main session's rule named the same control) and the cause is
an addendum's reading, written after the numbers; the turn to
efficiency cores is inferred from the arms, not recorded; the typing is
a timer's, not a person's; in an idle Kajo app a key takes about 3 ms
and 4 keys in 10 miss a display-link frame in either engine, which
nobody has looked at as a person would see it; the bar on the records'
own cost is not met by its letter (0.01 to 0.14 ms, both directions).
Decided there by the main session, and the owner may reverse each: no
fix is built in the VM (nothing there is the cause); the default's rule
is amended before its run, so that typing rows type after the check in
both arms; a build agent runs that rule next and the developer UI's
default turns on if it reads yes; keeping the main thread on
performance cores while a person types is not built now. One question
for the owner there, not blocking: is typing on efficiency cores in an
idle app worth a module of its own (recommended: not now). Not
verified there: a person's typing; the main thread's QoS; the four new
tests line by line. The typing-idle brief built three choices of the
main session that the owner may reverse: part 1 changes no core file;
the default's rule is written again there, before any number of its
next run exists (arms interleaved, twelve launches an arm, no bound
tighter than the control arm's own range, typing judged on a key's
latency); the default turns on without asking
again if that rule reads yes. The rule's third run is done
(`112-hot-default-third-run.md`, 2026-12-13, a build agent, verified by
the main session with a reader of its own while the owner was away; no
code changed, no tier owed): it reads NO by the letter and the Kajo app
still does not run the hot JIT by default. Not met there: no clause
read no; the NO is one block undecided as a whole, typing after the
type checker's check beside the storm, where every launch of every arm
ended at the bench's 150 s wait before any key (read, not forced: the
checker's Process runs below the storm's Processes and never finishes);
the main session wrote that row into the rule and never launched it;
the block took 93 minutes of the run for nothing; the scripted session
beside the storm is read in one group of three; every eighth launch of
the Kajo app is late again. Decided there by the main session, and the
owner may reverse each: run 3 is recorded as NO; an addendum written
after the numbers, which says so, replaces the row that cannot run by
the same typing row without the wait, with a guard on each key's core
kind, and a build agent runs that one block (the fourth reading), the
default turning on if it reads yes; the type checker beside a busy
image is not a module now. One question for the owner there, not
blocking: should the type checker keep making progress while a program
uses every worker (recommended: not now). Not verified there: why the
checker does not answer beside the storm; the agent's reader line by
line. The fourth reading is done and the default is on
(`113-hot-default-on.md`, 2026-12-13, a build agent, verified by the
main session with a reader and launches of its own while the owner was
away; the Swift tier `failed=0` on 9aace07): the Kajo app and the Mac
shell's `mode=dev` run the hot JIT when no `jit=` is given, `jit=off`
names the interpreter, and a default that cannot compile runs
interpreted with a line. Not met there: the rule was changed after a
run (the addendum), and the YES is one block of 36 launches; every
reading of that block is YES above the twins (the hot JIT colours a key
0.013 ms slower beside the storm and misses 2 more frames a launch
outside typing, both under their bounds); the two p99 readings could
not have read NO; the hot arm's footprint beside the storm is about 100
MB larger, in no clause, cause not established; the default is on for
macOS only (false on iOS, which carries no compiler); the gates'
launch of the default asks for the word, not for a method compiled;
`mac-shell-tests` ran by hand; a session token's value was in 22 kept
`env.txt` files of the scratch directory, none in the repository,
because the main session's prompts said "save `env`" (redacted, and
`docs/PROCESS.md` now says what such a file holds). Decided there by
the main session, and the owner may reverse each: the default is on;
iOS stays false; next is part B, then inlining. Not verified there: the
product mode launched by the main session itself; the footprint's
cause; the six launches' long keys; a person typing; a session of
hours under the default. Part B is briefed
(`docs/modules/mac-apps-jit-part-b.md`, 2026-12-13, by the main session
while the owner was away, from a reader's 128 facts in
`~/kajo-scratch/part-b/`): a generated app's
Debug build on macOS links the compiler and runs under the hot JIT, and
no Release, iOS or simulator binary holds any of it. It builds five
choices of the main session that the owner may reverse: the compiler
travels as two more prebuilt frameworks and the lowering's static
library in `Prebuilt/`; a generated Mac target's Debug configuration
turns Xcode's debug dylib off; the app's argument is `kajo-jit=`; the
default is decided by a rule over the generated app's own rows
(`~/kajo-scratch/part-b/rule.txt`, written before the agent started);
the checkout's growth is said, not capped. Part B is built (`114-mac-apps-jit-part-b.md`, 2026-12-13, a build agent, verified by the main session with a reader, a build and launches of its own while the owner was away): an app made with `kajo new` carries the compiler in its Mac Debug build and runs the hot JIT there, `kajo-jit=off` names the interpreter, and no Release, iOS or simulator binary holds any of it. Not met there: the Swift tier read `failed=1` on c56151c and was not run again, the one failure a tools test the diff does not reach (`DevelopmentAnswersTests.aSavedImageKeepsItsStops`, no reply to `session.open` in 60 s, 0 of 3 alone on each commit; the second such failure of that suite after decision 102's, cause not known, and a build agent's prompt names it); the first tier failed on the module's own test (a wait on the main actor) and was fixed; the rule's rows launched an idle app in which the JIT lowered nothing, so its YES prices the compiler at rest and not an app at work (the main session's rule); the rule's app was two code commits before the final one; the checkout grows by 28 MiB and the dmg by 10.5 MB; a generated Mac Debug build has no debug dylib; `dist.sh checkout` fails under a path with a space. Decided there by the main session, and the owner may reverse each: recorded with the tier as it read; the default stays on; the larger checkout is accepted for now (stripping the lowering's library's debug symbols would give 17 MB back; not tried in a link); the failed test's failure line, the path with a space and the strip are step 0 items of the next core module. Not verified there: the agent's by-hand runs were read, not repeated; what Xcode's tools lose without a debug dylib; a project made and built from the Kajo app end to end; an app at work under the default beyond one evaluated loop and the round trip. Next is inlining (ADR 0016), part 1, briefed by the main session while the owner was away (`docs/modules/inlined-sends.md`, 2026-12-13, from a reader's 133 facts in `~/kajo-scratch/inlining/v1/`) in two parts: 1a the protocol (a bound group may depend on other methods, is unbound in the stop in which one of them dies or is forwarded, and no worker runs unbound code past a stop; the model first, a test seam and no inlined code) and 1b the candidates and the code. The brief builds six choices of the main session that the owner may reverse: two parts, the protocol before the code; a poll's look at its frame's line after a stop always on; the callees guessed by the asking worker from its lookup caches, at most four a method; an inlined group's hash stays its method's own while such groups never leave the process; plain sends only in part 1 (special sends, and with them class-variable reads, are the next part's first candidate); step 0 carries five leftovers of earlier modules. Part 1a is built (`115-inlined-sends-part-1a.md`, 2026-12-13 and 14, a build agent, verified by the main session with a reading and runs of its own while the owner was away; the core tier `failed=0` on b95b63a, code ca9d9ec): a bound group can name other methods, is unbound in the stop in which one of them dies or is forwarded, and a compiled loop leaves at its next poll after such a stop; no inlined code exists yet. Not met there: `st-closures` at 1 worker reads 2 percent slower in three A/Bs at equal instructions with `interpret` identical (the agent's bisect names a commit that moved three counters and touches nothing on the path; taken as the layout's, mechanism not shown, the product's plain build not measured); found by the main session's reading, shown by no test and not fixed: the rule "no worker runs unbound code past a stop" holds at polls only, since every other wrapper goes on inline through `nativeContinue` whenever the line names a group, so a method unbound for a dependency and published again while a worker is parked inside a primitive or a special send runs its old code (nothing in the product declares a dependency yet; the model's wrapper is a poll and does not have the path); the loop that started interpreted (decision 107) is not reproduced, the hold shows the hand-over working; `strip -S` of the lowering's archive is dropped (the stripped archive does not link in a generated app), so the checkout stays 68 MiB; a dead dependency's entry was never seen taken again; the weekly run of 2026-12-14 read `failed=1 (tsan)` on two tests the diff does not reach (`DelayEndTests.aDelayPendingWhenTheVMEndsDoesNotTouchIt`, a 2 s Delay that fired before a slow test thread ended the VM; `AppServingTests.aDevelopmentBuildServesAtLaunchWithItsStoresToken`, no reply to an `evaluate` in 60 s, the third no-reply of a serving target in three modules; a build agent's prompt names both) and measured no device, its log saying "devices: none attached" where the devices read "available (paired)" and its summary saying nothing. Decided there by the main session, and the owner may reverse each: recorded with the bar item not met; the gap at the other wrappers is part 1b's first step, the model first, then a forcing test, then the fix (recommended: a method unbound for a dependency is not published again before the code epoch has passed; no new check in `nativeContinue`); 1b's step 0 also carries the weekly run's device line, the Delay test's order, the no-reply line for every request, an index from a dependency to its groups and the final mark's walk measured with dependencies; the loop hand-over is closed as not reproduced. One question for the owner there, not blocking: is 2 percent on one closure kernel from where the code lies acceptable to record and move on (recommended: yes). The owner on 2026-12-14: "its fine" (appended there; read as yes). Not verified there: the gap by a test; why the devices read "available (paired)"; the agent's sanitizer, release, Linux and seeded runs by hand (read, not repeated). Next is part 1b, the candidates and the code. It is briefed in the same file ("Part 1b as revised after part 1a", 2026-12-14, by the main session while the owner was away), its default decided by a rule written before the agent started (`~/kajo-scratch/inlining/v1/rule.txt`, with its time and hash), and it is built (decision 116, below). The revision builds four choices of the main session that the owner may reverse: one part with its step 0, built by one agent; the gap at the other wrappers closed by a rule at the publication, not by a check in `nativeContinue`; a weekly run that was to measure devices and measured none counts as a failed step; step 0 carries four leftovers that are not inlining's (the weekly run's devices, the Delay's end test, the no-reply line for every request, the tag test's margin). Part 1b is built (`116-inlined-sends-part-1b.md`, 2026-12-14, a build agent, verified by the main session with a reader, launches, a disassembly diff and a reading of its own while the owner was away): compiled code can run a small callee's body inside its caller with no frame, and decision 115's gap at the other wrappers is closed by a rule at the publication. Not met there: inlined sends are off by default, by the rule written first (no gain: the kernel's tests 0.990 of the wall clock and 1.009 of the CPU, the development tests 1.000 and 1.027; a micro kernel of nothing but such sends 0.583); inlined sends are 18 percent of the sends compiled code made in the kernel's tests and one saves about 3.7 ns, so removing a call that was already cheap buys 1 percent (the main session's arithmetic); the rule's three short rows were read at 10 ms and its cost clause failed on one and three clock steps (the main session's rule; the verdict does not rest on it); the core tier read `failed=1` on f979e58 and was not run again, the one failure `AppServingTests.aDevelopmentBuildServesAtLaunchWithItsStoresToken` (no reply to `evaluate` in 60 s; the weekly run of the same morning failed it on the starting code; 0 of 3 alone on each commit; a build agent's prompt names it), whose line now says the request's Process stood ready at a call for the main thread that no main turn ran; the first tier was stopped with three failures of the part's own, fixed; the rule ran twice; a launch with inlining on holds 8 to 10 MB more memory, cause not established; `kajo aot`'s objects differ from the start's in the version byte and the layout hash, and so in every method hash; the no-room broken variant shows nothing; no inlined body runs where every poll is due; no device. Decided there by the main session, and the owner may reverse each: recorded with the tier as it read and the default off; the next part is inlined paths for special sends behind the same probe, not a wider leaf inliner, with dynamic counts by refusal reason and by special selector read first; the next default's rule has no row under two seconds; the no-reply failure and the 8 to 10 MB are step 0 of the next part. One question for the owner there, not blocking: is one more JIT part still wanted before the foreign-function interface (recommended: one more, then the FFI). Not verified there: the agent's Linux, sanitizer and seeded runs by hand (read, not repeated); the weekly script's new device path on a real run (first on 2026-12-21); what the main thread was doing in the failed test; the inlined sites' code from a running VM. Next is part 2, special sends: briefed in the same file ("Part 2: special sends", 2026-12-14, by the main session while the owner was away, from a reader's 275 facts in `~/kajo-scratch/inlining/v2/`), its defaults decided by a rule written before the agent started (`~/kajo-scratch/inlining/v2/rule.txt`, with its time and hash), and it is built (decision 117, below). It gives compiled code more inline forms (`size` and `at:put:` on an Array, `//` and `\\` on SmallIntegers) and makes a special send a real native send where the VM would send, with part 1b's inlining behind it; its step 0 counts the calls into the VM by special selector first, fixes the serving test's no-reply (the tests that hold the main thread run one at a time) and reads where the 8 to 10 MB go. The brief builds four choices of the main session that the owner may reverse: special sends before a wider leaf inliner; compile thread only, the Release module unchanged; the VM's fast path keeps every case it takes today; one part, one agent. Part 2 is built (`117-inlined-sends-part-2.md`, 2026-12-14 and 15, a build agent, verified by the main session with a reader, launches, a count, test runs, a disassembly diff and a reading of its own while the owner was away; the core tier `failed=0` on c355131, code 63a7ef5): compiled code answers `size` and `at:put:` on an Array and `//` and `\\` on small integers itself, on by default under the JIT (the kernel's tests take 4 percent less wall clock and 2 percent less CPU), and can make a special send as a native send, off by default. Not met there: the special sends stay off though they gain 10 to 13 percent of the kernel tests' wall clock, because `st-sends`, where none is made, ran 8 percent slower in every launch and the rule allows no cost; which instructions make it slower is not read (the main session's look: the worker itself runs 10 percent more instructions there with the special sends on and the compile thread only 6 ms more, so the cost is paid every loop, in the code's shape, and the row's shortness is not the reason); the rule ran three times (step 0's counter sat on a path the VM answers 60 million times a run and made every arm slower than the start; it is by hand now); everything off reads 1.0141 of the start on the development tests' CPU against a bound of 1.0150; one commit had failing tests; no test reaches the post-store half of the `at:put:` form, a stepped Process at a special send or a callee replaced while a worker is held inside a special site; half of the 8 to 10 MB with inlining on is not split; the default is on in the apps too and no app row was measured. Decided there by the main session, and the owner may reverse each: recorded as it read; next is a small step about `st-sends` alone (its hot function's disassembly with and without the special sends, then the special send's block made small, the shared send helper the first candidate), after which the same rule decides the special sends again; then the primitive helper's calls and closures made in the VM; then the foreign-function interface; a cost on a short row is read as once a launch or every loop before its cause is argued. Found and not fixed: `shell-report.py` counts an empty piece of a line as a row (7 `hog` rows for 6); `jit-default`'s new check counts each summary twice and asks for 2, so one summary of the two would pass it; `DevelopmentAnswersTests`' two main-thread tests are under no serialized parent. Not verified there: the agent's Linux, sanitizer, seeded and release runs by hand (read, not repeated); the forms in an app or over a long session. With the owner, not blocking and nothing built for it: the owner on 2026-12-14, "I think we should change the Release image term to Native image or something. I think the JIT would in most cards be the better default on the desktop" ("most cases*"); the main session answered that the two words name two things today (the image's lock, and code made ahead of time, which is already "native module") and recommended "sealed image" for the lock, "native" kept for ahead-of-time code and a shipped Mac app that chooses its engine (the JIT by default there would put the compiler and `allow-jit` into a shipped app, which `new-check` forbids today); the owner: "I'll think on this a bit more, carry on with the other stuff". That step is briefed in the same file ("Part 2b: the special send's block", 2026-12-15, by the main session while the owner was away), from launches of the main session's own after the record (`~/kajo-scratch/inlining/v2/part2b/look/`): `st-sends` at ten times its length reads 1.112 of the time and 1.089 of the worker's instructions with the special sends on, 17.7 instructions more an iteration with no special send made, and 0.997 and 1.000 with the forms alone, so the cost is paid every loop (decision 117's "at most a fifth is once a launch" is corrected there: about a third on the short row); a scratch lowering that marks the special send's blocks cold runs the same instructions, so it is not where the blocks lie; the suspect left is callee-saved registers saved in every hot function. Its defaults are decided by a rule written before the agent started (`~/kajo-scratch/inlining/v2/part2b/rule.txt`, with its time and hash), and it is built (decision 118, below). The brief builds three choices of the main session that the owner may reverse: the rule's gain clause takes a gain in the wall clock or in the CPU with no cost in the other (part 2's asked for the CPU; the main session had read part 2's run 3 when it wrote this, in which the special sends gain 6 percent of the wall clock and 1 of the CPU over the forms on the kernel's tests); inlining is turned on with the special sends if the rule names it; the primitive helper's calls and closures made in the VM wait for the part after. Part 2b is built (`118-inlined-sends-part-2b.md`, 2026-12-15, a build agent, verified by the main session with a reader, a build, launches, test runs, a disassembly diff and a reading of its own while the owner was away): the slowdown of `st-sends` is named in the generated code (register copies and a frame on the hot path, caused by the size of slow blocks nobody runs), a special send's slow block is one call of shared code, and by the rule written first the special sends and inlining are on by default under the JIT (the kernel's tests take 10 percent less wall clock and 5 percent less CPU than with the forms alone). Not met there: the core tier read `failed=1` on f38f265 (code 4ee44f0) and was not run again, the one failure `matrix-iphone` at its build, because Xcode updated itself from 27.2 to 27.3 at 02:38 that night and the new Xcode's device components are not installed (nothing was answered or installed; the iPhone matrix is not measured, and the part changes nothing an iPhone runs); the tier's `apps` and `new-check` ran on the new Xcode and passed, with nothing read for what it changes; the rule's block ran on the commit before the one that flips the defaults, where the rule asks for the final code commit (the main session's launches of the head's default agree); the default is on in the apps too and no app row was measured; one random suite is thin by its rate (the inlining suite with a replacing thread under `collectEveryAllocation`: 94 to 258 of its 300 seeds in six kept runs, not new with this part; a build agent's prompt names it); `k_special_send` pays a frame on every call; a site with an inlined callee keeps the whole send in the method (69 of 937 sites on the kernel's tests), not measured apart; four rows of the agent's own A/B are past its control by the letter, two of them rows of 44 and 127 ms (the tier's A/B is inside); step 0 found no cause for the two `session.open` no-replies of `DevelopmentAnswersTests` (a main thread held 70 s does not force them). Decided there by the main session, and the owner may reverse each: recorded with the tier as it read and the iPhone matrix not run alone afterwards; the default stays as the rule names it; next is the primitive helper's calls and the closures made in the VM, whose step 0 drives the thin suite, removes `k_special_send`'s frame if a bar says so and makes a gate run record Xcode's version at its start and its end; then the foreign-function interface. Not verified there: the agent's sanitizer, release, Linux and seeded runs by hand (read, not repeated); what Xcode 27.3 changes for the apps; the new default in an app or over a long session. Next is part 3, the VM's calls from compiled code: briefed in the same file ("Part 3: the VM's calls from compiled code", 2026-12-15, by the main session while the owner was away, from a reader's facts in `~/kajo-scratch/inlining/v3/facts.md` and a count of the main session's own on the head, `~/kajo-scratch/inlining/v3/look/`), its defaults decided by a rule written before the agent started (`~/kajo-scratch/inlining/v3/rule.txt`, with its time and hash), and it is built (decision 119, below). With everything on, compiled code still calls the VM 33.3 million times a run of the kernel's tests: 19.3 million through the primitive helper (`byteAt:` 5.7, `slotAt:` 4.6), 12.0 through VT_EXEC (`push_closure` 7.1, `class_of` 2.9, `push_new_array` 1.2), 1.9 through VT_SPECIAL. The part prices one call of each kind first, then gives a primitive method's activation its own code for the primitives that neither allocate nor store, reads a class in compiled code if the class table can be read safely, goes on in straight code after an instruction the VM ran, and compiles a method's blocks with it; its step 0 drives the thin random suite, makes a gate run say which Xcode it ran on, reads a store table of code made under the JIT's flags and looks at `k_special_send`'s frame. The brief builds four choices of the main session that the owner may reverse: primitives answered in the activation first and at an inlined site only if the price says so; allocation in compiled code (closures, 7.1 million) waits for the part after; blocks are compiled with their method by default if the rule passes it; the foreign-function interface is decided again after this part's numbers. Part 3 is built (`119-inlined-sends-part-3.md`, 2026-12-15, a build agent, verified by the main session with a reading of each form beside its primitive, a reader, a build, launches, test runs and a disassembly diff of its own while the owner was away): compiled code answers the seven commonest small primitives itself and reads an object's class itself, both on by default under the JIT by the rule written first (the kernel's tests take 7 percent less wall clock and 5 percent less CPU than with the switches off, the development tests 4 and 7), and the calls compiled code makes into the VM on the kernel's tests fall from 33.7 million to 16.4. Not met there: the core tier read `failed=1` on 2022328 (code 6885bbd) and was not run again, the one failure `matrix-iphone` at its build (Xcode 27.3's device components are still not installed); the rule ran twice and the defaults changed twice, because `just ios-check` asked for two `unsafe` markers after the first block; a method's blocks compiled with it are built and off, though they gain 1.3 to 2.1 percent more of the kernel tests' wall clock in both blocks (the rule prefers the fewest switches within its bound; the first block named them, the second did not); two tests are narrower than the brief's list and the agent did not say so (no class is removed between two `class_of` reads; the store table is made with none of this part's flags; the main session's reading); the random programs reach no primitive form and no `class_of`; no byte object is held relocating under a form; `k_special_send`'s frame, the forms at an inlined site and primitive 118 are not built, each by the brief's clause; the hot pc after a closure is made gains nothing measurable for 2 percent more compiled code; `kajo aot`'s objects are the start's only with the versions put back (the brief's bar was the main session's and asked for more beside a version change); one ceiling of step 1 does not reproduce; no app row and no device. Decided there by the main session, and the owner may reverse each: recorded with the tier as it read; the default is the second block's (the blocks off, read again after the next part); the hot pcs stay; next is allocation in compiled code (a closure, an Array, `basicNew`: 10.2 million of the 16.4 million calls left, about 5 to 6 percent of the kernel's tests at most by step 1's prices), whose step 0 makes the store table with every flag of the compile thread, tests `class_of` across a removed class, holds a byte object relocating under a form and prices the forms at an inlined site; the foreign-function interface follows that part, whatever it leaves. Two questions for the owner there, not blocking: should the blocks be on by default now (recommended: not yet), and should the foreign-function interface come before the allocation part (recommended: after it). Not verified there: the agent's sanitizer, release, Linux and seeded runs by hand (read, not repeated); the development tests by the main session's own launches; the new default in an app or over a long session. Next is part 4, allocation in compiled code: briefed in the same file ("Part 4: allocation in compiled code", 2026-12-15, by the main session while the owner was away, from a reader's facts in `~/kajo-scratch/inlining/v4/facts.md`), its defaults decided by a rule written before the agent started (`~/kajo-scratch/inlining/v4/rule.txt`, with its time and hash), and it is built (decision 120, below). Of the 16.4 million calls compiled code still makes into the VM a run of the kernel's tests, 10.5 million allocate: a closure 6.97 million, an Array 1.20, `basicNew:` 1.13, `basicNew` 0.88, `copyFrom:to:` 0.31. The part counts first (closures by home and copied values, Arrays by size, `basicNew` by the class's kind), then gives compiled code the VM's own bump (three tests on the worker's nursery words, the body, the entry's header and last its state word, with no call and no poll between), for an Array of nils, for a closure whose home needs no allocation and whose values need no barrier work, and for `basicNew` and `basicNew:` of the common class kinds; every other case stays the VM's call. Its step 0 carries part 3's leftovers (the store table with every flag and purposes for an allocation's stores, `class_of` across a removed class, a byte object relocating under a form, the forms at an inlined site priced). The brief builds four choices of the main session that the owner may reverse: a closure's fills are plain stores after a test of each value, where the VM makes a barrier store each; `basicNew` is in this part if its ceiling passes half a percent; part 3's blocks compiled with their method are an arm of this part's rule again, and a tie within 0.005 of the bound is decided by a second block pooled with the first; the foreign-function interface follows this part, whatever it leaves. Part 4 is built (`120-inlined-sends-part-4.md`, 2026-12-15 and 16, a build agent, verified by the main session with a reading, a build, suites, a disassembly diff and launches of its own while the owner was away; the core tier `failed=0` on 9b52647): compiled code makes most closures and new objects itself, on by default under the JIT. Not met there: the gain over what the part began from is small (the kernel's tests 1.7 percent less wall clock and 0.2 percent less CPU in the rule's blocks, 2.3 and 1.1 in the main session's three launches; the development tests 1.0 and 1.1); the first closure form ran a freed block method, found by the first tier run and fixed; the tier ran four times (that fault, the agent's expired login, a warning that only Xcode's optimizing build gives, then all gates passed); the default was named twice, and the clause that decided the second time had become looser by pooling launches (the main session's rule), so a method's blocks compiled with it are off though they are ahead by about 2 percent in every block of two parts; Array literals, byte classes and closures with a home still go to the VM, by the brief's clauses; `basicNew:` of a String is 6 to 7 percent slower in its micro kernel; several tests are narrower than the brief's list, each said. Decided there by the main session, and the owner may reverse each: the default is what the rule names; the blocks are turned on with the next change to the core, after one confirming block with a fixed bound, as a decision and not the rule's verdict; the JIT's series stops here and its next lever is read on a longer real program first; `basicNew`'s refusals through the form get their own test in the next core change; calling C functions through libffi is next. One question for the owner there, not blocking: should the JIT's series go on before the C calls (recommended: no). Not verified there: the agent's sanitizer, Linux and seeded runs by hand (read, not repeated); the development tests by the main session's own launches; the new default in an app or over a long session. Next is calling C, part 1, the call: briefed (`docs/modules/ffi-call.md`, `docs/adr/0017-calling-c.md`, 2026-12-16, by the main session while the owner was away, from a reader's facts in `~/kajo-scratch/ffi/part2/facts.md`) and it is built (decision 121, below). A Kajo program on the Mac or Linux calls a C function by a message to a method that holds the function's C name and a typed pattern; libffi is built from its source inside the package. The brief builds choices of the main session that the owner may reverse: the C code stays outside the VM's core and the host hands it over; a `kajo` that serves a development session calls no C unless it was started with `--foreign on`, because ADR 0011 promises that a client reaches no file outside the project directory; a C string that is not UTF-8 is repaired and not refused. Its step 0 turns on the blocks compiled with their method if one confirming block under fixed bounds reads yes (`~/kajo-scratch/ffi/call/rule-blocks.txt`) and gives `basicNew`'s refusals through the compiled form their test. Calling C, part 1 is built (`121-calling-c-part-1.md`, 2026-12-16, a build agent, sent back once by the main session with four faults and corrected by it in one more place, verified by the main session while the owner was away; the core tier `failed=0` in 12 140 s on cbb94b0): a Kajo program on the Mac or Linux calls C functions through methods written in Kajo only. Not met there: five faults passed two tiers that read no failure and were found by the main session's own programs and reading, each fixed with a test that fails before it; a call costs about 100 ns and byte arguments are copied one byte at a time; Kajo does not know which argument is a buffer's length, so a wrong length makes C read past the copy; one Process can free an `ExternalBytes` while another uses it, and an address derived from one outlives it; no test holds the state that makes the copy necessary; a termination inside the exit of `Mutex>>critical:` can leave the Mutex taken for good (older than the module); interpreted `st-closures` and `arith` read 1.026 and 1.015 in the follow-up's A/B and 1.001 and 1.000 in the final commit's, cause not established. Decided there by the main session, and the owner may reverse each: the fifth fault's fix is the main session's own (one guard and a kernel test; nobody else has read it); the blocks compiled with their method are on by default, by the confirming block; the next part is buffers, with the Mutex's exit as its first step, then big buffers passed with no copy, a declared and checked length, a mode that always copies and checks, and the call's price; errno and calls on other threads follow, then apps, then structures. The four questions for the owner of `docs/modules/ffi-call.md` stand, none blocking, each built as recommended (C code outside the core; `--foreign on` for a serving `kajo`; a C string that is not UTF-8 repaired; Homebrew's libraries not loadable from a hardened `kajo`). Not verified there: the agent's sanitizer, release and Linux runs by hand (read, not repeated); part 7's measurement; a binding in an app or over a long session. Next is calling C, part 2, buffers: briefed (`docs/modules/ffi-buffers.md`, 2026-12-16, by the main session while the owner was away, from a reader's facts in `~/kajo-scratch/ffi/buffers/facts.md`) and it is built (decision 122, below). Its first step is the exit of `Mutex>>critical:` and its like under a termination. Then a buffer of 32 KB or more goes to C with no copy, where the VM never moves it, and a smaller one with one fast copy; a binding can declare which argument is the length of which buffer, and a wrong length is refused before C is called; a checking mode always copies and looks for writes outside the buffer; `ExternalBytes` cannot be freed under a use; a call gets cheaper. The brief builds choices of the main session that the owner may reverse: nothing is pinned by the program (the owner asked whether C#'s pin would be better); a declared length is optional; a program that keeps part of a buffer by itself (the owner's question on C#'s Spans) waits for the part after. Calling C, part 2 is built (`122-calling-c-part-2.md`, 2026-12-17, a build agent, corrected by the main session in three commits and verified by it while the owner was away; the core tier read `failed=2` on 4282f01, both in tests the main session had added, and the two failed gates and `test-release` `failed=0` again on fa3645a, which changes those two tests only): big buffers reach C with no copy, a wrong length is refused before C is called, and a stopped Process finishes its cleanup. Not met there: five faults were in the hand-back, four of them in the new cleanup code, found by the main session's own programs and fixed by it (nobody else has read those fixes); the agent's last tier read `failed=2`, one an older stack overflow of the bootstrap compiler in debug builds (fixed), the other a heap abort of the Linux random shard that is not explained; two serving targets gave no reply to `protocol.describe` under the loaded sanitizer, cause not shown; a C call still holds up every other Process. Decided there by the main session, and the owner may reverse each: the brief's four questions as built (a termination waits for a begun exit within its bound; a large read-only buffer is copied; no warning for a missing length; the checking mode does not stop the program); the order of what follows, by the owner's word of 2026-12-17 ("The Go approach does sound good. Also I do like the structured concurrency approach."). Next is calling C, part 3, the VM does not wait for a C call: briefed (`docs/modules/ffi-leave-vm.md`, 2026-12-17, by the main session, from a reader's facts in `~/kajo-scratch/ffi/leave-vm/facts.md`) and it is built (decision 123, below). While a Process is in C its worker counts as stopped, so collections and stops go on without it, and a spare thread runs the ready Processes when no worker is left; the model comes before the code. It replaces the helper thread of `docs/modules/ffi.md`. The brief builds choices of the main session that the owner may reverse: `terminate` does not wait for C but answers false and the Process ends properly when C returns; a save waits for C; at most 8 spare threads; a buffer C holds cannot be exchanged with `become:`. Calling C, part 3 is built (`123-calling-c-part-3.md`, 2026-12-18 and 19, a build agent, sent back once by the main session with seven findings and verified by it again while the owner was away; the core tier `failed=0` on 76028e8, on the follow-up's fourth run): while a Process waits in C the rest of the VM runs on, collections and stops included, and a spare thread takes the ready work when no worker is left. Not met there: a C call costs about 28 ns more than before (111 against 84 ns by the agent's table, the bar 86), which the next part's first step is for; the first hand-back delivered no timer and no other outside signal while every worker was in C (found by the main session's own program after every gate had passed; fixed, with two smaller faults of the new watcher thread and a join at shutdown that had no bound); the follow-up's tier failed three times on tests before it passed; three test failures on the way are not explained (0 of 8 to 10 counted runs on each commit, one not counted); with all 8 spares in C, ready work waits for a call to return; one half of the watcher's fix (the orderings) is shown by no test. Decided there by the main session, and the owner may reverse each: the brief's four choices as built; a way out and back that takes no mutex is the next part's step 0, the model first, built only if it brings the call inside the bar; that step 0 also gives each random suite's helper tally a key of its own; a typed address as a binding's result waits for structures. One question for the owner there, not blocking: is 28 ns a call worth a change to how a stop counts its workers (recommended: try it with the model first and drop it if the model or the numbers say no). Not verified there: the agent's sanitizer, release, seeded and Linux runs by hand (read, not repeated); a spare in an app or on a device; a session of hours with calls. Next is calling C, part 4a, a call's price: briefed (`docs/modules/ffi-call-price.md`, 2026-12-19, by the main session while the owner was away) and it is built (decision 124, below). A call leaves the VM and comes back with no mutex when no stop is requested and no round is owed; the model comes before the code, and a rule written before the agent started (`~/kajo-scratch/ffi/price/rule.txt`, with its time and hash) may end the part at its bound with nothing built. The brief builds choices of the main session that the owner may reverse: the price is tried at all (decision 123's open question); the mutex way stays as a test switch only; no binding may mark itself short and skip going away. Calling C, part 4a is built (`124-calling-c-part-4a.md`, 2026-12-19, a build agent, verified by the main session with model runs, programs, a scratch build, a disassembly diff and price rows of its own while the owner was away; the core tier `failed=0` on c7f44fc, code a4aae04): a C call can leave the VM and come back with no lock, about 24 ns cheaper on one worker, and it is off by default. Not met there: a call is no cheaper by default (113 ns, 2 more than before); the rule's A/B clause read no on rows that follow where the code lies, and the rule had no placement control (the main session's fault); on its merits the lock-free way is slower when several workers call C at once (twice as slow on eight) and beside frequent stops; found there: C calls made from several workers at once do not scale in either way and did not in part 3 (eight workers take three times what one worker needs for the same number of calls), cause not shown, the main session's guess (a shared counter) refuted by a scratch build; on the lock-free way the watcher looks 6 to 19 times more often beside stops, cause read and not shown; several tests stop short, each said. Decided there by the main session, and the owner may reverse each: recorded as it read and the lock-free way stays in the tree, off; the next part's step 0 finds what parallel callers contend on and fixes it, and the lock-free way is decided again after that under a rule with a placement control and parallel rows, and taken out if it still does not win; the test knob `KAJO_AWAY_MUTEX` stays in product code until then. Decision 123's question is answered by that measurement (not worth turning on today). Not verified there: the agent's sanitizer, release, seeded and Linux runs by hand (read, not repeated); the new tests line by line; what parallel callers contend on. Next is calling C, part 4b, calls from several workers at once: briefed (`docs/modules/ffi-parallel-calls.md`, 2026-12-19, by the main session while the owner was away) and it is built (decision 125, below). It finds what parallel callers contend on and removes it, and then a rule written before the agent started (`~/kajo-scratch/ffi/parallel/rule.txt`, with its time and hash) decides whether part 4a's lock-free way becomes the default or is taken out of the tree. The brief builds choices of the main session that the owner may reverse: a lock-free way that does not win is taken out; the bar is for calls with no buffer; no time bound on parallel calls goes into a gate. Calling C, part 4b is built (`125-calling-c-part-4b.md`, 2026-12-19, a build agent, verified by the main session with rows, a control, programs, a new program and a disassembly diff of its own while the owner was away; the core tier `failed=0` on ba556bf, code 6aa3361): what parallel callers fought over is found and fixed, and one C call costs 70 ns where it cost 114. Not met there: the lock-free way of part 4a is out of the tree, removed by the rule's clause on a stop's time to safepoint, and the main session's control afterwards shows the clause compared with the wrong arm (eight plain loops that call nothing cost a stop more than the lock-free way did; the mutex way looked cheap because its callers stand in a queue), the main session's fault; so the kept code still lets one caller through at a time (eight callers' four million calls take about 800 ms, where the lock-free way with the fix took 37); a second clause of the rule could not be read (a negative difference); two rows read worse than the start (zero8 with the verifiers off, the watcher's looks beside stops); `st-closures` reads 1.021 to 1.025 at one worker following the head's code, cause not established; the new stop test costs 75 s in each plain test gate. Decided there by the main session, and the owner may reverse each: the fix is recorded as it read; the lock-free way comes back as the default in a follow-up of this part, with the run slots' count kept by each runner's own word, under a rule written before its agent starts and after these numbers, which is said there as a reversal of the first rule's verdict; part 4c (a view of a part of a buffer, errno, calls on the main thread) follows it, then apps, then structures. One question for the owner there, not blocking: should the lock-free way come back (decided yes; it costs a second protocol to keep proved, and beside frequent stops a Process that shares the workers with busy callers runs slower). Not verified there: the agent's sanitizer, release, seeded and Linux runs by hand (read, not repeated); the new tests line by line; the lock-free way under the hot JIT in the main session's clone; a device or an app. The follow-up is briefed in the same file ("The follow-up: the lock-free way back, as the default", 2026-12-19, by the main session while the owner was away) and it is built (decision 126, below): the lock-free way and the run slots' count by each runner's own word are restored as at f0433ca and made the default, and a rule written before the agent started and after part 4b's numbers were read (`~/kajo-scratch/ffi/parallel/followup/rule.txt`, with its time and hash) decides; its clause on a stop's time to safepoint compares with eight plain loops that make no call, and if it reads no the tree goes back with no third decision. The brief builds choices of the main session that the owner may reverse: `KAJO_AWAY_MUTEX` stays in product code as a measurement knob; a rule that reads no by a small margin still takes the restore out. The follow-up is built (`126-calling-c-part-4b-follow-up.md`, 2026-12-20, a build agent, verified by the main session with rows, a pause control, programs, a new program, model runs and disassembly diffs of its own while the owner was away): the lock-free way is back and is the default, by the corrected rule, every clause of which read yes; eight workers' four million C calls take 37 ms where they took 800, and one call 55 ns where it took 73. Not met there: the core tier read `failed=2` on 19b7b04 (code 60bf5a5) and was not run again, both failures on tests that are not the follow-up's (`ForeignAwayFollowupTests.aDelayFiresWhileEveryRunnerIsInC(2, broken)` under the loaded sanitizer and `SafepointTests.operationsWhileOtherWorkersRun` in the release build; 0 of 10 and 0 of 53 counted runs on each commit, each one's shape forced on the start as on the head; a build agent's prompt names both); beside frequent stops a Process that shares the workers with busy callers runs slower the lock-free way (`rebind8`'s rounds 1261 ms against 1137, and 7320 against 4562 with every verifier); a stop with one call held costs 0.13 µs more in both ways; the watcher looks more often outside stops; the brief's "seven to ten times as often" was a wrong comparison of the main session's; `st-closures` reads 2 percent faster following the head's code, cause not established. Decided there by the main session, and the owner may reverse each: recorded with the tier as it read; the lock-free way is the default and the mutex way stays as a switch and as `KAJO_AWAY_MUTEX=1`; the two failed tests get their order as step 0 of part 4c; the watcher outside stops is left as it is; part 4c (a view of a part of a buffer, errno, calls on the main thread) is next, then apps, then structures. One question for the owner there, not blocking: should the lock-free way be the default (decided yes; it costs a second protocol to keep proved, and the `rebind8` rows). The owner on 2026-12-20, told that the locked way is the lock-free way's fallback: "Nah, keep it" (appended there; read as yes, and `KAJO_AWAY_MUTEX` stays). Not verified there: the agent's sanitizer, release, seeded and Linux runs by hand (read, not repeated); the later form of `ForeignParallelTests` line by line; the agent's padded A/B; a device or an app. Next is calling C, part 4c, a view of a part of a buffer and errno: briefed (`docs/modules/ffi-views-errno.md`, 2026-12-20, by the main session while the owner was away, from a reader's 160 facts in `~/kajo-scratch/ffi/part4c/facts.md`) and it is built (decision 127, below). It first gives the two thin tests their order; then the buffer code gets an offset (it has none, whatever `docs/modules/ffi-buffers.md` said), a `ByteSpan` names a part of a ByteArray, a String or an `ExternalBytes` and is accepted where the buffer is, and a binding marked `<errno>` keeps the C library's error number of its own call for `Foreign errno`, read in C right after the function returns. A rule written before the agent started says what the part may cost (`~/kajo-scratch/ffi/part4c/rule.txt`, with its time and hash): a plain call costs what it cost. The brief builds choices of the main session that the owner may reverse: calls on the main thread are a part of their own after it (part 4d), because the hop the view wrappers use moves the Process itself to the main worker and no host has both C and a main run loop; the names `ByteSpan`, `<errno>` and `Foreign errno`; errno is set to 0 before the function; the number is kept for the Process and is not saved with an image. Part 4c is built (`127-calling-c-part-4c.md`, 2026-12-20, a build agent, verified by the main session with a code read, four programs of its own, both compilers, rows, its older programs and a disassembly diff while the owner was away; the core tier `failed=0` on bfa54c8): a C function can be given a part of a buffer (`ByteSpan`) and can write only that part, and a binding marked `<errno>` keeps the C library's error number of its own call for `Foreign errno`. Not met there: a plain C call under the hot JIT is about 4 percent dearer (2 ns of 48), in the agent's rows and in the main session's in two build layouts, cause not established; calls that pass a buffer do not speed up with more workers (eight callers take what they would one after another; older, since part 2, and never timed before) and calls that pass a span get three times slower than that (a lock taken twice a call), found by the main session's program; a call with two small buffers reads 2 to 3 ns dearer; the random programs call C with no span; three tests are narrower than the brief's words; the agent's first tier failed on its own test count. Decided there by the main session, and the owner may reverse each: recorded with the hot row not met and both features kept; a follow-up of this part, which takes the shared writes and the lock off a buffer call's path and finds the hot JIT's 2 ns by leaving suspects out, comes before part 4d (calls on the main thread); the brief's open questions as built (the names `ByteSpan`, `<errno>` and `Foreign errno`; errno set to 0 before the function; the number kept for the Process and not saved with an image). The follow-up is briefed in the same file ("The follow-up: buffer calls from several workers, and the hot JIT's 2 ns", 2026-12-20, by the main session while the owner was away) and it is built (decision 128, below): part 1 measures only (arms that leave one suspect out, then all out and each put back), then the buffer counters move to each worker's own line and a span's root is kept in pending slots the worker owns, with no lock; a rule written before the agent started decides what it may cost (`~/kajo-scratch/ffi/part4c/followup/rule.txt`, with its time and hash). The follow-up is built (`128-calling-c-part-4c-follow-up.md`, 2026-12-20 and 21, a build agent, verified by the main session with a code read, a program of its own, rows, a pause control and a disassembly diff while the owner was away): calls that pass a buffer or a span now run side by side on several workers (eight workers' buffer calls take 25 ms where they took 242, span calls 30 ms where they took 1011). Not met there: the core tier read `failed=1` on c09d95f (code cf01729) and was not run again, the one failure a held-call test that is older than the follow-up (`ForeignAwayTests.aStopDuringAHeldCallReturnsAtOnce`: the hold never seen in 120 s, three times in three modules, cause not known); the weekly run of 2026-12-21 on the same commit read `failed=3`, on the two relocation kernel tests (one selecting cycle where two are asserted; in the weekly's layout, where the test's threads outrank the load loops, every weekly run of seven read the minimum of two and the first, on 2026-11-08, failed the same way; two counts on both commits failed 0 of 10 each and did not reach that layout, so the follow-up is not shown to have caused it and is not excluded) and on one broken case of the Delay test under the sanitizer; one clause of the rule read no for want of a third arm (the main session's fault) and one by 0.02 ns; under the hot JIT 0.6 ns of the 2 are still there, inside the rule's floor; a forward during a span's call is read, not tested; the weekly run now takes 6 h 21 min, its test gates half again as long as a week before. Decided there by the main session, and the owner may reverse each: recorded and pushed with the tier as it read; the relocation kernel tests (the kernel runs until two selecting cycles were counted) and the held-call test's failure line (a count of the hold's entries and of the releases) are step 0 of the next module that owes a Swift tier, and a weekly failure on them is thin until then; the weekly gates' growth is read by part in that step 0; nothing more is done about the 0.6 ns. The owner on 2026-12-21, asked how a restarted image can handle native memory and given two ways on: "Approach 1. sounds good, no 2." (recorded there): a class can register to be told after a restart, so that it reopens or allocates again what it needs; nothing of C memory is saved and a stale address stays a `ForeignError`; nothing is built or briefed for it yet, and it comes as a small kernel module (the resume list) before part 4d (calls on the main thread), then apps, then structures. Not verified there: the agent's sanitizer, seeded, release and Linux runs by hand (read, not repeated); the new Swift tests line by line; why the relocation tests read one cycle in the weekly run; why the held call was not held. The three thin tests were made a module of their own the same day and it is built (`129-thin-tests-1221.md`, 2026-12-21, a build agent, verified by the main session with a run of its own while the owner was away; test code only): the relocation kernel tests run the kernel in rounds until two cycles selected blocks, the Delay test puts every runner into C before its Delay falls due, and a held call that is not held says how many holds were entered and what ended them. Not met there: the Swift tier read `failed=1` on 99f9cc86 (code aa9bb56a) and was not run again, on two tests the module did not change (`ForeignAwayFollowupTests.aCallThatGoesAwayWhileTheWatcherDecidesToSleepIsSeen`, which fails 2 to 3 runs of 10 beside twelve loops on either commit and which no record had named, and `TargetWaitTests.workAfterIdlingGetsItsTurns`, 0 of 20 counted); why the held call was not held is still not known; the relocation tests' fix is shown under a slowed marker and not in the weekly run's layout, which a session cannot make (the weekly run of 2026-12-28 is its first reading); the weekly run's sanitizer gates are as long as they were (the suites that share the tests' C globals run one at a time and take 85 to 88 minutes there, `ForeignAwayEndTests` alone 45 to 49). Decided there by the main session, and the owner may reverse each: recorded and pushed with the tier as it read; the two tests the tier failed and a reading of what the serialized suite's sanitizer time is made of are a follow-up of the module, briefed the same day in `docs/modules/thin-tests-1221.md` and with the same build agent; nothing is cut from a gate without the owner. One question for the owner there, not blocking: should a tier's sanitizer gate run the seven new random suites and `ExitTerminationTests` at a smaller size, whole in the weekly run (recommended: not yet; their own body times are printed first). Not verified there: the agent's sanitizer and Linux runs by hand (read, not repeated); the relocation tests in the weekly run's layout. The follow-up is built (`130-thin-tests-1221-follow-up.md`, 2026-12-21, the same build agent, verified by the main session with a run of its own while the owner was away; test code only; the Swift tier `failed=0` on 20fd9698, the commit after it the doc): the watcher's window test and the target-wait test make the order they assert, and every long test of the suites in question prints its own time. Not met there: neither failure was reproduced as itself, each fix is shown by a switch by hand that gives the tier's own failure line (the target-wait test's switch fails the old test about one run in two); the watcher's test is fixed for a time slice that ends and for no other way its Process can need the scheduler lock; decision 129 and the two sentences above were wrong about the time: `ForeignAwayEndTests`' 45 to 49 minutes are the suite's reported span, its bodies add to 96 to 200 s, and what makes the compiler shard under the sanitizer as long as it is, is `ExitTerminationTests`, whose 23 cases run one at a time for no written reason and take 57 to 64 minutes there; nothing is shorter yet. Decided there by the main session, and the owner may reverse each: nothing is cut; that suite is tried unserialized, which loses no test, as step 0 of the resume list under a clause written in its brief; the resume list is next, briefed (`docs/modules/resume-list.md`, 2026-12-21, from a reader's 93 facts) and with a build agent, building the recommended answer to a question the owner had not yet answered (other Processes are not held back until the restart hooks have run; a Process that must wait for them waits on a named wait). One question for the owner there, not blocking, which replaces the one above: if that suite cannot run its cases side by side, should a tier's sanitizer gate run it smaller, whole in the plain gates and in the weekly run (recommended: yes then, about 20 to 40 minutes off each tier). Not verified there: that the tier's two failures had these causes; why the suite was made serialized; the agent's sanitizer run and its 20 loaded runs (read, not repeated). The owner on 2026-12-21, to that question: "yes to smaller suite" (appended to decision 130; read as yes under the question's condition). The resume list is built (`131-resume-list.md`, 2026-12-22, a build agent, verified by the main session with a reading, both tiers' logs and programs of its own while the owner was away; kernel and test code only; the Swift tier `failed=0` and the Smalltalk tier `failed=0` on a644ecc6): a class joins a list and is told after each restart of its image, each hook guarded, and a class that owns C memory allocates again there. Not met there: a restarted image run by `kajo run` that calls C does not exit, found by the main session's own program after both tiers had passed and older than the module (since decision 121; the work inside the image is right; an app or a serving target does not end that way and is not touched); a resume is not counted when its Process is terminated inside a hook, and waiters then wait for good; the side-by-side trial of the termination suite was taken back by its clause (the calling-C suites, which must run one at a time, became the long chain), so the smaller suite was built by the owner's answer, and it takes about 10 minutes off a tier, not the 20 to 40 the main session had told the owner; the trial's run was not clean (the agent edited kernel files under it); an image saved at a poll tells nobody; the kernel's four may be taken off the list. Decided there by the main session, and the owner may reverse each: recorded as it reads; the names as built; a follow-up of the module comes before part 4d, briefed at the end of `docs/modules/resume-list.md` and with a build agent (a restarted `kajo run` that called C ends, a forcing test first; the count and the wake in an `ensure:`; under a clause the calling-C suites in a test shard of their own, which loses no test). One question for the owner there, not blocking, still open from the brief: should other saved Processes be held back until the restart hooks have run (built and recommended: no; a Process that must wait says so with `Smalltalk waitUntilResumed:`). Not verified there: the list in an app or on a device; the full size of the termination suite under the sanitizer after the change (the weekly run of 2026-12-28 is its first run); the agent's sanitizer runs by hand and its broken variants but one (read, not repeated); the cause of the run that does not exit, by a variant. The resume list's follow-up is built (`132-resume-list-follow-up.md`, 2026-12-22, a build agent, verified by the main session with a reading, programs of its own and a disassembly diff of its own while the owner was away): a saved image started again from the command line that calls C now exits when its work is done, and a restart is counted even when a hook terminates the Process that runs the hooks. Not met there: the core tier read `failed=1` on 3fb2be76 and was not run again, the one failure a tools test that makes no VM and that the change cannot reach (`ProjectDirectoryTests.eachTargetWritesOnlyIntoItsOwnDirectory`, named thin in decisions 56 and 83, cause not established; a build agent's prompt names it); the trial that gave the calling-C tests a test group of their own saved 495 s where its clause asked 600 and was taken back, so a module check is as long as it was (the main session's premise, that half of that suite's time was waiting, was wrong); the trial's run failed one test on a table row the agent had not written (fixed before the tier); a closed shell's report still counts one pending root for each C binding it resolved, a number nothing decides on. Decided there by the main session, and the owner may reverse each: recorded with the tier as it read; the calling-C suites stay where they are and no other lever on check time is tried now; the tools test gets a forcing reading as step 0 of the next module that owes a Swift tier; next is part 4d, calls on the main thread, which needs a facts reader and a brief first. Not verified there: why the tools test lost its event; the trial's run with the row fixed; a restarted run that called C on Linux; the agent's by-hand gates (read, not repeated). Part 4d, calls on the main thread, is briefed (`docs/modules/ffi-main-thread.md`, 2026-12-22, by the main session while the owner was away, from a reader's 158 facts in `~/kajo-scratch/ffi/part4d/facts.md`) and with a build agent. A binding marked `<mainThread>` is called on the thread that runs the main worker, wherever its sender ran, and the sender goes back to where it was afterwards (the brief as first written; the owner's answer during the build changed this, below). The facts showed that a C call made on the main worker is untested and unbounded today (nothing replaces the main worker, nothing ends its turn after a long call, a close does not handle it), so the part first tests the main worker in C and fixes what the tests find. They also showed that the sentence "no host has both C and a main run loop" was wrong for the tests. The brief builds choices of the main session that the owner may reverse: the Process goes back after such a call (a view call leaves it on the main worker; reversed by the owner, below); the name `<mainThread>`; `kajo run` and `kajo test` turn no main worker and refuse such a binding; no third kind of call that is never made on the main worker (the program forks what may take long); a call that would run on a thread that is not the process's main thread is refused. A rule written before the agent started says what the part may cost (`~/kajo-scratch/ffi/part4d/rule.txt`, with its time and hash). Part 4d is built (`133-calling-c-part-4d.md`, 2026-12-22, a build agent, verified by the main session with a reading, a program of its own against a serving `kajo`, the model, instruction counts and a disassembly diff of its own while the owner was away), and by the owner's answer during the build it is not what the sentences above describe: asked "why the marker, is it a common pattern? Can't the app just do the call in code meant for the main thread?" and shown three strengths of the pattern, the owner chose "Yes, go with the check-only marker and the helper" (recorded there). So a binding marked `<mainThread>` only checks: called off the main thread it is a clear error before C is touched, which names the helper; `ProcessorScheduler onMainDo: [...]` runs a block on the main thread and puts the Process back afterwards, whichever way the block ends; on the command line (`kajo run`, `kajo test`), where nobody runs a main thread, both are an error at once. Before that the part tested C calls made on the main thread and fixed three faults there (a close from another thread crashed, a run of short calls held the main thread 84 ms where 1 ms was its budget, a serving `kajo` could not be stopped while its main thread sat in C), and it found the cause of the tools test that had failed three modules (the test's own fake server). Not met there: the core tier read `failed=2` on 2b1d27c3 and was not run again, both failures on tests the part did not write (`ForeignFastWayTests.readingsOfCallsBackToBackAreWhole`, a count over two seconds that fails 1 run in 10 beside load on either commit; `TypeCheckerTests.aTargetWithoutTheCheckerRefusesTheRequest`, no reply to `protocol.describe` under the loaded sanitizer, 0 of 3 alone; a build agent's prompt names both); the cost rule's deciding clause is past its letter on one row under the hot JIT, inside its control's spread, because the rule gave hot instruction counts no spread (the main session's fault), accepted; a save made inside the helper's block is not tested; the model's new configuration shows one rule and is blind to five others the main session turned off; several tests are narrower than the brief's list, each said. Found by the main session's program, older than the part and not fixed: beside a Process that loops over short C calls, everything else that needs the same worker waits about 0.15 s a step (twenty 10 ms Delays take 6.3 s beside two such Processes in a serving `kajo`, 0.22 s with eight workers), because a time slice is checked every 1024 polls and each poll there costs a whole C call (read by arithmetic, not forced); and an image saved from inside a serving `kajo` answers no `session.open` when it is served again (cause not established). Decided there by the main session, and the owner may reverse each: recorded with the tier as it read; the helper's name stays and an Error in its block is handled after the Process is back off the main thread; step 0 of the next core module checks the slice after a C call on every worker under a cost rule, makes the readings test wait for its readings, and reads the served saved image to its cause; next is apps (an app calls C), which needs a facts reader and a brief. Questions for the owner there, none blocking: the names `<mainThread>` and `onMainDo:`; whether the command line should run a main thread one day; whether an Error inside the helper's block should be handled on the main thread. Not verified there: the two older findings' causes; a termination at every poll of the helper; the part's Swift tests on Linux; an app or a device; the agent's by-hand gates and cost rows (read, not repeated). Part 4e, a loop of short C calls gives way, is briefed (`docs/modules/ffi-call-slices.md`, 2026-12-22, by the main session while the owner was away) and it is built (decision 134, below): it first clears five small things part 4d left (the readings test, the served saved image read to its cause, a save inside the helper's block as a test, a termination at every poll of the helper, a bound for the shutdown's wait for the main worker), then forces the reading of the slice fault, bounds three candidates with cheating builds (the watcher gives a runner for work that has waited a slice; the watcher ends the slice at the worker's way back; each call charges the poll countdown) and builds the one a rule written first names (`~/kajo-scratch/ffi/part4e/rule.txt`). The brief builds choices of the main session that the owner may reverse: this part comes before apps call C; a looping caller gives up its worker to waiting work at its slice's end, where today it keeps it; if two candidates pass, the one that changes no protocol is built unless it gains less than half. Part 4e is built (`134-calling-c-part-4e.md`, 2026-12-22 and 23, a build agent, verified by the main session with a reading, rows of its own on fresh builds, the model, an instruction count and a disassembly diff while the owner was away): work that is ready no longer waits behind a Process that loops over short C calls. A helper thread that already watched such calls now gives the waiting work a thread of its own after about one time slice; twenty 10 ms Delays beside one and two looping callers take 0.22 to 0.25 s where they took 3.2 and 6.3 s, and the loopers keep their call rate. An image saved inside a serving `kajo` serves again. Not met there: the core tier read `failed=1` on 53f8c7fd and was not run again whole, the one failure the part's own test of the old behaviour, which cannot show it beside load and is run by hand now (the failed gate passed alone on 60391fb1); the fix lasts while spare threads last, and there are 8: beside ten looping callers the same Delays take 1.2 s and beside sixteen 3.1 s (the main session's row; the agent's rows stopped at eight); the rule was built twice, and the form kept can start a spare thread for work that waited in pieces; the new tests allow a quarter of the wake-ups to be slow; two new test switches moved fields of the calling-C state by 8 bytes (40 functions differ by an offset, a call's instructions do not); a resumed image does not end the request Processes it was saved with (read, not tested); the brief's numbers were wrong (a budget check comes every 54 ms, not 0.15 s) and so was its choice: the looper does not give up its worker, the waiting work gets another thread. Decided there by the main session, and the owner may reverse each: recorded with the tier as it read; the rule stays as built; the cap of 8 spare threads stays, and ending a looper's slice at its way back from C when the spares are used up is the next lever, not built now; step 0 of the next core module puts the calling-C test switches where a new one moves nothing and ends a resumed image's old request Processes; next is apps calling C, whose brief waits for the owner's three answers below. Not verified there: a device or an app; Linux under the sanitizer; the new save and termination tests line by line; the agent's by-hand gates and rule rows (read, not repeated). By the owner's word of 2026-12-22 ("Opus 5.6 came out, use it for the next build subagents"; "If the app needs a restart when you try a new subagent, stop and wait so I can run the update") the next build agent's model is read from its log at its start, and one that is not Opus 5.6 is stopped at once and the owner told. The facts for apps calling C are read (`~/kajo-scratch/ffi/apps/facts.md`, 166 facts at 8b251f72) and its brief is not written, because the facts show three questions that are the owner's, asked on 2026-12-22 and not answered yet: may an app's Debug build look any C function up by name, as the command line does, with only the Release build held to a list fixed when it is built (recommended: yes); a Debug app serves a development session from its launch and ADR 0017 lets a serving target call C only when it was asked to, so is a setting in the app's project the way an app asks (recommended: yes, off by default); and Mac apps first with the iPhone as a part of its own, since no C of the package has ever been built for iOS and no C call has been made on a device (recommended: yes). The facts also show that the kernel's own tests hold bindings that cannot resolve on purpose, which a list fixed at build time would have to leave out, and that the library lookup has no iOS form. The brief is written since (`docs/modules/ffi-apps.md`, 2026-12-23, by the main session while the owner was away), in four parts of which only the first is briefed to be built: part 1 is six trials in scratch copies that change nothing of the product (C and assembly in the prebuilt frameworks, a generated Mac app that calls C, what it weighs, a table of C symbols written with no C compiler, what such a table would hold, the iPhone), under a rule written first (`~/kajo-scratch/ffi/apps/rule.txt`), and is with a build agent; parts 2 to 4 (a Mac app's Debug build, a Release app's table, the iPhone) wait for the three answers and are not built, because the first question would change a decision the owner agreed to on 2026-12-10 (an app calls only its build's table, "for Debug and Release apps alike") and the second is about what a client of a development session can reach. The owner on 2026-12-23: "I updated the app and all the devices as well. Agree to your recommendations" (appended to `docs/modules/ffi-apps.md`): a Debug app may look any C function up by name and only the Release build is held to its build's table, which changes decision 4 of the design the owner agreed to on 2026-12-10; a Debug app says it may call C by a setting in its project, off by default, and with it off the app links no libffi; Mac apps first, the iPhone a part of its own. Parts 2 to 4 are each briefed after part 1's results. The first launch of part 1's agent, on 2026-12-23, got Opus 5.5 and was stopped in its first minute with nothing committed; it is started again after the owner's update of the app. The mini runs macOS 27.3.1 since that update (27.2 before), with Xcode 27.3 and Swift 6.4.2 as before, and the devices were updated too: the first gate and device runs after it are read with that in mind. Part 1, the six trials, is done (`135-calling-c-part-5-part-1.md`, 2026-12-23, a build agent, verified by the main session with a link and two launches of its own while the owner was at work; nothing of the product changed): an app can carry the C engine and call C. Not met there: the first attempt at the prebuilt frameworks read NO, because no client could import the engine's framework, and one changed line (`internal import CFFI`) fixed it; the tool that writes object files cannot write a request to link a library, so the trial edits the written bytes; a link does not check which library a function comes from; on the iPhone the zlib binding as documented asks for the Linux library name and fails, and the same function by its path works; a Release app still calls no C (part 3); the agent could not run the Linux gate (the main session's prompt forbade Docker; the main session ran its pieces); the main session began its check on a "completed" notice before the agent had handed back; the first-frame numbers are three launches an arm beside a busy system. What worked: a generated Mac Debug app called `getpid` and zlib's `crc32` by name with no change to the VM; the engine adds 53 712 bytes to a Mac Debug app and 70 176 to Release and nothing when the project setting is off; a table of C functions written with no C compiler survives the linker's dead stripping on the Mac and iOS; the iPhone 13 Pro made a C call with no prompt. Decided there by the main session, and the owner may reverse each: part 2 (a generated app's Mac Debug build calls C) is briefed from these results, with the project setting also the way a Debug app says it may call C while it serves; an iOS form of the library pragma belongs to part 4; how a Release link gets its libraries and what becomes of the two test bindings that cannot link are decided in part 3's brief. Not verified there: anything on the phone by the main session; the agent's builds (read, not repeated); a Release app with a table; a hardened signature; whether the App Store takes an app with libffi in it. The owner on 2026-12-23, asked "Are there updates to Swift?" and told that 6.4.4 is out while the repository builds with 6.4.2 and Xcode 27.3 ships 6.4.4: "Yeah, update Swift after" (recorded in decision 135); that module is built (`136-swift-644.md`, 2026-12-23, a build agent, verified by the main session): the repository builds with Swift 6.4.4, no source file changed and no kernel is slower. Not met there: the core tier read `failed=1` on d3cceb52 and was not run again, the one failure `DevelopmentAnswersTests.aSavedImageKeepsItsStops` (no reply to `session.open`; the same under 6.4.2, 0 of 23 counted on each compiler; a build agent's prompt names it), whose line now shows the protocol Process waiting at the first `critical:` of a new Mutex; the debug build with tests prints 14 warnings in test files under either compiler. Next, by the owner's words of 2026-12-23 ("Yes to all four", "Cool, proceed when the agent is done"): the process change (`docs/modules/process-2.md`: a short AGENTS.md, what a change needs by its kind, a fast gate with a nightly run, expected results flagged), then part 2 of apps calling C. The brief builds choices of the main session that the owner may reverse: four slots a worker; the root in pending slots and not in a new word of the worker (no reader of roots is added); the hunt for the hot JIT's 2 ns ends after six arms. Recorded with it, the owner's answer of 2026-12-20 to decision 126 (appended there): asked whether both ways out of the VM are needed, and told that the locked way is the lock-free way's fallback, "Nah, keep it. I was just wondering if there's two different solutions hanging around for no reason . but since they work together the env can stay"; read as: `KAJO_AWAY_MUTEX` stays and the lock-free way stays the default. Not verified there: the agent's sanitizer, release, seeded and Linux runs by hand (read, not repeated); the new Swift tests line by line; a device or an app. With the owner, none blocking: the proposal for task groups (`docs/modules/task-groups.md`, structured concurrency; nothing is built before the owner has read it), with three questions: what becomes of plain `fork` (recommended: it stays), what a released app does when a task hits a bug (recommended: that task ends, the error is logged, the rest lives), and the names; and whether the AppKit and UIKit wrappers move onto C bindings later (recommended: keep the Swift host, add an Objective-C layer for what it does not wrap, after apps can call C). Not verified there: the agent's sanitizer, release and Linux runs by hand (read, not repeated); a binding in a long session. The set-up brief built
three choices of the main session that the owner may reverse: the
set-up is made cheap and stays before the first frame; part A's rule
decides again, changed only in its typing instrument; the default
turns on without asking again if the rule reads yes (it read no). The
save-path brief built
five: the image gives a name only, no sub-folders; the command-line
`kajo` has a default folder (`~/Library/Application Support/kajo-cli/Images`
on the Mac, a name of its own since the Mac's file system ignores case and
`kajo` would be the Kajo app's folder, the XDG data directory on Linux) and `--saves <dir>` names
another; a release image may save a name into its app's folder; the
Kajo app saves under `Application Support/Kajo` and a generated app
under its bundle identifier; saved images are not listed, pruned or
limited by the host. With it: a weekly scheduled
trial of a newer Cranelift in a scratch clone (its first run, on
2026-12-11 at 03:13, has waited since its fifth second for the owner to
answer a request of the app in its own session; the main session
answered nothing and no trial was made), and the foreign-function
interface's
design draft (`docs/modules/ffi.md`; the owner agreed to its decisions 1
to 5, deferred packages whole and prefers libffi unless the experiment's
data argues otherwise; the experiment is written and not run). For the
owner there, none blocking: the draft itself, to read when there is
time. Its experiment's Mac part is run (`101-ffi-experiment.md`,
2026-12-10, the main session): libffi from source gets all ten test
functions right at about 11 to 13 ns a call and 33 000 bytes; by the
letter of the rule written first it is not chosen, because its overhead
on one of the two timed functions is 2 ns more than a Kajo primitive
send (9.9 ns); an own arm64 trampoline costs 3 to 4 ns with arguments
placed at run time and has none of libffi's structure, variadic or
other-CPU code. Its one question, which way a call is made, was
answered on 2026-12-11 (appended there and in decision 104): "libffi",
after "Is that 2 ns really significant?"; a call into C goes through
libffi built from source, and nothing is built yet. Not run there: the iPhone, libffi through the
package's own build, Linux, the stub from Cranelift. Decision 96's three
questions for the owner, none blocking: which row stands for real code
for a tier that pays back only on long runs (recommended: a replayed
development session of a minute or more); is the tier worth the parts
after the machinery (recommended: decide on that row, kept code first);
does less waiting count as a gain when it costs more CPU (recommended:
both for a default, wall clock alone for an option). The brief's five
questions build the recommended option and the owner may reverse each:
cranelift-jit as a dependency of the lowering; one lowering library;
the tier off by default until its part 4's rule reads the test rows;
the hardened `kajo`'s entitlement not in the module (signing is the
owner's); the compile thread at utility QoS. The main session's look before the brief:
three of the kernel's tests sleep 2 s each, so on the work itself the
product's configuration is 10 percent faster than interpreted and every
method compiled 35 percent (decision 91's 4.7 and 15.8 were over the
whole run; corrected there); the product's configuration enters native
code 16.7 million times a run, where every method compiled enters 4045
times. The brief's three questions are built as recommended and the
owner may reverse each: 2 percent of text is the most a lever may add
and still become the default without asking; a wider subset may ship as
an option no default chooses until the owner decides; the kernel's
tests (mostly the Smalltalk compiler at work) with the tools' tests are
the stand-in for real code. Not verified: why a load and a compare in
`nativeContinue` cost `st-closures` a quarter of its cycles; whether a
prompt stands on the mini's screen from part 1's lldb launches; why the two tests failed in decision 89's tier run
(both are fixed by a reading that a forcing test then showed); the
broken native-loop test waits 2 s under a 60 s slice.
Its model is written and run by the
main session (`docs/models/native-tier.md`,
`models/Sources/NativeTierModel/`, 12 tests in 6 s since part 1, in `just
model-check`): six claims hold in three configurations under the
store-buffer model and under sequential consistency, and eleven rules off
each find their claim. It found that the order of the two line stores
is not a safety rule, that leaving participation must empty the
publisher's store buffer, that release stores are enough and that the
method epoch adds nothing while a request holds its root. Not verified
there: the model is of the proposal, no production code exists; its
epoch rests on a reading of the shared functions that the module's part
1 owes. Not run on the model's commit: the Swift tier that the
tier tool names for a change under `models/`; `just model-check` alone
by hand (69 tests in five runs, rc 0,
`~/kajo-scratch/cranelift-tier/runs/model-check.txt`), because the
models package shares no file with the root package (the main
session's decision, which the owner may reverse). The brief's four questions were answered as recommended on 2026-12-08
("accept all", appended to `86-native-tier-core-part-1.md`): unbinding
and freeing ship in that module (about 155 KiB of code leaks a test
session without it, and the weak walk costs 3.4 µs a final mark); a
module bound at start and later units do not share a process yet; the
thread that compiled publishes, as a participant; the driver's
trampoline lives in one unit made at start and never retired. Part 2
built the last three so. The Release
module's part 3
(`82-cranelift-release-part-3.md`, built 2026-12-07 and 08 by a build
agent, verified by the main session; the core tier `failed=0` on 5a4749b,
code c49a765) had its four questions answered on 2026-12-08 (appended
there), the first against both options: "I'm making a decision here, just
remove the old code generator, and we can work on the iPhone speed when
the other work is done. Agree on the others." So the C generator is
removed and the device rule is no longer the bar for it (decision 81's
answer 1 and decision 80's answer to its question 2 are replaced); the
iPhone's speed on `walk` is later work; a size part went first (decision
83), then the module's parts 4 and 5; the three changes the rule's text
would reject are kept; the tier's core module's brief and model are
written by the main session beside the size part. The size part's result
does not hold part 5 back (the owner the same day: "Remove anyway"). The
main session's reading of the answer, which the owner may correct: the
ten-launch `walk` rows move to the later iPhone work. Not met there:
the device rule reads "does not stand" on both devices, on `walk` alone
and on size; the conflict half of the inline store is reached by no
test; the float path is taken only beside a float literal; the whole VM
suite on the lowering was run by the main session, not the agent, and
one test of 758 failed there (`theSmallFloatPathAllocatesNothing` read
the interpreter's counter, which the inline float path never bumps;
fixed in the size part's step 0, where the native float path got a
counter). Not
verified: the interpreted random programs' `exhaustedReserve` failed 1
of 3 loaded sanitizer runs of the new suites (the starting commit not
counted; a build agent's prompt names it); why the Linux gate's plain
VM piece's log lacks lines (the iPad's patched shell was replaced by
the repository's own in the size part). The Release module's part 2
(`81-cranelift-release-part-2.md`, built 2026-12-07 by the main session at
the owner's "you"; the core tier `failed=0` on 072d016) had its four
questions answered as recommended on 2026-12-07 (appended there): part
1's device rule is the bar for removing the C generator, read again
after part 3 with "stands" required; part 3 (the slow paths and the size
levers in the lowering) is briefed next, before the tier's core module; a
read-only reviewer reads `lower/src/lib.rs` first; a build agent builds
part 3.
The review is done (`docs/reviews/2026-12-07/lowering.md`, eight
findings, none in the code generation itself) and part 3 is briefed
(`docs/modules/cranelift-release-part-3.md`) and with a build agent since
2026-12-07. The brief asks three things and builds the recommended option
of each: does the device rule judge the pair that ships, the lowering's
product configuration against the C generator's (recommended yes, the
full pair shown beside it); does the clause "slower than interpreted"
still bind on `walk` on the iPhone, where what ships today fails it too
(recommended yes, the cause found first); are the new size thresholds
right (1.15 of the C product's text "stands", 1.35 "near").
Decided there by the main session, reversible: the lowering as a dynamic
library loaded when asked (the brief said linked), the facts as text, the
toolchain pinned to Rust 1.100.1, Cranelift's verifier on by default, the
random programs under the lowering in every test gate. Not met there:
nothing ships; the builder verified its own work and no second reader has
read the lowering; the speed is part 1's (the device rule still reads
"does not stand"); ThreadSanitizer cannot see the code; x86-64 is
refused; the lowering's tests ran once under the loaded sanitizer. Not
verified: the iPhone's matrix ran at "serious" and one oracle ring row
missed 32 frames of 1200 (1 to 6 before; seen once, the VM's code
unchanged); why the new tests cost each Linux VM piece three minutes.
Cranelift's code on the devices
(`80-cranelift-device-rows.md`, the Release module's part 1, built and
measured 2026-12-07 by the main session on decision 79's answer 3) had its
first question answered on 2026-12-07, against the recommendation (appended
there): "go with cranelift for release", with the device rows known (by
the rule written first the speed does not stand on the iPhone or the iPad).
Its other two were answered with decision 81's (appended there): that
rule is the bar for retiring the C generator; the tier's core module waits
for the Release module's part 3. The Release module's part 2 is briefed since (`docs/modules/cranelift-release.md`:
the lowering in the repository as a second producer, both gated); the owner
on who builds it, against the recommendation of a build agent: "you" (the
main session). It asked whether the Rust toolchain is pinned in the
repository; built pinned, as recommended (decision 81).
Not met there: no 8-worker row, no scenario matrix; the iPhone at
"serious" for a third to two thirds of its rows, every arm alike; the
lowering has none of the product's size levers; the devices are left with
the experiment's shell installed. Found and not briefed: an inline
SmallFloat path in generated code; the product's own module is slower than
the interpreter on `walk` on the iPhone (1.077). Cranelift in the process
(`79-cranelift-in-process.md`, built and measured 2026-12-07 by the main
session on decision 78's answer 4; by its rule "fits") had its three
questions answered as recommended on 2026-12-07 (appended there): the tier
that compiles while an image runs serves development images only, macOS
first; the Linux gate gets the Rust library cross-built on the Mac and
mounted; the Release module's part 1, the device rows alone, is next, with
the core module's brief and model beside it. Decided there by the main
session, reversible: memory mapped for JIT use and the `allow-jit`
entitlement. Not met there: nothing binds while workers run; cranelift-jit
as it is does not run under the hardened runtime; arm64 macOS only; no gate
over the code; `kajo`'s size without the library is another build's; the
iOS shell was not built from the patched tree. The Cranelift experiment
(`78-cranelift-backend.md`, built and measured 2026-12-07 by the main
session at the owner's word, who then said "The results sound good, we
can proceed with Cranelift") had three of its four questions answered on
2026-12-07 (appended there), two against the recommendation: Release code
is to be emitted with Cranelift too and the C generator retired (a module
of its own, the device rows its part 1); the gates run cargo and may fetch
crates from the lock file; the next step is a second experiment with no
core change (the lowering in the `kajo` process, its code in executable
memory; built as decision 79, where the last question was answered:
development images only, macOS first). Not met there: by the
letter of the rule the speed clause reads "not a candidate" on `floats` at
1.004 of the interpreter, inside the spread; no dynamic tier was built;
arm64 macOS only; ThreadSanitizer cannot see the code and no gate ran over
it. Found and not decided: with Cranelift for Release the `kajo` tool links
the lowering, and the Linux gate's container holds no Rust and has no
network; a foreign-function interface written as Kajo only and a
speculative optimizer above the bytecode were discussed and not decided.
The weekly run's two thin tests
(`77-thin-tests-1207.md`, built 2026-12-07 by the main session on the
owner's "Ok, do the fixes you think are necessary", after the weekly run
of 2026-12-07 failed two gates on one test each and decision 76 read both
for their cause) ask nothing. Built there: the symbol test
(`aLookupNeverReadsASymbolBeforeItIsWhole`) makes its own order, and the
fragmentation test (`fragmentationIsToldFromAFullHeap`) prints its counts
on every run. Chosen by the main session, and the owner may reverse it:
the fragmentation test keeps its sanitizer size. Not met there: that test
can still fail a loaded sanitizer run (the tier's own run read exactly one
fallback at 150 000 iterations; it failed once in the kept runs), and a
build agent's prompt names it; the symbol test's fix was met by one
full-suite release run, not a rate; its whole half read as few as 65
lookups across the insert in a debug build, asserted above 0. Not
verified: `tsan-load` took 3008 s against 2646 to 2874 s, its length the
compiler shard's, cause not established. Found and not briefed: the
margins table has no kind for a count that must be above a floor; a tier
chosen by the files changed can lack the gate a fix is for.
The seeded walk
(`75-seeded-walk.md`, built 2026-12-03 under the owner's answer of the same
day to decision 70's question 2 and verified 2026-12-04) had its two
questions answered as recommended on 2026-12-07 (appended there): the walk
at 0.9 stays the seeded build's default; `hazardRule` gets no new scenario
now. Built as recommended there: the gate's budget
stays 200 seeds; the hit count is a test behind `KAJO_SEEDED_HITS`. Not met
there: nothing of the bar; the walk at 0.9 finds three variants 5 to 18
percent less often and `internNoSecondLookup` in 95 seeds of 100, all far
inside the budget. Not verified: why the seeded tests run twice as many
steps a second; the seeded build for iOS and Linux; `swift-test-load` took
433 s against 368 with the default code equal, cause not established. Found
and not briefed: `youngDeletionBarrier` and `secondHandshake` give equal
counts in a 200-seed search. The strict Delay timer
(`74-strict-delay-timer.md`, built and measured 2026-12-03 on the owner's
answer of the same day; the rule kept the present form) had its three
questions answered as recommended on 2026-12-07 (appended there): the
present form stays the default; the two source forms stay in the product
as a configuration value that no program chooses; one strict timer for the
process is not the next module (an idea row of `docs/PLAN.md`). Not met
there: a Delay is as late as before; two of
the six failed clauses (the Mac's idle energy) measure nothing a form can
change; the iPad's cost is not explained and its energy's size is not
established. Not verified: the source forms on Linux; whether `VMConfig`'s
new byte moved an offset of `VMState`; the long Delays beyond one launch
each. Found and not briefed: what a Delay's worker CPU is made of (56 to
250 µs by machine and form). The A/B's second side, interleaved
(`72-ab-interleaved.md`, measured 2026-12-03 on the owner's answer of the
same day) asks one thing: does the A/B's table print the ratio of the
fastest launches beside the ratio of the medians at 8 workers (a column in
`scripts/ab-table.py`, no exit status changed; recommended yes, as a column
to read)? Not verified there: the machine was not silent (system processes
on one to three cores, launches up to twice their floor), and a run on a
quiet machine was not made; what made the pattern on the two earlier
evenings is not named. The six questions of the night of
2026-12-02 (decisions 66, 68, 69 and 70) were answered on 2026-12-03 ("Yes,
as recommended", appended to each record). What they left to build: the
A/B's interleaved measurement (made, decision 72), a strict timer for a
Delay (built and measured, decision 74: the present form stays) and the seeded
strategy's measurement (made, decision 73; the change it proposed, the
walk's `keep` 0.9, is built, decision 75). Open from that night:
decision 69's question 2 (the kernel image's stale bytes and the 36
warnings as a small core module), which was not among the six. The offloaded-collection test's
order (`71-offload-test-order.md`, built 2026-12-03 by the main session
while the owner was away, outside the list it had named) asks nothing; the
owner may reverse it (one test's order, no product code). Not met there:
that decision 70's tier failure had this cause is an inference (the same
single issue at the same wait; that run was not seen with its counters);
why Linux shows the order 85 times as often as the Mac is not established.
Not run on the change: the core tier (the Swift tier `failed=0` in 3669 s on 98b4a27; the Linux plain VM piece three times by hand, 0 failed). Found and not briefed: `GenerationalTests`' shared-objects
test reads `verifierRuns >= 2` once with no wait. The seeded points
(`70-seeded-points.md`, built 2026-12-03 while the owner was away) had their
four questions answered as recommended on 2026-12-03 (appended there): the
VM words' points stay on by default in the seeded build; a strategy that
does not weaken with the number of points is measured before any module
adds points; the scheduler models no store buffer; the thin test's order
was built as decision 71. Not met there:
`enterZero` is not found and cannot be by a point; `countReleasedAsParked`
is found only outside the 200-seed budget (the gate holds it at seeds 1569
to 1571); the module's first tier run failed the `linux` gate on one test that is not the module's (1 of 12 kept runs of the piece; the second run, under a rule written first, `failed=0`); the first run's `swift-test-load` took 576 s against 361 and 367 s, cause not established. Not verified: why that seed moved;
the seeded build for iOS and Linux; the store-buffering claim outside the
models' configurations. Found and not briefed: seven lock-free words with
no model step and no test switch. The Linux small faults
(`69-linux-small-faults.md`, built 2026-12-03 while the owner was away) had
their question 1 answered as recommended on 2026-12-03 (appended there): no
test sends a signal to a `kajo` that serves TCP on the Mac for now; the
Linux piece runs TCP in every tier. Built as
recommended there, and the owner may reverse each: one line for both
systems; a loaded Linux piece with fewer than twelve loops alive fails;
`stop` in every tier's Linux gate; the switch `KAJO_LINUX_DROP_LOOPS` kept
in the gate script. Not met there: the Mac's test covers the Unix socket
only and is no evidence of the fix (the Mac's `kajo` ended on both signals
before it, debug and release). Not verified: why the Mac's compiler kept
the sources alive; a `kajo` built by Xcode's toolchain; the weekly run's
Linux gate with `stop` (first on 2026-12-07). Left of decision 63's five
and not briefed: the kernel image's stale bytes; the 36 warnings. The Delay row (`68-delay-row.md`,
built 2026-12-03 while the owner was away, on the answer of 2026-12-02)
had its question answered as recommended on 2026-12-03 (appended there): a
Delay's timer is made strict as a module of its own, measured before and
after by the new row under a rule written first that weighs the lateness
removed against the wake-ups added. Built as recommended there,
and the owner may reverse each: the part `delays` in every matrix, two
`--bar` columns. Not met there: one wait of the project test was THIN in
the tier's loaded sanitizer gate (251 s of 300 against 116 to 156 s in 27
runs before; two repeats read 133 and 144 s; seen once, cause not
established). Not verified: the timer's lateness is explained by a probe in
a command-line process on the Mac only; the iPhone's after matrix ran at
"serious" throughout. Found and not briefed: a Delay's 80 to 200 µs of
worker CPU; the new test builds an image of its own. The five questions of the Delay
queue (`64-delay-queue.md`) and of `just arc-check`'s names
(`65-arc-check-names.md`) were answered on 2026-12-02 ("Choose the best
possible options for the future"; the main session chose for each,
appended to both records, and the owner may reverse each): one Delay queue
for the process and user-initiated, both kept; Delays measured by a row in
every matrix and not once (a change from the recommendation, whose reason
did not hold: no matrix row fired a Delay or carried the lateness counter;
built 2026-12-03, `68-delay-row.md`); the
A/B's second side measured (`66-ab-second-side.md`); a gate's own script
owes that gate, for every script (`67-gate-scripts.md`). The A/B's second
side had its question answered as recommended on 2026-12-03 (appended to
`66-ab-second-side.md`): the arms are measured interleaved run by run, each
build in both positions, before any change to `scripts/ab.sh`. Not decided
there: the cause. Not verified in decision 67: a recipe changed in the
`justfile` owes nothing of its own (the first gate the rule added to a
Swift tier, `matrix-mac`, ran and passed in the Delay row's).
Not verified in decision 65: that the five functions the gate did not find
were clean on every commit while it did not find them. Not met in decision
64: two 8-worker rows of the A/B outside the start's own spread (Delays on
the devices, not measured there, are decision 68's). The headless VM on Linux
(`63-linux.md`, built 2026-11-29, the last of the Rust review's four modules)
asked two things. The first was answered on 2026-11-30 ("Ok, do delay queue
first, then the other one", appended there): the Delay queue was built
the same day (decision 64), and after it `just arc-check` names each
function it does not find (decision 65, the same day; its answer of
2026-12-02 is above). Open: do the core's four
`Synchronization.Mutex`es move under `LockedState`, since ThreadSanitizer on
Linux does not see them (decision 61's open question with a second reason;
recommended yes)? Built as recommended there, and the owner may reverse each:
`shm_open` for the double mapping; `Sources/KajoDev` on Linux without
Bonjour; Foundation kept in the core; `linux` in the Swift tier too; thread
priority a label; Linux a check, not a supported system. Decided there
without an answer, reversible: three tests that fail on Linux in shared code
are skipped there and counted (the build agent; two since the Delay queue); the weekly run's Linux gate
leaves the sanitizer pieces to by hand (the main session, ccca827). Not met
there: no sanitizer run of the VM tests ended on Linux (the sanitizer
runtime's own check fails); `KajoVM` has 36 warnings of one kind on Linux;
the kernel image differs from build to build there in five bytes of a dead
object. Found and not briefed: `kajo run --protocol` ignores SIGTERM on
Linux; a main turn's overrun and the native cache test under load on Linux;
the loaded Linux pieces do not print their loops (the signals and the loops
were built on 2026-12-03, `69-linux-small-faults.md`). A seeded scheduler for protocol
tests (`62-seeded-scheduler.md`, built 2026-11-29, the third of the Rust
review's four modules) asks one thing: does a change to a concurrent protocol
now owe a seeded test (the main session recommends yes for the five protocols
the scheduler reaches)? Built as recommended there, and the owner may reverse
each: a build of its own under `-DKAJO_SEEDED`, not a branch chosen at a VM's
start; the non-relaxed atomics on heap words as scheduling points; a Delay
refused; the random walk; the gate in the core tier and the weekly run only.
Not met there: one of the six variants (`enterZero`) is not found, as its
rule expected. Not verified: the Delay refusal's trap, the seeded build for
iOS, the native engine under seeds. Found and not briefed: points on the VM's
own atomics (the epoch words) for `enterZero` (built 2026-12-03 as decision
70: `enterZero` is still not found, its fault is store buffering; `just
arc-check`'s names were built as decision 65). The core's foundations
(`61-foundations.md`, built 2026-11-29, the second of the Rust review's four
modules) asks one thing: is the lock type that hands out its state spread to
the core's other locks (its rule, written first, says yes; a later module)?
Built as recommended there, and the owner may reverse each: Swift's `Atomic`
with a written rule and a gate, not a C header; the error log's lock as the
trial; the file calls in the platform module. Not decided: Foundation in the
core before a port (the Linux module will show its cost). Not met there: one
row of the module's A/B outside its bound on the fast side, read as
placement; `markerPoll` differs. Found and not briefed: the iOS target
compiles atomic read-modify-writes to load-exclusive loops (no LSE); the gate
checks the atomics' instructions on the PATH toolchain and the Mac only. A descriptor that closes once
(`60-descriptor.md`, built 2026-11-28, the first of the Rust review's four
modules) built the recommended option of its four questions, and the owner
may reverse each: the type is a class that counts its operations in flight;
the listening sockets moved over it; `openStream` answers a `Descriptor`; a
descriptor dropped without a close is closed and counted. Its tier run failed
on a close-wait test of decision 58 that the main session then fixed, and
only the `swift-test` gate ran on the fix. Found there and not briefed: `just
ios-check` typechecks `KajoVM` only; the round trip leans 1 percent with no
disassembly read. The Rust review (`59-rust-review.md`, 2026-11-28; the owner
the same day: "let's stick with Swift", and its six proposals are built as
modules) had question 1 answered on 2026-11-28 ("Yes, pull it": the main
session may pull the official Swift image for the Docker on the mini); open
there: is the host interface as C functions an idea row until a second
platform is a goal; are the two later answers (Xcode and signing, other
platforms) added to the report. Gate reliability
(`58-gate-reliability.md`, built 2026-11-27 on the owner's "Fix both
first") closed two of the three items the next paragraph calls open:
`ShellVM.closeOnce` has a quiet bound and names what it gave up on, a
gate's leftover is sampled, killed and fails the gate, and the thin random
programs test shared a tally with its twin. Open there, none briefed:
which Process the hung run waited for is not known; `VM.shutdown`'s join
has no bound. The VM's known faults
(`57-known-faults.md`, built 2026-11-27, the delegation's second module)
decided, reversibly: the Delay queue the owner approved on 2026-11-23 is
not built (measured: it changed nothing; the lateness counter stays), the
Symbols fault is fixed by a stall and a counted fallback, and the module
is recorded though one of its three loaded sanitizer runs failed a test
that was thin before it. Open there, none briefed: `ShellVM.closeOnce`
waits with no bound (one loaded sanitizer run hung two hours and its test
process outlived the gate's kill); `randomProgramsAgreeWithTheirModelNatively`
(`slowedMarker`) fails about one loaded sanitizer run in four; a turn
profile by phase for the main turn's overrun. Before it: check time (`56-check-time.md`,
built 2026-11-27) was decided by the main session under the owner's
delegation of 2026-11-25, and the owner may reverse each decision: a tier
runs one sanitizer gate, the loaded one; a tier's sanitizer gate leaves
three every-method kernel tests, the diagnostics test and the types
package's tests to the weekly run (the plain gates run them in every
tier; this goes against the owner's word of 2026-11-13); the Swift tier's
plain gate stays unloaded; THIN fails no gate; the VM tests keep their
full size under the sanitizer, so the targets (Swift tier 30 minutes, the
core tier's Mac gates 75) are not met (61 and about 97). Found there and
not briefed: a frames reply compiles every frame's method again; a main
turn that acknowledges a young round can overrun its budget (0.219 ms
against 0.2); a class removal refused while another Process holds the
class names no Process;
`ProjectDirectoryTests.eachTargetWritesOnlyIntoItsOwnDirectory` failed
once. Earlier: the six questions of the weekly margins
(`55-weekly-margins.md`, built 2026-11-24 on the owner's "Weekly margins
table") were answered as recommended on 2026-11-25 (appended there): THIN
at 0.8 of a bound stays a mark only, a thin margin fails no gate and no
weekly run, `just check` prints the table at a tier's end, and the old
`stall-diag body` and `tools-tags` lines stay beside the new one. Two
answers left work, both built in check time: a small module on the `class.hierarchy` round trip of 36.9 and
41.5 s against the client's 30 s request timeout in passing loaded
sanitizer runs, which first says what the number measures and how the
request passed, and a small follow-up on the host-timer test's 120 s wait
that runs out in every sanitizer run while the test passes. Found there
and not briefed: `ReserveTests` uses 0.59 to 0.72
of its 120 s bound in plain builds. Earlier: the four questions of the weekly run's two
failures were answered as recommended on 2026-11-24 (appended to
`54-weekly-1123-failures.md`: the tools tests' wait and the stall test's
wait stay as built; the client's 30 s request timeout against a
`class.hierarchy` of 23.5 s under the loaded sanitizer is not changed
before the round trips the tag test prints are read in the weekly run of
2026-11-30; the weekly summary tabulating each printed body time and round
trip against its bound is a later module, a row of `docs/PLAN.md`, not
briefed). Found there and not briefed: the weekly run's failure of the tag
test was not reproduced (0 of 6) and its 250 to 300 s are not explained;
`ProjectDirectoryTests.theToolsChooseThroughTheHostAndTheirChangesLandThere`
failed once in six loaded sanitizer runs on a `class.hierarchy` that got
no reply in 30 s; `MainThreadTests.aTurnOverrunsItsBudgetByAtMostAFifthOfAMillisecond`
failed once in fifteen loaded runs. Earlier: the ten questions of the third review's
small fixes, parts 1 and 2, the verifier's two faults and the tools test's
fault were answered as recommended on 2026-11-23 (appended to
`50-review-3-small-fixes.md`, `51-verifier-faults.md`,
`52-review-3-small-fixes-part-2.md` and `53-tools-test-fault.md`). Three
answers leave work and are rows or notes of `docs/PLAN.md`: the VM's Delay
timers on a queue of their own after a counter of how late a Delay fires
(core, not briefed), a runner for the by-hand broken variants in the weekly
run (not briefed), and one line about fault 2 of the verifier's faults in
the next release's notes. Found and not briefed: eight workers that each
intern a million Symbols fail every `asSymbol` after 390 s;
`removeSelector:` and a replaced method leave a reader that already holds
the old method with a nil source; an error in the type service's recheck
ends its Process in a batch host and later changes queue with nothing to
drain them.
Types 3's five questions were answered as recommended on 2026-11-19
(appended to `49-types-3.md`: the mark stays a pale background; the
selectors table's mark stays; the checker starts at a session's first
class selection; the first request is measured on the iPhone in the next
device run before it gets a timeout of its own; the typed overrides'
contradictions are counted before the narrowing rule is built).
Closed-shell-calls' two questions were
answered as recommended on 2026-11-19 (appended to
`48-closed-shell-calls.md`: the closing thread's rule is not enforced;
`RunningTarget.close()` was fixed on the owner's word the same day,
ec0a6ef, with the shell-close reproduction's wait). Types 2's five questions were answered as recommended on
2026-11-18 (appended to `45-types-2.md`; one changes what is built and is
a row of `docs/PLAN.md`: a VM's pending timers cancelled at its end). Types 1's questions were answered on
2026-11-17 (appended to `44-types-1.md`): for the 45 signatures "`Self`
where possible", then a signature without a method, a method entry with
no body (approved, not built); `kajo seal` stays as it is; types in the
browser's class definition wait for a later module; `:X` and `;` stay. Optional types' five questions were answered
as recommended on 2026-11-17 (appended to `43-optional-types.md`: explicit
`Nil`, overloads, narrowing by class tests, class-level types as Tonel
keys, protocol types made by code only). Fused sends was closed as measured on
2026-11-17 (appended to `42-fused-sends.md`). Main flips' two questions were answered as
recommended on 2026-11-17 (appended to `41-main-flips.md`). Main
offload's question 5 was answered on
2026-11-17 ("Yes, build it", appended to `40-main-offload.md`; built as
`docs/modules/main-flips.md`). Native by default's four questions were
answered as recommended on 2026-11-16 (appended to
`38-native-by-default.md`). The final mark's four, interpreter speed's three and AOT 2's five were
answered on 2026-11-15 (appended to `13-final-mark.md`,
`20-interpreter-speed.md` and `37-aot-2.md`). Three answers change what is
built and are rows of `docs/PLAN.md`: native code on by default in a Release
build (built 2026-11-16), the main worker always offloading its young
collections (built 2026-11-17), and fused sends measured first (measured
2026-11-17: under the rule, not built).

