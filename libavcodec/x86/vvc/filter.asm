;******************************************************************************
;* VVC AVX2 filters: LMCS, ALF CC/recon, GPM, PROF, and Deblocking (LF)
;*
;* Copyright (c) 2026 Tim Soret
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

%if ARCH_X86_64
%if HAVE_AVX2_EXTERNAL

SECTION_RODATA 32

ALIGN 32
pd_max_8:     times 8 dd 255
pd_max_10:    times 8 dd 1023
pd_max_12:    times 8 dd 4095
pd_maxm1_10:  times 8 dd 1022
pd_maxm1_12:  times 8 dd 4094
pd_0xffff:    times 8 dd 0xffff
pd_cc_min_8:  times 8 dd -128
pd_cc_max_8:  times 8 dd 127
pd_cc_min_10: times 8 dd -512
pd_cc_max_10: times 8 dd 511
pd_cc_min_12: times 8 dd -2048
pd_cc_max_12: times 8 dd 2047
pd_64:        times 8 dd 64
pd_32:        times 8 dd 32
pd_8:         times 8 dd 8
pd_4:         times 8 dd 4
pd_2:         times 8 dd 2
pd_1:         times 8 dd 1
pd_gpm_off_8:  times 8 dd 256
pd_gpm_off_10: times 8 dd 64
pd_gpm_off_12: times 8 dd 16
pd_prof_off_8:  times 8 dd 32
pd_prof_off_10: times 8 dd 8
pd_prof_off_12: times 8 dd 2
pd_prof_min:  times 8 dd -8192
pd_prof_max:  times 8 dd 8191
pw_8:         times 16 dw 8
pb_even8:     db 0, 2, 4, 6, 8, 10, 12, 14, -1, -1, -1, -1, -1, -1, -1, -1
              db 0, 2, 4, 6, 8, 10, 12, 14, -1, -1, -1, -1, -1, -1, -1, -1
pb_odd8:      db 1, 3, 5, 7, 9, 11, 13, 15, -1, -1, -1, -1, -1, -1, -1, -1
              db 1, 3, 5, 7, 9, 11, 13, 15, -1, -1, -1, -1, -1, -1, -1, -1
pb_rev8:      db 7, 6, 5, 4, 3, 2, 1, 0, -1, -1, -1, -1, -1, -1, -1, -1
pb_rev4:      db 3, 2, 1, 0, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1
pb_gpm_p2_8:  db 0, 2, 4, 6, 9, 11, 13, 15, -1, -1, -1, -1, -1, -1, -1, -1
pb_gpm_m2_8:  db 7, 5, 3, 1, 14, 12, 10, 8, -1, -1, -1, -1, -1, -1, -1, -1
pb_gpm_p2_4:  db 0, 2, 5, 7, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1
pb_gpm_m2_4:  db 3, 1, 6, 4, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1
pb_d2w:       db 0, 1, 4, 5, 8, 9, 12, 13, -1, -1, -1, -1, -1, -1, -1, -1
              db 0, 1, 4, 5, 8, 9, 12, 13, -1, -1, -1, -1, -1, -1, -1, -1
pb_d2b_lo4:   db 0, 4, 8, 12, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1
              db 0, 4, 8, 12, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1

; ALF recon_coeff_and_clip permutation tables (4 transpose_idx x 16 bytes)
; index[0] = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 }
; index[1] = { 9, 4, 10, 8, 1, 5, 11, 7, 3, 0, 2, 6 }
; index[2] = { 0, 3, 2, 1, 8, 7, 6, 5, 4, 9, 10, 11 }
; index[3] = { 9, 8, 10, 4, 3, 7, 11, 5, 1, 0, 2, 6 }
ALIGN 16
alf_perm_lo0:
    db  0,  1,  2,  3,  4,  5,  6,  7,  8,  9, 10, 11, 12, 13, 14, 15
    db -1, -1,  8,  9, -1, -1, -1, -1,  2,  3, 10, 11, -1, -1, 14, 15
    db  0,  1,  6,  7,  4,  5,  2,  3, -1, -1, 14, 15, 12, 13, 10, 11
    db -1, -1, -1, -1, -1, -1,  8,  9,  6,  7, 14, 15, -1, -1, 10, 11
ALIGN 16
alf_perm_lo1:
    db -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1
    db  2,  3, -1, -1,  4,  5,  0,  1, -1, -1, -1, -1,  6,  7, -1, -1
    db -1, -1, -1, -1, -1, -1, -1, -1,  0,  1, -1, -1, -1, -1, -1, -1
    db  2,  3,  0,  1,  4,  5, -1, -1, -1, -1, -1, -1,  6,  7, -1, -1
ALIGN 16
alf_perm_hi0:
    db -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1
    db  6,  7,  0,  1,  4,  5, 12, 13, -1, -1, -1, -1, -1, -1, -1, -1
    db  8,  9, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1
    db  2,  3,  0,  1,  4,  5, 12, 13, -1, -1, -1, -1, -1, -1, -1, -1
ALIGN 16
alf_perm_hi1:
    db  0,  1,  2,  3,  4,  5,  6,  7, -1, -1, -1, -1, -1, -1, -1, -1
    db -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1
    db -1, -1,  2,  3,  4,  5,  6,  7, -1, -1, -1, -1, -1, -1, -1, -1
    db -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1
ALIGN 16
alf_cperm:
    db  0,  1,  2,  3,  4,  5,  6,  7,  8,  9, 10, 11, -1, -1, -1, -1
    db  9,  4, 10,  8,  1,  5, 11,  7,  3,  0,  2,  6, -1, -1, -1, -1
    db  0,  3,  2,  1,  8,  7,  6,  5,  4,  9, 10, 11, -1, -1, -1, -1
    db  9,  8, 10,  4,  3,  7, 11,  5,  1,  0,  2,  6, -1, -1, -1, -1

ALIGN 16
alf_clip_lo_8:  db 0, 32, 8, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
alf_clip_hi_8:  db 1,  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
alf_clip_lo_10: db 0, 128, 32, 8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
alf_clip_hi_10: db 4,   0,  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
alf_clip_lo_12: db 0,  0, 128, 32, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
alf_clip_hi_12: db 16, 2,   0,  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0

; Large deblocking weights: (wm, wr, tc_mul) per tap k
ALIGN 16
lf_large_w3: dd 53, 11, 6,  32, 32, 4,  11, 53, 2
lf_large_w5: dd 58,  6, 6,  45, 19, 5,  32, 32, 4,  19, 45, 3,   6, 58, 2
lf_large_w7: dd 59,  5, 6,  50, 14, 5,  41, 23, 4,  32, 32, 3,  23, 41, 2,  14, 50, 1,   5, 59, 1

SECTION .text

;=============================================================================
; 1. LMCS FILTER (8/10/12-bit)
; void ff_vvc_lmcs_filter_{8,10,12}_avx2(uint8_t *dst, ptrdiff_t dst_stride,
;                                        int width, int height, const void *lut)
;=============================================================================

INIT_XMM avx2
cglobal vvc_lmcs_filter_8, 5, 10, 0, dst, stride, w, h, lut, x, t0, t1, t2, t3
    movsxdifnidn    wq, wd
.row:
    xor             xd, xd
    lea            t0d, [wd - 3]
    cmp             xd, t0d
    jge .tail
.loop4:
    movzx          t0d, byte [dstq + xq]
    movzx          t1d, byte [dstq + xq + 1]
    movzx          t2d, byte [dstq + xq + 2]
    movzx          t3d, byte [dstq + xq + 3]
    mov            t0b, [lutq + t0q]
    mov            t1b, [lutq + t1q]
    mov            t2b, [lutq + t2q]
    mov            t3b, [lutq + t3q]
    mov  [dstq + xq],   t0b
    mov  [dstq + xq+1], t1b
    mov  [dstq + xq+2], t2b
    mov  [dstq + xq+3], t3b
    add             xd, 4
    lea            t0d, [wd - 3]
    cmp             xd, t0d
    jl .loop4
.tail:
    cmp             xd, wd
    jge .next_row
.loop1:
    movzx          t0d, byte [dstq + xq]
    mov            t0b, [lutq + t0q]
    mov   [dstq + xq],  t0b
    inc             xd
    cmp             xd, wd
    jl .loop1
.next_row:
    add           dstq, strideq
    dec             hd
    jnz .row
    RET

%macro LMCS_FILTER_HBD 1 ; bd (10 or 12)
INIT_YMM avx2
cglobal vvc_lmcs_filter_%1, 5, 8, 10, dst, stride, w, h, lut, x, lim, tmp
    movsxdifnidn    wq, wd
    mova            m7, [pd_max_%1]
    mova            m8, [pd_maxm1_%1]
    mova            m9, [pd_0xffff]
.row:
    xor             xd, xd
    lea           limd, [wd - 15]
    cmp             xd, limd
    jge .try8
.loop16:
    pmovzxwd        m0, [dstq + xq*2]
    pmovzxwd        m4, [dstq + xq*2 + 16]
    pminsd          m1, m0, m8
    pminsd          m5, m4, m8
    pcmpeqd         m2, m2, m2
    pcmpeqd         m6, m6, m6
    vpgatherdd      m3, [lutq + m1*2], m2
    vpgatherdd      m2, [lutq + m5*2], m6
    pcmpeqd         m1, m0, m7
    pcmpeqd         m5, m4, m7
    psrld           m0, m3, 16
    psrld           m4, m2, 16
    vpblendvb       m3, m3, m0, m1
    vpblendvb       m2, m2, m4, m5
    pand            m3, m9
    pand            m2, m9
    packusdw        m3, m2
    vpermq          m3, m3, q3120
    movu  [dstq + xq*2], m3
    add             xd, 16
    cmp             xd, limd
    jl .loop16
.try8:
    lea           limd, [wd - 7]
    cmp             xd, limd
    jge .tail
    pmovzxwd        m0, [dstq + xq*2]
    pminsd          m1, m0, m8
    pcmpeqd         m2, m2, m2
    vpgatherdd      m3, [lutq + m1*2], m2
    pcmpeqd         m1, m0, m7
    psrld           m0, m3, 16
    vpblendvb       m3, m3, m0, m1
    pand            m3, m9
    packusdw        m3, m3
    vpermq          m3, m3, q3120
    movu  [dstq + xq*2], xm3
    add             xd, 8
.tail:
    cmp             xd, wd
    jge .next_row
.loop1:
    movzx         tmpd, word [dstq + xq*2]
    movzx         tmpd, word [lutq + tmpq*2]
    mov   [dstq + xq*2], tmpw
    inc             xd
    cmp             xd, wd
    jl .loop1
.next_row:
    add           dstq, strideq
    dec             hd
    jnz .row
    RET
%endmacro

LMCS_FILTER_HBD 10
LMCS_FILTER_HBD 12

;=============================================================================
; 2. ALF RECON COEFF AND CLIP (8/10/12-bit)
; void ff_vvc_alf_recon_coeff_and_clip_{8,10,12}_avx2(
;     int16_t *coeff, int16_t *clip, const int *class_idx,
;     const int *transpose_idx, int size, const int16_t *coeff_set,
;     const uint8_t *clip_idx_set, const uint8_t *class_to_filt)
;=============================================================================

%macro ALF_RECON_FN 1 ; bd
INIT_XMM avx2
cglobal vvc_alf_recon_coeff_and_clip_%1, 8, 13, 8, coeff, clip, cidx, tidx, size, cset, clipset, c2f, ci, ti, ptr, base, tmp
    test         sized, sized
    jle .done
    mova            m6, [alf_clip_lo_%1]
    mova            m7, [alf_clip_hi_%1]
    lea          baseq, [alf_perm_lo0]
