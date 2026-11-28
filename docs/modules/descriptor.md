# A descriptor that closes once

## Status

Briefed by the main session on 2026-11-28. The owner, the same day, after
the Rust review (`docs/reviews/2026-11-28/rust-review.html`,
`docs/decisions/59-rust-review.md`): "Ok, let's stick with Swift. I think
you had good ideas in the report on how to improve the current checks and
implementation. You can implement those." This is the report's item 5.
Starting commit: the commit of this brief (the last code commit before it
is 9dd2536).

## What it is

A file descriptor is a small number the system hands out and takes back.
Once a number is closed, the next `socket` or `open` in the process may get
the same number. A read, a write or a second close on a number that was
already closed then lands on someone else's socket or file.

The protocol code outside the core holds such numbers in three classes and
two listening sockets. Each keeps "closed exactly once, and never under an
operation in flight" with flags and comments of its own. This module makes
one type own a number, so that the rule is kept in one place and a use
after close is a refusal the caller sees, and it looks for the same fault
in the places that were not fixed yet.

It is Swift outside the core (`Sources/KajoDev`, `Sources/KajoAppDevelopment`
and their tests). It changes no file under the core directories and no
behaviour of the protocol.

## What is known

Read on 9dd2536 by the main session. Check each before building on it.

- The fault has happened three times. Module 9d: `ProtocolClient.close`
  ran again from `deinit` and closed a Bonjour resolver's socket (the
  lesson "A descriptor closed twice closes someone else's"). The second
  review: `primitives.F3`, a write queued after `close` landed on a
  number that could already be another connection's, on the server and on
  the image's client; `primitives.F8`, `ProtocolClient.close` closed the
  number after 1 s whether or not the reader had ended. All three are
  fixed (review fixes, parts 1 and 2), each in its own class.
- `Connection` (`Sources/KajoDev/Server.swift`, from line 599): `let fd:
  Int32`; `closed` under its lock, `shut` owned by its write queue,
  `finished` owned by the reader. `close()` queues a `shutdown` after the
  queued writes; the reading thread's `finish()` drains the queue and
  calls `Darwin.close(fd)`. A write block that finds `shut` counts
  `lateWrites`, which must stay 0.
- `ProtocolClient` (`Sources/KajoDev/Client.swift`): `private let fd`;
  `fdClosed`, `readerEnded`, `descriptorClosed` and `closesOfDescriptor`
  under its lock. `close()` shuts down; the number is closed by whichever
  of the reader and `close()` ends second (`closeDescriptor`). `deinit`
  calls `close()`. A test reads `descriptorCloses`
  (`ReviewFixesPart2Tests.swift`, about line 315).
- `ClientConnection` (`Sources/KajoDev/ClientHost.swift`, from line 589):
  `private var fd: Int32 = -1` under its lock; `drop()` and `close()` shut
  down under the lock; the connection thread's `release()` sets `fd = -1`,
  drains the write queue and closes; `lateWrites` must stay 0.
- The listening sockets (`ProtocolServer`, `Server.swift`): `listenFD`
  under the server's lock. `acceptLoop` reads the number under the lock,
  unlocks and calls `accept(fd)`. `stop()` sets `listenFD = -1`, unlocks,
  then `shutdown(fd)` and `close(fd)`.
- `openStream` and `connectTCP` (`Sources/KajoDev/Transport.swift`) answer
  a raw `Int32` to their callers.
- Other numbers in these directories live inside one function with the
  close beside the open (`Server.swift` about line 224, a probe with
  `defer`; `Serving.swift` about line 115, the token file), or belong to
  dns_sd (`DNSServiceRefSockFD`, `Transport.swift` about line 285), which
  closes them itself.

## Starting positions

Each is the main session's belief, to be read or measured in part 1 and
answered as right or wrong.

1. One type, `Descriptor`, in `Sources/KajoDev/Descriptor.swift`, owns one
   number. The number is private to the file. Everything that passes it to
   a system call (`read`, `write`, `poll`, `accept`, `shutdown`,
   `setsockopt`, `close`) is a method of the type or a closure the type
   runs (`withNumber`), so no code outside the file can hold the number
   past a close.
2. It is a final class with its state under one lock: the number, a count
   of operations in flight, "close was asked", "closed". An operation
   enters under the lock (refused with a value when close was asked),
   runs its system call with the lock released, and leaves under the
   lock. `close()` is idempotent: it marks, shuts the socket down so that
   blocked operations return, and the one `close(2)` is made by whichever
   of `close()` and the last operation leaves second. So `close(2)` runs
   exactly once and never while an operation holds the number.
