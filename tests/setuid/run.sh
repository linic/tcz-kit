#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Tests SETUID_FILES: a program that runs as root whoever starts it gets
# mode 4755 in the image, and nowhere else.
#
#   - tcz-squash sets the bit on the program it's given, and leaves the
#     staged file and the other programs alone;
#   - tcz-check wants the bit on that program: with it unnamed, or named
#     and without the bit, it fails;
#   - a name that is no program stops tcz-squash.
#
# No root needed, and no network. "make check" runs it.
#
# usage: tests/setuid/run.sh
##################################################################

set -eu
PROG='setuid test'
here=$(cd "$(dirname "$0")" && pwd)
KIT_DIR=$(cd "$here/../.." && pwd)
# shellcheck source=SCRIPTDIR/../../lib/common.sh
. "$KIT_DIR/lib/common.sh"
need mksquashfs squashfs-tools

work=$(mktemp -d)
trap 'rm -rf "${work:?}"' EXIT
bin=$KIT_DIR/bin
status=0
epoch=$(date -u -d 2026-12-07 +%s)

# expect DESCRIPTION COMMAND...: the command succeeds.
expect()
{
  description=$1
  shift
  if "$@" > "$work/last.out" 2>&1; then
    echo "ok: $description"
  else
    echo "FAILED: $description"
    sed 's/^/    /' "$work/last.out"
    status=1
  fi
}

# mode PATH: what the image says of a file.
mode()
{
  unsquashfs -lln "$work/out/two.tcz" | awk -v path="squashfs-root/$1" '$NF == path { print $1, $2 }'
}

# modes_checked [SETUID_PATH...]: what tcz-check says of the modes. Its
# other checks want files that this test doesn't make.
modes_checked()
{
  "$bin/tcz-check" "$work/out" two 1.0 "$@" 2>&1 | grep -A 1 'owners'
}

mkdir -p "$work/stage/usr/local/bin" "$work/out"
printf '#!/bin/sh\nid -u\n' > "$work/stage/usr/local/bin/special"
cp "$work/stage/usr/local/bin/special" "$work/stage/usr/local/bin/plain"
chmod 755 "$work/stage/usr/local/bin/special" "$work/stage/usr/local/bin/plain"
special=usr/local/bin/special

expect "tcz-squash takes a setuid program" \
  "$bin/tcz-squash" "$work/stage" "$work/out/two.tcz" "$epoch" "$special"
expect "it has mode 4755 and belongs to root" [ "$(mode "$special")" = '-rwsr-xr-x 0/0' ]
expect "the other program is an ordinary one" [ "$(mode usr/local/bin/plain)" = '-rwxr-xr-x 0/0' ]
expect "so is the staged file" [ "$(stat -c %a "$work/stage/$special")" = 755 ]
modes_checked "$special" > "$work/named" || true
expect "tcz-check accepts it, and says so" grep -q "ok: owners and modes.*setuid root: $special" "$work/named"
modes_checked > "$work/unnamed" || true
expect "tcz-check refuses it unnamed" grep -q "/$special: -rwsr-xr-x 0/0, want" "$work/unnamed"

"$bin/tcz-squash" "$work/stage" "$work/out/two.tcz" "$epoch" > /dev/null
modes_checked "$special" > "$work/without" || true
expect "tcz-check refuses a named program without the bit" \
  grep -q "/$special: -rwxr-xr-x 0/0, want -rwsr-xr-x 0/0" "$work/without"
if "$bin/tcz-squash" "$work/stage" "$work/out/two.tcz" "$epoch" usr/local/bin/none > "$work/none" 2>&1; then
  echo "FAILED: tcz-squash takes a program that isn't there"
  status=1
else
  expect "tcz-squash stops at a program that isn't there" grep -q 'no program usr/local/bin/none' "$work/none"
fi

[ "$status" -eq 0 ] || die "some checks failed."
say "all checks passed."
