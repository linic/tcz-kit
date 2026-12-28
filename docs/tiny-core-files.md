<!--
SPDX-License-Identifier: GPL-2.0-or-later
SPDX-FileCopyrightText: linic <linic@hotmail.ca>
-->

# The Tiny Core a package is for

`make tinycore` downloads the official kernel and `core.gz`, which
`deps-scan` reads and a test can boot, and `tcz-get-deps` the official extensions that a `.dep` file names.
This page says where they come from and how to use others.

## Tiny Core's mirrors

The kernel, `core.gz` and every extension come from `TC_MIRRORS`, the
HTTPS mirrors Tiny Core's `https-mirrors.tcz` lists, tried in its
order: a mirror that doesn't serve a file, or serves bytes that don't
match, is passed over and the next one tried. What's trusted is not
the mirror: the kernel and `core.gz` must have their pinned sha256,
and each extension must match its `.md5.txt`, whose `.dep` and
`.tree` then come from the same mirror.

A mirror's `.md5.txt` only catches a broken download. A mirror a sync
behind serves an old file with a matching old `.md5.txt`: four of the
seven have been seen serving 17.x's openssl 3.5.2 and gnupg 2.1.9 while
Tiny Core's own site had 3.5.9 and 2.5.24, and the old gnupg.tcz has no
`gpg`. So `tcz-get-deps` also reads Tiny Core's own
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
before deciding that nothing can be downloaded there: a proxy may let some
hosts through and not others.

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
`7.3.9-millicore`) can't be checked against the official one, nor tested on it. With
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
path, `$(TC_CACHE)`). Set
`TC_KERNEL_RELEASE` to that kernel's release with it (`make tinycore`
checks the kernel says it). Everything else still comes from Tiny Core's
mirror: the system has to be made like Tiny Core 17.1 (tce-load,
`/opt/tcemirror`, the same extensions). kernel-modules-tcz uses it.
