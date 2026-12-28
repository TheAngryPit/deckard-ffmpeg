;*****************************************************************************
;* x86-optimized Float DSP functions
;*
;* Copyright 2006 Loren Merritt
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

SECTION_RODATA 64
pd_reverse16: dd 15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0
pd_reverse:   dd  7,  6,  5,  4,  3,  2, 1, 0

SECTION .text

;-----------------------------------------------------------------------------
; void vector_fmul(float *dst, const float *src0, const float *src1, int len)
;-----------------------------------------------------------------------------
%macro VECTOR_FMUL 0
cglobal vector_fmul, 4,4,2, dst, src0, src1, len
    lea       lenq, [lend*4 - 64]
ALIGN 16
.loop:
%assign a 0
%rep 32/mmsize
    mova      m0,   [src0q + lenq + (a+0)*mmsize]
    mova      m1,   [src0q + lenq + (a+1)*mmsize]
    mulps     m0, m0, [src1q + lenq + (a+0)*mmsize]
    mulps     m1, m1, [src1q + lenq + (a+1)*mmsize]
    mova      [dstq + lenq + (a+0)*mmsize], m0
    mova      [dstq + lenq + (a+1)*mmsize], m1
%assign a a+2
%endrep

    sub       lenq, 64
    jge       .loop
    RET
%endmacro

INIT_XMM sse
VECTOR_FMUL
%if HAVE_AVX_EXTERNAL
INIT_YMM avx
VECTOR_FMUL
%endif

;-----------------------------------------------------------------------------
; void vector_dmul(double *dst, const double *src0, const double *src1, int len)
;-----------------------------------------------------------------------------
%macro VECTOR_DMUL 0
cglobal vector_dmul, 4,4,4, dst, src0, src1, len
    lea       lend, [lenq*8 - mmsize*4]
ALIGN 16
.loop:
    movaps    m0,     [src0q + lenq + 0*mmsize]
    movaps    m1,     [src0q + lenq + 1*mmsize]
    movaps    m2,     [src0q + lenq + 2*mmsize]
    movaps    m3,     [src0q + lenq + 3*mmsize]
    mulpd     m0, m0, [src1q + lenq + 0*mmsize]
    mulpd     m1, m1, [src1q + lenq + 1*mmsize]
    mulpd     m2, m2, [src1q + lenq + 2*mmsize]
    mulpd     m3, m3, [src1q + lenq + 3*mmsize]
    movaps    [dstq + lenq + 0*mmsize], m0
    movaps    [dstq + lenq + 1*mmsize], m1
    movaps    [dstq + lenq + 2*mmsize], m2
    movaps    [dstq + lenq + 3*mmsize], m3

    sub       lenq, mmsize*4
    jge       .loop
    RET
%endmacro

INIT_XMM sse2
VECTOR_DMUL
%if HAVE_AVX_EXTERNAL
INIT_YMM avx
VECTOR_DMUL
%endif

;------------------------------------------------------------------------------
; void ff_vector_fmac_scalar(float *dst, const float *src, float mul, int len)
;------------------------------------------------------------------------------

%macro VECTOR_FMAC_SCALAR 0
%if UNIX64
cglobal vector_fmac_scalar, 3,3,5, dst, src, len
%else
cglobal vector_fmac_scalar, 4,4,5, dst, src, mul, len
%endif
%if ARCH_X86_32
    VBROADCASTSS m0, mulm
%else
%if WIN64
    SWAP 0, 2
%endif
    shufps      xm0, xm0, 0
%if cpuflag(avx)
    vinsertf128  m0, m0, xm0, 1
%endif
%endif
    lea    lenq, [lend*4-64]
.loop:
%if cpuflag(fma3)
    mova     m1,     [dstq+lenq]
    mova     m2,     [dstq+lenq+1*mmsize]
    fmaddps  m1, m0, [srcq+lenq], m1
    fmaddps  m2, m0, [srcq+lenq+1*mmsize], m2
%else ; cpuflag
    mulps    m1, m0, [srcq+lenq]
    mulps    m2, m0, [srcq+lenq+1*mmsize]
%if mmsize < 32
    mulps    m3, m0, [srcq+lenq+2*mmsize]
    mulps    m4, m0, [srcq+lenq+3*mmsize]
%endif ; mmsize
    addps    m1, m1, [dstq+lenq]
    addps    m2, m2, [dstq+lenq+1*mmsize]
%if mmsize < 32
    addps    m3, m3, [dstq+lenq+2*mmsize]
    addps    m4, m4, [dstq+lenq+3*mmsize]
%endif ; mmsize
%endif ; cpuflag
    mova  [dstq+lenq], m1
    mova  [dstq+lenq+1*mmsize], m2
%if mmsize < 32
    mova  [dstq+lenq+2*mmsize], m3
    mova  [dstq+lenq+3*mmsize], m4
%endif ; mmsize
    sub    lenq, 64
    jge .loop
    RET
%endmacro

INIT_XMM sse
VECTOR_FMAC_SCALAR
%if HAVE_AVX_EXTERNAL
INIT_YMM avx
VECTOR_FMAC_SCALAR
%endif
%if HAVE_FMA3_EXTERNAL
INIT_YMM fma3
VECTOR_FMAC_SCALAR
%endif

;------------------------------------------------------------------------------
; void ff_vector_fmul_scalar(float *dst, const float *src, float mul, int len)
;------------------------------------------------------------------------------

%macro VECTOR_FMUL_SCALAR 0
%if UNIX64
cglobal vector_fmul_scalar, 3,3,2, dst, src, len
%else
cglobal vector_fmul_scalar, 4,4,3, dst, src, mul, len
%endif
%if ARCH_X86_32
    movss    m0, mulm
