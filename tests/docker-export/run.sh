#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Tests tcz-docker-export on what an export stage can hold: a file and
# symbolic links, relative, absolute, and pointing at nothing. It must
# keep each link as it is and create nothing (touch without -h created
# a dangling link's target, or stopped on an absolute one). A
# Dockerfile FROM scratch, so no image is downloaded: no network.
#
# Needs Docker reachable without sudo (a test shouldn't ask for a
# password): otherwise it says it's skipped and succeeds. "make check"
# runs it.
#
# usage: tests/docker-export/run.sh
##################################################################

set -eu
PROG='docker-export test'
here=$(cd "$(dirname "$0")" && pwd)
KIT_DIR=$(cd "$here/../.." && pwd)
# shellcheck source=SCRIPTDIR/../../lib/common.sh
. "$KIT_DIR/lib/common.sh"

if ! command -v docker > /dev/null 2>&1 || ! docker version > /dev/null 2>&1; then
  say "skipped: no Docker reachable without sudo."
  exit 0
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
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

ctx=$work/context
mkdir -p "$ctx/tree/usr/local/lib"
echo hello > "$ctx/tree/usr/local/lib/real"
ln -s real "$ctx/tree/usr/local/lib/relative"
ln -s missing "$ctx/tree/usr/local/lib/dangling"
# Absolute links, as an image has them: one to a directory this
# machine has ($work: touch followed it, and created the target),
# one to a directory it hasn't.
ln -s "$work/created-outside" "$ctx/tree/usr/local/lib/absolute-dangling"
ln -s /nonexistent-tcz-kit-dir/x "$ctx/tree/usr/local/lib/absolute-nowhere"
printf 'FROM scratch AS export\nCOPY tree/ /\n' > "$ctx/Dockerfile"

out=$work/out
# Each condition inside an if: set -e would end the test, without a
# word, at the first one that fails.
if DOCKER=docker "$KIT_DIR/bin/tcz-docker-export" "$out" "$ctx" > "$work/log" 2>&1; then
  result "it exports, links and all" 0
else
  result "it exports, links and all" 1
fi
lib=$out/usr/local/lib
if [ "$(readlink "$lib/relative")" = real ] && [ "$(readlink "$lib/dangling")" = missing ] \
  && [ "$(readlink "$lib/absolute-dangling")" = "$work/created-outside" ] \
  && [ "$(readlink "$lib/absolute-nowhere")" = /nonexistent-tcz-kit-dir/x ]; then
  result "each link is kept as it was" 0
else
  result "each link is kept as it was" 1
fi
if [ ! -e "$lib/missing" ] && [ ! -L "$lib/missing" ]; then
  result "a dangling link's target isn't created in the output" 0
else
  result "a dangling link's target isn't created in the output" 1
fi
if [ ! -e "$work/created-outside" ]; then
  result "nor an absolute one's on this machine" 0
else
  result "nor an absolute one's on this machine" 1
fi
if [ "$(cat "$lib/real" 2> /dev/null)" = hello ]; then
  result "the file is there" 0
else
  result "the file is there" 1
fi
if [ -d "$out" ] && [ -z "$(find "$out" ! -newer "$ctx/Dockerfile")" ]; then
  result "everything, links included, is newer than the inputs" 0
else
  result "everything, links included, is newer than the inputs" 1
fi

# --platform goes with TC_IMAGE only. A fake docker writes down the
# arguments it gets and makes the output directory, so no daemon is
# asked: a Dockerfile with an image of its own (ARG RUST_IMAGE, as the
# Rust packages have, rust-i486's image being labelled linux/amd64)
# must get no --platform, one that takes TC_IMAGE must get it.
fake=$work/fake-docker
cat > "$fake" <<'FAKE'
#!/bin/sh
printf '%s\n' "$@" > "$FAKE_ARGS"
for a in "$@"; do
  case $a in *dest=*) mkdir -p "${a#*dest=}" ;; esac
done
FAKE
chmod +x "$fake"
own=$work/own-image
mkdir -p "$own"
# shellcheck disable=SC2016 # ${RUST_IMAGE} is for Docker, not the shell
printf 'ARG RUST_IMAGE\nFROM ${RUST_IMAGE} AS export\n' > "$own/Dockerfile"
if FAKE_ARGS=$work/args-own DOCKER=$fake TC_IMAGE=x TC_IMAGE_PLATFORM=linux/386 \
    "$KIT_DIR/bin/tcz-docker-export" "$work/out-own" "$own" RUST_IMAGE=y >> "$work/log" 2>&1 \
  && ! grep -qx -- '--platform' "$work/args-own"; then
  result "a Dockerfile with an image of its own gets no --platform" 0
else
  result "a Dockerfile with an image of its own gets no --platform" 1
fi
tc=$work/tc-image
mkdir -p "$tc"
# shellcheck disable=SC2016 # the same
printf 'ARG TC_IMAGE\nFROM ${TC_IMAGE} AS export\n' > "$tc/Dockerfile"
if FAKE_ARGS=$work/args-tc DOCKER=$fake TC_IMAGE=x TC_IMAGE_PLATFORM=linux/386 \
    "$KIT_DIR/bin/tcz-docker-export" "$work/out-tc" "$tc" >> "$work/log" 2>&1 \
  && grep -qx -- 'linux/386' "$work/args-tc" && grep -qx -- 'TC_IMAGE=x' "$work/args-tc"; then
  result "one that takes TC_IMAGE gets it and its --platform" 0
else
  result "one that takes TC_IMAGE gets it and its --platform" 1
fi

# No daemon: a docker whose "version" can't reach one (Docker 29's
# words) stops the script at once, saying so, before any build.
mkdir -p "$work/nodaemon"
cat > "$work/nodaemon/docker" <<'FAKE'
#!/bin/sh
echo "failed to connect to the docker API at unix:///var/run/docker.sock; check if the path is correct and if the daemon is running" >&2
exit 1
FAKE
chmod +x "$work/nodaemon/docker"
if PATH="$work/nodaemon:$PATH" "$KIT_DIR/bin/tcz-docker-export" "$work/out-nd" "$tc" > "$work/nodaemon.out" 2>&1; then
  result "no Docker daemon: it stops" 1
else
  result "no Docker daemon: it stops" 0
fi
if grep -q "Docker isn't running" "$work/nodaemon.out"; then
  result "and says Docker isn't running" 0
else
  result "and says Docker isn't running" 1
fi

[ "$status" -eq 0 ] || { sed 's/^/    /' "$work/log"; die "some checks failed."; }
say "all checks passed."
