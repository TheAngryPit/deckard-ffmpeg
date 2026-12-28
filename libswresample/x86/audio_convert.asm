;******************************************************************************
;* Copyright (c) 2012 Michael Niedermayer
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
flt2pm31: times 8 dd 4.6566129e-10
flt2p31 : times 8 dd 2147483648.0
flt2p15 : times 8 dd 32768.0
flt2pm15: times 8 dd 3.0517578125e-5
pd_ffff0000: times 8 dd 0xffff0000

word_unpack_shuf : db  0, 1, 4, 5, 8, 9,12,13, 2, 3, 6, 7,10,11,14,15

SECTION .text


;to, from, a/u, log2_outsize, log_intsize, const
%macro PACK_2CH 5-7
cglobal pack_2ch_%2_to_%1_%3, 3, 4, 6, dst, src, len, src2
    mov src2q   , [srcq+gprsize]
    mov srcq    , [srcq]
    mov dstq    , [dstq]
%ifidn %3, a
    test dstq, mmsize-1
        jne pack_2ch_%2_to_%1_u_int %+ SUFFIX
    test srcq, mmsize-1
        jne pack_2ch_%2_to_%1_u_int %+ SUFFIX
    test src2q, mmsize-1
        jne pack_2ch_%2_to_%1_u_int %+ SUFFIX
%else
pack_2ch_%2_to_%1_u_int %+ SUFFIX:
%endif
    lea     srcq , [srcq  + (1<<%5)*lenq]
    lea     src2q, [src2q + (1<<%5)*lenq]
    lea     dstq , [dstq  + (2<<%4)*lenq]
    neg     lenq
    %7 m0,m1,m2,m3,m4,m5
.next:
%if %4 >= %5
    mov%3     m0, [         srcq +(1<<%5)*lenq]
    mova      m1, m0
    mov%3     m2, [         src2q+(1<<%5)*lenq]
%if %5 == 1
    punpcklwd m0, m2
    punpckhwd m1, m2
%else
    punpckldq m0, m2
    punpckhdq m1, m2
%endif
    %6 m0,m1,m2,m3,m4,m5
%else
    mov%3     m0, [         srcq +(1<<%5)*lenq]
    mov%3     m1, [mmsize + srcq +(1<<%5)*lenq]
    mov%3     m2, [         src2q+(1<<%5)*lenq]
    mov%3     m3, [mmsize + src2q+(1<<%5)*lenq]
    %6 m0,m1,m2,m3,m4,m5
    mova      m2, m0
    punpcklwd m0, m1
    punpckhwd m2, m1
    SWAP 1,2
%endif
    mov%3 [           dstq+(2<<%4)*lenq], m0
    mov%3 [  mmsize + dstq+(2<<%4)*lenq], m1
%if %4 > %5
    mov%3 [2*mmsize + dstq+(2<<%4)*lenq], m2
    mov%3 [3*mmsize + dstq+(2<<%4)*lenq], m3
    add lenq, 4*mmsize/(2<<%4)
%else
    add lenq, 2*mmsize/(2<<%4)
%endif
        jl .next
    RET
%endmacro

%macro UNPACK_2CH 5-7
cglobal unpack_2ch_%2_to_%1_%3, 3, 4, 7, dst, src, len, dst2
    mov dst2q   , [dstq+gprsize]
    mov srcq    , [srcq]
    mov dstq    , [dstq]
%ifidn %3, a
    test dstq, mmsize-1
        jne unpack_2ch_%2_to_%1_u_int %+ SUFFIX
    test srcq, mmsize-1
        jne unpack_2ch_%2_to_%1_u_int %+ SUFFIX
    test dst2q, mmsize-1
        jne unpack_2ch_%2_to_%1_u_int %+ SUFFIX
%else
unpack_2ch_%2_to_%1_u_int %+ SUFFIX:
%endif
    lea     srcq , [srcq  + (2<<%5)*lenq]
    lea     dstq , [dstq  + (1<<%4)*lenq]
    lea     dst2q, [dst2q + (1<<%4)*lenq]
    neg     lenq
    %7 m0,m1,m2,m3,m4,m5
    mova      m6, [word_unpack_shuf]
.next:
    mov%3     m0, [           srcq +(2<<%5)*lenq]
    mov%3     m2, [  mmsize + srcq +(2<<%5)*lenq]
%if %5 == 1
%ifidn SUFFIX, _ssse3
    pshufb    m0, m6
    mova      m1, m0
    pshufb    m2, m6
    punpcklqdq m0,m2
    punpckhqdq m1,m2
%else
    mova      m1, m0
    punpcklwd m0,m2
    punpckhwd m1,m2

    mova      m2, m0
    punpcklwd m0,m1
    punpckhwd m2,m1

    mova      m1, m0
    punpcklwd m0,m2
    punpckhwd m1,m2
%endif
%else
    mova      m1, m0
    shufps    m0, m2, 10001000b
    shufps    m1, m2, 11011101b
%endif
%if %4 < %5
    mov%3     m2, [2*mmsize + srcq +(2<<%5)*lenq]
    mova      m3, m2
    mov%3     m4, [3*mmsize + srcq +(2<<%5)*lenq]
    shufps    m2, m4, 10001000b
    shufps    m3, m4, 11011101b
    SWAP 1,2
%endif
    %6 m0,m1,m2,m3,m4,m5
    mov%3 [           dstq+(1<<%4)*lenq], m0
%if %4 > %5
    mov%3 [          dst2q+(1<<%4)*lenq], m2
    mov%3 [ mmsize +  dstq+(1<<%4)*lenq], m1
    mov%3 [ mmsize + dst2q+(1<<%4)*lenq], m3
    add lenq, 2*mmsize/(1<<%4)
%else
    mov%3 [          dst2q+(1<<%4)*lenq], m1
    add lenq, mmsize/(1<<%4)
%endif
        jl .next
    RET
%endmacro

%macro CONV 5-7
cglobal %2_to_%1_%3, 3, 3, 6, dst, src, len
    mov srcq    , [srcq]
    mov dstq    , [dstq]
%ifidn %3, a
    test dstq, mmsize-1
        jne %2_to_%1_u_int %+ SUFFIX
    test srcq, mmsize-1
        jne %2_to_%1_u_int %+ SUFFIX
%else
%2_to_%1_u_int %+ SUFFIX:
%endif
    lea     srcq , [srcq  + (1<<%5)*lenq]
    lea     dstq , [dstq  + (1<<%4)*lenq]
    neg     lenq
    %7 m0,m1,m2,m3,m4,m5
.next:
    mov%3     m0, [           srcq +(1<<%5)*lenq]
    mov%3     m1, [  mmsize + srcq +(1<<%5)*lenq]
%if %4 < %5
    mov%3     m2, [2*mmsize + srcq +(1<<%5)*lenq]
    mov%3     m3, [3*mmsize + srcq +(1<<%5)*lenq]
%endif
    %6 m0,m1,m2,m3,m4,m5
    mov%3 [           dstq+(1<<%4)*lenq], m0
    mov%3 [  mmsize + dstq+(1<<%4)*lenq], m1
%if %4 > %5
    mov%3 [2*mmsize + dstq+(1<<%4)*lenq], m2
    mov%3 [3*mmsize + dstq+(1<<%4)*lenq], m3
    add lenq, 4*mmsize/(1<<%4)
%else
    add lenq, 2*mmsize/(1<<%4)
%endif
        jl .next
    RET
%endmacro

%macro PACK_6CH 8
cglobal pack_6ch_%2_to_%1_%3, 2, 8, %6, dst, src, src1, src2, src3, src4, src5, len
%if ARCH_X86_64
    mov     lend, r2d
%else
    %define lend dword r2m
%endif
    mov    src1q, [srcq+1*gprsize]
    mov    src2q, [srcq+2*gprsize]
    mov    src3q, [srcq+3*gprsize]
    mov    src4q, [srcq+4*gprsize]
    mov    src5q, [srcq+5*gprsize]
    mov     srcq, [srcq]
    mov     dstq, [dstq]
%ifidn %3, a
    test dstq, mmsize-1
        jne pack_6ch_%2_to_%1_u_int %+ SUFFIX
    test srcq, mmsize-1
        jne pack_6ch_%2_to_%1_u_int %+ SUFFIX
    test src1q, mmsize-1
        jne pack_6ch_%2_to_%1_u_int %+ SUFFIX
    test src2q, mmsize-1
        jne pack_6ch_%2_to_%1_u_int %+ SUFFIX
    test src3q, mmsize-1
        jne pack_6ch_%2_to_%1_u_int %+ SUFFIX
    test src4q, mmsize-1
        jne pack_6ch_%2_to_%1_u_int %+ SUFFIX
    test src5q, mmsize-1
        jne pack_6ch_%2_to_%1_u_int %+ SUFFIX
%else
pack_6ch_%2_to_%1_u_int %+ SUFFIX:
%endif
    sub    src1q, srcq
    sub    src2q, srcq
    sub    src3q, srcq
    sub    src4q, srcq
    sub    src5q, srcq
    %8 x,x,x,x,m7,x
.loop:
    mov%3     m0, [srcq      ]
    mov%3     m1, [srcq+src1q]
    mov%3     m2, [srcq+src2q]
    mov%3     m3, [srcq+src3q]
    mov%3     m4, [srcq+src4q]
    mov%3     m5, [srcq+src5q]
    SBUTTERFLYPS 0, 1, 6
    SBUTTERFLYPS 2, 3, 6
    SBUTTERFLYPS 4, 5, 6

%if cpuflag(avx)
    blendps   m6, m4, m0, 1100b
%else
    movaps    m6, m4
    shufps    m4, m0, q3210
    SWAP 4,6
%endif
    movlhps   m0, m2
    movhlps   m4, m2
%if cpuflag(avx)
    blendps   m2, m5, m1, 1100b
%else
    movaps    m2, m5
    shufps    m5, m1, q3210
    SWAP 2,5
%endif
    movlhps   m1, m3
    movhlps   m5, m3

    %7 m0,m6,x,x,m7,m3
    %7 m4,m1,x,x,m7,m3
    %7 m2,m5,x,x,m7,m3

    mov %+ %3 %+ ps [dstq   ], m0
    mov %+ %3 %+ ps [dstq+16], m6
    mov %+ %3 %+ ps [dstq+32], m4
    mov %+ %3 %+ ps [dstq+48], m1
    mov %+ %3 %+ ps [dstq+64], m2
    mov %+ %3 %+ ps [dstq+80], m5
    add      srcq, mmsize
    add      dstq, mmsize*6
    sub      lend, mmsize/4
    jg .loop
    RET
%endmacro

%macro UNPACK_6CH 8
cglobal unpack_6ch_%2_to_%1_%3, 2, 8, %6, dst, src, dst1, dst2, dst3, dst4, dst5, len
%if ARCH_X86_64
    mov     lend, r2d
%else
    %define lend dword r2m
%endif
    mov    dst1q, [dstq+1*gprsize]
    mov    dst2q, [dstq+2*gprsize]
    mov    dst3q, [dstq+3*gprsize]
    mov    dst4q, [dstq+4*gprsize]
    mov    dst5q, [dstq+5*gprsize]
    mov     dstq, [dstq]
    mov     srcq, [srcq]
%ifidn %3, a
    test dstq, mmsize-1
        jne unpack_6ch_%2_to_%1_u_int %+ SUFFIX
    test srcq, mmsize-1
        jne unpack_6ch_%2_to_%1_u_int %+ SUFFIX
    test dst1q, mmsize-1
        jne unpack_6ch_%2_to_%1_u_int %+ SUFFIX
    test dst2q, mmsize-1
        jne unpack_6ch_%2_to_%1_u_int %+ SUFFIX
    test dst3q, mmsize-1
        jne unpack_6ch_%2_to_%1_u_int %+ SUFFIX
    test dst4q, mmsize-1
        jne unpack_6ch_%2_to_%1_u_int %+ SUFFIX
    test dst5q, mmsize-1
        jne unpack_6ch_%2_to_%1_u_int %+ SUFFIX
%else
unpack_6ch_%2_to_%1_u_int %+ SUFFIX:
%endif
    sub    dst1q, dstq
    sub    dst2q, dstq
    sub    dst3q, dstq
    sub    dst4q, dstq
    sub    dst5q, dstq
    %8 x,x,x,x,m7,x
.loop:
    mov%3     m0, [srcq   ]
    mov%3     m1, [srcq+16]
    mov%3     m2, [srcq+32]
    mov%3     m3, [srcq+48]
    mov%3     m4, [srcq+64]
    mov%3     m5, [srcq+80]

    SBUTTERFLYPS 0, 3, 6
    SBUTTERFLYPS 1, 4, 6
    SBUTTERFLYPS 2, 5, 6
    SBUTTERFLYPS 0, 4, 6
    SBUTTERFLYPS 3, 2, 6
    SBUTTERFLYPS 1, 5, 6
    SWAP 1, 4
    SWAP 2, 3

    %7 m0,m1,x,x,m7,m6
    %7 m2,m3,x,x,m7,m6
    %7 m4,m5,x,x,m7,m6

    mov %+ %3 %+ ps [dstq      ], m0
    mov %+ %3 %+ ps [dstq+dst1q], m1
    mov %+ %3 %+ ps [dstq+dst2q], m2
    mov %+ %3 %+ ps [dstq+dst3q], m3
    mov %+ %3 %+ ps [dstq+dst4q], m4
    mov %+ %3 %+ ps [dstq+dst5q], m5

    add      srcq, mmsize*6
    add      dstq, mmsize
    sub      lend, mmsize/4
    jg .loop
    RET
