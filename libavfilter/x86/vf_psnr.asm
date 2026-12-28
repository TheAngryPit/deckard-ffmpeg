;*****************************************************************************
;* x86-optimized functions for psnr filter
;*
;* Copyright (C) 2015 Ronald S. Bultje <rsbultje@gmail.com>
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

%macro SSE_LINE_8BIT_FN 0
%if ARCH_X86_32
cglobal sse_line_8bit, 0, 7, 8, res, buf, reshigh, w, px1, px2, ref
    mov       bufq, r0mp
    mov       refq, r1mp
    mov         wd, r2m
%elif mmsize == 64
cglobal sse_line_8bit, 3, 6, 8, buf, ref, w, px1, px2, mask
%else
cglobal sse_line_8bit, 3, 5, 8, buf, ref, w, px1, px2
%endif
    pxor        m6, m6
    pxor        m7, m7
    test        wd, wd
    jle .zero
    sub         wd, mmsize*2
    jl .tail_vec

.loop:
    movu        m0, [bufq+mmsize*0]
    movu        m1, [bufq+mmsize*1]
    movu        m2, [refq+mmsize*0]
    movu        m3, [refq+mmsize*1]
    add       bufq, mmsize*2
    add       refq, mmsize*2
    psubusb     m4, m0, m2
    psubusb     m5, m1, m3
    psubusb     m2, m0
    psubusb     m3, m1
    por         m2, m4
    por         m3, m5
    punpcklbw   m0, m2, m6
    punpcklbw   m1, m3, m6
    punpckhbw   m2, m6
    punpckhbw   m3, m6
    pmaddwd     m0, m0
    pmaddwd     m1, m1
    pmaddwd     m2, m2
    pmaddwd     m3, m3
    paddd       m0, m1
    paddd       m2, m3
    paddd       m0, m2
    punpckldq   m2, m0, m6
    punpckhdq   m0, m6
    paddq       m7, m2
    paddq       m7, m0
    sub         wd, mmsize*2
    jge .loop

.tail_vec:
    add         wd, mmsize*2
%if mmsize >= 32
    cmp         wd, mmsize
    jl .tail_rem
    movu        m0, [bufq]
    movu        m2, [refq]
    add       bufq, mmsize
    add       refq, mmsize
    psubusb     m4, m0, m2
    psubusb     m2, m0
    por         m2, m4
    punpcklbw   m0, m2, m6
    punpckhbw   m2, m6
    pmaddwd     m0, m0
    pmaddwd     m2, m2
    paddd       m0, m2
    punpckldq   m2, m0, m6
    punpckhdq   m0, m6
    paddq       m7, m2
    paddq       m7, m0
    sub         wd, mmsize
.tail_rem:
%endif

%if mmsize == 64
    test        wd, wd
    jz .reduce
    mov        r4q, bufq
    mov        ecx, wd
    mov        r5q, 1
    shl        r5q, cl
    dec        r5q
    kmovq       k1, r5q
    vmovdqu8 m0{k1}{z}, [r4q]
    vmovdqu8 m2{k1}{z}, [refq]
    psubusb     m4, m0, m2
    psubusb     m2, m0
    por         m2, m4
    punpcklbw   m0, m2, m6
    punpckhbw   m2, m6
    pmaddwd     m0, m0
    pmaddwd     m2, m2
    paddd       m0, m2
    punpckldq   m2, m0, m6
    punpckhdq   m0, m6
    paddq       m7, m2
    paddq       m7, m0
.reduce:
    vextracti64x4 ym0, m7, 1
    vpaddq     ym7, ym7, ym0
    vextracti128 xm0, ym7, 1
    vpaddq     xm7, xm7, xm0
    pshufd     xm0, xm7, 0xEE
    vpaddq     xm7, xm7, xm0
    movq       rax, xm7
    RET
%else
%if mmsize == 32
    vextracti128 xm0, ym7, 1
    vpaddq     xm7, xm7, xm0
%endif
    pshufd     xm0, xm7, 0xEE
    paddq      xm7, xm0
%if ARCH_X86_32
    movd       eax, xm7
    psrldq     xm7, 4
    movd       edx, xm7
%else
    movq       rax, xm7
%endif

    test        wd, wd
    jz .end_scalar
.loop_scalar:
    movzx     px1d, byte [bufq+wq-1]
    movzx     px2d, byte [refq+wq-1]
    sub       px1d, px2d
    imul      px1d, px1d
