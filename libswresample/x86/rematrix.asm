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
dw1:            times 8  dd 1
w1:             times 16 dw 1
dw_16384:       times 8  dd 16384
w_16384:        times 16 dw 16384
q_16384:        times 4  dq 16384
q_sign64:       times 4  dq 0x8000000000000000
q_sign64_shr15: times 4  dq 0x0001000000000000
q_i32max:       times 4  dq 0x000000007FFFFFFF
q_i32min:       times 4  dq 0xFFFFFFFF80000000

SECTION .text

%macro MIX2_FLT 1
cglobal mix_2_1_%1_float, 7, 7, 6, out, in1, in2, coeffp, index1, index2, len
%ifidn %1, a
    test in1q, mmsize-1
        jne mix_2_1_float_u_int %+ SUFFIX
    test in2q, mmsize-1
        jne mix_2_1_float_u_int %+ SUFFIX
    test outq, mmsize-1
        jne mix_2_1_float_u_int %+ SUFFIX
%else
mix_2_1_float_u_int %+ SUFFIX:
%endif
    VBROADCASTSS m4, [coeffpq + 4*index1q]
    VBROADCASTSS m5, [coeffpq + 4*index2q]
    shl lend    , 2
    add in1q    , lenq
    add in2q    , lenq
    add outq    , lenq
    neg lenq
%if cpuflag(fma3)
    align 16
.next:
    mulps        m0, m4, [in1q + lenq         ]
    mulps        m1, m4, [in1q + lenq + mmsize]
    fmaddps      m0, m5, [in2q + lenq         ], m0
    fmaddps      m1, m5, [in2q + lenq + mmsize], m1
    mov%1  [outq + lenq         ], m0
    mov%1  [outq + lenq + mmsize], m1
    add        lenq, mmsize*2
        jl .next
    RET
%else
.next:
%ifidn %1, a
    mulps        m0, m4, [in1q + lenq         ]
    mulps        m1, m5, [in2q + lenq         ]
    mulps        m2, m4, [in1q + lenq + mmsize]
    mulps        m3, m5, [in2q + lenq + mmsize]
%else
    movu         m0, [in1q + lenq         ]
    movu         m1, [in2q + lenq         ]
    movu         m2, [in1q + lenq + mmsize]
    movu         m3, [in2q + lenq + mmsize]
    mulps        m0, m0, m4
    mulps        m1, m1, m5
    mulps        m2, m2, m4
    mulps        m3, m3, m5
%endif
    addps        m0, m0, m1
    addps        m2, m2, m3
    mov%1  [outq + lenq         ], m0
    mov%1  [outq + lenq + mmsize], m2
    add        lenq, mmsize*2
        jl .next
    RET
%endif
%endmacro

%macro MIX1_FLT 1
cglobal mix_1_1_%1_float, 5, 5, 3, out, in, coeffp, index, len
%ifidn %1, a
    test inq, mmsize-1
        jne mix_1_1_float_u_int %+ SUFFIX
    test outq, mmsize-1
        jne mix_1_1_float_u_int %+ SUFFIX
%else
mix_1_1_float_u_int %+ SUFFIX:
%endif
    VBROADCASTSS m2, [coeffpq + 4*indexq]
    shl lenq    , 2
    add inq     , lenq
    add outq    , lenq
    neg lenq
.next:
%ifidn %1, a
    mulps        m0, m2, [inq + lenq         ]
    mulps        m1, m2, [inq + lenq + mmsize]
%else
    movu         m0, [inq + lenq         ]
    movu         m1, [inq + lenq + mmsize]
    mulps        m0, m0, m2
    mulps        m1, m1, m2
%endif
    mov%1  [outq + lenq         ], m0
    mov%1  [outq + lenq + mmsize], m1
    add        lenq, mmsize*2
        jl .next
    RET
%endmacro

%macro MIX1_INT16 1
cglobal mix_1_1_%1_int16, 5, 5, 6, out, in, coeffp, index, len
%ifidn %1, a
    test inq, mmsize-1
        jne mix_1_1_int16_u_int %+ SUFFIX
    test outq, mmsize-1
        jne mix_1_1_int16_u_int %+ SUFFIX
%else
mix_1_1_int16_u_int %+ SUFFIX:
%endif
    movd   xm4, [coeffpq + 4*indexq]
%if mmsize == 32
    vpbroadcastw m5, xm4
    vpsllq  xm4, xm4, 32
    vpsrlq  xm4, xm4, 48
    mova    m0, [w1]
    vpsllw  m0, m0, xm4
    vpsrlw  m0, m0, 1
    vpunpcklwd m5, m5, m0
%else
    SPLATW m5, m4
    psllq  m4, 32
    psrlq  m4, 48
    mova   m0, [w1]
    psllw  m0, m4
    psrlw  m0, 1
    punpcklwd m5, m0
%endif
    add lenq    , lenq
    add inq     , lenq
    add outq    , lenq
    neg lenq
%if mmsize == 32
    cmp lenq, -64
    jg .tail32
%endif
.next:
    mov%1        m0, [inq + lenq         ]
    mov%1        m2, [inq + lenq + mmsize]
%if mmsize == 32
    vpunpckhwd   m1, m0, [w1]
    vpunpcklwd   m0, m0, [w1]
    vpunpckhwd   m3, m2, [w1]
    vpunpcklwd   m2, m2, [w1]
    vpmaddwd     m0, m0, m5
    vpmaddwd     m1, m1, m5
    vpmaddwd     m2, m2, m5
    vpmaddwd     m3, m3, m5
    vpsrad       m0, m0, xm4
    vpsrad       m1, m1, xm4
    vpsrad       m2, m2, xm4
    vpsrad       m3, m3, xm4
    vpackssdw    m0, m0, m1
    vpackssdw    m2, m2, m3
%else
    mova         m1, m0
    mova         m3, m2
    punpcklwd    m0, [w1]
    punpckhwd    m1, [w1]
    punpcklwd    m2, [w1]
    punpckhwd    m3, [w1]
    pmaddwd      m0, m5
    pmaddwd      m1, m5
    pmaddwd      m2, m5
    pmaddwd      m3, m5
    psrad        m0, m4
    psrad        m1, m4
    psrad        m2, m4
    psrad        m3, m4
    packssdw     m0, m1
    packssdw     m2, m3
%endif
    mov%1  [outq + lenq         ], m0
    mov%1  [outq + lenq + mmsize], m2
    add        lenq, mmsize*2
%if mmsize == 32
    cmp        lenq, -64
    jle .next
.tail32:
    test       lenq, lenq
    jge .done
    mov%1        m0, [inq + lenq]
    vpunpckhwd   m1, m0, [w1]
    vpunpcklwd   m0, m0, [w1]
    vpmaddwd     m0, m0, m5
    vpmaddwd     m1, m1, m5
    vpsrad       m0, m0, xm4
    vpsrad       m1, m1, xm4
    vpackssdw    m0, m0, m1
    mov%1  [outq + lenq], m0
.done:
%else
        jl .next
%endif
    RET
%endmacro

%macro MIX2_INT16 1
cglobal mix_2_1_%1_int16, 7, 7, 8, out, in1, in2, coeffp, index1, index2, len
%ifidn %1, a
    test in1q, mmsize-1
        jne mix_2_1_int16_u_int %+ SUFFIX
    test in2q, mmsize-1
        jne mix_2_1_int16_u_int %+ SUFFIX
    test outq, mmsize-1
        jne mix_2_1_int16_u_int %+ SUFFIX
%else
mix_2_1_int16_u_int %+ SUFFIX:
%endif
    movd   xm4, [coeffpq + 4*index1q]
    movd   xm6, [coeffpq + 4*index2q]
%if mmsize == 32
    vpbroadcastw m5, xm4
    vpbroadcastw m6, xm6
    vpsllq  xm4, xm4, 32
    vpsrlq  xm4, xm4, 48
    mova    m7, [dw1]
    vpslld  m7, m7, xm4
    vpsrld  m7, m7, 1
    vpunpcklwd m5, m5, m6
%else
    SPLATW m5, m4
    SPLATW m6, m6
    psllq  m4, 32
    psrlq  m4, 48
    mova   m7, [dw1]
    pslld  m7, m4
    psrld  m7, 1
    punpcklwd m5, m6
%endif
    add lend    , lend
    add in1q    , lenq
    add in2q    , lenq
    add outq    , lenq
    neg lenq
%if mmsize == 32
    cmp lenq, -64
    jg .tail32
%endif
.next:
    mov%1        m0, [in1q + lenq         ]
    mov%1        m2, [in2q + lenq         ]
%if mmsize == 32
    vpunpckhwd   m1, m0, m2
    vpunpcklwd   m0, m0, m2
    mov%1        m2, [in1q + lenq + mmsize]
    mov%1        m6, [in2q + lenq + mmsize]
    vpunpckhwd   m3, m2, m6
    vpunpcklwd   m2, m2, m6
    vpmaddwd     m0, m0, m5
    vpmaddwd     m1, m1, m5
    vpmaddwd     m2, m2, m5
    vpmaddwd     m3, m3, m5
    vpaddd       m0, m0, m7
    vpaddd       m1, m1, m7
    vpaddd       m2, m2, m7
    vpaddd       m3, m3, m7
    vpsrad       m0, m0, xm4
    vpsrad       m1, m1, xm4
    vpsrad       m2, m2, xm4
    vpsrad       m3, m3, xm4
    vpackssdw    m0, m0, m1
    vpackssdw    m2, m2, m3
