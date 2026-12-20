# shellcheck shell=sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Functions shared by the scripts in bin/. Not a program: each
# script sets PROG to its own name, then sources this file:
#
#   PROG=tcz-example
#   KIT_DIR=$(cd "$(dirname "$0")/.." && pwd)
#   . "$KIT_DIR/lib/common.sh"
#
# Everything here is POSIX sh and works with busybox, so the
# scripts can also run inside Tiny Core.
##################################################################

# die MESSAGE...
# Print the message on stderr, prefixed with the script's name,
# and stop with status 1.
die()
{
  echo "$PROG: $*" >&2
  exit 1
}

# say MESSAGE...
# Print a progress line, prefixed with the script's name.
say()
{
  echo "$PROG: $*"
}

# need COMMAND DEBIAN_PACKAGE
# Stop with a useful message if COMMAND isn't installed.
need()
{
  command -v "$1" > /dev/null 2>&1 \
    || die "'$1' is missing. On Debian or Ubuntu: sudo apt-get install $2"
}

# download URL FILE
# Uses whichever of curl or wget the machine has. Fails (status
# non-zero) on any HTTP error, including 404.
download()
{
  if command -v curl > /dev/null 2>&1; then
    curl --fail --location --silent --show-error --output "$2" "$1"
  elif command -v wget > /dev/null 2>&1; then
    wget --quiet --output-document="$2" "$1"
  else
    die "neither curl nor wget is installed."
  fi
}

# sha256_of FILE
# Tiny Core's busybox has no sha256sum. There, openssl computes it
# (with -r it prints "HASH *FILE", like sha256sum).
sha256_of()
{
  if command -v sha256sum > /dev/null 2>&1; then
    sha256sum "$1" | cut -d ' ' -f 1
  else
    openssl dgst -sha256 -r "$1" | cut -d ' ' -f 1
  fi
}

# md5_of FILE
md5_of()
{
  md5sum "$1" | cut -d ' ' -f 1
}

# is_elf FILE
# True if FILE starts with the ELF magic number (7f 45 4c 46,
# "\177ELF"): a compiled program or library, as opposed to a
# script or a data file.
is_elf()
{
  [ "$(od -A n -t x1 -N 4 "$1" | tr -d ' \n')" = 7f454c46 ]
}

# has_symbols FILE
# True if the ELF file still has a symbol table or debugging
# information, which "strip" would remove.
has_symbols()
{
  readelf -S -W "$1" 2> /dev/null | grep -q -E ' \.(symtab|debug_[a-z]+) '
}

# files_of TCZ
# Prints what TCZ installs, one path per line, as Tiny Core's .list
# files have them: /usr/local/bin/gh. Files and symlinks, never
# directories. "unsquashfs -lc" alone isn't enough: it lists files
# and EMPTY directories (its manual says so), which would put a meta
# extension's empty /usr in its .list. So the directories that
# "unsquashfs -lls" shows (first column d) are taken out. A
# directory line ends with its path, after five fields; the regular
# expression spells the five out, as mawk (Debian's and Ubuntu's
# awk) has no {5}.
files_of()
{
  unsquashfs -lls "$1" | awk '/^d/ { sub(/^[^ ]+ +[^ ]+ +[^ ]+ +[^ ]+ +[^ ]+ +/, ""); print }' > "${TMPDIR:-/tmp}/files_of.$$"
  unsquashfs -lc "$1" | grep -vxF -f "${TMPDIR:-/tmp}/files_of.$$" | sed -n 's|^squashfs-root/|/|p'
  rm -f "${TMPDIR:-/tmp}/files_of.$$"
}

# startup_scripts_of ROOT
# Prints the names of the files in ROOT/usr/local/tce.installed/,
# one per line. Tiny Core calls such a file a "startup script":
# tce-load runs it as root after loading the extension.
startup_scripts_of()
{
  if [ -d "$1/usr/local/tce.installed" ]; then
    ls -A "$1/usr/local/tce.installed"
  fi
}
