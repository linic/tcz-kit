#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# The package's test. Runs inside Tiny Core, as user tc, after the
# kit's guest/run.sh loaded the package's extensions with tce-load:
# tcz-kit-hello-all.tcz first, a meta extension whose .dep brings the
# other two. TCZ_VERSION and the other TCZ_* variables are set. Exit
# status 0 means the test passed.
#
# It runs a second time with TCZ_ALONE=tcz-kit-hello (config.mk's
# TEST_ALONE): in another boot, with only tcz-kit-hello.tcz and what
# its .dep brings on the disk. Then the checks of the other two
# extensions are skipped, and one checks they really aren't there.
##################################################################

set -u
failures=0

# check DESCRIPTION COMMAND...: run a test command, say ok or FAILED.
check()
{
  description=$1
  shift
  if "$@"; then
    echo "ok: $description"
  else
    echo "FAILED: $description"
    failures=$((failures + 1))
  fi
}

# not_mounted DIR: nothing is mounted at DIR (/proc/mounts, field 2).
not_mounted()
{
  ! awk -v dir="$1" '$2 == dir { found = 1 } END { exit !found }' /proc/mounts
}

check "tcz-kit-hello is /usr/local/bin/tcz-kit-hello" \
  [ "$(command -v tcz-kit-hello)" = /usr/local/bin/tcz-kit-hello ]
# The normal way tce-load works: the image is mounted at
# /tmp/tcloop/<extension> and each file gets a link from / into it.
check "it's a link into /tmp/tcloop/tcz-kit-hello (a loop-mounted extension)" \
  [ "$(readlink /usr/local/bin/tcz-kit-hello)" = /tmp/tcloop/tcz-kit-hello/usr/local/bin/tcz-kit-hello ]
check "the startup script wrote /usr/local/etc/tcz-kit-hello.conf" \
  [ -f /usr/local/etc/tcz-kit-hello.conf ]
# expected-greeting comes from config.mk's TEST_FILES: the build reads
# it from the startup script and puts it next to this file.
expected=$(cat "$(dirname "$0")/expected-greeting")
check "it prints '$expected', the startup script's greeting (TEST_FILES)" \
  [ "$(tcz-kit-hello)" = "$expected" ]
if [ -n "$TCZ_ALONE" ]; then
  # Nothing but what tcz-kit-hello's .dep brings (it has none).
  check "alone: tcz-kit-hello-doc wasn't loaded" \
    [ ! -e /usr/local/tce.installed/tcz-kit-hello-doc ]
  check "alone: nor the meta extension" \
    [ ! -e /usr/local/tce.installed/tcz-kit-hello-all ]
else
  check "tcz-kit-hello-doc installed the man page" \
    [ -f /usr/local/share/man/man1/tcz-kit-hello.1 ]
  # tce-load marks every loaded extension in /usr/local/tce.installed/,
  # and unmounts one with at most one entry right after loading it: a
  # meta extension keeps no loop device (docs/decisions.md, 10).
  check "the meta extension tcz-kit-hello-all is loaded" \
    [ -e /usr/local/tce.installed/tcz-kit-hello-all ]
  check "and isn't mounted: tce-load unmounted it, empty" \
    not_mounted /tmp/tcloop/tcz-kit-hello-all
fi
check "the test knows the version it tests ($TCZ_VERSION)" \
  [ "$TCZ_VERSION" = 1.0 ]
# bc isn't a dependency of the package: config.mk's TEST_DEPS loads it
# for the test only.
check "bc, loaded for the test only (TEST_DEPS), works" \
  [ "$(echo '6 * 7' | bc)" = 42 ]
# A file for you to see after the test: tcz-qemu copies TCZ_ARTIFACTS
# to build/qemu-artifacts/ on the host. A program with a GUI leaves
# screenshots there (the kit's guest/tcz-x.sh).
leave_greeting()
{
  tcz-kit-hello > "$TCZ_ARTIFACTS/greeting.txt"
}
check "it leaves its greeting in TCZ_ARTIFACTS, for the host" leave_greeting

[ "$failures" -eq 0 ]
