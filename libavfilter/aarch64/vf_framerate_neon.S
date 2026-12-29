/*
 * AArch64 NEON optimizations for framerate filter (8-bit and 9..16-bit)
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

// Apple Darwin ARM64 packs 32-bit int stack args to 4-byte alignment;
// Linux/Windows AAPCS64 pads each stack arg slot to 8 bytes.
#ifdef __APPLE__
#define SP_INT 4
#else
#define SP_INT 8
#endif

// void ff_blend_frames_neon(const uint8_t *src1, ptrdiff_t src1_linesize,
//                           const uint8_t *src2, ptrdiff_t src2_linesize,
//                           uint8_t *dst, ptrdiff_t dst_linesize,
//                           ptrdiff_t width, ptrdiff_t height,
//                           int factor1, int factor2, int half)
// dst[x] = ((src1[x] * factor1) + (src2[x] * factor2) + half) >> 7
// x0=src1, x1=src1_ls, x2=src2, x3=src2_ls, x4=dst, x5=dst_ls, x6=width (bytes), x7=height
// [sp,#0]=factor1, [sp,#SP_INT]=factor2, [sp,#SP_INT*2]=half
function ff_blend_frames_neon, export=1
        cmp             x6, #0
        b.le            99f
        cmp             x7, #0
        b.le            99f
        ldr             w11, [sp, #0]
        ldr             w12, [sp, #SP_INT]
        ldr             w13, [sp, #(SP_INT * 2)]
        dup             v28.16b, w11            // factor1 (0..128)
        dup             v29.16b, w12            // factor2 (0..128)
        cmp             w13, #64
        b.ne            50f

        // Fast path: half == 64 -> fused rshrn #7, 64 pixels/iter
1:
        mov             x8,  x0
        mov             x9,  x2
        mov             x10, x4
        subs            x16, x6, #64
        b.lt            3f
        .p2align 4
2:
        ldp             q0,  q1,  [x8]
        ldp             q20, q21, [x8, #32]
        add             x8,  x8,  #64
        ldp             q2,  q3,  [x9]
        ldp             q22, q23, [x9, #32]
        add             x9,  x9,  #64
        umull           v4.8h,   v0.8b,   v28.8b
        umull2          v5.8h,   v0.16b,  v28.16b
        umull           v6.8h,   v1.8b,   v28.8b
        umull2          v7.8h,   v1.16b,  v28.16b
        umull           v16.8h,  v20.8b,  v28.8b
        umull2          v17.8h,  v20.16b, v28.16b
        umull           v18.8h,  v21.8b,  v28.8b
        umull2          v19.8h,  v21.16b, v28.16b
        umlal           v4.8h,   v2.8b,   v29.8b
        umlal2          v5.8h,   v2.16b,  v29.16b
        umlal           v6.8h,   v3.8b,   v29.8b
        umlal2          v7.8h,   v3.16b,  v29.16b
        umlal           v16.8h,  v22.8b,  v29.8b
        umlal2          v17.8h,  v22.16b, v29.16b
        umlal           v18.8h,  v23.8b,  v29.8b
        umlal2          v19.8h,  v23.16b, v29.16b
        rshrn           v0.8b,   v4.8h,   #7
        rshrn2          v0.16b,  v5.8h,   #7
        rshrn           v1.8b,   v6.8h,   #7
        rshrn2          v1.16b,  v7.8h,   #7
        rshrn           v20.8b,  v16.8h,  #7
        rshrn2          v20.16b, v17.8h,  #7
        rshrn           v21.8b,  v18.8h,  #7
        rshrn2          v21.16b, v19.8h,  #7
        stp             q0,  q1,  [x10]
        stp             q20, q21, [x10, #32]
        add             x10, x10, #64
        subs            x16, x16, #64
        b.ge            2b
3:
        adds            x16, x16, #32
        b.lt            4f
        ldp             q0, q1, [x8], #32
        ldp             q2, q3, [x9], #32
        umull           v4.8h,  v0.8b,  v28.8b
        umull2          v5.8h,  v0.16b, v28.16b
        umull           v6.8h,  v1.8b,  v28.8b
        umull2          v7.8h,  v1.16b, v28.16b
        umlal           v4.8h,  v2.8b,  v29.8b
        umlal2          v5.8h,  v2.16b, v29.16b
        umlal           v6.8h,  v3.8b,  v29.8b
        umlal2          v7.8h,  v3.16b, v29.16b
        rshrn           v0.8b,  v4.8h,  #7
        rshrn2          v0.16b, v5.8h,  #7
        rshrn           v1.8b,  v6.8h,  #7
        rshrn2          v1.16b, v7.8h,  #7
        stp             q0, q1, [x10], #32
        sub             x16, x16, #32
4:
        adds            x16, x16, #16
        b.lt            5f
        ldr             q0, [x8], #16
        ldr             q2, [x9], #16
        umull           v4.8h,  v0.8b,  v28.8b
        umull2          v5.8h,  v0.16b, v28.16b
        umlal           v4.8h,  v2.8b,  v29.8b
        umlal2          v5.8h,  v2.16b, v29.16b
        rshrn           v0.8b,  v4.8h,  #7
        rshrn2          v0.16b, v5.8h,  #7
        str             q0, [x10], #16
        sub             x16, x16, #16
5:
        adds            x16, x16, #8
        b.lt            6f
        ldr             d0, [x8], #8
        ldr             d2, [x9], #8
        umull           v4.8h, v0.8b, v28.8b
        umlal           v4.8h, v2.8b, v29.8b
        rshrn           v0.8b, v4.8h, #7
        str             d0, [x10], #8
        sub             x16, x16, #8
6:
        adds            x16, x16, #8
        b.le            8f
7:
        ldrb            w14, [x8], #1
        ldrb            w15, [x9], #1
        mul             w14, w14, w11
        madd            w14, w15, w12, w14
        add             w14, w14, w13
        lsr             w14, w14, #7
        strb            w14, [x10], #1
        subs            x16, x16, #1
        b.gt            7b
8:
        add             x0, x0, x1
        add             x2, x2, x3
        add             x4, x4, x5
        subs            x7, x7, #1
        b.gt            1b
        ret

        // Generic half path (half != 64)
50:
        dup             v30.8h, w13
51:
        mov             x8,  x0
        mov             x9,  x2
        mov             x10, x4
        subs            x16, x6, #32
        b.lt            53f
        .p2align 4
52:
        ldp             q0, q1, [x8], #32
        ldp             q2, q3, [x9], #32
        umull           v4.8h,  v0.8b,  v28.8b
        umull2          v5.8h,  v0.16b, v28.16b
        umull           v6.8h,  v1.8b,  v28.8b
        umull2          v7.8h,  v1.16b, v28.16b
        umlal           v4.8h,  v2.8b,  v29.8b
        umlal2          v5.8h,  v2.16b, v29.16b
        umlal           v6.8h,  v3.8b,  v29.8b
        umlal2          v7.8h,  v3.16b, v29.16b
        add             v4.8h,  v4.8h,  v30.8h
        add             v5.8h,  v5.8h,  v30.8h
        add             v6.8h,  v6.8h,  v30.8h
        add             v7.8h,  v7.8h,  v30.8h
        shrn            v0.8b,  v4.8h,  #7
        shrn2           v0.16b, v5.8h,  #7
        shrn            v1.8b,  v6.8h,  #7
        shrn2           v1.16b, v7.8h,  #7
        stp             q0, q1, [x10], #32
        subs            x16, x16, #32
        b.ge            52b
53:
        adds            x16, x16, #16
        b.lt            54f
        ldr             q0, [x8], #16
        ldr             q2, [x9], #16
        umull           v4.8h,  v0.8b,  v28.8b
        umull2          v5.8h,  v0.16b, v28.16b
        umlal           v4.8h,  v2.8b,  v29.8b
        umlal2          v5.8h,  v2.16b, v29.16b
        add             v4.8h,  v4.8h,  v30.8h
        add             v5.8h,  v5.8h,  v30.8h
        shrn            v0.8b,  v4.8h,  #7
        shrn2           v0.16b, v5.8h,  #7
        str             q0, [x10], #16
        sub             x16, x16, #16
54:
        adds            x16, x16, #8
        b.lt            55f
        ldr             d0, [x8], #8
        ldr             d2, [x9], #8
        umull           v4.8h, v0.8b, v28.8b
        umlal           v4.8h, v2.8b, v29.8b
        add             v4.8h, v4.8h, v30.8h
        shrn            v0.8b, v4.8h, #7
        str             d0, [x10], #8
        sub             x16, x16, #8
55:
        adds            x16, x16, #8
        b.le            57f
56:
        ldrb            w14, [x8], #1
        ldrb            w15, [x9], #1
        mul             w14, w14, w11
        madd            w14, w15, w12, w14
        add             w14, w14, w13
        lsr             w14, w14, #7
        strb            w14, [x10], #1
        subs            x16, x16, #1
        b.gt            56b
57:
        add             x0, x0, x1
        add             x2, x2, x3
        add             x4, x4, x5
        subs            x7, x7, #1
        b.gt            51b
99:
        ret
endfunc

// void ff_blend_frames16_neon(const uint8_t *src1, ptrdiff_t src1_linesize,
//                             const uint8_t *src2, ptrdiff_t src2_linesize,
//                             uint8_t *dst, ptrdiff_t dst_linesize,
//                             ptrdiff_t width, ptrdiff_t height,
//                             int factor1, int factor2, int half)
// dst16[x] = ((src1_16[x] * factor1) + (src2_16[x] * factor2) + half) >> 15
// Unsigned umull/umlal works bit-exact across ALL 9..16-bit depths (0..65535)
// and factors 0..32768 (width is passed in bytes).
function ff_blend_frames16_neon, export=1
        bic             x6, x6, #1              // whole uint16_t pixels (matches C width /= 2)
        cmp             x6, #0
        b.le            99f
        cmp             x7, #0
        b.le            99f
        ldr             w11, [sp, #0]
        ldr             w12, [sp, #SP_INT]
        ldr             w13, [sp, #(SP_INT * 2)]
        dup             v28.8h, w11             // factor1 (0..32768)
        dup             v29.8h, w12             // factor2 (0..32768)
        cmp             w13, #16384
        b.ne            50f

        // Fast path: half == 16384 -> fused rshrn #15, 32 pixels (64B)/iter
1:
        mov             x8,  x0
        mov             x9,  x2
        mov             x10, x4
        subs            x16, x6, #64
        b.lt            3f
        .p2align 4
2:
        ldp             q0,  q1,  [x8]
        ldp             q20, q21, [x8, #32]
        add             x8,  x8,  #64
        ldp             q2,  q3,  [x9]
        ldp             q22, q23, [x9, #32]
        add             x9,  x9,  #64
        umull           v4.4s,  v0.4h,  v28.4h
        umull2          v5.4s,  v0.8h,  v28.8h
        umull           v6.4s,  v1.4h,  v28.4h
        umull2          v7.4s,  v1.8h,  v28.8h
        umull           v16.4s, v20.4h, v28.4h
        umull2          v17.4s, v20.8h, v28.8h
        umull           v18.4s, v21.4h, v28.4h
        umull2          v19.4s, v21.8h, v28.8h
        umlal           v4.4s,  v2.4h,  v29.4h
        umlal2          v5.4s,  v2.8h,  v29.8h
        umlal           v6.4s,  v3.4h,  v29.4h
        umlal2          v7.4s,  v3.8h,  v29.8h
        umlal           v16.4s, v22.4h, v29.4h
        umlal2          v17.4s, v22.8h, v29.8h
        umlal           v18.4s, v23.4h, v29.4h
        umlal2          v19.4s, v23.8h, v29.8h
        rshrn           v0.4h,  v4.4s,  #15
        rshrn2          v0.8h,  v5.4s,  #15
        rshrn           v1.4h,  v6.4s,  #15
        rshrn2          v1.8h,  v7.4s,  #15
        rshrn           v20.4h, v16.4s, #15
        rshrn2          v20.8h, v17.4s, #15
        rshrn           v21.4h, v18.4s, #15
        rshrn2          v21.8h, v19.4s, #15
        stp             q0,  q1,  [x10]
        stp             q20, q21, [x10, #32]
        add             x10, x10, #64
        subs            x16, x16, #64
        b.ge            2b
3:
        adds            x16, x16, #32
        b.lt            4f
        ldp             q0, q1, [x8], #32
        ldp             q2, q3, [x9], #32
        umull           v4.4s, v0.4h, v28.4h
        umull2          v5.4s, v0.8h, v28.8h
        umull           v6.4s, v1.4h, v28.4h
        umull2          v7.4s, v1.8h, v28.8h
        umlal           v4.4s, v2.4h, v29.4h
        umlal2          v5.4s, v2.8h, v29.8h
        umlal           v6.4s, v3.4h, v29.4h
        umlal2          v7.4s, v3.8h, v29.8h
        rshrn           v0.4h, v4.4s, #15
        rshrn2          v0.8h, v5.4s, #15
        rshrn           v1.4h, v6.4s, #15
        rshrn2          v1.8h, v7.4s, #15
        stp             q0, q1, [x10], #32
        sub             x16, x16, #32
4:
        adds            x16, x16, #16
        b.lt            5f
        ldr             q0, [x8], #16
        ldr             q2, [x9], #16
        umull           v4.4s, v0.4h, v28.4h
        umull2          v5.4s, v0.8h, v28.8h
        umlal           v4.4s, v2.4h, v29.4h
        umlal2          v5.4s, v2.8h, v29.8h
        rshrn           v0.4h, v4.4s, #15
        rshrn2          v0.8h, v5.4s, #15
        str             q0, [x10], #16
        sub             x16, x16, #16
5:
        adds            x16, x16, #8
        b.lt            6f
        ldr             d0, [x8], #8
        ldr             d2, [x9], #8
        umull           v4.4s, v0.4h, v28.4h
        umlal           v4.4s, v2.4h, v29.4h
        rshrn           v0.4h, v4.4s, #15
        str             d0, [x10], #8
        sub             x16, x16, #8
6:
        adds            x16, x16, #8
        b.le            8f
7:
        ldrh            w14, [x8], #2
        ldrh            w15, [x9], #2
        mul             w14, w14, w11
        madd            w14, w15, w12, w14
        add             w14, w14, w13
        lsr             w14, w14, #15
        strh            w14, [x10], #2
        subs            x16, x16, #2
        b.gt            7b
8:
        add             x0, x0, x1
        add             x2, x2, x3
        add             x4, x4, x5
        subs            x7, x7, #1
        b.gt            1b
        ret

        // Generic half path (half != 16384)
50:
        dup             v30.4s, w13
51:
        mov             x8,  x0
        mov             x9,  x2
        mov             x10, x4
        subs            x16, x6, #32
        b.lt            53f
        .p2align 4
52:
        ldp             q0, q1, [x8], #32
        ldp             q2, q3, [x9], #32
        umull           v4.4s, v0.4h, v28.4h
        umull2          v5.4s, v0.8h, v28.8h
        umull           v6.4s, v1.4h, v28.4h
        umull2          v7.4s, v1.8h, v28.8h
        umlal           v4.4s, v2.4h, v29.4h
        umlal2          v5.4s, v2.8h, v29.8h
        umlal           v6.4s, v3.4h, v29.4h
        umlal2          v7.4s, v3.8h, v29.8h
        add             v4.4s, v4.4s, v30.4s
        add             v5.4s, v5.4s, v30.4s
        add             v6.4s, v6.4s, v30.4s
        add             v7.4s, v7.4s, v30.4s
        shrn            v0.4h, v4.4s, #15
        shrn2           v0.8h, v5.4s, #15
        shrn            v1.4h, v6.4s, #15
        shrn2           v1.8h, v7.4s, #15
        stp             q0, q1, [x10], #32
        subs            x16, x16, #32
        b.ge            52b
53:
        adds            x16, x16, #16
        b.lt            54f
        ldr             q0, [x8], #16
        ldr             q2, [x9], #16
        umull           v4.4s, v0.4h, v28.4h
        umull2          v5.4s, v0.8h, v28.8h
        umlal           v4.4s, v2.4h, v29.4h
        umlal2          v5.4s, v2.8h, v29.8h
        add             v4.4s, v4.4s, v30.4s
        add             v5.4s, v5.4s, v30.4s
        shrn            v0.4h, v4.4s, #15
        shrn2           v0.8h, v5.4s, #15
        str             q0, [x10], #16
        sub             x16, x16, #16
54:
        adds            x16, x16, #8
        b.lt            55f
        ldr             d0, [x8], #8
        ldr             d2, [x9], #8
        umull           v4.4s, v0.4h, v28.4h
        umlal           v4.4s, v2.4h, v29.4h
        add             v4.4s, v4.4s, v30.4s
        shrn            v0.4h, v4.4s, #15
        str             d0, [x10], #8
        sub             x16, x16, #8
55:
        adds            x16, x16, #8
        b.le            57f
56:
        ldrh            w14, [x8], #2
        ldrh            w15, [x9], #2
        mul             w14, w14, w11
        madd            w14, w15, w12, w14
        add             w14, w14, w13
        lsr             w14, w14, #15
        strh            w14, [x10], #2
        subs            x16, x16, #2
        b.gt            56b
57:
        add             x0, x0, x1
        add             x2, x2, x3
        add             x4, x4, x5
        subs            x7, x7, #1
        b.gt            51b
99:
        ret
endfunc
