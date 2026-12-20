#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

##################################################################
# Shell functions for a package's test that types on the emulated
# machine's keyboard, as a person would, and takes pictures of its
# screen from outside: for a program on the text console or the
# framebuffer (QEMU_BOOTCODES = vga=788), which xkeys (X only) can't
# reach, and for any screen at all. qemu-disk puts this file at
# /mnt/sda/tcz-keys.sh; the package's test sources it:
#
#   # shellcheck source=/dev/null
#   . /mnt/sda/tcz-keys.sh
#   tcz_console_ready || exit 1
#   tcz_type "foo --console > /tmp/foo.log 2>&1"
#   tcz_keys ret
#   ...
#   tcz_screendump foo-started
#   tcz_keys esc s:1500
#
# The keys go to whatever has the keyboard, as on a real machine: at
# the start, tty1, where Tiny Core has logged tc in, at a shell prompt;
# a program started there gets them next; with X running, the X server
# does. A program typed at tty1's prompt runs there, on the console,
# with tty1 as its terminal, not under the test's own shell: the test
# finds out what it did from the files it writes (a log, as above).
#
# How: tcz-qemu (bin/tcz-qemu, "The keys") reads requests on the
# guest's second serial port, /dev/ttyS1, which guest/bootlocal.sh
# gives tc in raw mode. Each function writes one request a line and
# waits for the answer: "ok" once the keys are typed (about 5 a
# second), or "error: WHY". The keys are the emulated PS/2 keyboard's
# own, from QEMU's monitor ("sendkey"): the kernel gets them as from
# a real one, in any keyboard mode, a game's raw key codes included.
#
# Each function prints what it did, indented, and returns 0 when it
# worked. Its own variables start with tcz_, so it doesn't change the
# test's. Busybox ash.
##################################################################

TCZ_ARTIFACTS=${TCZ_ARTIFACTS:-/tmp/tcz-artifacts}
TCZ_KEYS_PORT=/dev/ttyS1

# tcz_keys_request REQUEST [SECONDS]: writes it, prints the answer.
# Returns 0 on "ok". Waits SECONDS for the answer (600 by default).
# The port is opened once, read-write on descriptor 8, for the rest of
# the test. guest/tcz-peers.sh uses it too.
tcz_keys_request()
{
  if [ -z "${tcz_keys_open:-}" ]; then
    if ! grep -qw tcz_keys /proc/cmdline || [ ! -w "$TCZ_KEYS_PORT" ]; then
      echo "  (no key requests here: tcz-qemu test, which wires $TCZ_KEYS_PORT, isn't running this)"
      return 1
    fi
    exec 8<> "$TCZ_KEYS_PORT"
    tcz_keys_open=yes
  fi
  printf '%s\n' "$1" >&8
  # Busybox's read -t: an answer in 10 minutes, or the host isn't
  # there (a long text types at about 5 characters a second).
  # shellcheck disable=SC3045 # busybox ash has read -t
  if ! IFS= read -r -t "${2:-600}" tcz_keys_answer <&8; then
    echo "  (no answer from tcz-qemu to: $1)"
    return 1
  fi
  [ "$tcz_keys_answer" = ok ] && return 0
  echo "  ($tcz_keys_answer)"
  return 1
}

# tcz_keys KEY[:HOLD]...: press each KEY, QEMU's name for it (ret, esc,
# spc, tab, backspace, up, down, f1, a, 1, minus; keys together joined
# by "-": shift-a, ctrl-c, ctrl-alt-f2), or X's, as xkeys takes it
# (Return, Escape, Control+c: the kit's lib/keys.tsv has the names
# that differ), held HOLD milliseconds (100 by default: a game that
# reads which keys are down may need more). A name QEMU doesn't know
# fails, with QEMU's words, and the keys after it aren't typed.
tcz_keys()
{
  for tcz_key in "$@"; do
    tcz_keys_request "key $tcz_key" || return 1
  done
  echo "  (keys: $*)"
}

# tcz_type TEXT: type TEXT, each character with its key on a US
# keyboard (shift where it takes one), no Return: tcz_keys ret after.
# ASCII only. A newline can't be in TEXT; a tab can.
tcz_type()
{
  case $1 in
    *'
'*) echo "  (tcz_type: no newline in the text; tcz_keys ret types Return)"; return 1 ;;
  esac
  tcz_keys_request "text $1" || return 1
  echo "  (typed: $1)"
}

# tcz_screendump NAME: QEMU's picture of the emulated screen, as its
# graphics card shows it (the text console, the framebuffer, X), into
# $TCZ_ARTIFACTS/NAME.png on the host, build/qemu-artifacts/NAME.png
# after the test. NAME: letters, digits, ".", "_" and "-". The host
# writes it straight into its copy, so it's there even if the test
# hangs afterwards. The guest can't see it.
tcz_screendump()
{
  tcz_keys_request "screendump $1" || return 1
  echo "  (screen: $1.png)"
}

# tcz_console_ready [SECONDS]: wait (30 s by default) until tc's shell
# on tty1 is there to take keys: Tiny Core logs tc in on tty1 at the
# end of its boot, about when this test starts.
tcz_console_ready()
{
  tcz_waited=0
  while [ "$tcz_waited" -lt "${1:-30}" ]; do
    # A shell whose terminal is tty1 (/proc/PID/fd/0), owned by tc.
    for tcz_fd in /proc/[0-9]*/fd/0; do
      [ "$(readlink "$tcz_fd" 2> /dev/null)" = /dev/tty1 ] || continue
      tcz_pid=${tcz_fd#/proc/}
      tcz_pid=${tcz_pid%%/*}
      case $(cat "/proc/$tcz_pid/comm" 2> /dev/null) in
        sh | ash | bash)
          # Its prompt drawn: a moment more.
          sleep 1
          echo "  (tc's shell on tty1 after $tcz_waited s)"
          return 0
          ;;
      esac
    done
    sleep 1
    tcz_waited=$((tcz_waited + 1))
  done
  echo "  (no shell on tty1 after $tcz_waited s)"
  return 1
}
