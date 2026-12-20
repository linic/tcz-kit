#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Tests "make qemu-boot" on the example package, in QEMU: one more
# boot of what "make example" built, with another CPU, TEST_DEPS and
# TEST_SCRIPT, the way a package's extra tests use it (rust-tcz's
# cbindgen and registry boots). Checks that:
#
#   - two extensions in BOOT, one of them the meta extension, each
#     boot on QEMU's pentium2 with tests/boot/cpu.sh, in
#     BOOT_DIR/<extension>/, and their results come back there;
#   - the alone disk holds what that extension's .dep brings and the
#     TEST_DEPS of the command line, and nothing else of the package;
#   - it builds and boots nothing else: the .tcz files and the main
#     test's serial log are the same files afterwards, and it doesn't
#     need build/test-deps.dep (deleted first);
#   - it refuses: no BOOT, a BOOT that isn't in EXTENSIONS, a package
#     not built yet.
#
# Needs what the example needs (QEMU, the mirror for Tiny Core); runs
# after "make example". "make check" runs it.
#
# usage: tests/boot/run.sh
##################################################################

set -eu
PROG='boot test'
here=$(cd "$(dirname "$0")" && pwd)
KIT_DIR=$(cd "$here/../.." && pwd)
# shellcheck source=SCRIPTDIR/../../lib/common.sh
. "$KIT_DIR/lib/common.sh"

example=$KIT_DIR/examples/hello
build=$example/build
status=0

result()
{
  if [ "$2" -eq 0 ]; then
    echo "ok: $1"
  else
    echo "FAILED: $1"
    status=1
  fi
}

[ -f "$build/out/tcz-kit-hello.tcz" ] || die "the example isn't built: make example first"

log=$(mktemp)
trap 'rm -f "$log"' EXIT

# expect DESCRIPTION COMMAND...: the command succeeds ("not COMMAND...":
# it fails). Run in an if, so set -e doesn't stop at a failed check.
expect()
{
  desc=$1
  shift
  if [ "$1" = not ]; then
    shift
    if "$@" 2> /dev/null; then result "$desc" 1; else result "$desc" 0; fi
  elif "$@" 2> /dev/null; then
    result "$desc" 0
  else
    result "$desc" 1
  fi
}

# What must not change: the extensions, and the main test's log.
before=$(ls -l --time-style=+%s.%N "$build/out/" "$build/qemu-serial.log" 2> /dev/null | md5sum)
rm -f "$build/test-deps.dep"
boot_dir=$build/qemu-boot-test
if make -C "$example" --no-print-directory qemu-boot BOOT='tcz-kit-hello tcz-kit-hello-all' \
  BOOT_DIR="$boot_dir" QEMU_CPU=pentium2 TEST_DEPS=bc TEST_SCRIPT="$here/cpu.sh" > "$log" 2>&1; then
  result "make qemu-boot BOOT='tcz-kit-hello tcz-kit-hello-all' QEMU_CPU=pentium2 TEST_DEPS=bc passes" 0
else
  result "make qemu-boot BOOT='tcz-kit-hello tcz-kit-hello-all' QEMU_CPU=pentium2 TEST_DEPS=bc passes" 1
  tail -n 30 "$log"
fi
grep '^ok: \|^FAILED: ' "$log" | sed 's/^/  guest: /'

for ext in tcz-kit-hello tcz-kit-hello-all; do
  dir=$boot_dir/$ext
  cpu=$(cat "$dir/artifacts/cpu.txt" 2> /dev/null || true)
  case $cpu in
    *Pentium\ II*) result "$ext: booted on a Pentium II ($cpu)" 0 ;;
    *) result "$ext: booted on a Pentium II (got '$cpu')" 1 ;;
  esac
  expect "$ext: the guest got TCZ_ALONE=$ext" grep -qx "TCZ_ALONE=$ext" "$dir/artifacts/env.txt"
  expect "$ext: the guest got the command line's TEST_DEPS (bc)" grep -qx "TCZ_TEST_DEPS=bc" "$dir/artifacts/env.txt"
  expect "$ext: its own test-deps.dep lists bc.tcz" grep -qx 'bc.tcz' "$dir/test-deps.dep"
  expect "$ext: bc.tcz is on its disk" test -f "$dir/disk/extensions/bc.tcz"
  expect "$ext: its serial log is in BOOT_DIR/$ext/" test -s "$dir/serial.log"
done
# tcz-kit-hello's .dep names nothing of the package's; the meta
# extension's names tcz-kit-hello and the -doc.
expect "tcz-kit-hello alone: tcz-kit-hello-doc.tcz isn't on its disk" \
  test ! -f "$boot_dir/tcz-kit-hello/disk/extensions/tcz-kit-hello-doc.tcz"
expect "tcz-kit-hello alone didn't load the meta extension" \
  not grep -qx 'tcz-kit-hello-all' "$boot_dir/tcz-kit-hello/artifacts/installed.txt"
expect "the meta extension brought tcz-kit-hello" \
  grep -qx 'tcz-kit-hello' "$boot_dir/tcz-kit-hello-all/artifacts/installed.txt"

after=$(ls -l --time-style=+%s.%N "$build/out/" "$build/qemu-serial.log" 2> /dev/null | md5sum)
expect "nothing was built or booted again: build/out/ and the main test's serial log are as they were" \
  test "$before" = "$after"
expect "it didn't need, or write, build/test-deps.dep" test ! -e "$build/test-deps.dep"

# Refused before any boot.
if make -C "$example" --no-print-directory qemu-boot > "$log" 2>&1; then
  result "make qemu-boot without BOOT fails" 1
else
  expect "make qemu-boot without BOOT fails, and says to name one" grep -q 'name what to boot' "$log"
fi
if make -C "$example" --no-print-directory qemu-boot BOOT=nothing-like-it > "$log" 2>&1; then
  result "make qemu-boot BOOT=nothing-like-it fails" 1
else
  expect "make qemu-boot BOOT=nothing-like-it fails, and says why" \
    grep -q "BOOT names nothing-like-it, which isn't in EXTENSIONS" "$log"
fi
if make -C "$example" --no-print-directory qemu-boot BOOT=tcz-kit-hello OUT_DIR=build/not-built > "$log" 2>&1; then
  result "make qemu-boot before a build fails" 1
else
  expect "make qemu-boot before a build fails, and says to build first" \
    grep -q 'boots what.s built, it builds nothing' "$log"
fi
expect "and it built nothing in its place" test ! -e "$example/build/not-built"

if [ "$status" -eq 0 ]; then
  echo "$PROG: all checks passed"
else
  echo "$PROG: FAILED"
fi
exit "$status"
