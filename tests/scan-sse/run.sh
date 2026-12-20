#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Tests tcz-scan-sse on a program whose instructions are known:
# instructions.s, next to this script, assembled into a 32-bit ELF
# program with its symbols. Each of its functions uses one kind of
# instruction, so each CPU level must flag exactly a known set:
#
#   pentium2   uses_3dnow uses_bmi uses_cvttss2si_memory uses_femms
#              uses_fisttp uses_mask_register uses_monitor uses_mwait
#              uses_sse
#   i586       those, plus uses_cmov uses_fucomi uses_fxsave
#              uses_long_nop uses_mmx
#   i486       those, plus uses_cmpxchg8b uses_cpuid uses_rdtsc
#
# and never _start (386), uses_486_only (bswap, xadd, cmpxchg: the
# 486's own) or uses_tzcnt (rep bsf, which runs as bsf without BMI1),
# which is counted on a line of its own instead. uses_cvttss2si_memory
# and uses_mask_register use SSE and AVX-512 without naming an %xmm
# register. It also checks that i486 is the default, that an allowlist
# (with patterns, * anywhere) lets the scan pass, and --stripped on a copy without
# symbols.
#
# Needs as and ld (binutils), like tcz-scan-sse needs objdump: no
# compiler. "make check" runs it.
#
# usage: tests/scan-sse/run.sh
##################################################################

set -eu
PROG='scan-sse test'
here=$(cd "$(dirname "$0")" && pwd)
KIT_DIR=$(cd "$here/../.." && pwd)
# shellcheck source=SCRIPTDIR/../../lib/common.sh
. "$KIT_DIR/lib/common.sh"

need as binutils
need ld binutils
need objcopy binutils

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
status=0

as --32 -o "$work/instructions.o" "$here/instructions.s"
ld -m elf_i386 -o "$work/instructions" "$work/instructions.o"

# flagged ARGS...: the functions tcz-scan-sse marks NEW, sorted, on
# one line. The scan fails when it finds any, so "|| true".
flagged()
{
  { "$KIT_DIR/bin/tcz-scan-sse" "$@" 2> /dev/null || true; } \
    | awk '$1 == "NEW" { print $2 }' | sort | tr '\n' ' ' | sed 's/ $//'
}

# expect DESCRIPTION EXPECTED GOT
expect()
{
  if [ "$3" = "$2" ]; then
    say "ok: $1: $3"
  else
    say "FAILED: $1
  expected: $2
  got:      $3"
    status=1
  fi
}

expect "pentium2 flags SSE (with or without an SSE register), BMI, SSE3 and 3DNow" \
  "uses_3dnow uses_bmi uses_cvttss2si_memory uses_femms uses_fisttp uses_mask_register uses_monitor uses_mwait uses_sse" \
  "$(flagged --cpu pentium2 "$work/instructions")"
expect "i586 also flags MMX, the Pentium Pro's additions and fxsave" \
  "uses_3dnow uses_bmi uses_cmov uses_cvttss2si_memory uses_femms uses_fisttp uses_fucomi uses_fxsave uses_long_nop uses_mask_register uses_mmx uses_monitor uses_mwait uses_sse" \
  "$(flagged --cpu i586 "$work/instructions")"
expect "i486 also flags what the Pentium added" \
  "uses_3dnow uses_bmi uses_cmov uses_cmpxchg8b uses_cpuid uses_cvttss2si_memory uses_femms uses_fisttp uses_fucomi uses_fxsave uses_long_nop uses_mask_register uses_mmx uses_monitor uses_mwait uses_rdtsc uses_sse" \
  "$(flagged --cpu i486 "$work/instructions")"
expect "i486 is the default" \
  "uses_3dnow uses_bmi uses_cmov uses_cmpxchg8b uses_cpuid uses_cvttss2si_memory uses_femms uses_fisttp uses_fucomi uses_fxsave uses_long_nop uses_mask_register uses_mmx uses_monitor uses_mwait uses_rdtsc uses_sse" \
  "$(flagged "$work/instructions")"

expect "tzcnt is counted, not flagged" \
  "not counted: 1 tzcnt (rep bsf, run as bsf without BMI1) in 1 function(s)" \
  "$({ "$KIT_DIR/bin/tcz-scan-sse" --cpu i586 "$work/instructions" 2> /dev/null || true; } \
     | sed -n 's/^tcz-scan-sse: not counted/not counted/p')"

printf 'uses_sse  # a comment\n\nuses_bmi\nuses_cvttss2si_memory\nuses_mask_register\nuses_3dnow\nuses_femms\nuses_fisttp\nuses_monitor\nuses_mwait\n' > "$work/allowlist"
if "$KIT_DIR/bin/tcz-scan-sse" --cpu pentium2 "$work/instructions" "$work/allowlist" > /dev/null; then
  say "ok: an allowlist with every flagged function lets the pentium2 scan pass"
else
  say "FAILED: the allowlist didn't let the pentium2 scan pass"
  status=1
fi

