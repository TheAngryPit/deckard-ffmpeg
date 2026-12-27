;******************************************************************************
;* SIMD-optimized functions for the DCA decoder
;* Copyright (C) 2016 James Almer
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
pd_rev8:    dd 7, 6, 5, 4, 3, 2, 1, 0
pd_4:       times 8 dd 4
pd_8:       times 8 dd 8
pd_min23:   times 8 dd -0x800000
pd_max23:   times 8 dd  0x7fffff
pd_xch:     times 8 dd 5931520
pd_x96_a:   times 8 dd 2097471
pd_x96_b:   times 8 dd 6291137
pq_rnd15:   times 4 dq (1 << 14)
pq_rnd16:   times 4 dq (1 << 15)
pq_rnd17:   times 4 dq (1 << 16)
pq_rnd22:   times 4 dq (1 << 21)
pq_rnd23:   times 4 dq (1 << 22)
%endif

SECTION .text

%define sizeof_float 4
%define FMA3_OFFSET (8 * cpuflag(fma3))

%macro LFE_FIR0_FLOAT 0
cglobal lfe_fir0_float, 4, 6, 12 + cpuflag(fma3)*4, samples, lfe, coeff, nblocks, cnt1, cnt2
    shr nblocksd, 1
    sub     lfeq, 7*sizeof_float
    mov    cnt1d, 32*sizeof_float
    mov    cnt2d, 32*sizeof_float-8-FMA3_OFFSET
    lea   coeffq, [coeffq+cnt1q*8]
    add samplesq, cnt1q
    neg    cnt1q

.loop:
%if cpuflag(avx)
    cvtdq2ps  m4, [lfeq+16]
    cvtdq2ps  m5, [lfeq   ]
    shufps    m7, m4, m4, q0123
    shufps    m6, m5, m5, q0123
%else
    movu      m4, [lfeq+16]
    movu      m5, [lfeq   ]
    cvtdq2ps  m4, m4
    cvtdq2ps  m5, m5
    pshufd    m7, m4, q0123
    pshufd    m6, m5, q0123
%endif

.inner_loop:
%if ARCH_X86_64
    movaps    m8, [coeffq+cnt1q*8   ]
    movaps    m9, [coeffq+cnt1q*8+16]
    movaps   m10, [coeffq+cnt1q*8+32]
    movaps   m11, [coeffq+cnt1q*8+48]
%if cpuflag(fma3)
    movaps   m12, [coeffq+cnt1q*8+64]
    movaps   m13, [coeffq+cnt1q*8+80]
    movaps   m14, [coeffq+cnt1q*8+96]
    movaps   m15, [coeffq+cnt1q*8+112]
    mulps     m0, m7, m8
    mulps     m1, m7, m10
    mulps     m2, m7, m12
    mulps     m3, m7, m14
    fmaddps   m0, m6, m9, m0
    fmaddps   m1, m6, m11, m1
    fmaddps   m2, m6, m13, m2
    fmaddps   m3, m6, m15, m3

    haddps    m0, m1
    haddps    m2, m3
    haddps    m0, m2
    movaps [samplesq+cnt1q], m0
%else
    mulps     m0, m7, m8
    mulps     m1, m6, m9
    mulps     m2, m7, m10
    mulps     m3, m6, m11
    addps     m0, m1
    addps     m2, m3

    unpckhps  m3, m0, m2
    unpcklps  m0, m2
    addps     m3, m0
    movhlps   m2, m3
    addps     m2, m3
    movlps [samplesq+cnt1q], m2
%endif
%else ; ARCH_X86_32
%if cpuflag(fma3)
    mulps     m0, m7, [coeffq+cnt1q*8    ]
    mulps     m1, m7, [coeffq+cnt1q*8+32 ]
    mulps     m2, m7, [coeffq+cnt1q*8+64 ]
    mulps     m3, m7, [coeffq+cnt1q*8+96 ]
    fmaddps   m0, m6, [coeffq+cnt1q*8+16 ], m0
    fmaddps   m1, m6, [coeffq+cnt1q*8+48 ], m1
    fmaddps   m2, m6, [coeffq+cnt1q*8+80 ], m2
    fmaddps   m3, m6, [coeffq+cnt1q*8+112], m3

    haddps    m0, m1
    haddps    m2, m3
    haddps    m0, m2
    movaps [samplesq+cnt1q], m0
%else
    mulps     m0, m7, [coeffq+cnt1q*8   ]
    mulps     m1, m6, [coeffq+cnt1q*8+16]
    mulps     m2, m7, [coeffq+cnt1q*8+32]
    mulps     m3, m6, [coeffq+cnt1q*8+48]
    addps     m0, m1
    addps     m2, m3

    unpckhps  m3, m0, m2
    unpcklps  m0, m2
    addps     m3, m0
    movhlps   m2, m3
    addps     m2, m3
    movlps [samplesq+cnt1q], m2
%endif
%endif; ARCH

