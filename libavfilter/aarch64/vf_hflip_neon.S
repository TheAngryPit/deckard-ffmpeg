/*
 * AArch64 NEON optimizations for hflip filter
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

const hflip_tbl_consts, align=4
        .byte 15, 14, 13, 12, 11, 10,  9,  8,  7,  6,  5,  4,  3,  2,  1,  0
        .byte 14, 15, 12, 13, 10, 11,  8,  9,  6,  7,  4,  5,  2,  3,  0,  1
        .byte 12, 13, 14, 15,  8,  9, 10, 11,  4,  5,  6,  7,  0,  1,  2,  3
endconst

// void ff_hflip_byte_neon(const uint8_t *src, uint8_t *dst, int w)
// src points to the LAST element: dst[j] = src[-j] for j = 0 .. w-1
// x0=src, x1=dst, w2=w
function ff_hflip_byte_neon, export=1
        cmp             w2, #0
        b.le            99f
        sxtw            x2, w2
        add             x0, x0, #1
        movrel          x3, hflip_tbl_consts
        ldr             q31, [x3]

        subs            x2, x2, #64
        b.lt            10f
        .p2align 4
1:
        ldp             q3, q2, [x0, #-64]
        ldp             q1, q0, [x0, #-32]
        sub             x0, x0, #64
        tbl             v4.16b, {v0.16b}, v31.16b
        tbl             v5.16b, {v1.16b}, v31.16b
        tbl             v6.16b, {v2.16b}, v31.16b
        tbl             v7.16b, {v3.16b}, v31.16b
        stp             q4, q5, [x1]
        stp             q6, q7, [x1, #32]
        add             x1, x1, #64
        subs            x2, x2, #64
        b.ge            1b
10:
        adds            x2, x2, #32
        b.lt            2f
        sub             x0, x0, #32
        ldp             q1, q0, [x0]
        tbl             v4.16b, {v0.16b}, v31.16b
        tbl             v5.16b, {v1.16b}, v31.16b
        stp             q4, q5, [x1], #32
        sub             x2, x2, #32
2:
        adds            x2, x2, #32
        cmp             x2, #16
        b.lt            3f
        sub             x0, x0, #16
        ldr             q0, [x0]
        tbl             v4.16b, {v0.16b}, v31.16b
        str             q4, [x1], #16
        sub             x2, x2, #16
3:
        cmp             x2, #8
        b.lt            4f
        sub             x0, x0, #8
        ldr             d0, [x0]
        rev64           v0.8b, v0.8b
        str             d0, [x1], #8
        sub             x2, x2, #8
4:
        cbz             x2, 99f
5:
        ldrb            w3, [x0, #-1]!
        strb            w3, [x1], #1
        subs            x2, x2, #1
        b.gt            5b
99:
        ret
endfunc

// void ff_hflip_short_neon(const uint8_t *src, uint8_t *dst, int w)
// x0=src, x1=dst, w2=w (uint16_t count)
function ff_hflip_short_neon, export=1
        cmp             w2, #0
        b.le            99f
        sxtw            x2, w2
        add             x0, x0, #2
        movrel          x3, hflip_tbl_consts
        ldr             q31, [x3, #16]

        subs            x2, x2, #32
        b.lt            10f
        .p2align 4
1:
        ldp             q3, q2, [x0, #-64]
        ldp             q1, q0, [x0, #-32]
        sub             x0, x0, #64
        tbl             v4.16b, {v0.16b}, v31.16b
        tbl             v5.16b, {v1.16b}, v31.16b
        tbl             v6.16b, {v2.16b}, v31.16b
        tbl             v7.16b, {v3.16b}, v31.16b
        stp             q4, q5, [x1]
        stp             q6, q7, [x1, #32]
        add             x1, x1, #64
        subs            x2, x2, #32
        b.ge            1b
10:
        adds            x2, x2, #16
        b.lt            2f
        sub             x0, x0, #32
        ldp             q1, q0, [x0]
        tbl             v4.16b, {v0.16b}, v31.16b
        tbl             v5.16b, {v1.16b}, v31.16b
        stp             q4, q5, [x1], #32
        sub             x2, x2, #16
2:
        adds            x2, x2, #16
        cmp             x2, #8
        b.lt            3f
        sub             x0, x0, #16
        ldr             q0, [x0]
        tbl             v4.16b, {v0.16b}, v31.16b
        str             q4, [x1], #16
        sub             x2, x2, #8
3:
        cmp             x2, #4
        b.lt            4f
        sub             x0, x0, #8
        ldr             d0, [x0]
        rev64           v0.4h, v0.4h
        str             d0, [x1], #8
        sub             x2, x2, #4
4:
        cbz             x2, 99f
5:
        ldrh            w3, [x0, #-2]!
        strh            w3, [x1], #2
        subs            x2, x2, #1
        b.gt            5b
99:
        ret
endfunc

// void ff_hflip_dword_neon(const uint8_t *src, uint8_t *dst, int w)
// x0=src, x1=dst, w2=w (uint32_t / RGBA / BGRA / F32 pixel count)
function ff_hflip_dword_neon, export=1
        cmp             w2, #0
        b.le            99f
        sxtw            x2, w2
        add             x0, x0, #4
        movrel          x3, hflip_tbl_consts
        ldr             q31, [x3, #32]

        subs            x2, x2, #16
        b.lt            10f
        .p2align 4
1:
        ldp             q3, q2, [x0, #-64]
        ldp             q1, q0, [x0, #-32]
        sub             x0, x0, #64
        tbl             v4.16b, {v0.16b}, v31.16b
        tbl             v5.16b, {v1.16b}, v31.16b
        tbl             v6.16b, {v2.16b}, v31.16b
        tbl             v7.16b, {v3.16b}, v31.16b
        stp             q4, q5, [x1]
        stp             q6, q7, [x1, #32]
        add             x1, x1, #64
        subs            x2, x2, #16
        b.ge            1b
10:
        adds            x2, x2, #8
        b.lt            2f
        sub             x0, x0, #32
        ldp             q1, q0, [x0]
        tbl             v4.16b, {v0.16b}, v31.16b
        tbl             v5.16b, {v1.16b}, v31.16b
        stp             q4, q5, [x1], #32
        sub             x2, x2, #8
2:
        adds            x2, x2, #8
        cmp             x2, #4
        b.lt            3f
        sub             x0, x0, #16
        ldr             q0, [x0]
        tbl             v4.16b, {v0.16b}, v31.16b
        str             q4, [x1], #16
        sub             x2, x2, #4
3:
        cmp             x2, #2
        b.lt            4f
        sub             x0, x0, #8
        ldr             d0, [x0]
        rev64           v0.2s, v0.2s
        str             d0, [x1], #8
        sub             x2, x2, #2
4:
        cbz             x2, 99f
        ldr             w3, [x0, #-4]!
        str             w3, [x1]
99:
        ret
endfunc
