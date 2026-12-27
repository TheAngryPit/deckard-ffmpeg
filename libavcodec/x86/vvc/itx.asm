;******************************************************************************
;* VVC AVX2 inverse transform and residual addition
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
pd_max_8:  times 8 dd 255
pd_max_10: times 8 dd 1023
pd_max_12: times 8 dd 4095
pd_83:     times 8 dd 83
pd_36:     times 8 dd 36
pd_rev4:   dd 3, 2, 1, 0
ALIGN 32
pd_rev8:   dd 7, 6, 5, 4, 3, 2, 1, 0

; Transposed odd-part DCT2 matrices [k_odd][N/2] (signed int8_t)
ALIGN 32
dct2_o8:
    db   89,   75,   50,   18
    db   75,  -18,  -89,  -50
    db   50,  -89,   18,   75
    db   18,  -50,   75,  -89

ALIGN 32
dct2_o16:
    db   90,   87,   80,   70,   57,   43,   25,    9
    db   87,   57,    9,  -43,  -80,  -90,  -70,  -25
    db   80,    9,  -70,  -87,  -25,   57,   90,   43
    db   70,  -43,  -87,    9,   90,   25,  -80,  -57
    db   57,  -80,  -25,   90,   -9,  -87,   43,   70
    db   43,  -90,   57,   25,  -87,   70,    9,  -80
    db   25,  -70,   90,  -80,   43,    9,  -57,   87
    db    9,  -25,   43,  -57,   70,  -80,   87,  -90

ALIGN 32
dct2_o32:
    db   90,   90,   88,   85,   82,   78,   73,   67,   61,   54,   46,   38,   31,   22,   13,    4
    db   90,   82,   67,   46,   22,   -4,  -31,  -54,  -73,  -85,  -90,  -88,  -78,  -61,  -38,  -13
    db   88,   67,   31,  -13,  -54,  -82,  -90,  -78,  -46,   -4,   38,   73,   90,   85,   61,   22
    db   85,   46,  -13,  -67,  -90,  -73,  -22,   38,   82,   88,   54,   -4,  -61,  -90,  -78,  -31
    db   82,   22,  -54,  -90,  -61,   13,   78,   85,   31,  -46,  -90,  -67,    4,   73,   88,   38
    db   78,   -4,  -82,  -73,   13,   85,   67,  -22,  -88,  -61,   31,   90,   54,  -38,  -90,  -46
    db   73,  -31,  -90,  -22,   78,   67,  -38,  -90,  -13,   82,   61,  -46,  -88,   -4,   85,   54
    db   67,  -54,  -78,   38,   85,  -22,  -90,    4,   90,   13,  -88,  -31,   82,   46,  -73,  -61
    db   61,  -73,  -46,   82,   31,  -88,  -13,   90,   -4,  -90,   22,   85,  -38,  -78,   54,   67
    db   54,  -85,   -4,   88,  -46,  -61,   82,   13,  -90,   38,   67,  -78,  -22,   90,  -31,  -73
    db   46,  -90,   38,   54,  -90,   31,   61,  -88,   22,   67,  -85,   13,   73,  -82,    4,   78
    db   38,  -88,   73,   -4,  -67,   90,  -46,  -31,   85,  -78,   13,   61,  -90,   54,   22,  -82
    db   31,  -78,   90,  -61,    4,   54,  -88,   82,  -38,  -22,   73,  -90,   67,  -13,  -46,   85
    db   22,  -61,   85,  -90,   73,  -38,   -4,   46,  -78,   90,  -82,   54,  -13,  -31,   67,  -88
    db   13,  -38,   61,  -78,   88,  -90,   85,  -73,   54,  -31,    4,   22,  -46,   67,  -82,   90
    db    4,  -13,   22,  -31,   38,  -46,   54,  -61,   67,  -73,   78,  -82,   85,  -88,   90,  -90

ALIGN 32
dct2_o64:
    db   91,   90,   90,   90,   88,   87,   86,   84,   83,   81,   79,   77,   73,   71,   69,   65
    db   62,   59,   56,   52,   48,   44,   41,   37,   33,   28,   24,   20,   15,   11,    7,    2
    db   90,   88,   84,   79,   71,   62,   52,   41,   28,   15,    2,  -11,  -24,  -37,  -48,  -59
    db  -69,  -77,  -83,  -87,  -90,  -91,  -90,  -86,  -81,  -73,  -65,  -56,  -44,  -33,  -20,   -7
    db   90,   84,   73,   59,   41,   20,   -2,  -24,  -44,  -62,  -77,  -86,  -90,  -90,  -83,  -71
    db  -56,  -37,  -15,    7,   28,   48,   65,   79,   87,   91,   88,   81,   69,   52,   33,   11
    db   90,   79,   59,   33,    2,  -28,  -56,  -77,  -88,  -90,  -81,  -62,  -37,   -7,   24,   52
    db   73,   87,   90,   83,   65,   41,   11,  -20,  -48,  -71,  -86,  -91,  -84,  -69,  -44,  -15
    db   88,   71,   41,    2,  -37,  -69,  -87,  -90,  -73,  -44,   -7,   33,   65,   86,   90,   77
    db   48,   11,  -28,  -62,  -84,  -90,  -79,  -52,  -15,   24,   59,   83,   91,   81,   56,   20
    db   87,   62,   20,  -28,  -69,  -90,  -84,  -56,  -11,   37,   73,   90,   81,   48,    2,  -44
    db  -79,  -91,  -77,  -41,    7,   52,   83,   90,   71,   33,  -15,  -59,  -86,  -88,  -65,  -24
    db   86,   52,   -2,  -56,  -87,  -84,  -48,    7,   59,   88,   83,   44,  -11,  -62,  -90,  -81
    db  -41,   15,   65,   90,   79,   37,  -20,  -69,  -90,  -77,  -33,   24,   71,   91,   73,   28
    db   84,   41,  -24,  -77,  -90,  -56,    7,   65,   91,   69,   11,  -52,  -88,  -79,  -28,   37
    db   83,   86,   44,  -20,  -73,  -90,  -59,    2,   62,   90,   71,   15,  -48,  -87,  -81,  -33
    db   83,   28,  -44,  -88,  -73,  -11,   59,   91,   62,   -7,  -71,  -90,  -48,   24,   81,   84
    db   33,  -41,  -87,  -77,  -15,   56,   90,   65,   -2,  -69,  -90,  -52,   20,   79,   86,   37
    db   81,   15,  -62,  -90,  -44,   37,   88,   69,   -7,  -77,  -84,  -24,   56,   91,   52,  -28
    db  -86,  -73,   -2,   71,   87,   33,  -48,  -90,  -59,   20,   83,   79,   11,  -65,  -90,  -41
    db   79,    2,  -77,  -81,   -7,   73,   83,   11,  -71,  -84,  -15,   69,   86,   20,  -65,  -87
    db  -24,   62,   88,   28,  -59,  -90,  -33,   56,   90,   37,  -52,  -90,  -41,   48,   91,   44
    db   77,  -11,  -86,  -62,   33,   90,   44,  -52,  -90,  -24,   69,   83,    2,  -81,  -71,   20
    db   88,   56,  -41,  -91,  -37,   59,   87,   15,  -73,  -79,    7,   84,   65,  -28,  -90,  -48
    db   73,  -24,  -90,  -37,   65,   81,  -11,  -88,  -48,   56,   86,    2,  -84,  -59,   44,   90
    db   15,  -79,  -69,   33,   91,   28,  -71,  -77,   20,   90,   41,  -62,  -83,    7,   87,   52
    db   71,  -37,  -90,   -7,   86,   48,  -62,  -79,   24,   91,   20,  -81,  -59,   52,   84,  -11
    db  -90,  -33,   73,   69,  -41,  -88,   -2,   87,   44,  -65,  -77,   28,   90,   15,  -83,  -56
    db   69,  -48,  -83,   24,   90,    2,  -90,  -28,   81,   52,  -65,  -71,   44,   84,  -20,  -90
    db   -7,   88,   33,  -79,  -56,   62,   73,  -41,  -86,   15,   91,   11,  -87,  -37,   77,   59
    db   65,  -59,  -71,   52,   77,  -44,  -81,   37,   84,  -28,  -87,   20,   90,  -11,  -90,    2
    db   91,    7,  -90,  -15,   88,   24,  -86,  -33,   83,   41,  -79,  -48,   73,   56,  -69,  -62

