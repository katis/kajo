# Gate tiers (docs/modules/gate-tiers.md): how one gate runs, sourced by
# scripts/check-tier.sh, scripts/nightly.sh and scripts/weekly.sh. Each gate is a name with a
# command line, a bound and a check of its output; the command runs in the
# repository root under `gtimeout` into <out>/<gate>.txt, and gates.log gets
# a start line naming the commit and the toolchain and an end line with the
# exit status and the seconds it took (the final-mark module's pattern); since
# the weekly margins (docs/modules/weekly-margins.md) the start line ends with
# the gate's bound, the gtimeout it runs under, which scripts/margins.py reads:
#
#   2026-11-07 08:08:11 bcee36d start clean-build (swift: Apple Swift version 6.4.2 ...) bound=3600s
#   2026-11-07 08:08:30 bcee36d end clean-build rc=0 19s
#
# The caller sets GL_ROOT (the repository) and GL_OUT (the output
# directory), calls gl_init, then gl_gate <name> for each gate, and
# installs gl_cleanup in its traps. GL_FUZZ_SECS (600), GL_FUZZ_TARGETS
# (the fuzz gate's targets, all four), GL_LINUX_PIECES (the linux gate's
# pieces; unset, the weekly run's five, no sanitizer piece), GL_RUNS (the matrix's RUNS, 3) and
# GL_AB_BASE (the A/B's base commit) parameterize the gates that take them;
# GL_UDID[<label>] names a device for matrix-<label>.

typeset -gA GL_UDID
GL_FUZZ_SECS=${GL_FUZZ_SECS:-600}
GL_FUZZ_TARGETS=${GL_FUZZ_TARGETS:-kasm snapshot syntax protocol}
GL_RUNS=${GL_RUNS:-3}
GL_AB_BASE=${GL_AB_BASE:-}
GL_LINUX_PIECES=${GL_LINUX_PIECES:-}
GL_FAILED=()
GL_CHILD=
GL_LOAD=
GL_TAG=

gl_init() {
  mkdir -p $GL_OUT
  GL_LOG=$GL_OUT/gates.log
  GL_COMMIT=$(git -C $GL_ROOT rev-parse --short HEAD)
  GL_SWIFT=$(swift --version 2>&1 | head -1 | cut -c1-60)
}

gl_log() { print -r -- "$(date '+%F %T') $GL_COMMIT $*" >> $GL_LOG }

# Inlined sends, part 3, step 0 (docs/modules/inlined-sends.md): which Xcode
# a gate ran on. Xcode updated itself under a tier once (27.2 to 27.3 in the
# night of 2026-12-15) and nothing in gates.log said so. gl_xcode prints
# `xcodebuild -version`'s two words as <version>/<build> (none when it does
# not answer in 30 s); GL_XCODEBUILD names a stand-in (the tests').
# gl_xcode_gate <gate>: true for the gates that call xcodebuild or devicectl.
gl_xcode() {
  local v
  v=$(gtimeout 30 ${GL_XCODEBUILD:-xcodebuild} -version 2>/dev/null | awk '/^Xcode / { x = $2 } /^Build version / { b = $3 } END { if (x != "") print x "/" b }')
  print -r -- ${v:-none}
}
gl_xcode_gate() {
  case $1 in apps|new-check|mac-shell-tests|matrix-*|foreign-*) return 0 ;; esac
  return 1
}
# gl_xcode_start / gl_xcode_change: the run's Xcode at its start, and at its
# end " xcode-changed=<start>-><end>" when it is not the one at its start
# (nothing when it is), for the run's last line.
gl_xcode_start() { GL_XCODE_START=$(gl_xcode) }
gl_xcode_change() {
  local x=$(gl_xcode)
  [[ -n $GL_XCODE_START && $x != $GL_XCODE_START ]] && print -r -- " xcode-changed=$GL_XCODE_START->$x"
}

