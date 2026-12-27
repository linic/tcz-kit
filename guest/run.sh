#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Runs INSIDE Tiny Core as user tc: guest/bootlocal.sh starts it
# from the test disk that tcz.mk ("make qemu-test") puts together:
#
#   /mnt/sda/run.sh          this file
#   /mnt/sda/tcz-test.env    TCZ_NAME, TCZ_VERSION, TCZ_EXTENSIONS,
#                            TCZ_TEST_DEPS, TCZ_ALONE (the extension
#                            tested alone, qemu-test-alone; empty in
#                            the main test), TCZ_TEST_SCRIPT (the
#                            script to run in test/: run.sh, or
#                            TEST_SCRIPT's name), TCZ_LOAD (TEST_LOAD:
#                            no leaves the loading to the script)
#   /mnt/sda/extensions/     the package's .tcz files and every
#                            dependency, each with its .dep file,
#                            and the test's own (TEST_DEPS)
#   /mnt/sda/test/           the package's test directory; its
#                            run.sh is the package's own test, and
#                            TEST_SCRIPT is copied there
#   /mnt/sda/tcz-x.sh        shell functions for a test that shows a
#                            GUI: Xvesa, screenshots (guest/tcz-x.sh)
#   /mnt/sda/tcz-keys.sh     keys typed from outside, pictures of the
#                            screen (guest/tcz-keys.sh)
#   /mnt/sda/tcz-peers.sh    for a test on several guests: addresses,
#                            meeting points (guest/tcz-peers.sh)
#   /mnt/sda/keys.tsv        X's and QEMU's names for keys (xkeys
#                            reads it)
#   /mnt/sda/artifacts/      files the test leaves for you, as
#                            TCZ_ARTIFACTS: tcz-qemu copies them to
#                            the host (build/qemu-artifacts/)
#
# 1. Prints what machine this is: Tiny Core release, CPU, memory.
# 2. Loads each of the package's extensions with "tce-load -i",
#    the way a person loads an extension they downloaded. tce-load
#    finds the dependencies through the .dep files, in the same
#    directory, and runs each startup script. Then loads the
#    extensions only the test needs (TCZ_TEST_DEPS), the same way.
#    With TCZ_LOAD=no (make's TEST_LOAD=no), loads nothing: the
#    script does, in sight.
# 3. Checks that the ELF files of every loaded extension find the
#    shared libraries they need (fails for the package's own
#    extensions, warns for its dependencies). Not with TCZ_LOAD=no.
# 3b. On one of several guests (make qemu-test-peers, tcz_peer=N on
#    the kernel's command line): says its addresses, adds IPv6's
#    fd50::N if the ipv6 module loads, waits for every guest to get
#    there, and pings each other one (fails if one doesn't answer).
# 4. Runs the package's test/run.sh (or the script make's TEST_SCRIPT
#    named), with the TCZ_* variables in its environment. Its exit
#    status is the test's result.
#
# The disk belongs to root: tests write under /tmp or $HOME, and what
# you should see afterwards (screenshots, logs) in $TCZ_ARTIFACTS.
# Busybox ash: no bash features.
##################################################################

set -u
cd /mnt/sda || exit 1
# Written by tcz.mk on the host.
# shellcheck source=/dev/null
. ./tcz-test.env
TCZ_TEST_DEPS=${TCZ_TEST_DEPS:-}
TCZ_ALONE=${TCZ_ALONE:-}
TCZ_TEST_SCRIPT=${TCZ_TEST_SCRIPT:-run.sh}
TCZ_LOAD=${TCZ_LOAD:-yes}
TCZ_ARTIFACTS=/mnt/sda/artifacts
# One of several guests (tcz-qemu-peers): its number and how many, from
# the kernel's command line; empty otherwise.
TCZ_PEER=$(sed -n 's/.*tcz_peer=\([0-9][0-9]*\).*/\1/p' /proc/cmdline)
TCZ_PEERS=$(sed -n 's/.*tcz_peers=\([0-9][0-9]*\).*/\1/p' /proc/cmdline)
# Where xkeys finds X's names for QEMU's (lib/keys.tsv).
TCZ_KEYS_TABLE=/mnt/sda/keys.tsv
export TCZ_NAME TCZ_VERSION TCZ_EXTENSIONS TCZ_TEST_DEPS TCZ_ALONE TCZ_TEST_SCRIPT TCZ_LOAD TCZ_ARTIFACTS \
  TCZ_PEER TCZ_PEERS TCZ_KEYS_TABLE