%if ARCH_X86_64
    add        rax, px1q
%else
    add        eax, px1d
    adc        edx, 0
%endif
    dec         wd
    jg .loop_scalar
.end_scalar:
    RET
%endif

.zero:
    xor        eax, eax
%if ARCH_X86_32
    xor        edx, edx
%endif
    RET
%endmacro

%macro SSE_LINE_16BIT_FN 0
%if ARCH_X86_32
cglobal sse_line_16bit, 0, 7, 8, res, buf, reshigh, w, px1, px2, ref
    mov       bufq, r0mp
    mov       refq, r1mp
    mov         wd, r2m
%elif mmsize == 64
cglobal sse_line_16bit, 3, 6, 8, buf, ref, w, px1, px2, mask
%else
cglobal sse_line_16bit, 3, 5, 8, buf, ref, w, px1, px2
%endif
    pxor        m6, m6
    pxor        m7, m7
    test        wd, wd
    jle .zero
    sub         wd, mmsize/2
    jl .tail_rem

.loop:
    movu        m0, [bufq]
    movu        m2, [refq]
    add       bufq, mmsize
    add       refq, mmsize
    psubusw     m4, m0, m2
    psubusw     m2, m0
    por         m2, m4
    punpcklwd   m1, m2, m6
    punpckhwd   m0, m2, m6
    psrlq       m2, m1, 32
    psrlq       m3, m0, 32
    pmuludq     m1, m1
    pmuludq     m2, m2
    pmuludq     m0, m0
    pmuludq     m3, m3
    paddq       m1, m2
    paddq       m0, m3
    paddq       m7, m1
    paddq       m7, m0
    sub         wd, mmsize/2
    jge .loop

.tail_rem:
    add         wd, mmsize/2
%if mmsize == 64
    test        wd, wd
    jz .reduce
    mov        r4q, bufq
    mov        ecx, wd
    mov        r5d, 1
    shl        r5d, cl
    dec        r5d
    kmovd       k1, r5d
    vmovdqu16 m0{k1}{z}, [r4q]
    vmovdqu16 m2{k1}{z}, [refq]
    psubusw     m4, m0, m2
    psubusw     m2, m0
    por         m2, m4
    punpcklwd   m1, m2, m6
    punpckhwd   m0, m2, m6
    psrlq       m2, m1, 32
    psrlq       m3, m0, 32
    pmuludq     m1, m1
    pmuludq     m2, m2
    pmuludq     m0, m0
    pmuludq     m3, m3
    paddq       m1, m2
    paddq       m0, m3
    paddq       m7, m1
    paddq       m7, m0
.reduce:
    vextracti64x4 ym0, m7, 1
    vpaddq     ym7, ym7, ym0
    vextracti128 xm0, ym7, 1
    vpaddq     xm7, xm7, xm0
    pshufd     xm0, xm7, 0xEE
    vpaddq     xm7, xm7, xm0
    movq       rax, xm7
    RET
%else
%if mmsize == 32
    vextracti128 xm0, ym7, 1
    vpaddq     xm7, xm7, xm0
%endif
    pshufd     xm0, xm7, 0xEE
    paddq      xm7, xm0
%if ARCH_X86_32
    movd       eax, xm7
    psrldq     xm7, 4
    movd       edx, xm7
%else
    movq       rax, xm7
%endif

    test        wd, wd
    jz .end_scalar
.loop_scalar:
    movzx     px1d, word [bufq+wq*2-2]
    movzx     px2d, word [refq+wq*2-2]
%if ARCH_X86_64
    sub       px1q, px2q
    imul      px1q, px1q
    add        rax, px1q
%else
    sub       px1d, px2d
    imul      px1d, px1d
    add        eax, px1d
    adc        edx, 0
%endif
    dec         wd
    jg .loop_scalar
.end_scalar:
    RET
%endif

.zero:
    xor        eax, eax
%if ARCH_X86_32
    xor        edx, edx
%endif
    RET
%endmacro

INIT_XMM sse2
SSE_LINE_8BIT_FN
SSE_LINE_16BIT_FN

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
INIT_YMM avx2
SSE_LINE_8BIT_FN
SSE_LINE_16BIT_FN
%endif

%if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
INIT_ZMM avx512
SSE_LINE_8BIT_FN
SSE_LINE_16BIT_FN
%endif