.loop:
    mov            cid, [cidxq]
    mov            tid, [tidxq]
    add          cidxq, 4
    add          tidxq, 4
    shl            tiq, 4

    ; Coeff: load exact 24 bytes (16 + 8) from coeff_set + c2f[ci] * 12
    movzx         tmpd, byte [c2fq + ciq]
    lea           ptrq, [tmpq + tmpq*2]
    lea           ptrq, [csetq + ptrq*8]
    movu            m0, [ptrq]
    movq            m1, [ptrq + 16]

    pshufb          m2, m0, [baseq + tiq]
    pshufb          m3, m1, [baseq + tiq + 64]
    por             m2, m3
    movu       [coeffq], m2

    pshufb          m4, m0, [baseq + tiq + 128]
    pshufb          m5, m1, [baseq + tiq + 192]
    por             m4, m5
    movq  [coeffq + 16], m4
    add         coeffq, 24

    ; Clip: load exact 12 bytes (8 + 4) from clip_idx_set + ci * 12
    lea           ptrq, [ciq + ciq*2]
    lea           ptrq, [clipsetq + ptrq*4]
    movq            m0, [ptrq]
    movd            m1, [ptrq + 8]
    punpcklqdq      m0, m1
    pshufb          m0, [baseq + tiq + 256]     ; alf_cperm[t]
    pshufb          m2, m6, m0                  ; low bytes of clip_set[idx]
    pshufb          m3, m7, m0                  ; high bytes of clip_set[idx]
    punpcklbw       m4, m2, m3
    punpckhbw       m5, m2, m3
    movu        [clipq], m4
    movq   [clipq + 16], m5
    add          clipq, 24

    dec          sized
    jnz .loop
.done:
    RET
%endmacro

ALF_RECON_FN  8
ALF_RECON_FN 10
ALF_RECON_FN 12

;=============================================================================
; 3. ALF CC FILTER ROW KERNEL (8/10/12-bit, hs in {0, 1})
; void ff_vvc_alf_filter_cc_row_{8,10,12}_avx2(
;     uint8_t *dst, const uint8_t *s0, const uint8_t *s1, const uint8_t *s2,
;     const uint8_t *s3, int width, const int16_t *filter, int hs)
;=============================================================================

; Load 8 pixels as 8 int16_t in xm%1 (bd == 8 or 16, hs == 0 or 1)
%macro CC_LOAD8 4 ; xdst, ptr, bd, hs
%if %3 == 8
%if %4 == 0
    pmovzxbw       %1, [%2]
%else
    movu           %1, [%2]
    pshufb         %1, [pb_even8]
    pmovzxbw       %1, %1
%endif
%else
%if %4 == 0
    movu           %1, [%2]
%else
    movu          m14, [%2]
    pand          m14, [pd_0xffff]
    packusdw      m14, m14
    vpermq        m14, m14, q3120
    mova           %1, xm14
%endif
%endif
%endmacro

; Compute 8 pixels of CC-ALF given xm0=c (s1), xm1=s0, xm2=s1_m1, xm3=s1_p1,
; xm4=s2_m1, xm5=s2, xm6=s2_p1, xm7=s3, using filter vectors m8..m11 and
; constants m12 (cc_min), m13 (cc_max). Stores 8 pixels to [dstq + xq*bpc].
%macro CC_CALC8 1 ; bd
    psubw          xm1, xm0                     ; s0 - c
    psubw          xm7, xm0                     ; s3 - c
    punpcklwd     xm14, xm1, xm7
    punpckhwd     xm15, xm1, xm7
    vinserti128    m14, m14, xm15, 1
    pmaddwd        m14, m8                      ; f0*(s0-c) + f6*(s3-c)

    psubw          xm2, xm0                     ; s1[-1] - c
    psubw          xm3, xm0                     ; s1[+1] - c
    punpcklwd      xm1, xm2, xm3
    punpckhwd      xm7, xm2, xm3
    vinserti128     m1, m1, xm7, 1
    pmaddwd         m1, m9                      ; f1*(s1[-1]-c) + f2*(s1[+1]-c)
    paddd          m14, m1

    psubw          xm4, xm0                     ; s2[-1] - c
    psubw          xm6, xm0                     ; s2[+1] - c
    punpcklwd      xm1, xm4, xm6
    punpckhwd      xm7, xm4, xm6
    vinserti128     m1, m1, xm7, 1
    pmaddwd         m1, m10                     ; f3*(s2[-1]-c) + f5*(s2[+1]-c)
    paddd          m14, m1

    psubw          xm5, xm0                     ; s2 - c
    pmovsxwd        m5, xm5
    pmulld          m5, m11                     ; f4*(s2-c)
    paddd          m14, m5
    paddd          m14, [pd_64]
    psrad          m14, 7
    pmaxsd         m14, m12                     ; -(1 << (bd-1))
    pminsd         m14, m13                     ;  (1 << (bd-1)) - 1
%if %1 == 8
    pmovzxbd        m1, [dstq + xq]
%else
    pmovzxwd        m1, [dstq + xq*2]
%endif
    paddd          m14, m1
    pxor            m1, m1
    pmaxsd         m14, m1
    pminsd         m14, [pd_max_%1]
    packusdw       m14, m14
    vpermq         m14, m14, q3120
%if %1 == 8
    packuswb      xm14, xm14
    movq    [dstq + xq], xm14
%else
    movu  [dstq + xq*2], xm14
%endif
%endmacro

%macro CC_TAP 4 ; ptr, off, flt_off, bd
    movd       sumd, xm0
%if %4 == 8
    movzx      tmpd, byte [%1 + lxq + (%2)]
%else
    movzx      tmpd, word [%1 + lxq + (%2)*2]
%endif
    sub        tmpd, sumd
    movsx      sumd, word [fltq + %3]
    imul       tmpd, sumd
    movd       sumd, xm1
    add        sumd, tmpd
    movd        xm1, sumd
%endmacro

%macro ALF_CC_ROW_FN 1 ; bd
INIT_YMM avx2
cglobal vvc_alf_filter_cc_row_%1, 8, 12, 16, dst, s0, s1, s2, s3, w, flt, hs, x, lx, sum, tmp
    movsxdifnidn    wq, wd
    ; Broadcast filter pairs:
    ; m8  = (f0, f6) x 8
    ; m9  = (f1, f2) x 8
    ; m10 = (f3, f5) x 8
    ; m11 = f4 x 8 (int32)
    movzx         tmpd, word [fltq + 0]
    movzx         sumd, word [fltq + 12]
    shl           sumd, 16
    or            tmpd, sumd
    movd           xm8, tmpd
    vpbroadcastd    m8, xm8

    movd           xm9, [fltq + 2]              ; (f1, f2)
    vpbroadcastd    m9, xm9

    movzx         tmpd, word [fltq + 6]
    movzx         sumd, word [fltq + 10]
    shl           sumd, 16
    or            tmpd, sumd
    movd          xm10, tmpd
    vpbroadcastd   m10, xm10

    movsx         tmpd, word [fltq + 8]         ; f4
    movd          xm11, tmpd
    vpbroadcastd   m11, xm11

    mova           m12, [pd_cc_min_%1]
    mova           m13, [pd_cc_max_%1]

    xor             xd, xd
    test           hsd, hsd
    jnz .hs1

    ; hs == 0
    lea           tmpd, [wd - 7]
    cmp             xd, tmpd
    jge .tail
.loop_hs0:
%if %1 == 8
    pmovzxbw       xm0, [s1q + xq]
    pmovzxbw       xm1, [s0q + xq]
    pmovzxbw       xm2, [s1q + xq - 1]
    pmovzxbw       xm3, [s1q + xq + 1]
    pmovzxbw       xm4, [s2q + xq - 1]
    pmovzxbw       xm5, [s2q + xq]
    pmovzxbw       xm6, [s2q + xq + 1]
    pmovzxbw       xm7, [s3q + xq]
%else
    movu           xm0, [s1q + xq*2]
    movu           xm1, [s0q + xq*2]
    movu           xm2, [s1q + xq*2 - 2]
    movu           xm3, [s1q + xq*2 + 2]
    movu           xm4, [s2q + xq*2 - 2]
    movu           xm5, [s2q + xq*2]
    movu           xm6, [s2q + xq*2 + 2]
    movu           xm7, [s3q + xq*2]
%endif
    CC_CALC8 %1
    add             xd, 8
    lea           tmpd, [wd - 7]
    cmp             xd, tmpd
    jl .loop_hs0
    jmp .tail

.hs1:
    lea           tmpd, [wd - 7]
    cmp             xd, tmpd
    jge .tail
.loop_hs1:
    lea            lxq, [xq * 2]
%if %1 == 8
    movu          xm14, [s1q + lxq]
    pshufb         xm0, xm14, [pb_even8]
    pshufb         xm3, xm14, [pb_odd8]
    pmovzxbw       xm0, xm0                     ; s1[2x]
    pmovzxbw       xm3, xm3                     ; s1[2x+1]

    movu          xm14, [s1q + lxq - 1]
    pshufb         xm2, xm14, [pb_even8]
    pmovzxbw       xm2, xm2                     ; s1[2x-1]

    movu          xm14, [s2q + lxq]
    pshufb         xm5, xm14, [pb_even8]
    pshufb         xm6, xm14, [pb_odd8]
    pmovzxbw       xm5, xm5                     ; s2[2x]
    pmovzxbw       xm6, xm6                     ; s2[2x+1]

    movu          xm14, [s2q + lxq - 1]
    pshufb         xm4, xm14, [pb_even8]
    pmovzxbw       xm4, xm4                     ; s2[2x-1]

    movu          xm14, [s0q + lxq]
    pshufb         xm1, xm14, [pb_even8]
    pmovzxbw       xm1, xm1                     ; s0[2x]

    movu          xm14, [s3q + lxq]
    pshufb         xm7, xm14, [pb_even8]
    pmovzxbw       xm7, xm7                     ; s3[2x]
%else
    shl            lxq, 1                       ; 4 * x bytes
    movu           m14, [s1q + lxq]
    pand           m15, m14, [pd_0xffff]
    psrld          m14, 16
    packusdw       m15, m14
    vpermq         m15, m15, q3120
    mova           xm0, xm15                    ; s1[2x]
    vextracti128   xm3, m15, 1                  ; s1[2x+1]

    movu           m14, [s1q + lxq - 2]
    pand           m14, [pd_0xffff]
    packusdw       m14, m14
    vpermq         m14, m14, q3120
    mova           xm2, xm14                    ; s1[2x-1]

    movu           m14, [s2q + lxq]
    pand           m15, m14, [pd_0xffff]
    psrld          m14, 16
    packusdw       m15, m14
    vpermq         m15, m15, q3120
    mova           xm5, xm15                    ; s2[2x]
    vextracti128   xm6, m15, 1                  ; s2[2x+1]

    movu           m14, [s2q + lxq - 2]
    pand           m14, [pd_0xffff]
    packusdw       m14, m14
    vpermq         m14, m14, q3120
    mova           xm4, xm14                    ; s2[2x-1]

    movu           m14, [s0q + lxq]
    pand           m14, [pd_0xffff]
    packusdw       m14, m14
    vpermq         m14, m14, q3120
    mova           xm1, xm14                    ; s0[2x]

    movu           m14, [s3q + lxq]
    pand           m14, [pd_0xffff]
    packusdw       m14, m14
    vpermq         m14, m14, q3120
    mova           xm7, xm14                    ; s3[2x]
%endif
    CC_CALC8 %1
    add             xd, 8
    lea           tmpd, [wd - 7]
    cmp             xd, tmpd
    jl .loop_hs1

.tail:
    cmp             xd, wd
    jge .done
.scalar_loop:
    mov            lxq, xq
    test           hsd, hsd
    jz .sc_no_hs
    shl            lxq, 1
.sc_no_hs:
%if %1 == 8
    %define CC_LD(reg, ptr, off) movzx reg, byte [ptr + lxq + (off)]
%else
    shl            lxq, 1
    %define CC_LD(reg, ptr, off) movzx reg, word [ptr + lxq + (off)*2]
%endif
    CC_LD(tmpd, s1q, 0)                         ; c
    movd           xm0, tmpd
    CC_LD(sumd, s0q, 0)
    sub           sumd, tmpd
    movsx         tmpd, word [fltq + 0]
    imul          sumd, tmpd

    movd           xm1, sumd

    CC_TAP s1q, -1,  2, %1
    CC_TAP s1q,  1,  4, %1
    CC_TAP s2q, -1,  6, %1
    CC_TAP s2q,  0,  8, %1
    CC_TAP s2q,  1, 10, %1
    CC_TAP s3q,  0, 12, %1

    movd          sumd, xm1
    add           sumd, 64
    sar           sumd, 7
    mov           tmpd, -(1 << (%1 - 1))
    cmp           sumd, tmpd
    cmovl         sumd, tmpd
    mov           tmpd, (1 << (%1 - 1)) - 1
    cmp           sumd, tmpd
    cmovg         sumd, tmpd