%endmacro

%define PACK_8CH_GPRS (10 * ARCH_X86_64) + ((6 + HAVE_ALIGNED_STACK) * ARCH_X86_32)

%macro PACK_8CH 8
cglobal pack_8ch_%2_to_%1_%3, 2, PACK_8CH_GPRS, %6, ARCH_X86_32*48, dst, src, len, src1, src2, src3, src4, src5, src6, src7
    mov     dstq, [dstq]
%if ARCH_X86_32
    DEFINE_ARGS dst, src, src2, src3, src4, src5, src6
    %define lend dword r2m
    %define src1q r0q
    %define src1m dword [rsp+32]
%if HAVE_ALIGNED_STACK == 0
    DEFINE_ARGS dst, src, src2, src3, src5, src6
    %define src4q r0q
    %define src4m dword [rsp+36]
%endif
    %define src7q r0q
    %define src7m dword [rsp+40]
    mov     dstm, dstq
%endif
    mov    src7q, [srcq+7*gprsize]
    mov    src6q, [srcq+6*gprsize]
%if ARCH_X86_32
    mov    src7m, src7q
%endif
    mov    src5q, [srcq+5*gprsize]
    mov    src4q, [srcq+4*gprsize]
    mov    src3q, [srcq+3*gprsize]
%if ARCH_X86_32 && HAVE_ALIGNED_STACK == 0
    mov    src4m, src4q
%endif
    mov    src2q, [srcq+2*gprsize]
    mov    src1q, [srcq+1*gprsize]
    mov     srcq, [srcq]
%ifidn %3, a
%if ARCH_X86_32
    test dstmp, mmsize-1
%else
    test dstq, mmsize-1
%endif
        jne pack_8ch_%2_to_%1_u_int %+ SUFFIX
    test srcq, mmsize-1
        jne pack_8ch_%2_to_%1_u_int %+ SUFFIX
    test src1q, mmsize-1
        jne pack_8ch_%2_to_%1_u_int %+ SUFFIX
    test src2q, mmsize-1
        jne pack_8ch_%2_to_%1_u_int %+ SUFFIX
    test src3q, mmsize-1
        jne pack_8ch_%2_to_%1_u_int %+ SUFFIX
%if ARCH_X86_32 && HAVE_ALIGNED_STACK == 0
    test src4m, mmsize-1
%else
    test src4q, mmsize-1
%endif
        jne pack_8ch_%2_to_%1_u_int %+ SUFFIX
    test src5q, mmsize-1
        jne pack_8ch_%2_to_%1_u_int %+ SUFFIX
    test src6q, mmsize-1
        jne pack_8ch_%2_to_%1_u_int %+ SUFFIX
%if ARCH_X86_32
    test src7m, mmsize-1
%else
    test src7q, mmsize-1
%endif
        jne pack_8ch_%2_to_%1_u_int %+ SUFFIX
%else
pack_8ch_%2_to_%1_u_int %+ SUFFIX:
%endif
    sub    src1q, srcq
    sub    src2q, srcq
    sub    src3q, srcq
%if ARCH_X86_64 || HAVE_ALIGNED_STACK
    sub    src4q, srcq
%else
    sub    src4m, srcq
%endif
    sub    src5q, srcq
    sub    src6q, srcq
%if ARCH_X86_64
    sub    src7q, srcq
%else
    mov src1m, src1q
    sub src7m, srcq
%endif

%if ARCH_X86_64
    %8 x,x,x,x,m9,x
%elifidn %1, int32
    %define m9 [flt2p31]
%else
    %define m9 [flt2pm31]
%endif

.loop:
    mov%3     m0, [srcq      ]
    mov%3     m1, [srcq+src1q]
    mov%3     m2, [srcq+src2q]
%if ARCH_X86_32 && HAVE_ALIGNED_STACK == 0
    mov    src4q, src4m
%endif
    mov%3     m3, [srcq+src3q]
    mov%3     m4, [srcq+src4q]
    mov%3     m5, [srcq+src5q]
%if ARCH_X86_32
    mov    src7q, src7m
%endif
    mov%3     m6, [srcq+src6q]
    mov%3     m7, [srcq+src7q]

%if ARCH_X86_64
    TRANSPOSE8x4D 0, 1, 2, 3, 4, 5, 6, 7, 8

    %7 m0,m1,x,x,m9,m8
    %7 m2,m3,x,x,m9,m8
    %7 m4,m5,x,x,m9,m8
    %7 m6,m7,x,x,m9,m8

    mov%3 [dstq], m0
%else
    mov     dstq, dstm

    TRANSPOSE8x4D 0, 1, 2, 3, 4, 5, 6, 7, [rsp], [rsp+16], 1

    %7 m0,m1,x,x,m9,m2
    mova     m2, [rsp]
    mov%3   [dstq], m0
    %7 m2,m3,x,x,m9,m0
    %7 m4,m5,x,x,m9,m0
    %7 m6,m7,x,x,m9,m0

%endif

    mov%3 [dstq+16],  m1
    mov%3 [dstq+32],  m2
    mov%3 [dstq+48],  m3
    mov%3 [dstq+64],  m4
    mov%3 [dstq+80],  m5
    mov%3 [dstq+96],  m6
    mov%3 [dstq+112], m7

    add      srcq, mmsize
    add      dstq, mmsize*8
%if ARCH_X86_32
    mov      dstm, dstq
    mov      src1q, src1m
%endif
    sub      lend, mmsize/4
    jg .loop
    RET
%endmacro

%macro INT16_TO_INT32_N 6
    pxor      m2, m2
    pxor      m3, m3
    punpcklwd m2, m1
    punpckhwd m3, m1
    SWAP 4,0
    pxor      m0, m0
    pxor      m1, m1
    punpcklwd m0, m4
    punpckhwd m1, m4
%endmacro

%macro INT32_TO_INT16_N 6
    psrad     m0, 16
    psrad     m1, 16
    psrad     m2, 16
    psrad     m3, 16
    packssdw  m0, m1
    packssdw  m2, m3
    SWAP 1,2
%endmacro

%macro INT32_TO_FLOAT_INIT 6
    mova      %5, [flt2pm31]
%endmacro
%macro INT32_TO_FLOAT_N 6
    cvtdq2ps  %1, %1
    cvtdq2ps  %2, %2
    mulps %1, %1, %5
    mulps %2, %2, %5
%endmacro

%macro FLOAT_TO_INT32_INIT 6
    mova      %5, [flt2p31]
%endmacro
%macro FLOAT_TO_INT32_N 6
    mulps %1, %5
    mulps %2, %5
    cvtps2dq  %6, %1
    cmpps %1, %1, %5, 5
    paddd %1, %6
    cvtps2dq  %6, %2
    cmpps %2, %2, %5, 5
    paddd %2, %6
%endmacro

%macro INT16_TO_FLOAT_INIT 6
    mova      m5, [flt2pm31]
%endmacro
%macro INT16_TO_FLOAT_N 6
    INT16_TO_INT32_N %1,%2,%3,%4,%5,%6
    cvtdq2ps  m0, m0
    cvtdq2ps  m1, m1
    cvtdq2ps  m2, m2
    cvtdq2ps  m3, m3
    mulps m0, m0, m5
    mulps m1, m1, m5
    mulps m2, m2, m5
    mulps m3, m3, m5
%endmacro

%macro FLOAT_TO_INT16_INIT 6
    mova      m5, [flt2p15]
%endmacro
%macro FLOAT_TO_INT16_N 6
    mulps m0, m5
    mulps m1, m5
    mulps m2, m5
    mulps m3, m5
    cvtps2dq  m0, m0
    cvtps2dq  m1, m1
    packssdw  m0, m1
    cvtps2dq  m1, m2
    cvtps2dq  m3, m3
    packssdw  m1, m3
%endmacro

%macro NOP_N 0-6
%endmacro

INIT_XMM sse
PACK_6CH float, float, u, 2, 2, 7, NOP_N, NOP_N
PACK_6CH float, float, a, 2, 2, 7, NOP_N, NOP_N

UNPACK_6CH float, float, u, 2, 2, 7, NOP_N, NOP_N
UNPACK_6CH float, float, a, 2, 2, 7, NOP_N, NOP_N

INIT_XMM sse2
CONV int32, int16, u, 2, 1, INT16_TO_INT32_N, NOP_N
CONV int32, int16, a, 2, 1, INT16_TO_INT32_N, NOP_N
CONV int16, int32, u, 1, 2, INT32_TO_INT16_N, NOP_N
CONV int16, int32, a, 1, 2, INT32_TO_INT16_N, NOP_N

PACK_2CH int16, int16, u, 1, 1, NOP_N, NOP_N
PACK_2CH int16, int16, a, 1, 1, NOP_N, NOP_N
PACK_2CH int32, int32, u, 2, 2, NOP_N, NOP_N
PACK_2CH int32, int32, a, 2, 2, NOP_N, NOP_N
PACK_2CH int32, int16, u, 2, 1, INT16_TO_INT32_N, NOP_N
PACK_2CH int32, int16, a, 2, 1, INT16_TO_INT32_N, NOP_N
PACK_2CH int16, int32, u, 1, 2, INT32_TO_INT16_N, NOP_N
PACK_2CH int16, int32, a, 1, 2, INT32_TO_INT16_N, NOP_N

UNPACK_2CH int16, int16, u, 1, 1, NOP_N, NOP_N
UNPACK_2CH int16, int16, a, 1, 1, NOP_N, NOP_N
UNPACK_2CH int32, int32, u, 2, 2, NOP_N, NOP_N
UNPACK_2CH int32, int32, a, 2, 2, NOP_N, NOP_N
UNPACK_2CH int32, int16, u, 2, 1, INT16_TO_INT32_N, NOP_N
UNPACK_2CH int32, int16, a, 2, 1, INT16_TO_INT32_N, NOP_N
UNPACK_2CH int16, int32, u, 1, 2, INT32_TO_INT16_N, NOP_N
UNPACK_2CH int16, int32, a, 1, 2, INT32_TO_INT16_N, NOP_N

CONV float, int32, u, 2, 2, INT32_TO_FLOAT_N, INT32_TO_FLOAT_INIT
CONV float, int32, a, 2, 2, INT32_TO_FLOAT_N, INT32_TO_FLOAT_INIT
CONV int32, float, u, 2, 2, FLOAT_TO_INT32_N, FLOAT_TO_INT32_INIT
CONV int32, float, a, 2, 2, FLOAT_TO_INT32_N, FLOAT_TO_INT32_INIT
CONV float, int16, u, 2, 1, INT16_TO_FLOAT_N, INT16_TO_FLOAT_INIT
CONV float, int16, a, 2, 1, INT16_TO_FLOAT_N, INT16_TO_FLOAT_INIT
CONV int16, float, u, 1, 2, FLOAT_TO_INT16_N, FLOAT_TO_INT16_INIT
CONV int16, float, a, 1, 2, FLOAT_TO_INT16_N, FLOAT_TO_INT16_INIT

PACK_2CH float, int32, u, 2, 2, INT32_TO_FLOAT_N, INT32_TO_FLOAT_INIT
PACK_2CH float, int32, a, 2, 2, INT32_TO_FLOAT_N, INT32_TO_FLOAT_INIT
PACK_2CH int32, float, u, 2, 2, FLOAT_TO_INT32_N, FLOAT_TO_INT32_INIT
PACK_2CH int32, float, a, 2, 2, FLOAT_TO_INT32_N, FLOAT_TO_INT32_INIT
PACK_2CH float, int16, u, 2, 1, INT16_TO_FLOAT_N, INT16_TO_FLOAT_INIT
PACK_2CH float, int16, a, 2, 1, INT16_TO_FLOAT_N, INT16_TO_FLOAT_INIT
PACK_2CH int16, float, u, 1, 2, FLOAT_TO_INT16_N, FLOAT_TO_INT16_INIT
PACK_2CH int16, float, a, 1, 2, FLOAT_TO_INT16_N, FLOAT_TO_INT16_INIT

