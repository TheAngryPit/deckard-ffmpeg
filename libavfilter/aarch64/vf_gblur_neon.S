/*
 * AArch64 NEON optimizations for gblur filter (0-ULP IEEE-754 exact)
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

.macro TRANSPOSE_4X4S r0, r1, r2, r3, t0, t1, t2, t3
        trn1            \t0\().4s, \r0\().4s, \r1\().4s
        trn2            \t1\().4s, \r0\().4s, \r1\().4s
        trn1            \t2\().4s, \r2\().4s, \r3\().4s
        trn2            \t3\().4s, \r2\().4s, \r3\().4s
        trn1            \r0\().2d, \t0\().2d, \t2\().2d
        trn1            \r1\().2d, \t1\().2d, \t3\().2d
        trn2            \r2\().2d, \t0\().2d, \t2\().2d
        trn2            \r3\().2d, \t1\().2d, \t3\().2d
.endm

.macro LOAD_4ROWS base, s1, s2, s3, r0, r1, r2, r3
        ldr             q\r0, [\base]
        ldr             q\r1, [\base, \s1]
        ldr             q\r2, [\base, \s2]
        ldr             q\r3, [\base, \s3]
.endm

.macro STORE_4ROWS base, s1, s2, s3, r0, r1, r2, r3
        str             q\r0, [\base]
        str             q\r1, [\base, \s1]
        str             q\r2, [\base, \s2]
        str             q\r3, [\base, \s3]
.endm

.macro LOAD_4SCALARS base, s1, s2, s3, vreg
        add             x14, \base, \s1
        add             x15, \base, \s2
        add             x16, \base, \s3
        ld1             {\vreg\().s}[0], [\base]
        ld1             {\vreg\().s}[1], [x14]
        ld1             {\vreg\().s}[2], [x15]
        ld1             {\vreg\().s}[3], [x16]
.endm

.macro STORE_4SCALARS base, s1, s2, s3, vreg
        add             x14, \base, \s1
        add             x15, \base, \s2
        add             x16, \base, \s3
        st1             {\vreg\().s}[0], [\base]
        st1             {\vreg\().s}[1], [x14]
        st1             {\vreg\().s}[2], [x15]
        st1             {\vreg\().s}[3], [x16]
.endm

// ============================================================================
// void ff_postscale_slice_neon(float *ptr, int length,
//                              float postscale, float min, float max)
// x0=ptr, w1=length, s0=postscale, s1=min, s2=max
// ============================================================================
function ff_postscale_slice_neon, export=1
        cmp             w1, #0
        ble             9f
        dup             v0.4s, v0.s[0]
        dup             v1.4s, v1.s[0]
        dup             v2.4s, v2.s[0]

        subs            w1, w1, #16
        blt             2f
1:
        ldp             q3, q4, [x0]
        ldp             q5, q6, [x0, #32]
        fmul            v3.4s, v3.4s, v0.4s
        fmul            v4.4s, v4.4s, v0.4s
        fmul            v5.4s, v5.4s, v0.4s
        fmul            v6.4s, v6.4s, v0.4s
        fmax            v3.4s, v3.4s, v1.4s
        fmax            v4.4s, v4.4s, v1.4s
        fmax            v5.4s, v5.4s, v1.4s
        fmax            v6.4s, v6.4s, v1.4s
        fmin            v3.4s, v3.4s, v2.4s
        fmin            v4.4s, v4.4s, v2.4s
        fmin            v5.4s, v5.4s, v2.4s
        fmin            v6.4s, v6.4s, v2.4s
        stp             q3, q4, [x0]
        stp             q5, q6, [x0, #32]
        add             x0, x0, #64
        subs            w1, w1, #16
        bge             1b

2:
        adds            w1, w1, #12
        blt             4f
3:
        ldr             q3, [x0]
        fmul            v3.4s, v3.4s, v0.4s
        fmax            v3.4s, v3.4s, v1.4s
        fmin            v3.4s, v3.4s, v2.4s
        str             q3, [x0], #16
        subs            w1, w1, #4
        bge             3b

4:
        adds            w1, w1, #4
        ble             9f
5:
        ldr             s3, [x0]
        fmul            s3, s3, s0
        fmax            s3, s3, s1
        fmin            s3, s3, s2
        str             s3, [x0], #4
        subs            w1, w1, #1
        bgt             5b
9:
        ret
endfunc

// ============================================================================
// void ff_verti_slice_neon(float *buffer, int width, int height,
//                          int column_begin, int column_end, int steps,
//                          float nu, float bscale)
// x0=buffer, w1=width, w2=height, w3=cbegin, w4=cend, w5=steps, s0=nu, s1=bscale
// Uses 8-strip (32-float) interleaved chains with separate fmul+fadd for exact
// 0-ULP IEEE-754 parity with scalar C and full FP pipe saturation.
// ============================================================================
function ff_verti_slice_neon, export=1
        sub             w6, w4, w3                      // cwidth = cend - cbegin
        cmp             w6, #0
        ble             99f
        cmp             w2, #0
        ble             99f
        cmp             w5, #0
        ble             99f

        dup             v0.4s, v0.s[0]                  // nu
        dup             v1.4s, v1.s[0]                  // bscale
        sxtw            x7, w1
        lsl             x7, x7, #2                      // stride = width * 4
        sxtw            x8, w3
        add             x8, x0, x8, lsl #2              // col_ptr = buffer + cbegin*4

        // ---- 8-strip loop: 32 columns (128 bytes) per outer iteration ----
        subs            w6, w6, #32
        blt             20f
10:
        mov             w9, w5                          // step = steps
11:
        mov             x10, x8
        ldp             q2,  q3,  [x10]
        ldp             q4,  q5,  [x10, #32]
        ldp             q6,  q7,  [x10, #64]
        ldp             q16, q17, [x10, #96]
        fmul            v2.4s,  v2.4s,  v1.4s
        fmul            v3.4s,  v3.4s,  v1.4s
        fmul            v4.4s,  v4.4s,  v1.4s
        fmul            v5.4s,  v5.4s,  v1.4s
        fmul            v6.4s,  v6.4s,  v1.4s
        fmul            v7.4s,  v7.4s,  v1.4s
        fmul            v16.4s, v16.4s, v1.4s
        fmul            v17.4s, v17.4s, v1.4s
        stp             q2,  q3,  [x10]
        stp             q4,  q5,  [x10, #32]
        stp             q6,  q7,  [x10, #64]
        stp             q16, q17, [x10, #96]

        subs            w11, w2, #1
        ble             13f
12:
        add             x10, x10, x7
        ldp             q18, q19, [x10]
        ldp             q20, q21, [x10, #32]
        ldp             q22, q23, [x10, #64]
        ldp             q24, q25, [x10, #96]
        fmul            v2.4s,  v2.4s,  v0.4s
        fmul            v3.4s,  v3.4s,  v0.4s
        fmul            v4.4s,  v4.4s,  v0.4s
        fmul            v5.4s,  v5.4s,  v0.4s
        fmul            v6.4s,  v6.4s,  v0.4s
        fmul            v7.4s,  v7.4s,  v0.4s
        fmul            v16.4s, v16.4s, v0.4s
        fmul            v17.4s, v17.4s, v0.4s
        fadd            v2.4s,  v2.4s,  v18.4s
        fadd            v3.4s,  v3.4s,  v19.4s
        fadd            v4.4s,  v4.4s,  v20.4s
        fadd            v5.4s,  v5.4s,  v21.4s
        fadd            v6.4s,  v6.4s,  v22.4s
        fadd            v7.4s,  v7.4s,  v23.4s
        fadd            v16.4s, v16.4s, v24.4s
        fadd            v17.4s, v17.4s, v25.4s
        stp             q2,  q3,  [x10]
        stp             q4,  q5,  [x10, #32]
        stp             q6,  q7,  [x10, #64]
        stp             q16, q17, [x10, #96]
        subs            w11, w11, #1
        bgt             12b
13:
        fmul            v2.4s,  v2.4s,  v1.4s
        fmul            v3.4s,  v3.4s,  v1.4s
        fmul            v4.4s,  v4.4s,  v1.4s
        fmul            v5.4s,  v5.4s,  v1.4s
        fmul            v6.4s,  v6.4s,  v1.4s
        fmul            v7.4s,  v7.4s,  v1.4s
        fmul            v16.4s, v16.4s, v1.4s
        fmul            v17.4s, v17.4s, v1.4s
        stp             q2,  q3,  [x10]
        stp             q4,  q5,  [x10, #32]
        stp             q6,  q7,  [x10, #64]
        stp             q16, q17, [x10, #96]

        subs            w11, w2, #1
        ble             15f
14:
        sub             x10, x10, x7
        ldp             q18, q19, [x10]
        ldp             q20, q21, [x10, #32]
        ldp             q22, q23, [x10, #64]
        ldp             q24, q25, [x10, #96]
        fmul            v2.4s,  v2.4s,  v0.4s
        fmul            v3.4s,  v3.4s,  v0.4s
        fmul            v4.4s,  v4.4s,  v0.4s
        fmul            v5.4s,  v5.4s,  v0.4s
        fmul            v6.4s,  v6.4s,  v0.4s
        fmul            v7.4s,  v7.4s,  v0.4s
        fmul            v16.4s, v16.4s, v0.4s
        fmul            v17.4s, v17.4s, v0.4s
        fadd            v2.4s,  v2.4s,  v18.4s
        fadd            v3.4s,  v3.4s,  v19.4s
        fadd            v4.4s,  v4.4s,  v20.4s
        fadd            v5.4s,  v5.4s,  v21.4s
        fadd            v6.4s,  v6.4s,  v22.4s
        fadd            v7.4s,  v7.4s,  v23.4s
        fadd            v16.4s, v16.4s, v24.4s
        fadd            v17.4s, v17.4s, v25.4s
        stp             q2,  q3,  [x10]
        stp             q4,  q5,  [x10, #32]
        stp             q6,  q7,  [x10, #64]
        stp             q16, q17, [x10, #96]
        subs            w11, w11, #1
        bgt             14b
15:
        subs            w9, w9, #1
        bgt             11b

        add             x8, x8, #128
        subs            w6, w6, #32
        bge             10b

        // ---- 4-strip loop: 16 columns (64 bytes) ----
20:
        adds            w6, w6, #16
        blt             30f
21:
        mov             w9, w5
22:
        mov             x10, x8
        ldp             q2, q3, [x10]
        ldp             q4, q5, [x10, #32]
        fmul            v2.4s, v2.4s, v1.4s
        fmul            v3.4s, v3.4s, v1.4s
        fmul            v4.4s, v4.4s, v1.4s
        fmul            v5.4s, v5.4s, v1.4s
        stp             q2, q3, [x10]
        stp             q4, q5, [x10, #32]

        subs            w11, w2, #1
        ble             24f
23:
        add             x10, x10, x7
        ldp             q18, q19, [x10]
        ldp             q20, q21, [x10, #32]
        fmul            v2.4s, v2.4s, v0.4s
        fmul            v3.4s, v3.4s, v0.4s
        fmul            v4.4s, v4.4s, v0.4s
        fmul            v5.4s, v5.4s, v0.4s
        fadd            v2.4s, v2.4s, v18.4s
        fadd            v3.4s, v3.4s, v19.4s
        fadd            v4.4s, v4.4s, v20.4s
        fadd            v5.4s, v5.4s, v21.4s
        stp             q2, q3, [x10]
        stp             q4, q5, [x10, #32]
        subs            w11, w11, #1
        bgt             23b
24:
        fmul            v2.4s, v2.4s, v1.4s
        fmul            v3.4s, v3.4s, v1.4s
        fmul            v4.4s, v4.4s, v1.4s
        fmul            v5.4s, v5.4s, v1.4s
        stp             q2, q3, [x10]
        stp             q4, q5, [x10, #32]

        subs            w11, w2, #1
        ble             26f
25:
        sub             x10, x10, x7
        ldp             q18, q19, [x10]
        ldp             q20, q21, [x10, #32]
        fmul            v2.4s, v2.4s, v0.4s
        fmul            v3.4s, v3.4s, v0.4s
        fmul            v4.4s, v4.4s, v0.4s
        fmul            v5.4s, v5.4s, v0.4s
        fadd            v2.4s, v2.4s, v18.4s
        fadd            v3.4s, v3.4s, v19.4s
        fadd            v4.4s, v4.4s, v20.4s
        fadd            v5.4s, v5.4s, v21.4s
        stp             q2, q3, [x10]
        stp             q4, q5, [x10, #32]
        subs            w11, w11, #1
        bgt             25b
26:
        subs            w9, w9, #1
        bgt             22b

        add             x8, x8, #64
        subs            w6, w6, #16
        bge             21b

        // ---- 1-strip loop: 4 columns (16 bytes) ----
30:
        adds            w6, w6, #12
        blt             40f
31:
        mov             w9, w5
32:
        mov             x10, x8
        ldr             q2, [x10]
        fmul            v2.4s, v2.4s, v1.4s
        str             q2, [x10]
        subs            w11, w2, #1
        ble             34f
33:
        add             x10, x10, x7
        ldr             q18, [x10]
        fmul            v2.4s, v2.4s, v0.4s
        fadd            v2.4s, v2.4s, v18.4s
        str             q2, [x10]
        subs            w11, w11, #1
        bgt             33b
34:
        fmul            v2.4s, v2.4s, v1.4s
        str             q2, [x10]
        subs            w11, w2, #1
        ble             36f
35:
        sub             x10, x10, x7
        ldr             q18, [x10]
        fmul            v2.4s, v2.4s, v0.4s
        fadd            v2.4s, v2.4s, v18.4s
        str             q2, [x10]
        subs            w11, w11, #1
        bgt             35b
36:
        subs            w9, w9, #1
        bgt             32b

        add             x8, x8, #16
        subs            w6, w6, #4
        bge             31b

        // ---- Scalar tail: 1..3 columns ----
40:
        adds            w6, w6, #4
        ble             99f
41:
        mov             w9, w5
42:
        mov             x10, x8
        ldr             s2, [x10]
        fmul            s2, s2, s1
        str             s2, [x10]
        subs            w11, w2, #1
        ble             44f
43:
        add             x10, x10, x7
        ldr             s18, [x10]
        fmul            s2, s2, s0
        fadd            s2, s2, s18
        str             s2, [x10]
        subs            w11, w11, #1
        bgt             43b
44:
        fmul            s2, s2, s1
        str             s2, [x10]
        subs            w11, w2, #1
        ble             46f
45:
        sub             x10, x10, x7
        ldr             s18, [x10]
        fmul            s2, s2, s0
        fadd            s2, s2, s18
        str             s2, [x10]
        subs            w11, w11, #1
        bgt             45b
46:
        subs            w9, w9, #1
        bgt             42b

        add             x8, x8, #4
        subs            w6, w6, #1
        bgt             41b
99:
        ret
endfunc

// ============================================================================
// void ff_horiz_slice_neon(float *buffer, int width, int height, int steps,
//                          float nu, float bscale, float *localbuf)
// x0=buffer, w1=width, w2=height, w3=steps, s0=nu, s1=bscale, x4=localbuf(unused)
// In-register 16-row (4x 4x4 transpose) interleaved horizontal IIR:
// 4 independent FP chains saturate Apple Silicon FP pipes with ZERO localbuf
// memory traffic and literal 0-ULP IEEE-754 parity with horiz_slice_c.
// ============================================================================
function ff_horiz_slice_neon, export=1
        cmp             w1, #0
        ble             99f
        cmp             w2, #0
        ble             99f
        cmp             w3, #0
        ble             99f

        stp             d8,  d9,  [sp, #-32]!
        stp             d10, d11, [sp, #16]

        dup             v0.4s, v0.s[0]                  // nu
        dup             v1.4s, v1.s[0]                  // bscale
        sxtw            x6, w1
        lsl             x6, x6, #2                      // s1 = stride = width * 4
        lsl             x7, x6, #1                      // s2 = 2 * stride
        add             x8, x6, x7                      // s3 = 3 * stride

        // If width < 4, jump directly to scalar row loop
        cmp             w1, #4
        blt             60f

        // ---- 16-row outer loop (4 independent 4-float IIR chains) ----
        subs            w2, w2, #16
        blt             30f
10:
        mov             w5, w3                          // step = steps
11:
        // Setup 4 group pointers for rows 0..3, 4..7, 8..11, 12..15
        mov             x9,  x0
        add             x10, x9,  x6, lsl #2            // +4*stride
        add             x11, x10, x6, lsl #2            // +8*stride
        add             x12, x11, x6, lsl #2            // +12*stride

        // --- Forward pass: first 4 columns (x = 0..3) ---
        LOAD_4ROWS      x9,  x6, x7, x8, 16, 17, 18, 19
        LOAD_4ROWS      x10, x6, x7, x8, 20, 21, 22, 23
        LOAD_4ROWS      x11, x6, x7, x8, 24, 25, 26, 27
        LOAD_4ROWS      x12, x6, x7, x8, 28, 29, 30, 31
        TRANSPOSE_4X4S  v16, v17, v18, v19, v6, v7, v8, v9
        TRANSPOSE_4X4S  v20, v21, v22, v23, v6, v7, v8, v9
        TRANSPOSE_4X4S  v24, v25, v26, v27, v6, v7, v8, v9
        TRANSPOSE_4X4S  v28, v29, v30, v31, v6, v7, v8, v9

        // col 0: *= bscale
        fmul            v2.4s, v16.4s, v1.4s
        fmul            v3.4s, v20.4s, v1.4s
        fmul            v4.4s, v24.4s, v1.4s
        fmul            v5.4s, v28.4s, v1.4s
        mov             v16.16b, v2.16b
        mov             v20.16b, v3.16b
        mov             v24.16b, v4.16b
        mov             v28.16b, v5.16b
        // col 1..3: state = state * nu + col
        fmul            v2.4s, v2.4s, v0.4s
        fmul            v3.4s, v3.4s, v0.4s
        fmul            v4.4s, v4.4s, v0.4s
        fmul            v5.4s, v5.4s, v0.4s
        fadd            v2.4s, v2.4s, v17.4s
        fadd            v3.4s, v3.4s, v21.4s
        fadd            v4.4s, v4.4s, v25.4s
        fadd            v5.4s, v5.4s, v29.4s
        mov             v17.16b, v2.16b
        mov             v21.16b, v3.16b
        mov             v25.16b, v4.16b
        mov             v29.16b, v5.16b

        fmul            v2.4s, v2.4s, v0.4s
        fmul            v3.4s, v3.4s, v0.4s
        fmul            v4.4s, v4.4s, v0.4s
        fmul            v5.4s, v5.4s, v0.4s
        fadd            v2.4s, v2.4s, v18.4s
        fadd            v3.4s, v3.4s, v22.4s
        fadd            v4.4s, v4.4s, v26.4s
        fadd            v5.4s, v5.4s, v30.4s
        mov             v18.16b, v2.16b
        mov             v22.16b, v3.16b
        mov             v26.16b, v4.16b
        mov             v30.16b, v5.16b

        fmul            v2.4s, v2.4s, v0.4s
        fmul            v3.4s, v3.4s, v0.4s
        fmul            v4.4s, v4.4s, v0.4s
        fmul            v5.4s, v5.4s, v0.4s
        fadd            v2.4s, v2.4s, v19.4s
        fadd            v3.4s, v3.4s, v23.4s
        fadd            v4.4s, v4.4s, v27.4s
        fadd            v5.4s, v5.4s, v31.4s
        mov             v19.16b, v2.16b
        mov             v23.16b, v3.16b
        mov             v27.16b, v4.16b
        mov             v31.16b, v5.16b

        TRANSPOSE_4X4S  v16, v17, v18, v19, v6, v7, v8, v9
        TRANSPOSE_4X4S  v20, v21, v22, v23, v6, v7, v8, v9
        TRANSPOSE_4X4S  v24, v25, v26, v27, v6, v7, v8, v9
        TRANSPOSE_4X4S  v28, v29, v30, v31, v6, v7, v8, v9
        STORE_4ROWS     x9,  x6, x7, x8, 16, 17, 18, 19
        STORE_4ROWS     x10, x6, x7, x8, 20, 21, 22, 23
        STORE_4ROWS     x11, x6, x7, x8, 24, 25, 26, 27
        STORE_4ROWS     x12, x6, x7, x8, 28, 29, 30, 31

        add             x9,  x9,  #16
        add             x10, x10, #16
        add             x11, x11, #16
        add             x12, x12, #16
        sub             w13, w1, #4                     // rem = width - 4

        // --- Forward pass: remaining 4-column blocks ---
        subs            w13, w13, #4
        blt             13f
12:
        LOAD_4ROWS      x9,  x6, x7, x8, 16, 17, 18, 19
        LOAD_4ROWS      x10, x6, x7, x8, 20, 21, 22, 23
        LOAD_4ROWS      x11, x6, x7, x8, 24, 25, 26, 27
        LOAD_4ROWS      x12, x6, x7, x8, 28, 29, 30, 31
        TRANSPOSE_4X4S  v16, v17, v18, v19, v6, v7, v8, v9
        TRANSPOSE_4X4S  v20, v21, v22, v23, v6, v7, v8, v9
        TRANSPOSE_4X4S  v24, v25, v26, v27, v6, v7, v8, v9
        TRANSPOSE_4X4S  v28, v29, v30, v31, v6, v7, v8, v9

        fmul            v2.4s, v2.4s, v0.4s
        fmul            v3.4s, v3.4s, v0.4s
        fmul            v4.4s, v4.4s, v0.4s
        fmul            v5.4s, v5.4s, v0.4s
        fadd            v2.4s, v2.4s, v16.4s
        fadd            v3.4s, v3.4s, v20.4s
        fadd            v4.4s, v4.4s, v24.4s
        fadd            v5.4s, v5.4s, v28.4s
        mov             v16.16b, v2.16b
        mov             v20.16b, v3.16b
        mov             v24.16b, v4.16b
        mov             v28.16b, v5.16b

        fmul            v2.4s, v2.4s, v0.4s
        fmul            v3.4s, v3.4s, v0.4s
        fmul            v4.4s, v4.4s, v0.4s
        fmul            v5.4s, v5.4s, v0.4s
        fadd            v2.4s, v2.4s, v17.4s
        fadd            v3.4s, v3.4s, v21.4s
        fadd            v4.4s, v4.4s, v25.4s
        fadd            v5.4s, v5.4s, v29.4s
        mov             v17.16b, v2.16b
        mov             v21.16b, v3.16b
        mov             v25.16b, v4.16b
        mov             v29.16b, v5.16b

        fmul            v2.4s, v2.4s, v0.4s
        fmul            v3.4s, v3.4s, v0.4s
        fmul            v4.4s, v4.4s, v0.4s
        fmul            v5.4s, v5.4s, v0.4s
        fadd            v2.4s, v2.4s, v18.4s
        fadd            v3.4s, v3.4s, v22.4s
        fadd            v4.4s, v4.4s, v26.4s
        fadd            v5.4s, v5.4s, v30.4s
        mov             v18.16b, v2.16b
        mov             v22.16b, v3.16b
        mov             v26.16b, v4.16b
        mov             v30.16b, v5.16b

        fmul            v2.4s, v2.4s, v0.4s
        fmul            v3.4s, v3.4s, v0.4s
        fmul            v4.4s, v4.4s, v0.4s
        fmul            v5.4s, v5.4s, v0.4s
        fadd            v2.4s, v2.4s, v19.4s
        fadd            v3.4s, v3.4s, v23.4s
        fadd            v4.4s, v4.4s, v27.4s
        fadd            v5.4s, v5.4s, v31.4s
        mov             v19.16b, v2.16b
        mov             v23.16b, v3.16b
        mov             v27.16b, v4.16b
        mov             v31.16b, v5.16b

        TRANSPOSE_4X4S  v16, v17, v18, v19, v6, v7, v8, v9
        TRANSPOSE_4X4S  v20, v21, v22, v23, v6, v7, v8, v9
        TRANSPOSE_4X4S  v24, v25, v26, v27, v6, v7, v8, v9
        TRANSPOSE_4X4S  v28, v29, v30, v31, v6, v7, v8, v9
        STORE_4ROWS     x9,  x6, x7, x8, 16, 17, 18, 19
        STORE_4ROWS     x10, x6, x7, x8, 20, 21, 22, 23
        STORE_4ROWS     x11, x6, x7, x8, 24, 25, 26, 27
        STORE_4ROWS     x12, x6, x7, x8, 28, 29, 30, 31

        add             x9,  x9,  #16
        add             x10, x10, #16
        add             x11, x11, #16
        add             x12, x12, #16
        subs            w13, w13, #4
        bge             12b

13:
        // --- Forward pass: 1..3 remainder columns ---
        adds            w13, w13, #4
        ble             15f
14:
        LOAD_4SCALARS   x9,  x6, x7, x8, v16
        LOAD_4SCALARS   x10, x6, x7, x8, v20
        LOAD_4SCALARS   x11, x6, x7, x8, v24
        LOAD_4SCALARS   x12, x6, x7, x8, v28
        fmul            v2.4s, v2.4s, v0.4s
        fmul            v3.4s, v3.4s, v0.4s
        fmul            v4.4s, v4.4s, v0.4s
        fmul            v5.4s, v5.4s, v0.4s
        fadd            v2.4s, v2.4s, v16.4s
        fadd            v3.4s, v3.4s, v20.4s
        fadd            v4.4s, v4.4s, v24.4s
        fadd            v5.4s, v5.4s, v28.4s
        STORE_4SCALARS  x9,  x6, x7, x8, v2
        STORE_4SCALARS  x10, x6, x7, x8, v3
        STORE_4SCALARS  x11, x6, x7, x8, v4
        STORE_4SCALARS  x12, x6, x7, x8, v5
        add             x9,  x9,  #4
        add             x10, x10, #4
        add             x11, x11, #4
        add             x12, x12, #4
        subs            w13, w13, #1
        bgt             14b

15:
        // --- Right boundary: ptr[width - 1] *= bscale ---
        sub             x9,  x9,  #4
        sub             x10, x10, #4
        sub             x11, x11, #4
        sub             x12, x12, #4
        fmul            v2.4s, v2.4s, v1.4s
        fmul            v3.4s, v3.4s, v1.4s
        fmul            v4.4s, v4.4s, v1.4s
        fmul            v5.4s, v5.4s, v1.4s
        STORE_4SCALARS  x9,  x6, x7, x8, v2
        STORE_4SCALARS  x10, x6, x7, x8, v3
        STORE_4SCALARS  x11, x6, x7, x8, v4
        STORE_4SCALARS  x12, x6, x7, x8, v5

        // --- Backward pass: width - 1 columns remaining (from x = width-2 down to 0) ---
        sub             w13, w1, #1
        subs            w13, w13, #4
        blt             17f
16:
        sub             x9,  x9,  #16
        sub             x10, x10, #16
        sub             x11, x11, #16
        sub             x12, x12, #16
        LOAD_4ROWS      x9,  x6, x7, x8, 16, 17, 18, 19
        LOAD_4ROWS      x10, x6, x7, x8, 20, 21, 22, 23
        LOAD_4ROWS      x11, x6, x7, x8, 24, 25, 26, 27
        LOAD_4ROWS      x12, x6, x7, x8, 28, 29, 30, 31
        TRANSPOSE_4X4S  v16, v17, v18, v19, v6, v7, v8, v9
        TRANSPOSE_4X4S  v20, v21, v22, v23, v6, v7, v8, v9
        TRANSPOSE_4X4S  v24, v25, v26, v27, v6, v7, v8, v9
        TRANSPOSE_4X4S  v28, v29, v30, v31, v6, v7, v8, v9

        // Reverse column order: col 3 -> col 2 -> col 1 -> col 0
        fmul            v2.4s, v2.4s, v0.4s
        fmul            v3.4s, v3.4s, v0.4s
        fmul            v4.4s, v4.4s, v0.4s
        fmul            v5.4s, v5.4s, v0.4s
        fadd            v2.4s, v2.4s, v19.4s
        fadd            v3.4s, v3.4s, v23.4s
        fadd            v4.4s, v4.4s, v27.4s
        fadd            v5.4s, v5.4s, v31.4s
        mov             v19.16b, v2.16b
        mov             v23.16b, v3.16b
        mov             v27.16b, v4.16b
        mov             v31.16b, v5.16b

        fmul            v2.4s, v2.4s, v0.4s
        fmul            v3.4s, v3.4s, v0.4s
        fmul            v4.4s, v4.4s, v0.4s
        fmul            v5.4s, v5.4s, v0.4s
        fadd            v2.4s, v2.4s, v18.4s
        fadd            v3.4s, v3.4s, v22.4s
        fadd            v4.4s, v4.4s, v26.4s
        fadd            v5.4s, v5.4s, v30.4s
        mov             v18.16b, v2.16b
        mov             v22.16b, v3.16b
        mov             v26.16b, v4.16b
        mov             v30.16b, v5.16b

        fmul            v2.4s, v2.4s, v0.4s
        fmul            v3.4s, v3.4s, v0.4s
        fmul            v4.4s, v4.4s, v0.4s
        fmul            v5.4s, v5.4s, v0.4s
        fadd            v2.4s, v2.4s, v17.4s
        fadd            v3.4s, v3.4s, v21.4s
        fadd            v4.4s, v4.4s, v25.4s
        fadd            v5.4s, v5.4s, v29.4s
        mov             v17.16b, v2.16b
        mov             v21.16b, v3.16b
        mov             v25.16b, v4.16b
        mov             v29.16b, v5.16b

        fmul            v2.4s, v2.4s, v0.4s
        fmul            v3.4s, v3.4s, v0.4s
        fmul            v4.4s, v4.4s, v0.4s
        fmul            v5.4s, v5.4s, v0.4s
        fadd            v2.4s, v2.4s, v16.4s
        fadd            v3.4s, v3.4s, v20.4s
        fadd            v4.4s, v4.4s, v24.4s
        fadd            v5.4s, v5.4s, v28.4s
        mov             v16.16b, v2.16b
        mov             v20.16b, v3.16b
        mov             v24.16b, v4.16b
        mov             v28.16b, v5.16b

        TRANSPOSE_4X4S  v16, v17, v18, v19, v6, v7, v8, v9
        TRANSPOSE_4X4S  v20, v21, v22, v23, v6, v7, v8, v9
        TRANSPOSE_4X4S  v24, v25, v26, v27, v6, v7, v8, v9
        TRANSPOSE_4X4S  v28, v29, v30, v31, v6, v7, v8, v9
        STORE_4ROWS     x9,  x6, x7, x8, 16, 17, 18, 19
        STORE_4ROWS     x10, x6, x7, x8, 20, 21, 22, 23
        STORE_4ROWS     x11, x6, x7, x8, 24, 25, 26, 27
        STORE_4ROWS     x12, x6, x7, x8, 28, 29, 30, 31
        subs            w13, w13, #4
        bge             16b

17:
        adds            w13, w13, #4
        ble             19f
18:
        sub             x9,  x9,  #4
        sub             x10, x10, #4
        sub             x11, x11, #4
        sub             x12, x12, #4
        LOAD_4SCALARS   x9,  x6, x7, x8, v16
        LOAD_4SCALARS   x10, x6, x7, x8, v20
        LOAD_4SCALARS   x11, x6, x7, x8, v24
        LOAD_4SCALARS   x12, x6, x7, x8, v28
        fmul            v2.4s, v2.4s, v0.4s
        fmul            v3.4s, v3.4s, v0.4s
        fmul            v4.4s, v4.4s, v0.4s
        fmul            v5.4s, v5.4s, v0.4s
        fadd            v2.4s, v2.4s, v16.4s
        fadd            v3.4s, v3.4s, v20.4s
        fadd            v4.4s, v4.4s, v24.4s
        fadd            v5.4s, v5.4s, v28.4s
        STORE_4SCALARS  x9,  x6, x7, x8, v2
        STORE_4SCALARS  x10, x6, x7, x8, v3
        STORE_4SCALARS  x11, x6, x7, x8, v4
        STORE_4SCALARS  x12, x6, x7, x8, v5
        subs            w13, w13, #1
        bgt             18b

19:
        subs            w5, w5, #1
        bgt             11b

        add             x0, x0, x6, lsl #4              // buffer += 16 * stride
        subs            w2, w2, #16
        bge             10b

        // ---- 4-row remainder loop ----
30:
        adds            w2, w2, #12
        blt             55f
31:
        mov             w5, w3
32:
        mov             x9, x0
        LOAD_4ROWS      x9, x6, x7, x8, 16, 17, 18, 19
        TRANSPOSE_4X4S  v16, v17, v18, v19, v6, v7, v8, v9
        fmul            v2.4s, v16.4s, v1.4s
        mov             v16.16b, v2.16b
        fmul            v2.4s, v2.4s, v0.4s
        fadd            v2.4s, v2.4s, v17.4s
        mov             v17.16b, v2.16b
        fmul            v2.4s, v2.4s, v0.4s
        fadd            v2.4s, v2.4s, v18.4s
        mov             v18.16b, v2.16b
        fmul            v2.4s, v2.4s, v0.4s
        fadd            v2.4s, v2.4s, v19.4s
        mov             v19.16b, v2.16b
        TRANSPOSE_4X4S  v16, v17, v18, v19, v6, v7, v8, v9
        STORE_4ROWS     x9, x6, x7, x8, 16, 17, 18, 19
        add             x9, x9, #16
        sub             w13, w1, #4

        subs            w13, w13, #4
        blt             34f
33:
        LOAD_4ROWS      x9, x6, x7, x8, 16, 17, 18, 19
        TRANSPOSE_4X4S  v16, v17, v18, v19, v6, v7, v8, v9
        fmul            v2.4s, v2.4s, v0.4s
        fadd            v2.4s, v2.4s, v16.4s
        mov             v16.16b, v2.16b
        fmul            v2.4s, v2.4s, v0.4s
        fadd            v2.4s, v2.4s, v17.4s
        mov             v17.16b, v2.16b
        fmul            v2.4s, v2.4s, v0.4s
        fadd            v2.4s, v2.4s, v18.4s
        mov             v18.16b, v2.16b
        fmul            v2.4s, v2.4s, v0.4s
        fadd            v2.4s, v2.4s, v19.4s
        mov             v19.16b, v2.16b
        TRANSPOSE_4X4S  v16, v17, v18, v19, v6, v7, v8, v9
        STORE_4ROWS     x9, x6, x7, x8, 16, 17, 18, 19
        add             x9, x9, #16
        subs            w13, w13, #4
        bge             33b

34:
        adds            w13, w13, #4
        ble             36f
35:
        LOAD_4SCALARS   x9, x6, x7, x8, v16
        fmul            v2.4s, v2.4s, v0.4s
        fadd            v2.4s, v2.4s, v16.4s
        STORE_4SCALARS  x9, x6, x7, x8, v2
        add             x9, x9, #4
        subs            w13, w13, #1
        bgt             35b

36:
        sub             x9, x9, #4
        fmul            v2.4s, v2.4s, v1.4s
        STORE_4SCALARS  x9, x6, x7, x8, v2

        sub             w13, w1, #1
        subs            w13, w13, #4
        blt             38f
37:
        sub             x9, x9, #16
        LOAD_4ROWS      x9, x6, x7, x8, 16, 17, 18, 19
        TRANSPOSE_4X4S  v16, v17, v18, v19, v6, v7, v8, v9
        fmul            v2.4s, v2.4s, v0.4s
        fadd            v2.4s, v2.4s, v19.4s
        mov             v19.16b, v2.16b
        fmul            v2.4s, v2.4s, v0.4s
        fadd            v2.4s, v2.4s, v18.4s
        mov             v18.16b, v2.16b
        fmul            v2.4s, v2.4s, v0.4s
        fadd            v2.4s, v2.4s, v17.4s
        mov             v17.16b, v2.16b
        fmul            v2.4s, v2.4s, v0.4s
        fadd            v2.4s, v2.4s, v16.4s
        mov             v16.16b, v2.16b
        TRANSPOSE_4X4S  v16, v17, v18, v19, v6, v7, v8, v9
        STORE_4ROWS     x9, x6, x7, x8, 16, 17, 18, 19
        subs            w13, w13, #4
        bge             37b

38:
        adds            w13, w13, #4
        ble             39f
380:
        sub             x9, x9, #4
        LOAD_4SCALARS   x9, x6, x7, x8, v16
        fmul            v2.4s, v2.4s, v0.4s
        fadd            v2.4s, v2.4s, v16.4s
        STORE_4SCALARS  x9, x6, x7, x8, v2
        subs            w13, w13, #1
        bgt             380b

39:
        subs            w5, w5, #1
        bgt             32b

        add             x0, x0, x6, lsl #2
        subs            w2, w2, #4
        bge             31b

55:
        adds            w2, w2, #4
        ble             90f

        // ---- 1-row scalar tail (handles height % 4 and width < 4) ----
60:
        mov             w5, w3
61:
        mov             x9, x0
        ldr             s2, [x9]
        fmul            s2, s2, s1
        str             s2, [x9]
        subs            w13, w1, #1
        ble             63f
62:
        add             x9, x9, #4
        ldr             s16, [x9]
        fmul            s2, s2, s0
        fadd            s2, s2, s16
        str             s2, [x9]
        subs            w13, w13, #1
        bgt             62b
63:
        fmul            s2, s2, s1
        str             s2, [x9]
        subs            w13, w1, #1
        ble             65f
64:
        sub             x9, x9, #4
        ldr             s16, [x9]
        fmul            s2, s2, s0
        fadd            s2, s2, s16
        str             s2, [x9]
        subs            w13, w13, #1
        bgt             64b
65:
        subs            w5, w5, #1
        bgt             61b

        add             x0, x0, x6
        subs            w2, w2, #1
        bgt             60b

90:
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #32
99:
        ret
endfunc
