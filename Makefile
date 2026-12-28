# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

# The kit's own checks. Packages don't use this file: they include
# tcz.mk.
#
#   make check        shellcheck and reuse lint everything, compare
#                     the files shared with core-kit, test tcz-scan-sse,
#                     tcz-scan-deps, tcz-get-deps, tcz-crates,
#                     tcz-fetch, tcz-git, tcz-sources and the meta extension
#                     rules, xkeys, tcz-video, build, check,
#                     QEMU-test and release the example package from
#                     scratch, then again from its sources archive,
#                     then record a QEMU test of it, then type on
#                     its console with a framebuffer, then run it
#                     on several guests at once, then xkeys on Xvesa
#   make lint         only shellcheck and reuse lint
#   make shared-test  only the comparison of the eight files shared
#                     with core-kit (with ../core-kit, CORE_KIT_DIR)
#   make symbols-test only the kept unstripped programs' test
#   make settings-test only what tcz.mk makes of a package's settings
#   make scan-test    only the tcz-scan-sse test
#   make report-test  only the tcz-scan-deps test (offline)
#   make deps-test    only the tcz-get-deps test (offline)
#   make crates-test  only the tcz-crates test (offline)
#   make fetch-test   only the tcz-fetch test (offline)
#   make git-test     only the tcz-git test (offline)
#   make docker-export-test  only the tcz-docker-export test (Docker
#                     without sudo, no network; skipped without it)
#   make wav-test     only the tcz-wav-check test (offline)
#   make xkeys-test   only the xkeys test (on Xvfb; skipped without
#                     gcc, libx11-dev, xvfb)
#   make video-test   only the tcz-video test (offline; skipped
#                     without ffmpeg)
#   make sources-test only the tcz-sources test (offline)
#   make meta-test    only the meta extension test (offline)
#   make archive-test the example, then the example from its archive
#   make record-test  the example recorded (qemu-video), with another
#                     guest script (TEST_SCRIPT), then from the boot
#   make console-test the example booted with vga=788, a command
#                     typed on its console (QEMU_BOOTCODES, tcz-keys.sh)
#   make peers-test   the example on 3 guests, then 2, on one virtual
#                     network (qemu-test-peers, IPv4 and IPv6), the 2
#                     recorded side by side (qemu-video-peers)
#   make xvesa-test   xkeys on Xvesa in QEMU (Docker compiles it in
#                     Tiny Core's image; skipped without Docker)
#   make compare-test make compare-bases and tcz-compare-builds (the
#                     compile in an image skipped without Docker)
#   make push-test    tcz-push and make push, with local repositories as
#                     the hosts and stand-ins for glab and gh (offline)
#   make publish-test tcz-glab-release, tcz-gh-release, the pointers a
#                     release lists and make publish, with a throwaway
#                     key, local projects and stand-ins for glab and gh
#   make boot-test    make qemu-boot on the example: another CPU,
#                     TEST_DEPS and script, nothing built again
#   make push         the kit itself to the hosts config.mk names
#   make host-setup   install the tools (Debian/Ubuntu, uses sudo)
#   make clean        delete the example's build/

# The compile images (TC_IMAGE, TC_IMAGE_CHECK), for tests/xvesa: the
# same file tcz.mk includes, exported.
include lib/images.mk

# Where "make push" sends the kit.
include config.mk

