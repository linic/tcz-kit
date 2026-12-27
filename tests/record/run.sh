#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Tests TEST_SCRIPT and QEMU_RECORD on the example package, in QEMU:
# "make qemu-video" with TEST_SCRIPT=tests/record/count.sh (a script
# outside the package's test/, which the example's own test/run.sh
# isn't touched by) and QEMU_RECORD_START="== test/" (no boot
# messages). Checks that:
#
#   - the guest ran count.sh, not test/run.sh;
#   - QEMU took frames, PNGs of the text console, and frames.txt has
#     their times, in order;
#   - chapters.txt starts with "test/count.sh" at 0 and has count.sh's
#     two sections, about 3 s apart (2 to 5: busybox's tail -f, which
#     copies the test's output to the serial console, reads once a
#     second);
#   - with ffmpeg, build/qemu-video.mp4 has those chapters, up to the
#     section QEMU_VIDEO_END names (two), which chapters.txt still has;
#   - with TEST_LOAD=no and TEST_SCRIPT=tests/record/load.sh, the
#     guest loads nothing before the script, which loads the
#     example's extensions itself and runs its program;
#   - recorded from the boot, that one's first chapter is "boot".
#
# Needs what the example needs (QEMU, the mirror for Tiny Core); after
# "make example", the build is up to date. "make check" runs it.
#
# usage: tests/record/run.sh
##################################################################

set -eu
PROG='record test'
here=$(cd "$(dirname "$0")" && pwd)
KIT_DIR=$(cd "$here/../.." && pwd)
# shellcheck source=SCRIPTDIR/../../lib/common.sh
. "$KIT_DIR/lib/common.sh"

example=$KIT_DIR/examples/hello
frames=$example/build/qemu-frames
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

log=$(mktemp)
trap 'rm -f "$log"' EXIT
if make -C "$example" --no-print-directory qemu-video TEST_SCRIPT="$here/count.sh" \
  QEMU_RECORD_START="== test/" QEMU_VIDEO_END="== two" > "$log" 2>&1; then
  result "make qemu-video TEST_SCRIPT=tests/record/count.sh passes" 0
else
  result "make qemu-video TEST_SCRIPT=tests/record/count.sh passes" 1
  tail -n 30 "$log"
fi

if grep -qx '== test/count.sh' "$log" && grep -qx 'count.sh: done' "$log" \
  && ! grep -q 'ok: tcz-kit-hello is' "$log"; then
  result "the guest ran count.sh, and not test/run.sh" 0
else
  result "the guest ran count.sh, and not test/run.sh" 1
fi

count=$(wc -l < "$frames/frames.txt" 2> /dev/null || echo 0)
if [ "$count" -ge 10 ]; then
  result "QEMU took frames ($count)" 0
else
  result "QEMU took frames ($count, 10 or more expected)" 1
fi
first=$(head -n 1 "$frames/frames.txt" 2> /dev/null | cut -d ' ' -f 2)
if [ -n "$first" ] && [ "$(od -A n -t x1 -N 8 "$frames/$first" | tr -d ' \n')" = 89504e470d0a1a0a ]; then
  result "a frame is a PNG ($first)" 0
else
  result "a frame is a PNG" 1
fi
if awk 'NR == 1 && $1 != "0.000" { exit 1 } $1 < last { exit 1 } { last = $1 }' "$frames/frames.txt"; then
  result "frames.txt starts at 0, its times in order" 0
else
  result "frames.txt starts at 0, its times in order" 1
fi

if [ "$(head -n 1 "$frames/chapters.txt" 2> /dev/null)" = "0.000 test/count.sh" ] \
  && awk '$2 == "one" { one = $1 } $2 == "two" { two = $1 }
          END { exit !(one != "" && two != "" && two - one >= 2 && two - one <= 5) }' \
    "$frames/chapters.txt"; then
  result "chapters.txt: test/count.sh at 0, then one, and two about 3 s later" 0
else
  result "chapters.txt: test/count.sh at 0, then one, and two about 3 s later" 1
  cat "$frames/chapters.txt" 2> /dev/null || true
fi

if command -v ffprobe > /dev/null 2>&1; then
  titles=$(ffprobe -v error -show_entries chapter_tags=title -of csv=p=0 "$example/build/qemu-video.mp4" 2> /dev/null | tr '\n' ' ')
  if [ "$titles" = "test/count.sh one " ]; then
    result "qemu-video.mp4 has those chapters, up to QEMU_VIDEO_END's" 0
  else
    result "qemu-video.mp4 has those chapters, up to QEMU_VIDEO_END's (got '$titles')" 1
  fi
else
  say "no ffprobe: the video itself isn't checked."
fi

log2=$(mktemp)
if make -C "$example" --no-print-directory qemu-video TEST_LOAD=no TEST_SCRIPT="$here/load.sh" \
  > "$log2" 2>&1; then
  result "make qemu-video TEST_LOAD=no TEST_SCRIPT=tests/record/load.sh passes" 0
else
  result "make qemu-video TEST_LOAD=no TEST_SCRIPT=tests/record/load.sh passes" 1
  tail -n 30 "$log2"
fi
# What the guest printed is in the serial log (without the console's
# carriage returns).
serial=$(tr -d '\r' < "$example/build/qemu-serial.log")
if printf '%s\n' "$serial" | grep -q '^== nothing loaded (TEST_LOAD=no)' \
  && printf '%s\n' "$serial" | grep -qx 'load.sh: nothing loaded (TCZ_LOAD=no)' \
  && ! printf '%s\n' "$serial" | grep -q '^== shared libraries of the loaded extensions' \
  && printf '%s\n' "$serial" | grep -qx 'load.sh: done'; then
  result "with TEST_LOAD=no, the script found nothing loaded and loaded the example itself" 0
else
  result "with TEST_LOAD=no, the script found nothing loaded and loaded the example itself" 1
fi
rm -f "$log2"
# That one was recorded from the boot: the part before run.sh's first
# line has a chapter of its own, not that line's ("machine").
if command -v ffprobe > /dev/null 2>&1; then
  titles=$(ffprobe -v error -show_entries chapter_tags=title -of csv=p=0 "$example/build/qemu-video.mp4" 2> /dev/null | tr '\n' ' ')
  case $titles in
    "boot "*) result "recorded from the boot, its first chapter is \"boot\" (then: ${titles#boot })" 0 ;;
    *) result "recorded from the boot, its first chapter is \"boot\" (got '$titles')" 1 ;;
  esac
fi

exit "$status"
