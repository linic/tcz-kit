<!--
SPDX-License-Identifier: GPL-2.0-or-later
SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>
-->

# Why the kit works this way

Each section is one decision as the kit makes it today: what it does,
why, and what it costs. The reason is a fact about Tiny Core, a tool,
or the kind of program that needs it, with an example where one
helps. When a decision changes, its section is rewritten to say what
the kit does now; the history is in git.

The kit itself:

1. [A separate repository, used as a git submodule](#1-a-separate-repository-used-as-a-git-submodule)
2. [make plus small POSIX scripts](#2-make-plus-small-posix-scripts)
3. [The build never edits tracked files](#3-the-build-never-edits-tracked-files)
4. [The build date comes from the change log](#4-the-build-date-comes-from-the-change-log)
5. [Tiny Core 17.1, pinned by sha256](#5-tiny-core-171-pinned-by-sha256)

Names and the shape of an extension:

6. [One naming source: Tiny Core's](#6-one-naming-source-tiny-cores)
7. [Replacements, variants and splits](#7-replacements-variants-and-splits)
8. [A versioned extension, for libraries whose soname changes](#8-a-versioned-extension-for-libraries-whose-soname-changes)
9. [A startup script rules out a versioned file name](#9-a-startup-script-rules-out-a-versioned-file-name)
10. [A meta extension is an empty /usr](#10-a-meta-extension-is-an-empty-usr)
11. [Strip only what has symbols](#11-strip-only-what-has-symbols)
12. [A loaded extension's files cost RAM](#12-a-loaded-extensions-files-cost-ram)

Building:

13. [Compile inside Tiny Core, package outside it](#13-compile-inside-tiny-core-package-outside-it)
14. [Tiny Core's i486 rule](#14-tiny-cores-i486-rule)
15. [Official extensions without their .dep, in the compile image](#15-official-extensions-without-their-dep-in-the-compile-image)
16. [Rust programs from their crate on crates.io](#16-rust-programs-from-their-crate-on-cratesio)
17. [Git dependencies, pinned by commit](#17-git-dependencies-pinned-by-commit)
18. [The sources, in the release](#18-the-sources-in-the-release)

Checking the CPU:

19. [A static scan and a test run](#19-a-static-scan-and-a-test-run)
20. [std_detect's cpuid, by rust-i486 version](#20-std_detects-cpuid-by-rust-i486-version)
21. [Scanning what a package loads](#21-scanning-what-a-package-loads)
22. [Drafts for Tiny Core](#22-drafts-for-tiny-core)

Testing:

23. [A real Tiny Core in QEMU, with the official kernel](#23-a-real-tiny-core-in-qemu-with-the-official-kernel)
24. [The test machine has no network](#24-the-test-machine-has-no-network)
25. [The library check fails for the package, warns for dependencies](#25-the-library-check-fails-for-the-package-warns-for-dependencies)
26. [Tests gate the release, shellcheck and reuse lint first](#26-tests-gate-the-release-shellcheck-and-reuse-lint-first)
27. [Test-only extensions, and dependencies from local directories](#27-test-only-extensions-and-dependencies-from-local-directories)
28. [Extensions alone, and extra boots](#28-extensions-alone-and-extra-boots)
29. [Files, screenshots and video out of the test](#29-files-screenshots-and-video-out-of-the-test)
30. [Typing into the test: X and the console](#30-typing-into-the-test-x-and-the-console)
31. [Several guests on one network](#31-several-guests-on-one-network)
32. [Sound in the test, and kernel module extensions](#32-sound-in-the-test-and-kernel-module-extensions)

Licences, shared files and publishing:

33. [GPL-2.0-or-later, and every file says so](#33-gpl-20-or-later-and-every-file-says-so)
34. [The files shared with core-kit are core-kit's](#34-the-files-shared-with-core-kit-are-core-kits)
35. [Releases signed and published from the build machine](#35-releases-signed-and-published-from-the-build-machine)
36. [Pointers in each release, and the same release on GitHub](#36-pointers-in-each-release-and-the-same-release-on-github)
37. [One push for both hosts](#37-one-push-for-both-hosts)

## 1. A separate repository, used as a git submodule

The generic part lives here, and each package repository has it in
`kit/` as a submodule. The package's history records the exact kit
commit it was built with, so an old release can be rebuilt as it was,
and a kit change reaches a package only when that package moves to it
and passes its tests.

The other ways, and why not:

- **Copy the scripts into each package** (or `git subtree`): every
  clone is self-contained, but copies drift, and a bug is fixed in
  every package by hand.
- **One repository for all packages**, the kit at the top (like
  Alpine's aports): the simplest for one maintainer with many
  packages, but each package here is its own repository with its own
  releases.

The costs:

- `git clone --recurse-submodules` (or `git submodule update --init`)
  is one more thing to know, and `kit/` is a detached HEAD. The
  Makefile says what to run when `kit/` is empty, and `make KIT=...`
  points a package at another checkout while you work on both.
- A package's `.gitmodules` names the kit's published URL, never a
  path on one machine. A clone made from a git bundle points the
  submodule at a local copy with `git config submodule.kit.url`
  (README), which changes nothing tracked, and git wants
  `-c protocol.file.allow=always` for a local path.

## 2. make plus small POSIX scripts

`tcz.mk` orders the steps and holds the settings; each step is a
script that does one job, takes its inputs as arguments and explains
itself at the top, so each piece can be read alone and run by hand.
The scripts need POSIX sh and common tools, and the ones that make
and check `.tcz` files also run under busybox, inside Tiny Core.

make's dependency rules are used only where they pay: a package's
compile step is a file target, so it runs again only when its inputs
change. The kit's own steps are phony and run every time: they take
seconds, and always rebuilding means never trusting a stale file.

The cost: a phony step can't be a prerequisite of something that must
not rebuild (section 28 has the case).

## 3. The build never edits tracked files

Inputs are templates and a change log you edit by hand; everything
the build makes goes to `build/` and `release/`. `git status` stays
clean after any number of builds, and trying a version is undone by
deleting a directory.

## 4. The build date comes from the change log

The newest line of `info/changelog.txt` dates the build, and it
changes only when you add a release line. `tcz.mk` exports it as
`SOURCE_DATE_EPOCH`, the variable reproducible builds standardized, so
other tools (a Go program's version string, man pages) use it without
being told. The release line is the one manual step of a release, and
the build stops if it's missing.

## 5. Tiny Core 17.1, pinned by sha256

`TC_RELEASE = 17.1`, with the sha256 of its `vmlinuz` and `core.gz`,
and `TC_KERNEL_RELEASE`, the kernel's own release string
(`6.18.35-tinycore`). Tiny Core moves a release from `release/` to
`archive/<release>/` when the next one comes out, so
`tcz-get-tinycore` tries both and accepts only the pinned hash: a test
run next year boots the same files.

The kernel's release string is what `tce-load` puts for `KERNEL` in a
module extension's name (`alsa-modules-KERNEL.tcz`), and the 17.x
mirror has modules for three kernels, so the kit's tools need it
(section 32). `make tinycore` checks that the kernel file holds that
string.

The files come from Tiny Core's mirrors over HTTPS: `TC_MIRRORS`, the
seven mirrors Tiny Core's `https-mirrors.tcz` adds to its mirror list,
in its order. `tcz-get-tinycore` tries each mirror's `release/`, then
its `archive/<release>/`, and takes the first file with the pinned
hash, so the pin decides, not the mirror. Extensions come from the
same mirrors, each from the first one that serves it with a matching
`.md5.txt` (its `.dep` and `.tree` from that one too); a mirror that
serves other bytes is passed over, and said so. Tiny Core's own site
serves plain HTTP only: `TC_HTTP=yes` adds it after the mirrors.

The costs: moving to a new Tiny Core is three values to change, and
the tests to run again. The mirror list is a copy of Tiny Core's, kept
in four places (`tcz.mk`; core-kit's `core-fetch` and README; the
Docker repositories' `tools/tc-mirrors.sh`), changed together. A
mirror that went away costs one failed request per file before the
next one is tried.

## 6. One naming source: Tiny Core's

A package's repository is named after its program, `NAME-tcz`, and so
are its git bundle and its published repository. Its extension has
the name Tiny Core gives that program's extension, or the program's
name when Tiny Core has none. A rebuild of an official extension keeps
the official name and replaces it, so the official extensions that
depend on it load it through their own `.dep` files. No name carries
a CPU (`i486`, `i586`): one scheme, Tiny Core's, and a name that
doesn't depend on what the mirror has that day.
writing-a-package.md, section 1, has the details.

The costs:

- A name doesn't tell a rebuild from the official extension. The
  mirror it comes from does, and its `.info`, which says what it
  replaces and what changed. Rebuilds go to the author's own mirror
  first, not Tiny Core's.
- A file doesn't say which build it is: a rebuilt `foo.tcz` copied to
  a machine that uses Tiny Core's mirror is swapped back for the
  official one by `tce-update`, without a warning.
- That mirror needs the indexes Tiny Core's has (`md5.db`,
  `provides.db`, `info.lst`, a `.tree` per extension), with the
  replacements in place: the mirror's work, not the kit's.
- No name says which CPU a package runs on: its README and `.info`
  say what was checked (section 19).

## 7. Replacements, variants and splits

A package can stand in three relations to an official extension:

- **A replacement** keeps the official name and installs what the
  official extension installs, or at least what its dependents use,
  with the same sonames: a drop-in. It may come as parts, each meant
  to be loaded alone, plus a meta extension under the official name
  that brings them all (section 10), when the official one is a single
  large file most people use only part of.
- **A variant** sits beside the official extension, built from
  upstream, and replaces nothing. Its name is the official one plus a
  suffix (`libGL-xlib.tcz`). It's for when a drop-in can't work.
  Example: Tiny Core's `libGL.tcz` is Mesa's DRI libGL, which asks the
  X server for GLX, and Xvesa, the default X server, has none. The
  libGL that draws on Xvesa (Mesa's Xlib libGL) can't be built with
  EGL or any DRI driver, and under `libGL.tcz`'s name it would also
  load inside Xvfb and Xorg's GLX module, which link `libGL.so.1`.
- **A split** takes one library or program from an official extension
  that ships many, unchanged, into a smaller extension of its own:
  no build, the official binaries pinned by the sha256 of the official
  `.tcz`. Worth it only where the size matters (section 12).

For a program that draws on an X server, aim for Xvesa first: it's
Tiny Core's default and the lightest, and a drop-in of an extension
built around another server's features carries those needs along.

`Extension_by` follows where the files come from, because it's where
Tiny Core's users, and the kit's own drafts (section 22), send a
problem:

- built from the official maker's work (their files, or their build
  script, changed): the official maker, then you;
- built from anywhere else (upstream's source, another project's
  release): you alone, and the Comments' first line names what it
  replaces, which credits them and tells a user it's not the official
  one.

writing-a-package.md, section 1, has the checks that tell which of the
three a package is.

The costs:

- A replacement follows Tiny Core's updates: official extensions built
  against a new official version may not work with an old rebuild.
- A variant is a name the kit makes up, bounded by starting with the
  official one. Two `libGL.so.1` on one machine: which one a program
  gets depends on its RUNPATH or a wrapper, and RUNPATH covers only
  the program's own `NEEDED` entries, not a library that `dlopen`s it
  (SDL does). A variant follows upstream, so it gets none of Tiny
  Core's fixes. Mesa's Xlib libGL means software rendering, without
  EGL or GLES.
- A split's pin stops the build when the official `.tcz` changes. With
  both loaded, whichever loaded first wins, since `tce-load` links a
  file only where nothing is yet. Its `.dep` comes from what its files
  link, so it can miss what the official `.dep` brings for another
  reason (a `dlopen`ed module, data files). The same bytes are twice on
  a mirror. No kit script makes splits: it's a few lines in a
  package's `stage`.
- `Extension_by` stays a judgement for a build that starts from the
  official maker's script but changes most of it: name them when you
  used their work, and say in Comments what you changed.

## 8. A versioned extension, for libraries whose soname changes

When an extension's shared libraries have a soname that changes with
every release, the extension's name carries the release, and so do its
`-bin` and `-dev` extensions, before the suffix: `protobuf-36.2.tcz`
(`libprotobuf.so.36.2.0`), `protobuf-36.2-bin.tcz`,
`protobuf-36.2-dev.tcz`. The version is the release people say
(`26.04`), not the soname's number (`159`). An extension that depends
on it names the exact version in its `.dep`, and moves to a newer one
by being rebuilt.

Why: such a library can't be a drop-in. Protobuf, for example, keeps
no ABI promise across releases, and Tiny Core's `protobuf.tcz` 3.5.1
has `libprotoc.so.15`, which `protobuf-c.tcz`'s plugin needs: a newer
`protobuf.tcz` would break it. Debian's answer is the soname in the
library package's name, so two install together, and one
`-compiler`/`-dev` per release. Tiny Core has no "conflicts" in `.dep`
and nothing that picks between two `/usr/local/bin/protoc`, so the kit
takes the first part and says "load one" for the rest: the libraries
of two versions load side by side, their `-bin` and `-dev` don't. The
`-bin` keeps the program's plain name, because build tools look for
`protoc`, not `protoc-36.2`.

The `.so` links go in `-dev`, Debian's layout, where some official
extensions keep them in the main one.

The costs:

- A name per release; deleting old ones is the author's chore.
- Not every library's soname changes with the release: poppler's
  `libpoppler.so` does, its `libpoppler-glib.so.8` doesn't. Those
  share a path, so two versions of the whole extension also say "load
  one".
- "Load one" isn't enforced: the first loaded keeps the shared path
  without a word, and the `.info` is all that says so. Nothing in the
  kit compares `.list` files to find two extensions that share a path.
- `-bin` is a suffix of the kit's own, which Tiny Core's tools don't
  know.
- `NAME` already carries the version, so the sources archive's name
  would double it: such a package sets `SOURCES_NAME` (section 18).

## 9. A startup script rules out a versioned file name

`VERSIONED_NAMES` makes `foo-VERSION.tcz`, a hard link to `foo.tcz`,
so a mirror can offer "latest" and "exactly this version". It's a
second name for one file, not section 8's versioned extension, and a
package uses one or the other for a name.

The kit refuses it for an extension with a startup script, and says
why: `tce-load` runs the script named after the file it loaded, so
`foo-1.2.tcz` would look for `/usr/local/tce.installed/foo-1.2`, and
submitqc allows only one script, named after the extension. Two images
with differently named scripts would no longer be one file under two
names.

## 10. A meta extension is an empty /usr

A meta extension brings other extensions through its `.dep` and holds
nothing itself, like a replacement made of parts under the official
name (section 7). Tiny Core has no format for one; it has two programs
that look at them (how-a-tcz-is-made.md, section 7). submitqc stops at
an image that holds nothing but its root. `tce-load` unmounts an image
with at most one entry in its first two levels right after loading it,
and keeps any other mounted. One empty `/usr` is the image both accept,
and the one that costs nothing once loaded (`Xorg-7.7.tcz` is one).

So `META_EXTENSIONS` lists them; `tcz.mk` gives each an empty `usr/`
and passes `--meta` to `tcz-normalize`, which refuses anything else in
the tree, and to `tcz-check`, which wants that image, a `.dep`, and no
license file. A `.list` has no directories (submitqc makes it with
`find -not -type d`), so a meta extension's is empty.

The other ways, and why not:

- **A README in it, like `compiletc.tcz`**: `tce-load` keeps it
  mounted for good, a loop device for one text file, and it still needs
  a license file that licenses nothing.
- **Find meta extensions by their empty stage**: an empty stage is
  more often a broken `stage` step, which the kit stops at ("has no
  files: nothing to package"). The setting says it's meant.

The costs:

- A meta extension can't have a startup script (two more entries: it
  would stay mounted) or a versioned name (section 9). The extensions
  it brings can.
- It depends on `tce-load`'s count, which has been in Tiny Core's
  Core-scripts since its first commit (July 2013). A `tce-load`
  without it would keep the empty image mounted, which is harmless.

## 11. Strip only what has symbols

`tcz-normalize` strips an ELF file only if it still has a symbol table
or debug sections, which is also what submitqc checks. A Go binary
built with `-ldflags "-s -w"` has no symbols, but GNU strip still
rewrites it (a few KB smaller, different bytes): the package would
differ from what the compiler produced, for nothing.

The cost: when it does strip, the result depends on the build
machine's binutils, so two machines can get different md5s. A package
that wants its bytes to depend only on its own build environment
strips inside its compile image and keeps an unstripped copy to scan.

What stripping deletes is kept beside the release. `tcz-normalize`
copies each file it strips first (`build/symbols/`, laid out like
`/`), a package that strips its own programs names its unstripped
copies in `SYMBOLS` (any layout: each copy is matched to the program
it is for by its code), and `make release` packs both into
`NAME-VERSION-symbols.tar.xz` (`tcz-symbols`), in `SHA256SUMS` with
the rest, never in a `.tcz`. Why: a release build's crash gives almost
nothing without them (a Nim program prints "SIGSEGV: Illegal storage
access" and no stack trace), and with them gdb names the functions on
a core dump; and when `tcz-scan-sse` learns something, every kept
release can be scanned again. A rebuild isn't a sure substitute: the
compile image's extensions come from the mirror as it is that day, so
a later rebuild of the same commit can make other code. Unstripped
copies, not `objcopy --only-keep-debug` files: they can be scanned
and disassembled with names, and gdb takes them as they are; they
compress well (chawan's 14 programs: 3.1 MB as `.tar.xz`, beside a
4 MB `.tcz`). Before packing, each copy's code (`.text`) is compared
with the program that ships, so the archive can't describe another
build.

The costs: one more file per release, a few MB for a big program;
`KEEP_SYMBOLS = no` keeps none. The copies have the symbol table, not
line numbers, unless the package compiles with `-g`.

## 12. A loaded extension's files cost RAM

An extension mounted from disk costs disk and download time for its
bytes, but `tce-load` links each of its files into `/` (`cp -ais`),
and `/` is Tiny Core's root filesystem, in RAM. Each file costs about
0.6 KB of kernel memory that stays while the extension is loaded (the
link's inode and directory entry), and about as much again in caches
the kernel can free. Measured in Tiny Core 17.1 under QEMU with 512 MB:
an extension of 68,000 small HTML files took about 40 MB of kernel
memory, and with 128 MB the root filesystem ran out of inodes ("No
space left on device"), since their number scales with RAM.

So: documentation, icon themes, fonts and locales go in their own
extension (`-doc`, ...), and a split (section 7) saves RAM in the
number of its files, not their size. Most extensions don't notice: a
compiler toolchain with gcc is about 2,600 files, 1.5 MB.

The cost: none in the scripts. Not measured: `copy2fs`, which copies
the bytes into RAM as well.

## 13. Compile inside Tiny Core, package outside it

A program that links against Tiny Core's libraries is compiled in a
32-bit Tiny Core Docker image, so it gets the same libraries and
compiler as Tiny Core's own extensions. The kit packages on the build
machine: that needs mksquashfs, zsyncmake, md5sum and awk, two Debian
packages (squashfs-tools, zsync) beyond the usual tools. Testing is in
QEMU (section 23), not Docker.

Getting the result out of the image is the same four steps every
time, and `tcz-docker-export` does them: empty the output directory,
`docker build --output` an `export` stage, give the files back to the
user (Docker writes them as root), and set their times (they keep the
image's, which can make make rebuild forever). The times are set with
`touch -h`, on the link itself: plain `touch` follows links, so an
absolute link into the image's `/usr/local` stops the build, a
dangling relative one creates an empty file that would be packed, and
an absolute one to a file the build machine has changes that file.
It picks `docker` or `sudo docker` by whether it can reach the daemon.

Which image: `TC_IMAGE` (`lib/images.mk`), by digest, which a
package's Dockerfile takes as `ARG TC_IMAGE` then `FROM ${TC_IMAGE}`,
and `tcz-docker-export` passes: docker-unofficial-microcore's
17.1-x86, Tiny Core 17.1's programs at 17.1's versions, rebuilt from
source, so an extension still links against what 17.1 users run. Not millicore's: its glibc 2.44 can give
a program symbol versions that 17.1's 2.42 lacks.

`make compare-bases`, which `make release` runs, compiles the package
again in `TC_IMAGE_CHECK` (`BUILD_DIR=build/check`), Tiny Core 17.1's
own binaries (docker-tcl-core-x86's 17.1-x86, until it is remade from
docker-unofficial-microcore's files and Tiny Core's own `rootfs.gz`),
and compares the two builds' `.tcz` files by md5, then
the staged trees of any that differ, file by file
(`tcz-compare-builds`). Both images are made the same way and load
the same official extensions (the compiler, binutils, headers), so
what differs between them is the binaries in their `rootfs.gz`: Tiny
Core's own in one, the same versions rebuilt in the other. What a
compile reads from them (libc.so.6, libstdc++, libgcc_s, zlib,
libcrypt, ld-linux) and what configure's test programs run with are
the rest. Two compiles that agree show the rebuilt libraries changed
nothing in the package; a difference is a finding about
unofficial-microcore, once both compiles are known to have loaded the
same extensions (`tce-load -wi` takes what the mirror has that minute;
`IMAGE_TCZ` pins them). Until the remade image is published, the two
images are also made differently (the older one by innovarew's
method); building xkeys and a small C program in docker-unofficial-
microcore's files with Tiny Core's own `rootfs.gz` gave the same bytes
as in the older image, so how an image is made changed nothing there.

`TC_IMAGE_PLATFORM` is passed as `docker build --platform`:
docker-unofficial-microcore's images are labelled `linux/386`, and
without `--platform` BuildKit warns `InvalidBaseImagePlatform`. The
older tcl-core-x86 image is labelled `linux/amd64` though its programs
are 32-bit, and docker refuses `--platform linux/386` for it, so
`TC_IMAGE_CHECK_PLATFORM` is empty until it is remade.

The costs: Docker on the build machine, and a script some packages
don't need. A Dockerfile copies the kit files it needs from the
package's `kit/`, so `make KIT=...` doesn't reach the image, and
`tcz-docker-export` says so. compare-bases is a second compile in
every release. Rust packages compile in rust-i486's image (made from
tcl-core-x86), not `TC_IMAGE`, and are skipped until that image is
built on both bases.

## 14. Tiny Core's i486 rule

An x86 extension is built for an i486: Tiny Core's wiki suggests
`export CFLAGS="-march=i486 -mtune=i686 -Os -pipe"`, says lower
architectures are OK and a higher `-march` isn't. Tiny Core's own
build agrees: 17.1's kernel is built with `CONFIG_M486=y`, glibc with
`-march=i486 -mtune=i686`, and its gcc is configured for
`i486-pc-linux-gnu`. submitqc never looks at instructions, so the kit
checks it: the scan's default level is i486 (section 19), the test's
`QEMU_CPU` is `486`, and the scan of dependencies is
`DEPS_SCAN_CPU = i486`.

How a package meets it:

- **C and C++ inside the compile image get no `-march`.** Tiny Core's
  gcc defaults already leave out MMX, `cmov`, `cmpxchg8b` and SSE: the
  instruction set Tiny Core builds its own extensions with. A cross
  build with the build machine's gcc and `-m32` sets `-march=i486`,
  since its default (`i686` on Ubuntu 24.04) has `cmov`.
- **64-bit atomics go through libatomic** (`-latomic`,
  `gcc_libs.tcz`): an i486 has no `cmpxchg8b`, so each one is a call
  that takes a lock. `-march=i586` would write it inline, and fail the
  scan.
- **Rust uses rust-i486**, since upstream has no i486 Linux target.
  Its target has no `AtomicU64`, which a few crates assume
  (portable-atomic, blake3, heapless 0.8): writing-a-package.md,
  section 3. An i586 target isn't enough: its programs hold
  `cmpxchg8b`, and die on QEMU's 486 at their first 64-bit atomic.
- **Go can't.** A Go program, built with `GO386=softfloat`, still
  fails the i486 and i586 levels (its runtime and `math` hold
  instructions those CPUs lack), and only a patched Go would change
  that. A Go package scans at `--cpu pentium2` in its `make check`,
  says so in its README, and runs on a Pentium II and newer.

The costs:

- No tuning for a Pentium II or later. GCC schedules nothing for the
  i486, and its i486 code masks bytes where Pentium II code uses
  `movzx`, which can stall a Pentium II. A package that wants the
  tuning adds `-mtune=pentium2`, which keeps the i486 instruction set.
  The wiki's `-mtune=i686` keeps it too, but GCC reads it as
  `generic`: tuning for current CPUs, not the Pentium II. The difference in speed isn't
  measured: QEMU doesn't model a CPU's timing.
- It depends on how Tiny Core configures gcc: a gcc that turned SSE2
  on by default would need flags, and the scan would say so.
- Passing is about instructions, not a test on a 486. Tiny Core's own
  `libc.so.6`, `libm.so.6` and `libgcc_s.so.1` hold a few Pentium Pro
  instructions outside the paths that ran; its kernel has no FPU
  emulation, so the floor is a 486DX, not an SX. Linux 7.1 starts
  removing i486 support; 17.x's kernel is 6.18.

## 15. Official extensions without their .dep, in the compile image

`tce-load -wi` can't load some 17.x extensions in a compile image: a
`-dev` whose `.dep` names an extension the mirror doesn't have
(`sdl2_mixer-dev` names `opusfile-dev`, and its tree would bring 205
extensions for one header), and anything whose tree reaches a kernel
module extension, which `tce-load` names after `uname -r`, the build
machine's kernel in Docker. So `IMAGE_TCZ` lists extensions the kit
downloads on the build machine, each pinned by sha256, into
`cache/image-tcz/`, and the image loads them with `tce-load -i` and no
`.dep` next to them (writing-a-package.md, section 3). Each pin is
written to `cache/image-tcz-pins/NAME.sha256` only when it changes, and
the download depends on that file, so editing anything else in
`config.mk` doesn't run the compile step again. `make fetch` includes
them.

The costs:

- Their `.dep` isn't followed: what they need at build time is loaded
  the usual way, by name. A header that includes another extension's
  headers fails the compile, which says which.
- Pinned, unlike what `tce-load -wi` brings: when Tiny Core changes
  one, the build stops until the pin is updated.
- One more thing for each Dockerfile to let through `.dockerignore`
  and copy in.

## 16. Rust programs from their crate on crates.io

A Rust program published on crates.io is taken from its crate, not
from a tag archive of its repository (writing-a-package.md, section
3). The crate's sha256 is the `cksum` in crates.io's index, which
anyone can check, where a tag archive's hash is only what you computed
the day you downloaded it. The crate ships its `Cargo.lock`, which pins
every other crate by sha256, so one pinned hash in `config.mk` pins the
whole source. `tcz-crates fetch` downloads each crate with `tcz-fetch`
on the build machine, `tcz-crates vendor` checks them again inside the
image and unpacks them, and cargo compiles offline and `--locked`.

Not `cargo vendor` or `cargo fetch`: those need Rust on the build
machine and the network during the build. Here the build machine
needs no Rust, and the compile can't download anything the lock file
doesn't pin.

The costs:

- A crate holds what its authors chose to publish (`cargo package`),
  which can leave out files a tag archive has (a man page, shell
  completions); some programs generate those themselves.
- Only crates.io dependencies: one from a git repository needs
  section 17, and one from another registry isn't supported.
- The lock file lists crates for every platform (`windows-sys`, ...):
  cargo wants all of them to read it, so the download is bigger than
  the program.
- `tcz-crates vendor` runs inside the image, so a package's Dockerfile
  copies two kit files (`bin/tcz-crates` and `lib/common.sh`), and the
  script has to work under busybox, which has no `sha256sum`
  (`sha256_of` uses openssl there).
- Every Rust program has `rep bsf`, which objdump calls `tzcnt`: the
  scan counts it apart (section 19).

## 17. Git dependencies, pinned by commit

A Rust program's `Cargo.lock` can take a package from a git
repository (`source = "git+URL?tag=...#COMMIT"`), and the program
itself may not be on crates.io. `tcz-git` handles those:

- **`list`** reads those lines. The commit after `#` is what cargo
  checked out, whatever the tag says today, and a commit id hashes its
  tree and so each file: it pins the files the way a sha256 pins a
  download. Each name, URL and commit is checked against what it may
  contain, because a lock file is data the package didn't write.
- **`fetch`** takes that one commit (`git fetch --depth 1 URL COMMIT`)
  into a bare repository with a branch and a HEAD on it, so `git
  clone` of it gives a checkout. It writes to `REPO.part` and renames,
  like `tcz-fetch`, and skips what the repository already has. A full
  id only: a tag or a branch isn't a pin.
- **`archive`** writes the commit's files as a tar, which the compile
  image unpacks next to the program: the image needs no git and no
  network.

The package keeps the `[patch."URL"]` table that gives cargo a path
for each crate (only the package knows where each lives inside its
repository), and the lock file cargo writes after it, which names no
git source.

Not cargo fetching from local mirrors (`url.X.insteadOf`): a
`--depth 1` mirror is shallow, and git refuses to fetch from it into
cargo's own repository unless told `--update-shallow`, which cargo
doesn't pass; a full mirror would put a project's whole history in
every sources archive.

The costs: one more tool, tested offline only, against a local
repository with `uploadpack.allowAnySHA1InWant` (GitHub and GitLab let
anyone fetch a commit by its id). A path dependency gets no lint cap,
so a warning-as-error in it can stop the build (writing-a-package.md,
section 3).

## 18. The sources, in the release

`make` puts `NAME-VERSION-src.tar.gz` (`SOURCES_NAME`) in
`release/<version>/`, next to the `.tcz` files: the package's tracked
files, the kit, and the downloads `SOURCE_FILES` lists. A published
release of a GPL program's binary should offer its source, and the
archive also rebuilds the release without the network for those
downloads: they sit where `tcz-fetch` looks, with their hashes pinned
in `config.mk`.

`tcz-sources.txt`, in the archive, lists every file it packed with its
sha256, the commits, whether the working copy had uncommitted changes,
and, for each `LOCAL_DEP_DIRS` extension the build used, its name and
md5. In an unpacked archive, `tcz-sources` packs those listed files:
with nothing changed, the same archive byte for byte; otherwise it
keeps the archive's commits and lists what differs. It warns, with up
to ten names, about files git neither tracks nor ignores, since those
aren't packed.

`make publish` publishes the release folder as a signed GitLab release
(section 35): its `SHA256SUMS` lists every file in it, the sources
archive included, and is what's signed.

The costs:

- The package lists its sources by hand: the kit can't tell a source
  from test data or a toolchain among the downloads in `cache/`. A
  directory goes in whole, so keep one per version (a crates directory
  shared by two versions would put the older one's crates in both);
  `*.part` and `*.rejected` stay out.
- Not everything the build used: the compiler, the Docker image, the
  official extensions loaded to build, and other packages' `.tcz`
  files are named and pinned, not copied.
- A copy of the kit in each release, about 90 KB. With `make
  KIT=../other-kit`, the archive holds that kit in place of `kit/`.
- It needs a git working copy, or an unpacked archive.

## 19. A static scan and a test run

`tcz-scan-sse` disassembles a program and lists every function with an
instruction the target CPU lacks; the QEMU test runs it on an emulated
486. Neither is enough alone. The run proves only the code it
executed, and programs often pick a faster path after asking the CPU.
The scan sees every instruction but can't know which ones a CPU check
skips: that's what the allowlist records, one function at a time, with
the reason. The scan takes about 10 seconds on a 40 MB program.

Three levels, each flagging everything the next one does:

- **i486** (the default, section 14): adds what the Pentium brought,
  `cmpxchg8b`, `cpuid`, `rdtsc`, `rdmsr`, `wrmsr`, `rsm`. The 486's own
  `bswap`, `cmpxchg` and `xadd` pass.
- **i586**, an original Pentium, what gcc's and Rust's i586 targets
  compile for: adds MMX, `fxsave`/`fxrstor` and the Pentium Pro's
  additions (`cmov`, `fcomi`, long nops, ...).
- **pentium2**: SSE and everything after it, including SSE3's
  `fisttp`, `monitor` and `mwait`, AMD's 3DNow!, and later
  instructions on ordinary registers (`popcnt`, `lzcnt`, BMI1, ...).
  SSE is recognized
  by its registers (`%xmm`, ...), by the conversions to an integer
  register that name none (`cvt[t]ss2si`, `cvt[t]sd2si` and their AVX
  forms), and by AVX-512's mask registers (`%k0` to `%k7`).

`tests/scan-sse` checks each level against a small assembled program
on every `make check`.

An allowlist name may hold `*`, for any characters, because Rust's
names change with every toolchain: v0 mangling has the crate's hash
in each name (`_RNvNtNtCs*_10std_detect6detect5cache21detect_and_initialize`).
A pattern is as wide as it's written: read the code before you add
one. A name that starts with `*` is refused.

`tzcnt` isn't flagged, only counted on a line of its own. Its encoding
is `rep bsf`, and a CPU without BMI1 ignores the prefix and runs
`bsf`: LLVM writes every `bsf` that way, so every Rust program has
dozens, in functions whose names change with every build. The cost:
code compiled for BMI1 that counts the zeros of 0 would give a wrong
result on an older CPU instead of crashing, and the scan can't tell it
from a `rep bsf`. Such code is compiled with BMI1 on, and its other
BMI1 instructions (`andn`, `blsr`, ...) are still flagged.

What QEMU's 486 does (QEMU 8.2.2, a test program for each
instruction): it refuses `cmov`, `fcomi`, `cmpxchg8b`, `fxsave`,
`femms` and SSE; it runs `rdtsc`, `cpuid`, MMX, the long `nop` and
`fisttp`, which a real 486 doesn't. So the scan is the only check of
those, and the test is the only check of what the scan can't see (a
CPU check that's wrong).

The costs: the scan doesn't know every later instruction, so new ones
are added by hand; objdump can read data placed in a code section as
instructions, rarely; and a 486SX has no FPU, which no scan of x87
code can help.

## 20. std_detect's cpuid, by rust-i486 version

Rust's run-time feature detection (`std_detect`'s
`detect_and_initialize`, used by `is_x86_feature_detected!`, and the
crates that ask through `cpufeatures`: sha1, sha2, chacha20, blake3)
runs `cpuid`. A 486 without CPUID (the first 486DX and DX2, Cyrix's
486s) dies at it; a 486 with CPUID (the DX4, Intel's SL-enhanced and
AMD's enhanced Am486s) doesn't. Whether a program tests for CPUID
first depends on the rust-i486 that built it:

| rust-i486 | `cpuid` on a 486 without CPUID | its allowlist line records |
|---|---|---|
| 1.99.1 and earlier | runs untested: "Illegal instruction" | a limit: needs a 486 with CPUID |
| 1.100.1 and later | tests EFLAGS.ID first, answers "no features" | a check |

Why: upstream Rust's x86 Linux targets are all a Pentium or newer,
which all have CPUID, so `std_detect` calls `cpuid(0)` before it
tests anything. rust-i486 1.100.1 patches `core::arch`'s
`__cpuid_count`, on its i486 target, to toggle EFLAGS.ID first and
return zeros when the bit doesn't move; every Rust caller inlines it.
"Later" holds while rust-i486 keeps that patch.

So:

- Read the function before you allowlist it, whichever version built
  it: the check is a `pushf`/`popf` pair and a test of bit 21
  (0x200000) before the first `cpuid`. QEMU's 486 runs `cpuid`, so the
  test can't show it.
- A package that moves from 1.99.1 to 1.100.1 rewrites the line's
  comment, not its pattern: the function's name doesn't change.
- Not covered by the patch: C or C++ code a Rust program carries (LLVM's
  copy of BLAKE3, `get_cpu_features` in `blake3_dispatch.c`, runs
  `cpuid` untested, in rustc's own `librustc_driver`), and a crate that
  runs `cpuid` in its own inline assembly. Read those as before; their
  line records a limit until they're fixed where they come from.

## 21. Scanning what a package loads

The scan of section 19 sees what a package compiles, not what it
loads. Example: 17.x's `SDL2.tcz` is compiled with `-msse` (SDL's
configure adds it to every file), so a program compiled without SSE
can pass its own scan and die at its first frame, inside SDL. So
`deps-scan` scans the package's dependency tree and `TEST_DEPS`' (the
test loads those too) before the QEMU test, with `tcz-scan-sse
--stripped`, since every official extension is stripped. It warns; it
doesn't fail.

Labels keep the findings apart:

- An extension only the test's tree brings is marked so, in the
  warning and the summary (`--package-dep`, from the package's `.dep`
  files).
- Your other packages, from `LOCAL_DEP_DIRS`, get the same scan as a
  note with no draft (`--own-dir`), and which kit built them, read
  from their sources archive: this one, an older one (rebuild it for
  a scan with symbols), or none recorded. Their own builds scan them
  with symbols, but maybe at an older kit's level.

The costs:

- A warning, not a verdict. With no function names there's no
  allowlist, and code behind a CPU check (SDL's MMX blitters, OpenSSL)
  is reported like the rest: someone has to read it.
- Time and disk before each QEMU test: every dependency is unpacked
  and disassembled, a few seconds for SDL2's tree, longer for one with
  LLVM. `DEPS_SCAN_CPU =` (empty) turns it off.
- The `.dep` walk behind `--package-dep` uses only the `.dep` files in
  the scan's directory: a line naming something `tcz-get-deps` didn't
  copy is a dead end, not an error.

## 22. Drafts for Tiny Core

When the kit finds a problem in an official extension, it writes a
draft report for Tiny Core's maintainers, because finding it took a
package and a test, and the next person shouldn't have to. `deps-scan`
writes one for each official extension it flags; `make tc-report
REPORT_TCZ="..."` does the same for extensions named, such as one a
package replaces, which `deps-scan` skips. Each draft has the
extension's version and maintainer (from its `.info`), a section per
kind of finding, how to check it, and "What happened" for you to fill
in.

`tcz-scan-deps` looks for:

- **Instructions** an i486 doesn't have, per file. The explanation,
  "Where it may come from" and the "How to check" command are chosen
  by what was found: SSE and the like, the Pentium Pro's
  `cmov`/`fucomi`, `cmpxchg8b`, `cpuid` (whose problem is a `cpuid`
  with no EFLAGS.ID test, and a leaf asked for that the CPU may not
  have; its command lists `pushf`, `popf` and `cpuid` in order),
  `lzcnt`.
- **Dependencies**: each `.dep` line in the tree that names what the
  mirror's `info.lst` doesn't list. `tce-load` doesn't add `.tcz` to a
  `.dep` line, so a line that leaves it off names nothing, and the
  draft says the mirror has it with `.tcz`. Example: `sdl2_mixer-dev`
  names `opusfile-dev`, which the 17.x mirror doesn't have, so
  `tce-load -wi` stops.
- **Libraries**: each `NEEDED` entry that neither the extension, nor
  its tree, nor `core.gz` has, with the extensions that do, or the
  other versions some have.
- **pkg-config requirements**: each `.pc`'s `Requires` and
  `Requires.private` module whose extension isn't in the `.dep` tree.
  Example: `cairo-dev`'s `cairo.pc` needs `xext`, `xrender` and `zlib`,
  which its `.dep` doesn't bring.

The tree comes from the mirror's `dep.db` (every `.dep` on the
mirror) and the files from its `provides.db` (every file of every
extension): one download each, about 2.5 MB, kept in `TCZ_CACHE`. So
one extension is checked without downloading its tree, a tree with a
missing extension in it can still be checked, and each extension is
checked as Tiny Core ships it, whatever a package replaces. When
`tcz-get-deps` stops at an extension the mirror doesn't have, it names
the `.dep` that names it and, when that's an official one, suggests
the report. official-extensions.md lists what's been found.

The costs:

- A draft, not a verdict: counts can include code behind a CPU check,
  and a plugin whose library is missing may be optional on purpose
  (Python's `_tkinter` needs Tk). The draft says so.
- What the loader needs, not all a program needs: libraries opened
  with `dlopen` and data files aren't seen, and a `.pc` generated at
  install time isn't in `provides.db`. `Libs:` lines aren't read. A
  test that runs the code is still the proof.
- A library counts as there if a file of that name is, in any
  directory: lenient. The QEMU test runs the real loader.
- The mirror's indexes are as fresh as the cache: delete them from
  `TCZ_CACHE` to pick up the mirror's changes. Without the network,
  version and maintainer are "unknown".
- `deps-scan` needs `core.gz` (about 14 MB) the first time; the QEMU
  test downloads it anyway.
- "Where it may come from" names known cases (SDL2's configure, Mesa's
  meson); they'll age.

## 23. A real Tiny Core in QEMU, with the official kernel

Tests boot the official 17.1 kernel and `core.gz` in QEMU, with the
real `tce-load` and its loop mounts, on an emulated 486 (`QEMU_CPU`).
Docker can't do that: its Tiny Core can't loop-mount (its `tce-load`
is patched to copy files), it runs on the host's CPU, so it can't tell
whether a program needs SSE, and it shares the host's kernel. The
official kernel has a serial console (the boot reaches the host's log,
and `make qemu-shell` works in a terminal), the IDE driver for QEMU's
disk, and a network driver QEMU emulates.

A package can add QEMU options (`QEMU_EXTRA`, split on spaces) and Tiny
Core boot codes (`QEMU_BOOTCODES`, such as `vga=788` for a
framebuffer), for every boot. QEMU options can't replace the kit's
command line, so boot codes have their own setting: a second `-append`
would replace the first. Refused, because the test depends on them:
`-accel` and `-enable-kvm` (with KVM the host's CPU runs the code, not
QEMU's model), and the boot codes `console=`, `tcz_test` and
`tcz_keys`.

The costs:

- A test takes 20 seconds to a few minutes, not seconds, and QEMU
  must be installed.
- The official Tiny Core needs about 80 MB of RAM (`QEMU_RAM` is 96),
  so the test can't show whether a program runs with less.
- `QEMU_EXTRA` has no quoting, and whatever it says is QEMU's to
  accept. `-icount shift=N` ties the guest's clock to its instruction
  count, which gives a program's own timings a fixed CPU speed, but
  leaves out memory and video.

## 24. The test machine has no network

Dependencies are downloaded on the host, checked against their
`.md5.txt`, kept in `cache/`, and put on the test disk. The emulated
machine has no network card (`QEMU_NETWORK = none`). So a test can't
depend on a server being up, the second run works offline, and what's
tested is exactly what was downloaded.

`QEMU_NETWORK=user` gives the guest QEMU's NAT, for exploring or for
an extra boot that must download (section 28). It goes through the
build machine's network, proxy included: a proxy that intercepts TLS
intercepts the guest too, and the test adds its CA to the guest's
certificate file (testing-in-qemu.md). Several guests talk on a
network of their own (section 31).

The cost: the cache can be stale. `make distclean` empties it.

## 25. The library check fails for the package, warns for dependencies

After loading, every ELF file of every loaded extension goes through
`ldd`. Example: 17.x's `git.tcz` needs `libpcre2-8.so.0`, version
`PCRE2_10.47`, which `pcre21042.tcz` provides, but its `.dep` doesn't
list it, so git can't start on a fresh system.

Checking dependencies' files strictly is too strict:
`pcre21042.tcz` itself ships `pcre2grep` and `pcre2test`, which need
libraries it doesn't list, and a program that uses the library never
runs them. So a missing library in the package's own extensions fails
the test (its `.dep` is yours to fix); in a dependency, it's a warning.
If the package uses that file, its own test, which runs it, fails
anyway.

## 26. Tests gate the release, shellcheck and reuse lint first

`make` copies the files to `release/<version>/` only after the QEMU
tests passed: there's no way to get an untested file into `release/`
by accident. `build/out/` holds the latest build, tested or not.
`make test` runs every boot without making a release.

`check` depends on `lint`, so `make check`, `make test` and the
release run shellcheck on `LINT_FILES` first, before anything is
squashed: a release can't go out with a script shellcheck would have
stopped. Options: `-x` (follow what a script sources; a
`# shellcheck source=` line for a path only the guest has) and
`-s sh`, busybox ash's dialect, which the guest scripts run in.

- `LINT_FILES` empty: lint says so and passes. The kit doesn't look
  for scripts itself (every `*.sh`, every `#!/bin/sh`): that would
  start checking scripts nobody listed, some of them a vendored
  project's.
- shellcheck missing: lint fails and says how to install it (`make
  host-setup`). Building from a sources archive needs it too.

After shellcheck, lint runs `reuse lint` (`tcz-reuse-lint`): every
file says its licence and copyright (section 33). A package that has
no `LICENSES/` folder hasn't moved to that yet: lint prints one line
saying it skipped `reuse lint`, and passes, so a package moves at its
next release and not all at once. The REUSE tool missing, or older
than 3.0 (the first to read `REUSE.toml`; Ubuntu 24.04's own package
is 2.1.0): lint fails and says how to install it (`make host-setup`,
which uses pipx).

The costs: a package whose scripts were never clean stops at its first
`make check` until they are; the REUSE tool is one more program on the
build machine, from pipx rather than the distribution. shellcheck's versions disagree: 0.9.0
(Ubuntu 24.04) flags `[ a ] && [ b ] || cmd` (SC2015), and a newer one
may flag more.

## 27. Test-only extensions, and dependencies from local directories

Two settings let a package's QEMU test go beyond its own `.dep` files.

`TEST_DEPS` lists extensions only the test needs: an X server for a
graphical program, a tool to send it keys. They aren't in the
package's `.dep`, because a person using the program brings their own
(Xvesa, Xorg), and they're loaded after the package's extensions, so a
line missing from the package's `.dep` still fails the test.

`LOCAL_DEP_DIRS` lists directories of extensions that aren't on the
mirror, or that replace one that is, such as another package's
`release/<version>/`. A release directory holds exactly the files that
passed that package's test. Each local extension is checked against its
`.md5.txt` and its `.dep` is followed, like a mirror's, and it wins
over a mirror extension of the same name anywhere in a tree: that's
how a replacement is tested with the official extensions that use it
(section 7).

The costs:

- A bigger test disk, and a test-only extension with an incomplete
  `.dep` is completed by hand in `TEST_DEPS`. Example: 17.x's
  `xorg-server.tcz`, whose Xvfb needs `libGL` and `xkeyboard-config`,
  and `bc.tcz`, which needs `readline.tcz`.
- The path depends on where the other repository is checked out (a
  sibling directory by convention), and the test can't show that
  people will find the dependency: `tce-load -wi` knows one mirror.

## 28. Extensions alone, and extra boots

The main test loads all of a package's extensions. That hides a
missing `.dep` line when one extension needs another, and a
replacement made of parts (section 7) is built on exactly that: each
part is meant to be loaded alone. `tce-load` can't unload, so one boot
can't test a part, unload, and test the next.

So `TEST_ALONE` lists extensions to test alone: `qemu-test-alone`
boots once for each, after the main test, with a disk that holds only
what `tcz-get-deps` finds from its `.dep`, the package's own extensions
taken from `OUT_DIR` as from a mirror (`--local`, each checked against
its `.md5.txt`). The test script runs again, with `TCZ_ALONE` set.

`make qemu-boot BOOT=... BOOT_DIR=...` is the same boot, on what the
package names, for a test with other settings: another CPU
(`QEMU_CPU=n270` for a dependent built with SSE2), a network
(`QEMU_NETWORK=user`), another `TEST_SCRIPT` or `TEST_DEPS`. Both use
one macro in `tcz.mk`, and each boot writes its own
`DIR/<extension>/test-deps.dep`, so neither reads what `qemu-disk`
wrote.

`qemu-boot` builds nothing: it fails unless the package's extensions
are in `OUT_DIR` with their `.md5.txt`. Every step from `tcz` on is
phony (section 2), so `qemu-boot: check` would squash again in the
middle of `make test`, after the main boot tested the files. A package
calls it from its own target with `$(MAKE)`, after `qemu-test-alone`
or `check`. A make of its own because target-specific variables
(`dependents-test: QEMU_CPU = n270`) reach a target's prerequisites
too: the main boot would get the extra boot's CPU.

The costs:

- A boot per extension: about 20 seconds for a small one, minutes for
  one whose tree loads gcc.
- The test script branches on `TCZ_ALONE` (or on its own script for
  an extra boot); one that ignores it fails alone, and says on what.
- It tests what each `.dep` brings, not the opposite: a `.dep` with a
  line too many still passes.
- Nothing stops a package from calling `qemu-boot` before a build of
  this version: it boots whatever `build/out/` has. Make the target
  depend on `check` or later.
- `QEMU_RECORD` isn't supported in these boots.

## 29. Files, screenshots and video out of the test

The test reads a GUI program's result from its pictures, and its own
files, so the guest needs a way out other than text.

- **`$TCZ_ARTIFACTS`**, `/mnt/sda/artifacts/` on the test disk. After
  every run, `tcz-qemu` copies it out of the image with `debugfs
  rdump` into `build/qemu-artifacts/`: any file, no root, no encoding.
  On a failure too: a failed test's screenshots are the ones you need.
- **`guest/tcz-x.sh`**: Xvesa on a black background, screenshots with
  `imlib2_grab` (Tiny Core's own `screenshot.sh` uses it), and a wait
  for a picture that differs from the empty screen.
- **A screendump on a timeout.** QEMU's monitor is on two named pipes,
  which a shell writes to with `echo`. At the timeout, `screendump`
  writes the emulated screen to `qemu-timeout.png`, then `quit` stops
  QEMU. `tcz-qemu` keeps the time itself, since the coreutils
  `timeout` would kill QEMU first.
- **`QEMU_RECORD`**: a directory where `tcz-qemu` writes the screen
  as PNGs, `QEMU_RECORD_FPS` a second, from the moment the serial log
  shows `QEMU_RECORD_START`, with each picture's time in `frames.txt`
  and each `== ` line's in `chapters.txt`. `make qemu-video` records
  `qemu-test` and gives the pictures to `tcz-video`, which makes
  `build/qemu-video.mp4` with ffmpeg: each picture shown for as long
  as it lasted, all padded to the largest size (the screen changes
  size when X starts), the `== ` lines as chapters. The pictures come
  from the monitor, so they need nothing in the guest, and the times
  from the one place that has both the monitor and the serial log.
- **`QEMU_VIDEO_END` and `QEMU_VIDEO_CROP`**: what the video shows of
  the recording, chosen when it's made (`tcz-video --end`, `--crop`),
  not when it's recorded. The frames after the end are the ones to look
  at when the last checks fail, and another end or another size is
  tried in seconds, without a boot. It also leaves `tcz-qemu`, shared
  with core-kit (section 34), as it is.
- **A recording of the boot opens with a chapter named `boot`**, which
  takes in the sections of less than 1.5 s that follow it. `run.sh`'s
  first lines reach the serial log through `tail -f`, which reads once a
  second: all together, or in two lots. Without this, two packages
  recorded the same way had different first chapters (`machine`, or the
  script's own), and which one was luck.
- **`TEST_SCRIPT`**: the script the guest runs, `test/run.sh` by
  default, so a demo or a slower walk runs without editing `run.sh`
  (`make qemu-video TEST_SCRIPT=test/tour.sh`). A setting, not an
  argument to a new target: every target that boots takes it alike.
- **`TEST_LOAD=no`**: `run.sh` loads nothing, and the script loads the
  extensions from `/mnt/sda/extensions/`. `run.sh` writes to the
  serial log, so its tce-load lines never reach the screen, and a
  recording of what a person sees (the boot, then tce-load typed at
  tty1's prompt with `tcz-keys.sh`, then the program) needs the
  script to do the loading. A setting, like `TEST_SCRIPT`, so every
  boot takes it; the disk and the names in `tcz-test.env` stay the
  same. The library check is left out with it: it reads what's
  loaded, and nothing is yet.

The guest's output goes straight to `output.txt`, copied to the
console by `tail -f`, not through a pipe, which a background program
would hold open until the timeout. When the test ends, what `tc` left
running is killed, and `tcz-qemu` reads the last `exit status: N`
line.

The costs:

- `tcz-x.sh` starts Xvesa. On another X server, start it yourself;
  the screenshot and the wait work on any (the wait falls back to a
  size, 10 KB, without the empty screen to compare to).
- A `sync` after each screenshot, so a hang doesn't lose it. After a
  timeout, other files may come back incomplete: the machine is
  stopped, not shut down.
- A program the test leaves running is killed, not asked to stop: a
  test that checks how a program exits stops it itself.
- Recording stops the guest about 5 ms a picture while QEMU writes it,
  so a test with tight timings may need a lower `QEMU_RECORD_FPS`, and
  the pictures are as many as the test is long. Without ffmpeg the
  pictures are kept and `make qemu-video` says so. QEMU before 7.1 has
  no PNG screendump: `tcz-qemu` asks for PPM.
- The kit doesn't put screenshots in `release/`: copy the ones worth
  showing into the repository.

## 30. Typing into the test: X and the console

The guest's script stays in charge of the test, and asks for keys and
clicks itself, so a test is one script, not a guest script and a host
script kept in step by waiting for text.

**On X, `xkeys`**, compiled in a package's image from the kit's
`xkeys.c`, sends events to a window: keys with modifiers
(`Control+d`, `Shift+Tab`; a keysym on its key's shifted level gets
Shift by itself), `text:TEXT` (one key per character, `\n` as Return),
`click:X,Y[:BUTTON]`, `move:X,Y`, and `down:`/`up:` for a drag. The
pointer is warped to the position first, so a program that asks X
where it is gets the event's answer, and every event's state carries
the modifiers and buttons held, as an X server's would. A window that
closes on the last key (Escape that quits) isn't an error. A key the
keymap doesn't have is skipped and counted, and xkeys exits with 1
after the rest. `make check` tests it on Xvfb and on Xvesa in QEMU.

**On the console, `guest/tcz-keys.sh`**: `tcz_type`, `tcz_keys` and
`tcz_screendump` are requests on the guest's second serial port,
which `tcz-qemu` wires to two named pipes. It types each key with
QMP's `send-key` (the emulated PS/2 keyboard itself, so the kernel
sees what a person's typing would give it, in every keyboard mode, key
codes included), reads QEMU's answer, and answers `ok` or QEMU's error
once the keys are done, so the guest waits exactly as long as the
typing takes, and a key QEMU refuses fails the request. `screendump`
writes the framebuffer into the artifacts, whoever drew it. QMP, not
the HMP monitor, because QMP answers each command once in a format,
where HMP echoes the command with terminal escapes; HMP stays for
`screendump`, whose answers aren't needed.

Not the other ways in: uinput in the guest needs a compiled tool and a
module; TIOCSTI is off by default since Linux 6.2 and pushes
characters, not key presses; and answers on the first serial port
would mix with the test's output.

**One table of key names, `lib/keys.tsv`**: X and QEMU name some keys
differently (`Return` and `ret`, `Prior` and `pgup`). The table holds
those, X's name then QEMU's, read by awk on the host and C in the
guest, so a test uses either name with either tool. A file, not a list
in each program, because two lists drift, and xkeys is compiled in the
package's image while the table travels with the kit's guest files.

The costs:

- xkeys sends events to the window: a program that grabs the pointer
  or reads XInput2 may not see them, and text goes through the keymap,
  not an input method.
- Console text is typed as ASCII on a US keyboard (QEMU's key names
  are a US keyboard's); anything else is refused before anything is
  typed, so a half-typed command never runs.
- One more serial port in every test boot, which costs nothing.

## 31. Several guests on one network

`make qemu-test-peers` boots `QEMU_PEERS` guests (2 by default, up to
200) running `PEERS_TEST_SCRIPT`, and fails if one does, so a program
that talks to another machine is tested through a network card, not
`127.0.0.1`.

- **A multicast socket network on loopback** (`-nic
  socket,mcast=...,localaddr=127.0.0.1`): each guest's card sends its
  frames to the group and gets everyone else's, a hub with any number
  of ports. The group and port are random per run, so two runs don't
  share a wire. No root, no bridge, no tap, nothing outside the host.
  Not `-netdev socket,listen=`/`connect=` or unicast `dgram`: those
  join exactly two guests. Not `-netdev user` on each: each guest gets
  its own NAT and they can't reach each other.
- **Static addresses**, `10.0.50.N/24` and `fd50::N/64` (private
  ranges), from the kernel's command line, with `nodhcp` so Tiny Core
  doesn't wait for a DHCP server. A test names a machine by its number.
- **A barrier, not sleeps**: `tcz_peers_wait NAME` waits until every
  guest has reached it, or fails when a guest's test has ended. Guests
  boot at different speeds; a sleep long enough on one machine is too
  short on another.
- `guest/run.sh` pings every other guest at every address before the
  package's script, so a broken network fails in the kit's lines.

With `PEERS_TEST_SCRIPT` set, `make test` and the release run it too.

`make qemu-video-peers` records them and makes one video, the screens
side by side. The recordings begin up to a second apart, each when its
own serial log shows `QEMU_RECORD_START`, so putting them side by side
from their beginnings can show a move arriving before it was made.
`tcz-video` puts them on one clock by the dates of their first frames'
files: the same host wrote them all, the moment QEMU took the picture.
The dates are already there, where a file with the time of each
recording's beginning would be one more thing for `tcz-qemu` to write
and for core-kit to share.

The costs: frames copied without their dates lose the common clock, and
nothing can tell, unless the recordings no longer overlap; IPv6 needs `ipv6-netfilter-KERNEL.tcz` in `TEST_DEPS`
(without it, IPv4 only); each guest is a full boot, in RAM and time.

## 32. Sound in the test, and kernel module extensions

`QEMU_AUDIO = wav` gives the guest an AC97 card, which the official
kernel's `snd-intel8x0` drives, and QEMU writes what the guest plays to
a WAV on the host (`build/qemu-audio.wav`, and one per alone boot).
`tcz-wav-check` reads it (od and awk), takes the data to the end of
the file if QEMU left the sizes at 0, and counts the 10 ms windows
above a threshold; it fails on silence or less than `--min-seconds`.
A package runs it in a target after the QEMU test
(writing-a-package.md, "More checks").

Sound needs `alsa.tcz`, whose tree reaches a kernel module extension,
`alsa-modules-KERNEL.tcz`. `tce-load` puts `uname -r` for `KERNEL`;
the test boots one known kernel, so `tcz-get-deps` and `tcz-scan-deps`
put `TC_KERNEL_RELEASE` (section 5), from every call in `tcz.mk`. The
`.dep` files copied keep `KERNEL`: `tce-load` replaces it in the
guest.

The costs: the WAV proves the program played into ALSA and QEMU's
AC97, not that a real machine's sound chip and driver would.
`TC_KERNEL_RELEASE` is one more value to change with the kernel's pin.

A package of module extensions for another kernel (kernel-modules-tcz,
for millicore's `7.3.9-millicore`) boots that kernel instead:
`TC_BOOT_SOURCES` names a file of pinned downloads, a kernel and the
pieces of its root filesystem, and `make tinycore` gets them with
`tcz-get-boot` instead of the official two (testing-in-qemu.md,
"Another system"). Why a file, not two more pins: such a system ships
its root filesystem in pieces (millicore: `rootfs.gz` and
`modules.gz`), each published and checked on its own, and core-kit's
`sources.txt` format already says "this file, these bytes, from these
places". The cost: the test is only as good as the system's likeness
to Tiny Core 17.1, whose mirror still serves every other extension.

<!-- REUSE-IgnoreStart -->
## 33. GPL-2.0-or-later, and every file says so

linic's code in the kit is under the GPL-2.0-or-later. Most of what
the kit sits next to is GPL-2.0: Tiny Core's scripts, busybox, the
kernel, and core-kit, which shares eight files with the kit (section
34). "Or later" keeps code under the GPL-3.0 usable with it.

Each file says its licence and copyright in its first lines, in the
form the REUSE specification (https://reuse.software) reads:
`SPDX-License-Identifier: GPL-2.0-or-later` and
`SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>`, right after a
shebang, in an HTML comment in Markdown, in a `/* */` comment in C.
The files that can't carry a comment, or whose comment Tiny Core's
tools would read as data (a `.dep` line, an `.info` field, a change
log line), are covered by `REUSE.toml`. The licence texts are in
`LICENSES/`; `LICENSE` holds the GPL-2.0's, which is the file GitLab
reads to name the project's licence. `guest/inittab-serial` is Tiny
Core's own file with one line added, so it keeps Tiny Core's licence,
GPL-2.0-only, and both copyright lines.

`make lint` runs `reuse lint` (section 26), so a file without a
header, or a licence named without its text, stops a release.

A package's extension is under the licence of the program it holds,
which its `.info`'s `Copying-policy` names: the kit's licence covers
the kit's scripts and the package's own, not what they build.

The costs: the REUSE tool (3.0 or newer, `pipx install reuse`) on the
build machine; two header lines in every new file.
<!-- REUSE-IgnoreEnd -->

## 34. The files shared with core-kit are core-kit's

core-kit (https://gitlab.com/linichotmailca/core-kit) builds Tiny
Core's `core.gz` from pieces, and needs eight of the kit's files: five
scripts (`tcz-changelog`, `tcz-fetch`, `tcz-git`, `tcz-qemu`,
`tcz-scan-sse`), `lib/common.sh`, and the guest's `bootlocal.sh` and
`inittab-serial`. Both kits keep a copy, and core-kit's is the
reference: the eight here are core-kit's byte for byte, a fix is made
in core-kit first and copied here, and they keep tcz-kit's names
(`tcz-*`), which every caller in both kits uses.

Why not one copy: core-kit is a submodule of every piece. With tcz-kit
as core-kit's submodule, every piece's clone would need submodules two
levels deep, carry all of tcz-kit (its packaging of extensions
included) for eight files, and get a fix only after two submodules
moved (core-kit's decisions.md, 2).

A shared file's comments name no section of either kit's
`decisions.md`: a number means one thing in one kit and another in the
other. `tests/shared/run.sh` (`make shared-test`, in `make check`)
compares the eight with a core-kit clone next to the kit
(`CORE_KIT_DIR`, `../core-kit` by default), byte for byte and by the
executable bit; without a clone it says it compared nothing, and
`REQUIRE_CORE_KIT=yes` makes that an error.

Two more of core-kit's scripts have copies here under tcz-kit's
names, `bin/tcz-reuse-lint` (core-kit's `core-reuse-lint`) and
`bin/tcz-glab-release` (`core-glab-release`): not shared files, since
a shared file keeps tcz-kit's name, and sharing them would mean
renaming core-kit's two. Each says in its header whose copy it is;
they differ from core-kit's only in their names and in what their
comments say about who runs them.

The costs: a fix to a shared file waits for core-kit; the copies carry
uses only one kit has (tcz-qemu's keys, peers and recording are
tcz-kit's; tcz-git's `git:COMMIT` lines for `core-fetch` are
core-kit's, its `list` tcz-kit's); the check needs a core-kit clone
at the commit it compares with.

## 35. Releases signed and published from the build machine

`make publish` (`bin/tcz-glab-release`, tcz-kit's copy of core-kit's
`core-glab-release` under tcz-kit's name) makes `release/<version>/` a
GitLab release of the package's project (`PROJECT_URL`), from the
build machine that made it. Before anything is signed or uploaded it
checks that the release was made from `HEAD` (`built-from.txt`),
nothing tracked differs, `HEAD` is pushed and the tag, if it's there,
names it. Then it signs the folder's `SHA256SUMS` with the key whose
public part is `SIGNING_KEY` (a file in the package's repository),
checks the signature against that key alone with gpgv, and uploads
every file `SHA256SUMS` lists, with the signature and the key; files
over 100 MB go to the project's package registry, linked from the
release.

Why: one check for every download, `gpgv` then `sha256sum -c`,
whoever serves the file. A mirror of pointers (links to each
release's files, not copies) can name those addresses, and the
signature says the files are the ones built here. Why a copy, not a
shared file: section 34.

The costs: gpg and glab on the build machine; a key per publishing
repository, its public part committed; a project that's public (the
checks read it anonymously); a fix to `core-glab-release` copied by
hand.

## 36. Pointers in each release, and the same release on GitHub

`make release` writes a publisher pointer, `NAME.tcz.pointer`, next to
each `.tcz` of the release (`bin/tcz-release-pointers`): the file's
size and sha256, the target it runs on, the release it comes from, and
the release link of each host the package publishes to, GitLab's
first. `SHA256SUMS` lists the pointers like every other file, so the
signature `make publish` makes covers them. The format is
tcz-pointer-mirror's. A pointer mirror reads the pointers of the
releases it trusts, checks that signature against the publisher's
key, merges the pointers of the same file from GitLab and GitHub into
one, signs it with its own key and serves it to Tiny Core, whose
patched `tce-load` downloads each `.tcz` from its release.

Why the package writes them: it's what knows its files, its target
and where it publishes them, and the release is where its files are
stored, once. The mirror stores no file of its own.

Why before the upload, and unsigned: a release link's address is
known before anything is uploaded
(`PROJECT_URL/-/releases/VERSION/downloads/NAME`,
`GITHUB_URL/releases/download/VERSION/NAME`), so the pointer can be in
`SHA256SUMS` and the publisher keeps one key, its GPG key. The mirror
checks that signature with gpgv on its own machine, so Tiny Core needs
no gnupg: it checks only the mirror's Ed25519 signature, with the
`openssl.tcz` that https already needs. The mirror also downloads
each file before it signs, so a link that doesn't serve the right
bytes is found there.

Why the target follows `TCZ_CPU`: the kit compiles with Tiny Core's
own libraries, so what sets one package's target apart from another's
is the oldest CPU its programs run on, which `TCZ_CPU` already says
(`tinycore` for an i486, official Tiny Core's level;
`tinycore-pentium2` for a package that needs a Pentium II). A package
built otherwise sets `POINTER_TARGET` itself.

Why GitHub too (`GITHUB_URL`, `bin/tcz-gh-release`): the same files on
two hosts, run by two companies, so one host being down or changing
its terms doesn't stop installs; the mirror lists both links. The
GitHub release is the same folder and tag, with the same checks as
tcz-glab-release and the signature tcz-glab-release made.
tcz-glab-release stays core-kit's copy, unchanged (section 34).

`bin/tcz-make-pointer`, which writes one pointer, is tcz-pointer-
mirror's `tools/make-pointer.sh`, copied at a fixed commit and changed
only in its header and its name: the mirror keeps the one writer, so
every package writes the same pointer for the same file.

The costs: changing `PROJECT_URL` or `GITHUB_URL` after `make release`
means making the release again, since its pointers name the old
address; every push goes to both hosts (section 37), since each
release is checked against HEAD there; gh signed in on the publishing machine; a fix to
the writer copied by hand from the mirror. Releases published before
pointers existed have none; a mirror writes theirs from `SHA256SUMS`.

## 37. One push for both hosts

`make push` (`bin/tcz-push`) gives git's remote `origin` two push
addresses, the package's GitLab project and its GitHub repository,
pushes the current branch, then asks each host which commit it has.
With `CREATE=yes` it first creates the projects that aren't there,
public, with glab and gh.

Why two push addresses on one remote: git does that by itself
(`remote.origin.pushurl`, several times), so a plain `git push` keeps
both hosts together with nothing of the kit's installed. A remote per
host would need two pushes, and the forgotten one shows up later, when
`make publish` refuses. The hosts' own mirroring (GitLab can push to
GitHub after each commit) would keep a GitHub token on GitLab and push
some time later, so `make publish` right after a push could find
GitHub behind.

Why ask each host afterwards: git keeps one `origin/main` for the two
addresses and moves it when either host takes the push, so `git
status` says "up to date" with the other one behind. The question to
each host is the check `make publish` makes, asked before the release
is built.

Why creating takes `CREATE=yes`: a missing project and a typo in
`config.mk` look the same, and creating the typo makes a public
repository under a wrong name. Without it, a missing project stops the
push with nothing changed. Public, since `make publish` and pointer
mirrors read the projects without signing in.

Why it never forces: a forced push throws away commits on both hosts
at once, and by default GitLab refuses it on a default branch where
GitHub doesn't.

The costs: the two pushes come one after the other, so the hosts
differ for a moment, or until the next run when one refuses; glab and
gh on the machine that creates the projects; two sign-ins for git.
