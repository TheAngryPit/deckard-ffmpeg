;*****************************************************************************
;* x86-optimized functions for transpose filter
;*
;* Copyright (C) 2019 Paul B Mahol
;* Copyright (C) 2026 Tim Soret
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

SECTION .text

;------------------------------------------------------------------------------
; void ff_transpose_8x8(uint8_t *src, ptrdiff_t src_linesize,
;                       uint8_t *dst, ptrdiff_t dst_linesize)
;------------------------------------------------------------------------------

INIT_XMM sse2
cglobal transpose_8x8_8, 4,5,8, src, src_linesize, dst, dst_linesize, linesize3
    lea     linesize3q, [src_linesizeq * 3]
    movq    m0, [srcq + src_linesizeq * 0]
    movq    m1, [srcq + src_linesizeq * 1]
    movq    m2, [srcq + src_linesizeq * 2]
    movq    m3, [srcq + linesize3q]
    lea   srcq, [srcq + src_linesizeq * 4]
    movq    m4, [srcq + src_linesizeq * 0]
    movq    m5, [srcq + src_linesizeq * 1]
    movq    m6, [srcq + src_linesizeq * 2]
    movq    m7, [srcq + linesize3q]

    TRANSPOSE_8X8B 0, 1, 2, 3, 4, 5, 6, 7

    lea                  linesize3q, [dst_linesizeq * 3]
    movq [dstq + dst_linesizeq * 0], m0
    movq [dstq + dst_linesizeq * 1], m1
    movq [dstq + dst_linesizeq * 2], m2
    movq [dstq + linesize3q], m3
    lea                        dstq, [dstq + dst_linesizeq * 4]
    movq [dstq + dst_linesizeq * 0], m4
    movq [dstq + dst_linesizeq * 1], m5
    movq [dstq + dst_linesizeq * 2], m6
    movq [dstq + linesize3q], m7
    RET

cglobal transpose_8x8_16, 4,5,9, ARCH_X86_32 * 32, src, src_linesize, dst, dst_linesize, linesize3
    lea     linesize3q, [src_linesizeq * 3]
    movu    m0, [srcq + src_linesizeq * 0]
    movu    m1, [srcq + src_linesizeq * 1]
    movu    m2, [srcq + src_linesizeq * 2]
    movu    m3, [srcq + linesize3q]
    lea   srcq, [srcq + src_linesizeq * 4]
    movu    m4, [srcq + src_linesizeq * 0]
    movu    m5, [srcq + src_linesizeq * 1]
    movu    m6, [srcq + src_linesizeq * 2]
    movu    m7, [srcq + linesize3q]

%if ARCH_X86_64
    TRANSPOSE8x8W 0, 1, 2, 3, 4, 5, 6, 7, 8
%else
    TRANSPOSE8x8W 0, 1, 2, 3, 4, 5, 6, 7, [rsp], [rsp + 16]
%endif

    lea                  linesize3q, [dst_linesizeq * 3]
    movu [dstq + dst_linesizeq * 0], m0
    movu [dstq + dst_linesizeq * 1], m1
    movu [dstq + dst_linesizeq * 2], m2
    movu [dstq + linesize3q], m3
    lea                        dstq, [dstq + dst_linesizeq * 4]
    movu [dstq + dst_linesizeq * 0], m4
    movu [dstq + dst_linesizeq * 1], m5
    movu [dstq + dst_linesizeq * 2], m6
    movu [dstq + linesize3q], m7
    RET

%macro TRANSPOSE_4X4D_SSE2 2 ; src_off, dst_off
    movu    m0, [srcq + %1]
    movu    m1, [srcq + src_linesizeq + %1]
    movu    m2, [srcq + src_linesizeq * 2 + %1]
    movu    m3, [srcq + s3q + %1]
    TRANSPOSE4x4D 0, 1, 2, 3, 4
    movu    [dstq + %2], m0
    movu    [dstq + dst_linesizeq + %2], m1
    movu    [dstq + dst_linesizeq * 2 + %2], m2
    movu    [dstq + d3q + %2], m3
%endmacro

