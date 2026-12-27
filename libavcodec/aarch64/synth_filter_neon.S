/*
 * Copyright (c) 2010 Mans Rullgard <mans@mansr.com>
 * Copyright (c) 2015 Janne Grunau <janne-libav@jannau.net>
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

.macro inner_loop
        ld1             {v29.4s},  [x9],  x15
        ld1             {v28.4s},  [x8],  x15
        ld1             {v30.4s},  [x10], x15
        ld1             {v31.4s},  [x11], x15
        rev64           v28.4s, v28.4s
        ld1             {v24.4s},  [x4],  x15
        ld1             {v25.4s},  [x5],  x15
        rev64           v31.4s, v31.4s
        ld1             {v26.4s},  [x6],  x15
        fmla            v5.4s,  v25.4s, v29.4s
        ld1             {v27.4s},  [x7],  x15
        ext             v28.16b, v28.16b, v28.16b, #8
        ext             v31.16b, v31.16b, v31.16b, #8
        fmla            v6.4s,  v26.4s, v30.4s
        fmls            v4.4s,  v24.4s, v28.4s
        fmla            v7.4s,  v27.4s, v31.4s
.endm

function ff_synth_filter_float_neon, export=1
        mov             x9,  x7                 // imdct_fn parameter
        ldr             w7,  [x2]               // *synth_buf_offset
        sxtw            x7,  w7
        stp             x3,  x4,  [sp, #-64]!
        add             x1,  x1,  x7,  lsl #2   // synth_buf
        sub             w8,  w7,  #32
        stp             x5,  x1,  [sp, #16]
        and             x7,  x7,  #~63
        and             w8,  w8,  #511
        AARCH64_SIGN_LINK_REGISTER
        stp             x7,  x30, [sp, #32]
        str             w8,  [x2]
        str             s0,  [sp, #48]

        mov             x2,  x6                 // in
        mov             x3,  #4                 // sizeof(float)

        blr             x9

        ldp             x13, x9,  [sp, #16]     // out, synth_buf
        ldp             x0,  x30, [sp, #32]     // *synth_buf_offset
        AARCH64_VALIDATE_LINK_REGISTER
        ldr             s0,  [sp, #48]
        ldp             x2,  x4,  [sp], #64     // synct_buf_2, window

        add             x3,  x2,  #16*4         // synct_buf_2 + 16
        add             x14, x13, #16*4         // out + 16
        add             x8,  x9,  #12*4
        mov             x15, #64*4
        mov             x1,  #4
1:
        add             x10, x9,  #16*4         // synth_buf
        add             x11, x8,  #16*4
        add             x5,  x4,  #16*4         // window
        add             x6,  x4,  #32*4
        add             x7,  x4,  #48*4

        ld1             {v4.4s},   [x2]         // a
        ld1             {v5.4s},   [x3]         // b
        movi            v6.4s,  #0              // c
        movi            v7.4s,  #0              // d

        mov             x12, #512
2:
        sub             x12, x12, #64
        cmp             x12, x0
        inner_loop
        b.gt            2b

        sub             x8,  x8,  #512*4
        sub             x9,  x9,  #512*4
        cbz             x12, 4f
        sub             x10, x10, #512*4
        sub             x11, x11, #512*4
3:
        subs            x12, x12, #64
        inner_loop
        b.gt            3b
4:
        subs            x1,  x1,  #1
        fmul            v4.4s,  v4.4s,  v0.s[0]
        fmul            v5.4s,  v5.4s,  v0.s[0]
        st1             {v6.4s},   [x2],  #16
        st1             {v7.4s},   [x3],  #16
        st1             {v4.4s},   [x13], #16
        st1             {v5.4s},   [x14], #16
        b.le            10f

        sub             x4,  x4,  #508*4        // window
        add             x9,  x9,  #4*4          // synth_buf
        sub             x8,  x8,  #4*4          // synth_buf
        b               1b

10:
        ret
endfunc

/*
 * void ff_synth_filter_inner_float_64_neon(float *synth_buf, float synth_buf2[64],
 *                                          const float window[1024], float out[64],
 *                                          intptr_t offset, float scale)
 */