%if ARCH_X86_64
%if cpuflag(fma3)
    mulps     m8, m5
    mulps    m10, m5
    mulps    m12, m5
    mulps    m14, m5
    fmaddps   m8, m4, m9, m8
    fmaddps  m10, m4, m11, m10
    fmaddps  m12, m4, m13, m12
    fmaddps  m14, m4, m15, m14

    haddps   m10, m8
    haddps   m14, m12
    haddps   m14, m10
    movaps [samplesq+cnt2q], m14
%else
    mulps     m8, m5
    mulps     m9, m4
    mulps    m10, m5
    mulps    m11, m4
    addps     m8, m9
    addps    m10, m11

    unpckhps m11, m10, m8
    unpcklps m10, m8
    addps    m11, m10
    movhlps   m8, m11
    addps     m8, m11
    movlps [samplesq+cnt2q], m8
%endif
%else ; ARCH_X86_32
%if cpuflag(fma3)
    mulps     m0, m5, [coeffq+cnt1q*8    ]
    mulps     m1, m5, [coeffq+cnt1q*8+32 ]
    mulps     m2, m5, [coeffq+cnt1q*8+64 ]
    mulps     m3, m5, [coeffq+cnt1q*8+96 ]
    fmaddps   m0, m4, [coeffq+cnt1q*8+16 ], m0
    fmaddps   m1, m4, [coeffq+cnt1q*8+48 ], m1
    fmaddps   m2, m4, [coeffq+cnt1q*8+80 ], m2
    fmaddps   m3, m4, [coeffq+cnt1q*8+112], m3

    haddps    m1, m0
    haddps    m3, m2
    haddps    m3, m1
    movaps [samplesq+cnt2q], m3
%else
    mulps     m0, m5, [coeffq+cnt1q*8   ]
    mulps     m1, m4, [coeffq+cnt1q*8+16]
    mulps     m2, m5, [coeffq+cnt1q*8+32]
    mulps     m3, m4, [coeffq+cnt1q*8+48]
    addps     m0, m1
    addps     m2, m3

    unpckhps  m3, m2, m0
    unpcklps  m2, m0
    addps     m3, m2
    movhlps   m0, m3
    addps     m0, m3
    movlps [samplesq+cnt2q], m0
%endif
%endif; ARCH

    sub    cnt2d, 8 + FMA3_OFFSET
    add    cnt1q, 8 + FMA3_OFFSET
    jl .inner_loop

    add     lfeq, 4
    add samplesq,  64*sizeof_float
    mov    cnt1q, -32*sizeof_float
    mov    cnt2d,  32*sizeof_float-8-FMA3_OFFSET
    sub nblocksd, 1
    jg .loop
    RET
%endmacro

INIT_XMM sse2
LFE_FIR0_FLOAT
%if HAVE_AVX_EXTERNAL
INIT_XMM avx
LFE_FIR0_FLOAT
%endif
%if HAVE_FMA3_EXTERNAL
INIT_XMM fma3
LFE_FIR0_FLOAT
%endif

%macro LFE_FIR1_FLOAT 0
cglobal lfe_fir1_float, 4, 6, 10, samples, lfe, coeff, nblocks, cnt1, cnt2
    shr nblocksd, 2
    sub     lfeq, 3*sizeof_float
    mov    cnt1d, 64*sizeof_float
    mov    cnt2d, 64*sizeof_float-16
    lea   coeffq, [coeffq+cnt1q*4]
    add samplesq, cnt1q
    neg    cnt1q

.loop:
%if cpuflag(avx)
    cvtdq2ps  m4, [lfeq]
    shufps    m5, m4, m4, q0123
%else
    movu      m4, [lfeq]
    cvtdq2ps  m4, m4
    pshufd    m5, m4, q0123
%endif

.inner_loop:
    movaps    m6, [coeffq+cnt1q*4   ]
    movaps    m7, [coeffq+cnt1q*4+16]
    mulps     m0, m5, m6
    mulps     m1, m5, m7
%if ARCH_X86_64
    movaps    m8, [coeffq+cnt1q*4+32]
    movaps    m9, [coeffq+cnt1q*4+48]
    mulps     m2, m5, m8
    mulps     m3, m5, m9
%else
    mulps     m2, m5, [coeffq+cnt1q*4+32]
    mulps     m3, m5, [coeffq+cnt1q*4+48]
%endif

    haddps    m0, m1
    haddps    m2, m3
    haddps    m0, m2
    movaps [samplesq+cnt1q], m0

    mulps     m6, m4
    mulps     m7, m4
%if ARCH_X86_64
    mulps     m8, m4
    mulps     m9, m4

    haddps    m6, m7
    haddps    m8, m9
    haddps    m6, m8
%else
    mulps     m2, m4, [coeffq+cnt1q*4+32]
    mulps     m3, m4, [coeffq+cnt1q*4+48]

    haddps    m6, m7
    haddps    m2, m3
    haddps    m6, m2
%endif
    movaps [samplesq+cnt2q], m6

    sub    cnt2d, 16
    add    cnt1q, 16
    jl .inner_loop

    add     lfeq, sizeof_float
    add samplesq, 128*sizeof_float
    mov    cnt1q, -64*sizeof_float
    mov    cnt2d,  64*sizeof_float-16
    sub nblocksd, 1
    jg .loop
    RET
