/*
 * AArch64 NEON optimised Fixed DSP functions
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

#include "config.h"
#include "libavutil/aarch64/asm.S"

const rev4_fixed_idx, align=4
        .byte 12, 13, 14, 15,  8,  9, 10, 11,  4,  5,  6,  7,  0,  1,  2,  3
endconst

// void ff_vector_fmul_fixed_neon(int *dst, const int *src0, const int *src1, int len)
function ff_vector_fmul_fixed_neon, export=1
        cmp             w3, #0
        b.le            4f
        subs            w3, w3, #16
        b.lt            2f
1:
        ldp             q0,  q1,  [x1], #32
        ldp             q2,  q3,  [x1], #32
        ldp             q4,  q5,  [x2], #32
        ldp             q6,  q7,  [x2], #32
        subs            w3,  w3,  #16
        sqrdmulh        v16.4s, v0.4s, v4.4s
        sqrdmulh        v17.4s, v1.4s, v5.4s
        sqrdmulh        v18.4s, v2.4s, v6.4s
        sqrdmulh        v19.4s, v3.4s, v7.4s
        stp             q16, q17, [x0], #32
        stp             q18, q19, [x0], #32
        b.ge            1b
2:
        adds            w3, w3, #16
        b.le            4f
3:
        ldr             q0, [x1], #16
        ldr             q4, [x2], #16
        sqrdmulh        v16.4s, v0.4s, v4.4s
        str             q16, [x0], #16
        subs            w3, w3, #4
        b.gt            3b
4:
        ret
endfunc

// void ff_vector_fmul_add_fixed_neon(int *dst, const int *src0, const int *src1,
//                                    const int *src2, int len)
function ff_vector_fmul_add_fixed_neon, export=1
        cmp             w4, #0
        b.le            4f
        subs            w4, w4, #16
        b.lt            2f
1:
        ldp             q0,  q1,  [x1], #32
        ldp             q2,  q3,  [x1], #32
        ldp             q4,  q5,  [x2], #32
        ldp             q6,  q7,  [x2], #32
        ldp             q16, q17, [x3], #32
        ldp             q18, q19, [x3], #32
        subs            w4,  w4,  #16
        sqrdmulh        v20.4s, v0.4s, v4.4s
        sqrdmulh        v21.4s, v1.4s, v5.4s
        sqrdmulh        v22.4s, v2.4s, v6.4s
        sqrdmulh        v23.4s, v3.4s, v7.4s
        add             v16.4s, v16.4s, v20.4s
        add             v17.4s, v17.4s, v21.4s
        add             v18.4s, v18.4s, v22.4s
        add             v19.4s, v19.4s, v23.4s
        stp             q16, q17, [x0], #32
        stp             q18, q19, [x0], #32
        b.ge            1b
2:
        adds            w4, w4, #16
        b.le            4f
3:
        ldr             q0,  [x1], #16
        ldr             q4,  [x2], #16
        ldr             q16, [x3], #16
        sqrdmulh        v20.4s, v0.4s, v4.4s
        add             v16.4s, v16.4s, v20.4s
        str             q16, [x0], #16
        subs            w4, w4, #4
        b.gt            3b
4:
        ret
endfunc

// void ff_vector_fmul_reverse_fixed_neon(int *dst, const int *src0, const int *src1, int len)
function ff_vector_fmul_reverse_fixed_neon, export=1
        cmp             w3, #0
        b.le            4f
        sxtw            x3, w3
        movrel          x4, rev4_fixed_idx
        ldr             q31, [x4]
        add             x2, x2, x3, lsl #2
        subs            x3, x3, #16
        b.lt            2f
1:
        sub             x2, x2, #64
        ldp             q0, q1, [x1], #32
        ldp             q2, q3, [x1], #32
        ldp             q6, q7, [x2]
        ldp             q4, q5, [x2, #32]
        tbl             v20.16b, {v5.16b}, v31.16b
        tbl             v21.16b, {v4.16b}, v31.16b
        tbl             v22.16b, {v7.16b}, v31.16b
        tbl             v23.16b, {v6.16b}, v31.16b
        subs            x3, x3, #16
        sqrdmulh        v16.4s, v0.4s, v20.4s
        sqrdmulh        v17.4s, v1.4s, v21.4s
        sqrdmulh        v18.4s, v2.4s, v22.4s
        sqrdmulh        v19.4s, v3.4s, v23.4s
        stp             q16, q17, [x0], #32
        stp             q18, q19, [x0], #32
        b.ge            1b
2:
        adds            x3, x3, #16
        b.le            4f
3:
        ldr             q0, [x1], #16
        ldr             q4, [x2, #-16]!
        tbl             v20.16b, {v4.16b}, v31.16b
        sqrdmulh        v16.4s, v0.4s, v20.4s
        str             q16, [x0], #16
        subs            x3, x3, #4
        b.gt            3b
4:
        ret
endfunc

.macro fixed_win4
        ldr             q0, [x1], #16
        ldr             q1, [x3], #16
        ldr             q2, [x2, #-16]!
        ldr             q3, [x6, #-16]!
        tbl             v2.16b, {v2.16b}, v31.16b
        tbl             v3.16b, {v3.16b}, v31.16b
        smull           v4.2d,  v0.2s, v3.2s
        smull2          v5.2d,  v0.4s, v3.4s
        smull           v6.2d,  v0.2s, v1.2s
        smull2          v7.2d,  v0.4s, v1.4s
        smlsl           v4.2d,  v2.2s, v1.2s
        smlsl2          v5.2d,  v2.4s, v1.4s
        smlal           v6.2d,  v2.2s, v3.2s
        smlal2          v7.2d,  v2.4s, v3.4s
        rshrn           v16.2s, v4.2d, #31
        rshrn2          v16.4s, v5.2d, #31
        rshrn           v17.2s, v6.2d, #31
        rshrn2          v17.4s, v7.2d, #31
        tbl             v17.16b, {v17.16b}, v31.16b
        str             q16, [x0], #16
        str             q17, [x5, #-16]!
.endm

// void ff_vector_fmul_window_fixed_neon(int32_t *dst, const int32_t *src0,
//                                       const int32_t *src1, const int32_t *win, int len)
function ff_vector_fmul_window_fixed_neon, export=1
        cmp             w4, #0
        b.le            3f
        sxtw            x4, w4
        movrel          x7, rev4_fixed_idx
        ldr             q31, [x7]
        add             x5, x0, x4, lsl #3
        add             x6, x3, x4, lsl #3
        add             x2, x2, x4, lsl #2
        subs            x4, x4, #8
        b.lt            2f
1:
        fixed_win4
        fixed_win4
        subs            x4, x4, #8
        b.ge            1b
2:
        tbz             w4, #2, 3f
        fixed_win4
3:
        ret
endfunc

.macro fixed_win_scaled4
        ldr             q0, [x1], #16
        ldr             q1, [x3], #16
        ldr             q2, [x2, #-16]!
        ldr             q3, [x6, #-16]!
        tbl             v2.16b, {v2.16b}, v31.16b
        tbl             v3.16b, {v3.16b}, v31.16b
        smull           v4.2d,  v0.2s, v3.2s
        smull2          v5.2d,  v0.4s, v3.4s
        smull           v6.2d,  v0.2s, v1.2s
        smull2          v7.2d,  v0.4s, v1.4s
        smlsl           v4.2d,  v2.2s, v1.2s
        smlsl2          v5.2d,  v2.4s, v1.4s
        smlal           v6.2d,  v2.2s, v3.2s
        smlal2          v7.2d,  v2.4s, v3.4s
        sqrshrn         v16.2s, v4.2d, #31
        sqrshrn2        v16.4s, v5.2d, #31
        sqrshrn         v17.2s, v6.2d, #31
        sqrshrn2        v17.4s, v7.2d, #31
        srshl           v16.4s, v16.4s, v30.4s
        srshl           v17.4s, v17.4s, v30.4s
        sqxtn           v16.4h, v16.4s
        sqxtn           v17.4h, v17.4s
        rev64           v17.4h, v17.4h
        str             d16, [x0], #8
        str             d17, [x5, #-8]!
.endm

// void ff_vector_fmul_window_scaled_neon(int16_t *dst, const int32_t *src0,
//                                        const int32_t *src1, const int32_t *win,
//                                        int len, uint8_t bits)
function ff_vector_fmul_window_scaled_neon, export=1
        cmp             w4, #0
        b.le            3f
        sxtw            x4, w4
        and             w5, w5, #0xff
        neg             w5, w5
        dup             v30.4s, w5
        movrel          x7, rev4_fixed_idx
        ldr             q31, [x7]
        add             x5, x0, x4, lsl #2
        add             x6, x3, x4, lsl #3
        add             x2, x2, x4, lsl #2
        subs            x4, x4, #8
        b.lt            2f
1:
        fixed_win_scaled4
        fixed_win_scaled4
        subs            x4, x4, #8
        b.ge            1b
2:
        tbz             w4, #2, 3f
        fixed_win_scaled4
3:
        ret
endfunc

// int ff_scalarproduct_fixed_neon(const int *v1, const int *v2, int len)
function ff_scalarproduct_fixed_neon, export=1
        cmp             w2, #0
        b.le            5f
        mov             w3, #0x40000000
        fmov            d0, x3
        movi            v1.2d, #0
        movi            v2.2d, #0
        movi            v3.2d, #0
        movi            v4.2d, #0
        movi            v5.2d, #0
        movi            v6.2d, #0
        movi            v7.2d, #0
        subs            w2, w2, #16
        b.lt            2f
        .p2align 4
1:
        ldp             q16, q17, [x0]
        ldp             q18, q19, [x0, #32]
        ldp             q20, q21, [x1]
        ldp             q22, q23, [x1, #32]
        add             x0, x0, #64
        add             x1, x1, #64
        subs            w2, w2, #16
        smlal           v0.2d, v16.2s, v20.2s
        smlal2          v1.2d, v16.4s, v20.4s
        smlal           v2.2d, v17.2s, v21.2s
        smlal2          v3.2d, v17.4s, v21.4s
        smlal           v4.2d, v18.2s, v22.2s
        smlal2          v5.2d, v18.4s, v22.4s
        smlal           v6.2d, v19.2s, v23.2s
        smlal2          v7.2d, v19.4s, v23.4s
        b.ge            1b
2:
        adds            w2, w2, #16
        b.le            4f
3:
        ldr             q16, [x0], #16
        ldr             q20, [x1], #16
        smlal           v0.2d, v16.2s, v20.2s
        smlal2          v1.2d, v16.4s, v20.4s
        subs            w2, w2, #4
        b.gt            3b
4:
        add             v0.2d, v0.2d, v4.2d
        add             v1.2d, v1.2d, v5.2d
        add             v2.2d, v2.2d, v6.2d
        add             v3.2d, v3.2d, v7.2d
        add             v0.2d, v0.2d, v1.2d
        add             v2.2d, v2.2d, v3.2d
        add             v0.2d, v0.2d, v2.2d
        addp            d0, v0.2d
        fmov            x0, d0
        asr             x0, x0, #31
        ret
5:
        mov             w0, #0
        ret
endfunc

// void ff_butterflies_fixed_neon(int *restrict v1, int *restrict v2, int len)
function ff_butterflies_fixed_neon, export=1
        cmp             w2, #0
        b.le            4f
        subs            w2, w2, #16
        b.lt            2f
1:
        ldp             q0,  q1,  [x0]
        ldp             q2,  q3,  [x0, #32]
        ldp             q4,  q5,  [x1]
        ldp             q6,  q7,  [x1, #32]
        subs            w2,  w2,  #16
        add             v16.4s, v0.4s, v4.4s
        add             v17.4s, v1.4s, v5.4s
        add             v18.4s, v2.4s, v6.4s
        add             v19.4s, v3.4s, v7.4s
        sub             v0.4s,  v0.4s, v4.4s
        sub             v1.4s,  v1.4s, v5.4s
        sub             v2.4s,  v2.4s, v6.4s
        sub             v3.4s,  v3.4s, v7.4s
        stp             q16, q17, [x0], #32
        stp             q18, q19, [x0], #32
        stp             q0,  q1,  [x1], #32
        stp             q2,  q3,  [x1], #32
        b.ge            1b
2:
        tbz             w2, #3, 3f
        ldp             q0, q1, [x0]
        ldp             q4, q5, [x1]
        add             v16.4s, v0.4s, v4.4s
        add             v17.4s, v1.4s, v5.4s
        sub             v0.4s,  v0.4s, v4.4s
        sub             v1.4s,  v1.4s, v5.4s
        stp             q16, q17, [x0], #32
        stp             q0,  q1,  [x1], #32
3:
        tbz             w2, #2, 4f
        ldr             q0, [x0]
        ldr             q4, [x1]
        add             v16.4s, v0.4s, v4.4s
        sub             v0.4s,  v0.4s, v4.4s
        str             q16, [x0]
        str             q0,  [x1]
4:
        ret
endfunc
