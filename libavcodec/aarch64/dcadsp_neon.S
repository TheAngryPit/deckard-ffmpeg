/*
 * AArch64 NEON optimised DCA LFE FIR filter functions
 * Copyright (c) 2026 Jeongkeun Kim <variety0724@gmail.com>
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

const lfe_fir1_rev_tbl
        .byte           12, 13, 14, 15, 8, 9, 10, 11, 4, 5, 6, 7, 0, 1, 2, 3
endconst

function ff_lfe_fir0_float_neon, export=1
        lsr             x3, x3, #1
        sub             x1, x1, #(7*4)
.Louter0:
        ld1             {v4.4s, v5.4s}, [x1]
        scvtf           v4.4s, v4.4s
        scvtf           v5.4s, v5.4s

        ext             v6.16b, v5.16b, v5.16b, #8
        rev64           v6.4s,  v6.4s
        ext             v7.16b, v4.16b, v4.16b, #8
        rev64           v7.4s,  v7.4s

        mov             x4, x2
        add             x5, x2, #(248*4)
        mov             x6, x0
        add             x7, x0, #(32*4)
        mov             w8, #32
.Linner0:
        ld1             {v0.4s,  v1.4s},  [x4], #32
        ld1             {v16.4s, v17.4s}, [x5]
        sub             x5, x5, #32
        subs            w8, w8, #1
        fmul            v2.4s, v0.4s,  v6.4s
        fmul            v3.4s, v16.4s, v4.4s
        fmla            v2.4s, v1.4s,  v7.4s
        fmla            v3.4s, v17.4s, v5.4s
        faddp           v2.4s, v2.4s, v2.4s
        faddp           v3.4s, v3.4s, v3.4s
        faddp           s2, v2.2s
        faddp           s3, v3.2s
        str             s2, [x6], #4
        str             s3, [x7], #4
        b.gt            .Linner0

        subs            x3, x3, #1
        add             x1, x1, #4
        add             x0, x0, #(64*4)
        b.gt            .Louter0
        ret
endfunc

function ff_lfe_fir1_float_neon, export=1
        movrel          x9, lfe_fir1_rev_tbl
        mov             x10, #(-16*4)
        lsr             x3, x3, #2
        sub             x1, x1, #(3*4)
        ldr             q23, [x9]
.Louter1:
        ld1             {v4.4s}, [x1]
        scvtf           v4.4s, v4.4s

        mov             x4, x2
        add             x5, x2, #((256-16)*4)
        mov             x6, x0
        add             x7, x0, #(64*4)
        mov             w8, #16
.Linner1:
        ld4             {v0.4s, v1.4s, v2.4s, v3.4s}, [x4], #64
        ld4             {v18.4s, v19.4s, v20.4s, v21.4s}, [x5], x10

        fmul            v17.4s, v0.4s, v4.s[3]
        fmla            v17.4s, v1.4s, v4.s[2]
        fmla            v17.4s, v2.4s, v4.s[1]
        fmla            v17.4s, v3.4s, v4.s[0]

        fmul            v22.4s, v21.4s, v4.s[3]
        fmla            v22.4s, v20.4s, v4.s[2]
        fmla            v22.4s, v19.4s, v4.s[1]
        fmla            v22.4s, v18.4s, v4.s[0]

        subs            w8, w8, #1

        tbl             v22.16b, {v22.16b}, v23.16b

        str             q17, [x6], #16
        str             q22, [x7], #16

        b.gt            .Linner1

        subs            x3, x3, #1
        add             x1, x1, #4
        add             x0, x0, #(128*4)
        b.gt            .Louter1
        ret
endfunc

function ff_lfe_x96_fixed_neon, export=1
        ldr             w4, [x2]
        dup             v2.4s, w4
        mov             w4, #0x013F
        movk            w4, #0x0020, lsl #16
        dup             v3.4s, w4
        mov             w4, #0xFEC1
        movk            w4, #0x005F, lsl #16
        dup             v4.4s, w4
.Lx96d_loop:
        ld1             {v0.4s}, [x1], #16
        subs            x3, x3, #4
        ext             v1.16b, v2.16b, v0.16b, #12
        smull           v5.2d, v0.2s, v3.2s
        smull2          v6.2d, v0.4s, v3.4s
        smlal           v5.2d, v1.2s, v4.2s
        smlal2          v6.2d, v1.4s, v4.4s
        smull           v7.2d,  v0.2s, v4.2s
        smull2          v16.2d, v0.4s, v4.4s
        smlal           v7.2d,  v1.2s, v3.2s
        smlal2          v16.2d, v1.4s, v3.4s
        mov             v2.16b, v0.16b
        sqrshrn         v17.2s, v5.2d, #23
        sqrshrn2        v17.4s, v6.2d, #23
        sqrshrn         v18.2s, v7.2d, #23
        sqrshrn2        v18.4s, v16.2d, #23
        sqshl           v17.4s, v17.4s, #8
        sqshl           v18.4s, v18.4s, #8
        sshr            v17.4s, v17.4s, #8
        sshr            v18.4s, v18.4s, #8
        zip1            v19.4s, v17.4s, v18.4s
        zip2            v20.4s, v17.4s, v18.4s
        st1             {v19.4s, v20.4s}, [x0], #32
        b.gt            .Lx96d_loop
        st1             {v2.s}[3], [x2]
        ret
endfunc

/*
 * void ff_lfe_fir_fixed_neon(int32_t *pcm_samples, const int32_t *lfe_samples,
 *                            const int32_t *filter_coeff, ptrdiff_t npcmblocks)
 */
