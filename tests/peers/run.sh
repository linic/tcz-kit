#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Tests "make qemu-test-peers" (bin/tcz-qemu-peers, tcz-qemu's
# NETWORK=peers, guest/tcz-peers.sh) on the example package: several
# Tiny Core guests on one virtual network, each running
# tests/peers/peers.sh, which sends a UDP datagram to each other
# guest. Twice:
#
#   - 3 guests with ipv6-netfilter-KERNEL in TEST_DEPS: guest/run.sh
#     gives each 10.0.50.N and fd50::N, each pings the others at both,
#     and the datagrams go over IPv4 and IPv6;
#   - 2 guests without it, recorded (make qemu-video-peers): IPv4
#     only, and the test says so; one video has both screens.
#
# Checks that every guest passed, each one's output is in
# build/qemu-peers/peer-N/, and each heard every other one.
#
# Needs what the example needs (QEMU, the mirror for Tiny Core); the
# IPv6 module's extension comes from the mirror the first time.
# "make check" runs it.
#
# usage: tests/peers/run.sh
##################################################################

set -eu
PROG='peers test'
here=$(cd "$(dirname "$0")" && pwd)
KIT_DIR=$(cd "$here/../.." && pwd)
# shellcheck source=SCRIPTDIR/../../lib/common.sh
. "$KIT_DIR/lib/common.sh"

example=$KIT_DIR/examples/hello
out=$example/build/qemu-peers
log=$(mktemp)
trap 'rm -f "$log"' EXIT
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

# heard COUNT FAMILY: in each guest's output, "heard guest M over
# IPvFAMILY" for every other guest M. (Called by check.)
# shellcheck disable=SC2317
heard()
{
  missing=0
  n=1
  while [ "$n" -le "$1" ]; do
    m=1
    while [ "$m" -le "$1" ]; do
      if [ "$m" -ne "$n" ] && ! grep -qx "ok: guest $n heard guest $m over IPv$2" "$out/peer-$n/output.txt"; then
        missing=$((missing + 1))
      fi
      m=$((m + 1))
    done
    n=$((n + 1))
  done
  [ "$missing" -eq 0 ]
}

# check DESCRIPTION COMMAND...: a result from COMMAND's status.
check()
{
  description=$1
  shift
  if "$@"; then
    result "$description" 0
  else
    result "$description" 1
  fi
}

# 3 guests, IPv4 and IPv6. make expands $(TC_KERNEL_RELEASE).
# shellcheck disable=SC2016
if make -C "$example" --no-print-directory qemu-test-peers QEMU_PEERS=3 \
  PEERS_TEST_SCRIPT="$here/peers.sh" TEST_DEPS='ipv6-netfilter-$(TC_KERNEL_RELEASE)' > "$log" 2>&1; then
  result "make qemu-test-peers QEMU_PEERS=3 with ipv6-netfilter passes" 0
else
  result "make qemu-test-peers QEMU_PEERS=3 with ipv6-netfilter passes" 1
  tail -n 40 "$log"
fi
for n in 1 2 3; do
  if grep -qx 'exit status: 0' "$out/peer-$n/output.txt" 2> /dev/null; then
    result "guest $n of 3 passed (build/qemu-peers/peer-$n/output.txt)" 0
  else
    result "guest $n of 3 passed (build/qemu-peers/peer-$n/output.txt)" 1
  fi
done
check "each of 3 guests heard the 2 others over IPv4" heard 3 4
check "and over IPv6 (fd50::N)" heard 3 6

# 2 guests, no IPv6 module: IPv4 only. Recorded, up to the last section.
if make -C "$example" --no-print-directory qemu-video-peers QEMU_PEERS=2 \
  PEERS_TEST_SCRIPT="$here/peers.sh" QEMU_RECORD_START="== test/" QEMU_VIDEO_END="== heard" > "$log" 2>&1; then
  result "make qemu-video-peers QEMU_PEERS=2 without IPv6 passes" 0
else
  result "make qemu-video-peers QEMU_PEERS=2 without IPv6 passes" 1
  tail -n 40 "$log"
fi
check "the 2 guests heard each other over IPv4" heard 2 4
if grep -q '^IPv4 only' "$out/peer-1/output.txt" 2> /dev/null && [ ! -d "$out/peer-3" ]; then
  result "and said IPv4 only; no third guest's directory left over" 0
else
  result "and said IPv4 only; no third guest's directory left over" 1
fi
if command -v ffprobe > /dev/null 2>&1; then
  video=$example/build/qemu-peers-video.mp4
  # Two text consoles, 720x400, each with 4 black pixels around it.
  size=$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0 "$video" 2> /dev/null || true)
  check "one video has both screens side by side, 1456x408 (got '$size')" [ "$size" = "1456,408" ]
  titles=$(ffprobe -v error -show_entries chapter_tags=title -of csv=p=0 "$video" 2> /dev/null | tr '\n' ' ')
  check "with the first guest's chapters, up to QEMU_VIDEO_END's (got '$titles')" [ "$titles" = "test/peers.sh sending " ]
else
  say "no ffprobe: the video isn't checked."
fi

exit "$status"