cglobal transpose_8x8_32, 4, 6, 5, 0, src, src_linesize, dst, dst_linesize, s3, d3
    lea     s3q, [src_linesizeq * 3]
    lea     d3q, [dst_linesizeq * 3]
    TRANSPOSE_4X4D_SSE2  0,  0
    lea     dstq, [dstq + dst_linesizeq * 4]
    TRANSPOSE_4X4D_SSE2 16,  0
    lea     srcq, [srcq + src_linesizeq * 4]
    TRANSPOSE_4X4D_SSE2 16, 16
    sub     dstq, dst_linesizeq
    sub     dstq, d3q
    TRANSPOSE_4X4D_SSE2  0, 16
    RET

;------------------------------------------------------------------------------
; x86-64 AVX2 Kernels (8x8 and 16x16 tiles for 8-bit, 16-bit, and 32-bit)
;------------------------------------------------------------------------------

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL

INIT_XMM avx2
cglobal transpose_8x8_8, 4, 5, 10, 0, src, src_linesize, dst, dst_linesize, s3
    lea     s3q, [src_linesizeq * 3]
    vmovq   m0, [srcq]
    vmovq   m1, [srcq + src_linesizeq]
    vmovq   m2, [srcq + src_linesizeq * 2]
    vmovq   m3, [srcq + s3q]
    lea   srcq, [srcq + src_linesizeq * 4]
    vmovq   m4, [srcq]
    vmovq   m5, [srcq + src_linesizeq]
    vmovq   m6, [srcq + src_linesizeq * 2]
    vmovq   m7, [srcq + s3q]

    vpunpcklbw m8,  m0, m1
    vpunpcklbw m9,  m2, m3
    vpunpcklbw m0,  m4, m5
    vpunpcklbw m1,  m6, m7

    vpunpcklwd m2,  m8, m9
    vpunpckhwd m3,  m8, m9
    vpunpcklwd m4,  m0, m1
    vpunpckhwd m5,  m0, m1

    vpunpckldq m0,  m2, m4
    vpunpckhdq m1,  m2, m4
    vpunpckldq m6,  m3, m5
    vpunpckhdq m7,  m3, m5

    lea                  s3q, [dst_linesizeq * 3]
    vmovq   [dstq],                      m0
    vmovhps [dstq + dst_linesizeq],      m0
    vmovq   [dstq + dst_linesizeq * 2],  m1
    vmovhps [dstq + s3q],                m1
    lea                 dstq, [dstq + dst_linesizeq * 4]
    vmovq   [dstq],                      m6
    vmovhps [dstq + dst_linesizeq],      m6
    vmovq   [dstq + dst_linesizeq * 2],  m7
    vmovhps [dstq + s3q],                m7
    RET