3. A non-copyable struct (`~Copyable` with a `deinit`) is the wrong shape
   here: the number is shared by a reading thread, a write queue and
   whoever closes, and escaping closures cannot capture a non-copyable
   value. Closing in a class's `deinit` alone (the shape of Rust's
   `Arc<OwnedFd>`) is the other candidate; it makes the time of the close
   depend on which queue block still holds a reference, and every method
   would have to keep `self` alive across its system call
   (`withExtendedLifetime`), which nothing checks. Say which was built and
   why.
4. The three classes are rewritten over the type and lose their own
   closed-once state for the number: `Connection.finished`,
   `ProtocolClient.fdClosed`, `readerEnded`, `descriptorClosed` and
   `closesOfDescriptor`, `ClientConnection.descriptorClosed` and the `-1`
   sentinel. What they keep is what is about more than the number: queued
   writes go out before the shutdown, `lateWrites` stays a counter that
   must read 0, the session's request is the first line.
   `descriptorCloses` stays readable by the test that reads it, now from
   the type.
5. A candidate fault, not verified: `ProtocolServer.stop()` closes the
   listening number while `acceptLoop` may be inside `accept(fd)`, or may
   hold a number it read under the lock and not yet used. A new server's
   listening socket can take that number (the tests start servers one
   after another in one process). The old loop then accepts a connection
   meant for the new server, finds `stopped` and closes it: a client of
   the new server sees its connection end with no reply. Part 1 forces it
   with a test switch (a wait between reading the number and the
   `accept`, a `stop()` and a new server in the wait) or says why it
   cannot happen.
6. `openStream` and `connectTCP` answer a `Descriptor`. A number that
   lives in one function with its close beside its open stays a number;
   dns_sd's sockets stay dns_sd's. The rule is: a number that is stored in
   a property, or handed to another thread or queue, is a `Descriptor`.
7. The rule is kept by a test that reads the source, as `ShellVM`'s table
   test does: in `Sources/KajoDev` and `Sources/KajoAppDevelopment`, a
   call of `close(`, `Darwin.close(`, `shutdown(`, `read(`, `write(`,
   `poll(`, `accept(`, `recv(` or `send(` on a raw number outside
   `Descriptor.swift` fails the test unless its line is in a table of
   exemptions, each with its reason.
8. The cost is one uncontended lock pair per read and per write. A
   request's round trip does not get slower beyond the spread of the
   starting commit against itself.
9. The tests the review fixes wrote for F3 and F8 pass on the starting
   commit (the faults are fixed there). The new type's tests cannot fail
   on the starting commit, which has no such type; their evidence is the
   broken variants below, and position 5's forcing test, which can.

## Parts

1. **Measure and force, build nothing else.** Read every site that
   stores, passes or closes a number in `Sources/KajoDev`,
   `Sources/KajoAppDevelopment`, `Sources/KajoShellCore` and
   `Sources/kajo`, and write the table: site, who owns the number, which
   threads use it, who closes it, what stops a use after the close. Force
   position 5 or refute it; write the rule for "forced" (how many of how
   many runs) in a file before the first count. Measure the round trip
   that position 8 compares: the same requests against a headless target
   on the starting commit, five interleaved runs, the spread said. Commit
   the table and the numbers in the doc ("As built", part 1) before any
   product code.
2. **The type**, with its tests and broken variants, in a commit of its
   own.
3. **The three classes, `openStream` and the listening sockets** over the
   type, each class in a commit of its own where that is possible, the
   fix for position 5 (if it is a fault) with its test in its own commit.
4. **The source-reading test** and its table of exemptions.
5. **The round trip again**, the gates, the doc.

## Tests

Before the code where possible. No wait is lengthened and no assertion of
an existing test is weakened.

- Close twice, from two threads at once: `close(2)` ran once (a counter in
  the type, read by the test).
- Close while a thread is blocked in a read: the read returns, then the
  number is closed, once.
- Close while an operation is in flight (a test switch holds the
  operation inside its system call window): the `close(2)` is made after
  the operation left. The test opens sockets during the window and shows
  that none of them got the number.
- An operation after `close()` answers the refusal and makes no system
  call.
- A descriptor that nobody closes is closed when the last reference goes
  (or the type refuses that, with a message; say which).
- The existing tests of F3, F8, `descriptorCloses` and `lateWrites` pass
  with their assertions unchanged.
- Position 5's forcing test: fails on the starting commit at the rate the
  rule names, passes after.
- The source-reading test, with one planted violation shown to fail it.
- The new suite runs once under ThreadSanitizer with the twelve busy
  loops before the tier.

Broken variants, each run by hand from a copy in the scratch directory
(never committed), its failing output kept:

- `close()` that does not wait for operations in flight: the in-flight
  test fails.
- `close()` that is not idempotent: the close count reads 2.
- An operation that does not check "close was asked": the after-close test
  fails.

A failure message prints every clause of the condition it waited for.

## The bar

