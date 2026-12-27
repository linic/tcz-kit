<!--
SPDX-License-Identifier: GPL-2.0-or-later
SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>
-->

# Testing in QEMU

`make qemu-test` boots the official Tiny Core 17.1 on an emulated
486, loads the package's extensions the way a person would,
and runs the package's test. This page says what happens, what it
proves and what it doesn't. For QEMU itself (emulation versus
virtualization, user and system mode, the monitor, the commands typed
by hand), read qemu-test (a separate repo)
`docs/LEARN-QEMU.md`: the kit's QEMU part comes from there.

## What happens

1. **Tiny Core.** `tcz-get-tinycore` downloads the official `vmlinuz`
   and `core.gz` of `TC_RELEASE` into `cache/`, and accepts them only
   with the pinned sha256.
2. **Dependencies.** `tcz-get-deps` reads the package's `.dep` files
   and `TEST_DEPS`, resolves the whole tree with the mirror's `.tree`
   files, downloads each extension (checked against its `.md5.txt`)
   into `cache/`, and copies them, with their `.dep` files, next to
   the package's extensions. An extension found in one of
   `LOCAL_DEP_DIRS` (yours, not on the mirror) is copied from there
   instead, after the same check, and its `.dep` is followed in turn.
   The emulated machine has no network: everything it needs is on its
   disk.
3. **The disk** (`build/qemu-disk/`, which becomes `/dev/sda`):

   ```
   run.sh          the kit's guest/run.sh
   tcz-x.sh        the kit's guest/tcz-x.sh: functions for a GUI test
   tcz-keys.sh     the kit's guest/tcz-keys.sh: keys typed from outside,
                   pictures of the screen (the console, below)
   tcz-test.env    TCZ_NAME, TCZ_VERSION, TCZ_EXTENSIONS, TCZ_TEST_DEPS,
                   TCZ_LOAD
   extensions/     the package's .tcz and every dependency, with .dep files
   test/           the package's test directory
   ```

   No `tce/` directory: Tiny Core would take it as its own at boot.
4. **The boot** (`tcz-qemu test`): `mke2fs -d` turns the directory into
   an ext2 image without root. An initramfs overlay appended to
   `core.gz` replaces `/opt/bootlocal.sh` with `guest/bootlocal.sh`.
   QEMU boots the kernel directly, with `-accel tcg -cpu 486`, no
   screen, and `tcz_test` on the kernel command line.
5. **Inside Tiny Core**, at the end of the boot, `bootlocal.sh` (as
   root) mounts the disk, makes `/mnt/sda/artifacts/` for `tc`, and
   runs `run.sh` as user `tc` (`tce-load` refuses root), with a login
   environment. `run.sh`:
   - prints the Tiny Core release, the CPU and its flags, and memory;
   - runs `tce-load -i /mnt/sda/extensions/NAME.tcz` for each of the
     package's extensions, which loads the dependencies, mounts each
     image in `/tmp/tcloop/`, links its files into `/`, and runs the
     startup scripts;
   - loads the extensions in `TEST_DEPS` the same way, after the
     package's, so its own `.dep` files are what loaded its
     dependencies;
   - checks with `ldd` that every ELF file of every loaded extension
     finds its shared libraries;
   - with `TEST_LOAD=no`, does none of the three: the script loads the
     extensions itself, from `/mnt/sda/extensions/`;
   - runs the package's `test/run.sh`, with `TCZ_ARTIFACTS` set to
     `/mnt/sda/artifacts`.

   `bootlocal.sh` saves the output to `output.txt` on the disk, and
   copies it to the serial console as it comes. When the test ends, it
   stops whatever `tc` left running (a program on an X server, say),
   writes `exit status: N` last, remounts the disk read-only (it can't
   be unmounted while extensions loaded from it are mounted) and
   powers off.
6. **Back on the host**, QEMU has exited. `debugfs` copies
   `artifacts/` out of the image to `build/qemu-artifacts/`, whatever
   the result, then reads `output.txt`; `tcz-qemu` prints it and exits
   with that status: `make` stops there if the test failed, and
   nothing reaches `release/`.

It takes about 20 seconds for the example package. gh-tcz took between
1 and 5 minutes on a 2-core machine: everything runs on an emulated
CPU, including OpenSSL making a key and gh doing a TLS handshake.

## What it proves

