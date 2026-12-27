;******************************************************************************
;* SIMD optimized MPEG-4 Parametric Stereo decoding functions
;*
;* Copyright (C) 2015 James Almer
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

SECTION_RODATA 32

ps_p1m1p1m1: dd 0, 0x80000000, 0, 0x80000000
             dd 0, 0x80000000, 0, 0x80000000

SECTION .text

;*************************************************************************
;void ff_ps_add_squares_<opt>(float *dst, const float (*src)[2], int n);
;*************************************************************************
%macro PS_ADD_SQUARES 1
cglobal ps_add_squares, 3, 3, %1, dst, src, n
    shl    nd, 3
    add  srcq, nq
    neg    nq

align 16
.loop:
    movaps m0, [srcq+nq]
    movaps m1, [srcq+nq+mmsize]
    mulps  m0, m0
    mulps  m1, m1
    HADDPS m0, m1, m2
    addps  m0, [dstq]
    movaps [dstq], m0
    add  dstq, mmsize
    add    nq, mmsize*2
    jl .loop
    RET
%endmacro

INIT_XMM sse
PS_ADD_SQUARES 2
INIT_XMM sse3
PS_ADD_SQUARES 3

;*******************************************************************
;void ff_ps_mul_pair_single_sse(float (*dst)[2], float (*src0)[2],
;                                   float *src1, int n);
;*******************************************************************
INIT_XMM sse
cglobal ps_mul_pair_single, 4, 4, 4, dst, src1, src2, n
    shl      nd, 3
    add   src1q, nq
    add    dstq, nq
    neg      nq

align 16
.loop:
    movu     m0, [src1q+nq]
    movu     m1, [src1q+nq+mmsize]
    mova     m2, [src2q]
    mova     m3, m2
    unpcklps m2, m2
    unpckhps m3, m3
    mulps    m0, m2
    mulps    m1, m3
    mova [dstq+nq], m0
    mova [dstq+nq+mmsize], m1
    add   src2q, mmsize
    add      nq, mmsize*2
    jl .loop
    RET

;***********************************************************************
;void ff_ps_stereo_interpolate_sse3(float (*l)[2], float (*r)[2],
;                                   float h[2][4], float h_step[2][4],
;                                   int len);
;***********************************************************************
INIT_XMM sse3
cglobal ps_stereo_interpolate, 5, 5, 6, l, r, h, h_step, n
    movaps   m0, [hq]
    movaps   m1, [h_stepq]
    unpcklps m4, m0, m0
    unpckhps m0, m0
    unpcklps m5, m1, m1
    unpckhps m1, m1
    shl      nd, 3
    add      lq, nq
    add      rq, nq
    neg      nq

align 16
.loop:
    addps    m4, m5
    addps    m0, m1
    movddup  m2, [lq+nq]
    movddup  m3, [rq+nq]
    mulps    m2, m4
    mulps    m3, m0
    addps    m2, m3
    movsd  [lq+nq], m2
    movhps [rq+nq], m2
    add      nq, 8
    jl .loop
    RET

;***************************************************************************
;void ps_stereo_interpolate_ipdopd_sse3(float (*l)[2], float (*r)[2],
;                                       float h[2][4], float h_step[2][4],
;                                       int len);
;***************************************************************************
INIT_XMM sse3
cglobal ps_stereo_interpolate_ipdopd, 5, 5, 10, l, r, h, h_step, n
    movaps   m0, [hq]
    movaps   m1, [hq+mmsize]
%if ARCH_X86_64
    movaps   m8, [h_stepq]
    movaps   m9, [h_stepq+mmsize]
    %define  H_STEP0 m8
    %define  H_STEP1 m9
%else
    %define  H_STEP0 [h_stepq]
    %define  H_STEP1 [h_stepq+mmsize]
%endif
    shl      nd, 3
    add      lq, nq
    add      rq, nq
    neg      nq

