/*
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

function ff_ps_add_squares_neon, export=1
1:      ld1             {v0.4s,v1.4s}, [x1], #32
        fmul            v0.4s, v0.4s, v0.4s
        fmul            v1.4s, v1.4s, v1.4s
        faddp           v2.4s, v0.4s, v1.4s
        ld1             {v3.4s}, [x0]
        fadd            v3.4s, v3.4s, v2.4s
        st1             {v3.4s}, [x0], #16
        subs            w2, w2, #4
        b.gt            1b
        ret
endfunc

function ff_ps_mul_pair_single_neon, export=1
1:      ld1             {v0.4s,v1.4s}, [x1], #32
        ld1             {v2.4s},       [x2], #16
        zip1            v3.4s, v2.4s, v2.4s
        zip2            v4.4s, v2.4s, v2.4s
        fmul            v0.4s, v0.4s, v3.4s
        fmul            v1.4s, v1.4s, v4.4s
        st1             {v0.4s,v1.4s}, [x0], #32
        subs            w3, w3, #4
        b.gt            1b
        ret
endfunc

function ff_ps_stereo_interpolate_neon, export=1
        ld1             {v0.4s}, [x2]                   // h0, h1, h2, h3
        ld1             {v1.4s}, [x3]                   // hs0, hs1, hs2, hs3
        fadd            v2.4s, v0.4s, v1.4s             // h + 1*hs
        fadd            v3.4s, v2.4s, v1.4s             // h + 2*hs
        fadd            v16.4s, v3.4s, v1.4s            // h + 3*hs
        fadd            v17.4s, v16.4s, v1.4s           // h + 4*hs
        fadd            v18.4s, v1.4s, v1.4s            // 2*hs
        fadd            v18.4s, v18.4s, v18.4s          // 4*hs

        // Pack 2-sample vectors: [h0_1, h0_1, h0_2, h0_2], [h0_3, h0_3, h0_4, h0_4], etc.
        // Simpler: build [h0_1, h0_1, h0_2, h0_2] via dup+trn
        trn1            v4.4s, v2.4s, v3.4s             // h0_1, h0_2, h2_1, h2_2
        trn2            v5.4s, v2.4s, v3.4s             // h1_1, h1_2, h3_1, h3_2
        zip1            v6.4s, v4.4s, v4.4s             // h0_1, h0_1, h0_2, h0_2
        zip2            v7.4s, v4.4s, v4.4s             // h2_1, h2_1, h2_2, h2_2
        zip1            v19.4s, v5.4s, v5.4s            // h1_1, h1_1, h1_2, h1_2
        zip2            v20.4s, v5.4s, v5.4s            // h3_1, h3_1, h3_2, h3_2

        trn1            v4.4s, v16.4s, v17.4s           // h0_3, h0_4, h2_3, h2_4
        trn2            v5.4s, v16.4s, v17.4s           // h1_3, h1_4, h3_3, h3_4
        zip1            v21.4s, v4.4s, v4.4s            // h0_3, h0_3, h0_4, h0_4
        zip2            v22.4s, v4.4s, v4.4s            // h2_3, h2_3, h2_4, h2_4
        zip1            v23.4s, v5.4s, v5.4s            // h1_3, h1_3, h1_4, h1_4
        zip2            v24.4s, v5.4s, v5.4s            // h3_3, h3_3, h3_4, h3_4

        dup             v25.4s, v18.s[0]                // 4*hs0
        dup             v26.4s, v18.s[1]                // 4*hs1
        dup             v27.4s, v18.s[2]                // 4*hs2
        dup             v28.4s, v18.s[3]                // 4*hs3

        subs            w4, w4, #4
        b.lt            2f
1:
        ldp             q2, q3, [x0]                    // l[n..n+3]
        ldp             q4, q5, [x1]                    // r[n..n+3]
        fmul            v29.4s, v2.4s, v6.4s
        fmul            v30.4s, v3.4s, v21.4s
        fmul            v16.4s, v2.4s, v19.4s
        fmul            v17.4s, v3.4s, v23.4s
        fmla            v29.4s, v4.4s, v7.4s
        fmla            v30.4s, v5.4s, v22.4s
        fmla            v16.4s, v4.4s, v20.4s
        fmla            v17.4s, v5.4s, v24.4s
        stp             q29, q30, [x0], #32
        stp             q16, q17, [x1], #32
        fadd            v6.4s,  v6.4s,  v25.4s
        fadd            v21.4s, v21.4s, v25.4s
        fadd            v7.4s,  v7.4s,  v27.4s
        fadd            v22.4s, v22.4s, v27.4s
        fadd            v19.4s, v19.4s, v26.4s
        fadd            v23.4s, v23.4s, v26.4s
        fadd            v20.4s, v20.4s, v28.4s
        fadd            v24.4s, v24.4s, v28.4s
        subs            w4, w4, #4
        b.ge            1b
2:
        adds            w4, w4, #4
        b.le            4f
        // Recover single-step h0..h3 from v6[0], v19[0], v7[0], v20[0] (already at next step!)
        ins             v0.s[0], v6.s[0]
        ins             v0.s[1], v19.s[0]
        ins             v0.s[2], v7.s[0]
        ins             v0.s[3], v20.s[0]
        zip1            v4.4s, v0.4s, v0.4s             // h0, h0, h1, h1
        zip2            v5.4s, v0.4s, v0.4s             // h2, h2, h3, h3
        zip1            v6.4s, v1.4s, v1.4s
        zip2            v7.4s, v1.4s, v1.4s
3:
        ld1             {v2.2s}, [x0]
        ld1             {v3.2s}, [x1]
        mov             v2.d[1], v2.d[0]
        mov             v3.d[1], v3.d[0]
        fmul            v2.4s, v2.4s, v4.4s
        fmla            v2.4s, v3.4s, v5.4s
        fadd            v4.4s, v4.4s, v6.4s
        fadd            v5.4s, v5.4s, v7.4s
        st1             {v2.d}[0], [x0], #8
        st1             {v2.d}[1], [x1], #8
        subs            w4, w4, #1
        b.gt            3b
4:
        ret
endfunc

function ff_ps_stereo_interpolate_ipdopd_neon, export=1
        ld1             {v0.4s,v1.4s}, [x2]
        ld1             {v6.4s,v7.4s}, [x3]
        fneg            v2.4s, v1.4s
        fneg            v3.4s, v7.4s
        zip1            v16.4s, v0.4s, v0.4s
        zip2            v17.4s, v0.4s, v0.4s
        zip1            v18.4s, v2.4s, v1.4s
        zip2            v19.4s, v2.4s, v1.4s
        zip1            v20.4s, v6.4s, v6.4s
        zip2            v21.4s, v6.4s, v6.4s
        zip1            v22.4s, v3.4s, v7.4s
        zip2            v23.4s, v3.4s, v7.4s
1:      ld1             {v2.2s}, [x0]
        ld1             {v3.2s}, [x1]
        fadd            v16.4s, v16.4s, v20.4s
        fadd            v17.4s, v17.4s, v21.4s
        mov             v2.d[1], v2.d[0]
        mov             v3.d[1], v3.d[0]
        fmul            v4.4s, v2.4s, v16.4s
        fmla            v4.4s, v3.4s, v17.4s
        fadd            v18.4s, v18.4s, v22.4s
        fadd            v19.4s, v19.4s, v23.4s
        ext             v2.16b, v2.16b, v2.16b, #4
        ext             v3.16b, v3.16b, v3.16b, #4
        fmla            v4.4s, v2.4s, v18.4s
        fmla            v4.4s, v3.4s, v19.4s
        st1             {v4.d}[0], [x0], #8
        st1             {v4.d}[1], [x1], #8
        subs            w4, w4, #1
        b.gt            1b
        ret
endfunc

function ff_ps_hybrid_analysis_neon, export=1
        lsl             x3, x3, #3
        ld2             {v0.4s,v1.4s}, [x1], #32
        ld2             {v2.2s,v3.2s}, [x1], #16
        ld1             {v24.2s},      [x1], #8
        ld2             {v4.2s,v5.2s}, [x1], #16
        ld2             {v6.4s,v7.4s}, [x1]
        rev64           v6.4s, v6.4s
        rev64           v7.4s, v7.4s
        ext             v6.16b, v6.16b, v6.16b, #8
        ext             v7.16b, v7.16b, v7.16b, #8
        rev64           v4.2s, v4.2s
        rev64           v5.2s, v5.2s
        mov             v2.d[1], v3.d[0]
        mov             v4.d[1], v5.d[0]
        mov             v5.d[1], v2.d[0]
        mov             v3.d[1], v4.d[0]
        fadd            v16.4s, v0.4s, v6.4s
        fadd            v17.4s, v1.4s, v7.4s
        fsub            v18.4s, v1.4s, v7.4s
        fsub            v19.4s, v0.4s, v6.4s
        fadd            v22.4s, v2.4s, v4.4s
        fsub            v23.4s, v5.4s, v3.4s
        trn1            v20.2d, v22.2d, v23.2d      // {re4+re8, re5+re7, im8-im4, im7-im5}
        trn2            v21.2d, v22.2d, v23.2d      // {im4+im8, im5+im7, re4-re8, re5-re7}
1:      ld2             {v2.4s,v3.4s}, [x2], #32
        ld2             {v4.2s,v5.2s}, [x2], #16
        ld1             {v6.2s},       [x2], #8
        add             x2, x2, #8
        mov             v4.d[1], v5.d[0]
        mov             v6.s[1], v6.s[0]
        fmul            v6.2s, v6.2s, v24.2s
        fmul            v0.4s, v2.4s, v16.4s
        fmul            v1.4s, v2.4s, v17.4s
        fmls            v0.4s, v3.4s, v18.4s
        fmla            v1.4s, v3.4s, v19.4s
        fmla            v0.4s, v4.4s, v20.4s
        fmla            v1.4s, v4.4s, v21.4s
        faddp           v0.4s, v0.4s, v1.4s
        faddp           v0.4s, v0.4s, v0.4s
        fadd            v0.2s, v0.2s, v6.2s
        st1             {v0.2s}, [x0], x3
        subs            w4, w4, #1
        b.gt            1b
        ret
endfunc

/*
 * void ff_ps_hybrid_analysis_ileave_neon(float (*restrict out)[32][2],
 *                                        float L[2][38][64], int i, int len)
 */