UNPACK_2CH float, int32, u, 2, 2, INT32_TO_FLOAT_N, INT32_TO_FLOAT_INIT
UNPACK_2CH float, int32, a, 2, 2, INT32_TO_FLOAT_N, INT32_TO_FLOAT_INIT
UNPACK_2CH int32, float, u, 2, 2, FLOAT_TO_INT32_N, FLOAT_TO_INT32_INIT
UNPACK_2CH int32, float, a, 2, 2, FLOAT_TO_INT32_N, FLOAT_TO_INT32_INIT
UNPACK_2CH float, int16, u, 2, 1, INT16_TO_FLOAT_N, INT16_TO_FLOAT_INIT
UNPACK_2CH float, int16, a, 2, 1, INT16_TO_FLOAT_N, INT16_TO_FLOAT_INIT
UNPACK_2CH int16, float, u, 1, 2, FLOAT_TO_INT16_N, FLOAT_TO_INT16_INIT
UNPACK_2CH int16, float, a, 1, 2, FLOAT_TO_INT16_N, FLOAT_TO_INT16_INIT

PACK_6CH float, int32, u, 2, 2, 8, INT32_TO_FLOAT_N, INT32_TO_FLOAT_INIT
PACK_6CH float, int32, a, 2, 2, 8, INT32_TO_FLOAT_N, INT32_TO_FLOAT_INIT
PACK_6CH int32, float, u, 2, 2, 8, FLOAT_TO_INT32_N, FLOAT_TO_INT32_INIT
PACK_6CH int32, float, a, 2, 2, 8, FLOAT_TO_INT32_N, FLOAT_TO_INT32_INIT

UNPACK_6CH float, int32, u, 2, 2, 8, INT32_TO_FLOAT_N, INT32_TO_FLOAT_INIT
UNPACK_6CH float, int32, a, 2, 2, 8, INT32_TO_FLOAT_N, INT32_TO_FLOAT_INIT
UNPACK_6CH int32, float, u, 2, 2, 8, FLOAT_TO_INT32_N, FLOAT_TO_INT32_INIT
UNPACK_6CH int32, float, a, 2, 2, 8, FLOAT_TO_INT32_N, FLOAT_TO_INT32_INIT

PACK_8CH float, float, u, 2, 2, 9, NOP_N, NOP_N
PACK_8CH float, float, a, 2, 2, 9, NOP_N, NOP_N

PACK_8CH float, int32, u, 2, 2, 10, INT32_TO_FLOAT_N, INT32_TO_FLOAT_INIT
PACK_8CH float, int32, a, 2, 2, 10, INT32_TO_FLOAT_N, INT32_TO_FLOAT_INIT
PACK_8CH int32, float, u, 2, 2, 10, FLOAT_TO_INT32_N, FLOAT_TO_INT32_INIT
PACK_8CH int32, float, a, 2, 2, 10, FLOAT_TO_INT32_N, FLOAT_TO_INT32_INIT

INIT_XMM ssse3
UNPACK_2CH int16, int16, u, 1, 1, NOP_N, NOP_N
UNPACK_2CH int16, int16, a, 1, 1, NOP_N, NOP_N
UNPACK_2CH int32, int16, u, 2, 1, INT16_TO_INT32_N, NOP_N
UNPACK_2CH int32, int16, a, 2, 1, INT16_TO_INT32_N, NOP_N
UNPACK_2CH float, int16, u, 2, 1, INT16_TO_FLOAT_N, INT16_TO_FLOAT_INIT
UNPACK_2CH float, int16, a, 2, 1, INT16_TO_FLOAT_N, INT16_TO_FLOAT_INIT

%if HAVE_AVX_EXTERNAL
INIT_XMM avx
PACK_6CH float, float, u, 2, 2, 8, NOP_N, NOP_N
PACK_6CH float, float, a, 2, 2, 8, NOP_N, NOP_N

UNPACK_6CH float, float, u, 2, 2, 8, NOP_N, NOP_N
UNPACK_6CH float, float, a, 2, 2, 8, NOP_N, NOP_N

PACK_6CH float, int32, u, 2, 2, 8, INT32_TO_FLOAT_N, INT32_TO_FLOAT_INIT
PACK_6CH float, int32, a, 2, 2, 8, INT32_TO_FLOAT_N, INT32_TO_FLOAT_INIT
PACK_6CH int32, float, u, 2, 2, 8, FLOAT_TO_INT32_N, FLOAT_TO_INT32_INIT
PACK_6CH int32, float, a, 2, 2, 8, FLOAT_TO_INT32_N, FLOAT_TO_INT32_INIT

UNPACK_6CH float, int32, u, 2, 2, 8, INT32_TO_FLOAT_N, INT32_TO_FLOAT_INIT
UNPACK_6CH float, int32, a, 2, 2, 8, INT32_TO_FLOAT_N, INT32_TO_FLOAT_INIT
UNPACK_6CH int32, float, u, 2, 2, 8, FLOAT_TO_INT32_N, FLOAT_TO_INT32_INIT
UNPACK_6CH int32, float, a, 2, 2, 8, FLOAT_TO_INT32_N, FLOAT_TO_INT32_INIT

PACK_8CH float, float, u, 2, 2, 9, NOP_N, NOP_N
PACK_8CH float, float, a, 2, 2, 9, NOP_N, NOP_N

PACK_8CH float, int32, u, 2, 2, 10, INT32_TO_FLOAT_N, INT32_TO_FLOAT_INIT
PACK_8CH float, int32, a, 2, 2, 10, INT32_TO_FLOAT_N, INT32_TO_FLOAT_INIT
PACK_8CH int32, float, u, 2, 2, 10, FLOAT_TO_INT32_N, FLOAT_TO_INT32_INIT
PACK_8CH int32, float, a, 2, 2, 10, FLOAT_TO_INT32_N, FLOAT_TO_INT32_INIT

INIT_YMM avx
CONV float, int32, u, 2, 2, INT32_TO_FLOAT_N, INT32_TO_FLOAT_INIT
CONV float, int32, a, 2, 2, INT32_TO_FLOAT_N, INT32_TO_FLOAT_INIT
%endif

%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2
CONV int32, float, u, 2, 2, FLOAT_TO_INT32_N, FLOAT_TO_INT32_INIT
CONV int32, float, a, 2, 2, FLOAT_TO_INT32_N, FLOAT_TO_INT32_INIT

%if ARCH_X86_64

;------------------------------------------------------------------------------
; 1-channel / same-layout AVX2 conversions (len is always a multiple of 16)
;------------------------------------------------------------------------------

cglobal int16_to_int32_a, 3, 3, 2, dst, src, len
    movsxdifnidn lenq, lend
    mov     srcq, [srcq]
    mov     dstq, [dstq]
    lea     srcq, [srcq + 2*lenq]
    lea     dstq, [dstq + 4*lenq]
    neg     lenq
.next:
    vpmovzxwd m0, [srcq + 2*lenq]
    vpmovzxwd m1, [srcq + 2*lenq + 16]
    vpslld    m0, m0, 16
    vpslld    m1, m1, 16
    vmovdqu   [dstq + 4*lenq],      m0
    vmovdqu   [dstq + 4*lenq + 32], m1
    add     lenq, 16
    jl .next
    RET

cglobal int32_to_int16_a, 3, 3, 2, dst, src, len
    movsxdifnidn lenq, lend
    mov     srcq, [srcq]
    mov     dstq, [dstq]
    lea     srcq, [srcq + 4*lenq]
    lea     dstq, [dstq + 2*lenq]
    neg     lenq
.next:
    vmovdqu   m0, [srcq + 4*lenq]
    vmovdqu   m1, [srcq + 4*lenq + 32]
    vpsrad    m0, m0, 16
    vpsrad    m1, m1, 16
    vpackssdw m0, m0, m1
    vpermq    m0, m0, 0xd8
    vmovdqu   [dstq + 2*lenq], m0
    add     lenq, 16
    jl .next
    RET

cglobal int16_to_float_a, 3, 3, 3, dst, src, len
    movsxdifnidn lenq, lend
    mov     srcq, [srcq]
    mov     dstq, [dstq]
    lea     srcq, [srcq + 2*lenq]
    lea     dstq, [dstq + 4*lenq]
    neg     lenq
    vmovaps   m2, [flt2pm15]
.next:
    vpmovsxwd m0, [srcq + 2*lenq]
    vpmovsxwd m1, [srcq + 2*lenq + 16]
    vcvtdq2ps m0, m0
    vcvtdq2ps m1, m1
    vmulps    m0, m0, m2
    vmulps    m1, m1, m2
    vmovups   [dstq + 4*lenq],      m0
    vmovups   [dstq + 4*lenq + 32], m1
    add     lenq, 16
    jl .next
    RET

cglobal float_to_int16_a, 3, 3, 3, dst, src, len
    movsxdifnidn lenq, lend
    mov     srcq, [srcq]
    mov     dstq, [dstq]
    lea     srcq, [srcq + 4*lenq]
    lea     dstq, [dstq + 2*lenq]
    neg     lenq
    vmovaps   m2, [flt2p15]
.next:
    vmulps    m0, m2, [srcq + 4*lenq]
    vmulps    m1, m2, [srcq + 4*lenq + 32]
    vcvtps2dq m0, m0
    vcvtps2dq m1, m1
    vpackssdw m0, m0, m1
    vpermq    m0, m0, 0xd8
    vmovdqu   [dstq + 2*lenq], m0
    add     lenq, 16
    jl .next
    RET

;------------------------------------------------------------------------------
; 2-channel stereo PACK_2CH AVX2 conversions (len is always a multiple of 16)
;------------------------------------------------------------------------------

cglobal pack_2ch_int16_to_int16_a, 3, 4, 4, dst, src, len, src2
    movsxdifnidn lenq, lend
    mov    src2q, [srcq + gprsize]
    mov     srcq, [srcq]
    mov     dstq, [dstq]
    lea     srcq, [srcq  + 2*lenq]
    lea    src2q, [src2q + 2*lenq]
    lea     dstq, [dstq  + 4*lenq]
    neg     lenq
.next:
    vmovdqu    m0, [srcq  + 2*lenq]
    vmovdqu    m1, [src2q + 2*lenq]
    vpunpcklwd m2, m0, m1
    vpunpckhwd m3, m0, m1
    vperm2i128 m0, m2, m3, 0x20
    vperm2i128 m1, m2, m3, 0x31
    vmovdqu    [dstq + 4*lenq],      m0
    vmovdqu    [dstq + 4*lenq + 32], m1
    add      lenq, 16
    jl .next
    RET

cglobal pack_2ch_int32_to_int32_a, 3, 4, 4, dst, src, len, src2
    movsxdifnidn lenq, lend
    mov    src2q, [srcq + gprsize]
    mov     srcq, [srcq]
    mov     dstq, [dstq]
    lea     srcq, [srcq  + 4*lenq]
    lea    src2q, [src2q + 4*lenq]
    lea     dstq, [dstq  + 8*lenq]
    neg     lenq
.next:
    vmovdqu      m0, [srcq  + 4*lenq]
    vmovdqu      m1, [src2q + 4*lenq]
    vpunpckldq   m2, m0, m1
    vpunpckhdq   m3, m0, m1
    vperm2i128   m0, m2, m3, 0x20
    vperm2i128   m1, m2, m3, 0x31
    vmovdqu      [dstq + 8*lenq],      m0
    vmovdqu      [dstq + 8*lenq + 32], m1
    vmovdqu      m0, [srcq  + 4*lenq + 32]
    vmovdqu      m1, [src2q + 4*lenq + 32]
    vpunpckldq   m2, m0, m1
    vpunpckhdq   m3, m0, m1
    vperm2i128   m0, m2, m3, 0x20
    vperm2i128   m1, m2, m3, 0x31
    vmovdqu      [dstq + 8*lenq + 64], m0
    vmovdqu      [dstq + 8*lenq + 96], m1
    add        lenq, 16
    jl .next
    RET

cglobal pack_2ch_int16_to_int32_a, 3, 4, 4, dst, src, len, src2
    movsxdifnidn lenq, lend
    mov    src2q, [srcq + gprsize]
    mov     srcq, [srcq]
    mov     dstq, [dstq]
    lea     srcq, [srcq  + 2*lenq]
    lea    src2q, [src2q + 2*lenq]
    lea     dstq, [dstq  + 8*lenq]
    neg     lenq
.next:
    vmovdqu    xm0, [srcq  + 2*lenq]
    vmovdqu    xm1, [src2q + 2*lenq]
    vpunpcklwd xm2, xm0, xm1
    vpunpckhwd xm3, xm0, xm1
    vpmovzxwd   m0, xm2
    vpmovzxwd   m1, xm3
    vpslld      m0, m0, 16
    vpslld      m1, m1, 16
    vmovdqu    [dstq + 8*lenq],      m0
    vmovdqu    [dstq + 8*lenq + 32], m1
    add      lenq, 8
    jl .next
    RET

cglobal pack_2ch_int32_to_int16_a, 3, 4, 4, dst, src, len, src2
    movsxdifnidn lenq, lend
    mov    src2q, [srcq + gprsize]
    mov     srcq, [srcq]
    mov     dstq, [dstq]
    lea     srcq, [srcq  + 4*lenq]
    lea    src2q, [src2q + 4*lenq]
    lea     dstq, [dstq  + 4*lenq]
    neg     lenq