%if %1 == 8
    movzx         tmpd, byte [dstq + xq]
%else
    movzx         tmpd, word [dstq + xq*2]
%endif
    add           sumd, tmpd
    xor           tmpd, tmpd
    test          sumd, sumd
    cmovs         sumd, tmpd
    mov           tmpd, (1 << %1) - 1
    cmp           sumd, tmpd
    cmovg         sumd, tmpd
%if %1 == 8
    mov    [dstq + xq], sumb
%else
    mov  [dstq + xq*2], sumw
%endif
    inc             xd
    cmp             xd, wd
    jl .scalar_loop
.done:
    RET
%endmacro

ALF_CC_ROW_FN  8
ALF_CC_ROW_FN 10
ALF_CC_ROW_FN 12

;=============================================================================
; 4. INTER PUT_GPM (8/10/12-bit)
; void ff_vvc_put_gpm_{8,10,12}_avx2(
;     uint8_t *dst, ptrdiff_t dst_stride, intptr_t wh,
;     const int16_t *src0, const int16_t *src1,
;     const uint8_t *weights, intptr_t step_xy)
;   wh      = (height << 16) | width
;   step_xy = (step_y << 2) | step_x   (step_x in {1, 2})
;=============================================================================

%macro PUT_GPM_FN 2 ; bd, shift
INIT_YMM avx2
cglobal vvc_put_gpm_%1, 7, 13, 10, dst, stride, dim, s0, s1, wgt, sxy, w, h, sx, sy, x, tmp
    mov             wd, dimd
    and             wd, 0xffff
    mov             hd, dimd
    shr             hd, 16
    mov            sxd, sxyd
    and            sxd, 3
    mov            syq, sxyq
    sar            syq, 2

    mova            m6, [pw_8]
    mova            m7, [pd_gpm_off_%1]
    pxor            m8, m8
    mova            m9, [pd_max_%1]

    cmp             wd, 8
    jl .lt8

.row8:
    xor             xd, xd
.loop8:
    movu           xm0, [s0q + xq*2]
    movu           xm1, [s1q + xq*2]
    punpcklwd      xm2, xm0, xm1
    punpckhwd      xm3, xm0, xm1
    vinserti128     m0, m2, xm3, 1

    cmp            sxd, 0
    jne .wgt8_ns0
    pmovzxbw       xm2, [wgtq + xq]
    jmp .wgt8_ok
.wgt8_ns0:
    cmp            sxd, 1
    jne .wgt8_neg
    movq           xm2, [wgtq + xq*2]
    movq           xm3, [wgtq + xq*2 + 7]
    punpcklqdq     xm2, xm3
    pshufb         xm2, [pb_gpm_p2_8]
    pmovzxbw       xm2, xm2
    jmp .wgt8_ok
.wgt8_neg:
    mov           dimq, xq
    neg           dimq
    cmp            sxd, 2
    jne .wgt8_m2
    movq           xm2, [wgtq + dimq - 7]
    pshufb         xm2, [pb_rev8]
    pmovzxbw       xm2, xm2
    jmp .wgt8_ok
.wgt8_m2:
    movq           xm2, [wgtq + dimq*2 - 7]
    movq           xm3, [wgtq + dimq*2 - 14]
    punpcklqdq     xm2, xm3
    pshufb         xm2, [pb_gpm_m2_8]
    pmovzxbw       xm2, xm2
.wgt8_ok:
    psubw          xm3, xm6, xm2
    punpcklwd      xm4, xm2, xm3
    punpckhwd      xm5, xm2, xm3
    vinserti128     m1, m4, xm5, 1

    pmaddwd         m0, m1
    paddd           m0, m7
    psrad           m0, %2
    pmaxsd          m0, m8
    pminsd          m0, m9
    packusdw        m0, m0
    vpermq          m0, m0, q3120
%if %1 == 8
    packuswb       xm0, xm0
    movq   [dstq + xq], xm0
%else
    movu [dstq + xq*2], xm0
%endif
    add             xd, 8
    cmp             xd, wd
    jl .loop8

    add           dstq, strideq
    add            s0q, 256                     ; MAX_PB_SIZE * 2
    add            s1q, 256
    add           wgtq, syq
    dec             hd
    jnz .row8
    RET

.lt8:
    cmp             wd, 4
    jne .row2
.row4:
    movq           xm0, [s0q]
    movq           xm1, [s1q]
    punpcklwd      xm0, xm1
    cmp            sxd, 0
    jne .wgt4_ns0
    movd           xm2, [wgtq]
    pmovzxbw       xm2, xm2
    jmp .wgt4_ok
.wgt4_ns0:
    cmp            sxd, 1
    jne .wgt4_neg
    movd           xm2, [wgtq]
    movd           xm3, [wgtq + 3]
    punpckldq      xm2, xm3
    pshufb         xm2, [pb_gpm_p2_4]
    pmovzxbw       xm2, xm2
    jmp .wgt4_ok
.wgt4_neg:
    cmp            sxd, 2
    jne .wgt4_m2
    movd           xm2, [wgtq - 3]
    pshufb         xm2, [pb_rev4]
    pmovzxbw       xm2, xm2
    jmp .wgt4_ok
.wgt4_m2:
    movd           xm2, [wgtq - 3]
    movd           xm3, [wgtq - 6]
    punpckldq      xm2, xm3
    pshufb         xm2, [pb_gpm_m2_4]
    pmovzxbw       xm2, xm2
.wgt4_ok:
    psubw          xm3, xm6, xm2
    punpcklwd      xm2, xm3
    pmaddwd        xm0, xm2
    paddd          xm0, xm7
    psrad          xm0, %2
    pmaxsd         xm0, xm8
    pminsd         xm0, xm9
    packusdw       xm0, xm0
%if %1 == 8
    packuswb       xm0, xm0
    movd        [dstq], xm0
%else
    movq        [dstq], xm0
%endif
    add           dstq, strideq
    add            s0q, 256
    add            s1q, 256
    add           wgtq, syq
    dec             hd
    jnz .row4
    RET

.row2:
    xor             xd, xd
.loop2:
    movsx         tmpd, word [s0q + xq*2]
    mov           dimq, xq
    test           sxd, 1
    jz .sc_s1
    shl           dimq, 1
.sc_s1:
    test           sxd, 2
    jz .sc_pos
    neg           dimq
.sc_pos:
    movzx         dimd, byte [wgtq + dimq]
    imul          tmpd, dimd
    neg           dimd
    add           dimd, 8
    movsx         sxyd, word [s1q + xq*2]
    imul          sxyd, dimd
    add           tmpd, sxyd
    add           tmpd, 1 << (%2 - 1)
    sar           tmpd, %2
    xor           dimd, dimd
    test          tmpd, tmpd
    cmovs         tmpd, dimd
    mov           dimd, (1 << %1) - 1
    cmp           tmpd, dimd
    cmovg         tmpd, dimd
%if %1 == 8
    mov    [dstq + xq], tmpb
%else
    mov  [dstq + xq*2], tmpw
%endif
    inc             xd
    cmp             xd, wd
    jl .loop2
    add           dstq, strideq
    add            s0q, 256
    add            s1q, 256
    add           wgtq, syq
    dec             hd
    jnz .row2
    RET
%endmacro

PUT_GPM_FN  8, 9
PUT_GPM_FN 10, 7
PUT_GPM_FN 12, 5

;=============================================================================
; 5. INTER APPLY_PROF / APPLY_PROF_UNI / APPLY_PROF_UNI_W (4x4 fixed block)
;=============================================================================

; Compute 2 rows (8 samples) of val = src + clip(gh*dmx + gv*dmy, -8192, 8191)
; into m0 (8 int32_t).
; Inputs: srcq points to row r of src (stride 256B), dmxq/dmyq point to row r (8B/row)
; Clobbers: m0..m5. Assumes m6 = pd_prof_min, m7 = pd_prof_max.
%macro PROF_CALC_2ROWS 0
    movq           xm0, [srcq - 2]
    movq           xm1, [srcq + 256 - 2]
    punpcklqdq     xm0, xm1
    movq           xm2, [srcq + 2]
    movq           xm3, [srcq + 256 + 2]
    punpcklqdq     xm2, xm3
    psraw          xm0, 6
    psraw          xm2, 6
    psubw          xm2, xm0                     ; gh[0..7]

    movq           xm0, [srcq - 256]
    movq           xm1, [srcq]
    punpcklqdq     xm0, xm1
    movq           xm3, [srcq + 256]
    movq           xm4, [srcq + 512]
    punpcklqdq     xm3, xm4
    movq           xm5, xm1                     ; save row r
    movq           xm4, [srcq + 256]            ; save row r+1
    punpcklqdq     xm5, xm4                     ; src_cur[0..7]
    psraw          xm0, 6
    psraw          xm3, 6
    psubw          xm3, xm0                     ; gv[0..7]

    punpcklwd      xm0, xm2, xm3
    punpckhwd      xm1, xm2, xm3
    vinserti128     m2, m0, xm1, 1              ; (gh, gv) x 8

    movu           xm0, [dmxq]
    movu           xm1, [dmyq]
    punpcklwd      xm3, xm0, xm1
    punpckhwd      xm4, xm0, xm1
    vinserti128     m3, m3, xm4, 1              ; (dmx, dmy) x 8

    pmaddwd         m2, m3                      ; di[0..7]
    pmaxsd          m2, m6
    pminsd          m2, m7
    pmovsxwd        m0, xm5                     ; src_cur as int32
    paddd           m0, m2                      ; val[0..7]
%endmacro

; void ff_vvc_apply_prof_avx2(int16_t *dst, const int16_t *src,
;                             const int16_t *diff_mv_x, const int16_t *diff_mv_y)
INIT_YMM avx2
cglobal vvc_apply_prof, 4, 4, 9, dst, src, dmx, dmy
    mova            m6, [pd_prof_min]
    mova            m7, [pd_prof_max]
    mova            m8, [pb_d2w]

    PROF_CALC_2ROWS
    pshufb          m0, m8
    movq        [dstq], xm0
    vextracti128   xm1, m0, 1
    movq  [dstq + 256], xm1

    add           srcq, 512
    add           dmxq, 16
    add           dmyq, 16
    PROF_CALC_2ROWS
    pshufb          m0, m8
    movq  [dstq + 512], xm0
    vextracti128   xm1, m0, 1
    movq  [dstq + 768], xm1
    RET

; void ff_vvc_apply_prof_uni_{8,10,12}_avx2(uint8_t *dst, ptrdiff_t dst_stride,
;     const int16_t *src, const int16_t *diff_mv_x, const int16_t *diff_mv_y)
%macro APPLY_PROF_UNI_FN 2 ; bd, shift
INIT_YMM avx2
cglobal vvc_apply_prof_uni_%1, 5, 5, 11, dst, stride, src, dmx, dmy
    mova            m6, [pd_prof_min]
    mova            m7, [pd_prof_max]
    mova            m8, [pd_prof_off_%1]
    pxor            m9, m9
    mova           m10, [pd_max_%1]

%rep 2
    PROF_CALC_2ROWS
    paddd           m0, m8
    psrad           m0, %2
    pmaxsd          m0, m9
    pminsd          m0, m10
    packusdw        m0, m0
%if %1 == 8
    packuswb        m0, m0
    movd        [dstq], xm0
    vextracti128   xm1, m0, 1
    movd [dstq+strideq], xm1
%else
    movq        [dstq], xm0
    vextracti128   xm1, m0, 1
    movq [dstq+strideq], xm1
%endif
    lea           dstq, [dstq + strideq*2]
    add           srcq, 512
    add           dmxq, 16
    add           dmyq, 16
%endrep
    RET
%endmacro

APPLY_PROF_UNI_FN  8, 6
APPLY_PROF_UNI_FN 10, 4
APPLY_PROF_UNI_FN 12, 2

