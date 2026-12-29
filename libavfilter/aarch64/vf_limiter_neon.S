/*
 * AArch64 NEON optimizations for limiter filter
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

// void ff_limiter_8bit_neon(const uint8_t *src, uint8_t *dst,
//                           ptrdiff_t slinesize, ptrdiff_t dlinesize,
//                           int w, int h, int min, int max)
// 64 bytes/iter clamp: dst[x] = min(max(src[x], min), max)
// x0=src, x1=dst, x2=slinesize, x3=dlinesize, w4=w, w5=h, w6=min, w7=max
function ff_limiter_8bit_neon, export=1
        cmp             w4, #0
        b.le            99f
        cmp             w5, #0
        b.le            99f

        dup             v30.16b, w6             // min
        dup             v31.16b, w7             // max

        .p2align 4
1:
        mov             x9,  x0
        mov             x10, x1
        mov             w11, w4

        subs            w11, w11, #64
        b.lt            3f
        .p2align 4
2:
        ldp             q0, q1, [x9]
        ldp             q2, q3, [x9, #32]
        add             x9, x9, #64
        umax            v0.16b, v0.16b, v30.16b
        umax            v1.16b, v1.16b, v30.16b
        umax            v2.16b, v2.16b, v30.16b
        umax            v3.16b, v3.16b, v30.16b
        umin            v0.16b, v0.16b, v31.16b
        umin            v1.16b, v1.16b, v31.16b
        umin            v2.16b, v2.16b, v31.16b
        umin            v3.16b, v3.16b, v31.16b
        stp             q0, q1, [x10]
        stp             q2, q3, [x10, #32]
        add             x10, x10, #64
        subs            w11, w11, #64
        b.ge            2b
3:
        adds            w11, w11, #64
        cbz             w11, 8f

        cmp             w11, #32
        b.lt            4f
        ldp             q0, q1, [x9], #32
        umax            v0.16b, v0.16b, v30.16b
        umax            v1.16b, v1.16b, v30.16b
        umin            v0.16b, v0.16b, v31.16b
        umin            v1.16b, v1.16b, v31.16b
        stp             q0, q1, [x10], #32
        sub             w11, w11, #32
4:
        cmp             w11, #16
        b.lt            5f
        ldr             q0, [x9], #16
        umax            v0.16b, v0.16b, v30.16b
        umin            v0.16b, v0.16b, v31.16b
        str             q0, [x10], #16
        sub             w11, w11, #16
5:
        cmp             w11, #8
        b.lt            6f
        ldr             d0, [x9], #8
        umax            v0.8b, v0.8b, v30.8b
        umin            v0.8b, v0.8b, v31.8b
        str             d0, [x10], #8
        sub             w11, w11, #8
6:
        cbz             w11, 8f
7:
        ldrb            w12, [x9], #1
        cmp             w12, w6
        csel            w12, w6, w12, lo
        cmp             w12, w7
        csel            w12, w7, w12, hi
        strb            w12, [x10], #1
        subs            w11, w11, #1
        b.gt            7b
8:
        add             x0, x0, x2
        add             x1, x1, x3
        subs            w5, w5, #1
        b.gt            1b
99:
        ret
endfunc

// void ff_limiter_16bit_neon(const uint8_t *src, uint8_t *dst,
//                            ptrdiff_t slinesize, ptrdiff_t dlinesize,
//                            int w, int h, int min, int max)
// 32 pixels = 64 bytes/iter clamp for 9..16-bit HDR & broadcast legal range.
// x0=src, x1=dst, x2=slinesize, x3=dlinesize, w4=w (uint16_t count), w5=h, w6=min, w7=max
function ff_limiter_16bit_neon, export=1
        cmp             w4, #0
        b.le            99f
        cmp             w5, #0
        b.le            99f

        dup             v30.8h, w6              // min
        dup             v31.8h, w7              // max

        .p2align 4
1:
        mov             x9,  x0
        mov             x10, x1
        mov             w11, w4

        subs            w11, w11, #32
        b.lt            3f
        .p2align 4
2:
        ldp             q0, q1, [x9]
        ldp             q2, q3, [x9, #32]
        add             x9, x9, #64
        umax            v0.8h, v0.8h, v30.8h
        umax            v1.8h, v1.8h, v30.8h
        umax            v2.8h, v2.8h, v30.8h
        umax            v3.8h, v3.8h, v30.8h
        umin            v0.8h, v0.8h, v31.8h
        umin            v1.8h, v1.8h, v31.8h
        umin            v2.8h, v2.8h, v31.8h
        umin            v3.8h, v3.8h, v31.8h
        stp             q0, q1, [x10]
        stp             q2, q3, [x10, #32]
        add             x10, x10, #64
        subs            w11, w11, #32
        b.ge            2b
3:
        adds            w11, w11, #32
        cbz             w11, 8f

        cmp             w11, #16
        b.lt            4f
        ldp             q0, q1, [x9], #32
        umax            v0.8h, v0.8h, v30.8h
        umax            v1.8h, v1.8h, v30.8h
        umin            v0.8h, v0.8h, v31.8h
        umin            v1.8h, v1.8h, v31.8h
        stp             q0, q1, [x10], #32
        sub             w11, w11, #16
4:
        cmp             w11, #8
        b.lt            5f
        ldr             q0, [x9], #16
        umax            v0.8h, v0.8h, v30.8h
        umin            v0.8h, v0.8h, v31.8h
        str             q0, [x10], #16
        sub             w11, w11, #8
5:
        cmp             w11, #4
        b.lt            6f
        ldr             d0, [x9], #8
        umax            v0.4h, v0.4h, v30.4h
        umin            v0.4h, v0.4h, v31.4h
        str             d0, [x10], #8
        sub             w11, w11, #4
6:
        cbz             w11, 8f
7:
        ldrh            w12, [x9], #2
        cmp             w12, w6
        csel            w12, w6, w12, lo
        cmp             w12, w7
        csel            w12, w7, w12, hi
        strh            w12, [x10], #2
        subs            w11, w11, #1
        b.gt            7b
8:
        add             x0, x0, x2
        add             x1, x1, x3
        subs            w5, w5, #1
        b.gt            1b
99:
        ret
endfunc
