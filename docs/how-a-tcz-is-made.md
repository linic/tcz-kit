<!--
SPDX-License-Identifier: GPL-2.0-or-later
SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>
-->

# How a .tcz is made

What a Tiny Core extension is, how `tce-load` uses it, and the rules
for making one, with the script of this kit that does each part. It
started as protoc-tcz explanation and
grew with what the kit learned packaging gh.

## 1. A .tcz is a squashfs image of part of `/`

squashfs is a compressed, read-only filesystem in a single file. A
`.tcz` holds the files an extension installs, at the paths where they
end up, normally under `/usr/local`. You can list one without loading
it:

```
$ cd examples/hello && make
$ TZ=UTC unsquashfs -lln release/1.0/tcz-kit-hello.tcz
drwxr-xr-x 0/0                      26 2026-12-05 00:00 squashfs-root
...
-rwxr-xr-x 0/0                     576 2026-12-05 00:00 squashfs-root/usr/local/bin/tcz-kit-hello
...
drwxrwxr-x 0/50                     36 2026-12-05 00:00 squashfs-root/usr/local/tce.installed
-rwxrwxr-x 0/50                    690 2026-12-05 00:00 squashfs-root/usr/local/tce.installed/tcz-kit-hello
```

(The kit's example; its change log's date, 2026/12/05, is every
file's.)

(`-lln` shows owners as numbers: 0 is root, 50 is Tiny Core's staff
group.)

`squashfs-root` stands for `/`. So making an extension means building
that tree in an empty directory, the package's `stage` step, and
squashing it (`tcz-squash`).

## 2. What tce-load does with it

`tce-load -i gh.tcz`, run as a normal user (it refuses root):

1. reads `gh.tcz.dep` and loads every extension it names first,
   recursively, from the same directory as `gh.tcz`. One that's
   missing stops it with `X not found!`. (`tce-load -wi gh` downloads
   them from the mirror instead, checking each against its `.md5.txt`.)
2. mounts the image read-only at `/tmp/tcloop/gh` (a loop mount);
3. creates a symlink in `/` for every file in it
   (`cp -ais /tmp/tcloop/gh/* /`), answering "no" to every "overwrite?"
   unless you passed `-f`;
4. runs `ldconfig`, so new libraries are found;
5. runs `/usr/local/tce.installed/gh` as root if the extension has one
   (its *startup script*), or creates that file, empty, to remember
   the extension is loaded.

So the files stay compressed in the image and are read on demand:
`/usr/local/bin/gh` is a symlink into the mount. A program's real path
is in the mount too, `/tmp/tcloop/gh/usr/local/bin/gh`: one that finds
its own files relative to where it is (a RUNPATH with `$ORIGIN`,
Rust's sysroot) finds them only if they're in the same extension. Step
3 is why two extensions shipping the same file conflict quietly: the
first one loaded keeps the path. It's also what a loaded extension
costs in RAM: not its bytes, which stay on disk, but one symlink per
file in `/`, which is in RAM. About 0.6 KB each that can't be freed
while it's loaded, and 0.7 KB more in caches: rust-tcz's rust-doc,
68,292 files, took 88 MB more kernel memory, 40 MB of it unreclaimable,
on a 512 MB machine, and with 128 MB the root filesystem ran out of
room for the symlinks ("No space left on device"). decisions.md, 12.

With the `copy2fs.flg` boot option or
`tce-load -ic`, files are copied into `/` instead of linked; a startup
script mustn't read from `/tmp/tcloop/<name>`, which isn't there then.

At boot, extensions listed in `onboot.lst` are loaded the same way,
and their startup scripts all run after the last one is loaded.

## 3. The files that travel with a .tcz

A mirror like `repo.tinycorelinux.net/17.x/x86/tcz/` has a few small
text files next to each `NAME.tcz`. `tcz-companions` writes them.

| File | Used by | Without it |
|---|---|---|
| `NAME.tcz.info` | people, the Apps browser | nobody knows what it is |
| `NAME.tcz.dep` | `tce-load`, to load dependencies first | fine if there are none: then Tiny Core wants no file at all |
| `NAME.tcz.md5.txt` | `tce-load -w`, to check the download | downloads aren't checked |
| `NAME.tcz.list` | people, `submitqc`, the mirror's `provides.db` | you can't see what it installs without downloading it |
| `NAME.tcz.zsync` | `tce-update`, to fetch only changed blocks | updates download the whole file |

The official mirror also has `NAME.tcz.tree`, the dependency tree
already resolved (only for extensions that have dependencies), and
combines every `.md5.txt` into `md5.db` and every `.list` into
`provides.db`. `tcz-get-deps` uses the `.tree` files.

Details that matter:

- **`.md5.txt` names the file, not a path:** `tce-load` runs
  `md5sum -c NAME.tcz.md5.txt` in the directory it downloaded to.
- **`.list` paths start with `/` and list files only**, not
  directories. Careful: `unsquashfs -lc` lists files *and empty
  directories*; `lib/common.sh`'s `files_of` takes the directories
  out, which matters for an extension with an empty directory, such
  as a meta extension (section 7).
- **`.dep` is one extension per line**, with no comments and no blank
  lines: `tce-load` would take a `#` line for an extension name.
- **`.info` fields are aligned at column 16.** `Title` must be the
  file name and `Size` must match `du -h NAME.tcz` (GNU prints `16K`,
  busybox `16.0K`; submitqc accepts both). submitqc also wants
  `Description`, `Version`, `Author`, `Original-site`,
  `Copying-policy`, `Extension_by`, `Tags`, `Comments`, `Change-log`
  and `Current`. The kit makes the `.info` from a template
  (`info/NAME.tcz.info.in`, with `@TITLE@`, `@VERSION@`, `@SIZE@`)
  and turns `info/changelog.txt` into `Change-log` and `Current`.

## 4. The rules for what goes inside

From the Tiny Core wiki page
[Creating an Extension](http://wiki.tinycorelinux.net/doku.php?id=wiki:creating_extensions)
and from what submitqc checks. `tcz-normalize` and `tcz-squash` apply
them; `tcz-check` checks them.

**Install under `/usr/local`.** When compiling, that's
`./configure --prefix=/usr/local` then
`make DESTDIR=build/stage/NAME install`.

**Owner root:root.** The build runs as you, so the staged files are
yours. Rather than `sudo chown`, `mksquashfs -all-root` records every
file as root's in the image; nothing on disk changes.

**Directories and executables 755, everything else 644.** A build
directory under a setgid directory (Tiny Core's `/home/tc` is one)
makes every subdirectory setgid; `tcz-normalize` clears that bit.

The one exception is a program that runs as root whoever starts it, such as
an X server that sets the video mode. `SETUID_FILES` names it, and it has
mode 4755 in the image only: a setuid program in the build directory would
be one for every user of the build machine too. `tcz-check` refuses the bit
anywhere else.

**One startup script, named after the extension.** If there's a
`usr/local/tce.installed/`, it must hold exactly one file, `NAME`,
and both must be root:staff (gid 50) with mode 775. `tcz-squash` sets
that with two pseudo definitions and `-pseudo-override`, without
which `-all-root` silently wins. Because `tce-load` runs the script
named after the file it *loaded*, an extension with a startup script
can't also be offered as `NAME-VERSION.tcz`: that name would skip the
script.

**Strip binaries.** Symbol tables and debug information only help
debugging. `tcz-normalize` strips ELF files that still have them, and
leaves already-stripped ones byte for byte (a Go binary built with
`-ldflags "-s -w"` has nothing left to strip, but `strip` would still
rewrite it).

**List every dependency, and only real ones.** A dynamically linked
program needs the extensions that provide its libraries in its
`.dep`. Even Tiny Core's own extensions get this wrong: in 17.x x86,
`git.tcz` 2.52.0 needs `libpcre2-8.so.0` (version `PCRE2_10.47`, from
`pcre21042.tcz`) but its `.dep` doesn't say so, and git can't start on
a fresh system. `ldd` on each program shows it, where the extension is
loaded with only what its `.dep` brings.

**Same squashfs settings as everyone else:**

```
mksquashfs build/stage/gh build/out/gh.tcz
  -comp gzip      Tiny Core's extensions are gzip-compressed
  -b 4096         4 KiB blocks; submitqc rebuilds anything else
  -noappend       replace an existing file instead of adding to it
  -all-root       every file owned by root (see above)
  -no-xattrs      no extended attributes
  -mkfs-time T -all-time T     fixed timestamps (section 6)
```

Small blocks compress a little worse than the 128 KiB default, but
reading a byte only decompresses the 4 KiB around it, which matters
on a slow machine with little memory.

**Split off what isn't needed to run it.** Headers and static
libraries go in `NAME-dev.tcz`, documentation in `NAME-doc.tcz`,
translations in `NAME-locale.tcz` (tce-load loads that one by itself
when `LANG` isn't `C`). A license that must travel with the files
goes in each of them, under `/usr/local/share/doc/NAME/`.

**Name it after the program**, as the wiki recommends.

## 5. Checking your work

`tcz-check` checks a built extension against all of the above, and
the companion files against the extension, without root. Tiny Core's
own checker, `submitqc` (`tce-load -wi submitqc`), does the same
checks and more, but it mounts the image, so it needs root (and, in
Docker, a `--privileged` container). It also fixes what it finds
(renames, chmods, rebuilds), which is useful once but hides mistakes
in a build that's supposed to be right every time.

## 6. Reproducible builds

squashfs records a timestamp for the image and for every file. Left
alone, every build would give a different `.tcz`, with a different
md5, even from the same inputs. `tce-update` decides what to update
by comparing md5s, so every rebuild would look like a new version.

So the build's date is the date of the newest line of
`info/changelog.txt`. `tcz.mk` exports it as `SOURCE_DATE_EPOCH`
([reproducible-builds.org](https://reproducible-builds.org/docs/source-date-epoch/)'s
convention), packages use it for anything that records a date (gh's
`--version`, its man pages), and `tcz-squash` passes it to mksquashfs
as `-mkfs-time` and `-all-time`.

One trap: mksquashfs 4.5 and newer read `SOURCE_DATE_EPOCH` too, but
only clamp files *newer* than it, and refuse it together with the
options. `tcz-squash` unsets it for that one command and keeps the
options, which set every file.

The date changes only when you add a release line, never from the
clock or from git. The other usual leak is git itself: a build tool
that records a version from git finds the packaging repository's
commit (writing-a-package.md, section 3). With both handled,
gh-tcz built in a working copy with uncommitted changes and in a
fresh clone elsewhere, with empty Go caches, gave byte-identical
files. A third leak was found later: the time zone, which changed the
month in gh's man pages (writing-a-package.md, section 3).

Byte-identical needs the same tools, too. mksquashfs from
squashfs-tools 4.6.1 (Ubuntu 24.04, Debian 13) and 4.7.4 (Tiny Core
17) make different bytes from the same tree: protoc-tcz's stage
squashed by each gave two md5s. So does `strip`: `tcz-normalize`
strips with the build machine's binutils, whose version changes the
output. A package that compiles somewhere else, such as a Tiny Core
image, can strip there and hand the kit a stripped program (keeping
an unstripped copy for `tcz-scan-sse`, like gh's `gh.symbols`, and
for the release's `NAME-VERSION-symbols.tar.xz`: `SYMBOLS`); the
kit then leaves it byte for byte, and only squashfs-tools has to
match.

## 7. Meta extensions

A meta extension installs nothing. Its whole content is its `.dep`:
loading it loads the extensions it names. Tiny Core has a few.
`compiletc.tcz` brings gcc, make, the C library's headers and 16
more, so that `tce-load -wi compiletc` sets up a compiler; `Xorg-7.7.tcz`
brings Xorg's server, drivers and fonts. Nothing on Tiny Core's side
marks an extension as meta: no field in the `.info`, no tool. It's a
`.tcz` with (almost) nothing in it, and a `.dep`.

"Almost" is where the two Tiny Core programs that look at it meet:

- **submitqc** stops at an image with nothing in it. Its `checkempty`
  counts the lines of `unsquashfs -ls` that start with `squashfs-root`,
  and when there's only one (the root itself), it prints "It appears
  NAME.tcz is empty! Remake." and checks nothing else.
- **tce-load** (17.x's, read in Tiny Core's `Core-scripts`; the same
  count is in that repository's first commit, July 2013) mounts the image, then counts what's in it:

  ```sh
  [ "`find /tmp/tcloop/${APPNAME} -mindepth 1 -maxdepth 2 | wc -l`" -le 1 ] && EMPTYEXT=1
  ```

  With one entry or none in the first two levels, it unmounts the
  image right away, links nothing into `/`, and only marks the
  extension as loaded (`/usr/local/tce.installed/NAME`, and
  `onboot.lst` when asked). Otherwise the image stays mounted at
  `/tmp/tcloop/NAME` for good, like any other.

So the image that satisfies both holds exactly one entry: an empty
`/usr` directory. That's what `Xorg-7.7.tcz` is. `compiletc.tcz`
holds `/usr/local/share/compiletc/files/README` instead: it passes
submitqc, but `/usr` and `/usr/local` make two entries, so it stays
mounted: a loop device, for one sentence. The
kit makes the first kind: list the extension in `META_EXTENSIONS`,
give it an `info/NAME.tcz.dep` and an `info/NAME.tcz.info.in`, and
stage nothing for it.

What else follows from "installs nothing":

- **No license file.** It holds no software. submitqc only warns when
  `/usr/local/share/doc/NAME/` is missing; `tcz-check --meta` doesn't
  look.
- **No startup script.** `usr/local/tce.installed/NAME` is two more
  entries: the image would stay mounted. Put a script in one of the
  extensions it brings.
- **No versioned name.** `NAME-VERSION.tcz` would have the same `.dep`,
  naming the others without a version, so it would load whatever
  versions of them are there. `tcz-companions` refuses it.
- **An empty `.list`**, and a `.info` that says it's a meta extension
  (Tiny Core's say so in Description or Comments).

How it behaves once published:

- `tce-load -wi NAME` adds only `NAME.tcz` to `onboot.lst`, not what
  it brings (tce-load writes the line only for the extension named on
  its command line). At boot, its `.dep` brings the rest. Removing its
  line from `onboot.lst` removes the whole set, unless some of them
  have lines of their own.
- Each extension it brings is still a file of its own: `tce-update`
  updates each one by its own md5, and someone can load one of them
  without the meta extension. So each one's `.dep` must be complete on
  its own: the meta extension's `.dep` can hide a missing line, since
  it loads the forgotten extension anyway. Test each one alone, with
  only what its own `.dep` brings (writing a package, section 5).
- A meta extension with the official name of an extension it replaces
  (a replacement made of parts, writing a package, section 1) is a
  drop-in: an official extension whose `.dep` names it loads all the
  parts.