- **Part of the CPU.** With `-accel tcg`, QEMU decides what each
  instruction does, and its `486` refuses `cmov`, `fcomi`, `cmpxchg8b`,
  `fxsave`, `femms` and SSE (measured with `qemu-i386` 8.2.2)
   A program that uses one dies with `Illegal instruction`. It
  runs `rdtsc`, `cpuid`, MMX, the long `nop` (`0F 1F`) and `fisttp`,
  which a real 486 doesn't: for those, the check is `tcz-scan-sse`
  (its `i486` level flags them). `QEMU_CPU=pentium2` is the
  ThinkPad 560Z's CPU (qemu-test's `docs/CPU-MODELS.md` has the
  measurements).
- **The real tce-load**, with loop mounts and symlinks, as on any
  Tiny Core, rather than a copy that works in a container.
- **The `.dep` files**: tce-load finds the dependencies only through
  them, and the library check catches a missing one, in the package
  or in Tiny Core's own extensions (it found `git.tcz` missing
  `pcre21042.tcz`).
- **The startup scripts** run as they would at boot, as root, after
  the dependencies' scripts.
- Whatever the package's test checks, as user `tc` with a normal
  login environment.

## What it doesn't

- **Code that didn't run.** A clean run proves the code it executed
  has no SSE. `tcz-scan-sse` looks at every instruction, run or not:
  use both.
- **A real 486.** The 486 model is QEMU's idea of one: see above for
  what it runs that a 486 doesn't. Tiny Core's own `libc.so.6`,
  `libm.so.6` and `libgcc_s.so.1` also hold a few Pentium Pro
  instructions (`cmov`, `fcmov`, `fucomi`) that rust-i486's
  `check-i486.sh` found, outside what its tests ran. Only a 486 can
  say. It has to be a 486DX: rust-i486's README says Tiny Core's kernel has
  no FPU emulation.
