/*
 * AArch64 NEON optimizations for idet filter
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

// int ff_idet_filter_line_neon(const uint8_t *a, const uint8_t *b,
//                              const uint8_t *c, int w)
// Computes sum_{x=0}^{w-1} |(a[x] + c[x]) - 2 * b[x]|
// x0=a, x1=b, x2=c, w3=w
function ff_idet_filter_line_neon, export=1
        cmp             w3, #0
        b.le            99f

        movi            v16.16b, #0
        movi            v17.16b, #0
        mov             w4, #0

        cmp             w3, #16
        b.lt            2f
1:
        ldr             q0, [x0], #16
        ldr             q1, [x1], #16
        ldr             q2, [x2], #16
        uaddl           v4.8h,  v0.8b,  v2.8b   // a + c (low 8, 0..510)
        uaddl2          v5.8h,  v0.16b, v2.16b  // a + c (high 8, 0..510)
        ushll           v6.8h,  v1.8b,  #1      // 2 * b (low 8, 0..510)
        ushll2          v7.8h,  v1.16b, #1      // 2 * b (high 8, 0..510)
        uabd            v4.8h,  v4.8h,  v6.8h   // |(a + c) - 2*b|
        uabd            v5.8h,  v5.8h,  v7.8h
        uadalp          v16.4s, v4.8h
        uadalp          v17.4s, v5.8h
        sub             w3, w3, #16
        cmp             w3, #16
        b.ge            1b
2:
        cmp             w3, #8
        b.lt            3f
        ldr             d0, [x0], #8
        ldr             d1, [x1], #8
        ldr             d2, [x2], #8
        uaddl           v4.8h,  v0.8b, v2.8b
        ushll           v6.8h,  v1.8b, #1
        uabd            v4.8h,  v4.8h, v6.8h
        uadalp          v16.4s, v4.8h
        sub             w3, w3, #8
3:
        cbz             w3, 5f
4:
        ldrb            w5, [x0], #1
        ldrb            w6, [x1], #1
        ldrb            w7, [x2], #1
        add             w5, w5, w7
        sub             w5, w5, w6, lsl #1
        cmp             w5, #0
        cneg            w5, w5, lt
        add             w4, w4, w5
        subs            w3, w3, #1
        b.gt            4b
5:
        add             v16.4s, v16.4s, v17.4s
        addv            s16, v16.4s
        umov            w0, v16.s[0]
        add             w0, w0, w4
        ret
99:
        mov             w0, #0
        ret
endfunc

// int ff_idet_filter_line_16bit_neon(const uint8_t *a, const uint8_t *b,
//                                    const uint8_t *c, int w)
// Computes sum_{x=0}^{w-1} |(a16[x] + c16[x]) - 2 * b16[x]| for all 9..16-bit depths
// x0=a, x1=b, x2=c, w3=w (pixel count)
function ff_idet_filter_line_16bit_neon, export=1
        cmp             w3, #0
        b.le            99f

        movi            v0.16b,  #0
        movi            v1.16b,  #0
        movi            v2.16b,  #0
        movi            v3.16b,  #0
        movi            v4.16b,  #0
        movi            v5.16b,  #0
        movi            v6.16b,  #0
        movi            v7.16b,  #0
        mov             w4, #0

        subs            w3, w3, #32
        b.lt            10f
        .p2align 4
1:
        ldp             q16, q17, [x0]
        ldp             q18, q19, [x0, #32]
        ldp             q20, q21, [x2]
        ldp             q22, q23, [x2, #32]
        add             x0, x0, #64
        add             x2, x2, #64
        uaddl           v24.4s, v16.4h, v20.4h
        uaddl2          v16.4s, v16.8h, v20.8h
        uaddl           v25.4s, v17.4h, v21.4h
        uaddl2          v17.4s, v17.8h, v21.8h
        uaddl           v26.4s, v18.4h, v22.4h
        uaddl2          v18.4s, v18.8h, v22.8h
        uaddl           v27.4s, v19.4h, v23.4h
        uaddl2          v19.4s, v19.8h, v23.8h

        ldp             q20, q21, [x1]
        ldp             q22, q23, [x1, #32]
        add             x1, x1, #64
        ushll           v28.4s, v20.4h, #1
        ushll2          v20.4s, v20.8h, #1
        ushll           v29.4s, v21.4h, #1
        ushll2          v21.4s, v21.8h, #1
        ushll           v30.4s, v22.4h, #1
        ushll2          v22.4s, v22.8h, #1
        ushll           v31.4s, v23.4h, #1
        ushll2          v23.4s, v23.8h, #1

        uaba            v0.4s,  v24.4s, v28.4s
        uaba            v1.4s,  v16.4s, v20.4s
        uaba            v2.4s,  v25.4s, v29.4s
        uaba            v3.4s,  v17.4s, v21.4s
        uaba            v4.4s,  v26.4s, v30.4s
        uaba            v5.4s,  v18.4s, v22.4s
        uaba            v6.4s,  v27.4s, v31.4s
        uaba            v7.4s,  v19.4s, v23.4s

        subs            w3, w3, #32
        b.ge            1b
10:
        adds            w3, w3, #24
        b.lt            2f
11:
        ldr             q16, [x0], #16
        ldr             q17, [x1], #16
        ldr             q18, [x2], #16
        uaddl           v24.4s, v16.4h, v18.4h
        uaddl2          v25.4s, v16.8h, v18.8h
        ushll           v26.4s, v17.4h, #1
        ushll2          v27.4s, v17.8h, #1
        uaba            v0.4s,  v24.4s, v26.4s
        uaba            v1.4s,  v25.4s, v27.4s
        subs            w3, w3, #8
        b.ge            11b
2:
        adds            w3, w3, #8
        cmp             w3, #4
        b.lt            3f
        ldr             d16, [x0], #8
        ldr             d17, [x1], #8
        ldr             d18, [x2], #8
        uaddl           v24.4s, v16.4h, v18.4h
        ushll           v26.4s, v17.4h, #1
        uaba            v0.4s,  v24.4s, v26.4s
        sub             w3, w3, #4
3:
        cbz             w3, 5f
4:
        ldrh            w5, [x0], #2
        ldrh            w6, [x1], #2
        ldrh            w7, [x2], #2
        add             w5, w5, w7
        sub             w5, w5, w6, lsl #1
        cmp             w5, #0
        cneg            w5, w5, lt
        add             w4, w4, w5
        subs            w3, w3, #1
        b.gt            4b
5:
        add             v0.4s, v0.4s, v4.4s
        add             v1.4s, v1.4s, v5.4s
        add             v2.4s, v2.4s, v6.4s
        add             v3.4s, v3.4s, v7.4s
        add             v0.4s, v0.4s, v2.4s
        add             v1.4s, v1.4s, v3.4s
        add             v0.4s, v0.4s, v1.4s
        addv            s0, v0.4s
        umov            w0, v0.s[0]
        add             w0, w0, w4
        ret
99:
        mov             w0, #0
        ret
endfunc