SECTION .text

;-----------------------------------------------------------------------------
; void ff_vvc_add_residual_{8,10,12}_avx2(uint8_t *dst, const int *res,
;                                         int width, int height,
;                                         ptrdiff_t stride)
; Note: stride is in BYTES. Handles w in {1, 2, 4, 8, 16, 32, 64}.
;-----------------------------------------------------------------------------
%macro ADD_RESIDUAL 2 ; bd, max_sym
INIT_YMM avx2
cglobal vvc_add_residual_%1, 5, 8, 6, dst, res, w, h, stride, x, tmp, val
    movsxdifnidn    wq, wd
    pxor            m4, m4
    mova            m5, [%2]
    cmp             wd, 16
    jl .lt16

.row16:
    xor             xd, xd
.loop16:
%if %1 == 8
    pmovzxbd        m0, [dstq + xq]
    pmovzxbd        m1, [dstq + xq + 8]
%else
    pmovzxwd        m0, [dstq + xq * 2]
    pmovzxwd        m1, [dstq + xq * 2 + 16]
%endif
    paddd           m0, [resq + xq * 4]
    paddd           m1, [resq + xq * 4 + 32]
    pmaxsd          m0, m4
    pmaxsd          m1, m4
    pminsd          m0, m5
    pminsd          m1, m5
    packusdw        m0, m1
    vpermq          m0, m0, q3120
%if %1 == 8
    packuswb        m0, m0
    vpermq          m0, m0, q3120
    movu   [dstq + xq], xm0
%else
    movu [dstq + xq*2], m0
%endif
    add             xd, 16
    cmp             xd, wd
    jl .loop16
    lea           resq, [resq + wq * 4]
    add           dstq, strideq
    dec             hd
    jnz .row16
    RET

.lt16:
    cmp             wd, 8
    je .row8
    cmp             wd, 4
    je .row4
    cmp             wd, 2
    je .row2
    ; w == 1
.row1:
%if %1 == 8
    movzx         tmpd, byte [dstq]
%else
    movzx         tmpd, word [dstq]
%endif
    add           tmpd, [resq]
    xor           vald, vald
    test          tmpd, tmpd
    cmovs         tmpd, vald
    mov           vald, (1 << %1) - 1
    cmp           tmpd, vald
    cmovg         tmpd, vald
%if %1 == 8
    mov         [dstq], tmpb
%else
    mov         [dstq], tmpw
%endif
    add           resq, 4
    add           dstq, strideq
    dec             hd
    jnz .row1
    RET

.row2:
    mov           vald, (1 << %1) - 1
.loop2:
%assign %%k 0
%rep 2
%if %1 == 8
    movzx         tmpd, byte [dstq + %%k]
%else
    movzx         tmpd, word [dstq + %%k * 2]
%endif
    add           tmpd, [resq + %%k * 4]
    xor             xd, xd
    test          tmpd, tmpd
    cmovs         tmpd, xd
    cmp           tmpd, vald
    cmovg         tmpd, vald
%if %1 == 8
    mov   [dstq + %%k], tmpb
%else
    mov [dstq + %%k*2], tmpw
%endif
%assign %%k %%k + 1
%endrep
    add           resq, 8
    add           dstq, strideq
    dec             hd
    jnz .loop2
    RET

.row4:
%if %1 == 8
    movd           xm0, [dstq]
    pmovzxbd       xm0, xm0
%else
    movq           xm0, [dstq]
    pmovzxwd       xm0, xm0
%endif
    paddd          xm0, [resq]
    pmaxsd         xm0, xm4
    pminsd         xm0, xm5
    packusdw       xm0, xm0
%if %1 == 8
    packuswb       xm0, xm0
    movd        [dstq], xm0
%else
    movq        [dstq], xm0
%endif
    add           resq, 16
    add           dstq, strideq
    dec             hd
    jnz .row4
    RET

.row8:
%if %1 == 8
    pmovzxbd        m0, [dstq]
%else
    pmovzxwd        m0, [dstq]
%endif
    paddd           m0, [resq]
    pmaxsd          m0, m4
    pminsd          m0, m5
    packusdw        m0, m0
    vpermq          m0, m0, q3120
%if %1 == 8
    packuswb       xm0, xm0
    movq        [dstq], xm0
%else
    movu        [dstq], xm0
%endif
    add           resq, 32
    add           dstq, strideq
    dec             hd
    jnz .row8
    RET
%endmacro

ADD_RESIDUAL  8, pd_max_8
ADD_RESIDUAL 10, pd_max_10
ADD_RESIDUAL 12, pd_max_12

;-----------------------------------------------------------------------------
; void ff_vvc_itx_scale_avx2(int *coeffs, int count, int shift)
; Vectorized right-shift with rounding: coeffs[i] = (coeffs[i] + (1<<(shift-1))) >> shift
; count >= 4, power of 2 (w * h).
;-----------------------------------------------------------------------------
INIT_YMM avx2
cglobal vvc_itx_scale, 3, 5, 4, coeffs, cnt, shift, addv, sh1
    mov           sh1d, shiftd
    dec           sh1d
    mov          addvd, 1
    ; Use xmm shift to compute (1 << (shift - 1)) without touching rcx
    movd           xm0, addvd
    movd           xm1, sh1d
    pslld          xm0, xm1
    vpbroadcastd    m2, xm0                     ; add = 1 << (shift - 1)
    movd           xm3, shiftd                  ; shift

    cmp           cntd, 16
    jl .lt16
.loop16:
    movu            m0, [coeffsq +  0]
    movu            m1, [coeffsq + 32]
    paddd           m0, m2
    paddd           m1, m2
    psrad           m0, xm3
    psrad           m1, xm3
    movu [coeffsq +  0], m0
    movu [coeffsq + 32], m1
    add        coeffsq, 64
    sub           cntd, 16
    jg .loop16
    RET
.lt16:
    cmp           cntd, 8
    je .w8
    ; count == 4
    movu           xm0, [coeffsq]
    paddd          xm0, xm2
    psrad          xm0, xm3
    movu     [coeffsq], xm0
    RET
.w8:
    movu            m0, [coeffsq]
    paddd           m0, m2
    psrad           m0, xm3
    movu     [coeffsq], m0
    RET

;-----------------------------------------------------------------------------
; 1D DST7 / DCT8 matrix multiply (sizes 4, 8, 16, 32)
; void ff_vvc_itx_matmul_{4,8,16,32}_avx2(int *coeffs, ptrdiff_t step,
;                                         size_t nz, const int8_t *matrix)
;-----------------------------------------------------------------------------

INIT_XMM avx2
cglobal vvc_itx_matmul_4, 4, 7, 3, coeffs, step, nz, mat, idx, p, tmp
    shl          stepq, 2                       ; byte step
    pxor            m0, m0
    mov             pq, coeffsq
    xor           idxd, idxd