%endmacro

INIT_XMM sse3
LFE_FIR1_FLOAT
%if HAVE_AVX_EXTERNAL
INIT_XMM avx
LFE_FIR1_FLOAT
%endif

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL

; 8x int32 bit-exact mul__(src, coeff, shift)
; dst may alias src
%macro MUL_SHIFT8 6 ; dst, src, coeff, rnd, tmp, shift
    vpsrlq   %5, %2, 32
    vpmuldq  %1, %2, %3
    vpmuldq  %5, %5, %3
    vpaddq   %1, %1, %4
    vpaddq   %5, %5, %4
    vpsrlq   %1, %1, %6
    vpsllq   %5, %5, 32 - %6
    vpblendd %1, %1, %5, 0xAA
%endmacro

; Horizontal sum of 4 rows of 4x int64 (r0, r1, r2, r3) -> 4x int64 {sum(r0)..sum(r3)} in r0
; Clobbers r1, r2, r3, t0, t1
%macro HSUM4_Q64 6 ; r0, r1, r2, r3, t0, t1
    vpunpcklqdq %5, %1, %2
    vpunpckhqdq %6, %1, %2
    vpaddq      %1, %5, %6          ; [r0(0+1), r1(0+1), r0(2+3), r1(2+3)]
    vpunpcklqdq %5, %3, %4
    vpunpckhqdq %6, %3, %4
    vpaddq      %3, %5, %6          ; [r2(0+1), r3(0+1), r2(2+3), r3(2+3)]
    vperm2i128  %5, %1, %3, 0x20    ; [r0(0+1), r1(0+1), r2(0+1), r3(0+1)]
    vperm2i128  %6, %1, %3, 0x31    ; [r0(2+3), r1(2+3), r2(2+3), r3(2+3)]
    vpaddq      %1, %5, %6          ; [sum0, sum1, sum2, sum3]
%endmacro

; void ff_lfe_fir_fixed_avx2(int32_t *pcm_samples, const int32_t *lfe_samples,
;                            const int32_t *filter_coeff, ptrdiff_t npcmblocks)
INIT_YMM avx2
cglobal lfe_fir_fixed, 4, 8, 16, pcm, lfe, coeff, nblocks, cp, dst_a, dst_b, cnt
    shr    nblocksq, 1
    jle .done
    sub        lfeq, 7 * 4
    mova        m13, [pd_rev8]
    mova        m14, [pq_rnd23]
    mova        m15, [pd_min23]
.outer:
    movu         m0, [lfeq]             ; lfe[-7..0] (fwd_ev)
    vpermd       m2, m13, m0            ; lfe[0..-7] (rev_ev)
    vpsrlq       m1, m0, 32             ; fwd_od
    vpsrlq       m3, m2, 32             ; rev_od

    mov         cpq, coeffq
    mov       dst_aq, pcmq
    lea       dst_bq, [pcmq + 60 * 4]
    mov        cntd, 8                  ; 8 * 4 = 32 rows
.inner:
    ; Compute a[j..j+3] and b[31-j..28-j] from 4 rows of 8 coeffs
    movu         m4, [cpq +   0]
    vpsrlq       m5, m4, 32
    vpmuldq      m6, m4, m2
    vpmuldq      m7, m5, m3
    vpaddq       m6, m6, m7             ; a_row0
    vpmuldq     m10, m4, m0
    vpmuldq     m11, m5, m1
    vpaddq      m10, m10, m11           ; b_row0

    movu         m4, [cpq +  32]
    vpsrlq       m5, m4, 32
    vpmuldq      m7, m4, m2
    vpmuldq      m8, m5, m3
    vpaddq       m7, m7, m8             ; a_row1
    vpmuldq     m11, m4, m0
    vpmuldq      m8, m5, m1
    vpaddq      m11, m11, m8            ; b_row1

    movu         m4, [cpq +  64]
    vpsrlq       m5, m4, 32
    vpmuldq      m8, m4, m2
    vpmuldq      m9, m5, m3
    vpaddq       m8, m8, m9             ; a_row2
    vpmuldq     m12, m4, m0
    vpmuldq      m9, m5, m1
    vpaddq      m12, m12, m9            ; b_row2

    movu         m4, [cpq +  96]
    vpsrlq       m5, m4, 32
    vpmuldq      m9, m4, m2
    vpmuldq      m4, m4, m0
    vpmuldq      m5, m5, m3
    vpaddq       m9, m9, m5             ; a_row3
    movu         m5, [cpq +  96]
    vpsrlq       m5, m5, 32
    vpmuldq      m5, m5, m1
    vpaddq       m4, m4, m5             ; b_row3

    ; Reduce a_row0..3 (m6, m7, m8, m9) -> 4x int64 in m6
    HSUM4_Q64    m6, m7, m8, m9, m5, m7
    vpaddq       m6, m6, m14
    vpsrlq       m6, m6, 23
    ; Pack 4 low dwords from 4 qwords in m6 -> xm6
    vextracti128 xm7, m6, 1
    vshufps     xm6, xm6, xm7, 0x88
    vpmaxsd     xm6, xm6, xm15
    vpminsd     xm6, xm6, [pd_max23]
    vmovdqu [dst_aq], xm6

    ; Reduce b_row0..3 (m10, m11, m12, m4) -> 4x int64 in m10
    HSUM4_Q64   m10, m11, m12, m4, m5, m11
    vpaddq      m10, m10, m14
    vpsrlq      m10, m10, 23
    vextracti128 xm7, m10, 1
    vshufps     xm10, xm10, xm7, 0x88
    vpmaxsd     xm10, xm10, xm15
    vpminsd     xm10, xm10, [pd_max23]
    vpshufd     xm10, xm10, 0x1B        ; reverse 4 dwords for b[28-j..31-j]
    vmovdqu [dst_bq], xm10

    add         cpq, 128
    add      dst_aq, 16
    sub      dst_bq, 16
    dec        cntd
    jg .inner

    add        lfeq, 4
    add        pcmq, 64 * 4
    dec    nblocksq
    jg .outer
