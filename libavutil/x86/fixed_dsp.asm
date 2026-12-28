;*****************************************************************************
;* x86-optimized Fixed DSP functions
;*
;* Copyright 2016 James Almer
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

SECTION_RODATA 32
pq_round31: times 4 dq 0x40000000
pd_reverse: dd 7, 6, 5, 4, 3, 2, 1, 0
pb_rev16_8: db 14, 15, 12, 13, 10, 11, 8, 9, 6, 7, 4, 5, 2, 3, 0, 1
pb_rev16_4: db  6,  7,  4,  5,  2,  3, 0, 1, 8, 9, 10, 11, 12, 13, 14, 15

SECTION .text

;-----------------------------------------------------------------------------
; void ff_butterflies_fixed_sse2(int *src0, int *src1, int len);
;-----------------------------------------------------------------------------
INIT_XMM sse2
cglobal butterflies_fixed, 3,3,3, src0, src1, len
    test      lend, lend
    jle       .end
    shl       lend, 2
    add      src0q, lenq
    add      src1q, lenq
    neg       lenq

align 16
.loop:
    mova        m0, [src0q + lenq]
    mova        m1, [src1q + lenq]
    mova        m2, m0
    paddd       m0, m1
    psubd       m2, m1
    mova        [src0q + lenq], m0
    mova        [src1q + lenq], m2
    add       lenq, mmsize
    jl .loop
.end:
    RET

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL

INIT_YMM avx2

;-----------------------------------------------------------------------------
; void ff_butterflies_fixed_avx2(int *restrict src0, int *restrict src1, int len);
;-----------------------------------------------------------------------------
cglobal butterflies_fixed, 3,3,6, src0, src1, len
    test      lend, lend
    jle       .end
    shl       lend, 2
    add      src0q, lenq
    add      src1q, lenq
    neg       lenq
    cmp       lenq, -64
    jg        .tail32
ALIGN 16
.loop64:
    movu        m0, [src0q + lenq]
    movu        m1, [src1q + lenq]
    movu        m3, [src0q + lenq + 32]
    movu        m4, [src1q + lenq + 32]
    vpaddd      m2, m0, m1
    vpsubd      m0, m0, m1
    vpaddd      m5, m3, m4
    vpsubd      m3, m3, m4
    movu        [src0q + lenq],      m2
    movu        [src1q + lenq],      m0
    movu        [src0q + lenq + 32], m5
    movu        [src1q + lenq + 32], m3
    add       lenq, 64
    cmp       lenq, -64
    jle       .loop64
.tail32:
    cmp       lenq, -32
    jg        .tail16
    movu        m0, [src0q + lenq]
    movu        m1, [src1q + lenq]
    vpaddd      m2, m0, m1
    vpsubd      m0, m0, m1
    movu        [src0q + lenq], m2
    movu        [src1q + lenq], m0
    add       lenq, 32
.tail16:
    test      lenq, lenq
    jz        .end
    movu       xm0, [src0q + lenq]
    movu       xm1, [src1q + lenq]
    vpaddd     xm2, xm0, xm1
    vpsubd     xm0, xm0, xm1
    movu        [src0q + lenq], xm2
    movu        [src1q + lenq], xm0
.end:
    RET

;-----------------------------------------------------------------------------
; Helper: Q31 multiply 8x int32 in %1 * %2 with rounding %5 -> %1
; Clobbers %1, %2, %3, %4
;-----------------------------------------------------------------------------
%macro FIXED_MUL8 5 ; a/out, b, tmp0, tmp1, round31
    vpsrlq      %3, %1, 32
    vpsrlq      %4, %2, 32
    vpmuldq     %1, %1, %2
    vpmuldq     %3, %3, %4
    vpaddq      %1, %1, %5
    vpaddq      %3, %3, %5
    vpsrlq      %1, %1, 31
    vpaddq      %3, %3, %3
    vpblendd    %1, %1, %3, 0xaa
%endmacro

;-----------------------------------------------------------------------------
; void ff_vector_fmul_fixed_avx2(int *dst, const int *src0, const int *src1, int len)
;-----------------------------------------------------------------------------
cglobal vector_fmul_fixed, 4,4,5, dst, src0, src1, len
    test      lend, lend
    jle       .end
    mova        m4, [pq_round31]
    shl       lend, 2
    add      src0q, lenq
    add      src1q, lenq
    add       dstq, lenq
    neg       lenq
    cmp       lenq, -64
    jg        .tail32
