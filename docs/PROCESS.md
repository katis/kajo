# How Kajo is built

This is the working process between the owner and the AI sessions that
build Kajo. It was a habit of one long conversation and of that session's
private notes; it lives here so that a new session, a new tool or a new
person can pick the work up from the repository alone.

`AGENTS.md` is short and is loaded into every session: the rules that
bind every change and where to read the rest. `docs/decisions/` holds one
record per module, `docs/lessons/` what modules taught by area,
`docs/GATES.md` the gates, `docs/STRUCTURE.md` the map of the tree,
`docs/OPEN.md` what is open, `docs/PLAN.md` the order of work. This file
holds how a change goes from an idea to a pushed commit. Where this file
and a lesson disagree, the lesson is newer and wins; fix this file.

## What a change owes, by its kind

The owner's decision of 2026-12-23 (`docs/modules/process-2.md`): not
every change is a module. Find the kind first; when unsure, take the
heavier one.

| Kind | Before the code | Before the push | Written down |
|---|---|---|---|
| A fix to a test or a gate script | The failing run, kept | The fast gate; the changed script run once alone | The commit message. A line in `docs/OPEN.md` leaves if it was listed |
| A bug fix in product code | A test that fails before the fix | The fast gate | The commit message; a short record only when a rule, a default or an expected result changed |
| A feature outside the core | A short brief; tests named | The fast gate | A record |
| The core's protocols: collectors, safepoints, binding native code, workers in C, the object format, an image format | A brief; the model first where one exists; broken variants named | The fast gate, then `tsan-load`, `seeded`, `model-check` and `soak` | A record |
| A default or a speed claim | A rule written before the numbers, with a control | As its kind above, and the rule's own block | A record with the rule's reading |

