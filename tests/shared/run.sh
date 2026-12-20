#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# The eight files tcz-kit shares with core-kit are core-kit's copies
# (docs/decisions.md, 34): this checks they still are, byte for byte
# and by the executable bit, against a core-kit clone. A fix made
# here and not in core-kit shows as a difference, printed as
# "diff -u CORE-KIT TCZ-KIT"; make the fix in core-kit, then copy the
# file.
#
# CORE_KIT_DIR is the clone (../core-kit, next to this repository, by
# default): clone core-kit at the commit to compare with, there. With
# no clone, the test says it compared nothing and passes, unless
# REQUIRE_CORE_KIT=yes, which makes that an error (for a release).
#
# usage: tests/shared/run.sh   (from the kit's root: make shared-test)
##################################################################

set -eu

# The eight, as both kits name them.
SHARED="bin/tcz-changelog bin/tcz-fetch bin/tcz-git bin/tcz-qemu bin/tcz-scan-sse lib/common.sh guest/bootlocal.sh guest/inittab-serial"

here=$(pwd)
[ -f "$here/tcz.mk" ] || { echo "shared-test: run it from tcz-kit's root" >&2; exit 1; }
core_kit=${CORE_KIT_DIR:-../core-kit}

if [ ! -f "$core_kit/piece.mk" ]; then
  if [ "${REQUIRE_CORE_KIT:-no}" = yes ]; then
    echo "shared-test: no core-kit clone at $core_kit (CORE_KIT_DIR), and REQUIRE_CORE_KIT=yes" >&2
    exit 1
  fi
  echo "shared-test: not compared: no core-kit clone at $core_kit (set CORE_KIT_DIR, or clone it there)"
  exit 0
fi
there=$(cd "$core_kit" && pwd)
commit=$(git -C "$there" rev-parse --short HEAD 2>/dev/null || echo "not a git clone")

# executable FILE: "yes" or "no", the one mode git keeps.
executable()
{
  if [ -x "$1" ]; then echo yes; else echo no; fi
}

problems=0
for f in $SHARED; do
  if [ ! -f "$there/$f" ]; then
    echo "MISSING in core-kit: $f"
    problems=$((problems + 1))
    continue
  fi
  if ! cmp -s "$there/$f" "$here/$f"; then
    echo "DIFFERENT: $f"
    diff -u --label "core-kit/$f" --label "tcz-kit/$f" "$there/$f" "$here/$f" | sed 's/^/  /' || true
    problems=$((problems + 1))
  fi
  if [ "$(executable "$there/$f")" != "$(executable "$here/$f")" ]; then
    echo "MODE: $f is executable in one kit only"
    problems=$((problems + 1))
  fi
done

if [ "$problems" -ne 0 ]; then
  echo "shared-test: $problems difference(s) with core-kit $commit. Fix them in core-kit, then copy the files (CLAUDE.md)."
  exit 1
fi
echo "shared-test: ok: the eight shared files are core-kit $commit's, byte for byte"
