/*
 * AArch64 NEON optimizations for maskedclamp filter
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

// void ff_maskedclamp8_neon(const uint8_t *bsrc, uint8_t *dst,
//                           const uint8_t *darksrc, const uint8_t *brightsrc,
//                           int w, int undershoot, int overshoot)
// dst[x] = min(max(bsrc[x], darksrc[x] - undershoot), brightsrc[x] + overshoot)
// x0=bsrc, x1=dst, x2=darksrc, x3=brightsrc, w4=w, w5=undershoot, w6=overshoot
function ff_maskedclamp8_neon, export=1
        cmp             w4, #0
        b.le            99f

        dup             v30.16b, w5             // undershoot
        dup             v31.16b, w6             // overshoot

        subs            w4, w4, #64
        b.lt            2f
        .p2align 4
1:
        ldp             q0,  q1,  [x0]
        ldp             q2,  q3,  [x0, #32]
        add             x0,  x0,  #64
        ldp             q4,  q5,  [x2]
        ldp             q6,  q7,  [x2, #32]
        add             x2,  x2,  #64
        ldp             q16, q17, [x3]
        ldp             q18, q19, [x3, #32]
        add             x3,  x3,  #64
        uqsub           v4.16b,  v4.16b,  v30.16b
        uqsub           v5.16b,  v5.16b,  v30.16b
        uqsub           v6.16b,  v6.16b,  v30.16b
        uqsub           v7.16b,  v7.16b,  v30.16b
        uqadd           v16.16b, v16.16b, v31.16b
        uqadd           v17.16b, v17.16b, v31.16b
        uqadd           v18.16b, v18.16b, v31.16b
        uqadd           v19.16b, v19.16b, v31.16b
        umax            v0.16b,  v0.16b,  v4.16b
        umax            v1.16b,  v1.16b,  v5.16b
        umax            v2.16b,  v2.16b,  v6.16b
        umax            v3.16b,  v3.16b,  v7.16b
        umin            v0.16b,  v0.16b,  v16.16b
        umin            v1.16b,  v1.16b,  v17.16b
        umin            v2.16b,  v2.16b,  v18.16b
        umin            v3.16b,  v3.16b,  v19.16b
        stp             q0,  q1,  [x1]
        stp             q2,  q3,  [x1, #32]
        add             x1,  x1,  #64
        subs            w4,  w4,  #64
        b.ge            1b
2:
        adds            w4, w4, #64
        cbz             w4, 99f

        cmp             w4, #32
        b.lt            3f
        ldp             q0,  q1,  [x0], #32
        ldp             q4,  q5,  [x2], #32
        ldp             q16, q17, [x3], #32
        uqsub           v4.16b,  v4.16b,  v30.16b
        uqsub           v5.16b,  v5.16b,  v30.16b
        uqadd           v16.16b, v16.16b, v31.16b
        uqadd           v17.16b, v17.16b, v31.16b
        umax            v0.16b,  v0.16b,  v4.16b
        umax            v1.16b,  v1.16b,  v5.16b
        umin            v0.16b,  v0.16b,  v16.16b
        umin            v1.16b,  v1.16b,  v17.16b
        stp             q0,  q1,  [x1], #32
        sub             w4,  w4,  #32
3:
        cmp             w4, #16
        b.lt            4f
        ldr             q0,  [x0], #16
        ldr             q4,  [x2], #16
        ldr             q16, [x3], #16
        uqsub           v4.16b,  v4.16b,  v30.16b
        uqadd           v16.16b, v16.16b, v31.16b
        umax            v0.16b,  v0.16b,  v4.16b
        umin            v0.16b,  v0.16b,  v16.16b
        str             q0,  [x1], #16
        sub             w4,  w4,  #16
4:
        cmp             w4, #8
        b.lt            5f
        ldr             d0,  [x0], #8
        ldr             d4,  [x2], #8
        ldr             d16, [x3], #8
        uqsub           v4.8b,  v4.8b,  v30.8b
        uqadd           v16.8b, v16.8b, v31.8b
        umax            v0.8b,  v0.8b,  v4.8b
        umin            v0.8b,  v0.8b,  v16.8b
        str             d0,  [x1], #8
        sub             w4,  w4,  #8
5:
        cbz             w4, 99f
6:
        ldrb            w7, [x0], #1
        ldrb            w8, [x2], #1
        ldrb            w9, [x3], #1
        sub             w8, w8, w5
        cmp             w7, w8
        csel            w7, w7, w8, ge
        add             w9, w9, w6
        cmp             w7, w9
        csel            w7, w7, w9, le
        strb            w7, [x1], #1
        subs            w4, w4, #1
        b.gt            6b
99:
        ret
endfunc

// void ff_maskedclamp16_neon(const uint8_t *bsrc, uint8_t *dst,
//                            const uint8_t *darksrc, const uint8_t *brightsrc,
//                            int w, int undershoot, int overshoot)
// Works for all 9..16-bit HDR depths (32 pixels = 64B per iteration).
// x0=bsrc, x1=dst, x2=darksrc, x3=brightsrc, w4=w (uint16_t count), w5=undershoot, w6=overshoot
function ff_maskedclamp16_neon, export=1
        cmp             w4, #0
        b.le            99f

        dup             v30.8h, w5              // undershoot
        dup             v31.8h, w6              // overshoot

        subs            w4, w4, #32
        b.lt            2f
        .p2align 4
1:
        ldp             q0,  q1,  [x0]
        ldp             q2,  q3,  [x0, #32]
        add             x0,  x0,  #64
        ldp             q4,  q5,  [x2]
        ldp             q6,  q7,  [x2, #32]
        add             x2,  x2,  #64
        ldp             q16, q17, [x3]
        ldp             q18, q19, [x3, #32]
        add             x3,  x3,  #64
        uqsub           v4.8h,  v4.8h,  v30.8h
        uqsub           v5.8h,  v5.8h,  v30.8h
        uqsub           v6.8h,  v6.8h,  v30.8h
        uqsub           v7.8h,  v7.8h,  v30.8h
        uqadd           v16.8h, v16.8h, v31.8h
        uqadd           v17.8h, v17.8h, v31.8h
        uqadd           v18.8h, v18.8h, v31.8h
        uqadd           v19.8h, v19.8h, v31.8h
        umax            v0.8h,  v0.8h,  v4.8h
        umax            v1.8h,  v1.8h,  v5.8h
        umax            v2.8h,  v2.8h,  v6.8h
        umax            v3.8h,  v3.8h,  v7.8h
        umin            v0.8h,  v0.8h,  v16.8h
        umin            v1.8h,  v1.8h,  v17.8h
        umin            v2.8h,  v2.8h,  v18.8h
        umin            v3.8h,  v3.8h,  v19.8h
        stp             q0,  q1,  [x1]
        stp             q2,  q3,  [x1, #32]
        add             x1,  x1,  #64
        subs            w4,  w4,  #32
        b.ge            1b
2:
        adds            w4, w4, #32
        cbz             w4, 99f

        cmp             w4, #16
        b.lt            3f
        ldp             q0,  q1,  [x0], #32
        ldp             q4,  q5,  [x2], #32
        ldp             q16, q17, [x3], #32
        uqsub           v4.8h,  v4.8h,  v30.8h
        uqsub           v5.8h,  v5.8h,  v30.8h
        uqadd           v16.8h, v16.8h, v31.8h
        uqadd           v17.8h, v17.8h, v31.8h
        umax            v0.8h,  v0.8h,  v4.8h
        umax            v1.8h,  v1.8h,  v5.8h
        umin            v0.8h,  v0.8h,  v16.8h
        umin            v1.8h,  v1.8h,  v17.8h
        stp             q0,  q1,  [x1], #32
        sub             w4,  w4,  #16
3:
        cmp             w4, #8
        b.lt            4f
        ldr             q0,  [x0], #16
        ldr             q4,  [x2], #16
        ldr             q16, [x3], #16
        uqsub           v4.8h,  v4.8h,  v30.8h
        uqadd           v16.8h, v16.8h, v31.8h
        umax            v0.8h,  v0.8h,  v4.8h
        umin            v0.8h,  v0.8h,  v16.8h
        str             q0,  [x1], #16
        sub             w4,  w4,  #8
4:
        cmp             w4, #4
        b.lt            5f
        ldr             d0,  [x0], #8
        ldr             d4,  [x2], #8
        ldr             d16, [x3], #8
        uqsub           v4.4h,  v4.4h,  v30.4h
        uqadd           v16.4h, v16.4h, v31.4h
        umax            v0.4h,  v0.4h,  v4.4h
        umin            v0.4h,  v0.4h,  v16.4h
        str             d0,  [x1], #8
        sub             w4,  w4,  #4
5:
        cbz             w4, 99f
6:
        ldrh            w7, [x0], #2
        ldrh            w8, [x2], #2
        ldrh            w9, [x3], #2
        sub             w8, w8, w5
        cmp             w7, w8
        csel            w7, w7, w8, ge
        add             w9, w9, w6
        cmp             w7, w9
        csel            w7, w7, w9, le
        strh            w7, [x1], #2
        subs            w4, w4, #1
        b.gt            6b
99:
        ret
endfunc