.loop:
    vpbroadcastd    m1, [pq]
    pmovsxbd        m2, [matq]
    pmulld          m1, m2
    paddd           m0, m1
    add             pq, stepq
    add           matq, 4
    inc           idxq
    cmp           idxq, nzq
    jl .loop
    cmp          stepq, 4
    jne .strided
    movu     [coeffsq], m0
    RET
.strided:
    movd     [coeffsq], m0
    pextrd [coeffsq + stepq], m0, 1
    pextrd [coeffsq + stepq * 2], m0, 2
    lea             pq, [coeffsq + stepq * 2]
    pextrd [pq + stepq], m0, 3
    RET

INIT_YMM avx2
cglobal vvc_itx_matmul_8, 4, 7, 3, coeffs, step, nz, mat, idx, p, tmp
    shl          stepq, 2
    pxor            m0, m0
    mov             pq, coeffsq
    xor           idxd, idxd
.loop:
    vpbroadcastd    m1, [pq]
    pmovsxbd        m2, [matq]
    pmulld          m1, m2
    paddd           m0, m1
    add             pq, stepq
    add           matq, 8
    inc           idxq
    cmp           idxq, nzq
    jl .loop
    cmp          stepq, 4
    jne .strided
    movu     [coeffsq], m0
    RET
.strided:
    movd     [coeffsq], xm0
    add        coeffsq, stepq
    pextrd   [coeffsq], xm0, 1
    add        coeffsq, stepq
    pextrd   [coeffsq], xm0, 2
    add        coeffsq, stepq
    pextrd   [coeffsq], xm0, 3
    vextracti128   xm0, m0, 1
    add        coeffsq, stepq
    movd     [coeffsq], xm0
    add        coeffsq, stepq
    pextrd   [coeffsq], xm0, 1
    add        coeffsq, stepq
    pextrd   [coeffsq], xm0, 2
    add        coeffsq, stepq
    pextrd   [coeffsq], xm0, 3
    RET

INIT_YMM avx2
cglobal vvc_itx_matmul_16, 4, 7, 5, coeffs, step, nz, mat, idx, p, tmp
    shl          stepq, 2
    pxor            m0, m0
    pxor            m1, m1
    mov             pq, coeffsq
    xor           idxd, idxd
.loop:
    vpbroadcastd    m2, [pq]
    pmovsxbd        m3, [matq + 0]
    pmovsxbd        m4, [matq + 8]
    pmulld          m3, m2
    pmulld          m4, m2
    paddd           m0, m3
    paddd           m1, m4
    add             pq, stepq
    add           matq, 16
    inc           idxq
    cmp           idxq, nzq
    jl .loop
    cmp          stepq, 4
    jne .strided
    movu [coeffsq +  0], m0
    movu [coeffsq + 32], m1
    RET
.strided:
%macro STORE_YMM_STRIDED 1
    movd     [coeffsq], xm%1
    add        coeffsq, stepq
    pextrd   [coeffsq], xm%1, 1
    add        coeffsq, stepq
    pextrd   [coeffsq], xm%1, 2
    add        coeffsq, stepq
    pextrd   [coeffsq], xm%1, 3
    vextracti128  xm%1, m%1, 1
    add        coeffsq, stepq
    movd     [coeffsq], xm%1
    add        coeffsq, stepq
    pextrd   [coeffsq], xm%1, 1
    add        coeffsq, stepq
    pextrd   [coeffsq], xm%1, 2
    add        coeffsq, stepq
    pextrd   [coeffsq], xm%1, 3
    add        coeffsq, stepq
%endmacro
    STORE_YMM_STRIDED 0
    STORE_YMM_STRIDED 1
    RET

INIT_YMM avx2
cglobal vvc_itx_matmul_32, 4, 7, 8, coeffs, step, nz, mat, idx, p, tmp
    shl          stepq, 2
    pxor            m0, m0
    pxor            m1, m1
    pxor            m2, m2
    pxor            m3, m3
    mov             pq, coeffsq
    xor           idxd, idxd
.loop:
    vpbroadcastd    m4, [pq]
    pmovsxbd        m5, [matq +  0]
    pmovsxbd        m6, [matq +  8]
    pmulld          m5, m4
    pmulld          m6, m4
    paddd           m0, m5
    paddd           m1, m6
    pmovsxbd        m5, [matq + 16]
    pmovsxbd        m6, [matq + 24]
    pmulld          m5, m4
    pmulld          m6, m4
    paddd           m2, m5
    paddd           m3, m6
    add             pq, stepq
    add           matq, 32
    inc           idxq
    cmp           idxq, nzq
    jl .loop
    cmp          stepq, 4
    jne .strided
    movu [coeffsq +  0], m0
    movu [coeffsq + 32], m1
    movu [coeffsq + 64], m2
    movu [coeffsq + 96], m3
    RET
.strided:
    STORE_YMM_STRIDED 0
    STORE_YMM_STRIDED 1
    STORE_YMM_STRIDED 2
    STORE_YMM_STRIDED 3
    RET

;-----------------------------------------------------------------------------
; 1D DCT2 kernels (sizes 8, 16, 32, 64)
; void ff_vvc_inv_dct2_{8,16,32,64}_avx2(int *coeffs, ptrdiff_t step, size_t nz)
; Exact partial-butterfly matching itx_1d.c bit-for-bit for all nz & step.
;-----------------------------------------------------------------------------

; Compute exact active input count k_lim from nz (clamped to %2 = max_k):
;   nz <= 2 -> 2, <= 4 -> 4, <= 8 -> 8, <= 16 -> 16, else 32
%macro DCT2_KLIM 2 ; reg_d, max_k
    cmp             %1, 2
    jbe %%k2
    cmp             %1, 4
    jbe %%k4
%if %2 > 4
    cmp             %1, 8
    jbe %%k8
%if %2 > 8
    cmp             %1, 16
    jbe %%k16
    mov             %1, %2
    jmp %%kdone
%%k16:
    mov             %1, 16
    jmp %%kdone
%else
    mov             %1, %2
    jmp %%kdone
%endif
%%k8:
    mov             %1, 8
    jmp %%kdone
%else
    mov             %1, %2
    jmp %%kdone
%endif
%%k4:
    mov             %1, 4
    jmp %%kdone
%%k2:
    mov             %1, 2
%%kdone:
%endmacro

; 1D DCT2_8 (XMM)
INIT_XMM avx2
cglobal vvc_inv_dct2_8, 3, 10, 6, coeffs, step, nz, x0, x2, x4, x6, p, k, tmp
    shl          stepq, 2
    ; Load x0, x4 -> EE[0..1]; x2, x6 -> EO[0..1]
    mov            x0d, [coeffsq]
    xor            x2d, x2d
    xor            x4d, x4d
    xor            x6d, x6d
    cmp            nzq, 2
    jbe .got_even
    mov            x2d, [coeffsq + stepq * 2]
    cmp            nzq, 4
    jbe .got_even
    lea             pq, [coeffsq + stepq * 4]
    mov            x4d, [pq]
    mov            x6d, [pq + stepq * 2]
