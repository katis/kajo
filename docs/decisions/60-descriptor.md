# A descriptor that closes once

The first of the four modules that came from the Rust review
(`59-rust-review.md`; the report's item 5). Briefed and built 2026-11-28
(`docs/modules/descriptor.md`, with "As built"). Swift tier. Final code
commit 42782fe; one test of another module was fixed after it by the main
session (b5601a2).

## Not met, said first

- The tier run on 42782fe ended `failed=1`: the plain `swift-test` gate
  failed on `CloseWaitTests.aCloseWithProcessesWaitingForeverReturns`
  ("live 2"), a test of gate reliability (decision 58) that uses no
  descriptor. Every other gate passed. The test was fixed (below) and the
  `swift-test` gate was run again alone on b5601a2, as `docs/PROCESS.md`
  allows when only a test file changed: `rc=0`, 304 s, `leftover=0`, with the test counts of the failed run (178, 486, 39, 3 and 2 tests in the five shards). The other gates were
  not run on b5601a2.
- The round trip leans: the head was slower than the start in 8 of 10
  interleaved pairs, by a median of 1.9 µs in about 200 (1 percent),
  inside the start's own spread of 11.6 µs. No disassembly or placement
  check was made, so whether it is the code or the link is not known.

## What was built

`Sources/KajoDev/Descriptor.swift`: a final class that owns one file
descriptor number. The number never leaves the file. Every system call on
it is an operation: it enters under the type's lock, is refused with a
value and no system call once `close()` was asked, runs with the lock let
go, and leaves under the lock. `close()` can be called any number of times
from any thread. The first call wakes every blocked operation; the one
`close(2)` is made by whichever of `close()` and the last operation in
flight leaves second, so never while an operation holds the number. A
descriptor dropped without `close()` is closed by its `deinit` and counted
by label (`Descriptor.leaked`).

Over it: the server's `Connection`, `ProtocolClient`, `ClientConnection`,
`openStream` and `connectTCP` (which answer a `Descriptor`), and the
server's listening sockets. The classes lost the state they each kept to
close once: `finished` and `shut`; `fdClosed`, `readerEnded`,
`descriptorClosed`, `closesOfDescriptor` and `closeDescriptor()`; the `-1`
sentinel and `descriptorClosed`; `listenFD` and its `-1`.

`DescriptorRuleTests` reads the sources of `Sources/KajoDev` and
`Sources/KajoAppDevelopment` and fails on a system call on a raw number or
on an `Int32` named for one, outside the type. It found four lines, each
an exemption with its reason (a probe's socket and the token's temporary
file, each opened and closed in one function; dns_sd's own socket). It is
a text rule and not a type check: a number under another name, or passed
to a call not on its list, passes it.

## The fault it found (starting position 5)

`ProtocolServer.acceptLoop` read the listening number under the server's
lock and called `accept` on it after the unlock. `stop()` closed the
number in between. A server made next could be given the same number, and
the stopped server's loop then accepted the new server's first connection
and closed it. Forced with a test switch that holds the loop in that
window: 30 of 30 rounds on the starting commit, the new server on the old
number every time; 0 of 30 after the fix (fb0a998). The rule for "forced"
was committed before the first count (d4917a6). When the fault
came in was not checked. No gate or review had found it; the brief's
reading of the code did.

A Darwin fact found on the way (`part1/probe.txt`): `shutdown` on a
listening socket answers ENOTCONN and wakes nothing. `stop()`'s shutdown
of the listening number had never done anything; the loop ended because
`close` made `accept` fail. A listening `Descriptor` therefore polls its
number beside a pipe that `close()` writes to.

One more fix, beyond the brief (42782fe): a reader whose poll was refused
after a close counted the connection as closed for being unpaired too
long (`unpairedClosed`). It ends without the count now.

## Numbers

- Position 5: `part1/force-start-1..3.txt` 10 of 10 each;
  `work/force-fix-1..3.txt` 0 of 10 each.
- The type's tests: 40 pass alone and under twelve busy loops, 41 under
  ThreadSanitizer with the loops, 0 reports (`work/suite-*.txt`).
- Broken variants, by hand from a copy (`broken/`): no wait for the
  operation in flight ("closes in the window 1", a read on a reused
  number); a second `close(2)` ("ran 2 times", 200 of 200 rounds); no
  check at entry ("system calls after close: 8"). A planted system call
  in `Client.swift` fails the source test.
- The round trip, 5000 `class.definition` requests over loopback TCP in a
  release build, ten interleaved pairs in both orders (`part5/`): start
  mean 194.2 to 205.8 µs (median 199.1), head 195.7 to 208.9 (median
  201.2). `lateWrites` 0 on every line.

All files are under `~/kajo-scratch/descriptor/`.

## Gates

`~/kajo-scratch/descriptor/check-run1-failed/gates.log`, every line on
42782fe, last line `check-tier done swift failed=1 3765s` (the baseline on
9dd2536: 3494 s, failed=0). clean-build 21 s (20), swift-test 339 s rc=1
(305), tsan-load 2691 s (2612) with 0 reports, kernel-test 129 s (127),
apps 133 s (128), new-check 278 s (272), the protocol fuzzer 368 967 runs
in 120 s with "libFuzzer build: ok". `leftover=0` on every gate.

The `swift-test` gate alone on b5601a2, through `gates-lib.sh`'s own definition (`~/kajo-scratch/descriptor/check-swift-test-alone/gates.log`): `end swift-test rc=0 304s leftover=0`; 178, 486, 39, 3 and 2 tests in the five shards, all passed; the fixed test passed.

## The failed test, and what the main session did

The agent counted the failed test under a rule written first: 0 of 3 on
the head, 0 of 3 on the start, each a whole plain test gate. It did not
look for a cause. The main session did:

- Reading: the test forked two Processes one after the other. The first
  takes a Mutex and waits for ever inside it; the second takes the same
  Mutex and runs an empty block. The test then asserted three live
  Processes. Nothing made the first enter the Mutex before the second.
  When the second got there first it ran its block and ended, and the
  count stayed 2.
- Forced, under a rule written first (`closewait/rule.txt`), in a copy
  that was never committed: with the first Process delayed 300 ms the old
  test failed 3 of 3 with "live 2", and the two left were the evaluating
  Process and the first one; the fixed source with the same delay passed
  3 of 3 (`closewait/force-1..3.txt`).
- Fixed (b5601a2, a test file only): the evaluating Process forks the
  second one only after the first signalled from inside the Mutex, and
  the failure line names the live Processes.
- The changed suite once under ThreadSanitizer with twelve busy loops: 6
  tests passed, 0 reports (`closewait/tsan-loaded.txt`).

That the gate's failure had this order is a reading. It was not
reproduced without the delay.

## Verified by the main session

From files: the commits and the clean tree; no Kajo process alive; every
line of `gates.log` on 42782fe with `leftover=0`; the test counts per
shard; the forcing counts, the broken variants' failing lines, the source
test's line and the round-trip table from their raw files; the fuzzer's
build line. Read: `Descriptor.swift` whole, and the accept loop's change.
The four labels the product gives its descriptors are constants, so the
leak table cannot grow.

Not verified: the round trip was not measured again; the broken variants
were not run again.

## Decided (the brief's open questions, as recommended)

Built as recommended; the owner may reverse each.

1. The type is a class that counts its operations in flight, not a
   non-copyable struct: a reader thread, a write queue and a closer share
   it.
2. The listening sockets moved over the type, because position 5 was
   forced.
3. `openStream` and `connectTCP` answer a `Descriptor`.
4. A descriptor dropped without `close()` is closed and counted; the
   tests assert the count is 0 for the product's four labels.

## Deviations

- The two clients moved in one commit (52fe4ce): `openStream`'s new type
  forces both.
- The forcing test on the starting commit ran from a copy under another
  name, with the same steps.
- The round trip's harness is in the scratch directory only.
- Starting position 8 was wrong on the count: an operation costs two lock
  pairs (enter and leave), not one, and a reader's loop one more.
- The main session fixed a test itself (b5601a2) instead of briefing a
  follow-up: three lines of a test, with the forcing run first.

## Not done, and found

- The tier was not run whole on the last commit (above).
- `aClassDefinedIntoATagFromTheBrowserMovesWithItsTag` failed once on the
  starting commit in the agent's counting runs (known thin: decision 54).
- `just ios-check` typechecks `KajoVM` only. `KajoDev` and
  `KajoAppDevelopment` are checked for iOS by `just apps` alone.
- By a grep only: the core's file primitives
  (`ObjectModel/LiveClasses.swift`) open and close their numbers inside
  one function. The platform module (next) moves them and will read them.
- The other tests of `CloseWaitTests` assert "more than N live", which no
  order of forks can break; they were read and left.
