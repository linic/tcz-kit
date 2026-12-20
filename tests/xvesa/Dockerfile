# check=skip=InvalidDefaultArgInFrom
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

# xkeys and xevents for tests/xvesa: compiled in a 32-bit Tiny Core
# 17.1 image, against its libX11, for the 486 QEMU emulates. The
# context is a directory tests/xvesa/run.sh fills with the two files.
# The 32-bit Tiny Core image to compile in: lib/images.mk's TC_IMAGE,
# by digest (tcz-docker-export passes it). It has no default, so that
# the pin is in one place: the first line keeps BuildKit from warning
# about that (InvalidDefaultArgInFrom), and must stay first, a parser
# directive.
ARG TC_IMAGE
FROM ${TC_IMAGE} AS compile
RUN tce-load -wi compiletc libX11-dev
COPY --chown=tc:staff xkeys.c xevents.c /home/tc/src/
RUN mkdir -p /home/tc/out \
    && cd /home/tc/src \
    && gcc -march=i486 -O2 -Wall -o /home/tc/out/xkeys xkeys.c -lX11 \
    && gcc -march=i486 -O2 -Wall -o /home/tc/out/xevents xevents.c -lX11 \
    && strip /home/tc/out/*

FROM scratch AS export
COPY --from=compile /home/tc/out/ /
