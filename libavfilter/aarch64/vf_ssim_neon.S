/*
 * AArch64 NEON optimizations for ssim filter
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

// void ff_ssim_4x4_line_neon(const uint8_t *buf, ptrdiff_t buf_stride,
//                            const uint8_t *ref, ptrdiff_t ref_stride,
//                            int (*sums)[4], int w)
// x0=buf, x1=buf_stride, x2=ref, x3=ref_stride, x4=sums, w5=w
function ff_ssim_4x4_line_neon, export=1
        cmp             w5, #0
        b.le            99f

        add             x6,  x0, x1             // buf + 1*buf_stride
        add             x7,  x6, x1             // buf + 2*buf_stride
        add             x8,  x7, x1             // buf + 3*buf_stride
        add             x9,  x2, x3             // ref + 1*ref_stride
        add             x10, x9, x3             // ref + 2*ref_stride
        add             x11, x10, x3            // ref + 3*ref_stride

        cmp             w5, #2
        b.lt            2f
1:
        // Process 2 adjacent 4x4 blocks (8 columns x 4 rows) per iteration
        ldr             d0, [x0],  #8
        ldr             d1, [x6],  #8
        ldr             d2, [x7],  #8
        ldr             d3, [x8],  #8
        ldr             d4, [x2],  #8
        ldr             d5, [x9],  #8
        ldr             d6, [x10], #8
        ldr             d7, [x11], #8

        // s1 (sum of a) and s2 (sum of b)
        uaddl           v16.8h, v0.8b, v1.8b
        uaddl           v17.8h, v2.8b, v3.8b
        add             v16.8h, v16.8h, v17.8h
        uaddlp          v16.4s, v16.8h
        addp            v16.4s, v16.4s, v16.4s  // [s1_A, s1_B, s1_A, s1_B]

        uaddl           v18.8h, v4.8b, v5.8b
        uaddl           v19.8h, v6.8b, v7.8b
        add             v18.8h, v18.8h, v19.8h
        uaddlp          v18.4s, v18.8h
        addp            v18.4s, v18.4s, v18.4s  // [s2_A, s2_B, s2_A, s2_B]

        // ss (sum of a*a + b*b), widen via uaddlp/uadalp to avoid 16-bit overflow
        umull           v20.8h, v0.8b, v0.8b
        uaddlp          v22.4s, v20.8h
        umull           v21.8h, v4.8b, v4.8b
        uadalp          v22.4s, v21.8h
        umull           v20.8h, v1.8b, v1.8b
        uadalp          v22.4s, v20.8h
        umull           v21.8h, v5.8b, v5.8b
        uadalp          v22.4s, v21.8h
        umull           v20.8h, v2.8b, v2.8b
        uadalp          v22.4s, v20.8h
        umull           v21.8h, v6.8b, v6.8b
        uadalp          v22.4s, v21.8h
        umull           v20.8h, v3.8b, v3.8b
        uadalp          v22.4s, v20.8h
        umull           v21.8h, v7.8b, v7.8b
        uadalp          v22.4s, v21.8h
        addp            v22.4s, v22.4s, v22.4s  // [ss_A, ss_B, ss_A, ss_B]

        // s12 (sum of a*b)
        umull           v20.8h, v0.8b, v4.8b
        uaddlp          v23.4s, v20.8h
        umull           v21.8h, v1.8b, v5.8b
        uadalp          v23.4s, v21.8h
        umull           v20.8h, v2.8b, v6.8b
        uadalp          v23.4s, v20.8h
        umull           v21.8h, v3.8b, v7.8b
        uadalp          v23.4s, v21.8h
        addp            v23.4s, v23.4s, v23.4s  // [s12_A, s12_B, s12_A, s12_B]

        // Pack into sums[0] = {s1_A, s2_A, ss_A, s12_A}, sums[1] = {s1_B, s2_B, ss_B, s12_B}
        zip1            v24.4s, v16.4s, v18.4s
        zip1            v25.4s, v22.4s, v23.4s
        zip1            v26.2d, v24.2d, v25.2d
        zip2            v27.2d, v24.2d, v25.2d
        stp             q26, q27, [x4], #32

        sub             w5, w5, #2
        cmp             w5, #2
        b.ge            1b
2:
        cbz             w5, 99f

        // Exact 1-block tail (reads exactly 4 bytes per row, writes exactly 16 bytes)
        ldr             s0, [x0]
        ldr             s1, [x6]
        ldr             s2, [x7]
        ldr             s3, [x8]
        ldr             s4, [x2]
        ldr             s5, [x9]
        ldr             s6, [x10]
        ldr             s7, [x11]

        uaddl           v16.8h, v0.8b, v1.8b
        uaddl           v17.8h, v2.8b, v3.8b
        add             v16.8h, v16.8h, v17.8h
        uaddlp          v16.4s, v16.8h
        addp            v16.4s, v16.4s, v16.4s

        uaddl           v18.8h, v4.8b, v5.8b
        uaddl           v19.8h, v6.8b, v7.8b
        add             v18.8h, v18.8h, v19.8h
        uaddlp          v18.4s, v18.8h
        addp            v18.4s, v18.4s, v18.4s

        umull           v20.8h, v0.8b, v0.8b
        uaddlp          v22.4s, v20.8h
        umull           v21.8h, v4.8b, v4.8b
        uadalp          v22.4s, v21.8h
        umull           v20.8h, v1.8b, v1.8b
        uadalp          v22.4s, v20.8h
        umull           v21.8h, v5.8b, v5.8b
        uadalp          v22.4s, v21.8h
        umull           v20.8h, v2.8b, v2.8b
        uadalp          v22.4s, v20.8h
        umull           v21.8h, v6.8b, v6.8b
        uadalp          v22.4s, v21.8h
        umull           v20.8h, v3.8b, v3.8b
        uadalp          v22.4s, v20.8h
        umull           v21.8h, v7.8b, v7.8b
        uadalp          v22.4s, v21.8h
        addp            v22.4s, v22.4s, v22.4s

        umull           v20.8h, v0.8b, v4.8b
        uaddlp          v23.4s, v20.8h
        umull           v21.8h, v1.8b, v5.8b
        uadalp          v23.4s, v21.8h
        umull           v20.8h, v2.8b, v6.8b
        uadalp          v23.4s, v20.8h
        umull           v21.8h, v3.8b, v7.8b
        uadalp          v23.4s, v21.8h
        addp            v23.4s, v23.4s, v23.4s

        zip1            v24.4s, v16.4s, v18.4s
        zip1            v25.4s, v22.4s, v23.4s
        zip1            v26.2d, v24.2d, v25.2d
        str             q26, [x4]
99:
        ret
endfunc

// double ff_ssim_end_line_neon(const int (*sum0)[4], const int (*sum1)[4], int w)
// x0=sum0, x1=sum1, w2=w, returns double in d0
function ff_ssim_end_line_neon, export=1
        movi            v0.16b, #0
        cmp             w2, #0
        b.le            99f

        movi            v1.16b, #0
        mov             w5, #416                        // ssim_c1
        dup             v28.4s, w5
        movz            w12, #0x99BB                    // ssim_c2 = 235963 = 0x000399BB
        movk            w12, #0x0003, lsl #16
        dup             v29.4s, w12

        add             x3, x0, #16                     // &sum0[1]
        add             x4, x1, #16                     // &sum1[1]

        cmp             w2, #4
        b.lt            2f
1:
        ld4             {v16.4s, v17.4s, v18.4s, v19.4s}, [x0], #64
        ld4             {v20.4s, v21.4s, v22.4s, v23.4s}, [x1], #64
        ldr             q24, [x0]
        ldr             q25, [x1]
        add             v16.4s, v16.4s, v20.4s          // t_s1[0..3]
        add             v17.4s, v17.4s, v21.4s          // t_s2[0..3]
        add             v18.4s, v18.4s, v22.4s          // t_ss[0..3]
        add             v19.4s, v19.4s, v23.4s          // t_s12[0..3]
        add             v24.4s, v24.4s, v25.4s          // t[4] = {s1,s2,ss,s12}

        dup             v20.4s, v24.s[0]
        dup             v21.4s, v24.s[1]
        dup             v22.4s, v24.s[2]
        dup             v23.4s, v24.s[3]
        ext             v20.16b, v16.16b, v20.16b, #4
        ext             v21.16b, v17.16b, v21.16b, #4
        ext             v22.16b, v18.16b, v22.16b, #4
        ext             v23.16b, v19.16b, v23.16b, #4
        add             v16.4s, v16.4s, v20.4s          // s1
        add             v17.4s, v17.4s, v21.4s          // s2
        add             v18.4s, v18.4s, v22.4s          // ss
        add             v19.4s, v19.4s, v23.4s          // s12
        add             x3, x0, #16
        add             x4, x1, #16

        shl             v18.4s, v18.4s, #6              // ss * 64
        shl             v19.4s, v19.4s, #6              // s12 * 64
        mul             v20.4s, v16.4s, v17.4s          // s1 * s2
        mul             v21.4s, v16.4s, v16.4s          // s1 * s1
        mul             v22.4s, v17.4s, v17.4s          // s2 * s2
        sub             v18.4s, v18.4s, v21.4s
        sub             v19.4s, v19.4s, v20.4s          // covar
        sub             v18.4s, v18.4s, v22.4s          // vars

        add             v19.4s, v19.4s, v19.4s          // 2 * covar
        add             v20.4s, v20.4s, v20.4s          // 2 * s1 * s2
        add             v21.4s, v21.4s, v22.4s          // s1*s1 + s2*s2
        add             v18.4s, v18.4s, v29.4s          // vars + c2
        add             v19.4s, v19.4s, v29.4s          // 2 * covar + c2
        add             v20.4s, v20.4s, v28.4s          // 2 * s1 * s2 + c1
        add             v21.4s, v21.4s, v28.4s          // s1*s1 + s2*s2 + c1

        scvtf           v18.4s, v18.4s
        scvtf           v19.4s, v19.4s
        scvtf           v20.4s, v20.4s
        scvtf           v21.4s, v21.4s
        fmul            v19.4s, v19.4s, v20.4s
        fmul            v18.4s, v18.4s, v21.4s
        fdiv            v19.4s, v19.4s, v18.4s

        fcvtl           v20.2d, v19.2s
        fcvtl2          v21.2d, v19.4s
        fadd            v0.2d, v0.2d, v20.2d
        fadd            v1.2d, v1.2d, v21.2d

        sub             w2, w2, #4
        cmp             w2, #4
        b.ge            1b
2:
        // Reduce vector accumulators to scalar d0 BEFORE scalar tail
        fadd            v0.2d, v0.2d, v1.2d
        faddp           d0, v0.2d
        cbz             w2, 99f
3:
        ldr             q16, [x0], #16
        ldr             q17, [x1], #16
        ldr             q18, [x3], #16
        ldr             q19, [x4], #16
        add             v16.4s, v16.4s, v17.4s
        add             v18.4s, v18.4s, v19.4s
        add             v16.4s, v16.4s, v18.4s

        umov            w5, v16.s[0]                    // s1
        umov            w6, v16.s[1]                    // s2
        umov            w7, v16.s[2]                    // ss
        umov            w8, v16.s[3]                    // s12

        lsl             w7,  w7,  #6
        lsl             w8,  w8,  #6
        mul             w9,  w5,  w6
        mul             w10, w5,  w5
        mul             w11, w6,  w6
        sub             w7,  w7,  w10
        sub             w7,  w7,  w11                   // vars
        sub             w8,  w8,  w9                    // covar
        lsl             w8,  w8,  #1                    // 2 * covar
        lsl             w9,  w9,  #1                    // 2 * s1 * s2
        add             w10, w10, w11                   // s1*s1 + s2*s2
        add             w7,  w7,  w12                   // vars + c2
        add             w8,  w8,  w12                   // 2 * covar + c2
        add             w9,  w9,  #416                  // 2 * s1 * s2 + c1
        add             w10, w10, #416                  // s1*s1 + s2*s2 + c1

        scvtf           s16, w9
        scvtf           s17, w8
        scvtf           s18, w10
        scvtf           s19, w7
        fmul            s16, s16, s17
        fmul            s18, s18, s19
        fdiv            s16, s16, s18
        fcvt            d16, s16
        fadd            d0, d0, d16

        subs            w2, w2, #1
        b.gt            3b
99:
        ret
endfunc
