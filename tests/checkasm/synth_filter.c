/*
 * Copyright (c) 2015 Janne Grunau
 *
 * This file is part of FFmpeg.
 *
 * FFmpeg is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 *
 * FFmpeg is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License along
 * with FFmpeg; if not, write to the Free Software Foundation, Inc.,
 * 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
 */

#include <math.h>
#include <string.h>
#include <stdio.h>
#include <stdlib.h>

#include "libavutil/internal.h"
#include "libavutil/intfloat.h"
#include "libavutil/mem_internal.h"
#include "libavutil/tx.h"

#include "libavcodec/dcadata.h"
#include "libavcodec/dcadct.h"
#include "libavcodec/synth_filter.h"

#include "checkasm.h"

#define BUF_SIZE 32
#define BUF_SIZE_64 64

#define randomize_input_n(buf, n)                               \
    do {                                                        \
        int i;                                                  \
        for (i = 0; i < (n); i++) {                             \
            float f = (float)rnd() / (UINT_MAX >> 5) - 16.0f;   \
            (buf)[i] = f;                                       \
        }                                                       \
    } while (0)

#define randomize_fixed_n(buf, n)                               \
    do {                                                        \
        int i;                                                  \
        for (i = 0; i < (n); i++)                               \
            (buf)[i] = (int32_t)rnd() >> 8;                     \
    } while (0)

