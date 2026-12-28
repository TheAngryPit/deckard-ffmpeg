/*
 * AArch64 NEON optimizations for scene SAD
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

// void ff_scene_sad_neon(const uint8_t *src1, ptrdiff_t stride1,
//                        const uint8_t *src2, ptrdiff_t stride2,
//                        ptrdiff_t width, ptrdiff_t height, uint64_t *sum)
// x0=src1, x1=stride1, x2=src2, x3=stride2, x4=width, x5=height, x6=sum
function ff_scene_sad_neon, export=1
        cmp             x4, #0
        b.le            99f
        cmp             x5, #0
        b.le            99f

        movi            v0.16b, #0              // 64-bit total sum (2 x u64)
        mov             x7, #0                  // scalar tail accumulator
1:
        mov             x8, x0
        mov             x9, x2
        mov             x10, x4
        movi            v1.16b, #0              // 32-bit chunk accumulator (4 x u32)

        cmp             x10, #32
        b.lt            3f
2:
        // Process up to 32768 bytes per chunk before flushing 32-bit -> 64-bit
        mov             x11, #32768
        cmp             x10, x11
        csel            x11, x10, x11, lt
        and             x11, x11, #-32
        sub             x10, x10, x11
20:
        ldp             q2, q3, [x8], #32
        ldp             q4, q5, [x9], #32
        uabd            v2.16b, v2.16b, v4.16b
        uabd            v3.16b, v3.16b, v5.16b
        uaddlp          v2.8h,  v2.16b
        uadalp          v2.8h,  v3.16b
        uadalp          v1.4s,  v2.8h
        subs            x11, x11, #32
        b.gt            20b

        uadalp          v0.2d, v1.4s
        movi            v1.16b, #0
        cmp             x10, #32
        b.ge            2b
3:
        cmp             x10, #16
        b.lt            4f
        ldr             q2, [x8], #16
        ldr             q4, [x9], #16
        uabd            v2.16b, v2.16b, v4.16b
        uaddlp          v2.8h,  v2.16b
        uaddlp          v1.4s,  v2.8h
        uadalp          v0.2d,  v1.4s
        sub             x10, x10, #16
4:
        cbz             x10, 6f
5:
        ldrb            w12, [x8], #1
        ldrb            w13, [x9], #1
        sub             w12, w12, w13
        cmp             w12, #0
        cneg            w12, w12, lt
        add             x7,  x7, w12, uxtw
        subs            x10, x10, #1
        b.gt            5b
6:
        add             x0, x0, x1
        add             x2, x2, x3
        subs            x5, x5, #1
        b.gt            1b

        addp            d0, v0.2d
        umov            x8, v0.d[0]
        add             x8, x8, x7
        str             x8, [x6]
        ret
99:
        str             xzr, [x6]
        ret
endfunc

// void ff_scene_sad16_neon(const uint8_t *src1, ptrdiff_t stride1,
//                          const uint8_t *src2, ptrdiff_t stride2,
//                          ptrdiff_t width, ptrdiff_t height, uint64_t *sum)
// Supports ALL 9..16-bit depths (including full 16-bit unsigned diff 0..65535).
// x0=src1, x1=stride1(bytes), x2=src2, x3=stride2(bytes), x4=width(pixels), x5=height, x6=sum
function ff_scene_sad16_neon, export=1
        cmp             x4, #0
        b.le            99f
        cmp             x5, #0
        b.le            99f

        movi            v0.16b, #0              // 64-bit total sum (2 x u64)
        mov             x7, #0                  // scalar tail accumulator
1:
        mov             x8, x0
        mov             x9, x2
        mov             x10, x4

        cmp             x10, #16
        b.lt            3f
2:
        ldp             q2, q3, [x8], #32
        ldp             q4, q5, [x9], #32
        uabd            v2.8h, v2.8h, v4.8h
        uabd            v3.8h, v3.8h, v5.8h
        uaddlp          v2.4s, v2.8h
        uadalp          v2.4s, v3.8h
        uadalp          v0.2d, v2.4s
        sub             x10, x10, #16
        cmp             x10, #16
        b.ge            2b
3:
        cmp             x10, #8
        b.lt            4f
        ldr             q2, [x8], #16
        ldr             q4, [x9], #16
        uabd            v2.8h, v2.8h, v4.8h
        uaddlp          v2.4s, v2.8h
        uadalp          v0.2d, v2.4s
        sub             x10, x10, #8
4:
        cbz             x10, 6f
5:
        ldrh            w12, [x8], #2
        ldrh            w13, [x9], #2
        sub             w12, w12, w13
        cmp             w12, #0
        cneg            w12, w12, lt
        add             x7,  x7, w12, uxtw
        subs            x10, x10, #1
        b.gt            5b
6:
        add             x0, x0, x1
        add             x2, x2, x3
        subs            x5, x5, #1
        b.gt            1b

        addp            d0, v0.2d
        umov            x8, v0.d[0]
        add             x8, x8, x7
        str             x8, [x6]
        ret
99:
        str             xzr, [x6]
        ret
endfunc
