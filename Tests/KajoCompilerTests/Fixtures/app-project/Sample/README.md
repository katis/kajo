# Sample

A Kajo app made by `kajo new`. The app is Smalltalk in `src/` (Tonel,
package `Sample`); the Swift in `Sources/App.swift` only hands the
bundled image to Kajo.

- `project.yml` is the xcodegen spec: `Sample-macOS` and `Sample-iOS`
  over the same `src/`. Make the Xcode project with `xcodegen generate`
  (the Kajo app does it for you).
- Kajo is the prebuilt Release build in `/path/to/kajo/Prebuilt`, the one
  local package the project names: both configurations run the same
  optimized VM, and nothing is compiled or fetched for it.
- Debug bundles a development image of the kernel, Kajo's type checker
  (`types/`: it checks nothing until a client asks for diagnostics)
  and `src/` and serves
  the Kajo development protocol from launch (Bonjour `_kajo-dev._tcp`,
  named "Sample on <device>"). Its pairing screen is a shake away on
  iOS and in the app menu (Pairing…, shift-command-P) on the Mac.
- The Mac's Debug build also links Kajo's compiler and runs the app's
  methods under the hot JIT (compiled into memory while the app
  runs); the launch argument `kajo-jit=off` runs them interpreted
  (`kajo-jit=hot|all|product|off`). Every Release build and the iOS
  builds carry no compiler.
- Release bundles a sealed release image of the same sources and links
  no development code; it does not serve.
- The images are built by `scripts/build-images.sh` in a build phase,
  with the checkout's prebuilt `kajo`.
- Release also compiles the release image's methods to native code
  linked into the app (`scripts/build-native.sh`, with the checkout's
  prebuilt `kajo`, which has the lowering in it; no C compiler runs).
  The project's setting `KAJO_NATIVE` turns it off: `NO` in
  `project.yml`, or `KAJO_NATIVE=NO` on one `xcodebuild` line, and the
  app runs its methods interpreted. Debug links no native module either way.
- The app calls no C function unless you say so: `KAJO_FOREIGN: YES` in
  `project.yml` (then `xcodegen generate`), or `KAJO_FOREIGN=YES` on one
  `xcodebuild` line. The Mac's Debug build then calls any C function a
  method binds. So can everyone who holds its pairing token, with all
  that you may do on this Mac. The Mac's Release build calls the
  functions the methods of `src/` and of Kajo bind and no other
  (`scripts/build-foreign.sh`): one that does not exist fails the
  build. It leaves out what the test classes bind: the classes that
  inherit from `TestCase` and those in `src/Tests/`. iOS builds call no
  C yet; `Foreign whyNot` says why an app does not.

Develop live from the Mac: run the Debug build, read the token off its
pairing screen, and connect the tools or the CLI to `bonjour:<name>`;
an accepted change is written to `src/` when the client is given
`--project src`. A relaunch starts from the bundled image again, so
build again to keep what you changed.
