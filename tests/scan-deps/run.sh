#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Tests tcz-scan-deps' three checks and its drafts for Tiny Core,
# with a mirror that's a directory (curl reads file:// URLs): its
# info.lst, dep.db.gz and provides.db.gz, an .info, and a core.gz
# with one library.
#
# app.tcz has plugin.so, made with as and ld, which has an SSE
# instruction and needs six libraries:
#   libc.so.6        in core.gz                     there
#   libthere.so.2    in there.tcz, in app's tree    there
#   libself.so.1     in app.tcz itself              there
#   libgone.so.1     in gone.tcz, not in the tree   missing, gone.tcz has it
#   libnowhere.so.9  nowhere                        missing
#   libold.so.3      only libold.so.4 in newer.tcz  missing, other version
# app's .dep names there.tcz, missing.tcz (not on the mirror) and
# alsa-modules-KERNEL.tcz (named after the kernel: left out);
# there.tcz's names deeper-missing.tcz. typo.tcz's .dep names
# "noext", which the mirror has as noext.tcz. clean.tcz has nothing
# to report. No network; "make check" runs it.
#
# usage: tests/scan-deps/run.sh
##################################################################

set -eu
PROG='scan-deps test'
here=$(cd "$(dirname "$0")" && pwd)
KIT_DIR=$(cd "$here/../.." && pwd)
# shellcheck source=SCRIPTDIR/../../lib/common.sh
. "$KIT_DIR/lib/common.sh"

need as binutils
need ld binutils
need mksquashfs squashfs-tools
need cpio cpio

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
status=0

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

# expect_not DESCRIPTION COMMAND...: COMMAND must fail.
expect_not()
{
  description=$1
  shift
  if "$@"; then
    echo "FAILED: $description"
    status=1
  else
    echo "ok: $description"
  fi
}

# The ELF files.
mkdir -p "$work/elf"
cd "$work/elf"
printf '.text\nf:\n  ret\n' > plain.s
printf '.text\ng:\n  movss %%xmm0, %%xmm1\n  ret\n' > sse.s
as --32 -o plain.o plain.s
as --32 -o sse.o sse.s
for lib in libc.so.6 libthere.so.2 libself.so.1 libgone.so.1 libnowhere.so.9 libold.so.3; do
  ld -m elf_i386 -shared -soname "$lib" -o "$lib" plain.o
done
ld -m elf_i386 -shared -o plugin.so sse.o \
  libc.so.6 libthere.so.2 libself.so.1 libgone.so.1 libnowhere.so.9 libold.so.3
ld -m elf_i386 -shared -o clean.so plain.o libc.so.6

# tcz NAME FILE...: DIR/NAME.tcz with each FILE in /usr/local/lib.
tcz()
{
  name=$1
  shift
  rm -rf "$work/root"
  mkdir -p "$work/root/usr/local/lib"
  cp "$@" "$work/root/usr/local/lib/"
  mksquashfs "$work/root" "$work/ext/$name.tcz" -noappend -all-root > /dev/null
}
mkdir -p "$work/ext"
tcz app plugin.so libself.so.1
tcz typo clean.so
tcz clean clean.so
# pcdev.tcz, alone in its own directory: a .pc file that requires
# there-mod (in there.tcz, in its tree: fine), other-mod (in gone.tcz,
# not in its tree), selfmod (its own .pc: fine) and priv-mod (in
# newer.tcz, from Requires.private); versions and a ${...} are skipped,
# and nomod, which no extension has, isn't reported.
mkdir -p "$work/pcext" "$work/pcroot/usr/local/lib/pkgconfig"
# shellcheck disable=SC2016
printf 'Name: pcdev\nVersion: 1\nRequires: there-mod >= 1.0, other-mod, selfmod\nRequires.private: priv-mod = 2 nomod ${foo}\n' \
  > "$work/pcroot/usr/local/lib/pkgconfig/pcdev.pc"
printf 'Name: selfmod\nVersion: 1\n' > "$work/pcroot/usr/local/lib/pkgconfig/selfmod.pc"
mksquashfs "$work/pcroot" "$work/pcext/pcdev.tcz" -noappend -all-root > /dev/null

# The mirror.
mkdir -p "$work/mirror"
cd "$work/mirror"
printf '%s.tcz\n' app there gone newer typo noext clean missing-tools pcdev > info.lst
printf 'Title:          app.tcz\nVersion:        1.2\nExtension_by:   tester\n' > app.tcz.info
cat > dep.db << 'EOF'
app.tcz
there.tcz
missing.tcz
alsa-modules-KERNEL.tcz