align 16
.loop:
    addps    m0, H_STEP0
    addps    m1, H_STEP1
    movddup  m2, [lq+nq]
    movddup  m3, [rq+nq]
    shufps   m4, m2, m2, q2301
    shufps   m5, m3, m3, q2301
    unpcklps m6, m0, m0
    unpckhps m7, m0, m0
    mulps    m2, m6
    mulps    m3, m7
    unpcklps m6, m1, m1
    unpckhps m7, m1, m1
    mulps    m4, m6
    mulps    m5, m7
    addps    m2, m3
    addsubps m2, m4
    addsubps m2, m5
    movsd  [lq+nq], m2
    movhps [rq+nq], m2
    add      nq, 8
    jl .loop
    RET

;**********************************************************
;void ps_hybrid_analysis_ileave_sse(float out[2][38][64],
;                                   float (*in)[32][2],
;                                   int i, int len)
;**********************************************************
INIT_XMM sse
cglobal ps_hybrid_analysis_ileave, 3, 7, 5, out, in, i, len, in0, in1, tmp
    movsxdifnidn        iq, id
    mov               lend, 32 << 3
    lea                inq, [inq+iq*4]
    mov               tmpd, id
    shl               tmpd, 8
    add               outq, tmpq
    mov               tmpd, 64
    sub               tmpd, id
    mov                 id, tmpd

    test                id, 1
    jne .loop4
    test                id, 2
    jne .loop8

align 16
.loop16:
    mov               in0q, inq
    mov               in1q, 38*64*4
    add               in1q, in0q
    mov               tmpd, lend

.inner_loop16:
    movaps              m0, [in0q]
    movaps              m1, [in1q]
    movaps              m2, [in0q+lenq]
    movaps              m3, [in1q+lenq]
    TRANSPOSE4x4PS 0, 1, 2, 3, 4
    movaps          [outq], m0
    movaps     [outq+lenq], m1
    movaps   [outq+lenq*2], m2
    movaps [outq+3*32*2*4], m3
    lea               in0q, [in0q+lenq*2]
    lea               in1q, [in1q+lenq*2]
    add               outq, mmsize
    sub               tmpd, mmsize
    jg .inner_loop16
    add                inq, 16
    add               outq, 3*32*2*4
    sub                 id, 4
    jg .loop16
    RET

align 16
.loop8:
    mov               in0q, inq
    mov               in1q, 38*64*4
    add               in1q, in0q
    mov               tmpd, lend

.inner_loop8:
    movlps              m0, [in0q]
    movlps              m1, [in1q]
    movhps              m0, [in0q+lenq]
    movhps              m1, [in1q+lenq]
    SBUTTERFLYPS 0, 1, 2
    SBUTTERFLYPD 0, 1, 2
    movaps          [outq], m0
    movaps     [outq+lenq], m1
    lea               in0q, [in0q+lenq*2]
    lea               in1q, [in1q+lenq*2]
    add               outq, mmsize
    sub               tmpd, mmsize
    jg .inner_loop8
    add                inq, 8
    add               outq, lenq
    sub                 id, 2
    jg .loop16
    RET

align 16
.loop4:
    mov               in0q, inq
    mov               in1q, 38*64*4
    add               in1q, in0q
    mov               tmpd, lend

.inner_loop4:
    movss               m0, [in0q]
    movss               m1, [in1q]
    movss               m2, [in0q+lenq]
    movss               m3, [in1q+lenq]
    movlhps             m0, m1
    movlhps             m2, m3
    shufps              m0, m2, q2020
    movaps          [outq], m0
    lea               in0q, [in0q+lenq*2]
    lea               in1q, [in1q+lenq*2]
    add               outq, mmsize
    sub               tmpd, mmsize
    jg .inner_loop4
    add                inq, 4
    sub                 id, 1
    test                id, 2
    jne .loop8
    cmp                 id, 4
    jge .loop16
    RET