echo "== machine"
# shellcheck source=/dev/null
(. /etc/os-release && echo "Tiny Core $VERSION_ID, kernel $(uname -r)")
grep -m 1 'model name' /proc/cpuinfo | sed 's/^model name[[:space:]]*: /CPU: /'
flags=" $(grep -m 1 '^flags' /proc/cpuinfo | cut -d : -f 2) "
printf 'CPU has:'
for flag in cmov mmx sse sse2; do
  case $flags in
    *" $flag "*) printf ' %s' "$flag" ;;
    *) printf ' -%s' "$flag" ;;
  esac
done
echo
free -m

if [ -n "$TCZ_ALONE" ]; then
  echo "== $TCZ_ALONE alone: only what its .dep brings is on this disk"
fi
# What step 2 loads: everything, or with TEST_LOAD=no nothing.
# The script then loads them itself, where a person can see it (typed
# on the console with tcz-keys.sh, say); they stay in
# /mnt/sda/extensions, and their names in TCZ_EXTENSIONS and
# TCZ_TEST_DEPS. The library check (3) is left out: it reads what's
# loaded, and nothing is yet.
load=$TCZ_EXTENSIONS
load_test_deps=$TCZ_TEST_DEPS
if [ "$TCZ_LOAD" = no ]; then
  echo "== nothing loaded (TEST_LOAD=no): $TCZ_EXTENSIONS${TCZ_TEST_DEPS:+ $TCZ_TEST_DEPS} are in /mnt/sda/extensions for the test"
  load=""
  load_test_deps=""
fi
[ -n "$load" ] && echo "== tce-load -i $load"
for ext in $load; do
  if ! tce-load -i "/mnt/sda/extensions/$ext.tcz"; then
    echo "FAILED: tce-load -i $ext.tcz"
    exit 1
  fi
done
free -m

# What the test needs besides the package (tcz.mk's TEST_DEPS), loaded
# after it, so the package's own .dep files are what loaded its
# dependencies above.
if [ -n "$load_test_deps" ]; then
  echo "== tce-load -i $load_test_deps (TEST_DEPS, for the test)"
  for ext in $load_test_deps; do
    if ! tce-load -i "/mnt/sda/extensions/$ext.tcz"; then
      echo "FAILED: tce-load -i $ext.tcz"
      exit 1
    fi
  done
fi

# Every program and library in every loaded extension (each mounted
# at /tmp/tcloop/<extension>) should find the shared libraries it
# needs. Tiny Core's ldd runs the dynamic loader with
# LD_TRACE_LOADED_OBJECTS=1, which lists them ("libx.so.1 => not
# found") without running the program.
#   - In the package's own extensions, a missing library means its
#     .dep file forgot an extension: that fails the test.
#   - In a dependency, it's a gap in that dependency's packaging: a
#     warning. It only matters if the package uses that file, and then
#     the package's own test, which runs it, fails too. For official
#     extensions, deps-scan has already said which extension has the
#     library, and written a draft for Tiny Core (tcz-scan-deps).
check_libraries()
{
  echo "== shared libraries of the loaded extensions"
  # Only programs and libraries: files with the owner's execute bit
  # (tcz-normalize gives every executable 755) or named like a shared
  # library. Reading every file's first bytes costs a few processes per
  # file, which on an emulated 486 is minutes per thousand files: an
  # extension of HTML documentation (rust-tcz's rust-doc, 68,000 files)
  # would take the test past its timeout. An ELF file with neither is
  # one no program loads (an object file, a kernel module).
  find /tmp/tcloop -type f \( -perm -100 -o -name '*.so' -o -name '*.so.*' \) > /tmp/tcz-files
  missing=""
  warnings=""
  elf_files=0
  while read -r file; do
    [ "$(od -A n -t x1 -N 4 "$file" 2> /dev/null | tr -d ' \n')" = 7f454c46 ] || continue
    elf_files=$((elf_files + 1))
    path=${file#/tmp/tcloop/}
    extension=${path%%/*}
    for library in $(ldd "$file" 2> /dev/null | awk '/=> not found/ { print $1 }'); do
      line="
    $extension: /${path#*/} needs $library"
      case " $TCZ_EXTENSIONS " in
        *" $extension "*) missing="$missing$line" ;;
        *) warnings="$warnings$line" ;;
      esac
    done
  done < /tmp/tcz-files
  if [ -n "$warnings" ]; then
    echo "warning: libraries missing in dependencies (their packaging; drafts for Tiny Core about official ones: build/deps-scan/report/):$warnings"
  fi
  if [ -n "$missing" ]; then
    echo "FAILED: libraries missing in this package's extensions (add what provides them to the .dep):$missing"
    exit 1
  fi
  echo "ok: $elf_files ELF files in $(find /tmp/tcloop -mindepth 1 -maxdepth 1 | wc -l) loaded extensions checked"
}
if [ "$TCZ_LOAD" = no ]; then
  echo "== shared libraries: not checked, nothing is loaded yet (TEST_LOAD=no)"