.next:
    vmovdqu    m0, [srcq  + 4*lenq]
    vmovdqu    m1, [src2q + 4*lenq]
    vpsrad     m0, m0, 16
    vpsrad     m1, m1, 16
    vpunpckldq m2, m0, m1
    vpunpckhdq m3, m0, m1
    vpackssdw  m0, m2, m3
    vmovdqu    [dstq + 4*lenq], m0
    vmovdqu    m0, [srcq  + 4*lenq + 32]
    vmovdqu    m1, [src2q + 4*lenq + 32]
    vpsrad     m0, m0, 16
    vpsrad     m1, m1, 16
    vpunpckldq m2, m0, m1
    vpunpckhdq m3, m0, m1
    vpackssdw  m0, m2, m3
    vmovdqu    [dstq + 4*lenq + 32], m0
    add      lenq, 16
    jl .next
    RET

cglobal pack_2ch_int32_to_float_a, 3, 4, 5, dst, src, len, src2
    movsxdifnidn lenq, lend
    mov    src2q, [srcq + gprsize]
    mov     srcq, [srcq]
    mov     dstq, [dstq]
    lea     srcq, [srcq  + 4*lenq]
    lea    src2q, [src2q + 4*lenq]
    lea     dstq, [dstq  + 8*lenq]
    neg     lenq
    vmovaps    m4, [flt2pm31]
.next:
    vcvtdq2ps  m0, [srcq  + 4*lenq]
    vcvtdq2ps  m1, [src2q + 4*lenq]
    vmulps     m0, m0, m4
    vmulps     m1, m1, m4
    vunpcklps  m2, m0, m1
    vunpckhps  m3, m0, m1
    vperm2f128 m0, m2, m3, 0x20
    vperm2f128 m1, m2, m3, 0x31
    vmovups    [dstq + 8*lenq],      m0
    vmovups    [dstq + 8*lenq + 32], m1
    add      lenq, 8
    jl .next
    RET

cglobal pack_2ch_float_to_int32_a, 3, 4, 6, dst, src, len, src2
    movsxdifnidn lenq, lend
    mov    src2q, [srcq + gprsize]
    mov     srcq, [srcq]
    mov     dstq, [dstq]
    lea     srcq, [srcq  + 4*lenq]
    lea    src2q, [src2q + 4*lenq]
    lea     dstq, [dstq  + 8*lenq]
    neg     lenq
    vmovaps    m4, [flt2p31]
.next:
    vmulps     m0, m4, [srcq  + 4*lenq]
    vmulps     m1, m4, [src2q + 4*lenq]
    vcvtps2dq  m5, m0
    vcmpps     m0, m0, m4, 5
    vpaddd     m0, m0, m5
    vcvtps2dq  m5, m1
    vcmpps     m1, m1, m4, 5
    vpaddd     m1, m1, m5
    vpunpckldq m2, m0, m1
    vpunpckhdq m3, m0, m1
    vperm2i128 m0, m2, m3, 0x20
    vperm2i128 m1, m2, m3, 0x31
    vmovdqu    [dstq + 8*lenq],      m0
    vmovdqu    [dstq + 8*lenq + 32], m1
    add      lenq, 8
    jl .next
    RET

cglobal pack_2ch_int16_to_float_a, 3, 4, 5, dst, src, len, src2
    movsxdifnidn lenq, lend
    mov    src2q, [srcq + gprsize]
    mov     srcq, [srcq]
    mov     dstq, [dstq]
    lea     srcq, [srcq  + 2*lenq]
    lea    src2q, [src2q + 2*lenq]
    lea     dstq, [dstq  + 8*lenq]
    neg     lenq
    vmovaps    m4, [flt2pm15]
.next:
    vmovdqu    xm0, [srcq  + 2*lenq]
    vmovdqu    xm1, [src2q + 2*lenq]
    vpunpcklwd xm2, xm0, xm1
    vpunpckhwd xm3, xm0, xm1
    vpmovsxwd   m0, xm2
    vpmovsxwd   m1, xm3
    vcvtdq2ps   m0, m0
    vcvtdq2ps   m1, m1
    vmulps      m0, m0, m4
    vmulps      m1, m1, m4
    vmovups    [dstq + 8*lenq],      m0
    vmovups    [dstq + 8*lenq + 32], m1
    add      lenq, 8
    jl .next
    RET

cglobal pack_2ch_float_to_int16_a, 3, 4, 5, dst, src, len, src2
    movsxdifnidn lenq, lend
    mov    src2q, [srcq + gprsize]
    mov     srcq, [srcq]
    mov     dstq, [dstq]
    lea     srcq, [srcq  + 4*lenq]
    lea    src2q, [src2q + 4*lenq]
    lea     dstq, [dstq  + 4*lenq]
    neg     lenq
    vmovaps    m4, [flt2p15]
.next:
    vmulps     m0, m4, [srcq  + 4*lenq]
    vmulps     m1, m4, [src2q + 4*lenq]
    vcvtps2dq  m0, m0
    vcvtps2dq  m1, m1
    vpunpckldq m2, m0, m1
    vpunpckhdq m3, m0, m1
    vpackssdw  m0, m2, m3
    vmovdqu    [dstq + 4*lenq], m0
    vmulps     m0, m4, [srcq  + 4*lenq + 32]
    vmulps     m1, m4, [src2q + 4*lenq + 32]
    vcvtps2dq  m0, m0
    vcvtps2dq  m1, m1
    vpunpckldq m2, m0, m1
    vpunpckhdq m3, m0, m1
    vpackssdw  m0, m2, m3
    vmovdqu    [dstq + 4*lenq + 32], m0
    add      lenq, 16
    jl .next
    RET

;------------------------------------------------------------------------------
; 2-channel stereo UNPACK_2CH AVX2 conversions (len is always a multiple of 16)
;------------------------------------------------------------------------------

cglobal unpack_2ch_int16_to_int16_a, 3, 4, 5, dst, src, len, dst2
    movsxdifnidn lenq, lend
    mov    dst2q, [dstq + gprsize]
    mov     srcq, [srcq]
    mov     dstq, [dstq]
    lea     srcq, [srcq  + 4*lenq]
    lea     dstq, [dstq  + 2*lenq]
    lea    dst2q, [dst2q + 2*lenq]
    neg     lenq
    vbroadcasti128 m4, [word_unpack_shuf]
.next:
    vmovdqu    m0, [srcq + 4*lenq]
    vmovdqu    m1, [srcq + 4*lenq + 32]
    vpshufb    m0, m0, m4
    vpshufb    m1, m1, m4
    vpunpcklqdq m2, m0, m1
    vpunpckhqdq m3, m0, m1
    vpermq     m2, m2, 0xd8
    vpermq     m3, m3, 0xd8
    vmovdqu    [dstq  + 2*lenq], m2
    vmovdqu    [dst2q + 2*lenq], m3
    add      lenq, 16
    jl .next
    RET

cglobal unpack_2ch_int32_to_int32_a, 3, 4, 4, dst, src, len, dst2
    movsxdifnidn lenq, lend
    mov    dst2q, [dstq + gprsize]
    mov     srcq, [srcq]
    mov     dstq, [dstq]
    lea     srcq, [srcq  + 8*lenq]
    lea     dstq, [dstq  + 4*lenq]
    lea    dst2q, [dst2q + 4*lenq]
    neg     lenq
.next:
    vmovups    m0, [srcq + 8*lenq]
    vmovups    m1, [srcq + 8*lenq + 32]
    vshufps    m2, m0, m1, 0x88
    vshufps    m3, m0, m1, 0xdd
    vpermq     m2, m2, 0xd8
    vpermq     m3, m3, 0xd8
    vmovups    [dstq  + 4*lenq], m2
    vmovups    [dst2q + 4*lenq], m3
    add      lenq, 8
    jl .next
    RET

cglobal unpack_2ch_int16_to_int32_a, 3, 4, 3, dst, src, len, dst2
    movsxdifnidn lenq, lend
    mov    dst2q, [dstq + gprsize]
    mov     srcq, [srcq]
    mov     dstq, [dstq]
    lea     srcq, [srcq  + 4*lenq]
    lea     dstq, [dstq  + 4*lenq]
    lea    dst2q, [dst2q + 4*lenq]
    neg     lenq
    vmovdqa    m2, [pd_ffff0000]
.next:
    vmovdqu    m0, [srcq + 4*lenq]
    vpslld     m1, m0, 16
    vpand      m0, m0, m2
    vmovdqu    [dstq  + 4*lenq], m1
    vmovdqu    [dst2q + 4*lenq], m0
    add      lenq, 8
    jl .next
    RET

cglobal unpack_2ch_int32_to_int16_a, 3, 4, 6, dst, src, len, dst2
    movsxdifnidn lenq, lend
    mov    dst2q, [dstq + gprsize]
    mov     srcq, [srcq]
    mov     dstq, [dstq]
    lea     srcq, [srcq  + 8*lenq]
    lea     dstq, [dstq  + 2*lenq]
    lea    dst2q, [dst2q + 2*lenq]
    neg     lenq
.next:
    vmovdqu    m0, [srcq + 8*lenq +  0]
    vmovdqu    m1, [srcq + 8*lenq + 64]
    vperm2i128 m2, m0, m1, 0x20
    vperm2i128 m3, m0, m1, 0x31
    vshufps    m4, m2, m3, 0x88
    vshufps    m5, m2, m3, 0xdd
    vmovdqu    m0, [srcq + 8*lenq + 32]
    vmovdqu    m1, [srcq + 8*lenq + 96]
    vperm2i128 m2, m0, m1, 0x20
    vperm2i128 m3, m0, m1, 0x31
    vshufps    m0, m2, m3, 0x88
    vshufps    m1, m2, m3, 0xdd
    vpsrad     m4, m4, 16
    vpsrad     m0, m0, 16
    vpsrad     m5, m5, 16
    vpsrad     m1, m1, 16
    vpackssdw  m4, m4, m0
    vpackssdw  m5, m5, m1
    vmovdqu    [dstq  + 2*lenq], m4
    vmovdqu    [dst2q + 2*lenq], m5
    add      lenq, 16
    jl .next
    RET

cglobal unpack_2ch_int32_to_float_a, 3, 4, 5, dst, src, len, dst2
    movsxdifnidn lenq, lend
    mov    dst2q, [dstq + gprsize]
    mov     srcq, [srcq]
    mov     dstq, [dstq]
    lea     srcq, [srcq  + 8*lenq]
    lea     dstq, [dstq  + 4*lenq]
    lea    dst2q, [dst2q + 4*lenq]
    neg     lenq
    vmovaps    m4, [flt2pm31]
.next:
    vmovups    m0, [srcq + 8*lenq]
    vmovups    m1, [srcq + 8*lenq + 32]
    vshufps    m2, m0, m1, 0x88
    vshufps    m3, m0, m1, 0xdd
    vpermq     m2, m2, 0xd8
    vpermq     m3, m3, 0xd8
    vcvtdq2ps  m2, m2
    vcvtdq2ps  m3, m3
    vmulps     m2, m2, m4
    vmulps     m3, m3, m4
    vmovups    [dstq  + 4*lenq], m2
    vmovups    [dst2q + 4*lenq], m3
    add      lenq, 8
    jl .next
    RET

cglobal unpack_2ch_float_to_int32_a, 3, 4, 6, dst, src, len, dst2
    movsxdifnidn lenq, lend
    mov    dst2q, [dstq + gprsize]
    mov     srcq, [srcq]
    mov     dstq, [dstq]
    lea     srcq, [srcq  + 8*lenq]
    lea     dstq, [dstq  + 4*lenq]
    lea    dst2q, [dst2q + 4*lenq]
    neg     lenq
    vmovaps    m4, [flt2p31]
.next:
    vmovups    m0, [srcq + 8*lenq]
    vmovups    m1, [srcq + 8*lenq + 32]
    vshufps    m2, m0, m1, 0x88
    vshufps    m3, m0, m1, 0xdd
    vpermq     m2, m2, 0xd8
    vpermq     m3, m3, 0xd8
    vmulps     m2, m2, m4
    vmulps     m3, m3, m4
    vcvtps2dq  m5, m2
    vcmpps     m2, m2, m4, 5
    vpaddd     m2, m2, m5
    vcvtps2dq  m5, m3
    vcmpps     m3, m3, m4, 5
    vpaddd     m3, m3, m5
    vmovdqu    [dstq  + 4*lenq], m2
    vmovdqu    [dst2q + 4*lenq], m3
    add      lenq, 8
    jl .next
    RET

cglobal unpack_2ch_int16_to_float_a, 3, 4, 4, dst, src, len, dst2
    movsxdifnidn lenq, lend
    mov    dst2q, [dstq + gprsize]
    mov     srcq, [srcq]
    mov     dstq, [dstq]
    lea     srcq, [srcq  + 4*lenq]
    lea     dstq, [dstq  + 4*lenq]
    lea    dst2q, [dst2q + 4*lenq]
    neg     lenq
    vmovdqa    m2, [pd_ffff0000]
    vmovaps    m3, [flt2pm31]