.got_even:
    ; EE0 = 64*(x0 + x4), EE1 = 64*(x0 - x4)
    mov           tmpd, x0d
    add            x0d, x4d
    sub           tmpd, x4d
    shl            x0d, 6                       ; EE0
    shl           tmpd, 6                       ; EE1
    ; EO0 = 83*x2 + 36*x6, EO1 = 36*x2 - 83*x6
    imul            kd, x2d, 83
    imul           x4d, x6d, 36
    add             kd, x4d                     ; EO0
    imul           x2d, 36
    imul           x6d, 83
    sub            x2d, x6d                     ; EO1
    ; E[0..3] = { EE0+EO0, EE1+EO1, EE1-EO1, EE0-EO0 } into m0
    mov            x4d, x0d
    add            x4d, kd                      ; E0
    mov            x6d, tmpd
    add            x6d, x2d                     ; E1
    sub           tmpd, x2d                     ; E2
    sub            x0d, kd                      ; E3
    movd            m0, x4d
    pinsrd          m0, x6d, 1
    pinsrd          m0, tmpd, 2
    pinsrd          m0, x0d, 3

    ; O[0..3] via dct2_o8
    mov             kd, nzd
    DCT2_KLIM       kd, 8
    shr             kd, 1                       ; n_odd = 1, 2, or 4
    pxor            m1, m1
    lea             pq, [coeffsq + stepq]
    lea           tmpq, [dct2_o8]
    lea          stepq, [stepq * 2]             ; 2*step
.odd_loop:
    vpbroadcastd    m2, [pq]
    pmovsxbd        m3, [tmpq]
    pmulld          m2, m3
    paddd           m1, m2
    add             pq, stepq
    add           tmpq, 4
    dec             kd
    jnz .odd_loop

    shr          stepq, 1                       ; restore step
    paddd           m2, m0, m1                  ; [y0, y1, y2, y3]
    psubd           m3, m0, m1                  ; [y7, y6, y5, y4]
    pshufd          m3, m3, q0123               ; [y4, y5, y6, y7]
    cmp          stepq, 4
    jne .strided
    movu [coeffsq +  0], m2
    movu [coeffsq + 16], m3
    RET
.strided:
    movd     [coeffsq], m2
    add        coeffsq, stepq
    pextrd   [coeffsq], m2, 1
    add        coeffsq, stepq
    pextrd   [coeffsq], m2, 2
    add        coeffsq, stepq
    pextrd   [coeffsq], m2, 3
    add        coeffsq, stepq
    movd     [coeffsq], m3
    add        coeffsq, stepq
    pextrd   [coeffsq], m3, 1
    add        coeffsq, stepq
    pextrd   [coeffsq], m3, 2
    add        coeffsq, stepq
    pextrd   [coeffsq], m3, 3
    RET

; 1D DCT2_16 (YMM)
INIT_YMM avx2
cglobal vvc_inv_dct2_16, 3, 10, 8, coeffs, step, nz, x0, x4, x8, x12, p, k, tmp
    shl          stepq, 2
    mov             kd, nzd
    DCT2_KLIM       kd, 16                      ; 2, 4, 8, or 16

    ; EE[0..3]: x0, x4, x8, x12
    mov            x0d, [coeffsq]
    xor            x4d, x4d
    xor            x8d, x8d
    xor           x12d, x12d
    cmp             kd, 4
    jbe .got_ee
    lea             pq, [coeffsq + stepq * 4]
    mov            x4d, [pq]
    cmp             kd, 8
    jbe .got_ee
    lea             pq, [pq + stepq * 4]
    mov            x8d, [pq]
    lea             pq, [pq + stepq * 4]
    mov           x12d, [pq]
.got_ee:
    mov           tmpd, x0d
    add            x0d, x8d
    sub           tmpd, x8d
    shl            x0d, 6                       ; EEE0
    shl           tmpd, 6                       ; EEE1
    imul           x8d, x4d, 83
    imul            pd, x12d, 36
    add            x8d, pd                      ; EEO0
    imul           x4d, 36
    imul          x12d, 83
    sub            x4d, x12d                    ; EEO1
    mov           x12d, x0d
    add           x12d, x8d                     ; EE0
    mov             pd, tmpd
    add             pd, x4d                     ; EE1
    sub           tmpd, x4d                     ; EE2
    sub            x0d, x8d                     ; EE3
    movd           xm0, x12d
    pinsrd         xm0, pd, 1
    pinsrd         xm0, tmpd, 2
    pinsrd         xm0, x0d, 3                  ; xm0 = EE[0..3]

    ; EO[0..3]: x2, x6, x10, x14 via dct2_o8
    pxor           xm1, xm1
    cmp             kd, 2
    jbe .got_eo
    mov            x0d, kd
    shr            x0d, 2                       ; count = 1, 2, or 4
    lea             pq, [coeffsq + stepq * 2]
    lea           tmpq, [dct2_o8]
    lea            x4q, [stepq * 4]
.eo_loop:
    vpbroadcastd   xm2, [pq]
    pmovsxbd       xm3, [tmpq]
    pmulld         xm2, xm3
    paddd          xm1, xm2
    add             pq, x4q
    add           tmpq, 4
    dec            x0d
    jnz .eo_loop
.got_eo:
    ; E[0..7] into m0: lo = EE+EO, hi = rev(EE-EO)
    paddd          xm2, xm0, xm1                ; E[0..3]
    psubd          xm3, xm0, xm1
    pshufd         xm3, xm3, q0123              ; E[4..7]
    vinserti128     m0, m2, xm3, 1              ; m0 = E[0..7]

    ; O[0..7]: x1, x3, ..., x(k-1) via dct2_o16
    mov            x0d, kd
    shr            x0d, 1                       ; n_odd = 1, 2, 4, or 8
    pxor            m1, m1
    lea             pq, [coeffsq + stepq]
    lea           tmpq, [dct2_o16]
    lea            x4q, [stepq * 2]
.o_loop:
    vpbroadcastd    m2, [pq]
    pmovsxbd        m3, [tmpq]
    pmulld          m2, m3
    paddd           m1, m2
    add             pq, x4q
    add           tmpq, 8
    dec            x0d
    jnz .o_loop

    paddd           m2, m0, m1                  ; y[0..7]
    psubd           m3, m0, m1                  ; y[15..8]
    mova            m4, [pd_rev8]
    vpermd          m3, m4, m3                  ; y[8..15]
    cmp          stepq, 4
    jne .strided
    movu [coeffsq +  0], m2
    movu [coeffsq + 32], m3
    RET
.strided:
    STORE_YMM_STRIDED 2
    STORE_YMM_STRIDED 3
    RET

; 1D DCT2_32 (YMM)
INIT_YMM avx2
cglobal vvc_inv_dct2_32, 3, 10, 10, coeffs, step, nz, x0, x8, x16, x24, p, k, tmp
    shl          stepq, 2
    mov             kd, nzd
    DCT2_KLIM       kd, 32                      ; 2, 4, 8, 16, or 32

    ; EEE[0..3]: x0, x8, x16, x24
    mov            x0d, [coeffsq]
    xor            x8d, x8d
    xor           x16d, x16d
    xor           x24d, x24d
    cmp             kd, 8
    jbe .got_eee
    lea             pq, [coeffsq + stepq * 8]
    mov            x8d, [pq]
    cmp             kd, 16
    jbe .got_eee
    lea             pq, [pq + stepq * 8]
    mov           x16d, [pq]
    lea             pq, [pq + stepq * 8]
    mov           x24d, [pq]
.got_eee:
    mov           tmpd, x0d
    add            x0d, x16d
    sub           tmpd, x16d
    shl            x0d, 6
    shl           tmpd, 6
    imul          x16d, x8d, 83
    imul            pd, x24d, 36
    add           x16d, pd
    imul           x8d, 36
    imul          x24d, 83
    sub            x8d, x24d
    mov           x24d, x0d
    add           x24d, x16d                    ; EEE0
    mov             pd, tmpd
    add             pd, x8d                     ; EEE1
    sub           tmpd, x8d                     ; EEE2
    sub            x0d, x16d                    ; EEE3
    movd           xm0, x24d
    pinsrd         xm0, pd, 1
    pinsrd         xm0, tmpd, 2
    pinsrd         xm0, x0d, 3                  ; xm0 = EEE[0..3]

    ; EEO[0..3]: x4, x12, x20, x28 via dct2_o8
    pxor           xm1, xm1
    cmp             kd, 4
    jbe .got_eeo
    mov            x0d, kd
    shr            x0d, 3                       ; 1, 2, or 4
    lea             pq, [coeffsq + stepq * 4]
    lea           tmpq, [dct2_o8]
    lea            x8q, [stepq * 8]
