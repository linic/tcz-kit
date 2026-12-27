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
# Then, on frames of plain colours, whose places and times in the video
# say what happened to them: --end, --crop, three machines whose
# recordings began at different moments (they must change colour
# together), and the chapters of a recording of the boot.
#
# Needs ffmpeg and ffprobe (on Debian or Ubuntu: sudo apt-get install
# ffmpeg): without them it says it's skipped and succeeds. "make check"
# runs it. tcz-qemu's own part (the frames, frames.txt, chapters.txt
# from a real boot) is checked by "make record-test", in QEMU.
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

# frames NAME BEGAN "SECONDS SIZE COLOUR"...: a recording of its own in
# $work/NAME, one frame of plain colour a line, whose first frame is
# dated BEGAN seconds after some moment, as the host's clock had it.
frames()
{
  recording=$work/$1
  began=$2
  shift 2
  mkdir -p "$recording"
  : > "$recording/frames.txt"
  n=0
  for line in "$@"; do
    n=$((n + 1))
    file=$(printf 'frame-%06d.png' "$n")
    # shellcheck disable=SC2086 # three words
    set -- $line
    ffmpeg -hide_banner -loglevel error -f lavfi -i "color=$3:size=$2:rate=1" -frames:v 1 "$recording/$file"
    echo "$1 $file" >> "$recording/frames.txt"
  done
  touch -d "2026-01-01 00:00:$began" "$recording/frame-000001.png"
}

# colour_at VIDEO SECONDS X Y: red, green, blue, black or white, what
# is nearest there and then.
colour_at()
{
  ffmpeg -hide_banner -loglevel error -ss "$2" -i "$1" -vf "crop=2:2:$3:$4,format=rgb24" -frames:v 1 -f rawvideo - \
    | od -A n -t u1 -N 3 | awk '
      { r = $1 > 100; g = $2 > 100; b = $3 > 100 }
      END { print r && g && b ? "white" : r ? "red" : g ? "green" : b ? "blue" : "black" }'
}

# video_of NAME ARGUMENT...: tcz-video, into $work/out/NAME.mp4, what it
# says in $work/log; then its size, its length and its chapters in
# $size, $length and $titles.
video_of()
{
  video=$work/out/$1.mp4
  shift
  "$tool" "$@" "$video" > "$work/log" 2>&1 || { cat "$work/log"; return 1; }
  size=$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0 "$video")
  length=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$video")
  # As above: the start time is field 4, the title the 7th and after.
  titles=$(ffprobe -v error -show_chapters -of csv=p=0 "$video" | cut -d , -f 4,7- | awk '
    { t = $0; sub(/^[^,]*,/, "", t); if (NR > 1) printf "|"; printf "%.1f %s", $1 + 0, t }')
}

# is DESCRIPTION EXPECTED GOT
is()
{
  if [ "$2" = "$3" ]; then result "$1" 0; else result "$1 (expected '$2', got '$3')" 1; fi
}

# lasts DESCRIPTION SECONDS: $length, to a tenth or so.
lasts()
{
  if awk -v l="$length" -v s="$2" 'BEGIN { exit !(l >= s - 0.15 && l <= s + 0.15) }'; then
    result "$1, $2 s" 0
  else
    result "$1, $2 s (got '$length')" 1
  fi
}

# refuses DESCRIPTION TEXT ARGUMENT...: it fails, saying TEXT.
refuses()
{
  description=$1
  text=$2
  shift 2
  if "$tool" "$@" "$work/out/no.mp4" > "$work/log" 2>&1; then
    result "$description" 1
  elif grep -qF -- "$text" "$work/log"; then
    result "$description" 0
  else
    result "$description (it said: $(cat "$work/log"))" 1
  fi
}

# The end and the crop: X's screen, white in its middle, then the text
# console once the test has stopped X.
frames shown 10 "0.000 800x600 green" "1.000 800x600 red" "3.000 800x600 red" "4.000 720x400 blue" "6.000 720x400 blue"
printf '%s\n' "0.000 the board" "2.000 a move" "4.000 the end" > "$work/shown/chapters.txt"
video_of end --end "== the end" "$work/shown" || true
lasts "--end \"== the end\" stops there" 4.0
is "and its chapters are the ones before" "0.0 the board|2.0 a move" "$titles"
is "the frames are all kept" 5 "$(wc -l < "$work/shown/frames.txt")"
video_of end-title --end "the end" --crop 448x480 "$work/shown" || true
lasts "--end \"the end\", without the ==, is the same" 4.0
is "--crop 448x480 is the video's size" "448,480" "$size"
video_of no-end --end "nowhere" "$work/shown" || true
lasts "--end with a text no section has: the whole recording" 8.0
if grep -q 'no section "nowhere"' "$work/log"; then said=0; else said=1; fi
result "and it says so" "$said"