;***********************************************************
;void ps_hybrid_synthesis_deint_sse4(float out[2][38][64],
;                                    float (*in)[32][2],
;                                    int i, int len)
;***********************************************************
%macro HYBRID_SYNTHESIS_DEINT 0
cglobal ps_hybrid_synthesis_deint, 3, 7, 5, out, in, i, len, out0, out1, tmp
%if cpuflag(sse4)
%define MOVH movsd
%else
%define MOVH movlps
%endif
    movsxdifnidn        iq, id
    mov               lend, 32 << 3
    lea               outq, [outq+iq*4]
    mov               tmpd, id
    shl               tmpd, 8
    add                inq, tmpq
    mov               tmpd, 64
    sub               tmpd, id
    mov                 id, tmpd

    test                id, 1
    jne .loop4
    test                id, 2
    jne .loop8

align 16
.loop16:
    mov              out0q, outq
    mov              out1q, 38*64*4
    add              out1q, out0q
    mov               tmpd, lend

.inner_loop16:
    movaps              m0, [inq]
    movaps              m1, [inq+lenq]
    movaps              m2, [inq+lenq*2]
    movaps              m3, [inq+3*32*2*4]
    TRANSPOSE4x4PS 0, 1, 2, 3, 4
    movaps         [out0q], m0
    movaps         [out1q], m1
    movaps    [out0q+lenq], m2
    movaps    [out1q+lenq], m3
    lea              out0q, [out0q+lenq*2]
    lea              out1q, [out1q+lenq*2]
    add                inq, mmsize
    sub               tmpd, mmsize
    jg .inner_loop16
    add               outq, 16
    add                inq, 3*32*2*4
    sub                 id, 4
    jg .loop16
    RET

align 16
.loop8:
    mov              out0q, outq
    mov              out1q, 38*64*4
    add              out1q, out0q
    mov               tmpd, lend

.inner_loop8:
    movaps              m0, [inq]
    movaps              m1, [inq+lenq]
    SBUTTERFLYPS 0, 1, 2
    SBUTTERFLYPD 0, 1, 2
    MOVH           [out0q], m0
    MOVH           [out1q], m1
    movhps    [out0q+lenq], m0
    movhps    [out1q+lenq], m1
    lea              out0q, [out0q+lenq*2]
    lea              out1q, [out1q+lenq*2]
    add                inq, mmsize
    sub               tmpd, mmsize
    jg .inner_loop8
    add               outq, 8
    add                inq, lenq
    sub                 id, 2
    jg .loop16
    RET

align 16
.loop4:
    mov              out0q, outq
    mov              out1q, 38*64*4
    add              out1q, out0q
    mov               tmpd, lend

.inner_loop4:
    movaps              m0, [inq]
    movss          [out0q], m0
%if cpuflag(sse4)
    extractps      [out1q], m0, 1
    extractps [out0q+lenq], m0, 2
    extractps [out1q+lenq], m0, 3
%else
    movhlps             m1, m0
    movss     [out0q+lenq], m1
    shufps              m0, m0, 0xb1
    movss          [out1q], m0
    movhlps             m1, m0
    movss     [out1q+lenq], m1
%endif
    lea              out0q, [out0q+lenq*2]
    lea              out1q, [out1q+lenq*2]
    add                inq, mmsize
    sub               tmpd, mmsize
    jg .inner_loop4
    add               outq, 4
    sub                 id, 1
    test                id, 2
    jne .loop8
    cmp                 id, 4
    jge .loop16
    RET
%endmacro

INIT_XMM sse
HYBRID_SYNTHESIS_DEINT
INIT_XMM sse4
HYBRID_SYNTHESIS_DEINT

;*******************************************************************
;void ff_ps_hybrid_analysis_<opt>(float (*out)[2], float (*in)[2],
;                                 const float (*filter)[8][2],
;                                 ptrdiff_t stride, int n);
;*******************************************************************
%macro PS_HYBRID_ANALYSIS_IN 1
    movu     m0, [inq+mmsize*%1]
    movu     m1, [inq+mmsize*(5-%1)+8]
    shufps   m3, m0, m0, q2301
    shufps   m4, m1, m1, q0123
    shufps   m1, m1, q1032