; void ff_vvc_apply_prof_uni_w_{8,10,12}_avx2(uint8_t *dst, ptrdiff_t dst_stride,
;     const int16_t *src, const int16_t *diff_mv_x, const int16_t *diff_mv_y,
;     int64_t wx_ox, int shift)
;   wx_ox = (ox << 32) | (uint32_t)wx
%macro APPLY_PROF_UNI_W_FN 1 ; bd
INIT_YMM avx2
cglobal vvc_apply_prof_uni_w_%1, 7, 8, 14, dst, stride, src, dmx, dmy, wxox, sh, tmp
    mova            m6, [pd_prof_min]
    mova            m7, [pd_prof_max]
    movd           xm8, wxoxd
    vpbroadcastd    m8, xm8                     ; wx
    shr          wxoxq, 32
    movd           xm9, wxoxd
    vpbroadcastd    m9, xm9                     ; ox
    mov           tmpd, shd
    dec           tmpd
    movd          xm10, tmpd
    mov           tmpd, 1
    movd          xm11, tmpd
    pslld         xm11, xm10
    vpbroadcastd   m11, xm11                    ; offset = 1 << (shift - 1)
    movd          xm10, shd                     ; shift
    pxor           m12, m12
    mova           m13, [pd_max_%1]

%rep 2
    PROF_CALC_2ROWS
    pmulld          m0, m8
    paddd           m0, m11
    psrad           m0, xm10
    paddd           m0, m9
    pmaxsd          m0, m12
    pminsd          m0, m13
    packusdw        m0, m0
%if %1 == 8
    packuswb        m0, m0
    movd        [dstq], xm0
    vextracti128   xm1, m0, 1
    movd [dstq+strideq], xm1
%else
    movq        [dstq], xm0
    vextracti128   xm1, m0, 1
    movq [dstq+strideq], xm1
%endif
    lea           dstq, [dstq + strideq*2]
    add           srcq, 512
    add           dmxq, 16
    add           dmyq, 16
%endrep
    RET
%endmacro

APPLY_PROF_UNI_W_FN  8
APPLY_PROF_UNI_W_FN 10
APPLY_PROF_UNI_W_FN 12

;=============================================================================
; 6. DEBLOCKING LOOP FILTER KERNELS (LUMA & CHROMA, H & V, 8/10/12-bit)
;=============================================================================

; Load 4 pixels as 4 int32_t into xmm %1 from [%2] (bpc = 8 or 16)
%macro LF_LOAD4 3 ; xdst, addr, bpc
%if %3 == 8
    pmovzxbd       %1, [%2]
%else
    pmovzxwd       %1, [%2]
%endif
%endmacro

; Store 4 pixels from 4 int32_t in xmm %1 (clobbers %1) to [%2] (bpc = 8 or 16)
%macro LF_STORE4 3 ; xsrc, addr, bpc
%if %3 == 8
    pshufb         %1, [pb_d2b_lo4]
    movd         [%2], %1
%else
    pshufb         %1, [pb_d2w]
    movq         [%2], %1
%endif
%endmacro

; Store 2 pixels from lower 2 int32_t in xmm %1 to [%2] (bpc = 8 or 16)
%macro LF_STORE2 3 ; xsrc, addr, bpc
%if %3 == 8
    pshufb         %1, [pb_d2b_lo4]
    pextrw       [%2], %1, 0
%else
    pshufb         %1, [pb_d2w]
    movd         [%2], %1
%endif
%endmacro

; Store 2 rows of 2 pixels from 4 int32_t [r0_a, r0_b, r1_a, r1_b] in xmm %1
%macro LF_STORE2_PAIR 4 ; xsrc, addr0, addr1, bpc
%if %4 == 8
    pshufb         %1, [pb_d2b_lo4]
    pextrw       [%2], %1, 0
    pextrw       [%3], %1, 1
%else
    pshufb         %1, [pb_d2w]
    movd         [%2], %1
    pextrd       [%3], %1, 1
%endif
%endmacro

; Load 2 pixels as lower 2 int32_t into xmm %1 from [%2] using tmpd
%macro LF_LOAD2 3 ; xdst, addr, bpc
%if %3 == 8
    movzx         tmpd, word [%2]
    movd           %1, tmpd
    pmovzxbd       %1, %1
%else
    movd           %1, [%2]
    pmovzxwd       %1, %1
%endif
%endmacro

; Transpose 4 rows of 4 int32_t (xm%1..xm%4) in place using tmp xm%5, xm%6
%macro TRANSPOSE_4X4D 6 ; r0, r1, r2, r3, t0, t1
    punpckldq      %5, %1, %2                   ; a0 b0 a1 b1
    punpckhdq      %6, %1, %2                   ; a2 b2 a3 b3
    punpckldq      %1, %3, %4                   ; c0 d0 c1 d1
    punpckhdq      %2, %3, %4                   ; c2 d2 c3 d3
    punpcklqdq     %3, %5, %1                   ; a0 b0 c0 d0 -> col0
    punpckhqdq     %4, %5, %1                   ; a1 b1 c1 d1 -> col1
    punpcklqdq     %5, %6, %2                   ; a2 b2 c2 d2 -> col2
    punpckhqdq     %6, %6, %2                   ; a3 b3 c3 d3 -> col3
    mova           %1, %3
    mova           %2, %4
    mova           %3, %5
    mova           %4, %6
%endmacro

; Strong luma filter core on 4-wide vectors:
; Inputs: m0=p3, m1=p2, m2=p1, m3=p0, m4=q0, m5=q1, m6=q2, m7=q3
;         m8=tc, m9=2*tc, m10=3*tc
; Outputs: m11=P0, m12=P1, m13=P2 (if !no_p), m14=Q0, m15=Q1, m7=Q2 (if !no_q)
%macro LF_LUMA_STRONG_P 0
    ; P0 = p0 + clip(((p2 + 2*p1 + 2*p0 + 2*q0 + q1 + 4) >> 3) - p0, -tc3, tc3)
    paddd         m11, m2, m3                   ; p1 + p0
    paddd         m11, m4                       ; p1 + p0 + q0
    paddd         m11, m11                      ; 2*(p1 + p0 + q0)
    paddd         m11, m1                       ; + p2
    paddd         m11, m5                       ; + q1
    paddd         m11, [pd_4]
    psrad         m11, 3
    psubd         m11, m3
    pxor          m15, m15
    psubd         m15, m10                      ; -tc3
    pmaxsd        m11, m15
    pminsd        m11, m10
    paddd         m11, m3                       ; new P0

    ; P1 = p1 + clip(((p2 + p1 + p0 + q0 + 2) >> 2) - p1, -tc2, tc2)
    paddd         m12, m1, m2
    paddd         m12, m3
    paddd         m12, m4
    paddd         m12, [pd_2]
    psrad         m12, 2
    psubd         m12, m2
    pxor          m15, m15
    psubd         m15, m9                       ; -tc2
    pmaxsd        m12, m15
    pminsd        m12, m9
    paddd         m12, m2                       ; new P1

    ; P2 = p2 + clip(((2*p3 + 3*p2 + p1 + p0 + q0 + 4) >> 3) - p2, -tc, tc)
    paddd         m13, m0, m1                   ; p3 + p2
    paddd         m13, m13                      ; 2*p3 + 2*p2
    paddd         m13, m1                       ; 2*p3 + 3*p2
    paddd         m13, m2
    paddd         m13, m3
    paddd         m13, m4
    paddd         m13, [pd_4]
    psrad         m13, 3
    psubd         m13, m1
    pxor          m15, m15
    psubd         m15, m8                       ; -tc
    pmaxsd        m13, m15
    pminsd        m13, m8
    paddd         m13, m1                       ; new P2
%endmacro

%macro LF_LUMA_STRONG_Q 0
    ; Q0 = q0 + clip(((p1 + 2*p0 + 2*q0 + 2*q1 + q2 + 4) >> 3) - q0, -tc3, tc3)
    paddd         m14, m3, m4
    paddd         m14, m5
    paddd         m14, m14
    paddd         m14, m2
    paddd         m14, m6
    paddd         m14, [pd_4]
    psrad         m14, 3
    psubd         m14, m4
    pxor          m15, m15
    psubd         m15, m10
    pmaxsd        m14, m15
    pminsd        m14, m10
    paddd         m14, m4                       ; new Q0

    ; Q1 = q1 + clip(((p0 + q0 + q1 + q2 + 2) >> 2) - q1, -tc2, tc2)
    paddd         m15, m3, m4
    paddd         m15, m5
    paddd         m15, m6
    paddd         m15, [pd_2]
    psrad         m15, 2
    psubd         m15, m5
    pxor           m0, m0
    psubd          m0, m9
    pmaxsd        m15, m0
    pminsd        m15, m9
    paddd         m15, m5                       ; new Q1

    ; Q2 = q2 + clip(((2*q3 + 3*q2 + q1 + q0 + p0 + 4) >> 3) - q2, -tc, tc)
    paddd          m7, m6                       ; q3 + q2
    paddd          m7, m7                       ; 2*q3 + 2*q2
    paddd          m7, m6                       ; 2*q3 + 3*q2
    paddd          m7, m5
    paddd          m7, m4
    paddd          m7, m3
    paddd          m7, [pd_4]
    psrad          m7, 3
    psubd          m7, m6
    pxor           m0, m0
    psubd          m0, m8
    pmaxsd         m7, m0
    pminsd         m7, m8
    paddd          m7, m6                       ; new Q2
%endmacro

%macro LF_LUMA_STRONG_H_FN 1 ; bpc (8 or 16)
INIT_XMM avx2
cglobal vvc_lf_luma_strong_h_%1, 4, 7, 16, pix, stride, tc, flags, p, s3, nstride
    movd           xm8, tcd
    vpbroadcastd    m8, xm8                     ; tc
    paddd           m9, m8, m8                  ; 2*tc
    paddd          m10, m9, m8                  ; 3*tc

    mov       nstrideq, strideq
    neg       nstrideq
    lea            s3q, [strideq + strideq*2]

    lea             pq, [pixq + nstrideq*4]     ; P3
    LF_LOAD4        m0, pq, %1
    add             pq, strideq                 ; P2
    LF_LOAD4        m1, pq, %1
    add             pq, strideq                 ; P1
    LF_LOAD4        m2, pq, %1
    add             pq, strideq                 ; P0
    LF_LOAD4        m3, pq, %1
    LF_LOAD4        m4, pixq, %1                ; Q0
    LF_LOAD4        m5, pixq + strideq, %1      ; Q1
    LF_LOAD4        m6, pixq + strideq*2, %1    ; Q2
    LF_LOAD4        m7, pixq + s3q, %1          ; Q3

    test        flagsd, 1
    jnz .skip_p
    LF_LUMA_STRONG_P
    LF_STORE4      m11, pixq + nstrideq, %1     ; P0
    LF_STORE4      m12, pixq + nstrideq*2, %1   ; P1
    lea             pq, [pixq + nstrideq*2]
    LF_STORE4      m13, pq + nstrideq, %1       ; P2
.skip_p:
    test        flagsd, 2
    jnz .skip_q
    LF_LUMA_STRONG_Q
    LF_STORE4      m14, pixq, %1                ; Q0
    LF_STORE4      m15, pixq + strideq, %1      ; Q1
    LF_STORE4       m7, pixq + strideq*2, %1    ; Q2
.skip_q:
    RET
%endmacro

LF_LUMA_STRONG_H_FN  8
LF_LUMA_STRONG_H_FN 16

%macro LF_LUMA_STRONG_V_FN 1 ; bpc (8 or 16)
%if %1 == 8
%define PX 1
%else
%define PX 2
%endif
INIT_XMM avx2
cglobal vvc_lf_luma_strong_v_%1, 4, 6, 16, pix, stride, tc, flags, s3, tmp
    movd           xm8, tcd
    vpbroadcastd    m8, xm8                     ; tc
    paddd           m9, m8, m8                  ; 2*tc
    paddd          m10, m9, m8                  ; 3*tc
    lea            s3q, [strideq + strideq*2]

    ; Load P3..P0 (4x4) and transpose -> m0=p3, m1=p2, m2=p1, m3=p0
    LF_LOAD4        m0, pixq - 4*PX, %1
    LF_LOAD4        m1, pixq + strideq - 4*PX, %1
    LF_LOAD4        m2, pixq + strideq*2 - 4*PX, %1
    LF_LOAD4        m3, pixq + s3q - 4*PX, %1
    TRANSPOSE_4X4D  m0, m1, m2, m3, m14, m15

    ; Load Q0..Q3 (4x4) and transpose -> m4=q0, m5=q1, m6=q2, m7=q3
    LF_LOAD4        m4, pixq, %1
    LF_LOAD4        m5, pixq + strideq, %1
    LF_LOAD4        m6, pixq + strideq*2, %1
    LF_LOAD4        m7, pixq + s3q, %1
    TRANSPOSE_4X4D  m4, m5, m6, m7, m14, m15

    test        flagsd, 1
    jnz .skip_p
    LF_LUMA_STRONG_P
    ; Transpose (m0=p3 unchanged, m13=P2, m12=P1, m11=P0) -> store 4 pixels [pix - 4*PX]
    mova           m14, m0
    TRANSPOSE_4X4D m14, m13, m12, m11, m15, m0
    LF_STORE4      m14, pixq - 4*PX, %1
    LF_STORE4      m13, pixq + strideq - 4*PX, %1
    LF_STORE4      m12, pixq + strideq*2 - 4*PX, %1
    LF_STORE4      m11, pixq + s3q - 4*PX, %1
