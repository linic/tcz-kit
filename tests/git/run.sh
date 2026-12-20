#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Tests tcz-git without the network: list on a lock file (git
# sources, odd values, two commits of one repository, none), fetch
# one commit of a local repository by its id (no history, a branch to
# clone, a second run that fetches nothing, a wrong commit), and
# archive. "make check" runs it.
#
# usage: tests/git/run.sh
##################################################################

set -eu
PROG='git test'
here=$(cd "$(dirname "$0")" && pwd)
KIT_DIR=$(cd "$here/../.." && pwd)
# shellcheck source=SCRIPTDIR/../../lib/common.sh
. "$KIT_DIR/lib/common.sh"
need git git

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
tool=$KIT_DIR/bin/tcz-git
status=0

# result DESCRIPTION STATUS. A condition is checked inside an if, so
# set -e doesn't end the test, without a word, at the first that fails.
result()
{
  if [ "$2" -eq 0 ]; then
    echo "ok: $1"
  else
    echo "FAILED: $1"
    status=1
  fi
}

# expect DESCRIPTION COMMAND...
expect()
{
  d=$1
  shift
  if "$@" > "$work/out" 2>&1; then
    result "$d" 0
  else
    result "$d" 1
    sed 's/^/    /' "$work/out"
  fi
}

# refuses DESCRIPTION PATTERN COMMAND...: it fails, saying PATTERN.
refuses()
{
  d=$1
  p=$2
  shift 2
  if "$@" > "$work/out" 2>&1; then
    result "$d (it succeeded)" 1
  elif grep -qE "$p" "$work/out"; then
    result "$d" 0
  else
    result "$d (no '$p' in:)" 1
    sed 's/^/    /' "$work/out"
  fi
}

c1=1111111111111111111111111111111111111111
c2=2222222222222222222222222222222222222222
cat > "$work/lock" <<LOCK
[[package]]
name = "gurk"
version = "0.9.0"
source = "git+https://github.com/boxdot/gurk-rs#$c1"

[[package]]
name = "libsignal-core"
version = "0.1.0"
source = "git+https://github.com/signalapp/libsignal?tag=v0.106.2#$c2"

[[package]]
name = "libsignal-protocol"
version = "0.1.0"
source = "git+https://github.com/signalapp/libsignal?tag=v0.106.2#$c2"

[[package]]
name = "rusqlite"
version = "0.30.0"
source = "git+https://github.com/boxdot/rusqlite.git?branch=x#$c1"

[[package]]
name = "memchr"
version = "2.8.3"
source = "registry+https://github.com/rust-lang/crates.io-index"
LOCK
"$tool" list "$work/lock" > "$work/list" || echo "FAILED: tcz-git list on the lock file"
expected="gurk-rs https://github.com/boxdot/gurk-rs $c1
libsignal https://github.com/signalapp/libsignal $c2
rusqlite https://github.com/boxdot/rusqlite.git $c1"
if [ "$(cat "$work/list")" = "$expected" ]; then result "list: one line per repository, sorted, without ?tag and .git's name" 0; else result "list: one line per repository, sorted, without ?tag and .git's name" 1; fi

printf '[[package]]\nname = "a"\nsource = "registry+https://github.com/rust-lang/crates.io-index"\n' > "$work/none"
expect "list: no git source, no output, no error" "$tool" list "$work/none"
if [ ! -s "$work/out" ]; then result "and nothing printed" 0; else result "and nothing printed" 1; fi

sed 's|https://github.com/signalapp/libsignal?tag=v0.106.2#2222222222222222222222222222222222222222|http://example.org/x y#2222222222222222222222222222222222222222|' \
  "$work/lock" > "$work/odd-url"
