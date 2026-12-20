#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Shell functions for a package's test that runs on several machines
# at once, "make qemu-test-peers": each guest runs the same test
# script on one emulated Ethernet, and the script says what each one
# does by its number. qemu-disk puts this file at
# /mnt/sda/tcz-peers.sh; the test sources it:
#
#   # shellcheck source=/dev/null
#   . /mnt/sda/tcz-peers.sh
#   echo "I'm $(tcz_peer_ipv4 "$TCZ_PEER"), guest $TCZ_PEER of $TCZ_PEERS"
#   foo --listen 7000 > /tmp/foo.log 2>&1 &
#   tcz_peers_wait listening || exit 1   # every guest's foo is up
#   foo --send "$(tcz_peer_ipv4 2)" 7000 ...
#   tcz_peers_wait done                  # nobody powers off too soon
#
# TCZ_PEER (this guest, from 1) and TCZ_PEERS (how many) are in the
# test's environment (guest/run.sh exports them; empty in the other
# tests). Guest N is 10.0.50.N/24 on eth0, and fd50::N/64 once the
# kernel has IPv6: guest/run.sh adds it when the ipv6 module loads
# (ipv6-netfilter-KERNEL.tcz in TEST_DEPS), and sets TCZ_PEERS_IPV6 to
# yes then (empty otherwise). run.sh has already waited
# for every guest and pinged each, so the network is up when the
# test starts.
#
# The waits go through tcz-qemu on this host, on the same port as the
# key requests (guest/tcz-keys.sh, which this sources): each guest's
# tcz-qemu notes that it's at NAME, in a directory they share, and
# answers once all are. A guest whose test ended (passed or failed)
# without reaching NAME makes the others' wait fail at once rather
# than at the timeout.
#
# Each function prints what it did, indented, and returns 0 when it
# worked. Busybox ash.
##################################################################

# shellcheck source=/dev/null
. /mnt/sda/tcz-keys.sh

TCZ_PEER=${TCZ_PEER:-}
TCZ_PEERS=${TCZ_PEERS:-}
TCZ_PEERS_IPV6=${TCZ_PEERS_IPV6:-}

# tcz_peer_ipv4 N: guest N's IPv4 address, 10.0.50.N.
tcz_peer_ipv4()
{
  echo "10.0.50.$1"
}

# tcz_peer_ipv6 N: guest N's IPv6 address, fd50::N (N in hexadecimal,
# as an address writes it; the same as decimal up to 9).
tcz_peer_ipv6()
{
  printf 'fd50::%x\n' "$1"
}

# tcz_peers_wait NAME [SECONDS]: wait until every guest has called
# tcz_peers_wait NAME (letters, digits, ".", "_", "-"), up to SECONDS
# (1200 by default; a slow guest's whole boot can be in between, and
# the test's own timeout stops it anyway).
tcz_peers_wait()
{
  if [ -z "$TCZ_PEER" ]; then
    echo "  (tcz_peers_wait: this test isn't one of several guests: make qemu-test-peers)"
    return 1
  fi
  tcz_keys_request "peers-wait $1" "${2:-1200}" || return 1
  echo "  (all $TCZ_PEERS guests at '$1')"
}
