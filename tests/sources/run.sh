#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Tests tcz-sources without the network, on a small package made here
# (a git repository with a tracked file, an uncommitted change, an
# untracked file and downloads in cache/) and a small kit next to it:
# what goes in the archive, under which paths, that two runs give the
# same bytes, and what it refuses. Then, in the unpacked archive,
# where there's no git: the same archive again, or a list of what
# changed. A package with its own kit/ built with another kit. And
# submodules two levels deep.
# "make check" runs it.
#
# usage: tests/sources/run.sh
##################################################################

set -eu
PROG='sources test'
here=$(cd "$(dirname "$0")" && pwd)
KIT_DIR=$(cd "$here/../.." && pwd)
# shellcheck source=SCRIPTDIR/../../lib/common.sh
. "$KIT_DIR/lib/common.sh"
need git git

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
sources="$KIT_DIR/bin/tcz-sources"
status=0

# result DESCRIPTION STATUS
result()
{
  if [ "$2" -eq 0 ]; then
    echo "ok: $1"
  else
    echo "FAILED: $1"
    status=1
  fi
}

# expect DESCRIPTION COMMAND...: the command succeeds.
expect()
{
  description=$1
  shift
  if "$@" > /dev/null 2>&1; then result "$description" 0; else result "$description" 1; fi
}

# expect_not DESCRIPTION COMMAND...: the command fails (a grep that
# finds nothing).
expect_not()
{
  description=$1
  shift
  if "$@" > /dev/null 2>&1; then result "$description" 1; else result "$description" 0; fi
}

# expect_fails DESCRIPTION COMMAND...: the command fails.
expect_fails()
{
  description=$1
  shift
  if "$@" > /dev/null 2>&1; then result "$description" 1; else result "$description" 0; fi
}

# commit DIR: a commit of everything in DIR, as a test author.
commit()
{
  git -C "$1" add -A
  git -C "$1" -c user.name=test -c user.email=test@example.org commit -q -m test
}

git init -q "$work/kit"
echo "include me" > "$work/kit/tcz.mk"
commit "$work/kit"

git init -q "$work/foo-tcz"
cd "$work/foo-tcz"
mkdir -p tools cache
printf 'NAME = foo\n' > config.mk
printf '#!/bin/sh\necho compile\n' > tools/compile.sh
chmod 755 tools/compile.sh
printf 'cache/\n' > .gitignore
commit .
echo "changed, not committed" >> config.mk
echo "not tracked" > notes.txt
echo "upstream source" > cache/foo-1.0.tar.gz
# A crates directory, with what tcz-crates and tcz-fetch leave behind:
# a download cut short, and one whose hash was wrong.
mkdir -p cache/crates-1.0
echo "a crate" > cache/crates-1.0/a-1.0.crate
echo "half" > cache/crates-1.0/b-1.0.crate.part
echo "wrong" > cache/crates-1.0/c-1.0.crate.rejected

expect "it writes the archive" \
  "$sources" "$work/a.tar.gz" foo 1.0 1764547200 ../kit cache/foo-1.0.tar.gz cache/crates-1.0
sleep 1
"$sources" "$work/b.tar.gz" foo 1.0 1764547200 ../kit cache/foo-1.0.tar.gz cache/crates-1.0 > /dev/null
expect "a second run gives the same bytes" cmp "$work/a.tar.gz" "$work/b.tar.gz"

tar -tzf "$work/a.tar.gz" > "$work/list"
TZ=UTC tar -tzvf "$work/a.tar.gz" > "$work/verbose"
tar -xzOf "$work/a.tar.gz" foo-1.0-src/config.mk > "$work/config.mk"
tar -xzOf "$work/a.tar.gz" foo-1.0-src/tcz-sources.txt > "$work/tcz-sources.txt"
sed -n '/^Files (sha256)/,$p' "$work/tcz-sources.txt" > "$work/tcz-sources.txt.files"
expect_not "everything is under foo-1.0-src/" grep -v "^foo-1.0-src/" "$work/list"
expect "the tracked files" grep -qx 'foo-1.0-src/tools/compile.sh' "$work/list"
expect "the download, at its path" grep -qx 'foo-1.0-src/cache/foo-1.0.tar.gz' "$work/list"
expect "the kit, under kit/" grep -qx 'foo-1.0-src/kit/tcz.mk' "$work/list"
expect "and tcz-sources.txt" grep -qx 'foo-1.0-src/tcz-sources.txt' "$work/list"
expect_not "not the untracked file" grep -q "notes.txt" "$work/list"
expect "the working copy's version of a changed file" grep -q "not committed" "$work/config.mk"
expect "the execute bit kept, root as owner" \
  grep -qE '^-rwxr-xr-x 0/0 .* foo-1.0-src/tools/compile.sh$' "$work/verbose"
