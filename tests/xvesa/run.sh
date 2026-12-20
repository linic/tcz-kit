#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Tests test-tools/xkeys.c on Xvesa, in QEMU: tests/xkeys tries it on
# Xvfb on this machine, but packages run it on Tiny Core's Xvesa,
# whose keymap and pointer are kdrive's own. Compiles xkeys and
# tests/xkeys/xevents.c in Tiny Core's image (tcz-docker-export, the
# Dockerfile next to this file), then runs the example's
# "make qemu-test" with Xvesa in TEST_DEPS and
# TEST_SCRIPT=tests/xvesa/xvesa.sh. Checks that the guest's checks
# pass: keys, text, QEMU's key names, clicks, a drag with button 1
# and with button 3, a move.
#
# The compile runs in TC_IMAGE (lib/images.mk, which the kit's
# Makefile includes). With TC_IMAGE_CHECK set, xkeys and xevents are
# compiled again in it, and must be the same bytes: what "make
# compare-bases" checks for a package, on a real compile against
# libX11 and libc.
#
# Needs what the example needs (QEMU, the mirror for Tiny Core) and
# Docker: without Docker it says it's skipped and succeeds. Xvesa and
# its dependencies come from the mirror the first time. "make check"
# runs it.
#
# usage: tests/xvesa/run.sh
##################################################################

set -eu
PROG='xvesa test'
here=$(cd "$(dirname "$0")" && pwd)
KIT_DIR=$(cd "$here/../.." && pwd)
# shellcheck source=SCRIPTDIR/../../lib/common.sh
. "$KIT_DIR/lib/common.sh"

if ! command -v docker > /dev/null 2>&1; then
  say "skipped: no docker, to compile xkeys in Tiny Core's image."
  exit 0
fi

example=$KIT_DIR/examples/hello
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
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

[ -n "${TC_IMAGE:-}" ] || die "TC_IMAGE is empty: run it with make xvesa-test (lib/images.mk sets it)."
mkdir "$work/context"
cp "$here/Dockerfile" "$KIT_DIR/test-tools/xkeys.c" "$KIT_DIR/tests/xkeys/xevents.c" "$work/context/"
if ! "$KIT_DIR/bin/tcz-docker-export" "$work/out" "$work/context" > "$work/docker.log" 2>&1; then
  tail -n 20 "$work/docker.log"
  die "xkeys and xevents don't compile in $TC_IMAGE."
fi
result "xkeys and xevents compile in Tiny Core 17.1's image ($TC_IMAGE)" 0

if [ -n "${TC_IMAGE_CHECK:-}" ]; then
  if TC_IMAGE=$TC_IMAGE_CHECK TC_IMAGE_PLATFORM=${TC_IMAGE_CHECK_PLATFORM:-} \
    "$KIT_DIR/bin/tcz-docker-export" "$work/check" "$work/context" > "$work/docker-check.log" 2>&1; then
    result "and in TC_IMAGE_CHECK ($TC_IMAGE_CHECK)" 0
    for f in xkeys xevents; do
      if cmp -s "$work/out/$f" "$work/check/$f"; then
        result "$f: the same bytes from both images" 0
      else
        result "$f: the same bytes from both images" 1
      fi
    done
  else
    tail -n 20 "$work/docker-check.log"
    result "and in TC_IMAGE_CHECK ($TC_IMAGE_CHECK)" 1
  fi
else
  say "TC_IMAGE_CHECK is empty: compiled in one image only."
fi

log=$work/qemu.log
if make -C "$example" --no-print-directory qemu-test TEST_DEPS=Xvesa QEMU_RAM=160 \
  TEST_FILES="$work/out/xkeys $work/out/xevents" TEST_SCRIPT="$here/xvesa.sh" > "$log" 2>&1; then
  result "make qemu-test TEST_DEPS=Xvesa TEST_SCRIPT=tests/xvesa/xvesa.sh passes" 0
else
  result "make qemu-test TEST_DEPS=Xvesa TEST_SCRIPT=tests/xvesa/xvesa.sh passes" 1
  tail -n 30 "$log"
fi
grep '^ok: \|^FAILED: ' "$log" | sed 's/^/  guest: /'
if [ "$(grep -c '^ok: Xvesa' "$log")" -lt 7 ]; then
  result "the guest ran every check (7 or more)" 1
fi

exit "$status"