there.tcz
deeper-missing.tcz

gone.tcz

newer.tcz

typo.tcz
noext

noext.tcz

clean.tcz

pcdev.tcz
there.tcz

EOF
cat > provides.db << 'EOF'
there.tcz
/usr/local/lib/libthere.so.2
/usr/local/lib/pkgconfig/there-mod.pc

gone.tcz
usr/local/lib/libgone.so.1
usr/local/lib/pkgconfig/other-mod.pc

newer.tcz
/usr/local/lib/libold.so.4
/usr/local/lib/libold.so.4.0.1
/usr/local/lib/pkgconfig/priv-mod.pc

clean.tcz
/usr/local/lib/clean.so

EOF
gzip -9 dep.db provides.db
mkdir -p "$work/core/lib"
: > "$work/core/lib/libc.so.6"
(cd "$work/core" && find . | cpio -o -H newc 2> /dev/null) | gzip -9 > "$work/core.gz"

# scan CASE ARGS...: tcz-scan-deps with drafts in $work/CASE/, its
# output in $work/CASE.out.
scan()
{
  case_name=$1
  shift
  "$KIT_DIR/bin/tcz-scan-deps" --report "$work/$case_name" "$@" pentium2 "$work/ext" \
    > "$work/$case_name.out" 2>&1
}

# plain DRAFT: DRAFT without its backticks, as $work/plain.N, its
# name in $plain: the patterns below are easier to read without them.
plain_count=0
plain()
{
  plain_count=$((plain_count + 1))
  plain="$work/plain.$plain_count"
  tr -d '\140' < "$1" > "$plain"
}

scan all --mirror "file://$work/mirror" --cache "$work/cache" --base "$work/core.gz"
app="$work/all/app.tcz.md"
plain "$app"
app_text=$plain
plain "$work/all/typo.tcz.md"
typo_text=$plain
expect "a draft for app.tcz" [ -f "$app" ]
expect "a draft for typo.tcz" [ -f "$work/all/typo.tcz.md" ]
expect_not "no draft for clean.tcz, which has nothing to report" [ -f "$work/all/clean.tcz.md" ]
for index in info.lst dep.db.gz provides.db.gz; do
  expect "the mirror's $index is kept in --cache" [ -s "$work/cache/$index" ]
done
expect "app's title names its three problems" \
  grep -qx '# app.tcz has instructions an i486 doesn.t have, needs libraries its dependencies don.t bring and depends on extensions the mirror doesn.t have' "$app"
expect "its version and maintainer come from the mirror's .info" \
  grep -q 'Version: 1.2 (from its .info)' "$app"
expect "the SSE instruction is in the draft" grep -q '| /usr/local/lib/plugin.so | 1 | movss' "$app_text"
# "How to check" greps for the mnemonics the scan found, not a fixed
# SSE pattern: the same pattern counts a movss line and not a symbol
# of that name.
pattern=$(sed -n "s/.*| grep -cE '\(.*\)'\$/\1/p" "$app_text")
expect "the draft's check greps for the mnemonic found (movss)" [ "$pattern" = "[[:space:]](movss)([[:space:]]|\$)" ]
expect "and that pattern counts an instruction line" \
  [ "$(printf '  1000:\tmovss  %%xmm0,(%%eax)\n' | grep -cE "$pattern")" -eq 1 ]
expect_not "but not a call to a symbol of that name" \
  sh -c "printf '  1000:\tcall   2000 <movss>\n' | grep -qE '$pattern'"
expect "libgone.so.1 is missing, and gone.tcz has it" \
  grep -qF '| /usr/local/lib/plugin.so | libgone.so.1 | gone.tcz |' "$app_text"
expect "libnowhere.so.9 is missing, and no extension has it" \
  grep -qF '| /usr/local/lib/plugin.so | libnowhere.so.9 | none |' "$app_text"
expect "libold.so.3 is missing; libold.so.4 is another version (its full name isn't)" \
  grep -qF '| libold.so.3 | none; other versions: libold.so.4 (newer.tcz) |' "$app_text"
backtick=$(printf '\140')
expect "names in the draft are in backticks, other versions included" \
  grep -qF "${backtick}libold.so.4${backtick} (${backtick}newer.tcz${backtick})" "$app"
expect_not "libc.so.6 is in core.gz" grep -q 'libc.so.6' "$app"
expect_not "libthere.so.2 is in app's tree" grep -q 'libthere.so.2' "$app"
expect_not "libself.so.1 is in app.tcz" grep -q 'libself.so.1' "$app"
expect "it brings 2 extensions: there.tcz and the kernel's, not the missing ones" \
  grep -q 'nor the 2 extension(s) its .dep brings' "$app_text"