SCRIPTS = bin/* lib/common.sh guest/bootlocal.sh guest/run.sh guest/tcz-x.sh guest/tcz-keys.sh guest/tcz-peers.sh tests/scan-sse/run.sh tests/scan-deps/run.sh tests/get-deps/run.sh tests/example-archive/run.sh tests/crates/run.sh tests/fetch/run.sh tests/sources/run.sh tests/meta/run.sh tests/git/run.sh tests/docker-export/run.sh tests/wav/run.sh tests/xkeys/run.sh tests/video/run.sh tests/record/run.sh tests/record/count.sh tests/record/load.sh tests/console/run.sh tests/console/console.sh tests/peers/run.sh tests/peers/peers.sh tests/xvesa/run.sh tests/xvesa/xvesa.sh tests/boot/run.sh tests/boot/cpu.sh tests/shared/run.sh tests/compare-bases/run.sh tests/push/run.sh tests/publish/run.sh tests/symbols/run.sh tests/settings/run.sh

.PHONY: check lint shared-test symbols-test settings-test scan-test report-test deps-test archive-test crates-test fetch-test git-test docker-export-test wav-test xkeys-test video-test sources-test meta-test example record-test console-test peers-test xvesa-test compare-test push-test publish-test boot-test push host-setup clean

check: lint shared-test symbols-test settings-test scan-test report-test deps-test crates-test fetch-test git-test docker-export-test wav-test xkeys-test video-test sources-test meta-test example archive-test record-test console-test peers-test xvesa-test compare-test push-test publish-test boot-test

# shellcheck, then the REUSE tool on the whole repository (the
# example included), then the example's own lint.
lint:
	shellcheck -x -s sh $(SCRIPTS)
	bin/tcz-reuse-lint .
	$(MAKE) -C examples/hello lint

# The eight files shared with core-kit, against ../core-kit
# (CORE_KIT_DIR), when that clone is there.
shared-test:
	tests/shared/run.sh

# tcz-normalize --keep-symbols and tcz-symbols (skipped without gcc).
symbols-test:
	tests/symbols/run.sh

# tcz.mk's settings: the old mirror names, TCZ_CPU, TC_REFERENCE.
settings-test:
	tests/settings/run.sh

scan-test:
	tests/scan-sse/run.sh

report-test:
	tests/scan-deps/run.sh

deps-test:
	tests/get-deps/run.sh

crates-test:
	tests/crates/run.sh

fetch-test:
	tests/fetch/run.sh

git-test:
	tests/git/run.sh

docker-export-test:
	tests/docker-export/run.sh

wav-test:
	tests/wav/run.sh

xkeys-test:
	tests/xkeys/run.sh

video-test:
	tests/video/run.sh

sources-test:
	tests/sources/run.sh

meta-test:
	tests/meta/run.sh

example:
	$(MAKE) -C examples/hello clean all
	@# The file its test left in TCZ_ARTIFACTS came back from the guest.
	grep -qx 'Hello from tcz-kit-hello' examples/hello/build/qemu-artifacts/greeting.txt
	@echo "example: build/qemu-artifacts/greeting.txt came back from the guest"

# The example's sources archive, unpacked where there's no git, builds
# the same release.
archive-test: example
	tests/example-archive/run.sh

# After the archive test, which builds in a directory of its own: this
# one leaves the example's build/ with a recording of another script.
record-test: example archive-test
	tests/record/run.sh

# These leave the example's build/ with their own artifacts.
console-test: example
	tests/console/run.sh

peers-test: example
	tests/peers/run.sh

xvesa-test: example
	tests/xvesa/run.sh

# make compare-bases: by hand, on the example (skipped), and with
# Docker on a package of one C program compiled twice.
compare-test:
	tests/compare-bases/run.sh

# Pushing to both hosts (tcz-push, make push), with local ones.
push-test:
	tests/push/run.sh

# Publishing (tcz-glab-release, make publish) with stand-ins for
# GitLab, glab and the key, then on the example's release.
publish-test: example
	tests/publish/run.sh

# make qemu-boot on what the example built: after the others, which
# leave the example's build/ as they need it.
boot-test: example console-test peers-test xvesa-test
	tests/boot/run.sh

# The kit on both hosts, the same way as a package (bin/tcz-push).
# CREATE=yes makes a project that isn't there, public.
push: ## Push the branch to PROJECT_URL and GITHUB_URL (config.mk)
	bin/tcz-push $(if $(filter yes,$(CREATE)),--create) '$(PROJECT_URL)' '$(GITHUB_URL)'

host-setup:
	bin/tcz-host-setup

clean:
	$(MAKE) -C examples/hello clean
	rm -rf examples/hello/release