.skip_p:
    test        flagsd, 2
    jnz .skip_q
    mova           m11, m7                      ; save original q3
    LF_LUMA_STRONG_Q
    ; Transpose (m14=Q0, m15=Q1, m7=Q2, m11=q3 unchanged) -> store 4 pixels [pix]
    TRANSPOSE_4X4D m14, m15, m7, m11, m12, m13
    LF_STORE4      m14, pixq, %1
    LF_STORE4      m15, pixq + strideq, %1
    LF_STORE4       m7, pixq + strideq*2, %1
    LF_STORE4      m11, pixq + s3q, %1
.skip_q:
    RET
%endmacro

LF_LUMA_STRONG_V_FN  8
LF_LUMA_STRONG_V_FN 16

; Weak luma filter core on 4-wide vectors:
; Inputs: m1=p2, m2=p1, m3=p0, m4=q0, m5=q1, m6=q2, m7=tc, m8=tc>>1, m9=10*tc,
;         m10=max_pix, m11=0, flagsd = no_p | (no_q<<1) | (nd_p>1<<2) | (nd_q>1<<3)
; Updates m3=P0, m4=Q0, m2=P1, m5=Q1 in place!
%macro LF_LUMA_WEAK_CORE 0
    ; delta0 = (9*(q0 - p0) - 3*(q1 - p1) + 8) >> 4
    psubd           m0, m4, m3                  ; q0 - p0
    pslld          m12, m0, 3
    paddd          m12, m0                      ; 9*(q0 - p0)
    psubd          m13, m5, m2                  ; q1 - p1
    paddd          m14, m13, m13
    paddd          m14, m13                     ; 3*(q1 - p1)
    psubd          m12, m14
    paddd          m12, [pd_8]
    psrad          m12, 4                       ; delta0

    pabsd          m13, m12
    pcmpgtd        m13, m9, m13                 ; mask: 10*tc > |delta0|

    ; delta0 = clip(delta0, -tc, tc) & mask
    psubd          m14, m11, m7                 ; -tc
    pmaxsd         m12, m14
    pminsd         m12, m7
    pand           m12, m13                     ; delta0 (0 where inactive)

    ; P0 = clip_pixel(p0 + delta0)
    test        flagsd, 1
    jnz .wk_no_p
    paddd          m14, m3, m12
    pmaxsd         m14, m11
    pminsd         m14, m10
    mova            m0, m3                      ; save orig p0 for P1
    mova            m3, m14                     ; new P0
    test        flagsd, 4
    jz .wk_no_p
    ; deltap1 = clip((((p2 + p0 + 1) >> 1) - p1 + delta0) >> 1, -tc_2, tc_2) & mask
    paddd          m14, m1, m0
    paddd          m14, [pd_1]
    psrad          m14, 1
    psubd          m14, m2
    paddd          m14, m12
    psrad          m14, 1
    psubd          m15, m11, m8                 ; -tc_2
    pmaxsd         m14, m15
    pminsd         m14, m8
    pand           m14, m13
    paddd           m2, m14
    pmaxsd          m2, m11
    pminsd          m2, m10                     ; new P1
.wk_no_p:
    test        flagsd, 2
    jnz .wk_no_q
    mova            m0, m4                      ; save orig q0 for Q1
    psubd          m14, m4, m12
    pmaxsd         m14, m11
    pminsd         m14, m10
    mova            m4, m14                     ; new Q0
    test        flagsd, 8
    jz .wk_no_q
    ; deltaq1 = clip((((q2 + q0 + 1) >> 1) - q1 - delta0) >> 1, -tc_2, tc_2) & mask
    paddd          m14, m6, m0
    paddd          m14, [pd_1]
    psrad          m14, 1
    psubd          m14, m5
    psubd          m14, m12
    psrad          m14, 1
    psubd          m15, m11, m8
    pmaxsd         m14, m15
    pminsd         m14, m8
    pand           m14, m13
    paddd           m5, m14
    pmaxsd          m5, m11
    pminsd          m5, m10                     ; new Q1
.wk_no_q:
%endmacro

%macro LF_LUMA_WEAK_H_FN 2 ; bd, bpc
INIT_XMM avx2
cglobal vvc_lf_luma_weak_h_%1, 4, 7, 16, pix, stride, tc, flags, nstride, tmp, p
    movd           xm7, tcd
    vpbroadcastd    m7, xm7                     ; tc
    psrad           m8, m7, 1                   ; tc >> 1
    lea           tmpd, [tcq + tcq*4]
    shl           tmpd, 1                       ; 10 * tc
    movd           xm9, tmpd
    vpbroadcastd    m9, xm9
    mova           m10, [pd_max_%1]
    pxor           m11, m11

    mov       nstrideq, strideq
    neg       nstrideq
    lea             pq, [pixq + nstrideq*2]
    LF_LOAD4        m1, pq + nstrideq, %2       ; P2
    LF_LOAD4        m2, pq, %2                  ; P1
    LF_LOAD4        m3, pixq + nstrideq, %2     ; P0
    LF_LOAD4        m4, pixq, %2                ; Q0
    LF_LOAD4        m5, pixq + strideq, %2      ; Q1
    LF_LOAD4        m6, pixq + strideq*2, %2    ; Q2

    LF_LUMA_WEAK_CORE

    test        flagsd, 1
    jnz .st_no_p
    LF_STORE4       m3, pixq + nstrideq, %2
    test        flagsd, 4
    jz .st_no_p
    LF_STORE4       m2, pixq + nstrideq*2, %2
.st_no_p:
    test        flagsd, 2
    jnz .st_no_q
    LF_STORE4       m4, pixq, %2
    test        flagsd, 8
    jz .st_no_q
    LF_STORE4       m5, pixq + strideq, %2
.st_no_q:
    RET
%endmacro

LF_LUMA_WEAK_H_FN  8,  8
LF_LUMA_WEAK_H_FN 10, 16
LF_LUMA_WEAK_H_FN 12, 16

%macro LF_LUMA_WEAK_V_FN 2 ; bd, bpc
%if %2 == 8
%define PX 1
%else
%define PX 2
%endif
INIT_XMM avx2
cglobal vvc_lf_luma_weak_v_%1, 4, 6, 16, pix, stride, tc, flags, s3, tmp
    movd           xm7, tcd
    vpbroadcastd    m7, xm7
    psrad           m8, m7, 1
    lea           tmpd, [tcq + tcq*4]
    shl           tmpd, 1
    movd           xm9, tmpd
    vpbroadcastd    m9, xm9
    mova           m10, [pd_max_%1]
    pxor           m11, m11
    lea            s3q, [strideq + strideq*2]

    ; Load P2, P1, P0, Q0 (4 pixels at pix - 3*PX) -> m1=p2, m2=p1, m3=p0, m4=q0
    LF_LOAD4        m1, pixq - 3*PX, %2
    LF_LOAD4        m2, pixq + strideq - 3*PX, %2
    LF_LOAD4        m3, pixq + strideq*2 - 3*PX, %2
    LF_LOAD4        m4, pixq + s3q - 3*PX, %2
    TRANSPOSE_4X4D  m1, m2, m3, m4, m14, m15

    ; Load Q1, Q2 (2 pixels at pix + 1*PX) -> m5=q1, m6=q2
    ; Use 4-element transpose with 2-pixel loads (zero OOB past Q2!)
    LF_LOAD2        m5, pixq + 1*PX, %2
    LF_LOAD2        m6, pixq + strideq + 1*PX, %2
    LF_LOAD2       m12, pixq + strideq*2 + 1*PX, %2
    LF_LOAD2       m13, pixq + s3q + 1*PX, %2
    punpckldq      m14, m5, m6                  ; r0_q1 r1_q1 r0_q2 r1_q2
    punpckldq      m15, m12, m13                ; r2_q1 r3_q1 r2_q2 r3_q2
    punpcklqdq      m5, m14, m15                ; q1[0..3]
    punpckhqdq      m6, m14, m15                ; q2[0..3]

    LF_LUMA_WEAK_CORE

    ; Store P1, P0 (2 pixels at pix - 2*PX) if !no_p
    test        flagsd, 1
    jnz .st_no_p
    punpckldq      m12, m2, m3                  ; r0_p1 r0_p0 r1_p1 r1_p0
    punpckhdq      m13, m2, m3                  ; r2_p1 r2_p0 r3_p1 r3_p0
    LF_STORE2_PAIR m12, pixq - 2*PX, pixq + strideq - 2*PX, %2
    LF_STORE2_PAIR m13, pixq + strideq*2 - 2*PX, pixq + s3q - 2*PX, %2
.st_no_p:
    ; Store Q0, Q1 (2 pixels at pix) if !no_q
    test        flagsd, 2
    jnz .st_no_q
    punpckldq      m12, m4, m5                  ; r0_q0 r0_q1 r1_q0 r1_q1
    punpckhdq      m13, m4, m5                  ; r2_q0 r2_q1 r3_q0 r3_q1
    LF_STORE2_PAIR m12, pixq, pixq + strideq, %2
    LF_STORE2_PAIR m13, pixq + strideq*2, pixq + s3q, %2
.st_no_q:
    RET
%endmacro

LF_LUMA_WEAK_V_FN  8,  8
LF_LUMA_WEAK_V_FN 10, 16
LF_LUMA_WEAK_V_FN 12, 16

; Large luma filter core on stack [rsp + 0..255]:
;   [rsp + (7-k)*16] = P(k)  (i.e. [rsp+0]=P7 .. [rsp+112]=P0)
;   [rsp + (8+k)*16] = Q(k)  (i.e. [rsp+128]=Q0 .. [rsp+240]=Q7)
; Inputs: tcd, flagsd, mpq (max_len_p in {3,5,7}), mqq (max_len_q in {3,5,7})
; Updates [rsp + ...] in place for modified P(0..mp-1) and Q(0..mq-1).
; Uses r10 (tbl), r11 (k), r12 (tmp). Clobbers m0..m7.
%macro LF_LUMA_LARGE_CORE 0
    ; Compute m -> m0
    cmp            mpd, 5
    jne .not_55
    cmp            mqd, 5
    jne .not_55
    ; (5, 5): (p4 + p3 + 2*(p2+p1+p0+q0+q1+q2) + q3 + q4 + 8) >> 4
    movu            m0, [rsp + 80]              ; p2
    paddd           m0, [rsp + 96]              ; p1
    paddd           m0, [rsp + 112]             ; p0
    paddd           m0, [rsp + 128]             ; q0
    paddd           m0, [rsp + 144]             ; q1
    paddd           m0, [rsp + 160]             ; q2
    paddd           m0, m0
    paddd           m0, [rsp + 48]              ; p4
    paddd           m0, [rsp + 64]              ; p3
    paddd           m0, [rsp + 176]             ; q3
    paddd           m0, [rsp + 192]             ; q4
    paddd           m0, [pd_8]
    psrad           m0, 4
    jmp .m_done