.eeo_loop:
    vpbroadcastd   xm2, [pq]
    pmovsxbd       xm3, [tmpq]
    pmulld         xm2, xm3
    paddd          xm1, xm2
    add             pq, x8q
    add           tmpq, 4
    dec            x0d
    jnz .eeo_loop
.got_eeo:
    paddd          xm2, xm0, xm1
    psubd          xm3, xm0, xm1
    pshufd         xm3, xm3, q0123
    vinserti128     m0, m2, xm3, 1              ; m0 = EE[0..7]

    ; EO[0..7]: x2, x6, ..., x30 via dct2_o16
    pxor            m1, m1
    cmp             kd, 2
    jbe .got_eo
    mov            x0d, kd
    shr            x0d, 2                       ; 1, 2, 4, or 8
    lea             pq, [coeffsq + stepq * 2]
    lea           tmpq, [dct2_o16]
    lea            x8q, [stepq * 4]
.eo_loop:
    vpbroadcastd    m2, [pq]
    pmovsxbd        m3, [tmpq]
    pmulld          m2, m3
    paddd           m1, m2
    add             pq, x8q
    add           tmpq, 8
    dec            x0d
    jnz .eo_loop
.got_eo:
    mova            m9, [pd_rev8]
    paddd           m4, m0, m1                  ; E[0..7]
    psubd           m5, m0, m1
    vpermd          m5, m9, m5                  ; E[8..15]

    ; O[0..15]: x1, x3, ..., x31 via dct2_o32
    mov            x0d, kd
    shr            x0d, 1                       ; n_odd = 1..16
    pxor            m0, m0
    pxor            m1, m1
    lea             pq, [coeffsq + stepq]
    lea           tmpq, [dct2_o32]
    lea            x8q, [stepq * 2]
.o_loop:
    vpbroadcastd    m2, [pq]
    pmovsxbd        m3, [tmpq + 0]
    pmovsxbd        m6, [tmpq + 8]
    pmulld          m3, m2
    pmulld          m6, m2
    paddd           m0, m3
    paddd           m1, m6
    add             pq, x8q
    add           tmpq, 16
    dec            x0d
    jnz .o_loop

    paddd           m2, m4, m0                  ; y[0..7]
    paddd           m3, m5, m1                  ; y[8..15]
    psubd           m6, m5, m1                  ; y[23..16]
    psubd           m7, m4, m0                  ; y[31..24]
    vpermd          m6, m9, m6                  ; y[16..23]
    vpermd          m7, m9, m7                  ; y[24..31]
    cmp          stepq, 4
    jne .strided
    movu [coeffsq +  0], m2
    movu [coeffsq + 32], m3
    movu [coeffsq + 64], m6
    movu [coeffsq + 96], m7
    RET
.strided:
    STORE_YMM_STRIDED 2
    STORE_YMM_STRIDED 3
    STORE_YMM_STRIDED 6
    STORE_YMM_STRIDED 7
    RET

; 1D DCT2_64 (YMM, x32..x63 are zero per VVC spec)
INIT_YMM avx2
cglobal vvc_inv_dct2_64, 3, 10, 14, coeffs, step, nz, x0, x16, s2, p, k, tmp, tmp2
    shl          stepq, 2
    mov             kd, nzd
    DCT2_KLIM       kd, 32                      ; 2, 4, 8, 16, or 32

    ; EEEE[0..3]: x0, x16 (x32=x48=0)
    mov            x0d, [coeffsq]
    shl            x0d, 6                       ; EEEEE0 = EEEEE1 = 64*x0
    xor           x16d, x16d
    cmp             kd, 16
    jbe .got_eeee
    mov            s2q, stepq
    shl            s2q, 4                       ; 16*step
    mov           x16d, [coeffsq + s2q]
.got_eeee:
    imul          tmpd, x16d, 83                ; EEEEO0
    imul         tmp2d, x16d, 36                ; EEEEO1
    mov             pd, x0d
    add             pd, tmpd                    ; EEEE0
    mov           x16d, x0d
    add           x16d, tmp2d                   ; EEEE1
    sub           tmp2d, x0d
    neg          tmp2d                          ; EEEE2 = x0 - EEEEO1
    sub            x0d, tmpd                    ; EEEE3 = x0 - EEEEO0
    movd           xm0, pd
    pinsrd         xm0, x16d, 1
    pinsrd         xm0, tmp2d, 2
    pinsrd         xm0, x0d, 3                  ; xm0 = EEEE[0..3]

    ; EEEO[0..3]: x8 (if k>8), x24 (if k>16) via dct2_o8[0..1]
    pxor           xm1, xm1
    cmp             kd, 8
    jbe .got_eeeo
    mov            x0d, kd
    shr            x0d, 4                       ; 1 or 2
    lea             pq, [coeffsq + stepq * 8]
    lea           tmpq, [dct2_o8]
    mov            s2q, stepq
    shl            s2q, 4                       ; 16*step
.eeeo_loop:
    vpbroadcastd   xm2, [pq]
    pmovsxbd       xm3, [tmpq]
    pmulld         xm2, xm3
    paddd          xm1, xm2
    add             pq, s2q
    add           tmpq, 4
    dec            x0d
    jnz .eeeo_loop
.got_eeeo:
    paddd          xm2, xm0, xm1
    psubd          xm3, xm0, xm1
    pshufd         xm3, xm3, q0123
    vinserti128     m0, m2, xm3, 1              ; m0 = EEE[0..7]

    ; EEO[0..7]: x4, x12, x20, x28 via dct2_o16[0..3]
    pxor            m1, m1
    cmp             kd, 4
    jbe .got_eeo
    mov            x0d, kd
    shr            x0d, 3                       ; 1, 2, or 4
    lea             pq, [coeffsq + stepq * 4]
    lea           tmpq, [dct2_o16]
    lea            s2q, [stepq * 8]
.eeo_loop:
    vpbroadcastd    m2, [pq]
    pmovsxbd        m3, [tmpq]
    pmulld          m2, m3
    paddd           m1, m2
    add             pq, s2q
    add           tmpq, 8
    dec            x0d
    jnz .eeo_loop
.got_eeo:
    mova           m13, [pd_rev8]
    paddd           m4, m0, m1                  ; EE[0..7]
    psubd           m5, m0, m1
    vpermd          m5, m13, m5                 ; EE[8..15]

    ; EO[0..15]: x2, x6, ..., x30 via dct2_o32[0..7]
    pxor            m0, m0
    pxor            m1, m1
    cmp             kd, 2
    jbe .got_eo
    mov            x0d, kd
    shr            x0d, 2                       ; 1, 2, 4, or 8
    lea             pq, [coeffsq + stepq * 2]
    lea           tmpq, [dct2_o32]
    lea            s2q, [stepq * 4]
.eo_loop:
    vpbroadcastd    m2, [pq]
    pmovsxbd        m3, [tmpq + 0]
    pmovsxbd        m6, [tmpq + 8]
    pmulld          m3, m2
    pmulld          m6, m2
    paddd           m0, m3
    paddd           m1, m6
    add             pq, s2q
    add           tmpq, 16
    dec            x0d
    jnz .eo_loop
