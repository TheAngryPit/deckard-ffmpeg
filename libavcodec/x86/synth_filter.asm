;******************************************************************************
;* SSE-optimized functions for the DCA decoder
;* Copyright (C) 2012-2014 Christophe Gisquet <christophe.gisquet@gmail.com>
;*
;* This file is part of FFmpeg.
;*
;* FFmpeg is free software; you can redistribute it and/or
;* modify it under the terms of the GNU Lesser General Public
;* License as published by the Free Software Foundation; either
;* version 2.1 of the License, or (at your option) any later version.
;*
;* FFmpeg is distributed in the hope that it will be useful,
;* but WITHOUT ANY WARRANTY; without even the implied warranty of
;* MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
;* Lesser General Public License for more details.
;*
;* You should have received a copy of the GNU Lesser General Public
;* License along with FFmpeg; if not, write to the Free Software
;* Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA
;******************************************************************************

%include "libavutil/x86/x86util.asm"

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
SECTION_RODATA 32
pd_rev8:     dd 7, 6, 5, 4, 3, 2, 1, 0
pd_1_shl_21: times 8 dd (1 << 21)
pd_1_shl_20: times 8 dd (1 << 20)
pq_rnd21:    times 4 dq (1 << 20)
pq_rnd20:    times 4 dq (1 << 19)
pd_min23:    times 8 dd -0x800000
pd_max23:    times 8 dd  0x7fffff
%endif

SECTION .text

%macro SETZERO 1
%if cpuflag(sse2) && notcpuflag(avx)
    pxor          %1, %1
%else
    xorps         %1, %1, %1
%endif
%endmacro

%macro SHUF 3
%if cpuflag(avx)
    mova          %3, [%2 - 16]
    vperm2f128    %1, %3, %3, 1
    vshufps       %1, %1, %1, q0123
%elif cpuflag(sse2)
    pshufd        %1, [%2], q0123
%else
    mova          %1, [%2]
    shufps        %1, %1, q0123
%endif
%endmacro

%macro INNER_LOOP   1
    ; reading backwards:  ptr1 = synth_buf + j + i; ptr2 = synth_buf + j - i
    ;~ a += window[i + j]      * (-synth_buf[15 - i + j])
    ;~ b += window[i + j + 16] * (synth_buf[i + j])
    SHUF          m5,  ptr2 + j + (15 - 3) * 4, m6
    mova          m6, [ptr1 + j]
%if ARCH_X86_64
    SHUF         m11,  ptr2 + j + (15 - 3) * 4 - mmsize, m12
    mova         m12, [ptr1 + j + mmsize]
%endif
%if cpuflag(fma3)
    fmaddps       m2, m6,  [win + %1 + j + 16 * 4], m2
    fnmaddps      m1, m5,  [win + %1 + j], m1
%if ARCH_X86_64
    fmaddps       m8, m12, [win + %1 + j + mmsize + 16 * 4], m8
    fnmaddps      m7, m11, [win + %1 + j + mmsize], m7
%endif
%else ; non-FMA
    mulps         m6, m6,  [win + %1 + j + 16 * 4]
    mulps         m5, m5,  [win + %1 + j]
%if ARCH_X86_64
    mulps        m12, m12, [win + %1 + j + mmsize + 16 * 4]
    mulps        m11, m11, [win + %1 + j + mmsize]
%endif
    addps         m2, m2, m6
    subps         m1, m1, m5
%if ARCH_X86_64
    addps         m8, m8, m12
    subps         m7, m7, m11
%endif
%endif ; cpuflag(fma3)
    ;~ c += window[i + j + 32] * (synth_buf[16 + i + j])
    ;~ d += window[i + j + 48] * (synth_buf[31 - i + j])
    SHUF          m6,  ptr2 + j + (31 - 3) * 4, m5
    mova          m5, [ptr1 + j + 16 * 4]
%if ARCH_X86_64
    SHUF         m12,  ptr2 + j + (31 - 3) * 4 - mmsize, m11
    mova         m11, [ptr1 + j + mmsize + 16 * 4]
%endif
%if cpuflag(fma3)
    fmaddps       m3, m5,  [win + %1 + j + 32 * 4], m3
    fmaddps       m4, m6,  [win + %1 + j + 48 * 4], m4
%if ARCH_X86_64
    fmaddps       m9, m11, [win + %1 + j + mmsize + 32 * 4], m9
    fmaddps      m10, m12, [win + %1 + j + mmsize + 48 * 4], m10
%endif
%else ; non-FMA
    mulps         m5, m5,  [win + %1 + j + 32 * 4]
    mulps         m6, m6,  [win + %1 + j + 48 * 4]
