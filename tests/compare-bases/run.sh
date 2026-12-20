#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Tests "make compare-bases" and tcz-compare-builds:
#   - tcz-compare-builds on two builds made by hand: the same .tcz
#     files; one that differs, with its staged trees compared file by
#     file (a file changed, one only in each build, a link moved); one
#     missing from the second build;
#   - the example, which compiles nothing: compare-bases says it
#     skipped, with TC_IMAGE_CHECK empty and with it set (its
#     Dockerfile doesn't take TC_IMAGE: it has none);
#   - with Docker, a package of one C program compiled in TC_IMAGE
#     (lib/images.mk), with a versioned name (NAME-VERSION.tcz, which
#     companions makes), then "make compare-bases" with TC_IMAGE_CHECK:
#     the one given (the kit's Makefile exports it), or TC_IMAGE
#     itself, which checks the mechanism if not the images. The
#     compile needs the network inside the build (tce-load -wi), as
#     tests/xvesa does; without Docker that part is skipped.
# "make check" runs it.
#
# usage: tests/compare-bases/run.sh
##################################################################

set -eu
PROG='compare-bases test'
here=$(cd "$(dirname "$0")" && pwd)
KIT_DIR=$(cd "$here/../.." && pwd)
# shellcheck source=SCRIPTDIR/../../lib/common.sh
. "$KIT_DIR/lib/common.sh"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
compare="$KIT_DIR/bin/tcz-compare-builds"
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

# build DIR: a build by hand: DIR/stage/app/ with two files and a
# link, DIR/out/app.tcz standing for its squashed tree.
build()
{
  mkdir -p "$1/stage/app/usr/local/bin" "$1/out"
  echo "program" > "$1/stage/app/usr/local/bin/app"
  echo "data" > "$1/stage/app/usr/local/bin/data"
  ln -s app "$1/stage/app/usr/local/bin/app-link"
  (cd "$1/stage/app" && find . | LC_ALL=C sort | xargs cat 2> /dev/null) > "$1/out/app.tcz" || true
  echo "doc" > "$1/out/app-doc.tcz"
}

build "$work/a"
build "$work/b"
expect "the same builds: the same .tcz files" \
  "$compare" "$work/a/out" "$work/a/stage" "$work/b/out" "$work/b/stage"

echo "another program" > "$work/b/stage/app/usr/local/bin/app"
rm "$work/b/stage/app/usr/local/bin/data"
echo "new" > "$work/b/stage/app/usr/local/bin/new"
ln -sf data "$work/b/stage/app/usr/local/bin/app-link"
echo "another squash" > "$work/b/out/app.tcz"
expect_fails "a .tcz that differs: it fails" "$work/differ.out" \
  "$compare" "$work/a/out" "$work/a/stage" "$work/b/out" "$work/b/stage"
expect "and names it" grep -qx 'DIFFERENT: app.tcz' "$work/differ.out"
expect "and the one that doesn't, as the same" grep -qx 'same: app-doc.tcz' "$work/differ.out"
expect "a staged file that differs" grep -qx '  differs: /usr/local/bin/app' "$work/differ.out"
expect "one only in the first build" grep -qx '  only in the first build: /usr/local/bin/data' "$work/differ.out"
expect "one only in the second" grep -qx '  only in the second build: /usr/local/bin/new' "$work/differ.out"
expect "a link that points elsewhere" grep -qx '  a link that points elsewhere: /usr/local/bin/app-link' "$work/differ.out"
expect "and says what to check first" grep -q 'both compiles loaded the same extensions' "$work/differ.out"

rm "$work/b/out/app-doc.tcz"
expect_fails "a .tcz missing from the second build: it fails" "$work/missing.out" \
  "$compare" "$work/a/out" "$work/a/stage" "$work/b/out" "$work/b/stage"
expect "and says so" grep -qx 'MISSING: app-doc.tcz is in '"$work"'/a/out, not in '"$work"'/b/out' "$work/missing.out"

# An ELF program that differs only in one section: a copy of the build
# machine's own "true", and the same with one more section added (as
# a change in what the linker writes would be). The report names the
# section and says the code is the same.
# "true" is a shell builtin, so its path is looked for by hand.
true_program=
for candidate in /bin/true /usr/bin/true; do
  if [ -x "$candidate" ] && [ ! -L "$candidate" ]; then true_program=$candidate; break; fi