.next:
    vmovdqu    m0, [srcq + 4*lenq]
    vpslld     m1, m0, 16
    vpand      m0, m0, m2
    vcvtdq2ps  m1, m1
    vcvtdq2ps  m0, m0
    vmulps     m1, m1, m3
    vmulps     m0, m0, m3
    vmovups    [dstq  + 4*lenq], m1
    vmovups    [dst2q + 4*lenq], m0
    add      lenq, 8
    jl .next
    RET

cglobal unpack_2ch_float_to_int16_a, 3, 4, 7, dst, src, len, dst2
    movsxdifnidn lenq, lend
    mov    dst2q, [dstq + gprsize]
    mov     srcq, [srcq]
    mov     dstq, [dstq]
    lea     srcq, [srcq  + 8*lenq]
    lea     dstq, [dstq  + 2*lenq]
    lea    dst2q, [dst2q + 2*lenq]
    neg     lenq
    vmovaps    m6, [flt2p15]
.next:
    vmovups    m0, [srcq + 8*lenq +  0]
    vmovups    m1, [srcq + 8*lenq + 64]
    vperm2f128 m2, m0, m1, 0x20
    vperm2f128 m3, m0, m1, 0x31
    vshufps    m4, m2, m3, 0x88
    vshufps    m5, m2, m3, 0xdd
    vmovups    m0, [srcq + 8*lenq + 32]
    vmovups    m1, [srcq + 8*lenq + 96]
    vperm2f128 m2, m0, m1, 0x20
    vperm2f128 m3, m0, m1, 0x31
    vshufps    m0, m2, m3, 0x88
    vshufps    m1, m2, m3, 0xdd
    vmulps     m4, m4, m6
    vmulps     m0, m0, m6
    vmulps     m5, m5, m6
    vmulps     m1, m1, m6
    vcvtps2dq  m4, m4
    vcvtps2dq  m0, m0
    vcvtps2dq  m5, m5
    vcvtps2dq  m1, m1
    vpackssdw  m4, m4, m0
    vpackssdw  m5, m5, m1
    vmovdqu    [dstq  + 2*lenq], m4
    vmovdqu    [dst2q + 2*lenq], m5
    add      lenq, 16
    jl .next
    RET

;------------------------------------------------------------------------------
; 6-channel (5.1) PACK_6CH / UNPACK_6CH AVX2 (8 frames/iter)
;------------------------------------------------------------------------------

%macro PACK_6CH_AVX2 5
cglobal pack_6ch_%2_to_%1_a, 2, 8, %3, dst, src, src1, src2, src3, src4, src5, len
    mov     lend, r2d
    mov    src1q, [srcq + 1*gprsize]
    mov    src2q, [srcq + 2*gprsize]
    mov    src3q, [srcq + 3*gprsize]
    mov    src4q, [srcq + 4*gprsize]
    mov    src5q, [srcq + 5*gprsize]
    mov     srcq, [srcq]
    mov     dstq, [dstq]
    sub    src1q, srcq
    sub    src2q, srcq
    sub    src3q, srcq
    sub    src4q, srcq
    sub    src5q, srcq
    %5 x,x,x,x,m9,x
.loop:
    vmovups    m0, [srcq        ]
    vmovups    m1, [srcq + src1q]
    vmovups    m2, [srcq + src2q]
    vmovups    m3, [srcq + src3q]
    vmovups    m4, [srcq + src4q]
    vmovups    m5, [srcq + src5q]

    vunpcklps  m6, m0, m1
    vunpckhps  m0, m0, m1
    vunpcklps  m7, m2, m3
    vunpckhps  m2, m2, m3
    vunpcklps  m8, m4, m5
    vunpckhps  m4, m4, m5

    vunpcklpd  m1, m6, m7
    vblendps   m3, m8, m6, 0xcc
    vunpckhpd  m5, m7, m8
    vunpcklpd  m6, m0, m2
    vblendps   m7, m4, m0, 0xcc
    vunpckhpd  m8, m2, m4

    %4 m1, m3, x, x, m9, m0
    %4 m5, m6, x, x, m9, m0
    %4 m7, m8, x, x, m9, m0

    vmovups      [dstq +   0], xm1
    vmovups      [dstq +  16], xm3
    vmovups      [dstq +  32], xm5
    vmovups      [dstq +  48], xm6
    vmovups      [dstq +  64], xm7
    vmovups      [dstq +  80], xm8
    vextractf128 [dstq +  96], m1, 1
    vextractf128 [dstq + 112], m3, 1
    vextractf128 [dstq + 128], m5, 1
    vextractf128 [dstq + 144], m6, 1
    vextractf128 [dstq + 160], m7, 1
    vextractf128 [dstq + 176], m8, 1

    add      srcq, 32
    add      dstq, 192
    sub      lend, 8
    jg .loop
    RET
%endmacro

%macro UNPACK_6CH_AVX2 5
cglobal unpack_6ch_%2_to_%1_a, 2, 8, %3, dst, src, dst1, dst2, dst3, dst4, dst5, len
    mov     lend, r2d
    mov    dst1q, [dstq + 1*gprsize]
    mov    dst2q, [dstq + 2*gprsize]
    mov    dst3q, [dstq + 3*gprsize]
    mov    dst4q, [dstq + 4*gprsize]
    mov    dst5q, [dstq + 5*gprsize]
    mov     dstq, [dstq]
    mov     srcq, [srcq]
    sub    dst1q, dstq
    sub    dst2q, dstq
    sub    dst3q, dstq
    sub    dst4q, dstq
    sub    dst5q, dstq
    %5 x,x,x,x,m9,x
.loop:
    vmovups     xm0, [srcq +   0]
    vinsertf128  m0, m0, [srcq +  96], 1
    vmovups     xm1, [srcq +  16]
    vinsertf128  m1, m1, [srcq + 112], 1
    vmovups     xm2, [srcq +  32]
    vinsertf128  m2, m2, [srcq + 128], 1
    vmovups     xm3, [srcq +  48]
    vinsertf128  m3, m3, [srcq + 144], 1
    vmovups     xm4, [srcq +  64]
    vinsertf128  m4, m4, [srcq + 160], 1
    vmovups     xm5, [srcq +  80]
    vinsertf128  m5, m5, [srcq + 176], 1

    vunpcklps   m6, m0, m3
    vunpckhps   m0, m0, m3
    vunpcklps   m7, m1, m4
    vunpckhps   m1, m1, m4
    vunpcklps   m8, m2, m5
    vunpckhps   m2, m2, m5

    vunpcklps   m3, m6, m1
    vunpckhps   m4, m6, m1
    vunpcklps   m5, m0, m8
    vunpckhps   m0, m0, m8
    vunpcklps   m1, m7, m2
    vunpckhps   m2, m7, m2

    %4 m3, m4, x, x, m9, m6
    %4 m5, m0, x, x, m9, m6
    %4 m1, m2, x, x, m9, m6

    vmovups [dstq        ], m3
    vmovups [dstq + dst1q], m4
    vmovups [dstq + dst2q], m5
    vmovups [dstq + dst3q], m0
    vmovups [dstq + dst4q], m1
    vmovups [dstq + dst5q], m2

    add      srcq, 192
    add      dstq, 32
    sub      lend, 8
    jg .loop
    RET
%endmacro

PACK_6CH_AVX2   float, float,  9, NOP_N,           NOP_N
PACK_6CH_AVX2   float, int32, 10, INT32_TO_FLOAT_N, INT32_TO_FLOAT_INIT
PACK_6CH_AVX2   int32, float, 10, FLOAT_TO_INT32_N, FLOAT_TO_INT32_INIT

UNPACK_6CH_AVX2 float, float,  9, NOP_N,           NOP_N
UNPACK_6CH_AVX2 float, int32, 10, INT32_TO_FLOAT_N, INT32_TO_FLOAT_INIT
UNPACK_6CH_AVX2 int32, float, 10, FLOAT_TO_INT32_N, FLOAT_TO_INT32_INIT

;------------------------------------------------------------------------------
; 8-channel (7.1) PACK_8CH AVX2 (8 frames/iter = 8x8 transpose)
;------------------------------------------------------------------------------

%macro PACK_8CH_AVX2 5
cglobal pack_8ch_%2_to_%1_a, 2, 10, %3, dst, src, len, src1, src2, src3, src4, src5, src6, src7
    mov     dstq, [dstq]
    mov    src7q, [srcq + 7*gprsize]
    mov    src6q, [srcq + 6*gprsize]
    mov    src5q, [srcq + 5*gprsize]
    mov    src4q, [srcq + 4*gprsize]
    mov    src3q, [srcq + 3*gprsize]
    mov    src2q, [srcq + 2*gprsize]
    mov    src1q, [srcq + 1*gprsize]
    mov     srcq, [srcq]
    sub    src1q, srcq
    sub    src2q, srcq
    sub    src3q, srcq
    sub    src4q, srcq
    sub    src5q, srcq
    sub    src6q, srcq
    sub    src7q, srcq
    %5 x,x,x,x,m12,x
.loop:
    vmovups    m0, [srcq        ]
    vmovups    m1, [srcq + src1q]
    vmovups    m2, [srcq + src2q]
    vmovups    m3, [srcq + src3q]
    vmovups    m4, [srcq + src4q]
    vmovups    m5, [srcq + src5q]
    vmovups    m6, [srcq + src6q]
    vmovups    m7, [srcq + src7q]

    %4 m0, m1, x, x, m12, m8
    %4 m2, m3, x, x, m12, m8
    %4 m4, m5, x, x, m12, m8
    %4 m6, m7, x, x, m12, m8

    vunpcklps  m8, m0, m1
    vunpckhps  m9, m0, m1
    vunpcklps m10, m2, m3
    vunpckhps m11, m2, m3
    vshufps    m0, m8,  m10, 0x44
    vshufps    m1, m8,  m10, 0xee
    vshufps    m2, m9,  m11, 0x44
    vshufps    m3, m9,  m11, 0xee

    vunpcklps  m8, m4, m5
    vunpckhps  m9, m4, m5
    vunpcklps m10, m6, m7
    vunpckhps m11, m6, m7
    vshufps    m4, m8,  m10, 0x44
    vshufps    m5, m8,  m10, 0xee
    vshufps    m6, m9,  m11, 0x44
    vshufps    m7, m9,  m11, 0xee

    vmovups      [dstq +   0], xm0
    vmovups      [dstq +  16], xm4
    vmovups      [dstq +  32], xm1
    vmovups      [dstq +  48], xm5
    vmovups      [dstq +  64], xm2
    vmovups      [dstq +  80], xm6
    vmovups      [dstq +  96], xm3
    vmovups      [dstq + 112], xm7
    vextractf128 [dstq + 128], m0, 1
    vextractf128 [dstq + 144], m4, 1
    vextractf128 [dstq + 160], m1, 1
    vextractf128 [dstq + 176], m5, 1
    vextractf128 [dstq + 192], m2, 1
    vextractf128 [dstq + 208], m6, 1
    vextractf128 [dstq + 224], m3, 1
    vextractf128 [dstq + 240], m7, 1

    add      srcq, 32
    add      dstq, 256
    sub      lend, 8
    jg .loop
    RET
%endmacro

PACK_8CH_AVX2 float, float, 12, NOP_N,           NOP_N
PACK_8CH_AVX2 float, int32, 13, INT32_TO_FLOAT_N, INT32_TO_FLOAT_INIT
PACK_8CH_AVX2 int32, float, 13, FLOAT_TO_INT32_N, FLOAT_TO_INT32_INIT

;------------------------------------------------------------------------------
; 8-channel (7.1) UNPACK_8CH AVX2 (8 frames/iter = 8x8 transpose + exact tail)
;------------------------------------------------------------------------------

%macro UNPACK_8CH_AVX2 5
cglobal unpack_8ch_%2_to_%1_a, 3, 10, %3, dst, src, len, dst1, dst2, dst3, dst4, dst5, dst6, dst7
    test     lend, lend
    jle .done
    mov     srcq, [srcq]
    mov    dst7q, [dstq + 7*gprsize]
    mov    dst6q, [dstq + 6*gprsize]
    mov    dst5q, [dstq + 5*gprsize]
    mov    dst4q, [dstq + 4*gprsize]
    mov    dst3q, [dstq + 3*gprsize]
    mov    dst2q, [dstq + 2*gprsize]
    mov    dst1q, [dstq + 1*gprsize]
    mov     dstq, [dstq]
    sub    dst1q, dstq
    sub    dst2q, dstq
    sub    dst3q, dstq
    sub    dst4q, dstq
    sub    dst5q, dstq
    sub    dst6q, dstq
    sub    dst7q, dstq
    %5 x,x,x,x,m12,x
    sub     lend, 8
    jl .tail_scalar
    align 16
