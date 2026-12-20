#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Tests keeping the unstripped programs: tcz-normalize --keep-symbols
# saves a copy of each file it strips, and none of one already
# stripped; tcz-symbols checks each copy against what ships and packs
# them, the same bytes twice. It refuses a copy of another build, a
# copy already stripped, two copies of one program that differ, and a
# copy whose code ships at two paths when its name says neither. A
# copy laid out another way than / (a flat directory, one NAME.symbols
# file) goes in the archive at its program's path. With no copy, no
# archive. A small C program compiled with this machine's gcc stands
# for a package's (any ELF will do). Skipped without gcc. "make check"
# runs it.
#
# usage: tests/symbols/run.sh
##################################################################

set -eu
PROG='symbols test'
here=$(cd "$(dirname "$0")" && pwd)
KIT_DIR=$(cd "$here/../.." && pwd)
# shellcheck source=SCRIPTDIR/../../lib/common.sh
. "$KIT_DIR/lib/common.sh"

if ! command -v gcc > /dev/null 2>&1; then
  say "skipped: no gcc, to make a program to strip."
  exit 0
fi
need objcopy binutils
need xz xz-utils

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
normalize="$KIT_DIR/bin/tcz-normalize"
symbols="$KIT_DIR/bin/tcz-symbols"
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

# expect DESCRIPTION COMMAND...: the command succeeds.
expect()
{
  description=$1
  shift
  if "$@"; then result "$description" 0; else result "$description" 1; fi
}

# expect_fails DESCRIPTION OUTFILE COMMAND...: the command fails, with
# everything it printed in OUTFILE.
expect_fails()
{
  description=$1
  out=$2
  shift 2
  if "$@" > "$out" 2>&1; then result "$description" 1; else result "$description" 0; fi
}

# has_symtab FILE: FILE still has its symbol table.
has_symtab()
{
  readelf -S "$1" | grep -q '\.symtab'
}

printf '#include <stdio.h>\nint greet(void) { return puts("hello"); }\nint main(void) { return greet() < 0; }\n' > "$work/hello.c"
gcc -O2 -o "$work/hello" "$work/hello.c"
gcc -O0 -o "$work/hello-O0" "$work/hello.c"
# Another program, stripped: its code isn't hello's, so it can't be
# taken for it.
printf 'int main(void) { return 3; }\n' > "$work/other.c"
gcc -O2 -s -o "$work/already" "$work/other.c"

# The stage of one extension: a program, one already stripped, a script.
ext=$work/stage/foo
mkdir -p "$ext/usr/local/bin"
cp "$work/hello" "$ext/usr/local/bin/hello"
cp "$work/already" "$ext/usr/local/bin/already"
printf '#!/bin/sh\necho hi\n' > "$ext/usr/local/bin/script"
chmod 755 "$ext/usr/local/bin/"*
"$normalize" --keep-symbols "$work/keep" "$ext" foo > "$work/normalize.out" 2>&1
expect "tcz-normalize --keep-symbols: the copy, at its path" [ -f "$work/keep/usr/local/bin/hello" ]
expect "with its symbol table" has_symtab "$work/keep/usr/local/bin/hello"
stripped=yes
if has_symtab "$ext/usr/local/bin/hello"; then stripped=no; fi
expect "and the shipped program stripped" [ "$stripped" = yes ]
expect "no copy of a program already stripped" [ ! -e "$work/keep/usr/local/bin/already" ]
expect "nor of a script" [ ! -e "$work/keep/usr/local/bin/script" ]

expect "tcz-symbols packs the copy" \
  "$symbols" "$work/out/a.tar.xz" 1700000000 "$work/stage" "$work/keep" "$work/nowhere"
expect "the archive holds usr/local/bin/hello" \
  [ "$(tar -tJf "$work/out/a.tar.xz" | grep -v '/$')" = usr/local/bin/hello ]
mkdir "$work/x"
tar -xJf "$work/out/a.tar.xz" -C "$work/x"
expect "with its symbols" has_symtab "$work/x/usr/local/bin/hello"
"$symbols" "$work/out/b.tar.xz" 1700000000 "$work/stage" "$work/keep" > /dev/null 2>&1
expect "the same bytes twice" cmp -s "$work/out/a.tar.xz" "$work/out/b.tar.xz"

mkdir -p "$work/other/usr/local/bin"
cp "$work/hello-O0" "$work/other/usr/local/bin/hello"
expect_fails "a copy of another build: refused" "$work/other.out" \
  "$symbols" "$work/out/c.tar.xz" 1700000000 "$work/stage" "$work/other"
expect "saying no shipped program has its code" grep -q 'no program in .* has its code' "$work/other.out"
expect "and no archive left" [ ! -e "$work/out/c.tar.xz" ]
# Two copies of one program, the same code, other bytes (a section
# added): refused.
mkdir -p "$work/twin/usr/local/bin"
printf 'x' > "$work/note.bin"
objcopy --add-section .note.extra="$work/note.bin" "$work/keep/usr/local/bin/hello" "$work/twin/usr/local/bin/hello"
expect_fails "two copies of one program that differ: refused" "$work/two.out" \
  "$symbols" "$work/out/c.tar.xz" 1700000000 "$work/stage" "$work/keep" "$work/twin"