%elif WIN64
    SWAP 0, 2
%endif
    shufps   m0, m0, 0
    lea    lenq, [lend*4-mmsize]
.loop:
    mova     m1, [srcq+lenq]
    mulps    m1, m0
    mova  [dstq+lenq], m1
    sub    lenq, mmsize
    jge .loop
    RET
%endmacro

INIT_XMM sse
VECTOR_FMUL_SCALAR

%if HAVE_AVX_EXTERNAL
INIT_YMM avx
%if UNIX64
cglobal vector_fmul_scalar, 3,3,3, dst, src, len
%else
cglobal vector_fmul_scalar, 4,4,3, dst, src, mul, len
%endif
%if ARCH_X86_32
    vbroadcastss m0, mulm
%else
%if WIN64
    SWAP 0, 2
%endif
    cmp        lend, 8
    jl       .only4
    shufps      xm0, xm0, 0
    vinsertf128  m0, m0, xm0, 1
%endif
    shl        lend, 2
    add        srcq, lenq
    add        dstq, lenq
    neg        lenq
    cmp        lenq, -64
    jg      .tail32
ALIGN 16
.loop64:
    mulps        m1, m0, [srcq + lenq]
    mulps        m2, m0, [srcq + lenq + 32]
    movu  [dstq + lenq     ], m1
    movu  [dstq + lenq + 32], m2
    add        lenq, 64
    cmp        lenq, -64
    jle     .loop64
.tail32:
    cmp        lenq, -32
    jg      .tail16
    mulps        m1, m0, [srcq + lenq]
    movu  [dstq + lenq], m1
    add        lenq, 32
.tail16:
    test       lenq, lenq
    jz         .end
    mulps       xm1, xm0, [srcq + lenq]
    mova  [dstq + lenq], xm1
.end:
    RET
%if ARCH_X86_64
.only4:
    shufps      xm0, xm0, 0
    mulps       xm1, xm0, [srcq]
    mova      [dstq], xm1
    RET
%endif
%endif

;------------------------------------------------------------------------------
; void ff_vector_dmac_scalar(double *dst, const double *src, double mul,
;                            int len)
;------------------------------------------------------------------------------

%macro VECTOR_DMAC_SCALAR 0
%if ARCH_X86_32
cglobal vector_dmac_scalar, 2,4,5, dst, src, mul, len, lenaddr
    mov          lenq, lenaddrm
    VBROADCASTSD m0, mulm
%else
%if UNIX64
cglobal vector_dmac_scalar, 3,3,5, dst, src, len
%else
cglobal vector_dmac_scalar, 4,4,5, dst, src, mul, len
    SWAP 0, 2
%endif
    movlhps     xm0, xm0
%if cpuflag(avx)
    vinsertf128  m0, m0, xm0, 1
%endif
%endif
    lea    lenq, [lend*8-mmsize*4]
.loop:
%if cpuflag(fma3)
    movaps   m1,     [dstq+lenq]
    movaps   m2,     [dstq+lenq+1*mmsize]
    movaps   m3,     [dstq+lenq+2*mmsize]
    movaps   m4,     [dstq+lenq+3*mmsize]
    fmaddpd  m1, m0, [srcq+lenq], m1
    fmaddpd  m2, m0, [srcq+lenq+1*mmsize], m2
    fmaddpd  m3, m0, [srcq+lenq+2*mmsize], m3
    fmaddpd  m4, m0, [srcq+lenq+3*mmsize], m4
%else ; cpuflag
    mulpd    m1, m0, [srcq+lenq]
    mulpd    m2, m0, [srcq+lenq+1*mmsize]
    mulpd    m3, m0, [srcq+lenq+2*mmsize]
    mulpd    m4, m0, [srcq+lenq+3*mmsize]
    addpd    m1, m1, [dstq+lenq]
    addpd    m2, m2, [dstq+lenq+1*mmsize]
    addpd    m3, m3, [dstq+lenq+2*mmsize]
    addpd    m4, m4, [dstq+lenq+3*mmsize]
%endif ; cpuflag
    movaps [dstq+lenq], m1
    movaps [dstq+lenq+1*mmsize], m2
    movaps [dstq+lenq+2*mmsize], m3
    movaps [dstq+lenq+3*mmsize], m4
    sub    lenq, mmsize*4
    jge .loop
    RET
%endmacro

INIT_XMM sse2
VECTOR_DMAC_SCALAR
%if HAVE_AVX_EXTERNAL
INIT_YMM avx
VECTOR_DMAC_SCALAR
%endif
%if HAVE_FMA3_EXTERNAL
INIT_YMM fma3
VECTOR_DMAC_SCALAR
%endif

;------------------------------------------------------------------------------
; void ff_vector_dmul_scalar(double *dst, const double *src, double mul,
;                            int len)
;------------------------------------------------------------------------------

%macro VECTOR_DMUL_SCALAR 0
%if ARCH_X86_32
cglobal vector_dmul_scalar, 3,4,3, dst, src, mul, len, lenaddr
    mov          lenq, lenaddrm
%elif UNIX64
cglobal vector_dmul_scalar, 3,3,3, dst, src, len
%else
cglobal vector_dmul_scalar, 4,4,3, dst, src, mul, len
%endif
%if ARCH_X86_32
    VBROADCASTSD   m0, mulm
%else
%if WIN64
    SWAP 0, 2
%endif
    movlhps       xm0, xm0
%if cpuflag(avx)
    vinsertf128   ym0, ym0, xm0, 1
%endif
%endif
    lea          lenq, [lend*8-2*mmsize]