INIT_YMM avx2
cglobal transpose_16x16_8, 4, 7, 16, 0, src, src_linesize, dst, dst_linesize, s3, src8, d3
    lea     s3q, [src_linesizeq * 3]
    lea   src8q, [srcq + src_linesizeq * 8]
    ; Pack row i (low 128b) and row i+8 (high 128b) into m0..m7
    vmovdqu xm0, [srcq]
    vmovdqu xm1, [srcq + src_linesizeq]
    vmovdqu xm2, [srcq + src_linesizeq * 2]
    vmovdqu xm3, [srcq + s3q]
    vinserti128 m0, m0, [src8q], 1
    vinserti128 m1, m1, [src8q + src_linesizeq], 1
    vinserti128 m2, m2, [src8q + src_linesizeq * 2], 1
    vinserti128 m3, m3, [src8q + s3q], 1
    lea    srcq, [srcq  + src_linesizeq * 4]
    lea   src8q, [src8q + src_linesizeq * 4]
    vmovdqu xm4, [srcq]
    vmovdqu xm5, [srcq + src_linesizeq]
    vmovdqu xm6, [srcq + src_linesizeq * 2]
    vmovdqu xm7, [srcq + s3q]
    vinserti128 m4, m4, [src8q], 1
    vinserti128 m5, m5, [src8q + src_linesizeq], 1
    vinserti128 m6, m6, [src8q + src_linesizeq * 2], 1
    vinserti128 m7, m7, [src8q + s3q], 1

    ; Stage 1: 8-bit interleave in both 128b lanes
    vpunpcklbw  m8, m0, m1
    vpunpckhbw  m9, m0, m1
    vpunpcklbw m10, m2, m3
    vpunpckhbw m11, m2, m3
    vpunpcklbw m12, m4, m5
    vpunpckhbw m13, m4, m5
    vpunpcklbw m14, m6, m7
    vpunpckhbw m15, m6, m7

    ; Stage 2: 16-bit interleave
    vpunpcklwd  m0,  m8, m10
    vpunpckhwd  m1,  m8, m10
    vpunpcklwd  m2, m12, m14
    vpunpckhwd  m3, m12, m14
    vpunpcklwd  m4,  m9, m11
    vpunpckhwd  m5,  m9, m11
    vpunpcklwd  m6, m13, m15
    vpunpckhwd  m7, m13, m15

    ; Stage 3: 32-bit interleave -> m8..m15 each hold [col(2k) r0..7, col(2k+1) r0..7 | col(2k) r8..15, col(2k+1) r8..15]
    vpunpckldq  m8, m0, m2
    vpunpckhdq  m9, m0, m2
    vpunpckldq m10, m1, m3
    vpunpckhdq m11, m1, m3
    vpunpckldq m12, m4, m6
    vpunpckhdq m13, m4, m6
    vpunpckldq m14, m5, m7
    vpunpckhdq m15, m5, m7

    ; Stage 4: merge low/high 128b lanes into complete 16-byte columns and store
    lea         d3q, [dst_linesizeq * 3]
%assign _k 0
%rep 4
    %assign _r1 8 + _k * 2
    %assign _r2 9 + _k * 2
    vextracti128 xm0, m %+ _r1, 1
    vextracti128 xm1, m %+ _r2, 1
    vpunpcklqdq  xm2, xm %+ _r1, xm0
    vpunpckhqdq  xm3, xm %+ _r1, xm0
    vpunpcklqdq  xm4, xm %+ _r2, xm1
    vpunpckhqdq  xm5, xm %+ _r2, xm1
    vmovdqu [dstq],                     xm2
    vmovdqu [dstq + dst_linesizeq],     xm3
    vmovdqu [dstq + dst_linesizeq * 2], xm4
    vmovdqu [dstq + d3q],               xm5
    %if _k < 3
    lea         dstq, [dstq + dst_linesizeq * 4]
    %endif
    %assign _k _k + 1
%endrep
    RET

