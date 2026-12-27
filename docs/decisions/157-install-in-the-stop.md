# 157. A primitive checks in its own stop: what the brief had wrong, what was fixed, and an allocation that is not

2026-12-27. One build agent, four commits (f98a6306 to 2b478b77; the
last change to product code is 891817e9). The brief, what was measured
and what was built: `docs/modules/install-in-the-stop.md` ("As
measured", "As built", "The heavy checks"). Third build under step 4a of
`docs/PROCESS.md`: a review agent read the fix before any gate ran.
Checked by the main session under a rule written before the review's
findings, before any gate and before it read the diff
(`~/kajo-scratch/install-in-the-stop/verify-rule.txt`, the readings at
its end, the main session's own runs in `verify/`).

The lead (156): primitives 97 and 98 check a method and its class and
then stop the world with a retry, in which the worker can park for
another worker's class change; what they checked may be untrue when
they install.

## What is not met, first

 - **The brief's main case does not exist.** It said a method could be
   installed into a class reshaped in the wait, and so read past its
   object. Part 1 could not make it: the method being installed lies on
   the installing Process's stack, and the running-frame rule (IMG-6)
   refuses a class change that finds a method of the class in any stack
   word. The brief was written from reading and did not ask which rule
   already refused the order. Two more of its statements were wrong: a
   forward does not rewrite a stack (nothing on a stack is ever
   forwarded, by the same rule), and its list of the callers of a
   retrying stop was not whole: three more of them had the shape. What
   part 1 did find is smaller, and one thing is larger: below.
 - **An allocation after a class's size was read is the same fault and
   is not fixed.** `basicNew` (3, 4) reads the class's slot count and
   then allocates; the slow way of an allocation parks for another
   worker's stop in a loop, and a redefinition in that wait changes the
   count. The instance is made with the old count. The review showed it
   under `collectAtEveryAllocation` (2 instances of 1500 with another
   count); 0 in three runs of a million with no stress flag. By reading
   the same: `shallowCopy` (96), the address and structure answers of a
   C call, and 123, 127, 130 and 131 on a short String beside a
   `become:`. It is the allocation's slow path and wants a cost rule: a
   module of its own, next (`docs/OPEN.md`).
 - **The stop of an install is longer by the verifier's time, and the
   owner has not said yes.** `verifyHeapMethod` runs inside the stop of
   97: 274 microseconds for the kernel's largest method
   (`Compiler>>genInlined:in:on:value:`, 1699 bytes), where the stop was
   1; about 4.5 for the median method. The brief expected under 100 and
   set 1 millisecond as the point to stop and ask; the bar's rule
   allows the verifier's own time, so it reads met at 270 times the
   start. A development image only: a release image installs nothing.
   And since a removed class is refused outright (below), no order can
   show 97's checks in the stop at all: **no test fails if the verifier
   moves back out of it**. It is there so that the install does not
   lean on the running-frame rule and the checks have one place. The
   owner's to overturn.
 - **A refused call stops the world now.** 97, 98, 143, 167, 168 and 8
   made their checks before the stop and most refusals never stopped;
   each refusal is a stop now. Not measured beside a program that is
   refused often.
 - **A redefinition in a full heap can answer "the heap is full"**
   where it went on with freed entries, and keeps earlier versions that
   nothing else names alive until it ends. A refused attempt leaves the
   stubs it made; they are earlier versions to the next attempt until a
   collection frees them. Described, not built otherwise.
 - **Two places that can name a method are refused, not forwarded**: a
   worker's `kept` word (the allocation goes on with its own copy) and
   the result register (no forward rewrites it). Nothing in the product
   puts a method in either; the refusal is held by a broken variant.
   `Worker.primitiveMethod` naming a method the change removes was
   read, not shown.
 - **143 still makes a method for a removed class.** It goes into no
   dictionary. The build agent expects a debugger to need it; not
   tested.
 - **Four of the tests were not run against the starting commit**: the
   review's four failed on 77cdd53c's code, the first build's on
   3ba3f01f's with the seam.
 - **`tsan-load` is at 0.90 of its bound**: 9769 s of 10800 (9685 and
   9548 that morning). The compiler shard took 8812 s. The new suite
   builds its image for every test, and its longest wait there was 58.7
   s of 120.
 - The build agent's debug suites overlapped the last of its twenty
   release runs for about a minute. No gate or measurement ran then.

## What was found and fixed

Each with a test that makes the order and fails before the fix
(`Tests/KajoCompilerTests/InstallInTheStopTests.swift`, 16 tests; a
hook a primitive runs right before its own stop holds its Process until
another has asked for a stop).

 - **A removal after its class was removed answered success** and gave
   the emptied metaclass a new dictionary; two removals of one
   extension of a sealed class both answered success (98).
 - **A method was made for a class freed in the wait** (143): a method
   of a metaclass in no class table.
 - **`allInstances` answered another class's instances** (167, 168):
   with the class freed and another defined in the wait, `S class`'s
   instances were `{Newer}`.
 - **An object made read-only in the wait was exchanged** (8).
 - **A redefinition forwarded freed methods** (the lead of 156). In a
   nearly full heap a stub's allocation collected the earlier versions
   not yet reached: a debug build's assertion; in release 2 of 6
   versions forwarded with nothing said, or the process ended with
   signal 5. The versions are held from before the first stub.
 - **A removed class took a method on its class side** (the review),
   with no race at all: 147 seals the class it removes and 97 took it
   for any sealed class. Freed by 163, the metaclass's dictionary made
   the loader refuse the saved image ("a primitive (5) in a class that
   is not the kernel's"). 97 and 98 refuse a removed class and its class
   side.
 - **A redefinition left alone every earlier version that a root of its
   stop named** (the builder's lead, the review's finding): the set of
   methods "made here" began from all the stop's roots. A Process being
   forked for a method the change removed would have started it against
   the new shape: "instance variable 1 outside 0..<1", 3 of 3 before
   the fix. The set holds only what the redefinition made.
 - A refused `allInstances` promoted everything young first; it
   promotes nothing.

Rows IMG-15 to IMG-18; IMG-6 names the two tests that hold "a class
change beside a waiting install is refused". Five broken variants
(`OwnStopTestSwitches`). No model changed: no stop roots anything new
and no forward rewrites anything new.

## What was checked

All on 891817e9, files under `~/kajo-scratch/install-in-the-stop/`.

 - The new suite: release 20 of 20 by the build agent and 5 of 5 by
   the main session; debug once by the main session, which read one
   printed wrong outcome for each of the five switches.
 - The bar's rule, written in the brief before the numbers: the stop of
   97 for the largest method, seven rounds of 300 installs, aligned
   release builds, with a control. Start 1.0 microseconds, control
   0.96, final 274.3, bound 298 (`cost/raw.txt`).
 - `just arc-check` alone: green, no count changed.
 - The fast gate, thirteen gates: `failed=0`, 1864 s.
 - `tsan-load`: rc=0, 9769 s of 10800, no sanitizer report, five
   bundles passed.
 - `seeded` 305 s, `model-check` 66 s, `soak` 571 s: rc=0.
 - The suites the bar names and their neighbours, 88 tests in debug,
   and the kernel's `Live` tests, 21 of 21, with no expected result
   changed.
 - By reading: the running-frame rule looks at every word of every
   Process's stack and at a running worker's two registers; an
   argument of a send lies on the stack; native code keeps its values
   in the Process's stack across sends (read in
   `docs/modules/native-tier-core.md`, not in the lowering).

## What the review was worth

The review agent (twelve minutes, before any gate) found no fault in
the two fixes and three faults beside them: the allocation, the removed
class, and that the builder's own lead was a fault and not a note. The
builder's table of callers had called the allocation's stops sound: its
search was for a stop with the retry flag, and an allocation's wait is
a stop without the flag inside a loop.

## Not run

No fuzz run, no A/B but the bar's, no matrix, `test-release` not whole,
no device, on Linux the fast gate's `linux` alone. No night and no
weekly run has run it; the weekly run of 2026-12-28 is the first.

## The verifier in the stop: answered

Asked whether primitive 97's verifier stays inside its stop, the owner
on 2026-12-27: "Choose whatever makes sense for a production grade
implementation and future development PoV". The main session: **it
stays.**

 - The check and the install are in one stop, so nothing can change
   between them. Outside the stop the install is right only while
   another rule (a method on a stack refuses its class's change, IMG-6)
   stays as it is, and a later change to that rule would open the gap
   with no test to say so.
 - The price is small and bounded: 274 microseconds for the kernel's
   largest method, about 4.5 for the median one, three hundredths of a
   frame at 120 a second, once for each install, in a development
   image only. A release image installs nothing.
 - It grows with a method's size. If an install's stop is ever read
   over a millisecond, the way out is known and keeps the property:
   verify outside against the class's version, and inside the stop
   compare the version and verify again only when it moved.

Owed, because a rule here has a test that fails without it: a test
that fails when the verifier moves out of the stop. No order can show
it, so it is a count of verifications made with the world stopped.
`docs/OPEN.md`, "Decided, not done".