expect "saying so" grep -q 'two copies that differ' "$work/two.out"
# A copy already stripped: refused, it would add nothing.
mkdir -p "$work/bare/usr/local/bin"
cp "$work/already" "$work/bare/usr/local/bin/already"
expect_fails "a copy with no symbol table: refused" "$work/bare.out" \
  "$symbols" "$work/out/c.tar.xz" 1700000000 "$work/stage" "$work/bare"
expect "saying it's stripped already" grep -q 'stripped already' "$work/bare.out"

# Other layouts, matched by code: a flat directory (symbols/hello-flat)
# and one file (hello.symbols, as the Rust packages keep): each goes in
# the archive at the shipped program's path.
mkdir -p "$work/flat"
cp "$work/keep/usr/local/bin/hello" "$work/flat/hello-flat"
expect "a flat directory: packed" \
  "$symbols" "$work/out/e.tar.xz" 1700000000 "$work/stage" "$work/flat"
expect "at the shipped program's path" \
  [ "$(tar -tJf "$work/out/e.tar.xz" | grep -v '/$')" = usr/local/bin/hello ]
cp "$work/keep/usr/local/bin/hello" "$work/hello.symbols"
expect "one file, NAME.symbols: packed" \
  "$symbols" "$work/out/f.tar.xz" 1700000000 "$work/stage" "$work/hello.symbols"
expect "at the shipped program's path too" \
  [ "$(tar -tJf "$work/out/f.tar.xz" | grep -v '/$')" = usr/local/bin/hello ]
expect "the kit's copy and the package's, the same program: one entry" \
  "$symbols" "$work/out/g.tar.xz" 1700000000 "$work/stage" "$work/keep" "$work/hello.symbols"
expect "the same archive as the kit's copy alone" cmp -s "$work/out/a.tar.xz" "$work/out/g.tar.xz"

# The same code shipped at two paths: a copy laid out like / goes with
# its own path, a copy named otherwise can't say which: refused.
mkdir -p "$work/stage/bar/usr/local/bin"
cp "$ext/usr/local/bin/hello" "$work/stage/bar/usr/local/bin/hello2"
expect "the same code at two paths: a copy at one of them goes there" \
  "$symbols" "$work/out/h.tar.xz" 1700000000 "$work/stage" "$work/keep"
expect_fails "a copy named neither: refused" "$work/amb.out" \
  "$symbols" "$work/out/i.tar.xz" 1700000000 "$work/stage" "$work/flat"
expect "saying the code ships at more than one path" grep -q 'more than one path' "$work/amb.out"
# A flat copy named like one of the paths goes there (crispy-doom-tcz's
# setup programs: one program under four names, one copy for each).
mkdir -p "$work/flatnamed"
cp "$work/keep/usr/local/bin/hello" "$work/flatnamed/hello2"
expect "the same code at two paths: a flat copy named like one goes there" \
  "$symbols" "$work/out/j.tar.xz" 1700000000 "$work/stage" "$work/flatnamed"
expect "at that path" \
  [ "$(tar -tJf "$work/out/j.tar.xz" | grep -v '/$')" = usr/local/bin/hello2 ]
rm -rf "$work/stage/bar"

# A program staged under two names that are hard links of one file
# (git-tcz's git): its copy is in the archive under both, as hard links.
mkdir -p "$ext/usr/local/lib/core"
ln "$ext/usr/local/bin/hello" "$ext/usr/local/lib/core/hello-link"
expect "a program with two hard-linked names: packed" \
  "$symbols" "$work/out/k.tar.xz" 1700000000 "$work/stage" "$work/keep"
mkdir "$work/k"
tar -xJf "$work/out/k.tar.xz" -C "$work/k"
expect "under both names" test -f "$work/k/usr/local/bin/hello" -a -f "$work/k/usr/local/lib/core/hello-link"
expect "as one file (a hard link)" [ "$(stat -c %i "$work/k/usr/local/bin/hello")" = "$(stat -c %i "$work/k/usr/local/lib/core/hello-link")" ]
expect "with its symbols" has_symtab "$work/k/usr/local/lib/core/hello-link"
rm -rf "$ext/usr/local/lib"

mkdir "$work/empty"
"$symbols" "$work/out/d.tar.xz" 1700000000 "$work/stage" "$work/empty" > "$work/empty.out" 2>&1
expect "no copy: no archive" [ ! -e "$work/out/d.tar.xz" ]
expect "and a line saying so" grep -q 'no unstripped copies to keep' "$work/empty.out"

[ "$status" -eq 0 ] || die "some checks failed."
say "all checks passed."
