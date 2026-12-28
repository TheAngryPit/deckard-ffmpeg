/*
 * AArch64 NEON optimizations for blackdetect filter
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

// unsigned ff_blackdetect_8_neon(const uint8_t *src, ptrdiff_t stride,
//                                ptrdiff_t width, ptrdiff_t height,
//                                unsigned threshold)
// x0=src, x1=stride, x2=width, x3=height, w4=threshold
function ff_blackdetect_8_neon, export=1
        cmp             x2, #0
        b.le            99f
        cmp             x3, #0
        b.le            99f
        cmp             w4, #255
        b.hs            98f

        dup             v0.16b, w4
        movi            v5.16b, #0              // 32-bit total counter (4 x u32)
        mov             w6, #0                  // scalar tail counter
1:
        mov             x8, x0
        mov             x9, x2

        cmp             x9, #32
        b.lt            3f
2:
        // Chunk <= 2048 bytes (<= 64 iters x 2 vecs = max 128 per byte lane <= 255)
        mov             x10, #2048
        cmp             x9, x10
        csel            x10, x9, x10, lt
        and             x10, x10, #-32
        sub             x9, x9, x10
        movi            v3.16b, #0
20:
        ldp             q1, q2, [x8], #32
        cmhs            v1.16b, v0.16b, v1.16b  // 0xFF (-1) if src <= threshold
        cmhs            v2.16b, v0.16b, v2.16b
        sub             v3.16b, v3.16b, v1.16b  // += 1 per matching pixel
        sub             v3.16b, v3.16b, v2.16b
        subs            x10, x10, #32
        b.gt            20b

        uaddlp          v4.8h, v3.16b
        uadalp          v5.4s, v4.8h
        cmp             x9, #32
        b.ge            2b
3:
        cmp             x9, #16
        b.lt            4f
        ldr             q1, [x8], #16
        cmhs            v1.16b, v0.16b, v1.16b
        neg             v1.16b, v1.16b
        uaddlp          v4.8h, v1.16b
        uadalp          v5.4s, v4.8h
        sub             x9, x9, #16
4:
        cbz             x9, 6f
5:
        ldrb            w11, [x8], #1
        cmp             w11, w4
        cinc            w6, w6, ls
        subs            x9, x9, #1
        b.gt            5b
6:
        add             x0, x0, x1
        subs            x3, x3, #1
        b.gt            1b

        addv            s5, v5.4s
        umov            w0, v5.s[0]
        add             w0, w0, w6
        ret
98:
        mul             w0, w2, w3
        ret
99:
        mov             w0, #0
        ret
endfunc

// unsigned ff_blackdetect_16_neon(const uint8_t *src, ptrdiff_t stride,
//                                 ptrdiff_t width, ptrdiff_t height,
//                                 unsigned threshold)
// x0=src, x1=stride(bytes), x2=width(pixels), x3=height, w4=threshold
function ff_blackdetect_16_neon, export=1
        cmp             x2, #0
        b.le            99f
        cmp             x3, #0
        b.le            99f
        mov             w11, #65535
        cmp             w4, w11
        b.hs            98f

        dup             v0.8h, w4
        movi            v5.16b, #0              // 32-bit total counter (4 x u32)
        mov             w6, #0                  // scalar tail counter
1:
        mov             x8, x0
        mov             x9, x2

        cmp             x9, #16
        b.lt            3f
2:
        // Chunk <= 32768 pixels (<= 2048 iters x 2 vecs = max 4096 per u16 lane << 65535)
        mov             x10, #32768
        cmp             x9, x10
        csel            x10, x9, x10, lt
        and             x10, x10, #-16
        sub             x9, x9, x10
        movi            v3.16b, #0
20:
        ldp             q1, q2, [x8], #32
        cmhs            v1.8h, v0.8h, v1.8h     // 0xFFFF (-1) if src16 <= threshold
        cmhs            v2.8h, v0.8h, v2.8h
        sub             v3.8h, v3.8h, v1.8h
        sub             v3.8h, v3.8h, v2.8h
        subs            x10, x10, #16
        b.gt            20b

        uadalp          v5.4s, v3.8h
        cmp             x9, #16
        b.ge            2b
3:
        cmp             x9, #8
        b.lt            4f
        ldr             q1, [x8], #16
        cmhs            v1.8h, v0.8h, v1.8h
        neg             v1.8h, v1.8h
        uadalp          v5.4s, v1.8h
        sub             x9, x9, #8
4:
        cbz             x9, 6f
5:
        ldrh            w11, [x8], #2
        cmp             w11, w4
        cinc            w6, w6, ls
        subs            x9, x9, #1
        b.gt            5b
6:
        add             x0, x0, x1
        subs            x3, x3, #1
        b.gt            1b

        addv            s5, v5.4s
        umov            w0, v5.s[0]
        add             w0, w0, w6
        ret
98:
        mul             w0, w2, w3
        ret
99:
        mov             w0, #0
        ret
endfunc