.loop:
    vmovups     xm0, [srcq +   0]
    vinsertf128  m0, m0, [srcq + 128], 1
    vmovups     xm1, [srcq +  32]
    vinsertf128  m1, m1, [srcq + 160], 1
    vmovups     xm2, [srcq +  64]
    vinsertf128  m2, m2, [srcq + 192], 1
    vmovups     xm3, [srcq +  96]
    vinsertf128  m3, m3, [srcq + 224], 1

    vmovups     xm4, [srcq +  16]
    vinsertf128  m4, m4, [srcq + 144], 1
    vmovups     xm5, [srcq +  48]
    vinsertf128  m5, m5, [srcq + 176], 1
    vmovups     xm6, [srcq +  80]
    vinsertf128  m6, m6, [srcq + 208], 1
    vmovups     xm7, [srcq + 112]
    vinsertf128  m7, m7, [srcq + 240], 1

    vunpcklps    m8, m0, m1
    vunpckhps    m9, m0, m1
    vunpcklps   m10, m2, m3
    vunpckhps   m11, m2, m3
    vshufps      m0, m8,  m10, 0x44
    vshufps      m1, m8,  m10, 0xee
    vshufps      m2, m9,  m11, 0x44
    vshufps      m3, m9,  m11, 0xee

    vunpcklps    m8, m4, m5
    vunpckhps    m9, m4, m5
    vunpcklps   m10, m6, m7
    vunpckhps   m11, m6, m7
    vshufps      m4, m8,  m10, 0x44
    vshufps      m5, m8,  m10, 0xee
    vshufps      m6, m9,  m11, 0x44
    vshufps      m7, m9,  m11, 0xee

    %4 m0, m1, x, x, m12, m8
    %4 m2, m3, x, x, m12, m8
    %4 m4, m5, x, x, m12, m8
    %4 m6, m7, x, x, m12, m8

    vmovups [dstq        ], m0
    vmovups [dstq + dst1q], m1
    vmovups [dstq + dst2q], m2
    vmovups [dstq + dst3q], m3
    vmovups [dstq + dst4q], m4
    vmovups [dstq + dst5q], m5
    vmovups [dstq + dst6q], m6
    vmovups [dstq + dst7q], m7

    add      srcq, 256
    add      dstq, 32
    sub      lend, 8
    jge .loop
.tail_scalar:
    add      lend, 8
    jle .done
    vpxor      m1, m1, m1
.scalar:
    vmovups    m0, [srcq]
    %4 m0, m1, x, x, m12, m8
    vmovss       [dstq        ], xm0
    vpextrd      [dstq + dst1q], xm0, 1
    vpextrd      [dstq + dst2q], xm0, 2
    vpextrd      [dstq + dst3q], xm0, 3
    vextractf128 xm2, m0, 1
    vmovss       [dstq + dst4q], xm2
    vpextrd      [dstq + dst5q], xm2, 1
    vpextrd      [dstq + dst6q], xm2, 2
    vpextrd      [dstq + dst7q], xm2, 3
    add      srcq, 32
    add      dstq, 4
    dec      lend
    jg .scalar
.done:
    RET
%endmacro

UNPACK_8CH_AVX2 float, float, 12, NOP_N,           NOP_N
UNPACK_8CH_AVX2 float, int32, 13, INT32_TO_FLOAT_N, INT32_TO_FLOAT_INIT
UNPACK_8CH_AVX2 int32, float, 13, FLOAT_TO_INT32_N, FLOAT_TO_INT32_INIT

;------------------------------------------------------------------------------
; 6-channel (5.1) S16P<->S16 & FLTP->S16 AVX2 conversions (arbitrary len >= 0)
;------------------------------------------------------------------------------

cglobal pack_6ch_int16_to_int16_a, 3, 9, 11, dst, src, len, src1, src2, src3, src4, src5, tmp
    test     lend, lend
    jle .done
    mov     src1q, [srcq + 1*gprsize]
    mov     src2q, [srcq + 2*gprsize]
    mov     src3q, [srcq + 3*gprsize]
    mov     src4q, [srcq + 4*gprsize]
    mov     src5q, [srcq + 5*gprsize]
    mov      srcq, [srcq]
    mov      dstq, [dstq]
    sub     src1q, srcq
    sub     src2q, srcq
    sub     src3q, srcq
    sub     src4q, srcq
    sub     src5q, srcq
    sub      lend, 16
    jl .tail8
    align 16
.loop16:
    vmovdqu      m0, [srcq        ]
    vmovdqu      m1, [srcq + src1q]
    vmovdqu      m2, [srcq + src2q]
    vmovdqu      m3, [srcq + src3q]
    vmovdqu      m4, [srcq + src4q]
    vmovdqu      m5, [srcq + src5q]

    vpunpcklwd   m6, m0, m1
    vpunpckhwd   m0, m0, m1
    vpunpcklwd   m7, m2, m3
    vpunpckhwd   m2, m2, m3
    vpunpcklwd   m8, m4, m5
    vpunpckhwd   m4, m4, m5

    vpunpckldq   m1, m6, m7
    vpunpckhdq   m3, m6, m7
    vshufps      m5, m8, m1, 0xe4
    vshufps      m9, m1, m5, 0x84
    vshufps     m10, m5, m3, 0x47
    vshufps      m8, m8, m3, 0xee
    vpshufd      m8, m8, 0x78

    vmovdqu      [dstq +   0], xm9
    vmovdqu      [dstq +  16], xm10
    vmovdqu      [dstq +  32], xm8
    vextracti128 [dstq +  96], m9,  1
    vextracti128 [dstq + 112], m10, 1
    vextracti128 [dstq + 128], m8,  1

    vpunpckldq   m1, m0, m2
    vpunpckhdq   m3, m0, m2
    vshufps      m5, m4, m1, 0xe4
    vshufps      m9, m1, m5, 0x84
    vshufps     m10, m5, m3, 0x47
    vshufps      m4, m4, m3, 0xee
    vpshufd      m4, m4, 0x78

    vmovdqu      [dstq +  48], xm9
    vmovdqu      [dstq +  64], xm10
    vmovdqu      [dstq +  80], xm4
    vextracti128 [dstq + 144], m9,  1
    vextracti128 [dstq + 160], m10, 1
    vextracti128 [dstq + 176], m4,  1

    add      srcq, 32
    add      dstq, 192
    sub      lend, 16
    jge .loop16
.tail8:
    add      lend, 8
    jl .tail_scalar
    vmovdqu     xm0, [srcq        ]
    vmovdqu     xm1, [srcq + src1q]
    vmovdqu     xm2, [srcq + src2q]
    vmovdqu     xm3, [srcq + src3q]
    vmovdqu     xm4, [srcq + src4q]
    vmovdqu     xm5, [srcq + src5q]

    vpunpcklwd  xm6, xm0, xm1
    vpunpckhwd  xm0, xm0, xm1
    vpunpcklwd  xm7, xm2, xm3
    vpunpckhwd  xm2, xm2, xm3
    vpunpcklwd  xm8, xm4, xm5
    vpunpckhwd  xm4, xm4, xm5

    vpunpckldq  xm1, xm6, xm7
    vpunpckhdq  xm3, xm6, xm7
    vshufps     xm5, xm8, xm1, 0xe4
    vshufps     xm9, xm1, xm5, 0x84
    vshufps    xm10, xm5, xm3, 0x47
    vshufps     xm8, xm8, xm3, 0xee
    vpshufd     xm8, xm8, 0x78
    vmovdqu     [dstq +  0], xm9
    vmovdqu     [dstq + 16], xm10
    vmovdqu     [dstq + 32], xm8

    vpunpckldq  xm1, xm0, xm2
    vpunpckhdq  xm3, xm0, xm2
    vshufps     xm5, xm4, xm1, 0xe4
    vshufps     xm9, xm1, xm5, 0x84
    vshufps    xm10, xm5, xm3, 0x47
    vshufps     xm4, xm4, xm3, 0xee
    vpshufd     xm4, xm4, 0x78
    vmovdqu     [dstq + 48], xm9
    vmovdqu     [dstq + 64], xm10
    vmovdqu     [dstq + 80], xm4

    add      srcq, 16
    add      dstq, 96
    sub      lend, 8
.tail_scalar:
    add      lend, 8
    jle .done
.scalar:
    movzx    tmpd, word [srcq        ]
    mov   [dstq +  0], tmpw
    movzx    tmpd, word [srcq + src1q]
    mov   [dstq +  2], tmpw
    movzx    tmpd, word [srcq + src2q]
    mov   [dstq +  4], tmpw
    movzx    tmpd, word [srcq + src3q]
    mov   [dstq +  6], tmpw
    movzx    tmpd, word [srcq + src4q]
    mov   [dstq +  8], tmpw
    movzx    tmpd, word [srcq + src5q]
    mov   [dstq + 10], tmpw
    add      srcq, 2
    add      dstq, 12
    dec      lend
    jg .scalar
.done:
    RET

cglobal unpack_6ch_int16_to_int16_a, 3, 9, 13, dst, src, len, dst1, dst2, dst3, dst4, dst5, tmp
    test     lend, lend
    jle .done
    mov     dst1q, [dstq + 1*gprsize]
    mov     dst2q, [dstq + 2*gprsize]
    mov     dst3q, [dstq + 3*gprsize]
    mov     dst4q, [dstq + 4*gprsize]
    mov     dst5q, [dstq + 5*gprsize]
    mov      dstq, [dstq]
    mov      srcq, [srcq]
    sub     dst1q, dstq
    sub     dst2q, dstq
    sub     dst3q, dstq
    sub     dst4q, dstq
    sub     dst5q, dstq
    vbroadcasti128 m12, [word_unpack_shuf]
    sub      lend, 16
    jl .tail8
    align 16
.loop16:
    vmovdqu     xm0, [srcq +   0]
    vinserti128  m0, m0, [srcq +  96], 1
    vmovdqu     xm1, [srcq +  16]
    vinserti128  m1, m1, [srcq + 112], 1
    vmovdqu     xm2, [srcq +  32]
    vinserti128  m2, m2, [srcq + 128], 1

    vshufps      m6, m1, m2, 0x9e
    vshufps      m7, m0, m1, 0x4c
    vshufps      m8, m0, m1, 0x49
    vshufps      m3, m7, m6, 0x84
    vshufps      m4, m8, m6, 0xd8
    vshufps      m5, m8, m2, 0xcd

    vmovdqu     xm0, [srcq +  48]
    vinserti128  m0, m0, [srcq + 144], 1
    vmovdqu     xm1, [srcq +  64]
    vinserti128  m1, m1, [srcq + 160], 1
    vmovdqu     xm2, [srcq +  80]
    vinserti128  m2, m2, [srcq + 176], 1

    vshufps      m6, m1, m2, 0x9e
    vshufps      m7, m0, m1, 0x4c
    vshufps      m8, m0, m1, 0x49
    vshufps      m9, m7, m6, 0x84
    vshufps     m10, m8, m6, 0xd8
    vshufps     m11, m8, m2, 0xcd

    vpshufb      m3,  m3, m12
    vpshufb      m9,  m9, m12
    vpunpcklqdq  m0,  m3,  m9
    vpunpckhqdq  m1,  m3,  m9
    vpshufb      m4,  m4, m12
    vpshufb     m10, m10, m12
    vpunpcklqdq  m2,  m4, m10
    vpunpckhqdq  m6,  m4, m10
    vpshufb      m5,  m5, m12
    vpshufb     m11, m11, m12
    vpunpcklqdq  m7,  m5, m11
    vpunpckhqdq  m8,  m5, m11

    vmovdqu [dstq        ], m0
    vmovdqu [dstq + dst1q], m1
    vmovdqu [dstq + dst2q], m2
    vmovdqu [dstq + dst3q], m6
    vmovdqu [dstq + dst4q], m7
    vmovdqu [dstq + dst5q], m8

    add      srcq, 192
    add      dstq, 32
    sub      lend, 16
    jge .loop16
.tail8:
    add      lend, 8
    jl .tail_scalar
    vmovdqu     xm0, [srcq +  0]
    vmovdqu     xm1, [srcq + 16]
    vmovdqu     xm2, [srcq + 32]
    vshufps     xm6, xm1, xm2, 0x9e
    vshufps     xm7, xm0, xm1, 0x4c
    vshufps     xm8, xm0, xm1, 0x49
    vshufps     xm3, xm7, xm6, 0x84
    vshufps     xm4, xm8, xm6, 0xd8
    vshufps     xm5, xm8, xm2, 0xcd

    vmovdqu     xm0, [srcq + 48]
    vmovdqu     xm1, [srcq + 64]
    vmovdqu     xm2, [srcq + 80]
    vshufps     xm6, xm1, xm2, 0x9e
    vshufps     xm7, xm0, xm1, 0x4c
    vshufps     xm8, xm0, xm1, 0x49
    vshufps     xm9, xm7, xm6, 0x84
    vshufps    xm10, xm8, xm6, 0xd8
    vshufps    xm11, xm8, xm2, 0xcd

    vpshufb     xm3,  xm3, xm12
    vpshufb     xm9,  xm9, xm12
    vpunpcklqdq xm0,  xm3,  xm9
    vpunpckhqdq xm1,  xm3,  xm9
    vpshufb     xm4,  xm4, xm12
    vpshufb    xm10, xm10, xm12
    vpunpcklqdq xm2,  xm4, xm10
    vpunpckhqdq xm6,  xm4, xm10
    vpshufb     xm5,  xm5, xm12
    vpshufb    xm11, xm11, xm12
    vpunpcklqdq xm7,  xm5, xm11
    vpunpckhqdq xm8,  xm5, xm11

    vmovdqu [dstq        ], xm0
    vmovdqu [dstq + dst1q], xm1
    vmovdqu [dstq + dst2q], xm2
    vmovdqu [dstq + dst3q], xm6
    vmovdqu [dstq + dst4q], xm7
    vmovdqu [dstq + dst5q], xm8

    add      srcq, 96
    add      dstq, 16
    sub      lend, 8