%if cpuflag(sse3)
    addsubps m3, m4
    addsubps m0, m1
%else
    xorps    m4, m7
    xorps    m1, m7
    subps    m3, m4
    subps    m0, m1
%endif
    mova  [rsp+mmsize*%1*2], m3
    mova  [rsp+mmsize+mmsize*%1*2], m0
%endmacro

%macro PS_HYBRID_ANALYSIS_LOOP 3
    mova     m2, [filterq+nq+mmsize*%3]
    shufps   m2, m2, q2301
%if cpuflag(fma3)
%if %3
    fmaddps  m3, m2, [rsp+mmsize*%3*2], m3
    fmaddps  m0, m2, [rsp+mmsize+mmsize*%3*2], m0
%else
    mulps    m3, m2, [rsp]
    mulps    m0, m2, [rsp+mmsize]
%endif
%else ; cpuflag(sse)
    mova     %2, [rsp+mmsize*%3*2]
    mova     %1, [rsp+mmsize+mmsize*%3*2]
    mulps    %2, m2
    mulps    %1, m2
%if %3
    addps    m3, %2
    addps    m0, %1
%endif
%endif
%endmacro

%macro PS_HYBRID_ANALYSIS 0
cglobal ps_hybrid_analysis, 5, 5, 5 + notcpuflag(fma3) * 3, 24 * 4, out, in, filter, stride, n
%if cpuflag(sse3)
%define MOVH movsd
%else
%define MOVH movlps
    mova m7, [ps_p1m1p1m1]
%endif
    shl strideq, 3
    shl nd, 6
    add filterq, nq
    neg nq
    PS_HYBRID_ANALYSIS_IN 0
    PS_HYBRID_ANALYSIS_IN 1
    PS_HYBRID_ANALYSIS_IN 2

align 16
.loop:
    PS_HYBRID_ANALYSIS_LOOP m0, m3, 0
    PS_HYBRID_ANALYSIS_LOOP m5, m6, 1
    PS_HYBRID_ANALYSIS_LOOP m5, m6, 2

    shufps   m1, m3, m3, q2301
    shufps   m2, m0, m0, q2301
    subps    m1, m3
    addps    m2, m0
    unpcklps m3, m1, m2
    unpckhps m1, m2
    addps    m1, m3
    movu     m2, [inq+6*8] ; faster than movlps and no risk of overread
    movss    m3, [filterq+nq+8*6]
    SPLATD   m3
%if cpuflag(fma3)
    fmaddps  m1, m2, m3, m1
%else
    mulps    m2, m3
    addps    m1, m2
%endif
    MOVH [outq], m1
    add    outq, strideq
    add      nq, 64
    jl .loop
    RET
%endmacro

INIT_XMM sse
PS_HYBRID_ANALYSIS
INIT_XMM fma3
PS_HYBRID_ANALYSIS

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL

;*************************************************************************
; void ff_ps_add_squares_avx2(float *dst, const float (*src)[2], int n);
;*************************************************************************
INIT_YMM avx2
cglobal ps_add_squares, 3, 3, 3, dst, src, n
    sub        nd, 8
    jl .tail4
align 16
.loop8:
    movu       m0, [srcq]
    movu       m1, [srcq + 32]
    vmulps     m0, m0, m0
    vmulps     m1, m1, m1
    vhaddps    m0, m0, m1
    vpermq     m0, m0, 0xD8
    vaddps     m0, m0, [dstq]
    movu   [dstq], m0
    add      srcq, 64
    add      dstq, 32
    sub        nd, 8
    jge .loop8
.tail4:
    add        nd, 8
    jle .done
    movu      xm0, [srcq]
    movu      xm1, [srcq + 16]
    vmulps    xm0, xm0, xm0
    vmulps    xm1, xm1, xm1
    vhaddps   xm0, xm0, xm1
    vaddps    xm0, xm0, [dstq]
    movu   [dstq], xm0
