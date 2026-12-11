# ADR 0016: Inlined sends, with the frame written on the way out

Date: 2026-12-10
Status: accepted by the owner on 2026-12-11 ("Yes, as recommended";
decision 104), as drafted for the owner under decision 100. Nothing is
built and nothing was measured for it yet. The five questions at the
end are answered as recommended, by the main session's reading of that
answer.
Facts: `~/kajo-scratch/inlining/facts.md`, a read-only reading of the
code at 05d5915, every claim with its file and line.

## In short

Today every send from compiled code builds a frame, jumps to the callee,
and the callee's return looks its caller up again. Inlining puts a small
callee's body straight into the caller's compiled code, so a send to an
accessor becomes a check and a load.

The hard part is not the fast path. It is everything that reads frames:
the collectors, the debugger, exceptions, `thisContext`, saving an
image, replacing a method. ADR 0015 kept all of that simple with one
rule: a native frame is an interpreter frame. This ADR changes that rule
as little as it can:

> At every poll and at every call into the VM, every activation has its
> ordinary frame. Between those points an inlined activation has none.

Everything that reads frames runs at a poll, inside a call into the VM,
or in a stop. So nothing that reads frames ever sees an inlined
activation. The "way back" is not a second machine with its own
metadata: it is writing the frame a real send would have written, and
then carrying on as if the send had been real.

## Context

- The owner, 2026-12-10 (decision 100): the tier is built as a usual
  JIT, inlining included, and "inlining's ADR goes to the owner first".
- ADR 0015: one frame layout; a resume point is a bytecode pc with its
  traced operand depth; either engine continues any frame there.
- What the code does today (the facts file):
  - A send from compiled code flushes its operands, probes the worker's
    lookup cache, tail-calls the callee's activation, which checks stack
    room, writes nil temps and five header words, and enters the callee.
    The callee's return reads the caller's method, its binding line, its
    group and the resume table, then tail-calls the caller's next
    function. A caller's function never holds code after a call site.
  - Only the operand stack lives in registers. Temps and the receiver
    are always in the frame.
  - Every call into the VM finds the bytecodes through the frame's
    method word. That includes the three store-barrier calls.
  - An install replaces a method in its dictionary and unbinds nothing.
    Sends see the new method because every send probes the cache and
    every stop flushes it.
  - Compiled code is shared by content: two methods with equal bytecodes
    in two classes run one group. The content hash has no class in it.
  - A poll that does not leave answers "go on" without looking at the
    method's binding again.
  - Nothing records that one method's code depends on another method.

## Decision

1. **No frame on the fast path; the frame on the way out.** An inlined
   callee's receiver, arguments and temps are values of the caller's
   function. Before any call into the VM from inside the inlined body
   (all sixteen interface slots, the store-barrier calls among them),
   and before a poll that is due, the code writes the callee's frame
   exactly as a real send would have: the operands flushed, nil or the
   current values in the temps, the five header words, the caller pc
   right after the send. From there it never returns to the inlined
   copy. One shared helper continues the callee as an ordinary frame at
   its bytecode pc: in the callee's own compiled code when it has some,
   else in the interpreter. The callee's return finds the caller by
   lookup, as every return does, at the resume point after the send.

2. **The check is the send's own lookup.** An inlined send still probes
   the worker's lookup cache as a plain send does. The inlined body runs
   only when the method found is the method that was inlined, and there
   is stack room for its frame. Otherwise the plain send runs. So a new
   override, an install or a removal needs no invalidation: the next
   probe sees it, by the mechanism that makes plain sends right today.
   The check never assumes anything from the class the caller's method
   lives in, which code shared by content could not know.

3. **A group lists what was inlined into it.** When a listed method dies
   or is forwarded by a reshape, the group is unbound in that same stop.
   The compiled code holds the inlined method's identity as a constant,
   and that identity must never come to mean another object while the
   code can run.

4. **A stop that unbinds a group ends every stay in its code.** After a
   stop, a poll looks at its frame's method's binding again before it
   answers "go on" (every other way back that can follow a stop already
   does). Without this a worker looping in unbound code could run an
   inlined copy of a method that died. This is a protocol change, so
   the model changes first.