.tail_scalar:
    add      lend, 8
    jle .done
.scalar:
    movzx    tmpd, word [srcq +  0]
    mov   [dstq        ], tmpw
    movzx    tmpd, word [srcq +  2]
    mov   [dstq + dst1q], tmpw
    movzx    tmpd, word [srcq +  4]
    mov   [dstq + dst2q], tmpw
    movzx    tmpd, word [srcq +  6]
    mov   [dstq + dst3q], tmpw
    movzx    tmpd, word [srcq +  8]
    mov   [dstq + dst4q], tmpw
    movzx    tmpd, word [srcq + 10]
    mov   [dstq + dst5q], tmpw
    add      srcq, 12
    add      dstq, 2
    dec      lend
    jg .scalar
.done:
    RET

cglobal pack_6ch_float_to_int16_a, 3, 8, 10, dst, src, len, src1, src2, src3, src4, src5
    test     lend, lend
    jle .done
    mov     src1q, [srcq + 1*gprsize]
    mov     src2q, [srcq + 2*gprsize]
    mov     src3q, [srcq + 3*gprsize]
    mov     src4q, [srcq + 4*gprsize]
    mov     src5q, [srcq + 5*gprsize]
    mov      srcq, [srcq]
    mov      dstq, [dstq]
    sub     src1q, srcq
    sub     src2q, srcq
    sub     src3q, srcq
    sub     src4q, srcq
    sub     src5q, srcq
    vmovaps    m9, [flt2p15]
    sub      lend, 8
    jl .tail4
    align 16
.loop8:
    vmulps       m0, m9, [srcq        ]
    vmulps       m1, m9, [srcq + src1q]
    vmulps       m2, m9, [srcq + src2q]
    vmulps       m3, m9, [srcq + src3q]
    vmulps       m4, m9, [srcq + src4q]
    vmulps       m5, m9, [srcq + src5q]
    vcvtps2dq    m0, m0
    vcvtps2dq    m1, m1
    vcvtps2dq    m2, m2
    vcvtps2dq    m3, m3
    vcvtps2dq    m4, m4
    vcvtps2dq    m5, m5

    vpunpckldq   m6, m0, m1
    vpunpckhdq   m0, m0, m1
    vpunpckldq   m7, m2, m3
    vpunpckhdq   m2, m2, m3
    vpunpckldq   m8, m4, m5
    vpunpckhdq   m4, m4, m5

    vpunpcklqdq  m1, m6, m7
    vpblendd     m3, m8, m6, 0xcc
    vpunpckhqdq  m5, m7, m8
    vpunpcklqdq  m6, m0, m2
    vpblendd     m7, m4, m0, 0xcc
    vpunpckhqdq  m8, m2, m4

    vpackssdw    m1, m1, m3
    vpackssdw    m5, m5, m6
    vpackssdw    m7, m7, m8

    vmovdqu      [dstq +  0], xm1
    vmovdqu      [dstq + 16], xm5
    vmovdqu      [dstq + 32], xm7
    vextracti128 [dstq + 48], m1, 1
    vextracti128 [dstq + 64], m5, 1
    vextracti128 [dstq + 80], m7, 1

    add      srcq, 32
    add      dstq, 96
    sub      lend, 8
    jge .loop8
.tail4:
    add      lend, 4
    jl .tail_scalar
    vmulps      xm0, xm9, [srcq        ]
    vmulps      xm1, xm9, [srcq + src1q]
    vmulps      xm2, xm9, [srcq + src2q]
    vmulps      xm3, xm9, [srcq + src3q]
    vmulps      xm4, xm9, [srcq + src4q]
    vmulps      xm5, xm9, [srcq + src5q]
    vcvtps2dq   xm0, xm0
    vcvtps2dq   xm1, xm1
    vcvtps2dq   xm2, xm2
    vcvtps2dq   xm3, xm3
    vcvtps2dq   xm4, xm4
    vcvtps2dq   xm5, xm5

    vpunpckldq  xm6, xm0, xm1
    vpunpckhdq  xm0, xm0, xm1
    vpunpckldq  xm7, xm2, xm3
    vpunpckhdq  xm2, xm2, xm3
    vpunpckldq  xm8, xm4, xm5
    vpunpckhdq  xm4, xm4, xm5

    vpunpcklqdq xm1, xm6, xm7
    vpblendd    xm3, xm8, xm6, 0x0c
    vpunpckhqdq xm5, xm7, xm8
    vpunpcklqdq xm6, xm0, xm2
    vpblendd    xm7, xm4, xm0, 0x0c
    vpunpckhqdq xm8, xm2, xm4

    vpackssdw   xm1, xm1, xm3
    vpackssdw   xm5, xm5, xm6
    vpackssdw   xm7, xm7, xm8

    vmovdqu     [dstq +  0], xm1
    vmovdqu     [dstq + 16], xm5
    vmovdqu     [dstq + 32], xm7

    add      srcq, 16
    add      dstq, 48
    sub      lend, 4
.tail_scalar:
    add      lend, 4
    jle .done
.scalar:
    vmovss      xm0, [srcq        ]
    vinsertps   xm0, xm0, [srcq + src1q], 0x10
    vinsertps   xm0, xm0, [srcq + src2q], 0x20
    vinsertps   xm0, xm0, [srcq + src3q], 0x30
    vmovss      xm1, [srcq + src4q]
    vinsertps   xm1, xm1, [srcq + src5q], 0x1c
    vmulps      xm0, xm0, xm9
    vmulps      xm1, xm1, xm9
    vcvtps2dq   xm0, xm0
    vcvtps2dq   xm1, xm1
    vpackssdw   xm0, xm0, xm1
    vmovq       [dstq + 0], xm0
    vpextrd     [dstq + 8], xm0, 2
    add      srcq, 4
    add      dstq, 12
    dec      lend
    jg .scalar
.done:
    RET

;------------------------------------------------------------------------------
; 8-channel (7.1) S16P<->S16 & FLTP->S16 AVX2 conversions (arbitrary len >= 0)
;------------------------------------------------------------------------------

cglobal pack_8ch_int16_to_int16_a, 3, 11, 12, dst, src, len, src1, src2, src3, src4, src5, src6, src7, tmp
    test     lend, lend
    jle .done
    mov      dstq, [dstq]
    mov     src7q, [srcq + 7*gprsize]
    mov     src6q, [srcq + 6*gprsize]
    mov     src5q, [srcq + 5*gprsize]
    mov     src4q, [srcq + 4*gprsize]
    mov     src3q, [srcq + 3*gprsize]
    mov     src2q, [srcq + 2*gprsize]
    mov     src1q, [srcq + 1*gprsize]
    mov      srcq, [srcq]
    sub     src1q, srcq
    sub     src2q, srcq
    sub     src3q, srcq
    sub     src4q, srcq
    sub     src5q, srcq
    sub     src6q, srcq
    sub     src7q, srcq
    sub      lend, 16
    jl .tail8
    align 16
.loop16:
    vmovdqu      m0, [srcq        ]
    vmovdqu      m1, [srcq + src1q]
    vmovdqu      m2, [srcq + src2q]
    vmovdqu      m3, [srcq + src3q]
    vmovdqu      m4, [srcq + src4q]
    vmovdqu      m5, [srcq + src5q]
    vmovdqu      m6, [srcq + src6q]
    vmovdqu      m7, [srcq + src7q]

    vpunpcklwd   m8, m0, m1
    vpunpckhwd   m9, m0, m1
    vpunpcklwd  m10, m2, m3
    vpunpckhwd  m11, m2, m3
    vpunpckldq   m0, m8, m10
    vpunpckhdq   m1, m8, m10
    vpunpckldq   m2, m9, m11
    vpunpckhdq   m3, m9, m11

    vpunpcklwd   m8, m4, m5
    vpunpckhwd   m9, m4, m5
    vpunpcklwd  m10, m6, m7
    vpunpckhwd  m11, m6, m7
    vpunpckldq   m4, m8, m10
    vpunpckhdq   m5, m8, m10
    vpunpckldq   m6, m9, m11
    vpunpckhdq   m7, m9, m11

    vpunpcklqdq  m8, m0, m4
    vpunpckhqdq  m9, m0, m4
    vpunpcklqdq m10, m1, m5
    vpunpckhqdq m11, m1, m5
    vpunpcklqdq  m0, m2, m6
    vpunpckhqdq  m1, m2, m6
    vpunpcklqdq  m2, m3, m7
    vpunpckhqdq  m3, m3, m7

    vmovdqu      [dstq +   0], xm8
    vmovdqu      [dstq +  16], xm9
    vmovdqu      [dstq +  32], xm10
    vmovdqu      [dstq +  48], xm11
    vmovdqu      [dstq +  64], xm0
    vmovdqu      [dstq +  80], xm1
    vmovdqu      [dstq +  96], xm2
    vmovdqu      [dstq + 112], xm3
    vextracti128 [dstq + 128], m8,  1
    vextracti128 [dstq + 144], m9,  1
    vextracti128 [dstq + 160], m10, 1
    vextracti128 [dstq + 176], m11, 1
    vextracti128 [dstq + 192], m0,  1
    vextracti128 [dstq + 208], m1,  1
    vextracti128 [dstq + 224], m2,  1
    vextracti128 [dstq + 240], m3,  1

    add      srcq, 32
    add      dstq, 256
    sub      lend, 16
    jge .loop16
.tail8:
    add      lend, 8
    jl .tail_scalar
    vmovdqu     xm0, [srcq        ]
    vmovdqu     xm1, [srcq + src1q]
    vmovdqu     xm2, [srcq + src2q]
    vmovdqu     xm3, [srcq + src3q]
    vmovdqu     xm4, [srcq + src4q]
    vmovdqu     xm5, [srcq + src5q]
    vmovdqu     xm6, [srcq + src6q]
    vmovdqu     xm7, [srcq + src7q]

    vpunpcklwd  xm8, xm0, xm1
    vpunpckhwd  xm9, xm0, xm1
    vpunpcklwd xm10, xm2, xm3
    vpunpckhwd xm11, xm2, xm3
    vpunpckldq  xm0, xm8, xm10
    vpunpckhdq  xm1, xm8, xm10
    vpunpckldq  xm2, xm9, xm11
    vpunpckhdq  xm3, xm9, xm11

    vpunpcklwd  xm8, xm4, xm5
    vpunpckhwd  xm9, xm4, xm5
    vpunpcklwd xm10, xm6, xm7
    vpunpckhwd xm11, xm6, xm7
    vpunpckldq  xm4, xm8, xm10
    vpunpckhdq  xm5, xm8, xm10
    vpunpckldq  xm6, xm9, xm11
    vpunpckhdq  xm7, xm9, xm11

    vpunpcklqdq xm8, xm0, xm4
    vpunpckhqdq xm9, xm0, xm4
    vpunpcklqdq xm10, xm1, xm5
    vpunpckhqdq xm11, xm1, xm5
    vpunpcklqdq xm0, xm2, xm6
    vpunpckhqdq xm1, xm2, xm6
    vpunpcklqdq xm2, xm3, xm7
    vpunpckhqdq xm3, xm3, xm7

    vmovdqu [dstq +   0], xm8
    vmovdqu [dstq +  16], xm9
    vmovdqu [dstq +  32], xm10
    vmovdqu [dstq +  48], xm11
    vmovdqu [dstq +  64], xm0
    vmovdqu [dstq +  80], xm1
    vmovdqu [dstq +  96], xm2
    vmovdqu [dstq + 112], xm3

    add      srcq, 16
    add      dstq, 128
    sub      lend, 8
.tail_scalar:
    add      lend, 8
    jle .done
.scalar:
    movzx    tmpd, word [srcq        ]
    mov   [dstq +  0], tmpw
    movzx    tmpd, word [srcq + src1q]
    mov   [dstq +  2], tmpw
    movzx    tmpd, word [srcq + src2q]
    mov   [dstq +  4], tmpw
    movzx    tmpd, word [srcq + src3q]
    mov   [dstq +  6], tmpw
    movzx    tmpd, word [srcq + src4q]
    mov   [dstq +  8], tmpw
    movzx    tmpd, word [srcq + src5q]
    mov   [dstq + 10], tmpw
    movzx    tmpd, word [srcq + src6q]
    mov   [dstq + 12], tmpw
    movzx    tmpd, word [srcq + src7q]
    mov   [dstq + 14], tmpw
    add      srcq, 2
    add      dstq, 16
    dec      lend
    jg .scalar