1. Every number in `Sources/KajoDev` and `Sources/KajoAppDevelopment` that
   is stored or crosses a thread is a `Descriptor`; the source-reading
   test passes and its exemptions each have a reason.
2. The three classes hold no closed-once state of their own for the
   number; the doc lists what went.
3. `close(2)` exactly once and never under an operation: the tests pass
   alone, under twelve busy loops, and under ThreadSanitizer with the
   loops; each broken variant fails its test.
4. Position 5 is forced and fixed, or refuted with the reason in the doc.
5. The round trip on the final commit is within the starting commit's own
   spread; both tables are in the doc with their files.
6. `lateWrites` reads 0 on both sides in every test that reads it.
7. The Swift tier passes on the final code commit through `just check`,
   with the protocol fuzzer's "libFuzzer build: ok" line; 0 sanitizer
   reports; no leftover (`leftover=0` on every gate line).
8. The doc's "As built" says each starting position right or wrong.

## Rules of the house that bind here

From `AGENTS.md`'s lessons (read each in full there):

- "A descriptor closed twice closes someone else's."
- "Closing one escape, look beside it for the same shape."
- "A rule every member of a type must keep is kept by a test that reads
  the source."
- "Cancelling a timer does not stop a handler that has begun, so a
  lifetime is decided under a lock in a cell that outlives the object."
- "A report made under a lock is called by the caller after its unlock,
  never sent to a global queue."
- "An `unowned` reference is a lifetime claim every asynchronous path must
  keep."
- "A test of a use after free makes the freed memory hostile": here, the
  test makes the freed number hostile by opening sockets in the window.
- "A new test's own faults are found by the gates": `SO_NOSIGPIPE` on raw
  test sockets, an autorelease pool in a loop of Foundation reads, the
  listen backlog.
- "A rare path gets a switch that forces it before it gets a fix."
- "A broken variant's test reads a value the variant defines."
- "A failure message prints every clause of the condition it waited for."
- "A wait for something that must come is long everywhere", and "a wait
  is quiet-bounded": new waits print through `printMargin`.
- "An operation that can fail quietly answers what it did."

## Not in this module

- Anything under the core directories. The file primitives and the native
  module's loading are the core's; if part 1's reading finds the same
  shape there, it is written down and handed back.
- dns_sd's and Network framework's own sockets.
- The protocol's behaviour, its limits and its messages.
- Other systems than Apple's. The type uses Darwin's calls directly; the
  platform module that follows this one moves them.
- The Smalltalk side (`DevClient`).

## Deliverables

- `Sources/KajoDev/Descriptor.swift` and the three classes, `openStream`
  and the listening sockets over it.
- `Tests/KajoCompilerTests/DescriptorTests.swift`: the type's tests,
  position 5's test, the source-reading test.
- This file's "As built": part 1's table and numbers, what was built,
  each starting position right or wrong, the broken variants with their
  files, the gates with their `gates.log`, deviations, not done, found and
  not this module's, the open questions with what was built.
- Work files in `~/kajo-scratch/descriptor/`.

## Open questions

Build the recommended option; bring the decisions back.

1. The counted class of position 2, or a close in `deinit` alone.
   Recommended: the counted class.
2. Do the listening sockets move to the type when position 5 is refuted.
   Recommended: yes, the rule of position 6 covers them.
3. Does `openStream` answer a `Descriptor`, which changes its callers in
   the tests. Recommended: yes.
4. A descriptor dropped without `close()`: closed silently in `deinit`, or
   counted as a leak the tests assert is 0. Recommended: closed and
   counted, the count asserted 0 where a test owns every descriptor it
   made.

## As built

Built by a build agent on 2026-11-28 from the brief's commit 2024f93, on
swiftly's swift.org toolchain 6.4.2 (`swift` and `clang` both
`~/.swiftly/bin`, `~/kajo-scratch/descriptor/env.txt`). Work files are in
`~/kajo-scratch/descriptor/`.

### Part 1: the rule for "forced", written before any count

Copied from `~/kajo-scratch/descriptor/part1/rule-forced.txt` (20:15:39,
before the forcing copy was built):

> The forcing test: server A starts; its accept loop is held by the test
> switch `beforeAccept` between reading the listening number and the
> `accept` call; A stops; server B is made (not started); the hold is
> released; a raw client connects to B; then B starts. A round shows the
> fault when the client's connection ends within 30 s with no byte
> received and B accepted nothing. 10 rounds in one test process, 3
> processes (30 rounds) on 2024f93 plus the switch only, and 30 after the
> fix. Forced: at least 27 of 30 on the starting commit and 0 of 30 after.
> Refuted: 0 of 30 on the starting commit with B's number equal to A's in
> at least 27 rounds. Anything else: neither, and the counts are said.

### Part 1: every number, read on 2024f93