%macro TRANSPOSE_8X16W_AVX2_HALF 1 ; dst_byte_offset (0 or 16)
    vmovdqu  m0, [srcq]
    vmovdqu  m1, [srcq + src_linesizeq]
    vmovdqu  m2, [srcq + src_linesizeq * 2]
    vmovdqu  m3, [srcq + s3q]
    lea    srcq, [srcq + src_linesizeq * 4]
    vmovdqu  m4, [srcq]
    vmovdqu  m5, [srcq + src_linesizeq]
    vmovdqu  m6, [srcq + src_linesizeq * 2]
    vmovdqu  m7, [srcq + s3q]

    ; Both 128b lanes perform an independent 8x8 word transpose simultaneously
    vpunpcklwd  m8, m0, m1
    vpunpckhwd  m9, m0, m1
    vpunpcklwd m10, m2, m3
    vpunpckhwd m11, m2, m3
    vpunpcklwd m12, m4, m5
    vpunpckhwd m13, m4, m5
    vpunpcklwd m14, m6, m7
    vpunpckhwd m15, m6, m7

    vpunpckldq  m0,  m8, m10
    vpunpckhdq  m1,  m8, m10
    vpunpckldq  m2, m12, m14
    vpunpckhdq  m3, m12, m14
    vpunpckldq  m4,  m9, m11
    vpunpckhdq  m5,  m9, m11
    vpunpckldq  m6, m13, m15
    vpunpckhdq  m7, m13, m15

    vpunpcklqdq  m8, m0, m2
    vpunpckhqdq  m9, m0, m2
    vpunpcklqdq m10, m1, m3
    vpunpckhqdq m11, m1, m3
    vpunpcklqdq m12, m4, m6
    vpunpckhqdq m13, m4, m6
    vpunpcklqdq m14, m5, m7
    vpunpckhqdq m15, m5, m7

    vmovdqu       [dstq + %1],                     xm8
    vmovdqu       [dstq + dst_linesizeq + %1],     xm9
    vmovdqu       [dstq + dst_linesizeq * 2 + %1], xm10
    vmovdqu       [dstq + d3q + %1],               xm11
    vextracti128  [dst8q + %1],                     m8,  1
    vextracti128  [dst8q + dst_linesizeq + %1],     m9,  1
    vextracti128  [dst8q + dst_linesizeq * 2 + %1], m10, 1
    vextracti128  [dst8q + d3q + %1],               m11, 1

    lea           t0q, [dstq  + dst_linesizeq * 4]
    lea           t1q, [dst8q + dst_linesizeq * 4]
    vmovdqu       [t0q + %1],                     xm12
    vmovdqu       [t0q + dst_linesizeq + %1],     xm13
    vmovdqu       [t0q + dst_linesizeq * 2 + %1], xm14
    vmovdqu       [t0q + d3q + %1],               xm15
    vextracti128  [t1q + %1],                     m12, 1
    vextracti128  [t1q + dst_linesizeq + %1],     m13, 1
    vextracti128  [t1q + dst_linesizeq * 2 + %1], m14, 1
    vextracti128  [t1q + d3q + %1],               m15, 1
%endmacro

INIT_YMM avx2
cglobal transpose_16x16_16, 4, 9, 16, 0, src, src_linesize, dst, dst_linesize, s3, d3, dst8, t0, t1
    lea     s3q, [src_linesizeq * 3]
    lea     d3q, [dst_linesizeq * 3]
    lea   dst8q, [dstq + dst_linesizeq * 8]
    TRANSPOSE_8X16W_AVX2_HALF 0
    lea    srcq, [srcq + src_linesizeq * 4]
    TRANSPOSE_8X16W_AVX2_HALF 16
    RET

;------------------------------------------------------------------------------
; x86-64 AVX-512 16x16 32-bit (RGBA/BGRA/F32) full-ZMM 64B streaming transpose
;------------------------------------------------------------------------------

%if HAVE_AVX512_EXTERNAL
INIT_ZMM avx512
cglobal transpose_16x16_32, 4, 5, 32, 0, src, src_linesize, dst, dst_linesize, s3
    lea     s3q, [src_linesizeq * 3]
    vmovdqu32  m0, [srcq]
    vmovdqu32  m1, [srcq + src_linesizeq]
    vmovdqu32  m2, [srcq + src_linesizeq * 2]
    vmovdqu32  m3, [srcq + s3q]
    lea      srcq, [srcq + src_linesizeq * 4]
    vmovdqu32  m4, [srcq]
    vmovdqu32  m5, [srcq + src_linesizeq]
    vmovdqu32  m6, [srcq + src_linesizeq * 2]
    vmovdqu32  m7, [srcq + s3q]
    lea      srcq, [srcq + src_linesizeq * 4]
    vmovdqu32  m8, [srcq]
    vmovdqu32  m9, [srcq + src_linesizeq]
    vmovdqu32 m10, [srcq + src_linesizeq * 2]
    vmovdqu32 m11, [srcq + s3q]
    lea      srcq, [srcq + src_linesizeq * 4]
    vmovdqu32 m12, [srcq]
    vmovdqu32 m13, [srcq + src_linesizeq]
    vmovdqu32 m14, [srcq + src_linesizeq * 2]
    vmovdqu32 m15, [srcq + s3q]

    ; Stage 1: 32-bit interleave -> m16..m31
%assign _k 0
%rep 8
    %assign _a _k * 2
    %assign _b _a + 1
    %assign _t0 16 + _a
    %assign _t1 16 + _b
    vpunpckldq m %+ _t0, m %+ _a, m %+ _b
    vpunpckhdq m %+ _t1, m %+ _a, m %+ _b
    %assign _k _k + 1
