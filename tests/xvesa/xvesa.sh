#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Runs INSIDE Tiny Core, as the example's TEST_SCRIPT, for
# tests/xvesa/run.sh: xkeys on Xvesa. xevents (tests/xkeys/xevents.c)
# opens a window and prints the events it gets; xkeys sends it keys,
# text, clicks, a drag and a move, the same actions as tests/xkeys on
# Xvfb, and each check compares what the window got. Both programs
# come in TEST_FILES, compiled in Tiny Core's image. Prints "ok: " or
# "FAILED: " lines, the events of each run in the artifacts
# (xvesa-NAME.events), and exits with 1 if any check failed.
##################################################################

failures=0
here=$(pwd)
# shellcheck source=/dev/null
. /mnt/sda/tcz-x.sh

result()
{
  if [ "$2" -eq 0 ]; then
    echo "ok: $1"
  else
    echo "FAILED: $1"
    failures=$((failures + 1))
  fi
}

tcz_start_xvesa 640x480x16 || { echo "FAILED: Xvesa didn't start"; exit 1; }
events=/tmp/xvesa-events
"$here/xevents" xkeys-test > "$events" 2>&1 &
waited=0
while ! grep -q '^ready$' "$events" 2> /dev/null && [ "$waited" -lt 30 ]; do
  sleep 1
  waited=$((waited + 1))
done
grep -q '^ready$' "$events" || { echo "FAILED: xevents's window"; cat "$events"; exit 1; }

# run NAME ACTION...: xkeys with short pauses; xvesa-NAME.events is
# what the window got after it (motions dropped unless NAME ends in
# -motion), NAME's status in run_status.
run()
{
  name=$1
  shift
  before=$(wc -l < "$events")
  "$here/xkeys" -d 0 -c 0 xkeys-test "$@" > /tmp/xkeys.out 2>&1
  run_status=$?
  sleep 2
  case $name in
    *-motion) tail -n +"$((before + 1))" "$events" > "$TCZ_ARTIFACTS/xvesa-$name.events" ;;
    *) tail -n +"$((before + 1))" "$events" | grep -v '^motion' > "$TCZ_ARTIFACTS/xvesa-$name.events" ;;
  esac
  [ ! -s /tmp/xkeys.out ] || sed 's/^/  xkeys: /' /tmp/xkeys.out
}

# expect NAME DESCRIPTION LINE...: xvesa-NAME.events is these lines.
expect()
{
  name=$1
  description=$2
  shift 2
  printf '%s\n' "$@" > /tmp/expected
  if cmp -s /tmp/expected "$TCZ_ARTIFACTS/xvesa-$name.events"; then
    result "$description" 0
  else
    result "$description" 1
    echo "  expected:"
    sed 's/^/    /' /tmp/expected
    echo "  got:"
    sed 's/^/    /' "$TCZ_ARTIFACTS/xvesa-$name.events"
  fi
}

run keys a:100 Control+d greater
expect keys "Xvesa: keys, Control+d and greater (Shift by itself)" \
  "key a a 0" "key - Control_L 0" "key ^D d 4" "key - Shift_L 0" "key > greater 1"

run text "text:Hi, a+b: |~/ok" Return
expect text "Xvesa: text: each character, Shift where it's needed" \
  "key - Shift_L 0" "key H H 1" "key i i 0" "key , comma 0" "key _ space 0" "key a a 0" \
  "key - Shift_L 0" "key + plus 1" "key b b 0" "key - Shift_L 0" "key : colon 1" \
  "key _ space 0" "key - Shift_L 0" "key | bar 1" "key - Shift_L 0" "key ~ asciitilde 1" \
  "key / slash 0" "key o o 0" "key k k 0" "key ^M Return 0"

# QEMU's names, through the table on the test disk (TCZ_KEYS_TABLE,
# set by guest/run.sh). Shift+Tab is ISO_Left_Tab, as on Xvfb.
run qemu ret esc ctrl-d
expect qemu "Xvesa: QEMU's names (ret, esc, ctrl-d) through keys.tsv" \
  "key ^M Return 0" "key ^[ Escape 0" "key - Control_L 0" "key ^D d 4"

run click click:10,20 click:30,40:3 Control+click:5,6
expect click "Xvesa: click: at X, Y, button 1, 3, and with Control" \
  "press 1 10 20 0" "release 1 10 20 100" \
  "press 3 30 40 0" "release 3 30 40 400" \
  "key - Control_L 0" "press 1 5 6 4" "release 1 5 6 104"

# The drag, every event kept: the motions too, xkeys's and the
# server's own (the pointer warped).
run drag-motion down:1,2 move:50,60 move:120,70 up:120,70
f=$TCZ_ARTIFACTS/xvesa-drag-motion.events
if grep -qx 'press 1 1 2 0' "$f" \
  && grep -qx 'motion 50 60 100' "$f" \
  && grep -qx 'motion 120 70 100' "$f" \
  && grep -qx 'release 1 120 70 100' "$f" \
  && [ "$(grep -c '^press\|^release' "$f")" -eq 2 ] \
  && [ "$run_status" -eq 0 ]; then
  result "Xvesa: a drag: down:, two move:s with button 1 held, up:" 0
else
  result "Xvesa: a drag: down:, two move:s with button 1 held, up: (status $run_status)" 1
  sed 's/^/    /' "$f"
fi
# A drag with button 3, which 1991's barn designer reads too.
run drag3-motion down:20,30:3 move:90,40 up:90,40:3
f=$TCZ_ARTIFACTS/xvesa-drag3-motion.events
if grep -qx 'press 3 20 30 0' "$f" && grep -qx 'motion 90 40 400' "$f" \
  && grep -qx 'release 3 90 40 400' "$f"; then
  result "Xvesa: a drag with button 3: its mask (400) held in between" 0
else
  result "Xvesa: a drag with button 3" 1
  sed 's/^/    /' "$f"
fi

run move-motion move:70,80
if grep -qx 'motion 70 80 0' "$TCZ_ARTIFACTS/xvesa-move-motion.events"; then
  result "Xvesa: move: sends a motion event at X, Y" 0
else
  result "Xvesa: move: sends a motion event at X, Y" 1
  sed 's/^/    /' "$TCZ_ARTIFACTS/xvesa-move-motion.events"
fi

# tcz_wait_until_still: xevents's window is black on the black screen,
# so the screen is still the empty one and doesn't count; once Tiny
# Core's popup (Xprogs, in Xvesa's tree: a small FLTK window with a
# line of text) is up, it is a picture that stays still.
if tcz_wait_until_still xvesa-empty 10; then
  result "Xvesa: tcz_wait_until_still: the empty screen isn't a picture" 1
else
  result "Xvesa: tcz_wait_until_still: the empty screen isn't a picture" 0
fi
if command -v popup > /dev/null 2>&1; then
  popup "tcz_wait_until_still" > /dev/null 2>&1 &
  popup_pid=$!
  if tcz_wait_until_still xvesa-still 60; then
    result "Xvesa: tcz_wait_until_still: a window that stays still" 0
  else
    result "Xvesa: tcz_wait_until_still: a window that stays still" 1
  fi
  kill "$popup_pid" 2> /dev/null
else
  result "Xvesa: tcz_wait_until_still: popup (Xprogs) to draw a window" 1
fi

cp "$events" "$TCZ_ARTIFACTS/xvesa-all.events"
tcz_stop_xvesa
echo "$failures failed"
[ "$failures" -eq 0 ]