expect_not "every date the epoch (2025-12-01 00:00 UTC)" grep -v " 2025-12-01 00:00 " "$work/verbose"
expect "tcz-sources.txt has the download's sha256" \
  grep -q "$(sha256_of cache/foo-1.0.tar.gz)  cache/foo-1.0.tar.gz" "$work/tcz-sources.txt"
expect "and says the copy has uncommitted changes" \
  grep -q "^package files  git .*-dirty" "$work/tcz-sources.txt"
expect "the crates directory's crate" grep -qx 'foo-1.0-src/cache/crates-1.0/a-1.0.crate' "$work/list"
expect_not "not a download cut short (*.part)" grep -q 'b-1.0.crate.part' "$work/list"
expect_not "nor one tcz-fetch refused (*.rejected)" grep -q 'c-1.0.crate.rejected' "$work/list"
expect "tcz-sources.txt lists the files, with their sha256" \
  grep -q "$(sha256_of tools/compile.sh)  tools/compile.sh" "$work/tcz-sources.txt"
expect "the kit's included" grep -q "  [0-9a-f]*  kit/tcz.mk$" "$work/tcz-sources.txt"
expect_not "the downloads are in their own list only" \
  grep -q "^  [0-9a-f]*  cache/foo-1.0.tar.gz" "$work/tcz-sources.txt.files"

# The unpacked archive: no git; make there runs tcz-sources too.
mkdir "$work/unpacked"
tar -xzf "$work/a.tar.gz" -C "$work/unpacked"
cd "$work/unpacked/foo-1.0-src"
expect "in the unpacked archive, without git, it writes an archive" \
  "$sources" "$work/again.tar.gz" foo 1.0 1764547200 kit cache/foo-1.0.tar.gz cache/crates-1.0
expect "the same, byte for byte" cmp "$work/a.tar.gz" "$work/again.tar.gz"
echo "edited after unpacking" >> tools/compile.sh
rm cache/crates-1.0/a-1.0.crate
echo "a newer crate" > cache/crates-1.0/a-1.1.crate
"$sources" "$work/edited.tar.gz" foo 1.0 1764547200 kit cache/foo-1.0.tar.gz cache/crates-1.0 \
  > /dev/null 2>&1
tar -xzOf "$work/edited.tar.gz" foo-1.0-src/tcz-sources.txt > "$work/edited.txt"
expect "with a change, tcz-sources.txt says it was rebuilt without git" \
  grep -q '^Rebuilt without git, from the archive these lines describe' "$work/edited.txt"
expect "keeps the archive's commits" grep -q '^package files  git .*-dirty' "$work/edited.txt"
expect "and lists the changed file" grep -qx '  changed  tools/compile.sh' "$work/edited.txt"
expect "the missing one" grep -qx '  missing  cache/crates-1.0/a-1.0.crate' "$work/edited.txt"
expect "and the added one" grep -qx '  added    cache/crates-1.0/a-1.1.crate' "$work/edited.txt"
tar -tzf "$work/edited.tar.gz" > "$work/edited.list"
expect_not "a file not in the list, untracked, stays out" grep -q 'notes.txt' "$work/edited.list"
sed -i '/^Files (sha256)/,$d' tcz-sources.txt
expect_fails "an archive whose tcz-sources.txt lists no files (an older kit): an error" \
  "$sources" "$work/old.tar.gz" foo 1.0 1764547200 kit cache/foo-1.0.tar.gz