ALIGN 16
.loop64:
    movu        m0, [src0q + lenq]
    movu        m1, [src1q + lenq]
    FIXED_MUL8  m0, m1, m2, m3, m4
    movu        [dstq + lenq], m0
    movu        m0, [src0q + lenq + 32]
    movu        m1, [src1q + lenq + 32]
    FIXED_MUL8  m0, m1, m2, m3, m4
    movu        [dstq + lenq + 32], m0
    add       lenq, 64
    cmp       lenq, -64
    jle       .loop64
.tail32:
    cmp       lenq, -32
    jg        .tail16
    movu        m0, [src0q + lenq]
    movu        m1, [src1q + lenq]
    FIXED_MUL8  m0, m1, m2, m3, m4
    movu        [dstq + lenq], m0
    add       lenq, 32
.tail16:
    test      lenq, lenq
    jz        .end
    movu       xm0, [src0q + lenq]
    movu       xm1, [src1q + lenq]
    FIXED_MUL8 xm0, xm1, xm2, xm3, xm4
    movu        [dstq + lenq], xm0
.end:
    RET

;-----------------------------------------------------------------------------
; void ff_vector_fmul_add_fixed_avx2(int *dst, const int *src0, const int *src1,
;                                    const int *src2, int len)
;-----------------------------------------------------------------------------
cglobal vector_fmul_add_fixed, 5,5,5, dst, src0, src1, src2, len
    test      lend, lend
    jle       .end
    mova        m4, [pq_round31]
    shl       lend, 2
    add      src0q, lenq
    add      src1q, lenq
    add      src2q, lenq
    add       dstq, lenq
    neg       lenq
    cmp       lenq, -64
    jg        .tail32
ALIGN 16
.loop64:
    movu        m0, [src0q + lenq]
    movu        m1, [src1q + lenq]
    FIXED_MUL8  m0, m1, m2, m3, m4
    vpaddd      m0, m0, [src2q + lenq]
    movu        [dstq + lenq], m0
    movu        m0, [src0q + lenq + 32]
    movu        m1, [src1q + lenq + 32]
    FIXED_MUL8  m0, m1, m2, m3, m4
    vpaddd      m0, m0, [src2q + lenq + 32]
    movu        [dstq + lenq + 32], m0
    add       lenq, 64
    cmp       lenq, -64
    jle       .loop64
.tail32:
    cmp       lenq, -32
    jg        .tail16
    movu        m0, [src0q + lenq]
    movu        m1, [src1q + lenq]
    FIXED_MUL8  m0, m1, m2, m3, m4
    vpaddd      m0, m0, [src2q + lenq]
    movu        [dstq + lenq], m0
    add       lenq, 32
.tail16:
    test      lenq, lenq
    jz        .end
    movu       xm0, [src0q + lenq]
    movu       xm1, [src1q + lenq]
    FIXED_MUL8 xm0, xm1, xm2, xm3, xm4
    vpaddd     xm0, xm0, [src2q + lenq]
    movu        [dstq + lenq], xm0
.end:
    RET

;-----------------------------------------------------------------------------
; void ff_vector_fmul_reverse_fixed_avx2(int *dst, const int *src0,
;                                        const int *src1, int len)
;-----------------------------------------------------------------------------
cglobal vector_fmul_reverse_fixed, 4,4,6, dst, src0, src1, len
    test      lend, lend
    jle       .end
    mova        m4, [pq_round31]
    mova        m5, [pd_reverse]
    shl       lend, 2
    cmp       lenq, 64
    jl        .tail32
    sub       lenq, 64
ALIGN 16
.loop64:
    movu        m0, [src0q + lenq + 32]
    vpermd      m1, m5, [src1q]
    FIXED_MUL8  m0, m1, m2, m3, m4
    movu        [dstq + lenq + 32], m0
    movu        m0, [src0q + lenq]
    vpermd      m1, m5, [src1q + 32]
    FIXED_MUL8  m0, m1, m2, m3, m4
    movu        [dstq + lenq], m0
    add      src1q, 64
    sub       lenq, 64
    jge       .loop64
    add       lenq, 64
.tail32:
    cmp       lenq, 32
    jl        .tail16
    sub       lenq, 32
    movu        m0, [src0q + lenq]
    vpermd      m1, m5, [src1q]
    FIXED_MUL8  m0, m1, m2, m3, m4
    movu        [dstq + lenq], m0
    add      src1q, 32
.tail16:
    test      lenq, lenq
    jz        .end
    movu       xm0, [src0q]
    movu       xm1, [src1q]
    vpshufd    xm1, xm1, 0x1b
    FIXED_MUL8 xm0, xm1, xm2, xm3, xm4
    movu        [dstq], xm0
.end:
    RET