.loop:
    mulpd          m1, m0, [srcq+lenq       ]
    mulpd          m2, m0, [srcq+lenq+mmsize]
    movaps [dstq+lenq       ], m1
    movaps [dstq+lenq+mmsize], m2
    sub          lenq, 2*mmsize
    jge .loop
    RET
%endmacro

INIT_XMM sse2
VECTOR_DMUL_SCALAR
%if HAVE_AVX_EXTERNAL
INIT_YMM avx
VECTOR_DMUL_SCALAR
%endif

;-----------------------------------------------------------------------------
; vector_fmul_window(float *dst, const float *src0,
;                    const float *src1, const float *win, int len);
;-----------------------------------------------------------------------------
INIT_XMM sse
cglobal vector_fmul_window, 5, 6, 6, dst, src0, src1, win, len, len1
    shl     lend, 2
    lea    len1q, [lenq - mmsize]
    add    src0q, lenq
    add     dstq, lenq
    add     winq, lenq
    neg     lenq
.loop:
    mova      m0, [winq  + lenq]
    mova      m4, [src0q + lenq]
    mova      m1, [winq  + len1q]
    mova      m5, [src1q + len1q]
    shufps    m1, m1, 0x1b
    shufps    m5, m5, 0x1b
    mova      m2, m0
    mova      m3, m1
    mulps     m2, m4
    mulps     m3, m5
    mulps     m1, m4
    mulps     m0, m5
    addps     m2, m3
    subps     m1, m0
    shufps    m2, m2, 0x1b
    mova      [dstq + lenq], m1
    mova      [dstq + len1q], m2
    sub       len1q, mmsize
    add       lenq,  mmsize
    jl .loop
    RET

%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2
cglobal vector_fmul_window, 5, 6, 7, dst, src0, src1, win, len, len1
    shl     lend, 2
    lea    len1q, [lenq - 32]
    add    src0q, lenq
    add     dstq, lenq
    add     winq, lenq
    neg     lenq
    cmp     lenq, -32
    jg    .tail4
    movaps    m6, [pd_reverse]
ALIGN 16
.loop:
    movu      m0, [winq  + lenq]
    movu      m4, [src0q + lenq]
    vpermps   m1, m6, [winq  + len1q]
    vpermps   m5, m6, [src1q + len1q]
    mulps     m2, m0, m4
    mulps     m3, m1, m5
    mulps     m1, m1, m4
    mulps     m0, m0, m5
    addps     m2, m2, m3
    subps     m1, m1, m0
    vpermps   m2, m6, m2
    movu      [dstq + lenq],  m1
    movu      [dstq + len1q], m2
    sub    len1q, 32
    add     lenq, 32
    cmp     lenq, -32
    jle    .loop
.tail4:
    test    lenq, lenq
    jz      .end
    mova     xm0, [winq  + lenq]
    mova     xm4, [src0q + lenq]
    mova     xm1, [winq]
    mova     xm5, [src1q]
    shufps   xm1, xm1, 0x1b
    shufps   xm5, xm5, 0x1b
    mulps    xm2, xm0, xm4
    mulps    xm3, xm1, xm5
    mulps    xm1, xm1, xm4
    mulps    xm0, xm0, xm5
    addps    xm2, xm2, xm3
    subps    xm1, xm1, xm0
    shufps   xm2, xm2, 0x1b
    mova     [dstq + lenq], xm1
    mova     [dstq],        xm2
.end:
    RET
%endif

%if HAVE_FMA3_EXTERNAL
INIT_YMM fma3
cglobal vector_fmul_window, 5, 6, 6, dst, src0, src1, win, len, len1
    test    lend, lend
    jle     .end
    shl     lend, 2
    mov    len1q, lenq
    add    src0q, lenq
    add     dstq, lenq
    add     winq, lenq
    neg     lenq
    cmp     lenq, -32
    jg      .tail4
ALIGN 16
.loop:
    sub    len1q, 32
    vmovups   m0, [winq  + lenq]
    vmovups   m4, [src0q + lenq]
    vmovups  xm1, [winq  + len1q + 16]
    vinsertf128 m1, m1, [winq  + len1q], 1
    vshufps   m1, m1, m1, 0x1b
    vmovups  xm5, [src1q + len1q + 16]
    vinsertf128 m5, m5, [src1q + len1q], 1
    vshufps   m5, m5, m5, 0x1b
    vmulps    m2, m0, m4
    vmulps    m3, m1, m4
    vfmadd231ps  m2, m1, m5
    vfnmadd231ps m3, m0, m5
    vshufps   m2, m2, m2, 0x1b
    vmovups      [dstq + lenq], m3
    vextractf128 [dstq + len1q], m2, 1
    vmovups      [dstq + len1q + 16], xm2
    add     lenq, 32
    cmp     lenq, -32
    jle     .loop
.tail4:
    test    lenq, lenq
    jz      .end
    vmovups  xm0, [winq  + lenq]
    vmovups  xm4, [src0q + lenq]
    vmovups  xm1, [winq]
    vmovups  xm5, [src1q]
    vshufps  xm1, xm1, xm1, 0x1b
    vshufps  xm5, xm5, xm5, 0x1b
    vmulps   xm2, xm0, xm4
    vmulps   xm3, xm1, xm4
    vfmadd231ps  xm2, xm1, xm5
    vfnmadd231ps xm3, xm0, xm5
    vshufps  xm2, xm2, xm2, 0x1b
    vmovups  [dstq + lenq], xm3
    vmovups  [dstq],        xm2
.end:
    RET
%endif

;-----------------------------------------------------------------------------
; vector_fmul_add(float *dst, const float *src0, const float *src1,
;                 const float *src2, int len)
;-----------------------------------------------------------------------------
%macro VECTOR_FMUL_ADD 0
cglobal vector_fmul_add, 5,5,4, dst, src0, src1, src2, len
    lea       lenq, [lend*4 - 2*mmsize]