5. **A group with inlined code belongs to one method.** It is not shared
   by content, and its hash covers what was inlined (the selector and
   the inlined method's own content hash), so a module file made for
   another image cannot bind it wrongly.

6. **An inlined send still counts and still checks for a poll.** The
   send counter and the poll countdown stay where they are. Preemption,
   stop latency and the "sends equal in both engines" gate do not move.

7. **What may be inlined at first.** A method, not a block. No
   primitive, no `thisContext`, no closure creation, no non-local
   return, no super send, not marked as a handler or an unwind method
   (`on:do:`, `ensure:`). Small. One level deep. In practice: accessors,
   setters, constants, small arithmetic and comparison methods. Nested
   inlining and inlining a block into the method that calls it (the big
   win for `do:` and friends) are later parts with their own notes;
   block inlining needs the closure not to be created at all, which is
   a harder problem than this one.

8. **Choosing what to inline needs no new machinery yet.** Because the
   check of point 2 is always right, a wrong guess costs speed and never
   correctness. The compile thread can guess from what the image shows:
   a selector with one implementor, or the methods the workers' lookup
   caches hold for it. Per-call-site type records can come after, if
   measurement shows wrong guesses matter.

9. **A sealed Release image can use the same code.** Nothing is
   installed, reshaped or collected among its bound methods, so points 3
   and 4 have nothing to do there. With a profile from a development
   run (the owner's idea of 2026-12-10) the ahead-of-time module could
   inline too. That is the only way the iPhone gets inlining. Not in
   the first part.

ADR 0015's sentence "native frames are the VM's frames" becomes the
quoted rule at the top.

## Why this shape and not the usual one

A usual JIT keeps, for every point it can bail out at, a map from
machine state back to interpreter frames, and a routine that rebuilds
several frames at once. Kajo already has something better for this
purpose: every traced bytecode pc is a place either engine can continue
a frame. So bailing out is "write one frame, continue at this pc", and
the code that writes the frame is ordinary generated code that the
tests can force.

A usual JIT also guards an inlined send with a class check and
invalidates compiled code whenever a method is installed anywhere it
matters. That check is cheaper than a cache probe, but it needs a
record of which code depends on which lookups and
a protocol that runs at every install. In a development image methods
are installed all the time. Point 2 avoids the whole protocol. If
measurement later says the probe is what is left to win, class checks
with invalidation can be added then, as their own decision.

## What it costs

- A second way for compiled code to be wrong, and its faults sit on rare
  paths. So the part needs switches that force them: one that fails
  every check, one that writes the frame at the first chance. Both run
  the whole suite.
- A frame written on the way out must be indistinguishable from a real
  send's. The image loader already refuses a frame whose depth or
  caller pc is off; a save taken while workers are inside inlined code
  is a test.
- Code size: every call into the VM inside an inlined body gains a cold
  block that writes the frame.
- A caller's function now continues past a send. The lowering's rules
  for where a function ends, and for which pcs are resume points, both
  change.
- The death pass and the reshape's stop read one more list. The slow
  poll reads one more word after a stop.
- Replaced methods' callers are unbound when the old method dies, and
  run interpreted until compiled again.

## What is not known

- **The gain.** Nobody has counted what share of sends in real code
  (the kernel's tests, the tools' tests) go to methods point 7 allows.
  It is cheap to count with the counting build, and should be the
  part's first number, once the machine is free. By the owner's
  direction it gates nothing; it says what to expect.
- Whether anything reads a running worker's stack outside a poll, a VM
  call or a stop. The reader found nothing but did not read every file
  of the core. The part's first step finishes that reading, because the
  whole design rests on it.
- How much the cache probe costs beside the inlined body. If an inlined
  accessor is mostly probe, point 2's price is real.
- Whether a frame written on the way out for a callee with no compiled
  code of its own gets back to compiled code soon enough. Today the
  interpreter returns to a native caller only through a marker that the
  VM sets in one situation.

## What would be checked

The model of the native tier first (points 3 and 4: no worker runs code
that names a dead or forwarded method), with each rule's switch finding
its claim. Then tests before code: both forcing switches under the
kernel's tests, the tools' tests and the random programs with a thread
that replaces methods; a save and load from inside inlined code; a
reshape and a death of an inlined method while a worker loops in its
caller; the stack-room edge; an error raised inside an inlined body,
with the debugger's frames right. `interpret` stays identical
instruction for instruction. The core tier on the final commit.

## Questions for the owner

1. **Is the changed rule right?** Frames exist at every poll and every
   call into the VM, and not between. Recommended: yes.
2. **The check: the send's own lookup, or a class check with
   invalidation at installs?** Recommended: the lookup now. It is
   slower per send and needs no new protocol; the other can follow a
   measurement.
3. **Order: inline first from what the image shows, type records
   after?** Decision 100 put type records before inlining. With point 2
   they are no longer needed for correctness. Recommended: inlining
   first, records if the numbers ask.
4. **The first part's limits** (point 7: leaf methods, one level, no
   blocks). Recommended: yes, with nested inlining and block inlining
   as the parts after it.
5. **Inlining in Release builds from a profile**: later, as its own
   part. Recommended: yes, later.

## The owner's answer (2026-12-11)

To "Should I build inlining as the draft note recommends once the
earlier parts are done: yes as recommended, or do you want to read it
first?" the owner answered in the session: "Yes, as recommended". The
main session reads that as the recommended answer to each of the five
questions above, which the owner may correct; the question put was the
short form and the owner did not say this draft had been read. It is
built after the part that follows part 3a of
`docs/modules/native-tier-compile.md` (decision 104).