# Where the crop is: a white square, 100 pixels wide, on red.
mkdir -p "$work/square"
ffmpeg -hide_banner -loglevel error -f lavfi -i "color=red:size=800x600:rate=1" \
  -vf "drawbox=x=350:y=250:w=100:h=100:color=white:t=fill" -frames:v 1 "$work/square/frame-000001.png"
echo "0.000 frame-000001.png" > "$work/square/frames.txt"
video_of middle --crop 100x100 "$work/square" || true
is "--crop takes the middle of the screen" "white white" \
  "$(colour_at "$work/out/middle.mp4" 0 6 6) $(colour_at "$work/out/middle.mp4" 0 92 92)"
video_of corner --crop 100x100+300+200 "$work/square" || true
is "--crop WIDTHxHEIGHT+X+Y takes it from there" "red white" \
  "$(colour_at "$work/out/corner.mp4" 0 6 6) $(colour_at "$work/out/corner.mp4" 0 92 92)"
refuses "a crop larger than the screen is refused" "doesn't fit in the recording, 800x600" --crop 900x100 "$work/square"
refuses "and one out of its edge" "doesn't fit" --crop 100x100+750+0 "$work/square"
refuses "and an odd size" "even numbers" --crop 101x100 "$work/square"
refuses "and what isn't a size" "--crop is WIDTHxHEIGHT" --crop wide "$work/square"

# Several machines. All three turn from red to blue at the same moment,
# 14 s on the host's clock, but their recordings began at 10, 10.5 and
# 11: in the video, which begins with the last, that's 3 s in.
frames a 10.0 "0.000 720x400 green" "0.500 720x400 red" "4.000 720x400 blue" "7.000 720x400 blue"
frames b 10.5 "0.000 720x400 red" "3.500 720x400 blue" "7.000 720x400 blue"
frames c 11.0 "0.000 720x400 red" "3.000 720x400 blue" "5.000 720x400 blue"
printf '%s\n' "0.000 meet" "0.200 the table" "3.000 a move" "6.000 the end" > "$work/a/chapters.txt"
printf '%s\n' "0.000 the table" "5.500 the end" > "$work/b/chapters.txt"
printf '%s\n' "0.000 the table" "5.000 the end" > "$work/c/chapters.txt"
video_of two "$work/a" "$work/b" || true
is "two machines, side by side" "1456,408" "$size"
video_of three --end "== the end" "$work/a" "$work/b" "$work/c" || true
is "three machines, on two rows" "1456,816" "$size"
lasts "from when the last recording began to when the first one ends" 5.0
is "with the first one's chapters, on that clock" "0.0 the table|2.0 a move" "$titles"
before="" after=""
for at in "360 200" "1088 200" "360 608" "1088 608"; do
  # shellcheck disable=SC2086 # X and Y
  before="$before $(colour_at "$work/out/three.mp4" 2.8 $at)"
  # shellcheck disable=SC2086
  after="$after $(colour_at "$work/out/three.mp4" 3.2 $at)"
done
is "in step: all three red just before the moment they changed" " red red red black" "$before"
is "and blue just after it" " blue blue blue black" "$after"
frames late 30 "0.000 720x400 red" "1.000 720x400 red"
refuses "recordings that don't overlap are refused" "weren't made together" "$work/a" "$work/late"

# A recording of the boot: the sections the guest prints together at
# its end come in one lot, or in two a second apart. Either way the
# boot is "boot", and the first section that lasts comes next.
frames boot 10 "0.000 720x400 black" "20.000 720x400 black"
printf '%s\n' "9.000 machine" "10.000 test/video.sh" "10.000 the console" "15.000 the program" > "$work/boot/chapters.txt"
video_of boot-two "$work/boot" || true
is "the boot is a chapter, with \"machine\" a second before the rest" "0.0 boot|10.0 the console|15.0 the program" "$titles"
printf '%s\n' "10.000 machine" "10.000 test/video.sh" "10.000 the console" "15.000 the program" > "$work/boot/chapters.txt"
video_of boot-one "$work/boot" || true
is "and the same chapters with all of them at once" "0.0 boot|10.0 the console|15.0 the program" "$titles"
printf '%s\n' "9.000 machine" "12.000 tce-load -i foo" "12.500 test/run.sh" > "$work/boot/chapters.txt"
video_of boot-load "$work/boot" || true
is "a section that lasts, \"machine\" too, keeps its chapter" "0.0 boot|9.0 machine|12.0 tce-load -i foo|12.5 test/run.sh" "$titles"

exit "$status"
