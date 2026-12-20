#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# The guest script of tests/boot: run by "make qemu-boot" in place of
# the example's test/run.sh (TEST_SCRIPT). It writes what tests/boot
# checks on the host into TCZ_ARTIFACTS: the CPU's name, what this
# boot loaded, and the TCZ_* settings the kit gave it.
##################################################################

set -u
status=0
check()
{
  if eval "$2"; then
    echo "ok: $1"
  else
    echo "FAILED: $1"
    status=1
  fi
}

sed -n 's/^model name[[:space:]]*: //p' /proc/cpuinfo | head -n 1 > "$TCZ_ARTIFACTS/cpu.txt"
ls /usr/local/tce.installed > "$TCZ_ARTIFACTS/installed.txt"
printf 'TCZ_ALONE=%s\nTCZ_EXTENSIONS=%s\nTCZ_TEST_DEPS=%s\n' \
  "$TCZ_ALONE" "$TCZ_EXTENSIONS" "$TCZ_TEST_DEPS" > "$TCZ_ARTIFACTS/env.txt"
# shellcheck disable=SC2016 # check evals its second argument in the guest
check "the CPU has a name: $(cat "$TCZ_ARTIFACTS/cpu.txt")" '[ -s "$TCZ_ARTIFACTS/cpu.txt" ]'
# shellcheck disable=SC2016
check "TCZ_ALONE is the extension booted ($TCZ_ALONE)" '[ -n "$TCZ_ALONE" ] && [ -e "/usr/local/tce.installed/$TCZ_ALONE" ]'
exit $status
