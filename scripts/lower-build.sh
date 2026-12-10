#!/bin/zsh
# The Release module's part 2 (docs/modules/cranelift-release.md): the one
# place cargo is called. Builds the lowering (lower/, a Rust crate over
# Cranelift) into .build/lower/, where `kajo aot` and the tests
# find its library (Sources/KajoAOT/Lowering.swift).
#
#   scripts/lower-build.sh            the host's library (release, --locked)
#   scripts/lower-build.sh linux      also the static library for the Linux
#                                     gate's container, cross-built here
#                                     (.build/lower/aarch64-unknown-linux-gnu/release/)
#   scripts/lower-build.sh test       cargo test (the crate's own tests)
#
# cargo fetches the crates of lower/Cargo.lock when its cache lacks them
# (the owner's decision 78, answer 3) and rustup the toolchain
# lower/rust-toolchain.toml pins. KAJO_LOWER_TARGET_DIR moves the output.
set -uo pipefail
root=${0:A:h:h}
out=${KAJO_LOWER_TARGET_DIR:-$root/.build/lower}
export PATH=$HOME/.cargo/bin:$PATH
# Part 3: a fresh checkout has no .build, where the log goes.
mkdir -p ${out:h}
command -v cargo > /dev/null || { print "lower-build: FAILED no cargo on PATH or in ~/.cargo/bin"; exit 1 }
cd $root/lower
t0=$SECONDS
case ${1:-host} in
  host)
    cargo build --release --locked --target-dir $out > $out.log 2>&1 || { tail -20 $out.log; print "lower-build: FAILED ($out.log)"; exit 1 }
    lib=$out/release/libkajo_lower.dylib
    [[ -f $lib ]] || lib=$out/release/libkajo_lower.so
    print "lower-build: $(cargo --version | cut -d' ' -f1-2) $lib $(stat -f %z $lib 2>/dev/null || stat -c %s $lib) bytes in $(( SECONDS - t0 ))s" ;;
  linux)
    cargo build --release --locked --target-dir $out > $out.log 2>&1 || { tail -20 $out.log; print "lower-build: FAILED ($out.log)"; exit 1 }
    # Only the static library: the dynamic one would need a linker for
    # Linux here; scripts/linux-inside.sh links it in the container.
    cargo rustc --release --locked --lib --crate-type staticlib --target aarch64-unknown-linux-gnu --target-dir $out > $out-linux.log 2>&1 \
      || { tail -20 $out-linux.log; print "lower-build: FAILED linux ($out-linux.log)"; exit 1 }
    print "lower-build: linux $out/aarch64-unknown-linux-gnu/release/libkajo_lower.a in $(( SECONDS - t0 ))s" ;;
  test)
    cargo test --release --locked --target-dir $out 2>&1 | tee $out-test.log | grep -E '^test result|FAILED|panicked'
    rc=${pipestatus[1]}
    # Part 2b, step 0b (docs/modules/native-tier-compile.md): the tests
    # passed against the tests the crate defines, so a test left out (or a
    # test binary that ran none) is a failure, not a smaller count.
    passed=$(sed -n 's/^test result: ok\. \([0-9]*\) passed.*/\1/p' $out-test.log | awk '{ s += $1 } END { print s + 0 }')
    defined=$(cat $root/lower/src/*.rs | grep -c '#\[test\]')
    print "lower-test: passed=$passed defined=$defined rc=$rc in $(( SECONDS - t0 ))s"
    (( rc == 0 && passed == defined )) || { print "lower-build: FAILED test ($passed of $defined passed, rc $rc; $out-test.log)"; exit 1 }
    exit 0 ;;
  *) print "lower-build: host, linux or test"; exit 2 ;;
esac