.done:
    RET

;*************************************************************************
; void ff_ps_mul_pair_single_avx2(float (*dst)[2], float (*src0)[2],
;                                 float *src1, int n);
;*************************************************************************
INIT_YMM avx2
cglobal ps_mul_pair_single, 4, 4, 7, dst, src0, src1, n
    sub        nd, 8
    jl .tail4
align 16
.loop8:
    movu       m2, [src1q]
    vunpcklps  m3, m2, m2
    vunpckhps  m4, m2, m2
    vperm2f128 m5, m3, m4, 0x20
    vperm2f128 m6, m3, m4, 0x31
    vmulps     m0, m5, [src0q]
    vmulps     m1, m6, [src0q + 32]
    movu   [dstq], m0
    movu [dstq + 32], m1
    add     src1q, 32
    add     src0q, 64
    add      dstq, 64
    sub        nd, 8
    jge .loop8
.tail4:
    add        nd, 8
    jle .done
    movu      xm2, [src1q]
    vunpcklps xm3, xm2, xm2
    vunpckhps xm4, xm2, xm2
    vmulps    xm0, xm3, [src0q]
    vmulps    xm1, xm4, [src0q + 16]
    movu   [dstq], xm0
    movu [dstq + 16], xm1
.done:
    RET

%endif ; ARCH_X86_64 && HAVE_AVX2_EXTERNAL

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL && HAVE_FMA3_EXTERNAL

;*************************************************************************
; void ff_ps_hybrid_analysis_avx2(float (*out)[2], float (*in)[2],
;                                 const float (*filter)[8][2],
;                                 ptrdiff_t stride, int n);
;*************************************************************************
INIT_YMM avx2
cglobal ps_hybrid_analysis, 5, 5, 13, out, in, filter, stride, n
    shl   strideq, 3
    shl        nd, 6
    add   filterq, nq
    neg        nq

    ; Precompute j = 0..3 into m8 ([inre0, -inre1]) and m9 ([inim0, +inim1])
    movu       m0, [inq]                ; in[0..3]
    movu       m1, [inq + 9 * 8]        ; in[9..12]
    vpermq     m1, m1, 0x1B             ; in[12, 11, 10, 9]
    vaddps     m2, m0, m1               ; [inre0, inim0]
    vsubps     m3, m0, m1               ; [inim1, inre1]
    vblendps   m8, m2, m3, 0xAA         ; [inre0, +inre1]
    vxorps     m8, m8, [ps_p1m1p1m1]    ; [inre0, -inre1]
    vshufps    m2, m2, m2, 0xB1         ; [inim0, inre0]
    vshufps    m3, m3, m3, 0xB1         ; [inre1, inim1]
    vblendps   m9, m2, m3, 0xAA         ; [inim0, +inim1]

    ; Precompute j = 4..5 into xm10 ([inre0, -inre1]) and xm11 ([inim0, +inim1])
    movu      xm0, [inq + 4 * 8]        ; in[4..5]
    movu      xm1, [inq + 7 * 8]        ; in[7..8]
    vpshufd   xm1, xm1, 0x4E            ; in[8, 7]
    vaddps    xm2, xm0, xm1             ; [inre0, inim0]
    vsubps    xm3, xm0, xm1             ; [inim1, inre1]
    vblendps xm10, xm2, xm3, 0xAA
    vxorps   xm10, xm10, [ps_p1m1p1m1]  ; [inre0, -inre1]
    vshufps   xm2, xm2, xm2, 0xB1
    vshufps   xm3, xm3, xm3, 0xB1
    vblendps xm11, xm2, xm3, 0xAA       ; [inim0, +inim1]

    vmovsd   xm12, [inq + 6 * 8]        ; [in[6][0], in[6][1], 0, 0]

