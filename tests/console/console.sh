#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Runs INSIDE Tiny Core, in place of the example's test/run.sh:
# tests/console/run.sh names it as TEST_SCRIPT, with
# QEMU_BOOTCODES=vga=788. Checks the framebuffer is there, then types
# a command at tc's shell on tty1 with guest/tcz-keys.sh, as a person
# would, and takes pictures of the screen before and after. X's key
# names work (lib/keys.tsv); a key name QEMU doesn't take (QEMU says
# so, over QMP) and a character no key types must fail.
##################################################################

set -u
failures=0
check()
{
  description=$1
  shift
  if "$@"; then
    echo "ok: $description"
  else
    echo "FAILED: $description"
    failures=$((failures + 1))
  fi
}

# fails COMMAND...: COMMAND returns non-zero ("!" isn't a command).
fails()
{
  ! "$@"
}

# shellcheck source=/dev/null
. /mnt/sda/tcz-keys.sh

check "the kernel has vga=788 from QEMU_BOOTCODES" grep -qw vga=788 /proc/cmdline
check "a VESA framebuffer, /dev/fb0" grep -q VESA /proc/fb
check "tc's shell is on tty1" tcz_console_ready 60
check "a picture of the console, before" tcz_screendump console-before
check "a command typed on tty1" tcz_type "echo typed on tty1: \$((6 * 7)) > /tmp/console.txt"
check "and Return" tcz_keys ret
waited=0
while [ ! -s /tmp/console.txt ] && [ "$waited" -lt 30 ]; do
  sleep 1
  waited=$((waited + 1))
done
check "tty1's shell ran it: /tmp/console.txt says 42" grep -qx 'typed on tty1: 42' /tmp/console.txt
# X's name for a key, from lib/keys.tsv, and a combination: Control+u
# (QEMU's ctrl-u) empties the line before it.
check "X's names work too (lib/keys.tsv): Control+u, then text" tcz_keys Control+u
check "and the command after it" tcz_type "echo x names > /tmp/x-names.txt"
check "and Return (X's name)" tcz_keys Return
waited=0
while [ ! -s /tmp/x-names.txt ] && [ "$waited" -lt 30 ]; do
  sleep 1
  waited=$((waited + 1))
done
check "tty1's shell ran it: /tmp/x-names.txt" grep -qx 'x names' /tmp/x-names.txt
check "a picture of the console, after" tcz_screendump console-after
# QEMU answers each key (QMP): a name it doesn't take fails, and
# nothing is typed.
check "a key name QEMU doesn't know (retrun) fails" fails tcz_keys retrun
check "a key name that isn't one at all fails" fails tcz_keys No_such_key
check "a character no US key types fails" fails tcz_type "café"
[ "$failures" -eq 0 ]
