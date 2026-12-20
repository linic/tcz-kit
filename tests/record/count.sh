#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Runs INSIDE Tiny Core, in place of the example's test/run.sh:
# tests/record/run.sh names it as TEST_SCRIPT. Two sections, three
# seconds apart, for the recording's chapters, and the example's
# program, so the screen shows something. The first waits 2 s: the
# recording starts at "== test/count.sh", and its first frame should
# be in that section, not already in "one".
##################################################################

sleep 2
echo "== one"
tcz-kit-hello
sleep 3
echo "== two"
sleep 3
echo "count.sh: done"
