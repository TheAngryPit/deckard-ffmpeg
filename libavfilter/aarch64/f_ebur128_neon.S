/*
 * AArch64 NEON optimizations for ebur128 filter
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

// void ff_ebur128_filter_channels_neon(const EBUR128DSPContext *dsp,
//                                      const double *samples,
//                                      double *cache_400, double *cache_3000,
//                                      double *sum_400, double *sum_3000,
//                                      int nb_channels)
// x0=dsp, x1=samples, x2=cache_400, x3=cache_3000, x4=sum_400, x5=sum_3000, w6=nb_channels
// EBUR128DSPContext layout (checked by static_assert in f_ebur128.h):
//   pre: +0  (b0=+0, b1=+8, b2=+16, a1=+24, a2=+32)
//   rlb: +40 (b0=+40, b1=+48, b2=+56, a1=+64, a2=+72)
//   y:   +80 (double *)
//   z:   +88 (double *)
function ff_ebur128_filter_channels_neon, export=1
        cmp             w6, #0
        b.le            99f

        ldp             d16, d17, [x0, #0]      // pre.b0, pre.b1
        ldp             d18, d19, [x0, #16]     // pre.b2, pre.a1
        ldp             d20, d21, [x0, #32]     // pre.a2, rlb.b0
        ldp             d22, d23, [x0, #48]     // rlb.b1, rlb.b2
        ldp             d24, d25, [x0, #64]     // rlb.a1, rlb.a2
        ldp             x7,  x8,  [x0, #80]     // dsp->y, dsp->z

        dup             v16.2d, v16.d[0]
        dup             v17.2d, v17.d[0]
        dup             v18.2d, v18.d[0]
        dup             v19.2d, v19.d[0]
        dup             v20.2d, v20.d[0]
        dup             v21.2d, v21.d[0]
        dup             v22.2d, v22.d[0]
        dup             v23.2d, v23.d[0]
        dup             v24.2d, v24.d[0]
        dup             v25.2d, v25.d[0]

        cmp             w6, #2
        b.lt            2f
1:
        // Process 2 channels simultaneously in f64x2 NEON
        ldr             q0, [x1], #16           // x = [samples[ch], samples[ch+1]]

        // Pre-filter:
        //   y[0] = pre.b0 * x + y[1]
        //   y[1] = pre.b1 * x + y[2] - pre.a1 * y[0]
        //   y[2] = pre.b2 * x - pre.a2 * y[0]
        ldp             d1, d2, [x7, #8]        // y0[1], y0[2]
        ldp             d3, d4, [x7, #32]       // y1[1], y1[2]
        ins             v1.d[1], v3.d[0]        // [y0[1], y1[1]]
        ins             v2.d[1], v4.d[0]        // [y0[2], y1[2]]

        fmla            v1.2d, v16.2d, v0.2d    // tmp_y = y[1] + pre.b0 * x
        fmla            v2.2d, v17.2d, v0.2d    // y[2] + pre.b1 * x
        fmls            v2.2d, v19.2d, v1.2d    // new_y1 = y[2] + pre.b1*x - pre.a1*tmp_y
        fmul            v3.2d, v18.2d, v0.2d    // pre.b2 * x
        fmls            v3.2d, v20.2d, v1.2d    // new_y2 = pre.b2*x - pre.a2*tmp_y

        stp             d1, d2, [x7, #0]
        str             d3,     [x7, #16]
        dup             d4, v1.d[1]
        dup             d5, v2.d[1]
        dup             d6, v3.d[1]
        stp             d4, d5, [x7, #24]
        str             d6,     [x7, #40]
        add             x7, x7, #48

        // RLB-filter (input = tmp_y in v1.2d):
        ldp             d4, d2, [x8, #8]        // z0[1], z0[2]
        ldp             d3, d5, [x8, #32]       // z1[1], z1[2]
        ins             v4.d[1], v3.d[0]        // [z0[1], z1[1]]
        ins             v2.d[1], v5.d[0]        // [z0[2], z1[2]]

        fmla            v4.2d, v21.2d, v1.2d    // tmp_z = z[1] + rlb.b0 * tmp_y
        fmla            v2.2d, v22.2d, v1.2d    // z[2] + rlb.b1 * tmp_y
        fmls            v2.2d, v24.2d, v4.2d    // new_z1
        fmul            v3.2d, v23.2d, v1.2d    // rlb.b2 * tmp_y
        fmls            v3.2d, v25.2d, v4.2d    // new_z2

        stp             d4, d2, [x8, #0]
        str             d3,     [x8, #16]
        dup             d5, v4.d[1]
        dup             d6, v2.d[1]
        dup             d7, v3.d[1]
        stp             d5, d6, [x8, #24]
        str             d7,     [x8, #40]
        add             x8, x8, #48

        // Update energy sums and ring caches
        fmul            v4.2d, v4.2d, v4.2d     // bin = tmp_z * tmp_z
        ldr             q5, [x2]                // old cache_400
        ldr             q6, [x3]                // old cache_3000
        str             q4, [x2], #16
        str             q4, [x3], #16
        fsub            v5.2d, v4.2d, v5.2d     // bin - old_cache_400
        fsub            v6.2d, v4.2d, v6.2d     // bin - old_cache_3000
        ldr             q0, [x4]
        ldr             q1, [x5]
        fadd            v0.2d, v0.2d, v5.2d
        fadd            v1.2d, v1.2d, v6.2d
        str             q0, [x4], #16
        str             q1, [x5], #16

        sub             w6, w6, #2
        cmp             w6, #2
        b.ge            1b
2:
        cbz             w6, 99f

        // Odd trailing channel (mono or odd channel layout)
        ldr             d0, [x1]
        ldp             d1, d2, [x7, #8]
        fmadd           d1, d16, d0, d1         // tmp_y = pre.b0 * x + y[1]
        fmadd           d2, d17, d0, d2         // pre.b1 * x + y[2]
        fmsub           d2, d19, d1, d2         // new_y1 = pre.b1*x + y[2] - pre.a1*tmp_y
        fmul            d3, d18, d0
        fmsub           d3, d20, d1, d3         // new_y2 = pre.b2*x - pre.a2*tmp_y
        stp             d1, d2, [x7, #0]
        str             d3,     [x7, #16]

        ldp             d4, d2, [x8, #8]
        fmadd           d4, d21, d1, d4         // tmp_z = rlb.b0 * tmp_y + z[1]
        fmadd           d2, d22, d1, d2
        fmsub           d2, d24, d4, d2         // new_z1
        fmul            d3, d23, d1
        fmsub           d3, d25, d4, d3         // new_z2
        stp             d4, d2, [x8, #0]
        str             d3,     [x8, #16]

        fmul            d4, d4, d4
        ldr             d5, [x2]
        ldr             d6, [x3]
        str             d4, [x2]
        str             d4, [x3]
        fsub            d5, d4, d5
        fsub            d6, d4, d6
        ldr             d0, [x4]
        ldr             d1, [x5]
        fadd            d0, d0, d5
        fadd            d1, d1, d6
        str             d0, [x4]
        str             d1, [x5]
99:
        ret
endfunc

// double ff_ebur128_find_peak_1ch_neon(double *ch_peaks, int nb_channels,
//                                      const double *samples, int nb_samples)
// x0=ch_peaks, w1=nb_channels(1), x2=samples, w3=nb_samples, returns double in d0
function ff_ebur128_find_peak_1ch_neon, export=1
        ldr             d0, [x0]
        cmp             w3, #0
        b.le            4f

        dup             v0.2d, v0.d[0]
        mov             v3.16b, v0.16b
        cmp             w3, #4
        b.lt            2f
1:
        ldp             q1, q2, [x2], #32
        fabs            v1.2d, v1.2d
        fabs            v2.2d, v2.2d
        fmaxnm          v0.2d, v0.2d, v1.2d
        fmaxnm          v3.2d, v3.2d, v2.2d
        sub             w3, w3, #4
        cmp             w3, #4
        b.ge            1b
2:
        fmaxnm          v0.2d, v0.2d, v3.2d
        fmaxnmp         d0, v0.2d
        cbz             w3, 3f
20:
        ldr             d1, [x2], #8
        fabs            d1, d1
        fmaxnm          d0, d0, d1
        subs            w3, w3, #1
        b.gt            20b
3:
        str             d0, [x0]
4:
        fmov            d1, xzr
        fmaxnm          d0, d0, d1
        ret
endfunc

// double ff_ebur128_find_peak_2ch_neon(double *ch_peaks, int nb_channels,
//                                      const double *samples, int nb_samples)
// x0=ch_peaks, w1=nb_channels(2), x2=samples, w3=nb_samples, returns double in d0
function ff_ebur128_find_peak_2ch_neon, export=1
        ldr             q0, [x0]
        cmp             w3, #0
        b.le            3f

        mov             v3.16b, v0.16b
        cmp             w3, #2
        b.lt            2f
1:
        ldp             q1, q2, [x2], #32
        fabs            v1.2d, v1.2d
        fabs            v2.2d, v2.2d
        fmaxnm          v0.2d, v0.2d, v1.2d
        fmaxnm          v3.2d, v3.2d, v2.2d
        sub             w3, w3, #2
        cmp             w3, #2
        b.ge            1b
2:
        fmaxnm          v0.2d, v0.2d, v3.2d
        cbz             w3, 25f
        ldr             q1, [x2]
        fabs            v1.2d, v1.2d
        fmaxnm          v0.2d, v0.2d, v1.2d
25:
        str             q0, [x0]
3:
        movi            v1.16b, #0
        fmaxnm          v0.2d, v0.2d, v1.2d
        fmaxnmp         d0, v0.2d
        ret
endfunc

// double ff_ebur128_find_peak_neon(double *ch_peaks, int nb_channels,
//                                  const double *samples, int nb_samples)
// General N-channel NEON peak finder (5.1, 7.1, arbitrary layouts)
// x0=ch_peaks, w1=nb_channels, x2=samples, w3=nb_samples, returns double in d0
function ff_ebur128_find_peak_neon, export=1
        movi            v4.16b, #0              // global maxpeak >= 0.0
        cmp             w1, #0
        b.le            99f

        sxtw            x4, w1
        lsl             x4, x4, #3              // frame stride = nb_channels * 8

        cmp             w1, #2
        b.lt            3f
1:
        ldr             q0, [x0]
        cmp             w3, #0
        b.le            25f
        mov             x5, x2
        mov             w6, w3
2:
        ldr             q1, [x5]
        add             x5, x5, x4
        fabs            v1.2d, v1.2d
        fmaxnm          v0.2d, v0.2d, v1.2d
        subs            w6, w6, #1
        b.gt            2b
        str             q0, [x0]
25:
        fmaxnm          v4.2d, v4.2d, v0.2d
        add             x0, x0, #16
        add             x2, x2, #16
        sub             w1, w1, #2
        cmp             w1, #2
        b.ge            1b
3:
        fmaxnmp         d0, v4.2d
        cbz             w1, 98f

        ldr             d1, [x0]
        cmp             w3, #0
        b.le            45f
        mov             x5, x2
        mov             w6, w3
4:
        ldr             d2, [x5]
        add             x5, x5, x4
        fabs            d2, d2
        fmaxnm          d1, d1, d2
        subs            w6, w6, #1
        b.gt            4b
        str             d1, [x0]
45:
        fmaxnm          d0, d0, d1
98:
        ret
99:
        fmov            d0, xzr
        ret
endfunc
