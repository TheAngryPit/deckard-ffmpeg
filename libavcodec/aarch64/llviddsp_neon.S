/*
 * AArch64 NEON lossless video DSP functions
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

/*
 * void ff_add_bytes_neon(uint8_t *dst, uint8_t *src, ptrdiff_t w)
 * x0 = dst, x1 = src, x2 = w
 */
function ff_add_bytes_neon, export=1
        cmp             x2, #64
        b.lt            2f
        .p2align 4
1:      ldp             q0, q1, [x1]
        ldp             q2, q3, [x1, #32]
        ldp             q4, q5, [x0]
        ldp             q6, q7, [x0, #32]
        add             x1, x1, #64
        add             v4.16b, v4.16b, v0.16b
        add             v5.16b, v5.16b, v1.16b
        add             v6.16b, v6.16b, v2.16b
        add             v7.16b, v7.16b, v3.16b
        stp             q4, q5, [x0]
        stp             q6, q7, [x0, #32]
        add             x0, x0, #64
        sub             x2, x2, #64
        cmp             x2, #64
        b.ge            1b

2:      cmp             x2, #16
        b.lt            4f
3:      ldr             q0, [x1], #16
        ldr             q4, [x0]
        add             v4.16b, v4.16b, v0.16b
        str             q4, [x0], #16
        sub             x2, x2, #16
        cmp             x2, #16
        b.ge            3b

4:      cmp             x2, #0
        b.le            9f
5:      ldrb            w3, [x1], #1
        ldrb            w4, [x0]
        add             w4, w4, w3
        strb            w4, [x0], #1
        subs            x2, x2, #1
        b.ne            5b
9:      ret
endfunc

/*
 * Single-byte branchless median prediction step (5-cycle critical path on w6).
 * Values kept in bits 24..31 so mod-256 wraparound is automatic with zero masks.
 *   w6  = l  << 24 (updated in place to l_next << 24)
 *   w7  = lt << 24 (updated in place to t << 24)
 *   w11 = t  << 24, w12 = diff << 24
 *   clobbers: w13..w17, w19..w22
 */
.macro median_step_top_byte
        sub             w13, w11, w7            // dt = (t - lt) << 24
        add             w14, w11, w12           // t_df = (t + diff) << 24
        add             w15, w13, w12           // dt_df = (dt + diff) << 24
        mov             w7,  w11                // lt_next = t
        add             w16, w6,  w13           // g = (l + dt) << 24
        add             w17, w6,  w12           // l_df = (l + diff) << 24
        add             w19, w6,  w15           // g_df = (l + dt + diff) << 24
        cmp             w6,  w11                // l vs t
        csel            w20, w6,  w11, hi       // hi = max(l, t)
        csel            w21, w6,  w11, lo       // lo = min(l, t)
        csel            w22, w17, w14, hi       // hi_df = max(l, t) + diff
        csel            w17, w17, w14, lo       // lo_df = min(l, t) + diff
        cmp             w16, w20                // g vs hi
        csel            w20, w19, w22, lo       // m = (g < hi) ? g_df : hi_df
        ccmp            w16, w21, #2,  lo       // if (g < hi) cmp(g, lo); else C=1 (hs)
        csel            w6,  w20, w17, hs       // l_next = (median + diff) << 24
.endm

.macro median_step_pack8 idx
        lsl             w11, w8, #24
        lsl             w12, w9, #24
.if \idx < 7
        lsr             x8,  x8, #8
        lsr             x9,  x9, #8
.endif
        median_step_top_byte
        lsr             w16, w6, #24
.if \idx == 0
        mov             x10, x16
.else
        orr             x10, x10, x16, lsl #(8 * \idx)
.endif
.endm

/*
 * void ff_add_median_pred_neon(uint8_t *dst, const uint8_t *top,
 *                              const uint8_t *diff, ptrdiff_t w,
 *                              int *left, int *left_top)
 * x0 = dst, x1 = top, x2 = diff, x3 = w, x4 = left, x5 = left_top
 */
function ff_add_median_pred_neon, export=1
        ldr             w6, [x4]
        ldr             w7, [x5]
        and             w6, w6, #0xff
        and             w7, w7, #0xff
        cmp             x3, #0
        b.le            9f

        stp             x19, x20, [sp, #-32]!
        stp             x21, x22, [sp, #16]
        lsl             w6, w6, #24
        lsl             w7, w7, #24

        cmp             x3, #8
        b.lt            2f
        .p2align 4
1:      ldr             x8, [x1], #8
        ldr             x9, [x2], #8
        median_step_pack8 0
        median_step_pack8 1
        median_step_pack8 2
        median_step_pack8 3
        median_step_pack8 4
        median_step_pack8 5
        median_step_pack8 6
        median_step_pack8 7
        str             x10, [x0], #8
        sub             x3, x3, #8
        cmp             x3, #8
        b.ge            1b

2:      cbz             x3, 4f
3:      ldrb            w11, [x1], #1
        ldrb            w12, [x2], #1
        lsl             w11, w11, #24
        lsl             w12, w12, #24
        median_step_top_byte
        lsr             w16, w6, #24
        strb            w16, [x0], #1
        subs            x3, x3, #1
        b.ne            3b

4:      lsr             w6, w6, #24
        lsr             w7, w7, #24
        ldp             x21, x22, [sp, #16]
        ldp             x19, x20, [sp], #32
9:      str             w6, [x4]
        str             w7, [x5]
        ret
endfunc

/*
 * int ff_add_left_pred_neon(uint8_t *dst, const uint8_t *src,
 *                           ptrdiff_t w, int left)
 * x0 = dst, x1 = src, x2 = w, w3 = left -> returns w0 = acc
 */
function ff_add_left_pred_neon, export=1
        cmp             x2, #0
        b.le            8f

        movi            v31.16b, #0
        dup             v0.16b, w3

        cmp             x2, #32
        b.lt            2f
        .p2align 4
1:      ldp             q1, q3, [x1], #32
        ext             v2.16b, v31.16b, v1.16b, #15
        ext             v4.16b, v31.16b, v3.16b, #15
        add             v1.16b, v1.16b,  v2.16b
        add             v3.16b, v3.16b,  v4.16b
        ext             v2.16b, v31.16b, v1.16b, #14
        ext             v4.16b, v31.16b, v3.16b, #14
        add             v1.16b, v1.16b,  v2.16b
        add             v3.16b, v3.16b,  v4.16b
        ext             v2.16b, v31.16b, v1.16b, #12
        ext             v4.16b, v31.16b, v3.16b, #12
        add             v1.16b, v1.16b,  v2.16b
        add             v3.16b, v3.16b,  v4.16b
        ext             v2.16b, v31.16b, v1.16b, #8
        ext             v4.16b, v31.16b, v3.16b, #8
        add             v1.16b, v1.16b,  v2.16b
        add             v3.16b, v3.16b,  v4.16b
        add             v1.16b, v1.16b,  v0.16b
        dup             v0.16b, v1.b[15]
        add             v3.16b, v3.16b,  v0.16b
        dup             v0.16b, v3.b[15]
        stp             q1, q3, [x0], #32
        sub             x2, x2, #32
        cmp             x2, #32
        b.ge            1b

2:      cmp             x2, #16
        b.lt            3f
        ldr             q1, [x1], #16
        ext             v2.16b, v31.16b, v1.16b, #15
        add             v1.16b, v1.16b,  v2.16b
        ext             v2.16b, v31.16b, v1.16b, #14
        add             v1.16b, v1.16b,  v2.16b
        ext             v2.16b, v31.16b, v1.16b, #12
        add             v1.16b, v1.16b,  v2.16b
        ext             v2.16b, v31.16b, v1.16b, #8
        add             v1.16b, v1.16b,  v2.16b
        add             v1.16b, v1.16b,  v0.16b
        dup             v0.16b, v1.b[15]
        str             q1, [x0], #16
        sub             x2, x2, #16

3:      umov            w3, v0.b[0]
        cbz             x2, 7f
4:      ldrb            w4, [x1], #1
        add             w3, w3, w4
        strb            w3, [x0], #1
        subs            x2, x2, #1
        b.ne            4b
7:      and             w0, w3, #0xff
        ret
8:      mov             w0, w3
        ret
endfunc

/*
 * int ff_add_left_pred_int16_neon(uint16_t *dst, const uint16_t *src,
 *                                 unsigned mask, ptrdiff_t w, unsigned left)
 * x0 = dst, x1 = src, w2 = mask, x3 = w, w4 = left -> returns w0 = acc
 */
function ff_add_left_pred_int16_neon, export=1
        cmp             x3, #0
        b.le            8f

        // Fast NEON prefix sum requires contiguous low-bit mask (2^k - 1)
        add             w5, w2, #1
        tst             w2, w5
        b.ne            5f

        movi            v31.16b, #0
        dup             v30.8h, w2
        dup             v0.8h,  w4

        cmp             x3, #16
        b.lt            2f
        .p2align 4
1:      ldp             q1, q3, [x1], #32
        ext             v2.16b, v31.16b, v1.16b, #14
        ext             v4.16b, v31.16b, v3.16b, #14
        add             v1.8h,  v1.8h,   v2.8h
        add             v3.8h,  v3.8h,   v4.8h
        ext             v2.16b, v31.16b, v1.16b, #12
        ext             v4.16b, v31.16b, v3.16b, #12
        add             v1.8h,  v1.8h,   v2.8h
        add             v3.8h,  v3.8h,   v4.8h
        ext             v2.16b, v31.16b, v1.16b, #8
        ext             v4.16b, v31.16b, v3.16b, #8
        add             v1.8h,  v1.8h,   v2.8h
        add             v3.8h,  v3.8h,   v4.8h
        add             v1.8h,  v1.8h,   v0.8h
        and             v1.16b, v1.16b,  v30.16b
        dup             v0.8h,  v1.h[7]
        add             v3.8h,  v3.8h,   v0.8h
        and             v3.16b, v3.16b,  v30.16b
        dup             v0.8h,  v3.h[7]
        stp             q1, q3, [x0], #32
        sub             x3, x3, #16
        cmp             x3, #16
        b.ge            1b

2:      cmp             x3, #8
        b.lt            3f
        ldr             q1, [x1], #16
        ext             v2.16b, v31.16b, v1.16b, #14
        add             v1.8h,  v1.8h,   v2.8h
        ext             v2.16b, v31.16b, v1.16b, #12
        add             v1.8h,  v1.8h,   v2.8h
        ext             v2.16b, v31.16b, v1.16b, #8
        add             v1.8h,  v1.8h,   v2.8h
        add             v1.8h,  v1.8h,   v0.8h
        and             v1.16b, v1.16b,  v30.16b
        dup             v0.8h,  v1.h[7]
        str             q1, [x0], #16
        sub             x3, x3, #8

3:      umov            w4, v0.h[0]
        cbz             x3, 8f
5:      ldrh            w5, [x1], #2
        add             w4, w4, w5
        and             w4, w4, w2
        strh            w4, [x0], #2
        subs            x3, x3, #1
        b.ne            5b
8:      mov             w0, w4
        ret
endfunc

/*
 * void ff_add_gradient_pred_neon(uint8_t *src, const ptrdiff_t stride,
 *                                const ptrdiff_t width)
 * x0 = src, x1 = stride, x2 = width
 * Recurrence: src[i] = src[i-1] + (src[i] + top[i] - top[i-1]) (mod 256)
 */
function ff_add_gradient_pred_neon, export=1
        cmp             x2, #0
        b.le            9f

        sub             x3, x0, x1              // top = src - stride
        ldurb           w4, [x0, #-1]           // C = src[-1]
        ldurb           w5, [x3, #-1]           // B = top[-1]
        movi            v31.16b, #0
        dup             v0.16b, w4
        ins             v29.b[15], w5

        cmp             x2, #32
        b.lt            2f
        .p2align 4
1:      ldp             q1, q3, [x0]            // cur0, cur1
        ldp             q4, q5, [x3], #32       // A0, A1
        ext             v6.16b, v29.16b, v4.16b, #15 // B0
        ext             v7.16b, v4.16b,  v5.16b, #15 // B1
        mov             v29.16b, v5.16b
        add             v1.16b, v1.16b,  v4.16b
        add             v3.16b, v3.16b,  v5.16b
        sub             v1.16b, v1.16b,  v6.16b
        sub             v3.16b, v3.16b,  v7.16b
        // Parallel 2x16B Hillis-Steele prefix sums
        ext             v2.16b, v31.16b, v1.16b, #15
        ext             v4.16b, v31.16b, v3.16b, #15
        add             v1.16b, v1.16b,  v2.16b
        add             v3.16b, v3.16b,  v4.16b
        ext             v2.16b, v31.16b, v1.16b, #14
        ext             v4.16b, v31.16b, v3.16b, #14
        add             v1.16b, v1.16b,  v2.16b
        add             v3.16b, v3.16b,  v4.16b
        ext             v2.16b, v31.16b, v1.16b, #12
        ext             v4.16b, v31.16b, v3.16b, #12
        add             v1.16b, v1.16b,  v2.16b
        add             v3.16b, v3.16b,  v4.16b
        ext             v2.16b, v31.16b, v1.16b, #8
        ext             v4.16b, v31.16b, v3.16b, #8
        add             v1.16b, v1.16b,  v2.16b
        add             v3.16b, v3.16b,  v4.16b
        add             v1.16b, v1.16b,  v0.16b
        dup             v0.16b, v1.b[15]
        add             v3.16b, v3.16b,  v0.16b
        dup             v0.16b, v3.b[15]
        stp             q1, q3, [x0], #32
        sub             x2, x2, #32
        cmp             x2, #32
        b.ge            1b

2:      cmp             x2, #16
        b.lt            3f
        ldr             q1, [x0]
        ldr             q4, [x3], #16
        ext             v6.16b, v29.16b, v4.16b, #15
        mov             v29.16b, v4.16b
        add             v1.16b, v1.16b,  v4.16b
        sub             v1.16b, v1.16b,  v6.16b
        ext             v2.16b, v31.16b, v1.16b, #15
        add             v1.16b, v1.16b,  v2.16b
        ext             v2.16b, v31.16b, v1.16b, #14
        add             v1.16b, v1.16b,  v2.16b
        ext             v2.16b, v31.16b, v1.16b, #12
        add             v1.16b, v1.16b,  v2.16b
        ext             v2.16b, v31.16b, v1.16b, #8
        add             v1.16b, v1.16b,  v2.16b
        add             v1.16b, v1.16b,  v0.16b
        dup             v0.16b, v1.b[15]
        str             q1, [x0], #16
        sub             x2, x2, #16

3:      cbz             x2, 9f
        umov            w4, v0.b[0]
        umov            w5, v29.b[15]
4:      ldrb            w6, [x3], #1            // A
        ldrb            w7, [x0]                // cur
        sub             w8, w6, w5              // A - B
        add             w8, w8, w7              // A - B + cur
        add             w4, w4, w8              // C = C + A - B + cur
        strb            w4, [x0], #1
        mov             w5, w6                  // B = A
        subs            x2, x2, #1
        b.ne            4b
9:      ret
endfunc