.done:
    RET

cglobal unpack_8ch_int16_to_int16_a, 3, 11, 12, dst, src, len, dst1, dst2, dst3, dst4, dst5, dst6, dst7, tmp
    test     lend, lend
    jle .done
    mov      srcq, [srcq]
    mov     dst7q, [dstq + 7*gprsize]
    mov     dst6q, [dstq + 6*gprsize]
    mov     dst5q, [dstq + 5*gprsize]
    mov     dst4q, [dstq + 4*gprsize]
    mov     dst3q, [dstq + 3*gprsize]
    mov     dst2q, [dstq + 2*gprsize]
    mov     dst1q, [dstq + 1*gprsize]
    mov      dstq, [dstq]
    sub     dst1q, dstq
    sub     dst2q, dstq
    sub     dst3q, dstq
    sub     dst4q, dstq
    sub     dst5q, dstq
    sub     dst6q, dstq
    sub     dst7q, dstq
    sub      lend, 16
    jl .tail8
    align 16
.loop16:
    vmovdqu     xm0, [srcq +   0]
    vinserti128  m0, m0, [srcq + 128], 1
    vmovdqu     xm1, [srcq +  16]
    vinserti128  m1, m1, [srcq + 144], 1
    vmovdqu     xm2, [srcq +  32]
    vinserti128  m2, m2, [srcq + 160], 1
    vmovdqu     xm3, [srcq +  48]
    vinserti128  m3, m3, [srcq + 176], 1
    vmovdqu     xm4, [srcq +  64]
    vinserti128  m4, m4, [srcq + 192], 1
    vmovdqu     xm5, [srcq +  80]
    vinserti128  m5, m5, [srcq + 208], 1
    vmovdqu     xm6, [srcq +  96]
    vinserti128  m6, m6, [srcq + 224], 1
    vmovdqu     xm7, [srcq + 112]
    vinserti128  m7, m7, [srcq + 240], 1

    vpunpcklwd   m8, m0, m1
    vpunpckhwd   m9, m0, m1
    vpunpcklwd  m10, m2, m3
    vpunpckhwd  m11, m2, m3
    vpunpckldq   m0, m8, m10
    vpunpckhdq   m1, m8, m10
    vpunpckldq   m2, m9, m11
    vpunpckhdq   m3, m9, m11

    vpunpcklwd   m8, m4, m5
    vpunpckhwd   m9, m4, m5
    vpunpcklwd  m10, m6, m7
    vpunpckhwd  m11, m6, m7
    vpunpckldq   m4, m8, m10
    vpunpckhdq   m5, m8, m10
    vpunpckldq   m6, m9, m11
    vpunpckhdq   m7, m9, m11

    vpunpcklqdq  m8, m0, m4
    vpunpckhqdq  m9, m0, m4
    vpunpcklqdq m10, m1, m5
    vpunpckhqdq m11, m1, m5
    vpunpcklqdq  m0, m2, m6
    vpunpckhqdq  m1, m2, m6
    vpunpcklqdq  m2, m3, m7
    vpunpckhqdq  m3, m3, m7

    vmovdqu [dstq        ], m8
    vmovdqu [dstq + dst1q], m9
    vmovdqu [dstq + dst2q], m10
    vmovdqu [dstq + dst3q], m11
    vmovdqu [dstq + dst4q], m0
    vmovdqu [dstq + dst5q], m1
    vmovdqu [dstq + dst6q], m2
    vmovdqu [dstq + dst7q], m3

    add      srcq, 256
    add      dstq, 32
    sub      lend, 16
    jge .loop16
.tail8:
    add      lend, 8
    jl .tail_scalar
    vmovdqu     xm0, [srcq +   0]
    vmovdqu     xm1, [srcq +  16]
    vmovdqu     xm2, [srcq +  32]
    vmovdqu     xm3, [srcq +  48]
    vmovdqu     xm4, [srcq +  64]
    vmovdqu     xm5, [srcq +  80]
    vmovdqu     xm6, [srcq +  96]
    vmovdqu     xm7, [srcq + 112]

    vpunpcklwd  xm8, xm0, xm1
    vpunpckhwd  xm9, xm0, xm1
    vpunpcklwd xm10, xm2, xm3
    vpunpckhwd xm11, xm2, xm3
    vpunpckldq  xm0, xm8, xm10
    vpunpckhdq  xm1, xm8, xm10
    vpunpckldq  xm2, xm9, xm11
    vpunpckhdq  xm3, xm9, xm11

    vpunpcklwd  xm8, xm4, xm5
    vpunpckhwd  xm9, xm4, xm5
    vpunpcklwd xm10, xm6, xm7
    vpunpckhwd xm11, xm6, xm7
    vpunpckldq  xm4, xm8, xm10
    vpunpckhdq  xm5, xm8, xm10
    vpunpckldq  xm6, xm9, xm11
    vpunpckhdq  xm7, xm9, xm11

    vpunpcklqdq xm8, xm0, xm4
    vpunpckhqdq xm9, xm0, xm4
    vpunpcklqdq xm10, xm1, xm5
    vpunpckhqdq xm11, xm1, xm5
    vpunpcklqdq xm0, xm2, xm6
    vpunpckhqdq xm1, xm2, xm6
    vpunpcklqdq xm2, xm3, xm7
    vpunpckhqdq xm3, xm3, xm7

    vmovdqu [dstq        ], xm8
    vmovdqu [dstq + dst1q], xm9
    vmovdqu [dstq + dst2q], xm10
    vmovdqu [dstq + dst3q], xm11
    vmovdqu [dstq + dst4q], xm0
    vmovdqu [dstq + dst5q], xm1
    vmovdqu [dstq + dst6q], xm2
    vmovdqu [dstq + dst7q], xm3

    add      srcq, 128
    add      dstq, 16
    sub      lend, 8
.tail_scalar:
    add      lend, 8
    jle .done
.scalar:
    movzx    tmpd, word [srcq +  0]
    mov   [dstq        ], tmpw
    movzx    tmpd, word [srcq +  2]
    mov   [dstq + dst1q], tmpw
    movzx    tmpd, word [srcq +  4]
    mov   [dstq + dst2q], tmpw
    movzx    tmpd, word [srcq +  6]
    mov   [dstq + dst3q], tmpw
    movzx    tmpd, word [srcq +  8]
    mov   [dstq + dst4q], tmpw
    movzx    tmpd, word [srcq + 10]
    mov   [dstq + dst5q], tmpw
    movzx    tmpd, word [srcq + 12]
    mov   [dstq + dst6q], tmpw
    movzx    tmpd, word [srcq + 14]
    mov   [dstq + dst7q], tmpw
    add      srcq, 16
    add      dstq, 2
    dec      lend
    jg .scalar
.done:
    RET

cglobal pack_8ch_float_to_int16_a, 3, 10, 13, dst, src, len, src1, src2, src3, src4, src5, src6, src7
    test     lend, lend
    jle .done
    mov      dstq, [dstq]
    mov     src7q, [srcq + 7*gprsize]
    mov     src6q, [srcq + 6*gprsize]
    mov     src5q, [srcq + 5*gprsize]
    mov     src4q, [srcq + 4*gprsize]
    mov     src3q, [srcq + 3*gprsize]
    mov     src2q, [srcq + 2*gprsize]
    mov     src1q, [srcq + 1*gprsize]
    mov      srcq, [srcq]
    sub     src1q, srcq
    sub     src2q, srcq
    sub     src3q, srcq
    sub     src4q, srcq
    sub     src5q, srcq
    sub     src6q, srcq
    sub     src7q, srcq
    vmovaps   m12, [flt2p15]
    sub      lend, 8
    jl .tail4
    align 16
.loop8:
    vmulps       m0, m12, [srcq        ]
    vmulps       m1, m12, [srcq + src1q]
    vmulps       m2, m12, [srcq + src2q]
    vmulps       m3, m12, [srcq + src3q]
    vmulps       m4, m12, [srcq + src4q]
    vmulps       m5, m12, [srcq + src5q]
    vmulps       m6, m12, [srcq + src6q]
    vmulps       m7, m12, [srcq + src7q]
    vcvtps2dq    m0, m0
    vcvtps2dq    m1, m1
    vcvtps2dq    m2, m2
    vcvtps2dq    m3, m3
    vcvtps2dq    m4, m4
    vcvtps2dq    m5, m5
    vcvtps2dq    m6, m6
    vcvtps2dq    m7, m7

    vpunpckldq   m8, m0, m1
    vpunpckhdq   m9, m0, m1
    vpunpckldq  m10, m2, m3
    vpunpckhdq  m11, m2, m3
    vpunpcklqdq  m0, m8, m10
    vpunpckhqdq  m1, m8, m10
    vpunpcklqdq  m2, m9, m11
    vpunpckhqdq  m3, m9, m11

    vpunpckldq   m8, m4, m5
    vpunpckhdq   m9, m4, m5
    vpunpckldq  m10, m6, m7
    vpunpckhdq  m11, m6, m7
    vpunpcklqdq  m4, m8, m10
    vpunpckhqdq  m5, m8, m10
    vpunpcklqdq  m6, m9, m11
    vpunpckhqdq  m7, m9, m11

    vpackssdw    m0, m0, m4
    vpackssdw    m1, m1, m5
    vpackssdw    m2, m2, m6
    vpackssdw    m3, m3, m7

    vmovdqu      [dstq +   0], xm0
    vmovdqu      [dstq +  16], xm1
    vmovdqu      [dstq +  32], xm2
    vmovdqu      [dstq +  48], xm3
    vextracti128 [dstq +  64], m0, 1
    vextracti128 [dstq +  80], m1, 1
    vextracti128 [dstq +  96], m2, 1
    vextracti128 [dstq + 112], m3, 1

    add      srcq, 32
    add      dstq, 128
    sub      lend, 8
    jge .loop8
.tail4:
    add      lend, 4
    jl .tail_scalar
    vmulps      xm0, xm12, [srcq        ]
    vmulps      xm1, xm12, [srcq + src1q]
    vmulps      xm2, xm12, [srcq + src2q]
    vmulps      xm3, xm12, [srcq + src3q]
    vmulps      xm4, xm12, [srcq + src4q]
    vmulps      xm5, xm12, [srcq + src5q]
    vmulps      xm6, xm12, [srcq + src6q]
    vmulps      xm7, xm12, [srcq + src7q]
    vcvtps2dq   xm0, xm0
    vcvtps2dq   xm1, xm1
    vcvtps2dq   xm2, xm2
    vcvtps2dq   xm3, xm3
    vcvtps2dq   xm4, xm4
    vcvtps2dq   xm5, xm5
    vcvtps2dq   xm6, xm6
    vcvtps2dq   xm7, xm7

    vpunpckldq  xm8, xm0, xm1
    vpunpckhdq  xm9, xm0, xm1
    vpunpckldq xm10, xm2, xm3
    vpunpckhdq xm11, xm2, xm3
    vpunpcklqdq xm0, xm8, xm10
    vpunpckhqdq xm1, xm8, xm10
    vpunpcklqdq xm2, xm9, xm11
    vpunpckhqdq xm3, xm9, xm11

    vpunpckldq  xm8, xm4, xm5
    vpunpckhdq  xm9, xm4, xm5
    vpunpckldq xm10, xm6, xm7
    vpunpckhdq xm11, xm6, xm7
    vpunpcklqdq xm4, xm8, xm10
    vpunpckhqdq xm5, xm8, xm10
    vpunpcklqdq xm6, xm9, xm11
    vpunpckhqdq xm7, xm9, xm11

    vpackssdw   xm0, xm0, xm4
    vpackssdw   xm1, xm1, xm5
    vpackssdw   xm2, xm2, xm6
    vpackssdw   xm3, xm3, xm7

    vmovdqu [dstq +  0], xm0
    vmovdqu [dstq + 16], xm1
    vmovdqu [dstq + 32], xm2
    vmovdqu [dstq + 48], xm3

    add      srcq, 16
    add      dstq, 64
    sub      lend, 4
.tail_scalar:
    add      lend, 4
    jle .done
.scalar:
    vmovss      xm0, [srcq        ]
    vinsertps   xm0, xm0, [srcq + src1q], 0x10
    vinsertps   xm0, xm0, [srcq + src2q], 0x20
    vinsertps   xm0, xm0, [srcq + src3q], 0x30
    vmovss      xm1, [srcq + src4q]
    vinsertps   xm1, xm1, [srcq + src5q], 0x10
    vinsertps   xm1, xm1, [srcq + src6q], 0x20
    vinsertps   xm1, xm1, [srcq + src7q], 0x30
    vmulps      xm0, xm0, xm12
    vmulps      xm1, xm1, xm12
    vcvtps2dq   xm0, xm0
    vcvtps2dq   xm1, xm1
    vpackssdw   xm0, xm0, xm1
    vmovdqu     [dstq], xm0
    add      srcq, 4
    add      dstq, 16
    dec      lend
    jg .scalar
.done:
    RET

%endif ; ARCH_X86_64
%endif ; HAVE_AVX2_EXTERNAL
