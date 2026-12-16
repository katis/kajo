# CFFI: libffi 3.8.3 for calling C

Calling C, part 1 (`docs/modules/ffi-call.md`, ADR 0017). This target is
libffi's files for arm64, unchanged, its made headers, and Kajo's own three
functions over it (`kajo_ffi.c`, `include/kajo_ffi.h`, the only header
Swift sees). KajoVM does not depend on it: a host hands the VM the engine
(`Sources/KajoForeign`) or hands nothing.

## Where it came from

The release archive `libffi-3.8.3.tar.gz` (2026-12-04), sha256
`ec4eced49619165c5a18a66b00a0a501250e74eb1b0e7b6547c8beabf95a98e2`,
downloaded once at the owner's word (2026-12-10). Every file under
`libffi/` is byte for byte the archive's file of the same path (`cmp`).
Its licence is `libffi/LICENSE` (MIT style); `LICENSE-BUILDTOOLS` covers
build and test tooling only, none of which is here.

## Files taken

| file | why |
|---|---|
| `libffi/src/prep_cif.c` | `ffi_prep_cif`: a signature from types |
| `libffi/src/types.c` | the `ffi_type_*` the signatures name |
| `libffi/src/aarch64/ffi.c`, `sysv.S` | arm64's call (`ffi_call`), for Apple's systems and Linux alike (`configure.host`: `aarch64*-*-*`) |
| `libffi/src/aarch64/internal.h`, `ffitarget.h` | their private and target headers |
| `libffi/src/closures.c` | `ffi_closure_alloc` and the trampoline table `ffi.c` refers to; closures are not used in this module, but `ffi.c` names them and the link needs them |
| `libffi/src/tramp.c` | the static trampolines Linux's build of `ffi.c` names (on Apple's systems it compiles to nothing) |
| `libffi/src/dlmalloc.c` | included by `closures.c` on Linux; never compiled on its own (excluded in `Package.swift`) |
| `libffi/include/ffi_common.h`, `ffi_cfi.h`, `tramp.h` | private headers of the files above |
| `libffi/LICENSE` | the licence |

## Files left out, and why none is needed

- `src/raw_api.c` and `src/java_raw_api.c`: the "raw" and Java calling
  interfaces, for other languages' bindings. Nothing here calls them, and
  `java_raw_api.c` gives two deprecation warnings on Apple's compiler.
- `src/debug.c`: compiled only under `FFI_DEBUG`.
- `src/aarch64/win64_armasm.S` and every other CPU's directory: not arm64
  on Apple's systems or Linux.
- The build system (`configure`, `Makefile.*`, `libtool` files, the Xcode
  project, `generate-darwin-source-and-headers.py`), the documentation,
  the test suite and `msvc*`: not compiled; SwiftPM builds the files above.

## Made headers

`made/apple/` and `made/linux/` hold the files libffi's own `configure`
makes (`ffi.h` from `include/ffi.h.in`, `fficonfig.h`), unchanged;
`made/ffi.h` and `made/fficonfig.h` are Kajo's, choosing one by system.
`ffitarget.h` is the source's `src/aarch64/ffitarget.h`, the same file the
build installs.

- Apple: made once per platform by `configure --host=aarch64-apple-darwin`
  (and `-ios`, and the simulator), `--disable-shared --disable-docs`
  (`~/kajo-scratch/ffi/experiment/vendor.sh`). The three platforms' files
  are byte for byte the same; one copy is kept.
- Linux: made by the same `configure` (`--host=aarch64-unknown-linux-gnu`)
  in the `swift:6.4.2` container with no network
  (`~/kajo-scratch/ffi/call/part1/linux-headers/`). How they differ from
  Apple's is in that directory's `diff.txt`.

## Only arm64

The sources are arm64's only. Every build of this repository is arm64 (the
Mac mini, the iPhone, the Linux container); a build for another CPU would
need that CPU's files and made headers.
