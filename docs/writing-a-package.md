<!--
SPDX-License-Identifier: GPL-2.0-or-later
SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>
-->

# Writing a package

How to make a new extension with the kit, step by step. The example
is [examples/hello](../examples/hello).

## 1. A repository with the kit in it

Name the repository after the program, in lowercase: `foo-tcz`. Its
git bundle and its published repository have the same name. A variant's
or a split's repository is named after that extension instead (both
below): libgl-xlib-tcz makes `libGL-xlib.tcz`. Extensions keep Tiny
Core's case (`libGL`), and `NAME` in `config.mk` is the extension's
name (`NAME = libGL-xlib`).

An extension is one of five kinds, and its name says which:

- **A new program's**, when Tiny Core's mirror has nothing for it
  (look in the mirror's `info.lst`): the program's name, `foo.tcz`.
- **A replacement**: a rebuild of an official extension, which keeps
  its name, `foo.tcz`, and takes its place.
- **A variant**: built from upstream to sit beside an official
  extension, replacing nothing. The official name plus a suffix:
  `foo-xlib.tcz`.
- **A split**: some of an official extension's files, unchanged, in a
  smaller extension of their own. The official name plus a suffix.
- **A versioned extension**, Debian's way: for shared libraries whose
  soname changes with each release. The program's name plus the
  version: `foo-36.2.tcz`, with `foo-36.2-bin.tcz` and `foo-36.2-dev.tcz`
  (see below).

**A versioned extension** is for a library whose soname carries the
release: when an extension's shared libraries have a version in their
soname that changes from one release to the next, the extension's name
carries that version too: `protobuf-36.2.tcz` (`libprotobuf.so.36.2.0`;
Tiny Core's own `protobuf.tcz` is 3.5.1, `libprotobuf.so.15`, which a
drop-in 36.2 would break: `protobuf-c.tcz`'s `protoc-gen-c` wants
`.so.15`). Debian does the same with `libprotobuf32`.

- **`-bin` and `-dev` carry the version too, before the suffix:**
  `protobuf-36.2-bin.tcz` (the programs, `protoc`) and
  `protobuf-36.2-dev.tcz` (headers, `.so` links, pkg-config files). `-bin` is
  the kit's suffix for an extension's programs, which Tiny Core has no
  name for; `-doc`, `-dev` and `-locale` are Tiny Core's.
- **The libraries of two versions load side by side**: their files'
  names differ. Their `-bin` and `-dev` don't: both install
  `/usr/local/bin/protoc` and the same headers, so **load one**. Tiny
  Core can't say "not with" in a `.dep`, and the first extension loaded
  keeps the path, so each `-bin` and `-dev` says it in its `.info`. Tiny Core's own
  `protobuf.tcz` holds `protoc` and the libraries too: load it or
  the `-bin`, not both.
- **Which version: the release**, as people say it and as the
  sources archive names it (`poppler-26.04`, `protobuf-36.2`), not the
  soname's number (`libpoppler.so.159`): that one is only the library's.
  As many parts of the release as the soname follows.
- **Only the libraries whose soname changes are separate.** Poppler's
  `libpoppler.so.159` changes with every release, but `libpoppler-glib.so.8`
  doesn't: two poppler versions' `-glib` libraries have the same name and
  share a path, like the `-bin` and `-dev`, so **load one version** of
  them too, and Tiny Core's own `poppler07` (also `.so.8` for glib)
  with them. Two versions side by side is only true of the libraries
  named by their release; the `.info` says which, and says to load
  one of the official extension and this one.
- **The `.so` links go in `-dev`**, as in Debian
  (`libpoppler.so -> libpoppler.so.159`): the library extension has
  only the real files and the soname links. Tiny Core's `poppler07` has
  them in its main extension, so a replacement is laid out differently
  from Tiny Core's, and a program built against `-dev` needs `-dev`
  only to build.
- **An extension that depends on it names the exact version in its
  `.dep`** (`protobuf-36.2.tcz`), and moves to a newer one by being
  rebuilt. Nothing moves by itself, because the next release isn't a
  drop-in.
- A new release is a new extension beside the old one, which stays
  valid for what was built against it. The author deletes the ones
  nobody wants.
- It doesn't apply when the soname doesn't change from release to
  release (`libfoo.so.1`): that's a replacement or a variant, with
  the plain name. And a program with no shared library (a statically linked
  `protoc`) has no soname to carry: it isn't a versioned extension.

Don't confuse it with `VERSIONED_NAMES`, which adds `foo-1.2.3.tcz` as
another name for the same file as `foo.tcz`: same bytes, same paths,
for whoever needs to pin a version. A versioned extension has no
unversioned twin. Don't use both for one name. (decisions.md, 8.)

Parts split off any of them take Tiny Core's suffixes: `foo-doc.tcz`,
`foo-dev.tcz`, `foo-locale.tcz`. Don't use those three, nor `-bin`, as a variant's
or a split's own suffix.

Any of them can also be a **meta extension**: one that installs
nothing and only brings others, through its `.dep`
([how a .tcz is made](how-a-tcz-is-made.md), section 7). Tiny Core's
`compiletc` and `Xorg-7.7` are. A replacement can be one: a
**replacement made of parts** (below).

**Choosing.** Replace when the official file set can be built and
only the build changes: CPU flags, a patch, files left out that no
dependent uses. Official dependents keep working and nothing else
changes. Make a variant when:

- a drop-in can't be built;
- a drop-in would keep the problem you're fixing;
- a drop-in would change programs you aren't fixing (`Xvfb` and Xorg's
  GLX module load `libGL.so.1` themselves).

For programs that draw on an X server, aim for Xvesa, Tiny Core's
default X server and the lightest one, before a drop-in: if the
official extension needs something Xvesa lacks, a drop-in carries that
need along, and a variant that works on Xvesa is worth more
(decisions.md, 7). Split when an official extension works as it is
but holds far more than your package needs, and only where the size
matters (decisions.md, 7). Before building, check:

1. The official files: the file list, and each library's soname and
   `NEEDED` (`unsquashfs -l foo.tcz`, `readelf -d`).
2. What it needs at run time from outside itself: X server extensions
   (Xvesa has BIG-REQUESTS, DAMAGE, MIT-SHM, RANDR, RENDER, SHAPE,
   SYNC, XFIXES and XTEST, with no GLX and no XKEYBOARD), devices
   (`/dev/dri`), kernel modules.
3. Who loads it: every `.dep` that names it, and every binary whose
   `NEEDED` lists its libraries, X servers included.
4. Upstream build options that exclude each other. In Mesa,
   `-Dglx=xlib` rules out EGL and every DRI driver.

For Mesa these checks took minutes and settled the question, for less
than one build costs. [official-extensions.md](official-extensions.md)
lists what they've turned up so far.

**A replacement** takes the official one's place: official extensions
whose `.dep` names `foo.tcz` load yours instead. So it has to be a
drop-in: install what the official one installs, or at least
everything its dependents use, with the same library names (sonames).
Test it with an official extension that depends on it (section 5).
When Tiny Core updates its `foo.tcz`, rebuild yours too, or official
extensions built against the new one may not work with yours. Start
from Tiny Core's own build script when the mirror keeps one, in
`tcz/src/` next to the extensions: 16.x has `src/SDL2/compile_sdl2`
(17.x has no `src/SDL2/`, so look in the series before). sdl2-tcz is
that script plus `--disable-assembly`.

A replacement doesn't go on Tiny Core's mirror, where its name belongs
to another file. It's published on your own mirror, which says it's
unofficial, and its `.info` says what it replaces and what changed
(section 4). Copied to a machine that loads extensions from Tiny Core's
mirror, it would be swapped back for the official one by `tce-update`,
which compares each extension's md5 with the mirror's.

**A variant** sits beside the official extension and replaces nothing.
Tiny Core's `libGL.tcz` is Mesa's DRI libGL, which needs the X server's
GLX extension; Xvesa has none, so a drop-in rebuilt without SSE would
still draw nothing there. libgl-xlib-tcz's `libGL-xlib.tcz` is Mesa's
Xlib libGL instead, which needs no GLX from the server.

- Its suffix says what's different, in upstream's own words when they
  have some: `-xlib`, after Mesa's `-Dglx=xlib`. Check in `info.lst`
  that the name is free.
- Its files go in directories of their own (`/usr/local/lib/NAME/`,
  `/usr/local/share/doc/NAME/`), so loading it next to the official
  extension overwrites nothing. Its libraries keep upstream's sonames
  (`libGL.so.1`): that's what programs ask for.
- A package built for it lists it in its `.dep` instead of the
  official extension, and finds the library through its RUNPATH:
  `-Wl,--enable-new-dtags,-rpath,/usr/local/lib/libGL-xlib`. RUNPATH
  only covers the program's own `NEEDED` entries, so the program has to
  link the library itself: ultimatestunts links `libGL.so.1` rather
  than leave it to SDL, which would `dlopen` it and never look in the
  program's RUNPATH.
- To build a package against it, use the official `-dev` extension
  when the soname and the functions are the same: ultimate-stunts-tcz
  compiles against 17.x's `libGL-dev`, whose `libGL.so` points at the
  official libGL, and runs with libGL-xlib through its RUNPATH.
  Otherwise the variant needs a `-dev` of its own.
- Any other program uses it through the variant's wrapper,
  `NAME-run PROGRAM`, which puts its directory first in
  `LD_LIBRARY_PATH`.
- Programs only the test uses go in the test, not in the extension: a
  diagnostic named after the extension in `/usr/local/bin` confuses
  people.
- Test it two ways: with the package that depends on it, and with an
  official program run through the wrapper (`libGL-xlib-run
  glxgears`), checking with `ldd` that the library came from the
  variant's directory. The official program can bring a big tree:
  `mesa-demos`, for `glxinfo` and `glxgears`, brings Xorg-7.7-3d, all
  of 17.x's Mesa and LLVM, 72 extensions and about 70 MB, and adds
  about 5 minutes to each QEMU test. It still fits in the test's 96 MB,
  since mounted extensions cost little RAM. It's a cost of the test
  only, and loading the official extension too shows that the two load
  side by side. Check what such a program prints, not only its exit
  status: `glxinfo` exits with 0 when it finds no GLX visual.
- Its name is its own, so `tce-update` leaves it alone. It's published
  on your mirror like the rest, and since it replaces nothing, it could
  also be offered to Tiny Core.

