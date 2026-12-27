/* -*-arm64-*-
 * VVC AArch64 NEON filters: LMCS, ALF CC/recon, GPM, PROF, and Deblocking (LF)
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

// ALF recon_coeff_and_clip permutation tables (4 transpose_idx x 24 bytes for coeff, 16 bytes for clip)
const alf_coeff_perm0, align=4
        .byte  0,  1,  2,  3,  4,  5,  6,  7,  8,  9, 10, 11, 12, 13, 14, 15
        .byte 18, 19,  8,  9, 20, 21, 16, 17,  2,  3, 10, 11, 22, 23, 14, 15
        .byte  0,  1,  6,  7,  4,  5,  2,  3, 16, 17, 14, 15, 12, 13, 10, 11
        .byte 18, 19, 16, 17, 20, 21,  8,  9,  6,  7, 14, 15, 22, 23, 10, 11
endconst

const alf_coeff_perm1, align=4
        .byte 16, 17, 18, 19, 20, 21, 22, 23,  0,  0,  0,  0,  0,  0,  0,  0
        .byte  6,  7,  0,  1,  4,  5, 12, 13,  0,  0,  0,  0,  0,  0,  0,  0
        .byte  8,  9, 18, 19, 20, 21, 22, 23,  0,  0,  0,  0,  0,  0,  0,  0
        .byte  2,  3,  0,  1,  4,  5, 12, 13,  0,  0,  0,  0,  0,  0,  0,  0
endconst

const alf_clip_perm, align=4
        .byte  0,  1,  2,  3,  4,  5,  6,  7,  8,  9, 10, 11, 12, 13, 14, 15
        .byte  9,  4, 10,  8,  1,  5, 11,  7,  3,  0,  2,  6, 12, 13, 14, 15
        .byte  0,  3,  2,  1,  8,  7,  6,  5,  4,  9, 10, 11, 12, 13, 14, 15
        .byte  9,  8, 10,  4,  3,  7, 11,  5,  1,  0,  2,  6, 12, 13, 14, 15
endconst

const alf_clip_lo_8, align=4
        .byte 0, 32, 8, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
endconst
const alf_clip_hi_8, align=4
        .byte 1,  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
endconst
const alf_clip_lo_10, align=4
        .byte 0, 128, 32, 8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
endconst
const alf_clip_hi_10, align=4
        .byte 4,   0,  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
endconst
const alf_clip_lo_12, align=4
        .byte 0,  0, 128, 32, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
endconst
const alf_clip_hi_12, align=4
        .byte 16, 2,   0,  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
endconst

const lf_large_w3, align=4
        .word 53, 11, 6
        .word 32, 32, 4
        .word 11, 53, 2
endconst
const lf_large_w5, align=4
        .word 58,  6, 6
        .word 45, 19, 5
        .word 32, 32, 4
        .word 19, 45, 3
        .word  6, 58, 2
endconst
const lf_large_w7, align=4
        .word 59,  5, 6
        .word 50, 14, 5
        .word 41, 23, 4
        .word 32, 32, 3
        .word 23, 41, 2
        .word 14, 50, 1
        .word  5, 59, 1
endconst

const gpm_perm_p2_8, align=4
        .byte 0, 2, 4, 6, 9, 11, 13, 15
endconst
const gpm_perm_m2_8, align=4
        .byte 7, 5, 3, 1, 14, 12, 10, 8
endconst
const gpm_perm_p2_4, align=4
        .byte 0, 2, 5, 7, 0, 0, 0, 0
endconst
const gpm_perm_m2_4, align=4
        .byte 3, 1, 6, 4, 0, 0, 0, 0
endconst

/* ============================================================================
 * 1. LMCS FILTER (8/10/12-bit)
 * void ff_vvc_lmcs_filter_{8,10,12}_neon(uint8_t *dst, ptrdiff_t dst_stride,
 *                                        int width, int height, const void *lut)
 * ============================================================================ */