.done:
    RET

; void ff_lfe_x96_fixed_avx2(int32_t *dst, const int32_t *src,
;                            int32_t *hist, ptrdiff_t len)
INIT_YMM avx2
cglobal lfe_x96_fixed, 4, 8, 14, dst, src, hist, len, prev, sval, acc, tmp2
    mov       prevd, [histq]
    vmovd      xm13, prevd
    vpshufd    xm13, xm13, 0            ; lane 3 = prev
    mova        m10, [pd_x96_a]
    mova        m11, [pd_x96_b]
    mova        m12, [pq_rnd23]
    mova         m8, [pd_min23]
    mova         m9, [pd_max23]

    sub        lenq, 8
    jl .tail
.loop:
    movu         m0, [srcq]             ; s[0..7]
    vpalignr    xm1, xm0, xm13, 12      ; [prev, s0, s1, s2]
    vextracti128 xm2, m0, 1             ; [s4, s5, s6, s7]
    vpalignr    xm3, xm2, xm0, 12       ; [s3, s4, s5, s6]
    vinserti128  m1, ym1, xm3, 1        ; prev_vec = [prev, s0..s6]
    vmovdqa    xm13, xm2                ; lane 3 = s7 = next prev

    ; a = norm23(2097471 * s + 6291137 * prev)
    vpsrlq       m2, m0, 32
    vpsrlq       m3, m1, 32
    vpmuldq      m4, m0, m10
    vpmuldq      m5, m1, m11
    vpaddq       m4, m4, m5
    vpaddq       m4, m4, m12
    vpsrlq       m4, m4, 23
    vpmuldq      m6, m2, m10
    vpmuldq      m7, m3, m11
    vpaddq       m6, m6, m7
    vpaddq       m6, m6, m12
    vpsllq       m6, m6, 9
    vpblendd     m4, m4, m6, 0xAA
    vpmaxsd      m4, m4, m8
    vpminsd      m4, m4, m9             ; a[0..7]

    ; b = norm23(6291137 * s + 2097471 * prev)
    vpmuldq      m5, m0, m11
    vpmuldq      m6, m1, m10
    vpaddq       m5, m5, m6
    vpaddq       m5, m5, m12
    vpsrlq       m5, m5, 23
    vpmuldq      m6, m2, m11
    vpmuldq      m7, m3, m10
    vpaddq       m6, m6, m7
    vpaddq       m6, m6, m12
    vpsllq       m6, m6, 9
    vpblendd     m5, m5, m6, 0xAA
    vpmaxsd      m5, m5, m8
    vpminsd      m5, m5, m9             ; b[0..7]

    vpunpckldq   m6, m4, m5
    vpunpckhdq   m7, m4, m5
    vperm2i128   m0, m6, m7, 0x20
    vperm2i128   m1, m6, m7, 0x31
    movu     [dstq], m0
    movu [dstq + 32], m1

    add        srcq, 32
    add        dstq, 64
    sub        lenq, 8
    jge .loop
    vpextrd   prevd, xm13, 3
.tail:
    add        lenq, 8
    jle .done
    movsxd    prevq, prevd
.scalar:
    movsxd    svalq, dword [srcq]
    imul       accq, svalq, 2097471
    imul      tmp2q, prevq, 6291137
    add        accq, tmp2q
    add        accq, (1 << 22)
    sar        accq, 23
    cmp        accd, 0x7fffff
    mov       tmp2d, 0x7fffff
    cmovg      accd, tmp2d
    cmp        accd, -0x800000
    mov       tmp2d, -0x800000
    cmovl      accd, tmp2d
    mov      [dstq], accd

    imul       accq, svalq, 6291137
    imul      tmp2q, prevq, 2097471
    add        accq, tmp2q
    add        accq, (1 << 22)
    sar        accq, 23
    cmp        accd, 0x7fffff
    mov       tmp2d, 0x7fffff
    cmovg      accd, tmp2d
    cmp        accd, -0x800000
    mov       tmp2d, -0x800000
    cmovl      accd, tmp2d
    mov  [dstq + 4], accd

    mov       prevq, svalq
    add        srcq, 4
    add        dstq, 8
    dec        lenq
    jg .scalar