**A split** takes some of an official extension's files, byte for
byte, into a smaller extension: when your package needs one library or
one program from an extension that ships many, and the rest costs what
matters on the target. Mounted from disk, an extension's bytes cost
disk and download; its files cost RAM, about a kilobyte each for the
symlinks in `/` (decisions.md, 12), which matters for an extension of
thousands of small files. Everything costs RAM when extensions are
copied into it (`copy2fs`) or kept on a RAM disk.

- Download the official `.tcz` with `tcz-fetch`, pinned by its sha256,
  unpack it in `stage`, and copy what you need:

  ```make
  FOO_TCZ_SHA256 = ...

  # tcz_fetch (tcz.mk): from each of Tiny Core's mirrors in turn,
  # until one gives the pinned bytes.
  $(CACHE_DIR)/foo.tcz:
  	$(call tcz_fetch,foo.tcz,$@,$(FOO_TCZ_SHA256))

  stage: $(CACHE_DIR)/foo.tcz
  	rm -rf $(STAGE_DIR) $(BUILD_DIR)/official
  	unsquashfs -q -d $(BUILD_DIR)/official $<
  	mkdir -p $(STAGE_DIR)/foo-part/usr/local/lib
  	cp -a $(BUILD_DIR)/official/usr/local/lib/libpart.so* \
  	  $(STAGE_DIR)/foo-part/usr/local/lib/
  ```

  When Tiny Core updates `foo.tcz`, the sha256 no longer matches and
  the build stops: take the new one.
- Its files keep their official paths: they're the official ones, so
  loading both extensions changes nothing. Bring the license files
  along, into `/usr/local/share/doc/NAME/`, where `tcz-check` looks.
- Its `.dep` lists what its own files need (`readelf -d`, `NEEDED`),
  which can be less than the official `.dep`. Look out for what
  `NEEDED` doesn't show: modules loaded with `dlopen`, data files.
- Like a variant, its name is its own and it replaces nothing.

**A replacement made of parts** replaces an official extension that's
one big file with a meta extension under the official name, `foo.tcz`,
whose `.dep` brings smaller extensions, one per function: someone who
needs only one function loads only that part, and whoever names
`foo.tcz` (a person, an official extension's `.dep`) still gets all of
it. rust-tcz was the first: its `rust.tcz` (rust-i486 1.100.1)
brings `rustc.tcz`, `cargo.tcz`, `rustfmt.tcz` and `clippy.tcz`, which
together install what Tiny Core 17.x's `rust.tcz` 1.89.0 does (its
first version, before rustfmt had a part, didn't: the drop-in rule
below).

- The parts are new extensions: name each one like a new program's,
  after the program it holds (`rustc`, `cargo`), or, for one that
  holds no program, upstream's own name for that part (Rust's
  `rust-std` component). Check each name in `info.lst`. Documentation
  still goes in `foo-doc.tcz`.
- Together, the parts must be a drop-in: install what the official
  extension installs, or at least what its dependents use. Say what's
  missing in the meta extension's `.info`.
- Each part's `.dep` must be complete on its own, the other parts it
  needs included, since people load parts alone. The meta extension
  loads them all, so the main test can't see a missing line: test each
  part alone too (`TEST_ALONE`, section 5).
- The meta extension's `.dep` lists every part, even one that another
  part brings: it's the list of what the replacement is. Not `-doc`:
  Tiny Core's extensions never bring their own documentation.
- Files a program finds relative to its own location stay in its
  extension. tce-load links each file from the extension's own loop
  mount (how a .tcz is made, section 2), so the program's real path,
  and `$ORIGIN` in its RUNPATH, are in `/tmp/tcloop/NAME/`, and that's
  where it looks. rust-tcz's first version split Rust's standard
  library into a `rust-std.tcz`; rustc takes its sysroot from the real
  path of `librustc_driver`, `/tmp/tcloop/rustc/usr/local`, and said
  "can't find crate for `std`". The library is in `rustc.tcz` now. A
  library found through `ld.so.cache` is fine apart: the loader takes
  the link in `/usr/local/lib`.
