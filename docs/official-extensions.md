<!--
SPDX-License-Identifier: GPL-2.0-or-later
SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>
-->

# What we found in official extensions

Tiny Core 17.x's own extensions, as the kit's packages met them. Read
this before deciding between a replacement, a variant and a split
([writing a package](writing-a-package.md), section 1), and add what
the next package finds. The gaps could be reported to Tiny Core:
`make tc-report REPORT_TCZ="SDL2 python3.14"` writes a draft for each,
about the instructions, libraries and dependencies it found
(decisions.md, 22), and `deps-scan` writes them for what a
package loads.

## Xvesa's extensions

Xvesa, Tiny Core's default X server, has BIG-REQUESTS, DAMAGE,
MIT-SHM, RANDR, RENDER, SHAPE, SYNC, XFIXES and XTEST. It has no GLX
and no XKEYBOARD: a program or library that needs either doesn't work
on it. Its `-br` gives a black background instead of X's grey weave
(`guest/tcz-x.sh` uses it). On a bare Xvesa, with no window manager,
Xprogs' `stats` draws its window; `cpanel` drew nothing (not looked
into).

## Gaps

| Extension | Gap | What a package did |
|---|---|---|
| `mesa.tcz` | Built with SSE2 (77,467 SSE instructions in `libgallium` alone, `tcz-scan-sse --stripped`) and LLVM: doesn't run on a Pentium II | libgl-xlib-tcz's variant, `libGL-xlib.tcz` (decisions.md, 7) |
| `libGL.tcz` | Mesa's DRI libGL: needs the X server's GLX, which Xvesa lacks | the same variant |
| `xorg-server.tcz` | `Xvfb` needs `libGL` and `xkeyboard-config`, in neither its `.dep` nor its tree. Also `Xnest` needs `libXext.so.6`, and the modesetting driver and glamor need `libgbm.so.1` (`libEGL.tcz`) | decisions.md, 27 |
| `bc.tcz` | Needs `readline.tcz`, and has no `.dep` | decisions.md, 27 |
| `python3.14.tcz` | `pyexpat` needs `expat2.tcz`, in neither its `.dep` nor its tree. So do `_zstd` (`libzstd.tcz`) and `_tkinter` (`tk8.6.tcz`, `tcl8.6.tcz`, optional) | libgl-xlib-tcz's build image loads `expat2` too |
| `SDL-dev.tcz` | 17.x has no `SDL_image.tcz`: SDL_image 1.2 is `SDL-dev`'s static `libSDL_image.a`, which opens `libpng.so.3`, `libjpeg.so.62` and `libtiff.so.3` with `dlopen` when it loads an image. Of those, 17.x has `libpng.so.3` only in `gimp1.tcz` | ultimatestunts links SDL_image statically |
| `xdotool.tcz` | Segfaults on Xvesa | the kit's `test-tools/xkeys.c` sends keys with Xlib's `XSendEvent`, which needs no extension (from ultimate-stunts-tcz and crispy-doom-tcz) |
| `mesa-demos.tcz` | Some programs (`array`, `bezier`, `vsraytrace`, `winpos`, ...) need `libglapi.so.0`, which 17.x's Mesa 25 no longer has, and `libXdamage.so.1`, which isn't in its tree | nothing: `glxinfo` and `glxgears` need neither |
| `SDL2.tcz` | Compiled with `-msse` (SDL's configure adds it to every file, with `-mfpmath=387`): 156 `cvttss2si` and 139 `movss`. Stops with "Illegal instruction" on a Pentium II as soon as a program draws (`SDL_RenderCopy`) | sdl2-tcz's replacement: Tiny Core's `compile_sdl2` plus `--disable-assembly` |
| `SDL2.tcz` | No `.dep`: it loads libX11, libXext, libasound, libpulse... with `dlopen`. Not a gap (KMSDRM needs no X), but a program that needs X names them itself | crispy-doom-tcz's `.dep` names `libX11.tcz` and `libXext.tcz` |
| `sdl2_mixer.tcz` | dr_flac's `cpuid` (its FLAC decoder) has no EFLAGS.ID test before it, and it asks for leaf 0x80000001 without checking that the CPU has it: on a 486 without CPUID, "Illegal instruction" at the first FLAC file. Its 22 `lzcnt` are behind that check (read in SDL2_mixer 2.6.2's `src/codecs/dr_libs/dr_flac.h` by crispy-doom-tcz's session; the library has no `pushf`/`popf` at all) | nothing: Crispy Doom opens no FLAC file unless given a music pack in FLAC |
| `sdl2_mixer-dev.tcz` | `.dep` names `opusfile-dev.tcz`, which 17.x doesn't have; its tree (through `mpg123-dev`, `pulseaudio-dev`) is 205 extensions, `gtk3-dev` among them | loaded without its `.dep` (`IMAGE_TCZ`): its `SDL2_mixer.pc` needs only `sdl2` |
| `alsa.tcz` | Can't open ALSA's `default` device, nor `amixer`'s or `alsamixer`'s default control: its `alsa.conf` loads `cards/aliases.conf`, which only `alsa-config.tcz` has ("cannot stat file/directory /usr/local/etc/alsa/cards/aliases.conf", then "Unknown PCM cards.pcm.default", "Invalid CTL sysdefault:0"). Its `.info` says that from tc-5.x on, loading it is sufficient to initialise sound. `hw:0` and `plughw:0,0` work. The fix: `alsa-config.tcz` in its `.dep`, or `cards/aliases.conf` in it (tidepool-tcz; seen again on the kit's example, QEMU's AC97) | play on `plughw:0,0`, or load `alsa-config.tcz` too |
| `alsa.tcz` | `alsaloop` needs `libsamplerate.so.0` (`libsamplerate.tcz`), in neither its `.dep` nor its tree (tidepool-tcz's `deps-scan`, December 20, 2026) | nothing: a test that doesn't run `alsaloop` isn't affected |
| `git.tcz` | 2.52.0: every git program needs `libpcre2-8.so.0` (its `compile_git` passes `--with-libpcre2`), and its `.dep` names `curl.tcz` and `expat2.tcz`, not `pcre21042.tcz` (checked again December 20, 2026) | git-tcz's `git.tcz` lists it; gh-tcz and glab-tcz add `pcre21042.tcz` to their own `.dep` |
| `libzip-dev.tcz` | Doesn't match its own `.md5.txt` on the mirrors (e1a6332f... against 6de78947..., December 8 and 20, 2026) | xournalpp-tcz loads it through `IMAGE_TCZ`, pinned by sha256 |
| `libasound.tcz` | 24 instructions an i486 lacks in `libasound.so.2.0.0` (`movd`, `cmovl`, `cmovle`, `emms`, `packssdw`): dmix's mixing functions. Not a gap: `pcm_dmix_i386.c` reads the `flags` line of `/proc/cpuinfo` and takes them only with `mmx` (16-bit) or `cmov` (24-bit), with plain C ones otherwise (alsa-lib's source). Don't send the draft `deps-scan` writes | nothing |
| `fltk-1.3-dev.tcz` | `fltk-config --ldflags` adds `-Wl,-rpath,/usr/local/lib` (its `DSOLINK`), a RUNPATH a Tiny Core program doesn't need | tidepool-tcz's build.rs takes only the `-L` from it |
| `fltk-1.3.tcz` | `libfltk.so.1.3` (1.3.11) is built without RTTI: it has vtables (`_ZTV`, 71) but no typeinfo (`_ZTI`, none). C++ that derives from its widgets must be compiled with `-fno-rtti`, or the link fails on `typeinfo for Fl_Widget`; `fltk-config --cxxflags` doesn't say so | tidepool-tcz compiles with `-fno-rtti` |
| `alsa-dev.tcz`, `pulseaudio-dev.tcz` | Depend, through `alsa.tcz`, on `alsa-modules-KERNEL.tcz`, which `tce-load` names after `uname -r`: the build machine's kernel, in Docker. Not a gap on a real Tiny Core | loaded without their `.dep` (`IMAGE_TCZ`), with `libasound` and `libpulseaudio` loaded the usual way |
| `imlib2.tcz` | Loaders `gif.so`, `id3.so`, `tiff.so`, `webp.so` need `libgif.so.7`, `libid3tag.so.0`, `libtiff.so.5`, `liblzma.so.5`, `libwebp*.so`, in neither its `.dep` nor its tree (`giflib7`, `libid3tag`, `libtiff`, `liblzma` and `libwebp1` have them) | nothing: `imlib2_grab` writes PNG (the library check's warnings) |
| `mesa-demos.tcz` | `glxinfo` exits with 0 when it finds no GLX visual ("Error: couldn't find RGB GLX visual or fbconfig") | libgl-xlib-tcz's test checks its output, not its exit status |
| `rust.tcz` | Rust 1.89.0 for `i686-unknown-linux-gnu`, which Rust defines as a Pentium 4 (SSE2): its standard library, and so every program it compiles, assumes SSE2. One 107 MB file, plus 33 MB of `llvm19-lib.tcz` and its tree. Its `.dep` has no C compiler, but rustc links with `cc` (not tried on 17.x). Its `.info` says `Title: rustc.tcz` | rust-tcz's replacement made of parts, from rust-i486 (writing-a-package.md, section 1) |
| `binutils.tcz` | `ld`, `objdump`, `strip` and its libraries need `libzstd.so.1`, which its tree (only `flex`) doesn't bring. Hidden in practice: `gcc.tcz`'s tree brings `libzstd.tcz` | nothing: rust-tcz loads it through gcc |
| `mpfr.tcz`, `isl.tcz` | `cmov` with no CPU check (`libmpfr` 319, plus 7 `fcomi`; `libisl` 146): gcc's `cc1` uses both, so compiling C on a 486 can stop with "Illegal instruction". Linking (`cc` running `ld`, as rustc does) doesn't load them | nothing yet: rust-tcz's test only links |
| `cbindgen.tcz` | 0.29.0, built by that `rust.tcz`: 56,151 instructions a Pentium II lacks (`movsd` 43,736: SSE2's), `tcz-scan-sse --cpu pentium2 --stripped`. The only official extension whose `.dep` names `rust.tcz` (17.x's `dep.db`) | nothing yet: it can't be the official dependent rust-tcz's test loads, on a 486 |

The `.dep` rows (`xorg-server`, `bc`, `python3.14`, `sdl2_mixer-dev`,
`alsa`, and SDL2's missing `.dep`) were checked against 17.x's mirror, `.tree` files included, since an extension
can come in through another's dependencies, and so were SDL2's SSE
counts (`tcz-scan-sse --stripped`). `make tc-report`
checked `xorg-server`, `bc`, `python3.14`, `imlib2` and
`sdl2_mixer-dev` again, which added the rows' second sentences, and
`SDL-dev`'s row was corrected: it said `SDL_image.tcz`. The others
come from building libgl-xlib-tcz, ultimate-stunts-tcz,
crispy-doom-tcz and sdl2-tcz.

Tiny Core keeps the build scripts of some extensions on the mirror, in
`tcz/src/`: 16.x has `src/SDL2/compile_sdl2`, 17.x has no `src/SDL2/`.
For a replacement, that script is where to start.

On Xvesa, 17.x's `libGL.tcz` stops at that GLX error before running
any of `mesa.tcz`'s SSE2 code: on a Pentium II with Xvesa it fails
cleanly, with no "Illegal instruction".

Not a gap: `mesa.tcz`'s `.dep` doesn't name `libzstd.tcz`, which
libgallium links, but `elfutils.tcz` and `llvm19-lib.tcz`, which it
does name, bring it (`make tc-report` agrees). It found one that is:
`libdril_dri.so` needs `libgbm.so.1`, from `libEGL.tcz`, which
`mesa.tcz`'s tree doesn't have.

Meta extensions (how-a-tcz-is-made.md, section 7), as Tiny Core makes
them: `Xorg-7.7.tcz` holds one empty `/usr`, so tce-load unmounts it
after loading, but its image has 128 KiB blocks and its `.list` is a
sentence ("Xorg-7.7 meta extension"), not a file list. `compiletc.tcz`
holds a README, so it stays mounted. Neither is a gap that stops
anything.

Not a gap either, most likely: `sdl2_mixer.tcz` shows 22 `lzcnt`.
SDL_mixer 2.6.2's FLAC decoder, dr_flac, emits `lzcnt` with inline
assembly and calls it only when CPUID says the CPU has it
(`drflac__is_lzcnt_supported()`, in `src/codecs/dr_libs/dr_flac.h`).
That every one of the 22 is dr_flac's wasn't checked. A CPU without
`lzcnt` runs it as `bsr`, with a different result and no error, so an
unchecked one would be a silent bug, not a crash.

## .dep lines naming what the mirror doesn't have

Not found by a package: 17.x's `dep.db` (every `.dep` on the mirror)
against its `info.lst`, kernel modules left
out. `tce-load -wi` stops at each, for that extension and for any
whose tree has it.
`make tc-report REPORT_TCZ="..."` writes the drafts.

| The `.dep` of | Names |
|---|---|
| `blueman.tcz` | `startup-notification.tcz` |
| `ecore.tcz`, `python-evas.tcz` | `evas.tcz` |
| `ecore-dev.tcz`, `python-evas-dev.tcz` | `evas-dev.tcz` |
| `gmpc-locale.tcz`, `gmpc-tagedit.tcz` | `gmpc.tcz` |
| `gnutls3.6-dev.tcz`, `libarchive3-dev.tcz` | `nettle3-dev.tcz` |
| `grilo-gir.tcz` | `totem-pl-parser-gir`, without `.tcz` (the mirror has `totem-pl-parser-gir.tcz`; `tce-load` doesn't add it) |
| `libgd-dev.tcz` | `tiff-dev.tcz` |
| `mpd-minimal.tcz` | `audiofile.tcz` |
| `sdl2_mixer-dev.tcz` | `opusfile-dev.tcz` |

## Checking an extension

`make tc-report REPORT_TCZ="foo"`, in any package, runs the kit's
checks on it. By hand:

```sh
url=https://distro.ibiblio.org/tinycorelinux/17.x/x86/tcz   # or another of TC_MIRRORS
wget -q $url/foo.tcz $url/foo.tcz.dep $url/foo.tcz.tree
unsquashfs -l foo.tcz                     # its files
unsquashfs -q -d foo foo.tcz
readelf -d foo/usr/local/lib/*.so* | grep -E 'SONAME|NEEDED'
```

A `NEEDED` library that no extension in `foo.tcz.tree` provides is a
gap (the mirror's `provides.db` says which extension has a file).
