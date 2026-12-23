# Calling C from an app: the trials

Part 1 of calling C, part 5 (`docs/modules/ffi-apps.md`). Six trials, each
made in a scratch clone of the repository. Nothing of the product changes:
this directory holds the plan, what was found (`RESULTS.md`), the patches as
diff files and the scripts.

Written before the first number. The rule that gives the verdicts is the
main session's, `~/kajo-scratch/ffi/apps/rule.txt`; my readings of it are
`~/kajo-scratch/ffi/apps/part1/rule-readings.txt`.

## The verdict words

- **WORKS**: as the starting position says, with nothing beyond the
  trial's own patch.
- **WORKS-WITH**: works after a change the verdict names.
- **NO**: does not work; the tool's own line is quoted.
- **BLOCKED**: a prompt, a missing device, a tool that waits. Reported,
  never answered.

A second attempt is a second line. Both stay.

## The trials

| trial | question | made of | evidence |
|---|---|---|---|
| T1 | do `CFFI` and `KajoForeign` build as prebuilt frameworks for macOS, iOS and the simulator | `dist-frameworks.yml`, `dist.sh` | the build logs' counts, `nm` of each slice, a client compiled against each import form |
| T2 | does a generated Mac app call C | the engine as a value handed to `KajoApplication.main`, a project setting `KAJO_FOREIGN` that links it or leaves it out | the builds' counts, the launched Debug app's answers over the protocol, the refusals, the Release app's lines |
| T3 | what does it weigh | T2's project built with the setting on and off | bytes, symbol counts, first frames, three launches an arm |
| T4 | can the table be written with no C compiler | the lowering's object writer in a scratch copy | links for the Mac and iOS under `-dead_strip`, a control without the used mark, a missing function; a link request for a library and a framework |
| T5 | what would a table hold | every method with primitive 173 in the kernel's and the Sample's release images | the list, one link per binding |
| T6 | the iPhone | T2's project for iOS, on | the builds' counts, `nm`, one launch on the device |

The forms follow the owner's answers of 2026-12-23: a Debug app finds a
function by name through the loader; a setting in the project, off by
default, says that the app may call C, and off links no libffi.

If T1 reads NO after a second attempt, only T4 and T5 are done.