refuses "list: refuses an odd URL" "odd URL" "$tool" list "$work/odd-url"
sed "s|#$c2|#abc|" "$work/lock" > "$work/odd-commit"
refuses "list: refuses a commit that isn't 40 hex digits" "odd commit" "$tool" list "$work/odd-commit"
sed "0,/#$c2/s||#3333333333333333333333333333333333333333|" "$work/lock" > "$work/two"
refuses "list: refuses two commits of one repository" "more than one commit of: libsignal" "$tool" list "$work/two"

# A source repository with three commits, the first with a file that
# the last deletes. Fetching the second by its id must bring neither
# the first nor the third.
src=$work/src
git init --quiet "$src"
git -C "$src" config user.email t@example.org
git -C "$src" config user.name t
git -C "$src" config uploadpack.allowAnySHA1InWant true
echo old > "$src/old.txt"
git -C "$src" add old.txt
git -C "$src" commit --quiet -m one
echo hello > "$src/hello.txt"
git -C "$src" add hello.txt
git -C "$src" commit --quiet -m two
mid=$(git -C "$src" rev-parse HEAD)
git -C "$src" rm --quiet old.txt
git -C "$src" commit --quiet -m three

repo=$work/cache/src.git
expect "fetch: one commit by its id" "$tool" fetch "file://$src" "$mid" "$repo"
if [ "$(git -C "$repo" rev-parse --verify "$mid^{commit}")" = "$mid" ]; then result "the repository has it" 0; else result "the repository has it" 1; fi
if [ "$(git -C "$repo" rev-parse --is-shallow-repository)" = true ]; then result "and no history: it's shallow" 0; else result "and no history: it's shallow" 1; fi
if [ "$(git -C "$repo" rev-parse HEAD)" = "$mid" ]; then result "HEAD is on a branch at that commit" 0; else result "HEAD is on a branch at that commit" 1; fi
git clone --quiet "$repo" "$work/clone" 2> /dev/null
if [ "$(cat "$work/clone/hello.txt")" = hello ] && [ -f "$work/clone/old.txt" ]; then result "git clone of it checks the commit out (both files)" 0; else result "git clone of it checks the commit out (both files)" 1; fi
if [ ! -e "$repo.part" ]; then result "no .part left" 0; else result "no .part left" 1; fi

# A second run must not touch the network: the source is gone.
mv "$src" "$work/src.away"
expect "fetch again: the repository has the commit, nothing is fetched" \
  "$tool" fetch "file://$src" "$mid" "$repo"
if grep -q 'has ' "$work/out"; then result "and it says so" 0; else result "and it says so" 1; fi
mv "$work/src.away" "$src"

refuses "fetch: a commit the server doesn't have" "can't fetch" \
  "$tool" fetch "file://$src" 9999999999999999999999999999999999999999 "$work/cache/nope.git"
if [ ! -e "$work/cache/nope.git" ] && [ ! -e "$work/cache/nope.git.part" ]; then result "and leaves nothing behind" 0; else result "and leaves nothing behind" 1; fi
refuses "fetch: a tag or branch name isn't a commit id" "isn't a full commit id" \
  "$tool" fetch "file://$src" main "$work/cache/main.git"

expect "archive: the files of the commit, under NAME/" "$tool" archive "$repo" "$mid" src "$work/src.tar"
if [ "$(tar -tf "$work/src.tar" | sort | tr '\n' ' ')" = "src/ src/hello.txt src/old.txt " ]; then result "the tar holds src/hello.txt and src/old.txt" 0; else result "the tar holds src/hello.txt and src/old.txt" 1; fi
refuses "archive: a commit that isn't in the repository" "isn't in" \
  "$tool" archive "$repo" 9999999999999999999999999999999999999999 src "$work/x.tar"
if [ ! -e "$work/x.tar" ] && [ ! -e "$work/x.tar.part" ]; then result "and writes no tar" 0; else result "and writes no tar" 1; fi
refuses "archive: refuses an odd name" "odd name" "$tool" archive "$repo" "$mid" '../x' "$work/y.tar"

[ "$status" -eq 0 ] || die "some checks failed."
say "all checks passed."