%else
    mova         m1, m0
    punpcklwd    m0, m2
    punpckhwd    m1, m2

    mov%1        m2, [in1q + lenq + mmsize]
    mov%1        m6, [in2q + lenq + mmsize]
    mova         m3, m2
    punpcklwd    m2, m6
    punpckhwd    m3, m6

    pmaddwd      m0, m5
    pmaddwd      m1, m5
    pmaddwd      m2, m5
    pmaddwd      m3, m5
    paddd        m0, m7
    paddd        m1, m7
    paddd        m2, m7
    paddd        m3, m7
    psrad        m0, m4
    psrad        m1, m4
    psrad        m2, m4
    psrad        m3, m4
    packssdw     m0, m1
    packssdw     m2, m3
%endif
    mov%1  [outq + lenq         ], m0
    mov%1  [outq + lenq + mmsize], m2
    add        lenq, mmsize*2
%if mmsize == 32
    cmp        lenq, -64
    jle .next
.tail32:
    test       lenq, lenq
    jge .done
    mov%1        m0, [in1q + lenq]
    mov%1        m2, [in2q + lenq]
    vpunpckhwd   m1, m0, m2
    vpunpcklwd   m0, m0, m2
    vpmaddwd     m0, m0, m5
    vpmaddwd     m1, m1, m5
    vpaddd       m0, m0, m7
    vpaddd       m1, m1, m7
    vpsrad       m0, m0, xm4
    vpsrad       m1, m1, xm4
    vpackssdw    m0, m0, m1
    mov%1  [outq + lenq], m0
.done:
%else
        jl .next
%endif
    RET
%endmacro


INIT_XMM sse
MIX2_FLT u
MIX2_FLT a
MIX1_FLT u
MIX1_FLT a

INIT_XMM sse2
MIX1_INT16 u
MIX1_INT16 a
MIX2_INT16 u
MIX2_INT16 a

%if HAVE_AVX_EXTERNAL
INIT_YMM avx
MIX2_FLT u
MIX2_FLT a
MIX1_FLT u
MIX1_FLT a
%endif

%if HAVE_FMA3_EXTERNAL
INIT_YMM fma3
MIX2_FLT u
MIX2_FLT a
%endif

%if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
INIT_ZMM avx512
cglobal mix_1_1_a_float, 5, 5, 3, out, in, coeffp, index, len
    test       lenq, lenq
    jle .done
    vbroadcastss m2, [coeffpq + 4*indexq]
    shl        lenq, 2
    add        inq,  lenq
    add        outq, lenq
    neg        lenq
    add        lenq, mmsize
    jge .tail1
    align 16
.next2:
    vmulps       m0, m2, [inq + lenq - mmsize]
    vmulps       m1, m2, [inq + lenq         ]
    vmovups [outq + lenq - mmsize], m0
    vmovups [outq + lenq         ], m1
    add        lenq, mmsize*2
    jl .next2
.tail1:
    test       lenq, lenq
    jnz .done
    vmulps       m0, m2, [inq - mmsize]
    vmovups [outq - mmsize], m0
.done:
    RET

cglobal mix_2_1_a_float, 7, 7, 6, out, in1, in2, coeffp, index1, index2, len
    vbroadcastss m4, [coeffpq + 4*index1q]
    vbroadcastss m5, [coeffpq + 4*index2q]
    shl        lend, 2
    add        in1q, lenq
    add        in2q, lenq
    add        outq, lenq
    neg        lenq
    add        lenq, mmsize
    jge .tail1
    align 16
.next2:
    vmulps       m0, m4, [in1q + lenq - mmsize]
    vmulps       m1, m4, [in1q + lenq         ]
    vfmadd231ps  m0, m5, [in2q + lenq - mmsize]
    vfmadd231ps  m1, m5, [in2q + lenq         ]
    vmovups [outq + lenq - mmsize], m0
    vmovups [outq + lenq         ], m1
    add        lenq, mmsize*2
    jl .next2
.tail1:
    test       lenq, lenq
    jnz .done
    vmulps       m0, m4, [in1q - mmsize]
    vfmadd231ps  m0, m5, [in2q - mmsize]
    vmovups [outq - mmsize], m0
.done:
    RET
%endif

%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2
MIX1_INT16 u
MIX1_INT16 a
MIX2_INT16 u
MIX2_INT16 a
%endif

%if ARCH_X86_64

%macro MIX6TO2_FLT_FN 0
cglobal mix6to2_float, 4, 10, 16, out0, in0, coeffp, len, out1, in1, in2, in3, in4, in5
    test         lenq, lenq
    jle .done
    vbroadcastss  m10, [coeffpq +  8]       ; c[0][2]
    vbroadcastss  m11, [coeffpq + 12]       ; c[0][3]
    vbroadcastss  m12, [coeffpq +  0]       ; c[0][0]
    vbroadcastss  m13, [coeffpq + 16]       ; c[0][4]
    vbroadcastss  m14, [coeffpq + 28]       ; c[1][1]
    vbroadcastss  m15, [coeffpq + 44]       ; c[1][5]

    mov         out1q, [out0q + 8]
    mov         out0q, [out0q + 0]
    mov          in1q, [in0q +  8]
    mov          in2q, [in0q + 16]
    mov          in3q, [in0q + 24]
    mov          in4q, [in0q + 32]
    mov          in5q, [in0q + 40]
    mov          in0q, [in0q +  0]

    DEFINE_ARGS out0, in0, i, len, out1, in1, in2, in3, in4, in5
    shl          lenq, 2
    xor            iq, iq
    sub          lenq, mmsize*2
    jl .tail1
    align 16
.loop2:
    vmulps         m0, m10, [in2q + iq]
    vmulps         m2, m10, [in2q + iq + mmsize]
    vfmadd231ps    m0, m11, [in3q + iq]
    vfmadd231ps    m2, m11, [in3q + iq + mmsize]
    vmovaps        m1, m0
    vmovaps        m3, m2
    vfmadd231ps    m0, m12, [in0q + iq]
    vfmadd231ps    m2, m12, [in0q + iq + mmsize]
    vfmadd231ps    m1, m14, [in1q + iq]
    vfmadd231ps    m3, m14, [in1q + iq + mmsize]
    vfmadd231ps    m0, m13, [in4q + iq]
    vfmadd231ps    m2, m13, [in4q + iq + mmsize]
    vfmadd231ps    m1, m15, [in5q + iq]
    vfmadd231ps    m3, m15, [in5q + iq + mmsize]
    vmovups [out0q + iq], m0
    vmovups [out0q + iq + mmsize], m2
    vmovups [out1q + iq], m1
    vmovups [out1q + iq + mmsize], m3
    add            iq, mmsize*2
    cmp            iq, lenq
    jle .loop2

.tail1:
    add          lenq, mmsize
    cmp            iq, lenq
    jg .tail_half
    vmulps         m0, m10, [in2q + iq]
    vfmadd231ps    m0, m11, [in3q + iq]
    vmovaps        m1, m0
    vfmadd231ps    m0, m12, [in0q + iq]
    vfmadd231ps    m1, m14, [in1q + iq]
    vfmadd231ps    m0, m13, [in4q + iq]
    vfmadd231ps    m1, m15, [in5q + iq]
    vmovups [out0q + iq], m0
    vmovups [out1q + iq], m1
    add            iq, mmsize

.tail_half:
%if mmsize == 64
    add          lenq, 32
    cmp            iq, lenq
    jg .tail4
    vmulps        ym0, ym10, [in2q + iq]
    vfmadd231ps   ym0, ym11, [in3q + iq]
    vmovaps       ym1, ym0
    vfmadd231ps   ym0, ym12, [in0q + iq]
    vfmadd231ps   ym1, ym14, [in1q + iq]
    vfmadd231ps   ym0, ym13, [in4q + iq]
    vfmadd231ps   ym1, ym15, [in5q + iq]
    vmovups [out0q + iq], ym0
    vmovups [out1q + iq], ym1
    add            iq, 32
.tail4:
    add          lenq, 16
%else
    add          lenq, 16
%endif
    cmp            iq, lenq
    jg .tail_scalar
    vmulps        xm0, xm10, [in2q + iq]
    vfmadd231ps   xm0, xm11, [in3q + iq]
    vmovaps       xm1, xm0
    vfmadd231ps   xm0, xm12, [in0q + iq]
    vfmadd231ps   xm1, xm14, [in1q + iq]
    vfmadd231ps   xm0, xm13, [in4q + iq]
    vfmadd231ps   xm1, xm15, [in5q + iq]
    vmovups [out0q + iq], xm0
    vmovups [out1q + iq], xm1
    add            iq, 16

.tail_scalar:
    add          lenq, 16
    cmp            iq, lenq
    jge .done
.scalar_loop:
    vmulss        xm0, xm10, [in2q + iq]
    vfmadd231ss   xm0, xm11, [in3q + iq]
    vmovaps       xm1, xm0
    vfmadd231ss   xm0, xm12, [in0q + iq]
    vfmadd231ss   xm1, xm14, [in1q + iq]
    vfmadd231ss   xm0, xm13, [in4q + iq]
    vfmadd231ss   xm1, xm15, [in5q + iq]
    vmovss [out0q + iq], xm0
    vmovss [out1q + iq], xm1
    add            iq, 4
    cmp            iq, lenq
    jl .scalar_loop
.done:
    RET
%endmacro

