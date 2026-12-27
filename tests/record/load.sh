#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Runs INSIDE Tiny Core, in place of the example's test/run.sh, with
# TEST_LOAD=no: tests/record/run.sh names it as TEST_SCRIPT. Nothing
# is loaded when it starts; it loads the example's extensions from
# the disk the way a person would, then runs the example's program.
##################################################################

echo "== before loading"
if [ -e /usr/local/tce.installed/tcz-kit-hello ]; then
  echo "load.sh: tcz-kit-hello was loaded already"
  exit 1
fi
echo "load.sh: nothing loaded (TCZ_LOAD=$TCZ_LOAD)"
echo "== tce-load -i $TCZ_EXTENSIONS"
cd /mnt/sda/extensions || exit 1
for ext in $TCZ_EXTENSIONS; do
  tce-load -i "$ext" || exit 1
done
tcz-kit-hello || exit 1
echo "load.sh: done"