%if ARCH_X86_64
    mulps        m11, m11, [win + %1 + j + mmsize + 32 * 4]
    mulps        m12, m12, [win + %1 + j + mmsize + 48 * 4]
%endif
    addps         m3, m3, m5
    addps         m4, m4, m6
%if ARCH_X86_64
    addps         m9, m9, m11
    addps        m10, m10, m12
%endif
%endif ; cpuflag(fma3)
    sub            j, 64 * 4
%endmacro

; void ff_synth_filter_inner_<opt>(float *synth_buf, float synth_buf2[32],
;                                  const float window[512], float out[32],
;                                  intptr_t offset, float scale)
%macro SYNTH_FILTER 0
cglobal synth_filter_inner, 0, 6 + 4 * ARCH_X86_64, 7 + 6 * ARCH_X86_64, \
                              synth_buf, synth_buf2, window, out, off, scale
%define scale m0
%if ARCH_X86_32 || WIN64
%if notcpuflag(avx)
    movd       scale, scalem
    SPLATD        m0
%else
    VBROADCASTSS  m0, scalem
%endif
; Make sure offset is in a register and not on the stack
%define OFFQ  r4q
%else
    SPLATD      xmm0
%if cpuflag(avx)
    vinsertf128   m0, m0, xmm0, 1
%endif
%define OFFQ  offq
%endif
    ; prepare inner counter limit 1
    mov          r5q, 480
    sub          r5q, offmp
    and          r5q, -64
    shl          r5q, 2
%if ARCH_X86_32 || notcpuflag(avx)
    mov         OFFQ, r5q
%define i        r5q
    mov            i, 16 * 4 - (ARCH_X86_64 + 1) * mmsize  ; main loop counter
%else
%define i 0
%define OFFQ  r5q
%endif

%define buf2     synth_buf2q
%if ARCH_X86_32
    mov         buf2, synth_buf2mp
%endif
.mainloop:
    ; m1 = a  m2 = b  m3 = c  m4 = d
    SETZERO       m3
    SETZERO       m4
    mova          m1, [buf2 + i]
    mova          m2, [buf2 + i + 16 * 4]
%if ARCH_X86_32
%define ptr1     r0q
%define ptr2     r1q
%define win      r2q
%define j        r3q
    mov          win, windowm
    mov         ptr1, synth_bufm
%if ARCH_X86_32 || notcpuflag(avx)
    add          win, i
    add         ptr1, i
%endif
%else ; ARCH_X86_64
%define ptr1     r6q
%define ptr2     r7q ; must be loaded
%define win      r8q
%define j        r9q
    SETZERO       m9
    SETZERO      m10
    mova          m7, [buf2 + i + mmsize]
    mova          m8, [buf2 + i + mmsize + 16 * 4]
    lea          win, [windowq + i]
    lea         ptr1, [synth_bufq + i]
%endif
    mov         ptr2, synth_bufmp
    ; prepare the inner loop counter
    mov            j, OFFQ
%if ARCH_X86_32 || notcpuflag(avx)
    sub         ptr2, i
%endif
.loop1:
    INNER_LOOP  0
    jge       .loop1

    mov            j, 448 * 4
    sub            j, OFFQ
    jz          .end
    sub         ptr1, j
    sub         ptr2, j
    add          win, OFFQ ; now at j-64, so define OFFSET
    sub            j, 64 * 4
.loop2:
    INNER_LOOP  64 * 4
    jge       .loop2

.end:
%if ARCH_X86_32
    mov         buf2, synth_buf2m ; needed for next iteration anyway
    mov         outq, outmp       ; j, which will be set again during it
%endif
    ;~ out[i]      = a * scale;
    ;~ out[i + 16] = b * scale;
    mulps         m1, m1, scale
    mulps         m2, m2, scale
%if ARCH_X86_64
    mulps         m7, m7, scale
    mulps         m8, m8, scale
%endif
    ;~ synth_buf2[i]      = c;
    ;~ synth_buf2[i + 16] = d;
    mova   [buf2 + i +  0 * 4], m3
    mova   [buf2 + i + 16 * 4], m4
%if ARCH_X86_64
    mova   [buf2 + i +  0 * 4 + mmsize], m9
    mova   [buf2 + i + 16 * 4 + mmsize], m10
%endif
    ;~ out[i]      = a;
    ;~ out[i + 16] = a;
    mova   [outq + i +  0 * 4], m1
    mova   [outq + i + 16 * 4], m2
%if ARCH_X86_64
    mova   [outq + i +  0 * 4 + mmsize], m7
    mova   [outq + i + 16 * 4 + mmsize], m8
%endif
%if ARCH_X86_32 || notcpuflag(avx)
    sub            i, (ARCH_X86_64 + 1) * mmsize
    jge    .mainloop
%endif
    RET
%endmacro