%macro MIX8TO2_FLT_FN 0
cglobal mix8to2_float, 4, 12, 16, out0, in0, coeffp, len, out1, in1, in2, in3, in4, in5, in6, in7
    test         lenq, lenq
    jle .done
    vbroadcastss   m8, [coeffpq +  8]       ; c[0][2]
    vbroadcastss   m9, [coeffpq + 12]       ; c[0][3]
    vbroadcastss  m10, [coeffpq +  0]       ; c[0][0]
    vbroadcastss  m11, [coeffpq + 16]       ; c[0][4]
    vbroadcastss  m12, [coeffpq + 24]       ; c[0][6]
    vbroadcastss  m13, [coeffpq + 36]       ; c[1][1]
    vbroadcastss  m14, [coeffpq + 52]       ; c[1][5]
    vbroadcastss  m15, [coeffpq + 60]       ; c[1][7]

    mov         out1q, [out0q + 8]
    mov         out0q, [out0q + 0]
    mov          in1q, [in0q +  8]
    mov          in2q, [in0q + 16]
    mov          in3q, [in0q + 24]
    mov          in4q, [in0q + 32]
    mov          in5q, [in0q + 40]
    mov          in6q, [in0q + 48]
    mov          in7q, [in0q + 56]
    mov          in0q, [in0q +  0]

    DEFINE_ARGS out0, in0, i, len, out1, in1, in2, in3, in4, in5, in6, in7
    shl          lenq, 2
    xor            iq, iq
    sub          lenq, mmsize*2
    jl .tail1
    align 16
.loop2:
    vmulps         m0, m8,  [in2q + iq]
    vmulps         m2, m8,  [in2q + iq + mmsize]
    vfmadd231ps    m0, m9,  [in3q + iq]
    vfmadd231ps    m2, m9,  [in3q + iq + mmsize]
    vmovaps        m1, m0
    vmovaps        m3, m2
    vfmadd231ps    m0, m10, [in0q + iq]
    vfmadd231ps    m2, m10, [in0q + iq + mmsize]
    vfmadd231ps    m1, m13, [in1q + iq]
    vfmadd231ps    m3, m13, [in1q + iq + mmsize]
    vfmadd231ps    m0, m11, [in4q + iq]
    vfmadd231ps    m2, m11, [in4q + iq + mmsize]
    vfmadd231ps    m1, m14, [in5q + iq]
    vfmadd231ps    m3, m14, [in5q + iq + mmsize]
    vfmadd231ps    m0, m12, [in6q + iq]
    vfmadd231ps    m2, m12, [in6q + iq + mmsize]
    vfmadd231ps    m1, m15, [in7q + iq]
    vfmadd231ps    m3, m15, [in7q + iq + mmsize]
    vmovups [out0q + iq], m0
    vmovups [out0q + iq + mmsize], m2
    vmovups [out1q + iq], m1
    vmovups [out1q + iq + mmsize], m3
    add            iq, mmsize*2
    cmp            iq, lenq
    jle .loop2

.tail1:
    add          lenq, mmsize
    cmp            iq, lenq
    jg .tail_half
    vmulps         m0, m8,  [in2q + iq]
    vfmadd231ps    m0, m9,  [in3q + iq]
    vmovaps        m1, m0
    vfmadd231ps    m0, m10, [in0q + iq]
    vfmadd231ps    m1, m13, [in1q + iq]
    vfmadd231ps    m0, m11, [in4q + iq]
    vfmadd231ps    m1, m14, [in5q + iq]
    vfmadd231ps    m0, m12, [in6q + iq]
    vfmadd231ps    m1, m15, [in7q + iq]
    vmovups [out0q + iq], m0
    vmovups [out1q + iq], m1
    add            iq, mmsize

.tail_half:
%if mmsize == 64
    add          lenq, 32
    cmp            iq, lenq
    jg .tail4
    vmulps        ym0, ym8,  [in2q + iq]
    vfmadd231ps   ym0, ym9,  [in3q + iq]
    vmovaps       ym1, ym0
    vfmadd231ps   ym0, ym10, [in0q + iq]
    vfmadd231ps   ym1, ym13, [in1q + iq]
    vfmadd231ps   ym0, ym11, [in4q + iq]
    vfmadd231ps   ym1, ym14, [in5q + iq]
    vfmadd231ps   ym0, ym12, [in6q + iq]
    vfmadd231ps   ym1, ym15, [in7q + iq]
    vmovups [out0q + iq], ym0
    vmovups [out1q + iq], ym1
    add            iq, 32
.tail4:
    add          lenq, 16
%else
    add          lenq, 16
%endif
    cmp            iq, lenq
    jg .tail_scalar
    vmulps        xm0, xm8,  [in2q + iq]
    vfmadd231ps   xm0, xm9,  [in3q + iq]
    vmovaps       xm1, xm0
    vfmadd231ps   xm0, xm10, [in0q + iq]
    vfmadd231ps   xm1, xm13, [in1q + iq]
    vfmadd231ps   xm0, xm11, [in4q + iq]
    vfmadd231ps   xm1, xm14, [in5q + iq]
    vfmadd231ps   xm0, xm12, [in6q + iq]
    vfmadd231ps   xm1, xm15, [in7q + iq]
    vmovups [out0q + iq], xm0
    vmovups [out1q + iq], xm1
    add            iq, 16

.tail_scalar:
    add          lenq, 16
    cmp            iq, lenq
    jge .done
.scalar_loop:
    vmulss        xm0, xm8,  [in2q + iq]
    vfmadd231ss   xm0, xm9,  [in3q + iq]
    vmovaps       xm1, xm0
    vfmadd231ss   xm0, xm10, [in0q + iq]
    vfmadd231ss   xm1, xm13, [in1q + iq]
    vfmadd231ss   xm0, xm11, [in4q + iq]
    vfmadd231ss   xm1, xm14, [in5q + iq]
    vfmadd231ss   xm0, xm12, [in6q + iq]
    vfmadd231ss   xm1, xm15, [in7q + iq]
    vmovss [out0q + iq], xm0
    vmovss [out1q + iq], xm1
    add            iq, 4
    cmp            iq, lenq
    jl .scalar_loop
.done:
    RET
%endmacro

%if HAVE_FMA3_EXTERNAL
INIT_YMM fma3
MIX6TO2_FLT_FN
MIX8TO2_FLT_FN
%endif

%if HAVE_AVX512_EXTERNAL
INIT_ZMM avx512
MIX6TO2_FLT_FN
MIX8TO2_FLT_FN
%endif

%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2

; Fast vpmaddwd path for s16 when all active coeffs fit in [-32767, 32767]
cglobal mix6to2_s16, 4, 13, 14, out0, in0, coeffp, len, out1, in1, in2, in3, in4, in5, i, t0, t1
    test         lenq, lenq
    jle .done
    vpbroadcastw  m10, [coeffpq +  8]       ; c[0][2]
    vpbroadcastw   m0, [coeffpq + 12]       ; c[0][3]
    vpunpcklwd    m10, m10, m0
    vpbroadcastw  m11, [coeffpq +  0]       ; c[0][0]
    vpbroadcastw   m0, [coeffpq + 16]       ; c[0][4]
    vpunpcklwd    m11, m11, m0
    vpbroadcastw  m12, [coeffpq + 28]       ; c[1][1]
    vpbroadcastw   m0, [coeffpq + 44]       ; c[1][5]
    vpunpcklwd    m12, m12, m0
    mova          m13, [dw_16384]

    mov         out1q, [out0q + 8]
    mov         out0q, [out0q + 0]
    mov          in1q, [in0q +  8]
    mov          in2q, [in0q + 16]
    mov          in3q, [in0q + 24]
    mov          in4q, [in0q + 32]
    mov          in5q, [in0q + 40]
    mov          in0q, [in0q +  0]

    add          lenq, lenq
    xor            iq, iq
    sub          lenq, 32
    jl .tail8
    align 16
.loop16:
    movu           m0, [in2q + iq]
    movu           m1, [in3q + iq]
    vpunpcklwd     m2, m0, m1
    vpunpckhwd     m1, m0, m1
    vpmaddwd       m2, m2, m10
    vpmaddwd       m1, m1, m10
    vpaddd         m2, m2, m13
    vpaddd         m1, m1, m13

    movu           m0, [in0q + iq]
    movu           m3, [in4q + iq]
    vpunpcklwd     m4, m0, m3
    vpunpckhwd     m3, m0, m3
    vpmaddwd       m4, m4, m11
    vpmaddwd       m3, m3, m11
    vpaddd         m4, m4, m2
    vpaddd         m3, m3, m1
    vpsrad         m4, m4, 15
    vpsrad         m3, m3, 15
    vpackssdw      m4, m4, m3
    movu  [out0q + iq], m4

    movu           m0, [in1q + iq]
    movu           m3, [in5q + iq]
    vpunpcklwd     m4, m0, m3
    vpunpckhwd     m3, m0, m3
    vpmaddwd       m4, m4, m12
    vpmaddwd       m3, m3, m12
    vpaddd         m4, m4, m2
    vpaddd         m3, m3, m1
    vpsrad         m4, m4, 15
    vpsrad         m3, m3, 15
    vpackssdw      m4, m4, m3
    movu  [out1q + iq], m4

    add            iq, 32
    cmp            iq, lenq
    jle .loop16

.tail8:
    add          lenq, 16
    cmp            iq, lenq
    jg .tail_scalar
    vmovdqu       xm0, [in2q + iq]
    vmovdqu       xm1, [in3q + iq]
    vpunpcklwd    xm2, xm0, xm1
    vpunpckhwd    xm1, xm0, xm1
    vpmaddwd      xm2, xm2, xm10
    vpmaddwd      xm1, xm1, xm10
    vpaddd        xm2, xm2, xm13
    vpaddd        xm1, xm1, xm13

    vmovdqu       xm0, [in0q + iq]
    vmovdqu       xm3, [in4q + iq]
    vpunpcklwd    xm4, xm0, xm3
    vpunpckhwd    xm3, xm0, xm3
    vpmaddwd      xm4, xm4, xm11
    vpmaddwd      xm3, xm3, xm11
    vpaddd        xm4, xm4, xm2
    vpaddd        xm3, xm3, xm1
    vpsrad        xm4, xm4, 15
    vpsrad        xm3, xm3, 15
    vpackssdw     xm4, xm4, xm3
    vmovdqu [out0q + iq], xm4

    vmovdqu       xm0, [in1q + iq]
    vmovdqu       xm3, [in5q + iq]
    vpunpcklwd    xm4, xm0, xm3
    vpunpckhwd    xm3, xm0, xm3
    vpmaddwd      xm4, xm4, xm12
    vpmaddwd      xm3, xm3, xm12
    vpaddd        xm4, xm4, xm2
    vpaddd        xm3, xm3, xm1
    vpsrad        xm4, xm4, 15
    vpsrad        xm3, xm3, 15
    vpackssdw     xm4, xm4, xm3
    vmovdqu [out1q + iq], xm4
    add            iq, 16

