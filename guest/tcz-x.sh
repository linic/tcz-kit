#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Shell functions for a package's test whose program shows a GUI, on
# Xvesa, Tiny Core's default X server: start it, take screenshots
# where the host gets them back, wait for a picture. qemu-disk puts
# this file at /mnt/sda/tcz-x.sh; the package's test/run.sh sources
# it:
#
#   # shellcheck source=/dev/null
#   . /mnt/sda/tcz-x.sh
#   tcz_start_xvesa 800x600x16 || exit 1
#   foo &
#   tcz_wait_for_picture foo-started 120 || failures=$((failures + 1))
#   ...
#   tcz_screenshot foo-later
#   tcz_stop_xvesa
#
# The screenshots go to $TCZ_ARTIFACTS (/mnt/sda/artifacts), and
# after the test, tcz-qemu copies them to build/qemu-artifacts/ on the
# host: NAME.png, as the emulated machine drew it. So does Xvesa's log
# (xvesa.log).
#
# Needs Xvesa in TEST_DEPS (config.mk). Its tree brings imlib2-bin,
# through Xprogs: imlib2_grab takes the screenshots, as Tiny Core's
# own screenshot.sh does.
#
# Telling a picture from an empty screen: tcz_start_xvesa gives the
# screen a black background (-br; Xvesa's own is X's grey weave,
# which squeezes into PNG no better than a window does) and keeps a
# screenshot of it, empty. A screenshot that differs from that one
# shows something was drawn; two that differ from each other show
# that it moves. Look at the pictures for the rest.
#
# Each function prints what it did, indented, and returns 0 when it
# worked. Its own variables start with tcz_, so it doesn't change the
# test's. Busybox ash.
##################################################################

TCZ_ARTIFACTS=${TCZ_ARTIFACTS:-/tmp/tcz-artifacts}
mkdir -p "$TCZ_ARTIFACTS" 2> /dev/null