ALIGN 16
.loop:
    mova    m0,   [src0q + lenq]
    mova    m1,   [src0q + lenq + mmsize]
%if cpuflag(fma3)
    mova    m2,     [src2q + lenq]
    mova    m3,     [src2q + lenq + mmsize]
    fmaddps m0, m0, [src1q + lenq], m2
    fmaddps m1, m1, [src1q + lenq + mmsize], m3
%else
    mulps   m0, m0, [src1q + lenq]
    mulps   m1, m1, [src1q + lenq + mmsize]
    addps   m0, m0, [src2q + lenq]
    addps   m1, m1, [src2q + lenq + mmsize]
%endif
    mova    [dstq + lenq], m0
    mova    [dstq + lenq + mmsize], m1

    sub     lenq,   2*mmsize
    jge     .loop
    RET
%endmacro

INIT_XMM sse
VECTOR_FMUL_ADD
%if HAVE_AVX_EXTERNAL
INIT_YMM avx
VECTOR_FMUL_ADD
%endif
%if HAVE_FMA3_EXTERNAL
INIT_YMM fma3
VECTOR_FMUL_ADD
%endif

;-----------------------------------------------------------------------------
; void vector_fmul_reverse(float *dst, const float *src0, const float *src1,
;                          int len)
;-----------------------------------------------------------------------------
%macro VECTOR_FMUL_REVERSE 0
cglobal vector_fmul_reverse, 4,4,2, dst, src0, src1, len
%if cpuflag(avx2)
    movaps  m2, [pd_reverse]
%endif
    lea       lenq, [lend*4 - 2*mmsize]
ALIGN 16
.loop:
%if cpuflag(avx2)
    vpermps m0, m2, [src1q]
    vpermps m1, m2, [src1q+mmsize]
%elif cpuflag(avx)
    vmovaps     xmm0, [src1q + 16]
    vinsertf128 m0, m0, [src1q], 1
    vshufps     m0, m0, m0, q0123
    vmovaps     xmm1, [src1q + mmsize + 16]
    vinsertf128 m1, m1, [src1q + mmsize], 1
    vshufps     m1, m1, m1, q0123
%else
    mova    m0, [src1q]
    mova    m1, [src1q + mmsize]
    shufps  m0, m0, q0123
    shufps  m1, m1, q0123
%endif
    mulps   m0, m0, [src0q + lenq + mmsize]
    mulps   m1, m1, [src0q + lenq]
    movaps  [dstq + lenq + mmsize], m0
    movaps  [dstq + lenq], m1
    add     src1q, 2*mmsize
    sub     lenq,  2*mmsize
    jge     .loop
    RET
%endmacro

INIT_XMM sse
VECTOR_FMUL_REVERSE
%if HAVE_AVX_EXTERNAL
INIT_YMM avx
VECTOR_FMUL_REVERSE
%endif
%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2
VECTOR_FMUL_REVERSE
%endif

; float scalarproduct_float_sse(const float *v1, const float *v2, int len)
INIT_XMM sse
cglobal scalarproduct_float, 3,3,2, v1, v2, offset
    xorps    xmm0, xmm0
    test  offsetd, offsetd
    jle .end
    shl   offsetd, 2
    add       v1q, offsetq
    add       v2q, offsetq
    neg   offsetq
.loop:
    movaps   xmm1, [v1q+offsetq]
    mulps    xmm1, [v2q+offsetq]
    addps    xmm0, xmm1
    add   offsetq, 16
    js .loop
    movhlps  xmm1, xmm0
    addps    xmm0, xmm1
    movss    xmm1, xmm0
    shufps   xmm0, xmm0, 1
    addss    xmm0, xmm1
.end:
%if ARCH_X86_64 == 0
    movss     r0m,  xmm0
    fld dword r0m
%endif
    RET

INIT_YMM fma3
cglobal scalarproduct_float, 3,5,8, v1, v2, size, len, offset
    xorps      m0, m0, m0
    test    sized, sized
    jle .end
    xor   offsetq, offsetq
    shl     sized, 2
    mov      lenq, sizeq
    cmp      lenq, 32
    jl   .l16
    cmp      lenq, 64
    jl   .l32
    xorps    m1, m1, m1
    cmp      lenq, 128
    jl   .l64
    and    lenq, ~127
    xorps    m2, m2, m2
    xorps    m3, m3, m3
.loop128:
    movups   m4, [v1q+offsetq]
    movups   m5, [v1q+offsetq + 32]
    movups   m6, [v1q+offsetq + 64]
    movups   m7, [v1q+offsetq + 96]
    fmaddps  m0, m4, [v2q+offsetq     ], m0
    fmaddps  m1, m5, [v2q+offsetq + 32], m1
    fmaddps  m2, m6, [v2q+offsetq + 64], m2
    fmaddps  m3, m7, [v2q+offsetq + 96], m3
    add   offsetq, 128
    cmp   offsetq, lenq
    jl .loop128
    addps    m0, m0, m2
    addps    m1, m1, m3
    mov      lenq, sizeq
    and      lenq, 127
    cmp      lenq, 64
    jge .l64
    addps    m0, m0, m1
    cmp      lenq, 32
    jge .l32
    vextractf128 xmm2, m0, 1
    addps    xmm0, xmm2
    cmp      lenq, 16
    jge .l16
    movhlps  xmm1, xmm0
    addps    xmm0, xmm1
    movss    xmm1, xmm0
    shufps   xmm0, xmm0, 1
    addss    xmm0, xmm1
