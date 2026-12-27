# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

# tcz.mk: the part of making a Tiny Core extension that's the same
# for every package. A package's Makefile sets a few variables,
# includes this file, and defines a "stage" target:
#
#   include config.mk        # NAME = gh, VERSION = 2.106.0, ...
#   include kit/tcz.mk
#
#   stage: build/gh-2.106.0/bin/gh
#   	tools/stage.sh build/gh-2.106.0 $(STAGE_DIR)
#
# "stage" must fill $(STAGE_DIR)/<extension>/ with the files of each
# extension in EXTENSIONS, laid out like / (so
# $(STAGE_DIR)/gh/usr/local/bin/gh becomes /usr/local/bin/gh). Then:
#
#   make tcz         Tiny Core's rules applied, squashed into .tcz
#   make companions  + .info .dep .list .md5.txt .zsync, SHA256SUMS
#   make check       + the static checks (tcz-check), and shellcheck
#                      on LINT_FILES (make lint)
#   make qemu-test   + scan the dependencies (deps-scan), boot Tiny
#                      Core on an emulated 486, load the
#                      extensions, run the package's test/run.sh
#   make qemu-test-alone  + one more boot for each of TEST_ALONE, with
#                      only what that extension's .dep brings
#   make qemu-boot BOOT=...  one more boot of what's already built, as
#                      qemu-test-alone boots, with another CPU,
#                      network, TEST_DEPS or TEST_SCRIPT; builds and
#                      boots nothing else
#   make qemu-video  qemu-test, recorded: a picture of the emulated
#                      screen 8 times a second, then an MP4 (ffmpeg)
#   make qemu-test-peers  QEMU_PEERS guests at once on one emulated
#                      Ethernet, each running PEERS_TEST_SCRIPT
#   make qemu-video-peers  qemu-test-peers, recorded: one MP4 with the
#                      guests' screens side by side
#   make             all of that, then copy the files, with their
#                    sources (make sources), to release/<VERSION>/:
#                    only if every test passed
#
# Each step runs the ones before it. Every setting below can be
# changed in config.mk or on the command line (make QEMU_CPU=pentium2).
# docs/writing-a-package.md walks through a new package.

# The kit's own directory: where this file is.
TCZ_KIT := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))

# ---------------------------------------------------------------
# What the package must set (in config.mk)

ifndef NAME
$(error NAME is not set: set it before including tcz.mk, e.g. NAME = gh)
endif
ifndef VERSION
$(error VERSION is not set: set it before including tcz.mk)
endif

# Every extension the package makes. Each needs
# $(INFO_DIR)/<extension>.tcz.info.in, and may have
# $(INFO_DIR)/<extension>.tcz.dep.
EXTENSIONS ?= $(NAME)

# Extensions that also get a NAME-VERSION.tcz hard link, for anyone
# who needs exactly that version. Not possible for an extension with
# a startup script, nor for a meta extension (tcz-companions explains
# why).
VERSIONED_NAMES ?=