function ff_lfe_fir_fixed_neon, export=1
        lsr             x3, x3, #1
        cbz             x3, .Llfe_fix_done
        sub             x1, x1, #(7*4)
.Llfe_fix_outer:
        ld1             {v4.4s, v5.4s}, [x1]            // lfe[-7..-4], lfe[-3..0]
        ext             v6.16b, v5.16b, v5.16b, #8
        rev64           v6.4s,  v6.4s                   // lfe[0..-3]
        ext             v7.16b, v4.16b, v4.16b, #8
        rev64           v7.4s,  v7.4s                   // lfe[-4..-7]

        mov             x4, x2
        mov             x6, x0
        add             x7, x0, #(60*4)
        mov             w8, #8                          // 8 * 4 = 32 rows
.Llfe_fix_inner:
        ld1             {v0.4s, v1.4s, v2.4s, v3.4s}, [x4], #64
        smull           v16.2d, v0.2s, v6.2s
        smlal2          v16.2d, v0.4s, v6.4s
        smlal           v16.2d, v1.2s, v7.2s
        smlal2          v16.2d, v1.4s, v7.4s

        smull           v17.2d, v2.2s, v6.2s
        smlal2          v17.2d, v2.4s, v6.4s
        smlal           v17.2d, v3.2s, v7.2s
        smlal2          v17.2d, v3.4s, v7.4s
        addp            v16.2d, v16.2d, v17.2d

        smull           v20.2d, v0.2s, v4.2s
        smlal2          v20.2d, v0.4s, v4.4s
        smlal           v20.2d, v1.2s, v5.2s
        smlal2          v20.2d, v1.4s, v5.4s

        smull           v21.2d, v2.2s, v4.2s
        smlal2          v21.2d, v2.4s, v4.4s
        smlal           v21.2d, v3.2s, v5.2s
        smlal2          v21.2d, v3.4s, v5.4s
        addp            v20.2d, v20.2d, v21.2d

        ld1             {v0.4s, v1.4s, v2.4s, v3.4s}, [x4], #64
        smull           v18.2d, v0.2s, v6.2s
        smlal2          v18.2d, v0.4s, v6.4s
        smlal           v18.2d, v1.2s, v7.2s
        smlal2          v18.2d, v1.4s, v7.4s

        smull           v19.2d, v2.2s, v6.2s
        smlal2          v19.2d, v2.4s, v6.4s
        smlal           v19.2d, v3.2s, v7.2s
        smlal2          v19.2d, v3.4s, v7.4s
        addp            v18.2d, v18.2d, v19.2d

        smull           v22.2d, v0.2s, v4.2s
        smlal2          v22.2d, v0.4s, v4.4s
        smlal           v22.2d, v1.2s, v5.2s
        smlal2          v22.2d, v1.4s, v5.4s

        smull           v23.2d, v2.2s, v4.2s
        smlal2          v23.2d, v2.4s, v4.4s
        smlal           v23.2d, v3.2s, v5.2s
        smlal2          v23.2d, v3.4s, v5.4s
        addp            v22.2d, v22.2d, v23.2d

        rshrn           v16.2s, v16.2d, #23
        rshrn2          v16.4s, v18.2d, #23
        rshrn           v20.2s, v20.2d, #23
        rshrn2          v20.4s, v22.2d, #23
        sqshl           v16.4s, v16.4s, #8
        sqshl           v20.4s, v20.4s, #8
        sshr            v16.4s, v16.4s, #8
        sshr            v20.4s, v20.4s, #8

        rev64           v20.4s, v20.4s
        ext             v20.16b, v20.16b, v20.16b, #8

        str             q16, [x6], #16
        str             q20, [x7]
        sub             x7,  x7, #16

        subs            w8, w8, #1
        b.gt            .Llfe_fix_inner

        add             x1, x1, #4
        add             x0, x0, #(64*4)
        subs            x3, x3, #1
        b.gt            .Llfe_fix_outer
.Llfe_fix_done:
        ret
endfunc

/*
 * void ff_decor_neon(int32_t *dst, const int32_t *src, int coeff, ptrdiff_t len)
 */
function ff_decor_neon, export=1
        dup             v0.4s, w2
        subs            x3, x3, #16
        b.lt            2f