# gl_spec <gate>: sets spec_cmd (a zsh command line run in the repository
# root), spec_timeout (seconds), spec_load (1: under twelve busy loops) and
# spec_check (a gl_check_<name> run on the output when the command exits 0,
# or -). Returns 1 for an unknown gate.
gl_spec() {
  local id=$1 o=$GL_OUT
  spec_timeout=3600 spec_load=0 spec_check=- spec_cmd=
  case $id in
    clean-build)     spec_cmd="rm -rf .build/clean-check && swift build --scratch-path .build/clean-check"; spec_check=clean ;;
    # Check time (docs/modules/check-time.md, part 2): the suite as three
    # shards side by side (scripts/test-bundles.sh: one build, the VM tests,
    # the random programs and the compiler tests each a process of its own;
    # their outputs into <out>/bundles/ and then, in order, the gate's).
    swift-test)      spec_cmd="scripts/test-bundles.sh $o/bundles/swift-test" ;;
    swift-test-load) spec_cmd="scripts/test-bundles.sh $o/bundles/swift-test-load"; spec_load=1 ;;
    tsan)            spec_cmd="scripts/test-bundles.sh $o/bundles/tsan --sanitize=thread --scratch-path .build/tsan-check"; spec_timeout=10800 ;;
    # Four hours: it took 10584 s on 2026-12-29 (5878 s four days before;
    # the calling-C suites, which run one at a time, are its length).
    tsan-load)       spec_cmd="scripts/test-bundles.sh $o/bundles/tsan-load --sanitize=thread --scratch-path .build/tsan-check"; spec_timeout=14400; spec_load=1 ;;
    ios-check)       spec_cmd="just ios-check"; spec_check=clean ;;
    arc-check)       spec_cmd="just arc-check" ;;
    # The seeded scheduler (docs/modules/seeded-scheduler.md, part 7): the
    # seeded build, its suites, and no scheduler symbol in the default kajo.
    seeded)          spec_cmd="just seeded"; spec_timeout=2400 ;;
    golden)          spec_cmd="just golden" ;;
    # The headless VM on Linux (docs/modules/linux.md, part 6): kajo and the
    # VM tests in the swift:6.4.4 container. GL_LINUX_PIECES names the
    # pieces a tier runs (part 1's size rule, the doc's table); the weekly
    # run leaves it unset and runs the six below (`stop` since
    # docs/modules/linux-small-faults.md). The sanitizer pieces
    # (tsan, tsan-load) run by hand, `just linux tsan`: the VM shard ends in
    # the sanitizer runtime's own CHECK failure there and cannot pass
    # (docs/decisions/63-linux.md, the main session's decision).
    linux)           spec_cmd="scripts/linux.sh ${GL_LINUX_PIECES:-build golden kernel-test stop vm-tests vm-tests-load}"
                     spec_timeout=$(( ${#GL_LINUX_PIECES} ? 3600 : 28800 )) ;;
    native-golden)   spec_cmd="just native-golden" ;;
    native-kernel-test) spec_cmd="just native-kernel-test" ;;
    native-cc)       spec_cmd="just native-cc" ;;
    # The native tier's core, part 3 (docs/modules/native-tier-core.md): the
    # late check (the twelve kernels bound late against bound at start,
    # st-replace's retirements and reuses, the kernel's and the tools' tests
    # bound late) in one configuration; the weekly run's, and owed by a
    # change to scripts/native-check.sh. No tier lists it (part 2's rule:
    # it adds more than a quarter of native-golden's time).
    native-late)     spec_cmd="env NATIVE_CONFIGS=lowered scripts/native-check.sh late"; spec_timeout=3600 ;;
    # The native tier, compiling in the process, part 2a
    # (docs/modules/native-tier-compile.md): the configuration memory (the
    # twelve kernels compiled into memory at 1 and 8 workers against the
    # fixture, both images' tests compiled into memory); the weekly run's,
    # owed by a change to scripts/native-check.sh, in no tier's own list
    # (part 2a's rule: 39 and 31 percent of native-golden's and
    # native-kernel-test's time, over the quarter).
    native-memory)   spec_cmd="env NATIVE_CONFIGS=memory scripts/native-check.sh golden && env NATIVE_CONFIGS=memory scripts/native-check.sh kernel-test"; spec_timeout=3600 ;;
    # The native tier, compiling in the process, part 2c: the configuration
    # jit (the compile thread: the twelve kernels at 1 and 8 workers, both
    # images' tests under --jit all and product); the weekly run's, owed by
    # a change to scripts/native-check.sh, in no tier's own list (the rule,
    # ~/kajo-scratch/native-tier-compile/part2c/rule/rule.txt: 95 s against
    # native-golden's 177, 103 s against native-kernel-test's 96).
    native-jit)      spec_cmd="env NATIVE_CONFIGS=jit scripts/native-check.sh golden && env NATIVE_CONFIGS=jit scripts/native-check.sh kernel-test"; spec_timeout=3600 ;;
    # The native tier, compiling in the process, part 2b, step 0b: the
    # lowering's unit tests (scripts/lower-build.sh test, the passed count
    # against the tests the crate defines); the weekly run's, owed by a
    # change under lower/ or to scripts/lower-build.sh, in no tier's own
    # list (the rule, ~/kajo-scratch/native-tier-compile/part2b/rule/rule-0b.txt:
    # 39 s from a cold test build against native-cc's 138 s, over the quarter).
    lower-test)      spec_cmd="scripts/lower-build.sh test"; spec_timeout=1800 ;;
    test-release)    spec_cmd="just test-release" ;;
    model-check)     spec_cmd="just model-check" ;;
    soak)            spec_cmd="just soak" ;;
    # Gate speed (docs/modules/gate-speed.md, change 2): the targets in
    # GL_FUZZ_TARGETS built one after another and run side by side, each
    # for GL_FUZZ_SECS into <out>/fuzz-<target>.txt; gl_gate copies a line
    # per target into gates.log.
    fuzz)            spec_cmd="scripts/fuzz-gate.sh $GL_FUZZ_SECS $o $GL_FUZZ_TARGETS"; spec_timeout=$(( GL_FUZZ_SECS + 3600 )); spec_check=fuzz ;;
    # Gate speed, change 8: the gate scripts' own test.
    check-tier-test) spec_cmd="scripts/check-tier-test.sh"; spec_timeout=900 ;;
    apps)            spec_cmd="just apps" ;;
    # Check time (docs/modules/check-time.md, part 4): the by-hand broken
    # variants that need no source change, each once, each as recorded.
    broken-variants) spec_cmd="scripts/broken-variants.sh $o/broken-variants"; spec_timeout=10800 ;;
    # The verifier's faults (docs/modules/verifier-faults.md, part 4): a
    # debug kajo test verifies at the build's level, and the owner's answer
    # of 2026-11-20 puts the heap verifiers in the release build's kernel
    # gate only (test-release; 3 times the debug run here), so the debug
    # kernel gates say --no-verify.
    # Since docs/modules/loop-pin-hot-default.md (step 3) `kajo test` runs
    # the hot JIT by default on macOS; the debug kernel gates mean the
    # interpreter and say so (--jit off); jit-default runs the default.
    kernel-test)     spec_cmd="just kernel-test --no-verify --jit off" ;;
    new-check)       spec_cmd="just new-check" ;;
    build-image)     spec_cmd="swift run kajo build-image -o $o/kernel.img" ;;
    dev-image)       spec_cmd="swift run kajo build-image -o $o/dev.img --with tools --with types" ;;
    tools-test)      spec_cmd="swift run kajo test $o/dev.img --no-verify --jit off" ;;
    # The default itself (step 3 of docs/modules/loop-pin-hot-default.md):
    # the kernel's and the development image's tests with no engine named,
    # in the debug kajo the tier already built, after the lowering's library
    # (the one place cargo is called); each summary must name the hot JIT,
    # so a default that fell back fails the gate.
    # Serving under the JIT, step 2 (docs/modules/jit-serving.md): and a
    # serving kajo on that image with no engine named, which must serve
    # under the hot JIT (scripts/serve-default.sh).
    jit-default)     spec_cmd="scripts/lower-build.sh && swift run kajo build-image -o $o/dev-default.img --with tools --with types && swift run kajo test --no-verify && swift run kajo test $o/dev-default.img --no-verify && scripts/serve-default.sh $o/dev-default.img"
                     spec_check=jitdefault ;;
    compiler-tests)  spec_cmd="swift test --filter KajoCompilerTests" ;;
    # The hot JIT's set-up, step 0a (docs/modules/jit-setup.md): and the
    # tests mode under jit=hot, which must compile and enter code.
    mac-shell-tests) spec_cmd="rm -f $o/mac-tests-rows.txt; scripts/mac-shell.sh build && scripts/mac-shell.sh run $o/mac-tests-rows.txt mode=tests && scripts/mac-shell.sh run $o/mac-tests-rows.txt mode=dev quit=1 && scripts/mac-shell.sh run $o/mac-tests-rows.txt mode=dev jit=off quit=1 && scripts/mac-shell.sh run $o/mac-tests-rows.txt mode=tests jit=hot; cat $o/mac-tests-rows.txt"
                     spec_check=mactests ;;
    ab)              spec_cmd="scripts/ab.sh ${GL_AB_BASE:-<merge base>} $o/ab"; spec_timeout=7200 ;;
    # Every step's status counts (the review fixes, part 2, item 11): the
    # matrix, the report and the bar each fail the gate, the later steps
    # still run so the output says what there was. GL_MAC_SHELL and
    # GL_SHELL_MATRIX stand in for the scripts in check-tier-test.sh.
    matrix-mac)      spec_cmd="${GL_MAC_SHELL:-scripts/mac-shell.sh} build && { rc=0; mkdir -p $o/matrix-mac; RUNS=$GL_RUNS ${GL_SHELL_MATRIX:-scripts/shell-matrix.sh} mac $o/matrix-mac || rc=1; scripts/shell-report.py $o/matrix-mac > $o/matrix-mac/report.md || rc=1; scripts/shell-report.py --bar $o/matrix-mac || rc=1; exit \$rc; }"
                     spec_timeout=$(( 7200 * GL_RUNS )) ;;
    matrix-*)        local label=${id#matrix-}
                     [[ -n ${GL_UDID[$label]:-} ]] || return 1
                     spec_cmd="RUNS=$GL_RUNS scripts/device-rows.sh ${GL_UDID[$label]} $o/matrix-$label"
                     spec_timeout=$(( 3600 + 7200 * GL_RUNS )) ;;
    # Calling C from apps, part 4 (docs/modules/ffi-apps.md): a generated app
    # that calls C, launched on a device.
    foreign-*)       local label=${id#foreign-}
                     [[ -n ${GL_UDID[$label]:-} ]] || return 1
                     spec_cmd="scripts/foreign-device.sh ${GL_UDID[$label]} $o/foreign-$label"
                     spec_timeout=10800 ;;
    *) return 1 ;;
  esac
  return 0
}

