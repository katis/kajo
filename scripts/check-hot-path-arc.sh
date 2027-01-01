#!/bin/zsh
# Release-build disassembly checks (AGENTS.md hot-path rules):
#  1. no swift_retain / swift_release on the object memory's allocation and
#     store paths, the interpreter's dispatch loop, its send path and slow
#     paths, and the primitives (including the ones that allocate);
#     module 3's poll slow path, park, enter and leave, suspension and
#     resumption (runSlice) and the scheduler's queue operations;
#     module 4's barrier slow path, the eden allocation (inlined into
#     Machine.allocate) and the scavenge's copy, scan, packet and sweep loops;
#     module 5's barrier with the flag word (inlined into interpret and the
#     primitives), the SATB slow path and handover, the weak keep-alive, the
#     marker's trace loop and poll, the final mark's drain, the lazy sweep
#     and the apply; the final mark on the devices' young-root scans (the
#     marker's, a collector's, a stop's);
#     module 6's post-store slow paths and conflict call, the hazard
#     acquire and the array copy primitive with its copy loop, the epoch
#     enter and the pending-block free, the relocation pass and its copy;
#     module 7's flag-word store path with every bit (`storeWithBarriers`,
#     the young deletion record inlined), the acknowledgement slow path
#     (`serviceRounds`, the round opener, the waits), the collector's copy
#     loop (`Collector.evacuate`, `copyBody`, the grey drain, the holder
#     scan, the handed buffers, the entry sweep), the resume scan;
#     AOT 1's driver, the interface's wrappers and their continuation, and
#     the interpreter's two engine switches;
#  2. the dispatch loop `interpret` is one jump table: one indirect branch
#     and one jump-table relocation;
#  3. module 6's post-store check is inline in `interpret`'s store_ivar:
#     an `stlr` of the slot directly followed by an `ldar` of the state
#     word, then the compare and the branches (printed).
#  4. foundations, part 5: the heap words' atomics (ObjectMemory/
#     HeapAtomics.swift's probes) compile to the instructions the rule there
#     names, with no call (below).
#  5. the loop's place: where `interpret` starts in this build's linked
#     kajo and in the product's, printed (below; nothing pins it).
#  6. calling C, part 4b: the retain and release sites of a binding's call,
#     per family of functions, at most the number written there (below).
# Every name of the table below is looked up by its exact demangled name,
# argument labels and count included, in the object file it is listed
# under. A name that no symbol of that file has is printed (`NOT FOUND`)
# and the gate exits 2: until 2026-11-30 the gate compared the count of
# symbols matched with the count of names, a function emitted twice (a
# specialization beside the original) counted twice, and five names whose
# functions had gained an argument or been renamed were checked by nobody.
# `KAJO_ARC_PLANT=<Object>:<name>` adds one wanted name, for the by-hand
# run that shows the report (it can only make the gate stricter).
# Internal functions are dead-stripped from a plain release build, so this
# builds -O with -enable-testing, which keeps every internal function as an
# optimized symbol, and disassembles each one with relocations shown, so
# every call names its callee. Private functions are local symbols (`t`).
set -uo pipefail
cd "$(dirname "$0")/.."
swift build -c release -Xswiftc -enable-testing --scratch-path .build/release-testing >/dev/null || exit 2
objs=.build/release-testing/out/Intermediates.noindex/kajo.build/Release/KajoVM-t.build/Objects-normal/arm64
typeset -A wanted
wanted=(
  Allocation 'ObjectMemory.tryAllocate(_:classIndex:slots:fill:)|ObjectMemory.tryAllocateBytes(_:classIndex:count:)|ObjectMemory.allocate(_:header:bytes:fill:)|ObjectMemory.place(_:header:bytes:fill:)|ObjectMemory.allocateSlow(_:header:bytes:fill:)|ObjectMemory.refillBlock(_:bytes:reserve:)|ObjectMemory.refillEntries(_:)|ObjectMemory.allocateBody(_:bytes:reserve:)|ObjectMemory.retire(_:)'
  ObjectMemory 'ObjectMemory.store(_:_:_:)|ObjectMemory.load(_:_:)|ObjectMemory.storeByte(_:_:_:)|ObjectMemory.loadByte(_:_:)|ObjectMemory.lockPools()|ObjectMemory.unlockPools()|ObjectMemory.bytesBase(_:)|ObjectMemory.slotsBase(_:)'
  Dispatch 'interpret(_:_:)|storeRefused(_:_:_:_:_:_:_:_:_:)'
  Send 'lookupMiss(_:_:_:)|pollAndSend(_:_:_:_:_:_:_:_:)|pollAtJump(_:_:_:_:_:)|specialSend(_:_:_:_:_:_:)|primitiveSend(_:_:_:_:_:_:_:_:)|bottomReturn(_:_:_:_:_:)|stackOverflow(_:_:_:_:_:_:_:)|failAt(_:_:_:_:_:_:_:_:_:)|doesNotUnderstand(_:_:_:_:_:_:_:_:)'
  Primitives 'primitive(_:_:_:)|primAt(_:_:)|primAtPut(_:_:)|primBasicNew(_:_:size:)|primDivide(_:modulo:)'
  InterpreterState 'Machine.allocate(_:slots:keeping:)|Machine.allocateBytes(_:count:)|Machine.fail(_:selector:receiverClass:primitive:)'
  Image 'lookupMethod(_:nilObject:classIndex:selector:)'
  Poll 'pollSlow(_:rewind:)|stopIfStressed(_:_:)'
  Safepoint 'park(_:_:)|enterVM(_:_:)|leaveVM(_:_:)'
  Scheduling 'requeueCurrent(_:_:sp:pc:affinity:result:reason:hop:)|suspendLocked(_:_:sp:pc:)|suspendAfterPrimitiveLocked(_:_:argc:result:)|finishSuspend(_:_:_:)|detachLocked(_:_:unconditionally:)|makeReadyLocked(_:_:_:fromBlocked:)|dequeueLocked(_:main:minPriority:for:)|waitSemaphore(_:_:_:argc:)|signalSemaphore(_:_:_:)|signalLocked(_:_:_:)|terminateCurrent(_:_:result:)'
  Run 'runSlice(_:_:_:)'
  External 'drainExternal(_:_:)'
  Generations 'ObjectMemory.promotionRefill(_:bytes:)'
  Barrier 'rememberSlow(_:_:_:_:)'
  Scavenge 'Scavenger.evacuate(_:_:)|Scavenger.drain()|Scavenger.scanRemembered(_:_:)|Scavenger.sweepNursery(_:)|Scavenger.exportPacket()|Scavenger.takePacket()|participateInScavenge(_:_:)'
  SATB 'storeWithBarriers(_:_:_:_:_:)|handOver(_:_:_:)|weakReadBarrier(_:_:_:_:)|takeBufferLocked(_:)'
  Marker 'markSome(_:_:limit:)|markerPoll(_:_:cycle:phase:)|drainStack(_:_:_:units:bound:)|takeItem(_:_:_:_:)|popItem(_:)|returnBuffer(_:_:)'
  RootScans 'markerScansYoungRoots(_:_:cycle:)|collectorFinishesRootScan(_:_:_:servicePoint:)|finishRootScansInStop(_:_:)'
  Sweep 'sweepCycle(_:_:inPause:maxWords:)|applyInStop(_:_:)'
  PostStore 'postStoreSlow(_:_:_:_:)|postStoreSlowByte(_:_:_:_:)|storeConflict(_:_:_:_:_:)'
  Hazard 'hazardAcquire(_:_:_:_:)|primReplace(_:_:)|copySlots(_:_:_:_:_:_:_:_:_:_:)'
  Epoch 'epochEnter(_:_:)|tryFreePending(_:_:atPause:)|addPending(_:_:)'
  Relocator 'relocatePass(_:_:cycle:)|copyBody(_:from:to:bytes:)'
  Rounds 'serviceRounds(_:_:)|runRound(_:_:_:_:_:)|waitServicing(_:_:_:)|youngEnterLocked(_:_:)|youngLeaveLocked(_:_:)|blockingBegin(_:_:holdsBody:)|blockingEnd(_:_:holdsBody:)'
  Collect 'Collector.evacuate(_:_:)|Collector.drainGrey()|Collector.scanHolder(_:)|Collector.processHanded()|Collector.sweep(_:_:)|Collector.freeDeferred(_:_:)|waitEpoch(_:_:_:_:)'
  Mutator 'youngResumeCheck(_:_:_:_:)|primSlowPeek(_:_:)'
  Special 'v1Instruction(_:_:_:_:_:)|superSend(_:_:_:_:_:_:_:_:)|extendedInstruction(_:_:_:_:_:)|activationPrimitive(_:_:_:_:_:_:_:_:_:)|primitiveFailure(_:_:_:_:_:_:_:_:_:)|spreadArray(_:_:extra:)|isSelectorOf(_:_:arity:receiver:)'
  Frames 'returnSlow(_:_:_:_:_:_:)|nonLocalReturn(_:_:_:_:_:)|modificationForbiddenFromStore(_:_:_:_:_:_:_:)|modificationForbiddenFromPrimitive(_:_:_:)|pushThisContext(_:_:_:_:_:)|markedSend(_:_:_:_:)|Machine.materialize(_:)|Machine.detach(_:fp:hdr:pc:)|Machine.detachFrames(from:downTo:)|Machine.framePC(_:)|liveFrame(_:_:)|contextPrimitive(_:_:_:)|detachAllContexts(_:)'
  Closures 'pushClosure(_:_:_:_:_:_:_:)|pushNewArray(_:_:_:_:_:_:)'
  Numbers 'Machine.integerArith(_:_:_:)|Machine.floatArith(_:_:_:)|Machine.boxFloat(_:)'
  Strings 'stringPrimitive(_:_:_:)|Machine.intern(_:)'
  StackGrowth 'growStack(_:needed:)'
  NativeInterface 'drive(_:_:)|nativeContinue(_:_:_:_:)|nativePollSend(_:_:_:_:_:_:)|nativePollJump(_:_:_:_:_:)|nativeLookup(_:_:_:)|nativeDNU(_:_:_:_:_:_:_:)|nativeInvoke(_:_:_:_:_:_:_:)|nativeSpecial(_:_:_:_:_:_:)|nativeExec(_:_:_:_:_:)|nativeReturn(_:_:_:_:_:_:)|nativeFail(_:_:_:_:_:_:_:)|nativeOverflow(_:_:_:_:_:_:_:)|interpreterLeavesForNative(_:rewind:)|interpreterReturnsToNative(_:_:)'
)
if [[ -n ${KAJO_ARC_PLANT-} ]]; then
  plant_obj=${KAJO_ARC_PLANT%%:*}
  plant_name=${KAJO_ARC_PLANT#*:}
  wanted[$plant_obj]="${wanted[$plant_obj]:+${wanted[$plant_obj]}|}$plant_name"
  print "planted: $plant_obj $plant_name"
fi
fail=0
found=0
total=0
typeset -A seen
missing=()
for obj in ${(ko)wanted}; do
  list=("${(@s:|:)wanted[$obj]}")
  total=$((total + ${#list}))
  o=$objs/$obj.o
  syms=("${(@f)$(nm $o | awk '$2 == "T" || $2 == "t" {print $3}')}")
  names=("${(@f)$(print -l -- $syms | xcrun swift-demangle --simplified --compact | sed 's/^specialized //')}")
  for i in {1..${#syms}}; do
    (( ${list[(Ie)${names[$i]}]} )) || continue
    found=$((found + 1))
    seen[$obj:${names[$i]}]=1
    body=$(xcrun objdump -d -r --no-show-raw-insn --disassemble-symbols="${syms[$i]}" $o)
    n=$(print -- "$body" | grep -cE '^ +[0-9a-f]+:')
    arc=$(print -- "$body" | grep -cE 'swift_(retain|release|bridgeObjectRetain|bridgeObjectRelease|unknownObjectRetain|unknownObjectRelease)')
    calls=$(print -- "$body" | grep -E 'ARM64_RELOC_BRANCH26|R_AARCH64_CALL26' | awk '{print $NF}' | sort -u | xcrun swift-demangle --simplified --compact | tr '\n' ' ')
    printf '%-46s %5d insns  ARC %d  calls: %s\n' "${names[$i]}" "$n" "$arc" "${calls:-none}"
    (( arc == 0 )) || fail=1
    if [[ ${names[$i]} == 'interpret(_:_:)' ]]; then
      branches=$(print -- "$body" | grep -cE '	br	x[0-9]+')
      tables=$(print -- "$body" | grep -oE 'lJTI[0-9_]+' | sort -u | wc -l | tr -d ' ')
      # Module 8: with 50 opcodes the compiler hoists the table's address
      # into a register before the loop and the relocation names a section
      # label (ltmpN), not lJTI: count the table loads (a halfword or byte
      # load indexed by the opcode) instead.
      if (( tables == 0 )); then
        tables=$(print -- "$body" | grep -cE '	ldr[hb]	w[0-9]+, \[x[0-9]+, x[0-9]+(, lsl #1)?\]')
      fi
      printf '%-46s indirect branches %d, jump tables %d\n' "  dispatch" "$branches" "$tables"
      (( branches == 1 && tables == 1 )) || { echo "FAIL: the dispatch loop is not one jump table"; fail=1; }
      check=$(print -- "$body" | grep -A6 -B3 -E '	stlr	' | grep -E '^ +[0-9a-f]+:' | sed 's/^ *[0-9a-f]*: *//' | tr '\t' ' ' | tr '\n' ';')
      pairs=$(print -- "$body" | grep -A1 -E '	stlr	' | grep -cE '	ldar	')
      printf '%-46s %s\n' "  post-store check (store_ivar)" "$check"
      (( pairs >= 1 )) || { echo "FAIL: no stlr directly followed by ldar in interpret (the post-store check)"; fail=1; }
    fi
  done
  for name in $list; do
    (( ${+seen[$obj:$name]} )) || missing+=("$obj $name")
  done
done
# 4. foundations, part 5: the heap words' atomics compile to the instructions
#    their rule names (Sources/KajoVM/ObjectMemory/HeapAtomics.swift): each
#    probe's mnemonics, in order, and no call. The same on swift.org's and
#    Xcode's toolchain (macOS has LSE: `cas`, `ldset`; the iOS target's
#    loops are not checked here). A toolchain that compiles one differently
#    fails here.
typeset -A shapes
shapes=(
  'atomicProbeLoadRelaxed(_:)' 'ldr ret'
  'atomicProbeLoadAcquiring(_:)' 'ldapr ret'
  'atomicProbeLoadSeqCst(_:)' 'ldar ret'
  'atomicProbeStoreRelaxed(_:_:)' 'str ret'
  'atomicProbeStoreReleasing(_:_:)' 'stlr ret'
  'atomicProbeStoreSeqCst(_:_:)' 'stlr ret'
  'atomicProbeByteLoadRelaxed(_:)' 'ldrb ret'
  'atomicProbeByteStoreRelaxed(_:_:)' 'strb ret'
  'atomicProbeByteStoreSeqCst(_:_:)' 'stlrb ret'
  'atomicProbeCASRelaxed(_:_:_:)' 'mov cas cmp cset ret'
  'atomicProbeCASAcqRel(_:_:_:)' 'mov casal cmp cset ret'
  'atomicProbeCASSeqCst(_:_:_:)' 'mov casal cmp cset ret'
  'atomicProbeOrRelaxed(_:_:)' 'ldset ret'
  'atomicProbeAndRelaxed(_:_:)' 'mvn ldclr ret'
  'atomicProbePostStore(_:_:_:)' 'stlr ldar ret'
)
o=$objs/HeapAtomics.o
psyms=("${(@f)$(nm $o | awk '$2 == "T" || $2 == "t" {print $3}')}")
pnames=("${(@f)$(print -l -- $psyms | xcrun swift-demangle --simplified --compact)}")
typeset -A pseen
for i in {1..${#psyms}}; do
  want=${shapes[${pnames[$i]}]-}
  [[ -n $want ]] || continue
  pseen[${pnames[$i]}]=1
  got=$(xcrun objdump -d --no-show-raw-insn --disassemble-symbols="${psyms[$i]}" $o | grep -E '^ +[0-9a-f]+:' | awk '{print $2}' | tr '\n' ' ' | sed 's/ $//')
  if [[ $got == $want ]]; then
    printf '%-46s %s\n' "  ${pnames[$i]}" "$got"
  else
    printf '%-46s %s (expected %s)\n' "  ${pnames[$i]}" "$got" "$want"
    print "FAIL: ${pnames[$i]} is not the shape the heap words' rule names"; fail=1
  fi
done
for name in ${(ko)shapes}; do
  (( ${+pseen[$name]} )) || missing+=("HeapAtomics $name")
done
# 6. calling C, part 4b (docs/modules/ffi-parallel-calls.md): the
#    retain and release sites of a binding's call, counted per family of
#    functions in ForeignCall.o and ForeignStructures.o (each function, its specializations and its
#    closures: a symbol whose demangled name holds the family's name), and
#    the gate fails when a family has more than the number written here. A
#    count on an object every caller shares is a write of one line by every
#    caller (eight callers took three times one caller's time for all their
#    calls). The call itself (`foreignPrimitive`, `foreignCall`,
#    `foreignCallMade`) has none; `foreignCallLookingUp`'s are the release
#    of the reference it takes to the entry the table gives it (a worker's
#    line filled, once a binding and a generation); `foreignArgument`'s are its refusals'
#    messages and `foreignAnswer`'s a C string's, neither on the path of a
#    call whose arguments and result are integers, floats or addresses. The
#    start of part 4b (ad600f3) read 36 in `foreignPrimitive`, 9 in
#    `foreignCall` and 14 in `foreignCallMade` here: its broken variant is
#    that code (~/kajo-scratch/ffi/parallel/step3/arc-check-start.txt).
#    Calling C, part 4c (docs/modules/ffi-views-errno.md): a span's and an
#    errno's own functions. `foreignSpanArgument`'s 15 are its refusals'
#    messages (each a String grown and released on the way to a refusal;
#    a span that is taken builds none), `foreignSpanRoots`,
#    `foreignSpanRootsRelease` and `foreignKeepErrno` have none, so a call
#    with a span or an `<errno>` takes no reference count beyond the
#    pending roots' lock. `foreignArgument` reads 6 at part 4c's part 3
#    and 7 at its start (308b694); which message's path changed was not
#    read. Since part 4c's follow-up its limit is what part 4c's head
#    reads, 6 (~/kajo-scratch/ffi/part4c/check-2/arc-check.txt).
#    Calling C, structures (docs/modules/ffi-structures.md): a call with a
#    structure, its packing, its unpacking and what it makes ahead
#    (ForeignStructures.o) have none. `foreignStructureArgument`'s 4 are
#    the words of a refusal when primitive 175 asks for them; a call that
#    packs or refuses builds none. `foreignStructureUses`' 2 are its Array
#    of memory cells, made out of line and only for a call that names an
#    `ExternalBytes`' memory, as `foreignBeginUses` makes a plain call's.
#    Families in this order: the first name a symbol holds decides.
ffam=('foreignCallLookingUp(' 'foreignCallMade(' 'foreignCall(' 'foreignPrimitive(' 'foreignArgument(' 'foreignAnswer('
      'foreignSpanArgument(' 'foreignSpanRoots(' 'foreignSpanRootsRelease(' 'foreignKeepErrno('
      'foreignCallStructured(' 'foreignPack(' 'foreignUnpack(' 'foreignUnpackAddress(' 'foreignMakeAhead(' 'foreignStructuresCurrent('
      'foreignStructureArgument(' 'foreignStructureUses(')
typeset -A fmax fgot fsyms
fmax=('foreignCallLookingUp(' 2 'foreignCallMade(' 0 'foreignCall(' 0 'foreignPrimitive(' 0 'foreignArgument(' 6 'foreignAnswer(' 3
      'foreignSpanArgument(' 15 'foreignSpanRoots(' 0 'foreignSpanRootsRelease(' 0 'foreignKeepErrno(' 0
      'foreignCallStructured(' 0 'foreignPack(' 0 'foreignUnpack(' 0 'foreignUnpackAddress(' 0 'foreignMakeAhead(' 0 'foreignStructuresCurrent(' 0
      'foreignStructureArgument(' 4 'foreignStructureUses(' 2)
for o in $objs/ForeignCall.o $objs/ForeignStructures.o; do
  fsym=("${(@f)$(nm $o | awk '$2 == "T" || $2 == "t" {print $3}')}")
  fnam=("${(@f)$(print -l -- $fsym | xcrun swift-demangle --simplified --compact)}")
  for i in {1..${#fsym}}; do
    for f in $ffam; do
      [[ ${fnam[$i]} == *"$f"* ]] || continue
      body=$(xcrun objdump -d -r --no-show-raw-insn --disassemble-symbols="${fsym[$i]}" $o)
      arc=$(print -- "$body" | grep -cE 'swift_(retain|release|bridgeObjectRetain|bridgeObjectRelease|unknownObjectRetain|unknownObjectRelease)')
      fgot[$f]=$(( ${fgot[$f]:-0} + arc ))
      fsyms[$f]=$(( ${fsyms[$f]:-0} + 1 ))
      break
    done
  done
done
for f in $ffam; do
  if (( ${fsyms[$f]:-0} == 0 )); then missing+=("ForeignCall $f"); continue; fi
  printf '%-46s %d symbols  ARC %d (at most %d)\n' "  calling C: ${f[1,-2]}" ${fsyms[$f]} ${fgot[$f]:-0} ${fmax[$f]}
  (( ${fgot[$f]:-0} <= ${fmax[$f]} )) || { print "FAIL: ${f[1,-2]} has ${fgot[$f]} retain and release sites, more than ${fmax[$f]}"; fail=1; }
done
# 5. The loop's place (docs/modules/loop-pin-hot-default.md, steps 1 and 2):
#    where `interpret` starts, in the linked kajo of this build and in the
#    product's own build (`swift build -c release --product kajo`,
#    .build/release), printed on every run. Nothing pins it: step 1 found
#    the product's build sensitive to where its code lies (the five places
#    of the loop 1 to 2 percent apart on three rows), and both pins tried
#    (every KajoVM function aligned to 64 bytes; the loop in a section of
#    its own aligned by the link) cost the product's build more than its
#    spread on `arith` and `floats`, so by the rule the line fails nothing.
#    KAJO_ARC_LOOP_MOD=<n>, by hand, makes a loop at any other offset in a
#    64-byte line fail the gate (exit 3): the check a pin would turn on.
want_mod=${KAJO_ARC_LOOP_MOD-}
swift build -c release --product kajo >/dev/null || exit 2
loopfail=0
for bin in .build/release-testing/release/kajo .build/release/kajo; do
  a=$(nm $bin | grep ' _\$s6KajoVM9interpretyy' | awk '{print $1}' | head -1)
  if [[ -z $a ]]; then print "loop: $bin: no interpret symbol"; [[ -n $want_mod ]] && loopfail=1; continue; fi
  m=$(( 16#$a % 64 ))
  print "loop: $bin interpret=0x$a mod64=$m${want_mod:+ (wanted mod64=$want_mod)}"
  [[ -n $want_mod ]] && (( m != want_mod )) && { print "FAIL: interpret starts at $m mod 64 in $bin, not $want_mod"; loopfail=1; }
done
(( loopfail )) && { print "FAIL: the loop's place"; exit 3; }
# A function may be emitted twice (a specialization beside the original), so
# the symbols matched are not the names found: every name is accounted for.
print "names: $((total + ${#shapes} - ${#missing})) of $((total + ${#shapes})) found ($found symbols of $total functions, ${#pseen} of ${#shapes} atomics probes)"
if (( ${#missing} > 0 )); then
  for m in $missing; do print "NOT FOUND: $m"; done
  print "FAIL: ${#missing} wanted name(s) not found: a function was renamed, removed or changed its arguments; correct the table in $0"
  exit 2
fi
(( fail == 0 )) && echo "OK: no retain or release on the checked paths; the dispatch loop is one jump table; the heap words' atomics have their shapes"
exit $fail