else
  check_libraries
fi

if [ -n "$TCZ_PEER" ]; then
  echo "== network: guest $TCZ_PEER of $TCZ_PEERS"
  # shellcheck source=/dev/null
  . /mnt/sda/tcz-peers.sh
  ifconfig eth0 | sed -n 's/^ *\(inet addr:[^ ]*\).*/\1/p'
  # IPv6, when the kernel can: Tiny Core 17.1's is a module, in
  # ipv6-netfilter-KERNEL.tcz (TEST_DEPS). The address waits for its
  # duplicate check (about a second) before it can be used.
  TCZ_PEERS_IPV6=""
  sudo modprobe ipv6 2> /dev/null
  if [ -e /proc/net/if_inet6 ]; then
    # Busybox's ifconfig: Tiny Core has no ip (iproute2 is an
    # extension). /proc/net/if_inet6's fifth column is the address's
    # flags, 40 while it's tentative.
    if sudo ifconfig eth0 add "$(tcz_peer_ipv6 "$TCZ_PEER")/64"; then
      waited=0
      while awk '$6 == "eth0" && $5 ~ /[4-7cdef].$/ { found = 1 } END { exit !found }' /proc/net/if_inet6 \
        && [ "$waited" -lt 20 ]; do
        sleep 1
        waited=$((waited + 1))
      done
      TCZ_PEERS_IPV6=yes
      ifconfig eth0 | sed -n 's/^ *\(inet6 addr: [^ ]*\) *Scope:Global.*/\1/p'
    else
      echo "warning: couldn't add $(tcz_peer_ipv6 "$TCZ_PEER") to eth0: IPv4 only"
    fi
  else
    echo "IPv4 only (no ipv6 module: ipv6-netfilter-KERNEL in TEST_DEPS adds IPv6)"
  fi
  export TCZ_PEERS_IPV6
  # Every guest here, then each answers a ping: the network works
  # before the test starts.
  tcz_peers_wait network || { echo "FAILED: the guests didn't all get their network"; exit 1; }
  other=1
  while [ "$other" -le "$TCZ_PEERS" ]; do
    if [ "$other" -ne "$TCZ_PEER" ]; then
      for address in "$(tcz_peer_ipv4 "$other")" ${TCZ_PEERS_IPV6:+"$(tcz_peer_ipv6 "$other")"}; do
        if ping -c 1 -W 5 "$address" > /dev/null 2>&1 || ping -c 2 -W 10 "$address" > /dev/null 2>&1; then
          echo "ok: guest $other answers at $address"
        else
          echo "FAILED: guest $other doesn't answer a ping at $address"
          exit 1
        fi
      done
    fi
    other=$((other + 1))
  done
fi

echo "== test/$TCZ_TEST_SCRIPT"
cd /mnt/sda/test || exit 1
# Without its executable bit (a new file, or git that kept it off), it
# would only say "Permission denied": run it with sh, and say so.
if [ ! -x "./$TCZ_TEST_SCRIPT" ]; then
  echo "warning: test/$TCZ_TEST_SCRIPT isn't executable (chmod +x it, then git add it): running it with sh"
  exec sh "./$TCZ_TEST_SCRIPT"
fi
exec "./$TCZ_TEST_SCRIPT"