# gl_describe <gate>: one line for --dry-run.
gl_describe() {
  gl_spec $1 || { print -r -- "  $1: unknown gate"; return 1 }
  local extra=
  (( spec_load )) && extra=" (under twelve gtimeout 1500 yes loops)"
  [[ $spec_check != - ]] && extra="$extra (check: $spec_check)"
  print -r -- "  $1: $spec_cmd$extra [bound ${spec_timeout}s]"
}

gl_check_clean() {
  # The colour codes out first (scripts/plain-log.sh).
  local plain
  plain=$($GL_ROOT/scripts/plain-log.sh $1) || { print -r -- "gate check: the log cannot be read" >> $1; return 1 }
  local w=$(print -r -- $plain | grep -E ':[0-9]+:[0-9]+: warning:' | sort -u | wc -l | tr -d ' ')
  local e=$(print -r -- $plain | grep -cE '(:[0-9]+:[0-9]+: |^)error:')
  print -r -- "gate check: warnings=$w errors=$e" >> $1
  [[ $w == 0 && $e == 0 ]]
}

# AGENTS.md: read the "libFuzzer build: ok" line before counting a fuzz gate.
# The fuzz gate's own script checks each target's output; this checks that
# every target of GL_FUZZ_TARGETS has its line, built with libFuzzer and
# ran to rc=0, so a script that exits 0 by mistake still fails the gate.
gl_check_fuzz() {
  local t ok=1
  for t in ${=GL_FUZZ_TARGETS}; do
    grep -q "^fuzz-gate: $t rc=0 build=ok " $1 && grep -q '^libFuzzer build: ok' $GL_OUT/fuzz-$t.txt && continue
    print -r -- "gate check: fuzz-$t did not build with libFuzzer and run to rc=0 (the fallback driver is never counted)" >> $1
    ok=0
  done
  (( ok ))
}