%if ARCH_X86_64 == 0
    movss r0m, xm0
    fld dword r0m
%endif
    RET
.l64:
    and    lenq, ~63
    add    lenq, offsetq
.loop64:
    movups   m4, [v1q+offsetq]
    movups   m5, [v1q+offsetq + 32]
    fmaddps  m0, m4, [v2q+offsetq], m0
    fmaddps  m1, m5, [v2q+offsetq + 32], m1
    add   offsetq, 64
    cmp   offsetq, lenq
    jl .loop64
    addps    m0, m0, m1
    mov      lenq, sizeq
    and      lenq, 63
    cmp      lenq, 32
    jge .l32
    vextractf128 xmm2, m0, 1
    addps    xmm0, xmm2
    cmp      lenq, 16
    jge .l16
    movhlps  xmm1, xmm0
    addps    xmm0, xmm1
    movss    xmm1, xmm0
    shufps   xmm0, xmm0, 1
    addss    xmm0, xmm1
%if ARCH_X86_64 == 0
    movss r0m, xm0
    fld dword r0m
%endif
    RET
.l32:
    and    lenq, ~31
    add    lenq, offsetq
.loop32:
    movups   m4, [v1q+offsetq]
    fmaddps  m0, m4, [v2q+offsetq], m0
    add   offsetq, 32
    cmp   offsetq, lenq
    jl .loop32
    vextractf128 xmm2, m0, 1
    addps    xmm0, xmm2
    mov      lenq, sizeq
    and      lenq, 31
    cmp      lenq, 16
    jge .l16
    movhlps  xmm1, xmm0
    addps    xmm0, xmm1
    movss    xmm1, xmm0
    shufps   xmm0, xmm0, 1
    addss    xmm0, xmm1
%if ARCH_X86_64 == 0
    movss r0m, xm0
    fld dword r0m
%endif
    RET
.l16:
    and    lenq, ~15
    add    lenq, offsetq
    cmp   offsetq, lenq
    jge .reduce16
.loop16:
    movaps   xmm1, [v1q+offsetq]
    mulps    xmm1, [v2q+offsetq]
    addps    xmm0, xmm1
    add   offsetq, 16
    cmp   offsetq, lenq
    jl .loop16
.reduce16:
    movhlps  xmm1, xmm0
    addps    xmm0, xmm1
    movss    xmm1, xmm0
    shufps   xmm0, xmm0, 1
    addss    xmm0, xmm1
.end:
%if ARCH_X86_64 == 0
    movss r0m, xm0
    fld dword r0m
%endif
    RET

;---------------------------------------------------------------------------------
; double scalarproduct_double(const double *v1, const double *v2, size_t len)
;---------------------------------------------------------------------------------
%macro SCALARPRODUCT_DOUBLE 0
cglobal scalarproduct_double, 3,3,8, v1, v2, offset
    xorpd    m0, m0
    test offsetq, offsetq
    jz .end
    shl offsetq, 3
    add     v1q, offsetq
    add     v2q, offsetq
    neg offsetq
    xorpd    m1, m1
    movapd   m2, m0
    movapd   m3, m1
align 16
.loop:
    movapd   m4, [v1q+offsetq+mmsize*0]
    movapd   m5, [v1q+offsetq+mmsize*1]
    movapd   m6, [v1q+offsetq+mmsize*2]
    movapd   m7, [v1q+offsetq+mmsize*3]
%if cpuflag(fma3)
    fmaddpd  m0, m4, [v2q+offsetq+mmsize*0], m0
    fmaddpd  m1, m5, [v2q+offsetq+mmsize*1], m1
    fmaddpd  m2, m6, [v2q+offsetq+mmsize*2], m2
    fmaddpd  m3, m7, [v2q+offsetq+mmsize*3], m3
%else
    mulpd    m4, [v2q+offsetq+mmsize*0]
    mulpd    m5, [v2q+offsetq+mmsize*1]
    mulpd    m6, [v2q+offsetq+mmsize*2]
    mulpd    m7, [v2q+offsetq+mmsize*3]
    addpd    m0, m4
    addpd    m1, m5
    addpd    m2, m6
    addpd    m3, m7
%endif
    add offsetq, mmsize*4
    jl .loop
    addpd    m0, m1
    addpd    m2, m3
    addpd    m0, m2
%if mmsize == 32
    vextractf128 xm1, m0, 1
    addpd   xm0, xm1
%endif
    movhlps xm1, xm0
    addsd   xm0, xm1
.end:
%if ARCH_X86_64 == 0
    movsd   r0m, xm0
    fld qword r0m
%endif
    RET
%endmacro

INIT_XMM sse2
SCALARPRODUCT_DOUBLE
%if HAVE_AVX_EXTERNAL
INIT_YMM avx
SCALARPRODUCT_DOUBLE
%endif
%if HAVE_FMA3_EXTERNAL
INIT_YMM fma3
SCALARPRODUCT_DOUBLE
%endif

;-----------------------------------------------------------------------------
; void ff_butterflies_float(float *src0, float *src1, int len);
;-----------------------------------------------------------------------------
INIT_XMM sse
cglobal butterflies_float, 3,3,3, src0, src1, len
    shl       lend, 2
    add      src0q, lenq
    add      src1q, lenq
    neg       lenq
.loop:
    mova        m0, [src0q + lenq]
    mova        m1, [src1q + lenq]
    subps       m2, m0, m1
    addps       m0, m0, m1
    mova        [src1q + lenq], m2
    mova        [src0q + lenq], m0
    add       lenq, mmsize
    jl .loop
    RET

