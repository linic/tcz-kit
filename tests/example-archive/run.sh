#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Builds the example package from its sources archive, as someone who
# downloaded it from a release would: unpacked where there's no git
# (a temporary directory, outside this repository), "make" builds,
# checks, tests in QEMU and writes a release. Its SHA256SUMS must be
# the example's: the same .tcz files, and the same sources archive,
# byte for byte. Tiny Core and the test's extensions come from the
# example's cache, which aren't in the archive. "make check" runs it
# after building the example.
#
# usage: tests/example-archive/run.sh
##################################################################

set -eu
PROG='example-archive test'
here=$(cd "$(dirname "$0")" && pwd)
KIT_DIR=$(cd "$here/../.." && pwd)
# shellcheck source=SCRIPTDIR/../../lib/common.sh
. "$KIT_DIR/lib/common.sh"

example=$KIT_DIR/examples/hello
release=$example/release/1.0
archive=$release/tcz-kit-hello-1.0-src.tar.gz
[ -f "$archive" ] || die "$archive is missing: build the example first (make example)."

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
tar -xzf "$archive" -C "$work"
cd "$work/tcz-kit-hello-1.0-src"
git rev-parse --is-inside-work-tree > /dev/null 2>&1 \
  && die "$work is inside a git working copy: the test needs a directory without git."

say "make, in the unpacked archive (log: make.log, kept if it fails)"
if ! make CACHE_DIR="$example/cache" > "$work/make.log" 2>&1; then
  cp "$work/make.log" "$KIT_DIR/example-archive-make.log"
  tail -n 20 "$work/make.log"
  die "make failed in the unpacked archive; whole log: example-archive-make.log"
fi
if cmp -s release/1.0/SHA256SUMS "$release/SHA256SUMS"; then
  say "all checks passed: the same .tcz files and the same sources archive."
else
  diff "$release/SHA256SUMS" release/1.0/SHA256SUMS || true
  die "the release differs from the example's."
fi