.done:
    mov     [histq], prevd
    RET

; void ff_decor_avx2(int32_t *dst, const int32_t *src, int coeff, ptrdiff_t len)
INIT_YMM avx2
cglobal decor, 4, 5, 6, dst, src, coeff, len, tmp
    vmovd       xm0, coeffd
    vpbroadcastd m0, xm0
    mova         m1, [pd_4]

    sub        lenq, 16
    jl .tail8
.loop16:
    movu         m2, [srcq]
    movu         m3, [srcq + 32]
    vpmulld      m2, m2, m0
    vpmulld      m3, m3, m0
    vpaddd       m2, m2, m1
    vpaddd       m3, m3, m1
    vpsrad       m2, m2, 3
    vpsrad       m3, m3, 3
    vpaddd       m2, m2, [dstq]
    vpaddd       m3, m3, [dstq + 32]
    movu     [dstq], m2
    movu [dstq + 32], m3
    add        srcq, 64
    add        dstq, 64
    sub        lenq, 16
    jge .loop16
.tail8:
    add        lenq, 8
    jl .scalar_prep
    movu         m2, [srcq]
    vpmulld      m2, m2, m0
    vpaddd       m2, m2, m1
    vpsrad       m2, m2, 3
    vpaddd       m2, m2, [dstq]
    movu     [dstq], m2
    add        srcq, 32
    add        dstq, 32
    sub        lenq, 8
.scalar_prep:
    add        lenq, 8
    jle .done
.scalar:
    mov        tmpd, [srcq]
    imul       tmpd, coeffd
    add        tmpd, 4
    sar        tmpd, 3
    add      [dstq], tmpd
    add        srcq, 4
    add        dstq, 4
    dec        lenq
    jg .scalar
.done:
    RET

; void ff_dmix_sub_avx2 / ff_dmix_add_avx2(int32_t *dst, const int32_t *src, int coeff, ptrdiff_t len)
%macro DMIX_ADDSUB_AVX2 3 ; name, vop, sop
INIT_YMM avx2
cglobal dmix_%1, 4, 5, 6, dst, src, coeff, len, tmp
    vmovd       xm0, coeffd
    vpbroadcastd m0, xm0
    mova         m1, [pq_rnd15]

    sub        lenq, 16
    jl .tail8
.loop16:
    movu         m2, [srcq]
    movu         m3, [srcq + 32]
    MUL_SHIFT8   m2, m2, m0, m1, m4, 15
    MUL_SHIFT8   m3, m3, m0, m1, m5, 15
    movu         m4, [dstq]
    movu         m5, [dstq + 32]
    %2           m4, m4, m2
    %2           m5, m5, m3
    movu     [dstq], m4
    movu [dstq + 32], m5
    add        srcq, 64
    add        dstq, 64
    sub        lenq, 16
    jge .loop16
.tail8:
    add        lenq, 8
    jl .scalar_prep
    movu         m2, [srcq]
    MUL_SHIFT8   m2, m2, m0, m1, m4, 15
    movu         m4, [dstq]
    %2           m4, m4, m2
    movu     [dstq], m4
    add        srcq, 32
    add        dstq, 32
    sub        lenq, 8
.scalar_prep:
    add        lenq, 8
    jle .done
    movsxd   coeffq, coeffd
.scalar:
    movsxd     tmpq, dword [srcq]
    imul       tmpq, coeffq
    add        tmpq, (1 << 14)
    sar        tmpq, 15
    %3       [dstq], tmpd
    add        srcq, 4
    add        dstq, 4
    dec        lenq
    jg .scalar
.done:
    RET
%endmacro

DMIX_ADDSUB_AVX2 sub, vpsubd, sub
DMIX_ADDSUB_AVX2 add, vpaddd, add

; void ff_dmix_scale_avx2 / ff_dmix_scale_inv_avx2(int32_t *dst, int scale, ptrdiff_t len)
%macro DMIX_SCALE_AVX2 2 ; name, shift
INIT_YMM avx2
cglobal dmix_%1, 3, 4, 6, dst, scale, len, tmp
    vmovd       xm0, scaled
    vpbroadcastd m0, xm0
    mova         m1, [pq_rnd%2]

    sub        lenq, 16
    jl .tail8
.loop16:
    movu         m2, [dstq]
    movu         m3, [dstq + 32]
    MUL_SHIFT8   m2, m2, m0, m1, m4, %2
    MUL_SHIFT8   m3, m3, m0, m1, m5, %2
    movu     [dstq], m2
    movu [dstq + 32], m3
    add        dstq, 64
    sub        lenq, 16
    jge .loop16
.tail8:
    add        lenq, 8
    jl .scalar_prep
    movu         m2, [dstq]
    MUL_SHIFT8   m2, m2, m0, m1, m4, %2
    movu     [dstq], m2
    add        dstq, 32
    sub        lenq, 8