.got_eo:
    ; E[0..31] into m8..m11
    paddd           m8, m4, m0                  ; E[0..7]
    paddd           m9, m5, m1                  ; E[8..15]
    psubd          m10, m5, m1
    psubd          m11, m4, m0
    vpermd         m10, m13, m10                ; E[16..23]
    vpermd         m11, m13, m11                ; E[24..31]

    ; O[0..31]: x1, x3, ..., x31 via dct2_o64[0..15] into m0..m3
    mov            x0d, kd
    shr            x0d, 1                       ; n_odd = 1..16
    pxor            m0, m0
    pxor            m1, m1
    pxor            m2, m2
    pxor            m3, m3
    lea             pq, [coeffsq + stepq]
    lea           tmpq, [dct2_o64]
    lea            s2q, [stepq * 2]
.o_loop:
    vpbroadcastd    m4, [pq]
    pmovsxbd        m5, [tmpq +  0]
    pmovsxbd        m6, [tmpq +  8]
    pmulld          m5, m4
    pmulld          m6, m4
    paddd           m0, m5
    paddd           m1, m6
    pmovsxbd        m5, [tmpq + 16]
    pmovsxbd        m6, [tmpq + 24]
    pmulld          m5, m4
    pmulld          m6, m4
    paddd           m2, m5
    paddd           m3, m6
    add             pq, s2q
    add           tmpq, 32
    dec            x0d
    jnz .o_loop

    ; Butterfly E[0..31] +/- O[0..31]
    cmp          stepq, 4
    jne .strided
    paddd           m4, m8, m0
    paddd           m5, m9, m1
    paddd           m6, m10, m2
    paddd           m7, m11, m3
    movu [coeffsq +   0], m4
    movu [coeffsq +  32], m5
    movu [coeffsq +  64], m6
    movu [coeffsq +  96], m7
    psubd           m4, m11, m3
    psubd           m5, m10, m2
    psubd           m6, m9, m1
    psubd           m7, m8, m0
    vpermd          m4, m13, m4
    vpermd          m5, m13, m5
    vpermd          m6, m13, m6
    vpermd          m7, m13, m7
    movu [coeffsq + 128], m4
    movu [coeffsq + 160], m5
    movu [coeffsq + 192], m6
    movu [coeffsq + 224], m7
    RET

.strided:
    paddd           m4, m8, m0
    paddd           m5, m9, m1
    paddd           m6, m10, m2
    paddd           m7, m11, m3
    STORE_YMM_STRIDED 4
    STORE_YMM_STRIDED 5
    STORE_YMM_STRIDED 6
    STORE_YMM_STRIDED 7
    psubd           m4, m11, m3
    psubd           m5, m10, m2
    psubd           m6, m9, m1
    psubd           m7, m8, m0
    vpermd          m4, m13, m4
    vpermd          m5, m13, m5
    vpermd          m6, m13, m6
    vpermd          m7, m13, m7
    STORE_YMM_STRIDED 4
    STORE_YMM_STRIDED 5
    STORE_YMM_STRIDED 6
    STORE_YMM_STRIDED 7
    RET

;-----------------------------------------------------------------------------
; Batched 2D vertical-pass kernels (8 columns YMM / 4 columns XMM)
; with FUSED scale_clip!
;   coeffs[r * stride + 0..M-1] = clip((out[r] + (1<<(shift0-1))) >> shift0, minv, maxv)
;-----------------------------------------------------------------------------

; Setup scale_clip vectors: m_rnd = %1, xm_sh = %2, m_min = %3, m_max = %4
; Inputs: shift0d, maxvd. Clobbers tmpd.
%macro INIT_SCALE_CLIP 4 ; m_rnd, xm_sh, m_min, m_max
    mov           tmpd, shift0d
    dec           tmpd
    movd            %2, tmpd
    mov           tmpd, 1
    movd          xm%1, tmpd
    pslld         xm%1, %2
    vpbroadcastd   m%1, xm%1                    ; 1 << (shift0 - 1)
    movd            %2, shift0d                 ; shift0
    movd          xm%4, maxvd
    vpbroadcastd   m%4, xm%4                    ; (1 << range) - 1
    mov           tmpd, maxvd
    not           tmpd                          ; -(1 << range)
    movd          xm%3, tmpd
    vpbroadcastd   m%3, xm%3
%endmacro

%macro APPLY_SCALE_CLIP 5 ; reg, m_rnd, xm_sh, m_min, m_max
    paddd           %1, %2
    psrad           %1, %3
    pmaxsd          %1, %4
    pminsd          %1, %5
%endmacro

; Batched vertical DST7 / DCT8 (sizes 4, 8, 16, 32) for M=8 (YMM) or M=4 (XMM)
; void ff_vvc_itx_col_matmul_{S}_{M}_avx2(int *coeffs, ptrdiff_t stride_ints,
;     size_t nz, const int8_t *matrix, int shift0, int max_val)
%macro COL_MATMUL 2 ; size, cols (4 or 8)
%if %2 == 8
INIT_YMM avx2
%define MS_SH 5
%else
INIT_XMM avx2
%define MS_SH 4
%endif
cglobal vvc_itx_col_matmul_%1_%2, 6, 11, 8, -512, coeffs, stride, nz, mat, shift0, maxv, r, idx, p, mptr, tmp
    shl        strideq, 2                       ; byte stride
    INIT_SCALE_CLIP  4, xm5, 6, 7

    ; Copy nz contiguous rows of M ints to [rsp + idx*mmsize]
    mov             pq, coeffsq
    shl            nzq, MS_SH                   ; nz * mmsize
    xor           idxd, idxd
.load_loop:
    movu            m0, [pq]
    movu  [rsp + idxq], m0
    add             pq, strideq
    add           idxq, mmsize
    cmp           idxq, nzq
    jl .load_loop

    ; Compute each output row r = 0..%1-1
    mov             pq, coeffsq
    xor             rd, rd
.row_loop:
    pxor            m0, m0
    lea          mptrq, [matq + rq]
    xor           idxd, idxd
.acc_loop:
    movsx         tmpd, byte [mptrq]
    movd           xm1, tmpd
    vpbroadcastd    m1, xm1
    pmulld          m1, [rsp + idxq]
    paddd           m0, m1
    add          mptrq, %1
    add           idxq, mmsize
    cmp           idxq, nzq
    jl .acc_loop
    APPLY_SCALE_CLIP m0, m4, xm5, m6, m7
    movu          [pq], m0
    add             pq, strideq
    inc             rd
    cmp             rd, %1
    jl .row_loop
    RET
%endmacro

COL_MATMUL  4, 4
COL_MATMUL  8, 4
COL_MATMUL 16, 4
COL_MATMUL 32, 4
COL_MATMUL  4, 8
COL_MATMUL  8, 8
COL_MATMUL 16, 8
COL_MATMUL 32, 8

