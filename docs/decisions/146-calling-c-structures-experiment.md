# 146. Calling C, structures: the experiment

2026-12-25. The proposal and the experiment's reading:
`docs/modules/ffi-structures.md`; the numbers:
`experiments/ffi-structures/RESULTS.md`. Run by a build agent from
aa386dc2 (e9510f0b, the experiment's directory and a row of
`experiments/README.md`), verified by the main session under a rule
written first (`~/kajo-scratch/ffi/structures/verify/rule.txt`). Nothing
of the product changed and no expected result moved.

## What is not met, first

 - **The costs are an indication, not a measurement of the product.**
   The VM has no primitive that packs, and the experiment was not to
   change the core. The packing ran in a copy of the module made outside
   the repository, called from a loop in Swift, and the send was added
   from the product's own row. The check the agent's rule had for the
   copy says nothing: the product's entry it compared with costs 225.9 ns
   and the copy's call 67.3, and why is not shown. What stands is the
   ratio inside the copy (a structure against four scalars, 0.89 to
   0.95) and its distance from the bound of 2.00.
 - B's cost of a field is a sum of two rows too.
 - Not priced: nested structures and array fields, a value that needs a
   LargeInteger or a boxed Float, several workers, the iPhone.
 - Between the systems the main session counted 7 structures of another
   size and 2 with other offsets from the kept lines, and read
   `timeval`'s other width in the declarations; `rusage` and `addrinfo`
   are the report's.
 - The image build that fills a layout is proposed and reckoned, not
   built.

## What was found

 - libffi is right with structures told as bytes through a seam like the
   engine's: 167 of 167 on the Mac, in the Linux container and on the
   iPhone 13 Pro; wrongly told ones read wrong; random bytes under the
   address sanitizer found no fault.
 - The seam's encoding proposed: 12 opens a structure, 13 closes it, 14
   is a fixed array as a field. A nested structure is never flattened.
   `prepare` is told the VM's size and refuses a difference. 1024 bytes
   by value as the limit.
 - A layout computed from the kinds is the C compiler's for 24 real
   structures on macOS, iOS and the simulator, and for 20 on Linux.
 - macOS and iOS agree on every one. Apple's systems and Linux differ on
   12 of 20, five of them with the same size, so a size check misses
   them. A question for the owner.
 - By the rule written before the numbers, way A (an ordinary object
   packed at the call) stands: a call with a 4-field structure costs less
   than the same call with four scalars.
 - A release image keeps no types of variables, so way A needs the image
   build to keep a structure's layout as data: reckoned at about 59 bytes
   a structure, with no change of the image's format.
 - Beside the brief: a scalar argument of a C call costs about 11 ns; a
   small primitive's send costs 17.0 ns under the hot JIT and 12.8
   interpreted. Neither looked into.

## What the main session checked

 - Scope: 39 files, all the experiment's but one row; its scripts write
   nowhere in the repository.
 - The agent's gate (`check/gates.log` on e9510f0b): five gates `rc=0
   leftover=0`, `failed=0 1100s`.
 - The three kept result files of the seam's trial, each `right=167
   of=167 layouts=33 of=33 refused=15 of=15`; the iPhone's launch through
   `scripts/device.sh` with the plain Sample installed again.
 - Its own run of the seam's trial and of the layouts on the Mac: the
   seam's output is the agent's byte for byte; 24 of 24 layouts, 147
   fields, every compiler's asserts hold and a moved offset is refused.
 - The cost rule's time (14:52:13) against the rows' (14:57:53 on), the
   verdict's line, and how each number is made.

## Questions for the owner

The proposal's four: A or B (recommended A); `<TimeVal>` and
`<Pointer[TimeVal]>` (recommended yes); the names `CStruct` and
`Pointer` (recommended); a structure that differs between systems
(recommended: a class for each system in the first version).

Answered by the owner on 2026-12-26: the recommendation on each of the
four.

## Not verified

 - The costs on the product's own call path: they come with the build.
 - The Linux and the iPhone trials were not run again by the main
   session.
 - The simulator product of the trial was built and not run.