.scalar_prep:
    add        lenq, 8
    jle .done
    movsxd   scaleq, scaled
.scalar:
    movsxd     tmpq, dword [dstq]
    imul       tmpq, scaleq
    add        tmpq, (1 << (%2 - 1))
    sar        tmpq, %2
    mov      [dstq], tmpd
    add        dstq, 4
    dec        lenq
    jg .scalar
.done:
    RET
%endmacro

DMIX_SCALE_AVX2 scale,     15
DMIX_SCALE_AVX2 scale_inv, 16

; void ff_dmix_sub_xch_avx2(int32_t *dst1, int32_t *dst2, const int32_t *src, ptrdiff_t len)
INIT_YMM avx2
cglobal dmix_sub_xch, 4, 5, 8, dst1, dst2, src, len, tmp
    mova         m0, [pd_xch]
    mova         m1, [pq_rnd23]

    sub        lenq, 16
    jl .tail8
.loop16:
    movu         m2, [srcq]
    movu         m3, [srcq + 32]
    MUL_SHIFT8   m2, m2, m0, m1, m4, 23
    MUL_SHIFT8   m3, m3, m0, m1, m5, 23
    movu         m4, [dst1q]
    movu         m5, [dst1q + 32]
    movu         m6, [dst2q]
    movu         m7, [dst2q + 32]
    vpsubd       m4, m4, m2
    vpsubd       m5, m5, m3
    vpsubd       m6, m6, m2
    vpsubd       m7, m7, m3
    movu    [dst1q], m4
    movu [dst1q + 32], m5
    movu    [dst2q], m6
    movu [dst2q + 32], m7
    add        srcq, 64
    add       dst1q, 64
    add       dst2q, 64
    sub        lenq, 16
    jge .loop16
.tail8:
    add        lenq, 8
    jl .scalar_prep
    movu         m2, [srcq]
    MUL_SHIFT8   m2, m2, m0, m1, m4, 23
    movu         m4, [dst1q]
    movu         m6, [dst2q]
    vpsubd       m4, m4, m2
    vpsubd       m6, m6, m2
    movu    [dst1q], m4
    movu    [dst2q], m6
    add        srcq, 32
    add       dst1q, 32
    add       dst2q, 32
    sub        lenq, 8
.scalar_prep:
    add        lenq, 8
    jle .done
.scalar:
    movsxd     tmpq, dword [srcq]
    imul       tmpq, 5931520
    add        tmpq, (1 << 22)
    sar        tmpq, 23
    sub     [dst1q], tmpd
    sub     [dst2q], tmpd
    add        srcq, 4
    add       dst1q, 4
    add       dst2q, 4
    dec        lenq
    jg .scalar
.done:
    RET

; void ff_decode_hf_avx2(int32_t **dst, const int32_t *vq_index,
;                        const int8_t hf_vq[1024][32], int32_t scale_factors[32][2],
;                        ptrdiff_t sb_start, ptrdiff_t sb_end, ptrdiff_t ofs, ptrdiff_t len)
INIT_YMM avx2
cglobal decode_hf, 8, 14, 6, dst, vqi, hfvq, sc, sbs, sbe, ofs, len, drow, crow, cnt, sreg, tmp, tmp2
    cmp        sbsq, sbeq
    jge .done
    shl        ofsq, 2
    mova         m3, [pd_8]
    mova         m4, [pd_min23]
    mova         m5, [pd_max23]
.outer:
    mov       drowq, [dstq + sbsq * 8]
    add       drowq, ofsq
    movsxd    crowq, dword [vqiq + sbsq * 4]
    shl       crowq, 5
    add       crowq, hfvqq
    mov       sregd, [scq + sbsq * 8]
    vmovd       xm0, sregd
    vpbroadcastd m0, xm0

    mov        cntq, lenq
    sub        cntq, 16
    jl .tail8
.loop16:
    vpmovsxbd    m1, [crowq]
    vpmovsxbd    m2, [crowq + 8]
    vpmulld      m1, m1, m0
    vpmulld      m2, m2, m0
    vpaddd       m1, m1, m3
    vpaddd       m2, m2, m3
    vpsrad       m1, m1, 4
    vpsrad       m2, m2, 4
    vpmaxsd      m1, m1, m4
    vpmaxsd      m2, m2, m4
    vpminsd      m1, m1, m5
    vpminsd      m2, m2, m5
    movu    [drowq], m1
    movu [drowq + 32], m2
    add       crowq, 16
    add       drowq, 64
    sub        cntq, 16
    jge .loop16
.tail8:
    add        cntq, 8
    jl .scalar_prep
    vpmovsxbd    m1, [crowq]
    vpmulld      m1, m1, m0
    vpaddd       m1, m1, m3
    vpsrad       m1, m1, 4
    vpmaxsd      m1, m1, m4
    vpminsd      m1, m1, m5
    movu    [drowq], m1
    add       crowq, 8
    add       drowq, 32
    sub        cntq, 8
.scalar_prep:
    add        cntq, 8
    jle .next_sb
