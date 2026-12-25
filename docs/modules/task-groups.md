# Task groups: a proposal

Since 2026-12-24 this proposal is part 2 of
`docs/modules/remote-and-isolates.md` (the owner: "Merge the
proposals"), which holds what is decided, D1 to D11. This file is kept
as the proposal read then; where the two differ, part 2 holds.

For the owner to read. Nothing is built. The names are not decided. The
examples were tried as throwaway classes on today's kernel (about 130 lines
of ordinary Kajo, no change to the VM, one worker); what was tried and what
was not is at the end.

## The idea

Today `[...] fork` starts something that nobody owns. If the screen that
started it closes, it goes on. If it fails, whoever started it never hears.

A **task group** owns what it starts. Two promises:

1. When the group ends, everything in it has ended. Nothing is left behind.
2. An error in a task always reaches somebody.

## Waiting for a few things together

```smalltalk
TaskGroup run: [:group |
    user := group spawn: [api fetchUser].
    balance := group spawn: [api fetchBalance].
    self show: user value balance: balance value]
```

Both run at the same time. If one fails, the other is stopped and the error
is raised here, where `run:` was sent, like any other error. This is the
"all or nothing" kind.

## A screen with a dozen calls

Here one failure must not take the rest down, so the screen uses the other
kind, where each task ends on its own:

```smalltalk
DashboardScreen >> open
    tasks := TaskGroup independent.
    tasks onError: NotSignedIn do: [:e | tasks cancel. self askToSignIn].
    sections do: [:section | tasks spawn: [self load: section]]

DashboardScreen >> load: section
    [section show: section fetch]
        on: NetworkError
        do: [:e | section showRetry: [tasks spawn: [self load: section]]]

DashboardScreen >> close
    tasks cancel.
    super close
```

**Each call decides what its own failure looks like**, right where the call
is made:

```smalltalk
messages show: ([api messages] ifUnavailable: [#()]).          "an empty list"
weather  show: ([api weather] ifUnavailable: [cache weather]).  "yesterday's"
[ads show: api ads] on: NetworkError do: [:e | ads hide].       "nothing at all"
balance  show: ([api balance] retry: 3 within: 10 seconds).     "try harder"
```

**What concerns the whole screen goes up once.** Twelve calls that all find
the user signed out ask for a sign-in one time, not twelve.

**Closing the screen stops what is still loading.** No late answer arrives
at a screen that is gone.

## The rules

- **Cancelling is not an error.** A cancelled task runs its `ensure:` blocks
  and ends; no `on:do:` sees it.
- **A time limit is a cancel with a clock.** The one who asked gets a
  `TimedOut` error.
- **A group can limit how many run at once** (`tasks atMost: 4`).
- **Groups nest.** Cancelling a group cancels the groups its tasks made.
- **A task inside a C function ends when the C function returns.** Nobody can
  safely stop C halfway. The group waits for it.
- **An error somebody handles goes to them. An error nobody handles is a
  bug.** In development the debugger stops in that very task while the rest
  of the app keeps running. In a released app, see question 2.

## What it is made of

Ordinary Kajo classes on top of the Processes there are. Processes are
already cheap and already spread over the cores, so there is no new engine
under this. Two things came first and are done: a Process that is stopped
now finishes the cleanup it had begun, so cancelling leaves no lock taken;
and C calls that run long are being changed so they do not hold up others.

Missing today and not part of this: an HTTP client for apps. The examples
need one to be real.

## Questions for you

1. **What happens to plain `fork`?** I recommend keeping it, for the few
   things that belong to the whole app, and making groups what the
   documentation and the tools show. Removing it would force a group on code
   that has no natural owner. The alternative is a group for the whole app,
   with `fork` meaning "in that one".
2. **What does a released app do when a task hits a bug?** I recommend that
   the task ends, the error is written to the log, the rest of the screen
   lives, and the app can give the group a block that shows something in the
   broken section. The alternative is to end the app, as a crash does, which
   is louder and loses the user's work.
3. **Is `TaskGroup` the right word, and `spawn:`?** Others: `Scope`,
   `Nursery` (taken here by the garbage collector), and `fork:` in place of
   `spawn:`. I would keep `TaskGroup` and `spawn:`.

## What was tried

In `~/kajo-scratch/structured-concurrency/try/`: two calls of 80 ms together
in under 150 ms; a failure that stops a slow sibling and is raised by
`run:`; twelve sections of which two fail, each showing its own thing; a
sign-out that is asked about once; a close that ends twelve loading tasks at
once with no late answer; at most three at a time.

Not tried: time limits, nested groups, a real screen, `ifUnavailable:` and
`retry:within:`, the debugger stopping in a task, many workers. One thing the
try showed is to be designed, not copied: a group has to ask all its tasks to
stop before it waits for any, because stopping a Process today waits for that
one to end.
