/*
 * AArch64 NEON Ut Video DSP functions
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
 * void ff_restore_rgb_planes_neon(uint8_t *src_r, uint8_t *src_g, uint8_t *src_b,
 *                                 ptrdiff_t linesize_r, ptrdiff_t linesize_g,
 *                                 ptrdiff_t linesize_b, int width, int height)
 * x0 = src_r, x1 = src_g, x2 = src_b,
 * x3 = linesize_r, x4 = linesize_g, x5 = linesize_b,
 * w6 = width, w7 = height
 */
function ff_restore_rgb_planes_neon, export=1
        cmp             w6, #0
        b.le            9f
        cmp             w7, #0
        b.le            9f

        movi            v31.16b, #0x80

        .p2align 4
1:      mov             x9,  x0
        mov             x10, x1
        mov             x11, x2
        mov             w12, w6

        cmp             w12, #64
        b.lt            3f
2:      ldp             q0,  q1,  [x10]
        ldp             q2,  q3,  [x10, #32]
        ldp             q4,  q5,  [x9]
        ldp             q6,  q7,  [x9, #32]
        ldp             q16, q17, [x11]
        ldp             q18, q19, [x11, #32]
        add             x10, x10, #64
        sub             v0.16b,  v0.16b,  v31.16b
        sub             v1.16b,  v1.16b,  v31.16b
        sub             v2.16b,  v2.16b,  v31.16b
        sub             v3.16b,  v3.16b,  v31.16b
        add             v4.16b,  v4.16b,  v0.16b
        add             v5.16b,  v5.16b,  v1.16b
        add             v6.16b,  v6.16b,  v2.16b
        add             v7.16b,  v7.16b,  v3.16b
        add             v16.16b, v16.16b, v0.16b
        add             v17.16b, v17.16b, v1.16b
        add             v18.16b, v18.16b, v2.16b
        add             v19.16b, v19.16b, v3.16b
        stp             q4,  q5,  [x9]
        stp             q6,  q7,  [x9, #32]
        stp             q16, q17, [x11]
        stp             q18, q19, [x11, #32]
        add             x9,  x9,  #64
        add             x11, x11, #64
        sub             w12, w12, #64
        cmp             w12, #64
        b.ge            2b

3:      cmp             w12, #16
        b.lt            5f
4:      ldr             q0,  [x10], #16
        ldr             q4,  [x9]
        ldr             q16, [x11]
        sub             v0.16b,  v0.16b,  v31.16b
        add             v4.16b,  v4.16b,  v0.16b
        add             v16.16b, v16.16b, v0.16b
        str             q4,  [x9],  #16
        str             q16, [x11], #16
        sub             w12, w12, #16
        cmp             w12, #16
        b.ge            4b

5:      cbz             w12, 7f
6:      ldrb            w13, [x10], #1
        ldrb            w14, [x9]
        ldrb            w15, [x11]
        sub             w13, w13, #0x80
        add             w14, w14, w13
        add             w15, w15, w13
        strb            w14, [x9],  #1
        strb            w15, [x11], #1
        subs            w12, w12, #1
        b.ne            6b

7:      add             x0, x0, x3
        add             x1, x1, x4
        add             x2, x2, x5
        subs            w7, w7, #1
        b.ne            1b
9:      ret
endfunc

/*
 * void ff_restore_rgb_planes10_neon(uint16_t *src_r, uint16_t *src_g, uint16_t *src_b,
 *                                   ptrdiff_t linesize_r, ptrdiff_t linesize_g,
 *                                   ptrdiff_t linesize_b, int width, int height)
 * x0 = src_r, x1 = src_g, x2 = src_b,
 * x3 = linesize_r (in uint16_t elements), x4 = linesize_g, x5 = linesize_b,
 * w6 = width, w7 = height
 */
function ff_restore_rgb_planes10_neon, export=1
        cmp             w6, #0
        b.le            9f
        cmp             w7, #0
        b.le            9f

        lsl             x3, x3, #1              // byte strides
        lsl             x4, x4, #1
        lsl             x5, x5, #1
        movi            v30.8h, #2, lsl #8      // 0x200 = 512
        mvni            v31.8h, #0xfc, lsl #8   // 0x3ff = 1023

        .p2align 4
1:      mov             x9,  x0
        mov             x10, x1
        mov             x11, x2
        mov             w12, w6

        cmp             w12, #32
        b.lt            3f
2:      ldp             q0,  q1,  [x10]
        ldp             q2,  q3,  [x10, #32]
        ldp             q4,  q5,  [x9]
        ldp             q6,  q7,  [x9, #32]
        ldp             q16, q17, [x11]
        ldp             q18, q19, [x11, #32]
        add             x10, x10, #64
        sub             v0.8h,   v0.8h,   v30.8h
        sub             v1.8h,   v1.8h,   v30.8h
        sub             v2.8h,   v2.8h,   v30.8h
        sub             v3.8h,   v3.8h,   v30.8h
        add             v4.8h,   v4.8h,   v0.8h
        add             v5.8h,   v5.8h,   v1.8h
        add             v6.8h,   v6.8h,   v2.8h
        add             v7.8h,   v7.8h,   v3.8h
        add             v16.8h,  v16.8h,  v0.8h
        add             v17.8h,  v17.8h,  v1.8h
        add             v18.8h,  v18.8h,  v2.8h
        add             v19.8h,  v19.8h,  v3.8h
        and             v4.16b,  v4.16b,  v31.16b
        and             v5.16b,  v5.16b,  v31.16b
        and             v6.16b,  v6.16b,  v31.16b
        and             v7.16b,  v7.16b,  v31.16b
        and             v16.16b, v16.16b, v31.16b
        and             v17.16b, v17.16b, v31.16b
        and             v18.16b, v18.16b, v31.16b
        and             v19.16b, v19.16b, v31.16b
        stp             q4,  q5,  [x9]
        stp             q6,  q7,  [x9, #32]
        stp             q16, q17, [x11]
        stp             q18, q19, [x11, #32]
        add             x9,  x9,  #64
        add             x11, x11, #64
        sub             w12, w12, #32
        cmp             w12, #32
        b.ge            2b

3:      cmp             w12, #8
        b.lt            5f
4:      ldr             q0,  [x10], #16
        ldr             q4,  [x9]
        ldr             q16, [x11]
        sub             v0.8h,   v0.8h,   v30.8h
        add             v4.8h,   v4.8h,   v0.8h
        add             v16.8h,  v16.8h,  v0.8h
        and             v4.16b,  v4.16b,  v31.16b
        and             v16.16b, v16.16b, v31.16b
        str             q4,  [x9],  #16
        str             q16, [x11], #16
        sub             w12, w12, #8
        cmp             w12, #8
        b.ge            4b

5:      cbz             w12, 7f
6:      ldrh            w13, [x10], #2
        ldrh            w14, [x9]
        ldrh            w15, [x11]
        sub             w13, w13, #0x200
        add             w14, w14, w13
        add             w15, w15, w13
        and             w14, w14, #0x3ff
        and             w15, w15, #0x3ff
        strh            w14, [x9],  #2
        strh            w15, [x11], #2
        subs            w12, w12, #1
        b.ne            6b

7:      add             x0, x0, x3
        add             x1, x1, x4
        add             x2, x2, x5
        subs            w7, w7, #1
        b.ne            1b
9:      ret
endfunc