expect "app.tcz's .dep names missing.tcz, which isn't on the mirror; a name looks like it" \
  grep -qF '| app.tcz | missing.tcz | no; names with "missing": missing-tools.tcz |' "$app_text"
expect "there.tcz's .dep, in app's tree, names deeper-missing.tcz" \
  grep -qF '| there.tcz | deeper-missing.tcz | no, and no name has "deeper-missing" in it |' "$app_text"
expect_not "alsa-modules-KERNEL.tcz is left out" grep -q 'KERNEL' "$app"
expect "typo.tcz's .dep line \"noext\" lacks .tcz, and the mirror has noext.tcz" \
  grep -qF '| typo.tcz | noext | noext.tcz: the line lacks .tcz |' "$typo_text"
expect "typo.tcz has no library section" \
  [ "$(grep -c '^## ' "$work/all/typo.tcz.md")" -eq 3 ]
expect "the output says what was checked" \
  grep -q '2 of 3 extension(s) checked for instructions a Pentium II lacks, missing dependencies, missing libraries, missing pkg-config requirements' \
  "$work/all.out"
expect "and lists the findings" grep -q '  there.tcz.dep names deeper-missing.tcz' "$work/all.out"

scan cached --mirror "file://$work/no-mirror" --cache "$work/cache" --base "$work/core.gz"
plain "$work/cached/app.tcz.md"
expect "a second run reads the indexes from --cache" \
  grep -qF '| there.tcz | deeper-missing.tcz |' "$plain"

# Several mirrors, the first serving nothing: the indexes and the
# drafts come from the first that serves info.lst.
scan mirrors --mirror "file://$work/no-mirror file://$work/mirror" --cache "$work/cache-mirrors" \
  --base "$work/core.gz"
expect "several mirrors: the indexes come from the one that serves them" \
  cmp -s "$work/cache/dep.db.gz" "$work/cache-mirrors/dep.db.gz"
expect "and the draft names that mirror" \
  grep -q "from file://$work/mirror\$" "$work/mirrors/app.tcz.md"
expect "with the version from its .info" \
  grep -q 'Version: 1.2 (from its .info)' "$work/mirrors/app.tcz.md"
scan mirrors2 --mirror "file://$work/no-mirror" --mirror "file://$work/mirror" --cache "$work/cache-mirrors2" \
  --base "$work/core.gz"
expect "--mirror repeated is the same list" \
  cmp -s "$work/mirrors/app.tcz.md" "$work/mirrors2/app.tcz.md"

scan nobase --mirror "file://$work/mirror" --cache "$work/cache"
expect "without --base, no library check" \
  grep -q 'checked for instructions a Pentium II lacks, missing dependencies, missing pkg-config requirements have' "$work/nobase.out"
expect_not "and no library section" grep -q '^## Libraries' "$work/nobase/app.tcz.md"

scan nomirror
expect "without --mirror, only instructions are checked" \
  grep -q '1 of 3 extension(s) checked for instructions a Pentium II lacks have' "$work/nomirror.out"
expect "and the title says so" \
  grep -qx "# app.tcz has instructions an i486 doesn't have" "$work/nomirror/app.tcz.md"

# The same extensions at the i486 level: the draft says it straight,
# where the Pentium II level adds that an i486 doesn't have them either.
"$KIT_DIR/bin/tcz-scan-deps" --report "$work/i486" i486 "$work/ext" > "$work/i486.out" 2>&1
plain "$work/i486/app.tcz.md"
expect "at i486, the draft says: instructions an i486 doesn't have" \
  grep -qx "These files have instructions an i486 doesn't have:" "$plain"
expect "and asks for the machine in the example" grep -qF "on an i486 (NAME THE MACHINE OR THE EMULATOR)." "$plain"
expect "at pentium2, the draft adds: so an i486 doesn't either" \
  grep -qF "so an i486" "$app_text"
expect "the output names the level" \
  grep -q '1 of 3 extension(s) checked for instructions an i486 lacks have' "$work/i486.out"

# pkg-config requirements: pcdev.tcz alone in its directory.
"$KIT_DIR/bin/tcz-scan-deps" --report "$work/pc" --mirror "file://$work/mirror" --cache "$work/cache" \
  pentium2 "$work/pcext" > "$work/pc.out" 2>&1
