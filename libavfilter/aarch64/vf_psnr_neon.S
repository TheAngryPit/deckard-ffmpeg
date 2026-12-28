/*
 * AArch64 NEON optimizations for psnr filter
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

// uint64_t ff_sse_line_8bit_neon(const uint8_t *buf, const uint8_t *ref, int w)
// x0=buf, x1=ref, w2=w
function ff_sse_line_8bit_neon, export=1
        cmp             w2, #0
        b.le            99f
        movi            v0.16b, #0
        movi            v1.16b, #0
        movi            v16.16b, #0
        movi            v17.16b, #0
        mov             x5, #0

        cmp             w2, #32
        b.lt            3f
1:
        // Process up to 4096 pixels per chunk before widening 32-bit -> 64-bit
        // Max per lane per chunk = 128 * 2 * 2 * 255^2 = 33,292,800 << UINT32_MAX
        mov             w3, #4096
        cmp             w2, w3
        csel            w3, w2, w3, lt
        and             w3, w3, #-32
        sub             w2, w2, w3
2:
        ldp             q2, q3, [x0], #32
        ldp             q4, q5, [x1], #32
        uabd            v2.16b, v2.16b, v4.16b
        uabd            v3.16b, v3.16b, v5.16b
        umull           v6.8h,  v2.8b,  v2.8b
        umull2          v7.8h,  v2.16b, v2.16b
        uadalp          v16.4s, v6.8h
        uadalp          v17.4s, v7.8h
        umull           v6.8h,  v3.8b,  v3.8b
        umull2          v7.8h,  v3.16b, v3.16b
        uadalp          v16.4s, v6.8h
        uadalp          v17.4s, v7.8h
        subs            w3, w3, #32
        b.gt            2b

        uadalp          v0.2d, v16.4s
        uadalp          v1.2d, v17.4s
        movi            v16.16b, #0
        movi            v17.16b, #0
        cmp             w2, #32
        b.ge            1b
3:
        cmp             w2, #16
        b.lt            4f
        ldr             q2, [x0], #16
        ldr             q4, [x1], #16
        uabd            v2.16b, v2.16b, v4.16b
        umull           v6.8h,  v2.8b,  v2.8b
        umull2          v7.8h,  v2.16b, v2.16b
        uaddlp          v16.4s, v6.8h
        uaddlp          v17.4s, v7.8h
        uadalp          v0.2d, v16.4s
        uadalp          v1.2d, v17.4s
        sub             w2, w2, #16
4:
        cbz             w2, 6f
5:
        ldrb            w3, [x0], #1
        ldrb            w4, [x1], #1
        sub             w3, w3, w4
        smaddl          x5, w3, w3, x5
        subs            w2, w2, #1
        b.gt            5b
6:
        add             v0.2d, v0.2d, v1.2d
        addp            d0, v0.2d
        umov            x0, v0.d[0]
        add             x0, x0, x5
        ret
99:
        mov             x0, #0
        ret
endfunc

// uint64_t ff_sse_line_16bit_neon(const uint8_t *buf, const uint8_t *ref, int w)
// Supports ALL 9..16-bit depths (including 16-bit max diff 65535^2 = 4,294,836,225)
// without any intermediate 32-bit overflow via immediate uadalp .2d accumulation.
// x0=buf, x1=ref, w2=w
function ff_sse_line_16bit_neon, export=1
        cmp             w2, #0
        b.le            99f
        movi            v0.16b, #0
        movi            v1.16b, #0
        mov             x5, #0

        cmp             w2, #16
        b.lt            3f
1:
        ldp             q2, q3, [x0], #32
        ldp             q4, q5, [x1], #32
        uabd            v2.8h,  v2.8h, v4.8h
        uabd            v3.8h,  v3.8h, v5.8h
        umull           v6.4s,  v2.4h, v2.4h
        umull2          v7.4s,  v2.8h, v2.8h
        uadalp          v0.2d,  v6.4s
        uadalp          v1.2d,  v7.4s
        umull           v6.4s,  v3.4h, v3.4h
        umull2          v7.4s,  v3.8h, v3.8h
        uadalp          v0.2d,  v6.4s
        uadalp          v1.2d,  v7.4s
        sub             w2, w2, #16
        cmp             w2, #16
        b.ge            1b
3:
        cmp             w2, #8
        b.lt            4f
        ldr             q2, [x0], #16
        ldr             q4, [x1], #16
        uabd            v2.8h,  v2.8h, v4.8h
        umull           v6.4s,  v2.4h, v2.4h
        umull2          v7.4s,  v2.8h, v2.8h
        uadalp          v0.2d,  v6.4s
        uadalp          v1.2d,  v7.4s
        sub             w2, w2, #8
4:
        cbz             w2, 6f
5:
        ldrh            w3, [x0], #2
        ldrh            w4, [x1], #2
        sub             w3, w3, w4
        smaddl          x5, w3, w3, x5
        subs            w2, w2, #1
        b.gt            5b
6:
        add             v0.2d, v0.2d, v1.2d
        addp            d0, v0.2d
        umov            x0, v0.d[0]
        add             x0, x0, x5
        ret
99:
        mov             x0, #0
        ret
endfunc
