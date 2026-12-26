# What you can rely on, by platform

One row a feature, one cell a platform. The first word of a cell says what
has been shown, by files, not by feeling. As of 2026-12-24 (883b9025's
gates, the weekly run of 2026-12-21, the first night).

| Word | What it means |
|---|---|
| **solid** | A gate that runs every night or every week on that platform runs the feature and passed when it last ran, and `docs/OPEN.md` has no line about the feature there under "Decided, not done", "Thin or unexplained" or "Not verified" |
| **works** | Such a gate runs it, but `docs/OPEN.md` has such a line, or the gate runs only a part of it. The cell says which |
| **experimental** | Shown by a trial or a by-hand run that a record names. No gate runs it there: a gate that only builds it is not enough |
| **not built** | It does not exist there |
| **unknown** | It is there, and no file says that it ran |

A name in backticks in a cell is a gate (`docs/GATES.md`); a number in
brackets is a record in `docs/decisions/`. An open question about a name or a
default is no gap and moves no cell. `InvariantsTests` fails when a cell has
none of the words, when a gate does not exist, and when a solid or a works
cell names no gate of the nightly or the weekly run.

A change that moves a cell changes it in the same commit: a line that
leaves `docs/OPEN.md`, a gate that gains a platform, a trial that becomes a
product.

## The VM

| Feature | macOS | iOS (iPhone and iPad) | Linux |
|---|---|---|---|
| The interpreter | **works**: `golden`, `swift-test`. Where the main loop lies moves it 1 to 3 percent and nothing pins it (105, 106) | **works**: `matrix-iphone`, `matrix-ipad` run the fixture kernels. The same line (105, 106) | **works**: `linux`. A heap abort of glibc in the random programs, once, not explained (122) |
| Nurseries and the scavenge | **solid**: `swift-test`, `soak`, `matrix-mac` | **solid**: `matrix-iphone`, `matrix-ipad` | **works**: `linux`. The same abort (122) |
| Concurrent marking, the sweep, stalls | **works**: `swift-test`, `soak`, `matrix-mac`. Two thin tests (77, 123); one wait near its bound under the loaded sanitizer (137) | **solid**: `matrix-iphone`, `matrix-ipad` | **works**: `linux`. The same abort (122) |
| Concurrent relocation | **works**: `swift-test`, `soak`, `matrix-mac`. Its kernel tests' fix waits for its first weekly reading (129) | **solid**: `matrix-iphone`, `matrix-ipad` | **works**: `linux`. The same abort (122) |
| Young collection without stopping the world | **solid**: `swift-test`, `soak`, `matrix-mac` | **solid**: `matrix-iphone`, `matrix-ipad` | **works**: `linux`. The same abort (122) |
| The hot JIT | **works**: `jit-default`, `native-jit`, `test-release`. About 100 MB larger beside the storm, not explained (113) | **not built**: the system lets no app make code while it runs (100) | **works**: `linux` runs its VM tests. The command line runs interpreted there unless asked; the kernels under the JIT ran by hand (107) |
| The lowering's code in a Release app | **solid**: `new-check` launches it, `native-golden`, `native-cc` | **experimental**: run on both devices by hand (95); `new-check` only builds it | **not built**: there is no app for Linux |
| Processes, Delays, Mutexes | **works**: `swift-test`, `matrix-mac`. The first wait on a new Mutex is the lead for a reply that did not come (136) | **works**: `matrix-iphone`, `matrix-ipad` run Processes and Delays. Mutexes only in the kernel's tests, by hand (08) | **works**: `linux`. The same Mutex lead (136) |

## Calling C

| Feature | macOS | iOS (iPhone and iPad) | Linux |
|---|---|---|---|
| A function by name, from `kajo` | **works**: `swift-test`, `kernel-test`. A thin test under load (128, 129); a call 0.6 ns dearer under the hot JIT, not explained (128) | **not built**: there is no command line there | **works**: `linux` runs the kernel's tests of it. The suites that hold a call in C do not run there |
| Buffers, spans, `<errno>` | **solid**: `swift-test`, `test-release` | **works**: `foreign-iphone` passes a ByteArray and its length to zlib. No run of a span or of errno is recorded | **works**: `linux` runs a buffer's and errno's tests. No test of a span runs there |
| `<mainThread>` and `onMainDo:` | **works**: `swift-test`. A thin test of short calls beside the helper (138) | **unknown**: an app can hold the engine, and no run is recorded | **unknown**: only the refusals run, in the kernel's tests (133) |
| From a generated app | **works**: `new-check`, in a Debug build whose project turns the setting KAJO_FOREIGN on, and in its Release build, which calls the functions its image binds and no other | **works**: `foreign-iphone` launches a Debug and a Release build; `new-check` only builds them. It passed on the iPhone when it was made; its first weekly reading and any run on the iPad are to come | **not built** |
| Callbacks (C calls Kajo) | **not built** | **not built** | **not built** |
| Structures (by value, by pointer, as a result) | **works**: `swift-test`, `kernel-test`. One C keeps a pointer to, and an array as a field: not built | **unknown**: libffi was right with them there (146), and no run of the product is recorded | **works**: `linux` runs the kernel's tests of it (by pointer and as a result). The Swift suites do not run there |

## Images and the language

| Feature | macOS | iOS (iPhone and iPad) | Linux |
|---|---|---|---|
| The kernel's build | **works**: `kernel-test`, `jit-default`. The image differs from build to build (136) | **not built**: an image is made on the Mac | **works**: `linux`. The image differs from build to build (63) |
| Saving an image and going on in it | **works**: `swift-test`. A resumed image does not end the request Processes it was saved with (134) | **works**: `matrix-iphone`, `matrix-ipad` load an image at each launch. No save has run on a device (110) | **works**: `linux`. The same line (134) |
| Methods and classes changed while they run | **solid**: `swift-test`, `jit-default` | **experimental**: a method changed on both devices (18) and the kernel's tests (08), by hand | **solid**: `linux` runs the kernel's tests of it |
| The type checker | **works**: `swift-test`. One request without a reply, once (133) | **unknown**: it is in a Debug app's image; no run on a device is recorded (49) | **unknown**: no gate builds an image with it there |

## Development and apps

| Feature | macOS | iOS (iPhone and iPad) | Linux |
|---|---|---|---|
| The development protocol and the debugger | **works**: `swift-test`, `fuzz`. A session's first request got no reply on a target with a stop standing, not explained (102, 114, 136) | **experimental**: sessions with both devices by hand (08, 18) | **works**: `linux` opens a session and evaluates once, on each transport. The debugger is not run there |
| The developer UI and its tools | **solid**: `swift-test`, `jit-default`, `apps` | **not built**: the tools run on the Mac and reach the phone | **not built** |
| The shell: the Kajo app on the Mac, KajoShell on iOS | **works**: `matrix-mac`, `apps`. Every eighth launch is late, not explained (109) | **solid**: `matrix-iphone`, `matrix-ipad`, `apps` | **not built** |
| An app made with `kajo new` | **solid**: `new-check` | **experimental**: run on both devices by hand (18, 25); `new-check` only builds it | **not built** |
| The dmg | **experimental**: 0.1 was made, signed and notarized by hand (25); none has been since the lowering and the compiler went in | **not built**: no Kajo app for the phone, by decision (09) | **not built** |
| `kajo` on the command line | **solid**: `golden`, `kernel-test`, `swift-test` | **not built** | **works**: `linux`. The sanitizer's pieces cannot run there and its build has 55 warnings (63) |