.tail_scalar:
    add          lenq, 16
    cmp            iq, lenq
    jge .done
.scalar_loop:
    movsx         t0d, word [in2q + iq]
    imul          t0d, dword [coeffpq +  8]
    movsx         t1d, word [in3q + iq]
    imul          t1d, dword [coeffpq + 12]
    lea           t0d, [t0d + t1d + 16384]

    movsx         t1d, word [in0q + iq]
    imul          t1d, dword [coeffpq +  0]
    add           t1d, t0d
    vmovd         xm0, t1d
    movsx         t1d, word [in4q + iq]
    imul          t1d, dword [coeffpq + 16]
    vmovd         xm1, t1d
    vpaddd        xm0, xm0, xm1
    vpsrad        xm0, xm0, 15
    vpackssdw     xm0, xm0, xm0
    vmovd         t1d, xm0
    mov   [out0q + iq], t1w

    movsx         t1d, word [in1q + iq]
    imul          t1d, dword [coeffpq + 28]
    add           t0d, t1d
    movsx         t1d, word [in5q + iq]
    imul          t1d, dword [coeffpq + 44]
    add           t0d, t1d
    sar           t0d, 15
    vmovd         xm0, t0d
    vpackssdw     xm0, xm0, xm0
    vmovd         t0d, xm0
    mov   [out1q + iq], t0w

    add            iq, 2
    cmp            iq, lenq
    jl .scalar_loop
.done:
    RET

; Fast vpmaddwd path for 8to2 s16 when all active coeffs fit in [-32767, 32767]
cglobal mix8to2_s16, 4, 15, 16, out0, in0, coeffp, len, out1, in1, in2, in3, in4, in5, in6, in7, i, t0, t1
    test         lenq, lenq
    jle .done
    vpbroadcastw  m10, [coeffpq +  8]       ; c[0][2]
    vpbroadcastw   m0, [coeffpq + 12]       ; c[0][3]
    vpunpcklwd    m10, m10, m0
    vpbroadcastw  m11, [coeffpq +  0]       ; c[0][0]
    vpbroadcastw   m0, [coeffpq + 16]       ; c[0][4]
    vpunpcklwd    m11, m11, m0
    vpbroadcastw  m12, [coeffpq + 36]       ; c[1][1]
    vpbroadcastw   m0, [coeffpq + 52]       ; c[1][5]
    vpunpcklwd    m12, m12, m0
    mova          m13, [w1]
    vpbroadcastw  m14, [coeffpq + 24]       ; c[0][6]
    vpunpcklwd    m14, m14, [w_16384]       ; [c[0][6], 16384]
    vpbroadcastw  m15, [coeffpq + 60]       ; c[1][7]
    vpunpcklwd    m15, m15, [w_16384]       ; [c[1][7], 16384]

    mov         out1q, [out0q + 8]
    mov         out0q, [out0q + 0]
    mov          in1q, [in0q +  8]
    mov          in2q, [in0q + 16]
    mov          in3q, [in0q + 24]
    mov          in4q, [in0q + 32]
    mov          in5q, [in0q + 40]
    mov          in6q, [in0q + 48]
    mov          in7q, [in0q + 56]
    mov          in0q, [in0q +  0]

    add          lenq, lenq
    xor            iq, iq
    sub          lenq, 32
    jl .tail8
    align 16
.loop16:
    movu           m0, [in2q + iq]
    movu           m1, [in3q + iq]
    vpunpcklwd     m2, m0, m1
    vpunpckhwd     m1, m0, m1
    vpmaddwd       m2, m2, m10
    vpmaddwd       m1, m1, m10

    movu           m0, [in0q + iq]
    movu           m3, [in4q + iq]
    vpunpcklwd     m4, m0, m3
    vpunpckhwd     m3, m0, m3
    vpmaddwd       m4, m4, m11
    vpmaddwd       m3, m3, m11
    movu           m5, [in6q + iq]
    vpunpcklwd     m6, m5, m13
    vpunpckhwd     m5, m5, m13
    vpmaddwd       m6, m6, m14
    vpmaddwd       m5, m5, m14
    vpaddd         m4, m4, m2
    vpaddd         m3, m3, m1
    vpaddd         m4, m4, m6
    vpaddd         m3, m3, m5
    vpsrad         m4, m4, 15
    vpsrad         m3, m3, 15
    vpackssdw      m4, m4, m3
    movu  [out0q + iq], m4

    movu           m0, [in1q + iq]
    movu           m3, [in5q + iq]
    vpunpcklwd     m4, m0, m3
    vpunpckhwd     m3, m0, m3
    vpmaddwd       m4, m4, m12
    vpmaddwd       m3, m3, m12
    movu           m5, [in7q + iq]
    vpunpcklwd     m6, m5, m13
    vpunpckhwd     m5, m5, m13
    vpmaddwd       m6, m6, m15
    vpmaddwd       m5, m5, m15
    vpaddd         m4, m4, m2
    vpaddd         m3, m3, m1
    vpaddd         m4, m4, m6
    vpaddd         m3, m3, m5
    vpsrad         m4, m4, 15
    vpsrad         m3, m3, 15
    vpackssdw      m4, m4, m3
    movu  [out1q + iq], m4

    add            iq, 32
    cmp            iq, lenq
    jle .loop16

.tail8:
    add          lenq, 16
    cmp            iq, lenq
    jg .tail_scalar
    vmovdqu       xm0, [in2q + iq]
    vmovdqu       xm1, [in3q + iq]
    vpunpcklwd    xm2, xm0, xm1
    vpunpckhwd    xm1, xm0, xm1
    vpmaddwd      xm2, xm2, xm10
    vpmaddwd      xm1, xm1, xm10

    vmovdqu       xm0, [in0q + iq]
    vmovdqu       xm3, [in4q + iq]
    vpunpcklwd    xm4, xm0, xm3
    vpunpckhwd    xm3, xm0, xm3
    vpmaddwd      xm4, xm4, xm11
    vpmaddwd      xm3, xm3, xm11
    vmovdqu       xm5, [in6q + iq]
    vpunpcklwd    xm6, xm5, xm13
    vpunpckhwd    xm5, xm5, xm13
    vpmaddwd      xm6, xm6, xm14
    vpmaddwd      xm5, xm5, xm14
    vpaddd        xm4, xm4, xm2
    vpaddd        xm3, xm3, xm1
    vpaddd        xm4, xm4, xm6
    vpaddd        xm3, xm3, xm5
    vpsrad        xm4, xm4, 15
    vpsrad        xm3, xm3, 15
    vpackssdw     xm4, xm4, xm3
    vmovdqu [out0q + iq], xm4

    vmovdqu       xm0, [in1q + iq]
    vmovdqu       xm3, [in5q + iq]
    vpunpcklwd    xm4, xm0, xm3
    vpunpckhwd    xm3, xm0, xm3
    vpmaddwd      xm4, xm4, xm12
    vpmaddwd      xm3, xm3, xm12
    vmovdqu       xm5, [in7q + iq]
    vpunpcklwd    xm6, xm5, xm13
    vpunpckhwd    xm5, xm5, xm13
    vpmaddwd      xm6, xm6, xm15
    vpmaddwd      xm5, xm5, xm15
    vpaddd        xm4, xm4, xm2
    vpaddd        xm3, xm3, xm1
    vpaddd        xm4, xm4, xm6
    vpaddd        xm3, xm3, xm5
    vpsrad        xm4, xm4, 15
    vpsrad        xm3, xm3, 15
    vpackssdw     xm4, xm4, xm3
    vmovdqu [out1q + iq], xm4
    add            iq, 16

.tail_scalar:
    add          lenq, 16
    cmp            iq, lenq
    jge .done
.scalar_loop:
    movsx         t0d, word [in2q + iq]
    imul          t0d, dword [coeffpq +  8]
    movsx         t1d, word [in3q + iq]
    imul          t1d, dword [coeffpq + 12]
    lea           t0d, [t0d + t1d + 16384]

    movsx         t1d, word [in0q + iq]
    imul          t1d, dword [coeffpq +  0]
    add           t1d, t0d
    vmovd         xm0, t1d
    movsx         t1d, word [in4q + iq]
    imul          t1d, dword [coeffpq + 16]
    vmovd         xm1, t1d
    vpaddd        xm0, xm0, xm1
    movsx         t1d, word [in6q + iq]
    imul          t1d, dword [coeffpq + 24]
    vmovd         xm1, t1d
    vpaddd        xm0, xm0, xm1
    vpsrad        xm0, xm0, 15
    vpackssdw     xm0, xm0, xm0
    vmovd         t1d, xm0
    mov   [out0q + iq], t1w

    movsx         t1d, word [in1q + iq]
    imul          t1d, dword [coeffpq + 36]
    add           t0d, t1d
    movsx         t1d, word [in5q + iq]
    imul          t1d, dword [coeffpq + 52]
    add           t0d, t1d
    movsx         t1d, word [in7q + iq]
    imul          t1d, dword [coeffpq + 60]
    add           t0d, t1d
    sar           t0d, 15
    vmovd         xm0, t0d
    vpackssdw     xm0, xm0, xm0
    vmovd         t0d, xm0
    mov   [out1q + iq], t0w

    add            iq, 2
    cmp            iq, lenq
    jl .scalar_loop
