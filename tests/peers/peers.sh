#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Runs INSIDE Tiny Core, on every guest of tests/peers/run.sh's
# "make qemu-test-peers": a UDP datagram from each guest to each
# other one, over IPv4, and over IPv6 when the guest has it, with
# busybox's nc. Each guest listens first, the guests meet
# (tcz_peers_wait), each sends, they meet again, then each checks what
# it heard: one line from every other guest. Prints "ok: " and
# "FAILED: " lines; exits with 1 if any failed.
##################################################################

# shellcheck source=/dev/null
. /mnt/sda/tcz-peers.sh
failures=0
port=7000

result()
{
  if [ "$2" -eq 0 ]; then
    echo "ok: $1"
  else
    echo "FAILED: $1"
    failures=$((failures + 1))
  fi
}

families=4
[ -z "$TCZ_PEERS_IPV6" ] || families="4 6"
for family in $families; do
  # One listener a family: busybox nc -u -l takes one sender's
  # datagrams, so one per other guest, on its own port.
  other=1
  while [ "$other" -le "$TCZ_PEERS" ]; do
    if [ "$other" -ne "$TCZ_PEER" ]; then
      nc -u -l -p "$((port + 10 * family + other))" > "/tmp/heard-$family-$other" 2>&1 &
    fi
    other=$((other + 1))
  done
done
tcz_peers_wait listening || exit 1

# Two sections, for the recording's chapters (tests/peers/run.sh); the
# serial log gets them within a second.
sleep 2
echo "== sending"
for family in $families; do
  other=1
  while [ "$other" -le "$TCZ_PEERS" ]; do
    if [ "$other" -ne "$TCZ_PEER" ]; then
      if [ "$family" = 4 ]; then
        address=$(tcz_peer_ipv4 "$other")
      else
        address=$(tcz_peer_ipv6 "$other")
      fi
      echo "hello from guest $TCZ_PEER over IPv$family" \
        | nc -u -w 1 "$address" "$((port + 10 * family + TCZ_PEER))"
    fi
    other=$((other + 1))
  done
done
tcz_peers_wait sent || exit 1
sleep 2
echo "== heard"

for family in $families; do
  other=1
  while [ "$other" -le "$TCZ_PEERS" ]; do
    if [ "$other" -ne "$TCZ_PEER" ]; then
      grep -qx "hello from guest $other over IPv$family" "/tmp/heard-$family-$other"
      result "guest $TCZ_PEER heard guest $other over IPv$family" $?
    fi
    other=$((other + 1))
  done
done
[ "$failures" -eq 0 ]