# gl_fuzz_lines <output>: one gates.log line per fuzz target, from the
# fuzz gate's own summary lines, before the gate's end line.
gl_fuzz_lines() {
  local line t rest
  grep '^fuzz-gate: [a-z-]* rc=' $1 | while read -r line; do
    rest=${line#fuzz-gate: }
    t=${rest%% *}
    rest=${rest#* }
    # rc=<rc> build=<b> runs=<n> <s>s -> end fuzz-<t> rc=<rc> <s>s runs=<n> build=<b>
    local -a w=(${=rest})
    gl_log "end fuzz-$t ${w[1]} ${w[4]} ${w[3]} ${w[2]}"
  done
}

# gl_skip <gate> <reason>: a gate not run, said in gates.log (never a
# failure, never silent).
gl_skip() {
  local id=$1; shift
  gl_log "skip $id: $*"
  gl_log "end $id rc=skip 0s"
}

# gl_last_run <log> <kind> <counted> [<self dir>] [<word>]: "<commit> <dir>"
# of the last run of <kind> (weekly, nightly) in its log that finished (a
# `<kind> done <dir>` line after its `<kind> start <dir> commit <c>
# <counted>` line), other than <self dir>; with <word> only a done line whose
# next word it is (the night's GREEN). Nothing when there is none.
gl_last_run() {
  local log=$1
  [[ -r $log ]] || return 0
  awk -v kind="$2" -v counted="$3" -v self="${4:-}" -v word="${5:-}" '
    $3 == kind && $4 == "start" { delete commit[$5]; if ($8 == counted) commit[$5] = $7 }
    $3 == kind && $4 == "done" && ($5 in commit) && $5 != self && (word == "" || $6 == word) { last = commit[$5] " " $5 }
    END { if (last != "") print last }' $log
}

# gl_base_commit <commit> <head>: the commit when this repository has it and
# it is not head, else nothing (an A/B's base).
gl_base_commit() {
  local c=$1 head=$2
  [[ -n $c ]] || return 0
  git -C $GL_ROOT rev-parse -q --verify "$c^{commit}" > /dev/null 2>&1 || return 0
  [[ $(git -C $GL_ROOT rev-parse -q --verify "$c^{commit}") == $(git -C $GL_ROOT rev-parse -q --verify "$head^{commit}" 2>/dev/null) ]] && return 0
  print -r -- $c
}

# gl_weekly_ab_base <weekly.log> <head>: the commit of the last weekly run
# that finished (quick runs not counted), or nothing when there is none or it
# is head (gate speed, change 6: the weekly's A/B base).
gl_weekly_ab_base() { gl_base_commit "${$(gl_last_run $1 weekly quick=0)%% *}" $2 }

# gl_weekly_previous_dir <weekly.log> <this run's dir>: the directory of the
# last weekly run that finished before this one (quick runs not counted, as
# for the A/B base), or nothing when there is none or it is gone (the weekly
# margins: summary.md's --previous).
gl_weekly_previous_dir() {
  local last=$(gl_last_run $1 weekly quick=0 $2)
  local d=${last#* }
  [[ -n $last && -d $d ]] && print -r -- $d
  return 0
}

# gl_weekly_open <weekly.log>: "<dir> since <date> <time>" when the last
# `weekly start` has no `weekly done` (a run in progress, or one killed).
gl_weekly_open() {
  [[ -r $1 ]] || return 0
  awk '$3 == "weekly" && $4 == "start" { open = $5; at = $1 " " $2 }
       $3 == "weekly" && $4 == "done" && $5 == open { open = "" }
       END { if (open != "") print open " since " at }' $1
}

# gl_busy: the processes of Kajo of this user outside this process's group,
# by exact executable name, as "name(pid), ..."; nothing when none runs.
# Under swiftly `swift build` and `swift test` are swift-package and
# swiftpm-testing-helper (which ps cuts to swiftpm-testing-). GL_BUSY_PS
# names a file with the list to read in place of ps (pid pgid name; the
# tests').
gl_busy() {
  local own=$(ps -o pgid= -p $$ | tr -d ' ')
  { if [[ -n ${GL_BUSY_PS:-} ]]; then cat $GL_BUSY_PS; else ps -U $(id -u) -o pid=,pgid=,ucomm=; fi } | awk -v own=$own '
    { n = $0; sub(/^ *[0-9]+ +[0-9]+ +/, "", n); sub(/ +$/, "", n)
      if ($2 != own && (n == "kajo" || n == "swift-build" || n == "swift-test" || n == "xcodebuild" ||
                        n == "swift-package" || n ~ /^swiftpm-testing/ ||
                        n == "KajoShell" || n == "Kajo" || n == "Sample" || n == "yes")) { printf "%s%s(%s)", sep, n, $1; sep = ", " } }'
}

# gl_gates_table <gates.log> <commit>: a run's gates as a Markdown table, one
# row a gate from its last end line (weekly's and nightly's summaries).
gl_gates_table() {
  print "| gate | result | time | note |"
  print "|---|---|--:|---|"
  grep -E " $2 (end|skip) " $1 | awk '
      $4 == "skip" { name = $5; sub(":$", "", name); why = $0; sub(/.* skip [^ ]*: /, "", why); reason[name] = why; next }
      { name = $5; rc = $6; sub("rc=", "", rc); t = $7; note = ""
        for (i = 8; i <= NF; i++) note = note (i > 8 ? " " : "") $i
        r = (rc == "0") ? "pass" : (rc == "3" ? "skipped (codesign waited on a prompt)" : (rc == "skip" ? "skipped" : "FAIL (rc=" rc ")"))
        res[name] = r; tm[name] = t; nt[name] = note; if (!(name in seen)) { seen[name] = 1; order[++n] = name } }
      END { for (i = 1; i <= n; i++) { k = order[i]; x = nt[k]; if (k in reason) x = reason[k]
              printf "| %s | %s | %s | %s |\n", k, res[k], tm[k], x } }'
}

# gl_env_file: <out>/env.txt, what the run was made with: PATH and the tools'
# versions. Never the output of `env`: it holds the session's token.
gl_env_file() {
  { date '+%F %T'
    print -r -- "PATH $PATH"
    print -r -- ".swift-version $(cat $GL_ROOT/.swift-version 2>/dev/null)"
    local t
    for t in swift clang just gtimeout docker cargo; do print -r -- "$t $(command -v $t || print none)"; done
    swift --version 2>&1
    clang --version 2>&1 | head -1
    print -r -- "xcode $(gl_xcode)"
    print -r -- "rust pin $(sed -n 's/^channel *= *//p' $GL_ROOT/lower/rust-toolchain.toml 2>/dev/null)"
    print -r -- "macOS $(sw_vers -productVersion) $(sw_vers -buildVersion)"
  } > $GL_OUT/env.txt 2>&1
}

# The expected results (docs/modules/process-2.md, step D). An entry of
# scripts/expected-results.txt is `<glob>` or `<glob> :: <ERE>`; the second
# form counts only a file whose diff adds or removes a line the ERE matches.
# gl_expected_entries: the entries, comments and blank lines left out.
gl_expected_entries() { grep -vE '^[[:space:]]*(#|$)' $GL_ROOT/scripts/expected-results.txt }
# gl_expected <repository> [<git diff arguments, one string each>...]: of the
# files named on stdin, "changed <file>" for each that matches an entry, once;
# with no diff to read, "unread <file>" for one only a line entry names.
gl_expected() {
  local repo=$1 f e glob re d hit unread; shift
  local -a entries=("${(@f)$(gl_expected_entries)}")
  while read -r f; do
    hit=0 unread=0
    for e in $entries; do
      glob=${e%% :: *} re=
      [[ $e == *" :: "* ]] && re=${e#* :: }
      [[ $f == ${~glob} ]] || continue
      if [[ -z $re ]]; then hit=1; break; fi
      (( $# )) || { unread=1; continue }
      for d in "$@"; do
        git -C $repo diff --no-renames --no-color --no-ext-diff -U0 ${=d} -- $f 2>/dev/null \
          | sed -n '/^@@/,$p' | sed -n 's/^[+-]//p' | grep -qE -- "$re" && { hit=1; break 2 }
      done
    done
    if (( hit )); then print -r -- "changed $f"; elif (( unread )); then print -r -- "unread $f"; fi
  done
}
# gl_expected_stale: each entry that names no tracked file, or lines its file
# does not have.
gl_expected_stale() {
  local e glob re f ok
  local -a files=("${(@f)$(git -C $GL_ROOT ls-files)}")
  for e in "${(@f)$(gl_expected_entries)}"; do
    glob=${e%% :: *} re= ok=0
    [[ $e == *" :: "* ]] && re=${e#* :: }
    for f in ${(M)files:#${~glob}}; do
      [[ -z $re ]] && { ok=1; break }
      grep -qE -- "$re" $GL_ROOT/$f && { ok=1; break }
    done
    (( ok )) || print -r -- "$e"
  done
}

# jit-default: both runs' summaries name the hot JIT and no fallback, and
# (serving under the JIT, step 2) the serving kajo's check passed.
gl_check_jitdefault() {
  local n=$(grep -cE '^kajo test: engine=jit-hot verify=' $1)
  local fb=$(grep -c 'the default engine is the hot JIT, and' $1)
  local fs=$(grep -c 'the default engine of a serving kajo is the hot JIT, and' $1)
  local sv=$(grep -c '^serve-default ok ' $1)
  # Inlined sends, part 2: the special sends' forms are on by default (the
  # rule's reading); each summary's native event says so and that a form
  # answered (a silent off fails here). Part 2b, step 0 item 1: each summary
  # prints its native event twice (the event stream's line and `native: `),
  # so a summary is counted once, by its `native: ` line, and both must have
  # the forms on and answering.
  # Part 2b's rule (~/kajo-scratch/inlining/v2/part2b/rule/read.txt): the
  # special sends and inlining are on by default too; each summary says so
  # and that a special send was made natively and an inlined body ran.
  local nl=$(grep -c '^native: ' $1)
  local sf=$(grep '^native: ' $1 | grep -c '"jitSpecialForms":"1"')
  local fa=$(grep '^native: ' $1 | grep -cE '"jitFormSize":"[1-9][0-9]*"')
  local ss=$(grep '^native: ' $1 | grep -c '"jitSpecialSends":"1"')
  local sm=$(grep '^native: ' $1 | grep -cE '"jitSpecialSendsMade":"[1-9][0-9]*"')
  local il=$(grep '^native: ' $1 | grep -c '"jitInline":"1"')
  local ir=$(grep '^native: ' $1 | grep -cE '"jitInlined":"[1-9][0-9]*"')
  # Inlined sends, part 3's rule (~/kajo-scratch/inlining/v3/rule/read2.txt):
  # the primitive forms and the exec forms are on by default (a method's
  # blocks compiled with it are not); each summary says so, that a
  # primitive form answered and that `class_of` was answered in compiled
  # code.
  local pf=$(grep '^native: ' $1 | grep -c '"jitPrimForms":"1"')
  local pa=$(grep '^native: ' $1 | grep -cE '"jitPrimAnswers":"[1-9][0-9]*"')
  local ef=$(grep '^native: ' $1 | grep -c '"jitExecForms":"1"')
  local ec=$(grep '^native: ' $1 | grep -cE '"jitExecClassOf":"[1-9][0-9]*"')
  # Inlined sends, part 4's rule (~/kajo-scratch/inlining/v4/rule/read2.txt
  # and the pooled second block): the allocation forms (closures, basicNew
  # and basicNew:) are on by default (part 3's blocks with their method
  # stay off); each summary says so and that a closure and a basicNew
  # object were made in compiled code.
  local af=$(grep '^native: ' $1 | grep -c '"jitAllocForms":"1"')
  local ac=$(grep '^native: ' $1 | grep -cE '"jitAllocClosures":"[1-9][0-9]*"')
  local ap=$(grep '^native: ' $1 | grep -c '"jitAllocPrims":"1"')
  local an=$(grep '^native: ' $1 | grep -cE '"jitAllocBasicNew":"[1-9][0-9]*"')
  # Calling C, part 1, part 0 a (~/kajo-scratch/ffi/call/blocks/read.txt):
  # a method's blocks compiled with it are on by default; each summary says
  # so and that a block was added to a batch.
  local bk=$(grep '^native: ' $1 | grep -c '"jitBlocks":"1"')
  local ba=$(grep '^native: ' $1 | grep -cE '"jitBlocksAdded":"[1-9][0-9]*"')
  print -r -- "gate check: summaries under the hot JIT $n of 2, fallbacks $fb, serving default ok $sv of 1, its fallbacks $fs, native events $nl of 2, special forms on $sf of 2, forms answered $fa of 2, special sends on $ss of 2, made $sm of 2, inlining on $il of 2, inlined $ir of 2, primitive forms on $pf of 2, answered $pa of 2, exec forms on $ef of 2, class_of answered $ec of 2, allocation forms on $af of 2, closures made $ac of 2, allocation primitives on $ap of 2, basicNew made $an of 2, blocks on $bk of 2, blocks added $ba of 2" >> $1
  [[ $n == 2 && $fb == 0 && $sv == 1 && $fs == 0 && $nl == 2 && $sf == 2 && $fa == 2 && $ss == 2 && $sm == 2 && $il == 2 && $ir == 2 \
     && $pf == 2 && $pa == 2 && $ef == 2 && $ec == 2 && $af == 2 && $ac == 2 && $ap == 2 && $an == 2 && $bk == 2 && $ba == 2 ]]
}

# The hot JIT's set-up, step 0a: the tests mode's line under jit=hot must
# say engine=jit-hot with no fallback, every test passed, and methods
# lowered and entered (a run that compiled nothing fails).
gl_check_hottests() {
  local hot=$(grep -E 'mode=tests ' $1 | grep -v FAILED | grep -E ' engine=jit-hot( |$)' | tail -1)
  local lowered=$(print -r -- $hot | grep -oE ' jit_lowered=[0-9]+' | cut -d= -f2) entered=$(print -r -- $hot | grep -oE ' jit_entered=[0-9]+' | cut -d= -f2)
  [[ -n $hot && $hot == *" failed=0 "* && $hot == *" errored=0 "* && $hot == *" vm_error=0 "* && $hot != *" total=0 "* \
     && $hot != *"fallback="* && ${lowered:-0} -gt 0 && ${entered:-0} -gt 0 ]]
}

gl_check_mactests() {
  local line=$(grep -E 'mode=tests ' $1 | grep -v FAILED | grep -v ' engine=jit-' | tail -1)
  local ok=0
  [[ -n $line && $line == *" failed=0 "* && $line == *" errored=0 "* && $line == *" vm_error=0 "* && $line != *" total=0 "* ]] && ok=1
  # The Mac apps under the hot JIT: mode=dev (the Kajo app's DevMode) with
  # no jit= (the developer UI's default, the hot JIT on the Mac since the
  # rule's fourth reading) must run the hot JIT, said by the host and by
  # the image, and mode=dev jit=off the interpreter; no mode=dev line may
  # say a fallback (a default that silently runs interpreted fails).
  local devs=$(grep -E 'mode=dev ' $1 | grep -v FAILED)
  local eok=0
  print -r -- $devs | grep -E ' session_engine=jit-hot ' | grep -qE ' engine=jit-hot( |$)' \
    && print -r -- $devs | grep -E ' session_engine=interpreter ' | grep -qE ' engine=interpreter( |$)' \
    && ! print -r -- $devs | grep -q 'fallback=' && eok=1
  local hok=0
  gl_check_hottests $1 && hok=1
  print -r -- "gate check: mac shell tests mode $([[ $ok == 1 ]] && print ok || print FAILED), mode=dev default and jit=off $([[ $eok == 1 ]] && print jit-hot,interpreter || print FAILED), tests under jit=hot $([[ $hok == 1 ]] && print compiled || print FAILED)" >> $1
  [[ $ok == 1 && $eok == 1 && $hok == 1 ]]
}

gl_kill_tree() {
  local p
  for p in $(pgrep -P $1 2>/dev/null); do gl_kill_tree $p; done
  kill -TERM $1 2>/dev/null
}

# Twelve busy loops for as long as load.on exists, each bounded at 1500 s
# and replaced when it ends; only this loop's own children are counted and
# killed, never another `yes` of the user.
gl_load_on() {
  touch $GL_OUT/load.on
  zsh -c 'while [[ -e $1 ]]; do
            n=$(pgrep -P $$ -x gtimeout | wc -l | tr -d " ")
            while (( n < 12 )); do gtimeout 1500 yes > /dev/null & n=$((n + 1)); done
            sleep 20
          done' gl-load $GL_OUT/load.on &
  GL_LOAD=$!
  sleep 2
}

gl_load_off() {
  [[ -n $GL_LOAD ]] || return 0
  rm -f $GL_OUT/load.on
  local kids=($(pgrep -P $GL_LOAD 2>/dev/null))
  kill -TERM $GL_LOAD 2>/dev/null
  local k
  for k in $kids; do gl_kill_tree $k; done
  GL_LOAD=
  sleep 1
}

# Gate reliability (docs/modules/gate-reliability.md): every process a gate
# starts carries KAJO_GATE_TAG=<the gate's tag> in its environment, so it is
# found by pid after the gate whatever its parent or process group became
# (`swift test` starts its test helper in a group of its own, which
# gtimeout's kill of its own group misses; the helper was then orphaned to
# launchd). gl_tagged <tag>: the pids of the live processes that carry it.
gl_tagged() {
  ps -wwE -A -o pid= -o command= 2>/dev/null | awk -v k="KAJO_GATE_TAG=" -v v="$1" 'index($0, k v " ") || substr($0, length($0) - length(k v) + 1) == k v { print $1 }'
}

# gl_leftovers <tag> <gate>: every process of the gate still alive after it
# (seen twice, 2 s apart, so one that is exiting is not counted) is logged
# with its parent, process group and command, sampled into
# <out>/leftover-<gate>-<pid>.txt, then killed by pid (TERM, KILL after
# 10 s). Prints the count.
gl_leftovers() {
  local tag=$1 id=$2 p n=0 i
  local -a first=($(gl_tagged $tag)) alive=()
  if (( ${#first} )); then
    sleep 2
    local -a again=($(gl_tagged $tag))
    for p in $first; do (( ${again[(Ie)$p]} )) && alive+=($p); done
  fi
  for p in $alive; do
    gl_log "leftover $id pid=$p $(ps -o ppid=,pgid=,command= -p $p 2>/dev/null | cut -c1-200 | awk '{ printf "ppid=%s pgid=%s command=", $1, $2; for (i = 3; i <= NF; i++) printf "%s%s", $i, (i < NF ? " " : "") }')"
    gtimeout 60 sample $p 5 -file $GL_OUT/leftover-$id-$p.txt > /dev/null 2>&1
    kill -TERM $p 2>/dev/null
  done
  for p in $alive; do
    for i in {1..100}; do kill -0 $p 2>/dev/null || break; sleep 0.1; done
    kill -0 $p 2>/dev/null && kill -KILL $p 2>/dev/null
    n=$((n + 1))
  done
  print $n
}

gl_cleanup() {
  [[ -n $GL_CHILD ]] && { gl_kill_tree $GL_CHILD; GL_CHILD= }
  [[ -n $GL_TAG ]] && { gl_leftovers $GL_TAG interrupted > /dev/null; GL_TAG= }
  gl_load_off
}

# gl_gate <gate>: runs it, logs it, appends a failure to GL_FAILED.
# Answers the gate's status (the command's, or 1 when its check failed).
# Since gate reliability the end line ends with leftover=<n>: the processes
# the gate started that outlived it (gl_leftovers), and a leftover fails a
# gate that passed (rc=1).
gl_gate() {
  local id=$1
  gl_spec $id || { gl_log "unknown gate $id"; GL_FAILED+=($id); return 1 }
  local f=$GL_OUT/$id.txt t0=$(date +%s) rc left
  GL_TAG="kajo-gate-$id-$$-$t0-$RANDOM"
  local xw=
  gl_xcode_gate $id && xw=" xcode=$(gl_xcode)"
  gl_log "start $id (swift: $GL_SWIFT)$xw bound=${spec_timeout}s"
  (( spec_load )) && gl_load_on
  (cd $GL_ROOT && KAJO_GATE_TAG=$GL_TAG exec gtimeout -k 60 $spec_timeout zsh -c "$spec_cmd") > $f 2>&1 &
  GL_CHILD=$!
  wait $GL_CHILD
  rc=$?
  GL_CHILD=
  left=$(gl_leftovers $GL_TAG $id)
  GL_TAG=
  (( spec_load )) && gl_load_off
  if [[ $rc == 0 && $spec_check != - ]]; then gl_check_$spec_check $f || rc=1; fi
  (( rc == 0 && left > 0 )) && rc=1
  [[ $id == fuzz ]] && gl_fuzz_lines $f
  gl_log "end $id rc=$rc $(( $(date +%s) - t0 ))s leftover=$left"
  (( rc )) && GL_FAILED+=($id)
  return $rc
}