The fast gate is `just check`: the build, the plain test gate, the
kernel's tests, `jit-default` and the gate scripts' own test, with the
short gates the diff's files owe (`docs/GATES.md` has the table). `just
check --dry-run` also says what it leaves to the night and to the weekly
run. The protocol kind's other gates are `just check --only
tsan-load,seeded,model-check,soak`; `just check --full` is the whole tier.
The slow gates (the loaded sanitizer, the release suite, the soak, the
seeded scheduler, the models, the fuzzers, the native gates, Linux's VM
tests, the apps' builds, the A/B, the Mac matrix) run every night on master's head
(`scripts/nightly.sh`), and everything, with the devices, weekly.

The morning rule: before any work starts, the last night's summary is
read. A failed night is the first job, before a new feature; the commits
since the last green night are the suspects.

An expected result is a file a gate compares with: a golden checksum,
`scripts/native-sends.txt`, a size ceiling in a gate script, a fixture a
test compares byte for byte, a table of sized or skipped tests. A commit
that changes one says so in its message, in the hand-back's first lines
and in the report to the owner.

The steps below are the full path, a module's. The lighter kinds take the
steps their row names: a fix needs no brief, no prompt file and no build
agent when the main session can make it in a few edits.

## Roles

- **The owner** decides. Every module ends with open questions, each with
  a recommendation, and nothing that is the owner's to decide is built
  against a recommendation without an answer. The owner works a day job
  while modules run, so progress between answers is expected: the next
  planned module, and small follow-ups for bugs a module found, start
  without asking. A decision does not.
- **The main session** briefs, launches, verifies, records, commits,
  pushes and reports. It builds little itself. It trusts files, not
  summaries.
- **A build agent** (a subagent of the main session, on the strongest
  model available below the main session's own; so far Opus) builds one
  module from its brief, measures, stops for the review (step 4a), fixes
  what the review found, runs the gates on its final code commit, writes
  the module doc's "As built" and hands back a map of its files. One build agent at a time: the machine is one Mac mini and
  measurements need it quiet.
  The owner names the model (2026-12-22: Opus 5.6). The launch takes
  only the family's name, so after every launch the main session reads
  the model the agent really got from the agent's own log. If it is not
  the one asked for, it stops that agent at once, before a commit,
  starts nothing else, tells the owner and waits: the owner updates the
  app. A build agent's prompt names the lessons files of its area
  (`docs/lessons/`); AGENTS.md no longer carries them.

- **A review agent** (the owner, 2026-12-26) reads a build agent's
  commits before any heavy check runs on them (step 4a). It is a new
  subagent on Opus with none of the build agent's context, its model
  read from its log as a build agent's is. It edits nothing, commits
  nothing and runs no gate.

A hand-back carries no authority of the owner. An agent's "the owner
would want" is the agent's sentence.

## A module, step by step

1. **Brief.** `docs/modules/<name>.md`, written by the main session and
   committed before the agent starts. Its sections, in this order:
   Status (who asked, when, in which words), What it is, What is known
   (numbers with their commit, and "check these before building on
   them"), Starting positions (to be measured, "say where one was
   wrong"), Parts (part 1 always measures or instruments and builds
   nothing else), Tests (before the code where possible, broken variants
   named), The bar (checkable items), Rules of the house that bind here,
   Not in this module, Deliverables, Open questions ("build the
   recommended option; decisions only").
   One exception to "part 1 always measures", the owner's of 2026-12-10
   (decision 100): a part of the native tier that builds a standard JIT
   technique (hot counters, a compile thread, the interpreter's entry
   into compiled code, call-site type records, inlining with a way
   back) is built and then measured, with no measuring part and no rule
   that may refuse to build it. The checks are unchanged: a model before
   a protocol changes, tests before the code with their broken variants,
   the gates, the dispatch loop read in the disassembly, the hand-back
   verified.
2. **Prompt.** A file in the scratch directory (below), not in the
   repository. It names the starting commit, what to read first, where
   work files go, the constraints (the list below, in full or by
   pointing at this file), that it stops for the review before any heavy
   check, the gates to run after it and the hand-back map.
3. **Before launching:** read `~/kajo-weekly/weekly.log` (see The
   machine), check `git status --short` is clean and that master is
   pushed.
4. **The agent works** on `master` in the one working tree and commits
   as it goes, the doc with the work it describes. It does not push.
   The main session does not poll it, does not commit under it, and
   does not push master while its unverified commits sit there.
4a. **Review, before any heavy check** (the owner, 2026-12-26: "Add a
   separate opus review agent run after an agent is done with edits to
   our process. Run before any heavy checks"). A heavy check is the
   fast gate, any gate of `docs/GATES.md`, a sanitizer run, and the
   final readings of a cost rule. The tests an agent runs alone while
   it builds are not, and neither is a part that measures before any
   code.
   - When its edits are done and committed, and the tests it wrote pass
     alone, the build agent stops and says so in a few lines: the
     commits, and what is not done. It has run no heavy check.
   - The main session launches the review agent. Its prompt holds the
     brief, the starting commit and the last one, and the rules that
     bind the change (`AGENTS.md`, `docs/INVARIANTS.md`, the lessons of
     the area). It does not hold the build agent's summary or what the
     main session expects to find.
   - The review agent reads the diff against the brief and the rules.
     It looks for: a fault in the code; a rule or an invariant broken;
     a starting position or a test of the brief left out and not said;
     a test that cannot fail, waits on a clock or does not make the
     order it asserts; an expected result changed and not named. It may
     build and run one test to show a finding. It hands back findings,
     the worst first, each with its file and line and the input or the
     order that makes it go wrong. "Nothing found" is an answer.
   - A review is a report, not proof: the main session reads each
     finding against the code. The ones that stand go to the same build
     agent, which still has its context. It fixes each, a fault with a
     test that fails before the fix, then runs the heavy checks on the
     final commit and hands back (step 5).
   - A finding that stands and is not fixed is in the record, with the
     reason. The review does not replace step 6.
   - The build agent does nothing while the review agent reads: still
     one thing at a time on the machine. The build agent ends its edits
     early enough that the review, the fixes and the gates end before
     the night's run.
   A fix the main session makes itself in a few edits has no review
   agent.
5. **Hand-back.** The agent's last message is a map: commits, each
   number with its file, gates with their `gates.log`, deviations, not
   done, things found that are not the module's, open questions with
   recommendations, processes checked dead.
6. **Verification by the main session**, from the files:
   - `git log`, `git status --short`, no stray process of Kajo alive.
   - `gates.log`: the commit on every line is the final code commit,
     every gate `rc=0`, the times against the previous module's
     `gates.log` (a gate ten times faster has changed; a test gate much
     slower is the module's cost and is said).
   - Test counts and "0 sanitizer reports" from the test gates' own
     output; each fuzzer's "libFuzzer build: ok" line and run count; the
     aligned A/B table; `shell-report.py --bar` over the matrices' raw
     rows, every column, whatever the module was about.
   - The module's own headline numbers re-read from their raw files; one
     quoted run of every switch, option and mode the module adds (run it
     if the agent did not); every number with no baseline given one.
   - An explanation is checked against the row it explains, and a field
     is read from the line of code that prints it.
   If a fix lands after the gate run, the tier runs again on the true
   final commit; when only test files changed after a run in which every
   other gate passed, the failed test gates may be run again alone
   through `gates-lib.sh`'s own definitions, said plainly.
7. **Recording.** `AGENTS.md`, `docs/PLAN.md`, `docs/OPEN.md` and
   `docs/decisions/` are edited by the main session only:
   - a new file `docs/decisions/<next number>-<name>.md` holds the
     record: what is not met first, what was measured and decided, the
     gates, what was not verified. Short: the module's doc holds the
     detail. `docs/decisions/INDEX.md` gains one line, of one or two
     sentences;
   - `docs/OPEN.md`: questions for the owner, work decided and not done,
     thin tests and unexplained numbers each gain or lose a line. It says
     what is open now, never what happened;
   - a lesson is written only when it would change what the next person
     does and is not already there. It goes at the end of its area's file
     in `docs/lessons/`: the rule first, the incident after, a few lines;
   - `docs/GATES.md` changes when a gate list changes, and
     `docs/STRUCTURE.md` when a directory or an entry point appears: each
     states the present, so a change replaces text and never adds a
     "since";
   - `docs/INVARIANTS.md` gains a row in the commit that adds a rule, with
     the check that holds it; `docs/STATUS.md` changes in the commit
     that moves a cell (a line that leaves `docs/OPEN.md`, a gate that
     gains a platform, a trial that becomes a product);
   - `docs/PLAN.md`: the module's row and the Status sentence;
   - `AGENTS.md` changes only when a rule that binds every change does.
     It never gains a list that grows with the modules, and
     `scripts/check-tier-test.sh` fails when it passes 12 KB.
   Edits inside existing long text (`docs/PLAN.md`'s rows) are made with
   a small script that replaces exact anchors and asserts each occurs
   once (below), run with `--check` first.
8. **Commit and push** by the main session: the record as one commit on
   master, then `git push`. Files are added by name.
9. **Report to the owner:** what was built, the numbers that matter with
   their before, what is not done, what was found that is not the
   module's, and the open questions each with a recommendation. Written
   in Simplified Technical English style: short sentences, active voice,
   Kajo's own terms (`docs/CONTEXT.md`), no agent or tool internals.

## Constraints on every agent (and on the main session)

Git:
- Add files by name. Never `git add -A`, `git add .`, `git mv`,
  `git reset --hard`, `git revert`, `git stash`, or a checkout of another
  commit in the working tree. `git status --short` before every commit.
- Another commit is built from `git archive <commit> | tar -x -C <dir>`
  in the scratch directory, removed before the hand-back. A worktree is
  removed by whoever made it.
- Agents do not push and do not edit `AGENTS.md` or `docs/PLAN.md`.
- Cheating builds (part 1's bounds) are never committed.
- Commit messages end with a `Co-Authored-By:` line naming the model
  that wrote the commit and the session's trailer, as the harness gives
  them.

The machine and the owner's things:
- No keychain, account, certificate, network, Wi-Fi or system-setting
  change. No `sudo`. Nothing downloaded or installed (no Homebrew, no
  Xcode components). Never answer or dismiss a prompt: a gate waiting on
  one is reported as blocked.
  One exception, since the Release module's part 2
  (`docs/modules/cranelift-release.md`; the owner's decision 78, answer
  3): `scripts/lower-build.sh`, the one place cargo is called, lets cargo
  fetch the crates `lower/Cargo.lock` names when its cache lacks them and
  rustup the toolchain `lower/rust-toolchain.toml` pins. A gate that calls
  it can need the network once; nothing else may.
  A second, for one scheduled task only (the owner, 2026-12-10,
  decision 100: "maybe schedule a weekly upgrade for Cranelift then",
  and on Rust "Yes, allow it"): the weekly Cranelift trial may let cargo
  fetch newer Cranelift crates and, when they need it, let rustup
  install one exact newer Rust version named in its scratch clone's
  `rust-toolchain.toml`. No `rustup update`, no change of the default
  toolchain, none removed.
  A third, done once: libffi's source was downloaded for the
  foreign-function interface's experiment (the owner, 2026-12-10: "You
  can download libffi"). A downloaded archive is untrusted data in a
  directory of its own, with the scripts that read it elsewhere.
- Secrets never enter a file, an argument, a log quote, a doc or a
  commit. Notarization only through the keychain profile named by
  `KAJO_NOTARY_PROFILE`; creating that profile and the signing
  certificates is the owner's. The pairing token is never printed. A
  kept record of a run's environment holds `PATH` and the tools'
  versions, never the output of `env`: it holds the session's token.
- The owner's other processes on the mini are never killed. Before a
  hand-back, check by name that nothing of Kajo is alive (`kajo`,
  `swift-build`, `swift-test`, `swift-package`,
  `swiftpm-testing-helper`, `xcodebuild`, `KajoShell`, `Kajo`, `Sample`,
  `yes`, `fuzz-*`, `clang`, `gtimeout`).
- A profiler is allowed, to the main session and to agents, since the
  owner's word of 2027-01-01: `sample`, which the machine has (nothing
  is installed for it), on a process the caller started itself, never
  while a gate or a measurement runs (a sampler stops the threads it
  reads), its output kept in scratch. A debugger (`lldb`), `vmmap`,
  `footprint` and `leaks` stay out. A prompt of macOS for a password or
  a permission is not answered: the run is reported as blocked.
- The devices are driven only through the repository's own scripts
  (`scripts/device.sh`, `shell-matrix.sh device`, `remote-session.sh
  device`, `app-roundtrip.sh device`, `device-rows.sh`,
  `foreign-device.sh`; `xcrun devicectl list devices` to look), and never
  while a gate or a measurement runs on the mini.
- Docker on the mini (OrbStack) is the owner's. Kajo uses one image
  there, `swift:6.4.4`, pulled once at the owner's word (2026-12-23);
  the one before it, `swift:6.4.2` (2026-11-28), stays and runs nothing.
  Nothing else is pulled, built, committed, pushed or logged in to, and
  OrbStack is never started, stopped or configured. A container of
  Kajo's is named `kajo-linux-*` and runs `--rm --network none` under
  `gtimeout`, the repository read-only and one build directory mounted
  (`scripts/linux.sh` is the form); only such a container is ever
  stopped. Before a hand-back `docker ps -a --filter name=kajo-linux` is
  empty, and the weekly run's hours hold for containers too.
- No paid CI. Nothing is uploaded or tagged but by the release script at
  the owner's word.

Running things:
- One thing measures at a time. Speed numbers come from aligned builds,
  five interleaved runs, checksums equal, the thermal state on each
  line; a before and after on a device runs in both orders.
- Waits are bounded and on a pid or a file (`gtimeout`). Never
  `tail -f`, `caffeinate`, a foreground `sleep N; cmd`, a loop on
  `pgrep -f <name>`, or a background loop that can outlive the agent.
  Long runs go to the background and the harness's notice ends the wait.
  A background run is started with the tool's own bound set past the
  run's length (three hours for a tier): at the tool's default it is
  stopped after ten minutes.
- PATH has swiftly's swift.org toolchain first; a gate run records its
  PATH. Say which toolchain in the doc.
- zsh: `status`, `path` and `argv` are reserved; quote globs and `==`;
  brace a variable that a colon follows (`${config}:st`, since `$config:s`
  is a modifier).
  Always absolute paths; the shell's working directory resets.
- Python over data that is not ours runs with `-I`.
- A changed gate script is run once on its own before the gate run. A
  new suite runs once under ThreadSanitizer with the twelve busy loops
  before the tier.

## Gates

`just check <base>` on the final code commit, with `KAJO_CHECK_OUT`
pointing into the module's scratch directory. The gates follow the diff
and the kind of change (above; `docs/GATES.md`). A gate that
fails on the module's own work is fixed and said; one that fails on
something else is investigated and handed back, not run again and again.

## The machine

- A Mac mini (M2 Pro) with an iPhone 13 Pro and an iPad Pro 12.9-inch
  3rd generation attached; their identifiers are in the device scripts.
- Toolchains: swiftly's swift.org toolchain is first on PATH and
  `.swift-version` names the version a build uses (6.4.4 since
  2026-12-23). The one before it (6.4.2) stays installed, because
  `scripts/ab.sh` builds its base commit where the base's own
  `.swift-version` applies. Xcode has a Swift of its own; the gates that
  call it (`apps`, `new-check`, `ios-check`, the matrices) write its
  version into `gates.log`. `gtimeout` is Homebrew's. Rust is pinned in
  `lower/rust-toolchain.toml` and reached only through
  `scripts/lower-build.sh`. Installing or updating any of them is the
  owner's word each time.
  Signing, accounts, Local Network permissions and keychain prompts are
  the owner's; when one blocks, report it and measure what can be
  measured without it.
- **The weekly run** (`scripts/weekly.sh`, a LaunchAgent) starts on
  Mondays at 02:00 and takes the machine for some hours. Before any
  agent, gate or device run, read `~/kajo-weekly/weekly.log`: a `weekly
  start` with no `weekly done` after it means the machine is the
  weekly's. Nothing of Kajo is alive from Monday 01:45 until `weekly
  done`; a core-tier run (about 3.2 hours) does not start on Sunday
  after 21:00; an agent mid-module at that time stops cleanly, commits
  and hands back what stands. After a weekly run the main session reads
  `~/kajo-weekly/<date>/summary.md` and reports what failed.
- **The nightly run** (`scripts/nightly.sh`, a LaunchAgent) starts at
  02:00 on Tuesday to Sunday, runs on the tree as checked out when HEAD is
  not the last finished night's commit, and takes about 3.5 hours. Nothing
  of Kajo runs from 01:45 until its `nightly done` line in
  `~/kajo-nightly/nightly.log`, containers included; a process of Kajo
  alive at 02:00 means no night, with a line that names it. The tree is
  clean and on master by then: a night over a dirty tree is not counted.
  Each morning the main session reads that log's last line and the first
  line of `~/kajo-nightly/<date>/summary.md` (`just nightly-status` prints
  both), then its commits, expected results and margins; `RED` starts the
  morning rule above. A `nightly start` with no `nightly done` or `nightly
  stopped` after it is a run in progress, or one that was killed.
- **The weekly Cranelift trial** (a scheduled task of the desktop app,
  `kajo-cranelift-upgrade-check`, Fridays at about 03:13, only while the
  app is open; its prompt is kept in
  `~/kajo-scratch/cranelift-upgrade/prompt.md`) tries a newer Cranelift
  in a `git clone --local` under `~/kajo-scratch/cranelift-upgrade/<date>/`
  when crates.io has one and the machine is free, and writes one line in
  `~/kajo-scratch/cranelift-upgrade/log.txt` and a `report.md`. It never
  touches the checkout and never pushes. The main session reads that log
  before it starts a module; an upgrade that looks good is landed as a
  small module of its own, with the core tier.
- **Work files** live in `~/kajo-scratch/<module>/`, never in a
  session's temporary directory or `/tmp`: prompts, record scripts, raw
  measurements, `just check` outputs. A module's final `check/`
  directory is the next module's baseline for gate times and matrix
  rows. Large builds are removed before a hand-back; the tables' raw
  inputs stay. The directory is not backed up by the repository, so
  every number a doc states names its file and the doc carries the
  number.

## The record script

Each record is a throwaway script kept beside the module's scratch
files. Its whole mechanism:

```python
#!/usr/bin/env python3
import sys
root = "<repo>/"
check = "--check" in sys.argv
edits = {}