# Meta extensions, among EXTENSIONS: ones that install nothing and
# only bring others, through their .dep (Tiny Core's own compiletc and
# Xorg-7.7 are). "stage" leaves them alone: the kit gives each an
# image with one empty /usr, which submitqc accepts and tce-load
# unmounts right after loading (docs/how-a-tcz-is-made.md, section 7;
# docs/decisions.md, 10). Each needs an INFO_DIR/<extension>.tcz.dep.
META_EXTENSIONS ?=
$(foreach ext,$(META_EXTENSIONS),$(if $(filter $(ext),$(EXTENSIONS)),,$(error META_EXTENSIONS names $(ext), which isn't in EXTENSIONS)))

# ---------------------------------------------------------------
# Where things go

INFO_DIR    ?= info
TEST_DIR    ?= test
# Downloads, kept between builds: delete to download again.
CACHE_DIR   ?= cache
# Everything generated; "make clean" deletes it.
BUILD_DIR   ?= build
STAGE_DIR   ?= $(BUILD_DIR)/stage
OUT_DIR     ?= $(BUILD_DIR)/out
RELEASE_DIR ?= release/$(VERSION)

# The date of the change log's newest line, in seconds since 1970.
# Exported, so every tool that records a date can use it instead of
# the clock (reproducible-builds.org's convention).
SOURCE_DATE_EPOCH := $(shell $(TCZ_KIT)/bin/tcz-changelog epoch $(INFO_DIR)/changelog.txt)
ifeq ($(SOURCE_DATE_EPOCH),)
$(error could not read a date from $(INFO_DIR)/changelog.txt)
endif
export SOURCE_DATE_EPOCH

# ---------------------------------------------------------------
# The Tiny Core used by qemu-test: the official 32-bit 17.1. The
# sha256 pins make "17.1" mean these exact files, even after 17.2
# moves them to archive/ (tcz-get-tinycore).

TC_RELEASE       ?= 17.1
TC_ARCH          ?= x86
TC_KERNEL_SHA256 ?= ca30b6d7c0a279841c3237acd1d47705a7d392b186f0f7e80ff5d0dcca5dbfa1
TC_CORE_SHA256   ?= 59b6c67a532340a8432fa6aeb3f3af62ade95d69ba8d2557f54468bae241a750
# That kernel's release, uname -r in the guest: tce-load puts it for
# KERNEL in a .dep line (alsa-modules-KERNEL.tcz), and so do
# tcz-get-deps and tcz-scan-deps. "make tinycore" checks it against
# the kernel file.
TC_KERNEL_RELEASE ?= 6.18.35-tinycore
# The release the mirror's .tree files name (17.1's kernel): with
# another TC_KERNEL_RELEASE (TC_BOOT_SOURCES), tcz-get-deps names an
# official extension's tree's module extensions for that one instead.
TC_MIRROR_KERNEL_RELEASE ?= 6.18.35-tinycore
# 17.1 -> 17.x, the directory extensions are in.
TC_SERIES         = $(firstword $(subst ., ,$(TC_RELEASE))).x
# Another system to boot instead of the official one, made like Tiny
# Core 17.1 and using its mirror for everything else (millicore, with
# its own kernel): a file of "FILE SHA256 URL [MIRROR...]" lines, one
# for vmlinuz and one for each piece of its root filesystem
# (rootfs.gz, modules.gz), in boot order (bin/tcz-get-boot). Set
# TC_KERNEL_RELEASE to that kernel's release with it: a package for
# its kernel's modules can only be tested on that kernel. Empty: the
# official kernel and core.gz (TC_KERNEL_SHA256, TC_CORE_SHA256).
TC_BOOT_SOURCES  ?=
TC_CACHE          = $(if $(TC_BOOT_SOURCES),$(CACHE_DIR)/boot-$(subst /,-,$(basename $(TC_BOOT_SOURCES))),$(CACHE_DIR)/tinycore-$(TC_RELEASE)-$(TC_ARCH))
TCZ_CACHE         = $(CACHE_DIR)/tcz-$(TC_SERIES)-$(TC_ARCH)

# Where Tiny Core's files come from: its HTTPS mirrors, tried in this
# order. The default is the list Tiny Core's https-mirrors.tcz (1.1,
# 2026/05/27) adds to its mirror list, in its order; core-kit's
# bin/core-fetch and the Docker repositories' tools/tc-mirrors.sh have
# the same list (CLAUDE.md: change all of them). A mirror that doesn't
# serve a file, or serves other bytes, is passed over: the sha256 pins
# (TC_KERNEL_SHA256, IMAGE_TCZ_SHA256_*) decide, not the mirror. For
# other extensions a mirror's .md5.txt only catches a broken download:
# a mirror a sync behind serves an old file with a matching .md5.txt,
# so TC_REFERENCE (below) decides which version is current. Set it to others (a local copy of
# the tree, file:///srv/tinycore, say) on the command line or in
# config.mk.
TC_MIRRORS ?= https://distro.ibiblio.org/tinycorelinux \
  https://ftp.nluug.nl/os/Linux/distr/pub/linux/distributions/tinycorelinux \
  https://sunsite.icm.edu.pl/pub/Linux/sunsite.unc.edu/distributions/tinycorelinux \
  https://sunsite2.icm.edu.pl/pub/Linux/sunsite.unc.edu/distributions/tinycorelinux \
  https://mirror.cedia.org.ec/tinycorelinux \
  https://mirrors.dotsrc.org/tinycorelinux \
  https://mirrors.163.com/tinycorelinux
# TC_HTTP=yes: Tiny Core's own site after them, which serves plain
# HTTP only (its HTTPS port resets the connection).
TC_HTTP    ?= no
# The lists the scripts get, each one argument, URLs separated by
# spaces: the bases of Tiny Core's tree, and their tcz directories.
TC_BASES   = $(strip $(TC_MIRRORS:%/=%) $(if $(filter yes,$(TC_HTTP)),http://repo.tinycorelinux.net))
TCZ_BASES  = $(foreach base,$(TC_BASES),$(base)/$(TC_SERIES)/$(TC_ARCH)/tcz)
# TC_REFERENCE: where tcz-get-deps reads md5.db.gz, Tiny Core's own
# list of every extension's md5, to pass over a mirror that serves
# another version (one a sync behind passes its own .md5.txt: on
# December 20, 2026, distro.ibiblio.org and three others served
# openssl 3.5.2 and gnupg 2.1.9 where Tiny Core had 3.5.9 and 2.5.24).
# Tiny Core's own site, over plain HTTP, which can only make a mirror
# refused, never accepted (bin/tcz-get-deps). Empty: no check.
TC_REFERENCE ?= http://repo.tinycorelinux.net
TCZ_REFERENCE = $(if $(strip $(TC_REFERENCE)),$(TC_REFERENCE:%/=%)/$(TC_SERIES)/$(TC_ARCH)/tcz)
# Exported, so a package's own call to tcz-get-deps uses it too.
export TCZ_REFERENCE
# tcz_urls NAME.tcz: that file's URL on each base, in order.
tcz_urls   = $(foreach base,$(TCZ_BASES),$(base)/$(1))
# tcz_fetch NAME.tcz,FILE,SHA256: tcz-fetch NAME.tcz into FILE, from
# the first base that gives the pinned bytes.
tcz_fetch  = $(TCZ_KIT)/bin/tcz-fetch $(firstword $(call tcz_urls,$(1))) $(2) '$(3)' \
  $(wordlist 2,$(words $(TCZ_BASES)),$(call tcz_urls,$(1)))

# TC_MIRROR (one mirror, plain HTTP) and TCZ_MIRROR were the settings
# before TC_MIRRORS: a package that still sets one stops here, rather
# than having it ignored.
ifneq ($(origin TC_MIRROR)$(origin TCZ_MIRROR),undefinedundefined)
$(error TC_MIRROR and TCZ_MIRROR are gone: set TC_MIRRORS, a list of Tiny Core mirrors, in their place (docs/testing-in-qemu.md, "Tiny Core's mirrors"); TC_HTTP=yes adds Tiny Core's own site over plain HTTP)
endif
# A package can also read them without setting them: the old kit set
# both, so a Makefile could download from $(TCZ_MIRROR)/NAME.tcz, or
# call "tcz-get-deps $(TCZ_MIRROR) CACHE ...". Unset, the first is
# "/NAME.tcz" and tcz-fetch only says the download failed; the second
# moves every argument one place left and fails on the wrong one.
# Defined as errors, a rule that reads one stops with the reason, when
# make expands it (they are recursive variables, so a package that
# never reads them never sees the error). They are defined after the
# check above, which asks whether the package set them.
TC_MIRROR  = $(error TC_MIRROR is gone since tcz-kit 0.2.0: download one official extension with $$(call tcz_fetch,NAME.tcz,FILE,SHA256), or pass '$$(TC_BASES)' (quoted, one argument) where a script wanted the mirror (docs/writing-a-package.md, "A new kit"))
TCZ_MIRROR = $(error TCZ_MIRROR is gone since tcz-kit 0.2.0: download one official extension with $$(call tcz_fetch,NAME.tcz,FILE,SHA256), or give tcz-get-deps '$$(TCZ_BASES)' (quoted, one argument) and --kernel $$(TC_KERNEL_RELEASE) (docs/writing-a-package.md, "A new kit"))

# The emulated machine. 486 is what Tiny Core's rules ask of an x86
# extension (its wiki: -march=i486); pentium2 is the ThinkPad 560Z's
# CPU. QEMU's 486 refuses cmov, fcomi, cmpxchg8b and SSE, but runs
# rdtsc, cpuid, MMX, the long nop and fisttp: only the scan covers
# those (tcz-scan-sse).
# TCZ_CPU: the oldest CPU the package's programs run on, said once:
# i486 (Tiny Core's rule, the default), i586 or pentium2 (Go programs,
# gh-tcz and glab-tcz). It sets QEMU_CPU's default (486, pentium,
# pentium2) and TCZ_SCAN_SSE, tcz-scan-sse with --cpu TCZ_CPU, for a
# package's own scan line. (tcz-scan-sse itself is shared with
# core-kit, so the level is passed to it, not read by it.) Before it, a package set both, or set one
# and forgot the other (git-tcz scanned for an i486 and said "Pentium
# II"; glab-tcz booted a 486, where no Go program starts).
# DEPS_SCAN_CPU, for Tiny Core's own extensions, doesn't follow it.
# Official Tiny Core 17 needs about 80 MB to boot.
TCZ_CPU      ?= i486
tcz_qemu_cpu_i486     = 486
tcz_qemu_cpu_i586     = pentium
tcz_qemu_cpu_pentium2 = pentium2
ifeq ($(tcz_qemu_cpu_$(TCZ_CPU)),)
$(error TCZ_CPU=$(TCZ_CPU): the CPU is i486, i586 or pentium2)
endif
QEMU_CPU     ?= $(tcz_qemu_cpu_$(TCZ_CPU))
TCZ_SCAN_SSE  = $(TCZ_KIT)/bin/tcz-scan-sse --cpu $(TCZ_CPU)
QEMU_RAM     ?= 96
QEMU_NETWORK ?= none
QEMU_TIMEOUT ?= 900
# More options for qemu-system-i386, after the kit's (tcz-qemu):
# "-icount shift=2" makes a program's own timing read as a CPU of 250
# million instructions a second (docs/testing-in-qemu.md).
QEMU_EXTRA   ?=
export TCZ_QEMU_EXTRA = $(QEMU_EXTRA)
# More Tiny Core boot codes, on the kernel's command line after the
# kit's, for every boot (qemu-test, qemu-test-alone, qemu-shell):
# "vga=788" boots with an 800x600x16 VESA framebuffer, /dev/fb0, for
# a program that draws on the console. A test types on the console
# with guest/tcz-keys.sh (docs/testing-in-qemu.md, "The console").
QEMU_BOOTCODES ?=
export TCZ_QEMU_BOOTCODES = $(QEMU_BOOTCODES)
# QEMU_AUDIO = wav: an AC97 sound card, and what the guest plays on it
# written to QEMU_AUDIO_WAV (each TEST_ALONE boot: QEMU_ALONE_DIR/NAME/
# audio.wav), emptied before each boot. The guest needs alsa.tcz (its
# tree brings the driver): put it in TEST_DEPS. tcz-wav-check FILE
# says whether something was played (docs/testing-in-qemu.md).
QEMU_AUDIO     ?=
QEMU_AUDIO_WAV ?= $(BUILD_DIR)/qemu-audio.wav
ifneq ($(filter-out wav,$(QEMU_AUDIO)),)
$(error QEMU_AUDIO is "wav" or empty, not "$(QEMU_AUDIO)")
endif
# QEMU_RECORD = DIR: while the test runs, QEMU takes a picture of the
# emulated screen QEMU_RECORD_FPS times a second (its monitor's
# screendump), into DIR: frame-NNNNNN.png, frames.txt (each frame's
# time) and chapters.txt (the times of the serial log's "== " lines,
# the sections of the test). QEMU_RECORD_START: a text of the serial
# log to wait for before the first picture ("== test/", say: no boot
# messages), no single quote in it. "make qemu-video" sets QEMU_RECORD
# to QEMU_VIDEO_FRAMES and makes QEMU_VIDEO from it with tcz-video
# (docs/testing-in-qemu.md, "A video of the test").
QEMU_RECORD       ?=
QEMU_RECORD_FPS   ?= 8
QEMU_RECORD_START ?=
QEMU_VIDEO_FRAMES = $(BUILD_DIR)/qemu-frames
QEMU_VIDEO        = $(BUILD_DIR)/qemu-video.mp4
# The same for several guests (make qemu-video-peers): their screens
# side by side in one video, in step.
QEMU_PEERS_VIDEO_FRAMES = $(BUILD_DIR)/qemu-peers-frames
QEMU_PEERS_VIDEO        = $(BUILD_DIR)/qemu-peers-video.mp4
# What both videos show of the recording. QEMU_VIDEO_END: a text of the
# "== " line of the section to stop at ("== the end", say, printed
# before the test's last checks), no single quote in it; empty, or
# never printed: the whole recording. QEMU_VIDEO_CROP: WIDTHxHEIGHT,
# the middle of the screen, where a window is with no window manager,
# or WIDTHxHEIGHT+X+Y. The frames are all kept either way.
QEMU_VIDEO_END  ?=
QEMU_VIDEO_CROP ?=
TCZ_VIDEO = $(TCZ_KIT)/bin/tcz-video $(if $(QEMU_VIDEO_END),--end '$(QEMU_VIDEO_END)') \
  $(if $(QEMU_VIDEO_CROP),--crop '$(QEMU_VIDEO_CROP)')
QEMU_DISK     = $(BUILD_DIR)/qemu-disk
# Kept after the test: "tail -f" it to follow a test while it runs.
QEMU_SERIAL_LOG = $(BUILD_DIR)/qemu-serial.log
# The files the test left in $TCZ_ARTIFACTS (screenshots, logs), and
# on a timeout, qemu-timeout.png: the emulated screen at that moment.
QEMU_ARTIFACTS = $(BUILD_DIR)/qemu-artifacts
DEPS_SCAN_DIR = $(BUILD_DIR)/deps-scan
TC_REPORT_DIR = $(BUILD_DIR)/tc-report
# A versioned extension's NAME already holds a version (poppler-26.04):
# set SOURCES_NAME in config.mk to drop the doubled one
# (poppler-26.04-26.04.0-src.tar.gz), say poppler-$(VERSION)-src.tar.gz.
SOURCES_NAME ?= $(NAME)-$(VERSION)-src.tar.gz

# The unstripped programs, kept beside the release
# (NAME-VERSION-symbols.tar.xz, tcz-symbols): for gdb on a core dump,
# and to scan a release again (docs/decisions.md, 11). The kit's own
# copies are the files tcz-normalize strips, saved first in
# KIT_SYMBOLS_DIR. SYMBOLS names a package's, when it strips its
# programs itself: files or directories, laid out any way
# (build/compile/symbols/, build/compile/gh.symbols), each copy matched
# to the program that ships by its code. SYMBOLS_DIR, 0.2.1's name for
# it, still works. KEEP_SYMBOLS = no keeps none: for a package whose
# unstripped programs are published elsewhere or too big to be worth
# it (none sets it today: rust-tcz and gh-tcz keep theirs).
SYMBOLS         ?=
SYMBOLS_DIR     ?=
KIT_SYMBOLS_DIR  = $(BUILD_DIR)/symbols
SYMBOLS_NAME    ?= $(NAME)-$(VERSION)-symbols.tar.xz
KEEP_SYMBOLS    ?= yes

# Several machines (make qemu-test-peers, docs/testing-in-qemu.md,
# "Several machines"): QEMU_PEERS guests booted at once from the same
# test disk, on one emulated Ethernet (tcz-qemu-peers: guest N is
# 10.0.50.N, fd50::N with IPv6), each running PEERS_TEST_SCRIPT, which
# tells them apart by TCZ_PEER and meets the others with
# tcz_peers_wait (guest/tcz-peers.sh). Set PEERS_TEST_SCRIPT in
# config.mk and "make test" and the release run it too, after
# qemu-test-alone; on the command line, for one run. Each guest's
# output, serial log and artifacts: QEMU_PEERS_DIR/peer-N/.
QEMU_PEERS        ?= 2
PEERS_TEST_SCRIPT ?=
QEMU_PEERS_DIR     = $(BUILD_DIR)/qemu-peers
QEMU_PEERS_DISK    = $(BUILD_DIR)/qemu-peers-disk

# The guest script qemu-test runs once the extensions are loaded: the
# package's test. Another one runs without editing it, a demo or one
# section of the test: make qemu-test TEST_SCRIPT=test/tour.sh. It is
# copied into the disk's test/ (with TEST_DIR's files and TEST_FILES)
# and run from there, by its name, the same way.
TEST_SCRIPT ?= $(TEST_DIR)/run.sh
TEST_SCRIPT_NAME = $(notdir $(TEST_SCRIPT))

# Extensions the package's test needs but its extensions don't, such
# as an X server to start a program on, without .tcz. qemu-disk puts
# them and their dependencies on the test disk; guest/run.sh loads
# them after the package's own, before the library check.
TEST_DEPS ?=

# Whether guest/run.sh loads the extensions before the test script:
# yes, or no to leave loading to the script, which finds them in
# /mnt/sda/extensions and their names in TCZ_EXTENSIONS and
# TCZ_TEST_DEPS. For a test or a video of what a person sees while
# loading (make qemu-video TEST_LOAD=no TEST_SCRIPT=test/video.sh,
# with the script typing tce-load on the console): run.sh's own
# loading goes to the serial log only. With no, run.sh's library check
# is left out too, since nothing is loaded yet. docs/decisions.md, 29.
TEST_LOAD ?= yes
ifeq ($(filter yes no,$(TEST_LOAD)),)
$(error TEST_LOAD is yes or no, not "$(TEST_LOAD)")
endif

# Extensions tested alone as well, each in a QEMU boot of its own
# (qemu-test-alone, after qemu-test): on the disk, only that
# extension, what its own .dep brings (the package's other extensions
# included, from OUT_DIR, if it names them) and TEST_DEPS. The main
# test loads every extension the package makes, so an extension whose
# .dep forgets another of the package's still passes there; a meta
# extension loaded first hides it entirely. test/run.sh gets
# TCZ_ALONE set to the extension, and empty in the main test.
# docs/decisions.md, 28.
TEST_ALONE ?=
$(foreach ext,$(TEST_ALONE),$(if $(filter $(ext),$(EXTENSIONS)),,$(error TEST_ALONE names $(ext), which isn't in EXTENSIONS)))
QEMU_ALONE_DIR = $(BUILD_DIR)/qemu-alone

# One more boot (make qemu-boot), for a package's extra tests: BOOT
# names one or more of EXTENSIONS, each booted the way qemu-test-alone
# boots it (that extension and what its .dep brings, TEST_DEPS,
# TEST_SCRIPT, TEST_FILES), in BOOT_DIR/<extension>/, with whatever
# QEMU_CPU, QEMU_NETWORK, QEMU_RAM... the command line gives. It boots
# what's in OUT_DIR and builds nothing: run it after "make check" (or
# make test), or call it with $(MAKE) from a target of the package's
# that depends on what must come first (docs/testing-in-qemu.md, "One
# more boot"). A meta extension in BOOT boots the whole package.
BOOT ?=
BOOT_DIR ?= $(BUILD_DIR)/qemu-boot
$(foreach ext,$(BOOT),$(if $(filter $(ext),$(EXTENSIONS)),,$(error BOOT names $(ext), which isn't in EXTENSIONS)))

# Files the build makes that the test needs, such as a program
# compiled for the test only. qemu-disk copies them next to
# test/run.sh, after test/'s own files. Each needs a rule that makes
# it: a target of the package's Makefile, or "FILE: STEP" for a file
# an earlier step makes.
TEST_FILES ?=

# The CPU the package's dependencies, and its test's (TEST_DEPS), are
# scanned for before the QEMU test (deps-scan: warnings, never a
# failure), along with the libraries and dependencies each official
# one lacks: i486, i586 or pentium2 (tcz-scan-sse describes them).
# Empty skips the scan. For each official extension with findings, it
# writes a draft to send to Tiny Core in build/deps-scan/report/.
DEPS_SCAN_CPU ?= i486

# The downloads the sources archive holds, at their paths
# (cache/foo-1.2.3.tar.gz, cache/crates): the upstream source the
# extensions are built from. "make sources", and the release, write
# NAME-VERSION-src.tar.gz with the package's files, the kit and these.
SOURCE_FILES ?=

# Directories with extensions that aren't on the mirror, which the
# package or its test depends on: another package's release/VERSION/,
# for example. tcz-get-deps looks for each dependency there, in
# order, before the mirror.
LOCAL_DEP_DIRS ?=

# Where "tcz-crates fetch" downloads a Rust program's crates:
# crates.io's file server, which has NAME/NAME-VERSION.crate.
CRATES_URL ?= https://static.crates.io/crates

# Official extensions a compile image loads without their .dep: a -dev
# whose .dep names something the mirror doesn't have, or one whose
# tree reaches alsa-modules-KERNEL, which Docker can't load (its uname
# -r is the build machine's kernel). "make image-tcz" downloads each
# into IMAGE_TCZ_DIR, pinned by IMAGE_TCZ_SHA256_<name>
# (writing-a-package.md, section 3).
IMAGE_TCZ ?=
IMAGE_TCZ_DIR ?= $(CACHE_DIR)/image-tcz
# What a compile step depends on: "STEP: $(IMAGE_TCZ_FILES) | image-tcz".
IMAGE_TCZ_FILES = $(IMAGE_TCZ:%=$(IMAGE_TCZ_DIR)/%.tcz)

# Docker, for packages that compile inside a Tiny Core image with
# tcz-docker-export. Empty DOCKER means "docker" if it can reach the
# daemon, otherwise "sudo docker". Exported, so the script sees them.
DOCKER             ?=
DOCKER_BUILD_FLAGS ?=
export DOCKER DOCKER_BUILD_FLAGS

# The images to compile in (TC_IMAGE) and to compare with
# (TC_IMAGE_CHECK, make compare-bases), and their platforms.
include $(TCZ_KIT)/lib/images.mk

# The Dockerfile compare-bases reads to know if the package compiles
# in TC_IMAGE ("ARG TC_IMAGE"): a package whose compile image is
# another (rust-i486's, say) can't be compiled in TC_IMAGE_CHECK.
COMPILE_DOCKERFILE ?= Dockerfile

# Shell scripts "make lint" checks with shellcheck, as POSIX sh
# (busybox ash's dialect), following what they source (-x). "make
# check" runs lint too, so a release needs them clean. Empty: lint
# says so and passes (a package with no shell scripts of its own).
LINT_FILES ?=

# Debian/Ubuntu packages "make host-setup" installs besides the
# kit's own (tcz-host-setup lists those).
HOST_PACKAGES ?=

# "make publish": the package's GitLab project
# (https://gitlab.com/GROUP/NAME-tcz: the release's title is its last
# part and VERSION) and the signing key's public part, a file in the
# package's repository (gpg --export --armor). Both empty: the
# package isn't published (writing-a-package.md, "A new release").
# SIGNING_KEY_FPR, when set, is the fingerprint SIGNING_KEY's file
# must hold (gpg --show-keys): make publish and publish-check stop on
# a stale or wrong key file. SIGNING_KEY is the file, never the
# fingerprint.
PROJECT_URL ?=
SIGNING_KEY ?=
SIGNING_KEY_FPR ?=

# GITHUB_URL: the package's GitHub repository too
# (https://github.com/OWNER/NAME-tcz), for make publish to publish the
# same release there after GitLab's (tcz-gh-release). Empty: GitLab
# only.
GITHUB_URL ?=

# Pointers (tcz-release-pointers, writing-a-package.md, "Pointers"):
# make release writes NAME.tcz.pointer for each .tcz, listed in
# SHA256SUMS, so a pointer mirror can offer the package to Tiny Core.
# Each names the release links of PROJECT_URL and GITHUB_URL, so make
# release writes none when both are empty.
# POINTER_TARGET is what the package's programs need to run, the
# libraries and the lowest CPU: Tiny Core's own libraries, and the CPU
# TCZ_CPU names, so tinycore for an i486 (official Tiny Core's level),
# tinycore-pentium2 for a package that needs a Pentium II. A machine
# is offered only the pointers of the targets it says it runs.
POINTER_TARGET ?= tinycore$(if $(filter-out i486,$(TCZ_CPU)),-$(TCZ_CPU))

# ---------------------------------------------------------------

.PHONY: all release push publish publish-check compare-bases sources symbols tcz companions check tinycore deps-scan tc-report image-tcz qemu-disk qemu-test qemu-test-alone qemu-boot qemu-test-peers qemu-video qemu-video-peers qemu-shell test lint host-setup clean distclean help

all: release ## Build, check, test in QEMU, copy to release/VERSION/

host-setup: ## Install the build machine's tools (Debian/Ubuntu, uses sudo)
	$(TCZ_KIT)/bin/tcz-host-setup $(HOST_PACKAGES)

tcz: stage ## Apply Tiny Core's rules to the staged trees, squash each one
	$(TCZ_KIT)/bin/tcz-changelog check $(INFO_DIR)/changelog.txt $(VERSION)
	rm -rf $(OUT_DIR) $(KIT_SYMBOLS_DIR)
	@# A meta extension's tree: an empty usr/, which stage doesn't make.
	@for ext in $(META_EXTENSIONS); do mkdir -p $(STAGE_DIR)/$$ext/usr || exit 1; done
	@for ext in $(EXTENSIONS); do \
	  case " $(META_EXTENSIONS) " in *" $$ext "*) meta=--meta ;; *) meta= ;; esac; \
	  $(TCZ_KIT)/bin/tcz-normalize $$meta $(if $(filter yes,$(KEEP_SYMBOLS)),--keep-symbols $(KIT_SYMBOLS_DIR)) $(STAGE_DIR)/$$ext $$ext && \
	  $(TCZ_KIT)/bin/tcz-squash $(STAGE_DIR)/$$ext $(OUT_DIR)/$$ext.tcz $(SOURCE_DATE_EPOCH) \
	  || exit 1; \
	done

companions: tcz ## Write .info .dep .list .md5.txt .zsync and SHA256SUMS
	@for ext in $(EXTENSIONS); do \
	  versioned=; \
	  case " $(VERSIONED_NAMES) " in *" $$ext "*) versioned=--versioned-name ;; esac; \
	  $(TCZ_KIT)/bin/tcz-companions $(OUT_DIR) $$ext $(VERSION) $(INFO_DIR) $$versioned \
	  || exit 1; \
	done
	cd $(OUT_DIR) && sha256sum *.tcz > SHA256SUMS

check: lint companions ## Check every .tcz and its files against Tiny Core's rules, and the shell scripts
	@for ext in $(EXTENSIONS); do \
	  case " $(META_EXTENSIONS) " in *" $$ext "*) meta=--meta ;; *) meta= ;; esac; \
	  $(TCZ_KIT)/bin/tcz-check $$meta $(OUT_DIR) $$ext $(VERSION) || exit 1; \
	done

tinycore: ## Download the official Tiny Core kernel and core.gz (or TC_BOOT_SOURCES's)
ifeq ($(TC_BOOT_SOURCES),)
	$(TCZ_KIT)/bin/tcz-get-tinycore $(TC_RELEASE) $(TC_ARCH) $(TC_CACHE) \
	  $(TC_KERNEL_SHA256) $(TC_CORE_SHA256) '$(TC_BASES)'
else
	$(TCZ_KIT)/bin/tcz-get-boot $(TC_BOOT_SOURCES) $(TC_CACHE)
endif
	@# A bzImage holds its version string in plain text ("6.18.35-tinycore (tc@...").
	@grep -qaF '$(TC_KERNEL_RELEASE) (' $(TC_CACHE)/vmlinuz \
	  || { echo "tinycore: $(TC_CACHE)/vmlinuz isn't release $(TC_KERNEL_RELEASE): set TC_KERNEL_RELEASE with TC_KERNEL_SHA256." >&2; exit 1; }

# TEST_DEPS without .tcz, in case some were written with it.
TEST_DEPS_NAMES = $(patsubst %.tcz,%,$(TEST_DEPS))

# The disk the emulated Tiny Core sees as /dev/sda (guest/run.sh
# describes its layout).
# The checks tcz-scan-deps runs on official extensions: instructions
# the CPU lacks, and with the mirror's indexes (kept in TCZ_CACHE) and
# core.gz, the dependencies and libraries their trees lack.
SCAN_DEPS = $(TCZ_KIT)/bin/tcz-scan-deps --mirror '$(TCZ_BASES)' --kernel $(TC_KERNEL_RELEASE) --cache $(TCZ_CACHE) \
  --base $(TC_CACHE)/core.gz

deps-scan: companions tinycore ## Warn about what official dependencies lack: instructions, libraries
ifneq ($(strip $(DEPS_SCAN_CPU)),)
	rm -rf $(DEPS_SCAN_DIR)
	mkdir -p $(DEPS_SCAN_DIR)
	@# The package's own extensions first, so a dependency's tree that
	@# names one (a replacement) uses it rather than the mirror's.
	@for ext in $(EXTENSIONS); do cp $(OUT_DIR)/$$ext.tcz $(DEPS_SCAN_DIR)/ || exit 1; done
	$(if $(TEST_DEPS),printf '%s.tcz\n' $(TEST_DEPS_NAMES),:) > $(BUILD_DIR)/test-deps.dep
	$(TCZ_KIT)/bin/tcz-get-deps --kernel $(TC_KERNEL_RELEASE) --tree-kernel $(TC_MIRROR_KERNEL_RELEASE) $(foreach dir,$(LOCAL_DEP_DIRS),--local $(dir)) \
	  '$(TCZ_BASES)' $(TCZ_CACHE) $(DEPS_SCAN_DIR) \
	  $(foreach ext,$(EXTENSIONS),$(OUT_DIR)/$(ext).tcz.dep) $(BUILD_DIR)/test-deps.dep
	$(SCAN_DEPS) $(foreach ext,$(EXTENSIONS),--skip $(ext)) \
	  $(foreach dir,$(LOCAL_DEP_DIRS),--own-dir $(dir)) \
	  $(foreach ext,$(EXTENSIONS),--package-dep $(OUT_DIR)/$(ext).tcz.dep) \
	  --report $(DEPS_SCAN_DIR)/report $(DEPS_SCAN_CPU) $(DEPS_SCAN_DIR)
else
	@echo "deps-scan: skipped (DEPS_SCAN_CPU is empty)"
endif

# Drafts for Tiny Core about official extensions named in REPORT_TCZ,
# whatever the package's tree: the one a replacement replaces, one
# loaded without its .dep (IMAGE_TCZ), one tcz-get-deps stopped at.
# Each is downloaded alone: its tree's files come from the mirror's
# provides.db, so a broken tree is no obstacle.
tc-report: tinycore ## Draft reports for Tiny Core on official extensions: REPORT_TCZ="SDL2 ..."
	@[ -n "$(strip $(REPORT_TCZ))" ] || { echo 'tc-report: name them: make tc-report REPORT_TCZ="SDL2"'; exit 1; }
	rm -rf $(TC_REPORT_DIR)
	mkdir -p $(TC_REPORT_DIR)/extensions
	printf '%s.tcz\n' $(REPORT_TCZ:%.tcz=%) > $(TC_REPORT_DIR)/REPORT_TCZ.dep
	$(TCZ_KIT)/bin/tcz-get-deps --kernel $(TC_KERNEL_RELEASE) --tree-kernel $(TC_MIRROR_KERNEL_RELEASE) --no-tree '$(TCZ_BASES)' $(TCZ_CACHE) $(TC_REPORT_DIR)/extensions \
	  $(TC_REPORT_DIR)/REPORT_TCZ.dep
	$(SCAN_DEPS) --report $(TC_REPORT_DIR) $(or $(strip $(DEPS_SCAN_CPU)),i486) \
	  $(TC_REPORT_DIR)/extensions

# "make fetch" downloads them too, with what the package's own fetch
# lists: a target with prerequisites only, which the package's adds to.
ifneq ($(strip $(IMAGE_TCZ)),)
.PHONY: fetch
fetch: image-tcz
endif

image-tcz: $(IMAGE_TCZ_FILES) ## Download IMAGE_TCZ, official extensions for the compile image, pinned
	@mkdir -p $(IMAGE_TCZ_DIR)
	@# One not in IMAGE_TCZ any more would still be loaded by the image.
	@for f in $(IMAGE_TCZ_DIR)/*.tcz; do \
	  [ -e "$$f" ] || continue; \
	  case " $(IMAGE_TCZ:%=%.tcz) " in *" $${f##*/} "*) ;; \
	    *) echo "image-tcz: removing $$f (not in IMAGE_TCZ)"; rm -f "$$f" ;; esac; \
	done

# Fetched again when its pin changes, so a new pin takes effect (the
# file keeps its name: tce-load names an extension after its file).
# The pin is written to IMAGE_TCZ_PIN_DIR/NAME.sha256 only when it
# differs from what's there, so editing config.mk elsewhere (a comment,
# another pin) doesn't make the extension newer, nor the compile step
# that depends on it run again. The pins are outside IMAGE_TCZ_DIR,
# which the compile image copies.
IMAGE_TCZ_PIN_DIR ?= $(CACHE_DIR)/image-tcz-pins
IMAGE_TCZ_PINS = $(IMAGE_TCZ:%=$(IMAGE_TCZ_PIN_DIR)/%.sha256)
.PHONY: image-tcz-force
$(IMAGE_TCZ_PINS): $(IMAGE_TCZ_PIN_DIR)/%.sha256: image-tcz-force
	@mkdir -p $(IMAGE_TCZ_PIN_DIR)
	@printf '%s\n' '$(IMAGE_TCZ_SHA256_$*)' > $@.new
	@if cmp -s $@.new $@; then rm -f $@.new; else mv $@.new $@; fi
$(IMAGE_TCZ_FILES): $(IMAGE_TCZ_DIR)/%.tcz: $(IMAGE_TCZ_PIN_DIR)/%.sha256
	$(call tcz_fetch,$*.tcz,$@,$(IMAGE_TCZ_SHA256_$*))
	@touch $@

qemu-disk: check tinycore deps-scan $(TEST_FILES)
	rm -rf $(QEMU_DISK)
	mkdir -p $(QEMU_DISK)/extensions
	@for ext in $(EXTENSIONS); do \
	  cp $(OUT_DIR)/$$ext.tcz $(QEMU_DISK)/extensions/ || exit 1; \
	  if [ -f $(OUT_DIR)/$$ext.tcz.dep ]; then cp $(OUT_DIR)/$$ext.tcz.dep $(QEMU_DISK)/extensions/; fi; \
	done
	@# TEST_DEPS as one more .dep file, so tcz-get-deps resolves them too.
	$(if $(TEST_DEPS),printf '%s.tcz\n' $(TEST_DEPS_NAMES),:) > $(BUILD_DIR)/test-deps.dep
	$(TCZ_KIT)/bin/tcz-get-deps --kernel $(TC_KERNEL_RELEASE) --tree-kernel $(TC_MIRROR_KERNEL_RELEASE) $(foreach dir,$(LOCAL_DEP_DIRS),--local $(dir)) \
	  '$(TCZ_BASES)' $(TCZ_CACHE) $(QEMU_DISK)/extensions \
	  $(foreach ext,$(EXTENSIONS),$(OUT_DIR)/$(ext).tcz.dep) $(BUILD_DIR)/test-deps.dep
	cp -R $(TEST_DIR) $(QEMU_DISK)/test
	@[ -f $(TEST_SCRIPT) ] || { echo "qemu-disk: TEST_SCRIPT $(TEST_SCRIPT) doesn't exist" >&2; exit 1; }
	@[ -x $(TEST_SCRIPT) ] || echo "qemu-disk: warning: $(TEST_SCRIPT) isn't executable (chmod +x, then git add it): the guest runs it with sh"
	$(if $(TEST_FILES),cp $(TEST_FILES) $(QEMU_DISK)/test/,:)
	cp $(TEST_SCRIPT) $(QEMU_DISK)/test/$(TEST_SCRIPT_NAME)
	cp $(TCZ_KIT)/guest/run.sh $(QEMU_DISK)/run.sh
	cp $(TCZ_KIT)/guest/tcz-x.sh $(QEMU_DISK)/tcz-x.sh
	cp $(TCZ_KIT)/guest/tcz-keys.sh $(QEMU_DISK)/tcz-keys.sh
	cp $(TCZ_KIT)/guest/tcz-peers.sh $(QEMU_DISK)/tcz-peers.sh
	cp $(TCZ_KIT)/lib/keys.tsv $(QEMU_DISK)/keys.tsv
	printf 'TCZ_NAME="%s"\nTCZ_VERSION="%s"\nTCZ_EXTENSIONS="%s"\nTCZ_TEST_DEPS="%s"\nTCZ_ALONE=""\nTCZ_TEST_SCRIPT="%s"\nTCZ_LOAD="%s"\n' \
	  '$(NAME)' '$(VERSION)' '$(EXTENSIONS)' '$(TEST_DEPS_NAMES)' '$(TEST_SCRIPT_NAME)' '$(TEST_LOAD)' > $(QEMU_DISK)/tcz-test.env

qemu-test: qemu-disk ## Boot Tiny Core in QEMU, load the extensions, run test/run.sh (TEST_SCRIPT)
	TCZ_QEMU_AUDIO_WAV='$(if $(QEMU_AUDIO),$(QEMU_AUDIO_WAV))' \
	TCZ_QEMU_RECORD='$(QEMU_RECORD)' TCZ_QEMU_RECORD_FPS='$(QEMU_RECORD_FPS)' \
	TCZ_QEMU_RECORD_START='$(QEMU_RECORD_START)' \
	$(TCZ_KIT)/bin/tcz-qemu test $(TC_CACHE)/vmlinuz $(TC_CACHE)/core.gz \
	  $(QEMU_CPU) $(QEMU_RAM) $(QEMU_DISK) $(QEMU_NETWORK) $(QEMU_TIMEOUT) \
	  $(QEMU_SERIAL_LOG) $(QEMU_ARTIFACTS)

# boot-alone EXTENSIONS, DIR: one boot per extension, each with its
# own disk in DIR/<extension>/: the same layout as qemu-disk's, but the
# extensions are what tcz-get-deps finds from that one extension's
# .dep and TEST_DEPS, with the package's own (OUT_DIR, checked against
# their .md5.txt) as a local directory, the way tce-load would find
# them. Each disk gets its own list of TEST_DEPS (DIR/<extension>/
# test-deps.dep), so a boot depends on nothing qemu-disk wrote. Its
# serial log and artifacts stay in DIR/<extension>/. qemu-test-alone
# and qemu-boot are both this.
define boot-alone
@for ext in $(1); do \
	  dir=$(2)/$$ext; \
	  echo "== $$ext alone, in $$dir: what its .dep brings, and TEST_DEPS"; \
	  rm -rf $$dir && mkdir -p $$dir/disk/extensions && \
	  printf '%s.tcz\n' $$ext > $$dir/alone.dep && \
	  $(if $(TEST_DEPS_NAMES),printf '%s.tcz\n' $(TEST_DEPS_NAMES),:) > $$dir/test-deps.dep && \
	  $(TCZ_KIT)/bin/tcz-get-deps --kernel $(TC_KERNEL_RELEASE) --tree-kernel $(TC_MIRROR_KERNEL_RELEASE) --local $(OUT_DIR) $(foreach d,$(LOCAL_DEP_DIRS),--local $(d)) \
	    '$(TCZ_BASES)' $(TCZ_CACHE) $$dir/disk/extensions $$dir/alone.dep $$dir/test-deps.dep && \
	  cp -R $(TEST_DIR) $$dir/disk/test && \
	  $(if $(TEST_FILES),cp $(TEST_FILES) $$dir/disk/test/ &&,) \
	  cp $(TEST_SCRIPT) $$dir/disk/test/$(TEST_SCRIPT_NAME) && \
	  cp $(TCZ_KIT)/guest/run.sh $(TCZ_KIT)/guest/tcz-x.sh $(TCZ_KIT)/guest/tcz-keys.sh \
	    $(TCZ_KIT)/guest/tcz-peers.sh $(TCZ_KIT)/lib/keys.tsv $$dir/disk/ && \
	  printf 'TCZ_NAME="%s"\nTCZ_VERSION="%s"\nTCZ_EXTENSIONS="%s"\nTCZ_TEST_DEPS="%s"\nTCZ_ALONE="%s"\nTCZ_TEST_SCRIPT="%s"\nTCZ_LOAD="%s"\n' \
	    '$(NAME)' '$(VERSION)' "$$ext" '$(TEST_DEPS_NAMES)' "$$ext" '$(TEST_SCRIPT_NAME)' '$(TEST_LOAD)' > $$dir/disk/tcz-test.env && \
	  TCZ_QEMU_AUDIO_WAV='$(if $(QEMU_AUDIO),'"$$dir"'/audio.wav)' \
	  $(TCZ_KIT)/bin/tcz-qemu test $(TC_CACHE)/vmlinuz $(TC_CACHE)/core.gz \
	    $(QEMU_CPU) $(QEMU_RAM) $$dir/disk $(QEMU_NETWORK) $(QEMU_TIMEOUT) \
	    $$dir/serial.log $$dir/artifacts \
	  || exit 1; \
	done
endef

qemu-test-alone: qemu-test ## Boot again for each of TEST_ALONE, with only what its .dep brings
	$(call boot-alone,$(TEST_ALONE),$(QEMU_ALONE_DIR))

# One more boot of what's built, nothing else built or booted first
# (BOOT, above). The package's extensions in OUT_DIR are checked, not
# made. TEST_FILES are prerequisites: one with a rule is made if it's
# out of date; one that a step of the package writes just before (a
# server's address), with no rule, only has to exist. tinycore only
# checks the cached files.
qemu-boot: tinycore $(TEST_FILES) ## One more boot of BOOT (built already), with this command line's CPU, network, TEST_DEPS, TEST_SCRIPT
	@[ -n "$(strip $(BOOT))" ] || { echo "qemu-boot: name what to boot, one or more of EXTENSIONS: make qemu-boot BOOT=$(firstword $(EXTENSIONS)) QEMU_CPU=pentium2" >&2; exit 1; }
	@for ext in $(EXTENSIONS); do \
	  [ -f $(OUT_DIR)/$$ext.tcz ] && [ -f $(OUT_DIR)/$$ext.tcz.md5.txt ] \
	  || { echo "qemu-boot: $(OUT_DIR)/$$ext.tcz (or its .md5.txt) is missing: qemu-boot boots what's built, it builds nothing. Run make check (or make test) first." >&2; exit 1; }; \
	done
	@[ -f $(TEST_SCRIPT) ] || { echo "qemu-boot: TEST_SCRIPT $(TEST_SCRIPT) doesn't exist" >&2; exit 1; }
	$(call boot-alone,$(BOOT),$(BOOT_DIR))

# QEMU_PEERS guests from one disk: qemu-disk's, with PEERS_TEST_SCRIPT
# as the script each runs (its own copy, QEMU_PEERS_DISK, so
# qemu-test's stays as it is). tcz-qemu-peers boots them together and
# fails if any guest's test failed. QEMU_RECORD and QEMU_AUDIO work
# per guest: QEMU_RECORD/peer-N/, QEMU_PEERS_DIR/peer-N/audio.wav.
qemu-test-peers: qemu-disk ## Boot QEMU_PEERS guests on one network, each running PEERS_TEST_SCRIPT
	@[ -n "$(PEERS_TEST_SCRIPT)" ] || { echo "qemu-test-peers: set PEERS_TEST_SCRIPT, the script every guest runs: make qemu-test-peers PEERS_TEST_SCRIPT=test/peers.sh" >&2; exit 1; }
	@[ -f $(PEERS_TEST_SCRIPT) ] || { echo "qemu-test-peers: PEERS_TEST_SCRIPT $(PEERS_TEST_SCRIPT) doesn't exist" >&2; exit 1; }
	rm -rf $(QEMU_PEERS_DISK)
	cp -R $(QEMU_DISK) $(QEMU_PEERS_DISK)
	cp $(PEERS_TEST_SCRIPT) $(QEMU_PEERS_DISK)/test/$(notdir $(PEERS_TEST_SCRIPT))
	sed 's/^TCZ_TEST_SCRIPT=.*/TCZ_TEST_SCRIPT="$(notdir $(PEERS_TEST_SCRIPT))"/' $(QEMU_DISK)/tcz-test.env > $(QEMU_PEERS_DISK)/tcz-test.env
	TCZ_QEMU_AUDIO_WAV='$(QEMU_AUDIO)' TCZ_QEMU_RECORD='$(QEMU_RECORD)' TCZ_QEMU_RECORD_FPS='$(QEMU_RECORD_FPS)' \
	TCZ_QEMU_RECORD_START='$(QEMU_RECORD_START)' \
	$(TCZ_KIT)/bin/tcz-qemu-peers $(QEMU_PEERS) $(TC_CACHE)/vmlinuz $(TC_CACHE)/core.gz \
	  $(QEMU_CPU) $(QEMU_RAM) $(QEMU_PEERS_DISK) $(QEMU_TIMEOUT) $(QEMU_PEERS_DIR)

# record-video TEST,RECORD,FRAMES,VIDEO: the target TEST, recorded into
# RECORD (QEMU_RECORD), then the MP4 of FRAMES, RECORD or each guest's
# directory in it, with the test's sections as chapters, if this
# machine has ffmpeg. The video is made when the test fails too (a
# failed test's is the one to watch), and the target fails then. A make
# of its own, so that QEMU_RECORD reaches TEST whatever config.mk says.
define record-video
@status=0; \
	$(MAKE) --no-print-directory $(1) QEMU_RECORD=$(2) || status=$$?; \
	for dir in $(3); do \
	  [ -s $$dir/frames.txt ] || { echo "$@: no frames in $$dir"; exit 1; }; \
	done; \
	if command -v ffmpeg > /dev/null 2>&1; then \
	  $(TCZ_VIDEO) $(3) $(4) || status=1; \
	else \
	  echo "$@: no ffmpeg on this machine (sudo apt-get install ffmpeg): the frames are in $(2), tcz-video makes the video"; \
	fi; \
	exit $$status
endef

qemu-video: ## Record qemu-test as a video: build/qemu-video.mp4 (needs ffmpeg)
	$(call record-video,qemu-test,$(QEMU_VIDEO_FRAMES),$(QEMU_VIDEO_FRAMES),$(QEMU_VIDEO))

qemu-video-peers: ## Record qemu-test-peers as one video, the guests side by side: build/qemu-peers-video.mp4
	$(call record-video,qemu-test-peers,$(QEMU_PEERS_VIDEO_FRAMES),$(foreach peer,$(shell seq $(QEMU_PEERS)),$(QEMU_PEERS_VIDEO_FRAMES)/peer-$(peer)),$(QEMU_PEERS_VIDEO))

# "make test": a phony target, or make takes the package's test/
# directory for an up-to-date file and does nothing.
# With PEERS_TEST_SCRIPT set, the several-machine test too.
PEERS_TEST = $(if $(strip $(PEERS_TEST_SCRIPT)),qemu-test-peers)

test: qemu-test qemu-test-alone $(PEERS_TEST) ## The test boots: qemu-test, qemu-test-alone, and qemu-test-peers with PEERS_TEST_SCRIPT

qemu-shell: qemu-disk ## Interactive Tiny Core with the test disk at /mnt/sda
	$(TCZ_KIT)/bin/tcz-qemu shell $(TC_CACHE)/vmlinuz $(TC_CACHE)/core.gz \
	  $(QEMU_CPU) $(QEMU_RAM) $(QEMU_DISK) $(QEMU_NETWORK)

# The sources archive goes in build/out/ with the .tcz files, and in
# SHA256SUMS (rewritten: companions writes it for the .tcz alone).
sources: ## Write NAME-VERSION-src.tar.gz: the package's files, the kit, SOURCE_FILES
	$(TCZ_KIT)/bin/tcz-sources $(foreach d,$(LOCAL_DEP_DIRS),--local $(d)) \
	  $(OUT_DIR)/$(SOURCES_NAME) $(NAME) $(VERSION) \
	  $(SOURCE_DATE_EPOCH) $(TCZ_KIT) $(SOURCE_FILES)
	@# With no .tcz yet (make sources alone, in a fresh checkout or an
	@# unpacked archive), the archive alone.
	cd $(OUT_DIR) && set -- *.tcz && { [ -e "$$1" ] || shift; } \
	  && sha256sum "$$@" $(SOURCES_NAME) > SHA256SUMS

# The unstripped copies, checked against what ships, in one archive.
symbols: ## Write NAME-VERSION-symbols.tar.xz: the unstripped programs (tcz-symbols)
	$(TCZ_KIT)/bin/tcz-symbols $(OUT_DIR)/$(SYMBOLS_NAME) $(SOURCE_DATE_EPOCH) $(STAGE_DIR) \
	  $(KIT_SYMBOLS_DIR) $(SYMBOLS) $(SYMBOLS_DIR)

release: qemu-test qemu-test-alone $(PEERS_TEST) compare-bases ## Copy the tested files and their sources to release/VERSION/
	@# sources runs here, after the tests, not as a prerequisite: with
	@# make -j (or "make sources release") it could run before tcz,
	@# which deletes OUT_DIR, and the release would go out without its
	@# archive. The two checks below say so if it's still missing.
	$(MAKE) sources
	$(if $(filter yes,$(KEEP_SYMBOLS)),$(MAKE) symbols)
	@test -f $(OUT_DIR)/$(SOURCES_NAME) || { echo "release: $(OUT_DIR)/$(SOURCES_NAME) is missing: run plain 'make', or 'make sources' after the build." >&2; exit 1; }
	@grep -q ' $(SOURCES_NAME)$$' $(OUT_DIR)/SHA256SUMS || { echo "release: SHA256SUMS doesn't list $(SOURCES_NAME): run 'make sources'." >&2; exit 1; }
	rm -rf $(RELEASE_DIR)
	mkdir -p $(dir $(RELEASE_DIR))
	@# cp -a keeps the hard links between NAME.tcz and NAME-VERSION.tcz.
	cp -a $(OUT_DIR) $(RELEASE_DIR)
	@# A publisher pointer per .tcz, before SHA256SUMS lists it: make
	@# publish's signature then covers it.
	$(if $(PROJECT_URL)$(GITHUB_URL),$(TCZ_KIT)/bin/tcz-release-pointers $(RELEASE_DIR) $(VERSION) \
	  $(POINTER_TARGET) '$(PROJECT_URL)' '$(GITHUB_URL)',@echo "release: no PROJECT_URL or GITHUB_URL: no pointers")
	@# The release's SHA256SUMS lists every file in it (the companions
	@# and pointers too): make publish signs it and uploads what it lists.
	cd $(RELEASE_DIR) && rm SHA256SUMS && sha256sum * > SHA256SUMS
	echo "$(BUILT_FROM)" > $(RELEASE_DIR)/built-from.txt
	@echo
	@ls -l $(RELEASE_DIR)

# The commit the release is made from, read when release's recipe
# runs: HEAD, and "-dirty" when a tracked file (the kit/ submodule's
# commit included) differs from it; empty outside git (a sources
# archive). make publish takes only a release made from the commit it
# tags. Not in SHA256SUMS: not published.
BUILT_FROM = $(shell git rev-parse HEAD 2> /dev/null)$(if $(shell git status --porcelain --untracked-files=no 2> /dev/null),-dirty)

# The branch on every host config.mk names, checked on each (tcz-push):
# make publish takes only a HEAD they all have. CREATE=yes makes the
# projects that aren't there, public; without it, one that isn't there
# stops the push, since a typo in config.mk looks the same.
push: ## Push the branch to PROJECT_URL and GITHUB_URL, and check each has it (CREATE=yes makes those missing, public)
	@[ -n "$(PROJECT_URL)$(GITHUB_URL)" ] \
	  || { echo "make push needs PROJECT_URL, GITHUB_URL or both in config.mk (writing-a-package.md, \"Pushing to both hosts\")" >&2; exit 1; }
	$(TCZ_KIT)/bin/tcz-push $(if $(filter yes,$(CREATE)),--create) '$(PROJECT_URL)' '$(GITHUB_URL)'

# release/VERSION/ as a GitLab release (tcz-glab-release, which checks
# it, signs SHA256SUMS and uploads with glab), then, with GITHUB_URL,
# as a GitHub release (tcz-gh-release, gh), described by the main
# extension's .info. VERSION is the tag: config.mk's, never one given
# on make's command line or in the environment, which would publish a
# release under a name config.mk doesn't have.
publish: ## Sign release/VERSION/ and publish it on GitLab, and GitHub with GITHUB_URL (PROJECT_URL, SIGNING_KEY)
	@[ -n "$(PROJECT_URL)" ] && [ -n "$(SIGNING_KEY)" ] \
	  || { echo "make publish needs PROJECT_URL and SIGNING_KEY in config.mk (writing-a-package.md, \"A new release\")" >&2; exit 1; }
	@[ "$(origin VERSION)" = file ] \
	  || { echo "VERSION=$(VERSION) comes from the $(origin VERSION): make publish takes config.mk's" >&2; exit 1; }
	GLAB_KEY_FINGERPRINT='$(SIGNING_KEY_FPR)' \
	$(TCZ_KIT)/bin/tcz-glab-release $(notdir $(patsubst %/,%,$(PROJECT_URL))) $(VERSION) $(RELEASE_DIR) \
	  $(PROJECT_URL) $(SIGNING_KEY) $(NAME).tcz.info
	@# The same release on GitHub, with the signature made above.
	$(if $(GITHUB_URL),GH_KEY_FINGERPRINT='$(SIGNING_KEY_FPR)' GH_DRY_RUN='$(GLAB_DRY_RUN)' \
	$(TCZ_KIT)/bin/tcz-gh-release $(notdir $(patsubst %/,%,$(PROJECT_URL))) $(VERSION) $(RELEASE_DIR) \
	  $(GITHUB_URL) $(SIGNING_KEY) $(NAME).tcz.info)

# "make publish-check": every check make publish runs, then stops,
# saying what it would sign and upload. Nothing is signed or sent; glab
# and the key's secret part needn't be here. Run it after make push.
publish-check: ## Check what make publish would publish, and stop before signing
	@$(MAKE) --no-print-directory publish GLAB_DRY_RUN=yes

# "make compare-bases": the package compiled, staged and squashed
# again in TC_IMAGE_CHECK, into CHECK_BUILD_DIR, and the two builds'
# .tcz files compared (tcz-compare-builds): the same files say that
# the compile image's own libraries changed nothing in the package
# (docs/decisions.md, 13). "make release" runs it. Skipped, with a
# line, when TC_IMAGE_CHECK is empty, the package has no Dockerfile
# (gh-tcz and glab-tcz compile on the build machine) or its Dockerfile
# doesn't compile in TC_IMAGE. The second build goes as far as
# companions, not only tcz: companions makes the NAME-VERSION.tcz
# links (VERSIONED_NAMES), and "make release" has made them in OUT_DIR
# by the time it runs this, so a build that stopped at tcz lacked
# them ("MISSING: protoc-36.2.tcz", protoc-tcz, kit 0.2.0).
CHECK_BUILD_DIR = $(BUILD_DIR)/check
compare-bases: tcz ## Compile again in TC_IMAGE_CHECK, and compare the .tcz files with this build's
ifeq ($(strip $(TC_IMAGE_CHECK)),)
	@echo "compare-bases: skipped: TC_IMAGE_CHECK is empty, no image to compare with (docs/decisions.md, 13)"
else
	@if [ ! -f $(COMPILE_DOCKERFILE) ]; then \
	  echo "compare-bases: skipped: no $(COMPILE_DOCKERFILE), the package compiles on the build machine: no compile image to compare"; \
	elif ! grep -qE '^[[:space:]]*ARG[[:space:]]+TC_IMAGE([[:space:]=]|$$)' $(COMPILE_DOCKERFILE) 2> /dev/null; then \
	  from=$$(awk '$$1 == "FROM" { v = $$2; if (substr(v, 1, 1) == "$$") { gsub(/[{}$$]/, "", v); print v }; exit }' $(COMPILE_DOCKERFILE) 2> /dev/null); \
	  if [ -n "$$from" ]; then \
	    echo "compare-bases: skipped, NOT compared: $(COMPILE_DOCKERFILE) compiles in $$from, not TC_IMAGE (no ARG TC_IMAGE)"; \
	  else \
	    echo "compare-bases: skipped: $(COMPILE_DOCKERFILE) doesn't compile in TC_IMAGE (no ARG TC_IMAGE)"; \
	  fi; \
	else \
	  if [ '$(TC_IMAGE)' != '$(KIT_TC_IMAGE)' ]; then \
	    echo "compare-bases: note: TC_IMAGE is $(TC_IMAGE) (from the $(origin TC_IMAGE)), not the kit's $(KIT_TC_IMAGE): a pin in config.mk outlives the kit's choice (docs/writing-a-package.md, \"A new kit\")"; \
	  fi; \
	  echo "compare-bases: compiling again in $(TC_IMAGE_CHECK), into $(CHECK_BUILD_DIR)"; \
	  $(MAKE) --no-print-directory companions BUILD_DIR=$(CHECK_BUILD_DIR) \
	    STAGE_DIR=$(CHECK_BUILD_DIR)/stage OUT_DIR=$(CHECK_BUILD_DIR)/out \
	    TC_IMAGE='$(TC_IMAGE_CHECK)' TC_IMAGE_PLATFORM='$(TC_IMAGE_CHECK_PLATFORM)' \
	  && $(TCZ_KIT)/bin/tcz-compare-builds $(OUT_DIR) $(STAGE_DIR) \
	    $(CHECK_BUILD_DIR)/out $(CHECK_BUILD_DIR)/stage; \
	fi
endif

# After shellcheck, the REUSE tool, in a package that has moved to it:
# one with a LICENSES/ folder. A package without one gets a line
# saying it was skipped (docs/decisions.md, 26). kit/ is a submodule,
# which reuse lint leaves out: it is checked in tcz-kit.
lint: ## Check the shell scripts (LINT_FILES) with shellcheck, then licences with reuse lint
ifeq ($(strip $(LINT_FILES)),)
	@echo "lint: LINT_FILES is empty: no shell scripts to check"
else
	@command -v shellcheck > /dev/null 2>&1 || { echo "lint: shellcheck is missing (make host-setup installs it; on Debian or Ubuntu: sudo apt-get install shellcheck)" >&2; exit 1; }
	shellcheck -x -s sh $(LINT_FILES)
endif
ifneq ($(wildcard LICENSES/),)
	@# Outside git (a sources archive, unpacked) REUSE can't tell the
	@# package's files from kit/ and cache/, so the check means
	@# something only in a clone.
	@if [ -e .git ]; then $(TCZ_KIT)/bin/tcz-reuse-lint .; \
	else echo "reuse lint: skipped outside git (a sources archive): it runs in a clone, where kit/ is a submodule and cache/ is ignored"; fi
else
	@echo "reuse lint: skipped, no LICENSES/ (docs/decisions.md, 26)"
endif

clean: ## Delete build/ (keeps cache/ and release/)
	rm -rf $(BUILD_DIR)

distclean: clean ## Also delete cache/: the next build downloads again
	rm -rf $(CACHE_DIR)

help: ## List the targets
	@grep -hE '^[a-z-]+:.*## ' $(MAKEFILE_LIST) \
	  | awk -F ':.*## ' '{ printf "  make %-15s %s\n", $$1, $$2 }'
