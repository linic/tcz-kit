<!--
SPDX-License-Identifier: GPL-2.0-or-later
SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>
-->

# tcz-kit

> **The kit aims at Tiny Core's i486 rule.** The instruction scan has
> an `i486` level and uses it by default; the QEMU test boots on an
> emulated `486` instead of a Pentium II; and the docs say to build for
> an i486 (decisions.md, 14 says why, and what it costs). A package
> checked here has been checked against what Tiny Core asks of an x86
> extension, not against the ThinkPad 560Z. The scan's level and the
> QEMU test's CPU are separate: a package that wants both as before
> sets both, or says it once with `TCZ_CPU = pentium2` (or `i586`).

The part of making a Tiny Core Linux extension (`.tcz`) that's the
same for every package, so a package repository only says what's
specific to it: where the software comes from, how to build it, which
files go where, and how to test it.

For every package, the kit:

- applies Tiny Core's packaging rules (owners, modes, stripping,
  startup scripts) and squashes each extension the way Tiny Core's own
  are made;
- writes the companion files: `.info`, `.dep`, `.list`, `.md5.txt`,
  `.zsync`, and `SHA256SUMS`;
- checks the result against the rules Tiny Core's checker (submitqc)
  enforces, without root;
- boots the official Tiny Core 17.1 in QEMU on an emulated 486 (what
  Tiny Core's rules ask of an x86 extension; `QEMU_CPU=pentium2` is the
  ThinkPad 560Z's), loads the extensions and their
  dependencies with the real `tce-load`, checks that every program
  finds its shared libraries, and runs the package's own test;
- boots again for each extension listed in `TEST_ALONE`, with only
  what that extension's own `.dep` brings, so a part of a package
  can't lean on the others without the test noticing;
- copies the files to `release/<version>/` only if all of that passed.

It also makes **meta extensions**, which install nothing and bring
others through their `.dep` (Tiny Core's `compiletc` is one): list
them in `META_EXTENSIONS`
([how a .tcz is made](docs/how-a-tcz-is-made.md), section 7).

Builds are reproducible: the same inputs give the same bytes and the
same md5, so a rebuild doesn't look like a new version to
`tce-update`. (Checked with gh-tcz: a working copy and a fresh
clone in another directory, with empty Go caches, gave identical
files; and with protoc-tcz, built from scratch twice. On another
machine, that needs the same squashfs-tools version, and, if the kit
has to strip a program, the same binutils: see
[how a .tcz is made](docs/how-a-tcz-is-made.md), section 6.)

It grew out of earlier repositories: `protoc-tcz`, and `qemu-test`
(how to test on an emulated 560Z). The packages built with it so far:
`gh-tcz`, the GitHub CLI, `glab-tcz`, the GitLab CLI, both cross-
compiled with Go; `protoc-tcz`, the Protocol Buffers compiler,
compiled inside a Tiny Core image with `tcz-docker-export` for an
i486; `libgl-xlib-tcz`, `libGL-xlib.tcz`: Mesa's OpenGL in software
for any X server, Xvesa included, without SSE, installed beside
`libGL.tcz`; `ultimate-stunts-tcz`, a 3D racing game that depends on
it, tested by driving its menus and watching a replay; `chawan-tcz`,
a text-mode web browser, compiled inside a Tiny Core image by its gcc
with no CPU flags, and checked for a real i586; and `ripgrep-tcz`,
`rg`, compiled inside a Tiny Core image with rust-i486 from its crate
on crates.io, every dependency pinned by its `Cargo.lock`, and checked
for an i486 (the scan and QEMU's 486).

A package's repository, its git bundle and its published repository are
all named `NAME-tcz`, after the program. The extension takes Tiny
Core's name: the one Tiny Core's mirror already gives that program's
extension, or the program's name when there's none. A rebuild of an
official extension, such as one without SSE, keeps the official name
and replaces it, so it's published on another mirror, not Tiny Core's.
When a drop-in can't work, or shouldn't (an X program should run on
Xvesa, the lightest X server), a variant built from upstream sits
beside the official extension instead, named after it plus a suffix
(`libGL-xlib.tcz`), and so does a split, which takes some of an
official extension's files into a smaller one. Their repositories are
named after them ([writing a package](docs/writing-a-package.md),
section 1).

## Try it

On Debian or Ubuntu:

```sh
make host-setup   # once: squashfs-tools, zsync, QEMU, ... (uses sudo)
make check        # shellcheck, test the scripts, build and test examples/hello
```

`make check` assembles a small program to test `tcz-scan-sse` at its
three CPU levels, then builds the example package from scratch and
ends with, after about 20 seconds in QEMU:

```
== machine
Tiny Core 17.1, kernel 6.18.35-tinycore
CPU: 486 DX/4
CPU has: -cmov -mmx -sse -sse2
...
== tce-load -i tcz-kit-hello tcz-kit-hello-doc
tcz-kit-hello.tcz: OK
tcz-kit-hello-doc.tcz: OK
== shared libraries of the loaded extensions
ok: 0 ELF files in 2 loaded extensions checked
== test/run.sh
ok: tcz-kit-hello is /usr/local/bin/tcz-kit-hello
ok: it's a link into /tmp/tcloop/tcz-kit-hello (a loop-mounted extension)
ok: the startup script wrote /usr/local/etc/tcz-kit-hello.conf
ok: it prints 'Hello from tcz-kit-hello'
ok: tcz-kit-hello-doc installed the man page
ok: the test knows the version it tests (1.0)
exit status: 0
```

and the files in `examples/hello/release/1.0/`.

## What a package provides

```
my-package/
├── config.mk                  NAME, VERSION, EXTENSIONS, and the versions
│                              and hashes of what it packages
├── Makefile                   include config.mk; include kit/tcz.mk;
│                              a "stage" target that lays out the files
├── info/
│   ├── NAME.tcz.info.in       the .info, with @VERSION@, @SIZE@, ...
│   ├── NAME.tcz.dep           dependencies, if any
│   └── changelog.txt          one line per release
├── test/run.sh                runs inside Tiny Core, after loading
└── kit/                       this repository, as a git submodule
```

The `stage` target fills `build/stage/<extension>/` with each
extension's files, laid out like `/`. The kit does the rest.
[examples/hello](examples/hello) is the smallest complete package;
[docs/writing-a-package.md](docs/writing-a-package.md) walks through
making one.

## What `make` does in a package

Each step runs the ones before it, so `make` alone does everything.

| Command | Step | Script |
|---|---|---|
| `make stage` | the package lays out its files | the package's own |
| `make tcz` | Tiny Core's rules, then mksquashfs | `tcz-normalize`, `tcz-squash` |
| `make companions` | `.info .dep .list .md5.txt .zsync`, `SHA256SUMS` | `tcz-companions` |
| `make check` | the static checks, and `make lint`: shellcheck on `LINT_FILES`, then `reuse lint` in a package with `LICENSES/` | `tcz-check`, shellcheck, `tcz-reuse-lint` |
| `make deps-scan` | warn about what official dependencies (`TEST_DEPS` included) lack: instructions an i486 lacks, libraries, extensions; a draft for Tiny Core for each | `tcz-get-deps`, `tcz-scan-deps` |
| `make qemu-test` | Tiny Core in QEMU: load, check libraries, run `test/run.sh` (or `TEST_SCRIPT`); what it leaves in `$TCZ_ARTIFACTS` (screenshots, logs) comes back to `build/qemu-artifacts/` | `tcz-get-tinycore`, `tcz-get-deps`, `tcz-qemu` |
| `make qemu-video` | `qemu-test`, recorded: the emulated screen 8 times a second in `build/qemu-frames/`, then `build/qemu-video.mp4` with the test's sections as chapters (if the machine has ffmpeg) | `tcz-qemu`, `tcz-video` |
| `make test` | both boots: `qemu-test`, then `qemu-test-alone` (`QEMU_EXTRA` adds options to QEMU, `-icount shift=2` for one; `QEMU_BOOTCODES` adds boot codes, `vga=788` for a framebuffer, and `guest/tcz-keys.sh` types on the console) | `tcz-qemu` |
| `make qemu-test-peers` | `PEERS_TEST_SCRIPT` on several guests (`QEMU_PEERS`, 2) on one emulated Ethernet, 10.0.50.N and fd50::N; each guest's results in `build/qemu-peers/peer-N/`; `make test` and `release` run it when config.mk sets the script | `tcz-qemu-peers`, `tcz-qemu` |
| `make qemu-test-alone` | one more boot for each of `TEST_ALONE`: that extension and what its `.dep` brings, nothing else of the package's; results in `build/qemu-alone/<extension>/` | `tcz-get-deps`, `tcz-qemu` |
| `make qemu-boot BOOT=...` | one more boot of what's built, each of `BOOT` the way `qemu-test-alone` boots it, with the command line's CPU, network, `TEST_DEPS`, `TEST_SCRIPT`; builds nothing; results in `BOOT_DIR/<extension>/` | `tcz-get-deps`, `tcz-qemu` |
| `make symbols` | `NAME-VERSION-symbols.tar.xz`: the unstripped copies of the programs (those `tcz-normalize` stripped, and `SYMBOLS`'), each checked against what ships; `make release` puts it in `release/<version>/` | `tcz-symbols` |
| `make compare-bases` | the package compiled again in `TC_IMAGE_CHECK` into `build/check/`, its `.tcz` files compared with this build's, then the staged trees of those that differ; skipped, with a line, without `TC_IMAGE_CHECK` or a Dockerfile that takes `TC_IMAGE` | `tcz-compare-builds` |
| `make sources` | `NAME-VERSION-src.tar.gz`: the package, the kit and `SOURCE_FILES`; `make` in it, unpacked, builds the same release | `tcz-sources` |
| `make` | all of the above, then copy to `release/<version>/`, with a pointer per `.tcz` (when `PROJECT_URL` or `GITHUB_URL` is set), `SHA256SUMS` over every file and `built-from.txt` (the commit) | `tcz-release-pointers` |
| `make publish` | `release/<version>/` as a signed GitLab release of `PROJECT_URL`, its `SHA256SUMS` signed with `SIGNING_KEY`'s key, then the same release on GitHub when `GITHUB_URL` is set (writing-a-package.md, "A new release") | `tcz-glab-release`, `tcz-gh-release` |
| `make publish-check` | every check `make publish` makes, then a stop: what it would sign and upload, with nothing signed or sent | `tcz-glab-release`, `tcz-gh-release` (dry runs) |
| `make tc-report REPORT_TCZ="..."` | the same drafts, for official extensions named: one a package replaces or loads without its `.dep`, one `tcz-get-deps` stopped at | `tcz-get-deps --no-tree`, `tcz-scan-deps` |

Also: `make qemu-shell` (an interactive Tiny Core in your terminal,
with the test disk at `/mnt/sda`), `make lint`, `make host-setup`,
`make clean` (deletes `build/`), `make distclean` (also `cache/`),
`make help`.

## The scripts

Each does one job, takes its inputs as arguments, explains itself at
the top, and is POSIX sh. Those that make and check `.tcz` files also
run under busybox, so they work inside Tiny Core too, and so do
`tcz-crates list` and `vendor`.

| Script | Job |
|---|---|
| `bin/tcz-fetch` | download a file, check its pinned sha256, trying mirrors in order |
| `bin/tcz-changelog` | the release date (`SOURCE_DATE_EPOCH`) and version check |
| `bin/tcz-normalize` | modes 755/644, the startup script's rules, strip what has symbols; `--meta`: one empty `/usr`, nothing else |
| `bin/tcz-squash` | mksquashfs with Tiny Core's settings and fixed timestamps |
| `bin/tcz-companions` | the companion files, and a `NAME-VERSION.tcz` hard link |
| `bin/tcz-check` | the submitqc rules, without root; `--meta`: a meta extension's (one empty `/usr`, a `.dep`, no license) |
| `bin/tcz-scan-sse` | instructions an i486 lacks (or, with `--cpu i586` or `--cpu pentium2`, an original Pentium or a Pentium II), by function, with an allowlist (a `*` in a name stands for any characters); `--stripped`: a report by mnemonic, for files without symbols |
| `bin/tcz-scan-deps` | check official extensions: instructions the CPU lacks (`tcz-scan-sse --stripped`), dependencies the mirror doesn't have, libraries their tree doesn't bring, `.pc` requirements (the mirror's `dep.db` and `provides.db`, and `core.gz`); a warning, and a draft for Tiny Core for each extension with findings. Your other packages' (`--own-dir`): instructions only, as a note, with the kit that built them |
| `bin/tcz-sources` | the sources archive: tracked files, the kit, the downloads listed, reproducible; with `--local`, the md5s of your other packages' extensions the build looks for (`LOCAL_DEP_DIRS`) |
| `bin/tcz-wav-check` | say whether a WAV holds sound (length, how much isn't silent, peak): the guest's sound with `QEMU_AUDIO = wav` |
| `bin/tcz-video` | an MP4 of a recorded QEMU test (`QEMU_RECORD`): each frame for as long as it was on the screen, the serial log's `== ` sections as chapters (ffmpeg) |
| `bin/tcz-docker-export` | build a Dockerfile's `export` stage into a directory: compiling inside a Tiny Core image (`TC_IMAGE`) |
| `bin/tcz-symbols` | check each unstripped copy against the program that ships (its code), and pack them, the same bytes from the same build |
| `bin/tcz-compare-builds` | compare two builds' `.tcz` files, then the staged trees of those that differ, file by file (`make compare-bases`) |
| `bin/tcz-glab-release` | publish a release folder as a signed GitLab release (core-kit's `core-glab-release`, under tcz-kit's name) |
| `bin/tcz-gh-release` | publish a release folder as a signed GitHub release, the same files and tag as the GitLab one |
| `bin/tcz-release-pointers` | a publisher pointer per `.tcz` of a release folder: size, sha256, target, source, each host's release link |
| `bin/tcz-make-pointer` | write one pointer file (tcz-pointer-mirror's `tools/make-pointer.sh`, under tcz-kit's name) |
| `bin/tcz-reuse-lint` | `reuse lint`, refusing a REUSE tool older than 3.0 (core-kit's `core-reuse-lint`, under tcz-kit's name) |
| `bin/tcz-git` | a Rust program's git dependencies, as its `Cargo.lock` pins them: list them, fetch each commit alone, hand its files on as a tar |
| `bin/tcz-crates` | a Rust program's crates as its `Cargo.lock` pins them: list them, download them checked, unpack them for an offline cargo build |
| `bin/tcz-get-tinycore` | the official kernel and core.gz, pinned by sha256, from the first of Tiny Core's mirrors that serves them |
| `bin/tcz-get-boot` | another system's kernel and root filesystem (`TC_BOOT_SOURCES`: millicore, say), from a file of pinned downloads, its pieces put end to end as core.gz |
| `bin/tcz-get-deps` | a package's dependency tree from Tiny Core's mirrors (each extension from the first that serves it right) and local directories, md5-checked; with `--no-tree`, the extensions named alone |
| `bin/tcz-qemu` | boot Tiny Core in QEMU: unattended test or interactive shell; copies the test's files out, and on a timeout, a picture of the emulated screen; with `QEMU_RECORD`, pictures all along |
| `bin/tcz-qemu-peers` | boot several guests with `tcz-qemu` on one emulated network, run the same test on each, wait for all |
| `bin/tcz-host-setup` | apt-get install the tools |
| `guest/bootlocal.sh` | inside Tiny Core: run the test as user tc, power off |
| `guest/run.sh` | inside Tiny Core: load the extensions, check libraries, run the package's test |
| `guest/tcz-x.sh` | inside Tiny Core, for a GUI test: start Xvesa, take screenshots, wait for a picture |

## Settings

Set them in the package's `config.mk`, or on the command line
(`make qemu-test QEMU_CPU=pentium2`).

| Setting | Default | Meaning |
|---|---|---|
| `NAME` | (required) | the main extension's name, without `.tcz` |
| `VERSION` | (required) | the version being packaged |
| `EXTENSIONS` | `$(NAME)` | every extension the package makes, e.g. `gh gh-doc` |
| `VERSIONED_NAMES` | none | extensions that also get `NAME-VERSION.tcz` |
| `META_EXTENSIONS` | none | meta extensions among `EXTENSIONS`: nothing to stage, a `.dep` required |
| `TEST_ALONE` | none | extensions also tested alone, each in a boot of its own (`TCZ_ALONE` in the test) |
| `BOOT` | none | for `make qemu-boot`: the extensions to boot once more, each alone |
| `BOOT_DIR` | `build/qemu-boot` | for `make qemu-boot`: where each boot's disk and results go |
| `TC_RELEASE` | `17.1` | the official Tiny Core QEMU boots (with `TC_KERNEL_SHA256`, `TC_CORE_SHA256`) |
| `TC_BOOT_SOURCES` | empty | another system to boot instead (millicore): a file of pinned downloads, its kernel and root filesystem (`bin/tcz-get-boot`) |
| `TC_MIRRORS` | Tiny Core's seven HTTPS mirrors | where the kernel, `core.gz` and extensions come from, tried in order ("Tiny Core's mirrors" in docs/testing-in-qemu.md) |
| `TC_HTTP` | `no` | `yes` adds Tiny Core's own site, plain HTTP only, after `TC_MIRRORS` |
| `TCZ_CPU` | `i486` | the oldest CPU the programs run on, `i486`, `i586` or `pentium2`: sets `QEMU_CPU`'s default and `TCZ_SCAN_SSE` (`tcz-scan-sse --cpu TCZ_CPU`, for the package's scan line) |
| `QEMU_CPU` | `486` (from `TCZ_CPU`) | the emulated CPU (`qemu-system-i386 -cpu help`) |
| `QEMU_RAM` | `96` | MB of RAM; official Tiny Core 17 needs about 80 |
| `QEMU_NETWORK` | `none` | `user` gives the guest internet access |
| `QEMU_TIMEOUT` | `900` | seconds before an unattended test is stopped |
| `TEST_SCRIPT` | `test/run.sh` | the guest script the QEMU test runs once the extensions are loaded: another one (a demo, one section) without editing the test, `make qemu-test TEST_SCRIPT=test/tour.sh` |
| `QEMU_RECORD` | none | a directory: the emulated screen recorded into it while the test runs (`make qemu-video` sets it) |
| `QEMU_RECORD_FPS` | `8` | pictures a second, with `QEMU_RECORD` |
| `QEMU_RECORD_START` | none | a text of the serial log to wait for before recording, such as `== test/` (no boot messages) |
| `TEST_DEPS` | none | extensions only the test needs (an X server, a tool to drive the program), loaded after the package's |
| `TEST_FILES` | none | files the build makes for the test (a program compiled for it, such as the kit's `xkeys`), copied next to `test/run.sh` |
| `SOURCE_FILES` | none | the downloads the sources archive holds, at their paths (`cache/foo-1.2.3.tar.gz`, `cache/crates-1.2.3`) |
| `LOCAL_DEP_DIRS` | none | directories with extensions that aren't on the mirror, such as another package's `release/<version>/`, searched first |
| `LINT_FILES` | none | the package's shell scripts, for `make lint`, which `make check` runs (none: it passes, saying so) |
| `HOST_PACKAGES` | none | extra Debian packages for `make host-setup` |
| `DOCKER` | auto | the docker command for `tcz-docker-export`: `docker` if it reaches the daemon, else `sudo docker` |
| `DOCKER_BUILD_FLAGS` | none | more `docker build` options, e.g. `--no-cache` |
| `CRATES_URL` | `https://static.crates.io/crates` | where `tcz-crates fetch` downloads a Rust program's crates |
| `DEPS_SCAN_CPU` | `i486` | the CPU `deps-scan` checks dependencies for (`i486`, `i586` or `pentium2`); empty skips the whole scan |
| `TC_IMAGE` | unofficial-microcore's 17.1-x86, by digest (`lib/images.mk`) | the 32-bit Tiny Core image a Dockerfile with `ARG TC_IMAGE` compiles in (`tcz-docker-export`) |
| `TC_IMAGE_CHECK` | tcl-core-x86's 17.1-x86, by digest | the image `make compare-bases` compiles in again, Tiny Core's own binaries, to compare (empty: it says it skipped) |
| `TC_IMAGE_PLATFORM` | `linux/386` | `docker build --platform` for `TC_IMAGE`; `TC_IMAGE_CHECK_PLATFORM` (empty: the older tcl-core-x86 is labelled amd64) for the other |
| `SYMBOLS` | none | a package's own unstripped copies, files or directories laid out any way, when it strips its programs itself (`build/compile/symbols`, `build/compile/foo.symbols`); `SYMBOLS_DIR`, 0.2.1's name, still works |
| `KEEP_SYMBOLS` | `yes` | `no`: no symbols archive in the release |
| `PROJECT_URL` | none | for `make publish`: the package's GitLab project, `https://gitlab.com/GROUP/NAME-tcz` |
| `SIGNING_KEY` | none | for `make publish`: the signing key's public part, a file in the package's repository |
| `SIGNING_KEY_FPR` | none | for `make publish`: the fingerprint `SIGNING_KEY`'s file must hold; another key stops it before signing |
| `GITHUB_URL` | none | the package's GitHub repository, `https://github.com/OWNER/NAME-tcz`: `make publish` publishes the same release there too |
| `POINTER_TARGET` | `tinycore`, or `tinycore-TCZ_CPU` when `TCZ_CPU` isn't `i486` | what the package's programs need, written in its pointers: Tiny Core's libraries and the lowest CPU |
| `COMPILE_DOCKERFILE` | `Dockerfile` | the Dockerfile compare-bases reads for `ARG TC_IMAGE` |
| `IMAGE_TCZ` | none | official extensions a compile image loads without their `.dep`, each pinned by `IMAGE_TCZ_SHA256_<name>` (`make image-tcz`) |

Directories (`INFO_DIR`, `TEST_DIR`, `CACHE_DIR`, `BUILD_DIR`,
`STAGE_DIR`, `OUT_DIR`, `RELEASE_DIR`) can be changed too; see the top
of `tcz.mk`.

## Using it from a package repository

Add the kit as a git submodule in `kit/`:

```sh
git submodule add https://gitlab.com/linichotmailca/tcz-kit.git kit
```

The package's history then records which kit commit it was built
with, and moving to a newer kit is a commit of its own:

```sh
git -C kit pull origin main
git add kit && git commit -m "Update tcz-kit"
```

Clone a package with `git clone --recurse-submodules`, or run
`git submodule update --init` after a plain clone. To try changes to
the kit on a package without committing them, point the package at
your checkout: `make KIT=../tcz-kit`. The sources archive then holds
that kit, under `kit/`, in place of the package's own. A Dockerfile
still copies from the package's `kit/`: Docker can't reach outside the
package.

### A local copy of the kit

`git submodule update --init` takes the kit from the URL in the
package's `.gitmodules`. To build with a copy of the kit that isn't
there (one you haven't pushed, or a package that travels as a git
bundle, `git bundle create foo-tcz.bundle HEAD main`), tell the clone
where that copy is:

```sh
git clone foo-tcz.bundle foo-tcz
cd foo-tcz
git config submodule.kit.url "$(cd ../tcz-kit && pwd)"   # this clone only
git -c protocol.file.allow=always submodule update --init
```

`git config` changes only this clone's `.git/config`, not the tracked
`.gitmodules`. Give it an absolute path: git reads a relative one
against the URL the package was cloned from, here the bundle.
`protocol.file.allow=always` is needed because git
refuses local paths for submodules by default since 2.38.1 (a security
fix for repositories you didn't make). The submodule's commit must be
in that copy of the kit.

## Repository layout

```
tcz.mk                 the include file: settings and steps
bin/                   the scripts above
lib/common.sh          functions the scripts share
lib/keys.tsv           X's and QEMU's names for the keys where they differ
lib/images.mk          the images a package compiles in (TC_IMAGE, TC_IMAGE_CHECK), by digest
LICENSES/, REUSE.toml  the licence texts, and the licence of the files without a header
guest/                 what runs inside Tiny Core in QEMU
test-tools/xkeys.c     presses keys, types text and clicks in a window, for a package's test
tests/scan-sse/        a small assembled program; "make check" scans it
tests/scan-deps/       tcz-scan-deps with a mirror in a directory: its checks, its drafts
tests/example-archive/ the example, built again from its sources archive: the same release
tests/get-deps/        tcz-get-deps without the mirror: local and given extensions, KERNEL names
tests/meta/            the meta extension rules: normalize, companions, check, and what they refuse
tests/crates/          tcz-crates on a lock file and a registry in a directory
tests/fetch/           tcz-fetch: pinned downloads, mirrors, what it refuses
tests/git/             tcz-git with a local repository: list, fetch by commit, archive
tests/sources/         tcz-sources: the archive, byte for byte, from git and unpacked
tests/docker-export/   tcz-docker-export on links (needs Docker without sudo)
tests/wav/             tcz-wav-check on WAV files made by the test
tests/xkeys/           xkeys on Xvfb: keys, text, clicks, a drag, as a window gets them
tests/video/           tcz-video on frames made by the test: size, length, chapters
tests/record/          the example recorded in QEMU, with another guest script
tests/console/         the example with a framebuffer: keys typed at tty1, a key QEMU refuses
tests/peers/           the example on 3 guests, then 2: UDP between them over IPv4 and IPv6
tests/xvesa/           xkeys on Xvesa in QEMU, compiled in Tiny Core's image
tests/boot/            make qemu-boot on the example: a Pentium II, TEST_DEPS, another script
tests/shared/          the eight files shared with core-kit, against a core-kit clone
tests/compare-bases/   make compare-bases: two builds compared, the skips, a compile in two images
tests/publish/         tcz-glab-release and make publish, with a throwaway key and a stand-in glab
tests/symbols/         tcz-normalize --keep-symbols and tcz-symbols: the copies, the checks, the archive
tests/settings/        what tcz.mk makes of a package's settings: the old mirror names, TCZ_CPU, TC_REFERENCE
examples/hello/        the smallest package, with a meta extension; "make check" builds it
docs/
  how-a-tcz-is-made.md     extensions, tce-load and the rules, explained
  writing-a-package.md     a new package, step by step
  testing-in-qemu.md       what the QEMU test does and proves
  decisions.md             why the kit works this way, and the costs
  official-extensions.md   gaps found in Tiny Core's own extensions
  rehearsing-a-release.md  make release and make publish, with stand-ins for GitLab and the key
Makefile               the kit's own checks (make check)
changelog.txt          the kit's releases, one line each, ending with the version
CLAUDE.md              conventions for working on this repository
```

## How it was checked

0.2.2, on December 20, 2026, on the same cloud machine, with the
same tools, after six package tasks moved linic's 19 packages to 0.2.0
and 0.2.1 and wrote down what the kit got wrong:

- `make check`: every target, nothing failed: 439 `ok` lines in one
  run. Then, with the two commits from the millicore module work
  (`TC_BOOT_SOURCES`, `tcz-get-deps --tree-kernel`), again: 367 `ok`
  lines up to `xvesa-test`, where Docker had stopped on the machine
  (`tcz-docker-export` said so), then `xvesa-test`, `compare-test`,
  `publish-test` and `boot-test` with Docker started again: 108 more,
  nothing failed.
- `tcz-get-deps` on the real mirrors with Tiny Core's own `md5.db.gz`:
  distro.ibiblio.org's gnupg.tcz (2.1.9) passed over, mirrors.dotsrc.org's
  (2.5.24, 256481fb...) taken.
- `shared-test`: the eight files shared with core-kit are still
  0b69048's, byte for byte (`TCZ_CPU` passes `--cpu` to `tcz-scan-sse`
  rather than changing it).
- Not rebuilt here: the 19 packages themselves. Their tasks built them
  on 0.2.0 or 0.2.1 with these fixes as patches (sources archives, the
  platform, the versioned names, the symbols); the reference check,
  `TCZ_CPU` and the new messages are new to them.

0.2.1, on December 20, 2026, on the same cloud machine, with the
same tools:

- `make check`: every target, 403 `ok` lines, nothing failed.
- `TC_IMAGE` is now unofficial-microcore:17.1-x86 from Docker Hub
  (c797e0ca, `linux/386`, gcc 15.2.0 compiling for an i486 by
  default) and `TC_IMAGE_CHECK` tcl-core-x86:17.1-x86 (bb79a88,
  labelled `linux/amd64`). xkeys, xevents and `tests/compare-bases`'
  C program compiled in both to the same bytes.
- `tests/symbols`: a program built at `-O2` and one at `-O0` with the
  build machine's gcc, kept unstripped by `tcz-normalize`, packed by
  `tcz-symbols`, and checked against the stripped copies that ship
  (same `.text`). Not yet tried on a real crash with gdb.

0.2.0, on December 19, 2026, on a cloud machine (4 cores, Ubuntu
24.04, QEMU 8.2.2, squashfs-tools 4.6.1, zsync 0.6.2, shellcheck
0.9.0, REUSE 6.3.0, Docker 29.10), with core-kit 0b69048 cloned next
to the kit:

- `make check`: every target, 382 `ok` lines, nothing failed, all
  downloads from Tiny Core's HTTPS mirrors (`TC_MIRRORS`'s default).
  Among them `reuse lint` on the whole repository, `shared-test` (the
  eight files are core-kit 0b69048's, byte for byte), the example from
  scratch and again from its sources archive (the same `.tcz` files
  and archive), xkeys on Xvesa compiled in `TC_IMAGE`, and
  `make publish` on the example's release with a throwaway key and a
  stand-in glab.
- `TC_IMAGE_CHECK` set to a local image made from
  docker-unofficial-microcore's files with Tiny Core 17.1's own
  `rootfs.gz`, `linux/386`: xkeys, xevents and `tests/compare-bases`'
  C program compiled to the same bytes as in `TC_IMAGE`. That checks
  the mechanism, and that the way an image is made changes nothing in
  what compiles in it; rebuilt binaries against Tiny Core's waits for
  unofficial-microcore's published image.
- The example's `tcz-kit-hello.tcz` and `tcz-kit-hello-doc.tcz` md5s
  changed from 0.1.5's: their files carry the new licence headers and
  the GPL-2.0's `LICENSE`, nothing else. The meta extension's didn't.

Not run here: a real ThinkPad 560Z (the QEMU test boots the official
kernel, which needs more than its 64 MB), and a package that compiles
C or C++ in the image rebuilt against its last release.

## Shared with core-kit

`bin/tcz-changelog`, `bin/tcz-fetch`, `bin/tcz-git`, `bin/tcz-qemu`,
`bin/tcz-scan-sse`, `lib/common.sh`, `guest/bootlocal.sh` and
`guest/inittab-serial` are shared with
[core-kit](https://gitlab.com/linichotmailca/core-kit), which builds
Tiny Core's `core.gz` from pieces. They are core-kit's copies, byte for
byte: a fix is made in core-kit first, then copied here
(docs/decisions.md, 34). They keep tcz-kit's names, and their comments
name neither kit's sections. core-kit's README lists the same eight as
"Shared with tcz-kit".

`make shared-test` (in `make check`) compares them with a core-kit
clone next to this one (`../core-kit`, or `CORE_KIT_DIR`), and prints
a `diff -u` for each that differs; with no clone it says it compared
nothing (`REQUIRE_CORE_KIT=yes` makes that an error).

## Licence

linic's code here is under the GPL-2.0-or-later. Each file says its
licence and copyright in its first lines; the files that can't carry a
comment (the example's `.dep`, `.info.in` and change log, dotfiles)
are covered by `REUSE.toml`. The licence texts are in `LICENSES/`, and
`LICENSE` holds the GPL-2.0's. `make lint` checks all of it with the
REUSE tool (https://reuse.software). docs/decisions.md, 33, says why
this licence.

`guest/inittab-serial` is Tiny Core 17.1's `/etc/inittab` with one line
added: GPL-2.0-only, as Tiny Core says GPL-2.0 without "or later".

The kit's scripts aren't part of the extensions it makes: each
extension is under the licence of the program it holds, which its
`.info`'s `Copying-policy` names.
