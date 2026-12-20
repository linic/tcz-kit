#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Tests publishing (tcz-glab-release, make publish) without GitLab: a
# throwaway key without a passphrase in a keyring of its own, a local
# bare repository as the GitLab project, and a stand-in glab that
# records its arguments, as core-kit's tests/run.sh does for
# core-glab-release. tcz-glab-release's checks before anything is
# uploaded (uncommitted change, a release made from another commit,
# SHA256SUMS that doesn't match or is malformed, a project that isn't
# there, HEAD not pushed, the tag at another commit, notes not in the
# release), the signature (made, checked with gpgv, kept when good,
# made again when bad), glab's arguments and the pinning lines. Then
# make publish in a package: its two refusals (no PROJECT_URL, VERSION
# from the command line), and publishing the example's release from a
# repository of its own. Needs git, gpg and gpgv; "make check" runs it
# after the example's release.
#
# usage: tests/publish/run.sh
##################################################################

set -eu
PROG='publish test'
here=$(cd "$(dirname "$0")" && pwd)
KIT_DIR=$(cd "$here/../.." && pwd)
# shellcheck source=SCRIPTDIR/../../lib/common.sh
. "$KIT_DIR/lib/common.sh"
need git git
need gpg gnupg
need gpgv gpgv

tmp=$(mktemp -d)
g=$tmp/publish
mkdir -p "$g/bin" "$g/gnupg"
chmod 700 "$g/gnupg"
export GNUPGHOME="$g/gnupg"
trap 'gpgconf --kill gpg-agent > /dev/null 2>&1 || true; rm -rf "$tmp"' EXIT
release_tool="$KIT_DIR/bin/tcz-glab-release"
status=0

result()
{
  if [ "$2" -eq 0 ]; then
    echo "ok: $1"
  else
    echo "FAILED: $1"
    status=1
  fi
}

# expect DESCRIPTION COMMAND...: the command succeeds.
expect()
{
  description=$1
  shift
  if "$@"; then result "$description" 0; else result "$description" 1; fi
}

gpg --batch --quiet --passphrase '' --quick-gen-key 'tcz-kit test <test@example.invalid>' ed25519 sign never 2> /dev/null \
  || die "gpg couldn't make the test key"
gpg --armor --export > "$g/test.asc"
gpg --dearmor < "$g/test.asc" > "$g/test.gpg"
cat > "$g/bin/glab" << 'X'
#!/bin/sh
echo "$*" >> "$GLAB_CALLS"
X
chmod +x "$g/bin/glab"
export GLAB_CALLS="$g/glab-calls"
: > "$GLAB_CALLS"

# git without this machine's settings (a global commit.gpgsign, say).
git_()
{
  GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 git -c user.name=test -c user.email=test@example.invalid \
    -c init.defaultBranch=main "$@"
}

r=$g/repository
git_ init -q "$r"
printf '/release/\n' > "$r/.gitignore"
echo one > "$r/file"
git_ -C "$r" add .gitignore file
git_ -C "$r" commit -q -m one
git_ init -q --bare "$g/project.git"
git_ -C "$r" push -q "$g/project.git" HEAD:main
d=$r/release/1
mkdir -p "$d"
echo data > "$d/a.tcz"
echo "what it is" > "$d/a.tcz.info"
(cd "$d" && sha256sum a.tcz a.tcz.info > SHA256SUMS)
built_from_head() { git -C "$r" rev-parse HEAD > "$d/built-from.txt"; }
built_from_head

# publish [PROJECT]: tcz-glab-release on release/1, its output in publish.log.
publish()
{
  (cd "$r" && PATH="$g/bin:$PATH" "$release_tool" test 1 release/1 "${1:-$g/project}" "$g/test.asc" a.tcz.info) \
    > "$tmp/publish.log" 2>&1
}
# refused WHY [PROJECT]: tcz-glab-release stops, glab never called.
refused()
{
  if publish "${2:-}"; then
    result "refused: $1" 1
  elif [ -s "$GLAB_CALLS" ]; then
    result "refused: $1 (but glab was called)" 1
  else
    result "refused: $1" 0
  fi
}