;-----------------------------------------------------------------------------
; Helper: compute window core for 8 (ymm) or 4 (xmm) elements
; Inputs:
;   %1 = s0, %2 = wi, %3 = s1_rev, %4 = wj_rev, %9 = round31
; Outputs:
;   %5 = t_i = ((s0*wj - s1*wi + 0x40000000) >> 31)
;   %7 = t_j_rev = ((s0*wi + s1*wj + 0x40000000) >> 31)
; Clobbers %1..%8
;-----------------------------------------------------------------------------
%macro FIXED_WIN_CORE 9 ; s0, wi, s1, wj, out_i, tmp1, out_j, tmp2, round31
    ; Even lanes (0, 2, 4, 6)
    vpmuldq     %5, %1, %4
    vpmuldq     %6, %3, %2
    vpsubq      %5, %5, %6
    vpaddq      %5, %5, %9
    vpsrlq      %5, %5, 31

    vpmuldq     %7, %1, %2
    vpmuldq     %8, %3, %4
    vpaddq      %7, %7, %8
    vpaddq      %7, %7, %9
    vpsrlq      %7, %7, 31

    ; Odd lanes (1, 3, 5, 7)
    vpsrlq      %1, %1, 32
    vpsrlq      %2, %2, 32
    vpsrlq      %3, %3, 32
    vpsrlq      %4, %4, 32

    vpmuldq     %6, %1, %4
    vpmuldq     %8, %3, %2
    vpsubq      %6, %6, %8
    vpaddq      %6, %6, %9
    vpaddq      %6, %6, %6
    vpblendd    %5, %5, %6, 0xaa

    vpmuldq     %1, %1, %2
    vpmuldq     %3, %3, %4
    vpaddq      %1, %1, %3
    vpaddq      %1, %1, %9
    vpaddq      %1, %1, %1
    vpblendd    %7, %7, %1, 0xaa
%endmacro

;-----------------------------------------------------------------------------
; void ff_vector_fmul_window_fixed_avx2(int32_t *dst, const int32_t *src0,
;                                       const int32_t *src1, const int32_t *win,
;                                       int len)
;-----------------------------------------------------------------------------
cglobal vector_fmul_window_fixed, 5,6,10, dst, src0, src1, win, len, len1
    test      lend, lend
    jle       .end
    mova        m8, [pq_round31]
    shl       lend, 2
    mov      len1q, lenq
    add      src0q, lenq
    add       dstq, lenq
    add       winq, lenq
    neg       lenq
    cmp       lenq, -32
    jg        .tail4
    mova        m9, [pd_reverse]
ALIGN 16
.loop:
    sub      len1q, 32
    movu        m0, [src0q + lenq]
    movu        m1, [winq  + lenq]
    vpermd      m2, m9, [src1q + len1q]
    vpermd      m3, m9, [winq  + len1q]
    FIXED_WIN_CORE m0, m1, m2, m3, m4, m5, m6, m7, m8
    vpermd      m6, m9, m6
    movu        [dstq + lenq],  m4
    movu        [dstq + len1q], m6
    add       lenq, 32
    cmp       lenq, -32
    jle       .loop
.tail4:
    test      lenq, lenq
    jz        .end
    movu       xm0, [src0q + lenq]
    movu       xm1, [winq  + lenq]
    movu       xm2, [src1q]
    movu       xm3, [winq]
    vpshufd    xm2, xm2, 0x1b
    vpshufd    xm3, xm3, 0x1b
    FIXED_WIN_CORE xm0, xm1, xm2, xm3, xm4, xm5, xm6, xm7, xm8
    vpshufd    xm6, xm6, 0x1b
    movu        [dstq + lenq], xm4
    movu        [dstq],        xm6
.end:
    RET

;-----------------------------------------------------------------------------
; void ff_vector_fmul_window_scaled_avx2(int16_t *dst, const int32_t *src0,
;                                        const int32_t *src1, const int32_t *win,
;                                        int len, uint8_t bits)
;-----------------------------------------------------------------------------
cglobal vector_fmul_window_scaled, 6,7,13, dst, src0, src1, win, len, bits, len1
    %define bdstq bitsq
    test      lend, lend
    jle       .end
    movzx    bitsd, bitsb
    vmovd     xm11, bitsd
    xor      len1d, len1d
    sub      bitsd, 1
    js        .bits_zero
    bts      len1d, bitsd
.bits_zero:
    vmovd     xm10, len1d
    vpbroadcastd m10, xm10
    mova        m8, [pq_round31]
    shl       lend, 2
    lea      bdstq, [dstq + lenq]
    mov      len1q, lenq
    add      src0q, lenq
    add       winq, lenq
    neg       lenq
    cmp       lenq, -32
    jg        .tail4
    mova        m9, [pd_reverse]
    mova      xm12, [pb_rev16_8]
