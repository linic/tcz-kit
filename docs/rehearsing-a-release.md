<!--
SPDX-License-Identifier: GPL-2.0-or-later
SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>
-->

# Rehearsing a release

`make release`, then `make publish`, end to end, without GitLab and
without the real signing key. Three stand-ins:
- a throwaway key, in a keyring of its own;
- a local bare repository standing in for the GitLab project;
- a `glab` that prints what it would upload.

Everything `make publish` checks before uploading is checked for real:
- the clean tree, and `built-from.txt` against `HEAD`;
- `SHA256SUMS`, and `HEAD` and the tag in the project;
- `VERSION`;
- the signature, made and checked with gpgv.

The kit's own test of it is `tests/publish/run.sh` (`make
publish-test`); this is the same by hand, in a package, with its
real release. It follows core-kit's `docs/rehearsing-a-release.md`.

## A package

The stand-ins, from the package's directory, with everything
committed. `P` is the project's name: a package's release title is
`PROJECT_URL`'s last part. The stand-in `glab` prints on the error
output, where the package registry's uploads (`glab api`) show too.

```sh
P=foo-tcz
R=$(mktemp -d)                    # everything the rehearsal makes
mkdir -p "$R/bin" "$R/gnupg" && chmod 700 "$R/gnupg"
export GNUPGHOME="$R/gnupg"       # a keyring of its own: yours isn't touched
gpg --batch --passphrase '' --quick-gen-key 'rehearsal <rehearsal@example.invalid>' ed25519 sign never
gpg --armor --export > "$R/rehearsal.asc"
gpg --dearmor < "$R/rehearsal.asc" > "$R/rehearsal.gpg"
printf '#!/bin/sh\necho "glab $*" >&2\n' > "$R/bin/glab" && chmod +x "$R/bin/glab"
git init -q --bare "$R/$P.git"
git push -q "$R/$P.git" HEAD:main
```

The release: plain `make`, which runs the package's tests and writes
`release/VERSION/`. Then:

```sh
cat release/*/built-from.txt      # HEAD's commit, no -dirty
(cd release/* && sha256sum -c SHA256SUMS)
```

Then publish to the stand-ins:

```sh
PATH="$R/bin:$PATH" make publish-check PROJECT_URL="$R/$P" SIGNING_KEY="$R/rehearsal.asc"   # the checks, nothing signed or sent
PATH="$R/bin:$PATH" make publish PROJECT_URL="$R/$P" SIGNING_KEY="$R/rehearsal.asc"
gpgv --keyring "$R/rehearsal.gpg" release/*/SHA256SUMS.sig release/*/SHA256SUMS
```

What to look for:
- **glab's lines:** a `glab api --method PUT ... --input
  release/VERSION/FILE .../packages/generic/foo-tcz/VERSION/FILE` per
  file over 100 MB (a large sources archive), then `release create
  VERSION`, `--name foo-tcz VERSION`, `--ref` with HEAD's commit,
  `--notes-file` (the main extension's `.info`), `--assets-links`
  naming those large files (if any), then every other file of
  `SHA256SUMS`, `SHA256SUMS`, `SHA256SUMS.sig` and the key.
- **The pinning lines:** one per file, `FILE SHA256
  PROJECT_URL/-/releases/VERSION/downloads/FILE`.
- **gpgv:** "Good signature".
- **Pointers:** plain `make` writes them from `config.mk`'s
  `PROJECT_URL`, so `release/VERSION/` has a `NAME.tcz.pointer` per
  `.tcz` naming the real project, as it will be published, and
  SHA256SUMS lists them. Don't pass the stand-in's path to `make`
  itself: a pointer needs an https URL, so the release stops.
  `tests/publish/run.sh` rehearses `GITHUB_URL` too, with a stand-in
  gh.

The refusals, each with nothing uploaded:

```sh
PATH="$R/bin:$PATH" make publish PROJECT_URL="$R/$P" SIGNING_KEY="$R/rehearsal.asc" VERSION=9.9
git -C "$R/$P.git" tag "$(sed -n 's/^VERSION *= *//p' config.mk)" "$(git rev-parse HEAD)~1"   # the tag at another commit
PATH="$R/bin:$PATH" make publish PROJECT_URL="$R/$P" SIGNING_KEY="$R/rehearsal.asc"
git -C "$R/$P.git" tag -d "$(sed -n 's/^VERSION *= *//p' config.mk)"
```

An uncommitted change, or a commit not pushed to `$R/$P.git`, is
refused the same way.

Then clean up:

```sh
gpgconf --kill gpg-agent
unset GNUPGHOME
rm -rf "$R"
rm release/*/SHA256SUMS.sig
```

## What a rehearsal can't check

- GitLab itself: the project's visibility (the checks read it
  anonymously, so it must be public), the upload limit, the package
  registry's answers.
- The real key: its passphrase, its expiry, that the public part in
  the repository is the key's.
- glab's own behaviour: the stand-in only prints its arguments.
