#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Tests what tcz-get-deps does without the mirror: extensions already
# in DEST_DIR (the package's own) and extensions from --local
# directories (another package's release/), with their .dep files
# followed, md5 checks, and the order of --local directories.
#
# The "extensions" are small text files with an .md5.txt: tcz-get-deps
# only copies and checks them, it never opens one. The mirror is a
# directory that doesn't exist, so anything that would be downloaded
# makes tcz-get-deps fail, which one case checks on purpose. No
# network. "make check" runs it.
#
# usage: tests/get-deps/run.sh
##################################################################

set -eu
PROG='get-deps test'
here=$(cd "$(dirname "$0")" && pwd)
KIT_DIR=$(cd "$here/../.." && pwd)
# shellcheck source=SCRIPTDIR/../../lib/common.sh
. "$KIT_DIR/lib/common.sh"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mirror="file://$work/no-mirror"
# tcz.mk exports TCZ_REFERENCE (Tiny Core's own site): the cases below
# name their own, or none, and need no network.
unset TCZ_REFERENCE
status=0

# extension DIR NAME [DEP...]: DIR/NAME.tcz with its .md5.txt, and a
# .dep listing the DEPs if there are any.
extension()
{
  dir=$1
  name=$2
  shift 2
  mkdir -p "$dir"
  echo "$name in $dir" > "$dir/$name.tcz"
  (cd "$dir" && md5sum "$name.tcz" > "$name.tcz.md5.txt")
  if [ $# -gt 0 ]; then
    printf '%s.tcz\n' "$@" > "$dir/$name.tcz.dep"
  fi
}

# get CASE ARGS...: a fresh DEST with the package's own extensions,
# then tcz-get-deps; its output in $work/CASE.out, status returned.
get()
{
  case_name=$1
  shift
  rm -rf "$work/dest"
  extension "$work/dest" pkg game-lib
  extension "$work/dest" pkg-dev pkg
  "$KIT_DIR/bin/tcz-get-deps" "$@" "$work/dest/pkg.tcz.dep" "$work/dest/pkg-dev.tcz.dep" \
    > "$work/$case_name.out" 2>&1
}

# expect DESCRIPTION COMMAND...
expect()
{
  description=$1
  shift
  if "$@"; then
    echo "ok: $description"
  else
    echo "FAILED: $description"
    status=1
  fi
}

# Two local directories: game-lib depends on gl-lib, which is in both;
# the first directory's copy must win.
extension "$work/first" game-lib gl-lib
extension "$work/first" gl-lib
extension "$work/second" gl-lib
echo "gl-lib, the second copy" > "$work/second/gl-lib.tcz"
(cd "$work/second" && md5sum gl-lib.tcz > gl-lib.tcz.md5.txt)

get local-chain --local "$work/first" --local "$work/second" "$mirror" "$work/cache" "$work/dest" \
  || true
expect "the package's own pkg.tcz is taken as given (pkg-dev depends on it)" \
  grep -q 'pkg.tcz is already in' "$work/local-chain.out"
expect "game-lib.tcz is copied from the first --local directory" \
  cmp -s "$work/first/game-lib.tcz" "$work/dest/game-lib.tcz"
expect "its .dep comes with it" \
  cmp -s "$work/first/game-lib.tcz.dep" "$work/dest/game-lib.tcz.dep"
expect "gl-lib.tcz, named by that .dep, is followed, from the first directory" \
  cmp -s "$work/first/gl-lib.tcz" "$work/dest/gl-lib.tcz"
expect "nothing is downloaded: 0 from the mirror, 2 local" \
  grep -q '0 extension(s) from the mirror and 2 local' "$work/local-chain.out"

get not-local --local "$work/second" "$mirror" "$work/cache" "$work/dest" \
  && result=0 || result=$?
expect "an extension in no --local directory is looked for on the mirror" \
  [ "$result" -ne 0 ]
expect "and the error names it" \
  grep -q 'game-lib.tcz is on none of the mirrors' "$work/not-local.out"
expect "and the --local directory it looked in, and what to do" \
  grep -q "nor in --local $work/second. .*build that package first" "$work/not-local.out"
expect "and the .dep that names it: the package's own" \
  grep -q 'Named by the .dep of: pkg.tcz$' "$work/not-local.out"
# expect_not_in PATTERN FILE: FILE has no line matching PATTERN.
expect_not_in()
{
  ! grep -q "$1" "$2"
}
expect "which isn't Tiny Core's: no draft suggested" \
  expect_not_in 'tc-report' "$work/not-local.out"

echo "changed" >> "$work/first/gl-lib.tcz"
get bad-md5 --local "$work/first" "$mirror" "$work/cache" "$work/dest" \
  && result=0 || result=$?
expect "a local extension that doesn't match its .md5.txt is refused" \
  [ "$result" -ne 0 ]
expect "and the error says so" \
  grep -q "gl-lib.tcz doesn't match gl-lib.tcz.md5.txt" "$work/bad-md5.out"

# A directory as the mirror (curl reads file:// URLs): mirror-app's
# tree names gl-lib, which a --local directory has. The local one must
# stay; mirror-app itself is downloaded.
extension "$work/mirror" mirror-app gl-lib
extension "$work/mirror" gl-lib
echo "gl-lib, the mirror's" > "$work/mirror/gl-lib.tcz"
(cd "$work/mirror" && md5sum gl-lib.tcz > gl-lib.tcz.md5.txt)
printf 'mirror-app.tcz\n   gl-lib.tcz\n' > "$work/mirror/mirror-app.tcz.tree"
extension "$work/third" game-lib mirror-app
extension "$work/third" gl-lib
get mirror-tree --local "$work/third" "file://$work/mirror" "$work/cache" "$work/dest" \
  && result=0 || result=$?
expect "a mirror extension whose tree names a local one: no error" \
  [ "$result" -eq 0 ]
expect "mirror-app.tcz is downloaded from the mirror" \
  cmp -s "$work/mirror/mirror-app.tcz" "$work/dest/mirror-app.tcz"
expect "gl-lib.tcz stays the local one, not the mirror's" \
  cmp -s "$work/third/gl-lib.tcz" "$work/dest/gl-lib.tcz"

# broken-app's tree names gone.tcz, which the mirror doesn't have:
# the error says which .dep names it, and that a draft can be made.
extension "$work/mirror" broken-app gl-lib gone
printf 'broken-app.tcz\n   gl-lib.tcz\n   gone.tcz\n' > "$work/mirror/broken-app.tcz.tree"
extension "$work/fourth" game-lib broken-app
get broken-tree --local "$work/fourth" "file://$work/mirror" "$work/cache" "$work/dest" \
  && result=0 || result=$?
expect "a mirror extension whose tree names one the mirror doesn't have: an error" \
  [ "$result" -ne 0 ]
expect "that names the missing one" grep -q 'gone.tcz is on none of the mirrors' "$work/broken-tree.out"
expect "and the .dep that names it" \
  grep -q 'Named by the .dep of: broken-app.tcz' "$work/broken-tree.out"
expect "and says how to draft a report for Tiny Core" \
  grep -q 'make tc-report REPORT_TCZ="broken-app"' "$work/broken-tree.out"

# Kernel modules: the package's .dep names snd-modules-KERNEL.tcz,
# which tce-load names after uname -r. Without --kernel it stops;
# with it, snd-modules-6.18.35-tinycore.tcz comes from the mirror, and
# its tree's joy-6.18.35-tinycore.tcz too. The copied .dep keeps
# KERNEL: tce-load replaces it in the guest.
extension "$work/mirror" snd-modules-6.18.35-tinycore joy-KERNEL
extension "$work/mirror" joy-6.18.35-tinycore
printf 'snd-modules-6.18.35-tinycore.tcz\n   joy-6.18.35-tinycore.tcz\n' \
  > "$work/mirror/snd-modules-6.18.35-tinycore.tcz.tree"
rm -rf "$work/dest" "$work/kpkg"
mkdir -p "$work/dest" "$work/kpkg"
echo snd-modules-KERNEL.tcz > "$work/kpkg/player.tcz.dep"
"$KIT_DIR/bin/tcz-get-deps" "file://$work/mirror" "$work/cache" "$work/dest" \
  "$work/kpkg/player.tcz.dep" > "$work/no-kernel.out" 2>&1 && result=0 || result=$?
expect "a KERNEL name without --kernel: an error" [ "$result" -ne 0 ]
expect "that says to give --kernel" grep -q 'run with --kernel RELEASE' "$work/no-kernel.out"
"$KIT_DIR/bin/tcz-get-deps" --kernel 6.18.35-tinycore "file://$work/mirror" "$work/cache" "$work/dest" \
  "$work/kpkg/player.tcz.dep" > "$work/kernel.out" 2>&1 && result=0 || result=$?
expect "with --kernel: no error" [ "$result" -eq 0 ]
expect "the module extension is named after the release" \
  cmp -s "$work/mirror/snd-modules-6.18.35-tinycore.tcz" "$work/dest/snd-modules-6.18.35-tinycore.tcz"
expect "and its tree's too" \
  cmp -s "$work/mirror/joy-6.18.35-tinycore.tcz" "$work/dest/joy-6.18.35-tinycore.tcz"
expect "its .dep is copied as the mirror has it, with KERNEL" \
  grep -qx 'joy-KERNEL.tcz' "$work/dest/snd-modules-6.18.35-tinycore.tcz.dep"
"$KIT_DIR/bin/tcz-get-deps" --kernel 'x;y' "file://$work/mirror" "$work/cache" "$work/dest" \
  "$work/kpkg/player.tcz.dep" > "$work/odd-kernel.out" 2>&1 && result=0 || result=$?
expect "an odd --kernel is refused" [ "$result" -ne 0 ]
expect "as not a kernel release" grep -q 'not a kernel release' "$work/odd-kernel.out"

# Another kernel (millicore's): an official extension's tree names
# 17.1's module extensions (6.18.35-tinycore); with --tree-kernel, they
# are named for --kernel's release instead, and come from a --local
# directory that has them, as on millicore.
extension "$work/mirror" sounder snd-modules-KERNEL
printf 'sounder.tcz\n   snd-modules-6.18.35-tinycore.tcz\n      joy-6.18.35-tinycore.tcz\n' \
  > "$work/mirror/sounder.tcz.tree"
rm -rf "$work/dest" "$work/kpkg" "$work/klocal"
mkdir -p "$work/dest" "$work/kpkg"
extension "$work/klocal" snd-modules-7.3.9-millicore joy-KERNEL
extension "$work/klocal" joy-7.3.9-millicore
echo sounder.tcz > "$work/kpkg/player.tcz.dep"
"$KIT_DIR/bin/tcz-get-deps" --kernel 7.3.9-millicore --tree-kernel 6.18.35-tinycore --local "$work/klocal" \
  "file://$work/mirror" "$work/cache" "$work/dest" "$work/kpkg/player.tcz.dep" > "$work/tree-kernel.out" 2>&1 \
  && result=0 || result=$?
expect "--tree-kernel: no error" [ "$result" -eq 0 ]
expect "the tree's module extension is the other kernel's" [ -f "$work/dest/snd-modules-7.3.9-millicore.tcz" ]
expect "and its own tree's too" [ -f "$work/dest/joy-7.3.9-millicore.tcz" ]
expect "and 17.1's aren't fetched" [ ! -f "$work/dest/snd-modules-6.18.35-tinycore.tcz" ]

# --no-tree: the named extension, none of its dependencies.
rm -rf "$work/dest"
mkdir -p "$work/dest"
echo mirror-app.tcz > "$work/REPORT_TCZ.dep"
"$KIT_DIR/bin/tcz-get-deps" --no-tree "file://$work/mirror" "$work/cache" "$work/dest" \
  "$work/REPORT_TCZ.dep" > "$work/no-tree.out" 2>&1 && result=0 || result=$?
expect "--no-tree: no error" [ "$result" -eq 0 ]
expect "--no-tree: mirror-app.tcz is copied" \
  cmp -s "$work/mirror/mirror-app.tcz" "$work/dest/mirror-app.tcz"
expect "--no-tree: gl-lib.tcz, in its tree, isn't" [ ! -f "$work/dest/gl-lib.tcz" ]

rm -rf "$work/dest"
extension "$work/dest" alone
"$KIT_DIR/bin/tcz-get-deps" "$mirror" "$work/cache" "$work/dest" "$work/dest/missing.tcz.dep" \
  > "$work/none.out" 2>&1 && result=0 || result=$?
expect "no .dep files at all: no dependencies, no download" \
  [ "$result" -eq 0 ]
expect "and it says so" grep -q 'no dependencies' "$work/none.out"

# Several mirrors (MIRRORS is one argument, separated by spaces): the
# first serves nothing (as a mirror that answers 404 does), the second
# serves other bytes than its .md5.txt says (passed over), the third
# the right ones. Each extension comes from the first that serves it
# right, and its .dep and .tree from that same mirror: the second's
# two-app is right, so it comes from there, with that mirror's .dep
# (which names not-this.tcz, to tell it from the third's). Its tree
# doesn't name not-this.tcz: a tree older than its .dep, so
# not-this.tcz is followed too (the .dep is what tce-load reads), from
# the third mirror.
extension "$work/m-bad" two-app two-lib
extension "$work/m-bad" two-lib
echo "two-lib, cut short" > "$work/m-bad/two-lib.tcz"
printf 'two-app.tcz\n   two-lib.tcz\n' > "$work/m-bad/two-app.tcz.tree"
echo "not-this.tcz" > "$work/m-bad/two-app.tcz.dep"
extension "$work/m-good" two-app two-lib
extension "$work/m-good" two-lib
printf 'two-app.tcz\n   two-lib.tcz\n' > "$work/m-good/two-app.tcz.tree"
extension "$work/m-good" not-this
# m-bad's two-app.tcz is the right file, but not its .dep: give it the
# good one's bytes, so two-app comes from m-bad, two-lib from m-good.
cp "$work/m-good/two-app.tcz" "$work/m-good/two-app.tcz.md5.txt" "$work/m-bad/"
rm -rf "$work/dest" "$work/cache2"
mkdir -p "$work/dest" "$work/mpkg"
echo two-app.tcz > "$work/mpkg/app.tcz.dep"
mirrors="file://$work/m-none file://$work/m-bad file://$work/m-good"
"$KIT_DIR/bin/tcz-get-deps" "$mirrors" "$work/cache2" "$work/dest" \
  "$work/mpkg/app.tcz.dep" > "$work/mirrors.out" 2>&1 && result=0 || result=$?
expect "several mirrors: no error" [ "$result" -eq 0 ]
expect "an extension the first mirror doesn't serve comes from the next" \
  cmp -s "$work/m-good/two-app.tcz" "$work/dest/two-app.tcz"
expect "one a mirror serves with other bytes is passed over, and said so" \
  grep -q "passed over: file://$work/m-bad/two-lib.tcz doesn't match its .md5.txt" "$work/mirrors.out"
expect "and comes from the mirror that serves it right" \
  cmp -s "$work/m-good/two-lib.tcz" "$work/dest/two-lib.tcz"
expect "an extension's .dep comes from the mirror the extension came from" \
  cmp -s "$work/m-bad/two-app.tcz.dep" "$work/dest/two-app.tcz.dep"
expect "and what that .dep names and its tree doesn't is followed too" \
  cmp -s "$work/m-good/not-this.tcz" "$work/dest/not-this.tcz"
rm -rf "$work/dest"
mkdir -p "$work/dest"
"$KIT_DIR/bin/tcz-get-deps" "file://$work/m-none file://$work/m-bad" "$work/cache3" "$work/dest" \
  "$work/mpkg/app.tcz.dep" > "$work/mirrors-bad.out" 2>&1 && result=0 || result=$?
expect "no mirror serves the right bytes: an error" [ "$result" -ne 0 ]
expect "that says so" grep -q 'no mirror served two-lib.tcz matching its .md5.txt' "$work/mirrors-bad.out"
"$KIT_DIR/bin/tcz-get-deps" "" "$work/cache3" "$work/dest" \
  "$work/mpkg/app.tcz.dep" > "$work/mirrors-empty.out" 2>&1 && result=0 || result=$?
expect "no mirror at all: an error that says so" \
  grep -q 'MIRRORS is empty' "$work/mirrors-empty.out"

# --reference: Tiny Core's own md5.db.gz decides which version is
# current. m-old serves an older ver-lib, with a .md5.txt that matches
# it (a mirror a sync behind); m-new the current one; the reference
# lists the current one's md5. With it, ver-lib comes from m-new, and
# m-old is passed over, and said so; without it, from m-old, the first.
extension "$work/m-old" ver-lib
echo "ver-lib 1.0" > "$work/m-old/ver-lib.tcz"
(cd "$work/m-old" && md5sum ver-lib.tcz > ver-lib.tcz.md5.txt)
extension "$work/m-new" ver-lib
echo "ver-lib 2.0" > "$work/m-new/ver-lib.tcz"
(cd "$work/m-new" && md5sum ver-lib.tcz > ver-lib.tcz.md5.txt)
mkdir -p "$work/ref"
gzip -9n < "$work/m-new/ver-lib.tcz.md5.txt" > "$work/ref/md5.db.gz"
mkdir -p "$work/vpkg"
echo ver-lib.tcz > "$work/vpkg/v.tcz.dep"
vmirrors="file://$work/m-old file://$work/m-new"
rm -rf "$work/dest" && mkdir -p "$work/dest"
"$KIT_DIR/bin/tcz-get-deps" --reference "file://$work/ref" "$vmirrors" "$work/cache-v" "$work/dest" \
  "$work/vpkg/v.tcz.dep" > "$work/ref.out" 2>&1 && result=0 || result=$?
expect "--reference: no error" [ "$result" -eq 0 ]
expect "the mirror that's behind is passed over, and said so" \
  grep -q "passed over: file://$work/m-old has another ver-lib.tcz than Tiny Core's own site" "$work/ref.out"
expect "and the current version comes from the next mirror" \
  cmp -s "$work/m-new/ver-lib.tcz" "$work/dest/ver-lib.tcz"
# TCZ_REFERENCE from the environment is the default.
rm -rf "$work/dest" && mkdir -p "$work/dest"
TCZ_REFERENCE="file://$work/ref" "$KIT_DIR/bin/tcz-get-deps" "$vmirrors" "$work/cache-v2" "$work/dest" \
  "$work/vpkg/v.tcz.dep" > "$work/ref-env.out" 2>&1 && result=0 || result=$?
expect "TCZ_REFERENCE in the environment does the same" \
  cmp -s "$work/m-new/ver-lib.tcz" "$work/dest/ver-lib.tcz"
# A cache filled from the old mirror (no reference) is downloaded
# again once the reference says the version moved.
rm -rf "$work/dest" && mkdir -p "$work/dest"
"$KIT_DIR/bin/tcz-get-deps" "$vmirrors" "$work/cache-v3" "$work/dest" \
  "$work/vpkg/v.tcz.dep" > "$work/noref.out" 2>&1 && result=0 || result=$?
expect "without a reference, the first mirror's version, as before" \
  cmp -s "$work/m-old/ver-lib.tcz" "$work/dest/ver-lib.tcz"
rm -rf "$work/dest" && mkdir -p "$work/dest"
"$KIT_DIR/bin/tcz-get-deps" --reference "file://$work/ref" "$vmirrors" "$work/cache-v3" "$work/dest" \
  "$work/vpkg/v.tcz.dep" > "$work/recache.out" 2>&1 && result=0 || result=$?
expect "a cached copy that isn't the current one is downloaded again" \
  cmp -s "$work/m-new/ver-lib.tcz" "$work/dest/ver-lib.tcz"
expect "and it says so" grep -q "the cached ver-lib.tcz isn't Tiny Core's current one" "$work/recache.out"
# Only the old mirror: an error that says what to do.
rm -rf "$work/dest" && mkdir -p "$work/dest"
"$KIT_DIR/bin/tcz-get-deps" --reference "file://$work/ref" "file://$work/m-old" "$work/cache-v4" "$work/dest" \
  "$work/vpkg/v.tcz.dep" > "$work/allold.out" 2>&1 && result=0 || result=$?
expect "every mirror behind: an error" [ "$result" -ne 0 ]
expect "that names TC_HTTP and TC_REFERENCE as ways out" \
  grep -q 'TC_HTTP=yes' "$work/allold.out"
# A reference that can't be read: a warning, and the mirrors as before.
rm -rf "$work/dest" && mkdir -p "$work/dest"
"$KIT_DIR/bin/tcz-get-deps" --reference "file://$work/no-ref" "$vmirrors" "$work/cache-v5" "$work/dest" \
  "$work/vpkg/v.tcz.dep" > "$work/badref.out" 2>&1 && result=0 || result=$?
expect "an unreadable reference: no error" [ "$result" -eq 0 ]
expect "but a warning" grep -q "warning: could not read file://$work/no-ref/md5.db.gz" "$work/badref.out"

# A tree older than a .dep (gtk3-dev and libidn2-dev, December 20,
# 2026): m-stale's tree for top-app names mid-lib with old-leaf under
# it, but m-stale doesn't serve mid-lib, so mid-lib comes from m-fresh,
# whose mid-lib.tcz.dep names new-leaf. tce-load reads that .dep, so
# new-leaf must be copied too, and the run says why.
extension "$work/m-stale" top-app mid-lib
extension "$work/m-stale" old-leaf
printf 'top-app.tcz\n   mid-lib.tcz\n      old-leaf.tcz\n' > "$work/m-stale/top-app.tcz.tree"
extension "$work/m-fresh" mid-lib new-leaf
extension "$work/m-fresh" new-leaf
printf 'mid-lib.tcz\n   new-leaf.tcz\n' > "$work/m-fresh/mid-lib.tcz.tree"
rm -rf "$work/dest" "$work/spkg"
mkdir -p "$work/dest" "$work/spkg"
echo top-app.tcz > "$work/spkg/s.tcz.dep"
"$KIT_DIR/bin/tcz-get-deps" "file://$work/m-stale file://$work/m-fresh" "$work/cache-s" "$work/dest" \
  "$work/spkg/s.tcz.dep" > "$work/stale-tree.out" 2>&1 && result=0 || result=$?
expect "a tree older than a .dep it brings: no error" [ "$result" -eq 0 ]
expect "mid-lib's .dep is the one from the mirror it came from" \
  cmp -s "$work/m-fresh/mid-lib.tcz.dep" "$work/dest/mid-lib.tcz.dep"
expect "what that .dep names, and no tree did, is copied too" \
  cmp -s "$work/m-fresh/new-leaf.tcz" "$work/dest/new-leaf.tcz"
expect "and the run says why" \
  grep -q "mid-lib.tcz's .dep (from file://$work/m-fresh) names new-leaf.tcz, which no tree named" "$work/stale-tree.out"
expect "every extension is counted once: 4 from the mirror" \
  grep -q '4 extension(s) from the mirror' "$work/stale-tree.out"

[ "$status" -eq 0 ] || die "some checks failed."
say "all checks passed."