ALIGN 16
.loop:
    sub      len1q, 32
    movu        m0, [src0q + lenq]
    movu        m1, [winq  + lenq]
    vpermd      m2, m9, [src1q + len1q]
    vpermd      m3, m9, [winq  + len1q]
    FIXED_WIN_CORE m0, m1, m2, m3, m4, m5, m6, m7, m8
    vpaddd      m4, m4, m10
    vpsrad      m4, m4, xm11
    vpaddd      m6, m6, m10
    vpsrad      m6, m6, xm11
    vextracti128 xm5, m4, 1
    vpackssdw  xm4, xm4, xm5
    vextracti128 xm7, m6, 1
    vpackssdw  xm6, xm6, xm7
    vpshufb    xm6, xm6, xm12
    movu        [dstq], xm4
    sub      bdstq, 16
    movu        [bdstq], xm6
    add       dstq, 16
    add       lenq, 32
    cmp       lenq, -32
    jle       .loop
.tail4:
    test      lenq, lenq
    jz        .end
    movu       xm0, [src0q + lenq]
    movu       xm1, [winq  + lenq]
    movu       xm2, [src1q]
    movu       xm3, [winq]
    vpshufd    xm2, xm2, 0x1b
    vpshufd    xm3, xm3, 0x1b
    FIXED_WIN_CORE xm0, xm1, xm2, xm3, xm4, xm5, xm6, xm7, xm8
    vpaddd     xm4, xm4, xm10
    vpsrad     xm4, xm4, xm11
    vpaddd     xm6, xm6, xm10
    vpsrad     xm6, xm6, xm11
    vpackssdw  xm4, xm4, xm4
    vpackssdw  xm6, xm6, xm6
    vpshufb    xm6, xm6, [pb_rev16_4]
    movq        [dstq], xm4
    sub      bdstq, 8
    movq        [bdstq], xm6
.end:
    RET

;-----------------------------------------------------------------------------
; int ff_scalarproduct_fixed_avx2(const int *v1, const int *v2, int len)
;-----------------------------------------------------------------------------
cglobal scalarproduct_fixed, 3,3,7, v1, v2, len
    test      lend, lend
    jle       .zero
    vpxor       m0, m0, m0
    vpxor       m1, m1, m1
    shl       lend, 2
    add        v1q, lenq
    add        v2q, lenq
    neg       lenq
    cmp       lenq, -64
    jg        .tail32
ALIGN 16
.loop64:
    movu        m2, [v1q + lenq]
    movu        m3, [v2q + lenq]
    movu        m4, [v1q + lenq + 32]
    movu        m5, [v2q + lenq + 32]
    vpmuldq     m6, m2, m3
    vpaddq      m0, m0, m6
    vpsrlq      m2, m2, 32
    vpsrlq      m3, m3, 32
    vpmuldq     m2, m2, m3
    vpaddq      m1, m1, m2
    vpmuldq     m6, m4, m5
    vpaddq      m0, m0, m6
    vpsrlq      m4, m4, 32
    vpsrlq      m5, m5, 32
    vpmuldq     m4, m4, m5
    vpaddq      m1, m1, m4
    add       lenq, 64
    cmp       lenq, -64
    jle       .loop64
.tail32:
    cmp       lenq, -32
    jg        .tail16
    movu        m2, [v1q + lenq]
    movu        m3, [v2q + lenq]
    vpmuldq     m6, m2, m3
    vpaddq      m0, m0, m6
    vpsrlq      m2, m2, 32
    vpsrlq      m3, m3, 32
    vpmuldq     m2, m2, m3
    vpaddq      m1, m1, m2
    add       lenq, 32
.tail16:
    vpaddq      m0, m0, m1
    vextracti128 xm1, m0, 1
    vpaddq     xm0, xm0, xm1
    test      lenq, lenq
    jz        .reduce
    movu       xm2, [v1q + lenq]
    movu       xm3, [v2q + lenq]
    vpmuldq    xm6, xm2, xm3
    vpaddq     xm0, xm0, xm6
    vpsrlq     xm2, xm2, 32
    vpsrlq     xm3, xm3, 32
    vpmuldq    xm2, xm2, xm3
    vpaddq     xm0, xm0, xm2
.reduce:
    vpsrldq    xm1, xm0, 8
    vpaddq     xm0, xm0, xm1
    vmovq      rax, xm0
    add        rax, 0x40000000
    sar        rax, 31
    RET
.zero:
    xor        eax, eax
    RET

%endif ; ARCH_X86_64 && HAVE_AVX2_EXTERNAL
