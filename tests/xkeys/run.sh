#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Tests test-tools/xkeys.c on this machine, on Xvfb: xevents.c (next
# to this file) opens a window and prints the events it gets, and the
# test checks what xkeys sent: keys and their modifiers, text: with
# the characters that need Shift, a character the keyboard hasn't,
# clicks with their button and modifiers, a drag (down:, move:, up:)
# and the buttons held in each event's state, QEMU's key names from
# lib/keys.tsv, and what it refuses.
#
# Not Xvesa: that one runs only in Tiny Core, and its keymap is
# kdrive's own (the US layout too). tests/xvesa/ runs xkeys there, in
# QEMU.
#
# Needs gcc, Xlib's headers and Xvfb (on Debian or Ubuntu: sudo
# apt-get install gcc libx11-dev xvfb): without them it says it's
# skipped and succeeds. "make check" runs it.
#
# usage: tests/xkeys/run.sh
##################################################################

set -eu
PROG='xkeys test'
here=$(cd "$(dirname "$0")" && pwd)
KIT_DIR=$(cd "$here/../.." && pwd)
# shellcheck source=SCRIPTDIR/../../lib/common.sh
. "$KIT_DIR/lib/common.sh"

for tool in gcc Xvfb; do
  if ! command -v "$tool" > /dev/null 2>&1; then
    say "skipped: no $tool (sudo apt-get install gcc libx11-dev xvfb)."
    exit 0
  fi
done

work=$(mktemp -d)
xvfb_pid=""
events_pid=""
# shellcheck disable=SC2317 # run by the EXIT trap
cleanup()
{
    for pid in $events_pid $xvfb_pid; do
        kill "$pid" 2> /dev/null
    done
    rm -rf "$work"
}
trap cleanup EXIT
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

if ! gcc -O2 -Wall -o "$work/xkeys" "$KIT_DIR/test-tools/xkeys.c" -lX11 2> "$work/cc.log" \
  || ! gcc -O2 -Wall -o "$work/xevents" "$here/xevents.c" -lX11 2>> "$work/cc.log"; then
  if grep -q 'X11/Xlib.h' "$work/cc.log"; then
    say "skipped: no Xlib headers (sudo apt-get install libx11-dev)."
    exit 0
  fi
  cat "$work/cc.log"
  die "xkeys.c or xevents.c doesn't compile."
fi
if [ -s "$work/cc.log" ]; then
  result "xkeys.c compiles without a warning (gcc -Wall)" 1
  cat "$work/cc.log"
else
  result "xkeys.c compiles without a warning (gcc -Wall)" 0
fi

# A display number nobody uses.
number=90
while [ -e "/tmp/.X11-unix/X$number" ] || [ -e "/tmp/.X$number-lock" ]; do
  number=$((number + 1))
  [ "$number" -lt 200 ] || die "no free display number between 90 and 199."
done
Xvfb ":$number" -screen 0 640x480x24 -nolisten tcp > "$work/xvfb.log" 2>&1 &
xvfb_pid=$!
waited=0
while [ ! -S "/tmp/.X11-unix/X$number" ] && [ "$waited" -lt 20 ]; do
  sleep 1
  waited=$((waited + 1))
done
[ -S "/tmp/.X11-unix/X$number" ] || { cat "$work/xvfb.log"; die "Xvfb didn't start."; }
DISPLAY=:$number
export DISPLAY

"$work/xevents" xkeys-test > "$work/events" 2>&1 &
events_pid=$!
waited=0
while ! grep -q '^ready$' "$work/events" 2> /dev/null && [ "$waited" -lt 20 ]; do
  sleep 1
  waited=$((waited + 1))
done

# run NAME ACTION...: xkeys with no pauses; NAME.events is what the
# window got (motions dropped unless NAME ends in -motion), NAME.status
# xkeys's exit status, NAME.err what it printed on stderr.
run()
{
  name=$1
  shift
  before=$(wc -l < "$work/events")
  set +e
  "$work/xkeys" -d 0 -c 0 xkeys-test "$@" > "$work/$name.out" 2> "$work/$name.err"
  echo $? > "$work/$name.status"
  set -e
  sleep 1
  case $name in
    *-motion) tail -n +"$((before + 1))" "$work/events" > "$work/$name.events" ;;
    *) tail -n +"$((before + 1))" "$work/events" | grep -v '^motion' > "$work/$name.events" || true ;;
  esac
}

# expect NAME DESCRIPTION LINE...: NAME.events is exactly these lines.
expect()
{
  name=$1
  description=$2
  shift 2
  printf '%s\n' "$@" > "$work/$name.expected"
  if cmp -s "$work/$name.expected" "$work/$name.events"; then
    result "$description" 0
  else
    result "$description" 1
    echo "  expected:"
    sed 's/^/    /' "$work/$name.expected"
    echo "  got:"
    sed 's/^/    /' "$work/$name.events"
  fi
}