- **An original Pentium.** `QEMU_CPU=pentium` (QEMU calls it a
  Pentium MMX: `-cmov mmx` in the test's CPU line) refuses `fucomi`
  (Go programs die on it) and `cmov`, `fxsave` and SSE, as measured
  with `qemu-i386` 8.2.2; it runs `cmpxchg8b`, `rdtsc`, `cpuid`, MMX
  and the long nop. For i586, the check is `tcz-scan-sse --cpu i586`.
- **A 64 MB machine.** The official kernel needs about 80 MB to unpack
  its 14 MB `core.gz`. The 560Z boots a trimmed Tiny Core
  ([tcl-core-560z](https://github.com/linic/tcl-core-560z)) in 64 MB;
  qemu-test can boot that one, to measure a program on it.
- **Speed.** The emulated CPU runs as fast as the host can emulate,
  not at 300 MHz. `QEMU_EXTRA = -icount shift=N` (config.mk, or on
  the command line) ties the guest's clock to the instructions it
  runs, 2^N ns each: with `shift=2`, a program's own timing reads as a
  CPU of 250 million instructions a second, and `shift=3` 125 million
  (1991-tcz measured its frame rate that way). Memory and video
  memory are not modelled: the real machine is slower than that. The
  host's own speed only changes how long the test takes.
  `QEMU_EXTRA` takes any options of `qemu-system-i386`'s, after the
  kit's, split on spaces; not `-accel`, which tcz-qemu refuses.
- **The network**, unless you ask for it: `make qemu-test
  QEMU_NETWORK=user` adds an emulated network card behind QEMU's NAT,
  so the guest can reach the internet (and `tce-load -wi` works in
  `make qemu-shell`). Packages' tests should still pass without it.
  For machines that talk to each other, `make qemu-test-peers`
  (below) puts several guests on one network of their own.
  The guest's connections leave through the build machine's: QEMU's
  NAT opens them from the host, and 10.0.2.2 is the host's
  127.0.0.1. So whatever the build machine's network does, the guest
  gets too. Behind a proxy that intercepts TLS, a guest program that
  checks certificates sees a chain ending in the proxy's CA ("self-
  signed certificate in certificate chain") and refuses it; for that
  run, add the proxy's CA to the guest's bundle (Tiny Core's is
  `/usr/local/etc/ssl/certs/ca-certificates.crt`, from
  `ca-certificates.tcz`; it may be a link into that extension's
  read-only mount, so write a new file in its place, as rust-tcz's
  test/registry.sh does) in the test script, from a file in
  `TEST_FILES`, and say in the results that the chain checked was the
  proxy's, not the site's (rust-tcz's `crates-io-test` does this).
- **Copy mode** (`copy2fs.flg`, `tce-load -ic`): the test uses the
  default, loop mounts.

## Files and screenshots from the test

The test leaves what you should see afterwards in `$TCZ_ARTIFACTS`:
screenshots, a program's log, a file it wrote. `tcz-qemu` copies the
directory to `build/qemu-artifacts/` after every run, failed ones
included, emptied first. The example package leaves its greeting
there. Its free space is about half of what the test disk holds,
plus 16 MB.

For a program with a GUI, `guest/tcz-x.sh` (on the disk as
`/mnt/sda/tcz-x.sh`) starts Xvesa and takes screenshots into
`$TCZ_ARTIFACTS` with `imlib2_grab`, as the emulated Pentium II drew
them (writing-a-package.md, section 5, has a test that uses it):

```
build/qemu-artifacts/
  xvesa.log          Xvesa's messages
  foo-started.png    tcz_wait_for_picture foo-started 120
  foo-menu.png       tcz_screenshot foo-menu
  foo.log            what the test saved of foo's output
```

When the test runs past `QEMU_TIMEOUT`, `tcz-qemu` asks QEMU itself
for a picture of the emulated screen before stopping it:
`build/qemu-artifacts/qemu-timeout.png`. A hung program can't take
its own screenshot, but QEMU's graphics card still shows what's on
the screen, X or the text console. Screenshots the test took before
it hung come back too: `tcz-x.sh` writes each one to the disk
(`sync`) as soon as it's taken. Other files may come back incomplete
or empty: the machine is stopped, not shut down.

## Another script: TEST_SCRIPT

`make qemu-test TEST_SCRIPT=test/tour.sh` runs `test/tour.sh` in
place of `test/run.sh`, after the same loads and the same library
check, with the same `TCZ_*` variables (and `TCZ_TEST_SCRIPT`, its
name): a demo, or one section of a long test, without editing the
committed one. The script can be anywhere on the host: `qemu-disk`
copies it into the disk's `test/`, next to the test's own files and
`TEST_FILES`, and the guest runs it from there by its name, so it
finds `xkeys` and the rest where `run.sh` would. The output's section
line says which ran (`== test/tour.sh`). `qemu-test-alone` takes it
too. Set it on the command line: in `config.mk` it would replace the
package's test for every build, release included.

## One more boot: make qemu-boot

A package sometimes needs a boot the main test can't be: another CPU
(an official dependent built with SSE2, on QEMU's `n270`), a network
(`QEMU_NETWORK=user`, for a program that downloads), more test
extensions, another script. `make qemu-boot` boots once more what's
already built, the way `qemu-test-alone` boots an extension, with the
settings of its command line:

```sh
make check   # or make test: qemu-boot builds nothing
make qemu-boot BOOT=rust BOOT_DIR=build/qemu-dependents \
  QEMU_CPU=n270 TEST_DEPS=cbindgen TEST_SCRIPT=test/dependents.sh
```

- `BOOT` names one or more of `EXTENSIONS`; each gets a boot of its
  own, with that extension, what its `.dep` brings (the package's
  other extensions from `build/out/`, checked against their
  `.md5.txt`) and `TEST_DEPS`. A meta extension brings the whole
  package. The script sees `TCZ_ALONE` set to it, as in
  `qemu-test-alone`.
- Results go to `BOOT_DIR/<extension>/` (`build/qemu-boot/` by
  default): `serial.log`, `artifacts/`, the disk, and
  `test-deps.dep`, the list of `TEST_DEPS` it used. Give each kind of
  extra boot its own `BOOT_DIR`, so one doesn't overwrite another.
- It builds nothing and boots nothing else first: it fails, saying so,
  if an extension of the package isn't in `build/out/`. `TEST_FILES`
  are its prerequisites, so a file with a rule is made if it's out of
  date, and one that the package writes just before the boot (a
  server's address) only has to exist.
- Every setting can change: `QEMU_CPU`, `QEMU_RAM`, `QEMU_NETWORK`,
  `QEMU_TIMEOUT`, `QEMU_BOOTCODES`, `QEMU_EXTRA`, `QEMU_AUDIO`,
  `TEST_DEPS`, `TEST_SCRIPT`, `TEST_FILES`.

In a package's Makefile, an extra test is a target that depends on
what must come first, and runs the boot in a make of its own, with
`$(MAKE)`, so the command line's settings reach it whatever
`config.mk` says:

```make
dependents-test: qemu-test-alone
	$(MAKE) --no-print-directory qemu-boot BOOT=rust BOOT_DIR=$(BUILD_DIR)/qemu-dependents \
	  QEMU_CPU=n270 TEST_DEPS=cbindgen TEST_SCRIPT=test/dependents.sh
test release: dependents-test
```

`make test` (or the release) then builds and boots everything once,
and the extra boot after it. Don't call `make -o qemu-test
qemu-test-alone` for this, nor write `build/test-deps.dep` yourself:
each alone boot writes its own list, and that file is `qemu-disk`'s
alone (docs/decisions.md, 28).

## The console: QEMU_BOOTCODES and tcz-keys.sh

Some programs draw on the console instead of X: on the framebuffer
(`/dev/fb0`), or as text on a virtual terminal. Two things let the
test reach them, and both work for any test:

```sh
make qemu-test QEMU_BOOTCODES=vga=788 TEST_SCRIPT=test/console.sh
```

- **`QEMU_BOOTCODES`** adds Tiny Core boot codes to the kernel's
  command line, after the kit's, for every boot (`qemu-test`,
  `qemu-test-alone`, `qemu-video`, `qemu-shell`). `vga=788` asks for
  an 800x600, 16-bit VESA mode: QEMU's own loader reads it from the
  command line, as a boot loader would, the kernel's vesafb takes the
  mode, and the console is drawn on `/dev/fb0` (`root:staff 660` on
  Tiny Core 17.1, so tc draws on it with no sudo). Other codes:
  `vga=785` (640x480x16), `vga=791` (1024x768x16), or any of Tiny
  Core's own (`lang=`, `kmap=`). `console=` can't be set: the kit's
  `console=tty0 console=ttyS0` is how the test's output reaches the
  serial log.
- **`guest/tcz-keys.sh`** (on the disk as `/mnt/sda/tcz-keys.sh`)
  types on the emulated machine's keyboard, from outside, as a person
  would, and takes pictures of its screen:

  ```sh
  # shellcheck source=/dev/null
  . /mnt/sda/tcz-keys.sh
  tcz_console_ready || exit 1         # tc's shell on tty1, up to 30 s
  tcz_type "foo --console > /tmp/foo.log 2>&1"
  tcz_keys ret                        # QEMU's key names
  tcz_screendump foo-started          # build/qemu-artifacts/foo-started.png
  tcz_keys s:1500 esc                 # s held 1.5 s, then Esc
  ```

  The keys go to whatever has the keyboard: at first tty1, where Tiny
  Core logged tc in, at a prompt; then the program typed there, which
  runs on tty1 as its terminal, not under the test's shell. So the test
  learns what the program did from what it writes, a log above, and
  waits for its lines. `tcz_keys` takes QEMU's names for keys (`ret`,
  `esc`, `spc`, `tab`, `up`, `f1`, `a`, `shift-a`, `ctrl-c`,
  `ctrl-alt-f2`), or X's (`Return`, `Escape`, `Control+c`: "One name
  for a key", below), each held 100 ms or `:HOLD` ms; `tcz_type` types
  ASCII text as on a US keyboard, Shift where it's needed, no Return.
  `tcz_screendump NAME` is QEMU's own picture of the screen, like the
  timeout's: the text console, the framebuffer or X, whatever the
  graphics card shows. Each returns when it's done, about 5 keys a
  second.

How: `tcz-qemu test` gives the machine a second serial port (COM2, the
guest's `/dev/ttyS1`), on two named pipes like the monitor's, and
`guest/bootlocal.sh` hands it to tc in raw mode. Each function writes
a request on it (`key ret`, `text ...`, `screendump NAME`) and waits
for the answer: tcz-qemu types the keys with QMP's `send-key` (QEMU's
machine protocol, on a third pair of pipes), the emulated PS/2
keyboard's own, so the kernel gets them as from a real keyboard, in
any mode (a game that switches the keyboard to raw key codes gets
them too), reads QEMU's answer to each, then answers `ok`. A key name
QEMU doesn't know fails: the function returns 1 and the test's output
has QEMU's reason, `(error: QEMU didn't type 'retrun': Parameter
'data' does not accept value 'retrun')`. In a text, nothing after
that key is typed.

xkeys (X only, sent to a window by its name, mouse included) stays the
tool for X programs; `tcz_keys` there goes to whichever window X gives
the keyboard. tests/console (`make check`) boots the example with
`vga=788`, types a command at tty1 with QEMU's names and another with
X's, and checks that `retrun` fails. 1991-tcz's console round trip
(Enter at a computer hands the framebuffer to bash, `exit` takes it
back) runs this way.

## One name for a key: lib/keys.tsv

QEMU and X name keys differently: Enter is `ret` to QEMU and `Return`
to X, Escape `esc` and `Escape`, the space bar `spc` and `space`. A
test that uses both `tcz_keys` (the console) and xkeys (X) would have
to know two lists. `lib/keys.tsv` is one table of the keys whose names
differ, X's name then QEMU's, a line each:

```
# KEYSYM   QEMU
Return     ret
Escape     esc
space      spc
Prior      pgup
Control_L  ctrl
```

Both sides read it, so either name works in either place:

- `tcz_keys Return`, `tcz_keys Control+c`: tcz-qemu turns X's names
  into QEMU's before `send-key` (`Shift`, `Control` or `Ctrl` and
  `Alt` before a `+` too).
- `xkeys foo ret esc ctrl-d`: a key that isn't an X keysym is looked
  up by its QEMU name, and a QEMU modifier can come before a `-`.
  `qemu-disk` puts the table on the test disk (`/mnt/sda/keys.tsv`)
  and `guest/run.sh` exports `TCZ_KEYS_TABLE` with its path, which
  xkeys reads. `up` alone is the Up arrow; `up:X,Y` is still the
  mouse's release.

A key whose two names are the same (`a`, `1`, `minus`, `comma`,
`slash`) needs no line. To add one that differs: X's keysym, as `xev`
names it (or `/usr/include/X11/keysymdef.h` without its `XK_`), then
QEMU's, from the list in QEMU's `qapi/ui.json` (`QKeyCode`). The first
line with a name wins, so `Prior` and `Page_Up` both give `pgup`, and
`pgup` gives `Prior` back. tests/console and tests/xkeys check names
from it.

## Several machines: make qemu-test-peers

A program that talks to other machines (a game's multiplayer, a
client and its server) can be tested against itself on one guest,
over `127.0.0.1` and `::1`, but that never sends a datagram through a
network card. `make qemu-test-peers` boots several guests on one
emulated Ethernet, runs a script on each, and fails if any fails:

```sh
make qemu-test-peers PEERS_TEST_SCRIPT=test/peers.sh             # 2 guests
make qemu-test-peers PEERS_TEST_SCRIPT=test/peers.sh QEMU_PEERS=3
```

- **The network.** Each guest gets an e1000 card on a QEMU socket
  network: one multicast group on the host's loopback, a group and
  port picked at random for each run, so two runs at once don't meet.
  Nothing leaves the host and no root is needed. Guest N is
  `10.0.50.N/24`, set by `bootlocal.sh` before the test (no DHCP:
  the `nodhcp` boot code). With the ipv6 module (add
  `ipv6-netfilter-$(TC_KERNEL_RELEASE)` to `TEST_DEPS`, as for `::1`)
  it is also `fd50::N/64`, and `TCZ_PEERS_IPV6` is `yes`; without it,
  the output says `IPv4 only` and `TCZ_PEERS_IPV6` is empty. Before
  the script, every guest waits for the others, then pings each at
  each of its addresses: a network that doesn't work fails there, not
  in the package's test.
- **The script.** `PEERS_TEST_SCRIPT` runs on every guest, from the
  test disk's `test/` like `TEST_SCRIPT`, with `TCZ_PEER` (this
  guest's number, from 1) and `TCZ_PEERS` (how many) in its
  environment. It decides from `TCZ_PEER` what to do: guest 1 the
  server, guest 2 the client. `/mnt/sda/tcz-peers.sh` has the
  helpers:

  ```sh
  # shellcheck source=/dev/null
  . /mnt/sda/tcz-peers.sh
  server=$(tcz_peer_ipv4 1)           # 10.0.50.1; tcz_peer_ipv6 1: fd50::1
  if [ "$TCZ_PEER" = 1 ]; then
    foo --listen 7000 > /tmp/foo.log 2>&1 &
  fi
  tcz_peers_wait listening            # every guest gets here first
  [ "$TCZ_PEER" = 1 ] || foo --connect "$server" 7000
  ```

  `tcz_peers_wait NAME [SECONDS]` is the only way the guests keep in
  step: it returns when every guest has called it with NAME, and
  fails if a guest's test ended before getting there (that guest's
  failure is then the one to read). It goes through the same second
  serial port as `tcz_keys`: the host keeps a file per guest and
  name, and answers when all are there. Use it before the first
  packet (everyone listening) and after the last (everyone done), not
  sleeps: the guests boot at different speeds.
- **What comes back.** `build/qemu-peers/peer-N/`, a directory per
  guest: `output.txt` (also printed at the end, guest by guest),
  `serial.log`, `artifacts/` (its `$TCZ_ARTIFACTS`). `make
  qemu-video-peers` also makes one video of all their screens ("A video
  of several machines", below).
- **The cost.** Each guest is a whole QEMU, with `QEMU_RAM` each: two
  guests of 160 MB need 320 MB on the host, and the emulation's CPU
  time twice. They share the disk's contents, not the disk: each
  boots its own copy.
- **In the release.** `PEERS_TEST_SCRIPT` in `config.mk` makes
  `make test` and `make release` run it too, after `qemu-test`. On
  the command line, it runs once.

Guidelines, from the kit's tests and 1991-tcz's:

- Name every address by guest number (`tcz_peer_ipv4 2`), not by a
  literal: the numbering is the kit's to keep.
- A reply comes from the sender's address in the family it was sent
  over: a guest that sends to `fd50::1` is heard from `fd50::2`, not
  `10.0.50.2`. Check for that address, it's what proves the family.
- Mix the families when the program takes both: one guest reached
  over IPv4, the other over IPv6, as 1991-tcz's `test/peers.sh` does.
- Ping first is the kit's: a package's script starts on a working
  network, and its failures are its own.
- The guests' clocks aren't in step and their speeds differ: wait
  for lines in logs (with a timeout) and meet with `tcz_peers_wait`,
  never count on time.
- Screenshots of one guest can show what another did (1991's b sees a
  walk): compare them on the build machine afterwards, where
  ImageMagick can crop out what moves by itself; `cmp` in the guest
  only says whether anything changed.

tests/peers (`make check`) runs the example on 3 guests with IPv6,
each sending a UDP datagram to the others over both families with
busybox's `nc`, then on 2 without it, recorded.

## A video of the test: QEMU_RECORD and make qemu-video

```sh
make qemu-video                                 # the whole test
make qemu-video TEST_SCRIPT=test/tour.sh QEMU_RECORD_START="== test/"
```

runs `qemu-test` while QEMU takes a picture of the emulated screen
8 times a second (`QEMU_RECORD_FPS`), from outside, through the monitor
`tcz-qemu` already drives (`screendump`, as for the timeout's picture),
into `build/qemu-frames/`:

```
frame-000001.png ...   the screen: the text console (720x400), or X
frames.txt             "SECONDS FILE": when each frame was taken
chapters.txt           "SECONDS TITLE": the serial log's "== " lines,
                       guest/run.sh's sections and the test's own
```

then, if the machine has ffmpeg, `bin/tcz-video` makes
`build/qemu-video.mp4`: each frame shown for as long as it was on the
screen, every frame scaled to the largest (the text console's frames
on black around them), 25 frames a second, H.264, with the chapters,
which players list (VLC: Playback, Chapter). The video is made when
the test fails too, and the target fails then. Without ffmpeg the
frames stay, and `tcz-video build/qemu-frames out.mp4` makes the video
later, on any machine that has it.

- `QEMU_RECORD_START` waits for a text of the serial log before the
  first picture: `== test/` leaves out the boot and the loads. The
  section the first frame is in becomes the first chapter, at 0.
- Without it, the recording begins with the boot, whose chapter is
  `boot`. It also takes in the sections right after it that last less
  than 1.5 s: `run.sh` prints a few at once (`machine`, then others
  with `TEST_LOAD=no`), and the serial log gets them together or in two
  lots a second apart, so which one lasted that second is luck.
- `QEMU_VIDEO_END` stops the video at a section. The recording goes on
  until the machine powers off, so a test on X ends with the text
  console, and with checks nobody needs to watch. Print a section where
  the part worth showing ends, `echo "== the end"`, before the last
  checks, and set `QEMU_VIDEO_END="== the end"`. A test that fails
  before it gets the whole video, and `tcz-video` says so.
- `QEMU_VIDEO_CROP=448x480` keeps a window that size in the middle of
  the screen, where a program centres it with no window manager;
  `448x480+0+0` counts from the top left corner.
- Both only choose what the video shows: `build/qemu-frames/` has all
  the frames, so `tcz-video --end TEXT --crop SIZE build/qemu-frames
  out.mp4` tries other values without booting again.
- The times are the host's, taken when each picture was asked for. A
  busy host takes fewer than 8 a second; the video keeps the real
  times, so it shows the test at the speed it ran in QEMU, which is
  not the speed of a real machine (see "Speed" above).
- Disk: QEMU's PNGs are small, because the screens are flat colours.
  1991-tcz's 90-second tour on Xvesa at 800x600x16 took 690 frames of
  6 KB on average (14 KB at most), 4.3 MB in `build/`, and made a
  0.5 MB MP4. At 8 a second, a 4-minute test is about 2,000 frames.
- What it costs the test: each picture pauses the emulated machine
  while QEMU encodes the PNG. On that tour, frames came 130 ms apart
  instead of 125: about 5 ms each. A test that measures its own speed
  (a benchmark) should run without it.
- Only the main boot is recorded, not `qemu-test-alone`'s.

### A video of several machines: make qemu-video-peers

```sh
make qemu-video-peers QEMU_PEERS=4 PEERS_TEST_SCRIPT=test/peers.sh \
  QEMU_RECORD_START="== the table" QEMU_VIDEO_END="== the end" QEMU_VIDEO_CROP=552x584
```

runs `qemu-test-peers`, records every guest in
`build/qemu-peers-frames/peer-N/`, and makes one
`build/qemu-peers-video.mp4`: the screens side by side, two in a row
for 2 to 4 guests, three for 5 to 9, so one sees what a machine does and
what the others see of it. The chapters are the first guest's.

- **The screens are in step.** Each recording begins when its own
  serial log shows `QEMU_RECORD_START`, up to a second after the guest
  printed it (scacchiaquattro-tcz's four were 0.8 s apart, and a move
  reached one screen before it was made on another). But one host wrote
  every frame, so `tcz-video` reads the dates of the first ones, and
  begins the video when the last recording does. To make the video
  elsewhere, copy the frames with their dates: `cp -a`, or `tar`.
- Put `tcz_peers_wait` just before the section `QEMU_RECORD_START`
  names, so the guests get there together: what comes before the last
  one's first frame isn't in the video.
- It lasts until the first of them reaches `QEMU_VIDEO_END`, or stops.
- Each guest is recorded on its own: 8 pictures a second of four guests
  are 32 for the host to take. If it falls behind, the video shows fewer
  pictures at their right times; a lower `QEMU_RECORD_FPS` leaves the
  guests more of the processor.

## Sound: QEMU_AUDIO = wav

With `QEMU_AUDIO = wav` in config.mk, the emulated machine has an AC97
sound card, and QEMU writes what the guest plays on it to
`build/qemu-audio.wav` on the host (each `TEST_ALONE` boot: its own
`audio.wav`), emptied before each boot. The guest needs ALSA:
`alsa` in `TEST_DEPS` (or the package's `.dep`) brings
`alsa-modules-KERNEL.tcz`, whose `snd-intel8x0` udev loads as soon as
the modules are there. The file is QEMU's format whatever the guest
plays, 44100 Hz, 16-bit stereo, and grows only while the guest plays.
`bin/tcz-wav-check FILE` says how long it is, how much of it isn't
silent and its peak, and fails on silence (`--min-seconds S` for
more); writing-a-package.md ("More checks") shows a check that runs
after the test.

Tiny Core's `alsa.tcz` can't open ALSA's `default` device without
`alsa-config.tcz` (official-extensions.md): play on `plughw:0,0`, or
load `alsa-config` too. On the example, with `alsa` in `TEST_DEPS`,
`aplay -D plughw:0,0` played a 441 Hz square wave for a second, and
the WAV on the host held that second, peak for peak.

A test that sets the mixer (`amixer -D hw:0`) waits for ALSA to open
the card, not for `/proc/asound/cards` to list it: the card shows
there a moment before ALSA can open it, and `amixer` then fails with
"Cannot get card index for 0" (tidepool-tcz, five runs of five on
December 20, 2026). Wait until `amixer -q -D hw:0 info` succeeds, up
to 20 s, and check that it did. `aplay -D plughw:0,0` without a mixer,
as the example does, doesn't meet it.

Tiny Core 17.x's `alsa.tcz` has `alsaloop`, which needs
`libsamplerate.so.0`, and its `.dep` doesn't bring `libsamplerate.tcz`:
`deps-scan` warns about it (official-extensions.md). A test that
doesn't run `alsaloop` isn't affected.

## Kernel modules: TC_KERNEL_RELEASE

A `.dep` names a kernel module extension `NAME-KERNEL.tcz`, and
`tce-load` puts the running kernel's release for `KERNEL`. The kit does
the same with `TC_KERNEL_RELEASE` (17.1's `6.18.35-tinycore`, next to
`TC_KERNEL_SHA256`, and `make tinycore` checks the kernel file says
it): `tcz-get-deps` downloads `alsa-modules-6.18.35-tinycore.tcz`, and
`tcz-scan-deps` reads the mirror's `dep.db` that way. Change it with
the kernel's pin.

## Another system: TC_BOOT_SOURCES

Modules load only into the kernel they were built for, so a package
of module extensions for a kernel that isn't Tiny Core's (millicore's
`7.3.9-millicore`) can't be tested on the official kernel. With
`TC_BOOT_SOURCES`, `make tinycore` gets another system's files
instead, with `bin/tcz-get-boot`, from a file of pinned downloads in
core-kit's `sources.txt` format:

```
# FILE SHA256 URL [MIRROR...]
vmlinuz    92f1...  https://gitlab.com/linichotmailca/millicore/-/releases/17.1-1/downloads/vmlinuz
rootfs.gz  b11a...  https://gitlab.com/linichotmailca/millicore/-/releases/17.1-1/downloads/rootfs.gz
modules.gz c5de...  https://gitlab.com/linichotmailca/millicore/-/releases/17.1-1/downloads/modules.gz
```

`vmlinuz` is the kernel; the other lines, end to end in their order,
are `core.gz`, which Linux unpacks one gzipped cpio archive after the
other, as a boot loader given `initrd=rootfs.gz,modules.gz` does. The
files go in their own cache folder (`cache/boot-` and the file's
path), and every test boots them as it would the official ones. Set
`TC_KERNEL_RELEASE` to that kernel's release with it (`make tinycore`
checks the kernel says it), and `QEMU_CPU` to what the kernel needs
(`pentium` for 7.3). Everything else still comes from Tiny Core's
mirror: the system has to be made like Tiny Core 17.1 (tce-load,
`/opt/tcemirror`, the same extensions). kernel-modules-tcz uses it.

## make test

`make test` runs both boots, `qemu-test` then `qemu-test-alone`.
Without the kit's phony target, make would take the package's `test/`
directory for that target, up to date, and do nothing.

A `test/run.sh` that isn't executable (a new file, or one git keeps
without the bit) runs with `sh`, with a warning from `qemu-disk` and
from the guest; `chmod +x` it and `git add` it.

## Looking around: make qemu-shell

```sh
make qemu-shell
```

boots the same Tiny Core with the same disk, but interactively, in
your terminal (its serial console): you're logged in as `tc`, the disk
is mounted at `/mnt/sda`, nothing has run. Try:

```sh
tce-load -i /mnt/sda/extensions/gh.tcz
/mnt/sda/run.sh          # the whole test, as qemu-test runs it
sudo poweroff            # leave (or Ctrl-a then x)
```

## Tiny Core's mirrors

The kernel, `core.gz` and every extension come from `TC_MIRRORS`, the
HTTPS mirrors Tiny Core's `https-mirrors.tcz` lists, tried in its
order: a mirror that doesn't serve a file, or serves bytes that don't
match, is passed over and the next one tried. What's trusted is not
the mirror: the kernel and `core.gz` must have their pinned sha256,
and each extension must match its `.md5.txt`, whose `.dep` and
`.tree` then come from the same mirror.

A mirror's `.md5.txt` only catches a broken download. A mirror a sync
behind serves an old file with a matching old `.md5.txt`: on December
20, 2026, distro.ibiblio.org (the first), both sunsite.icm.edu.pl
mirrors and mirrors.163.com served 17.x's openssl 3.5.2 and gnupg
2.1.9, where Tiny Core's own site had 3.5.9 and 2.5.24, and the old
gnupg.tcz has no `gpg`. So `tcz-get-deps` also reads Tiny Core's own
list of every extension's md5, `md5.db.gz`, from `TC_REFERENCE` (Tiny
Core's own site), once a run, and passes over a mirror whose
`.md5.txt` says otherwise:

```
tcz-get-deps: passed over: https://distro.ibiblio.org/tinycorelinux/17.x/x86/tcz has another gnupg.tcz than Tiny Core's own site (md5 6bb9dc4d..., not 256481fb...): behind, or ahead
```

A cached copy that isn't the current one is downloaded again. The
list comes over plain HTTP, which is enough for what it does: it can
only make a mirror refused, never make bytes accepted that don't match
the mirror's own `.md5.txt`. If it can't be read, `tcz-get-deps` warns
and goes on as before; `TC_REFERENCE=` (empty) turns the check off,
for a local copy of the tree, say. The compile images' own `tce-load
-wi` is the image's business, not this check's. Tiny Core's own site,
`repo.tinycorelinux.net`, serves plain HTTP only; `TC_HTTP=yes` adds
it after the others. `TC_MIRRORS="file:///srv/tinycore"` points the
kit at a local copy of the tree (the same paths: `17.x/x86/tcz/`,
`17.x/x86/release/distribution_files/`).

If every mirror fails from one build machine, try one by hand
(`curl -I https://distro.ibiblio.org/tinycorelinux/17.x/x86/tcz/info.lst`)
before deciding the QEMU test can't run there: a proxy may let some
hosts through and not others.

## When it fails

- **A test line says FAILED**: the package's test or the library
  check found a problem; the lines above it say what.
- **"no output.txt on the disk: run.sh didn't run"**: Tiny Core didn't
  get that far. The last lines of the serial console are printed:
  a kernel panic, a missing disk, `bootlocal.sh` not running.
- **"timed out"**: the guest hung, or the test takes longer than
  `QEMU_TIMEOUT` (900 s); the serial console's last lines say where.
  They include the test's own output up to then: `bootlocal.sh` copies
  it there as it comes. `build/qemu-artifacts/qemu-timeout.png` shows
  the screen at that moment.
- To see more, `make qemu-shell`, then run `/mnt/sda/run.sh` yourself.
