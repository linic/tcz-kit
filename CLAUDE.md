<!--
SPDX-License-Identifier: GPL-2.0-or-later
SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>
-->

# CLAUDE.md

Notes for working on this repository.

The kit aims at Tiny Core's i486 rule (docs/decisions.md, 14):
tcz-scan-sse's default level is i486, QEMU_CPU is 486, DEPS_SCAN_CPU
is i486.

## What this is

The generic part of making Tiny Core extensions: scripts in bin/,
orchestrated by tcz.mk, which package repositories include (with this
repository as a git submodule in kit/). Read README.md, then
docs/how-a-tcz-is-made.md and docs/decisions.md.

## Conventions

- tcz.mk holds every setting; scripts take them as positional
  arguments and never hard-code versions, paths or hashes.
- `TC_MIRRORS` (tcz.mk) is Tiny Core's list of HTTPS mirrors, from
  `https-mirrors.tcz`: core-kit's `bin/core-fetch` and README, and the
  Docker repositories' `tools/tc-mirrors.sh`, have the same list. Change
  the four together.
- `changelog.txt`: the kit's own, one line per release, the newest
  last, ending with the version (tcz-changelog's format, as a
  package's `info/changelog.txt` and core-kit's `changelog.txt`).
- `bin/tcz-make-pointer` is tcz-pointer-mirror's `tools/make-pointer.sh`
  (decisions.md, 36): change it there, then copy it here, changing
  only its header and its name. It keeps its own `die`, not
  lib/common.sh.
- The eight files shared with core-kit (README, "Shared with
  core-kit") are core-kit's: change them there, then copy them here.
  `make shared-test` compares them with `../core-kit`. Their comments
  name no section of either kit's docs/decisions.md.
- One job per script. Each starts with its licence header (below) and a
  comment block saying what it does, why, where it runs and what it
  needs, then `set -eu` (except the guest scripts, which must reach
  their end), sets PROG and sources lib/common.sh.
- POSIX sh. The scripts that make and check .tcz files (changelog,
  normalize, squash, companions, check) must also run under busybox
  ash and applets: they may be used inside Tiny Core. So must
  tcz-crates list and vendor, which run inside the compile image.
<!-- REUSE-IgnoreStart -->
- Licence headers (README, "Licence"): a file linic writes starts
  with `SPDX-License-Identifier: GPL-2.0-or-later` and
  `SPDX-FileCopyrightText: YEAR linic <linic@hotmail.ca>`, after a
  shebang or parser directive (in an HTML comment in Markdown, a
  `.\"` comment in a man page). Data with no comment syntax, or one
  Tiny Core's tools would read (`.dep`, `.info.in`, change logs,
  dotfiles), is covered by `REUSE.toml`. Someone else's code keeps its
  own licence and copyright lines, and says what linic changed and
  when. `make lint` runs `reuse lint`.
<!-- REUSE-IgnoreEnd -->
- Comment every QEMU and mksquashfs option where it's used. The
  repository is meant for learning.
