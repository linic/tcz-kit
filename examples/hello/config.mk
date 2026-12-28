# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

# Everything that changes from one release to the next. The Makefile
# includes this file before tcz.mk.

# The package: its main extension is NAME.tcz.
NAME = tcz-kit-hello
VERSION = 1.0

# Two extensions, the way Tiny Core splits documentation off:
# tcz-kit-hello.tcz (the program and its startup script) and
# tcz-kit-hello-doc.tcz (its man page); and a third, a meta extension
# that installs nothing and brings both (info/tcz-kit-hello-all.tcz.dep),
# to exercise META_EXTENSIONS.
EXTENSIONS = tcz-kit-hello-all tcz-kit-hello tcz-kit-hello-doc
META_EXTENSIONS = tcz-kit-hello-all

# Also make tcz-kit-hello-doc-1.0.tcz, to exercise the feature. The
# main extension can't have one: it has a startup script.
VERSIONED_NAMES = tcz-kit-hello-doc

# An extension that only a test would load, for deps-scan to look at
# too. In 17.x, bc.tcz has no .dep, but bc needs libreadline.so.8, so
# deps-scan reports it, and writes build/deps-scan/report/bc.tcz.md, a
# draft for Tiny Core. A real package would list the X server that its
# test starts.
DEPS_SCAN_EXTRA = bc

# What has to pass before a release: a target of the Makefile. This one
# only looks inside the .tcz files. A real package's loads them in a
# running Tiny Core.
RELEASE_TESTS = look-inside

LINT_FILES = files/tcz-kit-hello files/startup-script