function ff_vvc_lmcs_filter_8_neon, export=1
        // Hold entire 256-byte LUT in caller-saved v0..v7, v16..v23!
        ldp             q0,  q1,  [x4]
        ldp             q2,  q3,  [x4, #32]
        ldp             q4,  q5,  [x4, #64]
        ldp             q6,  q7,  [x4, #96]
        ldp             q16, q17, [x4, #128]
        ldp             q18, q19, [x4, #160]
        ldp             q20, q21, [x4, #192]
        ldp             q22, q23, [x4, #224]
        movi            v28.16b, #64
1:
        mov             x5, x0
        mov             w6, w2
        cmp             w6, #16
        b.lt            3f
2:
        ldr             q24, [x5]
        tbl             v25.16b, {v0.16b, v1.16b, v2.16b, v3.16b}, v24.16b
        sub             v24.16b, v24.16b, v28.16b
        tbx             v25.16b, {v4.16b, v5.16b, v6.16b, v7.16b}, v24.16b
        sub             v24.16b, v24.16b, v28.16b
        tbx             v25.16b, {v16.16b, v17.16b, v18.16b, v19.16b}, v24.16b
        sub             v24.16b, v24.16b, v28.16b
        tbx             v25.16b, {v20.16b, v21.16b, v22.16b, v23.16b}, v24.16b
        str             q25, [x5], #16
        sub             w6, w6, #16
        cmp             w6, #16
        b.ge            2b
3:
        cmp             w6, #8
        b.lt            4f
        ldr             d24, [x5]
        tbl             v25.8b, {v0.16b, v1.16b, v2.16b, v3.16b}, v24.8b
        sub             v24.8b, v24.8b, v28.8b
        tbx             v25.8b, {v4.16b, v5.16b, v6.16b, v7.16b}, v24.8b
        sub             v24.8b, v24.8b, v28.8b
        tbx             v25.8b, {v16.16b, v17.16b, v18.16b, v19.16b}, v24.8b
        sub             v24.8b, v24.8b, v28.8b
        tbx             v25.8b, {v20.16b, v21.16b, v22.16b, v23.16b}, v24.8b
        str             d25, [x5], #8
        sub             w6, w6, #8
4:
        cbz             w6, 6f
5:
        ldrb            w7, [x5]
        ldrb            w7, [x4, x7]
        strb            w7, [x5], #1
        subs            w6, w6, #1
        b.ne            5b
6:
        add             x0, x0, x1
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc

function ff_vvc_lmcs_filter_16_neon, export=1
1:
        mov             x5, x0
        mov             w6, w2
        cmp             w6, #4
        b.lt            3f
2:
        ldrh            w7,  [x5]
        ldrh            w8,  [x5, #2]
        ldrh            w9,  [x5, #4]
        ldrh            w10, [x5, #6]
        ldrh            w7,  [x4, x7,  lsl #1]
        ldrh            w8,  [x4, x8,  lsl #1]
        ldrh            w9,  [x4, x9,  lsl #1]
        ldrh            w10, [x4, x10, lsl #1]
        strh            w7,  [x5]
        strh            w8,  [x5, #2]
        strh            w9,  [x5, #4]
        strh            w10, [x5, #6]
        add             x5, x5, #8
        sub             w6, w6, #4
        cmp             w6, #4
        b.ge            2b
3:
        cbz             w6, 5f
4:
        ldrh            w7, [x5]
        ldrh            w7, [x4, x7, lsl #1]
        strh            w7, [x5], #2
        subs            w6, w6, #1
        b.ne            4b
5:
        add             x0, x0, x1
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc

/* ============================================================================
 * 2. ALF RECON COEFF AND CLIP (8/10/12-bit)
 * void ff_vvc_alf_recon_coeff_and_clip_{8,10,12}_neon(
 *     int16_t *coeff, int16_t *clip, const int *class_idx,
 *     const int *transpose_idx, int size, const int16_t *coeff_set,
 *     const uint8_t *clip_idx_set, const uint8_t *class_to_filt)
 * ============================================================================ */

.macro alf_recon_fn bd
function ff_vvc_alf_recon_coeff_and_clip_\bd\()_neon, export=1
        cmp             w4, #0
        b.le            2f
        movrel          x8,  alf_coeff_perm0
        movrel          x9,  alf_coeff_perm1
        movrel          x10, alf_clip_perm
        movrel          x11, alf_clip_lo_\bd
        movrel          x12, alf_clip_hi_\bd
        ldr             q6, [x11]
        ldr             q7, [x12]
1:
        ldr             w11, [x2], #4           // ci
        ldr             w12, [x3], #4           // ti
        lsl             x13, x12, #4            // ti * 16

        // Coeff: load exact 24B (16 + 8) from coeff_set + c2f[ci] * 24
        ldrb            w14, [x7, x11]
        add             x14, x14, x14, lsl #1   // * 3
        add             x14, x5, x14, lsl #3    // + * 24
        ldr             q0, [x14]
        ldr             d1, [x14, #16]
        ldr             q16, [x8, x13]
        ldr             d17, [x9, x13]
        tbl             v2.16b, {v0.16b, v1.16b}, v16.16b
        tbl             v3.8b,  {v0.16b, v1.16b}, v17.8b
        str             q2, [x0], #16
        str             d3, [x0], #8

        // Clip: load exact 12B (8 + 4) from clip_idx_set + ci * 12
        add             x14, x11, x11, lsl #1   // ci * 3
        add             x14, x6, x14, lsl #2    // + ci * 12
        ldr             d0, [x14]
        ldr             s1, [x14, #8]
        ins             v0.s[2], v1.s[0]
        ldr             q18, [x10, x13]
        tbl             v0.16b, {v0.16b}, v18.16b
        tbl             v2.16b, {v6.16b}, v0.16b
        tbl             v3.16b, {v7.16b}, v0.16b
        zip1            v4.16b, v2.16b, v3.16b
        zip2            v5.16b, v2.16b, v3.16b
        str             q4, [x1], #16
        str             d5, [x1], #8

        subs            w4, w4, #1
        b.ne            1b
2:
        ret
endfunc
.endm

alf_recon_fn  8
alf_recon_fn 10
alf_recon_fn 12

/* ============================================================================
 * 3. ALF FILTER CC ROW KERNEL (8/10/12-bit)
 * void ff_vvc_alf_filter_cc_row_{8,10,12}_neon(
 *     uint8_t *dst, const uint8_t *s0, const uint8_t *s1, const uint8_t *s2,
 *     const uint8_t *s3, int width, const int16_t *filter, int hs)
 * ============================================================================ */

// Compute 8 pixels of CC-ALF given:
//   v16.8h=c (s1), v22.8h=s0, v20.8h=s1[-1], v17.8h=s1[+1],
//   v21.8h=s2[-1], v18.8h=s2, v19.8h=s2[+1], v23.8h=s3,
//   v0.8h = filter[0..6] (lanes 0..6), v28.4s = min_cc, v29.4s = max_cc, v30.8h = max_pix
.macro cc_calc8 bd
        sub             v22.8h, v22.8h, v16.8h  // s0 - c
        sub             v20.8h, v20.8h, v16.8h  // s1[-1] - c
        sub             v17.8h, v17.8h, v16.8h  // s1[+1] - c
        sub             v21.8h, v21.8h, v16.8h  // s2[-1] - c
        sub             v18.8h, v18.8h, v16.8h  // s2 - c
        sub             v19.8h, v19.8h, v16.8h  // s2[+1] - c
        sub             v23.8h, v23.8h, v16.8h  // s3 - c

        smull           v1.4s, v22.4h, v0.h[0]
        smull2          v2.4s, v22.8h, v0.h[0]
        smlal           v1.4s, v20.4h, v0.h[1]
        smlal2          v2.4s, v20.8h, v0.h[1]
        smlal           v1.4s, v17.4h, v0.h[2]
        smlal2          v2.4s, v17.8h, v0.h[2]
        smlal           v1.4s, v21.4h, v0.h[3]
        smlal2          v2.4s, v21.8h, v0.h[3]
        smlal           v1.4s, v18.4h, v0.h[4]
        smlal2          v2.4s, v18.8h, v0.h[4]
        smlal           v1.4s, v19.4h, v0.h[5]
        smlal2          v2.4s, v19.8h, v0.h[5]
        smlal           v1.4s, v23.4h, v0.h[6]
        smlal2          v2.4s, v23.8h, v0.h[6]

        srshr           v1.4s, v1.4s, #7
        srshr           v2.4s, v2.4s, #7
        smax            v1.4s, v1.4s, v28.4s
        smax            v2.4s, v2.4s, v28.4s
        smin            v1.4s, v1.4s, v29.4s
        smin            v2.4s, v2.4s, v29.4s
.if \bd == 8
        ldr             d3, [x0]
        uxtl            v3.8h, v3.8b
.else
        ldr             q3, [x0]
.endif
        uxtl            v4.4s, v3.4h
        uxtl2           v5.4s, v3.8h
        add             v1.4s, v1.4s, v4.4s
        add             v2.4s, v2.4s, v5.4s
        sqxtun          v1.4h, v1.4s
        sqxtun2         v1.8h, v2.4s
.if \bd == 8
        uqxtn           v1.8b, v1.8h
        str             d1, [x0], #8
.else
        umin            v1.8h, v1.8h, v30.8h
        str             q1, [x0], #16
.endif
.endm

.macro alf_cc_row_fn bd, max_pix, cc_min, cc_max
function ff_vvc_alf_filter_cc_row_\bd\()_neon, export=1
        ldr             q0, [x6]                // filter[0..6] (lanes 0..6, v0 in v0..v15)
        mov             w8, #\cc_min
        dup             v28.4s, w8
        mov             w8, #\cc_max
        dup             v29.4s, w8
.if \bd > 8
        mov             w8, #\max_pix
        dup             v30.8h, w8
.endif
        cbnz            w7, 10f

        // hs == 0
        cmp             w5, #8
        b.lt            20f
1:
.if \bd == 8
        ldr             d16, [x2]               // c (s1)
        ldr             d22, [x1]               // s0
        ldur            d20, [x2, #-1]          // s1[-1]
        ldur            d17, [x2, #1]           // s1[+1]
        ldur            d21, [x3, #-1]          // s2[-1]
        ldr             d18, [x3]               // s2
        ldur            d19, [x3, #1]           // s2[+1]
        ldr             d23, [x4]               // s3
        uxtl            v16.8h, v16.8b
        uxtl            v17.8h, v17.8b
        uxtl            v18.8h, v18.8b
        uxtl            v19.8h, v19.8b
        uxtl            v20.8h, v20.8b
        uxtl            v21.8h, v21.8b
        uxtl            v22.8h, v22.8b
        uxtl            v23.8h, v23.8b
        add             x1, x1, #8
        add             x2, x2, #8
        add             x3, x3, #8
        add             x4, x4, #8
.else
        ldr             q16, [x2]
        ldr             q22, [x1]
        ldur            q20, [x2, #-2]
        ldur            q17, [x2, #2]
        ldur            q21, [x3, #-2]
        ldr             q18, [x3]
        ldur            q19, [x3, #2]
        ldr             q23, [x4]
        add             x1, x1, #16
        add             x2, x2, #16
        add             x3, x3, #16
        add             x4, x4, #16
.endif
        cc_calc8        \bd
        sub             w5, w5, #8
        cmp             w5, #8
        b.ge            1b
        b               20f

10:
        // hs == 1
        cmp             w5, #8
        b.lt            20f
11:
.if \bd == 8
        sub             x8, x2, #1
        sub             x9, x3, #1
        ld2             {v16.8b, v17.8b}, [x2], #16 // s1[2x], s1[2x+1]
        ld2             {v18.8b, v19.8b}, [x3], #16 // s2[2x], s2[2x+1]
        ld2             {v20.8b, v21.8b}, [x8]      // s1[2x-1]
        ld2             {v21.8b, v22.8b}, [x9]      // s2[2x-1]
        ld2             {v22.8b, v23.8b}, [x1], #16 // s0[2x]
        ld2             {v23.8b, v24.8b}, [x4], #16 // s3[2x]
        uxtl            v16.8h, v16.8b
        uxtl            v17.8h, v17.8b
        uxtl            v18.8h, v18.8b
        uxtl            v19.8h, v19.8b
        uxtl            v20.8h, v20.8b
        uxtl            v21.8h, v21.8b
        uxtl            v22.8h, v22.8b
        uxtl            v23.8h, v23.8b
.else
        sub             x8, x2, #2
        sub             x9, x3, #2
        ld2             {v16.8h, v17.8h}, [x2], #32 // s1[2x], s1[2x+1]
        ld2             {v18.8h, v19.8h}, [x3], #32 // s2[2x], s2[2x+1]
        ld2             {v20.8h, v21.8h}, [x8]      // s1[2x-1]
        ld2             {v21.8h, v22.8h}, [x9]      // s2[2x-1]
        ld2             {v22.8h, v23.8h}, [x1], #32 // s0[2x]
        ld2             {v23.8h, v24.8h}, [x4], #32 // s3[2x]
.endif
        cc_calc8        \bd
        sub             w5, w5, #8
        cmp             w5, #8
        b.ge            11b

20:
        cbz             w5, 30f
        // Scalar tail
.if \bd == 8
        mov             x8, #1
        lsl             x8, x8, x7              // step = 1 << hs
.else
        mov             x8, #2
        lsl             x8, x8, x7              // step = 2 << hs
.endif
        mov             w13, #\cc_min
        mov             w14, #\cc_max
        mov             w15, #\max_pix
21:
.if \bd == 8
        ldrb            w9,  [x2]               // c
        ldrb            w10, [x1]               // s0
        sub             w10, w10, w9
        ldrsh           w11, [x6]
        mul             w12, w10, w11

        ldrb            w10, [x2, #-1]
        sub             w10, w10, w9
        ldrsh           w11, [x6, #2]
        madd            w12, w10, w11, w12

        ldrb            w10, [x2, #1]
        sub             w10, w10, w9
        ldrsh           w11, [x6, #4]
        madd            w12, w10, w11, w12

        ldrb            w10, [x3, #-1]
        sub             w10, w10, w9
        ldrsh           w11, [x6, #6]
        madd            w12, w10, w11, w12

        ldrb            w10, [x3]
        sub             w10, w10, w9
        ldrsh           w11, [x6, #8]
        madd            w12, w10, w11, w12

        ldrb            w10, [x3, #1]
        sub             w10, w10, w9
        ldrsh           w11, [x6, #10]
        madd            w12, w10, w11, w12

        ldrb            w10, [x4]
        sub             w10, w10, w9
        ldrsh           w11, [x6, #12]
        madd            w12, w10, w11, w12
.else
        ldrh            w9,  [x2]
        ldrh            w10, [x1]
        sub             w10, w10, w9
        ldrsh           w11, [x6]
        mul             w12, w10, w11

        ldrh            w10, [x2, #-2]
        sub             w10, w10, w9
        ldrsh           w11, [x6, #2]
        madd            w12, w10, w11, w12

        ldrh            w10, [x2, #2]
        sub             w10, w10, w9
        ldrsh           w11, [x6, #4]
        madd            w12, w10, w11, w12

        ldrh            w10, [x3, #-2]
        sub             w10, w10, w9
        ldrsh           w11, [x6, #6]
        madd            w12, w10, w11, w12

        ldrh            w10, [x3]
        sub             w10, w10, w9
        ldrsh           w11, [x6, #8]
        madd            w12, w10, w11, w12

        ldrh            w10, [x3, #2]
        sub             w10, w10, w9
        ldrsh           w11, [x6, #10]
        madd            w12, w10, w11, w12

        ldrh            w10, [x4]
        sub             w10, w10, w9
        ldrsh           w11, [x6, #12]
        madd            w12, w10, w11, w12
.endif
        add             w12, w12, #64
        asr             w12, w12, #7
        cmp             w12, w13
        csel            w12, w13, w12, lt
        cmp             w12, w14
        csel            w12, w14, w12, gt
.if \bd == 8
        ldrb            w10, [x0]
        add             w12, w12, w10
        cmp             w12, #0
        csel            w12, wzr, w12, lt
        cmp             w12, w15
        csel            w12, w15, w12, gt
        strb            w12, [x0], #1
.else
        ldrh            w10, [x0]
        add             w12, w12, w10
        cmp             w12, #0
        csel            w12, wzr, w12, lt
        cmp             w12, w15
        csel            w12, w15, w12, gt
        strh            w12, [x0], #2
.endif
        add             x1, x1, x8
        add             x2, x2, x8
        add             x3, x3, x8
        add             x4, x4, x8
        subs            w5, w5, #1
        b.ne            21b
30:
        ret
endfunc
.endm

alf_cc_row_fn  8,  255,  -128,  127
alf_cc_row_fn 10, 1023,  -512,  511
alf_cc_row_fn 12, 4095, -2048, 2047

/* ============================================================================
 * 4. INTER PUT_GPM (8/10/12-bit)
 * void ff_vvc_put_gpm_{8,10,12}_neon(
 *     uint8_t *dst, ptrdiff_t dst_stride, intptr_t dim,
 *     const int16_t *src0, const int16_t *src1,
 *     const uint8_t *weights, intptr_t step_xy)
 * ============================================================================ */

.macro put_gpm_fn bd, shift, max_pix
function ff_vvc_put_gpm_\bd\()_neon, export=1
        and             w7, w2, #0xffff         // w
        lsr             w8, w2, #16             // h
        and             w9, w6, #3              // sx_code: 0=+1, 1=+2, 2=-1, 3=-2
        asr             x10, x6, #2             // step_y
        movi            v7.8h, #8
.if \bd > 8
        mov             w11, #\max_pix
        dup             v6.8h, w11
.endif
        cmp             w7, #8
        b.lt            10f
        movrel          x16, gpm_perm_p2_8
        movrel          x17, gpm_perm_m2_8
        ldr             d16, [x16]
        ldr             d17, [x17]
1:
        mov             x11, x0
        mov             x12, x3
        mov             x13, x4
        mov             x14, x5
        mov             w15, w7
2:
        ldr             q0, [x12], #16          // src0[0..7]
        ldr             q1, [x13], #16          // src1[0..7]
        cbnz            w9, 3f
        ldr             d2, [x14], #8
        b               6f
3:
        cmp             w9, #1
        b.ne            4f
        ldr             d2, [x14]
        ldur            d3, [x14, #7]
        add             x14, x14, #16
        ins             v2.d[1], v3.d[0]
        tbl             v2.8b, {v2.16b}, v16.8b
        b               6f
4:
        cmp             w9, #2
        b.ne            5f
        sub             x14, x14, #8
        ldur            d2, [x14, #1]
        rev64           v2.8b, v2.8b
        b               6f
5:
        sub             x14, x14, #16
        ldur            d2, [x14, #9]
        ldur            d3, [x14, #2]
        ins             v2.d[1], v3.d[0]
        tbl             v2.8b, {v2.16b}, v17.8b
6:
        uxtl            v2.8h, v2.8b            // w[0..7]
        sub             v3.8h, v7.8h, v2.8h     // 8 - w[0..7]
        smull           v4.4s, v0.4h, v2.4h
        smull2          v5.4s, v0.8h, v2.8h
        smlal           v4.4s, v1.4h, v3.4h
        smlal2          v5.4s, v1.8h, v3.8h
        srshr           v4.4s, v4.4s, #\shift
        srshr           v5.4s, v5.4s, #\shift
        sqxtun          v4.4h, v4.4s
        sqxtun2         v4.8h, v5.4s
.if \bd == 8
        uqxtn           v4.8b, v4.8h
        str             d4, [x11], #8
.else
        umin            v4.8h, v4.8h, v6.8h
        str             q4, [x11], #16
.endif
        subs            w15, w15, #8
        b.ne            2b
        add             x0, x0, x1
        add             x3, x3, #256
        add             x4, x4, #256
        add             x5, x5, x10
        subs            w8, w8, #1
        b.ne            1b
        ret

10:
        cmp             w7, #4
        b.ne            20f
        movrel          x16, gpm_perm_p2_4
        movrel          x17, gpm_perm_m2_4
        ldr             d16, [x16]
        ldr             d17, [x17]
11:
        ldr             d0, [x3]
        ldr             d1, [x4]
        cbnz            w9, 12f
        ldr             s2, [x5]
        b               15f
12:
        cmp             w9, #1
        b.ne            13f
        ldr             s2, [x5]
        ldur            s3, [x5, #3]
        ins             v2.s[1], v3.s[0]
        tbl             v2.8b, {v2.16b}, v16.8b
        b               15f
13:
        cmp             w9, #2
        b.ne            14f
        ldur            s2, [x5, #-3]
        rev32           v2.8b, v2.8b
        b               15f
14:
        ldur            s2, [x5, #-3]
        ldur            s3, [x5, #-6]
        ins             v2.s[1], v3.s[0]
        tbl             v2.8b, {v2.16b}, v17.8b
15:
        uxtl            v2.8h, v2.8b
        sub             v3.4h, v7.4h, v2.4h
        smull           v4.4s, v0.4h, v2.4h
        smlal           v4.4s, v1.4h, v3.4h
        srshr           v4.4s, v4.4s, #\shift
        sqxtun          v4.4h, v4.4s
.if \bd == 8
        uqxtn           v4.8b, v4.8h
        str             s4, [x0]
.else
        umin            v4.4h, v4.4h, v6.4h
        str             d4, [x0]
.endif
        add             x0, x0, x1
        add             x3, x3, #256
        add             x4, x4, #256
        add             x5, x5, x10
        subs            w8, w8, #1
        b.ne            11b
        ret

20:
        // w == 2 scalar (decode signed step_x from sx_code into x9)
        and             x14, x9, #1
        add             x14, x14, #1            // 1 or 2
        tbz             w9, #1, 200f
        neg             x14, x14                // -1 or -2
200:
        mov             x9, x14
        mov             w15, #\max_pix
21:
        mov             x11, #0
22:
        ldrsh           w12, [x3, x11, lsl #1]
        ldrsh           w13, [x4, x11, lsl #1]
        mul             x14, x11, x9
        ldrb            w14, [x5, x14]
        mul             w12, w12, w14
        mov             w6, #8
        sub             w14, w6, w14
        madd            w12, w13, w14, w12
        add             w12, w12, #(1 << (\shift - 1))
        asr             w12, w12, #\shift
        cmp             w12, #0
        csel            w12, wzr, w12, lt
        cmp             w12, w15
        csel            w12, w15, w12, gt
.if \bd == 8
        strb            w12, [x0, x11]
.else
        strh            w12, [x0, x11, lsl #1]
.endif
        add             x11, x11, #1
        cmp             w11, w7
        b.lt            22b
        add             x0, x0, x1
        add             x3, x3, #256
        add             x4, x4, #256
        add             x5, x5, x10
        subs            w8, w8, #1
        b.ne            21b
        ret
endfunc
.endm

put_gpm_fn  8, 9,  255
put_gpm_fn 10, 7, 1023
put_gpm_fn 12, 5, 4095

/* ============================================================================
 * 5. INTER APPLY_PROF / APPLY_PROF_UNI / APPLY_PROF_UNI_W (4x4 fixed block)
 * ============================================================================ */

// Compute 2 rows (8 samples) into v0.4s (row r) and v1.4s (row r+1)
// Inputs: src_r=x2 (or x1 for apply_prof), dmx=x3/x2, dmy=x4/x3
// Assumes v28.4s = -8192, v29.4s = 8191. Clobbers v0..v7, v16..v19.
.macro prof_calc_2rows psrc, pdmx, pdmy
        add             x9, \psrc, #256
        ldur            d0, [\psrc, #-2]
        ldur            d1, [x9, #-2]
        ldur            d2, [\psrc, #2]
        ldur            d3, [x9, #2]
        ins             v0.d[1], v1.d[0]        // p[-1] rows r, r+1
        ins             v2.d[1], v3.d[0]        // p[+1] rows r, r+1
        sshr            v0.8h, v0.8h, #6
        sshr            v2.8h, v2.8h, #6
        sub             v2.8h, v2.8h, v0.8h     // gh[0..7]

        sub             x9, \psrc, #256
        ldr             d4, [x9]                // row r-1
        ldr             d5, [\psrc]             // row r
        ldr             d6, [\psrc, #256]       // row r+1
        ldr             d7, [\psrc, #512]       // row r+2
        mov             v16.16b, v5.16b
        ins             v16.d[1], v6.d[0]       // src_cur[0..7]
        ins             v4.d[1], v5.d[0]        // p_up[0..7]
        ins             v6.d[1], v7.d[0]        // p_dn[0..7]
        sshr            v4.8h, v4.8h, #6
        sshr            v6.8h, v6.8h, #6
        sub             v3.8h, v6.8h, v4.8h     // gv[0..7]

        ldr             q4, [\pdmx]             // dmx[0..7]
        ldr             q5, [\pdmy]             // dmy[0..7]
        smull           v0.4s, v2.4h, v4.4h
        smull2          v1.4s, v2.8h, v4.8h
        smlal           v0.4s, v3.4h, v5.4h
        smlal2          v1.4s, v3.8h, v5.8h
        smax            v0.4s, v0.4s, v28.4s
        smax            v1.4s, v1.4s, v28.4s
        smin            v0.4s, v0.4s, v29.4s
        smin            v1.4s, v1.4s, v29.4s
        sxtl            v17.4s, v16.4h
        sxtl2           v18.4s, v16.8h
        add             v0.4s, v0.4s, v17.4s
        add             v1.4s, v1.4s, v18.4s
.endm

function ff_vvc_apply_prof_neon, export=1
        mov             w8, #-8192
        dup             v28.4s, w8
        mov             w8, #8191
        dup             v29.4s, w8

        prof_calc_2rows x1, x2, x3
        xtn             v0.4h, v0.4s
        xtn             v1.4h, v1.4s
        str             d0, [x0]
        str             d1, [x0, #256]

        add             x1, x1, #512
        add             x2, x2, #16
        add             x3, x3, #16
        prof_calc_2rows x1, x2, x3
        xtn             v0.4h, v0.4s
        xtn             v1.4h, v1.4s
        str             d0, [x0, #512]
        str             d1, [x0, #768]
        ret
endfunc

.macro apply_prof_uni_fn bd, shift, max_pix
function ff_vvc_apply_prof_uni_\bd\()_neon, export=1
        mov             w8, #-8192
        dup             v28.4s, w8
        mov             w8, #8191
        dup             v29.4s, w8
.if \bd > 8
        mov             w8, #\max_pix
        dup             v30.4h, w8
.endif
        .rept 2
        prof_calc_2rows x2, x3, x4
        srshr           v0.4s, v0.4s, #\shift
        srshr           v1.4s, v1.4s, #\shift
        sqxtun          v0.4h, v0.4s
        sqxtun          v1.4h, v1.4s
.if \bd == 8
        uqxtn           v0.8b, v0.8h
        uqxtn           v1.8b, v1.8h
        str             s0, [x0]
        str             s1, [x0, x1]
.else
        umin            v0.4h, v0.4h, v30.4h
        umin            v1.4h, v1.4h, v30.4h
        str             d0, [x0]
        str             d1, [x0, x1]
.endif
        add             x0, x0, x1, lsl #1
        add             x2, x2, #512
        add             x3, x3, #16
        add             x4, x4, #16
        .endr
        ret
endfunc
.endm

apply_prof_uni_fn  8, 6,  255
apply_prof_uni_fn 10, 4, 1023
apply_prof_uni_fn 12, 2, 4095

// void ff_vvc_apply_prof_uni_w_{8,10,12}_neon(uint8_t *dst, ptrdiff_t dst_stride,
//     const int16_t *src, const int16_t *dmx, const int16_t *dmy,
//     int64_t wx_ox, int shift)
.macro apply_prof_uni_w_fn bd, max_pix
function ff_vvc_apply_prof_uni_w_\bd\()_neon, export=1
        mov             w8, #-8192
        dup             v28.4s, w8
        mov             w8, #8191
        dup             v29.4s, w8
        dup             v24.4s, w5              // wx
        asr             x8, x5, #32
        dup             v25.4s, w8              // ox
        sub             w8, w6, #1
        mov             w10, #1
        lsl             w10, w10, w8
        dup             v26.4s, w10             // offset = 1 << (shift - 1)
        neg             w8, w6
        dup             v27.4s, w8              // -shift
.if \bd > 8
        mov             w8, #\max_pix
        dup             v30.4h, w8
.endif
        .rept 2
        prof_calc_2rows x2, x3, x4
        mul             v0.4s, v0.4s, v24.4s
        mul             v1.4s, v1.4s, v24.4s
        add             v0.4s, v0.4s, v26.4s
        add             v1.4s, v1.4s, v26.4s
        sshl            v0.4s, v0.4s, v27.4s
        sshl            v1.4s, v1.4s, v27.4s
        add             v0.4s, v0.4s, v25.4s
        add             v1.4s, v1.4s, v25.4s
        sqxtun          v0.4h, v0.4s
        sqxtun          v1.4h, v1.4s
.if \bd == 8
        uqxtn           v0.8b, v0.8h
        uqxtn           v1.8b, v1.8h
        str             s0, [x0]
        str             s1, [x0, x1]
.else
        umin            v0.4h, v0.4h, v30.4h
        umin            v1.4h, v1.4h, v30.4h
        str             d0, [x0]
        str             d1, [x0, x1]
.endif
        add             x0, x0, x1, lsl #1
        add             x2, x2, #512
        add             x3, x3, #16
        add             x4, x4, #16
        .endr
        ret
endfunc
.endm

apply_prof_uni_w_fn  8,  255
apply_prof_uni_w_fn 10, 1023
apply_prof_uni_w_fn 12, 4095

/* ============================================================================
 * 6. DEBLOCKING LOOP FILTER KERNELS (LUMA & CHROMA, H & V, 8/10/12-bit)
 * ============================================================================ */

.macro lf_load4 vdst, ptr, bpc
.if \bpc == 8
        ldr             s\vdst, [\ptr]
        uxtl            v\vdst\().8h, v\vdst\().8b
        uxtl            v\vdst\().4s, v\vdst\().4h
.else
        ldr             d\vdst, [\ptr]
        uxtl            v\vdst\().4s, v\vdst\().4h
.endif
.endm

.macro lf_store4 vsrc, ptr, bpc
.if \bpc == 8
        xtn             v\vsrc\().4h, v\vsrc\().4s
        xtn             v\vsrc\().8b, v\vsrc\().8h
        str             s\vsrc, [\ptr]
.else
        xtn             v\vsrc\().4h, v\vsrc\().4s
        str             d\vsrc, [\ptr]
.endif
.endm

.macro lf_load2 vdst, ptr, bpc
.if \bpc == 8
        ldrh            w15, [\ptr]
        fmov            s\vdst, w15
        uxtl            v\vdst\().8h, v\vdst\().8b
        uxtl            v\vdst\().4s, v\vdst\().4h
.else
        ldr             s\vdst, [\ptr]
        uxtl            v\vdst\().4s, v\vdst\().4h
.endif
.endm

.macro lf_store2 vsrc, ptr, bpc
.if \bpc == 8
        xtn             v\vsrc\().4h, v\vsrc\().4s
        xtn             v\vsrc\().8b, v\vsrc\().8h
        st1             {v\vsrc\().h}[0], [\ptr]
.else
        xtn             v\vsrc\().4h, v\vsrc\().4s
        str             s\vsrc, [\ptr]
.endif
.endm

// Store 2 rows of 2 pixels from vsrc.4s = [r0_a, r0_b, r1_a, r1_b]
.macro lf_store2_pair vsrc, ptr0, ptr1, bpc
.if \bpc == 8
        xtn             v\vsrc\().4h, v\vsrc\().4s
        xtn             v\vsrc\().8b, v\vsrc\().8h
        st1             {v\vsrc\().h}[0], [\ptr0]
        st1             {v\vsrc\().h}[1], [\ptr1]
.else
        xtn             v\vsrc\().4h, v\vsrc\().4s
        st1             {v\vsrc\().s}[0], [\ptr0]
        st1             {v\vsrc\().s}[1], [\ptr1]
.endif
.endm

// In-place 4x4 transpose of 4 vectors (4s) using tmp t0, t1, t2, t3
.macro trn4x4s a, b, c, d, t0, t1, t2, t3
        trn1            \t0\().4s, \a\().4s, \b\().4s
        trn2            \t1\().4s, \a\().4s, \b\().4s
        trn1            \t2\().4s, \c\().4s, \d\().4s
        trn2            \t3\().4s, \c\().4s, \d\().4s
        trn1            \a\().2d,  \t0\().2d, \t2\().2d
        trn1            \b\().2d,  \t1\().2d, \t3\().2d
        trn2            \c\().2d,  \t0\().2d, \t2\().2d
        trn2            \d\().2d,  \t1\().2d, \t3\().2d
.endm

// Strong luma filter core:
// v0..v7 = p3,p2,p1,p0,q0,q1,q2,q3; v16=tc, v17=2*tc, v18=3*tc
// v19=-tc, v20=-2*tc, v21=-3*tc
// Outputs P: v22=P0, v23=P1, v24=P2; Q: v25=Q0, v26=Q1, v27=Q2
.macro lf_luma_strong_p
        add             v22.4s, v2.4s, v3.4s
        add             v22.4s, v22.4s, v4.4s
        add             v22.4s, v22.4s, v22.4s
        add             v22.4s, v22.4s, v1.4s
        add             v22.4s, v22.4s, v5.4s
        srshr           v22.4s, v22.4s, #3
        sub             v22.4s, v22.4s, v3.4s
        smax            v22.4s, v22.4s, v21.4s
        smin            v22.4s, v22.4s, v18.4s
        add             v22.4s, v22.4s, v3.4s

        add             v23.4s, v1.4s, v2.4s
        add             v23.4s, v23.4s, v3.4s
        add             v23.4s, v23.4s, v4.4s
        srshr           v23.4s, v23.4s, #2
        sub             v23.4s, v23.4s, v2.4s
        smax            v23.4s, v23.4s, v20.4s
        smin            v23.4s, v23.4s, v17.4s
        add             v23.4s, v23.4s, v2.4s

        add             v24.4s, v0.4s, v1.4s
        add             v24.4s, v24.4s, v24.4s
        add             v24.4s, v24.4s, v1.4s
        add             v24.4s, v24.4s, v2.4s
        add             v24.4s, v24.4s, v3.4s
        add             v24.4s, v24.4s, v4.4s
        srshr           v24.4s, v24.4s, #3
        sub             v24.4s, v24.4s, v1.4s
        smax            v24.4s, v24.4s, v19.4s
        smin            v24.4s, v24.4s, v16.4s
        add             v24.4s, v24.4s, v1.4s
.endm

.macro lf_luma_strong_q
        add             v25.4s, v3.4s, v4.4s
        add             v25.4s, v25.4s, v5.4s
        add             v25.4s, v25.4s, v25.4s
        add             v25.4s, v25.4s, v2.4s
        add             v25.4s, v25.4s, v6.4s
        srshr           v25.4s, v25.4s, #3
        sub             v25.4s, v25.4s, v4.4s
        smax            v25.4s, v25.4s, v21.4s
        smin            v25.4s, v25.4s, v18.4s
        add             v25.4s, v25.4s, v4.4s

        add             v26.4s, v3.4s, v4.4s
        add             v26.4s, v26.4s, v5.4s
        add             v26.4s, v26.4s, v6.4s
        srshr           v26.4s, v26.4s, #2
        sub             v26.4s, v26.4s, v5.4s
        smax            v26.4s, v26.4s, v20.4s
        smin            v26.4s, v26.4s, v17.4s
        add             v26.4s, v26.4s, v5.4s

        add             v27.4s, v7.4s, v6.4s
        add             v27.4s, v27.4s, v27.4s
        add             v27.4s, v27.4s, v6.4s
        add             v27.4s, v27.4s, v5.4s
        add             v27.4s, v27.4s, v4.4s
        add             v27.4s, v27.4s, v3.4s
        srshr           v27.4s, v27.4s, #3
        sub             v27.4s, v27.4s, v6.4s
        smax            v27.4s, v27.4s, v19.4s
        smin            v27.4s, v27.4s, v16.4s
        add             v27.4s, v27.4s, v6.4s
.endm

.macro lf_luma_strong_h_fn bpc
function ff_vvc_lf_luma_strong_h_\bpc\()_neon, export=1
        dup             v16.4s, w2
        add             v17.4s, v16.4s, v16.4s
        add             v18.4s, v17.4s, v16.4s
        neg             v19.4s, v16.4s
        neg             v20.4s, v17.4s
        neg             v21.4s, v18.4s

        sub             x4, x0, x1              // P0
        sub             x5, x4, x1              // P1
        sub             x6, x5, x1              // P2
        sub             x7, x6, x1              // P3
        add             x8, x0, x1              // Q1
        add             x9, x8, x1              // Q2
        add             x10, x9, x1             // Q3

        lf_load4        0, x7, \bpc
        lf_load4        1, x6, \bpc
        lf_load4        2, x5, \bpc
        lf_load4        3, x4, \bpc
        lf_load4        4, x0, \bpc
        lf_load4        5, x8, \bpc
        lf_load4        6, x9, \bpc
        lf_load4        7, x10, \bpc

        tbnz            w3, #0, 1f
        lf_luma_strong_p
        lf_store4       22, x4, \bpc
        lf_store4       23, x5, \bpc
        lf_store4       24, x6, \bpc
1:
        tbnz            w3, #1, 2f
        lf_luma_strong_q
        lf_store4       25, x0, \bpc
        lf_store4       26, x8, \bpc
        lf_store4       27, x9, \bpc
2:
        ret
endfunc
.endm

lf_luma_strong_h_fn  8
lf_luma_strong_h_fn 16

.macro lf_luma_strong_v_fn bpc, px
function ff_vvc_lf_luma_strong_v_\bpc\()_neon, export=1
        dup             v16.4s, w2
        add             v17.4s, v16.4s, v16.4s
        add             v18.4s, v17.4s, v16.4s
        neg             v19.4s, v16.4s
        neg             v20.4s, v17.4s
        neg             v21.4s, v18.4s

        add             x4, x0, x1
        add             x5, x4, x1
        add             x6, x5, x1
        sub             x7, x0, #(4 * \px)
        sub             x8, x4, #(4 * \px)
        sub             x9, x5, #(4 * \px)
        sub             x10, x6, #(4 * \px)

        lf_load4        0, x7, \bpc
        lf_load4        1, x8, \bpc
        lf_load4        2, x9, \bpc
        lf_load4        3, x10, \bpc
        trn4x4s         v0, v1, v2, v3, v28, v29, v30, v31

        lf_load4        4, x0, \bpc
        lf_load4        5, x4, \bpc
        lf_load4        6, x5, \bpc
        lf_load4        7, x6, \bpc
        trn4x4s         v4, v5, v6, v7, v28, v29, v30, v31

        tbnz            w3, #0, 1f
        lf_luma_strong_p
        mov             v25.16b, v0.16b
        trn4x4s         v25, v24, v23, v22, v28, v29, v30, v31
        lf_store4       25, x7, \bpc
        lf_store4       24, x8, \bpc
        lf_store4       23, x9, \bpc
        lf_store4       22, x10, \bpc
1:
        tbnz            w3, #1, 2f
        lf_luma_strong_q
        mov             v24.16b, v7.16b
        trn4x4s         v25, v26, v27, v24, v28, v29, v30, v31
        lf_store4       25, x0, \bpc
        lf_store4       26, x4, \bpc
        lf_store4       27, x5, \bpc
        lf_store4       24, x6, \bpc
2:
        ret
endfunc
.endm

lf_luma_strong_v_fn  8, 1
lf_luma_strong_v_fn 16, 2

// Weak luma core:
// v1=p2, v2=p1, v3=p0, v4=q0, v5=q1, v6=q2
// v16=tc, v17=tc>>1, v18=10*tc, v19=max_pix, v20=0, w3=flags
.macro lf_luma_weak_core
        sub             v0.4s, v4.4s, v3.4s     // q0 - p0
        shl             v21.4s, v0.4s, #3
        add             v21.4s, v21.4s, v0.4s   // 9*(q0 - p0)
        sub             v22.4s, v5.4s, v2.4s    // q1 - p1
        add             v23.4s, v22.4s, v22.4s
        add             v23.4s, v23.4s, v22.4s  // 3*(q1 - p1)
        sub             v21.4s, v21.4s, v23.4s
        srshr           v21.4s, v21.4s, #4      // delta0

        abs             v22.4s, v21.4s
        cmgt            v22.4s, v18.4s, v22.4s  // mask: 10*tc > |delta0|

        neg             v23.4s, v16.4s          // -tc
        smax            v21.4s, v21.4s, v23.4s
        smin            v21.4s, v21.4s, v16.4s
        and             v21.16b, v21.16b, v22.16b

        tbnz            w3, #0, 51f
        mov             v0.16b, v3.16b          // save orig p0
        add             v3.4s, v3.4s, v21.4s
        smax            v3.4s, v3.4s, v20.4s
        smin            v3.4s, v3.4s, v19.4s    // new P0
        tbz             w3, #2, 51f
        add             v24.4s, v1.4s, v0.4s
        srshr           v24.4s, v24.4s, #1
        sub             v24.4s, v24.4s, v2.4s
        add             v24.4s, v24.4s, v21.4s
        sshr            v24.4s, v24.4s, #1
        neg             v25.4s, v17.4s
        smax            v24.4s, v24.4s, v25.4s
        smin            v24.4s, v24.4s, v17.4s
        and             v24.16b, v24.16b, v22.16b
        add             v2.4s, v2.4s, v24.4s
        smax            v2.4s, v2.4s, v20.4s
        smin            v2.4s, v2.4s, v19.4s    // new P1
51:
        tbnz            w3, #1, 52f
        mov             v0.16b, v4.16b          // save orig q0
        sub             v4.4s, v4.4s, v21.4s
        smax            v4.4s, v4.4s, v20.4s
        smin            v4.4s, v4.4s, v19.4s    // new Q0
        tbz             w3, #3, 52f
        add             v24.4s, v6.4s, v0.4s
        srshr           v24.4s, v24.4s, #1
        sub             v24.4s, v24.4s, v5.4s
        sub             v24.4s, v24.4s, v21.4s
        sshr            v24.4s, v24.4s, #1
        neg             v25.4s, v17.4s
        smax            v24.4s, v24.4s, v25.4s
        smin            v24.4s, v24.4s, v17.4s
        and             v24.16b, v24.16b, v22.16b
        add             v5.4s, v5.4s, v24.4s
        smax            v5.4s, v5.4s, v20.4s
        smin            v5.4s, v5.4s, v19.4s    // new Q1
52:
.endm

.macro lf_luma_weak_h_fn bd, bpc, max_pix
function ff_vvc_lf_luma_weak_h_\bd\()_neon, export=1
        dup             v16.4s, w2
        sshr            v17.4s, v16.4s, #1
        add             w4, w2, w2, lsl #2
        lsl             w4, w4, #1
        dup             v18.4s, w4              // 10 * tc
        mov             w4, #\max_pix
        dup             v19.4s, w4
        movi            v20.4s, #0

        sub             x4, x0, x1              // P0
        sub             x5, x4, x1              // P1
        sub             x6, x5, x1              // P2
        add             x7, x0, x1              // Q1
        add             x8, x7, x1              // Q2

        lf_load4        1, x6, \bpc
        lf_load4        2, x5, \bpc
        lf_load4        3, x4, \bpc
        lf_load4        4, x0, \bpc
        lf_load4        5, x7, \bpc
        lf_load4        6, x8, \bpc

        lf_luma_weak_core

        tbnz            w3, #0, 1f
        lf_store4       3, x4, \bpc
        tbz             w3, #2, 1f
        lf_store4       2, x5, \bpc
1:
        tbnz            w3, #1, 2f
        lf_store4       4, x0, \bpc
        tbz             w3, #3, 2f
        lf_store4       5, x7, \bpc
2:
        ret
endfunc
.endm

lf_luma_weak_h_fn  8,  8,  255
lf_luma_weak_h_fn 10, 16, 1023
lf_luma_weak_h_fn 12, 16, 4095

.macro lf_luma_weak_v_fn bd, bpc, px, max_pix
function ff_vvc_lf_luma_weak_v_\bd\()_neon, export=1
        dup             v16.4s, w2
        sshr            v17.4s, v16.4s, #1
        add             w4, w2, w2, lsl #2
        lsl             w4, w4, #1
        dup             v18.4s, w4
        mov             w4, #\max_pix
        dup             v19.4s, w4
        movi            v20.4s, #0

        add             x4, x0, x1
        add             x5, x4, x1
        add             x6, x5, x1
        sub             x7, x0, #(3 * \px)
        sub             x8, x4, #(3 * \px)
        sub             x9, x5, #(3 * \px)
        sub             x10, x6, #(3 * \px)

        lf_load4        1, x7, \bpc
        lf_load4        2, x8, \bpc
        lf_load4        3, x9, \bpc
        lf_load4        4, x10, \bpc
        trn4x4s         v1, v2, v3, v4, v28, v29, v30, v31

        add             x11, x0, #\px
        add             x12, x4, #\px
        add             x13, x5, #\px
        add             x14, x6, #\px
        lf_load2        5, x11, \bpc
        lf_load2        6, x12, \bpc
        lf_load2        26, x13, \bpc
        lf_load2        27, x14, \bpc
        trn1            v28.4s, v5.4s, v6.4s
        trn2            v29.4s, v5.4s, v6.4s
        trn1            v30.4s, v26.4s, v27.4s
        trn2            v31.4s, v26.4s, v27.4s
        trn1            v5.2d, v28.2d, v30.2d   // q1[0..3]
        trn1            v6.2d, v29.2d, v31.2d   // q2[0..3]

        lf_luma_weak_core

        tbnz            w3, #0, 1f
        zip1            v28.4s, v2.4s, v3.4s    // r0_p1, r0_p0, r1_p1, r1_p0
        zip2            v29.4s, v2.4s, v3.4s    // r2_p1, r2_p0, r3_p1, r3_p0
        sub             x7, x0, #(2 * \px)
        sub             x8, x4, #(2 * \px)
        sub             x9, x5, #(2 * \px)
        sub             x10, x6, #(2 * \px)
        lf_store2_pair  28, x7, x8, \bpc
        lf_store2_pair  29, x9, x10, \bpc
1:
        tbnz            w3, #1, 2f
        zip1            v28.4s, v4.4s, v5.4s
        zip2            v29.4s, v4.4s, v5.4s
        lf_store2_pair  28, x0, x4, \bpc
        lf_store2_pair  29, x5, x6, \bpc
2:
        ret
endfunc
.endm

lf_luma_weak_v_fn  8,  8, 1,  255
lf_luma_weak_v_fn 10, 16, 2, 1023
lf_luma_weak_v_fn 12, 16, 2, 4095

// Large luma core on stack [sp + 0..255]:
//   [sp + (7-k)*16] = P(k), [sp + (8+k)*16] = Q(k)
// Inputs: w2=tc, w3=flags, w4=mp, w5=mq. Clobbers v0..v7, v16..v23, x11..x15.
.macro lf_luma_large_core
        cmp             w4, #5
        b.ne            60f
        cmp             w5, #5
        b.ne            60f
        // (5, 5)
        ldp             q0, q1, [sp, #80]       // p2, p1
        ldp             q2, q3, [sp, #112]      // p0, q0
        ldp             q4, q5, [sp, #144]      // q1, q2
        add             v0.4s, v0.4s, v1.4s
        add             v2.4s, v2.4s, v3.4s
        add             v4.4s, v4.4s, v5.4s
        add             v0.4s, v0.4s, v2.4s
        add             v0.4s, v0.4s, v4.4s
        add             v0.4s, v0.4s, v0.4s     // 2*(p2+p1+p0+q0+q1+q2)
        ldp             q1, q2, [sp, #48]       // p4, p3
        ldp             q3, q4, [sp, #176]      // q3, q4
        add             v1.4s, v1.4s, v2.4s
        add             v3.4s, v3.4s, v4.4s
        add             v0.4s, v0.4s, v1.4s
        add             v0.4s, v0.4s, v3.4s
        srshr           v0.4s, v0.4s, #4
        b               65f
60:
        cmp             w4, w5
        b.ne            61f
        // (7, 7)
        ldp             q0, q1, [sp, #112]      // p0, q0
        add             v0.4s, v0.4s, v1.4s
        add             v0.4s, v0.4s, v0.4s
        ldp             q1, q2, [sp, #16]       // p6, p5
        ldp             q3, q4, [sp, #48]       // p4, p3
        ldp             q5, q6, [sp, #80]       // p2, p1
        add             v1.4s, v1.4s, v2.4s
        add             v3.4s, v3.4s, v4.4s
        add             v5.4s, v5.4s, v6.4s
        add             v0.4s, v0.4s, v1.4s
        add             v0.4s, v0.4s, v3.4s
        add             v0.4s, v0.4s, v5.4s
        ldp             q1, q2, [sp, #144]      // q1, q2
        ldp             q3, q4, [sp, #176]      // q3, q4
        ldp             q5, q6, [sp, #208]      // q5, q6
        add             v1.4s, v1.4s, v2.4s
        add             v3.4s, v3.4s, v4.4s
        add             v5.4s, v5.4s, v6.4s
        add             v0.4s, v0.4s, v1.4s
        add             v0.4s, v0.4s, v3.4s
        add             v0.4s, v0.4s, v5.4s
        srshr           v0.4s, v0.4s, #4
        b               65f
61:
        add             w11, w4, w5
        cmp             w11, #12
        b.ne            62f
        // (5, 7) or (7, 5)
        ldp             q0, q1, [sp, #96]       // p1, p0
        ldp             q2, q3, [sp, #128]      // q0, q1
        add             v0.4s, v0.4s, v1.4s
        add             v2.4s, v2.4s, v3.4s
        add             v0.4s, v0.4s, v2.4s
        add             v0.4s, v0.4s, v0.4s
        ldp             q1, q2, [sp, #32]       // p5, p4
        ldp             q3, q4, [sp, #64]       // p3, p2
        add             v1.4s, v1.4s, v2.4s
        add             v3.4s, v3.4s, v4.4s
        add             v0.4s, v0.4s, v1.4s
        add             v0.4s, v0.4s, v3.4s
        ldp             q1, q2, [sp, #160]      // q2, q3
        ldp             q3, q4, [sp, #192]      // q4, q5
        add             v1.4s, v1.4s, v2.4s
        add             v3.4s, v3.4s, v4.4s
        add             v0.4s, v0.4s, v1.4s
        add             v0.4s, v0.4s, v3.4s
        srshr           v0.4s, v0.4s, #4
        b               65f
62:
        cmp             w11, #8
        b.ne            63f
        // (3, 5) or (5, 3)
        ldp             q0, q1, [sp, #64]
        ldp             q2, q3, [sp, #96]
        ldp             q4, q5, [sp, #128]
        ldp             q6, q7, [sp, #160]
        add             v0.4s, v0.4s, v1.4s
        add             v2.4s, v2.4s, v3.4s
        add             v4.4s, v4.4s, v5.4s
        add             v6.4s, v6.4s, v7.4s
        add             v0.4s, v0.4s, v2.4s
        add             v4.4s, v4.4s, v6.4s
        add             v0.4s, v0.4s, v4.4s
        srshr           v0.4s, v0.4s, #3
        b               65f
63:
        cmp             w5, #7
        b.ne            64f
        // (3, 7)
        ldp             q0, q1, [sp, #80]       // p2, p1
        ldp             q2, q3, [sp, #112]      // p0, q0
        add             v4.4s, v0.4s, v1.4s
        add             v5.4s, v2.4s, v3.4s
        add             v0.4s, v4.4s, v5.4s
        add             v0.4s, v0.4s, v0.4s
        add             v0.4s, v0.4s, v1.4s     // + p1
        add             v0.4s, v0.4s, v2.4s     // + p0
        ldp             q1, q2, [sp, #144]      // q1, q2
        ldp             q3, q4, [sp, #176]      // q3, q4
        ldp             q5, q6, [sp, #208]      // q5, q6
        add             v1.4s, v1.4s, v2.4s
        add             v3.4s, v3.4s, v4.4s
        add             v5.4s, v5.4s, v6.4s
        add             v0.4s, v0.4s, v1.4s
        add             v0.4s, v0.4s, v3.4s
        add             v0.4s, v0.4s, v5.4s
        srshr           v0.4s, v0.4s, #4
        b               65f
64:
        // (7, 3)
        ldp             q2, q3, [sp, #112]      // p0, q0
        ldp             q4, q5, [sp, #144]      // q1, q2
        add             v0.4s, v2.4s, v3.4s
        add             v1.4s, v4.4s, v5.4s
        add             v0.4s, v0.4s, v1.4s
        add             v0.4s, v0.4s, v0.4s
        add             v0.4s, v0.4s, v3.4s     // + q0
        add             v0.4s, v0.4s, v4.4s     // + q1
        ldp             q1, q2, [sp, #16]       // p6, p5
        ldp             q3, q4, [sp, #48]       // p4, p3
        ldp             q5, q6, [sp, #80]       // p2, p1
        add             v1.4s, v1.4s, v2.4s
        add             v3.4s, v3.4s, v4.4s
        add             v5.4s, v5.4s, v6.4s
        add             v0.4s, v0.4s, v1.4s
        add             v0.4s, v0.4s, v3.4s
        add             v0.4s, v0.4s, v5.4s
        srshr           v0.4s, v0.4s, #4

65:
        // v0.4s = m
        tbnz            w3, #0, 68f
        mov             w11, #7
        sub             w11, w11, w4
        lsl             x11, x11, #4
        add             x12, sp, x11
        ldp             q1, q2, [x12]           // P(mp), P(mp-1)
        add             v1.4s, v1.4s, v2.4s
        srshr           v1.4s, v1.4s, #1        // refp
        movrel          x12, lf_large_w3
        cmp             w4, #3
        b.eq            66f
        movrel          x12, lf_large_w5
        cmp             w4, #5
        b.eq            66f
        movrel          x12, lf_large_w7
66:
        add             x13, sp, #112           // &P0
        mov             w14, w4
67:
        ldp             w11, w15, [x12]         // wm, wr
        fmov            s2, w11
        fmov            s3, w15
        ldr             w11, [x12, #8]          // tc_mul
        add             x12, x12, #12
        mul             w11, w11, w2
        asr             w11, w11, #1
        dup             v4.4s, w11
        neg             v5.4s, v4.4s
        mul             v6.4s, v0.4s, v2.s[0]
        mla             v6.4s, v1.4s, v3.s[0]
        srshr           v6.4s, v6.4s, #6
        ldr             q7, [x13]
        sub             v6.4s, v6.4s, v7.4s
        smax            v6.4s, v6.4s, v5.4s
        smin            v6.4s, v6.4s, v4.4s
        add             v6.4s, v6.4s, v7.4s
        str             q6, [x13], #-16
        subs            w14, w14, #1
        b.ne            67b
68:
        tbnz            w3, #1, 71f
        add             w11, w5, #8
        lsl             x11, x11, #4
        add             x12, sp, x11
        ldr             q1, [x12]               // Q(mq)
        ldur            q2, [x12, #-16]         // Q(mq-1)
        add             v1.4s, v1.4s, v2.4s
        srshr           v1.4s, v1.4s, #1        // refq
        movrel          x12, lf_large_w3
        cmp             w5, #3
        b.eq            69f
        movrel          x12, lf_large_w5
        cmp             w5, #5
        b.eq            69f
        movrel          x12, lf_large_w7
69:
        add             x13, sp, #128           // &Q0
        mov             w14, w5
70:
        ldp             w11, w15, [x12]
        fmov            s2, w11
        fmov            s3, w15
        ldr             w11, [x12, #8]
        add             x12, x12, #12
        mul             w11, w11, w2
        asr             w11, w11, #1
        dup             v4.4s, w11
        neg             v5.4s, v4.4s
        mul             v6.4s, v0.4s, v2.s[0]
        mla             v6.4s, v1.4s, v3.s[0]
        srshr           v6.4s, v6.4s, #6
        ldr             q7, [x13]
        sub             v6.4s, v6.4s, v7.4s
        smax            v6.4s, v6.4s, v5.4s
        smin            v6.4s, v6.4s, v4.4s
        add             v6.4s, v6.4s, v7.4s
        str             q6, [x13], #16
        subs            w14, w14, #1
        b.ne            70b
71:
.endm

.macro lf_luma_large_h_fn bpc
function ff_vvc_lf_luma_large_h_\bpc\()_neon, export=1
        sub             sp, sp, #256
        sub             x6, x0, x1
        add             x7, sp, #112
        add             w8, w4, #1
1:
        lf_load4        0, x6, \bpc
        str             q0, [x7], #-16
        sub             x6, x6, x1
        subs            w8, w8, #1
        b.ne            1b

        mov             x6, x0
        add             x7, sp, #128
        add             w8, w5, #1
2:
        lf_load4        0, x6, \bpc
        str             q0, [x7], #16
        add             x6, x6, x1
        subs            w8, w8, #1
        b.ne            2b

        lf_luma_large_core

        tbnz            w3, #0, 4f
        sub             x6, x0, x1
        add             x7, sp, #112
        mov             w8, w4
3:
        ldr             q0, [x7], #-16
        lf_store4       0, x6, \bpc
        sub             x6, x6, x1
        subs            w8, w8, #1
        b.ne            3b
4:
        tbnz            w3, #1, 6f
        mov             x6, x0
        add             x7, sp, #128
        mov             w8, w5
5:
        ldr             q0, [x7], #16
        lf_store4       0, x6, \bpc
        add             x6, x6, x1
        subs            w8, w8, #1
        b.ne            5b
6:
        add             sp, sp, #256
        ret
endfunc
.endm

lf_luma_large_h_fn  8
lf_luma_large_h_fn 16

.macro lf_luma_large_v_fn bpc, px
function ff_vvc_lf_luma_large_v_\bpc\()_neon, export=1
        sub             sp, sp, #256
        add             x6, x0, x1
        add             x7, x6, x1
        add             x8, x7, x1

        // Load P3..P0
        sub             x9,  x0, #(4 * \px)
        sub             x10, x6, #(4 * \px)
        sub             x11, x7, #(4 * \px)
        sub             x12, x8, #(4 * \px)
        lf_load4        0, x9,  \bpc
        lf_load4        1, x10, \bpc
        lf_load4        2, x11, \bpc
        lf_load4        3, x12, \bpc
        trn4x4s         v0, v1, v2, v3, v24, v25, v26, v27
        stp             q0, q1, [sp, #64]
        stp             q2, q3, [sp, #96]

        cmp             w4, #3
        b.eq            2f
        cmp             w4, #5
        b.eq            1f
        sub             x9,  x0, #(8 * \px)
        sub             x10, x6, #(8 * \px)
        sub             x11, x7, #(8 * \px)
        sub             x12, x8, #(8 * \px)
        lf_load4        0, x9,  \bpc
        lf_load4        1, x10, \bpc
        lf_load4        2, x11, \bpc
        lf_load4        3, x12, \bpc
        trn4x4s         v0, v1, v2, v3, v24, v25, v26, v27
        stp             q0, q1, [sp]
        stp             q2, q3, [sp, #32]
        b               2f
1:
        sub             x9,  x0, #(6 * \px)
        sub             x10, x6, #(6 * \px)
        sub             x11, x7, #(6 * \px)
        sub             x12, x8, #(6 * \px)
        lf_load2        0, x9,  \bpc
        lf_load2        1, x10, \bpc
        lf_load2        2, x11, \bpc
        lf_load2        3, x12, \bpc
        trn1            v24.4s, v0.4s, v1.4s
        trn2            v25.4s, v0.4s, v1.4s
        trn1            v26.4s, v2.4s, v3.4s
        trn2            v27.4s, v2.4s, v3.4s
        trn1            v0.2d, v24.2d, v26.2d
        trn1            v1.2d, v25.2d, v27.2d
        stp             q0, q1, [sp, #32]
2:
        // Load Q0..Q3
        lf_load4        0, x0, \bpc
        lf_load4        1, x6, \bpc
        lf_load4        2, x7, \bpc
        lf_load4        3, x8, \bpc
        trn4x4s         v0, v1, v2, v3, v24, v25, v26, v27
        stp             q0, q1, [sp, #128]
        stp             q2, q3, [sp, #160]

        cmp             w5, #3
        b.eq            4f
        cmp             w5, #5
        b.eq            3f
        add             x9,  x0, #(4 * \px)
        add             x10, x6, #(4 * \px)
        add             x11, x7, #(4 * \px)
        add             x12, x8, #(4 * \px)
        lf_load4        0, x9,  \bpc
        lf_load4        1, x10, \bpc
        lf_load4        2, x11, \bpc
        lf_load4        3, x12, \bpc
        trn4x4s         v0, v1, v2, v3, v24, v25, v26, v27
        stp             q0, q1, [sp, #192]
        stp             q2, q3, [sp, #224]
        b               4f
3:
        add             x9,  x0, #(4 * \px)
        add             x10, x6, #(4 * \px)
        add             x11, x7, #(4 * \px)
        add             x12, x8, #(4 * \px)
        lf_load2        0, x9,  \bpc
        lf_load2        1, x10, \bpc
        lf_load2        2, x11, \bpc
        lf_load2        3, x12, \bpc
        trn1            v24.4s, v0.4s, v1.4s
        trn2            v25.4s, v0.4s, v1.4s
        trn1            v26.4s, v2.4s, v3.4s
        trn2            v27.4s, v2.4s, v3.4s
        trn1            v0.2d, v24.2d, v26.2d
        trn1            v1.2d, v25.2d, v27.2d
        stp             q0, q1, [sp, #192]
4:
        lf_luma_large_core

        // Store P side
        tbnz            w3, #0, 6f
        ldp             q0, q1, [sp, #64]
        ldp             q2, q3, [sp, #96]
        trn4x4s         v0, v1, v2, v3, v24, v25, v26, v27
        sub             x9,  x0, #(4 * \px)
        sub             x10, x6, #(4 * \px)
        sub             x11, x7, #(4 * \px)
        sub             x12, x8, #(4 * \px)
        lf_store4       0, x9,  \bpc
        lf_store4       1, x10, \bpc
        lf_store4       2, x11, \bpc
        lf_store4       3, x12, \bpc
        cmp             w4, #3
        b.eq            6f
        cmp             w4, #5
        b.eq            5f
        ldp             q0, q1, [sp]
        ldp             q2, q3, [sp, #32]
        trn4x4s         v0, v1, v2, v3, v24, v25, v26, v27
        sub             x9,  x0, #(8 * \px)
        sub             x10, x6, #(8 * \px)
        sub             x11, x7, #(8 * \px)
        sub             x12, x8, #(8 * \px)
        lf_store4       0, x9,  \bpc
        lf_store4       1, x10, \bpc
        lf_store4       2, x11, \bpc
        lf_store4       3, x12, \bpc
        b               6f
5:
        ldp             q0, q1, [sp, #32]
        zip1            v2.4s, v0.4s, v1.4s
        zip2            v3.4s, v0.4s, v1.4s
        sub             x9,  x0, #(6 * \px)
        sub             x10, x6, #(6 * \px)
        sub             x11, x7, #(6 * \px)
        sub             x12, x8, #(6 * \px)
        lf_store2_pair  2, x9,  x10, \bpc
        lf_store2_pair  3, x11, x12, \bpc
6:
        // Store Q side
        tbnz            w3, #1, 8f
        ldp             q0, q1, [sp, #128]
        ldp             q2, q3, [sp, #160]
        trn4x4s         v0, v1, v2, v3, v24, v25, v26, v27
        lf_store4       0, x0, \bpc
        lf_store4       1, x6, \bpc
        lf_store4       2, x7, \bpc
        lf_store4       3, x8, \bpc
        cmp             w5, #3
        b.eq            8f
        cmp             w5, #5
        b.eq            7f
        ldp             q0, q1, [sp, #192]
        ldp             q2, q3, [sp, #224]
        trn4x4s         v0, v1, v2, v3, v24, v25, v26, v27
        add             x9,  x0, #(4 * \px)
        add             x10, x6, #(4 * \px)
        add             x11, x7, #(4 * \px)
        add             x12, x8, #(4 * \px)
        lf_store4       0, x9,  \bpc
        lf_store4       1, x10, \bpc
        lf_store4       2, x11, \bpc
        lf_store4       3, x12, \bpc
        b               8f
7:
        ldp             q0, q1, [sp, #192]
        zip1            v2.4s, v0.4s, v1.4s
        zip2            v3.4s, v0.4s, v1.4s
        add             x9,  x0, #(4 * \px)
        add             x10, x6, #(4 * \px)
        add             x11, x7, #(4 * \px)
        add             x12, x8, #(4 * \px)
        lf_store2_pair  2, x9,  x10, \bpc
        lf_store2_pair  3, x11, x12, \bpc
8:
        add             sp, sp, #256
        ret
endfunc
.endm

lf_luma_large_v_fn  8, 1
lf_luma_large_v_fn 16, 2

// Chroma strong core (v0..v7 = p3..q3, v16=tc, w3=flags)
// Produces v17=P0, v18=P1, v19=P2, v20=Q0, v21=Q1, v22=Q2
.macro lf_chroma_strong_core lbl_p, lbl_q
        tbnz            w3, #0, \lbl_p\()f
        add             v17.4s, v0.4s, v1.4s
        add             v17.4s, v17.4s, v2.4s
        add             v17.4s, v17.4s, v3.4s
        add             v17.4s, v17.4s, v3.4s
        add             v17.4s, v17.4s, v4.4s
        add             v17.4s, v17.4s, v5.4s
        add             v17.4s, v17.4s, v6.4s
        srshr           v17.4s, v17.4s, #3
        sub             v23.4s, v3.4s, v16.4s
        add             v24.4s, v3.4s, v16.4s
        smax            v17.4s, v17.4s, v23.4s
        smin            v17.4s, v17.4s, v24.4s

        tbnz            w3, #2, \lbl_p\()f
        add             v18.4s, v0.4s, v2.4s
        add             v18.4s, v18.4s, v18.4s
        add             v18.4s, v18.4s, v1.4s
        add             v18.4s, v18.4s, v3.4s
        add             v18.4s, v18.4s, v4.4s
        add             v18.4s, v18.4s, v5.4s
        srshr           v18.4s, v18.4s, #3
        sub             v23.4s, v2.4s, v16.4s
        add             v24.4s, v2.4s, v16.4s
        smax            v18.4s, v18.4s, v23.4s
        smin            v18.4s, v18.4s, v24.4s

        add             v19.4s, v0.4s, v1.4s
        add             v19.4s, v19.4s, v19.4s
        add             v19.4s, v19.4s, v0.4s
        add             v19.4s, v19.4s, v2.4s
        add             v19.4s, v19.4s, v3.4s
        add             v19.4s, v19.4s, v4.4s
        srshr           v19.4s, v19.4s, #3
        sub             v23.4s, v1.4s, v16.4s
        add             v24.4s, v1.4s, v16.4s
        smax            v19.4s, v19.4s, v23.4s
        smin            v19.4s, v19.4s, v24.4s
\lbl_p\():
        tbnz            w3, #1, \lbl_q\()f
        add             v20.4s, v1.4s, v2.4s
        add             v20.4s, v20.4s, v3.4s
        add             v20.4s, v20.4s, v4.4s
        add             v20.4s, v20.4s, v4.4s
        add             v20.4s, v20.4s, v5.4s
        add             v20.4s, v20.4s, v6.4s
        add             v20.4s, v20.4s, v7.4s
        srshr           v20.4s, v20.4s, #3
        sub             v23.4s, v4.4s, v16.4s
        add             v24.4s, v4.4s, v16.4s
        smax            v20.4s, v20.4s, v23.4s
        smin            v20.4s, v20.4s, v24.4s

        add             v21.4s, v5.4s, v7.4s
        add             v21.4s, v21.4s, v21.4s
        add             v21.4s, v21.4s, v2.4s
        add             v21.4s, v21.4s, v3.4s
        add             v21.4s, v21.4s, v4.4s
        add             v21.4s, v21.4s, v6.4s
        srshr           v21.4s, v21.4s, #3
        sub             v23.4s, v5.4s, v16.4s
        add             v24.4s, v5.4s, v16.4s
        smax            v21.4s, v21.4s, v23.4s
        smin            v21.4s, v21.4s, v24.4s

        add             v22.4s, v6.4s, v7.4s
        add             v22.4s, v22.4s, v22.4s
        add             v22.4s, v22.4s, v7.4s
        add             v22.4s, v22.4s, v3.4s
        add             v22.4s, v22.4s, v4.4s
        add             v22.4s, v22.4s, v5.4s
        srshr           v22.4s, v22.4s, #3
        sub             v23.4s, v6.4s, v16.4s
        add             v24.4s, v6.4s, v16.4s
        smax            v22.4s, v22.4s, v23.4s
        smin            v22.4s, v22.4s, v24.4s
\lbl_q\():
.endm

.macro lf_chroma_strong_h_fn bpc
function ff_vvc_lf_chroma_strong_h_\bpc\()_neon, export=1
        dup             v16.4s, w2
        sub             x5, x0, x1              // P0
        sub             x6, x5, x1              // P1
        sub             x7, x6, x1              // P2
        sub             x8, x7, x1              // P3
        add             x9, x0, x1              // Q1
        add             x10, x9, x1             // Q2
        add             x11, x10, x1            // Q3

        cmp             w4, #2
        b.eq            10f
        lf_load4        2, x6, \bpc
        lf_load4        3, x5, \bpc
        tbnz            w3, #2, 1f
        lf_load4        0, x8, \bpc
        lf_load4        1, x7, \bpc
        b               2f
1:
        mov             v0.16b, v2.16b
        mov             v1.16b, v2.16b
2:
        lf_load4        4, x0, \bpc
        lf_load4        5, x9, \bpc
        lf_load4        6, x10, \bpc
        lf_load4        7, x11, \bpc
        lf_chroma_strong_core 80, 81
        tbnz            w3, #0, 3f
        lf_store4       17, x5, \bpc
        tbnz            w3, #2, 3f
        lf_store4       18, x6, \bpc
        lf_store4       19, x7, \bpc
3:
        tbnz            w3, #1, 4f
        lf_store4       20, x0, \bpc
        lf_store4       21, x9, \bpc
        lf_store4       22, x10, \bpc
4:
        ret

10:
        lf_load2        2, x6, \bpc
        lf_load2        3, x5, \bpc
        tbnz            w3, #2, 11f
        lf_load2        0, x8, \bpc
        lf_load2        1, x7, \bpc
        b               12f
11:
        mov             v0.16b, v2.16b
        mov             v1.16b, v2.16b
12:
        lf_load2        4, x0, \bpc
        lf_load2        5, x9, \bpc
        lf_load2        6, x10, \bpc
        lf_load2        7, x11, \bpc
        lf_chroma_strong_core 82, 83
        tbnz            w3, #0, 13f
        lf_store2       17, x5, \bpc
        tbnz            w3, #2, 13f
        lf_store2       18, x6, \bpc
        lf_store2       19, x7, \bpc
13:
        tbnz            w3, #1, 14f
        lf_store2       20, x0, \bpc
        lf_store2       21, x9, \bpc
        lf_store2       22, x10, \bpc
14:
        ret
endfunc
.endm

lf_chroma_strong_h_fn  8
lf_chroma_strong_h_fn 16

.macro lf_chroma_strong_v_fn bpc, px
function ff_vvc_lf_chroma_strong_v_\bpc\()_neon, export=1
        dup             v16.4s, w2
        add             x5, x0, x1
        add             x6, x5, x1
        add             x7, x6, x1

        lf_load4        4, x0, \bpc
        lf_load4        5, x5, \bpc
        cmp             w4, #2
        b.eq            1f
        lf_load4        6, x6, \bpc
        lf_load4        7, x7, \bpc
        b               2f
1:
        mov             v6.16b, v4.16b
        mov             v7.16b, v5.16b
2:
        trn4x4s         v4, v5, v6, v7, v28, v29, v30, v31

        tbnz            w3, #2, 5f
        sub             x8,  x0, #(4 * \px)
        sub             x9,  x5, #(4 * \px)
        sub             x10, x6, #(4 * \px)
        sub             x11, x7, #(4 * \px)
        lf_load4        0, x8, \bpc
        lf_load4        1, x9, \bpc
        cmp             w4, #2
        b.eq            3f
        lf_load4        2, x10, \bpc
        lf_load4        3, x11, \bpc
        b               4f
3:
        mov             v2.16b, v0.16b
        mov             v3.16b, v1.16b
4:
        trn4x4s         v0, v1, v2, v3, v28, v29, v30, v31
        b               8f
5:
        sub             x8,  x0, #(2 * \px)
        sub             x9,  x5, #(2 * \px)
        sub             x10, x6, #(2 * \px)
        sub             x11, x7, #(2 * \px)
        lf_load2        0, x8, \bpc
        lf_load2        1, x9, \bpc
        cmp             w4, #2
        b.eq            6f
        lf_load2        2, x10, \bpc
        lf_load2        3, x11, \bpc
        b               7f
6:
        mov             v2.16b, v0.16b
        mov             v3.16b, v1.16b
7:
        trn1            v28.4s, v0.4s, v1.4s
        trn2            v29.4s, v0.4s, v1.4s
        trn1            v30.4s, v2.4s, v3.4s
        trn2            v31.4s, v2.4s, v3.4s
        trn1            v2.2d, v28.2d, v30.2d   // P1
        trn1            v3.2d, v29.2d, v31.2d   // P0
        mov             v0.16b, v2.16b
        mov             v1.16b, v2.16b
8:
        lf_chroma_strong_core 84, 85

        tbnz            w3, #0, 10f
        tbnz            w3, #2, 9f
        mov             v25.16b, v0.16b
        trn4x4s         v25, v19, v18, v17, v28, v29, v30, v31
        lf_store4       25, x8, \bpc
        lf_store4       19, x9, \bpc
        cmp             w4, #2
        b.eq            10f
        lf_store4       18, x10, \bpc
        lf_store4       17, x11, \bpc
        b               10f
9:
        zip1            v25.4s, v2.4s, v17.4s
        zip2            v26.4s, v2.4s, v17.4s
        lf_store2_pair  25, x8, x9, \bpc
        cmp             w4, #2
        b.eq            10f
        lf_store2_pair  26, x10, x11, \bpc
10:
        tbnz            w3, #1, 11f
        mov             v25.16b, v7.16b
        trn4x4s         v20, v21, v22, v25, v28, v29, v30, v31
        lf_store4       20, x0, \bpc
        lf_store4       21, x5, \bpc
        cmp             w4, #2
        b.eq            11f
        lf_store4       22, x6, \bpc
        lf_store4       25, x7, \bpc
11:
        ret
endfunc
.endm

lf_chroma_strong_v_fn  8, 1
lf_chroma_strong_v_fn 16, 2

// Chroma weak core: v0=p1, v1=p0, v2=q0, v3=q1, v16=tc, v17=-tc, v18=max_pix, v19=0
.macro lf_chroma_weak_core lbl_p, lbl_q
        sub             v20.4s, v2.4s, v1.4s
        shl             v20.4s, v20.4s, #2
        add             v20.4s, v20.4s, v0.4s
        sub             v20.4s, v20.4s, v3.4s
        srshr           v20.4s, v20.4s, #3
        smax            v20.4s, v20.4s, v17.4s
        smin            v20.4s, v20.4s, v16.4s
        tbnz            w3, #0, \lbl_p\()f
        add             v1.4s, v1.4s, v20.4s
        smax            v1.4s, v1.4s, v19.4s
        smin            v1.4s, v1.4s, v18.4s
\lbl_p\():
        tbnz            w3, #1, \lbl_q\()f
        sub             v2.4s, v2.4s, v20.4s
        smax            v2.4s, v2.4s, v19.4s
        smin            v2.4s, v2.4s, v18.4s
\lbl_q\():
.endm

.macro lf_chroma_weak_h_fn bd, bpc, max_pix
function ff_vvc_lf_chroma_weak_h_\bd\()_neon, export=1
        dup             v16.4s, w2
        neg             v17.4s, v16.4s
        mov             w5, #\max_pix
        dup             v18.4s, w5
        movi            v19.4s, #0

        sub             x5, x0, x1              // P0
        sub             x6, x5, x1              // P1
        add             x7, x0, x1              // Q1

        cmp             w4, #2
        b.eq            10f
        lf_load4        0, x6, \bpc
        lf_load4        1, x5, \bpc
        lf_load4        2, x0, \bpc
        lf_load4        3, x7, \bpc
        lf_chroma_weak_core 90, 91
        tbnz            w3, #0, 1f
        lf_store4       1, x5, \bpc
1:
        tbnz            w3, #1, 2f
        lf_store4       2, x0, \bpc
2:
        ret
10:
        lf_load2        0, x6, \bpc
        lf_load2        1, x5, \bpc
        lf_load2        2, x0, \bpc
        lf_load2        3, x7, \bpc
        lf_chroma_weak_core 92, 93
        tbnz            w3, #0, 11f
        lf_store2       1, x5, \bpc
11:
        tbnz            w3, #1, 12f
        lf_store2       2, x0, \bpc
12:
        ret
endfunc
.endm

lf_chroma_weak_h_fn  8,  8,  255
lf_chroma_weak_h_fn 10, 16, 1023
lf_chroma_weak_h_fn 12, 16, 4095

.macro lf_chroma_weak_v_fn bd, bpc, px, max_pix
function ff_vvc_lf_chroma_weak_v_\bd\()_neon, export=1
        dup             v16.4s, w2
        neg             v17.4s, v16.4s
        mov             w5, #\max_pix
        dup             v18.4s, w5
        movi            v19.4s, #0

        add             x5, x0, x1
        add             x6, x5, x1
        add             x7, x6, x1
        sub             x8,  x0, #(2 * \px)
        sub             x9,  x5, #(2 * \px)
        sub             x10, x6, #(2 * \px)
        sub             x11, x7, #(2 * \px)

        lf_load4        0, x8, \bpc
        lf_load4        1, x9, \bpc
        cmp             w4, #2
        b.eq            1f
        lf_load4        2, x10, \bpc
        lf_load4        3, x11, \bpc
        b               2f
1:
        mov             v2.16b, v0.16b
        mov             v3.16b, v1.16b
2:
        trn4x4s         v0, v1, v2, v3, v28, v29, v30, v31
        lf_chroma_weak_core 94, 95

        tst             w3, #3
        b.ne            3f
        zip1            v24.4s, v1.4s, v2.4s
        zip2            v25.4s, v1.4s, v2.4s
        sub             x8,  x0, #\px
        sub             x9,  x5, #\px
        sub             x10, x6, #\px
        sub             x11, x7, #\px
        lf_store2_pair  24, x8, x9, \bpc
        cmp             w4, #2
        b.eq            5f
        lf_store2_pair  25, x10, x11, \bpc
        ret
3:
        tbnz            w3, #0, 4f
        sub             x8,  x0, #\px
        sub             x9,  x5, #\px
        sub             x10, x6, #\px
        sub             x11, x7, #\px
.if \bpc == 8
        st1             {v1.b}[0],  [x8]
        st1             {v1.b}[4],  [x9]
        cmp             w4, #2
        b.eq            4f
        st1             {v1.b}[8],  [x10]
        st1             {v1.b}[12], [x11]
.else
        st1             {v1.h}[0], [x8]
        st1             {v1.h}[2], [x9]
        cmp             w4, #2
        b.eq            4f
        st1             {v1.h}[4], [x10]
        st1             {v1.h}[6], [x11]
.endif
4:
        tbnz            w3, #1, 5f
.if \bpc == 8
        st1             {v2.b}[0],  [x0]
        st1             {v2.b}[4],  [x5]
        cmp             w4, #2
        b.eq            5f
        st1             {v2.b}[8],  [x6]
        st1             {v2.b}[12], [x7]
.else
        st1             {v2.h}[0], [x0]
        st1             {v2.h}[2], [x5]
        cmp             w4, #2
        b.eq            5f
        st1             {v2.h}[4], [x6]
        st1             {v2.h}[6], [x7]
.endif
5:
        ret
endfunc
.endm

lf_chroma_weak_v_fn  8,  8, 1,  255
lf_chroma_weak_v_fn 10, 16, 2, 1023
lf_chroma_weak_v_fn 12, 16, 2, 4095