# A package with its own kit/, built with another kit (make
# KIT=../kit): the kit used replaces kit/, a file only the package's
# kit/ has included.
git init -q "$work/bar-tcz"
cd "$work/bar-tcz"
mkdir kit
echo "the package's own kit" > kit/tcz.mk
echo "gone from the other kit" > kit/old-only.sh
printf 'NAME = bar\n' > config.mk
commit .
"$sources" "$work/bar.tar.gz" bar 1.0 1764547200 ../kit > /dev/null 2>&1
tar -tzf "$work/bar.tar.gz" > "$work/bar.list"
tar -xzOf "$work/bar.tar.gz" bar-1.0-src/kit/tcz.mk > "$work/bar-tcz.mk"
tar -xzOf "$work/bar.tar.gz" bar-1.0-src/tcz-sources.txt > "$work/bar.txt"
expect "KIT=../kit: the kit used is under kit/" grep -qx 'include me' "$work/bar-tcz.mk"
expect_not "and nothing of the package's own kit/ stays" grep -q 'old-only.sh' "$work/bar.list"
expect "tcz-sources.txt says so" grep -q "^tcz-kit  .*in place of the package's own (built with KIT=../kit)" "$work/bar.txt"

# A file git doesn't track is left out, with a warning naming it; an
# ignored one isn't named (1991-tcz's release, made before its first
# commit, had none of its files).
git init -q "$work/new-tcz"
cd "$work/new-tcz"
printf 'cache/\n' > .gitignore
git add .gitignore
printf 'NAME = new\n' > config.mk
mkdir cache && echo download > cache/big.tar.gz
"$sources" "$work/new.tar.gz" new 1.0 1764547200 ../kit > "$work/new.out" 2>&1
expect "before the first commit: a warning that config.mk is left out" \
  grep -q "WARNING: 1 file(s) git doesn't track are left out of the archive" "$work/new.out"
expect "naming it" grep -qx '  config.mk' "$work/new.out"
expect_not "not the ignored cache/" grep -q 'big.tar.gz' "$work/new.out"
expect_not "and config.mk isn't in the archive" sh -c "tar -tzf '$work/new.tar.gz' | grep -q config.mk"
git add config.mk
"$sources" "$work/new2.tar.gz" new 1.0 1764547200 ../kit > "$work/new2.out" 2>&1
expect_not "added (not committed yet): no warning" grep -q WARNING "$work/new2.out"
expect "and it's in the archive" sh -c "tar -tzf '$work/new2.tar.gz' | grep -q 'new-1.0-src/config.mk'"
cd "$work/foo-tcz"

# --local DIR: another package's release, which the build looks in
# (LOCAL_DEP_DIRS). Its extensions' md5s are listed, not packed; in
# the unpacked archive, without that release, the archive's lines stay.
mkdir -p "$work/other-release"
echo "other's library" > "$work/other-release/libother.tcz"
echo "its .dep" > "$work/other-release/libother.tcz.dep"
cd "$work/foo-tcz"
expect "--local: it writes the archive" \
  "$sources" --local ../other-release "$work/l.tar.gz" foo 1.0 1764547200 ../kit cache/foo-1.0.tar.gz
tar -xzOf "$work/l.tar.gz" foo-1.0-src/tcz-sources.txt > "$work/l.txt"
other_md5=$(md5sum "$work/other-release/libother.tcz" | cut -d ' ' -f 1)
expect "tcz-sources.txt lists the other release's extension, with its md5" \
  grep -qx "  $other_md5  ../other-release/libother.tcz" "$work/l.txt"
expect_not "only the .tcz" grep -q 'libother.tcz.dep' "$work/l.txt"
expect_not "and the archive doesn't hold it" sh -c "tar -tzf '$work/l.tar.gz' | grep -q libother"
mkdir "$work/l-unpacked"
tar -xzf "$work/l.tar.gz" -C "$work/l-unpacked"
mv "$work/other-release" "$work/other-release.away"
cd "$work/l-unpacked/foo-1.0-src"
expect "unpacked, without the other release: the same archive" \
  "$sources" --local ../other-release "$work/l2.tar.gz" foo 1.0 1764547200 kit cache/foo-1.0.tar.gz