1:
        ldp             q2, q3, [x1]
        ldp             q4, q5, [x1, #32]
        ldp             q6, q7, [x0]
        ldp             q16, q17, [x0, #32]
        add             x1, x1, #64
        mul             v2.4s, v2.4s, v0.4s
        mul             v3.4s, v3.4s, v0.4s
        mul             v4.4s, v4.4s, v0.4s
        mul             v5.4s, v5.4s, v0.4s
        srshr           v2.4s, v2.4s, #3
        srshr           v3.4s, v3.4s, #3
        srshr           v4.4s, v4.4s, #3
        srshr           v5.4s, v5.4s, #3
        add             v6.4s,  v6.4s,  v2.4s
        add             v7.4s,  v7.4s,  v3.4s
        add             v16.4s, v16.4s, v4.4s
        add             v17.4s, v17.4s, v5.4s
        stp             q6,  q7,  [x0]
        stp             q16, q17, [x0, #32]
        add             x0, x0, #64
        subs            x3, x3, #16
        b.ge            1b
2:
        adds            x3, x3, #12
        b.lt            3f
21:
        ldr             q2, [x1], #16
        ldr             q4, [x0]
        mul             v2.4s, v2.4s, v0.4s
        srshr           v2.4s, v2.4s, #3
        add             v4.4s, v4.4s, v2.4s
        str             q4, [x0], #16
        subs            x3, x3, #4
        b.ge            21b
3:
        adds            x3, x3, #4
        b.le            5f
4:
        ldr             w4, [x1], #4
        ldr             w5, [x0]
        mul             w4, w4, w2
        add             w4, w4, #4
        add             w5, w5, w4, asr #3
        str             w5, [x0], #4
        subs            x3, x3, #1
        b.gt            4b
5:
        ret
endfunc

/*
 * void ff_dmix_sub_neon / ff_dmix_add_neon(int32_t *dst, const int32_t *src, int coeff, ptrdiff_t len)
 */
.macro dmix_addsub_fn name, vop, sop
function ff_dmix_\name\()_neon, export=1
        lsl             w4, w2, #16
        cmp             w2, w4, asr #16
        b.ne            .Ldmix_\name\()_wide
        dup             v0.4s, w4
        subs            x3, x3, #16
        b.lt            12f
11:
        ldp             q2,  q3,  [x1]
        ldp             q4,  q5,  [x1, #32]
        ldp             q24, q25, [x0]
        ldp             q26, q27, [x0, #32]
        add             x1, x1, #64
        sqrdmulh        v2.4s,  v2.4s,  v0.4s
        sqrdmulh        v3.4s,  v3.4s,  v0.4s
        sqrdmulh        v4.4s,  v4.4s,  v0.4s
        sqrdmulh        v5.4s,  v5.4s,  v0.4s
        \vop            v24.4s, v24.4s, v2.4s
        \vop            v25.4s, v25.4s, v3.4s
        \vop            v26.4s, v26.4s, v4.4s
        \vop            v27.4s, v27.4s, v5.4s
        stp             q24, q25, [x0]
        stp             q26, q27, [x0, #32]
        add             x0, x0, #64
        subs            x3, x3, #16
        b.ge            11b
12:
        adds            x3, x3, #12
        b.lt            3f
13:
        ldr             q2, [x1], #16
        ldr             q4, [x0]
        sqrdmulh        v2.4s, v2.4s, v0.4s
        \vop            v4.4s, v4.4s, v2.4s
        str             q4, [x0], #16
        subs            x3, x3, #4
        b.ge            13b
        b               3f

.Ldmix_\name\()_wide:
        dup             v0.4s, w2
        subs            x3, x3, #16
        b.lt            2f
1:
        ldp             q2,  q3,  [x1]
        ldp             q4,  q5,  [x1, #32]
        ldp             q24, q25, [x0]
        ldp             q26, q27, [x0, #32]
        add             x1, x1, #64
        smull           v6.2d,  v2.2s, v0.2s
        smull2          v7.2d,  v2.4s, v0.4s
        smull           v16.2d, v3.2s, v0.2s
        smull2          v17.2d, v3.4s, v0.4s
        smull           v18.2d, v4.2s, v0.2s
        smull2          v19.2d, v4.4s, v0.4s
        smull           v20.2d, v5.2s, v0.2s
        smull2          v21.2d, v5.4s, v0.4s
        rshrn           v2.2s,  v6.2d,  #15
        rshrn2          v2.4s,  v7.2d,  #15
        rshrn           v3.2s,  v16.2d, #15
        rshrn2          v3.4s,  v17.2d, #15
        rshrn           v4.2s,  v18.2d, #15
        rshrn2          v4.4s,  v19.2d, #15
        rshrn           v5.2s,  v20.2d, #15
        rshrn2          v5.4s,  v21.2d, #15
        \vop            v24.4s, v24.4s, v2.4s
        \vop            v25.4s, v25.4s, v3.4s
        \vop            v26.4s, v26.4s, v4.4s
        \vop            v27.4s, v27.4s, v5.4s
        stp             q24, q25, [x0]
        stp             q26, q27, [x0, #32]
        add             x0, x0, #64
        subs            x3, x3, #16
        b.ge            1b
2:
        adds            x3, x3, #12
        b.lt            3f
21:
        ldr             q2, [x1], #16
        ldr             q4, [x0]
        smull           v6.2d, v2.2s, v0.2s
        smull2          v7.2d, v2.4s, v0.4s
        rshrn           v2.2s, v6.2d, #15
        rshrn2          v2.4s, v7.2d, #15
        \vop            v4.4s, v4.4s, v2.4s
        str             q4, [x0], #16
        subs            x3, x3, #4
        b.ge            21b
3:
        adds            x3, x3, #4
        b.le            5f
4:
        ldr             w4, [x1], #4
        ldr             w5, [x0]
        smull           x4, w4, w2
        add             x4, x4, #(1 << 14)
        asr             x4, x4, #15
        \sop            w5, w5, w4
        str             w5, [x0], #4
        subs            x3, x3, #1
        b.gt            4b
5:
        ret
endfunc
.endm

dmix_addsub_fn sub, sub, sub
dmix_addsub_fn add, add, add

/*
 * void ff_dmix_scale_neon / ff_dmix_scale_inv_neon(int32_t *dst, int scale, ptrdiff_t len)
 */
.macro dmix_scale_fn name, shift
function ff_dmix_\name\()_neon, export=1
        lsl             w4, w1, #(31 - \shift)
        cmp             w1, w4, asr #(31 - \shift)
        b.ne            .Ldmix_\name\()_wide
        dup             v0.4s, w4
        subs            x2, x2, #16
        b.lt            12f
11:
        ldp             q2, q3, [x0]
        ldp             q4, q5, [x0, #32]
        sqrdmulh        v2.4s, v2.4s, v0.4s
        sqrdmulh        v3.4s, v3.4s, v0.4s
        sqrdmulh        v4.4s, v4.4s, v0.4s
        sqrdmulh        v5.4s, v5.4s, v0.4s
        stp             q2, q3, [x0]
        stp             q4, q5, [x0, #32]
        add             x0, x0, #64
        subs            x2, x2, #16
        b.ge            11b
12:
        adds            x2, x2, #12
        b.lt            3f
13:
        ldr             q2, [x0]
        sqrdmulh        v2.4s, v2.4s, v0.4s
        str             q2, [x0], #16
        subs            x2, x2, #4
        b.ge            13b
        b               3f

.Ldmix_\name\()_wide:
        dup             v0.4s, w1
        subs            x2, x2, #16
        b.lt            2f
1:
        ldp             q2,  q3,  [x0]
        ldp             q4,  q5,  [x0, #32]
        smull           v6.2d,  v2.2s, v0.2s
        smull2          v7.2d,  v2.4s, v0.4s
        smull           v16.2d, v3.2s, v0.2s
        smull2          v17.2d, v3.4s, v0.4s
        smull           v18.2d, v4.2s, v0.2s
        smull2          v19.2d, v4.4s, v0.4s
        smull           v20.2d, v5.2s, v0.2s
        smull2          v21.2d, v5.4s, v0.4s
        rshrn           v2.2s,  v6.2d,  #\shift
        rshrn2          v2.4s,  v7.2d,  #\shift
        rshrn           v3.2s,  v16.2d, #\shift
        rshrn2          v3.4s,  v17.2d, #\shift
        rshrn           v4.2s,  v18.2d, #\shift
        rshrn2          v4.4s,  v19.2d, #\shift
        rshrn           v5.2s,  v20.2d, #\shift
        rshrn2          v5.4s,  v21.2d, #\shift
        stp             q2, q3, [x0]
        stp             q4, q5, [x0, #32]
        add             x0, x0, #64
        subs            x2, x2, #16
        b.ge            1b
2:
        adds            x2, x2, #12
        b.lt            3f
21:
        ldr             q2, [x0]
        smull           v6.2d, v2.2s, v0.2s
        smull2          v7.2d, v2.4s, v0.4s
        rshrn           v2.2s, v6.2d, #\shift
        rshrn2          v2.4s, v7.2d, #\shift
        str             q2, [x0], #16
        subs            x2, x2, #4
        b.ge            21b
3:
        adds            x2, x2, #4
        b.le            5f
        mov             x5, #(1 << (\shift - 1))
4:
        ldr             w4, [x0]
        smull           x4, w4, w1
        add             x4, x4, x5
        asr             x4, x4, #\shift
        str             w4, [x0], #4
        subs            x2, x2, #1
        b.gt            4b
5:
        ret
endfunc
.endm

dmix_scale_fn scale,     15
dmix_scale_fn scale_inv, 16

/*
 * void ff_dmix_sub_xch_neon(int32_t *dst1, int32_t *dst2, const int32_t *src, ptrdiff_t len)
 */
function ff_dmix_sub_xch_neon, export=1
        mov             w4, #0x8200
        movk            w4, #0x005A, lsl #16            // 5931520
        lsl             w9, w4, #8                      // 5931520 << 8 = 0x5A820000
        dup             v0.4s, w9
        subs            x3, x3, #16
        b.lt            2f
1:
        ldp             q2,  q3,  [x2]
        ldp             q4,  q5,  [x2, #32]
        ldp             q24, q25, [x0]
        ldp             q26, q27, [x0, #32]
        ldp             q28, q29, [x1]
        ldp             q30, q31, [x1, #32]
        add             x2, x2, #64
        sqrdmulh        v2.4s,  v2.4s,  v0.4s
        sqrdmulh        v3.4s,  v3.4s,  v0.4s
        sqrdmulh        v4.4s,  v4.4s,  v0.4s
        sqrdmulh        v5.4s,  v5.4s,  v0.4s
        sub             v24.4s, v24.4s, v2.4s
        sub             v25.4s, v25.4s, v3.4s
        sub             v26.4s, v26.4s, v4.4s
        sub             v27.4s, v27.4s, v5.4s
        sub             v28.4s, v28.4s, v2.4s
        sub             v29.4s, v29.4s, v3.4s
        sub             v30.4s, v30.4s, v4.4s
        sub             v31.4s, v31.4s, v5.4s
        stp             q24, q25, [x0]
        stp             q26, q27, [x0, #32]
        stp             q28, q29, [x1]
        stp             q30, q31, [x1, #32]
        add             x0, x0, #64
        add             x1, x1, #64
        subs            x3, x3, #16
        b.ge            1b
2:
        adds            x3, x3, #12
        b.lt            3f
21:
        ldr             q2, [x2], #16
        ldr             q4, [x0]
        ldr             q18, [x1]
        sqrdmulh        v2.4s,  v2.4s,  v0.4s
        sub             v4.4s,  v4.4s,  v2.4s
        sub             v18.4s, v18.4s, v2.4s
        str             q4,  [x0], #16
        str             q18, [x1], #16
        subs            x3, x3, #4
        b.ge            21b
3:
        adds            x3, x3, #4
        b.le            5f
        mov             x7, #(1 << 22)
4:
        ldr             w5, [x2], #4
        ldr             w6, [x0]
        ldr             w8, [x1]
        smull           x5, w5, w4
        add             x5, x5, x7
        asr             x5, x5, #23
        sub             w6, w6, w5
        sub             w8, w8, w5
        str             w6, [x0], #4
        str             w8, [x1], #4
        subs            x3, x3, #1
        b.gt            4b
5:
        ret
endfunc

/*
 * void ff_decode_hf_neon(int32_t **dst, const int32_t *vq_index,
 *                        const int8_t hf_vq[1024][32], int32_t scale_factors[32][2],
 *                        ptrdiff_t sb_start, ptrdiff_t sb_end, ptrdiff_t ofs, ptrdiff_t len)
 */
function ff_decode_hf_neon, export=1
        cmp             x4, x5
        b.ge            .Lhf_done
.Lhf_outer:
        ldr             x8, [x0, x4, lsl #3]
        add             x8, x8, x6, lsl #2              // dst[i] + ofs
        ldrsw           x9, [x1, x4, lsl #2]            // vq_index[i]
        add             x9, x2, x9, lsl #5              // hf_vq[vq_index[i]]
        add             x10, x3, x4, lsl #3
        ldr             w10, [x10]                      // scale_factors[i][0]
        dup             v0.4s, w10

        mov             x11, x7
        subs            x11, x11, #16
        b.lt            15f
1:
        ldr             q1, [x9], #16
        sxtl            v16.8h, v1.8b
        sxtl2           v17.8h, v1.16b
        sxtl            v2.4s,  v16.4h
        sxtl2           v3.4s,  v16.8h
        sxtl            v4.4s,  v17.4h
        sxtl2           v5.4s,  v17.8h
        mul             v2.4s, v2.4s, v0.4s
        mul             v3.4s, v3.4s, v0.4s
        mul             v4.4s, v4.4s, v0.4s
        mul             v5.4s, v5.4s, v0.4s
        srshr           v2.4s, v2.4s, #4
        srshr           v3.4s, v3.4s, #4
        srshr           v4.4s, v4.4s, #4
        srshr           v5.4s, v5.4s, #4
        sqshl           v2.4s, v2.4s, #8
        sqshl           v3.4s, v3.4s, #8
        sqshl           v4.4s, v4.4s, #8
        sqshl           v5.4s, v5.4s, #8
        sshr            v2.4s, v2.4s, #8
        sshr            v3.4s, v3.4s, #8
        sshr            v4.4s, v4.4s, #8
        sshr            v5.4s, v5.4s, #8
        stp             q2, q3, [x8]
        stp             q4, q5, [x8, #32]
        add             x8, x8, #64
        subs            x11, x11, #16
        b.ge            1b
15:
        adds            x11, x11, #8
        b.lt            2f
        ldr             d1, [x9], #8
        sxtl            v1.8h, v1.8b
        sxtl            v2.4s, v1.4h
        sxtl2           v3.4s, v1.8h
        mul             v2.4s, v2.4s, v0.4s
        mul             v3.4s, v3.4s, v0.4s
        srshr           v2.4s, v2.4s, #4
        srshr           v3.4s, v3.4s, #4
        sqshl           v2.4s, v2.4s, #8
        sqshl           v3.4s, v3.4s, #8
        sshr            v2.4s, v2.4s, #8
        sshr            v3.4s, v3.4s, #8
        stp             q2, q3, [x8], #32
        sub             x11, x11, #8
2:
        adds            x11, x11, #8
        b.le            4f
        mov             w13, #0x007FFFFF
        mov             w14, #-0x00800000
3:
        ldrsb           w12, [x9], #1
        mul             w12, w12, w10
        add             w12, w12, #8
        asr             w12, w12, #4
        cmp             w12, w13
        csel            w12, w13, w12, gt
        cmp             w12, w14
        csel            w12, w14, w12, lt
        str             w12, [x8], #4
        subs            x11, x11, #1
        b.gt            3b
4:
        add             x4, x4, #1
        cmp             x4, x5
        b.lt            .Lhf_outer
.Lhf_done:
        ret
endfunc

/*
 * void ff_decode_joint_neon(int32_t **dst, int32_t **src,
 *                           const int32_t *scale_factors,
 *                           ptrdiff_t sb_start, ptrdiff_t sb_end,
 *                           ptrdiff_t ofs, ptrdiff_t len)
 */
function ff_decode_joint_neon, export=1
        cmp             x3, x4
        b.ge            .Ljoint_done
.Ljoint_outer:
        ldr             x8, [x0, x3, lsl #3]
        ldr             x9, [x1, x3, lsl #3]
        add             x8, x8, x5, lsl #2              // dst[i] + ofs
        add             x9, x9, x5, lsl #2              // src[i] + ofs
        ldr             w10, [x2, x3, lsl #2]           // scale
        lsl             w12, w10, #14
        cmp             w10, w12, asr #14
        b.ne            .Ljoint_wide

        dup             v0.4s, w12
        mov             x11, x6
        subs            x11, x11, #16
        b.lt            12f
11:
        ldp             q2, q3, [x9]
        ldp             q4, q5, [x9, #32]
        add             x9, x9, #64
        sqrdmulh        v2.4s, v2.4s, v0.4s
        sqrdmulh        v3.4s, v3.4s, v0.4s
        sqrdmulh        v4.4s, v4.4s, v0.4s
        sqrdmulh        v5.4s, v5.4s, v0.4s
        sqshl           v2.4s, v2.4s, #8
        sqshl           v3.4s, v3.4s, #8
        sqshl           v4.4s, v4.4s, #8
        sqshl           v5.4s, v5.4s, #8
        sshr            v2.4s, v2.4s, #8
        sshr            v3.4s, v3.4s, #8
        sshr            v4.4s, v4.4s, #8
        sshr            v5.4s, v5.4s, #8
        stp             q2, q3, [x8]
        stp             q4, q5, [x8, #32]
        add             x8, x8, #64
        subs            x11, x11, #16
        b.ge            11b
12:
        adds            x11, x11, #12
        b.lt            3f
13:
        ldr             q2, [x9], #16
        sqrdmulh        v2.4s, v2.4s, v0.4s
        sqshl           v2.4s, v2.4s, #8
        sshr            v2.4s, v2.4s, #8
        str             q2, [x8], #16
        subs            x11, x11, #4
        b.ge            13b
        b               3f

.Ljoint_wide:
        dup             v0.4s, w10
        mov             x11, x6
        subs            x11, x11, #16
        b.lt            2f
1:
        ldp             q2, q3, [x9]
        ldp             q4, q5, [x9, #32]
        add             x9, x9, #64
        smull           v6.2d,  v2.2s, v0.2s
        smull2          v7.2d,  v2.4s, v0.4s
        smull           v16.2d, v3.2s, v0.2s
        smull2          v17.2d, v3.4s, v0.4s
        smull           v18.2d, v4.2s, v0.2s
        smull2          v19.2d, v4.4s, v0.4s
        smull           v20.2d, v5.2s, v0.2s
        smull2          v21.2d, v5.4s, v0.4s
        rshrn           v2.2s,  v6.2d,  #17
        rshrn2          v2.4s,  v7.2d,  #17
        rshrn           v3.2s,  v16.2d, #17
        rshrn2          v3.4s,  v17.2d, #17
        rshrn           v4.2s,  v18.2d, #17
        rshrn2          v4.4s,  v19.2d, #17
        rshrn           v5.2s,  v20.2d, #17
        rshrn2          v5.4s,  v21.2d, #17
        sqshl           v2.4s,  v2.4s,  #8
        sqshl           v3.4s,  v3.4s,  #8
        sqshl           v4.4s,  v4.4s,  #8
        sqshl           v5.4s,  v5.4s,  #8
        sshr            v2.4s,  v2.4s,  #8
        sshr            v3.4s,  v3.4s,  #8
        sshr            v4.4s,  v4.4s,  #8
        sshr            v5.4s,  v5.4s,  #8
        stp             q2, q3, [x8]
        stp             q4, q5, [x8, #32]
        add             x8, x8, #64
        subs            x11, x11, #16
        b.ge            1b
2:
        adds            x11, x11, #12
        b.lt            3f
21:
        ldr             q2, [x9], #16
        smull           v6.2d, v2.2s, v0.2s
        smull2          v7.2d, v2.4s, v0.4s
        rshrn           v2.2s, v6.2d, #17
        rshrn2          v2.4s, v7.2d, #17
        sqshl           v2.4s, v2.4s, #8
        sshr            v2.4s, v2.4s, #8
        str             q2, [x8], #16
        subs            x11, x11, #4
        b.ge            21b
3:
        adds            x11, x11, #4
        b.le            5f
        mov             x13, #(1 << 16)
        mov             w14, #0x007FFFFF
        mov             w15, #-0x00800000
4:
        ldr             w12, [x9], #4
        smull           x12, w12, w10
        add             x12, x12, x13
        asr             x12, x12, #17
        cmp             w12, w14
        csel            w12, w14, w12, gt
        cmp             w12, w15
        csel            w12, w15, w12, lt
        str             w12, [x8], #4
        subs            x11, x11, #1
        b.gt            4b
5:
        add             x3, x3, #1
        cmp             x3, x4
        b.lt            .Ljoint_outer
.Ljoint_done:
        ret
endfunc

/*
 * void ff_assemble_freq_bands_neon(int32_t *dst, int32_t *src0, int32_t *src1,
 *                                  const int32_t *coeff, ptrdiff_t len)
 */
.macro sub_mul_vec dst, src, coeff, shift
        smull           v20.2d, \src\().2s, \coeff\().2s
        smull2          v21.2d, \src\().4s, \coeff\().4s
        rshrn           v22.2s, v20.2d, #\shift
        rshrn2          v22.4s, v21.2d, #\shift
        sub             \dst\().4s, \dst\().4s, v22.4s
.endm

.macro sub_mul_vec4 d0, d1, d2, d3, s0, s1, s2, s3, coeff, shift
        smull           v24.2d, \s0\().2s, \coeff\().2s
        smull2          v25.2d, \s0\().4s, \coeff\().4s
        smull           v26.2d, \s1\().2s, \coeff\().2s
        smull2          v27.2d, \s1\().4s, \coeff\().4s
        smull           v28.2d, \s2\().2s, \coeff\().2s
        smull2          v29.2d, \s2\().4s, \coeff\().4s
        smull           v30.2d, \s3\().2s, \coeff\().2s
        smull2          v31.2d, \s3\().4s, \coeff\().4s
        rshrn           v24.2s, v24.2d, #\shift
        rshrn2          v24.4s, v25.2d, #\shift
        rshrn           v26.2s, v26.2d, #\shift
        rshrn2          v26.4s, v27.2d, #\shift
        rshrn           v28.2s, v28.2d, #\shift
        rshrn2          v28.4s, v29.2d, #\shift
        rshrn           v30.2s, v30.2d, #\shift
        rshrn2          v30.4s, v31.2d, #\shift
        sub             \d0\().4s, \d0\().4s, v24.4s
        sub             \d1\().4s, \d1\().4s, v26.4s
        sub             \d2\().4s, \d2\().4s, v28.4s
        sub             \d3\().4s, \d3\().4s, v30.4s
.endm

.macro sub_sqrdmulh4 d0, d1, d2, d3, s0, s1, s2, s3, coeff
        sqrdmulh        v24.4s, \s0\().4s, \coeff\().4s
        sqrdmulh        v25.4s, \s1\().4s, \coeff\().4s
        sqrdmulh        v26.4s, \s2\().4s, \coeff\().4s
        sqrdmulh        v27.4s, \s3\().4s, \coeff\().4s
        sub             \d0\().4s, \d0\().4s, v24.4s
        sub             \d1\().4s, \d1\().4s, v25.4s
        sub             \d2\().4s, \d2\().4s, v26.4s
        sub             \d3\().4s, \d3\().4s, v27.4s
.endm

function ff_assemble_freq_bands_neon, export=1
        // Pass 0: fused 4x filter0 (shift 22), 16 ints/iter
        ldr             q0, [x3]                        // coeff[0..3]
        dup             v4.4s, v0.s[0]
        dup             v5.4s, v0.s[1]
        dup             v6.4s, v0.s[2]
        dup             v7.4s, v0.s[3]
        mov             x5, x1                          // src0
        mov             x6, x2                          // src1
        mov             x7, x4                          // len
        subs            x7, x7, #16
        b.lt            15f
1:
        ldp             q16, q17, [x5]
        ldp             q18, q19, [x5, #32]
        ldp             q20, q21, [x6]
        ldp             q22, q23, [x6, #32]
        sub_mul_vec4    v16, v17, v18, v19, v20, v21, v22, v23, v4, 22
        sub_mul_vec4    v20, v21, v22, v23, v16, v17, v18, v19, v5, 22
        sub_mul_vec4    v16, v17, v18, v19, v20, v21, v22, v23, v6, 22
        sub_mul_vec4    v20, v21, v22, v23, v16, v17, v18, v19, v7, 22
        stp             q16, q17, [x5]
        stp             q18, q19, [x5, #32]
        stp             q20, q21, [x6]
        stp             q22, q23, [x6, #32]
        add             x5, x5, #64
        add             x6, x6, #64
        subs            x7, x7, #16
        b.ge            1b
15:
        adds            x7, x7, #12
        b.lt            2f
16:
        ldr             q16, [x5]
        ldr             q17, [x6]
        sub_mul_vec     v16, v17, v4, 22
        sub_mul_vec     v17, v16, v5, 22
        sub_mul_vec     v16, v17, v6, 22
        sub_mul_vec     v17, v16, v7, 22
        str             q16, [x5], #16
        str             q17, [x6], #16
        subs            x7, x7, #4
        b.ge            16b
2:
        adds            x7, x7, #4
        b.le            4f
        ldp             w8,  w9,  [x3]
        ldp             w10, w11, [x3, #8]
        mov             x12, #(1 << 21)
3:
        ldr             w13, [x5]
        ldr             w14, [x6]
        smull           x15, w14, w8
        add             x15, x15, x12
        asr             x15, x15, #22
        sub             w13, w13, w15
        smull           x15, w13, w9
        add             x15, x15, x12
        asr             x15, x15, #22
        sub             w14, w14, w15
        smull           x15, w14, w10
        add             x15, x15, x12
        asr             x15, x15, #22
        sub             w13, w13, w15
        smull           x15, w13, w11
        add             x15, x15, x12
        asr             x15, x15, #22
        sub             w14, w14, w15
        str             w13, [x5], #4
        str             w14, [x6], #4
        subs            x7, x7, #1
        b.gt            3b
4:
        // Pass 1: 8 iterations of fused 3x filter1 (shift 23), sqrdmulh fast path
        mov             x8, #0
        add             x9, x3, #(4*4)                  // &coeff[4]
        add             x10, x3, #(12*4)                // &coeff[12]
        mov             x12, #(1 << 22)
5:
        ldr             w11, [x9,  x8, lsl #2]          // coeff[i + 4]
        ldr             w16, [x10, x8, lsl #2]          // coeff[i + 12]
        lsl             w13, w11, #8
        lsl             w14, w16, #8
        dup             v4.4s, w13
        dup             v5.4s, w14
        mov             x5, x1
        mov             x6, x2
        mov             x7, x4
        subs            x7, x7, #16
        b.lt            65f
6:
        ldp             q16, q17, [x5]
        ldp             q18, q19, [x5, #32]
        ldp             q20, q21, [x6]
        ldp             q22, q23, [x6, #32]
        sub_sqrdmulh4   v16, v17, v18, v19, v20, v21, v22, v23, v4
        sub_sqrdmulh4   v20, v21, v22, v23, v16, v17, v18, v19, v5
        sub_sqrdmulh4   v16, v17, v18, v19, v20, v21, v22, v23, v4
        stp             q16, q17, [x5]
        stp             q18, q19, [x5, #32]
        stp             q20, q21, [x6]
        stp             q22, q23, [x6, #32]
        add             x5, x5, #64
        add             x6, x6, #64
        subs            x7, x7, #16
        b.ge            6b
65:
        adds            x7, x7, #12
        b.lt            7f
66:
        ldr             q16, [x5]
        ldr             q17, [x6]
        sqrdmulh        v24.4s, v17.4s, v4.4s
        sub             v16.4s, v16.4s, v24.4s
        sqrdmulh        v24.4s, v16.4s, v5.4s
        sub             v17.4s, v17.4s, v24.4s
        sqrdmulh        v24.4s, v17.4s, v4.4s
        sub             v16.4s, v16.4s, v24.4s
        str             q16, [x5], #16
        str             q17, [x6], #16
        subs            x7, x7, #4
        b.ge            66b
7:
        adds            x7, x7, #4
        b.le            9f
8:
        ldr             w13, [x5]
        ldr             w14, [x6]
        smull           x15, w14, w11
        add             x15, x15, x12
        asr             x15, x15, #23
        sub             w13, w13, w15
        smull           x15, w13, w16
        add             x15, x15, x12
        asr             x15, x15, #23
        sub             w14, w14, w15
        smull           x15, w14, w11
        add             x15, x15, x12
        asr             x15, x15, #23
        sub             w13, w13, w15
        str             w13, [x5], #4
        str             w14, [x6], #4
        subs            x7, x7, #1
        b.gt            8b
9:
        sub             x1, x1, #4                      // src0--
        add             x8, x8, #1
        cmp             x8, #8
        b.lt            5b

        // Pass 2: interleave src1 and ++src0 into dst, 8 pairs/iter
        add             x1, x1, #4
        mov             x7, x4
        subs            x7, x7, #8
        b.lt            105f
10:
        ldp             q0, q2, [x2], #32               // src1
        ldp             q1, q3, [x1], #32               // src0 + 1
        zip1            v4.4s, v0.4s, v1.4s
        zip2            v5.4s, v0.4s, v1.4s
        zip1            v6.4s, v2.4s, v3.4s
        zip2            v7.4s, v2.4s, v3.4s
        stp             q4, q5, [x0]
        stp             q6, q7, [x0, #32]
        add             x0, x0, #64
        subs            x7, x7, #8
        b.ge            10b
105:
        adds            x7, x7, #4
        b.lt            11f
        ldr             q0, [x2], #16
        ldr             q1, [x1], #16
        st2             {v0.4s, v1.4s}, [x0], #32
        sub             x7, x7, #4
11:
        adds            x7, x7, #4
        b.le            13f
12:
        ldr             w13, [x2], #4
        ldr             w14, [x1], #4
        stp             w13, w14, [x0], #8
        subs            x7, x7, #1
        b.gt            12b
13:
        ret
endfunc