; Batched vertical DCT2_4 (M=4 or M=8) with fused scale_clip
; void ff_vvc_itx_col_dct2_4_{4,8}_avx2(int *coeffs, ptrdiff_t stride_ints,
;     size_t nz, int shift0, int max_val)
%macro COL_DCT2_4 1 ; cols (4 or 8)
%if %1 == 8
INIT_YMM avx2
%else
INIT_XMM avx2
%endif
cglobal vvc_itx_col_dct2_4_%1, 5, 7, 12, coeffs, stride, nz, shift0, maxv, s3, tmp
    shl        strideq, 2
    lea            s3q, [strideq * 3]
    INIT_SCALE_CLIP  8, xm9, 10, 11

    movu            m0, [coeffsq]               ; x0
    movu            m1, [coeffsq + strideq]     ; x1
    mova            m6, [pd_83]
    mova            m7, [pd_36]
    cmp            nzq, 2
    jbe .nz2

    movu            m2, [coeffsq + strideq * 2] ; x2
    movu            m3, [coeffsq + s3q]         ; x3
    paddd           m4, m0, m2
    psubd           m5, m0, m2
    pslld           m4, 6                       ; E0
    pslld           m5, 6                       ; E1
    pmulld          m0, m1, m6                  ; 83*x1
    pmulld          m2, m3, m7                  ; 36*x3
    paddd           m0, m2                      ; O0
    pmulld          m1, m7                      ; 36*x1
    pmulld          m3, m6                      ; 83*x3
    psubd           m1, m3                      ; O1
    jmp .butterfly

.nz2:
    pslld           m4, m0, 6                   ; E0 = E1 = 64*x0
    mova            m5, m4
    pmulld          m0, m1, m6                  ; O0 = 83*x1
    pmulld          m1, m7                      ; O1 = 36*x1

.butterfly:
    paddd           m2, m4, m0                  ; y0
    paddd           m3, m5, m1                  ; y1
    psubd           m5, m1                      ; y2
    psubd           m4, m0                      ; y3
    APPLY_SCALE_CLIP m2, m8, xm9, m10, m11
    APPLY_SCALE_CLIP m3, m8, xm9, m10, m11
    APPLY_SCALE_CLIP m5, m8, xm9, m10, m11
    APPLY_SCALE_CLIP m4, m8, xm9, m10, m11
    movu     [coeffsq], m2
    movu [coeffsq + strideq], m3
    movu [coeffsq + strideq * 2], m5
    movu [coeffsq + s3q], m4
    RET
%endmacro

COL_DCT2_4 4
COL_DCT2_4 8

; Helper macro: compute O[r] = sum_{j=0..n_odd-1} tbl[j*N_half + r] * X[in_start + j*in_step]
; and butterfly with E[0..N_half-1] -> writes E_out[0..N-1] to [out_base + r*mmsize].
; Uses: m0..m3, r, j, tmp, mptr.
; %1 = N_half, %2 = in_base_off, %3 = in_step_slots, %4 = E_off, %5 = out_off, %6 = tbl, %7 = n_odd_reg_d
%macro COL_DCT2_BUTTERFLY_STAGE 7
    ; For r = 0..N_half-1: compute O[r] in m0, load E[r] from [rsp + %4 + r*mmsize],
    ; store E[r]+O[r] to out[r] and E[r]-O[r] to out[2*N_half - 1 - r]
    xor             rd, rd
%%r_loop:
    pxor            m0, m0
    lea          mptrq, [%6]
    add          mptrq, rq
    xor           idxd, idxd
    mov             pq, %2
%%j_loop:
    movsx         tmpd, byte [mptrq]
    movd           xm1, tmpd
    vpbroadcastd    m1, xm1
    pmulld          m1, [rsp + pq]
    paddd           m0, m1
    add             pq, (%3) * mmsize
    add          mptrq, %1
    inc           idxd
    cmp           idxd, %7
    jl %%j_loop

    mov           tmpq, rq
    shl           tmpq, MS_SH
    movu            m1, [rsp + %4 + tmpq]        ; E[r]
    paddd           m2, m1, m0                   ; E[r] + O[r]
    psubd           m1, m0                       ; E[r] - O[r]
    movu [rsp + %5 + tmpq], m2
    mov           tmpq, (2 * %1 - 1)
    sub           tmpq, rq
    shl           tmpq, MS_SH
    movu [rsp + %5 + tmpq], m1
    inc             rd
    cmp             rd, %1
    jl %%r_loop
%endmacro

; Generic batched vertical DCT2 for N in {8, 16, 32, 64}, M in {4, 8}
; Stack layout (for M=8, mmsize=32; for M=4, mmsize=16):
;   [rsp + 0*mmsize .. 31*mmsize]: X[0..31] (active inputs)
;   [rsp + 32*mmsize .. 63*mmsize]: BUF_A[0..31]
;   [rsp + 64*mmsize .. 95*mmsize]: BUF_B[0..31]
; Total stack = 96 * mmsize (3072B for M=8, 1536B for M=4)
%macro COL_DCT2_LARGE 2 ; N (8, 16, 32, 64), M (4 or 8)
%if %2 == 8
INIT_YMM avx2
%define COL_STACK 3072
%define MS_SH 5
%else
INIT_XMM avx2
%define COL_STACK 1536
%define MS_SH 4
%endif
%if %1 == 64
%define MAX_K 32
%else
%define MAX_K %1
%endif
cglobal vvc_itx_col_dct2_%1_%2, 5, 13, 10, -COL_STACK, coeffs, stride, nz, shift0, maxv, k, r, idx, p, mptr, nodd, dst2, tmp
    shl        strideq, 2
    mov             kd, nzd
    DCT2_KLIM       kd, MAX_K                   ; 2, 4, 8, 16, or 32

    ; Load active inputs X[0..k-1] onto stack [rsp + 0..k-1]
    mov             pq, coeffsq
    mov           tmpd, kd
    shl           tmpq, MS_SH
    xor           idxd, idxd
.load_x:
    movu            m0, [pq]
    movu  [rsp + idxq], m0
    add             pq, strideq
    add           idxq, mmsize
    cmp           idxq, tmpq
    jl .load_x

    ; Stage 0: build base 4-element even vector in BUF_A (32*mmsize)
    ; For N=8:  inputs x0, x2, x4, x6 (stride 2)
    ; For N=16: inputs x0, x4, x8, x12 (stride 4)
    ; For N=32: inputs x0, x8, x16, x24 (stride 8)
    ; For N=64: inputs x0, x16 (stride 16, x32=x48=0)
%assign BASE_STEP (%1 / 4)
    movu            m0, [rsp + 0]               ; x0
%if %1 < 64
    cmp             kd, (BASE_STEP * 2)
    jbe .base_no2
    movu            m2, [rsp + (BASE_STEP * 2) * mmsize]
    paddd           m4, m0, m2
    psubd           m5, m0, m2
    pslld           m4, 6                       ; E0
    pslld           m5, 6                       ; E1
    jmp .base_odd
.base_no2:
%endif
    pslld           m4, m0, 6                   ; E0 = E1 = 64*x0
    mova            m5, m4
.base_odd:
    cmp             kd, BASE_STEP
    jbe .base_no1
    movu            m1, [rsp + BASE_STEP * mmsize]
    mova            m6, [pd_83]
    mova            m7, [pd_36]
%if %1 < 64
    cmp             kd, (BASE_STEP * 2)
    jbe .base_only1
    movu            m3, [rsp + (BASE_STEP * 3) * mmsize]
    pmulld          m0, m1, m6
    pmulld          m2, m3, m7
    paddd           m0, m2                      ; O0
    pmulld          m1, m7
    pmulld          m3, m6
    psubd           m1, m3                      ; O1
    jmp .base_bf
.base_only1:
%endif
    pmulld          m0, m1, m6                  ; O0 = 83*x_{step}
    pmulld          m1, m7                      ; O1 = 36*x_{step}
    jmp .base_bf
.base_no1:
    pxor            m0, m0
    pxor            m1, m1
.base_bf:
    paddd           m2, m4, m0
    paddd           m3, m5, m1
    psubd           m5, m1
    psubd           m4, m0
    movu [rsp + 32 * mmsize + 0 * mmsize], m2
    movu [rsp + 32 * mmsize + 1 * mmsize], m3
    movu [rsp + 32 * mmsize + 2 * mmsize], m5
    movu [rsp + 32 * mmsize + 3 * mmsize], m4

    ; Intermediate even stages (if N >= 16)