echo two > "$r/file"
refused "an uncommitted change"
git -C "$r" checkout -q file
echo 0123456789abcdef0123456789abcdef01234567 > "$d/built-from.txt"
refused "a release made from another commit"
built_from_head
echo changed > "$d/a.tcz"
refused "a file that doesn't match SHA256SUMS"
echo data > "$d/a.tcz"
cp "$d/SHA256SUMS" "$g/SHA256SUMS"
echo "not a line of sums" >> "$d/SHA256SUMS"
refused "a malformed SHA256SUMS"
cp "$g/SHA256SUMS" "$d/SHA256SUMS"
refused "to a project that isn't there" "$g/nowhere"
git_ -C "$r" commit -q --allow-empty -m two
built_from_head
refused "a HEAD that isn't pushed"
git_ -C "$r" push -q "$g/project.git" HEAD:main
git_ -C "$g/project.git" tag 1 HEAD~1
refused "with the tag at another commit"
git_ -C "$g/project.git" tag -d 1 > /dev/null
if (cd "$r" && PATH="$g/bin:$PATH" "$release_tool" test 1 release/1 "$g/project" "$g/test.asc" missing.txt) > /dev/null 2>&1; then
  result "refused: notes that aren't in SHA256SUMS" 1
else
  result "refused: notes that aren't in SHA256SUMS" 0
fi

# A dry run (make publish-check): every check, then nothing signed or
# uploaded.
rm -f "$d/SHA256SUMS.sig"
if GLAB_DRY_RUN=yes publish; then result "a dry run passes" 0; else result "a dry run passes" 1; cat "$tmp/publish.log"; fi
expect "saying what it would publish" grep -q 'dry run: every check passed' "$tmp/publish.log"
expect "and nothing signed" [ ! -e "$d/SHA256SUMS.sig" ]
expect "or uploaded" [ ! -s "$GLAB_CALLS" ]
fpr=$(gpg --show-keys --with-colons "$g/test.asc" | awk -F: '$1 == "fpr" { print $10; exit }')
if GLAB_KEY_FINGERPRINT=0123456789ABCDEF0123456789ABCDEF01234567 GLAB_DRY_RUN=yes publish; then
  result "refused: a key file that isn't GLAB_KEY_FINGERPRINT's key" 1
else
  expect "refused: a key file that isn't GLAB_KEY_FINGERPRINT's key" grep -q 'a stale or wrong key file' "$tmp/publish.log"
fi
if GLAB_KEY_FINGERPRINT=$fpr GLAB_DRY_RUN=yes publish; then
  result "a key file that is GLAB_KEY_FINGERPRINT's key passes" 0
else
  result "a key file that is GLAB_KEY_FINGERPRINT's key passes" 1
fi

# Published, with an annotated tag on HEAD already there.
git_ -C "$r" tag -a -m 1 1
git_ -C "$r" push -q "$g/project.git" 1
if publish; then result "published" 0; else result "published" 1; cat "$tmp/publish.log"; fi
expect "SHA256SUMS.sig checks against the key alone (gpgv)" \
  gpgv --keyring "$g/test.gpg" "$d/SHA256SUMS.sig" "$d/SHA256SUMS" 2> /dev/null
notes=$(sed -n 's/.*--notes-file \([^ ]*\).*/\1/p' "$GLAB_CALLS")
expect "glab: release create, the tag on HEAD, the files, SHA256SUMS, its signature and the key" \
  [ "$(cat "$GLAB_CALLS")" = "release create 1 --repo $g/project --name test 1 --ref $(git -C "$r" rev-parse HEAD) --notes-file $notes --no-update a.tcz a.tcz.info SHA256SUMS SHA256SUMS.sig $g/test.asc" ]
expect "a pinning line per file" \
  grep -qx "a.tcz $(sha256_of "$d/a.tcz") $g/project/-/releases/1/downloads/a.tcz" "$tmp/publish.log"
cp "$d/SHA256SUMS.sig" "$g/good.sig"
: > "$GLAB_CALLS"
publish || true
expect "a signature that checks is kept" cmp -s "$d/SHA256SUMS.sig" "$g/good.sig"
echo "not a signature" > "$d/SHA256SUMS.sig"
: > "$GLAB_CALLS"
publish || true
expect "one that doesn't is made again" \
  gpgv --keyring "$g/test.gpg" "$d/SHA256SUMS.sig" "$d/SHA256SUMS" 2> /dev/null

