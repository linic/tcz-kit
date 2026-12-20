# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

# The 32-bit Tiny Core images a package compiles in, with
# tcz-docker-export (docs/decisions.md, 13). tcz.mk includes this
# file, and so does the kit's Makefile, for tests/xvesa. Exported:
# tcz-docker-export reads them.
#
# TC_IMAGE: the image to compile in, by digest, for a Dockerfile that
# says "ARG TC_IMAGE" then "FROM ${TC_IMAGE}": docker-unofficial-
# microcore's 17.1-x86, Tiny Core 17.1's programs at 17.1's versions,
# rebuilt from source (published December 2026).
# KIT_TC_IMAGE keeps the kit's choice, so that compare-bases can say
# when a package's config.mk pins another (crispy-doom-tcz and
# vanilla-conquer-tcz pinned tcl-core-x86 there, which would have
# outlived the kit's move to unofficial-microcore without a word).
KIT_TC_IMAGE := linichotmailca/unofficial-microcore:17.1-1-x86@sha256:ddbff32e7ccba24d48e3a4b270c3cd43656427f37ca9bfe5cec5c0e8f623b74a
TC_IMAGE ?= $(KIT_TC_IMAGE)

# TC_IMAGE_CHECK: the image "make compare-bases" compiles in a second
# time, to compare: Tiny Core 17.1's own binaries. Today that is
# docker-tcl-core-x86's 17.1-x86 as it was made before; its place is
# the remade docker-tcl-core-x86 (the same files as unofficial-
# microcore's image, with Tiny Core's own rootfs.gz), once published.
# Empty: compare-bases says it has nothing to compare with.
TC_IMAGE_CHECK ?= linichotmailca/tcl-core-x86:17.1-x86@sha256:834481cb9178e9cbf7117495e476e998aefa74dedbf9586b9cb833fcec7b3aa8

# The platform each image is labelled with, for "docker build
# --platform". Empty: no --platform. docker-unofficial-microcore's
# images are labelled linux/386 (without --platform BuildKit warns
# InvalidBaseImagePlatform). The tcl-core-x86 image above is labelled
# linux/amd64 though it holds 32-bit programs, and docker refuses
# --platform linux/386 for it ("no match for platform in manifest"),
# so its platform is empty; the remade one will be linux/386.
TC_IMAGE_PLATFORM       ?= linux/386
TC_IMAGE_CHECK_PLATFORM ?= linux/386

export TC_IMAGE TC_IMAGE_CHECK TC_IMAGE_PLATFORM TC_IMAGE_CHECK_PLATFORM
