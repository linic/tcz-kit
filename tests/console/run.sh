#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Tests QEMU_BOOTCODES and guest/tcz-keys.sh on the example package,
# in QEMU: "make qemu-test" with QEMU_BOOTCODES=vga=788 and
# TEST_SCRIPT=tests/console/console.sh, which types a command at tty1
# through tcz-qemu's key requests. Checks that:
#
#   - the guest's checks pass (framebuffer, keys, pictures);
#   - the two pictures came back, at the framebuffer's 800x600 (the
#     text console without it is 720x400), and differ;
#   - QEMU_BOOTCODES refuses console=, which the serial log needs.
#
# Needs what the example needs (QEMU, the mirror for Tiny Core); after
# "make example", the build is up to date. "make check" runs it.
#
# usage: tests/console/run.sh
##################################################################

set -eu
PROG='console test'
here=$(cd "$(dirname "$0")" && pwd)
KIT_DIR=$(cd "$here/../.." && pwd)
# shellcheck source=SCRIPTDIR/../../lib/common.sh
. "$KIT_DIR/lib/common.sh"

example=$KIT_DIR/examples/hello
artifacts=$example/build/qemu-artifacts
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

# png_size FILE: "WIDTHxHEIGHT", from the PNG header (bytes 16 to 23).
png_size()
{
  od -A n -t u1 -j 16 -N 8 "$1" 2> /dev/null \
    | awk '{ printf "%dx%d", $1 * 16777216 + $2 * 65536 + $3 * 256 + $4, $5 * 16777216 + $6 * 65536 + $7 * 256 + $8 }'
}

log=$(mktemp)
trap 'rm -f "$log"' EXIT
if make -C "$example" --no-print-directory qemu-test TEST_SCRIPT="$here/console.sh" \
  QEMU_BOOTCODES=vga=788 > "$log" 2>&1; then
  result "make qemu-test QEMU_BOOTCODES=vga=788 TEST_SCRIPT=tests/console/console.sh passes" 0
else
  result "make qemu-test QEMU_BOOTCODES=vga=788 TEST_SCRIPT=tests/console/console.sh passes" 1
  tail -n 30 "$log"
fi
grep '^ok: \|^FAILED: ' "$log" | sed 's/^/  guest: /'

for picture in console-before console-after; do
  size=$(png_size "$artifacts/$picture.png")
  if [ "$size" = 800x600 ]; then
    result "$picture.png came back, 800x600 (the framebuffer's)" 0
  else
    result "$picture.png came back, 800x600 (the framebuffer's; got '$size')" 1
  fi
done
if [ -f "$artifacts/console-before.png" ] && ! cmp -s "$artifacts/console-before.png" "$artifacts/console-after.png"; then
  result "the two pictures differ: the command shows" 0
else
  result "the two pictures differ: the command shows" 1
fi

# Refused before QEMU starts: no boot.
if TCZ_QEMU_BOOTCODES="vga=788 console=tty1" "$KIT_DIR/bin/tcz-qemu" test \
  "$example/cache/tinycore-17.1-x86/vmlinuz" "$example/cache/tinycore-17.1-x86/core.gz" \
  486 96 "$example/build/qemu-disk" none 5 > "$log" 2>&1; then
  result "QEMU_BOOTCODES can't set console=" 1
elif grep -q "QEMU_BOOTCODES can't set 'console=tty1'" "$log"; then
  result "QEMU_BOOTCODES can't set console=" 0
else
  result "QEMU_BOOTCODES can't set console= (another failure:)" 1
  tail -n 5 "$log"
fi

exit "$status"
