/*
 * AArch64 NEON optimizations for threshold filter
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

// void ff_threshold8_line_neon(const uint8_t *in, const uint8_t *threshold,
//                              const uint8_t *min, const uint8_t *max,
//                              uint8_t *out, int w)
// out[x] = (in[x] <= threshold[x]) ? min[x] : max[x]
// x0=in, x1=threshold, x2=min, x3=max, x4=out, w5=w
function ff_threshold8_line_neon, export=1
        cmp             w5, #0
        b.le            99f

        cmp             w5, #32
        b.lt            2f
1:
        ldp             q0, q1, [x0], #32       // in
        ldp             q2, q3, [x1], #32       // threshold
        ldp             q4, q5, [x2], #32       // min
        ldp             q6, q7, [x3], #32       // max
        cmhs            v16.16b, v2.16b, v0.16b // threshold >= in <=> in <= threshold
        cmhs            v17.16b, v3.16b, v1.16b
        bsl             v16.16b, v4.16b, v6.16b
        bsl             v17.16b, v5.16b, v7.16b
        stp             q16, q17, [x4], #32
        sub             w5, w5, #32
        cmp             w5, #32
        b.ge            1b
2:
        cmp             w5, #16
        b.lt            3f
        ldr             q0, [x0], #16
        ldr             q2, [x1], #16
        ldr             q4, [x2], #16
        ldr             q6, [x3], #16
        cmhs            v16.16b, v2.16b, v0.16b
        bsl             v16.16b, v4.16b, v6.16b
        str             q16, [x4], #16
        sub             w5, w5, #16
3:
        cbz             w5, 99f
4:
        ldrb            w6, [x0], #1
        ldrb            w7, [x1], #1
        ldrb            w8, [x2], #1
        ldrb            w9, [x3], #1
        cmp             w6, w7
        csel            w6, w8, w9, ls
        strb            w6, [x4], #1
        subs            w5, w5, #1
        b.gt            4b
99:
        ret
endfunc

// void ff_threshold16_line_neon(const uint8_t *in, const uint8_t *threshold,
//                               const uint8_t *min, const uint8_t *max,
//                               uint8_t *out, int w)
// Works for all 9..16-bit HDR depths.
// x0=in, x1=threshold, x2=min, x3=max, x4=out, w5=w (uint16_t count)
function ff_threshold16_line_neon, export=1
        cmp             w5, #0
        b.le            99f

        cmp             w5, #16
        b.lt            2f
1:
        ldp             q0, q1, [x0], #32       // in
        ldp             q2, q3, [x1], #32       // threshold
        ldp             q4, q5, [x2], #32       // min
        ldp             q6, q7, [x3], #32       // max
        cmhs            v16.8h, v2.8h, v0.8h    // threshold >= in <=> in <= threshold
        cmhs            v17.8h, v3.8h, v1.8h
        bsl             v16.16b, v4.16b, v6.16b
        bsl             v17.16b, v5.16b, v7.16b
        stp             q16, q17, [x4], #32
        sub             w5, w5, #16
        cmp             w5, #16
        b.ge            1b
2:
        cmp             w5, #8
        b.lt            3f
        ldr             q0, [x0], #16
        ldr             q2, [x1], #16
        ldr             q4, [x2], #16
        ldr             q6, [x3], #16
        cmhs            v16.8h, v2.8h, v0.8h
        bsl             v16.16b, v4.16b, v6.16b
        str             q16, [x4], #16
        sub             w5, w5, #8
3:
        cbz             w5, 99f
4:
        ldrh            w6, [x0], #2
        ldrh            w7, [x1], #2
        ldrh            w8, [x2], #2
        ldrh            w9, [x3], #2
        cmp             w6, w7
        csel            w6, w8, w9, ls
        strh            w6, [x4], #2
        subs            w5, w5, #1
        b.gt            4b
99:
        ret
endfunc