done
if command -v objcopy > /dev/null 2>&1 && [ -n "$true_program" ]; then
  build "$work/elf-a"
  build "$work/elf-b"
  cp "$true_program" "$work/elf-a/stage/app/usr/local/bin/app"
  printf 'kit test\n' > "$work/note"
  objcopy --add-section .kit-test="$work/note" "$true_program" "$work/elf-b/stage/app/usr/local/bin/app"
  echo "another" > "$work/elf-b/out/app.tcz"
  expect_fails "an ELF program that differs: it fails" "$work/elf.out" \
    "$compare" "$work/elf-a/out" "$work/elf-a/stage" "$work/elf-b/out" "$work/elf-b/stage"
  expect "and names the section only one build has" grep -qx '      only in the second build: .kit-test' "$work/elf.out"
  expect "and says the code is the same" grep -q '(the code, .text, its constants, .rodata, and its data, .data, are the same)' "$work/elf.out"
else
  echo "skipped: the ELF section report (no objcopy, or no /bin/true, on this machine)"
fi

# The example compiles nothing in an image (no Dockerfile): skipped,
# both ways. Its
# build goes to a directory of the test's, so the example's build/,
# which other tests use, stays as it is.
example=$KIT_DIR/examples/hello
make -s -C "$example" compare-bases BUILD_DIR="$work/example" TC_IMAGE_CHECK= > "$work/skip-empty.out" 2>&1 || true
expect "the example, TC_IMAGE_CHECK empty: skipped, with a line" \
  grep -q '^compare-bases: skipped: TC_IMAGE_CHECK is empty' "$work/skip-empty.out"
make -s -C "$example" compare-bases BUILD_DIR="$work/example" TC_IMAGE_CHECK=some/image:tag > "$work/skip-arg.out" 2>&1 || true
expect "the example, TC_IMAGE_CHECK set: skipped, it has no Dockerfile (as gh-tcz)" \
  grep -q "^compare-bases: skipped: no Dockerfile, the package compiles on the build machine" "$work/skip-arg.out"
# A Dockerfile that takes no TC_IMAGE: skipped, saying so.
mkdir -p "$work/no-arg"
printf 'FROM alpine AS compile\n' > "$work/no-arg/Dockerfile"
make -s -C "$example" compare-bases BUILD_DIR="$work/example" TC_IMAGE_CHECK=some/image:tag \
  COMPILE_DOCKERFILE="$work/no-arg/Dockerfile" > "$work/skip-noarg.out" 2>&1 || true
expect "a Dockerfile that takes no TC_IMAGE: skipped, saying so" \
  grep -q "^compare-bases: skipped: .*/Dockerfile doesn't compile in TC_IMAGE" "$work/skip-noarg.out"
# A Dockerfile that compiles in an image of its own, as the Rust
# packages do (ARG RUST_IMAGE): skipped too, and the line says it
# wasn't compared and names the image's argument. The example's files,
# with that Dockerfile, in a copy (COMPILE_DOCKERFILE).
mkdir -p "$work/own-image"
# shellcheck disable=SC2016 # ${RUST_IMAGE} is for Docker, not the shell
printf 'ARG RUST_IMAGE\nFROM ${RUST_IMAGE} AS compile\n' > "$work/own-image/Dockerfile"
make -s -C "$example" compare-bases BUILD_DIR="$work/example" TC_IMAGE_CHECK=some/image:tag \
  COMPILE_DOCKERFILE="$work/own-image/Dockerfile" > "$work/skip-own.out" 2>&1 || true
expect "a Dockerfile with an image of its own: skipped, NOT compared, naming its argument" \
  grep -q "^compare-bases: skipped, NOT compared: .* compiles in RUST_IMAGE" "$work/skip-own.out"

if ! command -v docker > /dev/null 2>&1 || ! docker version > /dev/null 2>&1; then
  say "skipped: the compile in an image (no Docker, or no access to its daemon)."
else
  # A package of one C program, compiled in TC_IMAGE.
  pkg=$work/cmp-hello
  mkdir -p "$pkg/info" "$pkg/src"
  printf '%s\n' '2026/12/19 First version, 1.0' > "$pkg/info/changelog.txt"
  cat > "$pkg/src/hello.c" <<'C'
