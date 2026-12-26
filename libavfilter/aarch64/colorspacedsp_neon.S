/*
 * ARM64 NEON optimized functions for colorspace filter
 *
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

/* ============================================================================
 * 1. ff_multiply3x3_neon
 *    void ff_multiply3x3_neon(int16_t *data[3], ptrdiff_t stride,
 *                             int w, int h, const int16_t m[3][3][8])
 * ============================================================================ */
function ff_multiply3x3_neon, export=1
        cmp             w2, #0
        b.le            9f
        cmp             w3, #0
        b.le            9f
        sxtw            x2, w2
        lsl             x1, x1, #1                      // byte stride
        sub             x1, x1, x2, lsl #1              // row-end step

        ldp             x5, x6, [x0]                    // buf0, buf1
        ldr             x7, [x0, #16]                   // buf2

        /* Load 9 matrix coefficients into v0.h[0..7] and v1.h[0] */
        ldrh            w9, [x4, #0]
        ins             v0.h[0], w9                     // m[0][0]
        ldrh            w9, [x4, #16]
        ins             v0.h[1], w9                     // m[0][1]
        ldrh            w9, [x4, #32]
        ins             v0.h[2], w9                     // m[0][2]
        ldrh            w9, [x4, #48]
        ins             v0.h[3], w9                     // m[1][0]
        ldrh            w9, [x4, #64]
        ins             v0.h[4], w9                     // m[1][1]
        ldrh            w9, [x4, #80]
        ins             v0.h[5], w9                     // m[1][2]
        ldrh            w9, [x4, #96]
        ins             v0.h[6], w9                     // m[2][0]
        ldrh            w9, [x4, #112]
        ins             v0.h[7], w9                     // m[2][1]
        ldrh            w9, [x4, #128]
        ins             v1.h[0], w9                     // m[2][2]

1:      // .loop_y
        mov             x8, x2
        cmp             x8, #8
        b.lt            3f

2:      // .loop_8
        ldr             q2, [x5]
        ldr             q3, [x6]
        ldr             q4, [x7]

        smull           v16.4s, v2.4h, v0.h[0]
        smull2          v17.4s, v2.8h, v0.h[0]
        smlal           v16.4s, v3.4h, v0.h[1]
        smlal2          v17.4s, v3.8h, v0.h[1]
        smlal           v16.4s, v4.4h, v0.h[2]
        smlal2          v17.4s, v4.8h, v0.h[2]

        smull           v18.4s, v2.4h, v0.h[3]
        smull2          v19.4s, v2.8h, v0.h[3]
        smlal           v18.4s, v3.4h, v0.h[4]
        smlal2          v19.4s, v3.8h, v0.h[4]
        smlal           v18.4s, v4.4h, v0.h[5]
        smlal2          v19.4s, v4.8h, v0.h[5]

        smull           v20.4s, v2.4h, v0.h[6]
        smull2          v21.4s, v2.8h, v0.h[6]
        smlal           v20.4s, v3.4h, v0.h[7]
        smlal2          v21.4s, v3.8h, v0.h[7]
        smlal           v20.4s, v4.4h, v1.h[0]
        smlal2          v21.4s, v4.8h, v1.h[0]

        sqrshrn         v5.4h,  v16.4s, #14
        sqrshrn2        v5.8h,  v17.4s, #14
        sqrshrn         v6.4h,  v18.4s, #14
        sqrshrn2        v6.8h,  v19.4s, #14
        sqrshrn         v7.4h,  v20.4s, #14
        sqrshrn2        v7.8h,  v21.4s, #14

        str             q5, [x5], #16
        str             q6, [x6], #16
        str             q7, [x7], #16
        sub             x8, x8, #8
        cmp             x8, #8
        b.ge            2b

3:      // .tail_4
        cmp             x8, #4
        b.lt            4f
        ldr             d2, [x5]
        ldr             d3, [x6]
        ldr             d4, [x7]

        smull           v16.4s, v2.4h, v0.h[0]
        smlal           v16.4s, v3.4h, v0.h[1]
        smlal           v16.4s, v4.4h, v0.h[2]

        smull           v18.4s, v2.4h, v0.h[3]
        smlal           v18.4s, v3.4h, v0.h[4]
        smlal           v18.4s, v4.4h, v0.h[5]

        smull           v20.4s, v2.4h, v0.h[6]
        smlal           v20.4s, v3.4h, v0.h[7]
        smlal           v20.4s, v4.4h, v1.h[0]

        sqrshrn         v5.4h, v16.4s, #14
        sqrshrn         v6.4h, v18.4s, #14
        sqrshrn         v7.4h, v20.4s, #14

        str             d5, [x5], #8
        str             d6, [x6], #8
        str             d7, [x7], #8
        sub             x8, x8, #4

4:      // .tail_1
        cbz             x8, 5f
40:
        ldrh            w9, [x5]
        dup             v2.4h, w9
        ldrh            w9, [x6]
        dup             v3.4h, w9
        ldrh            w9, [x7]
        dup             v4.4h, w9

        smull           v16.4s, v2.4h, v0.h[0]
        smlal           v16.4s, v3.4h, v0.h[1]
        smlal           v16.4s, v4.4h, v0.h[2]
        smull           v18.4s, v2.4h, v0.h[3]
        smlal           v18.4s, v3.4h, v0.h[4]
        smlal           v18.4s, v4.4h, v0.h[5]
        smull           v20.4s, v2.4h, v0.h[6]
        smlal           v20.4s, v3.4h, v0.h[7]
        smlal           v20.4s, v4.4h, v1.h[0]

        sqrshrn         v5.4h, v16.4s, #14
        sqrshrn         v6.4h, v18.4s, #14
        sqrshrn         v7.4h, v20.4s, #14

        str             h5, [x5], #2
        str             h6, [x6], #2
        str             h7, [x7], #2
        subs            x8, x8, #1
        b.gt            40b

5:      // .next_y
        add             x5, x5, x1
        add             x6, x6, x1
        add             x7, x7, x1
        subs            w3, w3, #1
        b.gt            1b
9:
        ret
endfunc

/* ============================================================================
 * 2. ff_apply_lut_neon
 *    void ff_apply_lut_neon(int16_t *buf[3], ptrdiff_t stride,
 *                           int w, int h, const int16_t *lut)
 *    Vectorized saturating clamp av_clip_uintp2(2048 + x, 15) + 8x unrolled LUT
 * ============================================================================ */
function ff_apply_lut_neon, export=1
        cmp             w2, #0
        b.le            9f
        cmp             w3, #0
        b.le            9f
        sxtw            x2, w2
        lsl             x1, x1, #1                      // byte stride
        mov             w9, #2048
        dup             v1.8h, w9
        movi            v2.8h, #0
        mov             w5, #3                          // 3 planes

1:      // .loop_plane
        ldr             x6, [x0], #8                    // plane data ptr
        mov             w7, w3                          // y = h

2:      // .loop_y
        mov             x8, x6
        mov             x17, x2
        cmp             x17, #8
        b.lt            4f

3:      // .loop_8
        ldr             q0, [x8]
        sqadd           v0.8h, v0.8h, v1.8h             // saturating +2048 (<= 32767)
        smax            v0.8h, v0.8h, v2.8h             // clamp >= 0 -> [0..32767]

        umov            w9,  v0.h[0]
        umov            w10, v0.h[1]
        umov            w11, v0.h[2]
        umov            w12, v0.h[3]
        ldrh            w9,  [x4, x9,  lsl #1]
        ldrh            w10, [x4, x10, lsl #1]
        ldrh            w11, [x4, x11, lsl #1]
        ldrh            w12, [x4, x12, lsl #1]

        umov            w13, v0.h[4]
        umov            w14, v0.h[5]
        umov            w15, v0.h[6]
        umov            w16, v0.h[7]
        ldrh            w13, [x4, x13, lsl #1]
        ldrh            w14, [x4, x14, lsl #1]
        ldrh            w15, [x4, x15, lsl #1]
        ldrh            w16, [x4, x16, lsl #1]

        orr             w9,  w9,  w10, lsl #16
        orr             w11, w11, w12, lsl #16
        orr             x9,  x9,  x11, lsl #32
        orr             w13, w13, w14, lsl #16
        orr             w15, w15, w16, lsl #16
        orr             x13, x13, x15, lsl #32
        stp             x9,  x13, [x8], #16

        sub             x17, x17, #8
        cmp             x17, #8
        b.ge            3b

4:      // .tail
        cbz             x17, 5f
        mov             w10, #32767
40:
        ldrsh           w9, [x8]
        add             w9, w9, #2048
        cmp             w9, #0
        csel            w9, wzr, w9, lt
        cmp             w9, w10
        csel            w9, w10, w9, gt
        ldrh            w9, [x4, x9, lsl #1]
        strh            w9, [x8], #2
        subs            x17, x17, #1
        b.gt            40b

5:      // .next_y
        add             x6, x6, x1
        subs            w7, w7, #1
        b.gt            2b

        subs            w5, w5, #1
        b.gt            1b
9:
        ret
endfunc

/* ============================================================================
 * 3. yuv2rgb (all 9 kernels: {8, 10, 12}-bit x {444, 422, 420})
 *    void ff_yuv2rgb_<ss>p<depth>_neon(int16_t *rgb[3], ptrdiff_t rgb_stride,
 *                                      uint8_t *yuv[3], const ptrdiff_t yuv_stride[3],
 *                                      int w, int h, const int16_t coeff[3][3][8],
 *                                      const int16_t yuv_offset[8])
 * ============================================================================ */
.macro yuv2rgb_emit_chan_42x clo, chi, dst, ss_h, sh
        zip1            v3.4s, \clo\().4s, \clo\().4s
        zip2            v4.4s, \clo\().4s, \clo\().4s
        zip1            v5.4s, \chi\().4s, \chi\().4s
        zip2            v6.4s, \chi\().4s, \chi\().4s

        add             v7.4s,  v22.4s, v3.4s
        add             v30.4s, v23.4s, v4.4s
        sqrshrn         v7.4h,  v7.4s,  #\sh
        sqrshrn2        v7.8h,  v30.4s, #\sh
        add             v31.4s, v24.4s, v5.4s
        add             v30.4s, v25.4s, v6.4s
        sqrshrn         v31.4h, v31.4s, #\sh
        sqrshrn2        v31.8h, v30.4s, #\sh
        stp             q7, q31, [\dst]
.if \ss_h == 1
        add             v7.4s,  v26.4s, v3.4s
        add             v30.4s, v27.4s, v4.4s
        sqrshrn         v7.4h,  v7.4s,  #\sh
        sqrshrn2        v7.8h,  v30.4s, #\sh
        add             v31.4s, v28.4s, v5.4s
        add             v30.4s, v29.4s, v6.4s
        sqrshrn         v31.4h, v31.4s, #\sh
        sqrshrn2        v31.8h, v30.4s, #\sh
        add             x15, \dst, x6
        stp             q7, q31, [x15]
.endif
        add             \dst, \dst, #32
.endm

.macro yuv2rgb_fn depth, ss_w, ss_h, ss_name
.set _sh, (\depth - 1)
.set _uv_off, (128 << (\depth - 8))
.if \depth > 8
.set _bpp_shift, 1
.else
.set _bpp_shift, 0
.endif

function ff_yuv2rgb_\ss_name\()p\depth\()_neon, export=1
        cmp             w4, #0
        b.le            9f
        cmp             w5, #0
        b.le            9f
.if \ss_w == 1
        add             w4, w4, #1
        asr             w4, w4, #1
.endif
.if \ss_h == 1
        add             w5, w5, #1
        asr             w5, w5, #1
.endif
        sxtw            x12, w4                         // w_c
        mov             w13, w5                         // h_c

        /* Load coeffs into v0.h[0..4], y_off into v1.8h, uv_off into v2.8h */
        ldrh            w9, [x6, #0]
        ins             v0.h[0], w9                     // cy
        ldrh            w9, [x6, #32]
        ins             v0.h[1], w9                     // crv
        ldrh            w9, [x6, #64]
        ins             v0.h[2], w9                     // cgu
        ldrh            w9, [x6, #80]
        ins             v0.h[3], w9                     // cgv
        ldrh            w9, [x6, #112]
        ins             v0.h[4], w9                     // cbu
        ld1r            {v1.8h}, [x7]                   // yuv_offset[0]
        mov             w9, #_uv_off
        dup             v2.8h, w9                       // uv_offset

        /* Unpack pointers and strides into caller-saved x0..x11 */
        lsl             x6, x1, #1                      // rgb byte stride
        ldr             x7, [x3, #0]                    // y stride
        ldr             x8, [x3, #8]                    // u stride
        ldr             x9, [x3, #16]                   // v stride

        ldr             x1, [x0, #8]                    // g
        ldr             x15, [x0, #16]                  // b (temp)
        ldr             x0, [x0, #0]                    // r
        ldr             x3, [x2, #0]                    // y
        ldr             x4, [x2, #8]                    // u
        ldr             x5, [x2, #16]                   // v
        mov             x2, x15                         // b

        /* Precompute row-end pointer steps */
        sub             x8, x8, x12, lsl #_bpp_shift    // u_step
        sub             x9, x9, x12, lsl #_bpp_shift    // v_step
        lsl             x10, x7, #\ss_h
        sub             x10, x10, x12, lsl #(\ss_w + _bpp_shift) // y_step
        lsl             x11, x6, #\ss_h
        sub             x11, x11, x12, lsl #(\ss_w + 1)          // rgb_step

1:      // .loop_v
        mov             x14, x12                        // rem = w_c
        cmp             x14, #8
        b.lt            3f

2:      // .loop_h (8 chroma pixels)
.if \depth == 8
        ldr             d3, [x4], #8
        ldr             d4, [x5], #8
        uxtl            v3.8h, v3.8b
        uxtl            v4.8h, v4.8b
.else
        ldr             q3, [x4], #16
        ldr             q4, [x5], #16
.endif
        sub             v3.8h, v3.8h, v2.8h             // u - uv_off
        sub             v4.8h, v4.8h, v2.8h             // v - uv_off

        /* Chroma contributions for 8 chroma pixels */
        smull           v16.4s, v4.4h, v0.h[1]          // crv * v
        smull2          v17.4s, v4.8h, v0.h[1]
        smull           v18.4s, v3.4h, v0.h[2]          // cgu * u
        smull2          v19.4s, v3.8h, v0.h[2]
        smlal           v18.4s, v4.4h, v0.h[3]          // + cgv * v
        smlal2          v19.4s, v4.8h, v0.h[3]
        smull           v20.4s, v3.4h, v0.h[4]          // cbu * u
        smull2          v21.4s, v3.8h, v0.h[4]

.if \ss_w == 0
        /* 444: 8 luma pixels */
.if \depth == 8
        ldr             d5, [x3], #8
        uxtl            v5.8h, v5.8b
.else
        ldr             q5, [x3], #16
.endif
        sub             v5.8h, v5.8h, v1.8h
        smull           v22.4s, v5.4h, v0.h[0]
        smull2          v23.4s, v5.8h, v0.h[0]

        add             v24.4s, v22.4s, v16.4s
        add             v25.4s, v23.4s, v17.4s
        sqrshrn         v24.4h, v24.4s, #_sh
        sqrshrn2        v24.8h, v25.4s, #_sh
        str             q24, [x0], #16

        add             v24.4s, v22.4s, v18.4s
        add             v25.4s, v23.4s, v19.4s
        sqrshrn         v24.4h, v24.4s, #_sh
        sqrshrn2        v24.8h, v25.4s, #_sh
        str             q24, [x1], #16

        add             v24.4s, v22.4s, v20.4s
        add             v25.4s, v23.4s, v21.4s
        sqrshrn         v24.4h, v24.4s, #_sh
        sqrshrn2        v24.8h, v25.4s, #_sh
        str             q24, [x2], #16
.else
        /* 422 / 420: 16 luma pixels per row */
.if \ss_h == 1
        add             x15, x3, x7                     // row 1 y ptr
.endif
.if \depth == 8
        ldr             q5, [x3], #16
        uxtl            v3.8h, v5.8b
        uxtl2           v4.8h, v5.16b
.else
        ldp             q3, q4, [x3], #32
.endif
        sub             v3.8h, v3.8h, v1.8h
        sub             v4.8h, v4.8h, v1.8h
        smull           v22.4s, v3.4h, v0.h[0]
        smull2          v23.4s, v3.8h, v0.h[0]
        smull           v24.4s, v4.4h, v0.h[0]
        smull2          v25.4s, v4.8h, v0.h[0]

.if \ss_h == 1
.if \depth == 8
        ldr             q5, [x15]
        uxtl            v3.8h, v5.8b
        uxtl2           v4.8h, v5.16b
.else
        ldp             q3, q4, [x15]
.endif
        sub             v3.8h, v3.8h, v1.8h
        sub             v4.8h, v4.8h, v1.8h
        smull           v26.4s, v3.4h, v0.h[0]
        smull2          v27.4s, v3.8h, v0.h[0]
        smull           v28.4s, v4.4h, v0.h[0]
        smull2          v29.4s, v4.8h, v0.h[0]
.endif
        yuv2rgb_emit_chan_42x v16, v17, x0, \ss_h, _sh
        yuv2rgb_emit_chan_42x v18, v19, x1, \ss_h, _sh
        yuv2rgb_emit_chan_42x v20, v21, x2, \ss_h, _sh
.endif
        sub             x14, x14, #8
        cmp             x14, #8
        b.ge            2b

3:      // .tail_1 (1 chroma pixel per iter)
        cbz             x14, 4f
30:
.if \depth == 8
        ldrb            w15, [x4], #1
        ldrb            w16, [x5], #1
.else
        ldrh            w15, [x4], #2
        ldrh            w16, [x5], #2
.endif
        dup             v3.4h, w15
        dup             v4.4h, w16
        sub             v3.8h, v3.8h, v2.8h
        sub             v4.8h, v4.8h, v2.8h
        smull           v16.4s, v4.4h, v0.h[1]          // cr
        smull           v18.4s, v3.4h, v0.h[2]
        smlal           v18.4s, v4.4h, v0.h[3]          // cg
        smull           v20.4s, v3.4h, v0.h[4]          // cb

.if \ss_w == 0
.if \depth == 8
        ldrb            w15, [x3], #1
.else
        ldrh            w15, [x3], #2
.endif
        dup             v5.4h, w15
        sub             v5.8h, v5.8h, v1.8h
        smull           v22.4s, v5.4h, v0.h[0]
        add             v24.4s, v22.4s, v16.4s
        sqrshrn         v24.4h, v24.4s, #_sh
        str             h24, [x0], #2
        add             v24.4s, v22.4s, v18.4s
        sqrshrn         v24.4h, v24.4s, #_sh
        str             h24, [x1], #2
        add             v24.4s, v22.4s, v20.4s
        sqrshrn         v24.4h, v24.4s, #_sh
        str             h24, [x2], #2
.else
.if \ss_h == 1
        add             x15, x3, x7
.endif
.if \depth == 8
        ldr             h5, [x3], #2
        uxtl            v5.8h, v5.8b
.else
        ldr             s5, [x3], #4
.endif
        sub             v5.8h, v5.8h, v1.8h
        smull           v22.4s, v5.4h, v0.h[0]
        add             v24.4s, v22.4s, v16.4s
        sqrshrn         v24.4h, v24.4s, #_sh
        str             s24, [x0]
        add             v24.4s, v22.4s, v18.4s
        sqrshrn         v24.4h, v24.4s, #_sh
        str             s24, [x1]
        add             v24.4s, v22.4s, v20.4s
        sqrshrn         v24.4h, v24.4s, #_sh
        str             s24, [x2]
.if \ss_h == 1
.if \depth == 8
        ldr             h5, [x15]
        uxtl            v5.8h, v5.8b
.else
        ldr             s5, [x15]
.endif
        sub             v5.8h, v5.8h, v1.8h
        smull           v22.4s, v5.4h, v0.h[0]
        add             v24.4s, v22.4s, v16.4s
        sqrshrn         v24.4h, v24.4s, #_sh
        add             x15, x0, x6
        str             s24, [x15]
        add             v24.4s, v22.4s, v18.4s
        sqrshrn         v24.4h, v24.4s, #_sh
        add             x15, x1, x6
        str             s24, [x15]
        add             v24.4s, v22.4s, v20.4s
        sqrshrn         v24.4h, v24.4s, #_sh
        add             x15, x2, x6
        str             s24, [x15]
.endif
        add             x0, x0, #4
        add             x1, x1, #4
        add             x2, x2, #4
.endif
        subs            x14, x14, #1
        b.gt            30b

4:      // .next_v
        add             x0, x0, x11
        add             x1, x1, x11
        add             x2, x2, x11
        add             x3, x3, x10
        add             x4, x4, x8
        add             x5, x5, x9
        subs            w13, w13, #1
        b.gt            1b
9:
        ret
endfunc
.endm

yuv2rgb_fn  8, 0, 0, 444
yuv2rgb_fn 10, 0, 0, 444
yuv2rgb_fn 12, 0, 0, 444
yuv2rgb_fn  8, 1, 0, 422
yuv2rgb_fn 10, 1, 0, 422
yuv2rgb_fn 12, 1, 0, 422
yuv2rgb_fn  8, 1, 1, 420
yuv2rgb_fn 10, 1, 1, 420
yuv2rgb_fn 12, 1, 1, 420

/* ============================================================================
 * 4. rgb2yuv (all 9 kernels: {8, 10, 12}-bit x {444, 422, 420})
 *    void ff_rgb2yuv_<ss>p<depth>_neon(uint8_t *yuv[3], const ptrdiff_t yuv_stride[3],
 *                                      int16_t *rgb[3], ptrdiff_t rgb_stride,
 *                                      int w, int h, const int16_t coeff[3][3][8],
 *                                      const int16_t yuv_offset[8])
 * ============================================================================ */
.macro rgb2yuv_y8_calc r, g, b, out, t0, t1, depth, sh
        smull           \t0\().4s, \r\().4h, v0.h[0]
        smull2          \t1\().4s, \r\().8h, v0.h[0]
        smlal           \t0\().4s, \g\().4h, v0.h[1]
        smlal2          \t1\().4s, \g\().8h, v0.h[1]
        smlal           \t0\().4s, \b\().4h, v0.h[2]
        smlal2          \t1\().4s, \b\().8h, v0.h[2]
        srshr           \t0\().4s, \t0\().4s, #\sh
        srshr           \t1\().4s, \t1\().4s, #\sh
        sqxtn           \out\().4h, \t0\().4s
        sqxtn2          \out\().8h, \t1\().4s
        add             \out\().8h, \out\().8h, v1.8h
.if \depth == 8
        sqxtun          \out\().8b, \out\().8h
.else
        smax            \out\().8h, \out\().8h, v3.8h
        smin            \out\().8h, \out\().8h, v4.8h
.endif
.endm

.macro rgb2yuv_fn depth, ss_w, ss_h, ss_name
.set _sh, (29 - \depth)
.set _uv_off, (128 << (\depth - 8))
.set _maxval, ((1 << \depth) - 1)
.if \depth > 8
.set _bpp_shift, 1
.else
.set _bpp_shift, 0
.endif

function ff_rgb2yuv_\ss_name\()p\depth\()_neon, export=1
        cmp             w4, #0
        b.le            9f
        cmp             w5, #0
        b.le            9f
.if \ss_w == 1
        add             w4, w4, #1
        asr             w4, w4, #1
.endif
.if \ss_h == 1
        add             w5, w5, #1
        asr             w5, w5, #1
.endif
        sxtw            x12, w4                         // w_c
        mov             w13, w5                         // h_c

        /* Load all 8 coefficients into v0.h[0..7] */
        ldrh            w9, [x6, #0]
        ins             v0.h[0], w9                     // cry
        ldrh            w9, [x6, #16]
        ins             v0.h[1], w9                     // cgy
        ldrh            w9, [x6, #32]
        ins             v0.h[2], w9                     // cby
        ldrh            w9, [x6, #48]
        ins             v0.h[3], w9                     // cru
        ldrh            w9, [x6, #64]
        ins             v0.h[4], w9                     // cgu
        ldrh            w9, [x6, #80]
        ins             v0.h[5], w9                     // cburv
        ldrh            w9, [x6, #112]
        ins             v0.h[6], w9                     // cgv
        ldrh            w9, [x6, #128]
        ins             v0.h[7], w9                     // cbv

        ld1r            {v1.8h}, [x7]                   // yuv_offset[0]
        mov             w9, #_uv_off
        dup             v2.8h, w9                       // uv_offset
.if \depth > 8
        movi            v3.8h, #0
        mov             w9, #_maxval
        dup             v4.8h, w9
.endif

        /* Unpack pointers and strides into caller-saved x0..x11 */
        lsl             x6, x3, #1                      // rgb byte stride
        ldr             x7, [x1, #0]                    // y stride
        ldr             x8, [x1, #8]                    // u stride
        ldr             x9, [x1, #16]                   // v stride

        ldr             x3, [x2, #0]                    // r
        ldr             x4, [x2, #8]                    // g
        ldr             x5, [x2, #16]                   // b
        ldr             x1, [x0, #8]                    // u
        ldr             x2, [x0, #16]                   // v
        ldr             x0, [x0, #0]                    // y

        /* Precompute row-end pointer steps */
        sub             x8, x8, x12, lsl #_bpp_shift    // u_step
        sub             x9, x9, x12, lsl #_bpp_shift    // v_step
        lsl             x10, x7, #\ss_h
        sub             x10, x10, x12, lsl #(\ss_w + _bpp_shift) // y_step
        lsl             x11, x6, #\ss_h
        sub             x11, x11, x12, lsl #(\ss_w + 1)          // rgb_step

1:      // .loop_v
        mov             x14, x12                        // rem = w_c
        cmp             x14, #8
        b.lt            3f

2:      // .loop_h (8 chroma pixels)
.if \ss_w == 0
        /* 444: 8 RGB pixels */
        ldr             q5, [x3], #16
        ldr             q6, [x4], #16
        ldr             q7, [x5], #16
        rgb2yuv_y8_calc v5, v6, v7, v19, v27, v28, \depth, _sh
.if \depth == 8
        str             d19, [x0], #8
.else
        str             q19, [x0], #16
.endif
.else
        /* 422 / 420: Row 0 = 16 RGB pixels */
        ldp             q5,  q6,  [x3]
        ldp             q7,  q16, [x4]
        ldp             q17, q18, [x5]
        rgb2yuv_y8_calc v5, v7,  v17, v19, v27, v28, \depth, _sh
        rgb2yuv_y8_calc v6, v16, v18, v20, v27, v28, \depth, _sh
.if \depth == 8
        ins             v19.d[1], v20.d[0]
        str             q19, [x0]
.else
        stp             q19, q20, [x0]
.endif
        saddlp          v21.4s, v5.8h
        saddlp          v22.4s, v6.8h
        saddlp          v23.4s, v7.8h
        saddlp          v24.4s, v16.8h
        saddlp          v25.4s, v17.8h
        saddlp          v26.4s, v18.8h

.if \ss_h == 1
        /* Row 1 = 16 RGB pixels */
        add             x15, x3, x6
        ldp             q5,  q6,  [x15]
        add             x15, x4, x6
        ldp             q7,  q16, [x15]
        add             x15, x5, x6
        ldp             q17, q18, [x15]
        rgb2yuv_y8_calc v5, v7,  v17, v19, v27, v28, \depth, _sh
        rgb2yuv_y8_calc v6, v16, v18, v20, v27, v28, \depth, _sh
        add             x15, x0, x7
.if \depth == 8
        ins             v19.d[1], v20.d[0]
        str             q19, [x15]
.else
        stp             q19, q20, [x15]
.endif
        sadalp          v21.4s, v5.8h
        sadalp          v22.4s, v6.8h
        sadalp          v23.4s, v7.8h
        sadalp          v24.4s, v16.8h
        sadalp          v25.4s, v17.8h
        sadalp          v26.4s, v18.8h
.endif
        add             x3, x3, #32
        add             x4, x4, #32
        add             x5, x5, #32
        add             x0, x0, #(16 << _bpp_shift)

        rshrn           v5.4h, v21.4s, #(1 + \ss_h)
        rshrn2          v5.8h, v22.4s, #(1 + \ss_h)     // avg_R
        rshrn           v6.4h, v23.4s, #(1 + \ss_h)
        rshrn2          v6.8h, v24.4s, #(1 + \ss_h)     // avg_G
        rshrn           v7.4h, v25.4s, #(1 + \ss_h)
        rshrn2          v7.8h, v26.4s, #(1 + \ss_h)     // avg_B
.endif

        /* Compute 8 U pixels from (v5=R, v6=G, v7=B) */
        smull           v27.4s, v5.4h, v0.h[3]
        smull2          v28.4s, v5.8h, v0.h[3]
        smlal           v27.4s, v6.4h, v0.h[4]
        smlal2          v28.4s, v6.8h, v0.h[4]
        smlal           v27.4s, v7.4h, v0.h[5]
        smlal2          v28.4s, v7.8h, v0.h[5]
        srshr           v27.4s, v27.4s, #_sh
        srshr           v28.4s, v28.4s, #_sh
        sqxtn           v19.4h, v27.4s
        sqxtn2          v19.8h, v28.4s
        add             v19.8h, v19.8h, v2.8h
.if \depth == 8
        sqxtun          v19.8b, v19.8h
        str             d19, [x1], #8
.else
        smax            v19.8h, v19.8h, v3.8h
        smin            v19.8h, v19.8h, v4.8h
        str             q19, [x1], #16
.endif

        /* Compute 8 V pixels from (v5=R, v6=G, v7=B) */
        smull           v27.4s, v5.4h, v0.h[5]
        smull2          v28.4s, v5.8h, v0.h[5]
        smlal           v27.4s, v6.4h, v0.h[6]
        smlal2          v28.4s, v6.8h, v0.h[6]
        smlal           v27.4s, v7.4h, v0.h[7]
        smlal2          v28.4s, v7.8h, v0.h[7]
        srshr           v27.4s, v27.4s, #_sh
        srshr           v28.4s, v28.4s, #_sh
        sqxtn           v19.4h, v27.4s
        sqxtn2          v19.8h, v28.4s
        add             v19.8h, v19.8h, v2.8h
.if \depth == 8
        sqxtun          v19.8b, v19.8h
        str             d19, [x2], #8
.else
        smax            v19.8h, v19.8h, v3.8h
        smin            v19.8h, v19.8h, v4.8h
        str             q19, [x2], #16
.endif
        sub             x14, x14, #8
        cmp             x14, #8
        b.ge            2b

3:      // .tail_1 (1 chroma pixel per iter)
        cbz             x14, 4f
30:
.if \ss_w == 0
        ldrh            w15, [x3], #2
        dup             v5.4h, w15
        ldrh            w15, [x4], #2
        dup             v6.4h, w15
        ldrh            w15, [x5], #2
        dup             v7.4h, w15
        rgb2yuv_y8_calc v5, v6, v7, v19, v27, v28, \depth, _sh
.if \depth == 8
        str             b19, [x0], #1
.else
        str             h19, [x0], #2
.endif
.else
        ldr             s5, [x3]
        ldr             s6, [x4]
        ldr             s7, [x5]
        rgb2yuv_y8_calc v5, v6, v7, v19, v27, v28, \depth, _sh
.if \depth == 8
        str             h19, [x0]
.else
        str             s19, [x0]
.endif
        saddlp          v21.4s, v5.8h
        saddlp          v23.4s, v6.8h
        saddlp          v25.4s, v7.8h
.if \ss_h == 1
        add             x15, x3, x6
        ldr             s5, [x15]
        add             x15, x4, x6
        ldr             s6, [x15]
        add             x15, x5, x6
        ldr             s7, [x15]
        rgb2yuv_y8_calc v5, v6, v7, v19, v27, v28, \depth, _sh
        add             x15, x0, x7
.if \depth == 8
        str             h19, [x15]
.else
        str             s19, [x15]
.endif
        sadalp          v21.4s, v5.8h
        sadalp          v23.4s, v6.8h
        sadalp          v25.4s, v7.8h
.endif
        add             x3, x3, #4
        add             x4, x4, #4
        add             x5, x5, #4
        add             x0, x0, #(2 << _bpp_shift)

        rshrn           v5.4h, v21.4s, #(1 + \ss_h)
        rshrn           v6.4h, v23.4s, #(1 + \ss_h)
        rshrn           v7.4h, v25.4s, #(1 + \ss_h)
.endif
        /* 1 U pixel */
        smull           v27.4s, v5.4h, v0.h[3]
        smlal           v27.4s, v6.4h, v0.h[4]
        smlal           v27.4s, v7.4h, v0.h[5]
        srshr           v27.4s, v27.4s, #_sh
        sqxtn           v19.4h, v27.4s
        add             v19.8h, v19.8h, v2.8h
.if \depth == 8
        sqxtun          v19.8b, v19.8h
        str             b19, [x1], #1
.else
        smax            v19.8h, v19.8h, v3.8h
        smin            v19.8h, v19.8h, v4.8h
        str             h19, [x1], #2
.endif
        /* 1 V pixel */
        smull           v27.4s, v5.4h, v0.h[5]
        smlal           v27.4s, v6.4h, v0.h[6]
        smlal           v27.4s, v7.4h, v0.h[7]
        srshr           v27.4s, v27.4s, #_sh
        sqxtn           v19.4h, v27.4s
        add             v19.8h, v19.8h, v2.8h
.if \depth == 8
        sqxtun          v19.8b, v19.8h
        str             b19, [x2], #1
.else
        smax            v19.8h, v19.8h, v3.8h
        smin            v19.8h, v19.8h, v4.8h
        str             h19, [x2], #2
.endif
        subs            x14, x14, #1
        b.gt            30b

4:      // .next_v
        add             x0, x0, x10
        add             x1, x1, x8
        add             x2, x2, x9
        add             x3, x3, x11
        add             x4, x4, x11
        add             x5, x5, x11
        subs            w13, w13, #1
        b.gt            1b
9:
        ret
endfunc
.endm

rgb2yuv_fn  8, 0, 0, 444
rgb2yuv_fn 10, 0, 0, 444
rgb2yuv_fn 12, 0, 0, 444
rgb2yuv_fn  8, 1, 0, 422
rgb2yuv_fn 10, 1, 0, 422
rgb2yuv_fn 12, 1, 0, 422
rgb2yuv_fn  8, 1, 1, 420
rgb2yuv_fn 10, 1, 1, 420
rgb2yuv_fn 12, 1, 1, 420

/* ============================================================================
 * 5. yuv2yuv (all 27 kernels: {8, 10, 12} -> {8, 10, 12} x {444, 422, 420})
 *    void ff_yuv2yuv_<ss>p<in>to<out>_neon(
 *        uint8_t *dst[3], const ptrdiff_t dst_stride[3],
 *        uint8_t *src[3], const ptrdiff_t src_stride[3],
 *        int w, int h, const int16_t c[3][3][8],
 *        const int16_t yuv_offset[2][8])
 * ============================================================================ */
.macro yuv2yuv_pack8 lo, hi, off, out, out_depth, sh
        srshr           \lo\().4s, \lo\().4s, #\sh
        srshr           \hi\().4s, \hi\().4s, #\sh
        add             \lo\().4s, \lo\().4s, \off\().4s
        add             \hi\().4s, \hi\().4s, \off\().4s
        sqxtn           \out\().4h, \lo\().4s
        sqxtn2          \out\().8h, \hi\().4s
.if \out_depth == 8
        sqxtun          \out\().8b, \out\().8h
.else
        smax            \out\().8h, \out\().8h, v5.8h
        smin            \out\().8h, \out\().8h, v6.8h
.endif
.endm

.macro yuv2yuv_y16_row src_reg, dst_reg, in_depth, out_depth, sh
.if \in_depth == 8
        ldr             q7, [\src_reg]
        uxtl            v24.8h, v7.8b
        uxtl2           v25.8h, v7.16b
.else
        ldp             q24, q25, [\src_reg]
.endif
        sub             v24.8h, v24.8h, v1.8h
        sub             v25.8h, v25.8h, v1.8h

        smull           v26.4s, v24.4h, v0.h[0]
        smull2          v27.4s, v24.8h, v0.h[0]
        add             v26.4s, v26.4s, v20.4s
        add             v27.4s, v27.4s, v21.4s
        yuv2yuv_pack8   v26, v27, v3, v28, \out_depth, \sh

        smull           v26.4s, v25.4h, v0.h[0]
        smull2          v27.4s, v25.8h, v0.h[0]
        add             v26.4s, v26.4s, v22.4s
        add             v27.4s, v27.4s, v23.4s
        yuv2yuv_pack8   v26, v27, v3, v29, \out_depth, \sh

.if \out_depth == 8
        ins             v28.d[1], v29.d[0]
        str             q28, [\dst_reg]
.else
        stp             q28, q29, [\dst_reg]
.endif
.endm

.macro yuv2yuv_fn in_depth, out_depth, ss_w, ss_h, ss_name
.set _sh, (14 + \in_depth - \out_depth)
.set _uv_in,  (128 << (\in_depth  - 8))
.set _uv_out, (128 << (\out_depth - 8))
.set _maxval, ((1 << \out_depth) - 1)
.if \in_depth > 8
.set _in_shift, 1
.else
.set _in_shift, 0
.endif
.if \out_depth > 8
.set _out_shift, 1
.else
.set _out_shift, 0
.endif

function ff_yuv2yuv_\ss_name\()p\in_depth\()to\out_depth\()_neon, export=1
        cmp             w4, #0
        b.le            9f
        cmp             w5, #0
        b.le            9f
.if \ss_w == 1
        add             w4, w4, #1
        asr             w4, w4, #1
.endif
.if \ss_h == 1
        add             w5, w5, #1
        asr             w5, w5, #1
.endif
        sxtw            x14, w4                         // w_c
        mov             w15, w5                         // h_c

        /* Load 7 coefficients into v0.h[0..6] */
        ldrh            w9, [x6, #0]
        ins             v0.h[0], w9                     // cyy
        ldrh            w9, [x6, #16]
        ins             v0.h[1], w9                     // cyu
        ldrh            w9, [x6, #32]
        ins             v0.h[2], w9                     // cyv
        ldrh            w9, [x6, #64]
        ins             v0.h[3], w9                     // cuu
        ldrh            w9, [x6, #80]
        ins             v0.h[4], w9                     // cuv
        ldrh            w9, [x6, #112]
        ins             v0.h[5], w9                     // cvu
        ldrh            w9, [x6, #128]
        ins             v0.h[6], w9                     // cvv

        ld1r            {v1.8h}, [x7]                   // y_off_in
        mov             w9, #_uv_in
        dup             v2.8h, w9                       // uv_off_in
        ldrsh           w9, [x7, #16]                   // y_off_out (int16 -> int32)
        dup             v3.4s, w9
        mov             w9, #_uv_out
        dup             v4.4s, w9                       // uv_off_out
.if \out_depth > 8
        movi            v5.8h, #0
        mov             w9, #_maxval
        dup             v6.8h, w9
.endif

        /* Unpack strides and pointers into caller-saved x0..x13 */
        ldr             x6,  [x1, #0]                   // dst y stride
        ldr             x8,  [x1, #8]                   // dst u stride
        ldr             x9,  [x1, #16]                  // dst v stride
        ldr             x7,  [x3, #0]                   // src y stride
        ldr             x10, [x3, #8]                   // src u stride
        ldr             x11, [x3, #16]                  // src v stride

        ldr             x3,  [x2, #0]                   // yi
        ldr             x4,  [x2, #8]                   // ui
        ldr             x5,  [x2, #16]                  // vi
        ldr             x1,  [x0, #8]                   // uo
        ldr             x2,  [x0, #16]                  // vo
        ldr             x0,  [x0, #0]                   // yo

        /* Precompute row-end pointer steps */
        sub             x8,  x8,  x14, lsl #_out_shift  // uo_step
        sub             x9,  x9,  x14, lsl #_out_shift  // vo_step
        sub             x10, x10, x14, lsl #_in_shift   // ui_step
        sub             x11, x11, x14, lsl #_in_shift   // vi_step
        lsl             x12, x6,  #\ss_h
        sub             x12, x12, x14, lsl #(\ss_w + _out_shift) // yo_step
        lsl             x13, x7,  #\ss_h
        sub             x13, x13, x14, lsl #(\ss_w + _in_shift)  // yi_step

1:      // .loop_v
        mov             x16, x14                        // rem = w_c
        cmp             x16, #8
        b.lt            3f

2:      // .loop_h (8 chroma pixels)
.if \in_depth == 8
        ldr             d16, [x4], #8
        ldr             d17, [x5], #8
        uxtl            v16.8h, v16.8b
        uxtl            v17.8h, v17.8b
.else
        ldr             q16, [x4], #16
        ldr             q17, [x5], #16
.endif
        sub             v16.8h, v16.8h, v2.8h           // u - uv_off_in
        sub             v17.8h, v17.8h, v2.8h           // v - uv_off_in

        /* Output U: (u*cuu + v*cuv + rnd) >> sh + uv_off_out */
        smull           v18.4s, v16.4h, v0.h[3]
        smull2          v19.4s, v16.8h, v0.h[3]
        smlal           v18.4s, v17.4h, v0.h[4]
        smlal2          v19.4s, v17.8h, v0.h[4]
        yuv2yuv_pack8   v18, v19, v4, v20, \out_depth, _sh
.if \out_depth == 8
        str             d20, [x1], #8
.else
        str             q20, [x1], #16
.endif

        /* Output V: (u*cvu + v*cvv + rnd) >> sh + uv_off_out */
        smull           v18.4s, v16.4h, v0.h[5]
        smull2          v19.4s, v16.8h, v0.h[5]
        smlal           v18.4s, v17.4h, v0.h[6]
        smlal2          v19.4s, v17.8h, v0.h[6]
        yuv2yuv_pack8   v18, v19, v4, v20, \out_depth, _sh
.if \out_depth == 8
        str             d20, [x2], #8
.else
        str             q20, [x2], #16
.endif

        /* Chroma contribution to Y: cyu*u + cyv*v */
        smull           v18.4s, v16.4h, v0.h[1]
        smull2          v19.4s, v16.8h, v0.h[1]
        smlal           v18.4s, v17.4h, v0.h[2]
        smlal2          v19.4s, v17.8h, v0.h[2]

.if \ss_w == 0
        /* 444: 8 luma pixels */
.if \in_depth == 8
        ldr             d24, [x3], #8
        uxtl            v24.8h, v24.8b
.else
        ldr             q24, [x3], #16
.endif
        sub             v24.8h, v24.8h, v1.8h
        smull           v26.4s, v24.4h, v0.h[0]
        smull2          v27.4s, v24.8h, v0.h[0]
        add             v26.4s, v26.4s, v18.4s
        add             v27.4s, v27.4s, v19.4s
        yuv2yuv_pack8   v26, v27, v3, v28, \out_depth, _sh
.if \out_depth == 8
        str             d28, [x0], #8
.else
        str             q28, [x0], #16
.endif
.else
        /* 422 / 420: duplicate uv_y horizontally into v20..v23 */
        zip1            v20.4s, v18.4s, v18.4s
        zip2            v21.4s, v18.4s, v18.4s
        zip1            v22.4s, v19.4s, v19.4s
        zip2            v23.4s, v19.4s, v19.4s

        yuv2yuv_y16_row x3, x0, \in_depth, \out_depth, _sh
.if \ss_h == 1
        add             x17, x3, x7
        add             x3,  x3, #(16 << _in_shift)
        add             x0,  x0, x6
        yuv2yuv_y16_row x17, x0, \in_depth, \out_depth, _sh
        sub             x0,  x0, x6
        add             x0,  x0, #(16 << _out_shift)
.else
        add             x3,  x3, #(16 << _in_shift)
        add             x0,  x0, #(16 << _out_shift)
.endif
.endif
        sub             x16, x16, #8
        cmp             x16, #8
        b.ge            2b

3:      // .tail_1 (1 chroma pixel per iter)
        cbz             x16, 4f
30:
.if \in_depth == 8
        ldrb            w17, [x4], #1
        dup             v16.4h, w17
        ldrb            w17, [x5], #1
        dup             v17.4h, w17
.else
        ldrh            w17, [x4], #2
        dup             v16.4h, w17
        ldrh            w17, [x5], #2
        dup             v17.4h, w17
.endif
        sub             v16.8h, v16.8h, v2.8h
        sub             v17.8h, v17.8h, v2.8h

        /* 1 U pixel */
        smull           v18.4s, v16.4h, v0.h[3]
        smlal           v18.4s, v17.4h, v0.h[4]
        srshr           v18.4s, v18.4s, #_sh
        add             v18.4s, v18.4s, v4.4s
        sqxtn           v20.4h, v18.4s
.if \out_depth == 8
        sqxtun          v20.8b, v20.8h
        str             b20, [x1], #1
.else
        smax            v20.8h, v20.8h, v5.8h
        smin            v20.8h, v20.8h, v6.8h
        str             h20, [x1], #2
.endif

        /* 1 V pixel */
        smull           v18.4s, v16.4h, v0.h[5]
        smlal           v18.4s, v17.4h, v0.h[6]
        srshr           v18.4s, v18.4s, #_sh
        add             v18.4s, v18.4s, v4.4s
        sqxtn           v20.4h, v18.4s
.if \out_depth == 8
        sqxtun          v20.8b, v20.8h
        str             b20, [x2], #1
.else
        smax            v20.8h, v20.8h, v5.8h
        smin            v20.8h, v20.8h, v6.8h
        str             h20, [x2], #2
.endif

        /* uv_y (all 4 lanes identical) */
        smull           v18.4s, v16.4h, v0.h[1]
        smlal           v18.4s, v17.4h, v0.h[2]

.if \ss_w == 0
.if \in_depth == 8
        ldrb            w17, [x3], #1
.else
        ldrh            w17, [x3], #2
.endif
        dup             v24.4h, w17
        sub             v24.8h, v24.8h, v1.8h
        smull           v26.4s, v24.4h, v0.h[0]
        add             v26.4s, v26.4s, v18.4s
        srshr           v26.4s, v26.4s, #_sh
        add             v26.4s, v26.4s, v3.4s
        sqxtn           v28.4h, v26.4s
.if \out_depth == 8
        sqxtun          v28.8b, v28.8h
        str             b28, [x0], #1
.else
        smax            v28.8h, v28.8h, v5.8h
        smin            v28.8h, v28.8h, v6.8h
        str             h28, [x0], #2
.endif
.else
        /* Row 0: 2 luma pixels */
.if \in_depth == 8
        ldr             h24, [x3]
        uxtl            v24.8h, v24.8b
.else
        ldr             s24, [x3]
.endif
        sub             v24.8h, v24.8h, v1.8h
        smull           v26.4s, v24.4h, v0.h[0]
        add             v26.4s, v26.4s, v18.4s
        srshr           v26.4s, v26.4s, #_sh
        add             v26.4s, v26.4s, v3.4s
        sqxtn           v28.4h, v26.4s
.if \out_depth == 8
        sqxtun          v28.8b, v28.8h
        str             h28, [x0]
.else
        smax            v28.8h, v28.8h, v5.8h
        smin            v28.8h, v28.8h, v6.8h
        str             s28, [x0]
.endif
.if \ss_h == 1
        /* Row 1: 2 luma pixels */
        add             x17, x3, x7
.if \in_depth == 8
        ldr             h24, [x17]
        uxtl            v24.8h, v24.8b
.else
        ldr             s24, [x17]
.endif
        sub             v24.8h, v24.8h, v1.8h
        smull           v26.4s, v24.4h, v0.h[0]
        add             v26.4s, v26.4s, v18.4s
        srshr           v26.4s, v26.4s, #_sh
        add             v26.4s, v26.4s, v3.4s
        sqxtn           v28.4h, v26.4s
        add             x17, x0, x6
.if \out_depth == 8
        sqxtun          v28.8b, v28.8h
        str             h28, [x17]
.else
        smax            v28.8h, v28.8h, v5.8h
        smin            v28.8h, v28.8h, v6.8h
        str             s28, [x17]
.endif
.endif
        add             x3, x3, #(2 << _in_shift)
        add             x0, x0, #(2 << _out_shift)
.endif
        subs            x16, x16, #1
        b.gt            30b

4:      // .next_v
        add             x0, x0, x12
        add             x1, x1, x8
        add             x2, x2, x9
        add             x3, x3, x13
        add             x4, x4, x10
        add             x5, x5, x11
        subs            w15, w15, #1
        b.gt            1b
9:
        ret
endfunc
.endm

.macro yuv2yuv_ss_fns ss_w, ss_h, ss_name
yuv2yuv_fn  8,  8, \ss_w, \ss_h, \ss_name
yuv2yuv_fn 10,  8, \ss_w, \ss_h, \ss_name
yuv2yuv_fn 12,  8, \ss_w, \ss_h, \ss_name
yuv2yuv_fn  8, 10, \ss_w, \ss_h, \ss_name
yuv2yuv_fn 10, 10, \ss_w, \ss_h, \ss_name
yuv2yuv_fn 12, 10, \ss_w, \ss_h, \ss_name
yuv2yuv_fn  8, 12, \ss_w, \ss_h, \ss_name
yuv2yuv_fn 10, 12, \ss_w, \ss_h, \ss_name
yuv2yuv_fn 12, 12, \ss_w, \ss_h, \ss_name
.endm

yuv2yuv_ss_fns 0, 0, 444
yuv2yuv_ss_fns 1, 0, 422
yuv2yuv_ss_fns 1, 1, 420
