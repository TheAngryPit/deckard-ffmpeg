/* -*-arm64-*-
 * VVC AArch64 NEON inverse transform and residual addition
 *
 * Copyright (c) 2026 Tim Soret
 *
 * This file is part of FFmpeg.
 *
 * FFmpeg is free software; you can redistribute it and/or
 * modify it under the terms of the GNU Lesser General Public
 * License as published by the Free Software Foundation; either
 * version 2.1 of the License, or (at your option) any later version.
 *
 * FFmpeg is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
 * Lesser General Public License for more details.
 *
 * You should have received a copy of the GNU Lesser General Public
 * License along with FFmpeg; if not, write to the Free Software
 * Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA
 */

#include "libavutil/aarch64/asm.S"

#ifdef __MACH__
#define L(x) L##x
#else
#define L(x) .L##x
#endif

const dct2_o8, align=4
        .byte   89,   75,   50,   18
        .byte   75,  -18,  -89,  -50
        .byte   50,  -89,   18,   75
        .byte   18,  -50,   75,  -89
endconst

const dct2_o16, align=4
        .byte   90,   87,   80,   70,   57,   43,   25,    9
        .byte   87,   57,    9,  -43,  -80,  -90,  -70,  -25
        .byte   80,    9,  -70,  -87,  -25,   57,   90,   43
        .byte   70,  -43,  -87,    9,   90,   25,  -80,  -57
        .byte   57,  -80,  -25,   90,   -9,  -87,   43,   70
        .byte   43,  -90,   57,   25,  -87,   70,    9,  -80
        .byte   25,  -70,   90,  -80,   43,    9,  -57,   87
        .byte    9,  -25,   43,  -57,   70,  -80,   87,  -90
endconst

const dct2_o32, align=4
        .byte   90,   90,   88,   85,   82,   78,   73,   67,   61,   54,   46,   38,   31,   22,   13,    4
        .byte   90,   82,   67,   46,   22,   -4,  -31,  -54,  -73,  -85,  -90,  -88,  -78,  -61,  -38,  -13
        .byte   88,   67,   31,  -13,  -54,  -82,  -90,  -78,  -46,   -4,   38,   73,   90,   85,   61,   22
        .byte   85,   46,  -13,  -67,  -90,  -73,  -22,   38,   82,   88,   54,   -4,  -61,  -90,  -78,  -31
        .byte   82,   22,  -54,  -90,  -61,   13,   78,   85,   31,  -46,  -90,  -67,    4,   73,   88,   38
        .byte   78,   -4,  -82,  -73,   13,   85,   67,  -22,  -88,  -61,   31,   90,   54,  -38,  -90,  -46
        .byte   73,  -31,  -90,  -22,   78,   67,  -38,  -90,  -13,   82,   61,  -46,  -88,   -4,   85,   54
        .byte   67,  -54,  -78,   38,   85,  -22,  -90,    4,   90,   13,  -88,  -31,   82,   46,  -73,  -61
        .byte   61,  -73,  -46,   82,   31,  -88,  -13,   90,   -4,  -90,   22,   85,  -38,  -78,   54,   67
        .byte   54,  -85,   -4,   88,  -46,  -61,   82,   13,  -90,   38,   67,  -78,  -22,   90,  -31,  -73
        .byte   46,  -90,   38,   54,  -90,   31,   61,  -88,   22,   67,  -85,   13,   73,  -82,    4,   78
        .byte   38,  -88,   73,   -4,  -67,   90,  -46,  -31,   85,  -78,   13,   61,  -90,   54,   22,  -82
        .byte   31,  -78,   90,  -61,    4,   54,  -88,   82,  -38,  -22,   73,  -90,   67,  -13,  -46,   85
        .byte   22,  -61,   85,  -90,   73,  -38,   -4,   46,  -78,   90,  -82,   54,  -13,  -31,   67,  -88
        .byte   13,  -38,   61,  -78,   88,  -90,   85,  -73,   54,  -31,    4,   22,  -46,   67,  -82,   90
        .byte    4,  -13,   22,  -31,   38,  -46,   54,  -61,   67,  -73,   78,  -82,   85,  -88,   90,  -90
endconst

const dct2_o64, align=4
        .byte   91,   90,   90,   90,   88,   87,   86,   84,   83,   81,   79,   77,   73,   71,   69,   65
        .byte   62,   59,   56,   52,   48,   44,   41,   37,   33,   28,   24,   20,   15,   11,    7,    2
        .byte   90,   88,   84,   79,   71,   62,   52,   41,   28,   15,    2,  -11,  -24,  -37,  -48,  -59
        .byte  -69,  -77,  -83,  -87,  -90,  -91,  -90,  -86,  -81,  -73,  -65,  -56,  -44,  -33,  -20,   -7
        .byte   90,   84,   73,   59,   41,   20,   -2,  -24,  -44,  -62,  -77,  -86,  -90,  -90,  -83,  -71
        .byte  -56,  -37,  -15,    7,   28,   48,   65,   79,   87,   91,   88,   81,   69,   52,   33,   11
        .byte   90,   79,   59,   33,    2,  -28,  -56,  -77,  -88,  -90,  -81,  -62,  -37,   -7,   24,   52
        .byte   73,   87,   90,   83,   65,   41,   11,  -20,  -48,  -71,  -86,  -91,  -84,  -69,  -44,  -15
        .byte   88,   71,   41,    2,  -37,  -69,  -87,  -90,  -73,  -44,   -7,   33,   65,   86,   90,   77
        .byte   48,   11,  -28,  -62,  -84,  -90,  -79,  -52,  -15,   24,   59,   83,   91,   81,   56,   20
        .byte   87,   62,   20,  -28,  -69,  -90,  -84,  -56,  -11,   37,   73,   90,   81,   48,    2,  -44
        .byte  -79,  -91,  -77,  -41,    7,   52,   83,   90,   71,   33,  -15,  -59,  -86,  -88,  -65,  -24
        .byte   86,   52,   -2,  -56,  -87,  -84,  -48,    7,   59,   88,   83,   44,  -11,  -62,  -90,  -81
        .byte  -41,   15,   65,   90,   79,   37,  -20,  -69,  -90,  -77,  -33,   24,   71,   91,   73,   28
        .byte   84,   41,  -24,  -77,  -90,  -56,    7,   65,   91,   69,   11,  -52,  -88,  -79,  -28,   37
        .byte   83,   86,   44,  -20,  -73,  -90,  -59,    2,   62,   90,   71,   15,  -48,  -87,  -81,  -33
        .byte   83,   28,  -44,  -88,  -73,  -11,   59,   91,   62,   -7,  -71,  -90,  -48,   24,   81,   84
        .byte   33,  -41,  -87,  -77,  -15,   56,   90,   65,   -2,  -69,  -90,  -52,   20,   79,   86,   37
        .byte   81,   15,  -62,  -90,  -44,   37,   88,   69,   -7,  -77,  -84,  -24,   56,   91,   52,  -28
        .byte  -86,  -73,   -2,   71,   87,   33,  -48,  -90,  -59,   20,   83,   79,   11,  -65,  -90,  -41
        .byte   79,    2,  -77,  -81,   -7,   73,   83,   11,  -71,  -84,  -15,   69,   86,   20,  -65,  -87
        .byte  -24,   62,   88,   28,  -59,  -90,  -33,   56,   90,   37,  -52,  -90,  -41,   48,   91,   44
        .byte   77,  -11,  -86,  -62,   33,   90,   44,  -52,  -90,  -24,   69,   83,    2,  -81,  -71,   20
        .byte   88,   56,  -41,  -91,  -37,   59,   87,   15,  -73,  -79,    7,   84,   65,  -28,  -90,  -48
        .byte   73,  -24,  -90,  -37,   65,   81,  -11,  -88,  -48,   56,   86,    2,  -84,  -59,   44,   90
        .byte   15,  -79,  -69,   33,   91,   28,  -71,  -77,   20,   90,   41,  -62,  -83,    7,   87,   52
        .byte   71,  -37,  -90,   -7,   86,   48,  -62,  -79,   24,   91,   20,  -81,  -59,   52,   84,  -11
        .byte  -90,  -33,   73,   69,  -41,  -88,   -2,   87,   44,  -65,  -77,   28,   90,   15,  -83,  -56
        .byte   69,  -48,  -83,   24,   90,    2,  -90,  -28,   81,   52,  -65,  -71,   44,   84,  -20,  -90
        .byte   -7,   88,   33,  -79,  -56,   62,   73,  -41,  -86,   15,   91,   11,  -87,  -37,   77,   59
        .byte   65,  -59,  -71,   52,   77,  -44,  -81,   37,   84,  -28,  -87,   20,   90,  -11,  -90,    2
        .byte   91,    7,  -90,  -15,   88,   24,  -86,  -33,   83,   41,  -79,  -48,   73,   56,  -69,  -62