# A name with a * is a pattern: * stands for any characters, anywhere
# (Rust's v0 names have the crate's hash in the middle), and every other
# character stands for itself ("." is not a wildcard).
printf 'uses_sse\nuses_bmi\nuses_cvttss2si_memory\nuses_mask_register\nuses_3*\nuses_mo*\nuses_mw*\nuses_cm*\nuses_cp*\nuses_f*\nuses_mm*\nuses_rdt*\nuses_fucomi\nuses_long_nop\nnothing_here*\n' > "$work/allowlist-prefix"
if "$KIT_DIR/bin/tcz-scan-sse" "$work/instructions" "$work/allowlist-prefix" > "$work/prefix.out" 2>&1; then
  say "ok: an allowlist with patterns (name*) lets the i486 scan pass"
else
  say "FAILED: the allowlist with patterns didn't let the i486 scan pass"
  status=1
fi
expect "a pattern that matches no function is reported as stale" \
  "(allowlisted but not found: nothing_here*)" \
  "$(sed -n 's/^  \(.allowlisted but not found: nothing_here\*.\)$/\1/p' "$work/prefix.out")"
printf 'uses_sse\nuses_bmi\nuses_cvttss2si_memory\nuses_mask_register\nuses_3*\nuses_mo*\nuses_mw*\nuses_c*v\nuses_cp*\nuses_f*\nuses_mm*\nuses_r*c\nuses_fucomi\nuses_l*_nop\nuses_cmpxchg8b\n' > "$work/allowlist-middle"
if "$KIT_DIR/bin/tcz-scan-sse" "$work/instructions" "$work/allowlist-middle" > /dev/null 2>&1; then
  say "ok: a * in the middle of a name matches (uses_c*v is uses_cmov, uses_r*c is uses_rdtsc)"
else
  say "FAILED: a * in the middle of a name didn't match"
  status=1
fi
printf 'uses_cm.v*\n' > "$work/allowlist-dot"
expect "a . in a pattern is a dot, not a wildcard: uses_cmov is still flagged" \
  "uses_3dnow uses_bmi uses_cmov uses_cmpxchg8b uses_cpuid uses_cvttss2si_memory uses_femms uses_fisttp uses_fucomi uses_fxsave uses_long_nop uses_mask_register uses_mmx uses_monitor uses_mwait uses_rdtsc uses_sse" \
  "$("$KIT_DIR/bin/tcz-scan-sse" "$work/instructions" "$work/allowlist-dot" 2>&1 | sed -n 's/^  NEW  *\([^ ]*\) .*/\1/p' | sort | tr '\n' ' ' | sed 's/ $//')"
printf 'uses_*\n' > "$work/allowlist-wide"
if "$KIT_DIR/bin/tcz-scan-sse" "$work/instructions" "$work/allowlist-wide" > /dev/null 2>&1; then
  say "ok: uses_* allows them all (a pattern is as wide as it's written)"
else
  say "FAILED: uses_* should allow every function"
  status=1
fi
printf '*\n' > "$work/allowlist-star"
printf '*_nop\n' > "$work/allowlist-star-end"
for list in star star-end; do
  if "$KIT_DIR/bin/tcz-scan-sse" "$work/instructions" "$work/allowlist-$list" > /dev/null 2>&1; then
    say "FAILED: an allowlist name that starts with * was accepted ($list)"
    status=1
  else
    say "ok: an allowlist name that starts with * is refused ($list)"
  fi
done

# --stripped: the same program without its symbol table, as official
# extensions are. The plain scan refuses it; --stripped reports by
# mnemonic and doesn't fail.
objcopy --strip-all "$work/instructions" "$work/stripped"
if "$KIT_DIR/bin/tcz-scan-sse" "$work/stripped" > /dev/null 2>&1; then
  say "FAILED: the plain scan accepted a stripped program"
  status=1
else
  say "ok: the plain scan refuses a stripped program"
fi
expect "--stripped counts by mnemonic, the most frequent first" \
  "addps 1, andn 1, cvttss2si 1, femms 1, fisttpl 1, kmovw 1, monitor 1, mwait 1, pfadd 1" \
  "$("$KIT_DIR/bin/tcz-scan-sse" --cpu pentium2 --stripped "$work/stripped" | sed -n 's/^  //p')"
expect "--stripped with --cpu i586 and i486 adds theirs, i486 by default" \
  "9 instruction(s) a Pentium II, 15 instruction(s) an i586, 18 instruction(s) an i486, 18 instruction(s) an i486" \
  "$("$KIT_DIR/bin/tcz-scan-sse" --cpu pentium2 --stripped "$work/stripped" | sed -n 's/.*: \([0-9]* instruction(s) a Pentium II\).*/\1/p'), $("$KIT_DIR/bin/tcz-scan-sse" --cpu i586 --stripped "$work/stripped" | sed -n 's/.*: \([0-9]* instruction(s) an i586\).*/\1/p'), $("$KIT_DIR/bin/tcz-scan-sse" --cpu i486 --stripped "$work/stripped" | sed -n 's/.*: \([0-9]* instruction(s) an i486\).*/\1/p'), $("$KIT_DIR/bin/tcz-scan-sse" --stripped "$work/stripped" | sed -n 's/.*: \([0-9]* instruction(s) an i486\).*/\1/p')"

[ "$status" -eq 0 ] && say "all tests passed."
exit "$status"
