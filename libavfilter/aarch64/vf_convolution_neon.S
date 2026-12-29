/*
 * AArch64 NEON optimizations for convolution and edge detection filters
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

// ============================================================================
// void ff_filter_3x3_neon(uint8_t *dst, int width,
//                         float rdiv, float bias, const int *const matrix,
//                         const uint8_t *c[], int peak, int radius,
//                         int dstride, int stride, int size)
//
// AAPCS64 arguments:
//   x0 = dst, w1 = width, s0 = rdiv, s1 = bias, x2 = matrix, x3 = c
// Pure leaf function: touches ONLY caller-saved x0..x17 and v0..v7, v16..v31.
// ============================================================================
function ff_filter_3x3_neon, export=1
        cmp             w1, #0
        b.le            99f

        ldp             x4,  x5,  [x3, #0]      // c0, c1
        ldp             x6,  x7,  [x3, #16]     // c2, c3
        ldp             x8,  x9,  [x3, #32]     // c4, c5
        ldp             x10, x11, [x3, #48]     // c6, c7
        ldr             x12,      [x3, #64]     // c8

        dup             v1.4s, v1.s[0]          // bias
        fmov            v4.4s, #0.5             // 0.5f

        // Load 9 int32 matrix weights and check if all fit in int16 for smlal fast path
        ldp             q24, q25, [x2]          // m0..m3, m4..m7
        ldr             s26,      [x2, #32]     // m8 in lane 0, lanes 1..3 = 0
        sqxtn           v2.4h,  v24.4s
        sqxtn2          v2.8h,  v25.4s          // v2.8h = m0..m7 (v2 in v0..v7!)
        sqxtn           v3.4h,  v26.4s          // v3.4h = (m8, 0, 0, 0) (v3 in v0..v7!)
        sxtl            v20.4s, v2.4h
        sxtl2           v21.4s, v2.8h
        sxtl            v22.4s, v3.4h
        eor             v20.16b, v20.16b, v24.16b
        eor             v21.16b, v21.16b, v25.16b
        eor             v22.16b, v22.16b, v26.16b
        orr             v20.16b, v20.16b, v21.16b
        orr             v20.16b, v20.16b, v22.16b
        umaxv           s20, v20.4s
        fmov            w13, s20
        cbnz            w13, 50f

        cmp             w1, #16
        b.lt            2f

        // 16 pixels/iter using widening s16*s16->s32 smlal/smlal2
1:
        ldr             q20, [x4],  #16         // c0
        ldr             q23, [x5],  #16         // c1
        uxtl            v21.8h,  v20.8b
        uxtl2           v22.8h,  v20.16b
        smull           v16.4s,  v21.4h, v2.h[0]
        smull2          v17.4s,  v21.8h, v2.h[0]
        smull           v18.4s,  v22.4h, v2.h[0]
        smull2          v19.4s,  v22.8h, v2.h[0]

        ldr             q20, [x6],  #16         // c2
        uxtl            v27.8h,  v23.8b
        uxtl2           v28.8h,  v23.16b
        smlal           v16.4s,  v27.4h, v2.h[1]
        smlal2          v17.4s,  v27.8h, v2.h[1]
        smlal           v18.4s,  v28.4h, v2.h[1]
        smlal2          v19.4s,  v28.8h, v2.h[1]

        ldr             q23, [x7],  #16         // c3
        uxtl            v21.8h,  v20.8b
        uxtl2           v22.8h,  v20.16b
        smlal           v16.4s,  v21.4h, v2.h[2]
        smlal2          v17.4s,  v21.8h, v2.h[2]
        smlal           v18.4s,  v22.4h, v2.h[2]
        smlal2          v19.4s,  v22.8h, v2.h[2]

        ldr             q20, [x8],  #16         // c4
        uxtl            v27.8h,  v23.8b
        uxtl2           v28.8h,  v23.16b
        smlal           v16.4s,  v27.4h, v2.h[3]
        smlal2          v17.4s,  v27.8h, v2.h[3]
        smlal           v18.4s,  v28.4h, v2.h[3]
        smlal2          v19.4s,  v28.8h, v2.h[3]

        ldr             q23, [x9],  #16         // c5
        uxtl            v21.8h,  v20.8b
        uxtl2           v22.8h,  v20.16b
        smlal           v16.4s,  v21.4h, v2.h[4]
        smlal2          v17.4s,  v21.8h, v2.h[4]
        smlal           v18.4s,  v22.4h, v2.h[4]
        smlal2          v19.4s,  v22.8h, v2.h[4]

        ldr             q20, [x10], #16         // c6
        uxtl            v27.8h,  v23.8b
        uxtl2           v28.8h,  v23.16b
        smlal           v16.4s,  v27.4h, v2.h[5]
        smlal2          v17.4s,  v27.8h, v2.h[5]
        smlal           v18.4s,  v28.4h, v2.h[5]
        smlal2          v19.4s,  v28.8h, v2.h[5]

        ldr             q23, [x11], #16         // c7
        uxtl            v21.8h,  v20.8b
        uxtl2           v22.8h,  v20.16b
        smlal           v16.4s,  v21.4h, v2.h[6]
        smlal2          v17.4s,  v21.8h, v2.h[6]
        smlal           v18.4s,  v22.4h, v2.h[6]
        smlal2          v19.4s,  v22.8h, v2.h[6]

        ldr             q20, [x12], #16         // c8
        uxtl            v27.8h,  v23.8b
        uxtl2           v28.8h,  v23.16b
        smlal           v16.4s,  v27.4h, v2.h[7]
        smlal2          v17.4s,  v27.8h, v2.h[7]
        smlal           v18.4s,  v28.4h, v2.h[7]
        smlal2          v19.4s,  v28.8h, v2.h[7]

        uxtl            v21.8h,  v20.8b
        uxtl2           v22.8h,  v20.16b
        smlal           v16.4s,  v21.4h, v3.h[0]
        smlal2          v17.4s,  v21.8h, v3.h[0]
        smlal           v18.4s,  v22.4h, v3.h[0]
        smlal2          v19.4s,  v22.8h, v3.h[0]

        scvtf           v16.4s,  v16.4s
        scvtf           v17.4s,  v17.4s
        scvtf           v18.4s,  v18.4s
        scvtf           v19.4s,  v19.4s
        mov             v20.16b, v1.16b
        mov             v21.16b, v1.16b
        mov             v22.16b, v1.16b
        mov             v23.16b, v1.16b
        fmla            v20.4s,  v16.4s, v0.s[0]
        fmla            v21.4s,  v17.4s, v0.s[0]
        fmla            v22.4s,  v18.4s, v0.s[0]
        fmla            v23.4s,  v19.4s, v0.s[0]
        fadd            v20.4s,  v20.4s, v4.4s
        fadd            v21.4s,  v21.4s, v4.4s
        fadd            v22.4s,  v22.4s, v4.4s
        fadd            v23.4s,  v23.4s, v4.4s
        fcvtzu          v20.4s,  v20.4s
        fcvtzu          v21.4s,  v21.4s
        fcvtzu          v22.4s,  v22.4s
        fcvtzu          v23.4s,  v23.4s
        uqxtn           v20.4h,  v20.4s
        uqxtn2          v20.8h,  v21.4s
        uqxtn           v22.4h,  v22.4s
        uqxtn2          v22.8h,  v23.4s
        uqxtn           v20.8b,  v20.8h
        uqxtn2          v20.16b, v22.8h
        str             q20, [x0], #16

        sub             w1, w1, #16
        cmp             w1, #16
        b.ge            1b

        // 8-pixel tail
2:
        cmp             w1, #8
        b.lt            3f

        ldr             d20, [x4],  #8
        ldr             d23, [x5],  #8
        uxtl            v21.8h,  v20.8b
        smull           v16.4s,  v21.4h, v2.h[0]
        smull2          v17.4s,  v21.8h, v2.h[0]
        ldr             d20, [x6],  #8
        uxtl            v27.8h,  v23.8b
        smlal           v16.4s,  v27.4h, v2.h[1]
        smlal2          v17.4s,  v27.8h, v2.h[1]
        ldr             d23, [x7],  #8
        uxtl            v21.8h,  v20.8b
        smlal           v16.4s,  v21.4h, v2.h[2]
        smlal2          v17.4s,  v21.8h, v2.h[2]
        ldr             d20, [x8],  #8
        uxtl            v27.8h,  v23.8b
        smlal           v16.4s,  v27.4h, v2.h[3]
        smlal2          v17.4s,  v27.8h, v2.h[3]
        ldr             d23, [x9],  #8
        uxtl            v21.8h,  v20.8b
        smlal           v16.4s,  v21.4h, v2.h[4]
        smlal2          v17.4s,  v21.8h, v2.h[4]
        ldr             d20, [x10], #8
        uxtl            v27.8h,  v23.8b
        smlal           v16.4s,  v27.4h, v2.h[5]
        smlal2          v17.4s,  v27.8h, v2.h[5]
        ldr             d23, [x11], #8
        uxtl            v21.8h,  v20.8b
        smlal           v16.4s,  v21.4h, v2.h[6]
        smlal2          v17.4s,  v21.8h, v2.h[6]
        ldr             d20, [x12], #8
        uxtl            v27.8h,  v23.8b
        smlal           v16.4s,  v27.4h, v2.h[7]
        smlal2          v17.4s,  v27.8h, v2.h[7]
        uxtl            v21.8h,  v20.8b
        smlal           v16.4s,  v21.4h, v3.h[0]
        smlal2          v17.4s,  v21.8h, v3.h[0]

        scvtf           v16.4s,  v16.4s
        scvtf           v17.4s,  v17.4s
        mov             v20.16b, v1.16b
        mov             v21.16b, v1.16b
        fmla            v20.4s,  v16.4s, v0.s[0]
        fmla            v21.4s,  v17.4s, v0.s[0]
        fadd            v20.4s,  v20.4s, v4.4s
        fadd            v21.4s,  v21.4s, v4.4s
        fcvtzu          v20.4s,  v20.4s
        fcvtzu          v21.4s,  v21.4s
        uqxtn           v20.4h,  v20.4s
        uqxtn2          v20.8h,  v21.4s
        uqxtn           v20.8b,  v20.8h
        str             d20, [x0], #8
        sub             w1, w1, #8

        // 4-pixel tail
3:
        cmp             w1, #4
        b.lt            4f

        ldr             s20, [x4],  #4
        ldr             s23, [x5],  #4
        uxtl            v21.8h,  v20.8b
        smull           v16.4s,  v21.4h, v2.h[0]
        ldr             s20, [x6],  #4
        uxtl            v27.8h,  v23.8b
        smlal           v16.4s,  v27.4h, v2.h[1]
        ldr             s23, [x7],  #4
        uxtl            v21.8h,  v20.8b
        smlal           v16.4s,  v21.4h, v2.h[2]
        ldr             s20, [x8],  #4
        uxtl            v27.8h,  v23.8b
        smlal           v16.4s,  v27.4h, v2.h[3]
        ldr             s23, [x9],  #4
        uxtl            v21.8h,  v20.8b
        smlal           v16.4s,  v21.4h, v2.h[4]
        ldr             s20, [x10], #4
        uxtl            v27.8h,  v23.8b
        smlal           v16.4s,  v27.4h, v2.h[5]
        ldr             s23, [x11], #4
        uxtl            v21.8h,  v20.8b
        smlal           v16.4s,  v21.4h, v2.h[6]
        ldr             s20, [x12], #4
        uxtl            v27.8h,  v23.8b
        smlal           v16.4s,  v27.4h, v2.h[7]
        uxtl            v21.8h,  v20.8b
        smlal           v16.4s,  v21.4h, v3.h[0]

        scvtf           v16.4s,  v16.4s
        mov             v20.16b, v1.16b
        fmla            v20.4s,  v16.4s, v0.s[0]
        fadd            v20.4s,  v20.4s, v4.4s
        fcvtzu          v20.4s,  v20.4s
        uqxtn           v20.4h,  v20.4s
        uqxtn           v20.8b,  v20.8h
        str             s20, [x0], #4
        sub             w1, w1, #4

        // Scalar tail (1..7 pixels, shared with 32-bit matrix path)
4:
        cbz             w1, 99f
        mov             w16, #255
5:
        ldrb            w13, [x4],  #1
        ldr             w14, [x2,   #0]
        mul             w15, w13, w14
        ldrb            w13, [x5],  #1
        ldr             w14, [x2,   #4]
        madd            w15, w13, w14, w15
        ldrb            w13, [x6],  #1
        ldr             w14, [x2,   #8]
        madd            w15, w13, w14, w15
        ldrb            w13, [x7],  #1
        ldr             w14, [x2,   #12]
        madd            w15, w13, w14, w15
        ldrb            w13, [x8],  #1
        ldr             w14, [x2,   #16]
        madd            w15, w13, w14, w15
        ldrb            w13, [x9],  #1
        ldr             w14, [x2,   #20]
        madd            w15, w13, w14, w15
        ldrb            w13, [x10], #1
        ldr             w14, [x2,   #24]
        madd            w15, w13, w14, w15
        ldrb            w13, [x11], #1
        ldr             w14, [x2,   #28]
        madd            w15, w13, w14, w15
        ldrb            w13, [x12], #1
        ldr             w14, [x2,   #32]
        madd            w15, w13, w14, w15

        scvtf           s16, w15
        fmadd           s16, s16, s0, s1
        fadd            s16, s16, s4
        fcvtzu          w15, s16
        cmp             w15, w16
        csel            w15, w15, w16, lo
        strb            w15, [x0], #1
        subs            w1, w1, #1
        b.gt            5b
        ret

        // Full 32-bit int32 matrix path (when any |matrix[k]| > 32767): 8 px/iter
50:
        cmp             w1, #8
        b.lt            4b
51:
        ldr             d20, [x4],  #8
        uxtl            v21.8h, v20.8b
        uxtl            v22.4s, v21.4h
        uxtl2           v23.4s, v21.8h
        mul             v16.4s, v22.4s, v24.s[0]
        mul             v17.4s, v23.4s, v24.s[0]

        ldr             d20, [x5],  #8
        uxtl            v21.8h, v20.8b
        uxtl            v22.4s, v21.4h
        uxtl2           v23.4s, v21.8h
        mla             v16.4s, v22.4s, v24.s[1]
        mla             v17.4s, v23.4s, v24.s[1]

        ldr             d20, [x6],  #8
        uxtl            v21.8h, v20.8b
        uxtl            v22.4s, v21.4h
        uxtl2           v23.4s, v21.8h
        mla             v16.4s, v22.4s, v24.s[2]
        mla             v17.4s, v23.4s, v24.s[2]

        ldr             d20, [x7],  #8
        uxtl            v21.8h, v20.8b
        uxtl            v22.4s, v21.4h
        uxtl2           v23.4s, v21.8h
        mla             v16.4s, v22.4s, v24.s[3]
        mla             v17.4s, v23.4s, v24.s[3]

        ldr             d20, [x8],  #8
        uxtl            v21.8h, v20.8b
        uxtl            v22.4s, v21.4h
        uxtl2           v23.4s, v21.8h
        mla             v16.4s, v22.4s, v25.s[0]
        mla             v17.4s, v23.4s, v25.s[0]

        ldr             d20, [x9],  #8
        uxtl            v21.8h, v20.8b
        uxtl            v22.4s, v21.4h
        uxtl2           v23.4s, v21.8h
        mla             v16.4s, v22.4s, v25.s[1]
        mla             v17.4s, v23.4s, v25.s[1]

        ldr             d20, [x10], #8
        uxtl            v21.8h, v20.8b
        uxtl            v22.4s, v21.4h
        uxtl2           v23.4s, v21.8h
        mla             v16.4s, v22.4s, v25.s[2]
        mla             v17.4s, v23.4s, v25.s[2]

        ldr             d20, [x11], #8
        uxtl            v21.8h, v20.8b
        uxtl            v22.4s, v21.4h
        uxtl2           v23.4s, v21.8h
        mla             v16.4s, v22.4s, v25.s[3]
        mla             v17.4s, v23.4s, v25.s[3]

        ldr             d20, [x12], #8
        uxtl            v21.8h, v20.8b
        uxtl            v22.4s, v21.4h
        uxtl2           v23.4s, v21.8h
        mla             v16.4s, v22.4s, v26.s[0]
        mla             v17.4s, v23.4s, v26.s[0]

        scvtf           v16.4s,  v16.4s
        scvtf           v17.4s,  v17.4s
        mov             v20.16b, v1.16b
        mov             v21.16b, v1.16b
        fmla            v20.4s,  v16.4s, v0.s[0]
        fmla            v21.4s,  v17.4s, v0.s[0]
        fadd            v20.4s,  v20.4s, v4.4s
        fadd            v21.4s,  v21.4s, v4.4s
        fcvtzu          v20.4s,  v20.4s
        fcvtzu          v21.4s,  v21.4s
        uqxtn           v20.4h,  v20.4s
        uqxtn2          v20.8h,  v21.4s
        uqxtn           v20.8b,  v20.8h
        str             d20, [x0], #8

        sub             w1, w1, #8
        cmp             w1, #8
        b.ge            51b
        b               4b

99:
        ret
endfunc

// ============================================================================
// void ff_filter16_3x3_neon(uint8_t *dstp, int width,
//                           float rdiv, float bias, const int *const matrix,
//                           const uint8_t *c[], int peak, int radius,
//                           int dstride, int stride, int size)
//
// AAPCS64 arguments:
//   x0 = dstp, w1 = width (uint16_t count), s0 = rdiv, s1 = bias,
//   x2 = matrix, x3 = c, w4 = peak
// ============================================================================
function ff_filter16_3x3_neon, export=1
        cmp             w1, #0
        b.le            99f

        dup             v5.8h, w4               // peak (uint16x8)
        mov             w16, w4                 // peak (scalar tail)

        ldp             x4,  x5,  [x3, #0]      // c0, c1
        ldp             x6,  x7,  [x3, #16]     // c2, c3
        ldp             x8,  x9,  [x3, #32]     // c4, c5
        ldp             x10, x11, [x3, #48]     // c6, c7
        ldr             x12,      [x3, #64]     // c8

        dup             v1.4s, v1.s[0]          // bias
        fmov            v4.4s, #0.5             // 0.5f

        ldp             q24, q25, [x2]          // m0..m3, m4..m7
        ldr             s26,      [x2, #32]     // m8

        cmp             w1, #8
        b.lt            2f

        // 8 uint16 pixels/iter (16 bytes)
1:
        ldr             q20, [x4],  #16         // c0
        ldr             q23, [x5],  #16         // c1
        uxtl            v21.4s, v20.4h
        uxtl2           v22.4s, v20.8h
        mul             v16.4s, v21.4s, v24.s[0]
        mul             v17.4s, v22.4s, v24.s[0]

        ldr             q20, [x6],  #16         // c2
        uxtl            v27.4s, v23.4h
        uxtl2           v28.4s, v23.8h
        mla             v16.4s, v27.4s, v24.s[1]
        mla             v17.4s, v28.4s, v24.s[1]

        ldr             q23, [x7],  #16         // c3
        uxtl            v21.4s, v20.4h
        uxtl2           v22.4s, v20.8h
        mla             v16.4s, v21.4s, v24.s[2]
        mla             v17.4s, v22.4s, v24.s[2]

        ldr             q20, [x8],  #16         // c4
        uxtl            v27.4s, v23.4h
        uxtl2           v28.4s, v23.8h
        mla             v16.4s, v27.4s, v24.s[3]
        mla             v17.4s, v28.4s, v24.s[3]

        ldr             q23, [x9],  #16         // c5
        uxtl            v21.4s, v20.4h
        uxtl2           v22.4s, v20.8h
        mla             v16.4s, v21.4s, v25.s[0]
        mla             v17.4s, v22.4s, v25.s[0]

        ldr             q20, [x10], #16         // c6
        uxtl            v27.4s, v23.4h
        uxtl2           v28.4s, v23.8h
        mla             v16.4s, v27.4s, v25.s[1]
        mla             v17.4s, v28.4s, v25.s[1]

        ldr             q23, [x11], #16         // c7
        uxtl            v21.4s, v20.4h
        uxtl2           v22.4s, v20.8h
        mla             v16.4s, v21.4s, v25.s[2]
        mla             v17.4s, v22.4s, v25.s[2]

        ldr             q20, [x12], #16         // c8
        uxtl            v27.4s, v23.4h
        uxtl2           v28.4s, v23.8h
        mla             v16.4s, v27.4s, v25.s[3]
        mla             v17.4s, v28.4s, v25.s[3]

        uxtl            v21.4s, v20.4h
        uxtl2           v22.4s, v20.8h
        mla             v16.4s, v21.4s, v26.s[0]
        mla             v17.4s, v22.4s, v26.s[0]

        scvtf           v16.4s,  v16.4s
        scvtf           v17.4s,  v17.4s
        mov             v20.16b, v1.16b
        mov             v21.16b, v1.16b
        fmla            v20.4s,  v16.4s, v0.s[0]
        fmla            v21.4s,  v17.4s, v0.s[0]
        fadd            v20.4s,  v20.4s, v4.4s
        fadd            v21.4s,  v21.4s, v4.4s
        fcvtzu          v20.4s,  v20.4s
        fcvtzu          v21.4s,  v21.4s
        uqxtn           v20.4h,  v20.4s
        uqxtn2          v20.8h,  v21.4s
        umin            v20.8h,  v20.8h, v5.8h
        str             q20, [x0], #16

        sub             w1, w1, #8
        cmp             w1, #8
        b.ge            1b

        // 4-pixel tail
2:
        cmp             w1, #4
        b.lt            3f

        ldr             d20, [x4],  #8
        ldr             d23, [x5],  #8
        uxtl            v21.4s, v20.4h
        mul             v16.4s, v21.4s, v24.s[0]
        ldr             d20, [x6],  #8
        uxtl            v27.4s, v23.4h
        mla             v16.4s, v27.4s, v24.s[1]
        ldr             d23, [x7],  #8
        uxtl            v21.4s, v20.4h
        mla             v16.4s, v21.4s, v24.s[2]
        ldr             d20, [x8],  #8
        uxtl            v27.4s, v23.4h
        mla             v16.4s, v27.4s, v24.s[3]
        ldr             d23, [x9],  #8
        uxtl            v21.4s, v20.4h
        mla             v16.4s, v21.4s, v25.s[0]
        ldr             d20, [x10], #8
        uxtl            v27.4s, v23.4h
        mla             v16.4s, v27.4s, v25.s[1]
        ldr             d23, [x11], #8
        uxtl            v21.4s, v20.4h
        mla             v16.4s, v21.4s, v25.s[2]
        ldr             d20, [x12], #8
        uxtl            v27.4s, v23.4h
        mla             v16.4s, v27.4s, v25.s[3]
        uxtl            v21.4s, v20.4h
        mla             v16.4s, v21.4s, v26.s[0]

        scvtf           v16.4s,  v16.4s
        mov             v20.16b, v1.16b
        fmla            v20.4s,  v16.4s, v0.s[0]
        fadd            v20.4s,  v20.4s, v4.4s
        fcvtzu          v20.4s,  v20.4s
        uqxtn           v20.4h,  v20.4s
        umin            v20.4h,  v20.4h, v5.4h
        str             d20, [x0], #8
        sub             w1, w1, #4

        // Scalar tail (1..3 pixels)
3:
        cbz             w1, 99f
4:
        ldrh            w13, [x4],  #2
        ldr             w14, [x2,   #0]
        mul             w15, w13, w14
        ldrh            w13, [x5],  #2
        ldr             w14, [x2,   #4]
        madd            w15, w13, w14, w15
        ldrh            w13, [x6],  #2
        ldr             w14, [x2,   #8]
        madd            w15, w13, w14, w15
        ldrh            w13, [x7],  #2
        ldr             w14, [x2,   #12]
        madd            w15, w13, w14, w15
        ldrh            w13, [x8],  #2
        ldr             w14, [x2,   #16]
        madd            w15, w13, w14, w15
        ldrh            w13, [x9],  #2
        ldr             w14, [x2,   #20]
        madd            w15, w13, w14, w15
        ldrh            w13, [x10], #2
        ldr             w14, [x2,   #24]
        madd            w15, w13, w14, w15
        ldrh            w13, [x11], #2
        ldr             w14, [x2,   #28]
        madd            w15, w13, w14, w15
        ldrh            w13, [x12], #2
        ldr             w14, [x2,   #32]
        madd            w15, w13, w14, w15

        scvtf           s16, w15
        fmadd           s16, s16, s0, s1
        fadd            s16, s16, s4
        fcvtzu          w15, s16
        cmp             w15, w16
        csel            w15, w15, w16, lo
        strh            w15, [x0], #2
        subs            w1, w1, #1
        b.gt            4b

99:
        ret
endfunc

// ============================================================================
// 8-bit Sobel (shift_mid=1) and Prewitt (shift_mid=0) edge filters: 16 px/iter
//   d80 = c8 - c0,  d62 = c6 - c2,  d71 = c7 - c1,  d53 = c5 - c3
//   suma = (d80 + d62) + (d71 << shift_mid)
//   sumb = (d80 - d62) + (d53 << shift_mid)
//   dst[x] = av_clip_uint8(sqrtf(suma*suma + sumb*sumb) * scale + delta)
// ============================================================================
.macro FILTER_EDGE8 name, shift_mid
function ff_filter_\name\()_neon, export=1
        cmp             w1, #0
        b.le            99f

        ldp             x4,  x5,  [x3, #0]      // c0, c1
        ldp             x6,  x7,  [x3, #16]     // c2, c3
        ldr             x9,       [x3, #40]     // c5
        ldp             x10, x11, [x3, #48]     // c6, c7
        ldr             x12,      [x3, #64]     // c8

        dup             v1.4s, v1.s[0]          // delta

        cmp             w1, #16
        b.lt            2f

        // 16 pixels/iter
1:
        ldr             q16, [x4],  #16         // c0
        ldr             q17, [x12], #16         // c8
        ldr             q18, [x6],  #16         // c2
        ldr             q19, [x10], #16         // c6
        usubl           v20.8h, v17.8b,  v16.8b  // d80_lo
        usubl2          v21.8h, v17.16b, v16.16b // d80_hi
        usubl           v22.8h, v19.8b,  v18.8b  // d62_lo
        usubl2          v23.8h, v19.16b, v18.16b // d62_hi

        ldr             q16, [x5],  #16         // c1
        ldr             q17, [x11], #16         // c7
        ldr             q18, [x7],  #16         // c3
        ldr             q19, [x9],  #16         // c5
        add             v24.8h, v20.8h,  v22.8h  // d80 + d62 lo
        add             v25.8h, v21.8h,  v23.8h  // d80 + d62 hi
        sub             v20.8h, v20.8h,  v22.8h  // d80 - d62 lo
        sub             v21.8h, v21.8h,  v23.8h  // d80 - d62 hi

        usubl           v22.8h, v17.8b,  v16.8b  // d71_lo
        usubl2          v23.8h, v17.16b, v16.16b // d71_hi
        usubl           v26.8h, v19.8b,  v18.8b  // d53_lo
        usubl2          v27.8h, v19.16b, v18.16b // d53_hi

.if \shift_mid
        shl             v22.8h, v22.8h, #1
        shl             v23.8h, v23.8h, #1
        shl             v26.8h, v26.8h, #1
        shl             v27.8h, v27.8h, #1
.endif
        add             v24.8h, v24.8h, v22.8h  // suma_lo ([-1020, 1020])
        add             v25.8h, v25.8h, v23.8h  // suma_hi
        add             v20.8h, v20.8h, v26.8h  // sumb_lo ([-1020, 1020])
        add             v21.8h, v21.8h, v27.8h  // sumb_hi

        // Exact integer suma^2 + sumb^2 (<= 2,080,800 < 2^24)
        smull           v16.4s, v24.4h, v24.4h
        smull2          v17.4s, v24.8h, v24.8h
        smull           v18.4s, v25.4h, v25.4h
        smull2          v19.4s, v25.8h, v25.8h
        smlal           v16.4s, v20.4h, v20.4h
        smlal2          v17.4s, v20.8h, v20.8h
        smlal           v18.4s, v21.4h, v21.4h
        smlal2          v19.4s, v21.8h, v21.8h

        ucvtf           v16.4s, v16.4s
        ucvtf           v17.4s, v17.4s
        ucvtf           v18.4s, v18.4s
        ucvtf           v19.4s, v19.4s
        fsqrt           v16.4s, v16.4s
        fsqrt           v17.4s, v17.4s
        fsqrt           v18.4s, v18.4s
        fsqrt           v19.4s, v19.4s

        mov             v28.16b, v1.16b
        mov             v29.16b, v1.16b
        mov             v30.16b, v1.16b
        mov             v31.16b, v1.16b
        fmla            v28.4s,  v16.4s, v0.s[0]
        fmla            v29.4s,  v17.4s, v0.s[0]
        fmla            v30.4s,  v18.4s, v0.s[0]
        fmla            v31.4s,  v19.4s, v0.s[0]

        fcvtzu          v28.4s,  v28.4s
        fcvtzu          v29.4s,  v29.4s
        fcvtzu          v30.4s,  v30.4s
        fcvtzu          v31.4s,  v31.4s
        uqxtn           v28.4h,  v28.4s
        uqxtn2          v28.8h,  v29.4s
        uqxtn           v30.4h,  v30.4s
        uqxtn2          v30.8h,  v31.4s
        uqxtn           v28.8b,  v28.8h
        uqxtn2          v28.16b, v30.8h
        str             q28, [x0], #16

        sub             w1, w1, #16
        cmp             w1, #16
        b.ge            1b

        // 8-pixel tail
2:
        cmp             w1, #8
        b.lt            3f

        ldr             d16, [x4],  #8
        ldr             d17, [x12], #8
        ldr             d18, [x6],  #8
        ldr             d19, [x10], #8
        usubl           v20.8h, v17.8b, v16.8b
        usubl           v22.8h, v19.8b, v18.8b
        ldr             d16, [x5],  #8
        ldr             d17, [x11], #8
        ldr             d18, [x7],  #8
        ldr             d19, [x9],  #8
        add             v24.8h, v20.8h, v22.8h
        sub             v20.8h, v20.8h, v22.8h
        usubl           v22.8h, v17.8b, v16.8b
        usubl           v26.8h, v19.8b, v18.8b
.if \shift_mid
        shl             v22.8h, v22.8h, #1
        shl             v26.8h, v26.8h, #1
.endif
        add             v24.8h, v24.8h, v22.8h
        add             v20.8h, v20.8h, v26.8h

        smull           v16.4s, v24.4h, v24.4h
        smull2          v17.4s, v24.8h, v24.8h
        smlal           v16.4s, v20.4h, v20.4h
        smlal2          v17.4s, v20.8h, v20.8h
        ucvtf           v16.4s, v16.4s
        ucvtf           v17.4s, v17.4s
        fsqrt           v16.4s, v16.4s
        fsqrt           v17.4s, v17.4s
        mov             v28.16b, v1.16b
        mov             v29.16b, v1.16b
        fmla            v28.4s,  v16.4s, v0.s[0]
        fmla            v29.4s,  v17.4s, v0.s[0]
        fcvtzu          v28.4s,  v28.4s
        fcvtzu          v29.4s,  v29.4s
        uqxtn           v28.4h,  v28.4s
        uqxtn2          v28.8h,  v29.4s
        uqxtn           v28.8b,  v28.8h
        str             d28, [x0], #8
        sub             w1, w1, #8

        // 4-pixel tail
3:
        cmp             w1, #4
        b.lt            4f

        ldr             s16, [x4],  #4
        ldr             s17, [x12], #4
        ldr             s18, [x6],  #4
        ldr             s19, [x10], #4
        usubl           v20.8h, v17.8b, v16.8b
        usubl           v22.8h, v19.8b, v18.8b
        ldr             s16, [x5],  #4
        ldr             s17, [x11], #4
        ldr             s18, [x7],  #4
        ldr             s19, [x9],  #4
        add             v24.8h, v20.8h, v22.8h
        sub             v20.8h, v20.8h, v22.8h
        usubl           v22.8h, v17.8b, v16.8b
        usubl           v26.8h, v19.8b, v18.8b
.if \shift_mid
        shl             v22.8h, v22.8h, #1
        shl             v26.8h, v26.8h, #1
.endif
        add             v24.8h, v24.8h, v22.8h
        add             v20.8h, v20.8h, v26.8h

        smull           v16.4s, v24.4h, v24.4h
        smlal           v16.4s, v20.4h, v20.4h
        ucvtf           v16.4s, v16.4s
        fsqrt           v16.4s, v16.4s
        mov             v28.16b, v1.16b
        fmla            v28.4s,  v16.4s, v0.s[0]
        fcvtzu          v28.4s,  v28.4s
        uqxtn           v28.4h,  v28.4s
        uqxtn           v28.8b,  v28.8h
        str             s28, [x0], #4
        sub             w1, w1, #4

        // Scalar tail (1..3 pixels)
4:
        cbz             w1, 99f
        mov             w17, #255
5:
        ldrb            w13, [x4],  #1          // c0
        ldrb            w14, [x12], #1          // c8
        sub             w13, w14, w13           // d80
        ldrb            w14, [x6],  #1          // c2
        ldrb            w15, [x10], #1          // c6
        sub             w14, w15, w14           // d62
        add             w15, w13, w14           // d80 + d62
        sub             w13, w13, w14           // d80 - d62
        ldrb            w14, [x5],  #1          // c1
        ldrb            w16, [x11], #1          // c7
        sub             w14, w16, w14           // d71
.if \shift_mid
        add             w15, w15, w14, lsl #1   // suma
.else
        add             w15, w15, w14           // suma
.endif
        ldrb            w14, [x7],  #1          // c3
        ldrb            w16, [x9],  #1          // c5
        sub             w14, w16, w14           // d53
.if \shift_mid
        add             w13, w13, w14, lsl #1   // sumb
.else
        add             w13, w13, w14           // sumb
.endif
        mul             w15, w15, w15
        madd            w15, w13, w13, w15
        ucvtf           s16, w15
        fsqrt           s16, s16
        fmadd           s16, s16, s0, s1
        fcvtzu          w15, s16
        cmp             w15, w17
        csel            w15, w15, w17, lo
        strb            w15, [x0], #1
        subs            w1, w1, #1
        b.gt            5b

99:
        ret
endfunc
.endm

FILTER_EDGE8 sobel,   1
FILTER_EDGE8 prewitt, 0

// ============================================================================
// void ff_filter_roberts_neon(uint8_t *dst, int width,
//                             float scale, float delta, const int *const matrix,
//                             const uint8_t *c[], int peak, int radius,
//                             int dstride, int stride, int size)
//   suma = c0 - c1,  sumb = c4 - c3
// ============================================================================
function ff_filter_roberts_neon, export=1
        cmp             w1, #0
        b.le            99f

        ldp             x4, x5, [x3, #0]        // c0, c1
        ldp             x7, x8, [x3, #24]       // c3, c4
        dup             v1.4s, v1.s[0]          // delta

        cmp             w1, #16
        b.lt            2f

1:
        ldr             q16, [x4], #16          // c0
        ldr             q17, [x5], #16          // c1
        ldr             q18, [x7], #16          // c3
        ldr             q19, [x8], #16          // c4
        usubl           v24.8h, v16.8b,  v17.8b  // suma_lo = c0 - c1
        usubl2          v25.8h, v16.16b, v17.16b // suma_hi
        usubl           v20.8h, v19.8b,  v18.8b  // sumb_lo = c4 - c3
        usubl2          v21.8h, v19.16b, v18.16b // sumb_hi

        smull           v16.4s, v24.4h, v24.4h
        smull2          v17.4s, v24.8h, v24.8h
        smull           v18.4s, v25.4h, v25.4h
        smull2          v19.4s, v25.8h, v25.8h
        smlal           v16.4s, v20.4h, v20.4h
        smlal2          v17.4s, v20.8h, v20.8h
        smlal           v18.4s, v21.4h, v21.4h
        smlal2          v19.4s, v21.8h, v21.8h

        ucvtf           v16.4s, v16.4s
        ucvtf           v17.4s, v17.4s
        ucvtf           v18.4s, v18.4s
        ucvtf           v19.4s, v19.4s
        fsqrt           v16.4s, v16.4s
        fsqrt           v17.4s, v17.4s
        fsqrt           v18.4s, v18.4s
        fsqrt           v19.4s, v19.4s

        mov             v28.16b, v1.16b
        mov             v29.16b, v1.16b
        mov             v30.16b, v1.16b
        mov             v31.16b, v1.16b
        fmla            v28.4s,  v16.4s, v0.s[0]
        fmla            v29.4s,  v17.4s, v0.s[0]
        fmla            v30.4s,  v18.4s, v0.s[0]
        fmla            v31.4s,  v19.4s, v0.s[0]
        fcvtzu          v28.4s,  v28.4s
        fcvtzu          v29.4s,  v29.4s
        fcvtzu          v30.4s,  v30.4s
        fcvtzu          v31.4s,  v31.4s
        uqxtn           v28.4h,  v28.4s
        uqxtn2          v28.8h,  v29.4s
        uqxtn           v30.4h,  v30.4s
        uqxtn2          v30.8h,  v31.4s
        uqxtn           v28.8b,  v28.8h
        uqxtn2          v28.16b, v30.8h
        str             q28, [x0], #16

        sub             w1, w1, #16
        cmp             w1, #16
        b.ge            1b

2:
        cmp             w1, #8
        b.lt            3f

        ldr             d16, [x4], #8
        ldr             d17, [x5], #8
        ldr             d18, [x7], #8
        ldr             d19, [x8], #8
        usubl           v24.8h, v16.8b, v17.8b
        usubl           v20.8h, v19.8b, v18.8b
        smull           v16.4s, v24.4h, v24.4h
        smull2          v17.4s, v24.8h, v24.8h
        smlal           v16.4s, v20.4h, v20.4h
        smlal2          v17.4s, v20.8h, v20.8h
        ucvtf           v16.4s, v16.4s
        ucvtf           v17.4s, v17.4s
        fsqrt           v16.4s, v16.4s
        fsqrt           v17.4s, v17.4s
        mov             v28.16b, v1.16b
        mov             v29.16b, v1.16b
        fmla            v28.4s,  v16.4s, v0.s[0]
        fmla            v29.4s,  v17.4s, v0.s[0]
        fcvtzu          v28.4s,  v28.4s
        fcvtzu          v29.4s,  v29.4s
        uqxtn           v28.4h,  v28.4s
        uqxtn2          v28.8h,  v29.4s
        uqxtn           v28.8b,  v28.8h
        str             d28, [x0], #8
        sub             w1, w1, #8

3:
        cmp             w1, #4
        b.lt            4f

        ldr             s16, [x4], #4
        ldr             s17, [x5], #4
        ldr             s18, [x7], #4
        ldr             s19, [x8], #4
        usubl           v24.8h, v16.8b, v17.8b
        usubl           v20.8h, v19.8b, v18.8b
        smull           v16.4s, v24.4h, v24.4h
        smlal           v16.4s, v20.4h, v20.4h
        ucvtf           v16.4s, v16.4s
        fsqrt           v16.4s, v16.4s
        mov             v28.16b, v1.16b
        fmla            v28.4s,  v16.4s, v0.s[0]
        fcvtzu          v28.4s,  v28.4s
        uqxtn           v28.4h,  v28.4s
        uqxtn           v28.8b,  v28.8h
        str             s28, [x0], #4
        sub             w1, w1, #4

4:
        cbz             w1, 99f
        mov             w17, #255
5:
        ldrb            w13, [x4], #1
        ldrb            w14, [x5], #1
        sub             w13, w13, w14           // suma = c0 - c1
        ldrb            w14, [x7], #1
        ldrb            w15, [x8], #1
        sub             w14, w15, w14           // sumb = c4 - c3
        mul             w15, w13, w13
        madd            w15, w14, w14, w15
        ucvtf           s16, w15
        fsqrt           s16, s16
        fmadd           s16, s16, s0, s1
        fcvtzu          w15, s16
        cmp             w15, w17
        csel            w15, w15, w17, lo
        strb            w15, [x0], #1
        subs            w1, w1, #1
        b.gt            5b

99:
        ret
endfunc

// ============================================================================
// void ff_filter_scharr_neon(uint8_t *dst, int width,
//                            float scale, float delta, const int *const matrix,
//                            const uint8_t *c[], int peak, int radius,
//                            int dstride, int stride, int size)
//   suma = (47*(d80 + d62) + 162*d71) / 256.f
//   sumb = (47*(d80 - d62) + 162*d53) / 256.f
// ============================================================================
function ff_filter_scharr_neon, export=1
        cmp             w1, #0
        b.le            99f

        ldp             x4,  x5,  [x3, #0]      // c0, c1
        ldp             x6,  x7,  [x3, #16]     // c2, c3
        ldr             x9,       [x3, #40]     // c5
        ldp             x10, x11, [x3, #48]     // c6, c7
        ldr             x12,      [x3, #64]     // c8

        dup             v1.4s, v1.s[0]          // delta
        mov             w13, #47
        dup             v2.4h, w13              // v2.h[0] = 47 (v2 in v0..v7!)
        mov             w13, #162
        ins             v2.h[1], w13            // v2.h[1] = 162

        cmp             w1, #16
        b.lt            2f

        // 16 pixels/iter
1:
        ldr             q16, [x4],  #16         // c0
        ldr             q17, [x12], #16         // c8
        ldr             q18, [x6],  #16         // c2
        ldr             q19, [x10], #16         // c6
        usubl           v20.8h, v17.8b,  v16.8b  // d80_lo
        usubl2          v21.8h, v17.16b, v16.16b // d80_hi
        usubl           v22.8h, v19.8b,  v18.8b  // d62_lo
        usubl2          v23.8h, v19.16b, v18.16b // d62_hi

        ldr             q16, [x5],  #16         // c1
        ldr             q17, [x11], #16         // c7
        ldr             q18, [x7],  #16         // c3
        ldr             q19, [x9],  #16         // c5
        add             v24.8h, v20.8h,  v22.8h  // outer_a_lo = d80 + d62
        add             v25.8h, v21.8h,  v23.8h  // outer_a_hi
        sub             v20.8h, v20.8h,  v22.8h  // outer_b_lo = d80 - d62
        sub             v21.8h, v21.8h,  v23.8h  // outer_b_hi

        usubl           v22.8h, v17.8b,  v16.8b  // d71_lo
        usubl2          v23.8h, v17.16b, v16.16b // d71_hi
        usubl           v26.8h, v19.8b,  v18.8b  // d53_lo
        usubl2          v27.8h, v19.16b, v18.16b // d53_hi

        // suma_i32 -> v16..v19
        smull           v16.4s, v24.4h, v2.h[0]
        smull2          v17.4s, v24.8h, v2.h[0]
        smull           v18.4s, v25.4h, v2.h[0]
        smull2          v19.4s, v25.8h, v2.h[0]
        smlal           v16.4s, v22.4h, v2.h[1]
        smlal2          v17.4s, v22.8h, v2.h[1]
        smlal           v18.4s, v23.4h, v2.h[1]
        smlal2          v19.4s, v23.8h, v2.h[1]

        // sumb_i32 -> v28..v31
        smull           v28.4s, v20.4h, v2.h[0]
        smull2          v29.4s, v20.8h, v2.h[0]
        smull           v30.4s, v21.4h, v2.h[0]
        smull2          v31.4s, v21.8h, v2.h[0]
        smlal           v28.4s, v26.4h, v2.h[1]
        smlal2          v29.4s, v26.8h, v2.h[1]
        smlal           v30.4s, v27.4h, v2.h[1]
        smlal2          v31.4s, v27.8h, v2.h[1]

        // Fixed-point int32 / 256.0f -> float32 (exact power-of-2 scale!)
        scvtf           v16.4s, v16.4s, #8
        scvtf           v17.4s, v17.4s, #8
        scvtf           v18.4s, v18.4s, #8
        scvtf           v19.4s, v19.4s, #8
        scvtf           v28.4s, v28.4s, #8
        scvtf           v29.4s, v29.4s, #8
        scvtf           v30.4s, v30.4s, #8
        scvtf           v31.4s, v31.4s, #8

        fmul            v16.4s, v16.4s, v16.4s
        fmul            v17.4s, v17.4s, v17.4s
        fmul            v18.4s, v18.4s, v18.4s
        fmul            v19.4s, v19.4s, v19.4s
        fmla            v16.4s, v28.4s, v28.4s
        fmla            v17.4s, v29.4s, v29.4s
        fmla            v18.4s, v30.4s, v30.4s
        fmla            v19.4s, v31.4s, v31.4s

        fsqrt           v16.4s, v16.4s
        fsqrt           v17.4s, v17.4s
        fsqrt           v18.4s, v18.4s
        fsqrt           v19.4s, v19.4s

        mov             v28.16b, v1.16b
        mov             v29.16b, v1.16b
        mov             v30.16b, v1.16b
        mov             v31.16b, v1.16b
        fmla            v28.4s,  v16.4s, v0.s[0]
        fmla            v29.4s,  v17.4s, v0.s[0]
        fmla            v30.4s,  v18.4s, v0.s[0]
        fmla            v31.4s,  v19.4s, v0.s[0]

        fcvtzu          v28.4s,  v28.4s
        fcvtzu          v29.4s,  v29.4s
        fcvtzu          v30.4s,  v30.4s
        fcvtzu          v31.4s,  v31.4s
        uqxtn           v28.4h,  v28.4s
        uqxtn2          v28.8h,  v29.4s
        uqxtn           v30.4h,  v30.4s
        uqxtn2          v30.8h,  v31.4s
        uqxtn           v28.8b,  v28.8h
        uqxtn2          v28.16b, v30.8h
        str             q28, [x0], #16

        sub             w1, w1, #16
        cmp             w1, #16
        b.ge            1b

        // 8-pixel tail
2:
        cmp             w1, #8
        b.lt            3f

        ldr             d16, [x4],  #8
        ldr             d17, [x12], #8
        ldr             d18, [x6],  #8
        ldr             d19, [x10], #8
        usubl           v20.8h, v17.8b, v16.8b
        usubl           v22.8h, v19.8b, v18.8b
        ldr             d16, [x5],  #8
        ldr             d17, [x11], #8
        ldr             d18, [x7],  #8
        ldr             d19, [x9],  #8
        add             v24.8h, v20.8h, v22.8h
        sub             v20.8h, v20.8h, v22.8h
        usubl           v22.8h, v17.8b, v16.8b
        usubl           v26.8h, v19.8b, v18.8b

        smull           v16.4s, v24.4h, v2.h[0]
        smull2          v17.4s, v24.8h, v2.h[0]
        smlal           v16.4s, v22.4h, v2.h[1]
        smlal2          v17.4s, v22.8h, v2.h[1]
        smull           v28.4s, v20.4h, v2.h[0]
        smull2          v29.4s, v20.8h, v2.h[0]
        smlal           v28.4s, v26.4h, v2.h[1]
        smlal2          v29.4s, v26.8h, v2.h[1]

        scvtf           v16.4s, v16.4s, #8
        scvtf           v17.4s, v17.4s, #8
        scvtf           v28.4s, v28.4s, #8
        scvtf           v29.4s, v29.4s, #8
        fmul            v16.4s, v16.4s, v16.4s
        fmul            v17.4s, v17.4s, v17.4s
        fmla            v16.4s, v28.4s, v28.4s
        fmla            v17.4s, v29.4s, v29.4s
        fsqrt           v16.4s, v16.4s
        fsqrt           v17.4s, v17.4s
        mov             v28.16b, v1.16b
        mov             v29.16b, v1.16b
        fmla            v28.4s,  v16.4s, v0.s[0]
        fmla            v29.4s,  v17.4s, v0.s[0]
        fcvtzu          v28.4s,  v28.4s
        fcvtzu          v29.4s,  v29.4s
        uqxtn           v28.4h,  v28.4s
        uqxtn2          v28.8h,  v29.4s
        uqxtn           v28.8b,  v28.8h
        str             d28, [x0], #8
        sub             w1, w1, #8

        // 4-pixel tail
3:
        cmp             w1, #4
        b.lt            4f

        ldr             s16, [x4],  #4
        ldr             s17, [x12], #4
        ldr             s18, [x6],  #4
        ldr             s19, [x10], #4
        usubl           v20.8h, v17.8b, v16.8b
        usubl           v22.8h, v19.8b, v18.8b
        ldr             s16, [x5],  #4
        ldr             s17, [x11], #4
        ldr             s18, [x7],  #4
        ldr             s19, [x9],  #4
        add             v24.8h, v20.8h, v22.8h
        sub             v20.8h, v20.8h, v22.8h
        usubl           v22.8h, v17.8b, v16.8b
        usubl           v26.8h, v19.8b, v18.8b

        smull           v16.4s, v24.4h, v2.h[0]
        smlal           v16.4s, v22.4h, v2.h[1]
        smull           v28.4s, v20.4h, v2.h[0]
        smlal           v28.4s, v26.4h, v2.h[1]
        scvtf           v16.4s, v16.4s, #8
        scvtf           v28.4s, v28.4s, #8
        fmul            v16.4s, v16.4s, v16.4s
        fmla            v16.4s, v28.4s, v28.4s
        fsqrt           v16.4s, v16.4s
        mov             v28.16b, v1.16b
        fmla            v28.4s,  v16.4s, v0.s[0]
        fcvtzu          v28.4s,  v28.4s
        uqxtn           v28.4h,  v28.4s
        uqxtn           v28.8b,  v28.8h
        str             s28, [x0], #4
        sub             w1, w1, #4

        // Scalar tail (1..3 pixels)
4:
        cbz             w1, 99f
        mov             w2,  #47
        mov             w8,  #162
        mov             w17, #255
5:
        ldrb            w13, [x4],  #1          // c0
        ldrb            w14, [x12], #1          // c8
        sub             w13, w14, w13           // d80
        ldrb            w14, [x6],  #1          // c2
        ldrb            w15, [x10], #1          // c6
        sub             w14, w15, w14           // d62
        add             w15, w13, w14           // d80 + d62
        sub             w13, w13, w14           // d80 - d62
        mul             w15, w15, w2
        mul             w13, w13, w2
        ldrb            w14, [x5],  #1          // c1
        ldrb            w16, [x11], #1          // c7
        sub             w14, w16, w14           // d71
        madd            w15, w14, w8, w15       // suma_i32
        ldrb            w14, [x7],  #1          // c3
        ldrb            w16, [x9],  #1          // c5
        sub             w14, w16, w14           // d53
        madd            w13, w14, w8, w13       // sumb_i32

        scvtf           s16, w15, #8
        scvtf           s17, w13, #8
        fmul            s16, s16, s16
        fmadd           s16, s17, s17, s16
        fsqrt           s16, s16
        fmadd           s16, s16, s0, s1
        fcvtzu          w15, s16
        cmp             w15, w17
        csel            w15, w15, w17, lo
        strb            w15, [x0], #1
        subs            w1, w1, #1
        b.gt            5b

99:
        ret
endfunc

// ============================================================================
// 9..16-bit HDR Sobel (shift_mid=1) and Prewitt (shift_mid=0): 8 px/iter
// ============================================================================
.macro FILTER_EDGE16 name, shift_mid
function ff_filter16_\name\()_neon, export=1
        cmp             w1, #0
        b.le            99f

        dup             v5.8h, w4               // peak (uint16x8)
        mov             w2, w4                  // peak (scalar tail)

        ldp             x4,  x5,  [x3, #0]      // c0, c1
        ldp             x6,  x7,  [x3, #16]     // c2, c3
        ldr             x9,       [x3, #40]     // c5
        ldp             x10, x11, [x3, #48]     // c6, c7
        ldr             x12,      [x3, #64]     // c8

        dup             v1.4s, v1.s[0]          // delta

        cmp             w1, #8
        b.lt            2f

        // 8 uint16 pixels/iter (16 bytes)
1:
        ldr             q16, [x4],  #16         // c0
        ldr             q17, [x12], #16         // c8
        ldr             q18, [x6],  #16         // c2
        ldr             q19, [x10], #16         // c6
        usubl           v20.4s, v17.4h, v16.4h  // d80_lo
        usubl2          v21.4s, v17.8h, v16.8h  // d80_hi
        usubl           v22.4s, v19.4h, v18.4h  // d62_lo
        usubl2          v23.4s, v19.8h, v18.8h  // d62_hi

        ldr             q16, [x5],  #16         // c1
        ldr             q17, [x11], #16         // c7
        ldr             q18, [x7],  #16         // c3
        ldr             q19, [x9],  #16         // c5
        add             v24.4s, v20.4s, v22.4s  // d80 + d62 lo
        add             v25.4s, v21.4s, v23.4s  // d80 + d62 hi
        sub             v20.4s, v20.4s, v22.4s  // d80 - d62 lo
        sub             v21.4s, v21.4s, v23.4s  // d80 - d62 hi

        usubl           v22.4s, v17.4h, v16.4h  // d71_lo
        usubl2          v23.4s, v17.8h, v16.8h  // d71_hi
        usubl           v26.4s, v19.4h, v18.4h  // d53_lo
        usubl2          v27.4s, v19.8h, v18.8h  // d53_hi

.if \shift_mid
        shl             v22.4s, v22.4s, #1
        shl             v23.4s, v23.4s, #1
        shl             v26.4s, v26.4s, #1
        shl             v27.4s, v27.4s, #1
.endif
        add             v24.4s, v24.4s, v22.4s  // suma_lo
        add             v25.4s, v25.4s, v23.4s  // suma_hi
        add             v20.4s, v20.4s, v26.4s  // sumb_lo
        add             v21.4s, v21.4s, v27.4s  // sumb_hi

        scvtf           v24.4s, v24.4s
        scvtf           v25.4s, v25.4s
        scvtf           v20.4s, v20.4s
        scvtf           v21.4s, v21.4s
        fmul            v24.4s, v24.4s, v24.4s
        fmul            v25.4s, v25.4s, v25.4s
        fmla            v24.4s, v20.4s, v20.4s
        fmla            v25.4s, v21.4s, v21.4s
        fsqrt           v24.4s, v24.4s
        fsqrt           v25.4s, v25.4s

        mov             v28.16b, v1.16b
        mov             v29.16b, v1.16b
        fmla            v28.4s,  v24.4s, v0.s[0]
        fmla            v29.4s,  v25.4s, v0.s[0]
        fcvtzu          v28.4s,  v28.4s
        fcvtzu          v29.4s,  v29.4s
        uqxtn           v28.4h,  v28.4s
        uqxtn2          v28.8h,  v29.4s
        umin            v28.8h,  v28.8h, v5.8h
        str             q28, [x0], #16

        sub             w1, w1, #8
        cmp             w1, #8
        b.ge            1b

        // 4-pixel tail
2:
        cmp             w1, #4
        b.lt            3f

        ldr             d16, [x4],  #8
        ldr             d17, [x12], #8
        ldr             d18, [x6],  #8
        ldr             d19, [x10], #8
        usubl           v20.4s, v17.4h, v16.4h
        usubl           v22.4s, v19.4h, v18.4h
        ldr             d16, [x5],  #8
        ldr             d17, [x11], #8
        ldr             d18, [x7],  #8
        ldr             d19, [x9],  #8
        add             v24.4s, v20.4s, v22.4s
        sub             v20.4s, v20.4s, v22.4s
        usubl           v22.4s, v17.4h, v16.4h
        usubl           v26.4s, v19.4h, v18.4h
.if \shift_mid
        shl             v22.4s, v22.4s, #1
        shl             v26.4s, v26.4s, #1
.endif
        add             v24.4s, v24.4s, v22.4s
        add             v20.4s, v20.4s, v26.4s

        scvtf           v24.4s, v24.4s
        scvtf           v20.4s, v20.4s
        fmul            v24.4s, v24.4s, v24.4s
        fmla            v24.4s, v20.4s, v20.4s
        fsqrt           v24.4s, v24.4s
        mov             v28.16b, v1.16b
        fmla            v28.4s,  v24.4s, v0.s[0]
        fcvtzu          v28.4s,  v28.4s
        uqxtn           v28.4h,  v28.4s
        umin            v28.4h,  v28.4h, v5.4h
        str             d28, [x0], #8
        sub             w1, w1, #4

        // Scalar tail (1..3 pixels)
3:
        cbz             w1, 99f
4:
        ldrh            w13, [x4],  #2          // c0
        ldrh            w14, [x12], #2          // c8
        sub             w13, w14, w13           // d80
        ldrh            w14, [x6],  #2          // c2
        ldrh            w15, [x10], #2          // c6
        sub             w14, w15, w14           // d62
        add             w15, w13, w14           // d80 + d62
        sub             w13, w13, w14           // d80 - d62
        ldrh            w14, [x5],  #2          // c1
        ldrh            w16, [x11], #2          // c7
        sub             w14, w16, w14           // d71
.if \shift_mid
        add             w15, w15, w14, lsl #1   // suma
.else
        add             w15, w15, w14           // suma
.endif
        ldrh            w14, [x7],  #2          // c3
        ldrh            w16, [x9],  #2          // c5
        sub             w14, w16, w14           // d53
.if \shift_mid
        add             w13, w13, w14, lsl #1   // sumb
.else
        add             w13, w13, w14           // sumb
.endif
        scvtf           s16, w15
        scvtf           s17, w13
        fmul            s16, s16, s16
        fmadd           s16, s17, s17, s16
        fsqrt           s16, s16
        fmadd           s16, s16, s0, s1
        fcvtzu          w15, s16
        cmp             w15, w2
        csel            w15, w15, w2, lo
        strh            w15, [x0], #2
        subs            w1, w1, #1
        b.gt            4b

99:
        ret
endfunc
.endm

FILTER_EDGE16 sobel,   1
FILTER_EDGE16 prewitt, 0