# tcz_start_xvesa [SCREEN [OPTION...]]: Xvesa on display :0, black,
# WIDTHxHEIGHTxDEPTH (640x480x16 if not given; the ThinkPad 560Z's
# screen is 800x600, and a bigger one is more to draw on an emulated
# CPU), with Xvesa's OPTIONs if any. Waits up to 30 s for its socket,
# exports DISPLAY=:0, and keeps a screenshot of the empty screen for
# tcz_wait_for_picture.
tcz_start_xvesa()
{
  tcz_screen=${1:-640x480x16}
  [ $# -eq 0 ] || shift
  if ! command -v Xvesa > /dev/null 2>&1; then
    echo "  (Xvesa isn't loaded: add it to TEST_DEPS in config.mk)"
    return 1
  fi
  Xvesa :0 -screen "$tcz_screen" -br -nolisten tcp "$@" > "$TCZ_ARTIFACTS/xvesa.log" 2>&1 &
  tcz_waited=0
  while [ ! -S /tmp/.X11-unix/X0 ] && [ "$tcz_waited" -lt 30 ]; do
    sleep 1
    tcz_waited=$((tcz_waited + 1))
  done
  if [ ! -S /tmp/.X11-unix/X0 ]; then
    echo "  (no X server after $tcz_waited s; xvesa.log ends with:)"
    tail -n 10 "$TCZ_ARTIFACTS/xvesa.log" | sed 's/^/    /'
    return 1
  fi
  DISPLAY=:0
  export DISPLAY
  sleep 1
  rm -f /tmp/tcz-x-empty.png
  imlib2_grab /tmp/tcz-x-empty.png > /dev/null 2>&1
  echo "  (Xvesa :0, $tcz_screen, up after $tcz_waited s)"
}

# tcz_stop_xvesa: stop the X server, and so the programs on it.
tcz_stop_xvesa()
{
  sudo pkill Xvesa 2> /dev/null
  echo "  (Xvesa stopped)"
}

# tcz_grab NAME: imlib2_grab into $TCZ_ARTIFACTS/NAME.png, synced to
# the disk: if the test hangs later and tcz-qemu stops the machine,
# the screenshot is still there. Prints only what went wrong.
tcz_grab()
{
  if ! command -v imlib2_grab > /dev/null 2>&1; then
    echo "  (imlib2_grab isn't loaded: add imlib2-bin, or Xvesa, to TEST_DEPS)"
    return 1
  fi
  if ! imlib2_grab "$TCZ_ARTIFACTS/$1.png" > /dev/null 2>&1; then
    echo "  (imlib2_grab couldn't take $1.png: is the X server up? DISPLAY=${DISPLAY:-})"
    return 1
  fi
  sync
}

# tcz_screenshot NAME: a screenshot, $TCZ_ARTIFACTS/NAME.png.
tcz_screenshot()
{
  tcz_grab "$1" || return 1
  echo "  ($1.png: $(wc -c < "$TCZ_ARTIFACTS/$1.png") bytes)"
}

# tcz_wait_for_picture NAME SECONDS [BYTES]: screenshots into NAME.png,
# 5 s apart, until one differs from the empty screen (tcz_start_xvesa
# took it) and is over BYTES (0 if not given; 10000 if Xvesa wasn't
# started by tcz_start_xvesa, which leaves only the size to go by).
# Gives up after SECONDS. Waiting this way, rather than with a fixed
# sleep, holds when the machine is slower than expected. A window
# that differs may not be finished: for the picture to keep, take
# another screenshot a few seconds later.
tcz_wait_for_picture()
{
  if [ -f /tmp/tcz-x-empty.png ]; then
    tcz_least=${3:-0}
  else
    tcz_least=${3:-10000}
  fi
  tcz_waited=0
  while :; do
    tcz_grab "$1" || return 1
    tcz_size=$(wc -c < "$TCZ_ARTIFACTS/$1.png")
    if [ "$tcz_size" -gt "$tcz_least" ] \
      && ! cmp -s "$TCZ_ARTIFACTS/$1.png" /tmp/tcz-x-empty.png; then
      break
    fi
    if [ "$tcz_waited" -ge "$2" ]; then
      echo "  ($1.png: $tcz_size bytes after $tcz_waited s: no picture)"
      return 1
    fi
    sleep 5
    tcz_waited=$((tcz_waited + 5))
  done
  echo "  ($1.png: $tcz_size bytes, after about $tcz_waited s)"
}

# tcz_wait_until_still NAME SECONDS: screenshots into NAME.png, 5 s
# apart, until two in a row are the same picture and it isn't the
# empty screen, at most SECONDS. For a screen that draws itself in
# steps: a briefing typed out letter by letter, a fade, a window
# filled in part by part. tcz_wait_for_picture returns at the first
# change, which can be the first letters, and a key pressed then may
# only finish the typing (vanilla-conquer-tcz's briefing, whose OK
# button comes last). A screen that keeps moving (an animation) is
# never still: wait for a picture there, and look at it.
tcz_wait_until_still()
{
  tcz_waited=0
  tcz_grab "$1" || return 1
  while [ "$tcz_waited" -lt "$2" ]; do
    cp "$TCZ_ARTIFACTS/$1.png" /tmp/tcz-x-before.png
    sleep 5
    tcz_waited=$((tcz_waited + 5))
    tcz_grab "$1" || return 1
    if cmp -s /tmp/tcz-x-before.png "$TCZ_ARTIFACTS/$1.png" \
      && ! cmp -s "$TCZ_ARTIFACTS/$1.png" /tmp/tcz-x-empty.png; then
      echo "  ($1.png: still after about $tcz_waited s)"
      return 0
    fi
  done
  echo "  ($1.png: still changing, or empty, after $tcz_waited s)"
  return 1
}

# tcz_screenshots_differ A B: A.png and B.png aren't the same picture,
# so something moved or changed in between.
tcz_screenshots_differ()
{
  ! cmp -s "$TCZ_ARTIFACTS/$1.png" "$TCZ_ARTIFACTS/$2.png"
}