INIT_XMM sse2
SYNTH_FILTER
INIT_YMM avx
SYNTH_FILTER
INIT_YMM fma3
SYNTH_FILTER

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL

%undef ptr1
%undef ptr2
%undef win
%undef j
%undef i
%undef buf2
%undef scale
%undef OFFQ

%macro INNER_LOOP_F64_AVX2 0
    movu         m8, [p2q + 32]
    movu         m9, [p2q]
    vpermps      m8, m12, m8
    vpermps      m9, m12, m9
    vfnmadd231ps m0, m8,  [pwq]
    vfnmadd231ps m1, m9,  [pwq + 32]

    movu         m8, [p1q]
    movu         m9, [p1q + 32]
    vfmadd231ps  m2, m8,  [pwq + 128]
    vfmadd231ps  m3, m9,  [pwq + 160]

    movu         m8, [p1q + 128]
    movu         m9, [p1q + 160]
    vfmadd231ps  m4, m8,  [pwq + 256]
    vfmadd231ps  m5, m9,  [pwq + 288]

    movu         m8, [p2q + 160]
    movu         m9, [p2q + 128]
    vpermps      m8, m12, m8
    vpermps      m9, m12, m9
    vfmadd231ps  m6, m8,  [pwq + 384]
    vfmadd231ps  m7, m9,  [pwq + 416]

    add         p1q, 512
    add         p2q, 512
    add         pwq, 512
%endmacro

; void ff_synth_filter_inner_float_64_avx2(float *synth_buf, float synth_buf2[64],
;                                          const float window[1024], float out[64],
;                                          intptr_t offset, float scale)
INIT_YMM avx2
cglobal synth_filter_inner_float_64, 5, 12, 14, \
        synth_buf, synth_buf2, window, out, off, scale, n2, p1, p2, pw, cnt, revbase
%if WIN64
    vbroadcastss m13, scalem
%else
    vbroadcastss m13, xm0
%endif
    mov          r5q, 1151
    sub          r5q, offq
    shr          r5q, 7                 ; n1 = (1024 - offset + 127) >> 7
    mov         offq, r5q               ; offq holds n1
    mov          n2q, 8
    sub          n2q, r5q               ; n2 = 8 - n1

    lea     revbaseq, [synth_bufq + 16 * 4]
    mova         m12, [pd_rev8]
    mov          r5d, 2                 ; 2 * 16 = 32 floats
.outer:
    mov          p1q, synth_bufq
    mov          p2q, revbaseq
    mov          pwq, windowq

    movu          m0, [synth_buf2q]
    movu          m1, [synth_buf2q + 32]
    movu          m2, [synth_buf2q + 128]
    movu          m3, [synth_buf2q + 160]
    vxorps        m4, m4, m4
    vxorps        m5, m5, m5
    vxorps        m6, m6, m6
    vxorps        m7, m7, m7

    mov         cntq, offq
.loop1:
    INNER_LOOP_F64_AVX2
    dec         cntq
    jg .loop1

    test         n2q, n2q
    jz .store
    sub          p1q, 4096
    sub          p2q, 4096
    mov         cntq, n2q
.loop2:
    INNER_LOOP_F64_AVX2
    dec         cntq
    jg .loop2

.store:
    vmulps        m0, m0, m13
    vmulps        m1, m1, m13
    vmulps        m2, m2, m13
    vmulps        m3, m3, m13
    movu [outq      ], m0
    movu [outq +  32], m1
    movu [outq + 128], m2
    movu [outq + 160], m3
    movu [synth_buf2q      ], m4
    movu [synth_buf2q +  32], m5
    movu [synth_buf2q + 128], m6
    movu [synth_buf2q + 160], m7

    add   synth_bufq, 64
    sub     revbaseq, 64
    add      windowq, 64
    add  synth_buf2q, 64
    add         outq, 64
    dec          r5d
    jg .outer
    RET

%macro FIXED_MAC8 4 ; acc_ev, acc_od, w_reg, s_reg
    vpmuldq      m11, %3, %4
    vpaddq        %1, %1, m11
    vpsrlq        %3, %3, 32
    vpsrlq        %4, %4, 32
    vpmuldq      m12, %3, %4
    vpaddq        %2, %2, m12
%endmacro

; %1 = suffix (empty or _64), %2 = bands (32 or 64), %3 = shift (21 or 20)
%macro SYNTH_FILTER_FIXED_AVX2 3
%assign _B       (%2 / 2)
%assign _B_BYTES (_B * 4)
%assign _STEP    (4 * _B_BYTES)
%assign _WRAP    (32 * _B_BYTES)
%assign _NITERS  (_B / 8)