function ff_ps_hybrid_analysis_ileave_neon, export=1
        sxtw            x2, w2
        add             x1, x1, x2, lsl #2              // &L[0][0][i]
        add             x0, x0, x2, lsl #8              // &out[i][0][0]
        mov             w4, #64
        sub             w4, w4, w2                      // cnt = 64 - i
        cmp             w4, #0
        b.le            .Lileave_done
        mov             x15, #(38 * 64 * 4)             // plane stride = 9728

        tbz             w4, #0, .Lileave_chk2
        // 1 channel
        mov             x5, x1                          // in0
        add             x6, x1, x15                     // in1
        mov             x7, x0                          // out0
        mov             w8, w3
.Lileave_1:
        ldr             s0, [x5]
        ldr             s1, [x6]
        ldr             s2, [x5, #256]
        ldr             s3, [x6, #256]
        add             x5, x5, #512
        add             x6, x6, #512
        stp             s0, s1, [x7]
        stp             s2, s3, [x7, #8]
        add             x7, x7, #16
        subs            w8, w8, #2
        b.gt            .Lileave_1
        add             x1, x1, #4
        add             x0, x0, #256
        sub             w4, w4, #1

.Lileave_chk2:
        tbz             w4, #1, .Lileave_chk4
        // 2 channels
        mov             x5, x1
        add             x6, x1, x15
        mov             x7, x0
        add             x9, x0, #256
        mov             w8, w3
.Lileave_2:
        ldr             d0, [x5]
        ldr             d1, [x6]
        ldr             d2, [x5, #256]
        ldr             d3, [x6, #256]
        add             x5, x5, #512
        add             x6, x6, #512
        zip1            v4.4s, v0.4s, v1.4s
        zip1            v5.4s, v2.4s, v3.4s
        trn1            v0.2d, v4.2d, v5.2d
        trn2            v1.2d, v4.2d, v5.2d
        str             q0, [x7], #16
        str             q1, [x9], #16
        subs            w8, w8, #2
        b.gt            .Lileave_2
        add             x1, x1, #8
        add             x0, x0, #512
        sub             w4, w4, #2

.Lileave_chk4:
        cmp             w4, #4
        b.lt            .Lileave_done
.Lileave_4_outer:
        mov             x5, x1
        add             x6, x1, x15
        mov             x7,  x0
        add             x9,  x0, #256
        add             x10, x0, #512
        add             x11, x0, #768
        mov             w8, w3
.Lileave_4_inner:
        ldr             q0,  [x5]
        ldr             q1,  [x6]
        ldr             q2,  [x5, #256]
        ldr             q3,  [x6, #256]
        ldr             q16, [x5, #512]
        ldr             q17, [x6, #512]
        ldr             q18, [x5, #768]
        ldr             q19, [x6, #768]
        add             x5, x5, #1024
        add             x6, x6, #1024
        zip1            v4.4s,  v0.4s,  v1.4s
        zip2            v5.4s,  v0.4s,  v1.4s
        zip1            v6.4s,  v2.4s,  v3.4s
        zip2            v7.4s,  v2.4s,  v3.4s
        zip1            v20.4s, v16.4s, v17.4s
        zip2            v21.4s, v16.4s, v17.4s
        zip1            v22.4s, v18.4s, v19.4s
        zip2            v23.4s, v18.4s, v19.4s
        trn1            v0.2d,  v4.2d,  v6.2d
        trn2            v1.2d,  v4.2d,  v6.2d
        trn1            v2.2d,  v5.2d,  v7.2d
        trn2            v3.2d,  v5.2d,  v7.2d
        trn1            v16.2d, v20.2d, v22.2d
        trn2            v17.2d, v20.2d, v22.2d
        trn1            v18.2d, v21.2d, v23.2d
        trn2            v19.2d, v21.2d, v23.2d
        stp             q0, q16, [x7],  #32
        stp             q1, q17, [x9],  #32
        stp             q2, q18, [x10], #32
        stp             q3, q19, [x11], #32
        subs            w8, w8, #4
        b.gt            .Lileave_4_inner
        add             x1, x1, #16
        add             x0, x0, #1024
        subs            w4, w4, #4
        b.gt            .Lileave_4_outer
.Lileave_done:
        ret
endfunc

/*
 * void ff_ps_hybrid_synthesis_deint_neon(float out[2][38][64],
 *                                        float (*restrict in)[32][2], int i, int len)
 */
function ff_ps_hybrid_synthesis_deint_neon, export=1
        sxtw            x2, w2
        add             x0, x0, x2, lsl #2              // &out[0][0][i]
        add             x1, x1, x2, lsl #8              // &in[i][0][0]
        mov             w4, #64
        sub             w4, w4, w2                      // cnt = 64 - i
        cmp             w4, #0
        b.le            .Ldeint_done
        mov             x15, #(38 * 64 * 4)             // plane stride = 9728

        tbz             w4, #0, .Ldeint_chk2
        // 1 channel
        mov             x5, x0
        add             x6, x0, x15
        mov             x7, x1
        mov             w8, w3
.Ldeint_1:
        ldp             s0, s1, [x7]
        ldp             s2, s3, [x7, #8]
        add             x7, x7, #16
        str             s0, [x5]
        str             s1, [x6]
        str             s2, [x5, #256]
        str             s3, [x6, #256]
        add             x5, x5, #512
        add             x6, x6, #512
        subs            w8, w8, #2
        b.gt            .Ldeint_1
        add             x0, x0, #4
        add             x1, x1, #256
        sub             w4, w4, #1

.Ldeint_chk2:
        tbz             w4, #1, .Ldeint_chk4
        // 2 channels
        mov             x5, x0
        add             x6, x0, x15
        mov             x7, x1
        add             x9, x1, #256
        mov             w8, w3
.Ldeint_2:
        ldr             q0, [x7], #16
        ldr             q1, [x9], #16
        trn1            v4.2d, v0.2d, v1.2d
        trn2            v5.2d, v0.2d, v1.2d
        uzp1            v0.4s, v4.4s, v5.4s
        uzp2            v1.4s, v4.4s, v5.4s
        str             d0, [x5]
        str             d1, [x6]
        ext             v0.16b, v0.16b, v0.16b, #8
        ext             v1.16b, v1.16b, v1.16b, #8
        str             d0, [x5, #256]
        str             d1, [x6, #256]
        add             x5, x5, #512
        add             x6, x6, #512
        subs            w8, w8, #2
        b.gt            .Ldeint_2
        add             x0, x0, #8
        add             x1, x1, #512
        sub             w4, w4, #2

.Ldeint_chk4:
        cmp             w4, #4
        b.lt            .Ldeint_done
.Ldeint_4_outer:
        mov             x5, x0
        add             x6, x0, x15
        mov             x7,  x1
        add             x9,  x1, #256
        add             x10, x1, #512
        add             x11, x1, #768
        mov             w8, w3
.Ldeint_4_inner:
        ldp             q0,  q16, [x7],  #32
        ldp             q1,  q17, [x9],  #32
        ldp             q2,  q18, [x10], #32
        ldp             q3,  q19, [x11], #32
        trn1            v4.2d,  v0.2d,  v1.2d
        trn2            v5.2d,  v0.2d,  v1.2d
        trn1            v6.2d,  v2.2d,  v3.2d
        trn2            v7.2d,  v2.2d,  v3.2d
        trn1            v20.2d, v16.2d, v17.2d
        trn2            v21.2d, v16.2d, v17.2d
        trn1            v22.2d, v18.2d, v19.2d
        trn2            v23.2d, v18.2d, v19.2d
        uzp1            v0.4s,  v4.4s,  v6.4s
        uzp2            v1.4s,  v4.4s,  v6.4s
        uzp1            v2.4s,  v5.4s,  v7.4s
        uzp2            v3.4s,  v5.4s,  v7.4s
        uzp1            v16.4s, v20.4s, v22.4s
        uzp2            v17.4s, v20.4s, v22.4s
        uzp1            v18.4s, v21.4s, v23.4s
        uzp2            v19.4s, v21.4s, v23.4s
        str             q0,  [x5]
        str             q1,  [x6]
        str             q2,  [x5, #256]
        str             q3,  [x6, #256]
        str             q16, [x5, #512]
        str             q17, [x6, #512]
        str             q18, [x5, #768]
        str             q19, [x6, #768]
        add             x5, x5, #1024
        add             x6, x6, #1024
        subs            w8, w8, #4
        b.gt            .Ldeint_4_inner
        add             x0, x0, #16
        add             x1, x1, #1024
        subs            w4, w4, #4
        b.gt            .Ldeint_4_outer
.Ldeint_done:
        ret
endfunc