.not_55:
    cmp            mpd, mqd
    jne .not_77
    ; (7, 7): (p6+p5+p4+p3+p2+p1 + 2*(p0+q0) + q1+q2+q3+q4+q5+q6 + 8) >> 4
    movu            m0, [rsp + 112]             ; p0
    paddd           m0, [rsp + 128]             ; q0
    paddd           m0, m0
    paddd           m0, [rsp + 16]              ; p6
    paddd           m0, [rsp + 32]              ; p5
    paddd           m0, [rsp + 48]              ; p4
    paddd           m0, [rsp + 64]              ; p3
    paddd           m0, [rsp + 80]              ; p2
    paddd           m0, [rsp + 96]              ; p1
    paddd           m0, [rsp + 144]             ; q1
    paddd           m0, [rsp + 160]             ; q2
    paddd           m0, [rsp + 176]             ; q3
    paddd           m0, [rsp + 192]             ; q4
    paddd           m0, [rsp + 208]             ; q5
    paddd           m0, [rsp + 224]             ; q6
    paddd           m0, [pd_8]
    psrad           m0, 4
    jmp .m_done
.not_77:
    lea           tmpd, [mpq + mqq]
    cmp           tmpd, 12
    jne .not_12
    ; (5,7) or (7,5): (p5+p4+p3+p2 + 2*(p1+p0+q0+q1) + q2+q3+q4+q5 + 8) >> 4
    movu            m0, [rsp + 96]              ; p1
    paddd           m0, [rsp + 112]             ; p0
    paddd           m0, [rsp + 128]             ; q0
    paddd           m0, [rsp + 144]             ; q1
    paddd           m0, m0
    paddd           m0, [rsp + 32]              ; p5
    paddd           m0, [rsp + 48]              ; p4
    paddd           m0, [rsp + 64]              ; p3
    paddd           m0, [rsp + 80]              ; p2
    paddd           m0, [rsp + 160]             ; q2
    paddd           m0, [rsp + 176]             ; q3
    paddd           m0, [rsp + 192]             ; q4
    paddd           m0, [rsp + 208]             ; q5
    paddd           m0, [pd_8]
    psrad           m0, 4
    jmp .m_done
.not_12:
    cmp           tmpd, 8
    jne .not_8
    ; (3,5) or (5,3): (p3+p2+p1+p0+q0+q1+q2+q3 + 4) >> 3
    movu            m0, [rsp + 64]
    paddd           m0, [rsp + 80]
    paddd           m0, [rsp + 96]
    paddd           m0, [rsp + 112]
    paddd           m0, [rsp + 128]
    paddd           m0, [rsp + 144]
    paddd           m0, [rsp + 160]
    paddd           m0, [rsp + 176]
    paddd           m0, [pd_4]
    psrad           m0, 3
    jmp .m_done
.not_8:
    cmp            mqd, 7
    jne .case_73
    ; (3,7): (2*(p2+p1+p0+q0) + p0+p1 + q1+q2+q3+q4+q5+q6 + 8) >> 4
    movu            m0, [rsp + 80]              ; p2
    paddd           m0, [rsp + 96]              ; p1
    paddd           m0, [rsp + 112]             ; p0
    paddd           m0, [rsp + 128]             ; q0
    paddd           m0, m0
    paddd           m0, [rsp + 112]             ; p0
    paddd           m0, [rsp + 96]              ; p1
    paddd           m0, [rsp + 144]             ; q1
    paddd           m0, [rsp + 160]             ; q2
    paddd           m0, [rsp + 176]             ; q3
    paddd           m0, [rsp + 192]             ; q4
    paddd           m0, [rsp + 208]             ; q5
    paddd           m0, [rsp + 224]             ; q6
    paddd           m0, [pd_8]
    psrad           m0, 4
    jmp .m_done
.case_73:
    ; (7,3): (p6+p5+p4+p3+p2+p1 + 2*(q2+q1+q0+p0) + q0+q1 + 8) >> 4
    movu            m0, [rsp + 160]             ; q2
    paddd           m0, [rsp + 144]             ; q1
    paddd           m0, [rsp + 128]             ; q0
    paddd           m0, [rsp + 112]             ; p0
    paddd           m0, m0
    paddd           m0, [rsp + 128]             ; q0
    paddd           m0, [rsp + 144]             ; q1
    paddd           m0, [rsp + 16]              ; p6
    paddd           m0, [rsp + 32]              ; p5
    paddd           m0, [rsp + 48]              ; p4
    paddd           m0, [rsp + 64]              ; p3
    paddd           m0, [rsp + 80]              ; p2
    paddd           m0, [rsp + 96]              ; p1
    paddd           m0, [pd_8]
    psrad           m0, 4

.m_done:
    mova            m6, [pd_32]
    pxor            m7, m7

    ; Update P side if !no_p
    test        flagsd, 1
    jnz .large_skip_p
    ; refp = (P(mp) + P(mp-1) + 1) >> 1; slot of P(k) is (7 - k) * 16
    mov           tmpd, 7
    sub           tmpd, mpd
    shl           tmpd, 4
    movu            m1, [rsp + tmpq]            ; P(mp)
    paddd           m1, [rsp + tmpq + 16]       ; P(mp - 1)
    paddd           m1, [pd_1]
    psrad           m1, 1                       ; refp

    lea           tblq, [lf_large_w3]
    cmp            mpd, 3
    je .p_tbl_ok
    lea           tblq, [lf_large_w5]
    cmp            mpd, 5
    je .p_tbl_ok
    lea           tblq, [lf_large_w7]
.p_tbl_ok:
    mov           tmpq, 112                     ; offset of P0
    mov             kd, mpd
.p_tap_loop:
    vpbroadcastd    m2, [tblq]                  ; wm
    vpbroadcastd    m3, [tblq + 4]              ; wr
    mov        r12tmpd, [tblq + 8]              ; tc_mul
    imul       r12tmpd, tcd
    sar        r12tmpd, 1                       ; tc_k = (tc * mul) >> 1
    movd           xm4, r12tmpd
    vpbroadcastd    m4, xm4
    pmulld          m2, m0                      ; m * wm
    pmulld          m3, m1                      ; refp * wr
    paddd           m2, m3
    paddd           m2, m6                      ; + 32
    psrad           m2, 6
    movu            m3, [rsp + tmpq]            ; p_k
    psubd           m2, m3
    psubd           m5, m7, m4                  ; -tc_k
    pmaxsd          m2, m5
    pminsd          m2, m4
    paddd           m2, m3
    movu  [rsp + tmpq], m2
    add           tblq, 12
    sub           tmpq, 16
    dec             kd
    jnz .p_tap_loop
.large_skip_p:

    ; Update Q side if !no_q
    test        flagsd, 2
    jnz .large_skip_q
    ; refq = (Q(mq) + Q(mq-1) + 1) >> 1; slot of Q(k) is (8 + k) * 16
    lea           tmpd, [mqq + 8]
    shl           tmpd, 4
    movu            m1, [rsp + tmpq]            ; Q(mq)
    paddd           m1, [rsp + tmpq - 16]       ; Q(mq - 1)
    paddd           m1, [pd_1]
    psrad           m1, 1                       ; refq

    lea           tblq, [lf_large_w3]
    cmp            mqd, 3
    je .q_tbl_ok
    lea           tblq, [lf_large_w5]
    cmp            mqd, 5
    je .q_tbl_ok
    lea           tblq, [lf_large_w7]
.q_tbl_ok:
    mov           tmpq, 128                     ; offset of Q0
    mov             kd, mqd
.q_tap_loop:
    vpbroadcastd    m2, [tblq]
    vpbroadcastd    m3, [tblq + 4]
    mov        r12tmpd, [tblq + 8]
    imul       r12tmpd, tcd
    sar        r12tmpd, 1
    movd           xm4, r12tmpd
    vpbroadcastd    m4, xm4
    pmulld          m2, m0
    pmulld          m3, m1
    paddd           m2, m3
    paddd           m2, m6
    psrad           m2, 6
    movu            m3, [rsp + tmpq]            ; q_k
    psubd           m2, m3
    psubd           m5, m7, m4
    pmaxsd          m2, m5
    pminsd          m2, m4
    paddd           m2, m3
    movu  [rsp + tmpq], m2
    add           tblq, 12
    add           tmpq, 16
    dec             kd
    jnz .q_tap_loop
.large_skip_q:
%endmacro

%macro LF_LUMA_LARGE_H_FN 1 ; bpc (8 or 16)
INIT_XMM avx2
cglobal vvc_lf_luma_large_h_%1, 6, 13, 8, -256, pix, stride, tc, flags, mp, mq, ptr, cnt, slot, tbl, k, tmp, r12tmp
    ; Load P0..P(mp) into [rsp + 112], [rsp + 96], ..., [rsp + (7-mp)*16]
    mov           ptrq, pixq
    sub           ptrq, strideq
    mov          slotq, 112
    lea           cntd, [mpq + 1]
.ld_p:
    LF_LOAD4        m0, ptrq, %1
    movu  [rsp + slotq], m0
    sub           ptrq, strideq
    sub          slotq, 16
    dec           cntd
    jnz .ld_p

    ; Load Q0..Q(mq) into [rsp + 128], [rsp + 144], ..., [rsp + (8+mq)*16]
    mov           ptrq, pixq
    mov          slotq, 128
    lea           cntd, [mqq + 1]
.ld_q:
    LF_LOAD4        m0, ptrq, %1
    movu  [rsp + slotq], m0
    add           ptrq, strideq
    add          slotq, 16
    dec           cntd
    jnz .ld_q

    LF_LUMA_LARGE_CORE

    ; Store P0..P(mp-1) if !no_p
    test        flagsd, 1
    jnz .st_no_p
    mov           ptrq, pixq
    sub           ptrq, strideq
    mov          slotq, 112
    mov           cntd, mpd
.st_p:
    movu            m0, [rsp + slotq]
    LF_STORE4       m0, ptrq, %1
    sub           ptrq, strideq
    sub          slotq, 16
    dec           cntd
    jnz .st_p
.st_no_p:
    ; Store Q0..Q(mq-1) if !no_q
    test        flagsd, 2
    jnz .st_no_q
    mov           ptrq, pixq
    mov          slotq, 128
    mov           cntd, mqd
.st_q:
    movu            m0, [rsp + slotq]
    LF_STORE4       m0, ptrq, %1
    add           ptrq, strideq
    add          slotq, 16
    dec           cntd
    jnz .st_q
.st_no_q:
    RET
%endmacro

LF_LUMA_LARGE_H_FN  8
LF_LUMA_LARGE_H_FN 16

%macro LF_LUMA_LARGE_V_FN 1 ; bpc (8 or 16)
%if %1 == 8
%define PX 1
%else
%define PX 2
%endif
INIT_XMM avx2
cglobal vvc_lf_luma_large_v_%1, 6, 13, 8, -256, pix, stride, tc, flags, mp, mq, s3, cnt, slot, tbl, k, tmp, r12tmp
    lea            s3q, [strideq + strideq*2]

    ; Load P3..P0 (always needed) -> [rsp + 64..112]
    LF_LOAD4        m0, pixq - 4*PX, %1
    LF_LOAD4        m1, pixq + strideq - 4*PX, %1
    LF_LOAD4        m2, pixq + strideq*2 - 4*PX, %1
    LF_LOAD4        m3, pixq + s3q - 4*PX, %1
    TRANSPOSE_4X4D  m0, m1, m2, m3, m4, m5
    movu    [rsp + 64], m0                      ; P3
    movu    [rsp + 80], m1                      ; P2
    movu    [rsp + 96], m2                      ; P1
    movu   [rsp + 112], m3                      ; P0

    cmp            mpd, 3
    je .ld_p_done
    cmp            mpd, 5
    je .ld_p5
    ; mp == 7: load P7..P4 -> [rsp + 0..48]
    LF_LOAD4        m0, pixq - 8*PX, %1
    LF_LOAD4        m1, pixq + strideq - 8*PX, %1
    LF_LOAD4        m2, pixq + strideq*2 - 8*PX, %1
    LF_LOAD4        m3, pixq + s3q - 8*PX, %1
    TRANSPOSE_4X4D  m0, m1, m2, m3, m4, m5
    movu     [rsp + 0], m0                      ; P7
    movu    [rsp + 16], m1                      ; P6
    movu    [rsp + 32], m2                      ; P5
    movu    [rsp + 48], m3                      ; P4
    jmp .ld_p_done