# make publish in a package: the example, from a repository of its
# own, with the release the kit's "make example" made.
example=$KIT_DIR/examples/hello
version=$(sed -n 's/^VERSION[[:space:]]*=[[:space:]]*//p' "$example/config.mk")
if [ ! -f "$example/release/$version/SHA256SUMS" ]; then
  say "skipped: make publish on the example: no examples/hello/release/$version/ (make example first)."
else
  p=$g/hello
  mkdir -p "$p"
  (cd "$example" && git ls-files | while read -r f; do mkdir -p "$p/$(dirname "$f")"; cp -p "$f" "$p/$f"; done)
  printf 'build/\ncache/\nrelease/\n' > "$p/.gitignore"
  git_ init -q "$p"
  git_ -C "$p" add -A
  git_ -C "$p" commit -q -m hello
  git_ init -q --bare "$g/hello-tcz.git"
  git_ -C "$p" push -q "$g/hello-tcz.git" HEAD:main
  mkdir -p "$p/release"
  cp -a "$example/release/$version" "$p/release/"
  git -C "$p" rev-parse HEAD > "$p/release/$version/built-from.txt"
  rm -f "$p/release/$version/SHA256SUMS.sig"
  pmake()
  {
    PATH="$g/bin:$PATH" make -C "$p" --no-print-directory KIT="$KIT_DIR" "$@" > "$tmp/make.log" 2>&1
  }
  : > "$GLAB_CALLS"
  if pmake publish; then result "make publish without PROJECT_URL: refused" 1; else
    expect "make publish without PROJECT_URL: refused, saying what to set" \
      grep -q 'needs PROJECT_URL and SIGNING_KEY' "$tmp/make.log"
  fi
  if pmake publish PROJECT_URL="$g/hello-tcz" SIGNING_KEY="$g/test.asc" VERSION=2.0; then
    result "make publish VERSION=2.0: refused" 1
  else
    expect "make publish VERSION=2.0: refused, VERSION is config.mk's" \
      grep -q 'VERSION=2.0 comes from the command line' "$tmp/make.log"
  fi
  expect "and glab wasn't called" [ ! -s "$GLAB_CALLS" ]
  if pmake publish-check PROJECT_URL="$g/hello-tcz" SIGNING_KEY="$g/test.asc"; then
    expect "make publish-check: every check, then a dry run" grep -q 'dry run: every check passed' "$tmp/make.log"
  else
    result "make publish-check: every check, then a dry run" 1
    tail -n 20 "$tmp/make.log"
  fi
  if pmake publish-check PROJECT_URL="$g/hello-tcz" SIGNING_KEY="$g/test.asc" \
       SIGNING_KEY_FPR=0123456789ABCDEF0123456789ABCDEF01234567; then
    result "make publish-check with another SIGNING_KEY_FPR: refused" 1
  else
    expect "make publish-check with another SIGNING_KEY_FPR: refused" grep -q 'a stale or wrong key file' "$tmp/make.log"
  fi
  expect "and glab still wasn't called" [ ! -s "$GLAB_CALLS" ]
  if pmake publish PROJECT_URL="$g/hello-tcz" SIGNING_KEY="$g/test.asc"; then
    result "make publish: the example's release" 0
  else
    result "make publish: the example's release" 1
    tail -n 20 "$tmp/make.log"
  fi
  expect "titled after PROJECT_URL's last part and VERSION" \
    grep -q "release create $version --repo $g/hello-tcz --name hello-tcz $version " "$GLAB_CALLS"
  uploaded=$(cat "$GLAB_CALLS")
  for f in tcz-kit-hello.tcz tcz-kit-hello.tcz.info tcz-kit-hello.tcz.md5.txt tcz-kit-hello-all.tcz.dep; do
    case " $uploaded " in
      *" $f "*) result "uploaded, as the release's SHA256SUMS lists it: $f" 0 ;;
      *) result "uploaded, as the release's SHA256SUMS lists it: $f" 1 ;;
    esac
  done
  expect "with its sources archive" grep -q " tcz-kit-hello-$version-src.tar.gz " "$GLAB_CALLS"
  expect "signed" gpgv --keyring "$g/test.gpg" "$p/release/$version/SHA256SUMS.sig" "$p/release/$version/SHA256SUMS" 2> /dev/null
fi

[ "$status" -eq 0 ] || die "some checks failed."
say "all checks passed."