.done:
    RET

; General 32-bit coeff vpmulld path for mix6to2_clip_s16 (handles coeffs >= 32768)
cglobal mix6to2_clip_s16, 4, 13, 15, out0, in0, coeffp, len, out1, in1, in2, in3, in4, in5, i, t0, t1
    test         lenq, lenq
    jle .done
    vpbroadcastd   m8, [coeffpq +  8]       ; c[0][2]
    vpbroadcastd   m9, [coeffpq + 12]       ; c[0][3]
    vpbroadcastd  m10, [coeffpq +  0]       ; c[0][0]
    vpbroadcastd  m11, [coeffpq + 16]       ; c[0][4]
    vpbroadcastd  m12, [coeffpq + 28]       ; c[1][1]
    vpbroadcastd  m13, [coeffpq + 44]       ; c[1][5]
    mova          m14, [dw_16384]

    mov         out1q, [out0q + 8]
    mov         out0q, [out0q + 0]
    mov          in1q, [in0q +  8]
    mov          in2q, [in0q + 16]
    mov          in3q, [in0q + 24]
    mov          in4q, [in0q + 32]
    mov          in5q, [in0q + 40]
    mov          in0q, [in0q +  0]

    add          lenq, lenq
    xor            iq, iq
    sub          lenq, 32
    jl .tail8
    align 16
.loop16:
    vpmovsxwd      m0, [in2q + iq]
    vpmovsxwd      m1, [in2q + iq + 16]
    vpmulld        m0, m0, m8
    vpmulld        m1, m1, m8
    vpmovsxwd      m2, [in3q + iq]
    vpmovsxwd      m3, [in3q + iq + 16]
    vpmulld        m2, m2, m9
    vpmulld        m3, m3, m9
    vpaddd         m0, m0, m2
    vpaddd         m1, m1, m3
    vpaddd         m0, m0, m14
    vpaddd         m1, m1, m14

    vpmovsxwd      m2, [in0q + iq]
    vpmovsxwd      m3, [in0q + iq + 16]
    vpmulld        m2, m2, m10
    vpmulld        m3, m3, m10
    vpmovsxwd      m4, [in4q + iq]
    vpmovsxwd      m5, [in4q + iq + 16]
    vpmulld        m4, m4, m11
    vpmulld        m5, m5, m11
    vpaddd         m2, m2, m0
    vpaddd         m3, m3, m1
    vpaddd         m2, m2, m4
    vpaddd         m3, m3, m5
    vpsrad         m2, m2, 15
    vpsrad         m3, m3, 15
    vpackssdw      m2, m2, m3
    vpermq         m2, m2, 0xD8
    movu  [out0q + iq], m2

    vpmovsxwd      m2, [in1q + iq]
    vpmovsxwd      m3, [in1q + iq + 16]
    vpmulld        m2, m2, m12
    vpmulld        m3, m3, m12
    vpmovsxwd      m4, [in5q + iq]
    vpmovsxwd      m5, [in5q + iq + 16]
    vpmulld        m4, m4, m13
    vpmulld        m5, m5, m13
    vpaddd         m2, m2, m0
    vpaddd         m3, m3, m1
    vpaddd         m2, m2, m4
    vpaddd         m3, m3, m5
    vpsrad         m2, m2, 15
    vpsrad         m3, m3, 15
    vpackssdw      m2, m2, m3
    vpermq         m2, m2, 0xD8
    movu  [out1q + iq], m2

    add            iq, 32
    cmp            iq, lenq
    jle .loop16

.tail8:
    add          lenq, 16
    cmp            iq, lenq
    jg .tail_scalar
    vpmovsxwd      m0, [in2q + iq]
    vpmulld        m0, m0, m8
    vpmovsxwd      m2, [in3q + iq]
    vpmulld        m2, m2, m9
    vpaddd         m0, m0, m2
    vpaddd         m0, m0, m14

    vpmovsxwd      m2, [in0q + iq]
    vpmulld        m2, m2, m10
    vpmovsxwd      m4, [in4q + iq]
    vpmulld        m4, m4, m11
    vpaddd         m2, m2, m0
    vpaddd         m2, m2, m4
    vpsrad         m2, m2, 15
    vextracti128  xm3, m2, 1
    vpackssdw     xm2, xm2, xm3
    vmovdqu [out0q + iq], xm2

    vpmovsxwd      m2, [in1q + iq]
    vpmulld        m2, m2, m12
    vpmovsxwd      m4, [in5q + iq]
    vpmulld        m4, m4, m13
    vpaddd         m2, m2, m0
    vpaddd         m2, m2, m4
    vpsrad         m2, m2, 15
    vextracti128  xm3, m2, 1
    vpackssdw     xm2, xm2, xm3
    vmovdqu [out1q + iq], xm2
    add            iq, 16

.tail_scalar:
    add          lenq, 16
    cmp            iq, lenq
    jge .done
.scalar_loop:
    movsx         t0d, word [in2q + iq]
    imul          t0d, dword [coeffpq +  8]
    movsx         t1d, word [in3q + iq]
    imul          t1d, dword [coeffpq + 12]
    lea           t0d, [t0d + t1d + 16384]

    movsx         t1d, word [in0q + iq]
    imul          t1d, dword [coeffpq +  0]
    add           t1d, t0d
    vmovd         xm0, t1d
    movsx         t1d, word [in4q + iq]
    imul          t1d, dword [coeffpq + 16]
    vmovd         xm1, t1d
    vpaddd        xm0, xm0, xm1
    vpsrad        xm0, xm0, 15
    vpackssdw     xm0, xm0, xm0
    vmovd         t1d, xm0
    mov   [out0q + iq], t1w

    movsx         t1d, word [in1q + iq]
    imul          t1d, dword [coeffpq + 28]
    add           t0d, t1d
    movsx         t1d, word [in5q + iq]
    imul          t1d, dword [coeffpq + 44]
    add           t0d, t1d
    sar           t0d, 15
    vmovd         xm0, t0d
    vpackssdw     xm0, xm0, xm0
    vmovd         t0d, xm0
    mov   [out1q + iq], t0w

    add            iq, 2
    cmp            iq, lenq
    jl .scalar_loop
.done:
    RET

; General 32-bit coeff vpmulld path for mix8to2_clip_s16 (handles coeffs >= 32768)
cglobal mix8to2_clip_s16, 4, 15, 16, out0, in0, coeffp, len, out1, in1, in2, in3, in4, in5, in6, in7, i, t0, t1
    test         lenq, lenq
    jle .done
    vpbroadcastd   m8, [coeffpq +  8]       ; c[0][2]
    vpbroadcastd   m9, [coeffpq + 12]       ; c[0][3]
    vpbroadcastd  m10, [coeffpq +  0]       ; c[0][0]
    vpbroadcastd  m11, [coeffpq + 16]       ; c[0][4]
    vpbroadcastd  m12, [coeffpq + 24]       ; c[0][6]
    vpbroadcastd  m13, [coeffpq + 36]       ; c[1][1]
    vpbroadcastd  m14, [coeffpq + 52]       ; c[1][5]
    vpbroadcastd  m15, [coeffpq + 60]       ; c[1][7]

    mov         out1q, [out0q + 8]
    mov         out0q, [out0q + 0]
    mov          in1q, [in0q +  8]
    mov          in2q, [in0q + 16]
    mov          in3q, [in0q + 24]
    mov          in4q, [in0q + 32]
    mov          in5q, [in0q + 40]
    mov          in6q, [in0q + 48]
    mov          in7q, [in0q + 56]
    mov          in0q, [in0q +  0]

    add          lenq, lenq
    xor            iq, iq
    sub          lenq, 32
    jl .tail8
    align 16
.loop16:
    vpmovsxwd      m0, [in2q + iq]
    vpmovsxwd      m1, [in2q + iq + 16]
    vpmulld        m0, m0, m8
    vpmulld        m1, m1, m8
    vpmovsxwd      m2, [in3q + iq]
    vpmovsxwd      m3, [in3q + iq + 16]
    vpmulld        m2, m2, m9
    vpmulld        m3, m3, m9
    vpaddd         m0, m0, m2
    vpaddd         m1, m1, m3
    vpaddd         m0, m0, [dw_16384]
    vpaddd         m1, m1, [dw_16384]

    vpmovsxwd      m2, [in0q + iq]
    vpmovsxwd      m3, [in0q + iq + 16]
    vpmulld        m2, m2, m10
    vpmulld        m3, m3, m10
    vpmovsxwd      m4, [in4q + iq]
    vpmovsxwd      m5, [in4q + iq + 16]
    vpmulld        m4, m4, m11
    vpmulld        m5, m5, m11
    vpaddd         m2, m2, m0
    vpaddd         m3, m3, m1
    vpaddd         m2, m2, m4
    vpaddd         m3, m3, m5
    vpmovsxwd      m4, [in6q + iq]
    vpmovsxwd      m5, [in6q + iq + 16]
    vpmulld        m4, m4, m12
    vpmulld        m5, m5, m12
    vpaddd         m2, m2, m4
    vpaddd         m3, m3, m5
    vpsrad         m2, m2, 15
    vpsrad         m3, m3, 15
    vpackssdw      m2, m2, m3
    vpermq         m2, m2, 0xD8
    movu  [out0q + iq], m2

    vpmovsxwd      m2, [in1q + iq]
    vpmovsxwd      m3, [in1q + iq + 16]
    vpmulld        m2, m2, m13
    vpmulld        m3, m3, m13
    vpmovsxwd      m4, [in5q + iq]
    vpmovsxwd      m5, [in5q + iq + 16]
    vpmulld        m4, m4, m14
    vpmulld        m5, m5, m14
    vpaddd         m2, m2, m0
    vpaddd         m3, m3, m1
    vpaddd         m2, m2, m4
    vpaddd         m3, m3, m5
    vpmovsxwd      m4, [in7q + iq]
    vpmovsxwd      m5, [in7q + iq + 16]
    vpmulld        m4, m4, m15
    vpmulld        m5, m5, m15
    vpaddd         m2, m2, m4
    vpaddd         m3, m3, m5
    vpsrad         m2, m2, 15
    vpsrad         m3, m3, 15
    vpackssdw      m2, m2, m3
    vpermq         m2, m2, 0xD8
    movu  [out1q + iq], m2

    add            iq, 32
    cmp            iq, lenq
    jle .loop16