%if HAVE_AVX_EXTERNAL
INIT_YMM avx
cglobal butterflies_float, 3,3,6, src0, src1, len
    cmp       lend, 8
    jl      .only4
    shl       lend, 2
    add      src0q, lenq
    add      src1q, lenq
    neg       lenq
    cmp       lenq, -64
    jg     .tail32
ALIGN 16
.loop64:
    movu        m0, [src0q + lenq]
    movu        m1, [src1q + lenq]
    movu        m3, [src0q + lenq + 32]
    movu        m4, [src1q + lenq + 32]
    subps       m2, m0, m1
    addps       m0, m0, m1
    subps       m5, m3, m4
    addps       m3, m3, m4
    movu        [src1q + lenq],      m2
    movu        [src0q + lenq],      m0
    movu        [src1q + lenq + 32], m5
    movu        [src0q + lenq + 32], m3
    add       lenq, 64
    cmp       lenq, -64
    jle    .loop64
.tail32:
    cmp       lenq, -32
    jg     .tail16
    movu        m0, [src0q + lenq]
    movu        m1, [src1q + lenq]
    subps       m2, m0, m1
    addps       m0, m0, m1
    movu        [src1q + lenq], m2
    movu        [src0q + lenq], m0
    add       lenq, 32
.tail16:
    test      lenq, lenq
    jz        .end
    mova       xm0, [src0q + lenq]
    mova       xm1, [src1q + lenq]
    subps      xm2, xm0, xm1
    addps      xm0, xm0, xm1
    mova        [src1q + lenq], xm2
    mova        [src0q + lenq], xm0
.end:
    RET
.only4:
    mova       xm0, [src0q]
    mova       xm1, [src1q]
    subps      xm2, xm0, xm1
    addps      xm0, xm0, xm1
    mova    [src1q], xm2
    mova    [src0q], xm0
    RET
%endif

;=============================================================================
; AVX-512 (Skylake-X safe: F + CD + BW + DQ + VL only) Float DSP functions
; Note: INIT_ZMM maps m0..m15 -> zmm16..zmm31 (zero spills, no vzeroupper).
;       Scalar float/double args arrive in architectural xmm0 (Unix64) /
;       xmm2 (Win64), and scalar return values are written to xmm0.
;       All vector loads/stores use unaligned vmovups/vmovupd because FFmpeg
;       only guarantees 16-byte or 32-byte alignment.
;=============================================================================
%if ARCH_X86_64 && HAVE_AVX512_EXTERNAL

INIT_ZMM avx512

;-----------------------------------------------------------------------------
; void ff_vector_fmul_avx512(float *dst, const float *src0, const float *src1, int len)
;-----------------------------------------------------------------------------
cglobal vector_fmul, 4,4,2, dst, src0, src1, len
    test      lend, lend
    jle       .end
    shl       lend, 2
    add      src0q, lenq
    add      src1q, lenq
    add       dstq, lenq
    neg       lenq
    cmp       lenq, -128
    jg        .tail64
ALIGN 16
.loop128:
    vmovups     m0, [src0q + lenq]
    vmovups     m1, [src0q + lenq + 64]
    vmulps      m0, m0, [src1q + lenq]
    vmulps      m1, m1, [src1q + lenq + 64]
    vmovups     [dstq + lenq],      m0
    vmovups     [dstq + lenq + 64], m1
    add       lenq, 128
    cmp       lenq, -128
    jle       .loop128
.tail64:
    test      lenq, lenq
    jz        .end
    vmovups     m0, [src0q + lenq]
    vmulps      m0, m0, [src1q + lenq]
    vmovups     [dstq + lenq], m0
.end:
    RET

;-----------------------------------------------------------------------------
; void ff_vector_fmul_add_avx512(float *dst, const float *src0, const float *src1,
;                                const float *src2, int len)
;-----------------------------------------------------------------------------
cglobal vector_fmul_add, 5,5,4, dst, src0, src1, src2, len
    test      lend, lend
    jle       .end
    shl       lend, 2
    add      src0q, lenq
    add      src1q, lenq
    add      src2q, lenq
    add       dstq, lenq
    neg       lenq
    cmp       lenq, -128
    jg        .tail64
ALIGN 16
.loop128:
    vmovups     m0, [src0q + lenq]
    vmovups     m1, [src1q + lenq]
    vmovups     m2, [src0q + lenq + 64]
    vmovups     m3, [src1q + lenq + 64]
    vfmadd213ps m0, m1, [src2q + lenq]
    vfmadd213ps m2, m3, [src2q + lenq + 64]
    vmovups     [dstq + lenq],      m0
    vmovups     [dstq + lenq + 64], m2
    add       lenq, 128
    cmp       lenq, -128
    jle       .loop128
.tail64:
    test      lenq, lenq
    jz        .end
    vmovups     m0, [src0q + lenq]
    vmovups     m1, [src1q + lenq]
    vfmadd213ps m0, m1, [src2q + lenq]
    vmovups     [dstq + lenq], m0
.end:
    RET

;-----------------------------------------------------------------------------
; void ff_vector_fmac_scalar_avx512(float *dst, const float *src, float mul, int len)
;-----------------------------------------------------------------------------
%if UNIX64
cglobal vector_fmac_scalar, 3,3,3, dst, src, len
    vbroadcastss m0, xmm0
%else
cglobal vector_fmac_scalar, 4,4,3, dst, src, mul, len
    vbroadcastss m0, xmm2
%endif
    test      lend, lend
    jle       .end
    shl       lend, 2
    add       srcq, lenq
    add       dstq, lenq
    neg       lenq
    cmp       lenq, -128
    jg        .tail64
