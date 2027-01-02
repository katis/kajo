# 174. The call that is waited for itself comes in

2027-01-02. A fix made by the main session in a few edits, for a fault
of decision 168's line that the fifth reading of the line's model found
and ran: `kernel/Remote/RemoteCall.class.st`
(`waitsForItselfThrough:`), a test in
`kernel/Tests/RemoteLineTest.class.st`, a method of
`kernel/Tests/RemoteLineProbe.class.st`. Work files:
`~/kajo-scratch/line-per-object/verify/` (`notes-3.txt`, rules Z and AA,
written first; `s/`, the runs), and the reading's own in
`~/kajo-scratch/line-per-object/review10/`.

## What is not met, first

 - **Nothing here ran under a sanitizer or a seeded build.** The night's
   tier is the first.
 - **Part 3 of one line per object writes this comparison again** with
   its number. What it must keep is in "Decided" below and in
   `docs/models/remote-line.md`.
 - **A maker that the waiting call did not send is not let in.** A block
   that an earlier call waits for, asking the answer of a later call
   that somebody else sent, stands until the limit as before (3
   launches of 3, with and without this change). Whether a line lets
   such a call in is a question of design that goes to the owner with
   the wait for an argument.
 - **No review reading of the kernel's change**: one word, read and run
   by a reading before it was made here.

## Expected results that moved

The kernel's count of tests: 524 to 525
(`RemoteLineTest>>testCalledBackByItsOwnSend`).

## The fault

A method that sends to its own object and waits, `^ (self <- count)
value`, stood until a limit when both calls were in one line, which at
home they are. `RemoteCall>>waitsForItselfThrough:` asked whether what
the waiting call waits for is a call of the arriving call's chain. The
chain is the numbers of the calls the arriving one was sent for, and
does not hold its own. Here the awaited call is the arriving one itself,
so the answer was no and it waited behind the call that waits for it.

The same for a method that waits for a call it sent to the answer of a
call to its own object, `((self <- child) <- count) value`: the maker
of the answer arrives, the awaited promise has the maker's promise
among its sources, and the maker's own number was not looked for.

Over a connection the first call is in the connection's line and the
second at home, two lines today, so no test of decision 168 met it. With
one line for an object it would have been every such method.

## Decided

The comparison takes the arriving call's own number with its chain
(`chainForSends`). The first condition stays: the arriving call's chain
holds the waiting call's number, so only a call sent for the waiting
one is looked at. Over a connection the two sides number their calls
with opposite signs (`nextCall := nextCall + side`), so the other
side's number for a call is never the number of a question this side
asked; at home call and question are one number.

`testCalledBackByItsOwnSend` has three programs: the method asks its
own object, at home; the same with the first call over a connection
(answered before and after, it guards the day the two lines are one);
the method asks the answer of a call it sent to its own object. On the
kernel as it was, with the ceiling lowered to 5 s in a scratch subclass,
the first and the third each fail with `TimedOut` in 3 launches of 3.
With the word: `RemoteLineTest` 24 of 24 in 9 launches of 9 (1, 2 and 8
workers), the whole kernel 525 of 525.

## How it was found

The model's page said that the kernel's chain tells the line who needs
whom. A reader put a call that waits for a call at its own object into
the model with what the kernel can tell, saw "no turn is lost" break
with every rule on, wrote the program and ran it. Four readings before
it had taken the sentence as given.

## What a later change must keep

 - The arriving call's own number counts, beside the numbers it was
   sent for. Part 3's number for a question must let the line find the
   arriving call by it.
 - Two tests part 3 owes with its own format: the method that asks its
   own object, and the method that asks the answer of a call it sent to
   its own object.