align 16
.loop:
    movu       m0, [filterq + nq]       ; filter[i][0..3]
    movu      xm1, [filterq + nq + 32]  ; filter[i][4..5]
    vmulps     m2, m0, m8
    vmulps     m3, m0, m9
    vextractf128 xm4, m2, 1
    vextractf128 xm5, m3, 1
    vaddps    xm2, xm2, xm4
    vaddps    xm3, xm3, xm5
    vfmadd231ps xm2, xm1, xm10
    vfmadd231ps xm3, xm1, xm11
    vhaddps   xm2, xm2, xm3
    vhaddps   xm2, xm2, xm2             ; [sum_re, sum_im, ...]
    vbroadcastss xm4, [filterq + nq + 48]
    vfmadd231ps xm2, xm4, xm12
    vmovsd [outq], xm2

    add      outq, strideq
    add        nq, 64
    jl .loop
    RET

%endif ; ARCH_X86_64 && HAVE_AVX2_EXTERNAL && HAVE_FMA3_EXTERNAL

%if ARCH_X86_64 && HAVE_FMA3_EXTERNAL

;*************************************************************************
; void ff_ps_stereo_interpolate_fma3(float (*l)[2], float (*r)[2],
;                                    float h[2][4], float h_step[2][4],
;                                    int len);
;*************************************************************************
INIT_YMM fma3
cglobal ps_stereo_interpolate, 5, 5, 14, l, r, h, h_step, n
    vmovups  xm12, [hq]                 ; h0, h1, h2, h3
    vmovups  xm13, [h_stepq]            ; hs0, hs1, hs2, hs3
    vaddps    xm8, xm12, xm13           ; h + 1*hs
    vaddps    xm9, xm8,  xm13           ; h + 2*hs
    vaddps   xm10, xm9,  xm13           ; h + 3*hs
    vaddps   xm11, xm10, xm13           ; h + 4*hs

    vunpcklps xm4, xm8,  xm9            ; h0_1, h0_2, h1_1, h1_2
    vunpckhps xm5, xm8,  xm9            ; h2_1, h2_2, h3_1, h3_2
    vunpcklps xm6, xm10, xm11           ; h0_3, h0_4, h1_3, h1_4
    vunpckhps xm7, xm10, xm11           ; h2_3, h2_4, h3_3, h3_4
    vinsertf128 m4, ym4, xm6, 1
    vinsertf128 m5, ym5, xm7, 1
    vunpcklps  m0, m4, m4               ; h0: [1,1,2,2 | 3,3,4,4]
    vunpckhps  m1, m4, m4               ; h1
    vunpcklps  m2, m5, m5               ; h2
    vunpckhps  m3, m5, m5               ; h3

    vbroadcastss m4, [h_stepq +  0]
    vbroadcastss m5, [h_stepq +  4]
    vbroadcastss m6, [h_stepq +  8]
    vbroadcastss m7, [h_stepq + 12]
    vaddps     m4, m4, m4
    vaddps     m5, m5, m5
    vaddps     m6, m6, m6
    vaddps     m7, m7, m7
    vaddps     m4, m4, m4               ; 4*hs0
    vaddps     m5, m5, m5               ; 4*hs1
    vaddps     m6, m6, m6               ; 4*hs2
    vaddps     m7, m7, m7               ; 4*hs3

    sub        nd, 4
    jl .tail
align 16
.loop4:
    movu       m8, [lq]
    movu       m9, [rq]
    vmulps    m10, m8, m0
    vmulps    m11, m8, m1
    vfmadd231ps m10, m9, m2
    vfmadd231ps m11, m9, m3
    movu     [lq], m10
    movu     [rq], m11
    vaddps     m0, m0, m4
    vaddps     m1, m1, m5
    vaddps     m2, m2, m6
    vaddps     m3, m3, m7
    add        lq, 32
    add        rq, 32
    sub        nd, 4
    jge .loop4