%if %1 == 16
    ; Stage 4->8: E[0..3] in BUF_A (32), EO from X[2,6,10,14] (start=2, step=4) -> BUF_B (64)
    mov          noddd, kd
    shr          noddd, 2                       ; 0, 1, 2, or 4
    test         noddd, noddd
    jz .dup_a4_to_b8
    COL_DCT2_BUTTERFLY_STAGE 4, 2 * mmsize, 4, 32 * mmsize, 64 * mmsize, dct2_o8, noddd
    jmp .final_stage
.dup_a4_to_b8:
    ; EO == 0: copy E[0..3] to B[0..3] and rev(E[0..3]) to B[4..7]
%assign %%i 0
%rep 4
    movu            m0, [rsp + 32 * mmsize + (%%i) * mmsize]
    movu [rsp + 64 * mmsize + (%%i) * mmsize], m0
    movu [rsp + 64 * mmsize + (7 - %%i) * mmsize], m0
%assign %%i %%i + 1
%endrep
%define FINAL_E_OFF (64 * mmsize)
%define FINAL_TBL   dct2_o16
%elif %1 == 32
    ; Stage 4->8: BUF_A -> BUF_B (start=4, step=8, dct2_o8)
    mov          noddd, kd
    shr          noddd, 3
    test         noddd, noddd
    jz .dup32_a4_b8
    COL_DCT2_BUTTERFLY_STAGE 4, 4 * mmsize, 8, 32 * mmsize, 64 * mmsize, dct2_o8, noddd
    jmp .st32_8_16
.dup32_a4_b8:
%assign %%i 0
%rep 4
    movu            m0, [rsp + 32 * mmsize + (%%i) * mmsize]
    movu [rsp + 64 * mmsize + (%%i) * mmsize], m0
    movu [rsp + 64 * mmsize + (7 - %%i) * mmsize], m0
%assign %%i %%i + 1
%endrep
.st32_8_16:
    ; Stage 8->16: BUF_B -> BUF_A (start=2, step=4, dct2_o16)
    mov          noddd, kd
    shr          noddd, 2
    test         noddd, noddd
    jz .dup32_b8_a16
    COL_DCT2_BUTTERFLY_STAGE 8, 2 * mmsize, 4, 64 * mmsize, 32 * mmsize, dct2_o16, noddd
    jmp .final_stage
.dup32_b8_a16:
%assign %%i 0
%rep 8
    movu            m0, [rsp + 64 * mmsize + (%%i) * mmsize]
    movu [rsp + 32 * mmsize + (%%i) * mmsize], m0
    movu [rsp + 32 * mmsize + (15 - %%i) * mmsize], m0
%assign %%i %%i + 1
%endrep
%define FINAL_E_OFF (32 * mmsize)
%define FINAL_TBL   dct2_o32
%elif %1 == 64
    ; Stage 4->8: BUF_A -> BUF_B (start=8, step=16, dct2_o8)
    mov          noddd, kd
    shr          noddd, 4
    test         noddd, noddd
    jz .dup64_a4_b8
    COL_DCT2_BUTTERFLY_STAGE 4, 8 * mmsize, 16, 32 * mmsize, 64 * mmsize, dct2_o8, noddd
    jmp .st64_8_16
.dup64_a4_b8:
%assign %%i 0
%rep 4
    movu            m0, [rsp + 32 * mmsize + (%%i) * mmsize]
    movu [rsp + 64 * mmsize + (%%i) * mmsize], m0
    movu [rsp + 64 * mmsize + (7 - %%i) * mmsize], m0
%assign %%i %%i + 1
%endrep
.st64_8_16:
    ; Stage 8->16: BUF_B -> BUF_A (start=4, step=8, dct2_o16)
    mov          noddd, kd
    shr          noddd, 3
    test         noddd, noddd
    jz .dup64_b8_a16
    COL_DCT2_BUTTERFLY_STAGE 8, 4 * mmsize, 8, 64 * mmsize, 32 * mmsize, dct2_o16, noddd
    jmp .st64_16_32
.dup64_b8_a16:
%assign %%i 0
%rep 8
    movu            m0, [rsp + 64 * mmsize + (%%i) * mmsize]
    movu [rsp + 32 * mmsize + (%%i) * mmsize], m0
    movu [rsp + 32 * mmsize + (15 - %%i) * mmsize], m0
%assign %%i %%i + 1
%endrep
.st64_16_32:
    ; Stage 16->32: BUF_A -> BUF_B (start=2, step=4, dct2_o32)
    mov          noddd, kd
    shr          noddd, 2
    test         noddd, noddd
    jz .dup64_a16_b32
    COL_DCT2_BUTTERFLY_STAGE 16, 2 * mmsize, 4, 32 * mmsize, 64 * mmsize, dct2_o32, noddd
    jmp .final_stage
.dup64_a16_b32:
%assign %%i 0
%rep 16
    movu            m0, [rsp + 32 * mmsize + (%%i) * mmsize]
    movu [rsp + 64 * mmsize + (%%i) * mmsize], m0
    movu [rsp + 64 * mmsize + (31 - %%i) * mmsize], m0
%assign %%i %%i + 1
%endrep
%define FINAL_E_OFF (64 * mmsize)
%define FINAL_TBL   dct2_o64
%else
    ; N == 8: E[0..3] already in BUF_A (32 * mmsize)
%define FINAL_E_OFF (32 * mmsize)
%define FINAL_TBL   dct2_o8
%endif

.final_stage:
    INIT_SCALE_CLIP  6, xm7, 8, 9
    mov          noddd, kd
    shr          noddd, 1                       ; n_odd = k / 2 >= 1
    ; dst2 = coeffs + (N - 1) * stride
    mov           tmpq, %1 - 1
    imul          tmpq, strideq
    lea          dst2q, [coeffsq + tmpq]

    xor             rd, rd
.fin_loop:
    pxor            m0, m0
    lea          mptrq, [FINAL_TBL]
    add          mptrq, rq
    xor           idxd, idxd
    mov             pq, mmsize                  ; X[1]
.fin_acc:
    movsx         tmpd, byte [mptrq]
    movd           xm1, tmpd
    vpbroadcastd    m1, xm1
    pmulld          m1, [rsp + pq]
    paddd           m0, m1
    add             pq, 2 * mmsize
    add          mptrq, (%1 / 2)
    inc           idxd
    cmp           idxd, noddd
    jl .fin_acc

    mov           tmpq, rq
    shl           tmpq, MS_SH
    movu            m1, [rsp + FINAL_E_OFF + tmpq]
    paddd           m2, m1, m0                  ; E[r] + O[r]
    psubd           m1, m0                      ; E[r] - O[r]
    APPLY_SCALE_CLIP m2, m6, xm7, m8, m9
    APPLY_SCALE_CLIP m1, m6, xm7, m8, m9
    movu     [coeffsq], m2
    movu       [dst2q], m1
    add        coeffsq, strideq
    sub          dst2q, strideq
    inc             rd
    cmp             rd, (%1 / 2)
    jl .fin_loop
    RET
%endmacro

COL_DCT2_LARGE  8, 4
COL_DCT2_LARGE 16, 4
COL_DCT2_LARGE 32, 4
COL_DCT2_LARGE 64, 4
COL_DCT2_LARGE  8, 8
COL_DCT2_LARGE 16, 8
COL_DCT2_LARGE 32, 8
COL_DCT2_LARGE 64, 8

%endif ; HAVE_AVX2_EXTERNAL
%endif ; ARCH_X86_64