endconst

/* ============================================================================
 * 1. ADD_RESIDUAL (8/10/12-bit, stride in BYTES, w in {1,2,4,8,16,32,64})
 * void ff_vvc_add_residual_{8,10,12}_neon(uint8_t *dst, const int *res,
 *                                         int w, int h, ptrdiff_t stride)
 * ============================================================================ */

.macro add_residual_fn bd, max_val
function ff_vvc_add_residual_\bd\()_neon, export=1
.if \bd > 8
        mov             w5, #\max_val
        dup             v7.8h, w5
.endif
        cmp             w2, #8
        b.lt            10f
        // w >= 8: 8 pixels per inner step
1:
        mov             x6, x0
        mov             w7, w2
2:
.if \bd == 8
        ldr             d0, [x6]
        uxtl            v0.8h, v0.8b
.else
        ldr             q0, [x6]
.endif
        ldp             q3, q4, [x1], #32
        uxtl            v1.4s, v0.4h
        uxtl2           v2.4s, v0.8h
        add             v1.4s, v1.4s, v3.4s
        add             v2.4s, v2.4s, v4.4s
        sqxtun          v1.4h, v1.4s
        sqxtun2         v1.8h, v2.4s
.if \bd == 8
        uqxtn           v1.8b, v1.8h
        str             d1, [x6], #8
.else
        umin            v1.8h, v1.8h, v7.8h
        str             q1, [x6], #16
.endif
        subs            w7, w7, #8
        b.ne            2b
        add             x0, x0, x4
        subs            w3, w3, #1
        b.ne            1b
        ret

10:
        cmp             w2, #4
        b.eq            20f
        mov             w5, #\max_val
        cmp             w2, #2
        b.eq            30f
        // w == 1
11:
.if \bd == 8
        ldrb            w6, [x0]
.else
        ldrh            w6, [x0]
.endif
        ldr             w7, [x1], #4
        add             w6, w6, w7
        cmp             w6, #0
        csel            w6, wzr, w6, lt
        cmp             w6, w5
        csel            w6, w5, w6, gt
.if \bd == 8
        strb            w6, [x0]
.else
        strh            w6, [x0]
.endif
        add             x0, x0, x4
        subs            w3, w3, #1
        b.ne            11b
        ret

30:
        // w == 2
