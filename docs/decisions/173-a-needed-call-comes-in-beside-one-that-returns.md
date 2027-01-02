# 173. A call the innermost waits for comes in, whoever wants its place back

2027-01-02. A fix made by the main session in a few edits, for a fault
of decision 168's line that the model of one line per object found
(`docs/models/remote-line.md`, finding 1):
`kernel/Remote/RemoteExport.class.st` (`admit:`), a test in
`kernel/Tests/RemoteLineTest.class.st`. Work files:
`~/kajo-scratch/line-per-object/verify/` (`notes-3.txt`, rules S4 and T,
written first; `s/`, the runs).

## What is not met, first

 - **Nothing here ran under a sanitizer or a seeded build.** The night's
   tier is the first.
 - **The test reads the line's `returning` by `instVarAt:`** to make its
   order. It is a test of the line as it is built today; part 5 of one
   line per object moves the line and the test with it.
 - **No review reading of the kernel's change**: one clause. The model's
   reading (the sixth of that module) read the fault in the code and did
   not run a program.

## Expected results that moved

The kernel's count of tests: 523 to 524
(`RemoteLineTest>>testCalledBackWhileAnOuterCallReturns`).

## The fault

`RemoteExport>>admit:` let nobody in while `returning` was not empty.
With one connection:

 1. Call 0 of an object asks somebody and waits: it stands aside.
 2. Who was asked sends the object call 1, does not ask for its value,
    and answers. Call 1 is what call 0's answer needed, so it has the
    line.
 3. Call 0's answer comes. Call 1 has the line, so call 0 is put among
    those that return and waits for its place.
 4. Call 1 asks somebody and waits: it stands aside, the innermost.
 5. The call that call 1's answer needs arrives. `admit:` refuses it,
    because somebody returns. Nobody looks at the line again.

All three stand until a limit ends them. When step 5 comes before step
4 the call is in `waiting` as call 1 steps aside and `takeNext` lets it
in, so a program met the fault by the order of two messages.

## Decided

The clause is taken out. Nothing needs it: when nobody is active, the
innermost of `aside` is not among those that return (it would have taken
its place in the step that made the line free), and `lets:` already
keeps out every call but one the innermost waits for.

`testCalledBackWhileAnOuterCallReturns` makes the order: the block that
calls back reads the line and sends only when the second call stands
aside and the first is among those that return. No sleep decides it, and
when the order does not come about the test fails with words of its own.
On the kernel as it was, with the ceiling lowered to 5 s in a scratch
subclass, it fails in 3 launches of 3 with `TimedOut` ("call -2 #value:
has the line of BlockClosure and waits for the answer to call 3
#count"). With the clause out: `RemoteLineTest` 23 of 23 in 9 launches
of 9 (1, 2 and 8 workers), the whole kernel 524 of 524.

## How it was found

The model has the clause as a switch (`comesInBesideOneThatReturns`).
Off, "no turn is lost" breaks after 34 steps in
`theOuterReturnsFirst`. No test of decision 168 or of the first part met
the order in any run that was kept.

## What a later change must know

 - CALL-8 has two halves: only what the awaited answer needs comes in,
   and what it needs does come in. A guard added for the first half is
   checked against the second.
 - A model's switch for a condition of today's code is a cheap way to
   ask whether the condition is needed and whether it harms.