.ld_p5:
    ; mp == 5: load P5, P4 (2 pixels at pix - 6*PX) -> [rsp + 32, 48]
    LF_LOAD2        m0, pixq - 6*PX, %1
    LF_LOAD2        m1, pixq + strideq - 6*PX, %1
    LF_LOAD2        m2, pixq + strideq*2 - 6*PX, %1
    LF_LOAD2        m3, pixq + s3q - 6*PX, %1
    punpckldq       m4, m0, m1
    punpckldq       m5, m2, m3
    punpcklqdq      m0, m4, m5                  ; P5
    punpckhqdq      m1, m4, m5                  ; P4
    movu    [rsp + 32], m0
    movu    [rsp + 48], m1
.ld_p_done:

    ; Load Q0..Q3 (always needed) -> [rsp + 128..176]
    LF_LOAD4        m0, pixq, %1
    LF_LOAD4        m1, pixq + strideq, %1
    LF_LOAD4        m2, pixq + strideq*2, %1
    LF_LOAD4        m3, pixq + s3q, %1
    TRANSPOSE_4X4D  m0, m1, m2, m3, m4, m5
    movu   [rsp + 128], m0                      ; Q0
    movu   [rsp + 144], m1                      ; Q1
    movu   [rsp + 160], m2                      ; Q2
    movu   [rsp + 176], m3                      ; Q3

    cmp            mqd, 3
    je .ld_q_done
    cmp            mqd, 5
    je .ld_q5
    ; mq == 7: load Q4..Q7 -> [rsp + 192..240]
    LF_LOAD4        m0, pixq + 4*PX, %1
    LF_LOAD4        m1, pixq + strideq + 4*PX, %1
    LF_LOAD4        m2, pixq + strideq*2 + 4*PX, %1
    LF_LOAD4        m3, pixq + s3q + 4*PX, %1
    TRANSPOSE_4X4D  m0, m1, m2, m3, m4, m5
    movu   [rsp + 192], m0                      ; Q4
    movu   [rsp + 208], m1                      ; Q5
    movu   [rsp + 224], m2                      ; Q6
    movu   [rsp + 240], m3                      ; Q7
    jmp .ld_q_done
.ld_q5:
    ; mq == 5: load Q4, Q5 (2 pixels at pix + 4*PX) -> [rsp + 192, 208]
    LF_LOAD2        m0, pixq + 4*PX, %1
    LF_LOAD2        m1, pixq + strideq + 4*PX, %1
    LF_LOAD2        m2, pixq + strideq*2 + 4*PX, %1
    LF_LOAD2        m3, pixq + s3q + 4*PX, %1
    punpckldq       m4, m0, m1
    punpckldq       m5, m2, m3
    punpcklqdq      m0, m4, m5                  ; Q4
    punpckhqdq      m1, m4, m5                  ; Q5
    movu   [rsp + 192], m0
    movu   [rsp + 208], m1
.ld_q_done:

    LF_LUMA_LARGE_CORE

    ; Store P side if !no_p (P3..P0 always safe to write since P3 was untouched if mp==3)
    test        flagsd, 1
    jnz .st_v_no_p
    movu            m0, [rsp + 64]
    movu            m1, [rsp + 80]
    movu            m2, [rsp + 96]
    movu            m3, [rsp + 112]
    TRANSPOSE_4X4D  m0, m1, m2, m3, m4, m5
    LF_STORE4       m0, pixq - 4*PX, %1
    LF_STORE4       m1, pixq + strideq - 4*PX, %1
    LF_STORE4       m2, pixq + strideq*2 - 4*PX, %1
    LF_STORE4       m3, pixq + s3q - 4*PX, %1
    cmp            mpd, 3
    je .st_v_no_p
    cmp            mpd, 5
    je .st_v_p5
    ; mp == 7: store P7..P4 (P7 untouched)
    movu            m0, [rsp + 0]
    movu            m1, [rsp + 16]
    movu            m2, [rsp + 32]
    movu            m3, [rsp + 48]
    TRANSPOSE_4X4D  m0, m1, m2, m3, m4, m5
    LF_STORE4       m0, pixq - 8*PX, %1
    LF_STORE4       m1, pixq + strideq - 8*PX, %1
    LF_STORE4       m2, pixq + strideq*2 - 8*PX, %1
    LF_STORE4       m3, pixq + s3q - 8*PX, %1
    jmp .st_v_no_p
.st_v_p5:
    ; mp == 5: store P5, P4 (P5 untouched, P4 modified) at pix - 6*PX
    movu            m0, [rsp + 32]
    movu            m1, [rsp + 48]
    punpckldq       m2, m0, m1
    punpckhdq       m3, m0, m1
    LF_STORE2_PAIR  m2, pixq - 6*PX, pixq + strideq - 6*PX, %1
    LF_STORE2_PAIR  m3, pixq + strideq*2 - 6*PX, pixq + s3q - 6*PX, %1
.st_v_no_p:

    ; Store Q side if !no_q
    test        flagsd, 2
    jnz .st_v_no_q
    movu            m0, [rsp + 128]
    movu            m1, [rsp + 144]
    movu            m2, [rsp + 160]
    movu            m3, [rsp + 176]
    TRANSPOSE_4X4D  m0, m1, m2, m3, m4, m5
    LF_STORE4       m0, pixq, %1
    LF_STORE4       m1, pixq + strideq, %1
    LF_STORE4       m2, pixq + strideq*2, %1
    LF_STORE4       m3, pixq + s3q, %1
    cmp            mqd, 3
    je .st_v_no_q
    cmp            mqd, 5
    je .st_v_q5
    ; mq == 7: store Q4..Q7 (Q7 untouched)
    movu            m0, [rsp + 192]
    movu            m1, [rsp + 208]
    movu            m2, [rsp + 224]
    movu            m3, [rsp + 240]
    TRANSPOSE_4X4D  m0, m1, m2, m3, m4, m5
    LF_STORE4       m0, pixq + 4*PX, %1
    LF_STORE4       m1, pixq + strideq + 4*PX, %1
    LF_STORE4       m2, pixq + strideq*2 + 4*PX, %1
    LF_STORE4       m3, pixq + s3q + 4*PX, %1
    jmp .st_v_no_q
.st_v_q5:
    ; mq == 5: store Q4, Q5 (Q5 untouched) at pix + 4*PX
    movu            m0, [rsp + 192]
    movu            m1, [rsp + 208]
    punpckldq       m2, m0, m1
    punpckhdq       m3, m0, m1
    LF_STORE2_PAIR  m2, pixq + 4*PX, pixq + strideq + 4*PX, %1
    LF_STORE2_PAIR  m3, pixq + strideq*2 + 4*PX, pixq + s3q + 4*PX, %1
.st_v_no_q:
    RET
%endmacro

LF_LUMA_LARGE_V_FN  8
LF_LUMA_LARGE_V_FN 16

; Chroma strong / strong_one_side core on 4-wide vectors:
; Inputs: m0=p3 (or p1 if one_side), m1=p2 (or p1 if one_side), m2=p1, m3=p0,
;         m4=q0, m5=q1, m6=q2, m7=q3, m8=tc, flagsd = no_p | (no_q<<1) | (one_side<<2)
; Produces: m9=P0, m10=P1, m11=P2, m12=Q0, m13=Q1, m14=Q2
%macro LF_CHROMA_STRONG_CORE 0
    test        flagsd, 1
    jnz %%cs_no_p
    ; P0 = clip((p3 + p2 + p1 + 2*p0 + q0 + q1 + q2 + 4) >> 3, p0 - tc, p0 + tc)
    paddd           m9, m0, m1
    paddd           m9, m2
    paddd           m9, m3
    paddd           m9, m3
    paddd           m9, m4
    paddd           m9, m5
    paddd           m9, m6
    paddd           m9, [pd_4]
    psrad           m9, 3
    psubd          m15, m3, m8
    pmaxsd          m9, m15
    paddd          m15, m3, m8
    pminsd          m9, m15                     ; new P0

    test        flagsd, 4                       ; one_side?
    jnz %%cs_no_p
    ; P1 = clip((2*p3 + p2 + 2*p1 + p0 + q0 + q1 + 4) >> 3, p1 - tc, p1 + tc)
    paddd          m10, m0, m2
    paddd          m10, m10
    paddd          m10, m1
    paddd          m10, m3
    paddd          m10, m4
    paddd          m10, m5
    paddd          m10, [pd_4]
    psrad          m10, 3
    psubd          m15, m2, m8
    pmaxsd         m10, m15
    paddd          m15, m2, m8
    pminsd         m10, m15                     ; new P1

    ; P2 = clip((3*p3 + 2*p2 + p1 + p0 + q0 + 4) >> 3, p2 - tc, p2 + tc)
    paddd          m11, m0, m1
    paddd          m11, m11
    paddd          m11, m0
    paddd          m11, m2
    paddd          m11, m3
    paddd          m11, m4
    paddd          m11, [pd_4]
    psrad          m11, 3
    psubd          m15, m1, m8
    pmaxsd         m11, m15
    paddd          m15, m1, m8
    pminsd         m11, m15                     ; new P2
%%cs_no_p:
    test        flagsd, 2
    jnz %%cs_no_q
    ; Q0 = clip((p2 + p1 + p0 + 2*q0 + q1 + q2 + q3 + 4) >> 3, q0 - tc, q0 + tc)
    paddd          m12, m1, m2
    paddd          m12, m3
    paddd          m12, m4
    paddd          m12, m4
    paddd          m12, m5
    paddd          m12, m6
    paddd          m12, m7
    paddd          m12, [pd_4]
    psrad          m12, 3
    psubd          m15, m4, m8
    pmaxsd         m12, m15
    paddd          m15, m4, m8
    pminsd         m12, m15                     ; new Q0

    ; Q1 = clip((p1 + p0 + q0 + 2*q1 + q2 + 2*q3 + 4) >> 3, q1 - tc, q1 + tc)
    paddd          m13, m5, m7
    paddd          m13, m13
    paddd          m13, m2
    paddd          m13, m3
    paddd          m13, m4
    paddd          m13, m6
    paddd          m13, [pd_4]
    psrad          m13, 3
    psubd          m15, m5, m8
    pmaxsd         m13, m15
    paddd          m15, m5, m8
    pminsd         m13, m15                     ; new Q1

    ; Q2 = clip((p0 + q0 + q1 + 2*q2 + 3*q3 + 4) >> 3, q2 - tc, q2 + tc)
    paddd          m14, m6, m7
    paddd          m14, m14
    paddd          m14, m7
    paddd          m14, m3
    paddd          m14, m4
    paddd          m14, m5
    paddd          m14, [pd_4]
    psrad          m14, 3
    psubd          m15, m6, m8
    pmaxsd         m14, m15
    paddd          m15, m6, m8
    pminsd         m14, m15                     ; new Q2
%%cs_no_q:
%endmacro

%macro LF_CHROMA_STRONG_H_FN 1 ; bpc (8 or 16)
INIT_XMM avx2
cglobal vvc_lf_chroma_strong_h_%1, 5, 9, 16, pix, stride, tc, flags, sz, p, s3, nstride, tmp
    movd           xm8, tcd
    vpbroadcastd    m8, xm8
    mov       nstrideq, strideq
    neg       nstrideq
    lea            s3q, [strideq + strideq*2]

    cmp            szd, 2
    je .sz2

    ; size == 4
    LF_LOAD4        m2, pixq + nstrideq*2, %1   ; P1
    LF_LOAD4        m3, pixq + nstrideq, %1     ; P0
    test        flagsd, 4
    jnz .ld4_os
    lea             pq, [pixq + nstrideq*4]
    LF_LOAD4        m0, pq, %1                  ; P3
    LF_LOAD4        m1, pq + strideq, %1        ; P2
    jmp .ld4_q
.ld4_os:
    mova            m0, m2
    mova            m1, m2
.ld4_q:
    LF_LOAD4        m4, pixq, %1
    LF_LOAD4        m5, pixq + strideq, %1
    LF_LOAD4        m6, pixq + strideq*2, %1
    LF_LOAD4        m7, pixq + s3q, %1

    LF_CHROMA_STRONG_CORE

    test        flagsd, 1
    jnz .st4_no_p
    LF_STORE4       m9, pixq + nstrideq, %1
    test        flagsd, 4
    jnz .st4_no_p
    LF_STORE4      m10, pixq + nstrideq*2, %1
    lea             pq, [pixq + nstrideq*2]
    LF_STORE4      m11, pq + nstrideq, %1
