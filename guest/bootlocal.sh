#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Runs INSIDE Tiny Core, in QEMU. tcz-qemu puts this file at
# /opt/bootlocal.sh, replacing Tiny Core's empty one. Tiny Core
# runs /opt/bootlocal.sh as root at the end of every boot.
#
# It mounts the test disk (/dev/sda) at /mnt/sda. Then:
#
#   - if the kernel command line has "tcz_test" (tcz-qemu test):
#     runs /mnt/sda/run.sh as user tc, like a person would, saves
#     what it prints to /mnt/sda/output.txt with its exit status
#     on the last line, stops what the test left running, remounts
#     the disk read-only and powers off, which ends QEMU. The host then reads
#     output.txt, and the files in /mnt/sda/artifacts/, from the
#     image. Before that, it gives tc /dev/ttyS1, where tcz-qemu
#     takes requests for keys (guest/tcz-keys.sh), and for one of
#     several guests (tcz_peer=N), gives eth0 its address.
#
#   - otherwise (tcz-qemu shell): stops there, leaving the disk
#     mounted, so you can run /mnt/sda/run.sh yourself or load the
#     extensions by hand.
#
# No "set -e": this must reach the poweroff even when a step fails,
# or QEMU would wait for its timeout.
##################################################################

DISK=/dev/sda
MOUNT_POINT=/mnt/sda

# udev may still be creating device files: give the disk a moment.
waited=0
while [ ! -b "$DISK" ] && [ "$waited" -lt 10 ]; do
  sleep 1
  waited=$((waited + 1))
done
[ -b "$DISK" ] || exit 0

mkdir -p "$MOUNT_POINT"
mount "$DISK" "$MOUNT_POINT" || exit 0

# Where the test leaves files for the host (guest/run.sh exports it
# as TCZ_ARTIFACTS): tcz-qemu test copies the directory out after
# poweroff. The disk belongs to root, so tc gets this one directory,
# in qemu-shell too, where run.sh can be run by hand.
mkdir -p "$MOUNT_POINT/artifacts"
chown tc:staff "$MOUNT_POINT/artifacts"

# The port tcz-qemu reads key requests on (tcz_keys, a code of its own
# on the kernel's command line): tc's, for guest/tcz-keys.sh, in raw
# mode (no echo, no line editing, no CR added to LF), which stays set
# between opens.
if grep -qw tcz_keys /proc/cmdline && [ -c /dev/ttyS1 ]; then
  stty -F /dev/ttyS1 raw -echo 2> /dev/null \
    || echo "tcz-kit: couldn't set /dev/ttyS1 to raw mode" > /dev/console
  chown tc:staff /dev/ttyS1
fi

# One of several guests on one emulated Ethernet (tcz-qemu-peers):
# tcz_peer=N on the kernel's command line. Guest N is 10.0.50.N/24 on
# eth0, set here, as root, before the test: the boot had no DHCP
# (nodhcp; there's no server on that network). udev loads e1000's
# driver during the boot: give eth0 a moment to appear.
peer=$(sed -n 's/.*tcz_peer=\([0-9][0-9]*\).*/\1/p' /proc/cmdline)
if [ -n "$peer" ]; then
  waited=0
  while ! ifconfig eth0 > /dev/null 2>&1 && [ "$waited" -lt 20 ]; do
    sleep 1
    waited=$((waited + 1))
  done
  ifconfig eth0 "10.0.50.$peer" netmask 255.255.255.0 up \
    || echo "tcz-kit: couldn't give eth0 10.0.50.$peer" > /dev/console
fi

grep -qw tcz_test /proc/cmdline || exit 0

echo "tcz-kit: running $MOUNT_POINT/run.sh as tc" > /dev/console
# su -l: a login shell, so tc gets its usual environment (HOME,
# PATH with /usr/local/bin) as if it had logged in. The redirection
# is done by this root shell, so output.txt can be written even
# though tc can't write to the disk's top directory.
#
# Straight into the file, not through a pipe: a program the test
# starts in the background inherits the output, and a pipe would stay
# open, and this script wait, until that program ends; a file doesn't
# wait for anyone. tail -f copies it to the serial console as it
# grows: when a test hangs and tcz-qemu stops it at its timeout, the
# console's last lines, which tcz-qemu prints, show how far it got.
output=$MOUNT_POINT/output.txt
: > "$output"
tail -f "$output" > /dev/console 2>&1 &
tail_pid=$!
su -l -c "$MOUNT_POINT/run.sh" tc >> "$output" 2>&1
status=$?

# What the test left running, such as a program on an X server it
# didn't stop: stopped, so it writes nothing after the exit status
# and keeps no file open on the disk.
leftovers=$(ps -o pid,user | awk '$2 == "tc" { print $1 }')
# shellcheck disable=SC2086 # one argument per process ID
[ -z "$leftovers" ] || kill -9 $leftovers 2> /dev/null
sleep 1
# The exit status on a line of its own, last: tcz-qemu reads it there.
[ -z "$(tail -c 1 "$output")" ] || echo >> "$output"
echo "exit status: $status" >> "$output"
sleep 2
kill "$tail_pid" 2> /dev/null

# Everything written to the disk image before the host reads it, and
# the filesystem marked clean. Not umount: the extensions the test
# loaded are loop mounts of files on this disk (/mnt/sda/extensions/),
# so it's always "busy". Read-only is what unmounting was for here:
# the kernel writes what's left and marks ext2 clean (QEMU 8.2.2, Tiny
# Core 17.1, December 2026: remount ro works with five loop mounts).
cd /
sync
mount -o remount,ro "$MOUNT_POINT" \
  || echo "tcz-kit: couldn't remount $MOUNT_POINT read-only (a file open for writing?); sync wrote it" > /dev/console
echo "tcz-kit: done, powering off" > /dev/console
# -f: now, without the shutdown scripts; all that matters is saved.
poweroff -f
