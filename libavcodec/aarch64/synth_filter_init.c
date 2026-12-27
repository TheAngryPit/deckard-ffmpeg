/*
 * Copyright (c) 2010 Mans Rullgard <mans@mansr.com>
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

#include "config.h"

#include "libavutil/aarch64/cpu.h"
#include "libavutil/attributes.h"
#include "libavutil/internal.h"
#include "libavcodec/synth_filter.h"

void ff_synth_filter_float_neon(AVTXContext *imdct,
                                float *synth_buf_ptr, int *synth_buf_offset,
                                float synth_buf2[32], const float window[512],
                                float out[32], float in[32],
                                float scale, av_tx_fn imdct_fn);

void ff_synth_filter_inner_float_64_neon(float *synth_buf, float synth_buf2[64],
                                         const float window[1024], float out[64],
                                         intptr_t offset, float scale);

void ff_synth_filter_inner_fixed_neon(int32_t *synth_buf, int32_t synth_buf2[32],
                                      const int32_t window[512], int32_t out[32],
                                      intptr_t offset);

void ff_synth_filter_inner_fixed_64_neon(int32_t *synth_buf, int32_t synth_buf2[64],
                                         const int32_t window[1024], int32_t out[64],
                                         intptr_t offset);

static void synth_filter_float_64_neon(AVTXContext *imdct,
                                       float *synth_buf_ptr, int *synth_buf_offset,
                                       float synth_buf2[64], const float window[1024],
                                       float out[64], float in[64], float scale,
                                       av_tx_fn imdct_fn)
{
    float *synth_buf = synth_buf_ptr + *synth_buf_offset;

    imdct_fn(imdct, synth_buf, in, sizeof(float));

    ff_synth_filter_inner_float_64_neon(synth_buf, synth_buf2, window,
                                        out, *synth_buf_offset, scale);

    *synth_buf_offset = (*synth_buf_offset - 64) & 1023;
}

static void synth_filter_fixed_neon(DCADCTContext *imdct,
                                    int32_t *synth_buf_ptr, int *synth_buf_offset,
                                    int32_t synth_buf2[32], const int32_t window[512],
                                    int32_t out[32], const int32_t in[32])
{
    int32_t *synth_buf = synth_buf_ptr + *synth_buf_offset;

    imdct->imdct_half[0](synth_buf, in);

    ff_synth_filter_inner_fixed_neon(synth_buf, synth_buf2, window,
                                     out, *synth_buf_offset);

    *synth_buf_offset = (*synth_buf_offset - 32) & 511;
}

static void synth_filter_fixed_64_neon(DCADCTContext *imdct,
                                       int32_t *synth_buf_ptr, int *synth_buf_offset,
                                       int32_t synth_buf2[64], const int32_t window[1024],
                                       int32_t out[64], const int32_t in[64])
{
    int32_t *synth_buf = synth_buf_ptr + *synth_buf_offset;

    imdct->imdct_half[1](synth_buf, in);

    ff_synth_filter_inner_fixed_64_neon(synth_buf, synth_buf2, window,
                                        out, *synth_buf_offset);

    *synth_buf_offset = (*synth_buf_offset - 64) & 1023;
}

av_cold void ff_synth_filter_init_aarch64(SynthFilterContext *s)
{
    int cpu_flags = av_get_cpu_flags();

    if (have_neon(cpu_flags)) {
        s->synth_filter_float    = ff_synth_filter_float_neon;
        s->synth_filter_float_64 = synth_filter_float_64_neon;
        s->synth_filter_fixed    = synth_filter_fixed_neon;
        s->synth_filter_fixed_64 = synth_filter_fixed_64_neon;
    }
}