#include <stdio.h>
int main(void) { puts("hello from cmp-hello"); return 0; }
C
  cat > "$pkg/Dockerfile" <<'DOCKER'
# check=skip=InvalidDefaultArgInFrom
ARG TC_IMAGE
FROM ${TC_IMAGE} AS compile
RUN tce-load -wi compiletc
COPY --chown=tc:staff src/hello.c /home/tc/src/
RUN mkdir -p /home/tc/out && gcc -march=i486 -O2 -o /home/tc/out/cmp-hello /home/tc/src/hello.c \
    && strip /home/tc/out/cmp-hello
FROM scratch AS export
COPY --from=compile /home/tc/out/ /
DOCKER
  # A NAME-VERSION.tcz link too (VERSIONED_NAMES), which companions
  # makes: the second build must make it as well.
  cat > "$pkg/info/cmp-hello.tcz.info.in" <<'INFO'
Title:          @TITLE@
Description:    compare-bases' test package
Version:        @VERSION@
Author:         linic@hotmail.ca
Original-site:  https://gitlab.com/linichotmailca/tcz-kit
Copying-policy: GPL-2.0-or-later
Size:           @SIZE@
Extension_by:   linic@hotmail.ca
Tags:           test
Comments:       One C program, compiled in two images.
@CHANGELOG@
INFO
  cat > "$pkg/Makefile" <<MAKE
NAME = cmp-hello
VERSION = 1.0
VERSIONED_NAMES = cmp-hello
KIT = $KIT_DIR
include \$(KIT)/tcz.mk

\$(BUILD_DIR)/compiled/cmp-hello: Dockerfile src/hello.c
	\$(TCZ_KIT)/bin/tcz-docker-export \$(BUILD_DIR)/compiled .

stage: \$(BUILD_DIR)/compiled/cmp-hello
	rm -rf \$(STAGE_DIR)
	install -D -m 755 \$< \$(STAGE_DIR)/cmp-hello/usr/local/bin/cmp-hello
MAKE
  [ -n "${TC_IMAGE:-}" ] || die "TC_IMAGE is empty: run it with make compare-test (lib/images.mk sets it)."
  # The platform goes with its image: with TC_IMAGE_CHECK set, its own
  # TC_IMAGE_CHECK_PLATFORM, even when empty (tcl-core-x86 is labelled
  # amd64, and --platform linux/386 finds nothing in it); with no check
  # image, the test compiles twice in TC_IMAGE, with TC_IMAGE_PLATFORM.
  if [ -n "${TC_IMAGE_CHECK:-}" ]; then
    check_image=$TC_IMAGE_CHECK
    check_platform=${TC_IMAGE_CHECK_PLATFORM:-}
  else
    check_image=$TC_IMAGE
    check_platform=${TC_IMAGE_PLATFORM:-}
  fi
  # companions first, in the same make, as "make release" has it before
  # compare-bases: the first build then has cmp-hello-1.0.tcz. (In a
  # make of its own, compare-bases' prerequisite tcz would empty OUT_DIR
  # again.)
  if make -C "$pkg" --no-print-directory companions compare-bases \
    TC_IMAGE_CHECK="$check_image" TC_IMAGE_CHECK_PLATFORM="$check_platform" > "$work/docker.out" 2>&1; then
    result "a package compiled in TC_IMAGE, then in $check_image: make compare-bases passes" 0
  else
    result "a package compiled in TC_IMAGE, then in $check_image: make compare-bases passes" 1
    tail -n 30 "$work/docker.out"
  fi
  expect "it compiled twice, the second time into build/check/" [ -x "$pkg/build/check/compiled/cmp-hello" ]
  expect "and says the two builds made the same .tcz files, the versioned link's too" \
    grep -q 'the two builds made the same 2 .tcz file(s)' "$work/docker.out"
  expect "the second compile in TC_IMAGE_CHECK: its FROM names it" \
    grep -qF "FROM docker.io/${check_image#docker.io/}" "$work/docker.out"
fi

[ "$status" -eq 0 ] || die "some checks failed."
say "all checks passed."
