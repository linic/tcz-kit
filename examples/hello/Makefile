# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

# The smallest complete package: a shell script, its startup script
# and its man page, as two extensions, and a meta extension that
# brings both. "make" here builds, checks and writes release/1.0/. The
# kit's own "make check" runs it.
#
# A real package lives in its own repository, with the kit as a git
# submodule in kit/ (see gh-tcz); this one finds the kit two
# directories up, or in kit/ when it's built from its sources archive,
# which holds a copy of the kit there.

include config.mk
KIT ?= $(if $(wildcard kit/tcz.mk),kit,../..)
include $(KIT)/tcz.mk

# Lay out each extension's files under $(STAGE_DIR)/<extension>/ as
# they should appear under / . "install -D" creates the directories;
# the modes are fixed by tcz-normalize anyway, but saying them here
# makes the intent clear. Nothing for tcz-kit-hello-all: it's in
# META_EXTENSIONS, and the kit makes its empty tree.
stage: ## Lay out the files of both extensions in build/stage/
	rm -rf $(STAGE_DIR)
	install -D -m 755 files/tcz-kit-hello $(STAGE_DIR)/tcz-kit-hello/usr/local/bin/tcz-kit-hello
	install -D -m 775 files/startup-script $(STAGE_DIR)/tcz-kit-hello/usr/local/tce.installed/tcz-kit-hello
	install -D -m 644 $(TCZ_KIT)/LICENSE $(STAGE_DIR)/tcz-kit-hello/usr/local/share/doc/tcz-kit-hello/LICENSE
	install -D -m 644 files/tcz-kit-hello.1 $(STAGE_DIR)/tcz-kit-hello-doc/usr/local/share/man/man1/tcz-kit-hello.1
	install -D -m 644 $(TCZ_KIT)/LICENSE $(STAGE_DIR)/tcz-kit-hello-doc/usr/local/share/doc/tcz-kit-hello/LICENSE

# The test, config.mk's RELEASE_TESTS. It starts from "check", which
# has made the .tcz files and their companions in $(OUT_DIR).
.PHONY: look-inside
look-inside: check ## Unpack tcz-kit-hello.tcz, and see that its start-up script gives the greeting
	rm -rf $(BUILD_DIR)/inside
	unsquashfs -no-progress -d $(BUILD_DIR)/inside $(OUT_DIR)/tcz-kit-hello.tcz > /dev/null
	grep -q 'greeting=' $(BUILD_DIR)/inside/usr/local/tce.installed/tcz-kit-hello
	@echo "look-inside: ok"
