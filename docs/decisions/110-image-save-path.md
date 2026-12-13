# Where an image may be saved: the image gives a name, the host owns the folder

2026-12-12 and 13. Brief, "As built", "The follow-up as built" and "The
main session's check": `docs/modules/image-save-path.md`. Built by a build
agent from ec33069; the module's final code commit is 317978d and the
follow-up's 59cda60. Verified by the main session with a release build
and runs of its own while the owner was away. Work files:
`~/kajo-scratch/image-save-path/`.

The owner, 2026-12-12: "The image file path should be limited and follow
standard OS conventions".

## What is not met, said first

- **The first hand-back passed every gate and was wrong in three ways.**
  The core tier read `failed=0` on 317978d and the design was sound (no
  write outside the host's folder was found). The main session's own
  runs with a release `kajo` then found:
  - with `HOME=/` or a `HOME` ending in `/`, every `kajo run` stopped
    with `kajo: --saves: a save folder's path has an empty, . or ..
    component`, though nobody gave `--saves` and the program saved
    nothing; `--saves ./x`, `a//b` and `../up` were refused the same way;
  - a folder that had to be made directly under a directory that is a
    link was refused (`could not be made`), which on the Mac is every
    folder under `/tmp` and `/var`;
  - a name with a newline was saved under that name. The brief's rule
    refused only `/` and NUL; the brief was the main session's.
  All three are fixed in the follow-up, each with a test that fails on
  f5a187e. Every test of the first pass had given its folders as clean
  absolute paths under a real home.
- **No save was made in an app.** The Kajo app, a generated app and the
  iOS shell are shown to build, and their folders are read by tests of
  the functions that decide them. Nothing reads the iOS folder on a
  device or a simulator.
- **The host's own save takes the next nil image.**
  `ShellVM.snapshot(to:)` saves with nil and takes the next
  `snapshot: nil` image; a nil save another Process makes meanwhile can
  be the one it takes.
- **A save the host refuses to write is counted as made.** A named save
  whose write failed, a folder that is a link and a default folder that
  could not be had are each in `snapshots` and in `savesRefused`; a name
  the rule refuses is in `savesRefused` only.
- **One test wait is still on a clock.** `longBytes.runLongWork` moves
  none of the progress words while it works and keeps its 120 s
  deadline; it read 97.8 s in the follow-up's `swift-test-load`, THIN.
- **`..` in a folder's path is folded by text**, not through the file
  system, so `<link>/..` names the link's own parent. A relative
  `KAJO_SUPPORT_DIR` is read from `/` by the default folder; a shell's
  relative `saves=` is read from the current directory, which for an app
  opened from the Finder is `/`.
- **A crash during a save can leave a `.kajo-save-*` file** in the
  folder. Nothing sweeps it.
- **A script that saved with a path no longer works.** `Smalltalk
  snapshot: '/some/path.img'` is an Error now; the script gives a name
  and `--saves <dir>`.
- The snapshot fuzzer does not reach primitive 142, and `savePrimitive`
  is not in the objects the disassembly diff compares.
- A progress wait that keeps moving and never ends fails only at its
  ceiling (1800 s, 3600 under the sanitizer).
- Four of the follow-up's by-hand outputs are from a minute before its
  code commit, on the same working tree; the tier then ran every test
  gate on the commit after it.
- The follow-up's `swift-test-load` took 856 s against 678, every shard
  slower alike; read as load, on one run.

## What was built

- **The name.** `Smalltalk snapshot:` takes a file name or nil.
  `ImageSaveName.refusal` is the one rule: one path component of valid
  UTF-8, 1 to 255 bytes, no `/`, no NUL and no other ASCII control
  character, not `.` or `..`, not starting with `.`. Primitive 142 checks
  it before the save's hold and stop and answers a refusal's reason as a
  String, which the kernel signals as `the image was not saved:
  <reason>`. Nothing is written for a refused name.
- **The write.** The host's `ImageFolder` makes the folder on the first
  save, refuses a folder that is itself a link, holds it by a descriptor
  opened without following a link, writes a temporary file made with
  `openat` (exclusive, mode 0600), syncs it and renames it into place
  with `renameat`. A link at the name is replaced, never followed. Two
  broken variants (the write by path, the write in place) are in the
  suite.
- **The folder.** One function decides each host's default
  (`ImageFolders.folder`): `~/Library/Application Support/kajo-cli/Images`
  for the command line on the Mac (`kajo-cli` because the file system
  ignores case and `kajo` would be the Kajo app's folder),
  `$XDG_DATA_HOME/kajo/images` or `~/.local/share/kajo/images` on Linux,
  `--saves <dir>` for another; `Application Support/Kajo/Images` for the
  Kajo app; `Application Support/<bundle identifier>/Images` for a
  generated app on the Mac; the container's `Library/Application
  Support/Images` on iOS; none for the measuring modes. `Smalltalk
  saveDirectory` answers it or nil.
- **The follow-up.** A folder's path is read as the system reads a path
  (`ImageFolders.normalized`, one function, three callers). A default
  folder that cannot be had never stops a run: it is no folder and a name
  is refused with the reason. An explicit `--saves` that cannot be a
  folder still stops with exit 2. Missing components are made whatever
  their parents are; only the folder itself may not be a link. The name
  rule refuses control characters.
- **Step 0.** The waits of five tests are on the VM's progress and not
  on a clock (the offloaded generational test, which ran out its 600 s
  in the last tier, waited 337 s with a longest quiet stretch of 12.9 s).
  `ShellPause`'s comment is back above it. `kajo test` on an image that
  does not load prints `engine=none jit=hot jitState=never-ran` where it
  named `engine=jit-hot`.

## The main session's check

The rule, the rows and the scripts are in the module's doc under "The main session's check". In short: both tiers read `failed=0` from their files (10 591 s on 317978d, 10 647 s on ef7cc7d), each on the commit after its final code commit with only docs between; by the main session's release build of f5a187e eight refusal rows were refused as values with nothing written where the start wrote four of them, a good name landed only in the host's folder (mode 600, loads again), a link at the name was replaced and the file it pointed at kept, a folder that is a link was refused, and a serving `kajo` answered its folder and refused a path with the rule's reason; three faults were found there and went back; on 7f24730 the same scripts and one more read the follow-up under an addendum written beforehand: runs with five kinds of `HOME` all start, five spellings of `--saves` are each taken and land where the system reads the path, a folder under a linked parent is made at one and two levels, the newline name is an error reply, and the rows that had to stay stayed; no fourth fault was found; nothing was written under `/Library` or the real home.

## Decided

By the main session while the owner was away; the owner may reverse each.

- The brief's five choices stand as built: the image gives a name only,
  with no sub-folders; the command line has a default folder and
  `--saves`; a release image may save a name into its app's folder; the
  apps' folders are as above; the host does not list, prune or limit
  saved images.
- A name's ASCII control characters are refused.
- A default the host chose never stops a run; a folder the person named
  may.
- `..` is folded by text.
- Not built now: a token for the host's own save (needed the day a host
  saves while Processes do) and a progress word for the long byte
  primitives. Both are step 0 items of the next core module.
- Leftover temporary files are not swept.
- Next is the measuring module on typing idle under the JIT.

## Not verified

- A save in an app, and the iOS folder on a device.
- A named save with `HOME=/` (it would try to make a folder under
  `/Library`), and a folder under the real `/tmp`; a linked parent in the
  scratch directory stands in for it.
- The command line's folders on Linux beyond the test of the function.
- Why `swift-test-load` was 178 s slower in the follow-up's tier.

## For the owner

Nothing new, and nothing that blocks. The choices above are the ones to
reverse if any reads wrong, the folder names first.
