/*
 * AArch64 NEON optimizations for gradfun filter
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

// void ff_gradfun_filter_line_neon(uint8_t *dst, const uint8_t *src,
//                                  const uint16_t *dc, int width, int thresh,
//                                  const uint16_t *dithers)
// 16 pixels/iter (2x8) with exact 32-bit signed product (m*m*delta)>>14 (zero overflow
// across the full strength [0.51, 64] / thresh [512, 65535] range).
// x0=dst, x1=src, x2=dc, w3=width, w4=thresh, x5=dithers
function ff_gradfun_filter_line_neon, export=1
        cmp             w3, #0
        b.le            99f

        movi            v29.8h, #127
        dup             v30.8h, w4              // thresh
        ldr             q31, [x5]               // dithers[0..7]

        subs            w3, w3, #16
        b.lt            2f
        .p2align 4
1:
        ldr             q0, [x1], #16           // src[0..15]
        ldr             q1, [x2], #16           // dc[0..7]
        ushll           v2.8h,  v0.8b,  #7      // pix0 = src[0..7] << 7
        ushll2          v3.8h,  v0.16b, #7      // pix1 = src[8..15] << 7
        zip1            v4.8h,  v1.8h,  v1.8h   // dc0 dup
        zip2            v5.8h,  v1.8h,  v1.8h   // dc1 dup
        sub             v6.8h,  v4.8h,  v2.8h   // delta0 = dc0 - pix0
        sub             v7.8h,  v5.8h,  v3.8h   // delta1 = dc1 - pix1
        uabd            v16.8h, v4.8h,  v2.8h   // abs(delta0)
        uabd            v17.8h, v5.8h,  v3.8h   // abs(delta1)

        umull           v18.4s, v16.4h, v30.4h  // abs(delta0_lo) * thresh
        umull2          v19.4s, v16.8h, v30.8h  // abs(delta0_hi) * thresh
        umull           v20.4s, v17.4h, v30.4h  // abs(delta1_lo) * thresh
        umull2          v21.4s, v17.8h, v30.8h  // abs(delta1_hi) * thresh
        shrn            v18.4h, v18.4s, #16     // m0 = (abs(delta0) * thresh) >> 16
        shrn2           v18.8h, v19.4s, #16
        shrn            v20.4h, v20.4s, #16     // m1 = (abs(delta1) * thresh) >> 16
        shrn2           v20.8h, v21.4s, #16

        uqsub           v18.8h, v29.8h, v18.8h  // m0' = max(0, 127 - m0)
        uqsub           v20.8h, v29.8h, v20.8h  // m1' = max(0, 127 - m1)
        mul             v18.8h, v18.8h, v18.8h  // m0'^2
        mul             v20.8h, v20.8h, v20.8h  // m1'^2

        smull           v22.4s, v6.4h,  v18.4h  // delta0_lo * m0'^2
        smull2          v23.4s, v6.8h,  v18.8h  // delta0_hi * m0'^2
        smull           v24.4s, v7.4h,  v20.4h  // delta1_lo * m1'^2
        smull2          v25.4s, v7.8h,  v20.8h  // delta1_hi * m1'^2
        add             v2.8h,  v2.8h,  v31.8h  // pix0 + dithers
        add             v3.8h,  v3.8h,  v31.8h  // pix1 + dithers
        shrn            v22.4h, v22.4s, #14     // (delta0 * m0'^2) >> 14
        shrn2           v22.8h, v23.4s, #14
        shrn            v24.4h, v24.4s, #14     // (delta1 * m1'^2) >> 14
        shrn2           v24.8h, v25.4s, #14

        sqadd           v2.8h,  v2.8h,  v22.8h  // pix0 + dithers + m0_final
        sqadd           v3.8h,  v3.8h,  v24.8h  // pix1 + dithers + m1_final
        sqshrun         v26.8b,  v2.8h, #7      // av_clip_uint8(>> 7) lo
        sqshrun2        v26.16b, v3.8h, #7      // av_clip_uint8(>> 7) hi
        str             q26, [x0], #16
        subs            w3, w3, #16
        b.ge            1b
2:
        adds            w3, w3, #16
        cbz             w3, 99f

        cmp             w3, #8
        b.lt            3f
        ldr             d0, [x1], #8            // src[0..7]
        ldr             d1, [x2], #8            // dc[0..3]
        ushll           v2.8h,  v0.8b,  #7
        zip1            v4.8h,  v1.8h,  v1.8h
        sub             v6.8h,  v4.8h,  v2.8h
        uabd            v16.8h, v4.8h,  v2.8h
        umull           v18.4s, v16.4h, v30.4h
        umull2          v19.4s, v16.8h, v30.8h
        shrn            v18.4h, v18.4s, #16
        shrn2           v18.8h, v19.4s, #16
        uqsub           v18.8h, v29.8h, v18.8h
        mul             v18.8h, v18.8h, v18.8h
        smull           v22.4s, v6.4h,  v18.4h
        smull2          v23.4s, v6.8h,  v18.8h
        add             v2.8h,  v2.8h,  v31.8h
        shrn            v22.4h, v22.4s, #14
        shrn2           v22.8h, v23.4s, #14
        sqadd           v2.8h,  v2.8h,  v22.8h
        sqshrun         v26.8b, v2.8h,  #7
        str             d26, [x0], #8
        sub             w3, w3, #8
3:
        cbz             w3, 99f
        mov             w6,  #0
        mov             w13, #127
        mov             w14, #255
4:
        ldrb            w7,  [x1], #1
        lsr             w8,  w6, #1
        ldrh            w9,  [x2, w8, uxtw #1]
        ldrh            w10, [x5, w6, uxtw #1]
        lsl             w7,  w7, #7
        sub             w9,  w9, w7
        cmp             w9,  #0
        cneg            w11, w9, lt
        mul             w11, w11, w4
        lsr             w11, w11, #16
        subs            w11, w13, w11
        csel            w11, w11, wzr, gt
        mul             w11, w11, w11
        mul             w11, w11, w9
        add             w7,  w7, w10
        add             w7,  w7, w11, asr #14
        asr             w7,  w7, #7
        cmp             w7,  #0
        csel            w7,  wzr, w7, lt
        cmp             w7,  w14
        csel            w7,  w14, w7, gt
        strb            w7,  [x0], #1
        add             w6,  w6, #1
        cmp             w6,  w3
        b.lt            4b
99:
        ret
endfunc

// void ff_gradfun_blur_line_neon(uint16_t *dc, uint16_t *buf,
//                                const uint16_t *buf1, const uint8_t *src,
//                                int src_linesize, int width)
// 16 outputs/iter (32 bytes dc/buf/buf1, 64 bytes src) using uaddlp + uadalp.
// x0=dc, x1=buf, x2=buf1, x3=src, w4=src_linesize, w5=width
function ff_gradfun_blur_line_neon, export=1
        cmp             w5, #0
        b.le            99f

        add             x6, x3, w4, sxtw        // src1 = src + src_linesize

        subs            w5, w5, #16
        b.lt            2f
        .p2align 4
1:
        ldp             q0, q1, [x3], #32       // src0[0..31]
        ldp             q2, q3, [x6], #32       // src1[0..31]
        ldp             q4, q5, [x2], #32       // buf1[0..15]
        ldp             q6, q7, [x1]            // old = buf[0..15]
        uaddlp          v16.8h, v0.16b          // src0[2x] + src0[2x+1]
        uaddlp          v17.8h, v1.16b
        uadalp          v16.8h, v2.16b          // + src1[2x] + src1[2x+1]
        uadalp          v17.8h, v3.16b
        add             v16.8h, v16.8h, v4.8h   // v = buf1 + sum2x2
        add             v17.8h, v17.8h, v5.8h
        sub             v18.8h, v16.8h, v6.8h   // dc = v - old
        sub             v19.8h, v17.8h, v7.8h
        stp             q16, q17, [x1], #32     // buf = v
        stp             q18, q19, [x0], #32     // dc = v - old
        subs            w5, w5, #16
        b.ge            1b
2:
        adds            w5, w5, #16
        cbz             w5, 99f

        cmp             w5, #8
        b.lt            3f
        ldr             q0, [x3], #16
        ldr             q2, [x6], #16
        ldr             q4, [x2], #16
        ldr             q6, [x1]
        uaddlp          v16.8h, v0.16b
        uadalp          v16.8h, v2.16b
        add             v16.8h, v16.8h, v4.8h
        sub             v18.8h, v16.8h, v6.8h
        str             q16, [x1], #16
        str             q18, [x0], #16
        sub             w5, w5, #8
3:
        cmp             w5, #4
        b.lt            4f
        ldr             d0, [x3], #8
        ldr             d2, [x6], #8
        ldr             d4, [x2], #8
        ldr             d6, [x1]
        uaddlp          v16.4h, v0.8b
        uadalp          v16.4h, v2.8b
        add             v16.4h, v16.4h, v4.4h
        sub             v18.4h, v16.4h, v6.4h
        str             d16, [x1], #8
        str             d18, [x0], #8
        sub             w5, w5, #4
4:
        cbz             w5, 99f
5:
        ldrb            w7,  [x3], #1
        ldrb            w8,  [x3], #1
        ldrb            w9,  [x6], #1
        ldrb            w10, [x6], #1
        ldrh            w11, [x2], #2
        add             w7,  w7, w8
        add             w9,  w9, w10
        add             w7,  w7, w9
        add             w7,  w7, w11
        ldrh            w8,  [x1]
        strh            w7,  [x1], #2
        sub             w7,  w7, w8
        strh            w7,  [x0], #2
        subs            w5,  w5, #1
        b.gt            5b
99:
        ret
endfunc
