/*
 * AArch64 NEON V210 planar unpacking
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

const v210dec_consts, align=4
        // v24: per-halfword left shifts [6, 2, 6, 2, 6, 2, 6, 2]
        .hword  6, 2, 6, 2, 6, 2, 6, 2
        // v25: Y shuffle from {v_a (0..15), v_b (16..31)} -> [Y0..Y5, 0, 0]
        .byte   16, 17,  4,  5,  6,  7, 24, 25, 12, 13, 14, 15, 0xff, 0xff, 0xff, 0xff
        // v26: UV shuffle from {v_a (0..15), v_b (16..31)} -> [U0..U2, 0, V0..V2, 0]
        .byte    0,  1, 20, 21, 10, 11, 0xff, 0xff,  2,  3,  8,  9, 28, 29, 0xff, 0xff
        // v27: pack 2x3 U samples from {uv0, uv1} -> [U0..U5, 0, 0]
        .byte    0,  1,  2,  3,  4,  5, 16, 17, 18, 19, 20, 21, 0xff, 0xff, 0xff, 0xff
        // v28: pack 2x3 V samples from {uv0, uv1} -> [V0..V5, 0, 0]
        .byte    8,  9, 10, 11, 12, 13, 24, 25, 26, 27, 28, 29, 0xff, 0xff, 0xff, 0xff
endconst

// Unpack 16B (4x uint32_t) -> dst_y = [Y0..Y5, 0, 0], dst_uv = [U0..U2, 0, V0..V2, 0]
// Uses consecutive scratch pair (v20, v21) and constant regs v24, v25, v26.
.macro v210_unpack_6px src_reg, dst_y, dst_uv
        ushl            v20.8h,  \src_reg\().8h, v24.8h
        shl             v21.4s,  \src_reg\().4s, #12
        ushr            v20.8h,  v20.8h, #6
        ushr            v21.4s,  v21.4s, #22
        tbl             \dst_y\().16b,  {v20.16b, v21.16b}, v25.16b
        tbl             \dst_uv\().16b, {v20.16b, v21.16b}, v26.16b
.endm

/*
 * void ff_v210_planar_unpack_{aligned,unaligned}_neon(
 *     const uint32_t *src, uint16_t *y, uint16_t *u, uint16_t *v, int width)
 * x0 = src, x1 = y, x2 = u, x3 = v, w4 = width
 * Exact-width stores (zero overread, zero overwrite).
 */
function ff_v210_planar_unpack_aligned_neon, export=1
        b               v210_planar_unpack_neon
endfunc

function ff_v210_planar_unpack_unaligned_neon, export=1
        b               v210_planar_unpack_neon
endfunc

function v210_planar_unpack_neon
        cmp             w4, #6
        b.lt            9f

        movrel          x5, v210dec_consts
        ldp             q24, q25, [x5]
        ldp             q26, q27, [x5, #32]
        ldr             q28, [x5, #64]

        cmp             w4, #24
        b.lt            2f

        .p2align 4
1:      // 24 pixels/iter: 64B src -> 48B Y, 24B U, 24B V
        ldp             q0, q1, [x0], #32
        ldp             q2, q3, [x0], #32
        v210_unpack_6px v0, v4, v16
        v210_unpack_6px v1, v5, v17
        v210_unpack_6px v2, v6, v18
        v210_unpack_6px v3, v7, v19

        // Pack 4x12B Y -> 3x16B (48B exact)
        ins             v4.s[3], v5.s[0]
        ext             v5.16b, v5.16b, v5.16b, #4
        ins             v5.d[1], v6.d[0]
        ins             v6.s[3], v6.s[2]
        ext             v6.16b, v6.16b, v7.16b, #12
        stp             q4, q5, [x1], #32
        str             q6, [x1], #16

        // Pack 4x6B U & 4x6B V -> 24B U + 24B V exact
        tbl             v20.16b, {v16.16b, v17.16b}, v27.16b
        tbl             v21.16b, {v18.16b, v19.16b}, v27.16b
        tbl             v22.16b, {v16.16b, v17.16b}, v28.16b
        tbl             v23.16b, {v18.16b, v19.16b}, v28.16b
        ins             v20.s[3], v21.s[0]
        ext             v21.16b, v21.16b, v21.16b, #4
        ins             v22.s[3], v23.s[0]
        ext             v23.16b, v23.16b, v23.16b, #4
        str             q20, [x2], #16
        str             d21, [x2], #8
        str             q22, [x3], #16
        str             d23, [x3], #8

        sub             w4, w4, #24
        cmp             w4, #24
        b.ge            1b

2:      // 12-pixel tail: 32B src -> 24B Y, 12B U, 12B V
        cmp             w4, #12
        b.lt            3f
        ldp             q0, q1, [x0], #32
        v210_unpack_6px v0, v4, v16
        v210_unpack_6px v1, v5, v17
        ins             v4.s[3], v5.s[0]
        ext             v5.16b, v5.16b, v5.16b, #4
        str             q4, [x1], #16
        str             d5, [x1], #8
        tbl             v20.16b, {v16.16b, v17.16b}, v27.16b
        tbl             v22.16b, {v16.16b, v17.16b}, v28.16b
        str             d20, [x2], #8
        st1             {v20.s}[2], [x2], #4
        str             d22, [x3], #8
        st1             {v22.s}[2], [x3], #4
        sub             w4, w4, #12

3:      // 6-pixel tail: 16B src -> 12B Y, 6B U, 6B V
        cmp             w4, #6
        b.lt            9f
        ldr             q0, [x0]
        v210_unpack_6px v0, v4, v16
        str             d4, [x1], #8
        st1             {v4.s}[2], [x1]
        str             s16, [x2], #4
        st1             {v16.h}[2], [x2]
        st1             {v16.s}[2], [x3], #4
        st1             {v16.h}[6], [x3]

9:      ret
endfunc
