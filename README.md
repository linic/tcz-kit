<!--
SPDX-License-Identifier: GPL-2.0-or-later
SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>
-->

# tcz-kit

> **The kit aims at Tiny Core's i486 rule.** The instruction scan has
> an `i486` level and uses it by default, and the docs say to build for
> an i486 (decisions.md, 14 says why, and what it costs). A package
> checked here has been checked against what Tiny Core asks of an x86
> extension. One that needs more says it once: `TCZ_CPU = pentium2` (or
> `i586`).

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
- runs the tests that the package names, such as one that loads the
  extensions in a running Tiny Core (docs/writing-a-package.md, section
  5);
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

It grew out of several private sessions with an LLM asked to compile
and package various programs, `gh`, `glab`, `protoc`.
The packages built with it so far are hosted on the same account in
different repos which use it as a submodule.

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
make host-setup   # once: squashfs-tools, zsync, shellcheck, ... (uses sudo)
make check        # shellcheck, test the scripts, build and check examples/hello
```

`make check` assembles a small program to test `tcz-scan-sse` at its
three CPU levels, then builds the example package from scratch. It ends
with "all checks passed"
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
├── test/                      your own test, if you want (RELEASE_TESTS)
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
| `make deps-scan` | warn about what official dependencies (and `DEPS_SCAN_EXTRA`) lack: instructions an i486 lacks, libraries, extensions; a draft for Tiny Core for each | `tcz-get-deps`, `tcz-scan-deps` |
| the targets in `RELEASE_TESTS` | the package's own tests: loading the extensions in a running Tiny Core, say | the package's own |
| `make symbols` | `NAME-VERSION-symbols.tar.xz`: the unstripped copies of the programs (those `tcz-normalize` stripped, and `SYMBOLS`'), each checked against what ships; `make release` puts it in `release/<version>/` | `tcz-symbols` |
| `make compare-bases` | the package compiled again in `TC_IMAGE_CHECK` into `build/check/`, its `.tcz` files compared with this build's, then the staged trees of those that differ; skipped, with a line, without `TC_IMAGE_CHECK` or a Dockerfile that takes `TC_IMAGE` | `tcz-compare-builds` |
| `make sources` | `NAME-VERSION-src.tar.gz`: the package with its submodules, the kit and `SOURCE_FILES`; `make` in it, unpacked, builds the same release | `tcz-sources` |
| `make` | all of the above, then copy to `release/<version>/`, with a pointer per `.tcz` (when `PROJECT_URL` or `GITHUB_URL` is set), `SHA256SUMS` over every file and `built-from.txt` (the commit) | `tcz-release-pointers` |
| `make push` | the current branch on GitLab (`PROJECT_URL`) and GitHub (`GITHUB_URL`), each then asked whether it has it; `CREATE=yes` creates the projects that aren't there, public (writing-a-package.md, "Pushing to both hosts") | `tcz-push` |
| `make publish` | `release/<version>/` as a signed GitLab release of `PROJECT_URL`, its `SHA256SUMS` signed with `SIGNING_KEY`'s key, then the same release on GitHub when `GITHUB_URL` is set (writing-a-package.md, "A new release") | `tcz-glab-release`, `tcz-gh-release` |
| `make publish-check` | every check `make publish` makes, then a stop: what it would sign and upload, with nothing signed or sent | `tcz-glab-release`, `tcz-gh-release` (dry runs) |
| `make tc-report REPORT_TCZ="..."` | the same drafts, for official extensions named: one a package replaces or loads without its `.dep`, one `tcz-get-deps` stopped at | `tcz-get-deps --no-tree`, `tcz-scan-deps` |

Also: `make lint`, `make host-setup`, `make clean` (deletes `build/`), `make distclean` (also `cache/`),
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
| `bin/tcz-docker-export` | build a Dockerfile's `export` stage into a directory: compiling inside a Tiny Core image (`TC_IMAGE`) |
| `bin/tcz-symbols` | check each unstripped copy against the program that ships (its code), and pack them, the same bytes from the same build |
| `bin/tcz-compare-builds` | compare two builds' `.tcz` files, then the staged trees of those that differ, file by file (`make compare-bases`) |
| `bin/tcz-push` | push a repository's branch to its GitLab project and its GitHub repository, creating them if asked, and check that both have it; any repository, not only a package's |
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
| `bin/tcz-host-setup` | apt-get install the tools |

## Settings

Set them in the package's `config.mk`, or on the command line
(`make TCZ_CPU=pentium2`).

| Setting | Default | Meaning |
|---|---|---|
| `NAME` | (required) | the main extension's name, without `.tcz` |
| `VERSION` | (required) | the version being packaged |
| `EXTENSIONS` | `$(NAME)` | every extension the package makes, e.g. `gh gh-doc` |
| `VERSIONED_NAMES` | none | extensions that also get `NAME-VERSION.tcz` |
| `META_EXTENSIONS` | none | meta extensions among `EXTENSIONS`: nothing to stage, a `.dep` required |
| `SETUID_FILES` | none | programs that run as root whoever starts them, by their paths in the extension (`usr/local/bin/Xvesa`): mode 4755, in the image only |
| `RELEASE_TESTS` | (required for a release) | the package's make targets that must pass before a release, or `none`; set before `tcz.mk` is included |
| `TC_RELEASE` | `17.1` | the official Tiny Core the package is for (with `TC_KERNEL_SHA256`, `TC_CORE_SHA256`) |
| `TC_BOOT_SOURCES` | empty | another system instead (millicore): a file of pinned downloads, its kernel and root filesystem (`bin/tcz-get-boot`) |
| `TC_MIRRORS` | Tiny Core's seven HTTPS mirrors | where the kernel, `core.gz` and extensions come from, tried in order (docs/tiny-core-files.md) |
| `TC_HTTP` | `no` | `yes` adds Tiny Core's own site, plain HTTP only, after `TC_MIRRORS` |
| `TCZ_CPU` | `i486` | the oldest CPU the programs run on, `i486`, `i586` or `pentium2`: sets `TCZ_SCAN_SSE` (`tcz-scan-sse --cpu TCZ_CPU`, for the package's scan line) |
| `DEPS_SCAN_EXTRA` | none | more extensions for `deps-scan` to look at: those that only the package's test loads |
| `SOURCE_FILES` | none | the downloads the sources archive holds, at their paths (`cache/foo-1.2.3.tar.gz`, `cache/crates-1.2.3`) |
| `LOCAL_DEP_DIRS` | none | directories with extensions that aren't on the mirror, such as another package's `release/<version>/`, searched first |
| `LINT_FILES` | none | the package's shell scripts, for `make lint`, which `make check` runs (none: it passes, saying so) |
| `HOST_PACKAGES` | none | extra Debian packages for `make host-setup` |
| `DOCKER` | auto | the docker command for `tcz-docker-export`: `docker` if it reaches the daemon, else `sudo docker` |
| `DOCKER_BUILD_FLAGS` | none | more `docker build` options, e.g. `--no-cache` |
| `CRATES_URL` | `https://static.crates.io/crates` | where `tcz-crates fetch` downloads a Rust program's crates |
| `DEPS_SCAN_CPU` | `i486` | the CPU `deps-scan` checks dependencies for (`i486`, `i586` or `pentium2`); empty skips the whole scan |
| `TC_IMAGE` | unofficial-microcore's 17.1-1-x86, by digest (`lib/images.mk`) | the 32-bit Tiny Core image a Dockerfile with `ARG TC_IMAGE` compiles in (`tcz-docker-export`) |
| `TC_IMAGE_CHECK` | tcl-core-x86's 17.1-x86, by digest | the image `make compare-bases` compiles in again, Tiny Core's own binaries, to compare (empty: it says it skipped) |
| `TC_IMAGE_PLATFORM` | `linux/386` | `docker build --platform` for `TC_IMAGE`, the platform the image is labelled with (empty: no `--platform`); `TC_IMAGE_CHECK_PLATFORM`, `linux/386` too, for `TC_IMAGE_CHECK` |
| `SYMBOLS` | none | a package's own unstripped copies, files or directories laid out any way, when it strips its programs itself (`build/compile/symbols`, `build/compile/foo.symbols`); `SYMBOLS_DIR`, 0.2.1's name, still works |
| `KEEP_SYMBOLS` | `yes` | `no`: no symbols archive in the release |
| `PROJECT_URL` | none | for `make push` and `make publish`: the package's GitLab project, `https://gitlab.com/GROUP/NAME-tcz` |
| `SIGNING_KEY` | none | for `make publish`: the signing key's public part, a file in the package's repository |
| `SIGNING_KEY_FPR` | none | for `make publish`: the fingerprint `SIGNING_KEY`'s file must hold; another key stops it before signing |
| `GITHUB_URL` | none | the package's GitHub repository, `https://github.com/OWNER/NAME-tcz`: `make push` pushes there too, and `make publish` publishes the same release there |
| `POINTER_TARGET` | `tinycore`, or `tinycore-TCZ_CPU` when `TCZ_CPU` isn't `i486` | what the package's programs need, written in its pointers: Tiny Core's libraries and the lowest CPU |
| `COMPILE_DOCKERFILE` | `Dockerfile` | the Dockerfile compare-bases reads for `ARG TC_IMAGE` |
| `IMAGE_TCZ` | none | official extensions a compile image loads without their `.dep`, each pinned by `IMAGE_TCZ_SHA256_<name>` (`make image-tcz`) |

