#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Tests tcz-fetch without the network, with file:// URLs (curl reads
# them): one URL; a file already there; mirrors tried in order after
# a failed download or another file; every URL wrong; and no hash yet,
# which prints the hash to pin. Then Tiny Core's mirrors: tcz-get-
# tinycore with several bases (one serving nothing, one other bytes,
# one archive/ only), and tcz.mk's lists (TC_MIRRORS, TC_HTTP,
# TC_BASES, TCZ_BASES, a package still setting TC_MIRROR). "make
# check" runs it.
#
# usage: tests/fetch/run.sh
##################################################################

set -eu
PROG='fetch test'
here=$(cd "$(dirname "$0")" && pwd)
KIT_DIR=$(cd "$here/../.." && pwd)
# shellcheck source=SCRIPTDIR/../../lib/common.sh
. "$KIT_DIR/lib/common.sh"
need curl curl

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fetch="$KIT_DIR/bin/tcz-fetch"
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

# expect_into DESCRIPTION OUTFILE COMMAND...: the command succeeds,
# with everything it printed in OUTFILE.
expect_into()
{
  description=$1
  out=$2
  shift 2
  if "$@" > "$out" 2>&1; then result "$description" 0; else result "$description" 1; fi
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

mkdir -p "$work/good" "$work/bad"
echo "the file" > "$work/good/file.tar.gz"
echo "another file" > "$work/bad/file.tar.gz"
sha=$(sha256_of "$work/good/file.tar.gz")
good="file://$work/good/file.tar.gz"
bad="file://$work/bad/file.tar.gz"
missing="file://$work/missing/file.tar.gz"

expect "one URL: downloaded and verified" "$fetch" "$good" "$work/one/file.tar.gz" "$sha"
expect "it's there" test -f "$work/one/file.tar.gz"
expect "a second run needs no URL that works" "$fetch" "$missing" "$work/one/file.tar.gz" "$sha"

expect_into "a failed download, then a mirror: verified" "$work/two.out" \
  "$fetch" "$missing" "$work/two/file.tar.gz" "$sha" "$good"
expect "and it said the first failed" grep -q "download failed: $missing" "$work/two.out"

expect_into "another file, then a mirror: verified" "$work/three.out" \
  "$fetch" "$bad" "$work/three/file.tar.gz" "$sha" "$good"
expect "with the right bytes" grep -qx "the file" "$work/three/file.tar.gz"
expect "and no .rejected left behind" test ! -e "$work/three/file.tar.gz.rejected"

expect_fails "every URL wrong: it fails" "$work/four.out" \
  "$fetch" "$bad" "$work/four/file.tar.gz" "$sha" "$missing"
expect "and keeps nothing under the file's name" test ! -e "$work/four/file.tar.gz"
expect "but the other file as .rejected" test -f "$work/four/file.tar.gz.rejected"
expect "and lists each URL" grep -q "failed:   $missing" "$work/four.out"

expect_fails "no hash yet: it fails" "$work/five.out" "$fetch" "$good" "$work/five/file.tar.gz" ""
expect "and prints the hash to pin" grep -q "got:      $sha from $good" "$work/five.out"

# Tiny Core's mirrors, as trees in directories. none serves nothing;
# other has 17.x/x86/release/ with other bytes (as when release/ holds
# 17.2); archived has the right ones in archive/17.1/ only.
dist=17.x/x86/release/distribution_files
arch=17.x/x86/archive/17.1/distribution_files
mkdir -p "$work/tc/other/$dist" "$work/tc/archived/$arch"
echo "a newer kernel" > "$work/tc/other/$dist/vmlinuz"
echo "a newer core" > "$work/tc/other/$dist/core.gz"
echo "the 17.1 kernel" > "$work/tc/archived/$arch/vmlinuz"
echo "the 17.1 core" > "$work/tc/archived/$arch/core.gz"
ksha=$(sha256_of "$work/tc/archived/$arch/vmlinuz")
csha=$(sha256_of "$work/tc/archived/$arch/core.gz")
bases="file://$work/tc/none file://$work/tc/other file://$work/tc/archived"
expect_into "tcz-get-tinycore, several bases: verified" "$work/tc.out" \
  "$KIT_DIR/bin/tcz-get-tinycore" 17.1 x86 "$work/tc/out" "$ksha" "$csha" "$bases"
expect "the kernel with the pinned bytes, from the third base's archive/" \
  cmp -s "$work/tc/archived/$arch/vmlinuz" "$work/tc/out/vmlinuz"
expect "core.gz too" cmp -s "$work/tc/archived/$arch/core.gz" "$work/tc/out/core.gz"
expect "the base that serves nothing was tried" \
  grep -q "download failed: file://$work/tc/none/$dist/vmlinuz" "$work/tc.out"
expect "the one with other bytes was passed over" \
  grep -q "sha256 mismatch: file://$work/tc/other/$dist/vmlinuz" "$work/tc.out"
rm -rf "$work/tc/out"
expect_fails "no base with the pinned bytes: it fails" "$work/tc-bad.out" \
  "$KIT_DIR/bin/tcz-get-tinycore" 17.1 x86 "$work/tc/out" "$ksha" "$csha" "file://$work/tc/other"
expect "and says what to check" grep -q "no copy of vmlinuz with sha256 $ksha on the mirrors" "$work/tc-bad.out"
expect_fails "no base at all: it fails" "$work/tc-none.out" \
  "$KIT_DIR/bin/tcz-get-tinycore" 17.1 x86 "$work/tc/out" "$ksha" "$csha" ""

# tcz.mk's lists, as the example package sees them. show.mk adds a
# target that prints the variable named SHOW: "show TC_BASES ARGS..."
cat > "$work/show.mk" <<'MAKE'
show: ; @echo $($(SHOW))
MAKE
show()
{
  name=$1
  shift
  make -s -C "$KIT_DIR/examples/hello" -f Makefile -f "$work/show.mk" show SHOW="$name" "$@"
}
show TC_BASES > "$work/bases" 2>&1 || true
expect "TC_BASES: Tiny Core's HTTPS mirrors, ibiblio first" \
  grep -q '^https://distro.ibiblio.org/tinycorelinux ' "$work/bases"
expect "seven of them" [ "$(wc -w < "$work/bases")" -eq 7 ]
expect "and no plain HTTP: TC_HTTP is no by default" \
  [ "$(grep -c 'http://' "$work/bases")" -eq 0 ]
show TC_BASES TC_HTTP=yes > "$work/bases-http" 2>&1 || true
last=$(tr ' ' '\n' < "$work/bases-http" | tail -n 1)
expect "TC_HTTP=yes: Tiny Core's own site last, over plain HTTP" \
  [ "$last" = http://repo.tinycorelinux.net ]
show TCZ_BASES TC_MIRRORS='file:///srv/tc/ https://example.org/tc' > "$work/tcz-bases" 2>&1 || true
expect "TCZ_BASES: each base's tcz directory, a trailing / dropped" \
  grep -qx 'file:///srv/tc/17.x/x86/tcz https://example.org/tc/17.x/x86/tcz' "$work/tcz-bases"
expect_fails "a package that still sets TC_MIRROR stops" "$work/old-mirror.out" \
  show TC_BASES TC_MIRROR=http://repo.tinycorelinux.net
expect "and is told to set TC_MIRRORS" grep -q 'set TC_MIRRORS' "$work/old-mirror.out"

# tcz-get-boot: another system's kernel and root filesystem, from a
# file of pinned downloads. The pieces after vmlinuz, end to end, in
# the file's order, are core.gz; a wrong hash, or no vmlinuz, stops it.
mkdir -p "$work/boot-src"
echo "a kernel" > "$work/boot-src/vmlinuz"
echo "rootfs" > "$work/boot-src/rootfs.gz"
echo "modules" > "$work/boot-src/modules.gz"
{ echo "# a comment, then a blank line"
  echo
  for f in vmlinuz rootfs.gz modules.gz; do
    echo "$f $(sha256_of "$work/boot-src/$f") file://$work/boot-src/$f"
  done
} > "$work/boot.txt"
expect "tcz-get-boot: the kernel and the pieces" \
  "$KIT_DIR/bin/tcz-get-boot" "$work/boot.txt" "$work/boot"
expect "vmlinuz is the kernel's line" cmp -s "$work/boot/vmlinuz" "$work/boot-src/vmlinuz"
cat "$work/boot-src/rootfs.gz" "$work/boot-src/modules.gz" > "$work/boot-expected"
expect "core.gz is rootfs.gz then modules.gz, end to end" cmp -s "$work/boot/core.gz" "$work/boot-expected"
sed 's/^\(rootfs.gz\) [0-9a-f]*/\1 0000000000000000000000000000000000000000000000000000000000000000/' \
  "$work/boot.txt" > "$work/boot-wrong.txt"
expect_fails "a piece with another hash stops it" "$work/boot-wrong.out" \
  "$KIT_DIR/bin/tcz-get-boot" "$work/boot-wrong.txt" "$work/boot-wrong"
expect "and leaves no core.gz" [ ! -f "$work/boot-wrong/core.gz" ]
grep -v '^vmlinuz ' "$work/boot.txt" > "$work/boot-nokernel.txt"
expect_fails "a list with no vmlinuz stops it" "$work/boot-nokernel.out" \
  "$KIT_DIR/bin/tcz-get-boot" "$work/boot-nokernel.txt" "$work/boot-nokernel"
show TC_CACHE TC_BOOT_SOURCES=kernels/7.3.9-millicore/boot.txt > "$work/boot-cache" 2>&1 || true
expect "TC_BOOT_SOURCES: its own cache folder, named after the file's path" \
  grep -qx 'cache/boot-kernels-7.3.9-millicore-boot' "$work/boot-cache"

if [ "$status" -eq 0 ]; then
  say "all checks passed."
else
  say "some checks FAILED."
fi
exit "$status"