- Downloads go to cache/ (Tiny Core's files from `TC_MIRRORS`),
  generated files to build/, results to release/; all three are
  ignored by git. Nothing a build does edits a tracked file.
- `make check` (shellcheck and reuse lint, shared-test against
  ../core-kit, the tcz-scan-sse, tcz-get-deps, tcz-crates, tcz-fetch,
  tcz-git, tcz-sources, meta, xkeys (Xvfb) and tcz-video (ffmpeg)
  tests, then the example package built, tested in QEMU twice (all,
  and one extension alone) and released from scratch, and recorded
  once with another guest script, then on its console, on 3 and 2
  guests at once, xkeys on Xvesa (compiled in TC_IMAGE, and in
  TC_IMAGE_CHECK when set), compare-bases, pushing to two hosts and
  publishing) must pass before committing. The xkeys and tcz-video tests skip, with a line, without
  their tools: install them (gcc, libx11-dev, xvfb, ffmpeg) to run
  them; the Xvesa test and compare-bases' compile skip without Docker.
- The sources archive (tcz-sources, decisions.md, 18) must stay
  reproducible: sorted, root owners, normalized modes, every date the
  change log's epoch, gzip -n. Its tracked files come from the working
  copy.
- Package repositories that use the kit are named NAME-tcz, after the
  program, in lowercase. The extension takes Tiny Core's name for it
  (the mirror's info.lst), or the program's name when Tiny Core has
  none; a rebuild of an official extension keeps the official name and
  must be a drop-in replacement. A variant (built from upstream) or a
  split (some official files, unchanged) sits beside an official
  extension: the official name plus a suffix, and a repository named
  after it, e.g. libgl-xlib-tcz makes libGL-xlib.tcz. For X programs,
  Xvesa first (docs/writing-a-package.md, section 1; docs/decisions.md,
  6 and 7). No name carries "i586" or "i486".

## Things that are easy to break

- Always `-accel tcg` in QEMU: with KVM, SSE runs whatever -cpu says.
- QEMU's 486 (8.2.2) refuses cmov, fcomi, cmpxchg8b, fxsave, femms and
  SSE, but runs rdtsc, cpuid, MMX, the long nop and fisttp: a real 486
  doesn't. A passing QEMU test says nothing about those; the i486 level
  of tcz-scan-sse does. Measure again after a QEMU upgrade, with a
  test program per instruction (tests/scan-sse/instructions.s has them).
- tcz-scan-sse's allowlist takes `*` for any characters in a name (a
  name can't start with one), for names with a hash that changes at
  each build: Rust's v0 names (the default since 1.97) have it in the
  middle, `_RNvNtNtCs*_10std_detect6detect5cache21detect_and_initialize`.
  A pattern is as wide as it's written: keep it to one function. cpuid
  and rdtsc are flagged at i486: allowlist only what tests for them
  first, or say in the line that it's a limit. Rust's std_detect does
  NOT test for cpuid first up to rust-i486 1.99.1, and does from
  1.100.1 (core::arch's __cpuid_count tests EFLAGS.ID): say which
  version a line is about, never "now" (decisions.md, 20). Names are turned into
  regular expressions by escaping everything but `*`
  (tests/scan-sse checks that `.` is a dot).
- tcz.mk exports SOURCE_DATE_EPOCH; mksquashfs reads it too and
  refuses it together with -mkfs-time/-all-time. tcz-squash unsets it
  for that command only.
- `-all-root` overrides `-p` pseudo definitions unless
  `-pseudo-override` comes with them: without it the startup script
  silently loses its staff group.
- tce-load refuses to run as root: guest/bootlocal.sh runs the test as
  tc with `su -l`.
- The test disk must not have a /tce directory: Tiny Core would take
  it as its extension directory at boot. Extensions go in extensions/.
- tcz-check compares the .info Size with `du -h`, which prints 16K
  with GNU coreutils and 16.0K with busybox. submitqc accepts both.
- Changing what tcz-companions writes changes every package's md5 on
  its next build: say so in the commit message.
- objdump prints prefixes before the mnemonic (`lock cmpxchg8b`,
  `cs nopw`): tcz-scan-sse skips them, or the long nop would hide.
- tcz-scan-sse's default allowlist is /dev/null, a device: `[ -f ]`
  is false for it.
- objdump prints `rep bsf` (F3 0F BC) as `tzcnt`. A CPU without BMI1
  runs it as bsf, and LLVM emits it for every bsf, so tcz-scan-sse
  counts it apart instead of flagging it (decisions.md, 19).
- tcz-scan-sse recognizes SSE by register (%xmm, %k) and by name: the
  cvt[t]ss2si/cvt[t]sd2si conversions to an ordinary register name no
  SSE register (decisions.md, 19). deps-scan only warns: official
  extensions are stripped, so there's no allowlist.
- tcz-scan-deps reads trees from the mirror's dep.db.gz and files
  from its provides.db.gz (cached in TCZ_CACHE, like the .tcz files:
  delete them to refresh), not from .tree files, so it can check an
  extension whose tree has a missing one (decisions.md, 22).
- The guest's test output goes straight to output.txt, not through a
  pipe: a background program the test started would hold a pipe open
  and hang the guest until the timeout. bootlocal.sh kills tc's
  leftovers (busybox pkill has no -u: ps -o pid,user), then writes
  "exit status: N"; tcz-qemu takes the last such line.
- tcz-qemu's monitor is "-monitor pipe:": QEMU opens monitor.in and
  monitor.out read-write, so it never waits for us; tcz-qemu opens
  monitor.in read-write too (exec 3<>), so its writes never block
  even if QEMU has exited.
- QEMU answers every monitor command on monitor.out. QEMU_RECORD sends
  thousands of screendumps, and a long tcz_type hundreds of sendkeys:
  tcz-qemu drains it for the whole test (cat in the background, on a
  descriptor opened read-write, so the open never waits). Without
  that, the pipe fills at 64 KB and QEMU waits for room.
- The key requests (guest/tcz-keys.sh) come on the guest's
  /dev/ttyS1, the second -serial (a pipe:, like the monitor), and
  tcz-qemu answers on it. bootlocal.sh sets it raw -echo: echo on, the
  guest would send each answer back as a request. tcz_keys_request
  keeps the port open on descriptor 8 for the whole test, so the mode
  never depends on Linux keeping termios between opens.
- Keys go over QMP (-qmp pipe:, qmp.in/qmp.out), not HMP's sendkey:
  QMP answers each send-key with one JSON line, read by qmp_answer,
  which skips {"event"...} lines. Send qmp_capabilities after the
  greeting, or QMP refuses every command. HMP stays for screendump.
- tcz-qemu runs under set -e and the key loop is a subshell: a request
  that returns non-zero would end the loop and leave the guest waiting
  600 s for its answer. keys_request's error paths echo "error: ..."
  and return 0; the loop also catches a failure.
- lib/keys.tsv is read by tcz-qemu (awk) and by xkeys in the guest
  (TCZ_KEYS_TABLE, the disk's /mnt/sda/keys.tsv): two columns, X then
  QEMU, the first match wins. qemu-disk and qemu-test-alone copy it,
  with tcz-peers.sh: a new guest file needs both.
- NETWORK=peers: guests meet on a multicast socket network on
  127.0.0.1; Tiny Core's base has no ip, so IPv6 goes through busybox
  ifconfig add, and DAD is read from /proc/net/if_inet6's flags.
  tcz-qemu writes ended.N when its guest stops, so a peers-wait for a
  dead guest fails instead of hanging.
- tcz-qemu's text-to-keys awk is plain ASCII with index() and
  substr(): mawk counts bytes, so a non-ASCII character is refused
  whole (nothing typed), never half-typed.
- QEMU_BOOTCODES can't hold console=, tcz_test or tcz_keys: the serial
  log and bootlocal.sh depend on the kit's own. Without that, the pipe
  fills at 64 KB and QEMU waits for room.
- tcz-qemu's chapters.txt awk reads frames.raw then the serial log
  with FNR == NR: with no frame, it would take the serial log for the
  frames. It doesn't run then.
- ffmpeg 6.1 doesn't follow the last entry's duration in a concat
  list: at a constant rate it repeats the last picture by the median of
  the three gaps before it. tcz-video holds it with tpad and cuts with
  -t (tests/video checks the length, with uneven times).
- Recordings of several guests don't start together (each waits for its
  own serial log, up to a second late): tcz-video puts them on one
  clock by the date of each first frame's file. Don't touch or copy
  frames without their dates (cp -a) before it has run.
- xkeys parses an argument's modifiers before its :HOLD (or a mouse
  action's :X,Y); text:TEXT is taken before both, since a text may
  hold + and :.
- debugfs rdump, as a normal user, warns that it can't chown the
  guest's files (tc, uid 1001) and copies them anyway, exit 0: check
  for the directory, not the status.
- imlib2_grab's PNG sizes don't tell an empty screen: 800x600 black
  is 6 KB, Xvesa's weave 10 KB, a simple window 10.5 KB. tcz-x.sh
  compares with the empty screen instead.
- tcz-sources sorts with LC_ALL=C: the locale's order (en_US ignores
  `-` and `_`) would make tcz-sources.txt, and so the archive, depend
  on the machine.
- An unpacked sources archive has no git: tcz-sources then packs the
  files its tcz-sources.txt lists. A test of that must run outside
  any git repository (mktemp), or git claims the directory.
- tce-load doesn't add .tcz to a .dep line ("totem-pl-parser-gir" is
  looked for as is), and drops spaces from it: tcz-scan-deps does the
  same.
- Tiny Core's busybox has no sha256sum: lib/common.sh's sha256_of
  falls back to openssl, and tcz-crates vendor relies on that inside
  the image.
- cargo writes the vendored crates' paths into the program, so
  tcz-crates vendor's directory must be the same path on every build
  (ripgrep-tcz: /home/tc/build/vendor), or the bytes change.
- A meta extension's image is one empty /usr, exactly: submitqc
  aborts on an image that holds only its root ("It appears ... is
  empty!"), and tce-load keeps an image mounted when its first two
  levels have more than one entry (its EMPTYEXT line). A README or a
  startup script in it makes two (decisions.md, 10).
- `unsquashfs -lc` lists files AND empty directories: .list files come
  from lib/common.sh's files_of, which takes directories out.
- Debian's and Ubuntu's awk is mawk: no {n} in regular expressions
  (spell the repetition out). Test awk changes with mawk and busybox.
- shellcheck 0.9.0 flags `[ a ] && [ b ] || cmd` (SC2015, info) and
  fails make lint: write an if.
- tce-load -i on an extension already loaded prints "already
  installed!" and goes on (exit 0): guest/run.sh relies on it when a
  meta extension, loaded first, has brought the others.
- `git remote -v` and `git remote get-url` print an address after
  url.*.insteadOf has rewritten it: tcz-push reads origin's addresses
  with `git config --get-all`, and tests/push depends on that.
- `GIT_TERMINAL_PROMPT=0 git ls-remote https://...` isn't anonymous
  when git has a credential helper (`gh auth setup-git` sets one): git
  signs in by itself, and a private project looks public. `git -c
  credential.helper=` takes the helpers out (tcz-push).
- When working with git bundles, .gitmodules keeps the GitHub or GitLab
  URL, and README.md ("Without a server") says how to point a clone at
  a local kit.