.tail:
    add        nd, 4
    jle .done
    ; xm0=[h0,h0,..], xm1=[h1,h1,..], xm2=[h2,h2,..], xm3=[h3,h3,..] (already at next step)
    vmovlhps  xm0, xm0, xm1             ; h0, h0, h1, h1
    vmovlhps  xm2, xm2, xm3             ; h2, h2, h3, h3
    vunpcklps xm4, xm13, xm13           ; hs0, hs0, hs1, hs1
    vunpckhps xm5, xm13, xm13           ; hs2, hs2, hs3, hs3
.tail_loop:
    vmovddup  xm8, [lq]
    vmovddup  xm9, [rq]
    vmulps    xm8, xm8, xm0
    vfmadd231ps xm8, xm9, xm2
    vmovsd   [lq], xm8
    vmovhps  [rq], xm8
    vaddps    xm0, xm0, xm4
    vaddps    xm2, xm2, xm5
    add        lq, 8
    add        rq, 8
    dec        nd
    jg .tail_loop
.done:
    RET

;*************************************************************************
; void ff_ps_stereo_interpolate_ipdopd_fma3(float (*l)[2], float (*r)[2],
;                                           float h[2][4], float h_step[2][4],
;                                           int len);
;*************************************************************************
INIT_YMM fma3
cglobal ps_stereo_interpolate_ipdopd, 5, 5, 14, 8 * 32, l, r, h, h_step, n
    ; Pack h[0][0..3] -> m0..m3
    vmovups  xm12, [hq]
    vmovups  xm13, [h_stepq]
    vaddps    xm8, xm12, xm13
    vaddps    xm9, xm8,  xm13
    vaddps   xm10, xm9,  xm13
    vaddps   xm11, xm10, xm13
    vunpcklps xm4, xm8,  xm9
    vunpckhps xm5, xm8,  xm9
    vunpcklps xm6, xm10, xm11
    vunpckhps xm7, xm10, xm11
    vinsertf128 m4, ym4, xm6, 1
    vinsertf128 m5, ym5, xm7, 1
    vunpcklps  m0, m4, m4               ; h00
    vunpckhps  m1, m4, m4               ; h01
    vunpcklps  m2, m5, m5               ; h02
    vunpckhps  m3, m5, m5               ; h03

    ; Store 4*hs[0][0..3] to [rsp + 0..96]
    vbroadcastss m8,  [h_stepq +  0]
    vbroadcastss m9,  [h_stepq +  4]
    vbroadcastss m10, [h_stepq +  8]
    vbroadcastss m11, [h_stepq + 12]
    vaddps     m8,  m8,  m8
    vaddps     m9,  m9,  m9
    vaddps     m10, m10, m10
    vaddps     m11, m11, m11
    vaddps     m8,  m8,  m8
    vaddps     m9,  m9,  m9
    vaddps     m10, m10, m10
    vaddps     m11, m11, m11
    mova  [rsp +   0], m8
    mova  [rsp +  32], m9
    mova  [rsp +  64], m10
    mova  [rsp +  96], m11

    ; Pack h[1][0..3] -> m4..m7
    vmovups  xm12, [hq + 16]
    vmovups  xm13, [h_stepq + 16]
    vaddps    xm8, xm12, xm13
    vaddps    xm9, xm8,  xm13
    vaddps   xm10, xm9,  xm13
    vaddps   xm11, xm10, xm13
    vunpcklps xm4, xm8,  xm9
    vunpckhps xm5, xm8,  xm9
    vunpcklps xm6, xm10, xm11
    vunpckhps xm7, xm10, xm11
    vinsertf128 m4, ym4, xm6, 1
    vinsertf128 m5, ym5, xm7, 1
    vunpckhps  m7, m5, m5               ; h13
    vunpcklps  m6, m5, m5               ; h12
    vunpckhps  m5, m4, m4               ; h11
    vunpcklps  m4, m4, m4               ; h10

    ; Store 4*hs[1][0..3] to [rsp + 128..224]
    vbroadcastss m8,  [h_stepq + 16]
    vbroadcastss m9,  [h_stepq + 20]
    vbroadcastss m10, [h_stepq + 24]
    vbroadcastss m11, [h_stepq + 28]
    vaddps     m8,  m8,  m8
    vaddps     m9,  m9,  m9
    vaddps     m10, m10, m10
    vaddps     m11, m11, m11
    vaddps     m8,  m8,  m8
    vaddps     m9,  m9,  m9
    vaddps     m10, m10, m10
    vaddps     m11, m11, m11
    mova  [rsp + 128], m8
    mova  [rsp + 160], m9
    mova  [rsp + 192], m10
    mova  [rsp + 224], m11

    sub        nd, 4
    jl .tail