.st4_no_p:
    test        flagsd, 2
    jnz .st4_no_q
    LF_STORE4      m12, pixq, %1
    LF_STORE4      m13, pixq + strideq, %1
    LF_STORE4      m14, pixq + strideq*2, %1
.st4_no_q:
    RET

.sz2:
    LF_LOAD2        m2, pixq + nstrideq*2, %1   ; P1
    LF_LOAD2        m3, pixq + nstrideq, %1     ; P0
    test        flagsd, 4
    jnz .ld2_os
    lea             pq, [pixq + nstrideq*4]
    LF_LOAD2        m0, pq, %1                  ; P3
    LF_LOAD2        m1, pq + strideq, %1        ; P2
    jmp .ld2_q
.ld2_os:
    mova            m0, m2
    mova            m1, m2
.ld2_q:
    LF_LOAD2        m4, pixq, %1
    LF_LOAD2        m5, pixq + strideq, %1
    LF_LOAD2        m6, pixq + strideq*2, %1
    LF_LOAD2        m7, pixq + s3q, %1

    LF_CHROMA_STRONG_CORE

    test        flagsd, 1
    jnz .st2_no_p
    LF_STORE2       m9, pixq + nstrideq, %1
    test        flagsd, 4
    jnz .st2_no_p
    LF_STORE2      m10, pixq + nstrideq*2, %1
    lea             pq, [pixq + nstrideq*2]
    LF_STORE2      m11, pq + nstrideq, %1
.st2_no_p:
    test        flagsd, 2
    jnz .st2_no_q
    LF_STORE2      m12, pixq, %1
    LF_STORE2      m13, pixq + strideq, %1
    LF_STORE2      m14, pixq + strideq*2, %1
.st2_no_q:
    RET
%endmacro

LF_CHROMA_STRONG_H_FN  8
LF_CHROMA_STRONG_H_FN 16

%macro LF_CHROMA_STRONG_V_FN 1 ; bpc (8 or 16)
%if %1 == 8
%define PX 1
%else
%define PX 2
%endif
INIT_XMM avx2
cglobal vvc_lf_chroma_strong_v_%1, 5, 7, 16, pix, stride, tc, flags, sz, s3, tmp
    movd           xm8, tcd
    vpbroadcastd    m8, xm8
    lea            s3q, [strideq + strideq*2]

    ; Load Q0..Q3 (always 4 pixels)
    LF_LOAD4        m4, pixq, %1
    LF_LOAD4        m5, pixq + strideq, %1
    cmp            szd, 2
    je .q_sz2
    LF_LOAD4        m6, pixq + strideq*2, %1
    LF_LOAD4        m7, pixq + s3q, %1
    jmp .q_tr
.q_sz2:
    mova            m6, m4
    mova            m7, m5
.q_tr:
    TRANSPOSE_4X4D  m4, m5, m6, m7, m14, m15

    test        flagsd, 4
    jnz .p_os
    ; Load P3..P0 (4 pixels)
    LF_LOAD4        m0, pixq - 4*PX, %1
    LF_LOAD4        m1, pixq + strideq - 4*PX, %1
    cmp            szd, 2
    je .p_sz2
    LF_LOAD4        m2, pixq + strideq*2 - 4*PX, %1
    LF_LOAD4        m3, pixq + s3q - 4*PX, %1
    jmp .p_tr
.p_sz2:
    mova            m2, m0
    mova            m3, m1
.p_tr:
    TRANSPOSE_4X4D  m0, m1, m2, m3, m14, m15
    jmp .do_core
.p_os:
    ; One-side: ONLY load P1, P0 (2 pixels at pix - 2*PX)
    LF_LOAD2        m0, pixq - 2*PX, %1
    LF_LOAD2        m1, pixq + strideq - 2*PX, %1
    cmp            szd, 2
    je .pos_sz2
    LF_LOAD2        m2, pixq + strideq*2 - 2*PX, %1
    LF_LOAD2        m3, pixq + s3q - 2*PX, %1
    jmp .pos_tr
.pos_sz2:
    mova            m2, m0
    mova            m3, m1
.pos_tr:
    punpckldq      m14, m0, m1
    punpckldq      m15, m2, m3
    punpcklqdq      m2, m14, m15                ; P1
    punpckhqdq      m3, m14, m15                ; P0
    mova            m0, m2
    mova            m1, m2

.do_core:
    LF_CHROMA_STRONG_CORE

    test        flagsd, 1
    jnz .st_no_p
    test        flagsd, 4
    jnz .st_p_os
    ; Full P: transpose (m0=p3, m11=P2, m10=P1, m9=P0)
    mova           m15, m0
    TRANSPOSE_4X4D m15, m11, m10, m9, m1, m2
    LF_STORE4      m15, pixq - 4*PX, %1
    LF_STORE4      m11, pixq + strideq - 4*PX, %1
    cmp            szd, 2
    je .st_no_p
    LF_STORE4      m10, pixq + strideq*2 - 4*PX, %1
    LF_STORE4       m9, pixq + s3q - 4*PX, %1
    jmp .st_no_p
.st_p_os:
    ; One-side P: store ONLY P0 at pix - 1*PX (keep P1 untouched -> store P1, P0 at pix - 2*PX)
    punpckldq      m10, m2, m9
    punpckhdq      m11, m2, m9
    LF_STORE2_PAIR m10, pixq - 2*PX, pixq + strideq - 2*PX, %1
    cmp            szd, 2
    je .st_no_p
    LF_STORE2_PAIR m11, pixq + strideq*2 - 2*PX, pixq + s3q - 2*PX, %1
.st_no_p:

    test        flagsd, 2
    jnz .st_no_q
    ; Transpose (m12=Q0, m13=Q1, m14=Q2, m7=q3)
    TRANSPOSE_4X4D m12, m13, m14, m7, m1, m2
    LF_STORE4      m12, pixq, %1
    LF_STORE4      m13, pixq + strideq, %1
    cmp            szd, 2
    je .st_no_q
    LF_STORE4      m14, pixq + strideq*2, %1
    LF_STORE4       m7, pixq + s3q, %1
.st_no_q:
    RET
%endmacro

LF_CHROMA_STRONG_V_FN  8
LF_CHROMA_STRONG_V_FN 16

; Chroma weak core:
; Inputs: m0=p1, m1=p0, m2=q0, m3=q1, m4=tc, m5=max_pix, m6=0
; Updates m1=P0, m2=Q0 in place.
%macro LF_CHROMA_WEAK_CORE 0
    psubd           m7, m2, m1                  ; q0 - p0
    pslld           m7, 2                       ; 4*(q0 - p0)
    paddd           m7, m0                      ; + p1
    psubd           m7, m3                      ; - q1
    paddd           m7, [pd_4]
    psrad           m7, 3
    psubd           m8, m6, m4                  ; -tc
    pmaxsd          m7, m8
    pminsd          m7, m4                      ; delta0
    test        flagsd, 1
    jnz %%cw_no_p
    paddd           m1, m7
    pmaxsd          m1, m6
    pminsd          m1, m5
%%cw_no_p:
    test        flagsd, 2
    jnz %%cw_no_q
    psubd           m2, m7
    pmaxsd          m2, m6
    pminsd          m2, m5
%%cw_no_q:
%endmacro

%macro LF_CHROMA_WEAK_H_FN 2 ; bd, bpc
INIT_XMM avx2
cglobal vvc_lf_chroma_weak_h_%1, 5, 7, 9, pix, stride, tc, flags, sz, nstride, tmp
    movd           xm4, tcd
    vpbroadcastd    m4, xm4
    mova            m5, [pd_max_%1]
    pxor            m6, m6
    mov       nstrideq, strideq
    neg       nstrideq

    cmp            szd, 2
    je .sz2
    LF_LOAD4        m0, pixq + nstrideq*2, %2
    LF_LOAD4        m1, pixq + nstrideq, %2
    LF_LOAD4        m2, pixq, %2
    LF_LOAD4        m3, pixq + strideq, %2
    LF_CHROMA_WEAK_CORE
    test        flagsd, 1
    jnz .st4_no_p
    LF_STORE4       m1, pixq + nstrideq, %2
.st4_no_p:
    test        flagsd, 2
    jnz .st4_no_q
    LF_STORE4       m2, pixq, %2
.st4_no_q:
    RET
.sz2:
    LF_LOAD2        m0, pixq + nstrideq*2, %2
    LF_LOAD2        m1, pixq + nstrideq, %2
    LF_LOAD2        m2, pixq, %2
    LF_LOAD2        m3, pixq + strideq, %2
    LF_CHROMA_WEAK_CORE
    test        flagsd, 1
    jnz .st2_no_p
    LF_STORE2       m1, pixq + nstrideq, %2
.st2_no_p:
    test        flagsd, 2
    jnz .st2_no_q
    LF_STORE2       m2, pixq, %2
.st2_no_q:
    RET
%endmacro

LF_CHROMA_WEAK_H_FN  8,  8
LF_CHROMA_WEAK_H_FN 10, 16
LF_CHROMA_WEAK_H_FN 12, 16

%macro LF_CHROMA_WEAK_V_FN 2 ; bd, bpc
%if %2 == 8
%define PX 1
%else
%define PX 2
%endif
INIT_XMM avx2
cglobal vvc_lf_chroma_weak_v_%1, 5, 7, 9, pix, stride, tc, flags, sz, s3, tmp
    movd           xm4, tcd
    vpbroadcastd    m4, xm4
    mova            m5, [pd_max_%1]
    pxor            m6, m6
    lea            s3q, [strideq + strideq*2]

    LF_LOAD4        m0, pixq - 2*PX, %2
    LF_LOAD4        m1, pixq + strideq - 2*PX, %2
    cmp            szd, 2
    je .sz2_ld
    LF_LOAD4        m2, pixq + strideq*2 - 2*PX, %2
    LF_LOAD4        m3, pixq + s3q - 2*PX, %2
    jmp .tr
.sz2_ld:
    mova            m2, m0
    mova            m3, m1
.tr:
    TRANSPOSE_4X4D  m0, m1, m2, m3, m7, m8
    LF_CHROMA_WEAK_CORE

    ; Store P0, Q0 (2 pixels at pix - 1*PX) — or individually if no_p/no_q
    mov           tmpd, flagsd
    and           tmpd, 3
    jnz .masked_st
    punpckldq       m7, m1, m2
    punpckhdq       m8, m1, m2
    LF_STORE2_PAIR  m7, pixq - 1*PX, pixq + strideq - 1*PX, %2
    cmp            szd, 2
    je .done
    LF_STORE2_PAIR  m8, pixq + strideq*2 - 1*PX, pixq + s3q - 1*PX, %2
.done:
    RET

.masked_st:
    test        flagsd, 1
    jnz .mst_no_p
%if %2 == 8
    pextrb [pixq - 1], m1, 0
    pextrb [pixq + strideq - 1], m1, 4
    cmp            szd, 2
    je .mst_no_p
    pextrb [pixq + strideq*2 - 1], m1, 8
    pextrb [pixq + s3q - 1], m1, 12
%else
    pextrw [pixq - 2], m1, 0
    pextrw [pixq + strideq - 2], m1, 2
    cmp            szd, 2
    je .mst_no_p
    pextrw [pixq + strideq*2 - 2], m1, 4
    pextrw [pixq + s3q - 2], m1, 6
%endif
.mst_no_p:
    test        flagsd, 2
    jnz .done
%if %2 == 8
    pextrb [pixq], m2, 0
    pextrb [pixq + strideq], m2, 4
    cmp            szd, 2
    je .done
    pextrb [pixq + strideq*2], m2, 8
    pextrb [pixq + s3q], m2, 12
%else
    pextrw [pixq], m2, 0
    pextrw [pixq + strideq], m2, 2
    cmp            szd, 2
    je .done
    pextrw [pixq + strideq*2], m2, 4
    pextrw [pixq + s3q], m2, 6
%endif
    RET
%endmacro

LF_CHROMA_WEAK_V_FN  8,  8
LF_CHROMA_WEAK_V_FN 10, 16
LF_CHROMA_WEAK_V_FN 12, 16

%endif ; HAVE_AVX2_EXTERNAL
%endif ; ARCH_X86_64
