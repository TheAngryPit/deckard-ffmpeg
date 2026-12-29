;*****************************************************************************
;* x86-optimized functions for afir filter
;* Copyright (c) 2017 Paul B Mahol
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
; void ff_fcmul_add(float *sum, const float *t, const float *c, int len)
;------------------------------------------------------------------------------

%macro FCMUL_ADD_TAIL 0
.tail:
    test      remq, remq
    jz .last
    add         tq, remq
    add         cq, remq
    add       sumq, remq
    neg       remq
.scalar:
    movq       xm0, [tq + remq]
    movq       xm1, [cq + remq]
    movsldup   xm2, xm0
    movshdup   xm0, xm0
    mulps      xm2, xm2, xm1
    shufps     xm1, xm1, xm1, 0xb1
    mulps      xm0, xm0, xm1
    addsubps   xm2, xm2, xm0
    movq       xm0, [sumq + remq]
    addps      xm2, xm2, xm0
    movq [sumq + remq], xm2
    add       remq, 8
    jl .scalar
.last:
    movss      xm0, [tq]
    mulss      xm0, [cq]
    addss      xm0, [sumq]
    movss   [sumq], xm0
.ret:
    RET
%endmacro

%macro FCMUL_ADD 0
cglobal fcmul_add, 4,5,6, sum, t, c, len, rem
    test      lenq, lenq
    js .ret
    shl       lenq, 3
    mov       remq, lenq
    and       lenq, ~(mmsize*2 - 1)
    and       remq,  (mmsize*2 - 1)
    add         tq, lenq
    add         cq, lenq
    add       sumq, lenq
    neg       lenq
    jge .tail
ALIGN 16
.loop:
    movsldup  m0, [tq + lenq]
    movsldup  m3, [tq + lenq+mmsize]
    movaps    m1, [cq + lenq]
    movaps    m4, [cq + lenq+mmsize]
    mulps     m0, m0, m1
    mulps     m3, m3, m4
    shufps    m1, m1, m1, 0xb1
    shufps    m4, m4, m4, 0xb1
    movshdup  m2, [tq + lenq]
    movshdup  m5, [tq + lenq+mmsize]
    mulps     m2, m2, m1
    mulps     m5, m5, m4
    addsubps  m0, m0, m2
    addsubps  m3, m3, m5
    addps     m0, m0, [sumq + lenq]
    addps     m3, m3, [sumq + lenq+mmsize]
    movaps    [sumq + lenq], m0
    movaps    [sumq + lenq+mmsize], m3
    add       lenq, mmsize*2
    jl .loop
    FCMUL_ADD_TAIL
%endmacro

INIT_XMM sse3
FCMUL_ADD
INIT_YMM avx
FCMUL_ADD

%if HAVE_FMA3_EXTERNAL
INIT_YMM fma3
cglobal fcmul_add, 4,5,4, sum, t, c, len, rem
    test      lenq, lenq
    js .ret
    shl       lenq, 3
    mov       remq, lenq
    and       lenq, ~(mmsize - 1)
    and       remq,  (mmsize - 1)
    add         tq, lenq
    add         cq, lenq
    add       sumq, lenq
    neg       lenq
    jge .tail
.loop:
    movaps    m0, [tq + lenq]
    movaps    m1, [cq + lenq]
    vpermilps m3, m0, 177
    vpermilps m2, m1, 160
    vpermilps m1, m1, 245
    mulps     m1, m1, m3
    vfmaddsub132ps m0, m1, m2
    addps     m0, m0, [sumq + lenq]
    movaps    [sumq + lenq], m0
    add       lenq, mmsize
    jl .loop
    FCMUL_ADD_TAIL
%endif
