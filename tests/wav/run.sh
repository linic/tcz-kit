#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Tests tcz-wav-check on WAV files made here: silence, a tone, a tone
# then silence (--min-seconds), sizes left at 0 (QEMU killed before it
# wrote them), a chunk before the data, 8-bit silence, and files that
# aren't WAVs. "make check" runs it.
#
# usage: tests/wav/run.sh
##################################################################

set -eu
PROG='wav test'
here=$(cd "$(dirname "$0")" && pwd)
KIT_DIR=$(cd "$here/../.." && pwd)
# shellcheck source=SCRIPTDIR/../../lib/common.sh
. "$KIT_DIR/lib/common.sh"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
tool=$KIT_DIR/bin/tcz-wav-check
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

# passes DESCRIPTION PATTERN ARG...: tcz-wav-check succeeds, saying PATTERN.
passes()
{
  d=$1
  p=$2
  shift 2
  if "$tool" "$@" > "$work/out" 2>&1 && grep -qE "$p" "$work/out"; then
    result "$d" 0
  else
    result "$d" 1
    sed 's/^/    /' "$work/out"
  fi
}

# fails DESCRIPTION PATTERN ARG...: it fails, saying PATTERN.
fails()
{
  d=$1
  p=$2
  shift 2
  if "$tool" "$@" > "$work/out" 2>&1; then
    result "$d (it succeeded)" 1
    sed 's/^/    /' "$work/out"
  elif grep -qE "$p" "$work/out"; then
    result "$d" 0
  else
    result "$d (no '$p' in:)" 1
    sed 's/^/    /' "$work/out"
  fi
}

# le BYTES NUMBER: NUMBER as BYTES little-endian bytes, as printf
# escapes.
le()
{
  awk -v count="$1" -v n="$2" 'BEGIN { for (i = 0; i < count; i++) { printf "\\%03o", n % 256; n = int(n / 256) } }'
}

# header CHANNELS RATE BITS DATA_SIZE [EXTRA_CHUNK]: a 44-byte header
# (more with a LIST chunk before the data).
header()
{
  block=$(($1 * $3 / 8))
  extra=""
  [ "${5:-}" = list ] && extra="LIST$(le 4 4)info"
  # shellcheck disable=SC2059 # the format is the escapes
  printf "RIFF$(le 4 $((36 + $4)))WAVEfmt $(le 4 16)$(le 2 1)$(le 2 "$1")$(le 4 "$2")$(le 4 $(($2 * block)))$(le 2 "$block")$(le 2 "$3")${extra}data$(le 4 "$4")"
}

# A square wave, 16-bit stereo at 44100 Hz: 100 frames a period
# (441 Hz), 0x2000 then -0x2000. tone SECONDS (a whole number of
# hundredths: 1, 0.5) writes it to stdout.
period=$work/period
{
  i=0
  while [ $i -lt 50 ]; do printf '\000\040\000\040'; i=$((i + 1)); done
  i=0
  while [ $i -lt 50 ]; do printf '\000\340\000\340'; i=$((i + 1)); done
} > "$period"
tone()
{
  periods=$(awk -v s="$1" 'BEGIN { print int(s * 441 + 0.5) }')
  i=0
  while [ $i -lt "$periods" ]; do cat "$period"; i=$((i + 1)); done
}

one_second=176400
{ header 2 44100 16 $one_second; head -c $one_second /dev/zero; } > "$work/silence.wav"
fails "one second of silence is silent" 'silent' "$work/silence.wav"
if grep -q '1.00 s, 44100 Hz, 2 channel(s), 16-bit; sound in 0.00 s' "$work/out"; then
  result "and says how long it is" 0
else
  result "and says how long it is" 1
fi

{ header 2 44100 16 $one_second; tone 1; } > "$work/tone.wav"
passes "one second of a tone sounds for a second" 'sound in 1.00 s of it.*peak 8192 \(25% of full scale\)' "$work/tone.wav"

{ header 2 44100 16 $((one_second * 3 / 2)); tone 0.5; head -c $one_second /dev/zero; } > "$work/half.wav"
# 221 periods are 0.501 s: into a 51st window.
passes "half a second of a tone, then silence: 0.51 s of sound" 'sound in 0.51 s' "$work/half.wav"
fails "--min-seconds 1 isn't met" 'less than 1 s of sound' --min-seconds 1 "$work/half.wav"
passes "--min-seconds 0.4 is" 'sound in 0.51 s' --min-seconds 0.4 "$work/half.wav"
fails "--threshold above the peak: silent" 'silent' --threshold 9000 "$work/tone.wav"

{ header 2 44100 16 0; tone 1; } > "$work/killed.wav"
passes "sizes left at 0 (QEMU killed): the data runs to the end" '1.00 s.*sound in 1.00 s' "$work/killed.wav"

{ header 2 44100 16 $one_second list; tone 1; } > "$work/list.wav"
passes "a chunk before the data is skipped" 'sound in 1.00 s' "$work/list.wav"

{ header 1 8000 8 8000; awk 'BEGIN { for (i = 0; i < 8000; i++) printf "\200" }'; } > "$work/eight.wav"
fails "8-bit silence (128) is silent" 'silent' "$work/eight.wav"
if grep -q '1.00 s, 8000 Hz, 1 channel(s), 8-bit' "$work/out"; then
  result "and is read as 8-bit mono" 0
else
  result "and is read as 8-bit mono" 1
fi

printf 'not a wav file at all' > "$work/text.wav"
fails "a file that isn't a WAV" 'not a RIFF WAVE file' "$work/text.wav"
fails "a missing file" 'no such file' "$work/missing.wav"

[ "$status" -eq 0 ] || die "some checks failed."
say "all checks passed."