void checkasm_check_synth_filter(void)
{
    float scale = 1.0;
    AVTXContext *imdct, *imdct64;
    av_tx_fn imdct_fn, imdct64_fn;
    DCADCTContext dcadct;
    SynthFilterContext synth;

    av_tx_init(&imdct, &imdct_fn, AV_TX_FLOAT_MDCT, 0, 16, &scale, 0);
    av_tx_init(&imdct64, &imdct64_fn, AV_TX_FLOAT_MDCT, 0, 32, &scale, 0);
    ff_dcadct_init(&dcadct);
    ff_synth_filter_init(&synth);

    if (check_func(synth.synth_filter_float, "synth_filter_float")) {
        LOCAL_ALIGNED(32, float,   out0,   [BUF_SIZE]);
        LOCAL_ALIGNED(32, float,   out1,   [BUF_SIZE]);
        LOCAL_ALIGNED(32, float,   out_b,  [BUF_SIZE]);
        LOCAL_ALIGNED(32, float,   in,     [BUF_SIZE]);
        LOCAL_ALIGNED(32, float,   buf2_0, [BUF_SIZE]);
        LOCAL_ALIGNED(32, float,   buf2_1, [BUF_SIZE]);
        LOCAL_ALIGNED(32, float,   buf2_b, [BUF_SIZE]);
        LOCAL_ALIGNED(32, float,   buf0,   [512]);
        LOCAL_ALIGNED(32, float,   buf1,   [512]);
        LOCAL_ALIGNED(32, float,   buf_b,  [512]);
        float scale = 1.0f;
        int i, offset0 = 0, offset1 = 0, offset_b = 0;

        declare_func(void, AVTXContext *, float *, int *,
                     float[32], const float[512], float[32], float[32], float, av_tx_fn);

        memset(buf2_0, 0, sizeof(*buf2_0) * BUF_SIZE);
        memset(buf2_1, 0, sizeof(*buf2_1) * BUF_SIZE);
        memset(buf2_b, 0, sizeof(*buf2_b) * BUF_SIZE);
        memset(buf0, 0, sizeof(*buf2_0) * 512);
        memset(buf1, 0, sizeof(*buf2_1) * 512);
        memset(buf_b, 0, sizeof(*buf2_b) * 512);

        /* more than 1 synth_buf_offset wrap-around */
        for (i = 0; i < 20; i++) {
            int j;
            const float * window = (i & 1) ? ff_dca_fir_32bands_perfect : ff_dca_fir_32bands_nonperfect;

            memset(out0, 0, sizeof(*out0) * BUF_SIZE);
            memset(out1, 0, sizeof(*out1) * BUF_SIZE);
            memset(out_b, 0, sizeof(*out_b) * BUF_SIZE);

            randomize_input_n(in, BUF_SIZE);

            call_ref(imdct, buf0, &offset0, buf2_0, window,
                     out0, in, scale, imdct_fn);
            call_new(imdct, buf1, &offset1, buf2_1, window,
                     out1, in, scale, imdct_fn);

            if (offset0 != offset1) {
                fail();
                fprintf(stderr, "offsets do not match: %d, %d", offset0, offset1);
                break;
            }

            for (j = 0; j < BUF_SIZE; j++) {
                if (!float_near_abs_eps_ulp(out0[j],   out1[j],   7.0e-7, 16) ||
                    !float_near_abs_eps_ulp(buf2_0[j], buf2_1[j], 7.0e-7, 16)) {
                    union av_intfloat32 o0, o1, b0, b1;

                    fail();
                    o0.f = out0[j];   o1.f = out1[j];
                    b0.f = buf2_0[j], b1.f = buf2_1[j];
                    fprintf(stderr, "out:  %11g (0x%08x); %11g (0x%08x); abs diff %11g\n",
                            o0.f, o0.i, o1.f, o1.i, fabsf(o0.f - o1.f));
                    fprintf(stderr, "buf2: %11g (0x%08x); %11g (0x%08x); abs diff %11g\n",
                            b0.f, b0.i, b1.f, b1.i, fabsf(b0.f - b1.f));
                    break;
                }
            }

            bench_new(imdct, buf_b, &offset_b, buf2_b, window,
                      out_b, in, scale, imdct_fn);
        }
    }

    if (check_func(synth.synth_filter_float_64, "synth_filter_float_64")) {
        LOCAL_ALIGNED(32, float,   out0,   [BUF_SIZE_64]);
        LOCAL_ALIGNED(32, float,   out1,   [BUF_SIZE_64]);
        LOCAL_ALIGNED(32, float,   out_b,  [BUF_SIZE_64]);
        LOCAL_ALIGNED(32, float,   in,     [BUF_SIZE_64]);
        LOCAL_ALIGNED(32, float,   buf2_0, [BUF_SIZE_64]);
        LOCAL_ALIGNED(32, float,   buf2_1, [BUF_SIZE_64]);
        LOCAL_ALIGNED(32, float,   buf2_b, [BUF_SIZE_64]);
        LOCAL_ALIGNED(32, float,   buf0,   [1024]);
        LOCAL_ALIGNED(32, float,   buf1,   [1024]);
        LOCAL_ALIGNED(32, float,   buf_b,  [1024]);
        float scale = 0.5f;
        int i, offset0 = 0, offset1 = 0, offset_b = 0;

        declare_func(void, AVTXContext *, float *, int *,
                     float[64], const float[1024], float[64], float[64], float, av_tx_fn);

        memset(buf2_0, 0, sizeof(*buf2_0) * BUF_SIZE_64);
        memset(buf2_1, 0, sizeof(*buf2_1) * BUF_SIZE_64);
        memset(buf2_b, 0, sizeof(*buf2_b) * BUF_SIZE_64);
        memset(buf0, 0, sizeof(*buf0) * 1024);
        memset(buf1, 0, sizeof(*buf1) * 1024);
        memset(buf_b, 0, sizeof(*buf_b) * 1024);

        for (i = 0; i < 20; i++) {
            int j;

            memset(out0, 0, sizeof(*out0) * BUF_SIZE_64);
            memset(out1, 0, sizeof(*out1) * BUF_SIZE_64);
            memset(out_b, 0, sizeof(*out_b) * BUF_SIZE_64);

            randomize_input_n(in, BUF_SIZE_64);

            call_ref(imdct64, buf0, &offset0, buf2_0, ff_dca_fir_64bands,
                     out0, in, scale, imdct64_fn);
            call_new(imdct64, buf1, &offset1, buf2_1, ff_dca_fir_64bands,
                     out1, in, scale, imdct64_fn);

            if (offset0 != offset1) {
                fail();
                fprintf(stderr, "float_64 offsets do not match: %d, %d\n", offset0, offset1);
                break;
            }

            for (j = 0; j < BUF_SIZE_64; j++) {
                if (!float_near_abs_eps_ulp(out0[j],   out1[j],   1.5e-6, 16) ||
                    !float_near_abs_eps_ulp(buf2_0[j], buf2_1[j], 1.5e-6, 16)) {
                    fail();
                    fprintf(stderr, "float_64 mismatch at %d: out %g vs %g, buf2 %g vs %g\n",
                            j, out0[j], out1[j], buf2_0[j], buf2_1[j]);
                    break;
                }
            }

            bench_new(imdct64, buf_b, &offset_b, buf2_b, ff_dca_fir_64bands,
                      out_b, in, scale, imdct64_fn);
        }
    }

    if (check_func(synth.synth_filter_fixed, "synth_filter_fixed")) {
        LOCAL_ALIGNED(32, int32_t, out0,   [BUF_SIZE]);
        LOCAL_ALIGNED(32, int32_t, out1,   [BUF_SIZE]);
        LOCAL_ALIGNED(32, int32_t, out_b,  [BUF_SIZE]);
        LOCAL_ALIGNED(32, int32_t, in,     [BUF_SIZE]);
        LOCAL_ALIGNED(32, int32_t, buf2_0, [BUF_SIZE]);
        LOCAL_ALIGNED(32, int32_t, buf2_1, [BUF_SIZE]);
        LOCAL_ALIGNED(32, int32_t, buf2_b, [BUF_SIZE]);
        LOCAL_ALIGNED(32, int32_t, buf0,   [512]);
        LOCAL_ALIGNED(32, int32_t, buf1,   [512]);
        LOCAL_ALIGNED(32, int32_t, buf_b,  [512]);
        int i, offset0 = 0, offset1 = 0, offset_b = 0;

        declare_func(void, DCADCTContext *, int32_t *, int *,
                     int32_t[32], const int32_t[512], int32_t[32], const int32_t[32]);

        memset(buf2_0, 0, sizeof(*buf2_0) * BUF_SIZE);
        memset(buf2_1, 0, sizeof(*buf2_1) * BUF_SIZE);
        memset(buf2_b, 0, sizeof(*buf2_b) * BUF_SIZE);
        memset(buf0, 0, sizeof(*buf0) * 512);
        memset(buf1, 0, sizeof(*buf1) * 512);
        memset(buf_b, 0, sizeof(*buf_b) * 512);

        for (i = 0; i < 20; i++) {
            const int32_t *window = (i & 1) ? ff_dca_fir_32bands_perfect_fixed
                                            : ff_dca_fir_32bands_nonperfect_fixed;

            memset(out0, 0, sizeof(*out0) * BUF_SIZE);
            memset(out1, 0, sizeof(*out1) * BUF_SIZE);
            memset(out_b, 0, sizeof(*out_b) * BUF_SIZE);

            randomize_fixed_n(in, BUF_SIZE);

            call_ref(&dcadct, buf0, &offset0, buf2_0, window, out0, in);
            call_new(&dcadct, buf1, &offset1, buf2_1, window, out1, in);

            if (offset0 != offset1 ||
                memcmp(out0,   out1,   sizeof(*out0)   * BUF_SIZE) ||
                memcmp(buf2_0, buf2_1, sizeof(*buf2_0) * BUF_SIZE)) {
                fail();
                break;
            }

            bench_new(&dcadct, buf_b, &offset_b, buf2_b, window, out_b, in);
        }
    }

    if (check_func(synth.synth_filter_fixed_64, "synth_filter_fixed_64")) {
        LOCAL_ALIGNED(32, int32_t, out0,   [BUF_SIZE_64]);
        LOCAL_ALIGNED(32, int32_t, out1,   [BUF_SIZE_64]);
        LOCAL_ALIGNED(32, int32_t, out_b,  [BUF_SIZE_64]);
        LOCAL_ALIGNED(32, int32_t, in,     [BUF_SIZE_64]);
        LOCAL_ALIGNED(32, int32_t, buf2_0, [BUF_SIZE_64]);
        LOCAL_ALIGNED(32, int32_t, buf2_1, [BUF_SIZE_64]);
        LOCAL_ALIGNED(32, int32_t, buf2_b, [BUF_SIZE_64]);
        LOCAL_ALIGNED(32, int32_t, buf0,   [1024]);
        LOCAL_ALIGNED(32, int32_t, buf1,   [1024]);
        LOCAL_ALIGNED(32, int32_t, buf_b,  [1024]);
        int i, offset0 = 0, offset1 = 0, offset_b = 0;

        declare_func(void, DCADCTContext *, int32_t *, int *,
                     int32_t[64], const int32_t[1024], int32_t[64], const int32_t[64]);

        memset(buf2_0, 0, sizeof(*buf2_0) * BUF_SIZE_64);
        memset(buf2_1, 0, sizeof(*buf2_1) * BUF_SIZE_64);
        memset(buf2_b, 0, sizeof(*buf2_b) * BUF_SIZE_64);
        memset(buf0, 0, sizeof(*buf0) * 1024);
        memset(buf1, 0, sizeof(*buf1) * 1024);
        memset(buf_b, 0, sizeof(*buf_b) * 1024);

        for (i = 0; i < 20; i++) {
            memset(out0, 0, sizeof(*out0) * BUF_SIZE_64);
            memset(out1, 0, sizeof(*out1) * BUF_SIZE_64);
            memset(out_b, 0, sizeof(*out_b) * BUF_SIZE_64);

            randomize_fixed_n(in, BUF_SIZE_64);

            call_ref(&dcadct, buf0, &offset0, buf2_0, ff_dca_fir_64bands_fixed, out0, in);
            call_new(&dcadct, buf1, &offset1, buf2_1, ff_dca_fir_64bands_fixed, out1, in);

            if (offset0 != offset1 ||
                memcmp(out0,   out1,   sizeof(*out0)   * BUF_SIZE_64) ||
                memcmp(buf2_0, buf2_1, sizeof(*buf2_0) * BUF_SIZE_64)) {
                fail();
                break;
            }

            bench_new(&dcadct, buf_b, &offset_b, buf2_b, ff_dca_fir_64bands_fixed, out_b, in);
        }
    }

    av_tx_uninit(&imdct);
    av_tx_uninit(&imdct64);

    report("synth_filter");
}