- Split along functions, not sizes. A part that's useless without
  another one isn't a function; and look at what makes the size first:
  when one file is most of it (Rust's `librustc_driver`), splitting
  the rest saves little.

What the kit checks by default is what Tiny Core asks of an x86
extension: an i486 (its wiki says `-march=i486`, and a higher `-march`
isn't OK). The QEMU test runs on QEMU's `486`, and `tcz-scan-sse`
flags what an i486 lacks: the Pentium's `cmpxchg8b`, `cpuid` and
`rdtsc`, the Pentium Pro's `cmov` and `fucomi` and the long `nopw`
compilers pad with, MMX, and SSE. `--cpu i586` (an original Pentium)
and `--cpu pentium2` (the ThinkPad 560Z's CPU) are lower bars, for a
package that can't meet the first. Say it once, in `config.mk`:
`TCZ_CPU = pentium2` sets both the QEMU test's CPU (`QEMU_CPU`,
QEMU's `pentium2`) and `$(TCZ_SCAN_SSE)`, `tcz-scan-sse --cpu
pentium2`, for the package's scan line. The scan level and the QEMU CPU are separate settings
under it: a package that sets only one of them (`--cpu i586` on its
scan line, no `QEMU_CPU`) is scanned at one level and tested on
another. Go (stock) can't: `fucomi` in
`math.Hypot` even with `GO386=softfloat`, and, as gh-tcz's scan shows, the
runtime's MMX check and the atomics, so gh-tcz and glab-tcz can't pass the
i486 or the i586 level: they run on a Pentium II and newer, as tested,
and stay documented exceptions (decisions.md, 14). chawan-tcz,
compiled by Tiny Core's gcc with no CPU flags at all (section 3),
passes. No name says which CPU: the package's README and `.info` do.

```sh
mkdir foo-tcz && cd foo-tcz
git init
git submodule add https://gitlab.com/linichotmailca/tcz-kit.git kit
printf 'build/\ncache/\nrelease/\n' > .gitignore
mkdir LICENSES                   # the licence of the package's own scripts:
cp kit/LICENSES/GPL-2.0-or-later.txt LICENSES/   # the kit's, or another
cp kit/LICENSE .                 # (reuse download NAME writes its text)
```

<!-- REUSE-IgnoreStart -->
The package's own files say their licence the kit's way (its README,
"Licence"): `# SPDX-License-Identifier: GPL-2.0-or-later` and `#
SPDX-FileCopyrightText: YEAR NAME <EMAIL>` at the top of each script,
Makefile and `config.mk`, after a shebang; a `REUSE.toml` covers what
can't carry a comment (`.gitignore`, `info/`). With `LICENSES/` there,
`make lint` runs `reuse lint`; without it, lint says it skipped it.
Outside git (the release's sources archive, unpacked) it skips it
too, saying so: there REUSE can't tell the package's files from
`kit/` and `cache/`.

Three things the packages met moving to REUSE:

- **A patch to another project** stays under that project's licence:
  it holds that project's lines around the package's change. Say so
  in `REUSE.toml`, one annotation per project, with the licence that
  project has at the pinned version, and its text in `LICENSES/`
  (`reuse download NAME`). gurk-tcz's, for ring:

  ```toml
  [[annotations]]
  path = "patches/ring/**"
  precedence = "override"
  SPDX-FileCopyrightText = ["2026 linic <linic@hotmail.ca>", "Brian Smith and the ring contributors"]
  SPDX-License-Identifier = "Apache-2.0 AND ISC"
  ```

  `precedence = "override"` because a diff can quote a line of the
  project's own that reads like a REUSE tag.
- **A header in a file that ships** (a startup script, a `.desktop`
  file, a map a test compares byte for byte) changes the extension's
  md5 under the same version: update the README's md5s and the test's
  expected files with it, or leave the file as it is and cover it in
  `REUSE.toml` instead. A header in a library's source moves the line
  numbers a program built with it keeps (Rust's panic locations), so
  the program's bytes change too (udp-peers-tcz, from p2pcom).
- **A header in a compile input** (`tools/compile.sh`) makes Docker
  compile again: expect the time, and compare the md5s, which should
  stay the same.
<!-- REUSE-IgnoreEnd -->

While the kit isn't published, add it from your local copy, then
give `.gitmodules` the URL it will have:

```sh
git -c protocol.file.allow=always submodule add /path/to/tcz-kit kit
git config -f .gitmodules submodule.kit.url https://gitlab.com/linichotmailca/tcz-kit.git
git add .gitmodules
```

The README's "Without a server" says how a clone of the package then
finds the kit.

`build/`, `cache/` and `release/` are what the kit generates and
downloads.

## 2. config.mk: what changes with each release

Say foo publishes a statically linked 32-bit build with each release,
like protobuf does for protoc:

```make
FOO_VERSION = 1.2.3
FOO_URL = https://example.org/releases/foo-$(FOO_VERSION)-linux-386.tar.gz
# Step 6 prints the real one.
FOO_SHA256 = 0

NAME = foo
VERSION = $(FOO_VERSION)
# Two extensions: the man page goes in foo-doc.tcz.
EXTENSIONS = foo foo-doc
# Your shell scripts, for make lint, which make check runs: every
# one, the test and tools/ included (shellcheck -x -s sh).
LINT_FILES = test/run.sh
```

(Comments go on their own line: in make, a comment after a value
leaves the spaces before the `#` in the value.)

Keep every version and hash here and nowhere else, so a new release
touches one file (plus the change log).

When upstream publishes no hash for its archive, take one you can
check: a distribution's signed source package. Debian's `.dsc` names
the sha256 of the `.orig.tar.gz` it signs, and snapshot.debian.org
keeps every version (crispy-doom-tcz's source comes that way). More
URLs of the same file go after the hash, and `tcz-fetch` tries them in
order until one gives the pinned bytes:

```make
FOO_MIRRORS = https://deb.debian.org/debian/pool/main/f/foo/foo_$(FOO_VERSION).orig.tar.gz

$(FOO_TAR):
	$(TCZ_KIT)/bin/tcz-fetch $(FOO_URL) $@ $(FOO_SHA256) $(FOO_MIRRORS)
```

List only URLs you've seen serve those bytes: two archives of one tag
can differ (GitHub's archive of a tag and its API tarball, whose top
directory is `owner-repo-COMMIT`, are different files).

## 3. Makefile: download, build, lay out

```make
include config.mk

KIT ?= kit
ifeq ($(wildcard $(KIT)/tcz.mk),)
$(error $(KIT)/tcz.mk is missing. Fetch the kit: git submodule update --init)
endif
include $(KIT)/tcz.mk

FOO_TAR = $(CACHE_DIR)/foo-$(FOO_VERSION).tar.gz
FOO_DIR = $(BUILD_DIR)/foo-$(FOO_VERSION)

fetch: $(FOO_TAR)
$(FOO_TAR):
	$(TCZ_KIT)/bin/tcz-fetch $(FOO_URL) $@ $(FOO_SHA256)

stage: $(FOO_TAR)
	rm -rf $(FOO_DIR) $(STAGE_DIR)
	mkdir -p $(FOO_DIR)
	tar -xzf $(FOO_TAR) -C $(FOO_DIR) --strip-components=1
	install -D -m 755 $(FOO_DIR)/foo $(STAGE_DIR)/foo/usr/local/bin/foo
	install -D -m 644 $(FOO_DIR)/LICENSE $(STAGE_DIR)/foo/usr/local/share/doc/foo/LICENSE
	install -D -m 644 $(FOO_DIR)/foo.1 $(STAGE_DIR)/foo-doc/usr/local/share/man/man1/foo.1
	install -D -m 644 $(FOO_DIR)/LICENSE $(STAGE_DIR)/foo-doc/usr/local/share/doc/foo/LICENSE
```

The contract is the `stage` target: when it's done,
`$(STAGE_DIR)/<extension>/` holds each extension's files, laid out
like `/`. Modes, owners and stripping don't matter yet; the kit fixes
them. `TCZ_KIT` (set by `tcz.mk`) is the kit's directory.

When there's no usable binary to repackage, `stage` depends on a
compile step instead, and where to compile is the package's choice:

- **Cross-compiling on the build machine**, when the toolchain can
  target 32-bit x86 and the result doesn't depend on the build
  machine's libraries. Go does this well (`GOARCH=386`, static by
  default without cgo): gh-tcz's `tools/compile.sh`. The build
  machine's gcc with `-m32` (13.3 on Ubuntu 24.04) defaults to
  `-march=i686`: no SSE, but `cmov`, which a 486 and an original
  Pentium lack, so cross-compiled C needs `-march=i486` there (and
  `-latomic` if it uses 64-bit atomics). Make the
  compile step a file target (`$(BUILD_DIR)/foo/bin/foo: inputs...`)
  so it only runs again when an input changes.
- **Inside Tiny Core**, when the program links against Tiny Core's own
  libraries: in Docker with a 32-bit Tiny Core image, `TC_IMAGE`
  (the kit's `lib/images.mk` pins it by digest). Write a Dockerfile
  that takes it as a build argument, whose stages compile the program
  and whose last stage, named `export`, holds only the results (`FROM
  scratch AS export`, then `COPY --from=...`); `tcz-docker-export`
  builds it, passing `TC_IMAGE`, and writes those files to a
  directory, owned by you:

  ```dockerfile
  # check=skip=InvalidDefaultArgInFrom
  # The 32-bit Tiny Core image to compile in: tcz.mk's TC_IMAGE, by digest.
  ARG TC_IMAGE
  FROM ${TC_IMAGE} AS compile
  RUN tce-load -wi compiletc
  ...
  FROM scratch AS export
  COPY --from=compile /home/tc/out/ /
  ```

  (The first line is a parser directive, so it stays first: `ARG
  TC_IMAGE` has no default, to keep the pin in one place, and BuildKit
  would warn about that.)

  ```make
  $(BUILD_DIR)/compile/bin/foo: $(FOO_TAR) Dockerfile .dockerignore tools/compile.sh
  	$(TCZ_KIT)/bin/tcz-docker-export $(BUILD_DIR)/compile . \
  	  FOO_VERSION=$(FOO_VERSION) JOBS=$(JOBS)
  ```

  Write the compile's results under `$(BUILD_DIR)`, as here: `make
  compare-bases`, which `make release` runs, compiles the package
  again in `TC_IMAGE_CHECK` with `BUILD_DIR=build/check` and compares
  the two builds' `.tcz` files (decisions.md, 13). A Dockerfile with
  another `FROM` (rust-i486's image) is skipped, with a line, and so
  is a package that compiles with `docker run` instead of a
  Dockerfile: git-tcz moved to a Dockerfile to be compared.

  protoc-tcz compiles this way, with a `.dockerignore` that lets in
  only what the Dockerfile copies. Docker isn't among the tools
  `make host-setup` installs (see `tcz-host-setup`). The kit's
  packaging scripts are busybox-compatible, so they could run in
  there too.

  The same goes for inputs the Makefile writes under `$(BUILD_DIR)`
  (a source exported from git, the `-dev` extensions `tcz-get-deps`
  copied): a Dockerfile that names `build/foo-1.2/src` itself would
  compile the first build's copy the second time too. Pass their
  paths as build arguments, relative to the context; BuildKit expands
  an `ARG` in `COPY` and in `RUN --mount` (Docker 29.10), and a
  `.dockerignore` allowlist lets both builds' copies in with
  `build/**/` (`**` matches no directory as well):

  ```dockerfile
  ARG DEPS_DIR
  RUN --network=none --mount=type=bind,source=${DEPS_DIR},target=/tmp/deps ...
  ARG SRC_DIR
  COPY ${SRC_DIR} /home/tc/src
  ```

  ```make
  	$(TCZ_KIT)/bin/tcz-docker-export $(BUILD_DIR)/compile . \
  	  DEPS_DIR=$(BUILD_DIR)/build-deps SRC_DIR=$(FOO_DIR)/src
  ```

  ```
  # .dockerignore
  *
  !build/**/build-deps
  !build/**/foo-*/src
  ```

  poppler-tcz and xournalpp-tcz do this. Inputs in `cache/` (the
  sources, `IMAGE_TCZ`) are the same for both builds and need
  nothing.

  A program installed as hard links (git's ~150 builtins are links to
  `git`) keeps them if the export stage writes one tar archive, made
  in the image, rather than the tree: whatever BuildKit's local
  exporter does with links, the archive has them, and squashfs then
  stores the file once. git-tcz does this.

- **A Rust program published as a crate**, inside Tiny Core as above,
  the way ripgrep-tcz does it (decisions.md, 16). Take the source from
  crates.io rather than a tag archive, and pin the crate's sha256 in
  `config.mk`: it's the `cksum` crates.io's index publishes for that
  version, so anyone can check it. A crate with a program in it ships
  its `Cargo.lock`, which pins every other crate by sha256, so that
  one hash pins the whole source. `tcz-crates` does the rest. On the
  build machine, `fetch` downloads each crate the lock file lists from
  `CRATES_URL`, checked:

  ```make
  $(BUILD_DIR)/Cargo.lock: $(FOO_CRATE)
  	mkdir -p $(BUILD_DIR)
  	tar -xzOf $(FOO_CRATE) foo-$(FOO_VERSION)/Cargo.lock > $@

  CRATES_DIR = $(CACHE_DIR)/crates-$(FOO_VERSION)
  crates: $(BUILD_DIR)/Cargo.lock
  	$(TCZ_KIT)/bin/tcz-crates fetch $< $(CRATES_URL) $(CRATES_DIR)
  ```

  One crates directory per version: a new version's `Cargo.lock`
  lists other crates, and the sources archive takes the whole
  directory (`SOURCE_FILES`, "A new release"). With one shared
  directory, ripgrep-tcz's 16.0.0 archive would have carried 37
  crates, 5.2 MB, that only 15.2.0 used.

  The Dockerfile copies the crates in, with `kit/bin/tcz-crates` and
  `kit/lib/common.sh` (the script looks for it one directory up).
  Docker copies from the package's `kit/` only, so `make KIT=...`
  doesn't reach the image: to try a changed `tcz-crates vendor`
  there, change it in `kit/` (`tcz-docker-export` says so when the
  two differ). In
  the image, `vendor` checks the crates again, unpacks them into a
  directory cargo reads instead of crates.io, and writes cargo's
  settings; then cargo compiles, offline:

  ```sh
  export CARGO_HOME=/home/tc/build/cargo-home
  /home/tc/kit/bin/tcz-crates vendor src/Cargo.lock /home/tc/inputs/crates \
    /home/tc/build/vendor "$CARGO_HOME"
  cargo build --manifest-path src/Cargo.toml --offline --locked ...
  ```

  The build machine needs no Rust and the compile needs no network.
  Keep the vendor directory at the same path on every build: cargo
  writes the crates' paths into the program. ripgrep-tcz has the whole
  thing. For an i486, the compiler is rust-i486's (its rustc targets
  `i486-unknown-linux-gnu`, which upstream Rust doesn't have: the target
  has no 64-bit atomics, so a crate that needs `AtomicU64` doesn't
  compile without a fallback). Since 1.99.1 it publishes each version as
  a Docker image, on Tiny Core, like rust-i586: `linichotmailca/rust-i486:1.99.1`.
  rust-i586 (`i586-unknown-linux-gnu`, an original Pentium, by default;
  `linichotmailca/rust-i586`, pinned by its digest too) gives programs that pass
  `--cpu i586` but may hold `cmpxchg8b`: rust-i486 found 6 in a small
  threaded test program.
  Compile in it directly (`FROM` that image, pinned by its digest in
  `config.mk`) rather than installing the toolchain archive from its
  GitHub release, 243 MB for rust-i586's. ripgrep-tcz checked that the image's
  `rustc`, `cargo` and `librustc_driver` are byte for byte the
  release archive's. A republished image has a new digest:
  `config.mk` changes with it.

  rust-i486's image sets what three crates need on a target with no
  64-bit atomics in `/.cargo/config.toml`, which cargo reads for every
  project below `/`, next to the `config.toml` `tcz-crates vendor`
  writes in `CARGO_HOME`: `--cfg portable_atomic_no_asm` (portable-atomic
  imports `AtomicU64` unconditionally), and `blake3_sse2_rust`,
  `blake3_sse41_rust` and `blake3_avx2_rust` (blake3's build script
  only knows `i386`, `i586` and `i686` by name). heapless 0.8 can't be
  fixed with a cfg: a program that depends on it needs heapless 0.9, or
  a patch (gurk-tcz patched heapless 0.7.17's pool, which packs a
  pointer and a tag in an `AtomicU64` on x86, behind
  `target_has_atomic = "64"`; 0.8 might take the same patch, not
  tried). Two more crates, found by gurk-tcz: radium 0.7.0 (under
  bitvec) doesn't compile, its build script decides from a list of
  target names and assumes everything for one it doesn't know (a patch
  that reads `CARGO_CFG_TARGET_HAS_ATOMIC` fixes it), and cmov 0.5.4
  (under ctutils, for aes-gcm and digest) compiles but writes `cmov`
  in inline assembly on any x86: SIGILL on an i486 or a Pentium. The
  scan flags it. A
  `RUSTFLAGS` set in the Dockerfile or `compile.sh` replaces those
  rustflags, so don't set one (or put the cfgs in it). A project's own
  `[build] rustflags`, in its `.cargo/config.toml`, are dropped without
  a word: cargo takes `target.<triple>.rustflags` over
  `build.rustflags`, and joins only rustflags of the same table across
  files. Put them under `[target.i486-unknown-linux-gnu]` instead,
  where they join the image's (measured with rust-i486 1.99.1). And
  cargo looks for `.cargo/config.toml` from the directory it runs in
  (that directory, then each one above it), not from the one
  `--manifest-path` names: `cargo build --manifest-path src/Cargo.toml`
  run from the package's top doesn't read `src/.cargo/config.toml`,
  and says nothing. rust-tcz's registry test lost its source
  replacement that way, and cargo went to crates.io (cargo 1.100.1).
  Put the file where cargo runs (or in `CARGO_HOME`), or `cd` into the
  project first. Before
  the first build, look at the lock file for what the README names:
  `grep -E '^name = "(portable-atomic|blake3|heapless|radium|cmov)"' Cargo.lock`; and
  for a crate that uses `AtomicU64` or `AtomicI64` without a
  `target_has_atomic = "64"` gate (`grep -rn` in the vendor directory).
  The image also has `check-i486 FILE...`, rust-i486's grep for the
  instructions a 486 lacks: a second opinion beside `tcz-scan-sse`.

  Four things gurk-tcz learned compiling a large Rust program this way:

  - **Git dependencies.** `tcz-crates list` stops on a package whose
    source is a git repository. `tcz-git list CARGO_LOCK` names each
    one with its commit (the lock file pins it), `tcz-git fetch URL
    COMMIT REPO` fetches that commit alone (a few MB, not the
    history), and `tcz-git archive REPO COMMIT NAME TAR` gives the
    image its files as a tar, so the image needs neither git nor the
    network. What stays the package's: a `[patch."URL"]` table in the
    program's `Cargo.toml`, with a path for each package the lock file
    takes from that repository, and the lock file cargo then writes,
    which names no git source, so `tcz-crates` reads it as is
    (decisions.md, 17).
  - **No lint cap on a patched crate.** Cargo caps the lints of crates
    from crates.io and from git, not of a path dependency, and a crate
    patched through `[patch.crates-io] NAME = { path = ... }`, or a git
    one taken as a path, is one. A `#![deny(warnings)]` in it stops the
    build on any warning a newer rustc adds: heapless 0.7.17's did, on
    1.99.1's `unexpected_cfgs` and `dead_code`. The patch removes the
    `deny`. (Untested: `--cap-lints warn` in the target's rustflags
    would do it for every crate, the program's own included.)
  - **`RUN --network=none`.** `tcz-crates vendor` tells cargo to stay
    offline, but a build script can still open a connection. With
    `RUN --network=none` on the compile step, offline is a fact. It
    worked with Docker 29.9.3's own Dockerfile frontend (no `# syntax=`
    line).
  - **`FROM` a build argument.** To keep the compiler's pin in
    `config.mk` only, the Dockerfile has `ARG RUST_IMAGE` with no
    default, then `FROM ${RUST_IMAGE}`, and the Makefile passes it.
    Docker warns about that (InvalidDefaultArgInFrom) unless the
    Dockerfile's first line is `# check=skip=InvalidDefaultArgInFrom`.

- **A Rust program whose source is the package's own**, in its
  repository (1991-tcz's `game/`, modemsim-tcz), with no crates or
  only path dependencies (a submodule's, like 1991's udp-peers): the
  same image, with less. Nothing to download, so `SOURCE_FILES` is
  empty and the sources archive holds the program because it's in the
  repository. The Dockerfile starts `FROM ${RUST_IMAGE}` (above) and
  copies the program's directories in; a `.dockerignore` that is an
  allowlist (`*`, then `!game/`, `!tools/compile.sh`, and `game/target/`
  back out) keeps Docker's context to them, so a local `cargo build`
  doesn't send its `target/` to Docker. `compile.sh` runs `cargo build
  --offline --locked` under `RUN --network=none`. The compile rule
  depends on every file of the program, not on a download:

  ```make
  GAME_SOURCES = $(shell find game -type f -not -path '*/target/*' | LC_ALL=C sort)
  $(BUILD_DIR)/compile/bin/foo: $(GAME_SOURCES) Dockerfile .dockerignore tools/compile.sh config.mk
  	$(TCZ_KIT)/bin/tcz-docker-export $(BUILD_DIR)/compile . RUST_IMAGE=$(RUST_IMAGE)
  ```

  Keep the program's version in its `Cargo.toml` and `config.mk`'s
  `VERSION` the same: 1991-tcz's Makefile checks it before `stage`.

Either way, the compiler's target CPU decides where the program runs:
check with `tcz-scan-sse` and the QEMU test.

**C and C++ compiled inside Tiny Core need no CPU flags.** Tiny Core
17.1's gcc (15.2.0, what `tce-load -wi gcc` or `compiletc` brings) is
configured for `i486-pc-linux-gnu`. With no flags it compiles for a
486:

| Setting | Default |
|---|---|
| `-march` | `i486`: no MMX, no `cmov`, no SSE |
| `-mtune` | `i486` |
| `-mfpmath` | `387` (x87 floating point) |
| `-mmmx`, `-msse`, `-msse2` | disabled |

So what it compiles is what Tiny Core asks of an x86 extension, and
passes the i486 scan (and the i586 and Pentium II ones, a 486's
instructions being a subset of theirs): chawan-tcz sets no CPU flags.
Tiny Core's wiki suggests `CFLAGS="-march=i486 -mtune=i686 -Os -pipe"`
for x86: lower architectures are OK, higher ones aren't, and `-Os`
rather than `-O2` unless the program needs speed. A package built
from an upstream that defaults to `-O2` can add `-Os`; the kit
doesn't check it. To see what a gcc does by default:

```sh
gcc -Q --help=target | grep -E '^[[:space:]]+-(march|mtune|mfpmath|msse2)[=[:space:]]'
```

That holds unless the build adds flags of its own. Mesa 25's
`meson.options` has `sse2`, true
by default ("use msse2 flag for x86"), and its `meson.build` then adds
`-msse2 -mfpmath=sse` on 32-bit x86 unless it gets `-Dsse2=false`.
Before the first build, search the build files for CPU flags, and
turn off the options that add them:

```sh
grep -rnE 'msse|mfpmath|march|mavx' --include=meson.build \
  --include=meson.options --include=CMakeLists.txt --include=configure.ac .
```

`tcz-scan-sse` catches whatever is left, after the build.

One exception: 64-bit atomics. An i486 has no `cmpxchg8b`, so with no
flags gcc compiles each 64-bit atomic operation into a call to
libatomic (`__atomic_load_8`, `__atomic_fetch_add_8`), which is in
`gcc_libs.tcz`: one more dependency, and a function call for each
atomic, which takes a lock. If a library or program links
`libatomic.so.1` (`readelf -d`), or its link fails on `__atomic_*_8`,
add `-latomic` and `gcc_libs.tcz` to its `.dep`, and don't give it
`-march=i586`: a Pentium has `cmpxchg8b`, so gcc would write it
inline, but Tiny Core doesn't allow a higher `-march`, and the i486
scan flags it. A package that can't live with the lock (libgl-xlib-tcz
used `-march=i586`; the cost is Mesa's speed on a machine that has
a pentium2, which only that machine can measure) can scan with
`--cpu i586` and say so in its README.

What it costs is tuning (decisions.md, 14). GCC implements no
scheduling for the i486, and its i486 code often fills a byte register
and masks it with `and $0xff` where Pentium II tuning uses one
`movzx`; when the next instruction reads the whole register, a
Pentium II stalls (a partial register stall). To get the tuning back
without changing which CPUs the program runs on, add
`-mtune=pentium2`. The wiki's `-mtune=i686` also keeps the i486
instruction set, but GCC reads it as `generic`, tuning for current
CPUs, and the wiki itself says a higher `-mtune` isn't recommended:
use the wiki's string for an extension you'll send to Tiny Core,
`-mtune=pentium2` for the 560Z. And with link-time
optimization (`-flto`), gcc generates the code when it links, so CPU
flags go in `LDFLAGS` as well as `CFLAGS`.

**Official extensions the image can't load the usual way.**
`tce-load -wi` follows each extension's `.dep`, and in the image that
sometimes can't work: a `-dev` whose `.dep` names something the
mirror doesn't have (17.x's `sdl2_mixer-dev` names `opusfile-dev`),
or a tree that reaches `alsa-modules-KERNEL.tcz` (`alsa-dev` and
`pulseaudio-dev`, through `alsa.tcz`). `tce-load` replaces `KERNEL`
with `uname -r`, which in Docker is the build machine's kernel, not
Tiny Core's. (So is `uname -m`: `x86_64` in the 32-bit image, though
`config.guess` still answers `i686-pc-linux-gnu`, since it compiles a
test.) Load those without their `.dep`: list them in `IMAGE_TCZ`, pin
each, and make the compile step depend on them:

```make
IMAGE_TCZ = sdl2_mixer-dev alsa-dev                    # config.mk
IMAGE_TCZ_SHA256_sdl2_mixer-dev = ...
IMAGE_TCZ_SHA256_alsa-dev = ...

$(BUILD_DIR)/compile/bin/foo: $(IMAGE_TCZ_FILES) | image-tcz ...   # Makefile
```

`make image-tcz` downloads them into `cache/image-tcz/` (a missing
pin fails and prints the hash, as in section 6), and so does `make
fetch`: the kit adds `image-tcz` to it when `IMAGE_TCZ` isn't empty, so
a package's own `fetch` needn't. A pin is kept in
`cache/image-tcz-pins/`, rewritten only when it changes, so editing
`config.mk` elsewhere doesn't run the compile step again. A `.dep` that names
what the mirror doesn't have is Tiny Core's to fix: `make tc-report
REPORT_TCZ="sdl2_mixer-dev"` writes the draft (section 5). The Dockerfile copies
them in and loads each one alone; with no `.dep` next to it,
`tce-load -i` loads nothing else, so load what they need the usual way
first (`tce-load -wi libasound`):

```dockerfile
# .dockerignore: !cache/image-tcz/
COPY --chown=tc:staff cache/image-tcz/ /tmp/image-tcz/
RUN for tcz in /tmp/image-tcz/*.tcz; do \
      [ -e "$tcz" ] || continue; tce-load -i "$tcz" || exit 1; \
    done
```

When Tiny Core changes one, its pin stops the build: check the new
one, then pin it (decisions.md, 15).

That's inside the image only: the build machine's gcc has other
defaults (above). To stop early if a future Tiny Core's gcc turns SSE2
on by default, chawan-tcz's compile script checks before compiling
(`gcc -Q` separates its columns with tabs, hence `[[:space:]]`):

```sh
gcc -Q --help=target > "$HOME/gcc-target"
grep -qE '^[[:space:]]+-msse2[[:space:]]+\[disabled\]' "$HOME/gcc-target" || {
  echo "Tiny Core's gcc now turns SSE2 on by default: give it CPU flags (CFLAGS and LDFLAGS, e.g. -march=i486)." >&2
  exit 1
}
```

The scan in `make check` would catch it anyway, after the compile.

One trap: `build/` is inside your git repository. A source archive
usually has no `.git`, so a build tool that asks git for a version
walks up and finds *yours*: Go stamps the commit into the binary
(`-buildvcs`, on by default), and configure scripts that run
`git describe` get your tag. The result changes with every commit of
the packaging repository. gh-tcz needed `-buildvcs=false` for
this.

Another: the time zone. A tool that turns `SOURCE_DATE_EPOCH` into a
date in local time writes the day before, or another month, west of
UTC. The man page generators of glab (cobra's) and gh (a copy of
cobra's) do. Run such steps with `TZ=UTC`.

To catch both, build once in your working copy and once in a fresh
clone elsewhere, with `TZ=UTC`, and compare the `.md5.txt` files.

## 4. info/: what the extension says about itself

For each extension, `info/<extension>.tcz.info.in`:

```
Title:          @TITLE@
Description:    One line about foo
Version:        @VERSION@
Author:         The foo authors
Original-site:  https://example.org/foo
Copying-policy: GPL-2.0
Size:           @SIZE@
Extension_by:   you@example.org
Tags:           foo bar
Comments:       What someone needs to know before loading it: what's
                in it, what it needs, what it doesn't do.
                ----------
                Built using the method described here:
                  https://gitlab.com/you/foo-tcz
@CHANGELOG@
```

Align the values at column 16, like Tiny Core's own. The kit fills in
`@TITLE@`, `@VERSION@` and `@SIZE@`, and replaces the `@CHANGELOG@`
line with `info/changelog.txt`:

```
2026/12/05 First version, 1.2.3
```

one line per release, oldest first, date first, version last. The
newest date is the build's timestamp (`SOURCE_DATE_EPOCH`), and the
build stops if the last line doesn't end with `VERSION`.

If an extension needs others, list them in `info/<extension>.tcz.dep`,
one per line, nothing else on the line. Only list what it really
needs; the QEMU test's library check tells you if something is
missing.

A replacement for an official extension says so first in its
Comments: which official extension and version it replaces, and what's
different (built for CPUs without SSE, patches, files left out), so
someone who finds it in `tce/optional/` can tell.

`Extension_by` names who made what's in the extension, since that's
where reports go. Whether the official maker belongs there depends on
what the replacement is built from:

- From the official maker's work (their extension's files, patched or
  repacked, or their build script with your changes): keep the
  official extension's maker in `Extension_by` and add yourself after
  it.
- From somewhere else (upstream's source, built by you, or another
  build such as rust-i486's release): you alone. The official maker
  never saw these files, and a report sent to them would be about
  someone else's build. The Comments' first line, which names the
  official extension and version replaced, is the credit.

A replacement made of parts follows the same rule for each part and
its meta extension: rust-tcz's are built from rust-i486, not from Tiny
Core's rust.tcz, so its `Extension_by` is rust-tcz's author alone
(decisions.md, 7).

A variant says first which official extension it sits beside, that it
replaces nothing, and what's different:

```
Comments:       Sits beside libGL.tcz and replaces nothing.
                Mesa 25.2.5's Xlib libGL: OpenGL in software for
                any X server, Xvesa included, which needs no GLX
                from the server. No SSE. Softpipe only: no GPU
                drivers, no EGL, no GLES.
                Programs built for it find it in
                /usr/local/lib/libGL-xlib; others run with
                libGL-xlib-run PROGRAM.
```

`Extension_by` is you alone: a variant is built from upstream, not
from the official maker's extension. A split says which official
extension and version its files come from, unchanged, and that it
replaces nothing; its files are the official maker's build, so keep
them in `Extension_by` and add yourself.

## 5. test/run.sh: the package's test

It runs inside Tiny Core, as user `tc`, after the extensions and
their dependencies are loaded. Its exit status is the result. Busybox
ash, no bash; write under `/tmp` or `$HOME`, and what you'll want to
see afterwards (screenshots, a program's log) in `$TCZ_ARTIFACTS`,
which comes back to `build/qemu-artifacts/` after every run, failed
ones included. `TCZ_NAME`, `TCZ_VERSION` and `TCZ_EXTENSIONS` are set
too.

```sh
#!/bin/sh
set -u
[ "$(command -v foo)" = /usr/local/bin/foo ] || { echo "FAILED: not installed"; exit 1; }
foo --version | grep -q "$TCZ_VERSION" || { echo "FAILED: version"; exit 1; }
echo "ok: foo $TCZ_VERSION runs"
```

Test what a person would do with it, offline. gh-tcz's
`test/run.sh` shows more: one subshell per check, a TLS server on the
same machine, memory use. For memory, read `VmHWM` in
`/proc/PID/status` (gurk-tcz's does, every half second while the
program runs), not `time -v`: Tiny Core 17.1's busybox (1.36.1) reports
"Maximum resident set size" 4 times too big (for `dd bs=16M count=1`,
which fills a 16 MB buffer, 72944 kB in QEMU), apparently taking
`ru_maxrss`, which Linux gives in kilobytes, for a number of 4 KB pages.

When the test needs something the package doesn't, such as an X
server to start a graphical program on, or a tool to take
screenshots, list those extensions in `config.mk`:

```make
TEST_DEPS = Xvesa imlib2-bin
```

They're put on the test disk with their dependencies and loaded after
the package's own extensions, so a missing line in the package's
`.dep` still shows. Check that they list their own dependencies, and
that they work where you use them. In 17.x, `xorg-server.tcz` doesn't
list the `libGL` and `xkeyboard-config` its Xvfb needs, and xdotool
dies with "Segmentation fault" on Xvesa, at every command: the kit's
`test-tools/xkeys.c` presses keys instead (below). Xvesa, Tiny Core's
default X server,
runs without a screen in QEMU, and imlib2_grab takes screenshots of
it (below). Xvesa's tree already brings `imlib2-bin` (through
`Xprogs`), so naming it too only says why it's there.

When the test needs a file the build makes, such as a program compiled
for the test only (libgl-xlib-tcz's `gl-check`, ultimate-stunts-tcz's
`xkeys`), list it in `TEST_FILES`. `qemu-disk` copies it next to
`test/run.sh`, after `test/`'s own files, so the test finds it in its
own directory. Each needs a rule that makes it; for a file an earlier
step makes, a line naming that step is enough:

```make
TEST_FILES = $(BUILD_DIR)/compile/test-tools/xkeys     # config.mk

# Makefile: the compile step's own file target makes it too.
$(BUILD_DIR)/compile/test-tools/xkeys: $(BUILD_DIR)/compile/bin/foo
```

The example package uses it for a file it derives from its startup
script.

**Pressing keys: the kit's `xkeys`.** `test-tools/xkeys.c` finds a
window by its name and sends it keys, with nothing but Xlib, and
without a window manager (it gives the window the focus first): `xkeys
"WINDOW NAME" Escape Return Up:1500`, where `:1500` holds a key for
1.5 s, for a game that reads which keys are down rather than key
presses. Modifiers go before the key (`Control+d`, `Shift+Tab`,
`Alt+x`); a keysym on its key's shifted level gets Shift by itself
(`A`, `greater`, `colon`, `plus` on a US keyboard). A key that closes
the window (Escape that quits) doesn't print the BadWindow of its
release; a key sent after the window is gone is an error.
`text:TEXT` types a string, a key a character, with Shift where a
character needs it: `xkeys -d 400 foo "text:cargate --open mars"
Return` (`-c` sets the pause between characters, 100 ms). The mouse:
`click:X,Y`, `click:X,Y:3` (the right button), `Control+click:X,Y`,
`move:X,Y`, and `down:X,Y`, `move:`s, `up:X,Y` for a drag, X and Y in
the window from its top left corner. QEMU's key names work too (`ret`,
`esc`, `ctrl-d`), from the kit's `lib/keys.tsv`, so a test with a
console part and an X part can name keys one way. Its comment has the
rest. Compile it in the package's image, which needs `libX11-dev`, with the package's programs:

```dockerfile
# .dockerignore: !kit/test-tools/xkeys.c
COPY --chown=tc:staff kit/test-tools/xkeys.c /home/tc/src/
RUN gcc -O2 -Wall -o /home/tc/out/test-tools/xkeys /home/tc/src/xkeys.c -lX11
```

and list the program in `TEST_FILES`, as above. crispy-doom-tcz uses it
(since its move to kit 25); ultimate-stunts-tcz still had its own copy,
the same code, in its last bundle (kit 12).

**A program on the console: keys from outside.** For a program that
draws on the framebuffer or a virtual terminal, which X's xkeys can't
reach, boot with a framebuffer (`QEMU_BOOTCODES = vga=788`, on the
command line for one script or in config.mk) and source
`/mnt/sda/tcz-keys.sh`: `tcz_type` and `tcz_keys` type at tc's shell
on tty1 through the emulated keyboard, the program started there gets
the next keys, and `tcz_screendump NAME` brings back QEMU's picture of
the screen. Nothing to compile. testing-in-qemu.md, "The console".

**A program with a GUI: screenshots.** The kit's `guest/tcz-x.sh` is
on the test disk as `/mnt/sda/tcz-x.sh`: shell functions that start
Xvesa and take screenshots into `$TCZ_ARTIFACTS`, so you get the
pictures the emulated Pentium II drew in `build/qemu-artifacts/`
(testing-in-qemu.md, "Files and screenshots from the test"). With
`TEST_DEPS = Xvesa`, and more RAM than the 96 MB a text program
needs (`QEMU_RAM = 160` for Tiny Core's own FLTK tools; xournalpp-tcz
used 256):

```sh
here=$(pwd)                      # the test's directory: xkeys (TEST_FILES)
# shellcheck source=/dev/null
. /mnt/sda/tcz-x.sh
check "Xvesa starts" tcz_start_xvesa 800x600x16
foo > "$TCZ_ARTIFACTS/foo.log" 2>&1 &
check "foo's window is on the screen" tcz_wait_for_picture foo-started 120
sleep 5
tcz_screenshot foo-window        # the picture to keep: drawn by now
"$here/xkeys" "foo" Escape
tcz_screenshot foo-menu
check "the menu opened (the screen changed)" tcz_screenshots_differ foo-window foo-menu
tcz_stop_xvesa
```

- `tcz_start_xvesa [SCREEN]` starts Xvesa on `:0` with a black
  background (`-br`) and keeps a picture of the empty screen. 640x480
  if not given; the 560Z's screen is 800x600, more to draw on an
  emulated CPU.
- `tcz_wait_for_picture NAME SECONDS` takes a screenshot every 5 s
  until one differs from the empty screen: something was drawn. Not a
  size: imlib2 compresses PNG so weakly that an empty 800x600 screen
  is 6 KB, Xvesa's grey weave 10 KB, and Tiny Core's `stats` window
  10.5 KB. What differs may not be finished drawing: take the picture
  to keep a few seconds later, or use the next one.
- `tcz_wait_until_still NAME SECONDS` takes a screenshot every 5 s
  until two in a row are the same and not the empty screen: for a
  screen that draws itself in steps (vanilla-conquer-tcz's briefing,
  typed out letter by letter, whose OK button comes last: a key
  pressed earlier only finishes the typing). A screen that keeps
  moving is never still.
- `tcz_screenshot NAME` and `tcz_screenshots_differ A B` (it moved,
  or a key did something).
- Start the program with its output in a file in `$TCZ_ARTIFACTS`:
  it stays out of the test's output, and you get it afterwards. A
  program that buffers what it writes to a file (C's stdio, 4 KB at a
  time) writes line by line through a pseudo-terminal: busybox
  `script -q -c "exec foo" "$TCZ_ARTIFACTS/foo.log"` (crispy-doom-tcz).
- What the test leaves running is stopped when it ends, so a
  forgotten program can't keep the machine from powering off.
- When the test hangs, `build/qemu-artifacts/qemu-timeout.png` shows
  the screen at the timeout, taken by QEMU from outside.

A picture worth showing, in the README for example, is a file to copy
from `build/qemu-artifacts/` into the repository: the kit doesn't put
screenshots in `release/`. Xvesa has no GLX and no XKEYBOARD
(official-extensions.md): a program that needs either doesn't start
on it, and its log says so.

A replacement for an official extension is also tested the way
official extensions use it: list one that depends on it in
`TEST_DEPS`. `tcz-get-deps` never downloads an extension the package
makes, even where that official extension's tree names it, so the test
disk holds yours, and `tce-load` skips it as already loaded.

Before the QEMU test, `make deps-scan` (which `qemu-disk` runs first)
checks the official extensions the test loads: the package's
dependency tree and `TEST_DEPS`', without its own extensions or your
other packages'. Three checks, all warnings, never a failure
(decisions.md, 21 and 22):

- Instructions an i486 lacks (`DEPS_SCAN_CPU`). Official
  extensions are stripped, so it counts by mnemonic (`tcz-scan-sse
  --stripped`) and can't tell code behind a CPU check from the rest.
  17.x's SDL2 shows `cvttss2si 156, movss 139`. crispy-doom-tcz only
  found that when its test drew a frame; a test that ran `--version`
  would have passed.
- Libraries an extension's files need that neither it, nor its tree,
  nor `core.gz` has, with the extension that has each: python3.14's
  `pyexpat` needs `libexpat.so.1`, from `expat2.tcz`, which its `.dep`
  doesn't bring. The QEMU test's library check sees the same gaps, if
  the rest of what's loaded doesn't fill them.
- Extensions a tree names that the mirror doesn't have. Here
  `tcz-get-deps` has already stopped at the first one, saying which
  `.dep` names it.

When a flagged extension gets in your way, replace it, or make a
variant (section 1); for a missing library, the package's `.dep` can
name the extension that has it.

For each official extension with findings, `deps-scan` also writes a
draft to send to Tiny Core, in `build/deps-scan/report/NAME.tcz.md`:
what was found, why it matters (Tiny Core's wiki asks for
`-march=i486` on x86; the loader and `tce-load` stop), how to check,
and a section for you to fill in (decisions.md, 22). It skips
what your package replaces, and can't reach a tree `tcz-get-deps`
stopped in, or what `IMAGE_TCZ` loads. For those, name the official
extensions; each is downloaded alone, and its tree read from the
mirror's indexes:

```sh
make tc-report REPORT_TCZ="SDL2 sdl2_mixer-dev"   # build/tc-report/*.tcz.md
```

The test's serial console goes to `build/qemu-serial.log`, kept after
the run: `tail -f` it to follow a long test.

**Testing an extension alone.** The test loads every extension the
package makes, one after another, so an extension whose `.dep` forgets
another of the package's still passes: the other one was loaded
anyway. A meta extension loaded first hides that completely. List the
extensions that people load on their own in `TEST_ALONE`:

```make
TEST_ALONE = rustc cargo
```

After the main test, `make qemu-test-alone` boots once more for each,
with a disk of its own (`build/qemu-alone/<extension>/`): that
extension, what its `.dep` brings (the package's other extensions too,
from `build/out/`, checked against their `.md5.txt`, the way tce-load
finds them), and `TEST_DEPS`. `test/run.sh` runs with `TCZ_ALONE` set
to the extension (empty in the main test), and `TCZ_EXTENSIONS` set to
it alone, so it can skip what needs the rest and check that the rest
isn't there:

```sh
if [ -n "$TCZ_ALONE" ]; then
  check "rust-doc isn't loaded" [ ! -e /usr/local/tce.installed/rust-doc ]
fi
```

Each boot costs what the main test costs; the example tests one
extension alone (about 20 seconds). `make` (the release) runs them.

**One more boot, with other settings.** For a test the main boot
can't be (another CPU, a network, an official dependent in
`TEST_DEPS`, another script), `make qemu-boot BOOT=EXTENSION` boots
what's built once more, as an alone boot, with the command line's
settings, and builds nothing. testing-in-qemu.md, "One more boot",
has the Makefile target to add.

## 6. The first build

```sh
make fetch     # fails (no hash yet) and prints the file's sha256
```

Check that hash against the one upstream publishes, put it in
`config.mk`, then:

```sh
make check       # build, the static checks and shellcheck: quick
make qemu-test   # + the test in Tiny Core
make             # all of it, then release/1.2.3/
```

`make qemu-shell` gives you the same Tiny Core interactively when a
test fails and you want to look around.

## Optional pieces

**Machines that talk to each other.** A package whose program talks
over the network (a game's multiplayer, a client and its server) can
test it between real guests: `PEERS_TEST_SCRIPT = test/peers.sh` in
config.mk (or on the command line, for one run) runs that script on
`QEMU_PEERS` guests (2) on one emulated Ethernet, guest N at
`10.0.50.N`, and `fd50::N` with `ipv6-netfilter-$(TC_KERNEL_RELEASE)`
in `TEST_DEPS`. The script reads `TCZ_PEER` to know which machine it
is, names the others with `tcz_peer_ipv4 N` and keeps in step with
`tcz_peers_wait NAME`, from `/mnt/sda/tcz-peers.sh`.
testing-in-qemu.md, "Several machines", has an example and the
guidelines; 1991-tcz's test/peers.sh is a real one. `make
qemu-video-peers` makes one video of their screens, side by side.

**A startup script.** Stage it as `usr/local/tce.installed/<extension>`;
the kit gives it the owner and mode Tiny Core wants. It runs as root,
each time the extension is loaded, at boot too. gh's links `/etc/ssl`;
hello's writes a default configuration file.

**Versioned names.** `VERSIONED_NAMES = foo` also makes
`foo-1.2.3.tcz`, a hard link, with its own companion files. Not for an
extension with a startup script, nor for a meta extension (the kit
refuses both, and [decisions.md](decisions.md), 9 and 10, says why).

**A meta extension.** List it in `EXTENSIONS` and in
`META_EXTENSIONS`, write its `info/NAME.tcz.info.in` and
`info/NAME.tcz.dep`, and stage nothing for it: the kit gives it an
image with one empty `/usr`, which submitqc accepts and tce-load
unmounts right after loading ([how a .tcz is made](how-a-tcz-is-made.md),
section 7). `tcz-normalize --meta` stops if `stage` put anything else
in its tree, and `tcz-check --meta` wants its `.dep` and no license.
examples/hello has one, `tcz-kit-hello-all`.

**More checks.** Make lets a package add prerequisites to a target
the kit defines. gh-tcz adds its instruction scan to `make check`:

```make
check: sse-check
sse-check: compile
	$(TCZ_SCAN_SSE) $(GH_BUILD)/bin/gh.symbols test/sse-allowlist.txt
```

with `TCZ_CPU = pentium2` in its `config.mk`: `$(TCZ_SCAN_SSE)` is
`tcz-scan-sse --cpu pentium2`, and the QEMU test boots a Pentium II.

protoc-tcz is built with `-march=i486` (the kit's default scan is an
i486) and scans with no allowlist; it was `--cpu i586` before, when it
was built with `-march=i586`:

```make
check: sse-check
sse-check: $(PROTOC)
	$(TCZ_KIT)/bin/tcz-scan-sse $(BUILD_DIR)/compile/protoc.symbols
```

A check of what the QEMU test left goes after it the same way, and
`make test` and `make release` run it (tidepool-tcz's, for the sound
the guest played, `QEMU_AUDIO = wav`; testing-in-qemu.md):

```make
.PHONY: audio-check
audio-check: qemu-test
	$(TCZ_KIT)/bin/tcz-wav-check --min-seconds 1 $(QEMU_AUDIO_WAV)
test release: audio-check
```

`audio-check: qemu-test` keeps it after the boot, with `make -j` too;
a failed check stops the release. With `TEST_ALONE`, each alone boot
plays too, into its own `$(QEMU_ALONE_DIR)/NAME/audio.wav`: check
those after `qemu-test-alone` (modemsim-tcz checks both):

```make
audio-check: qemu-test qemu-test-alone
	$(TCZ_KIT)/bin/tcz-wav-check --min-seconds 1 $(QEMU_AUDIO_WAV)
	$(foreach ext,$(TEST_ALONE),$(TCZ_KIT)/bin/tcz-wav-check --min-seconds 1 $(QEMU_ALONE_DIR)/$(ext)/audio.wav &&) true
```

(one file a call: tcz-wav-check takes one.)

A Rust program (or a C one with a runtime CPU check) has `cpuid` in
the code that asks the CPU what it has. Rust's names have a hash in
them (v0 mangling, the default since 1.97, puts the crate's hash in
each one), so the allowlist takes `*` for any characters:

```
# cpuid after the EFLAGS.ID test (rust-i486 1.100.1's core::arch, decisions.md, 20)
_RNvNtNtCs*_10std_detect6detect5cache21detect_and_initialize
```

What that line records depends on the rust-i486 that built the
program (decisions.md, 20). From 1.100.1, `core::arch` tests EFLAGS.ID
before every `cpuid` it runs, so `std_detect` and the crates that ask
through `cpufeatures` check first: the line records a check. Up to
1.99.1, `std_detect` runs `cpuid` before anything else, so on a 486
without CPUID a program dies the first time it asks for a feature; the
line accepts a limit, and its comment should say so:

```
# cpuid WITHOUT testing that the CPU has it (rust-i486 1.99.1): needs a 486 with CPUID (decisions.md, 20)
```

Either way, read the function before you write the line: the test is a
`pushf`/`popf` pair and bit 21 (0x200000) of EFLAGS, before the first
`cpuid`. C code inside a Rust program (LLVM's BLAKE3 in
librustc_driver, a `-sys` crate's library) isn't covered by the fix.

That is the name of the function in a program built by rustc 1.97.0,
with its hash replaced by `*`. A crate that does its own detection has
its own functions: `core_detect` (in ripgrep 16.0.0's lock, a dependency
of `encoding_rs`) says it checks `cpuid` unless its `assume_has_cpuid`
feature is on. Run the scan, read the NEW names, and write one line for
each function you've checked; a pattern is as wide as it's written.

**Depending on another of your packages.** An extension your `.dep`
names that another of your packages makes, whether it's new or
replaces an official one, comes from a local directory: that package's
tested files, in its `release/<version>/`.

```make
LOCAL_DEP_DIRS = ../libgl-xlib-tcz/release/25.2.5
```

`tcz-get-deps` looks there first, checks each extension against its
`.md5.txt`, and follows its `.dep`. A local extension wins over the
mirror's of the same name, wherever it appears in a tree. People
installing your extension need both from the same mirror: `tce-load
-wi` knows only one. When the other package isn't built yet, or its
release directory doesn't have the extension, `tcz-get-deps` says
where it looked and to build that package first.

**Tools for the build machine.** `HOST_PACKAGES = golang-go` makes
`make host-setup` install them with the kit's. Not Docker, unless you
know which one you use (`docker.io` and Docker's `docker-ce`
conflict).

## A new release

1. Change the version and hashes in `config.mk` (`make fetch` prints
   the new hash).
2. Add a line at the end of `info/changelog.txt`, ending with the
   version.
3. Read the `.info` Comments again, then commit: `make release` takes
   the commit it builds from (`built-from.txt`), and publishing takes
   only a release made from the commit it tags.
4. `make`. The result is in `release/<version>/`.
5. `make push`, then `make publish` (both below), on the machine with
   the signing key.

`release/<version>/` holds the `.tcz` files, their companions,
`SHA256SUMS` (every file of the folder), `built-from.txt` (the commit,
`-dirty` if a tracked file differed), and `NAME-VERSION-src.tar.gz`
(`SOURCES_NAME` in `config.mk` changes it: a versioned extension's
NAME has a version in it already): the sources they were built from,
published in the release with them (decisions.md, 18).
In it, under `NAME-VERSION-src/`: what git tracks in the package
(uncommitted changes included, untracked files not), the kit, and the
downloads `config.mk` lists in `SOURCE_FILES`, at their paths, so
`make` in the unpacked archive finds them in `cache/`:

```make
SOURCE_FILES = $(CACHE_DIR)/$(FOO_TARBALL) $(CRATES_DIR)
```

A directory goes in whole, so keep one per version (`CRATES_DIR`,
section 3); downloads cut short (`*.part`) and refused (`*.rejected`)
are left out. `make` in the unpacked archive, where there's no git,
builds the release again, and its sources archive is the one it came
from, byte for byte, unless a file changed: then its
`tcz-sources.txt` says which (the kit's `make check` builds the
example that way).

A package with `LOCAL_DEP_DIRS` also needs those releases to build
again: the archive doesn't hold your other packages' extensions.
`tcz-sources.txt` lists each one, with its directory and md5 ("Your
other packages' extensions ..."), so whoever rebuilds knows which
release to fetch and where to put it (crispy-doom-tcz needs
sdl2-tcz's `release/2.30.11/` at `../sdl2-tcz/`).

List the upstream source and what it needs to build, not test data or
toolchains: the compiler, Docker images and `IMAGE_TCZ` are named in
the package's files, pinned, not copied. A package that repackages
upstream's binaries has no source to list; say where upstream's source
is in its README. `make sources` writes the archive alone, in
`build/out/`. Two runs give the same bytes, and `tcz-sources.txt` in
it names the git commits and each file's sha256, downloads apart.

`release/<version>/` also holds `NAME-VERSION-symbols.tar.xz` when
the package has programs with symbols: the unstripped copies of what
`tcz-normalize` stripped, and of `SYMBOLS` (decisions.md, 11). A
package that strips its programs itself, in its compile image, names
its unstripped copies, files or directories, laid out any way:

```make
SYMBOLS = $(BUILD_DIR)/compile/symbols      # chawan, poppler (like /), vanilla-conquer (flat)
SYMBOLS = $(BUILD_DIR)/compile/foo.symbols  # the Rust packages, gh-tcz: one file
```

`make symbols` matches each copy to the program that ships by its
code (`.text`), puts it in the archive at that program's path, and
stops if a copy matches none (another build) or has no symbol table
(stripped already). One program shipped under several names
(crispy-doom's four setup programs) has the same code at each path:
a copy goes to its own path when it's laid out like /, or to the path
with its file name when it's flat, and the build stops when neither
says which. A program staged under several names that are hard
links of one file (git-tcz's git) is in the archive under each of
them, as hard links, so `gdb symbols/usr/local/bin/git core` works
whichever name the kit kept it under. A directory in `SYMBOLS` holds
copies of shipped programs only: a test program built beside them
(sdl2-tcz's `sdl-check`) stops `make symbols`, so name the files
instead (`SYMBOLS = $(BUILD_DIR)/compile/symbols/$(LIBRARY)`).
`SYMBOLS_DIR`, 0.2.1's name, still works. A
package whose unstripped programs are published elsewhere, or too
big to be worth keeping, sets `KEEP_SYMBOLS = no`. None does today:
rust-tcz's are also in rust-i486's tarball, and gh-tcz's pack to
22.5 MB, more than `gh.tcz`, but both keep them (linic's choice,
December 2026). With a core dump from Tiny Core
(`ulimit -c unlimited` first), on the build machine:

```sh
mkdir symbols && tar -xJf foo-1.2-symbols.tar.xz -C symbols
gdb symbols/usr/local/bin/foo core      # then: bt
```

(For frames in Tiny Core's libraries, gdb also needs the same Tiny
Core's libraries, `set sysroot`. Not yet tried on a real crash.)

`make publish` makes `release/<version>/` a GitLab release of the
package's project, signed (decisions.md, 35). In `config.mk`:

```make
PROJECT_URL = https://gitlab.com/linichotmailca/foo-tcz
SIGNING_KEY = linic.asc     # the public part, in the repository: gpg --export --armor KEY
SIGNING_KEY_FPR = 94F088788DDCF62B42051F555A047790CC06309F   # the fingerprint that file must hold
```

`SIGNING_KEY` is the file, never the fingerprint: the release ships
it, so whoever downloads can check the signature against it. Each
package keeps its own copy, so its sources archive builds the same
release; when the key's expiry is extended, each package commits the
new file. `SIGNING_KEY_FPR` makes a stale or wrong copy stop the
publish before anything is signed.

`make publish-check` runs every check below and stops, saying what it
would sign and upload: nothing is signed or sent, and it needs neither
glab nor the key's secret part. Run it after `make push`, before
`make publish`.

It needs gpg with the key's secret part, and glab signed in (`glab
auth login`). Before anything is signed or uploaded,
`tcz-glab-release` checks that nothing tracked differs from `HEAD`,
the release was made from `HEAD`, `SHA256SUMS` matches, `HEAD` is a
branch's tip on GitLab and the tag `VERSION`, if it's there, names
it. Then it signs `SHA256SUMS` (`SHA256SUMS.sig`), uploads every file
it lists with the signature and the key, and creates the tag; files
over 100 MB go to the project's package registry and are linked from
the release. The main extension's `.info` is the release's
description. Whoever downloads checks with `gpgv --keyring KEY.gpg
SHA256SUMS.sig SHA256SUMS`, then `sha256sum -c SHA256SUMS`. To try
it all without GitLab or the real key, follow
[rehearsing a release](rehearsing-a-release.md).

### Pointers, and GitHub

`make release` writes `NAME.tcz.pointer` next to each `.tcz` of
`release/<version>/` when `PROJECT_URL` or `GITHUB_URL` is set
(decisions.md, 36). It says the file's size and sha256, its target,
the release it comes from and the release link of each host:

```
version tcz-pointer/1
name foo.tcz
target tinycore
size 9150464
sha256 ...
source https://gitlab.com/linichotmailca/foo-tcz/-/releases/1.0
url https://gitlab.com/linichotmailca/foo-tcz/-/releases/1.0/downloads/foo.tcz
url https://github.com/linic/foo-tcz/releases/download/1.0/foo.tcz
```

`SHA256SUMS` lists the pointers, so `make publish`'s signature covers
them; a pointer mirror checks it, then signs the pointers it serves
with its own key. Nothing else is needed for the package to be on a
pointer mirror that trusts its project and key.

The target is `POINTER_TARGET`: `tinycore` for a package that runs on
an i486, `tinycore-pentium2` with `TCZ_CPU = pentium2` (and
`tinycore-i586`). A machine is offered only the targets it says it
runs, so a package that needs a Pentium II isn't offered to one that
doesn't say it has one.

To publish on GitHub too:

```make
GITHUB_URL = https://github.com/linic/foo-tcz
```

`make publish` then publishes the same folder and tag on GitHub after
GitLab (`tcz-gh-release`), with gh signed in (`gh auth login`), and
the same checks: HEAD must be a branch's tip on both, which is what
`make push` does (next section). GitHub takes files up to 2 GiB, so a
large sources archive is a plain asset there. `make publish-check`
runs both dry runs. A GitHub release that's there already stops it;
`make publish` leaves the GitLab one alone in the same way.

The pointers name the addresses `config.mk` has when `make release`
runs: after a change to `PROJECT_URL` or `GITHUB_URL`, make the
release again.

### Pushing to both hosts

`make push` pushes the current branch to the projects `config.mk`
names, `PROJECT_URL` and `GITHUB_URL`, then asks each which commit it
has (`tcz-push`; decisions.md, 37). For a package that's on neither
host yet, here a clone of its git bundle:

```sh
git clone foo-tcz.bundle foo-tcz && cd foo-tcz
git submodule update --init
make push               # stops: neither project is there. Are the addresses right?
make push CREATE=yes    # creates both, public and empty, then pushes
```

It ends with a line per host:

```
tcz-push: ok: https://gitlab.com/linichotmailca/foo-tcz has main at 685e938...
tcz-push: ok: https://github.com/linic/foo-tcz has main at 685e938...
```

- **Signing in.** Creating a project needs glab and gh signed in; so
  does telling a private project from a missing one. Pushing is git's:
  an SSH key on both accounts, or, over HTTPS, a credential helper
  (`gh auth setup-git`; `glab auth login` offers one). New addresses
  are SSH when the tool's `git_protocol` says `ssh` (glab's default),
  HTTPS otherwise (gh's).
- **origin** then fetches from GitLab and pushes to both, so a plain
  `git push` reaches both too, without the check. In a clone of a
  bundle, the bundle becomes the remote `bundle`: `git remote set-url
  bundle NEWER.bundle && git pull --ff-only bundle main` brings a newer
  one in.
- **One host refused.** The other may well have the commit: git pushes
  to one after the other, whatever the first says. The line for each
  host says which; fix what git printed, then `make push` again. `git
  status` doesn't show it: it says up to date once either host has the
  commit.
- **A rewritten branch** (squashed, amended) isn't pushed: `make push`
  never forces. GitHub takes `git push --force` and GitLab, by default,
  refuses it on a project's default branch, which leaves the two
  different until GitLab's branch protection allows it.
- **The kit's commit** must be on the kit's server first, or the push
  stops: whoever cloned the package couldn't fetch its `kit/`.

A repository without a `config.mk`, the kit itself for one, uses the
script directly: `bin/tcz-push GITLAB_URL GITHUB_URL`, with `--create`
before the addresses to create them. A package whose `kit/` is older
than this uses a newer kit's: `make KIT=../tcz-kit push`.

### A new kit

To move a package to a newer kit:

- `git -C kit fetch` and `git -C kit checkout` the new kit's commit,
  then `make check`, and commit the submodule's move.
- The kit's commit must be one the kit's repository has. The kit's
  history before 0.1.1 (December 2026) was on GitHub, and GitLab's
  starts again, squashed: a package pinned to an older commit
  (b6545ac, 0217e84, 87e82f0, 5a9e07f...) can't fetch it, and
  `git submodule update --init` says "did not contain" that commit.
  That's expected: it still leaves `kit/` cloned. Point `.gitmodules`
  at GitLab, then check out the new kit and commit the move:

  ```sh
  git config --file .gitmodules submodule.kit.url https://gitlab.com/linichotmailca/tcz-kit.git
  git submodule sync
  git -C kit fetch && git -C kit checkout NEW
  ```

  The same holds the other way: until the kit's commit is pushed (as
  it is, not squashed), a package that points at it can only be built
  with `make KIT=../tcz-kit` and the kit cloned next to it.
- A submodule with a kit of its own (1991-tcz has udp-peers-tcz, which
  has `kit` and `p2pcom`): the outer package builds with its own kit,
  never the inner one's, which only has to be there:
  `git submodule update --init --recursive`. `make sources` lists the
  files of submodules of submodules too.
- The old mirror names: a `config.mk` that sets `TC_MIRROR` or
  `TCZ_MIRROR` stops the build; set `TC_MIRRORS` in its place (or
  nothing, for Tiny Core's HTTPS mirrors). A Makefile that reads one
  stops where it reads it: `$(TCZ_MIRROR)/NAME.tcz` becomes
  `$(call tcz_fetch,NAME.tcz,FILE,SHA256)`, and `tcz-get-deps
  $(TCZ_MIRROR) ...` becomes `tcz-get-deps --kernel
  $(TC_KERNEL_RELEASE) '$(TCZ_BASES)' ...` (quoted: one argument, the
  mirrors in turn).
- A Dockerfile `FROM linichotmailca/tcl-core-x86:...`, or `FROM` a
  build argument of its own (`TCL_IMAGE`, `TCL_CORE_IMAGE`, `BASE`,
  with the digest in `config.mk` and `NAME=$(NAME)` passed by the
  Makefile): `ARG TC_IMAGE`, then `FROM ${TC_IMAGE}`, with
  `# check=skip=InvalidDefaultArgInFrom` first ("Inside Tiny Core",
  section 3); the package's pin out of `config.mk` and its build
  argument out of the Makefile. A `TC_IMAGE = ...` in `config.mk`
  overrides the kit's, so the package would compile in its old image
  (`make compare-bases` says so); and compare-bases compiles only a
  Dockerfile that takes `TC_IMAGE` (otherwise it says "NOT
  compared"). Pass the inputs the Makefile writes under `build/` as
  build arguments (section 3), then `make compare-bases` before
  releasing. A Rust package compiles in rust-i486's image and isn't
  compared until rust-i486 is published on both images.
- Defaults that moved since the GitHub kit: the QEMU test boots QEMU's
  `486` and `tcz-scan-sse` scans for an i486 (they were the Pentium II
  before kit 21), `QEMU_RAM` is 96. A package whose programs need a
  later CPU says so once: `TCZ_CPU = pentium2` (Go programs) or
  `i586`.
- From a kit before 25 (vanilla-conquer-tcz, sdl2-tcz, crispy-doom-tcz
  did this): the Dockerfile copies `kit/test-tools/xkeys.c` rather
  than its own `test/xkeys.c` (and `.dockerignore` lets it in);
  Xvesa starts with `guest/tcz-x.sh`'s `tcz_start_xvesa`, on a black
  screen, so a test that told a picture by its size (Xvesa's grey
  weave was 10 KB) compares with the empty screen instead
  (`tcz_wait_for_picture`, or `tcz_wait_until_still` for a screen
  drawn in steps); screenshots go to `$TCZ_ARTIFACTS`, not
  `/mnt/sda/...`; `imlib2-bin` leaves `TEST_DEPS` (Xvesa's tree
  brings it); `SOURCE_FILES` lists the downloads for the sources
  archive ("A new release"), and `TEST_ALONE` where an extension should
  load alone.
- A package that strips its own programs names its unstripped copies
  in `SYMBOLS` ("A new release"): `build/compile/symbols` (chawan,
  poppler, vanilla-conquer, crispy-doom, xournalpp, pcre2) or one file
  (`build/compile/foo.symbols`: the Rust packages, gh, protoc). One
  whose programs are kept elsewhere may set `KEEP_SYMBOLS = no`
  (none does today: rust-tcz and gh-tcz keep theirs).
- A package's own `tcz-scan-sse` line uses `$(TCZ_SCAN_SSE)`, which
  scans at `TCZ_CPU`: one that calls `$(TCZ_KIT)/bin/tcz-scan-sse`
  directly scans at i486, whatever `TCZ_CPU` says.
- `make publish` needs `PROJECT_URL`, `SIGNING_KEY` (the key's file)
  and, best, `SIGNING_KEY_FPR`; `make publish-check` checks them
  without publishing. `GITHUB_URL` publishes on GitHub too ("Pointers,
  and GitHub"), and `make release` writes pointers once either URL is
  set.
- `TEST_DEPS` are checked against the mirror's `.md5.txt` and Tiny
  Core's own list (`TC_REFERENCE`), not pinned: a package that pinned
  its test's extensions by sha256 and moves them to `TEST_DEPS` trades
  the pin for the tree. `IMAGE_TCZ` is the pinned way, without the
  tree.
- The build machine needs `zsync` (`tcz-companions`); `make
  host-setup` installs it.
- `decisions.md` was renumbered in 0.2.0: a package's references to
  it by number need the new numbers. The old numbers (0.1.5's) of the
  sections packages cite most: 13 -> 3, 16 -> 13, 18 -> 16, 19 and 28
  -> 14, 20 and 21 -> 7, 23 -> 15, 24 -> 18, 29 -> 10, 30 and 43 ->
  28, 32 -> 12, 33 -> 17, 34 -> 8, 39 -> 32.
<!-- REUSE-IgnoreStart -->
- For REUSE: `LICENSES/`, a header in each file, a `REUSE.toml` for
  what can't carry one (section 1). Until then `make lint` says it
  skipped `reuse lint`.
<!-- REUSE-IgnoreEnd -->
- Its `.tcz` md5s: the kit puts nothing new in an extension, so they
  stay the same unless the compile image changed (`TC_IMAGE`) or the
  package did. Explain any difference from the last release before
  releasing. A program that differs only in `.dynstr`, `.dynsym`,
  `.gnu.version_r` and `.dynamic` (`tcz-compare-builds` names the
  sections that differ) has the same code: the linker read another
  image's libraries (libstdc++, libc) and wrote its tables in another
  order.