31:
.if \bd == 8
        ldrb            w6, [x0]
        ldrb            w8, [x0, #1]
.else
        ldrh            w6, [x0]
        ldrh            w8, [x0, #2]
.endif
        ldp             w7, w9, [x1], #8
        add             w6, w6, w7
        add             w8, w8, w9
        cmp             w6, #0
        csel            w6, wzr, w6, lt
        cmp             w6, w5
        csel            w6, w5, w6, gt
        cmp             w8, #0
        csel            w8, wzr, w8, lt
        cmp             w8, w5
        csel            w8, w5, w8, gt
.if \bd == 8
        strb            w6, [x0]
        strb            w8, [x0, #1]
.else
        strh            w6, [x0]
        strh            w8, [x0, #2]
.endif
        add             x0, x0, x4
        subs            w3, w3, #1
        b.ne            31b
        ret

20:
        // w == 4
21:
.if \bd == 8
        ldr             s0, [x0]
        uxtl            v0.8h, v0.8b
.else
        ldr             d0, [x0]
.endif
        ldr             q3, [x1], #16
        uxtl            v1.4s, v0.4h
        add             v1.4s, v1.4s, v3.4s
        sqxtun          v1.4h, v1.4s
.if \bd == 8
        uqxtn           v1.8b, v1.8h
        str             s1, [x0]
.else
        umin            v1.4h, v1.4h, v7.4h
        str             d1, [x0]
.endif
        add             x0, x0, x4
        subs            w3, w3, #1
        b.ne            21b
        ret
endfunc
.endm

add_residual_fn  8,  255
add_residual_fn 10, 1023
add_residual_fn 12, 4095

/* ============================================================================
 * 2. ITX SCALE (vectorized final shift: coeffs[i] = (coeffs[i] + add) >> shift)
 * void ff_vvc_itx_scale_neon(int *coeffs, int count, int shift)
 * ============================================================================ */

function ff_vvc_itx_scale_neon, export=1
        sub             w3, w2, #1
        mov             w4, #1
        lsl             w4, w4, w3              // add = 1 << (shift - 1)
        dup             v4.4s, w4
        neg             w2, w2
        dup             v5.4s, w2               // -shift
        cmp             w1, #8
        b.lt            2f
1:
        ldp             q0, q1, [x0]
        add             v0.4s, v0.4s, v4.4s
        add             v1.4s, v1.4s, v4.4s
        sshl            v0.4s, v0.4s, v5.4s
        sshl            v1.4s, v1.4s, v5.4s
        stp             q0, q1, [x0], #32
        subs            w1, w1, #8
        b.gt            1b
        ret
2:
        // count == 4
        ldr             q0, [x0]
        add             v0.4s, v0.4s, v4.4s
        sshl            v0.4s, v0.4s, v5.4s
        str             q0, [x0]
        ret
endfunc

/* ============================================================================
 * 3. 1D DST7 / DCT8 matrix multiply (sizes 4, 8, 16, 32)
 * void ff_vvc_itx_matmul_{4,8,16,32}_neon(int *coeffs, ptrdiff_t step,
 *                                         size_t nz, const int8_t *matrix)
 * ============================================================================ */

.macro store_q_strided vreg, ptr, step
        st1             {\vreg\().s}[0], [\ptr], \step
        st1             {\vreg\().s}[1], [\ptr], \step
        st1             {\vreg\().s}[2], [\ptr], \step
        st1             {\vreg\().s}[3], [\ptr], \step
.endm

function ff_vvc_itx_matmul_4_neon, export=1
        lsl             x1, x1, #2
        movi            v0.4s, #0
        mov             x4, x0
1:
        ldr             s16, [x4]
        add             x4, x4, x1
        ldr             s17, [x3], #4
        sxtl            v17.8h, v17.8b
        sxtl            v17.4s, v17.4h
        mla             v0.4s, v17.4s, v16.s[0]
        subs            x2, x2, #1
        b.ne            1b
        cmp             x1, #4
        b.ne            2f
        str             q0, [x0]
        ret
2:
        store_q_strided v0, x0, x1
        ret
endfunc

function ff_vvc_itx_matmul_8_neon, export=1
        lsl             x1, x1, #2
        movi            v0.4s, #0
        movi            v1.4s, #0
        mov             x4, x0
1:
        ldr             s16, [x4]
        add             x4, x4, x1
        ldr             d17, [x3], #8
        sxtl            v17.8h, v17.8b
        sxtl            v18.4s, v17.4h
        sxtl2           v19.4s, v17.8h
        mla             v0.4s, v18.4s, v16.s[0]
        mla             v1.4s, v19.4s, v16.s[0]
        subs            x2, x2, #1
        b.ne            1b
        cmp             x1, #4
        b.ne            2f
        stp             q0, q1, [x0]
        ret
2:
        store_q_strided v0, x0, x1
        store_q_strided v1, x0, x1
        ret
endfunc

function ff_vvc_itx_matmul_16_neon, export=1
        lsl             x1, x1, #2
        movi            v0.4s, #0
        movi            v1.4s, #0
        movi            v2.4s, #0
        movi            v3.4s, #0
        mov             x4, x0
1:
        ldr             s16, [x4]
        add             x4, x4, x1
        ldr             q17, [x3], #16
        sxtl            v18.8h, v17.8b
        sxtl2           v19.8h, v17.16b
        sxtl            v20.4s, v18.4h
        sxtl2           v21.4s, v18.8h
        sxtl            v22.4s, v19.4h
        sxtl2           v23.4s, v19.8h
        mla             v0.4s, v20.4s, v16.s[0]
        mla             v1.4s, v21.4s, v16.s[0]
        mla             v2.4s, v22.4s, v16.s[0]
        mla             v3.4s, v23.4s, v16.s[0]
        subs            x2, x2, #1
        b.ne            1b
        cmp             x1, #4
        b.ne            2f
        stp             q0, q1, [x0]
        stp             q2, q3, [x0, #32]
        ret
2:
        store_q_strided v0, x0, x1
        store_q_strided v1, x0, x1
        store_q_strided v2, x0, x1
        store_q_strided v3, x0, x1
        ret
endfunc

function ff_vvc_itx_matmul_32_neon, export=1
        lsl             x1, x1, #2
        movi            v0.4s, #0
        movi            v1.4s, #0
        movi            v2.4s, #0
        movi            v3.4s, #0
        movi            v4.4s, #0
        movi            v5.4s, #0
        movi            v6.4s, #0
        movi            v7.4s, #0
        mov             x4, x0
1:
        ldr             s16, [x4]
        add             x4, x4, x1
        ldp             q17, q24, [x3], #32
        sxtl            v18.8h, v17.8b
        sxtl2           v19.8h, v17.16b
        sxtl            v20.4s, v18.4h
        sxtl2           v21.4s, v18.8h
        sxtl            v22.4s, v19.4h
        sxtl2           v23.4s, v19.8h
        mla             v0.4s, v20.4s, v16.s[0]
        mla             v1.4s, v21.4s, v16.s[0]
        mla             v2.4s, v22.4s, v16.s[0]
        mla             v3.4s, v23.4s, v16.s[0]
        sxtl            v18.8h, v24.8b
        sxtl2           v19.8h, v24.16b
        sxtl            v20.4s, v18.4h
        sxtl2           v21.4s, v18.8h
        sxtl            v22.4s, v19.4h
        sxtl2           v23.4s, v19.8h
        mla             v4.4s, v20.4s, v16.s[0]
        mla             v5.4s, v21.4s, v16.s[0]
        mla             v6.4s, v22.4s, v16.s[0]
        mla             v7.4s, v23.4s, v16.s[0]
        subs            x2, x2, #1
        b.ne            1b
        cmp             x1, #4
        b.ne            2f
        stp             q0, q1, [x0]
        stp             q2, q3, [x0, #32]
        stp             q4, q5, [x0, #64]
        stp             q6, q7, [x0, #96]
        ret
2:
        store_q_strided v0, x0, x1
        store_q_strided v1, x0, x1
        store_q_strided v2, x0, x1
        store_q_strided v3, x0, x1
        store_q_strided v4, x0, x1
        store_q_strided v5, x0, x1
        store_q_strided v6, x0, x1
        store_q_strided v7, x0, x1
        ret
endfunc

/* ============================================================================
 * 4. 1D DCT2 kernels (sizes 8, 16, 32, 64)
 * void ff_vvc_inv_dct2_{8,16,32,64}_neon(int *coeffs, ptrdiff_t step, size_t nz)
 * ============================================================================ */

// Reverse 4x32-bit lanes in a Q register: [a,b,c,d] -> [d,c,b,a]
.macro rev4s dst, src
        rev64           \dst\().4s, \src\().4s
        ext             \dst\().16b, \dst\().16b, \dst\().16b, #8
.endm

// Compute k_lim from x2 (nz) into w_out, clamped to max_k
.macro dct2_klim w_out, max_k
        cmp             x2, #2
        b.ls            91f
        cmp             x2, #4
        b.ls            92f
.if \max_k > 4
        cmp             x2, #8
        b.ls            93f
.if \max_k > 8
        cmp             x2, #16
        b.ls            94f
        mov             \w_out, #\max_k
        b               95f
94:
        mov             \w_out, #16
        b               95f
.else
        mov             \w_out, #\max_k
        b               95f
.endif
93:
        mov             \w_out, #8
        b               95f
.else
        mov             \w_out, #\max_k
        b               95f
.endif
92:
        mov             \w_out, #4
        b               95f
91:
        mov             \w_out, #2
95:
.endm

// Build 4-element base even vector in v0.4s from scalar x0, x1, x2, x3 (w4, w5, w6, w7)
// Clobbers w8..w11
.macro dct2_base4_to_v0
        add             w8, w4, w6
        sub             w9, w4, w6
        lsl             w8, w8, #6              // EE0
        lsl             w9, w9, #6              // EE1
        mov             w10, #83
        mov             w11, #36
        mul             w12, w5, w10
        madd            w12, w7, w11, w12       // EO0 = 83*x1 + 36*x3
        mul             w13, w5, w11
        msub            w13, w7, w10, w13       // EO1 = 36*x1 - 83*x3
        add             w4, w8, w12
        add             w5, w9, w13
        sub             w6, w9, w13
        sub             w7, w8, w12
        ins             v0.s[0], w4
        ins             v0.s[1], w5
        ins             v0.s[2], w6
        ins             v0.s[3], w7
.endm

function ff_vvc_inv_dct2_8_neon, export=1
        lsl             x1, x1, #2
        dct2_klim       w3, 8
        ldr             w4, [x0]
        mov             w5, #0
        mov             w6, #0
        mov             w7, #0
        cmp             w3, #2
        b.ls            1f
        add             x8, x0, x1, lsl #1
        ldr             w5, [x8]                // x2
        cmp             w3, #4
        b.ls            1f
        add             x8, x8, x1, lsl #1
        ldr             w6, [x8]                // x4
        add             x8, x8, x1, lsl #1
        ldr             w7, [x8]                // x6
1:
        dct2_base4_to_v0                        // v0 = E[0..3]
        lsr             w4, w3, #1              // n_odd = 1, 2, 4
        movi            v1.4s, #0
        add             x5, x0, x1
        lsl             x6, x1, #1
        movrel          x7, dct2_o8
2:
        ldr             s16, [x5]
        add             x5, x5, x6
        ldr             s17, [x7], #4
        sxtl            v17.8h, v17.8b
        sxtl            v17.4s, v17.4h
        mla             v1.4s, v17.4s, v16.s[0]
        subs            w4, w4, #1
        b.ne            2b

        add             v2.4s, v0.4s, v1.4s     // y[0..3]
        sub             v3.4s, v0.4s, v1.4s
        rev4s           v3, v3                  // y[4..7]
        cmp             x1, #4
        b.ne            3f
        stp             q2, q3, [x0]
        ret
3:
        store_q_strided v2, x0, x1
        store_q_strided v3, x0, x1
        ret
endfunc

function ff_vvc_inv_dct2_16_neon, export=1
        lsl             x1, x1, #2
        dct2_klim       w3, 16
        ldr             w4, [x0]
        mov             w5, #0
        mov             w6, #0
        mov             w7, #0
        cmp             w3, #4
        b.ls            1f
        add             x8, x0, x1, lsl #2
        ldr             w5, [x8]                // x4
        cmp             w3, #8
        b.ls            1f
        add             x8, x8, x1, lsl #2
        ldr             w6, [x8]                // x8
        add             x8, x8, x1, lsl #2
        ldr             w7, [x8]                // x12
1:
        dct2_base4_to_v0                        // v0 = EE[0..3]
        // EO[0..3] from x2, x6, x10, x14
        movi            v1.4s, #0
        lsr             w4, w3, #2
        cbz             w4, 3f
        add             x5, x0, x1, lsl #1
        lsl             x6, x1, #2
        movrel          x7, dct2_o8
2:
        ldr             s16, [x5]
        add             x5, x5, x6
        ldr             s17, [x7], #4
        sxtl            v17.8h, v17.8b
        sxtl            v17.4s, v17.4h
        mla             v1.4s, v17.4s, v16.s[0]
        subs            w4, w4, #1
        b.ne            2b
3:
        add             v4.4s, v0.4s, v1.4s     // E[0..3]
        sub             v5.4s, v0.4s, v1.4s
        rev4s           v5, v5                  // E[4..7]

        // O[0..7] from x1, x3, ... via dct2_o16
        lsr             w6, w3, #1
        movi            v0.4s, #0
        movi            v1.4s, #0
        add             x5, x0, x1
        lsl             x8, x1, #1
        movrel          x7, dct2_o16
4:
        ldr             s16, [x5]
        add             x5, x5, x8
        ldr             d17, [x7], #8
        sxtl            v17.8h, v17.8b
        sxtl            v18.4s, v17.4h
        sxtl2           v19.4s, v17.8h
        mla             v0.4s, v18.4s, v16.s[0]
        mla             v1.4s, v19.4s, v16.s[0]
        subs            w6, w6, #1
        b.ne            4b

        add             v2.4s, v4.4s, v0.4s     // y[0..3]
        add             v3.4s, v5.4s, v1.4s     // y[4..7]
        sub             v6.4s, v5.4s, v1.4s
        sub             v7.4s, v4.4s, v0.4s
        rev4s           v6, v6                  // y[8..11]
        rev4s           v7, v7                  // y[12..15]
        cmp             x1, #4
        b.ne            5f
        stp             q2, q3, [x0]
        stp             q6, q7, [x0, #32]
        ret
5:
        store_q_strided v2, x0, x1
        store_q_strided v3, x0, x1
        store_q_strided v6, x0, x1
        store_q_strided v7, x0, x1
        ret
endfunc

function ff_vvc_inv_dct2_32_neon, export=1
        lsl             x1, x1, #2
        dct2_klim       w3, 32
        ldr             w4, [x0]
        mov             w5, #0
        mov             w6, #0
        mov             w7, #0
        cmp             w3, #8
        b.ls            1f
        add             x8, x0, x1, lsl #3
        ldr             w5, [x8]                // x8
        cmp             w3, #16
        b.ls            1f
        add             x8, x8, x1, lsl #3
        ldr             w6, [x8]                // x16
        add             x8, x8, x1, lsl #3
        ldr             w7, [x8]                // x24
1:
        dct2_base4_to_v0                        // v0 = EEE[0..3]
        // EEO[0..3] from x4, x12, x20, x28
        movi            v1.4s, #0
        lsr             w4, w3, #3
        cbz             w4, 3f
        add             x5, x0, x1, lsl #2
        lsl             x6, x1, #3
        movrel          x7, dct2_o8
2:
        ldr             s16, [x5]
        add             x5, x5, x6
        ldr             s17, [x7], #4
        sxtl            v17.8h, v17.8b
        sxtl            v17.4s, v17.4h
        mla             v1.4s, v17.4s, v16.s[0]
        subs            w4, w4, #1
        b.ne            2b
3:
        add             v4.4s, v0.4s, v1.4s     // EE[0..3]
        sub             v5.4s, v0.4s, v1.4s
        rev4s           v5, v5                  // EE[4..7]

        // EO[0..7] from x2, x6, ..., x30 via dct2_o16
        movi            v0.4s, #0
        movi            v1.4s, #0
        lsr             w6, w3, #2
        cbz             w6, 5f
        add             x5, x0, x1, lsl #1
        lsl             x8, x1, #2
        movrel          x7, dct2_o16
4:
        ldr             s16, [x5]
        add             x5, x5, x8
        ldr             d17, [x7], #8
        sxtl            v17.8h, v17.8b
        sxtl            v18.4s, v17.4h
        sxtl2           v19.4s, v17.8h
        mla             v0.4s, v18.4s, v16.s[0]
        mla             v1.4s, v19.4s, v16.s[0]
        subs            w6, w6, #1
        b.ne            4b
5:
        // E[0..15] in v24..v27
        add             v24.4s, v4.4s, v0.4s    // E[0..3]
        add             v25.4s, v5.4s, v1.4s    // E[4..7]
        sub             v26.4s, v5.4s, v1.4s
        sub             v27.4s, v4.4s, v0.4s
        rev4s           v26, v26                // E[8..11]
        rev4s           v27, v27                // E[12..15]

        // O[0..15] from x1, x3, ..., x31 via dct2_o32 into v0..v3
        lsr             w6, w3, #1
        movi            v0.4s, #0
        movi            v1.4s, #0
        movi            v2.4s, #0
        movi            v3.4s, #0
        add             x5, x0, x1
        lsl             x8, x1, #1
        movrel          x7, dct2_o32
6:
        ldr             s16, [x5]
        add             x5, x5, x8
        ldr             q17, [x7], #16
        sxtl            v18.8h, v17.8b
        sxtl2           v19.8h, v17.16b
        sxtl            v20.4s, v18.4h
        sxtl2           v21.4s, v18.8h
        sxtl            v22.4s, v19.4h
        sxtl2           v23.4s, v19.8h
        mla             v0.4s, v20.4s, v16.s[0]
        mla             v1.4s, v21.4s, v16.s[0]
        mla             v2.4s, v22.4s, v16.s[0]
        mla             v3.4s, v23.4s, v16.s[0]
        subs            w6, w6, #1
        b.ne            6b

        add             v4.4s, v24.4s, v0.4s    // y[0..3]
        add             v5.4s, v25.4s, v1.4s    // y[4..7]
        add             v6.4s, v26.4s, v2.4s    // y[8..11]
        add             v7.4s, v27.4s, v3.4s    // y[12..15]
        sub             v28.4s, v27.4s, v3.4s
        sub             v29.4s, v26.4s, v2.4s
        sub             v30.4s, v25.4s, v1.4s
        sub             v31.4s, v24.4s, v0.4s
        rev4s           v28, v28                // y[16..19]
        rev4s           v29, v29                // y[20..23]
        rev4s           v30, v30                // y[24..27]
        rev4s           v31, v31                // y[28..31]
        cmp             x1, #4
        b.ne            7f
        stp             q4, q5, [x0]
        stp             q6, q7, [x0, #32]
        stp             q28, q29, [x0, #64]
        stp             q30, q31, [x0, #96]
        ret
7:
        store_q_strided v4, x0, x1
        store_q_strided v5, x0, x1
        store_q_strided v6, x0, x1
        store_q_strided v7, x0, x1
        store_q_strided v28, x0, x1
        store_q_strided v29, x0, x1
        store_q_strided v30, x0, x1
        store_q_strided v31, x0, x1
        ret
endfunc

function ff_vvc_inv_dct2_64_neon, export=1
        sub             sp, sp, #128            // store E[0..31] (128 bytes)
        lsl             x1, x1, #2
        dct2_klim       w3, 32
        ldr             w4, [x0]
        mov             w5, #0
        mov             w6, #0
        mov             w7, #0
        cmp             w3, #16
        b.ls            1f
        add             x8, x0, x1, lsl #4
        ldr             w5, [x8]                // x16
1:
        dct2_base4_to_v0                        // v0 = EEEE[0..3]
        // EEEO[0..3] from x8, x24
        movi            v1.4s, #0
        lsr             w4, w3, #4
        cbz             w4, 3f
        add             x5, x0, x1, lsl #3
        lsl             x6, x1, #4
        movrel          x7, dct2_o8
2:
        ldr             s16, [x5]
        add             x5, x5, x6
        ldr             s17, [x7], #4
        sxtl            v17.8h, v17.8b
        sxtl            v17.4s, v17.4h
        mla             v1.4s, v17.4s, v16.s[0]
        subs            w4, w4, #1
        b.ne            2b
3:
        add             v4.4s, v0.4s, v1.4s     // EEE[0..3]
        sub             v5.4s, v0.4s, v1.4s
        rev4s           v5, v5                  // EEE[4..7]

        // EEO[0..7] from x4, x12, x20, x28 via dct2_o16
        movi            v0.4s, #0
        movi            v1.4s, #0
        lsr             w6, w3, #3
        cbz             w6, 5f
        add             x5, x0, x1, lsl #2
        lsl             x8, x1, #3
        movrel          x7, dct2_o16
4:
        ldr             s16, [x5]
        add             x5, x5, x8
        ldr             d17, [x7], #8
        sxtl            v17.8h, v17.8b
        sxtl            v18.4s, v17.4h
        sxtl2           v19.4s, v17.8h
        mla             v0.4s, v18.4s, v16.s[0]
        mla             v1.4s, v19.4s, v16.s[0]
        subs            w6, w6, #1
        b.ne            4b
5:
        add             v24.4s, v4.4s, v0.4s    // EE[0..3]
        add             v25.4s, v5.4s, v1.4s    // EE[4..7]
        sub             v26.4s, v5.4s, v1.4s
        sub             v27.4s, v4.4s, v0.4s
        rev4s           v26, v26                // EE[8..11]
        rev4s           v27, v27                // EE[12..15]

        // EO[0..15] from x2, x6, ..., x30 via dct2_o32 into v0..v3
        movi            v0.4s, #0
        movi            v1.4s, #0
        movi            v2.4s, #0
        movi            v3.4s, #0
        lsr             w6, w3, #2
        cbz             w6, 7f
        add             x5, x0, x1, lsl #1
        lsl             x8, x1, #2
        movrel          x7, dct2_o32
6:
        ldr             s16, [x5]
        add             x5, x5, x8
        ldr             q17, [x7], #16
        sxtl            v18.8h, v17.8b
        sxtl2           v19.8h, v17.16b
        sxtl            v20.4s, v18.4h
        sxtl2           v21.4s, v18.8h
        sxtl            v22.4s, v19.4h
        sxtl2           v23.4s, v19.8h
        mla             v0.4s, v20.4s, v16.s[0]
        mla             v1.4s, v21.4s, v16.s[0]
        mla             v2.4s, v22.4s, v16.s[0]
        mla             v3.4s, v23.4s, v16.s[0]
        subs            w6, w6, #1
        b.ne            6b
7:
        // E[0..31] -> store to [sp + 0..127]
        add             v4.4s, v24.4s, v0.4s
        add             v5.4s, v25.4s, v1.4s
        add             v6.4s, v26.4s, v2.4s
        add             v7.4s, v27.4s, v3.4s
        stp             q4, q5, [sp]
        stp             q6, q7, [sp, #32]
        sub             v28.4s, v27.4s, v3.4s
        sub             v29.4s, v26.4s, v2.4s
        sub             v30.4s, v25.4s, v1.4s
        sub             v31.4s, v24.4s, v0.4s
        rev4s           v28, v28
        rev4s           v29, v29
        rev4s           v30, v30
        rev4s           v31, v31
        stp             q28, q29, [sp, #64]
        stp             q30, q31, [sp, #96]

        // O[0..31] from x1, x3, ..., x31 via dct2_o64 into v0..v7
        lsr             w6, w3, #1
        movi            v0.4s, #0
        movi            v1.4s, #0
        movi            v2.4s, #0
        movi            v3.4s, #0
        movi            v4.4s, #0
        movi            v5.4s, #0
        movi            v6.4s, #0
        movi            v7.4s, #0
        add             x5, x0, x1
        lsl             x8, x1, #1
        movrel          x7, dct2_o64
8:
        ldr             s16, [x5]
        add             x5, x5, x8
        ldp             q17, q24, [x7], #32
        sxtl            v18.8h, v17.8b
        sxtl2           v19.8h, v17.16b
        sxtl            v20.4s, v18.4h
        sxtl2           v21.4s, v18.8h
        sxtl            v22.4s, v19.4h
        sxtl2           v23.4s, v19.8h
        mla             v0.4s, v20.4s, v16.s[0]
        mla             v1.4s, v21.4s, v16.s[0]
        mla             v2.4s, v22.4s, v16.s[0]
        mla             v3.4s, v23.4s, v16.s[0]
        sxtl            v18.8h, v24.8b
        sxtl2           v19.8h, v24.16b
        sxtl            v20.4s, v18.4h
        sxtl2           v21.4s, v18.8h
        sxtl            v22.4s, v19.4h
        sxtl2           v23.4s, v19.8h
        mla             v4.4s, v20.4s, v16.s[0]
        mla             v5.4s, v21.4s, v16.s[0]
        mla             v6.4s, v22.4s, v16.s[0]
        mla             v7.4s, v23.4s, v16.s[0]
        subs            w6, w6, #1
        b.ne            8b

        // Load E[0..31] from [sp] and write y[0..63]
        ldp             q16, q17, [sp]
        ldp             q18, q19, [sp, #32]
        ldp             q20, q21, [sp, #64]
        ldp             q22, q23, [sp, #96]
        add             v24.4s, v16.4s, v0.4s
        add             v25.4s, v17.4s, v1.4s
        add             v26.4s, v18.4s, v2.4s
        add             v27.4s, v19.4s, v3.4s
        add             v28.4s, v20.4s, v4.4s
        add             v29.4s, v21.4s, v5.4s
        add             v30.4s, v22.4s, v6.4s
        add             v31.4s, v23.4s, v7.4s
        cmp             x1, #4
        b.ne            9f
        stp             q24, q25, [x0]
        stp             q26, q27, [x0, #32]
        stp             q28, q29, [x0, #64]
        stp             q30, q31, [x0, #96]
        sub             v24.4s, v23.4s, v7.4s
        sub             v25.4s, v22.4s, v6.4s
        sub             v26.4s, v21.4s, v5.4s
        sub             v27.4s, v20.4s, v4.4s
        sub             v28.4s, v19.4s, v3.4s
        sub             v29.4s, v18.4s, v2.4s
        sub             v30.4s, v17.4s, v1.4s
        sub             v31.4s, v16.4s, v0.4s
        rev4s           v24, v24
        rev4s           v25, v25
        rev4s           v26, v26
        rev4s           v27, v27
        rev4s           v28, v28
        rev4s           v29, v29
        rev4s           v30, v30
        rev4s           v31, v31
        stp             q24, q25, [x0, #128]
        stp             q26, q27, [x0, #160]
        stp             q28, q29, [x0, #192]
        stp             q30, q31, [x0, #224]
        add             sp, sp, #128
        ret
9:
        store_q_strided v24, x0, x1
        store_q_strided v25, x0, x1
        store_q_strided v26, x0, x1
        store_q_strided v27, x0, x1
        store_q_strided v28, x0, x1
        store_q_strided v29, x0, x1
        store_q_strided v30, x0, x1
        store_q_strided v31, x0, x1
        sub             v24.4s, v23.4s, v7.4s
        sub             v25.4s, v22.4s, v6.4s
        sub             v26.4s, v21.4s, v5.4s
        sub             v27.4s, v20.4s, v4.4s
        sub             v28.4s, v19.4s, v3.4s
        sub             v29.4s, v18.4s, v2.4s
        sub             v30.4s, v17.4s, v1.4s
        sub             v31.4s, v16.4s, v0.4s
        rev4s           v24, v24
        rev4s           v25, v25
        rev4s           v26, v26
        rev4s           v27, v27
        rev4s           v28, v28
        rev4s           v29, v29
        rev4s           v30, v30
        rev4s           v31, v31
        store_q_strided v24, x0, x1
        store_q_strided v25, x0, x1
        store_q_strided v26, x0, x1
        store_q_strided v27, x0, x1
        store_q_strided v28, x0, x1
        store_q_strided v29, x0, x1
        store_q_strided v30, x0, x1
        store_q_strided v31, x0, x1
        add             sp, sp, #128
        ret
endfunc

/* ============================================================================
 * 5. Batched 4-column vertical 2D kernels with FUSED scale_clip
 * ============================================================================ */

// Init scale_clip vectors in v28 (rnd), v29 (-shift0), v30 (minv), v31 (maxv)
.macro init_scale_clip w_sh, w_max
        sub             w10, \w_sh, #1
        mov             w11, #1
        lsl             w11, w11, w10
        dup             v28.4s, w11             // rnd = 1 << (shift0 - 1)
        neg             w10, \w_sh
        dup             v29.4s, w10             // -shift0
        mvn             w11, \w_max
        dup             v30.4s, w11             // minv = -(1 << range)
        dup             v31.4s, \w_max          // maxv = (1 << range) - 1
.endm

.macro apply_scale_clip vreg
        add             \vreg\().4s, \vreg\().4s, v28.4s
        sshl            \vreg\().4s, \vreg\().4s, v29.4s
        smax            \vreg\().4s, \vreg\().4s, v30.4s
        smin            \vreg\().4s, \vreg\().4s, v31.4s
.endm

// void ff_vvc_itx_col_matmul_{S}_neon(int *coeffs, ptrdiff_t stride,
//     size_t nz, const int8_t *matrix, int shift0, int maxv)
.macro col_matmul_fn sz
function ff_vvc_itx_col_matmul_\sz\()_neon, export=1
        sub             sp, sp, #256            // 16 * 16 bytes
        lsl             x1, x1, #2
        init_scale_clip w4, w5

        // Copy nz rows of 4 ints onto stack
        mov             x6, x0
        mov             x7, sp
        mov             x8, x2
1:
        ldr             q0, [x6]
        str             q0, [x7], #16
        add             x6, x6, x1
        subs            x8, x8, #1
        b.ne            1b

        // Compute each output row r = 0..sz-1
        mov             x6, x0
        mov             w7, #0                  // r
2:
        movi            v0.4s, #0
        add             x8, x3, x7              // matrix + r
        mov             x9, sp
        mov             x10, x2
3:
        ldrsb           w11, [x8]
        add             x8, x8, #\sz
        ldr             q1, [x9], #16
        fmov            s2, w11
        mla             v0.4s, v1.4s, v2.s[0]
        subs            x10, x10, #1
        b.ne            3b
        apply_scale_clip v0
        str             q0, [x6]
        add             x6, x6, x1
        add             w7, w7, #1
        cmp             w7, #\sz
        b.lt            2b
        add             sp, sp, #256
        ret
endfunc
.endm

col_matmul_fn  4
col_matmul_fn  8
col_matmul_fn 16
col_matmul_fn 32

// void ff_vvc_itx_col_dct2_4_neon(int *coeffs, ptrdiff_t stride,
//     size_t nz, int shift0, int maxv)
function ff_vvc_itx_col_dct2_4_neon, export=1
        lsl             x1, x1, #2
        init_scale_clip w3, w4
        add             x5, x0, x1
        add             x6, x5, x1
        add             x7, x6, x1
        ldr             q0, [x0]                // x0
        ldr             q1, [x5]                // x1
        mov             w8, #83
        mov             w9, #36
        fmov            s6, w8
        fmov            s7, w9
        cmp             x2, #2
        b.ls            1f

        ldr             q2, [x6]                // x2
        ldr             q3, [x7]                // x3
        add             v4.4s, v0.4s, v2.4s
        sub             v5.4s, v0.4s, v2.4s
        shl             v4.4s, v4.4s, #6        // E0
        shl             v5.4s, v5.4s, #6        // E1
        mul             v0.4s, v1.4s, v6.s[0]
        mla             v0.4s, v3.4s, v7.s[0]   // O0 = 83*x1 + 36*x3
        mul             v1.4s, v1.4s, v7.s[0]
        mls             v1.4s, v3.4s, v6.s[0]   // O1 = 36*x1 - 83*x3
        b               2f
1:
        shl             v4.4s, v0.4s, #6
        mov             v5.16b, v4.16b
        mul             v0.4s, v1.4s, v6.s[0]
        mul             v1.4s, v1.4s, v7.s[0]
2:
        add             v2.4s, v4.4s, v0.4s     // y0
        add             v3.4s, v5.4s, v1.4s     // y1
        sub             v5.4s, v5.4s, v1.4s     // y2
        sub             v4.4s, v4.4s, v0.4s     // y3
        apply_scale_clip v2
        apply_scale_clip v3
        apply_scale_clip v5
        apply_scale_clip v4
        str             q2, [x0]
        str             q3, [x5]
        str             q5, [x6]
        str             q4, [x7]
        ret
endfunc

// Butterfly stage helper for col_dct2_{16,32,64}_neon
// Stack: [sp + 0..511]=X[0..31], [sp + 512..1023]=A[0..31], [sp + 1024..1535]=B[0..31]
.macro col_dct2_stage nhalf, in_start, in_step, e_off, out_off, tbl, w_nodd
        mov             w7, #0                  // r
        movrel          x13, \tbl
        add             x14, sp, #\e_off
        add             x15, sp, #\out_off
101:
        movi            v0.4s, #0
        add             x8, x13, x7             // tbl + r
        add             x9, sp, #(\in_start * 16)
        mov             w10, \w_nodd
102:
        ldrsb           w11, [x8]
        add             x8, x8, #\nhalf
        ldr             q1, [x9]
        add             x9, x9, #(\in_step * 16)
        fmov            s2, w11
        mla             v0.4s, v1.4s, v2.s[0]
        subs            w10, w10, #1
        b.ne            102b

        ldr             q1, [x14, x7, lsl #4]   // E[r]
        add             v2.4s, v1.4s, v0.4s
        sub             v3.4s, v1.4s, v0.4s
        str             q2, [x15, x7, lsl #4]
        mov             w11, #(2 * \nhalf - 1)
        sub             w11, w11, w7
        str             q3, [x15, x11, lsl #4]
        add             w7, w7, #1
        cmp             w7, #\nhalf
        b.lt            101b
.endm

.macro col_dct2_dup_mirror nhalf, e_off, out_off
        add             x14, sp, #\e_off
        add             x15, sp, #\out_off
        mov             w7, #0
103:
        ldr             q0, [x14, x7, lsl #4]
        str             q0, [x15, x7, lsl #4]
        mov             w11, #(2 * \nhalf - 1)
        sub             w11, w11, w7
        str             q0, [x15, x11, lsl #4]
        add             w7, w7, #1
        cmp             w7, #\nhalf
        b.lt            103b
.endm

// void ff_vvc_itx_col_dct2_{8,16,32,64}_neon(int *coeffs, ptrdiff_t stride,
//     size_t nz, int shift0, int maxv)
.macro col_dct2_large_fn sz, max_k
function ff_vvc_itx_col_dct2_\sz\()_neon, export=1
        sub             sp, sp, #1536
        lsl             x1, x1, #2
        init_scale_clip w3, w4
        dct2_klim       w5, \max_k

        // Load X[0..k-1] onto [sp + 0..]
        mov             x6, x0
        mov             x7, sp
        mov             w8, w5
1:
        ldr             q0, [x6]
        str             q0, [x7], #16
        add             x6, x6, x1
        subs            w8, w8, #1
        b.ne            1b

        // Stage 0: base 4-element even vector into BUF_A (sp + 512)
        .set bstep, (\sz / 4)
        ldr             q0, [sp]                // x0
.if \sz < 64
        cmp             w5, #(bstep * 2)
        b.ls            2f
        ldr             q2, [sp, #(bstep * 2 * 16)]
        add             v4.4s, v0.4s, v2.4s
        sub             v5.4s, v0.4s, v2.4s
        shl             v4.4s, v4.4s, #6
        shl             v5.4s, v5.4s, #6
        b               3f
2:
.endif
        shl             v4.4s, v0.4s, #6
        mov             v5.16b, v4.16b
3:
        cmp             w5, #bstep
        b.ls            4f
        ldr             q1, [sp, #(bstep * 16)]
        mov             w8, #83
        mov             w9, #36
        fmov            s6, w8
        fmov            s7, w9
.if \sz < 64
        cmp             w5, #(bstep * 2)
        b.ls            5f
        ldr             q3, [sp, #(bstep * 3 * 16)]
        mul             v0.4s, v1.4s, v6.s[0]
        mla             v0.4s, v3.4s, v7.s[0]
        mul             v1.4s, v1.4s, v7.s[0]
        mls             v1.4s, v3.4s, v6.s[0]
        b               6f
5:
.endif
        mul             v0.4s, v1.4s, v6.s[0]
        mul             v1.4s, v1.4s, v7.s[0]
        b               6f
4:
        movi            v0.4s, #0
        movi            v1.4s, #0
6:
        add             v2.4s, v4.4s, v0.4s
        add             v3.4s, v5.4s, v1.4s
        sub             v5.4s, v5.4s, v1.4s
        sub             v4.4s, v4.4s, v0.4s
        add             x14, sp, #512
        stp             q2, q3, [x14]
        stp             q5, q4, [x14, #32]

.if \sz == 16
        lsr             w6, w5, #2
        cbz             w6, 10f
        col_dct2_stage  4, 2, 4, 512, 1024, dct2_o8, w6
        b               20f
10:
        col_dct2_dup_mirror 4, 512, 1024
        .set fin_e_off, 1024
.elseif \sz == 32
        lsr             w6, w5, #3
        cbz             w6, 10f
        col_dct2_stage  4, 4, 8, 512, 1024, dct2_o8, w6
        b               11f
10:
        col_dct2_dup_mirror 4, 512, 1024
11:
        lsr             w6, w5, #2
        cbz             w6, 12f
        col_dct2_stage  8, 2, 4, 1024, 512, dct2_o16, w6
        b               20f
12:
        col_dct2_dup_mirror 8, 1024, 512
        .set fin_e_off, 512
.elseif \sz == 64
        lsr             w6, w5, #4
        cbz             w6, 10f
        col_dct2_stage  4, 8, 16, 512, 1024, dct2_o8, w6
        b               11f
10:
        col_dct2_dup_mirror 4, 512, 1024
11:
        lsr             w6, w5, #3
        cbz             w6, 12f
        col_dct2_stage  8, 4, 8, 1024, 512, dct2_o16, w6
        b               13f
12:
        col_dct2_dup_mirror 8, 1024, 512
13:
        lsr             w6, w5, #2
        cbz             w6, 14f
        col_dct2_stage  16, 2, 4, 512, 1024, dct2_o32, w6
        b               20f
14:
        col_dct2_dup_mirror 16, 512, 1024
        .set fin_e_off, 1024
.else
        .set fin_e_off, 512
.endif

20:
        // Final odd stage + butterfly + fused scale_clip -> store to coeffs
        lsr             w6, w5, #1              // n_odd >= 1
        mov             x12, #(\sz - 1)
        madd            x12, x12, x1, x0        // dst2 = coeffs + (sz - 1) * stride
.if \sz == 8
        movrel          x13, dct2_o8
.elseif \sz == 16
        movrel          x13, dct2_o16
.elseif \sz == 32
        movrel          x13, dct2_o32
.else
        movrel          x13, dct2_o64
.endif
        add             x14, sp, #fin_e_off
        mov             w7, #0                  // r
21:
        movi            v0.4s, #0
        add             x8, x13, x7
        add             x9, sp, #16             // X[1]
        mov             w10, w6
22:
        ldrsb           w11, [x8]
        add             x8, x8, #(\sz / 2)
        ldr             q1, [x9], #32
        fmov            s2, w11
        mla             v0.4s, v1.4s, v2.s[0]
        subs            w10, w10, #1
        b.ne            22b

        ldr             q1, [x14, x7, lsl #4]   // E[r]
        add             v2.4s, v1.4s, v0.4s
        sub             v3.4s, v1.4s, v0.4s
        apply_scale_clip v2
        apply_scale_clip v3
        str             q2, [x0]
        str             q3, [x12]
        add             x0, x0, x1
        sub             x12, x12, x1
        add             w7, w7, #1
        cmp             w7, #(\sz / 2)
        b.lt            21b
        add             sp, sp, #1536
        ret
endfunc
.endm

col_dct2_large_fn  8,  8
col_dct2_large_fn 16, 16
col_dct2_large_fn 32, 32
col_dct2_large_fn 64, 32