Directories (`INFO_DIR`, `CACHE_DIR`, `BUILD_DIR`,
`STAGE_DIR`, `OUT_DIR`, `RELEASE_DIR`) can be changed too; see the top
of `tcz.mk`.

## Using it from a package repository

Add the kit as a git submodule in `kit/`:

```sh
git submodule add https://gitlab.com/linichotmailca/tcz-kit.git kit
```

The package's Makefile includes `kit/tcz.mk`. The package's history then
records which commit it was built with, and moving to a newer kit is a commit of its own:

```sh
git -C kit pull origin main
git add kit && git commit -m "Update tcz-kit"
```

Clone a package with `git clone --recurse-submodules`, or run
`git submodule update --init` after a plain clone. To try changes to
the kit on a package without committing them, point the package at
your checkout: `make KIT=../tcz-kit`. The
sources archive then holds that kit, under `kit/`, in place of the
package's own. A Dockerfile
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
lib/images.mk          the images a package compiles in (TC_IMAGE, TC_IMAGE_CHECK), by digest
LICENSES/, REUSE.toml  the licence texts, and the licence of the files without a header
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
tests/shared/          the five files shared with core-kit, against a core-kit clone
tests/compare-bases/   make compare-bases: two builds compared, the skips, a compile in two images
tests/push/            tcz-push and make push, with local repositories as the hosts
tests/publish/         tcz-glab-release and make publish, with a throwaway key and a stand-in glab
tests/symbols/         tcz-normalize --keep-symbols and tcz-symbols: the copies, the checks, the archive
tests/settings/        what tcz.mk makes of a package's settings: the old mirror names, TCZ_CPU, TC_REFERENCE, RELEASE_TESTS
examples/hello/        the smallest package, with a meta extension; "make check" builds it
docs/
  how-a-tcz-is-made.md     extensions, tce-load and the rules, explained
  writing-a-package.md     a new package, step by step
  tiny-core-files.md       the Tiny Core a package is for: mirrors, other kernels
  decisions.md             why the kit works this way, and the costs
  official-extensions.md   gaps found in Tiny Core's own extensions
  rehearsing-a-release.md  make release and make publish, with stand-ins for GitLab and the key
config.mk              where "make push" sends the kit
Makefile               the kit's own checks (make check)
changelog.txt          the kit's releases, one line each, ending with the version
CLAUDE.md              conventions for working on this repository
```

## How to check

At any time, the kit can be checked using `make check`. While in the repo:

```sh
make check 2>&1 | tee ../check.log
grep -c '^ok' ../check.log; grep -n 'FAIL\|Error' ../check.log | head
```

The last time, 490 ok lines printed with no failure nor errors.

## Shared with core-kit

`bin/tcz-changelog`, `bin/tcz-fetch`, `bin/tcz-git`,
`bin/tcz-scan-sse` and `lib/common.sh` are shared with
[core-kit](https://gitlab.com/linichotmailca/core-kit), which builds
Tiny Core's `core.gz` from pieces. They are core-kit's copies, byte for
byte: a fix is made in core-kit first, then copied here
(docs/decisions.md, 34). They keep tcz-kit's names, and their comments
name neither kit's sections.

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

The kit's scripts aren't part of the extensions it makes: each
extension is under the licence of the program it holds, which its
`.info`'s `Copying-policy` names.