plain "$work/pc/pcdev.tcz.md"
expect "pcdev.tcz: other-mod is required and gone.tcz has it" \
  grep -qF '| /usr/local/lib/pkgconfig/pcdev.pc | other-mod | gone.tcz |' "$plain"
expect "priv-mod, from Requires.private, is reported too (newer.tcz)" \
  grep -qF '| /usr/local/lib/pkgconfig/pcdev.pc | priv-mod | newer.tcz |' "$plain"
expect_not "there-mod is in the tree, so it isn't" grep -q 'there-mod' "$plain"
expect_not "selfmod is in pcdev.tcz itself" grep -q 'selfmod' "$plain"
expect_not "nomod, which no extension has, isn't reported" grep -q 'nomod' "$plain"
expect_not "a version test and a \${...} aren't modules" grep -qE '[|] (=|2|[$][{]foo[}]) [|]' "$plain"
expect "the output lists them" grep -q 'pcdev.pc requires other-mod (in gone.tcz)' "$work/pc.out"
expect "and the title says so" grep -q '^# pcdev.tcz.*pkg-config requirements' "$plain"

# --own-dir: your other package's extensions (LOCAL_DEP_DIRS) get the
# instruction scan, as a note with no draft, and which kit built them.
# --package-dep: an extension only the test's tree brings is labeled.
mkdir -p "$work/own-old" "$work/own-none" "$work/tree"
cp "$work/ext/app.tcz" "$work/own-old/ownlib.tcz"
cp "$work/ext/app.tcz" "$work/own-none/otherlib.tcz"
cp "$work/own-old/ownlib.tcz" "$work/own-none/otherlib.tcz" "$work/tree/"
cp "$work/ext/app.tcz" "$work/tree/testonly.tcz"
cp "$work/ext/app.tcz" "$work/tree/fromtree.tcz"
printf 'fromtree.tcz\n' > "$work/tree/ownlib.tcz.dep"
printf 'ownlib.tcz\n' > "$work/pkg.tcz.dep"
older=$(git -C "$KIT_DIR" rev-parse --short=12 HEAD~1 2> /dev/null || true)
if [ -n "$older" ]; then
  mkdir -p "$work/srcarch/own-1.0-src"
  printf 'own 1.0: the sources\n\npackage files  git abc\ntcz-kit        git %s, under kit/\n' "$older" \
    > "$work/srcarch/own-1.0-src/tcz-sources.txt"
  tar -czf "$work/own-old/own-1.0-src.tar.gz" -C "$work/srcarch" own-1.0-src
fi
"$KIT_DIR/bin/tcz-scan-deps" --report "$work/own" --own-dir "$work/own-old" --own-dir "$work/own-none" \
  --package-dep "$work/pkg.tcz.dep" --package-dep "$work/no-such.tcz.dep" i486 "$work/tree" > "$work/own.out" 2>&1
expect "--own-dir: its extension gets a note, by mnemonic" \
  grep -q "note: ownlib.tcz, your package's, has instructions an i486 lacks" "$work/own.out"
expect "with its count" grep -q '/usr/local/lib/plugin.so: 1' "$work/own.out"
expect_not "and no draft" [ -f "$work/own/ownlib.tcz.md" ]
expect "a release without a sources archive: which kit isn't recorded" \
  grep -q "own-none: it has no sources archive" "$work/own.out"
if [ -n "$older" ]; then
  expect "a release built with an older kit says so" \
    grep -q "own-old: built with an older tcz-kit ($older)" "$work/own.out"
fi
expect "the summary names them apart" grep -q "your packages' (LOCAL_DEP_DIRS), notes above, no draft: otherlib.tcz ownlib.tcz" "$work/own.out"
expect "--package-dep: an extension only the test brings is labeled" \
  grep -q "WARNING: testonly.tcz (only DEPS_SCAN_EXTRA brings it, the package doesn't)" "$work/own.out"
expect "one the package's tree brings (through ownlib.tcz's .dep) isn't" \
  grep -q "WARNING: fromtree.tcz has instructions" "$work/own.out"
expect "and the summary lists it" grep -q "only through DEPS_SCAN_EXTRA, not loaded by the package: testonly.tcz" "$work/own.out"
expect "own extensions aren't counted with the official ones" \
  grep -q "2 of 2 extension(s) checked" "$work/own.out"

scan only --only typo --mirror "file://$work/mirror" --cache "$work/cache" --base "$work/core.gz"
expect "--only typo: only typo.tcz is checked" [ "$(find "$work/only" -type f | wc -l)" -eq 1 ]

[ "$status" -eq 0 ] || die "some checks failed."
say "all checks passed."