expect "byte for byte (the archive's lines kept)" cmp "$work/l.tar.gz" "$work/l2.tar.gz"
mv "$work/other-release.away" "$work/other-release"
# ../other-release from the unpacked archive, with another build in it.
mkdir -p "$work/l-unpacked/other-release"
echo "a newer build" > "$work/l-unpacked/other-release/libother.tcz"
"$sources" --local ../other-release "$work/l3.tar.gz" foo 1.0 1764547200 kit cache/foo-1.0.tar.gz \
  > /dev/null 2>&1
tar -xzOf "$work/l3.tar.gz" foo-1.0-src/tcz-sources.txt > "$work/l3.txt"
expect "a different release there is listed as a change" \
  grep -qx '  changed  ../other-release/libother.tcz' "$work/l3.txt"
cd "$work/foo-tcz"

expect_fails "it refuses a download that's missing" \
  "$sources" "$work/c.tar.gz" foo 1.0 1764547200 ../kit cache/missing.tar.gz
expect_fails "a path outside the package" \
  "$sources" "$work/c.tar.gz" foo 1.0 1764547200 ../kit ../kit/tcz.mk
expect_fails "an epoch that isn't a number" \
  "$sources" "$work/c.tar.gz" foo 1.0 yesterday ../kit
mkdir "$work/not-git"
cd "$work/not-git"
expect_fails "and a directory git doesn't track" \
  "$sources" "$work/c.tar.gz" foo 1.0 1764547200 ../kit

# Submodules, and a submodule's submodule (1991-tcz has udp-peers-tcz,
# which has kit and p2pcom): each repository is asked for its own
# files, so the archive holds all three levels. One not checked out
# stops the archive, rather than leaving its files out.
git init -q "$work/inner"
echo "inner file" > "$work/inner/inner.txt"
commit "$work/inner"
git init -q "$work/middle"
echo "middle file" > "$work/middle/middle.txt"
commit "$work/middle"
git -C "$work/middle" -c protocol.file.allow=always submodule add -q "$work/inner" inner > /dev/null 2>&1
commit "$work/middle"
git init -q "$work/outer"
echo "outer file" > "$work/outer/outer.txt"
commit "$work/outer"
git -C "$work/outer" -c protocol.file.allow=always submodule add -q "$work/middle" middle > /dev/null 2>&1
git -C "$work/outer" -c protocol.file.allow=always submodule update -q --init --recursive > /dev/null 2>&1
commit "$work/outer"
cd "$work/outer"
expect "submodules two levels deep: it writes the archive" \
  "$sources" "$work/nested.tar.gz" outer 1.0 1764547200 ../kit
tar -tzf "$work/nested.tar.gz" > "$work/nested.list"
expect "the package's own file" grep -qx 'outer-1.0-src/outer.txt' "$work/nested.list"
expect "the submodule's" grep -qx 'outer-1.0-src/middle/middle.txt' "$work/nested.list"
expect "and its submodule's" grep -qx 'outer-1.0-src/middle/inner/inner.txt' "$work/nested.list"
expect_not "no submodule listed as a file" grep -qx 'outer-1.0-src/middle/inner' "$work/nested.list"
# The inner one not checked out: an error that says so, no archive.
mv middle/inner "$work/inner-away"
mkdir middle/inner
expect_fails "a submodule not checked out: an error, not an archive without it" \
  "$sources" "$work/nested2.tar.gz" outer 1.0 1764547200 ../kit
expect "and no archive" [ ! -e "$work/nested2.tar.gz" ]
"$sources" "$work/nested2.tar.gz" outer 1.0 1764547200 ../kit > "$work/nested2.out" 2>&1 || true
expect "the error names the submodule and git submodule update" \
  grep -q "inner is a submodule git doesn't descend into: run 'git submodule update --init --recursive'" "$work/nested2.out"
rmdir middle/inner
mv "$work/inner-away" middle/inner
cd "$work/foo-tcz"

if [ "$status" -eq 0 ]; then
  say "all checks passed."
else
  say "some checks FAILED."
fi
exit "$status"