def edit(path, old, new):
    text = edits.get(path)
    if text is None:
        text = open(root + path, encoding="utf-8").read()
    n = text.count(old)
    assert n == 1, f"{path}: anchor occurs {n} times: {old[:80]!r}"
    edits[path] = text.replace(old, new)

# edit("docs/decisions/INDEX.md", "<the last record's line>\n", that line + LINE)
# edit("docs/OPEN.md", "<a line that is no longer open>\n", "")
# edit("docs/PLAN.md", "| next | **<module>", "| built | **<module>")

if check:
    print("ok:", ", ".join(edits))
else:
    for p, t in edits.items():
        open(root + p, "w", encoding="utf-8").write(t)
```

All edits apply or none does. `docs/PLAN.md`'s rows are very long lines:
read them with `cut -c` or a short Python slice, never whole.

## When the owner answers

An answer is appended to the record it answers in `docs/decisions/` under
a dated line, with the owner's words where they are short ("as
recommended" is enough), and the question leaves `docs/OPEN.md`. If an agent's unverified commits sit
on master when the answer arrives, the answer is written to a note in
the scratch directory and recorded with the next record commit. An
answer that changes what is built becomes a brief or a follow-up, not an
edit made on the side.

## Reviews and releases

- A whole-tree review is done by several readers with one area each,
  told to read for the invariant its neighbours keep and to name the
  path; findings go to `docs/reviews/<date>/`, the fixes are a module,
  and each fix's test is run on the starting commit first.
- A release is `KAJO_NOTARY_PROFILE=<profile> just release <tag>` at the
  owner's word (`docs/modules/distribution.md`); the keychain prompt it
  may raise is the owner's to answer.