.macro inner_loop_f64
        ldp             q18, q19, [x8]
        ldp             q20, q21, [x9]
        ldp             q22, q23, [x10]
        ldp             q24, q25, [x10, #128]
        rev64           v20.4s, v20.4s
        rev64           v21.4s, v21.4s
        ext             v20.16b, v20.16b, v20.16b, #8
        ext             v21.16b, v21.16b, v21.16b, #8
        fmls            v0.4s, v22.4s, v21.4s
        fmls            v1.4s, v23.4s, v20.4s
        fmla            v2.4s, v24.4s, v18.4s
        fmla            v3.4s, v25.4s, v19.4s

        ldp             q18, q19, [x8, #128]
        ldp             q20, q21, [x9, #128]
        ldp             q22, q23, [x10, #256]
        ldp             q24, q25, [x10, #384]
        rev64           v20.4s, v20.4s
        rev64           v21.4s, v21.4s
        ext             v20.16b, v20.16b, v20.16b, #8
        ext             v21.16b, v21.16b, v21.16b, #8
        fmla            v4.4s, v22.4s, v18.4s
        fmla            v5.4s, v23.4s, v19.4s
        fmla            v6.4s, v24.4s, v21.4s
        fmla            v7.4s, v25.4s, v20.4s

        add             x8,  x8,  #512
        add             x9,  x9,  #512
        add             x10, x10, #512
.endm

function ff_synth_filter_inner_float_64_neon, export=1
        dup             v16.4s, v0.s[0]         // scale
        mov             x11, #1151
        sub             x11, x11, x4
        lsr             x4,  x11, #7            // n1 = (1024 - offset + 127) >> 7
        mov             x5,  #8
        sub             x5,  x5,  x4            // n2 = 8 - n1

        add             x6,  x0,  #24*4         // synth_buf + 24 (rev base)
        add             x14, x1,  #32*4         // synth_buf2 + 32
        add             x15, x3,  #32*4         // out + 32
        mov             x7,  #4                 // 4 * 8 = 32 floats
1:
        mov             x8,  x0
        mov             x9,  x6
        mov             x10, x2

        ldp             q0,  q1,  [x1]          // a = synth_buf2[i..i+7]
        ldp             q2,  q3,  [x14]         // b = synth_buf2[i+32..i+39]
        movi            v4.4s, #0               // c = 0
        movi            v5.4s, #0
        movi            v6.4s, #0               // d = 0
        movi            v7.4s, #0

        mov             x11, x4
2:
        inner_loop_f64
        subs            x11, x11, #1
        b.gt            2b

        cbz             x5, 4f
        sub             x8,  x8,  #4096
        sub             x9,  x9,  #4096
        mov             x11, x5
3:
        inner_loop_f64
        subs            x11, x11, #1
        b.gt            3b
4:
        fmul            v0.4s, v0.4s, v16.4s
        fmul            v1.4s, v1.4s, v16.4s
        fmul            v2.4s, v2.4s, v16.4s
        fmul            v3.4s, v3.4s, v16.4s
        stp             q0,  q1,  [x3],  #32
        stp             q2,  q3,  [x15], #32
        stp             q4,  q5,  [x1],  #32
        stp             q6,  q7,  [x14], #32

        add             x0,  x0,  #32
        sub             x6,  x6,  #32
        add             x2,  x2,  #32
        subs            x7,  x7,  #1
        b.gt            1b
        ret
endfunc

/*
 * void ff_synth_filter_inner_fixed[_64]_neon(int32_t *synth_buf, int32_t *synth_buf2,
 *                                            const int32_t *window, int32_t *out,
 *                                            intptr_t offset)
 */
.macro synth_filter_fixed_inner suffix, bands, shift
        .set B,        \bands / 2
        .set B_BYTES,  B * 4
        .set STEP,     4 * B_BYTES
        .set WRAP,     32 * B_BYTES
        .set NITERS,   B / 4

function ff_synth_filter_inner_fixed\suffix\()_neon, export=1
.if \bands == 32
        mov             x11, #575
        sub             x11, x11, x4
        lsr             x4,  x11, #6            // n1 = (512 - offset + 63) >> 6
.else
        mov             x11, #1151
        sub             x11, x11, x4
        lsr             x4,  x11, #7            // n1 = (1024 - offset + 127) >> 7
.endif
        mov             x5,  #8
        sub             x5,  x5,  x4            // n2 = 8 - n1

        add             x6,  x0,  #(B - 4)*4    // synth_buf + (B - 4) (rev base)
        add             x14, x1,  #B_BYTES      // synth_buf2 + B
        add             x15, x3,  #B_BYTES      // out + B
        mov             x7,  #NITERS
1:
        mov             x8,  x0
        mov             x9,  x6
        mov             x10, x2

        ldr             q16, [x1]               // synth_buf2[i..i+3]
        ldr             q17, [x14]              // synth_buf2[i+B..i+B+3]
        sxtl            v0.2d,  v16.2s
        sxtl2           v1.2d,  v16.4s
        sxtl            v2.2d,  v17.2s
        sxtl2           v3.2d,  v17.4s
        shl             v0.2d,  v0.2d,  #\shift
        shl             v1.2d,  v1.2d,  #\shift
        shl             v2.2d,  v2.2d,  #\shift
        shl             v3.2d,  v3.2d,  #\shift
        movi            v4.2d,  #0
        movi            v5.2d,  #0
        movi            v6.2d,  #0
        movi            v7.2d,  #0

        mov             x11, x4
2:
        ldr             q16, [x10]
        ldr             q20, [x8]
        ldr             q17, [x10, #B_BYTES]
        ldr             q21, [x9]
        rev64           v21.4s, v21.4s
        ext             v21.16b, v21.16b, v21.16b, #8
        smlal           v0.2d,  v16.2s, v20.2s
        smlal2          v1.2d,  v16.4s, v20.4s
        smlal           v2.2d,  v17.2s, v21.2s
        smlal2          v3.2d,  v17.4s, v21.4s

        ldr             q18, [x10, #(2*B_BYTES)]
        ldr             q22, [x8,  #B_BYTES]
        ldr             q19, [x10, #(3*B_BYTES)]
        ldr             q23, [x9,  #B_BYTES]
        rev64           v23.4s, v23.4s
        ext             v23.16b, v23.16b, v23.16b, #8
        smlal           v4.2d,  v18.2s, v22.2s
        smlal2          v5.2d,  v18.4s, v22.4s
        smlal           v6.2d,  v19.2s, v23.2s
        smlal2          v7.2d,  v19.4s, v23.4s

        add             x8,  x8,  #STEP
        add             x9,  x9,  #STEP
        add             x10, x10, #STEP
        subs            x11, x11, #1
        b.gt            2b

        cbz             x5, 4f
        sub             x8,  x8,  #WRAP
        sub             x9,  x9,  #WRAP
        mov             x11, x5
3:
        ldr             q16, [x10]
        ldr             q20, [x8]
        ldr             q17, [x10, #B_BYTES]
        ldr             q21, [x9]
        rev64           v21.4s, v21.4s
        ext             v21.16b, v21.16b, v21.16b, #8
        smlal           v0.2d,  v16.2s, v20.2s
        smlal2          v1.2d,  v16.4s, v20.4s
        smlal           v2.2d,  v17.2s, v21.2s
        smlal2          v3.2d,  v17.4s, v21.4s

        ldr             q18, [x10, #(2*B_BYTES)]
        ldr             q22, [x8,  #B_BYTES]
        ldr             q19, [x10, #(3*B_BYTES)]
        ldr             q23, [x9,  #B_BYTES]
        rev64           v23.4s, v23.4s
        ext             v23.16b, v23.16b, v23.16b, #8
        smlal           v4.2d,  v18.2s, v22.2s
        smlal2          v5.2d,  v18.4s, v22.4s
        smlal           v6.2d,  v19.2s, v23.2s
        smlal2          v7.2d,  v19.4s, v23.4s

        add             x8,  x8,  #STEP
        add             x9,  x9,  #STEP
        add             x10, x10, #STEP
        subs            x11, x11, #1
        b.gt            3b
4:
        sqrshrn         v16.2s, v0.2d,  #\shift
        sqrshrn2        v16.4s, v1.2d,  #\shift
        sqrshrn         v17.2s, v2.2d,  #\shift
        sqrshrn2        v17.4s, v3.2d,  #\shift
        sqshl           v16.4s, v16.4s, #8
        sqshl           v17.4s, v17.4s, #8
        sshr            v16.4s, v16.4s, #8
        sshr            v17.4s, v17.4s, #8

        rshrn           v18.2s, v4.2d,  #\shift
        rshrn2          v18.4s, v5.2d,  #\shift
        rshrn           v19.2s, v6.2d,  #\shift
        rshrn2          v19.4s, v7.2d,  #\shift

        str             q16, [x3],  #16
        str             q17, [x15], #16
        str             q18, [x1],  #16
        str             q19, [x14], #16

        add             x0,  x0,  #16
        sub             x6,  x6,  #16
        add             x2,  x2,  #16
        subs            x7,  x7,  #1
        b.gt            1b
        ret
endfunc
.endm

synth_filter_fixed_inner ,    32, 21
synth_filter_fixed_inner _64, 64, 20
