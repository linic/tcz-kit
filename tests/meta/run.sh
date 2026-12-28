#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Tests the kit's rules for meta extensions (docs/decisions.md, 10)
# without loading one: tcz-normalize --meta, tcz-squash, tcz-companions and
# tcz-check --meta on a meta extension's tree, and what each refuses:
#
#   - a file staged into a meta extension (tce-load would keep it
#     mounted, and the file would be linked into /);
#   - an image with nothing in it, not even /usr (submitqc aborts
#     its checks: "It appears ... is empty! Remake.");
#   - a meta extension without a .dep (it would do nothing);
#   - a versioned name for a meta extension (its .dep names the others
#     without a version);
#   - a meta extension's image checked as an ordinary one (the error
#     says META_EXTENSIONS).
#
# The example package (examples/hello) has a meta extension too, so
# "make check" also loads one in Tiny Core. This test needs no
# network. "make check" runs it.
#
# usage: tests/meta/run.sh
##################################################################

set -eu
PROG='meta test'
here=$(cd "$(dirname "$0")" && pwd)
KIT_DIR=$(cd "$here/../.." && pwd)
# shellcheck source=SCRIPTDIR/../../lib/common.sh
. "$KIT_DIR/lib/common.sh"
need mksquashfs squashfs-tools

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
bin=$KIT_DIR/bin
status=0
# 2026/12/07, the change log's date, as tcz.mk would export it.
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

# expect_fails DESCRIPTION PATTERN COMMAND...: the command fails, and
# what it printed matches PATTERN (grep -E).
expect_fails()
{
  description=$1
  pattern=$2
  shift 2
  if "$@" > "$work/last.out" 2>&1; then
    echo "FAILED: $description (it succeeded)"
    status=1
  elif grep -qE "$pattern" "$work/last.out"; then
    echo "ok: $description"
  else
    echo "FAILED: $description (no '$pattern' in what it printed:)"
    sed 's/^/    /' "$work/last.out"
    status=1
  fi
}

# The package's files for one meta extension, "all", which brings "a".
mkdir -p "$work/info" "$work/out"
echo '2026/12/07 First version, 1.0' > "$work/info/changelog.txt"
cat > "$work/info/all.tcz.info.in" <<'EOF'
Title:          @TITLE@
Description:    a meta extension
Version:        @VERSION@
Author:         nobody
Original-site:  https://example.org
Copying-policy: n/a
Size:           @SIZE@
Extension_by:   nobody
Tags:           meta
Comments:       Brings a.tcz.
@CHANGELOG@
EOF
echo a.tcz > "$work/info/all.tcz.dep"

# What tcz.mk does for a meta extension: an empty usr/, then the rest.
mkdir -p "$work/stage/all/usr"
expect "tcz-normalize --meta accepts an empty usr/" \
  "$bin/tcz-normalize" --meta "$work/stage/all" all
expect "tcz-squash makes the image" \
  "$bin/tcz-squash" "$work/stage/all" "$work/out/all.tcz" "$epoch"
expect "the image holds the root and /usr, nothing else" \
  test "$(unsquashfs -l "$work/out/all.tcz" | grep '^squashfs-root' | tr '\n' ' ')" = 'squashfs-root squashfs-root/usr '
expect "tcz-companions writes its files" \
  "$bin/tcz-companions" "$work/out" all 1.0 "$work/info"
expect "its .list is empty: no files" test ! -s "$work/out/all.tcz.list"
expect "its .dep is the package's" cmp -s "$work/info/all.tcz.dep" "$work/out/all.tcz.dep"
expect "tcz-check --meta passes" "$bin/tcz-check" --meta "$work/out" all 1.0
# A copy: expect writes the next command's output to last.out.
cp "$work/last.out" "$work/check.out"
expect "and says there's no license to look for" \
  grep -q 'meta extension holds no software' "$work/check.out"

expect_fails "tcz-check without --meta refuses it, and names META_EXTENSIONS" \
  'no files.*META_EXTENSIONS' "$bin/tcz-check" "$work/out" all 1.0
expect_fails "tcz-companions refuses a versioned name for it" \
  'holds no files \(a meta extension\)' \
  "$bin/tcz-companions" "$work/out" all 1.0 "$work/info" --versioned-name

mv "$work/out/all.tcz.dep" "$work/out/all.tcz.dep.away"
expect_fails "tcz-check --meta refuses a meta extension without a .dep" \
  'without a .dep it does nothing' "$bin/tcz-check" --meta "$work/out" all 1.0
mv "$work/out/all.tcz.dep.away" "$work/out/all.tcz.dep"

mkdir -p "$work/stage/all/usr/local/share/doc/all"
echo hello > "$work/stage/all/usr/local/share/doc/all/README"
expect_fails "tcz-normalize --meta refuses a file staged into it" \
  'must hold only an empty usr/' "$bin/tcz-normalize" --meta "$work/stage/all" all

# A meta extension squashed with that file (compiletc's way): mounted
# for good by tce-load, so not what the kit makes.
"$bin/tcz-squash" "$work/stage/all" "$work/out/all.tcz" "$epoch" > /dev/null
"$bin/tcz-companions" "$work/out" all 1.0 "$work/info" > /dev/null
expect_fails "tcz-check --meta refuses an image with a file in it" \
  'one empty /usr and nothing else' "$bin/tcz-check" --meta "$work/out" all 1.0

# Nothing at all, not even /usr: submitqc's checkempty stops at it.
rm -rf "$work/stage/all"
mkdir -p "$work/stage/all"
expect_fails "tcz-normalize --meta refuses a tree without usr/" \
  'must hold only an empty usr/' "$bin/tcz-normalize" --meta "$work/stage/all" all
"$bin/tcz-squash" "$work/stage/all" "$work/out/all.tcz" "$epoch" > /dev/null
"$bin/tcz-companions" "$work/out" all 1.0 "$work/info" > /dev/null
expect_fails "tcz-check --meta refuses an image with nothing in it" \
  'one empty /usr and nothing else' "$bin/tcz-check" --meta "$work/out" all 1.0

expect_fails "tcz-normalize without --meta still refuses an empty tree, and names META_EXTENSIONS" \
  'has no files.*META_EXTENSIONS' "$bin/tcz-normalize" "$work/stage/all" all

[ "$status" -eq 0 ] || die "some checks failed."
say "all checks passed."
