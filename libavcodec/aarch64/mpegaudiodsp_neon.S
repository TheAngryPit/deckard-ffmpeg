/*
 * Copyright (c) 2014 Janne Grunau <janne-libav@jannau.net>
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

#define FRAC_BITS   23   // fractional bits for sb_samples and dct
#define WFRAC_BITS  16   // fractional bits for window
#define OUT_SHIFT (WFRAC_BITS + FRAC_BITS - 15)

const   tbl_rev128_s, align=4
        .byte           12, 13, 14, 15
        .byte            8,  9, 10, 11
        .byte            4,  5,  6,  7
        .byte            0,  1,  2,  3
endconst

.macro   apply_window   type, st
function ff_mpadsp_apply_window_\type\()_neon, export=1
        mov             x7,  x0
        add             x8,  x0,  #512<<2
        ld1             {v0.4s,v1.4s,v2.4s,v3.4s},  [x7],  #64
        ld1             {v4.4s,v5.4s,v6.4s,v7.4s},  [x7],  #64
        st1             {v0.4s,v1.4s,v2.4s,v3.4s},  [x8],  #64
        st1             {v4.4s,v5.4s,v6.4s,v7.4s},  [x8],  #64
        movrel          x15, tbl_rev128_s
        ld1             {v27.4s}, [x15]
.ifc \type, fixed
        lsl             x4,  x4,  #1
.else
        lsl             x4,  x4,  #2
.endif
        add             x10, x0,  #45<<2
        add             x0,  x0,  #16<<2
        add             x1,  x1,  #16<<2
        add             x5,  x3,  x4,  lsl #5
        sub             x5,  x5,  x4            // samples2
        neg             x13, x4                 // -incr
        mov             x9,  #64<<2
.ifc \type, fixed
        ld1r            {v16.2s}, [x2]          // dither_state
        sxtl            v16.2d, v16.2s
        movi            v29.16b, #0
        movi            v30.2d, #(1<<OUT_SHIFT)-1
        trn1            v31.2d, v29.2d, v30.2d
        trn2            v30.2d, v30.2d, v29.2d
        trn1            v16.2d, v16.2d, v29.2d
.else
        movi            v16.4s, #0
        movi            v28.4s, #0
.endif
        mov             x14, #4
1:
        mov             x8,  x0
        sub             x7,  x1,  #3<<2
        sub             x6,  x1,  x14, lsl #4
        add             x7,  x7,  x14, lsl #4
        add             x11, x6, #(32)<<2      // w  + 32
        add             x12, x7, #(32)<<2      // w2 + 32
        mov             x15, #8
        movi            v17.16b, #0
        movi            v18.16b, #0
        movi            v19.16b, #0
2:
        subs            x15, x15, #1
        ld1             {v0.4s},  [x8],  x9
        ld1             {v1.4s},  [x10], x9
        ld1             {v2.4s},  [x6],  x9
        ld1             {v3.4s},  [x7],  x9
        tbl             v6.16b, {v0.16b}, v27.16b
        tbl             v7.16b, {v1.16b}, v27.16b
        ld1             {v4.4s},  [x11], x9
        ld1             {v5.4s},  [x12], x9
        MLA             v16, v2, v0
        MLA2            v17, v2, v0
        MLS             v18, v3, v6
        MLS2            v19, v3, v6
        MLS             v16, v4, v7
        MLS2            v17, v4, v7
        MLS             v18, v5, v1
        MLS2            v19, v5, v1
        b.gt            2b

        cmp             x14, #4
        sub             x10, x10, #64<<5        // 64 * 8 * sizeof(int32_t)

.ifc \type, fixed
        and             v28.16b, v16.16b, v30.16b
        ext             v28.16b, v29.16b, v28.16b, #8

        b.eq            4f
        round_sample    v19, 1, 1
4:
        round_sample    v16, 1, 0
        shrn            v16.2s, v16.2d,  #OUT_SHIFT
        round_sample    v19, 0, 0
        shrn            v19.2s, v19.2d,  #OUT_SHIFT
        round_sample    v17, 0, 1
        round_sample    v18, 1, 1
        round_sample    v17, 1, 0
        shrn2           v16.4s, v17.2d,  #OUT_SHIFT
        round_sample    v18, 0, 0
        shrn2           v19.4s, v18.2d,  #OUT_SHIFT
        sqxtn           v16.4h, v16.4s
        sqxtn           v18.4h, v19.4s
.else
        ext             v18.16b, v18.16b, v18.16b, #8
.endif

        st1             {v16.\st\()}[0], [x3], x4
        b.eq            4f
        st1             {v18.\st\()}[1], [x5], x13
4:
        st1             {v16.\st\()}[1], [x3], x4
        st1             {v18.\st\()}[0], [x5], x13
        st1             {v16.\st\()}[2], [x3], x4
        st1             {v18.\st\()}[3], [x5], x13
        st1             {v16.\st\()}[3], [x3], x4
        st1             {v18.\st\()}[2], [x5], x13

        mov             v16.16b, v28.16b

        subs            x14, x14, #1
        add             x0,  x0,  #4<<2
        sub             x10, x10, #4<<2
        b.gt            1b

// computing samples[16]
        add             x6,  x1,  #32<<2
        ld1             {v0.2s},  [x6],  x9
        ld1             {v1.2s},  [x0],  x9
.rept   3
        ld1             {v2.2s},  [x6],  x9
        ld1             {v3.2s},  [x0],  x9
        MLS             v16, v0,  v1
        ld1             {v0.2s},  [x6],  x9
        ld1             {v1.2s},  [x0],  x9
        MLS             v16, v2,  v3
.endr
        ld1             {v2.2s},  [x6],  x9
        ld1             {v3.2s},  [x0],  x9
        MLS             v16, v0,  v1
        MLS             v16, v2,  v3

.ifc \type, fixed
        and             v28.16b, v16.16b, v30.16b
        shrn            v20.2s,  v16.2d,  #OUT_SHIFT
        xtn             v28.2s,  v28.2d
        sqxtn           v20.4h,  v20.4s
        st1             {v28.s}[0], [x2]        // save dither_state
        st1             {v20.h}[0], [x3]
.else
        st1             {v16.s}[0], [x3]
.endif

        ret
endfunc
.purgem round_sample
.purgem MLA
.purgem MLA2
.purgem MLS
.purgem MLS2
.endm


.macro  round_sample    r, idx, next
        add             \r\().2d, \r\().2d, v28.2d
.if \idx == 0
        and             v28.16b,  \r\().16b,  v30.16b
.else // \idx == 1
        and             v28.16b,  \r\().16b,  v31.16b
.endif
.if \idx != \next
  .if \next == 0
        ext             v28.16b, v28.16b, v29.16b, #8
  .else
        ext             v28.16b, v29.16b, v28.16b, #8
  .endif
.endif
.endm
.macro  MLA             d, s1, s2
        smlal           \d\().2d, \s1\().2s, \s2\().2s
.endm
.macro  MLA2            d, s1, s2
        smlal2          \d\().2d, \s1\().4s, \s2\().4s
.endm
.macro  MLS             d, s1, s2
        smlsl           \d\().2d, \s1\().2s, \s2\().2s
.endm
.macro  MLS2            d, s1, s2
        smlsl2          \d\().2d, \s1\().4s, \s2\().4s
.endm
apply_window fixed, h


// nothing to do for round_sample and ML{A,S}2
.macro  round_sample    r, idx, next
.endm
.macro  MLA2            d, s1, s2
.endm
.macro  MLS2            d, s1, s2
.endm
.macro  MLA             d, s1, s2
        fmla            \d\().4s, \s1\().4s, \s2\().4s
.endm
.macro  MLS             d, s1, s2
        fmls            \d\().4s, \s1\().4s, \s2\().4s
.endm
apply_window float, s

const   dct32_cos_neon, align=4
        .float  0.50060299823519630134,  0.50547095989754365998,  0.51544730992262454697,  0.53104259108978417447
        .float  0.55310389603444452782,  0.58293496820613387367,  0.62250412303566481615,  0.67480834145500574602
        .float -10.19000812354805681150, -3.40760841846871878570, -2.05778100995341155085, -1.48416461631416627724
        .float -1.16943993343288495515, -0.97256823786196069369, -0.83934964541552703873, -0.74453627100229844977
        .float  0.50241928618815570551,  0.52249861493968888062,  0.56694403481635770368,  0.64682178335999012954
        .float  0.78815462345125022473,  1.06067768599034747134,  1.72244709823833392782,  5.10114861868916385802
        .float  0.50979557910415916894,  0.60134488693504528054,  0.89997622313641570463,  2.56291544774150617881
        .float  1.0,                     1.0,                     1.30656296487637652785,  0.54119610014619698439
        .float  0.70710678118654752440,  0.70710678118654752440,  0.70710678118654752440,  0.70710678118654752440
        .word   0, 0, 0x80000000, 0x80000000
endconst

const   imdct36_cos_neon, align=4
        .float  0.98480775301220805936,  0.93969262078590838405,  0.86602540378443864676, -0.76604444311897803520
        .float -0.64278760968653932632,  0.50000000000000000000, -0.50000000000000000000, -0.34202014332566873304
        .float -0.17364817766693034885,  0.50190991877167369479,  0.51763809020504152469,  0.55168895948124587824
        .float  0.61038729438072803416,  0.70710678118654752439,  0.87172339781054900991,  1.18310079157624925896
        .float  1.93185165257813657349,  5.73685662283492756461,  0.0,                     0.0
endconst

.macro  REV4_NEON dst, src
        rev64           \dst\().4s, \src\().4s
        ext             \dst\().16b, \dst\().16b, \dst\().16b, #8
.endm

.macro  BF_NEON a, b, c, t
        fsub            \t\().4s, \a\().4s, \b\().4s
        fadd            \b\().4s, \a\().4s, \b\().4s
        fmul            \a\().4s, \t\().4s, \c\().4s
.endm

.macro  BF2_NEON x, sign, c3, t
        REV4_NEON       \t, \x
        eor             \x\().16b, \x\().16b, \sign\().16b
        fadd            \x\().4s,  \x\().4s,  \t\().4s
        fmul            \x\().4s,  \x\().4s,  \c3\().4s
.endm

.macro  TRANSPOSE4_NEON r0, r1, r2, r3, t0, t1, t2, t3
        trn1            \t0\().4s, \r0\().4s, \r1\().4s
        trn2            \t1\().4s, \r0\().4s, \r1\().4s
        trn1            \t2\().4s, \r2\().4s, \r3\().4s
        trn2            \t3\().4s, \r2\().4s, \r3\().4s
        trn1            \r0\().2d, \t0\().2d, \t2\().2d
        trn1            \r1\().2d, \t1\().2d, \t3\().2d
        trn2            \r2\().2d, \t0\().2d, \t2\().2d
        trn2            \r3\().2d, \t1\().2d, \t3\().2d
.endm

.macro  DCT32_PASS5_NEON A, B, C, D, s, t0, t1, t2
        fsub            \t0\().4s, \A\().4s, \B\().4s
        fadd            \A\().4s,  \A\().4s, \B\().4s
        fmul            \B\().4s,  \t0\().4s, \s\().4s
        fsub            \t1\().4s, \D\().4s, \C\().4s
        fadd            \C\().4s,  \C\().4s, \D\().4s
        fmul            \D\().4s,  \t1\().4s, \s\().4s
        fadd            \C\().4s,  \C\().4s, \D\().4s
        fadd            \t0\().4s, \A\().4s, \C\().4s
        ins             \A\().d[1], \t0\().d[1]
        fadd            \t1\().4s, \C\().4s, \B\().4s
        ins             \C\().d[1], \t1\().d[1]
        fadd            \t2\().4s, \B\().4s, \D\().4s
        ins             \B\().d[1], \t2\().d[1]
.endm

// void ff_dct32_float_neon(float *out, const float *in)
function ff_dct32_float_neon, export=1
        ld1             {v0.4s, v1.4s, v2.4s, v3.4s}, [x1], #64
        ld1             {v4.4s, v5.4s, v6.4s, v7.4s}, [x1]
        movrel          x2, dct32_cos_neon
        ld1             {v16.4s, v17.4s, v18.4s, v19.4s}, [x2], #64

        // Pass 1
        REV4_NEON       v20, v7
        BF_NEON         v0, v20, v16, v24
        REV4_NEON       v21, v6
        BF_NEON         v1, v21, v17, v24
        REV4_NEON       v22, v3
        BF_NEON         v4, v22, v18, v24
        REV4_NEON       v23, v2
        BF_NEON         v5, v23, v19, v24

        // Pass 2
        ld1             {v16.4s, v17.4s, v18.4s, v19.4s}, [x2], #64
        BF_NEON         v20, v22, v16, v24
        BF_NEON         v21, v23, v17, v24
        BF_NEON         v0,  v4,  v16, v24
        BF_NEON         v1,  v5,  v17, v24

        // Pass 3
        REV4_NEON       v23, v23
        BF_NEON         v22, v23, v18, v24
        REV4_NEON       v1,  v1
        BF_NEON         v0,  v1,  v18, v24
        REV4_NEON       v21, v21
        BF_NEON         v20, v21, v18, v24
        REV4_NEON       v5,  v5
        BF_NEON         v4,  v5,  v18, v24

        // Pass 4
        ld1             {v16.4s, v17.4s}, [x2]
        BF2_NEON        v23, v17, v19, v24      // Q0
        BF2_NEON        v21, v17, v19, v24      // Q2
        BF2_NEON        v22, v17, v19, v24      // Q1
        BF2_NEON        v20, v17, v19, v24      // Q3
        BF2_NEON        v5,  v17, v19, v24      // Q4
        BF2_NEON        v1,  v17, v19, v24      // Q6
        BF2_NEON        v4,  v17, v19, v24      // Q5
        BF2_NEON        v0,  v17, v19, v24      // Q7

        // Park odd quads in v17, v18, v19, v24 so v0..v7 are free
        mov             v17.16b, v5.16b
        mov             v18.16b, v1.16b
        mov             v19.16b, v4.16b
        mov             v24.16b, v0.16b
        movi            v31.16b, #0

        // Even group: transpose + Pass 5 + Pass 6 stage 1 -> v0, v2, v4, v6
        TRANSPOSE4_NEON v23, v21, v22, v20, v25, v26, v27, v28
        DCT32_PASS5_NEON v23, v21, v22, v20, v16, v25, v26, v27

        uzp1            v25.4s, v23.4s, v22.4s
        uzp1            v26.4s, v21.4s, v20.4s
        uzp2            v27.4s, v23.4s, v22.4s
        uzp2            v28.4s, v21.4s, v20.4s
        ext             v29.16b, v27.16b, v28.16b, #4
        ext             v30.16b, v28.16b, v31.16b, #4
        fadd            v27.4s, v27.4s, v29.4s
        fadd            v28.4s, v28.4s, v30.4s
        zip1            v0.4s,  v25.4s, v27.4s
        zip2            v2.4s,  v25.4s, v27.4s
        zip1            v4.4s,  v26.4s, v28.4s
        zip2            v6.4s,  v26.4s, v28.4s

        // Odd group: transpose + Pass 5 + Pass 6 stage 1 -> v1, v3, v5, v7
        TRANSPOSE4_NEON v17, v18, v19, v24, v25, v26, v27, v28
        DCT32_PASS5_NEON v17, v18, v19, v24, v16, v25, v26, v27

        uzp1            v25.4s, v17.4s, v19.4s
        uzp1            v26.4s, v18.4s, v24.4s
        uzp2            v27.4s, v17.4s, v19.4s
        uzp2            v28.4s, v18.4s, v24.4s
        ext             v29.16b, v27.16b, v28.16b, #4
        ext             v30.16b, v28.16b, v31.16b, #4
        fadd            v27.4s, v27.4s, v29.4s
        fadd            v28.4s, v28.4s, v30.4s
        zip1            v1.4s,  v25.4s, v27.4s
        zip2            v3.4s,  v25.4s, v27.4s
        zip1            v5.4s,  v26.4s, v28.4s
        zip2            v7.4s,  v26.4s, v28.4s

        // Pass 6 stage 2: O[i] += O[i+1] for i = 0..14
        ext             v25.16b, v1.16b, v3.16b, #4
        ext             v26.16b, v3.16b, v5.16b, #4
        ext             v27.16b, v5.16b, v7.16b, #4
        ext             v28.16b, v7.16b, v31.16b, #4
        fadd            v1.4s,  v1.4s,  v25.4s
        fadd            v3.4s,  v3.4s,  v26.4s
        fadd            v5.4s,  v5.4s,  v27.4s
        fadd            v7.4s,  v7.4s,  v28.4s

        // Interleave even and odd directly on store
        st2             {v0.4s, v1.4s}, [x0], #32
        st2             {v2.4s, v3.4s}, [x0], #32
        st2             {v4.4s, v5.4s}, [x0], #32
        st2             {v6.4s, v7.4s}, [x0]
        ret
endfunc

.macro  DCT9_NEON x0, x1, x2, x3, x4, x5, x6, x7, x8
        fadd            v28.4s, \x4\().4s, \x8\().4s
        fsub            v28.4s, v28.4s, \x2\().4s
        mov             v29.16b, \x0\().16b
        fmla            v29.4s, \x6\().4s, v1.s[1]
        fsub            v30.4s, \x0\().4s, \x6\().4s
        mov             v23.16b, v30.16b
        fmls            v23.4s, v28.4s, v1.s[1]
        fadd            v24.4s, v30.4s, v28.4s

        fadd            v28.4s, \x2\().4s, \x4\().4s
        fmul            v28.4s, v28.4s, v0.s[1]
        fsub            v30.4s, \x4\().4s, \x8\().4s
        fmul            v30.4s, v30.4s, v2.s[0]
        fadd            v31.4s, \x2\().4s, \x8\().4s
        fmul            v31.4s, v31.4s, v0.s[3]

        fsub            v25.4s, v29.4s, v28.4s
        fsub            v25.4s, v25.4s, v31.4s
        fadd            v26.4s, v29.4s, v28.4s
        fadd            v26.4s, v26.4s, v30.4s
        fadd            v27.4s, v29.4s, v31.4s
        fsub            v27.4s, v27.4s, v30.4s

        fadd            v28.4s, \x5\().4s, \x7\().4s
        fsub            v28.4s, \x1\().4s, v28.4s
        fmul            \x2\().4s, v28.4s, v0.s[2]

        fadd            v28.4s, \x1\().4s, \x5\().4s
        fmul            v28.4s, v28.4s, v0.s[0]
        fsub            v29.4s, \x5\().4s, \x7\().4s
        fmul            v29.4s, v29.4s, v1.s[3]
        fmul            v30.4s, \x3\().4s, v0.s[2]
        fadd            v31.4s, \x1\().4s, \x7\().4s
        fmul            v31.4s, v31.4s, v1.s[0]

        fadd            \x0\().4s, v28.4s, v29.4s
        fadd            \x0\().4s, \x0\().4s, v30.4s
        fadd            \x6\().4s, v28.4s, v31.4s
        fsub            \x6\().4s, \x6\().4s, v30.4s
        fsub            \x4\().4s, v29.4s, v31.4s
        fsub            \x4\().4s, \x4\().4s, v30.4s

        mov             \x1\().16b, v26.16b
        mov             \x3\().16b, v23.16b
        mov             \x5\().16b, v25.16b
        mov             \x7\().16b, v27.16b
        mov             \x8\().16b, v24.16b
.endm

.macro  WIN_PAIR_NEON t1, t0, ra, rb
        ldr             q27, [x1, #(\ra)*16]
        ldr             q28, [x3, #(\ra)*16]
        ldr             q29, [x1, #(\rb)*16]
        ldr             q30, [x3, #(\rb)*16]
        fmla            v27.4s, \t1\().4s, v28.4s
        fmla            v29.4s, \t1\().4s, v30.4s
        str             q27, [x0, #(\ra)*128]
        str             q29, [x0, #(\rb)*128]
        ldr             q28, [x3, #(20+(\ra))*16]
        ldr             q30, [x3, #(20+(\rb))*16]
        fmul            v27.4s, \t0\().4s, v28.4s
        fmul            v29.4s, \t0\().4s, v30.4s
        str             q27, [x1, #(\ra)*16]
        str             q29, [x1, #(\rb)*16]
.endm

.macro  IMDCT_PAIR_NEON e0, e1, o0, o1, c_lo, c_hi, ra, rb, rc, rd
        fadd            v23.4s, \e1\().4s, \e0\().4s
        fsub            v24.4s, \e1\().4s, \e0\().4s
        fadd            v25.4s, \o1\().4s, \o0\().4s
        fsub            v26.4s, \o1\().4s, \o0\().4s
        fmul            v25.4s, v25.4s, \c_lo
        fmul            v26.4s, v26.4s, \c_hi
        fadd            v31.4s, v23.4s, v25.4s
        fsub            v23.4s, v23.4s, v25.4s
        WIN_PAIR_NEON   v23, v31, \ra, \rb
        fadd            v31.4s, v24.4s, v26.4s
        fsub            v24.4s, v24.4s, v26.4s
        WIN_PAIR_NEON   v24, v31, \rc, \rd
.endm

// void ff_four_imdct36_float_neon(float *out, float *buf, float *in, float *win)
function ff_four_imdct36_float_neon, export=1
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]

        movrel          x4, imdct36_cos_neon
        ld1             {v0.4s, v1.4s, v2.4s, v3.4s}, [x4], #64
        ld1             {v4.2s}, [x4]

        add             x5, x2, #72
        add             x6, x2, #144
        add             x7, x2, #216

        // Load & transpose 4 subbands x 18 rows -> v5..v22
        ldr             q5,  [x2, #0]
        ldr             q6,  [x5, #0]
        ldr             q7,  [x6, #0]
        ldr             q8,  [x7, #0]
        TRANSPOSE4_NEON v5, v6, v7, v8, v28, v29, v30, v31

        ldr             q9,  [x2, #16]
        ldr             q10, [x5, #16]
        ldr             q11, [x6, #16]
        ldr             q12, [x7, #16]
        TRANSPOSE4_NEON v9, v10, v11, v12, v28, v29, v30, v31

        ldr             q13, [x2, #32]
        ldr             q14, [x5, #32]
        ldr             q15, [x6, #32]
        ldr             q16, [x7, #32]
        TRANSPOSE4_NEON v13, v14, v15, v16, v28, v29, v30, v31

        ldr             q17, [x2, #48]
        ldr             q18, [x5, #48]
        ldr             q19, [x6, #48]
        ldr             q20, [x7, #48]
        TRANSPOSE4_NEON v17, v18, v19, v20, v28, v29, v30, v31

        ldr             d21, [x2, #64]
        ldr             d28, [x5, #64]
        ldr             d22, [x6, #64]
        ldr             d29, [x7, #64]
        trn1            v30.4s, v21.4s, v28.4s
        trn2            v31.4s, v21.4s, v28.4s
        trn1            v28.4s, v22.4s, v29.4s
        trn2            v29.4s, v22.4s, v29.4s
        trn1            v21.2d, v30.2d, v28.2d
        trn1            v22.2d, v31.2d, v29.2d

        // Pre-add pass 1: for (i = 17; i >= 1; i--) in[i] += in[i-1]
        fadd            v22.4s, v22.4s, v21.4s
        fadd            v21.4s, v21.4s, v20.4s
        fadd            v20.4s, v20.4s, v19.4s
        fadd            v19.4s, v19.4s, v18.4s
        fadd            v18.4s, v18.4s, v17.4s
        fadd            v17.4s, v17.4s, v16.4s
        fadd            v16.4s, v16.4s, v15.4s
        fadd            v15.4s, v15.4s, v14.4s
        fadd            v14.4s, v14.4s, v13.4s
        fadd            v13.4s, v13.4s, v12.4s
        fadd            v12.4s, v12.4s, v11.4s
        fadd            v11.4s, v11.4s, v10.4s
        fadd            v10.4s, v10.4s, v9.4s
        fadd            v9.4s,  v9.4s,  v8.4s
        fadd            v8.4s,  v8.4s,  v7.4s
        fadd            v7.4s,  v7.4s,  v6.4s
        fadd            v6.4s,  v6.4s,  v5.4s

        // Pre-add pass 2: for (i = 17; i >= 3; i -= 2) in[i] += in[i-2]
        fadd            v22.4s, v22.4s, v20.4s
        fadd            v20.4s, v20.4s, v18.4s
        fadd            v18.4s, v18.4s, v16.4s
        fadd            v16.4s, v16.4s, v14.4s
        fadd            v14.4s, v14.4s, v12.4s
        fadd            v12.4s, v12.4s, v10.4s
        fadd            v10.4s, v10.4s, v8.4s
        fadd            v8.4s,  v8.4s,  v6.4s

        // Two 9-point DCTs (even and odd)
        DCT9_NEON       v5, v7, v9,  v11, v13, v15, v17, v19, v21
        DCT9_NEON       v6, v8, v10, v12, v14, v16, v18, v20, v22

        // Butterflies + window + overlap-add
        IMDCT_PAIR_NEON v5,  v7,  v6,  v8,  v2.s[1], v4.s[1],  9, 8, 17, 0
        IMDCT_PAIR_NEON v9,  v11, v10, v12, v2.s[2], v4.s[0], 10, 7, 16, 1
        IMDCT_PAIR_NEON v13, v15, v14, v16, v2.s[3], v3.s[3], 11, 6, 15, 2
        IMDCT_PAIR_NEON v17, v19, v18, v20, v3.s[0], v3.s[2], 12, 5, 14, 3

        // Final pair j = 4 (rows 13, 4)
        fmul            v25.4s, v22.4s, v3.s[1]
        fadd            v31.4s, v21.4s, v25.4s
        fsub            v23.4s, v21.4s, v25.4s
        WIN_PAIR_NEON   v23, v31, 13, 4

        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
        ret
endfunc