%endrep

    ; Stage 2: 64-bit interleave -> m0..m15
%assign _g 0
%rep 4
    %assign _b0 16 + _g * 4
    %assign _b1 _b0 + 1
    %assign _b2 _b0 + 2
    %assign _b3 _b0 + 3
    %assign _o0 _g * 4
    %assign _o1 _o0 + 1
    %assign _o2 _o0 + 2
    %assign _o3 _o0 + 3
    vpunpcklqdq m %+ _o0, m %+ _b0, m %+ _b2
    vpunpckhqdq m %+ _o1, m %+ _b0, m %+ _b2
    vpunpcklqdq m %+ _o2, m %+ _b1, m %+ _b3
    vpunpckhqdq m %+ _o3, m %+ _b1, m %+ _b3
    %assign _g _g + 1
%endrep

    ; Stage 3: 128-bit lane shuffle (0x44 / 0xEE) -> m16..m31
%assign _j 0
%rep 4
    %assign _r0 0 + _j
    %assign _r4 4 + _j
    %assign _r8 8 + _j
    %assign _r12 12 + _j
    %assign _w0 16 + _j
    %assign _w4 20 + _j
    %assign _w8 24 + _j
    %assign _w12 28 + _j
    vshufi32x4 m %+ _w0,  m %+ _r0, m %+ _r4,  0x44
    vshufi32x4 m %+ _w4,  m %+ _r0, m %+ _r4,  0xEE
    vshufi32x4 m %+ _w8,  m %+ _r8, m %+ _r12, 0x44
    vshufi32x4 m %+ _w12, m %+ _r8, m %+ _r12, 0xEE
    %assign _j _j + 1
%endrep

    ; Stage 4: final 128-bit lane shuffle (0x88 / 0xDD) -> m0..m15 = cols 0..15
%assign _j 0
%rep 4
    %assign _r0 0 + _j
    %assign _r4 4 + _j
    %assign _r8 8 + _j
    %assign _r12 12 + _j
    %assign _w0 16 + _j
    %assign _w4 20 + _j
    %assign _w8 24 + _j
    %assign _w12 28 + _j
    vshufi32x4 m %+ _r0,  m %+ _w0, m %+ _w8,  0x88
    vshufi32x4 m %+ _r4,  m %+ _w0, m %+ _w8,  0xDD
    vshufi32x4 m %+ _r8,  m %+ _w4, m %+ _w12, 0x88
    vshufi32x4 m %+ _r12, m %+ _w4, m %+ _w12, 0xDD
    %assign _j _j + 1
%endrep

    lea         s3q, [dst_linesizeq * 3]
    vmovdqu32 [dstq],                     m0
    vmovdqu32 [dstq + dst_linesizeq],     m1
    vmovdqu32 [dstq + dst_linesizeq * 2], m2
    vmovdqu32 [dstq + s3q],               m3
    lea        dstq, [dstq + dst_linesizeq * 4]
    vmovdqu32 [dstq],                     m4
    vmovdqu32 [dstq + dst_linesizeq],     m5
    vmovdqu32 [dstq + dst_linesizeq * 2], m6
    vmovdqu32 [dstq + s3q],               m7
    lea        dstq, [dstq + dst_linesizeq * 4]
    vmovdqu32 [dstq],                     m8
    vmovdqu32 [dstq + dst_linesizeq],     m9
    vmovdqu32 [dstq + dst_linesizeq * 2], m10
    vmovdqu32 [dstq + s3q],               m11
    lea        dstq, [dstq + dst_linesizeq * 4]
    vmovdqu32 [dstq],                     m12
    vmovdqu32 [dstq + dst_linesizeq],     m13
    vmovdqu32 [dstq + dst_linesizeq * 2], m14
    vmovdqu32 [dstq + s3q],               m15
    RET
%endif ; HAVE_AVX512_EXTERNAL
%endif ; ARCH_X86_64 && HAVE_AVX2_EXTERNAL
