# The store table's check (the Release module's part 5,
# docs/modules/cranelift-release-part-5.md), run by `native-cc` and by
# LoweringTests: every store instruction of a lowered object, by purpose.
#   awk -f scripts/store-check.awk <object>.stores <(otool -tV <object>)
# The first file is the table `kajo aot --store-table` writes (symbol, start,
# end, purpose: 1 the Process's frame through fp, hdr or a new frame's
# header, 2 the worker's own state, 3 the heap; since inlined sends, part 4,
# an allocation's stores: 4 the nursery's state (top, the stash's next), 5
# a fresh object's body, 6 a fresh entry's header, 7 a fresh entry's state
# word); the second the object's disassembly. A store with sp as its base is the machine stack (the
# prologues' stp and the register allocator's spills). Every other store
# needs a row, and a heap row's store must be a stlr (that a stlr is
# followed by the post-store check's ldar is native-cc's other check).
# An allocation's stores (4 to 7) are plain (a fresh object is reached by
# no other thread until its oop is published), and in a function a state
# word's store (7) closes the allocation whose stores (4 to 6) came before
# it: a 7 with none open, a 5 or 6 after a 7 before the next 4, or stores
# left open at the function's end fail.
# Prints one FAIL line per store that fails (at most 20), then
#   stores=<n> stack= frame= worker= heap= norow= plainheap= alloc= state= order=
# This rests on the lowering's source naming each store's purpose
# (lower/src/lib.rs, STORE_*): a load of a word a relocator may write is a
# relaxed atomic load, the same ldr as a plain one, and nothing in the
# object tells the two apart.
function hex(s,   v, i, c) { v = 0; for (i = 1; i <= length(s); i++) { c = index("0123456789abcdef", substr(s, i, 1)) - 1; v = v * 16 + c }; return v }
FNR == NR { n = rows[$1]++; rs[$1, n] = $2; re[$1, n] = $3; rp[$1, n] = $4; next }
function closefn() { if (open_) { order++; if (fails++ < 20) print "FAIL allocation stores with no state word after them: " cur }; open_ = 0; closed = 0 }
/^[_A-Za-z][^ \t]*:$/ { closefn(); cur = substr($1, 1, length($1) - 1); sub(/^_/, "", cur); fresh = 1; next }
NF >= 2 && $1 ~ /^[0-9a-f]+$/ {
  addr = hex($1)
  if (fresh) { base = addr; fresh = 0 }
  op = $2
  if (op !~ /^st(r|ur|p|lr|lxr|xr|np|lur)/) next
  stores++
  if ($0 ~ /\[sp/) { stack++; next }
  off = addr - base; p = 0
  for (i = 0; i < rows[cur]; i++) if (off >= rs[cur, i] && off < re[cur, i]) { p = rp[cur, i]; break }
  if (p == 0) { norow++; if (fails++ < 20) print "FAIL store with no row: " cur "+" off ": " $0; next }
  if (p == 1) frame++
  else if (p == 2) worker++
  else if (p == 3) { heap++; if (op != "stlr") { plainheap++; if (fails++ < 20) print "FAIL heap store not a stlr: " cur "+" off ": " $0 } }
  else if (p >= 4 && p <= 7) {
    if (op == "stlr" || op == "stlxr") { plainheap++; if (fails++ < 20) print "FAIL allocation store not plain: " cur "+" off ": " $0 }
    if (p == 7) {
      state++
      if (!open_) { order++; if (fails++ < 20) print "FAIL state word stored with no allocation open: " cur "+" off ": " $0 }
      open_ = 0; closed = 1
    } else {
      alloc++
      if (p == 4) closed = 0
      else if (closed) { order++; if (fails++ < 20) print "FAIL allocation store after its state word: " cur "+" off ": " $0 }
      open_ = 1
    }
  }
  else { norow++; if (fails++ < 20) print "FAIL store with an unknown purpose " p ": " cur "+" off }
}
END { closefn(); printf "stores=%d stack=%d frame=%d worker=%d heap=%d norow=%d plainheap=%d alloc=%d state=%d order=%d\n", stores, stack, frame, worker, heap, norow, plainheap, alloc, state, order }
