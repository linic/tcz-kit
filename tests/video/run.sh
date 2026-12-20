#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Tests tcz-video on frames made here, as tcz-qemu's QEMU_RECORD
# leaves them: PNGs of two sizes (the text console's 720x400, then
# 800x600, as when Xvesa starts), taken at uneven times, with
# frames.txt and chapters.txt. Checks with ffprobe the video's size
# (the largest frame's), its length (the last frame's time plus one
# interval) and its chapters, titles included; and what it refuses.
#
# Needs ffmpeg and ffprobe (on Debian or Ubuntu: sudo apt-get install
# ffmpeg): without them it says it's skipped and succeeds. "make check"
# runs it. tcz-qemu's own part (the frames, frames.txt, chapters.txt
# from a real boot) is checked by "make video-test", in QEMU.
#
# usage: tests/video/run.sh
##################################################################

set -eu
PROG='video test'
here=$(cd "$(dirname "$0")" && pwd)
KIT_DIR=$(cd "$here/../.." && pwd)
# shellcheck source=SCRIPTDIR/../../lib/common.sh
. "$KIT_DIR/lib/common.sh"

for tool in ffmpeg ffprobe; do
  if ! command -v "$tool" > /dev/null 2>&1; then
    say "skipped: no $tool (sudo apt-get install ffmpeg)."
    exit 0
  fi
done

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
tool=$KIT_DIR/bin/tcz-video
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

# frame N SIZE: frame-00000N.png, a test picture of that size.
frame()
{
  ffmpeg -hide_banner -loglevel error -f lavfi -i "testsrc=size=$2:rate=1" -frames:v 1 \
    "$work/frames/$(printf 'frame-%06d.png' "$1")"
}

mkdir -p "$work/frames"
frame 1 720x400
frame 2 720x400
frame 3 800x600
frame 4 800x600
frame 5 800x600
# Uneven times, as a busy host takes them: the video lasts until the
# last frame's time plus the interval before it, 2.5 + 1.0.
printf '%s\n' "0.000 frame-000001.png" "0.500 frame-000002.png" "1.000 frame-000003.png" \
  "1.500 frame-000004.png" "2.500 frame-000005.png" > "$work/frames/frames.txt"
printf '%s\n' "0.000 machine" "1.000 test/run.sh" "2.000 3. a = b; # c" > "$work/frames/chapters.txt"

if "$tool" "$work/frames" "$work/out/test.mp4" > "$work/log" 2>&1; then
  result "it makes the video" 0
else
  result "it makes the video" 1
  cat "$work/log"
fi
probe()
{
  ffprobe -v error "$@" "$work/out/test.mp4" 2> /dev/null
}
size=$(probe -select_streams v:0 -show_entries stream=width,height -of csv=p=0 || true)
if [ "$size" = "800,600" ]; then
  result "at the largest frame's size, 800x600" 0
else
  result "at the largest frame's size, 800x600 (got '$size')" 1
fi
length=$(probe -show_entries format=duration -of csv=p=0 || true)
if awk -v l="${length:-0}" 'BEGIN { exit !(l >= 3.3 && l <= 3.7) }'; then
  result "as long as the frames were on the screen, 3.5 s" 0
else
  result "as long as the frames were on the screen, 3.5 s (got '$length')" 1
fi
probe -show_chapters -of csv=p=0 > "$work/chapters" || true
# csv: id,time_base,start,start_time,end,end_time,title (the title's
# own commas aren't escaped, so it is the rest of the line).
cut -d , -f 4,6- "$work/chapters" > "$work/chapters.got"
printf '%s\n' "0.000000,1.000000,machine" "1.000000,2.000000,test/run.sh" \
  "2.000000,3.500000,3. a = b; # c" > "$work/chapters.expected"
if cmp -s "$work/chapters.expected" "$work/chapters.got"; then
  result "the chapters, their times and titles (= ; # kept)" 0
else
  result "the chapters, their times and titles (= ; # kept)" 1
  echo "  expected:"
  sed 's/^/    /' "$work/chapters.expected"
  echo "  got:"
  sed 's/^/    /' "$work/chapters.got"
fi

# No chapters.txt: a video without chapters.
rm "$work/frames/chapters.txt"
if "$tool" "$work/frames" "$work/out/plain.mp4" > "$work/log" 2>&1 && [ -s "$work/out/plain.mp4" ]; then
  result "without chapters.txt, a video without chapters" 0
else
  result "without chapters.txt, a video without chapters" 1
  cat "$work/log"
fi

# What it refuses.
mkdir -p "$work/empty"
if "$tool" "$work/empty" "$work/out/no.mp4" > "$work/log" 2>&1; then
  result "refuses a directory without frames.txt" 1
else
  result "refuses a directory without frames.txt" 0
fi
if "$tool" "$work/nowhere" "$work/out/no.mp4" > "$work/log" 2>&1; then
  result "refuses a directory that doesn't exist" 1
else
  result "refuses a directory that doesn't exist" 0
fi

exit "$status"