.scalar:
    movsx      tmpd, byte [crowq]
    imul       tmpd, sregd
    add        tmpd, 8
    sar        tmpd, 4
    cmp        tmpd, 0x7fffff
    mov       tmp2d, 0x7fffff
    cmovg      tmpd, tmp2d
    cmp        tmpd, -0x800000
    mov       tmp2d, -0x800000
    cmovl      tmpd, tmp2d
    mov     [drowq], tmpd
    inc       crowq
    add       drowq, 4
    dec        cntq
    jg .scalar
.next_sb:
    inc        sbsq
    cmp        sbsq, sbeq
    jl .outer
.done:
    RET

; void ff_decode_joint_avx2(int32_t **dst, int32_t **src, const int32_t *scale_factors,
;                           ptrdiff_t sb_start, ptrdiff_t sb_end, ptrdiff_t ofs, ptrdiff_t len)
INIT_YMM avx2
cglobal decode_joint, 7, 13, 8, dst, src, sc, sbs, sbe, ofs, len, drow, srow, cnt, sreg, tmp, tmp2
    cmp        sbsq, sbeq
    jge .done
    shl        ofsq, 2
    mova         m5, [pq_rnd17]
    mova         m6, [pd_min23]
    mova         m7, [pd_max23]
.outer:
    mov       drowq, [dstq + sbsq * 8]
    mov       srowq, [srcq + sbsq * 8]
    add       drowq, ofsq
    add       srowq, ofsq
    movsxd    sregq, dword [scq + sbsq * 4]
    vmovd       xm0, sregd
    vpbroadcastd m0, xm0

    mov        cntq, lenq
    sub        cntq, 16
    jl .tail8
.loop16:
    movu         m1, [srowq]
    movu         m2, [srowq + 32]
    MUL_SHIFT8   m1, m1, m0, m5, m3, 17
    MUL_SHIFT8   m2, m2, m0, m5, m4, 17
    vpmaxsd      m1, m1, m6
    vpmaxsd      m2, m2, m6
    vpminsd      m1, m1, m7
    vpminsd      m2, m2, m7
    movu    [drowq], m1
    movu [drowq + 32], m2
    add       srowq, 64
    add       drowq, 64
    sub        cntq, 16
    jge .loop16
.tail8:
    add        cntq, 8
    jl .scalar_prep
    movu         m1, [srowq]
    MUL_SHIFT8   m1, m1, m0, m5, m3, 17
    vpmaxsd      m1, m1, m6
    vpminsd      m1, m1, m7
    movu    [drowq], m1
    add       srowq, 32
    add       drowq, 32
    sub        cntq, 8
.scalar_prep:
    add        cntq, 8
    jle .next_sb
.scalar:
    movsxd     tmpq, dword [srowq]
    imul       tmpq, sregq
    add        tmpq, (1 << 16)
    sar        tmpq, 17
    cmp        tmpd, 0x7fffff
    mov       tmp2d, 0x7fffff
    cmovg      tmpd, tmp2d
    cmp        tmpd, -0x800000
    mov       tmp2d, -0x800000
    cmovl      tmpd, tmp2d
    mov     [drowq], tmpd
    add       srowq, 4
    add       drowq, 4
    dec        cntq
    jg .scalar
.next_sb:
    inc        sbsq
    cmp        sbsq, sbeq
    jl .outer
.done:
    RET

; void ff_assemble_freq_bands_avx2(int32_t *dst, int32_t *src0, int32_t *src1,
;                                  const int32_t *coeff, ptrdiff_t len)
%macro SUB_MUL8 6 ; dst, src, coeff, rnd, tmp1, shift (clobbers m11)
    MUL_SHIFT8  m11, %2, %3, %4, %5, %6
    vpsubd       %1, %1, m11
%endmacro

INIT_YMM avx2
cglobal assemble_freq_bands, 5, 12, 12, dst, src0, src1, coeff, len, p0, p1, cnt, idx, ca, cb, tmp
    ; Pass 0: fused 4x filter0 (shift 22)
    vpbroadcastd m0, [coeffq +  0]
    vpbroadcastd m1, [coeffq +  4]
    vpbroadcastd m2, [coeffq +  8]
    vpbroadcastd m3, [coeffq + 12]
    mova         m4, [pq_rnd22]

    mov         p0q, src0q
    mov         p1q, src1q
    mov        cntq, lenq
    sub        cntq, 8
    jl .p0_scalar_prep
.p0_loop:
    movu         m5, [p0q]
    movu         m6, [p1q]
    SUB_MUL8     m5, m6, m0, m4, m7, 22
    SUB_MUL8     m6, m5, m1, m4, m7, 22
    SUB_MUL8     m5, m6, m2, m4, m7, 22
    SUB_MUL8     m6, m5, m3, m4, m7, 22
    movu      [p0q], m5
    movu      [p1q], m6
    add         p0q, 32
    add         p1q, 32
    sub        cntq, 8
    jge .p0_loop
.p0_scalar_prep:
    add        cntq, 8
    jle .p1_start
