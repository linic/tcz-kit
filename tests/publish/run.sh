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
# repository of its own. Then tcz-release-pointers (the pointers a
# release lists: their lines, GitLab's URL then GitHub's, no
# signature, its refusals) and tcz-gh-release against a stand-in gh,
# with an https repository that git reads from a local bare one: its
# refusals, a dry run, the release made, the signature kept; and make
# publish with GITHUB_URL, which publishes on both. Needs git, gpg and
# gpgv; "make check" runs it after the example's release.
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

# tcz-release-pointers: a release folder's publisher pointers.
rp=$g/pointers
mkdir -p "$rp"
echo one > "$rp/a.tcz"
echo two > "$rp/b.tcz"
echo "what it is" > "$rp/a.tcz.info"
gl=https://gitlab.example.invalid/test/project
gh_url=https://github.example.invalid/test/project
rp_tool=$KIT_DIR/bin/tcz-release-pointers
if "$rp_tool" "$rp" 1 tinycore "$gl" "$gh_url" > "$tmp/rp.log" 2>&1; then
  result "tcz-release-pointers: writes the pointers" 0
else
  result "tcz-release-pointers: writes the pointers" 1
  cat "$tmp/rp.log"
fi
only_tcz_pointers()
{
  [ -f "$rp/a.tcz.pointer" ] && [ -f "$rp/b.tcz.pointer" ] && [ ! -e "$rp/a.tcz.info.pointer" ]
}
expect "a pointer per .tcz, none for another file" only_tcz_pointers
expect "its lines: target, size, sha256, GitLab's release as source, GitLab's link then GitHub's, no signature" \
  [ "$(cat "$rp/b.tcz.pointer")" = "version tcz-pointer/1
name b.tcz
target tinycore
size $(wc -c < "$rp/b.tcz" | tr -d ' ')
sha256 $(sha256_of "$rp/b.tcz")
source $gl/-/releases/1
url $gl/-/releases/1/downloads/b.tcz
url $gh_url/releases/download/1/b.tcz" ]
"$rp_tool" "$rp" 1 tinycore-pentium2 '' "$gh_url" > /dev/null 2>&1 || true
expect "GitHub only: GitHub's link, GitHub's release as source, the target given" \
  [ "$(sed -n 's/^\(target\|source\|url\) //p' "$rp/a.tcz.pointer")" = "tinycore-pentium2
$gh_url/releases/tag/1
$gh_url/releases/download/1/a.tcz" ]
# no_rp WHY ARGS...: tcz-release-pointers stops.
no_rp()
{
  why=$1
  shift
  if "$rp_tool" "$@" > /dev/null 2>&1; then result "tcz-release-pointers refuses $why" 1; else result "tcz-release-pointers refuses $why" 0; fi
}
no_rp "no URL at all" "$rp" 1 tinycore '' ''
no_rp "an http URL" "$rp" 1 tinycore http://gitlab.example.invalid/test/project ''
no_rp "a target that can't be a folder's name" "$rp" 1 Tiny/Core "$gl" ''
mkdir -p "$g/no-tcz"
no_rp "a folder with no .tcz" "$g/no-tcz" 1 tinycore "$gl" ''

# tcz-gh-release: the test repository's release, published to an https
# GitHub repository that git reads from a local bare one (insteadOf),
# with a stand-in gh that records its arguments. "gh release view"
# succeeds only once $g/gh-release-there exists.
cat > "$g/bin/gh" << 'X'
#!/bin/sh
echo "$*" >> "$GH_CALLS"
if [ "$1 $2" = "release view" ]; then [ -e "$GH_RELEASE_THERE" ]; exit; fi
X
chmod +x "$g/bin/gh"
export GH_CALLS="$g/gh-calls" GH_RELEASE_THERE="$g/gh-release-there"
gh_tool=$KIT_DIR/bin/tcz-gh-release
git_ init -q --bare "$g/github.git"
# ghp [URL]: tcz-gh-release on release/1, its output in gh.log.
ghp()
{
  (cd "$r" && GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0="url.$g/github.git.insteadOf" GIT_CONFIG_VALUE_0="$gh_url.git" \
    PATH="$g/bin:$PATH" "$gh_tool" test 1 release/1 "${1:-$gh_url}" "$g/test.asc" a.tcz.info) \
    > "$tmp/gh.log" 2>&1
}
# gh_refused WHY [URL]: tcz-gh-release stops, and gh uploads nothing.
gh_refused()
{
  : > "$GH_CALLS"
  if ghp "${2:-}"; then
    result "gh refused: $1" 1
  elif grep -q '^release create' "$GH_CALLS"; then
    result "gh refused: $1 (but gh release create was called)" 1
  else
    result "gh refused: $1" 0
  fi
}
gh_refused "a HEAD that isn't pushed to GitHub"
git_ -C "$r" push -q "$g/github.git" HEAD:main
gh_refused "an http URL" http://github.example.invalid/test/project
echo two > "$r/file"
gh_refused "an uncommitted change"
git -C "$r" checkout -q file
echo 0123456789abcdef0123456789abcdef01234567 > "$d/built-from.txt"
gh_refused "a release made from another commit"
built_from_head
git_ -C "$r" commit -q --allow-empty -m three
built_from_head
git_ -C "$r" push -q "$g/github.git" HEAD:main
git_ -C "$r" push -q "$g/project.git" HEAD:main
git_ -C "$g/github.git" tag 1 HEAD~1
gh_refused "with the tag at another commit"
git_ -C "$g/github.git" tag -d 1 > /dev/null
: > "$GH_CALLS"
rm -f "$d/SHA256SUMS.sig"
if GH_DRY_RUN=yes ghp; then result "gh: a dry run passes" 0; else result "gh: a dry run passes" 1; cat "$tmp/gh.log"; fi
gh_untouched()
{
  [ ! -e "$d/SHA256SUMS.sig" ] && [ ! -s "$GH_CALLS" ]
}
expect "and nothing signed or uploaded" gh_untouched
gpg --batch --yes --detach-sign --output "$d/SHA256SUMS.sig" "$d/SHA256SUMS"
cp "$d/SHA256SUMS.sig" "$g/gh-good.sig"
: > "$GH_CALLS"
if ghp; then result "gh: published" 0; else result "gh: published" 1; cat "$tmp/gh.log"; fi
expect "the signature tcz-glab-release made is kept" cmp -s "$d/SHA256SUMS.sig" "$g/gh-good.sig"
expect "gh: release create, the tag on HEAD, the files, SHA256SUMS, its signature and the key" \
  [ "$(grep '^release create' "$GH_CALLS" | sed 's/--notes-file [^ ]*/--notes-file N/')" = \
    "release create 1 --repo github.example.invalid/test/project --title test 1 --target $(git -C "$r" rev-parse HEAD) --notes-file N a.tcz a.tcz.info SHA256SUMS SHA256SUMS.sig $g/test.asc" ]
expect "a pinning line per file, GitHub's address" \
  grep -qx "a.tcz $(sha256_of "$d/a.tcz") $gh_url/releases/download/1/a.tcz" "$tmp/gh.log"
touch "$GH_RELEASE_THERE"
gh_refused "a release that's there already"
expect "saying how to publish it again" grep -q 'gh release delete 1' "$tmp/gh.log"
rm -f "$GH_RELEASE_THERE"

# make publish with GITHUB_URL, in a package: the example's files, a
# release folder made by hand with tcz-release-pointers (its files
# needn't be real: publishing only reads SHA256SUMS), both projects
# https, read by git from local bare repositories (insteadOf).
q=$g/hello-both
mkdir -p "$q"
(cd "$KIT_DIR/examples/hello" && git ls-files | while read -r f; do mkdir -p "$q/$(dirname "$f")"; cp -p "$f" "$q/$f"; done)
printf 'build/\ncache/\nrelease/\n' > "$q/.gitignore"
cp "$g/test.asc" "$q/linic.asc"
git_ init -q "$q"
git_ -C "$q" add -A
git_ -C "$q" commit -q -m hello
git_ init -q --bare "$g/both-gitlab.git"
git_ init -q --bare "$g/both-github.git"
git_ -C "$q" push -q "$g/both-gitlab.git" HEAD:main
git_ -C "$q" push -q "$g/both-github.git" HEAD:main
qv=$(sed -n 's/^VERSION[[:space:]]*=[[:space:]]*//p' "$q/config.mk")
qd=$q/release/$qv
mkdir -p "$qd"
for f in tcz-kit-hello.tcz tcz-kit-hello-doc.tcz tcz-kit-hello.tcz.info tcz-kit-hello.tcz.md5.txt; do echo "$f" > "$qd/$f"; done
qgl=https://gitlab.example.invalid/test/hello-tcz
qgh=https://github.example.invalid/test/hello-tcz
"$rp_tool" "$qd" "$qv" tinycore "$qgl" "$qgh" > /dev/null
(cd "$qd" && sha256sum ./* | sed 's| \./| |' > SHA256SUMS)
git -C "$q" rev-parse HEAD > "$qd/built-from.txt"
qmake()
{
  GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0="url.$g/both-gitlab.git.insteadOf" GIT_CONFIG_VALUE_0="$qgl.git" \
    GIT_CONFIG_KEY_1="url.$g/both-github.git.insteadOf" GIT_CONFIG_VALUE_1="$qgh.git" \
    PATH="$g/bin:$PATH" make -C "$q" --no-print-directory KIT="$KIT_DIR" \
    PROJECT_URL="$qgl" GITHUB_URL="$qgh" SIGNING_KEY=linic.asc "$@" > "$tmp/qmake.log" 2>&1
}
: > "$GLAB_CALLS"
: > "$GH_CALLS"
if qmake publish-check; then
  expect "make publish-check with GITHUB_URL: both dry runs" \
    [ "$(grep -c 'dry run: every check passed' "$tmp/qmake.log")" -eq 2 ]
else
  result "make publish-check with GITHUB_URL: both dry runs" 1
  tail -n 20 "$tmp/qmake.log"
fi
neither_called()
{
  [ ! -s "$GLAB_CALLS" ] && [ ! -s "$GH_CALLS" ]
}
expect "and nothing uploaded" neither_called
if qmake publish; then
  result "make publish with GITHUB_URL: GitLab, then GitHub" 0
else
  result "make publish with GITHUB_URL: GitLab, then GitHub" 1
  tail -n 20 "$tmp/qmake.log"
fi
expect "glab: release create, with the pointers SHA256SUMS lists" \
  grep -q "^release create $qv --repo $qgl .* tcz-kit-hello.tcz.pointer " "$GLAB_CALLS"
expect "gh: release create, the same files" \
  grep -q "^release create $qv --repo github.example.invalid/test/hello-tcz .* tcz-kit-hello.tcz.pointer " "$GH_CALLS"
expect "one signature for both" gpgv --keyring "$g/test.gpg" "$qd/SHA256SUMS.sig" "$qd/SHA256SUMS" 2> /dev/null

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