Every site that stores, passes or closes a descriptor in `Sources/KajoDev`,
`Sources/KajoAppDevelopment`, `Sources/KajoShellCore` and `Sources/kajo`.

| Site | Owner | Threads that use it | Who closes | What stops a use after the close |
|---|---|---|---|---|
| `ProtocolServer.listenFD` (`Server.swift` 49, made in both inits) | the server | the init's (bind, listen), the accept thread (`accept`), `stop()`'s caller (`shutdown`, `close`) | `stop()` | `listenFD = -1` under the lock; but the accept loop copies the number under the lock and calls `accept` after unlocking: **nothing** (position 5) |
| the inits' failure paths (`Server.swift` 148, 203) | the init | one | beside the open | one function |
| `ProtocolServer.answers` (`Server.swift` 224) | the probe | one | `defer` beside the open | one function |
| the accepted number `c` (`acceptLoop`) | the loop, then its `Connection` | the accept thread, then as `Connection.fd` | the loop on the stopped and refusing paths, else the connection | one function until handed over |
| `Connection.fd` (`Server.swift` 601) | the connection | its reading thread (`poll`, `read`), its write queue (`write`, `shutdown`), any closer (`deliver`'s backlog rule, `replaceToken`, `dropConnections`, `stop`, the unpaired eviction) through `close()` | the reader's `finish()`, after `queue.sync {}` | `closed` under the lock (no write enqueued after the shutdown block), `shut` (queue's own) counting `lateWrites`, `finished` (reader's own) |
| `ProtocolClient.fd` (`Client.swift` 17) | the client | its reader (`read`), any writer (`write` under the client's lock), any closer (`shutdown`), `deinit` | `closeDescriptor()`: whichever of the reader and `close()` ends second | `fdClosed`, `readerEnded`, `descriptorClosed`, `closesOfDescriptor` under the lock |
| `ClientConnection.fd` (`ClientHost.swift` 594) | the connection | its own thread (`connect`, `read`, `release`), its write queue (`write`), any VM worker (`send`, `drop`, `close`: `shutdown` under the lock) | `release()` on its own thread, after `queue.sync {}` | the `-1` sentinel, `closed` and `descriptorClosed` under the lock |
| `openStream`, `connectTCP` (`Transport.swift` 132, 161) | answer a raw `Int32` | the caller's | the caller (`ProtocolClient`, `ClientConnection.connect`, which closes it when closed meanwhile) | nothing in the type |
| `BonjourResolver`'s `DNSServiceRefSockFD` (`Transport.swift` 285) | dns_sd | one (`poll`) | `DNSServiceRefDeallocate` | dns_sd's own |
| the token file (`Serving.swift` 115) | `PairingTokenStore` | one (`open`, `write`, `close`) | beside the open | one function |
| `FileHandle(forWritingAtPath:)` (`KajoShellCore/Modes.swift` 174, `Output.swift` 38) | Foundation | one | `close()` beside the open | Foundation's, one function |
| `Sources/kajo` | none | | | |

Two Darwin facts the design rests on, measured with two probes
(`part1/probe.c`, `probe2.c`; output `probe.txt`, `probe2.txt`):

- `shutdown` of a **listening** socket fails with ENOTCONN and does not
  wake a thread blocked in `accept`; `close` does (ECONNABORTED), and the
  next `socket()` got the closed number at once (3 again).
- `shutdown(SHUT_RDWR)` of a connected socket wakes a thread blocked in
  `read` (answers 0), `poll` (revents 17) and a `write` on a full buffer
  (EPIPE).

So a type whose `close()` "shuts the socket down so that blocked operations
return" cannot wake an `accept`: the listening descriptor polls its number
beside a pipe that `close()` writes to.

### Part 1: position 5, forced

On 2024f93 plus the switch only (`beforeAccept`, a hook called once by the
accept loop between reading the listening number under the lock and the
`accept`; the copy is `work/start`, the test `scripts/ForceTest.swift`),
30 of 30 rounds in three processes showed the fault: the stopped server
A's loop accepted the client meant for server B on B's listening number,
which was A's old number in all 30 (`sameNumber=1`), found `stopped` and
closed it; B accepted nothing (`part1/force-start-1.txt` to `-3.txt`,
`descriptor-force faults=10 of 10` in each). Under the rule: forced. In
the product the window is the few instructions between the unlock and
the `accept`, and the tests start servers one after another in one
process (each target's `stop()` is followed by the next test's server).

### Part 1: the round trip on 2024f93

`scripts/RTTMeasure.swift`, copied into a release build with
`-enable-testing` of the starting commit (`work/rtt-start`, not committed):
a headless target over loopback TCP (`TCPTarget`), one `ProtocolClient`,
500 warm-up requests, then 5000 `class.definition` of `Object` timed one by
one. Five runs one after another (`part1/rtt-start-1.txt` to `-5.txt`),
thermal state 0 on each:

| run | mean µs | p50 µs | p90 µs | p99 µs | max µs |
|---|---|---|---|---|---|
| 1 | 200.8 | 199.0 | 216.8 | 252.8 | 694.4 |
| 2 | 200.3 | 198.7 | 216.8 | 251.0 | 584.5 |
| 3 | 200.5 | 198.2 | 217.9 | 262.3 | 759.0 |
| 4 | 203.9 | 201.4 | 223.9 | 273.0 | 674.2 |
| 5 | 200.5 | 197.7 | 216.5 | 281.0 | 650.8 |

The starting commit's own spread: mean 200.3 to 203.9 µs (1.8 percent of
the lowest), p50 197.7 to 201.4 µs (1.9 percent). `lateWrites=0` in every
run.

### What was built

`Sources/KajoDev/Descriptor.swift`: a final class that owns one number
(`private let number`; never passed out of the file but to a system call;
`numberForTests` reads it for the tests' comparisons only). State under
one `NSLock`: operations in flight, close asked, closed, the count of
close(2) calls, the count of system calls made, the test switch.

- Operations: `read(into:)` (`.bytes`, `.end(errno:)`, `.refused`),
  `write(_:)` (whole, `.written`, `.failed(written:errno:)`, `.refused`),
  `waitReadable(ms:)`, `waitWritable(ms:)`, `accept(label:)` (`.accepted`
  of a new `Descriptor`, `.failed(errno:)`, `.refused`), `shutdown()`,
  `setOption`, `withNumber(_:_:)` for `bind`, `listen`, `connect`,
  `fcntl`, `getsockopt`, and `whileHeld`, one operation spanning a
  reader's whole loop. Each enters under the lock (refused once close was
  asked, with no system call), runs with the lock let go, leaves under the
  lock. EINTR is retried inside.
- `close()`: idempotent (answers whether it was the first). The first marks
  close asked, enters as an operation of its own, wakes every blocked
  operation (`shutdown(SHUT_RDWR)`, or for a listening socket one byte on
  its pipe), and leaves; whichever of it and the last operation leaves
  second makes the one close(2) (of the number and the pipe's two ends).
- `Descriptor.socket`, `Descriptor.pair` (tests) and
  `Descriptor.listeningSocket`, which makes the wake pipe and sets the
  socket non-blocking: its `accept` polls the number beside the pipe,
  untimed, and accepts without blocking; the accepted socket's inherited
  `O_NONBLOCK` is cleared.
- A descriptor dropped without `close()` is closed by its `deinit` (no
  operation can be in flight: each holds `self`) and counted by label,
  `Descriptor.leaked(label)` and `leakedByLabel`.
- Test switches: `inWindow` (called inside every operation after it
  entered, before its system call, with the operation's name),
  `systemCalls`, `closeCount`; on `ProtocolServer`, `beforeAccept` (sets
  the listener's window for its next `accept`), `listeningNumberForTests`
  and `acceptLoopEnded`.

Over it (each its own commit but the two clients, which `openStream`'s new
type moves together):

- `Connection` (0c0aebe): holds a `Descriptor`; lost `shut` and
  `finished`. It keeps `closed` under its lock, which orders the writes
  against the close (a write is enqueued under the lock that reads it;
  `close()` sets it and enqueues the descriptor's close under it), and
  `lateWrites`, now a write block the descriptor refused. `finish()` only
  drains the queue. The reader holds the descriptor for its loop
  (`whileHeld`), so the number is closed after both the close block and
  the reader's end, as before. `readable(withinNs:)` answers nil once the
  close was asked, and the reader then ends without counting
  `unpairedClosed` (42782fe: a refused poll had been read as the limit).
- `ProtocolClient` (52fe4ce): lost `fdClosed`, `readerEnded`,
  `descriptorClosed`, `closesOfDescriptor` and `closeDescriptor()`; the
  reader holds the descriptor, `close()` is the descriptor's,
  `descriptorCloses` is its `closeCount`. It keeps `closing` (`isClosed`)
  and its lock around a write (one line at a time).
- `ClientConnection` (52fe4ce): lost the `-1` sentinel and
  `descriptorClosed`; holds a `Descriptor?`, nil until connected and never
  reset. It keeps `closed` (no write after `close` or `release`), the held
  lines and `ready` (the session's request is the first line), and
  `lateWrites`, now a write block the descriptor refused. `release()`
  shuts down, drains the queue, closes.
- `openStream` and `connectTCP` (52fe4ce) make and answer a `Descriptor`
  (`label:`); every failed attempt closes its descriptor. No test called
  either, so no test caller changed. `configureStream` takes a
  `Descriptor`.
- The listening sockets (fb0a998): `ProtocolServer.listener`, made by
  `listeningSocket`; `bind`, `chmod`, `listen` and `getsockname` run in
  `withNumber`. `acceptLoop` calls `listener.accept`; `.refused` ends it.
  `stop()` closes the listener (the old `shutdown` of the listening number
  was a no-op, ENOTCONN). `listenFD` and its `-1` went.

The source-reading test (e6add87, `DescriptorRuleTests` in
`DescriptorTests.swift`): in `Sources/KajoDev` and
`Sources/KajoAppDevelopment`, outside `Descriptor.swift`, a bare or
`Darwin.` call of `close`, `shutdown`, `read`, `write`, `poll`, `accept`,
`recv` or `send` with that system call's argument count and no labels
(a declaration and a method call through a value do not count), or a
`let`/`var` of a name holding `fd` typed `Int32`, fails unless its line is
an exemption; an exemption no longer found fails too. It read 14 files and
found the four exempt lines (`descriptor-rule files=14 findings=4
exempt=4`):

| Line | Why exempt |
|---|---|
| `KajoDev/Server.swift: defer { close(fd) }` | `ProtocolServer.answers`: a probe's socket, opened, connected and closed in one function |
| `KajoDev/Transport.swift: let n = unsafe poll(&p, 1, left)` | `BonjourResolver`: dns_sd's own socket, closed by `DNSServiceRefDeallocate` |
| `KajoAppDevelopment/Serving.swift: ... unsafe write(fd, ...)` | `PairingTokenStore`: the token's temporary file, opened, written and closed in one function |
| `KajoAppDevelopment/Serving.swift: let closed = close(fd) == 0` | the same file's close, beside its open |

The scan is a text rule, not a type check: a number passed to a system
call not on its list, or under another name than `fd` in an `Int32`,
passes it. `thePlantedViolationsAreFound` holds the scan to four planted
lines and seven that must not count; by hand, a planted
`_ = Darwin.shutdown(planted, SHUT_RDWR)` in `Client.swift` failed the
real test (`broken/rule.txt`).

### Tests and broken variants

`Tests/KajoCompilerTests/DescriptorTests.swift`, suite `DescriptorTests`:
close twice from two threads (200 rounds, close(2) once, one first);
close while blocked in a read (the read answers the end, then one close);
close under an operation held in its window by `inWindow`, for a read and
for a listening socket's accept (64 sockets opened in the window, none got
the number; close(2) 0 in the window and 1 after); every operation after
close refused with `systemCalls` unchanged; a dropped descriptor closed
and counted; a hold closes when it ends; `noProductDescriptorIsDroppedWithoutAClose`
(a TCP session opened and closed, then the product's four labels count 0
leaks process-wide); position 5's test. Every wait prints through
`printLargestMargin` (`descriptor.<name>`, no per-run text).

Runs (`~/kajo-scratch/descriptor/work/`): alone `suite-alone.txt` (40
tests, the F3, F8, `descriptorCloses` and `lateWrites` tests among them,
passed); under twelve busy loops `suite-loaded.txt` (passed); under
ThreadSanitizer with the twelve loops `suite-tsan-loaded.txt` (41 tests
passed, 0 `WARNING: ThreadSanitizer`, `rc=0 loops_left=0`).

Broken variants (each a copy of `Descriptor.swift` in
`~/kajo-scratch/descriptor/broken/`, made by `variants.py`, built in
`broken/base` from 29663c7, never committed), each failing its test:

| Variant | Output | Failed with |
|---|---|---|
| `nowait`: close(2) at once, operations in flight or not | `broken/nowait.txt` | in flight, read: "closes in the window 1 (want 0), the number reused by a socket opened in the window true (want false)"; accept: the same, and the accept did not return in 120 s (it waited on the reused number) |
| `notidempotent`: a second close closes again | `broken/notidempotent.txt` | "round 0: close(2) ran 2 times", all 200 rounds |
| `nocheck`: an operation does not check close asked | `broken/nocheck.txt` | "system calls after close: 8 (want 0)", each operation not refused |

Position 5's test (`aStoppedServersAcceptLoopNeverTakesANewServersConnection`):
30 of 30 rounds with the fault on 2024f93 plus the switch (part 1), 0 of
30 on fb0a998 (`work/force-fix-1.txt` to `-3.txt`: `sameNumber=0
clientEnded=0 bAccepted=1 oldLoopEnded=1` in every round: A's number stays
open while its accept holds it, so B gets another, and the accept is woken
and refused).

### The round trip again

The same harness on a release build of 42782fe (`work/rtt-head`) and of
2024f93 (`work/rtt-start`), ten interleaved pairs, start first in pairs 1
to 5 and head first in 6 to 10 (`~/kajo-scratch/descriptor/part5/`),
thermal state 0 on every line, `lateWrites=0` on every line:

| pair | start mean µs | head mean µs | start p50 | head p50 |
|---|---|---|---|---|
| 1 | 200.0 | 201.3 | 197.9 | 197.9 |
| 2 | 198.4 | 206.2 | 195.9 | 203.8 |
| 3 | 202.4 | 204.8 | 200.5 | 202.9 |
| 4 | 199.7 | 201.0 | 198.0 | 200.1 |
| 5 | 202.0 | 206.4 | 200.1 | 201.2 |
| 6 | 205.8 | 208.9 | 201.6 | 205.1 |
| 7 | 195.7 | 195.7 | 194.9 | 195.1 |
| 8 | 195.7 | 195.8 | 195.0 | 195.5 |
| 9 | 194.2 | 197.2 | 193.5 | 195.6 |
| 10 | 197.9 | 197.7 | 197.4 | 196.1 |

Start: mean 194.2 to 205.8 µs (median 199.1), p50 193.5 to 201.6
(median 197.7). Head: mean 195.7 to 208.9 (median 201.2), p50 195.1 to
205.1 (median 199.0). The head's median is 2.1 µs (1.1 percent) above the
start's, inside the start's own spread (11.6 µs over these ten, 3.6 µs
over part 1's five). The pairs lean one way: the head was slower in 8 of
10 pairs, by a median of 1.9 µs. The lock pairs added per round trip
(about eight, enter and leave of four operations) do not account for 2 µs;
no disassembly or placement check was made, so whether the lean is the
code or the link is not known.

### Starting positions, right or wrong

1. Right. `Descriptor` in `Sources/KajoDev/Descriptor.swift` owns one
   private number, and every system call on it is a method or runs in
   `withNumber`. One addition: an internal `numberForTests`, read only by
   tests that compare numbers, never passed to a system call.
2. Right in shape (a final class, one lock, in flight, close asked,
   closed; the close(2) by whichever leaves second), wrong on one point:
   "shuts the socket down so that blocked operations return" does not hold
   for a listening socket on Darwin (part 1's probe: ENOTCONN, `accept`
   stays blocked). A listening descriptor polls its number beside a pipe
   that `close()` writes to. `close()` also enters as an operation of its
   own while it wakes the others, so a concurrent last operation cannot
   close the number under its `shutdown`.
3. Right. The counted class was built: the number is shared by a reading
   thread, a write queue and any closer, and a close in `deinit` alone would
   have tied the close's time to whichever block held the last reference.
   `deinit` closes only what nobody closed, and counts it.
4. Right, with three details. `Connection` lost `shut` as well as
   `finished`, and keeps `closed`, which orders its writes against its
   close; `ClientConnection` holds a `Descriptor?` (nil until connected,
   never reset), which is not the `-1` sentinel's "closed"; the readers
   hold the descriptor for their whole loop (`whileHeld`), which is what
   keeps F8's test (`seenInCallback == 0`) passing unchanged.
5. Right: forced, 30 of 30 on 2024f93 with the switch, 0 of 30 after the
   fix (fb0a998).
6. Right. `openStream` and `connectTCP` answer a `Descriptor`. The brief's
   "changes its callers in the tests" was wrong: no test called either.
7. Right, as a text rule: the arity of each system call tells a system call
   from a method of the same name (`write(line)`, `close()`), plus a rule for
   a number kept in an `Int32` named with `fd`. Four exemptions.
8. Wrong on the count, right on the outcome: an operation is two lock
   pairs (enter and leave), not one, and a reader's loop one more hold;
   the round trip stayed inside the start's own spread (the head's median
   1.1 percent above it, leaning slower in 8 of 10 pairs).
9. Right: the F3 and F8 tests pass on the start (the baseline's gates) and
   on the head unchanged; the type's tests have no counterpart on the
   start; their evidence is the three broken variants and position 5's
   test, which failed 30 of 30 there.

### Gates

`scripts/check-tier.sh --dry-run origin/master` on 42782fe named the Swift
tier with the protocol fuzzer (`~/kajo-scratch/descriptor/check-dry-run.txt`).
`KAJO_CHECK_OUT=~/kajo-scratch/descriptor/check just check origin/master`
on 42782fe, the final code commit; the run's directory was moved aside as
`~/kajo-scratch/descriptor/check-run1-failed/` because one gate failed. Its
`gates.log` ends `check-tier done swift failed=1 3765s`. Gate times against
the gate-reliability baseline (9dd2536, `~/kajo-scratch/gate-reliability/check/gates.log`):

| Gate | rc | here | baseline |
|---|---|---|---|
| clean-build | 0 | 21 s | 20 s |
| swift-test | **1** | 339 s | 305 s |
| tsan-load | 0 | 2691 s | 2612 s |
| kernel-test | 0 | 129 s | 127 s |
| apps | 0 | 133 s | 128 s |
| new-check | 0 | 278 s | 272 s |
| fuzz (protocol, 120 s) | 0 | 174 s, `runs=368967 build=ok`, "libFuzzer build: ok" | not in that tier |
| check-tier-test | not run (no gate script changed) | | 30 s |

`leftover=0` on every gate line. `tsan-load`: 0 `WARNING: ThreadSanitizer`
in its five shard outputs; 486, 3, 2, 178 and 39 tests passed.

`swift-test` failed on one test the module did not write and that uses no
descriptor: `CloseWaitTests.aCloseWithProcessesWaitingForeverReturns`
(`CloseWaitTests.swift:92`, `drive(vm) { vm.liveProcessCount == 3 }`,
"live 2", after 62.5 s; `check-run1-failed/bundles/swift-test.compiler.txt`).
It passed in the same run's `tsan-load`. Counted under a rule written
first (`~/kajo-scratch/descriptor/thin/rule.txt`, 20:52:52):
`scripts/test-bundles.sh` from an archive of each commit, alternating, 3
runs each: head 42782fe 0 of 3, start 2024f93 0 of 3
(`thin/counts.txt`; start's first run failed another test,
`aClassDefinedIntoATagFromTheBrowserMovesWithItsTag`, in the tools shard).
Under the rule neither "the module caused it" nor "it was thin before" is
shown: 1 of 4 on the head counting the gate, 0 of 3 on the start. The
tier was not run again.

### The bar

Not met:

7. The Swift tier did not pass: `failed=1` (swift-test, the CloseWait test
   above, not reproduced in 3 more runs on either commit). Every other
   item of the item holds: "libFuzzer build: ok", 0 sanitizer reports,
   `leftover=0` on every line.

Met:

1. Every number stored in a property or crossing a thread in
   `Sources/KajoDev` and `Sources/KajoAppDevelopment` is a `Descriptor`;
   `noSystemCallOnARawNumberOutsideTheType` passes with four exemptions,
   each with its reason (a text rule; see above for what it cannot see).
2. The three classes hold no closed-once state for the number; what went
   is listed under "What was built".
3. The type's tests pass alone, under twelve busy loops and under
   ThreadSanitizer with the loops; each of the three broken variants fails
   its test (`broken/`).
4. Position 5 forced (30 of 30) and fixed (0 of 30).
5. The round trip on 42782fe is inside 2024f93's own spread (median 1.1
   percent above; the head slower in 8 of 10 pairs). Both tables are above
   with their files.
6. `lateWrites` reads 0 in every test that reads it
   (`noWriteRunsAfterItsConnectionsClose`,
   `noClientWriteRunsAfterItsConnectionIsReleased`, in every run above) and
   on every round-trip line.
8. Each starting position is answered above.

### Deviations

- `openStream`'s new type moves `ProtocolClient` and `ClientConnection`
  in one commit (52fe4ce), not one each.
- The forcing test on the starting commit ran from
  `scripts/ForceTest.swift` (the same steps and print as the committed
  test, under another name and with its own helpers) in a copy with the
  switch; the committed test is in the fix's commit.
- The round trip was measured with a harness kept in the scratch directory
  (`scripts/RTTMeasure.swift`), not committed.
- A fix beyond the brief: `Connection.readable` answering nil after a close
  (42782fe), because the refused poll had been read as the unpaired limit.

### Not done

- The tier did not pass on the final code commit and was not run again.
- No disassembly or placement check of the round trip's lean.
- `just ios-check` typechecks `KajoVM` only; `KajoDev` was checked for iOS
  by `just apps` (0 warnings, 0 errors), not by `ios-check`.

### Found and not this module's

- `CloseWaitTests.aCloseWithProcessesWaitingForeverReturns` failed once in
  a plain gate (1 of 4 on the head, 0 of 3 on the start).
- `aClassDefinedIntoATagFromTheBrowserMovesWithItsTag` failed once on the
  start in the counting runs.
- The core's file primitives (`ObjectModel/LiveClasses.swift` 901, 957,
  980) open and close their numbers in one function, by a grep only; the
  stored or cross-thread shape was not seen there.
- `just ios-check` does not typecheck `KajoDev` or `KajoAppDevelopment`.

### Open questions, with what was built

1. The counted class or a close in `deinit` alone: the counted class was
   built.
2. The listening sockets to the type when position 5 is refuted: position
   5 was forced, so they moved as its fix.
3. `openStream` answers a `Descriptor`: built; no test called it.
4. A descriptor dropped without `close()`: closed in `deinit` and counted
   by label; the type's tests assert their labels at 0 and
   `noProductDescriptorIsDroppedWithoutAClose` asserts the product's four
   labels at 0.
5. New: should the tier run again on 42782fe for bar 7, or the
   `swift-test` gate alone through `gates-lib.sh`? Recommended: the gate
   alone, since nothing changed after the run and every other gate passed.