.p0_scalar:
    mov         cad, [p0q]
    mov         cbd, [p1q]
    movsxd     idxq, cbd
    movsxd     tmpq, dword [coeffq + 0]
    imul       idxq, tmpq
    add        idxq, (1 << 21)
    sar        idxq, 22
    sub         cad, idxd
    movsxd     idxq, cad
    movsxd     tmpq, dword [coeffq + 4]
    imul       idxq, tmpq
    add        idxq, (1 << 21)
    sar        idxq, 22
    sub         cbd, idxd
    movsxd     idxq, cbd
    movsxd     tmpq, dword [coeffq + 8]
    imul       idxq, tmpq
    add        idxq, (1 << 21)
    sar        idxq, 22
    sub         cad, idxd
    movsxd     idxq, cad
    movsxd     tmpq, dword [coeffq + 12]
    imul       idxq, tmpq
    add        idxq, (1 << 21)
    sar        idxq, 22
    sub         cbd, idxd
    mov       [p0q], cad
    mov       [p1q], cbd
    add         p0q, 4
    add         p1q, 4
    dec        cntq
    jg .p0_scalar

.p1_start:
    ; Pass 1: 8 iterations of fused 3x filter1 (shift 23), src0--
    mova         m4, [pq_rnd23]
    xor        idxq, idxq
.p1_outer:
    movsxd      caq, dword [coeffq + idxq * 4 +  4 * 4]
    movsxd      cbq, dword [coeffq + idxq * 4 + 12 * 4]
    vmovd       xm0, cad
    vmovd       xm1, cbd
    vpbroadcastd m0, xm0
    vpbroadcastd m1, xm1

    mov         p0q, src0q
    mov         p1q, src1q
    mov        cntq, lenq
    sub        cntq, 16
    jl .p1_tail8
.p1_loop16:
    movu         m5, [p0q]
    movu         m6, [p0q + 32]
    movu         m7, [p1q]
    movu         m8, [p1q + 32]
    SUB_MUL8     m5, m7, m0, m4, m9,  23
    SUB_MUL8     m6, m8, m0, m4, m10, 23
    SUB_MUL8     m7, m5, m1, m4, m9,  23
    SUB_MUL8     m8, m6, m1, m4, m10, 23
    SUB_MUL8     m5, m7, m0, m4, m9,  23
    SUB_MUL8     m6, m8, m0, m4, m10, 23
    movu      [p0q], m5
    movu [p0q + 32], m6
    movu      [p1q], m7
    movu [p1q + 32], m8
    add         p0q, 64
    add         p1q, 64
    sub        cntq, 16
    jge .p1_loop16
.p1_tail8:
    add        cntq, 8
    jl .p1_scalar_prep
    movu         m5, [p0q]
    movu         m7, [p1q]
    SUB_MUL8     m5, m7, m0, m4, m9, 23
    SUB_MUL8     m7, m5, m1, m4, m9, 23
    SUB_MUL8     m5, m7, m0, m4, m9, 23
    movu      [p0q], m5
    movu      [p1q], m7
    add         p0q, 32
    add         p1q, 32
    sub        cntq, 8
.p1_scalar_prep:
    add        cntq, 8
    jle .p1_next
.p1_scalar:
    movsxd     tmpq, dword [p1q]
    imul       tmpq, caq
    add        tmpq, (1 << 22)
    sar        tmpq, 23
    sub       [p0q], tmpd
    movsxd     tmpq, dword [p0q]
    imul       tmpq, cbq
    add        tmpq, (1 << 22)
    sar        tmpq, 23
    sub       [p1q], tmpd
    movsxd     tmpq, dword [p1q]
    imul       tmpq, caq
    add        tmpq, (1 << 22)
    sar        tmpq, 23
    sub       [p0q], tmpd
    add         p0q, 4
    add         p1q, 4
    dec        cntq
    jg .p1_scalar
.p1_next:
    sub       src0q, 4
    inc        idxq
    cmp        idxq, 8
    jl .p1_outer

    ; Pass 2: interleave src1 and ++src0 into dst
    add       src0q, 4
    mov        cntq, lenq
    sub        cntq, 8
    jl .p2_scalar_prep
.p2_loop:
    movu         m0, [src1q]
    movu         m1, [src0q]
    vpunpckldq   m2, m0, m1
    vpunpckhdq   m3, m0, m1
    vperm2i128   m4, m2, m3, 0x20
    vperm2i128   m5, m2, m3, 0x31
    movu     [dstq], m4
    movu [dstq + 32], m5
    add       src1q, 32
    add       src0q, 32
    add        dstq, 64
    sub        cntq, 8
    jge .p2_loop
.p2_scalar_prep:
    add        cntq, 8
    jle .done
.p2_scalar:
    mov         cad, [src1q]
    mov         cbd, [src0q]
    mov      [dstq], cad
    mov  [dstq + 4], cbd
    add       src1q, 4
    add       src0q, 4
    add        dstq, 8
    dec        cntq
    jg .p2_scalar
.done:
    RET

%endif ; ARCH_X86_64 && HAVE_AVX2_EXTERNAL