INIT_YMM avx2
cglobal synth_filter_inner_fixed%1, 5, 12, 13, \
        synth_buf, synth_buf2, window, out, off, outer, n2, p1, p2, pw, cnt, revbase
%if %2 == 32
    mov       outerq, 575
    sub       outerq, offq
    shr       outerq, 6
%else
    mov       outerq, 1151
    sub       outerq, offq
    shr       outerq, 7
%endif
    mov         offq, outerq            ; n1
    mov          n2q, 8
    sub          n2q, outerq            ; n2

    lea     revbaseq, [synth_bufq + (_B - 8) * 4]
    mova          m8, [pd_rev8]
    mov       outerd, _NITERS
.outer:
    mov          p1q, synth_bufq
    mov          p2q, revbaseq
    mov          pwq, windowq

    mova          m4, [pq_rnd%3]
    mova          m5, m4
    mova          m6, m4
    mova          m7, m4

    movu          m9, [synth_buf2q]
    movu         m10, [synth_buf2q + _B_BYTES]
    mova         m11, [pd_1_shl_%3]
    vpmuldq       m0, m9,  m11
    vpsrlq        m9, m9,  32
    vpmuldq       m1, m9,  m11
    vpmuldq       m2, m10, m11
    vpsrlq       m10, m10, 32
    vpmuldq       m3, m10, m11
    vpaddq        m0, m0,  m4
    vpaddq        m1, m1,  m4
    vpaddq        m2, m2,  m4
    vpaddq        m3, m3,  m4

    mov         cntq, offq
.loop1:
    movu          m9, [pwq]
    movu         m10, [p1q]
    FIXED_MAC8    m0, m1, m9, m10

    movu          m9, [pwq + _B_BYTES]
    movu         m10, [p2q]
    vpermd       m10, m8, m10
    FIXED_MAC8    m2, m3, m9, m10

    movu          m9, [pwq + 2 * _B_BYTES]
    movu         m10, [p1q + _B_BYTES]
    FIXED_MAC8    m4, m5, m9, m10

    movu          m9, [pwq + 3 * _B_BYTES]
    movu         m10, [p2q + _B_BYTES]
    vpermd       m10, m8, m10
    FIXED_MAC8    m6, m7, m9, m10

    add          p1q, _STEP
    add          p2q, _STEP
    add          pwq, _STEP
    dec         cntq
    jg .loop1

    test         n2q, n2q
    jz .store
    sub          p1q, _WRAP
    sub          p2q, _WRAP
    mov         cntq, n2q
.loop2:
    movu          m9, [pwq]
    movu         m10, [p1q]
    FIXED_MAC8    m0, m1, m9, m10

    movu          m9, [pwq + _B_BYTES]
    movu         m10, [p2q]
    vpermd       m10, m8, m10
    FIXED_MAC8    m2, m3, m9, m10

    movu          m9, [pwq + 2 * _B_BYTES]
    movu         m10, [p1q + _B_BYTES]
    FIXED_MAC8    m4, m5, m9, m10

    movu          m9, [pwq + 3 * _B_BYTES]
    movu         m10, [p2q + _B_BYTES]
    vpermd       m10, m8, m10
    FIXED_MAC8    m6, m7, m9, m10

    add          p1q, _STEP
    add          p2q, _STEP
    add          pwq, _STEP
    dec         cntq
    jg .loop2

.store:
    mova          m9, [pd_min23]
    mova         m10, [pd_max23]
    vpsrlq        m0, m0, %3
    vpsllq        m1, m1, 32 - %3
    vpblendd      m0, m0, m1, 0xAA
    vpmaxsd       m0, m0, m9
    vpminsd       m0, m0, m10
    movu      [outq], m0

    vpsrlq        m2, m2, %3
    vpsllq        m3, m3, 32 - %3
    vpblendd      m2, m2, m3, 0xAA
    vpmaxsd       m2, m2, m9
    vpminsd       m2, m2, m10
    movu [outq + _B_BYTES], m2

    vpsrlq        m4, m4, %3
    vpsllq        m5, m5, 32 - %3
    vpblendd      m4, m4, m5, 0xAA
    movu [synth_buf2q], m4

    vpsrlq        m6, m6, %3
    vpsllq        m7, m7, 32 - %3
    vpblendd      m6, m6, m7, 0xAA
    movu [synth_buf2q + _B_BYTES], m6

    add   synth_bufq, 32
    sub     revbaseq, 32
    add      windowq, 32
    add  synth_buf2q, 32
    add         outq, 32
    dec       outerd
    jg .outer
    RET
%endmacro

SYNTH_FILTER_FIXED_AVX2 ,    32, 21
SYNTH_FILTER_FIXED_AVX2 _64, 64, 20

%endif ; ARCH_X86_64 && HAVE_AVX2_EXTERNAL