ALIGN 16
.loop128:
    vmovups     m1, [dstq + lenq]
    vmovups     m2, [dstq + lenq + 64]
    vfmadd231ps m1, m0, [srcq + lenq]
    vfmadd231ps m2, m0, [srcq + lenq + 64]
    vmovups     [dstq + lenq],      m1
    vmovups     [dstq + lenq + 64], m2
    add       lenq, 128
    cmp       lenq, -128
    jle       .loop128
.tail64:
    test      lenq, lenq
    jz        .end
    vmovups     m1, [dstq + lenq]
    vfmadd231ps m1, m0, [srcq + lenq]
    vmovups     [dstq + lenq], m1
.end:
    RET

;-----------------------------------------------------------------------------
; void ff_vector_fmul_scalar_avx512(float *dst, const float *src, float mul, int len)
;-----------------------------------------------------------------------------
%if UNIX64
cglobal vector_fmul_scalar, 3,3,3, dst, src, len
    vbroadcastss m0, xmm0
%else
cglobal vector_fmul_scalar, 4,4,3, dst, src, mul, len
    vbroadcastss m0, xmm2
%endif
    test      lend, lend
    jle       .end
    shl       lend, 2
    add       srcq, lenq
    add       dstq, lenq
    neg       lenq
    cmp       lenq, -128
    jg        .tail64
ALIGN 16
.loop128:
    vmulps      m1, m0, [srcq + lenq]
    vmulps      m2, m0, [srcq + lenq + 64]
    vmovups     [dstq + lenq],      m1
    vmovups     [dstq + lenq + 64], m2
    add       lenq, 128
    cmp       lenq, -128
    jle       .loop128
.tail64:
    cmp       lenq, -64
    jg        .tail32
    vmulps      m1, m0, [srcq + lenq]
    vmovups     [dstq + lenq], m1
    add       lenq, 64
.tail32:
    cmp       lenq, -32
    jg        .tail16
    vmulps     ym1, ym0, [srcq + lenq]
    vmovups     [dstq + lenq], ym1
    add       lenq, 32
.tail16:
    test      lenq, lenq
    jz        .end
    vmulps     xm1, xm0, [srcq + lenq]
    vmovups     [dstq + lenq], xm1
.end:
    RET

;-----------------------------------------------------------------------------
; void ff_vector_fmul_window_avx512(float *dst, const float *src0,
;                                   const float *src1, const float *win, int len)
;-----------------------------------------------------------------------------
cglobal vector_fmul_window, 5,6,7, dst, src0, src1, win, len, len1
    test      lend, lend
    jle       .end
    shl       lend, 2
    mov      len1q, lenq
    add      src0q, lenq
    add       dstq, lenq
    add       winq, lenq
    neg       lenq
    cmp       lenq, -64
    jg        .tail8
    vmovdqa32   m6, [pd_reverse16]
ALIGN 16
.loop16:
    sub      len1q, 64
    vmovups     m0, [winq  + lenq]
    vmovups     m4, [src0q + lenq]
    vpermps     m1, m6, [winq  + len1q]
    vpermps     m5, m6, [src1q + len1q]
    vmulps      m2, m0, m4
    vmulps      m3, m1, m4
    vfmadd231ps  m2, m1, m5
    vfnmadd231ps m3, m0, m5
    vpermps     m2, m6, m2
    vmovups     [dstq + lenq],  m3
    vmovups     [dstq + len1q], m2
    add       lenq, 64
    cmp       lenq, -64
    jle       .loop16
.tail8:
    cmp       lenq, -32
    jg        .tail4
    sub      len1q, 32
    vmovdqa32  ym6, [pd_reverse]
    vmovups    ym0, [winq  + lenq]
    vmovups    ym4, [src0q + lenq]
    vpermps    ym1, ym6, [winq  + len1q]
    vpermps    ym5, ym6, [src1q + len1q]
    vmulps     ym2, ym0, ym4
    vmulps     ym3, ym1, ym4
    vfmadd231ps  ym2, ym1, ym5
    vfnmadd231ps ym3, ym0, ym5
    vpermps    ym2, ym6, ym2
    vmovups     [dstq + lenq],  ym3
    vmovups     [dstq + len1q], ym2
    add       lenq, 32
.tail4:
    test      lenq, lenq
    jz        .end
    vmovups    xm0, [winq  + lenq]
    vmovups    xm4, [src0q + lenq]
    vmovups    xm1, [winq]
    vmovups    xm5, [src1q]
    vshufps    xm1, xm1, xm1, 0x1b
    vshufps    xm5, xm5, xm5, 0x1b
    vmulps     xm2, xm0, xm4
    vmulps     xm3, xm1, xm4
    vfmadd231ps  xm2, xm1, xm5
    vfnmadd231ps xm3, xm0, xm5
    vshufps    xm2, xm2, xm2, 0x1b
    vmovups     [dstq + lenq], xm3
    vmovups     [dstq],        xm2
.end:
    RET

;-----------------------------------------------------------------------------
; void ff_butterflies_float_avx512(float *restrict src0, float *restrict src1, int len)
;-----------------------------------------------------------------------------
cglobal butterflies_float, 3,3,6, src0, src1, len
    test      lend, lend
    jle       .end
    shl       lend, 2
    add      src0q, lenq
    add      src1q, lenq
    neg       lenq
    cmp       lenq, -128
    jg        .tail64
ALIGN 16
.loop128:
    vmovups     m0, [src0q + lenq]
    vmovups     m1, [src1q + lenq]
    vmovups     m3, [src0q + lenq + 64]
    vmovups     m4, [src1q + lenq + 64]
    vsubps      m2, m0, m1
    vaddps      m0, m0, m1
    vsubps      m5, m3, m4
    vaddps      m3, m3, m4
    vmovups     [src1q + lenq],      m2
    vmovups     [src0q + lenq],      m0
    vmovups     [src1q + lenq + 64], m5
    vmovups     [src0q + lenq + 64], m3
    add       lenq, 128
    cmp       lenq, -128
    jle       .loop128
