# SPDX-License-Identifier: GPL-2.0-or-later
# SPDX-FileCopyrightText: 2026 linic <linic@hotmail.ca>

# A tiny 32-bit program for tests/scan-sse/run.sh. Each function uses
# one kind of instruction; run.sh checks which functions tcz-scan-sse
# flags at each CPU level. It's never run, only disassembled.
#
# GNU assembler syntax (AT&T): the source operand comes first, and
# registers start with %.

        .text

# What any 386 has: never flagged.
        .globl _start
_start:
        movl    $1, %eax
        xorl    %ebx, %ebx
        int     $0x80

# What the 486 itself added to the 386: never flagged, at any level.
uses_486_only:
        bswap   %eax
        lock xaddl %eax, (%esi)
        lock cmpxchgl %ecx, (%esi)
        ret

# The original Pentium's additions: allowed at pentium2 and i586,
# flagged for i486 only.
uses_cmpxchg8b:
        lock cmpxchg8b (%esi)
        ret

uses_cpuid:
        cpuid
        ret

uses_rdtsc:
        rdtsc
        ret

# The Pentium II's FPU state save: flagged for i586 and i486. AMD's
# 3DNow femms, SSE3's fisttp (on the x87 stack), monitor and mwait:
# flagged at every level, though none names an SSE register.
uses_fxsave:
        fxsave  (%esi)
        ret

uses_femms:
        femms
        ret

uses_3dnow:
        pfadd   %mm1, %mm0
        ret

uses_monitor:
        monitor
        ret

uses_mwait:
        mwait
        ret

uses_fisttp:
        fisttpl (%esi)
        ret

# The Pentium Pro's additions: flagged for i586 only.
uses_cmov:
        cmpl    %ebx, %eax
        cmovne  %ebx, %eax
        ret

uses_fucomi:
        fucomi  %st(1), %st
        ret

# The padding gcc emits between functions when it may use Pentium Pro
# instructions: "cs nopw 0x0(%eax,%eax,1)", ten bytes, 0F 1F inside.
# Written as bytes because assemblers pick their own padding.
uses_long_nop:
        .byte   0x66, 0x2e, 0x0f, 0x1f, 0x84, 0x00, 0x00, 0x00, 0x00, 0x00
        ret

# MMX, which the Pentium II has and the original Pentium doesn't.
uses_mmx:
        paddb   %mm1, %mm0
        emms
        ret

# SSE: flagged at both levels.
uses_sse:
        addps   %xmm1, %xmm0
        ret

# BMI1, on ordinary registers (2013 and later): flagged at both levels.
uses_cvttss2si_memory:
        cvttss2si (%esi), %eax
        ret
uses_mask_register:
        kmovw   %k1, %eax
        ret
uses_bmi:
        andn    %ecx, %ebx, %eax
        ret

# tzcnt, F3 0F BC: bsf with a rep prefix, which a CPU without BMI1
# runs as bsf. Never flagged, only counted: LLVM writes every bsf this
# way.
uses_tzcnt:
        tzcnt   %ecx, %eax
        ret