# Keys, as before: a held key, a modifier, a keysym that takes Shift.
# A modifier's own key is pressed first (its line: no text, state 0).
run keys a:100 Control+d greater
expect keys "keys, Control+d and greater (Shift by itself), as before" \
  "key a a 0" "key - Control_L 0" "key ^D d 4" "key - Shift_L 0" "key > greater 1"

# text: every character a key; the ones on the shifted level get Shift.
run text "text:Hi, a+b: |~/ok" Return
expect text "text: types each character, Shift where it's needed, + and : included" \
  "key - Shift_L 0" "key H H 1" "key i i 0" "key , comma 0" "key _ space 0" "key a a 0" \
  "key - Shift_L 0" "key + plus 1" "key b b 0" "key - Shift_L 0" "key : colon 1" \
  "key _ space 0" "key - Shift_L 0" "key | bar 1" "key - Shift_L 0" "key ~ asciitilde 1" \
  "key / slash 0" "key o o 0" "key k k 0" "key ^M Return 0"
if [ "$(cat "$work/text.status")" -eq 0 ]; then
  result "and exits with 0" 0
else
  result "and exits with 0" 1
fi

# A character Xvfb's US keyboard has no key for: skipped, said, status 1.
run missing "text:aéb"
expect missing "text: skips a character the keyboard hasn't (é on a US keymap)" \
  "key a a 0" "key b b 0"
if [ "$(cat "$work/missing.status")" -eq 1 ] && grep -q 'é' "$work/missing.err"; then
  result "says which one, and exits with 1" 0
else
  result "says which one, and exits with 1" 1
  cat "$work/missing.err"
fi

# Clicks: button 1 by default, another, with a modifier. A release's
# state has the button that was down.
run click click:10,20 click:30,40:3 Control+click:5,6
expect click "click: presses and releases at X, Y, button 1, 3, and with Control" \
  "press 1 10 20 0" "release 1 10 20 100" \
  "press 3 30 40 0" "release 3 30 40 400" \
  "key - Control_L 0" "press 1 5 6 4" "release 1 5 6 104"

# A drag: the motion between down: and up: has button 1 in its state.
run drag-motion down:1,2 move:50,60 up:50,60
if grep -qx 'press 1 1 2 0' "$work/drag-motion.events" \
  && grep -qx 'motion 50 60 100' "$work/drag-motion.events" \
  && grep -qx 'release 1 50 60 100' "$work/drag-motion.events" \
  && [ "$(grep -c '^press\|^release' "$work/drag-motion.events")" -eq 2 ]; then
  result "a drag: down:, move: with the button held, up:" 0
else
  result "a drag: down:, move: with the button held, up:" 1
  cat "$work/drag-motion.events"
fi

# move: puts the pointer there; the window gets a motion event.
run move-motion move:70,80
if grep -qx 'motion 70 80 0' "$work/move-motion.events"; then
  result "move: sends a motion event at X, Y" 0
else
  result "move: sends a motion event at X, Y" 1
  cat "$work/move-motion.events"
fi

# QEMU's names, from the table tcz_keys reads (lib/keys.tsv): ret,
# esc, spc; a QEMU modifier joined with '-'. "up" alone is the arrow.
TCZ_KEYS_TABLE=$KIT_DIR/lib/keys.tsv
export TCZ_KEYS_TABLE
run qemu ret esc spc ctrl-d shift-tab up
expect qemu "QEMU's names (ret, esc, spc, ctrl-d, shift-tab, up) through lib/keys.tsv" \
  "key ^M Return 0" "key ^[ Escape 0" "key _ space 0" "key - Control_L 0" "key ^D d 4" \
  "key - Shift_L 0" "key - ISO_Left_Tab 1" "key - Up 0"
if [ "$(cat "$work/qemu.status")" -eq 0 ]; then
  result "and exits with 0" 0
else
  result "and exits with 0" 1
  cat "$work/qemu.err"
fi

# A name in neither: refused, as before.
run unknown retrun
if [ "$(cat "$work/unknown.status")" -eq 1 ] && [ ! -s "$work/unknown.events" ]; then
  result "refuses retrun (neither X's nor QEMU's)" 0
else
  result "refuses retrun (neither X's nor QEMU's)" 1
fi

# What it refuses: exit status 1, nothing sent.
for bad in click:10 click:1,2:9 move:1,2:1 click:a,b; do
  run bad "$bad"
  if [ "$(cat "$work/bad.status")" -eq 1 ] && [ ! -s "$work/bad.events" ]; then
    result "refuses $bad" 0
  else
    result "refuses $bad" 1
  fi
done

exit "$status"