.tail8:
    add          lenq, 16
    cmp            iq, lenq
    jg .tail_scalar
    vpmovsxwd      m0, [in2q + iq]
    vpmulld        m0, m0, m8
    vpmovsxwd      m2, [in3q + iq]
    vpmulld        m2, m2, m9
    vpaddd         m0, m0, m2
    vpaddd         m0, m0, [dw_16384]

    vpmovsxwd      m2, [in0q + iq]
    vpmulld        m2, m2, m10
    vpmovsxwd      m4, [in4q + iq]
    vpmulld        m4, m4, m11
    vpaddd         m2, m2, m0
    vpaddd         m2, m2, m4
    vpmovsxwd      m4, [in6q + iq]
    vpmulld        m4, m4, m12
    vpaddd         m2, m2, m4
    vpsrad         m2, m2, 15
    vextracti128  xm3, m2, 1
    vpackssdw     xm2, xm2, xm3
    vmovdqu [out0q + iq], xm2

    vpmovsxwd      m2, [in1q + iq]
    vpmulld        m2, m2, m13
    vpmovsxwd      m4, [in5q + iq]
    vpmulld        m4, m4, m14
    vpaddd         m2, m2, m0
    vpaddd         m2, m2, m4
    vpmovsxwd      m4, [in7q + iq]
    vpmulld        m4, m4, m15
    vpaddd         m2, m2, m4
    vpsrad         m2, m2, 15
    vextracti128  xm3, m2, 1
    vpackssdw     xm2, xm2, xm3
    vmovdqu [out1q + iq], xm2
    add            iq, 16

.tail_scalar:
    add          lenq, 16
    cmp            iq, lenq
    jge .done
.scalar_loop:
    movsx         t0d, word [in2q + iq]
    imul          t0d, dword [coeffpq +  8]
    movsx         t1d, word [in3q + iq]
    imul          t1d, dword [coeffpq + 12]
    lea           t0d, [t0d + t1d + 16384]

    movsx         t1d, word [in0q + iq]
    imul          t1d, dword [coeffpq +  0]
    add           t1d, t0d
    vmovd         xm0, t1d
    movsx         t1d, word [in4q + iq]
    imul          t1d, dword [coeffpq + 16]
    vmovd         xm1, t1d
    vpaddd        xm0, xm0, xm1
    movsx         t1d, word [in6q + iq]
    imul          t1d, dword [coeffpq + 24]
    vmovd         xm1, t1d
    vpaddd        xm0, xm0, xm1
    vpsrad        xm0, xm0, 15
    vpackssdw     xm0, xm0, xm0
    vmovd         t1d, xm0
    mov   [out0q + iq], t1w

    movsx         t1d, word [in1q + iq]
    imul          t1d, dword [coeffpq + 36]
    add           t0d, t1d
    movsx         t1d, word [in5q + iq]
    imul          t1d, dword [coeffpq + 52]
    add           t0d, t1d
    movsx         t1d, word [in7q + iq]
    imul          t1d, dword [coeffpq + 60]
    add           t0d, t1d
    sar           t0d, 15
    vmovd         xm0, t0d
    vpackssdw     xm0, xm0, xm0
    vmovd         t0d, xm0
    mov   [out1q + iq], t0w

    add            iq, 2
    cmp            iq, lenq
    jl .scalar_loop
.done:
    RET

;------------------------------------------------------------------------------
; General N->1 rematrix SIMD kernels (S16P and S32P, arbitrary nb_in & len >= 0)
;------------------------------------------------------------------------------

; void ff_mix_n_1_s16_avx2(int16_t *out, const int16_t *const *ins,
;                          const int32_t *coeffs, int nb_in, int64_t len)
; Caller guarantees all |coeffs[j]| <= 32767 and sum(|coeffs[j]|) <= 65535.
cglobal mix_n_1_s16, 5, 10, 6, out, ins, coeffs, nb_in, len, i, j, ptr0, ptr1, t0
    test         lenq, lenq
    jle .done
    movsxd     nb_inq, nb_ind
    test       nb_inq, nb_inq
    jle .done
    add          lenq, lenq
    xor            iq, iq
    sub          lenq, 32
    jl .tail8
    align 16
.loop16:
    vmovdqa        m0, [dw_16384]
    vmovdqa        m1, m0
    xor            jq, jq
    lea         ptr1q, [nb_inq - 1]
    cmp            jq, ptr1q
    jge .odd16
.pair16:
    mov         ptr0q, [insq + jq*8    ]
    mov           t0q, [insq + jq*8 + 8]
    vpbroadcastw   m4, [coeffsq + jq*4    ]
    vpbroadcastw   m5, [coeffsq + jq*4 + 4]
    vpunpcklwd     m4, m4, m5
    vmovdqu        m2, [ptr0q + iq]
    vmovdqu        m5, [t0q   + iq]
    vpunpcklwd     m3, m2, m5
    vpunpckhwd     m2, m2, m5
    vpmaddwd       m3, m3, m4
    vpmaddwd       m2, m2, m4
    vpaddd         m0, m0, m3
    vpaddd         m1, m1, m2
    add            jq, 2
    cmp            jq, ptr1q
    jl .pair16
.odd16:
    cmp            jq, nb_inq
    jge .pack16
    mov         ptr0q, [insq + jq*8]
    vpxor          m5, m5, m5
    vpbroadcastw   m4, [coeffsq + jq*4]
    vpunpcklwd     m4, m4, m5
    vmovdqu        m2, [ptr0q + iq]
    vpunpcklwd     m3, m2, m5
    vpunpckhwd     m2, m2, m5
    vpmaddwd       m3, m3, m4
    vpmaddwd       m2, m2, m4
    vpaddd         m0, m0, m3
    vpaddd         m1, m1, m2
.pack16:
    vpsrad         m0, m0, 15
    vpsrad         m1, m1, 15
    vpackssdw      m0, m0, m1
    vmovdqu [outq + iq], m0
    add            iq, 32
    cmp            iq, lenq
    jle .loop16

.tail8:
    add          lenq, 16
    cmp            iq, lenq
    jg .tail_scalar
    vmovdqa       xm0, [dw_16384]
    vmovdqa       xm1, xm0
    xor            jq, jq
    lea         ptr1q, [nb_inq - 1]
    cmp            jq, ptr1q
    jge .odd8
.pair8:
    mov         ptr0q, [insq + jq*8    ]
    mov           t0q, [insq + jq*8 + 8]
    vpbroadcastw  xm4, [coeffsq + jq*4    ]
    vpbroadcastw  xm5, [coeffsq + jq*4 + 4]
    vpunpcklwd    xm4, xm4, xm5
    vmovdqu       xm2, [ptr0q + iq]
    vmovdqu       xm5, [t0q   + iq]
    vpunpcklwd    xm3, xm2, xm5
    vpunpckhwd    xm2, xm2, xm5
    vpmaddwd      xm3, xm3, xm4
    vpmaddwd      xm2, xm2, xm4
    vpaddd        xm0, xm0, xm3
    vpaddd        xm1, xm1, xm2
    add            jq, 2
    cmp            jq, ptr1q
    jl .pair8
.odd8:
    cmp            jq, nb_inq
    jge .pack8
    mov         ptr0q, [insq + jq*8]
    vpxor         xm5, xm5, xm5
    vpbroadcastw  xm4, [coeffsq + jq*4]
    vpunpcklwd    xm4, xm4, xm5
    vmovdqu       xm2, [ptr0q + iq]
    vpunpcklwd    xm3, xm2, xm5
    vpunpckhwd    xm2, xm2, xm5
    vpmaddwd      xm3, xm3, xm4
    vpmaddwd      xm2, xm2, xm4
    vpaddd        xm0, xm0, xm3
    vpaddd        xm1, xm1, xm2
.pack8:
    vpsrad        xm0, xm0, 15
    vpsrad        xm1, xm1, 15
    vpackssdw     xm0, xm0, xm1
    vmovdqu [outq + iq], xm0
    add            iq, 16

.tail_scalar:
    add          lenq, 16
    cmp            iq, lenq
    jge .done
.scalar_loop:
    mov           t0d, 16384
    xor            jq, jq
.scalar_inner:
    mov         ptr0q, [insq + jq*8]
    movsx       ptr1d, word [ptr0q + iq]
    imul        ptr1d, dword [coeffsq + jq*4]
    add           t0d, ptr1d
    inc            jq
    cmp            jq, nb_inq
    jl .scalar_inner
    sar           t0d, 15
    vmovd         xm0, t0d
    vpackssdw     xm0, xm0, xm0
    vmovd         t0d, xm0
    mov   [outq + iq], t0w
    add            iq, 2
    cmp            iq, lenq
    jl .scalar_loop
.done:
    RET