align 16
.loop4:
    movu       m8, [lq]
    movu       m9, [rq]
    vshufps   m10, m8, m8, 0xB1         ; l_swap
    vshufps   m11, m9, m9, 0xB1         ; r_swap

    vmulps    m12, m4, m10              ; h10 * l_swap
    vmulps    m13, m5, m10              ; h11 * l_swap
    vfmadd231ps m12, m6, m11            ; + h12 * r_swap
    vfmadd231ps m13, m7, m11            ; + h13 * r_swap
    vfmaddsub231ps m12, m0, m8          ; h00*l -/+ (h10*l_sw + h12*r_sw)
    vfmaddsub231ps m13, m1, m8          ; h01*l -/+ (h11*l_sw + h13*r_sw)
    vfmadd231ps m12, m2, m9             ; + h02*r
    vfmadd231ps m13, m3, m9             ; + h03*r

    movu     [lq], m12
    movu     [rq], m13

    vaddps     m0, m0, [rsp +   0]
    vaddps     m1, m1, [rsp +  32]
    vaddps     m2, m2, [rsp +  64]
    vaddps     m3, m3, [rsp +  96]
    vaddps     m4, m4, [rsp + 128]
    vaddps     m5, m5, [rsp + 160]
    vaddps     m6, m6, [rsp + 192]
    vaddps     m7, m7, [rsp + 224]

    add        lq, 32
    add        rq, 32
    sub        nd, 4
    jge .loop4

.tail:
    add        nd, 4
    jle .done
    ; Reconstruct 128-bit single-step h0=[h00,h00,h01,h01], h2=[h02,h02,h03,h03],
    ; h10=[h10,h10,h11,h11], h12=[h12,h12,h13,h13]
    vmovlhps  xm0, xm0, xm1
    vmovlhps  xm2, xm2, xm3
    vmovlhps  xm4, xm4, xm5
    vmovlhps  xm6, xm6, xm7
    vmovups  xm12, [h_stepq]
    vmovups  xm13, [h_stepq + 16]
    vunpcklps xm1, xm12, xm12           ; hs00, hs00, hs01, hs01
    vunpckhps xm3, xm12, xm12           ; hs02, hs02, hs03, hs03
    vunpcklps xm5, xm13, xm13           ; hs10, hs10, hs11, hs11
    vunpckhps xm7, xm13, xm13           ; hs12, hs12, hs13, hs13
.tail_loop:
    vmovddup  xm8, [lq]
    vmovddup  xm9, [rq]
    vshufps  xm10, xm8, xm8, 0xB1
    vshufps  xm11, xm9, xm9, 0xB1
    vmulps   xm10, xm10, xm4
    vfmadd231ps xm10, xm11, xm6
    vfmaddsub231ps xm10, xm8, xm0
    vfmadd231ps xm10, xm9, xm2
    vmovsd   [lq], xm10
    vmovhps  [rq], xm10
    vaddps    xm0, xm0, xm1
    vaddps    xm2, xm2, xm3
    vaddps    xm4, xm4, xm5
    vaddps    xm6, xm6, xm7
    add        lq, 8
    add        rq, 8
    dec        nd
    jg .tail_loop
.done:
    RET

%endif ; ARCH_X86_64 && HAVE_FMA3_EXTERNAL
