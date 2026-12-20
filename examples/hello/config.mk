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
# to exercise META_EXTENSIONS. It comes first: guest/run.sh loads the
# extensions in this order, so loading it is what brings the other two
# (the next two loads say "already installed").
EXTENSIONS = tcz-kit-hello-all tcz-kit-hello tcz-kit-hello-doc
META_EXTENSIONS = tcz-kit-hello-all

# The main test loads all three, so it can't show that one of them
# works without the others. tcz-kit-hello is also tested alone, in a
# second boot with nothing but what its own .dep brings (it has none):
# test/run.sh skips what needs the other two when TCZ_ALONE is set.
TEST_ALONE = tcz-kit-hello

# Also make tcz-kit-hello-doc-1.0.tcz, to exercise the feature. The
# main extension can't have one: it has a startup script.
VERSIONED_NAMES = tcz-kit-hello-doc

# Extensions only the test loads, to exercise TEST_DEPS: bc.tcz from
# the mirror (68 KB). In 17.x, bc.tcz has no .dep, but bc needs
# libreadline.so.8 (the library check found it), so readline is listed
# too: an incomplete .dep is completed here, not in the package's.
# deps-scan still reports bc, whose own tree lacks readline, and writes
# build/deps-scan/report/bc.tcz.md, a draft for Tiny Core. A real
# package would list an X server, or a tool its test drives the
# program with.
TEST_DEPS = bc readline

# A file the build makes for the test only, to exercise TEST_FILES: the
# greeting the startup script writes, read from the script itself, so
# the test and the script can't disagree. A real package would list a
# program it compiles for its test (Makefile: the rule that makes it).
TEST_FILES = $(BUILD_DIR)/expected-greeting

LINT_FILES = files/tcz-kit-hello files/startup-script test/run.sh
