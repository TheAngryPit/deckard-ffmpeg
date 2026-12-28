/*
 * AArch64 NEON optimised linear least squares model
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

// LLSModel layout (verified by _Static_assert in lls_init.c):
//   covariance[36][36]: offset 0,     row stride = 36 * 8 = 288 bytes
//   coeff[32][32]:      offset 10368, row stride = 32 * 8 = 256 bytes
//   indep_count:        offset 18816

// void ff_update_lls_neon(LLSModel *m, const double *var)
function ff_update_lls_neon, export=1
        mov             x2, #18816
        ldr             w2, [x0, x2]            // indep_count
        sxtw            x2, w2
        cmp             x2, #0
        b.lt            9f
        mov             x3, #0                  // i = 0
        sub             x4, x2, #3              // limit4 = indep_count - 3
        cmp             x3, x4
        b.gt            6f

1:      // 4-row outer loop: rows i..i+3 (i + 3 <= indep_count)
        add             x11, x1, x3, lsl #3     // &var[i]
        ldp             q0, q1, [x11], #32      // v0 = {var[i], var[i+1]}, v1 = {var[i+2], var[i+3]}
        add             x5, x0, x3, lsl #3      // &covar[i][i]
        add             x6, x5, #288            // &covar[i+1][i]
        add             x7, x6, #288            // &covar[i+2][i]
        add             x9, x7, #288            // &covar[i+3][i]

        // Diagonal 4x4 upper-triangular block
        ldp             q16, q17, [x5]
        ldp             q18, q19, [x6]
        ldr             q20, [x7, #16]
        ldr             q21, [x9, #16]
        fmla            v16.2d, v0.2d, v0.d[0]
        fmla            v17.2d, v1.2d, v0.d[0]
        fmla            v18.2d, v0.2d, v0.d[1]
        fmla            v19.2d, v1.2d, v0.d[1]
        fmla            v20.2d, v1.2d, v1.d[0]
        fmla            v21.2d, v1.2d, v1.d[1]
        stp             q16, q17, [x5], #32
        stp             q18, q19, [x6], #32
        str             q20, [x7, #16]
        str             q21, [x9, #16]
        add             x7, x7, #32
        add             x9, x9, #32

        // Off-diagonal 4x4 blocks: j = i + 4 .. indep_count - 3
        add             x10, x3, #4
        cmp             x10, x4
        b.gt            3f
2:
        ldp             q2,  q3,  [x11], #32
        ldp             q16, q17, [x5]
        ldp             q18, q19, [x6]
        ldp             q20, q21, [x7]
        ldp             q22, q23, [x9]
        add             x10, x10, #4
        fmla            v16.2d, v2.2d, v0.d[0]
        fmla            v17.2d, v3.2d, v0.d[0]
        fmla            v18.2d, v2.2d, v0.d[1]
        fmla            v19.2d, v3.2d, v0.d[1]
        fmla            v20.2d, v2.2d, v1.d[0]
        fmla            v21.2d, v3.2d, v1.d[0]
        fmla            v22.2d, v2.2d, v1.d[1]
        fmla            v23.2d, v3.2d, v1.d[1]
        stp             q16, q17, [x5], #32
        stp             q18, q19, [x6], #32
        stp             q20, q21, [x7], #32
        stp             q22, q23, [x9], #32
        cmp             x10, x4
        b.le            2b

3:      // Remaining 0..3 columns (x12 = indep_count - j in {-1, 0, 1, 2})
        sub             x12, x2, x10
        cmp             x12, #1
        b.lt            4f
        ldr             q2,  [x11], #16
        ldr             q16, [x5]
        ldr             q17, [x6]
        ldr             q18, [x7]
        ldr             q19, [x9]
        fmla            v16.2d, v2.2d, v0.d[0]
        fmla            v17.2d, v2.2d, v0.d[1]
        fmla            v18.2d, v2.2d, v1.d[0]
        fmla            v19.2d, v2.2d, v1.d[1]
        str             q16, [x5], #16
        str             q17, [x6], #16
        str             q18, [x7], #16
        str             q19, [x9], #16
        sub             x12, x12, #2
4:
        cbnz            x12, 5f
        ldr             d2,  [x11]
        dup             d4,  v0.d[1]
        dup             d5,  v1.d[1]
        ldr             d16, [x5]
        ldr             d17, [x6]
        ldr             d18, [x7]
        ldr             d19, [x9]
        fmadd           d16, d2, d0, d16
        fmadd           d17, d2, d4, d17
        fmadd           d18, d2, d1, d18
        fmadd           d19, d2, d5, d19
        str             d16, [x5]
        str             d17, [x6]
        str             d18, [x7]
        str             d19, [x9]
5:
        add             x3, x3, #4
        add             x0, x0, #1152           // 4 * 288
        cmp             x3, x4
        b.le            1b

6:      // Remaining 0..3 trailing rows (i .. indep_count)
        cmp             x3, x2
        b.gt            9f
7:
        add             x11, x1, x3, lsl #3
        ldr             d0, [x11]
        add             x5, x0, x3, lsl #3
        mov             x10, x3
8:
        ldr             d2, [x11], #8
        ldr             d16, [x5]
        fmadd           d16, d0, d2, d16
        str             d16, [x5], #8
        add             x10, x10, #1
        cmp             x10, x2
        b.le            8b

        add             x3, x3, #1
        add             x0, x0, #288
        cmp             x3, x2
        b.le            7b
9:
        ret
endfunc

// double ff_evaluate_lls_neon(LLSModel *m, const double *var, int order)
function ff_evaluate_lls_neon, export=1
        sxtw            x2, w2
        cmp             x2, #0
        b.lt            9f
        mov             x3, #10368              // offsetof(LLSModel, coeff)
        add             x0, x0, x3
        add             x0, x0, x2, lsl #8      // &m->coeff[order][0]
        add             w2, w2, #1              // count = order + 1
        movi            v0.2d, #0
        cmp             w2, #8
        b.lt            2f
        movi            v1.2d, #0
        movi            v2.2d, #0
        movi            v3.2d, #0
1:
        ldp             q16, q17, [x0], #32
        ldp             q18, q19, [x0], #32
        ldp             q20, q21, [x1], #32
        ldp             q22, q23, [x1], #32
        subs            w2, w2, #8
        fmla            v0.2d, v16.2d, v20.2d
        fmla            v1.2d, v17.2d, v21.2d
        fmla            v2.2d, v18.2d, v22.2d
        fmla            v3.2d, v19.2d, v23.2d
        cmp             w2, #8
        b.ge            1b
        fadd            v0.2d, v0.2d, v1.2d
        fadd            v2.2d, v2.2d, v3.2d
        fadd            v0.2d, v0.2d, v2.2d
2:
        tbz             w2, #2, 3f
        ldp             q16, q17, [x0], #32
        ldp             q20, q21, [x1], #32
        fmla            v0.2d, v16.2d, v20.2d
        fmla            v0.2d, v17.2d, v21.2d
3:
        tbz             w2, #1, 4f
        ldr             q16, [x0], #16
        ldr             q20, [x1], #16
        fmla            v0.2d, v16.2d, v20.2d
4:
        faddp           d0, v0.2d
        tbz             w2, #0, 5f
        ldr             d16, [x0]
        ldr             d20, [x1]
        fmadd           d0, d16, d20, d0
5:
        ret
9:
        movi            v0.2d, #0
        ret
endfunc