.tail64:
    cmp       lenq, -64
    jg        .tail32
    vmovups     m0, [src0q + lenq]
    vmovups     m1, [src1q + lenq]
    vsubps      m2, m0, m1
    vaddps      m0, m0, m1
    vmovups     [src1q + lenq], m2
    vmovups     [src0q + lenq], m0
    add       lenq, 64
.tail32:
    cmp       lenq, -32
    jg        .tail16
    vmovups    ym0, [src0q + lenq]
    vmovups    ym1, [src1q + lenq]
    vsubps     ym2, ym0, ym1
    vaddps     ym0, ym0, ym1
    vmovups     [src1q + lenq], ym2
    vmovups     [src0q + lenq], ym0
    add       lenq, 32
.tail16:
    test      lenq, lenq
    jz        .end
    vmovups    xm0, [src0q + lenq]
    vmovups    xm1, [src1q + lenq]
    vsubps     xm2, xm0, xm1
    vaddps     xm0, xm0, xm1
    vmovups     [src1q + lenq], xm2
    vmovups     [src0q + lenq], xm0
.end:
    RET

;-----------------------------------------------------------------------------
; float ff_scalarproduct_float_avx512(const float *v1, const float *v2, int len)
;-----------------------------------------------------------------------------
cglobal scalarproduct_float, 3,3,8, v1, v2, len
    test      lend, lend
    jle       .zero
    vxorps      m0, m0, m0
    shl       lend, 2
    add        v1q, lenq
    add        v2q, lenq
    neg       lenq
    cmp       lenq, -256
    jg        .tail64
    vxorps      m1, m1, m1
    vxorps      m2, m2, m2
    vxorps      m3, m3, m3
ALIGN 16
.loop256:
    vmovups     m4, [v1q + lenq]
    vmovups     m5, [v1q + lenq + 64]
    vmovups     m6, [v1q + lenq + 128]
    vmovups     m7, [v1q + lenq + 192]
    vfmadd231ps m0, m4, [v2q + lenq]
    vfmadd231ps m1, m5, [v2q + lenq + 64]
    vfmadd231ps m2, m6, [v2q + lenq + 128]
    vfmadd231ps m3, m7, [v2q + lenq + 192]
    add       lenq, 256
    cmp       lenq, -256
    jle       .loop256
    vaddps      m0, m0, m2
    vaddps      m1, m1, m3
    vaddps      m0, m0, m1
.tail64:
    cmp       lenq, -64
    jg        .tail32
.loop64:
    vmovups     m4, [v1q + lenq]
    vfmadd231ps m0, m4, [v2q + lenq]
    add       lenq, 64
    cmp       lenq, -64
    jle       .loop64
.tail32:
    vextractf32x8 ym1, m0, 1
    vaddps     ym0, ym0, ym1
    cmp       lenq, -32
    jg        .tail16
    vmovups    ym4, [v1q + lenq]
    vfmadd231ps ym0, ym4, [v2q + lenq]
    add       lenq, 32
.tail16:
    vextractf32x4 xm1, ym0, 1
    vaddps     xm0, xm0, xm1
    test      lenq, lenq
    jz        .reduce
    vmovups    xm4, [v1q + lenq]
    vfmadd231ps xm0, xm4, [v2q + lenq]
.reduce:
    vmovhlps   xm1, xm0, xm0
    vaddps     xm0, xm0, xm1
    vshufps    xm1, xm0, xm0, 1
    vaddss     xmm0, xm0, xm1
    RET
.zero:
    vxorps     xmm0, xmm0, xmm0
    RET

;-----------------------------------------------------------------------------
; double ff_scalarproduct_double_avx512(const double *v1, const double *v2, size_t len)
;-----------------------------------------------------------------------------
cglobal scalarproduct_double, 3,3,8, v1, v2, len
    test      lenq, lenq
    jz        .zero
    vxorpd      m0, m0, m0
    vxorpd      m1, m1, m1
    cmp       lenq, 32
    jb        .tail16
    vxorpd      m2, m2, m2
    vxorpd      m3, m3, m3
ALIGN 16
.loop32:
    vmovupd     m4, [v1q]
    vmovupd     m5, [v1q + 64]
    vmovupd     m6, [v1q + 128]
    vmovupd     m7, [v1q + 192]
    vfmadd231pd m0, m4, [v2q]
    vfmadd231pd m1, m5, [v2q + 64]
    vfmadd231pd m2, m6, [v2q + 128]
    vfmadd231pd m3, m7, [v2q + 192]
    add        v1q, 256
    add        v2q, 256
    sub       lenq, 32
    cmp       lenq, 32
    jae       .loop32
    vaddpd      m0, m0, m2
    vaddpd      m1, m1, m3
.tail16:
    cmp       lenq, 16
    jb        .reduce
    vmovupd     m4, [v1q]
    vmovupd     m5, [v1q + 64]
    vfmadd231pd m0, m4, [v2q]
    vfmadd231pd m1, m5, [v2q + 64]
.reduce:
    vaddpd      m0, m0, m1
    vextractf64x4 ym1, m0, 1
    vaddpd     ym0, ym0, ym1
    vextractf64x2 xm1, ym0, 1
    vaddpd     xm0, xm0, xm1
    vunpckhpd  xm1, xm0, xm0
    vaddsd     xmm0, xm0, xm1
    RET
.zero:
    vxorpd     xmm0, xmm0, xmm0
    RET

%endif ; ARCH_X86_64 && HAVE_AVX512_EXTERNAL