; void ff_mix_n_1_s32_avx2(int32_t *out, const int32_t *const *ins,
;                          const int32_t *coeffs, int nb_in, int64_t len)
; Exact 64-bit accumulation + av_clipl_int32((v + 16384) >> 15).
; 16 samples/iter using vmovdqu + vpsrlq 32 + vpmuldq (zero vpmovsxdq / zero vpermq!).
cglobal mix_n_1_s32, 5, 10, 12, out, ins, coeffs, nb_in, len, i, j, ptr, acc, tmp
    test         lenq, lenq
    jle .done
    movsxd     nb_inq, nb_ind
    test       nb_inq, nb_inq
    jle .done
    vmovdqa        m6, [q_i32max]
    vmovdqa        m7, [q_i32min]
    vmovdqa        m8, [q_sign64]
    vmovdqa        m9, [q_sign64_shr15]
    shl          lenq, 2
    xor            iq, iq
    sub          lenq, 64
    jl .tail8
    align 16
.loop16:
    vmovdqa        m0, [q_16384]
    vmovdqa        m1, m0
    vmovdqa        m2, m0
    vmovdqa        m3, m0
    xor            jq, jq
.inner16:
    mov          ptrq, [insq + jq*8]
    vpbroadcastd  m11, [coeffsq + jq*4]
    vmovdqu        m4, [ptrq + iq     ]
    vpmuldq        m5, m4, m11
    vpsrlq         m4, m4, 32
    vpmuldq        m4, m4, m11
    vpaddq         m0, m0, m5
    vpaddq         m1, m1, m4
    vmovdqu        m4, [ptrq + iq + 32]
    vpmuldq        m5, m4, m11
    vpsrlq         m4, m4, 32
    vpmuldq        m4, m4, m11
    vpaddq         m2, m2, m5
    vpaddq         m3, m3, m4
    inc            jq
    cmp            jq, nb_inq
    jl .inner16

    vpxor          m0, m0, m8
    vpxor          m1, m1, m8
    vpxor          m2, m2, m8
    vpxor          m3, m3, m8
    vpsrlq         m0, m0, 15
    vpsrlq         m1, m1, 15
    vpsrlq         m2, m2, 15
    vpsrlq         m3, m3, 15
    vpsubq         m0, m0, m9
    vpsubq         m1, m1, m9
    vpsubq         m2, m2, m9
    vpsubq         m3, m3, m9

    vpcmpgtq      m10, m0, m6
    vblendvpd      m0, m0, m6, m10
    vpcmpgtq      m10, m7, m0
    vblendvpd      m0, m0, m7, m10
    vpcmpgtq      m10, m1, m6
    vblendvpd      m1, m1, m6, m10
    vpcmpgtq      m10, m7, m1
    vblendvpd      m1, m1, m7, m10
    vpsllq         m1, m1, 32
    vpblendd       m0, m0, m1, 0xAA
    vmovdqu [outq + iq     ], m0

    vpcmpgtq      m10, m2, m6
    vblendvpd      m2, m2, m6, m10
    vpcmpgtq      m10, m7, m2
    vblendvpd      m2, m2, m7, m10
    vpcmpgtq      m10, m3, m6
    vblendvpd      m3, m3, m6, m10
    vpcmpgtq      m10, m7, m3
    vblendvpd      m3, m3, m7, m10
    vpsllq         m3, m3, 32
    vpblendd       m2, m2, m3, 0xAA
    vmovdqu [outq + iq + 32], m2

    add            iq, 64
    cmp            iq, lenq
    jle .loop16

.tail8:
    add          lenq, 32
    cmp            iq, lenq
    jg .tail4
    vmovdqa        m0, [q_16384]
    vmovdqa        m1, m0
    xor            jq, jq
.inner8:
    mov          ptrq, [insq + jq*8]
    vpbroadcastd  m11, [coeffsq + jq*4]
    vmovdqu        m4, [ptrq + iq]
    vpmuldq        m5, m4, m11
    vpsrlq         m4, m4, 32
    vpmuldq        m4, m4, m11
    vpaddq         m0, m0, m5
    vpaddq         m1, m1, m4
    inc            jq
    cmp            jq, nb_inq
    jl .inner8
    vpxor          m0, m0, m8
    vpxor          m1, m1, m8
    vpsrlq         m0, m0, 15
    vpsrlq         m1, m1, 15
    vpsubq         m0, m0, m9
    vpsubq         m1, m1, m9
    vpcmpgtq      m10, m0, m6
    vblendvpd      m0, m0, m6, m10
    vpcmpgtq      m10, m7, m0
    vblendvpd      m0, m0, m7, m10
    vpcmpgtq      m10, m1, m6
    vblendvpd      m1, m1, m6, m10
    vpcmpgtq      m10, m7, m1
    vblendvpd      m1, m1, m7, m10
    vpsllq         m1, m1, 32
    vpblendd       m0, m0, m1, 0xAA
    vmovdqu [outq + iq], m0
    add            iq, 32

.tail4:
    add          lenq, 16
    cmp            iq, lenq
    jg .tail_scalar
    vmovdqa       xm0, [q_16384]
    vmovdqa       xm1, xm0
    xor            jq, jq
.inner4:
    mov          ptrq, [insq + jq*8]
    vpbroadcastd xm11, [coeffsq + jq*4]
    vmovdqu       xm4, [ptrq + iq]
    vpmuldq       xm5, xm4, xm11
    vpsrlq        xm4, xm4, 32
    vpmuldq       xm4, xm4, xm11
    vpaddq        xm0, xm0, xm5
    vpaddq        xm1, xm1, xm4
    inc            jq
    cmp            jq, nb_inq
    jl .inner4
    vpxor         xm0, xm0, xm8
    vpxor         xm1, xm1, xm8
    vpsrlq        xm0, xm0, 15
    vpsrlq        xm1, xm1, 15
    vpsubq        xm0, xm0, xm9
    vpsubq        xm1, xm1, xm9
    vpcmpgtq     xm10, xm0, xm6
    vblendvpd     xm0, xm0, xm6, xm10
    vpcmpgtq     xm10, xm7, xm0
    vblendvpd     xm0, xm0, xm7, xm10
    vpcmpgtq     xm10, xm1, xm6
    vblendvpd     xm1, xm1, xm6, xm10
    vpcmpgtq     xm10, xm7, xm1
    vblendvpd     xm1, xm1, xm7, xm10
    vpsllq        xm1, xm1, 32
    vpblendd      xm0, xm0, xm1, 0x0A
    vmovdqu [outq + iq], xm0
    add            iq, 16

.tail_scalar:
    add          lenq, 16
    cmp            iq, lenq
    jge .done
.scalar_loop:
    mov          accq, 16384
    xor            jq, jq
.scalar_inner:
    mov          ptrq, [insq + jq*8]
    movsxd       tmpq, dword [ptrq + iq]
    movsxd       ptrq, dword [coeffsq + jq*4]
    imul         tmpq, ptrq
    add          accq, tmpq
    inc            jq
    cmp            jq, nb_inq
    jl .scalar_inner
    sar          accq, 15
    mov          tmpq, 0x7FFFFFFF
    cmp          accq, tmpq
    cmovg        accq, tmpq
    mov          tmpq, -2147483648
    cmp          accq, tmpq
    cmovl        accq, tmpq
    mov   [outq + iq], accd
    add            iq, 4
    cmp            iq, lenq
    jl .scalar_loop
.done:
    RET
%endif ; HAVE_AVX2_EXTERNAL

%if HAVE_AVX512_EXTERNAL
; 512-bit AVX-512F + AVX-512VL (Skylake-X baseline):
; 32 samples/iter (4x ZMM 64-bit accumulators) + vpsraq + vpmovsqd (1-insn exact saturated pack).
INIT_ZMM avx512
cglobal mix_n_1_s32, 5, 10, 6, out, ins, coeffs, nb_in, len, i, j, ptr, acc, tmp
    test         lenq, lenq
    jle .done
    movsxd     nb_inq, nb_ind
    test       nb_inq, nb_inq
    jle .done
    shl          lenq, 2
    xor            iq, iq
    sub          lenq, 128
    jl .tail16
    align 16
.loop32:
    vpbroadcastq   m0, [q_16384]
    vmovdqa64      m1, m0
    vmovdqa64      m2, m0
    vmovdqa64      m3, m0
    xor            jq, jq
.inner32:
    mov          ptrq, [insq + jq*8]
    vpbroadcastd   m4, [coeffsq + jq*4]
    vpmovsxdq      m5, [ptrq + iq     ]
    vpmuldq        m5, m5, m4
    vpaddq         m0, m0, m5
    vpmovsxdq      m5, [ptrq + iq + 32]
    vpmuldq        m5, m5, m4
    vpaddq         m1, m1, m5
    vpmovsxdq      m5, [ptrq + iq + 64]
    vpmuldq        m5, m5, m4
    vpaddq         m2, m2, m5
    vpmovsxdq      m5, [ptrq + iq + 96]
    vpmuldq        m5, m5, m4
    vpaddq         m3, m3, m5
    inc            jq
    cmp            jq, nb_inq
    jl .inner32
    vpsraq         m0, m0, 15
    vpsraq         m1, m1, 15
    vpsraq         m2, m2, 15
    vpsraq         m3, m3, 15
    vpmovsqd [outq + iq     ], m0
    vpmovsqd [outq + iq + 32], m1
    vpmovsqd [outq + iq + 64], m2
    vpmovsqd [outq + iq + 96], m3
    add            iq, 128
    cmp            iq, lenq
    jle .loop32

.tail16:
    add          lenq, 64
    cmp            iq, lenq
    jg .tail8
    vpbroadcastq   m0, [q_16384]
    vmovdqa64      m1, m0
    xor            jq, jq
.inner16:
    mov          ptrq, [insq + jq*8]
    vpbroadcastd   m4, [coeffsq + jq*4]
    vpmovsxdq      m5, [ptrq + iq     ]
    vpmuldq        m5, m5, m4
    vpaddq         m0, m0, m5
    vpmovsxdq      m5, [ptrq + iq + 32]
    vpmuldq        m5, m5, m4
    vpaddq         m1, m1, m5
    inc            jq
    cmp            jq, nb_inq
    jl .inner16
    vpsraq         m0, m0, 15
    vpsraq         m1, m1, 15
    vpmovsqd [outq + iq     ], m0
    vpmovsqd [outq + iq + 32], m1
    add            iq, 64

