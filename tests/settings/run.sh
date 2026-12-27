#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Tests what tcz.mk makes of a package's settings, with a package of
# a few lines and make -n or a target that only prints: no build, no
# network, no Docker.
#
#   - TC_MIRROR or TCZ_MIRROR set (the old kit's names): make stops at
#     once, naming TC_MIRRORS.
#   - Read but not set (a Makefile written for the old kit,
#     "$(TCZ_MIRROR)/NAME.tcz"): make stops where it reads it, naming
#     what replaces it. Never read: nothing.
#   - TCZ_CPU: QEMU_CPU's default and TCZ_SCAN_SSE's --cpu follow it;
#     QEMU_CPU set by the package wins; an unknown CPU stops make.
#   - TCZ_REFERENCE: Tiny Core's own site's tcz directory, exported;
#     empty with TC_REFERENCE empty.
#   - POINTER_TARGET follows TCZ_CPU (tinycore for an i486,
#     tinycore-CPU otherwise), and a package's own wins.
#   - TEST_LOAD: yes by default, no taken, anything else stops make.
#
# "make check" runs it.
#
# usage: tests/settings/run.sh
##################################################################

set -eu
PROG='settings test'
here=$(cd "$(dirname "$0")" && pwd)
KIT_DIR=$(cd "$here/../.." && pwd)
# shellcheck source=SCRIPTDIR/../../lib/common.sh
. "$KIT_DIR/lib/common.sh"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
status=0

result()
{
  if [ "$2" -eq 0 ]; then
    say "ok: $1"
  else
    say "FAILED: $1"
    status=1
  fi
}

# expect DESCRIPTION COMMAND...
expect()
{
  description=$1
  shift
  if "$@" > /dev/null 2>&1; then result "$description" 0; else result "$description" 1; fi
}

# A package: config.mk (written by each case), the kit, and three
# targets of its own that only print.
pkg=$work/pkg
mkdir -p "$pkg/info"
echo '2026/12/20 first, 1.0' > "$pkg/info/changelog.txt"
cat > "$pkg/Makefile" <<MAKE
include config.mk
NAME = foo
VERSION = 1.0
include $KIT_DIR/tcz.mk

show-cpu:
	@echo "\$(QEMU_CPU) \$(lastword \$(TCZ_SCAN_SSE))"
show-reference:
	@echo "[\$\$TCZ_REFERENCE]"
show-target:
	@echo "\$(POINTER_TARGET)"
show-load:
	@echo "\$(TEST_LOAD)"
uses-old-mirror:
	@echo "\$(TCZ_MIRROR)/foo.tcz"
plain:
	@echo plain
MAKE

# run CASE CONFIG TARGET [ARGS...]: config.mk holds CONFIG, then make
# TARGET; its output in $work/CASE.out, its status in run_status.
run()
{
  run_case=$1
  printf '%s\n' "$2" > "$pkg/config.mk"
  shift 2
  if make -s -C "$pkg" --no-print-directory "$@" > "$work/$run_case.out" 2>&1; then
    run_status=0
  else
    run_status=$?
  fi
}

run set-old 'TCZ_MIRROR = http://repo.tinycorelinux.net/17.x/x86/tcz' plain
expect "TCZ_MIRROR set in config.mk: make stops" [ "$run_status" -ne 0 ]
expect "and names TC_MIRRORS" grep -q 'set TC_MIRRORS, a list of Tiny Core mirrors' "$work/set-old.out"

run read-old '' uses-old-mirror
expect "TCZ_MIRROR read, not set: make stops" [ "$run_status" -ne 0 ]
expect "where it reads it, naming tcz_fetch" \
  grep -q "TCZ_MIRROR is gone since tcz-kit 0.2.0: download one official extension with \$(call tcz_fetch" "$work/read-old.out"
run never-read '' plain
expect "never read: nothing said" [ "$(cat "$work/never-read.out")" = plain ]

run cpu-default '' show-cpu
expect "TCZ_CPU's default: QEMU's 486, the scan at i486" [ "$(cat "$work/cpu-default.out")" = "486 i486" ]
run cpu-p2 'TCZ_CPU = pentium2' show-cpu
expect "TCZ_CPU = pentium2: QEMU's pentium2, the scan at pentium2" [ "$(cat "$work/cpu-p2.out")" = "pentium2 pentium2" ]
run cpu-i586 'TCZ_CPU = i586' show-cpu
expect "TCZ_CPU = i586: QEMU's pentium" [ "$(cat "$work/cpu-i586.out")" = "pentium i586" ]
run cpu-own 'TCZ_CPU = pentium2
QEMU_CPU = 486' show-cpu
expect "a package's own QEMU_CPU wins" [ "$(cat "$work/cpu-own.out")" = "486 pentium2" ]
run cpu-bad 'TCZ_CPU = k6' plain
expect "an unknown TCZ_CPU stops make" [ "$run_status" -ne 0 ]
expect "naming the three" grep -q 'the CPU is i486, i586 or pentium2' "$work/cpu-bad.out"

run reference '' show-reference
expect "TCZ_REFERENCE: Tiny Core's own site's tcz directory, exported" \
  [ "$(cat "$work/reference.out")" = "[http://repo.tinycorelinux.net/17.x/x86/tcz]" ]
run no-reference 'TC_REFERENCE =' show-reference
expect "TC_REFERENCE empty: TCZ_REFERENCE empty, no check" [ "$(cat "$work/no-reference.out")" = "[]" ]

run target-default '' show-target
expect "POINTER_TARGET's default: tinycore, official Tiny Core's i486" [ "$(cat "$work/target-default.out")" = tinycore ]
run target-p2 'TCZ_CPU = pentium2' show-target
expect "TCZ_CPU = pentium2: POINTER_TARGET tinycore-pentium2" [ "$(cat "$work/target-p2.out")" = tinycore-pentium2 ]
run target-i586 'TCZ_CPU = i586' show-target
expect "TCZ_CPU = i586: POINTER_TARGET tinycore-i586" [ "$(cat "$work/target-i586.out")" = tinycore-i586 ]
run target-own 'TCZ_CPU = pentium2
POINTER_TARGET = millicore32' show-target
expect "a package's own POINTER_TARGET wins" [ "$(cat "$work/target-own.out")" = millicore32 ]
run load-default '' show-load
expect "TEST_LOAD's default: yes" [ "$(cat "$work/load-default.out")" = yes ]
run load-no 'TEST_LOAD = no' show-load
expect "TEST_LOAD = no is taken" [ "$(cat "$work/load-no.out")" = no ]
run load-bad 'TEST_LOAD = later' plain
expect "TEST_LOAD = later stops make" [ "$run_status" -ne 0 ]
expect "saying it's yes or no" grep -q 'TEST_LOAD is yes or no, not "later"' "$work/load-bad.out"
[ "$status" -eq 0 ] || die "some checks failed."
say "all checks passed."