.tail8:
    add          lenq, 32
    cmp            iq, lenq
    jg .tail4
    vpbroadcastq   m0, [q_16384]
    xor            jq, jq
.inner8:
    mov          ptrq, [insq + jq*8]
    vpbroadcastd   m4, [coeffsq + jq*4]
    vpmovsxdq      m5, [ptrq + iq]
    vpmuldq        m5, m5, m4
    vpaddq         m0, m0, m5
    inc            jq
    cmp            jq, nb_inq
    jl .inner8
    vpsraq         m0, m0, 15
    vpmovsqd [outq + iq], m0
    add            iq, 32

.tail4:
    add          lenq, 16
    cmp            iq, lenq
    jg .tail_scalar
    vpbroadcastq  ym0, [q_16384]
    xor            jq, jq
.inner4:
    mov          ptrq, [insq + jq*8]
    vpbroadcastd  ym4, [coeffsq + jq*4]
    vpmovsxdq     ym5, [ptrq + iq]
    vpmuldq       ym5, ym5, ym4
    vpaddq        ym0, ym0, ym5
    inc            jq
    cmp            jq, nb_inq
    jl .inner4
    vpsraq        ym0, ym0, 15
    vpmovsqd [outq + iq], ym0
    add            iq, 16

.tail_scalar:
    add          lenq, 16
    cmp            iq, lenq
    jge .done
.scalar_loop:
    mov          accq, 16384
    xor            jq, jq
.scalar_inner:
    mov          ptrq, [insq + jq*8]
    movsxd       tmpq, dword [ptrq + iq]
    movsxd       ptrq, dword [coeffsq + jq*4]
    imul         tmpq, ptrq
    add          accq, tmpq
    inc            jq
    cmp            jq, nb_inq
    jl .scalar_inner
    sar          accq, 15
    mov          tmpq, 0x7FFFFFFF
    cmp          accq, tmpq
    cmovg        accq, tmpq
    mov          tmpq, -2147483648
    cmp          accq, tmpq
    cmovl        accq, tmpq
    mov   [outq + iq], accd
    add            iq, 4
    cmp            iq, lenq
    jl .scalar_loop
.done:
    RET
%endif ; HAVE_AVX512_EXTERNAL

;------------------------------------------------------------------------------
; General N->1 FLTP rematrix SIMD kernels (AVX / FMA3 / AVX-512)
;------------------------------------------------------------------------------

%macro MIX_N_1_FLT_FN 0
cglobal mix_n_1_float, 5, 8, 6, out, ins, coeffs, nb_in, len, i, j, ptr
    test         lenq, lenq
    jle .done
    movsxd     nb_inq, nb_ind
    test       nb_inq, nb_inq
    jle .done
    shl          lenq, 2
    xor            iq, iq
    sub          lenq, mmsize*4
    jl .tail2
    align 16
.loop4:
    mov          ptrq, [insq]
    vbroadcastss   m4, [coeffsq]
    vmulps         m0, m4, [ptrq + iq           ]
    vmulps         m1, m4, [ptrq + iq + mmsize  ]
    vmulps         m2, m4, [ptrq + iq + mmsize*2]
    vmulps         m3, m4, [ptrq + iq + mmsize*3]
    mov            jq, 1
    cmp            jq, nb_inq
    jge .store4
.inner4:
    mov          ptrq, [insq + jq*8]
    vbroadcastss   m4, [coeffsq + jq*4]
%if cpuflag(fma3) || cpuflag(avx512)
    vfmadd231ps    m0, m4, [ptrq + iq           ]
    vfmadd231ps    m1, m4, [ptrq + iq + mmsize  ]
    vfmadd231ps    m2, m4, [ptrq + iq + mmsize*2]
    vfmadd231ps    m3, m4, [ptrq + iq + mmsize*3]
%else
    vmulps         m5, m4, [ptrq + iq           ]
    vaddps         m0, m0, m5
    vmulps         m5, m4, [ptrq + iq + mmsize  ]
    vaddps         m1, m1, m5
    vmulps         m5, m4, [ptrq + iq + mmsize*2]
    vaddps         m2, m2, m5
    vmulps         m5, m4, [ptrq + iq + mmsize*3]
    vaddps         m3, m3, m5
%endif
    inc            jq
    cmp            jq, nb_inq
    jl .inner4
.store4:
    vmovups [outq + iq           ], m0
    vmovups [outq + iq + mmsize  ], m1
    vmovups [outq + iq + mmsize*2], m2
    vmovups [outq + iq + mmsize*3], m3
    add            iq, mmsize*4
    cmp            iq, lenq
    jle .loop4

.tail2:
    add          lenq, mmsize*2
    cmp            iq, lenq
    jg .tail1
    mov          ptrq, [insq]
    vbroadcastss   m4, [coeffsq]
    vmulps         m0, m4, [ptrq + iq         ]
    vmulps         m1, m4, [ptrq + iq + mmsize]
    mov            jq, 1
    cmp            jq, nb_inq
    jge .store2
.inner2:
    mov          ptrq, [insq + jq*8]
    vbroadcastss   m4, [coeffsq + jq*4]
%if cpuflag(fma3) || cpuflag(avx512)
    vfmadd231ps    m0, m4, [ptrq + iq         ]
    vfmadd231ps    m1, m4, [ptrq + iq + mmsize]
%else
    vmulps         m5, m4, [ptrq + iq         ]
    vaddps         m0, m0, m5
    vmulps         m5, m4, [ptrq + iq + mmsize]
    vaddps         m1, m1, m5
%endif
    inc            jq
    cmp            jq, nb_inq
    jl .inner2
.store2:
    vmovups [outq + iq         ], m0
    vmovups [outq + iq + mmsize], m1
    add            iq, mmsize*2

.tail1:
    add          lenq, mmsize
    cmp            iq, lenq
    jg .tail_half
    mov          ptrq, [insq]
    vbroadcastss   m4, [coeffsq]
    vmulps         m0, m4, [ptrq + iq]
    mov            jq, 1
    cmp            jq, nb_inq
    jge .store1
.inner1:
    mov          ptrq, [insq + jq*8]
    vbroadcastss   m4, [coeffsq + jq*4]
%if cpuflag(fma3) || cpuflag(avx512)
    vfmadd231ps    m0, m4, [ptrq + iq]
%else
    vmulps         m5, m4, [ptrq + iq]
    vaddps         m0, m0, m5
%endif
    inc            jq
    cmp            jq, nb_inq
    jl .inner1
.store1:
    vmovups [outq + iq], m0
    add            iq, mmsize

.tail_half:
%if mmsize == 64
    add          lenq, 32
    cmp            iq, lenq
    jg .tail4
    mov          ptrq, [insq]
    vbroadcastss  ym4, [coeffsq]
    vmulps        ym0, ym4, [ptrq + iq]
    mov            jq, 1
    cmp            jq, nb_inq
    jge .store_ymm
.inner_ymm:
    mov          ptrq, [insq + jq*8]
    vbroadcastss  ym4, [coeffsq + jq*4]
    vfmadd231ps   ym0, ym4, [ptrq + iq]
    inc            jq
    cmp            jq, nb_inq
    jl .inner_ymm
.store_ymm:
    vmovups [outq + iq], ym0
    add            iq, 32
.tail4:
    add          lenq, 16
%else
    add          lenq, 16
%endif
    cmp            iq, lenq
    jg .tail_scalar
    mov          ptrq, [insq]
    vbroadcastss  xm4, [coeffsq]
    vmulps        xm0, xm4, [ptrq + iq]
    mov            jq, 1
    cmp            jq, nb_inq
    jge .store4f
.inner4f:
    mov          ptrq, [insq + jq*8]
    vbroadcastss  xm4, [coeffsq + jq*4]
%if cpuflag(fma3) || cpuflag(avx512)
    vfmadd231ps   xm0, xm4, [ptrq + iq]
%else
    vmulps        xm5, xm4, [ptrq + iq]
    vaddps        xm0, xm0, xm5
%endif
    inc            jq
    cmp            jq, nb_inq
    jl .inner4f
.store4f:
    vmovups [outq + iq], xm0
    add            iq, 16

.tail_scalar:
    add          lenq, 16
    cmp            iq, lenq
    jge .done
.scalar_loop:
    mov          ptrq, [insq]
    vmovss        xm4, [coeffsq]
    vmulss        xm0, xm4, [ptrq + iq]
    mov            jq, 1
    cmp            jq, nb_inq
    jge .store_scalar
.scalar_inner:
    mov          ptrq, [insq + jq*8]
    vmovss        xm4, [coeffsq + jq*4]
%if cpuflag(fma3) || cpuflag(avx512)
    vfmadd231ss   xm0, xm4, [ptrq + iq]
%else
    vmulss        xm5, xm4, [ptrq + iq]
    vaddss        xm0, xm0, xm5
%endif
    inc            jq
    cmp            jq, nb_inq
    jl .scalar_inner
.store_scalar:
    vmovss [outq + iq], xm0
    add            iq, 4
    cmp            iq, lenq
    jl .scalar_loop
.done:
    RET
%endmacro

%if HAVE_AVX_EXTERNAL
INIT_YMM avx
MIX_N_1_FLT_FN
%endif

%if HAVE_FMA3_EXTERNAL
INIT_YMM fma3
MIX_N_1_FLT_FN
%endif

%if HAVE_AVX512_EXTERNAL
INIT_ZMM avx512
MIX_N_1_FLT_FN
%endif

%endif ; ARCH_X86_64
