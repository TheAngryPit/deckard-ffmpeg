/*
 * AArch64 NEON optimizations for atadenoise filter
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

#include "config.h"

#include "libavutil/attributes.h"
#include "libavutil/cpu.h"
#include "libavutil/aarch64/cpu.h"
#include "libavfilter/atadenoise.h"

void ff_atadenoise_filter_row8_neon(const uint8_t *src, uint8_t *dst,
                                    const uint8_t **srcf,
                                    int w, int mid, int size,
                                    int thra, int thrb, const float *weights);

void ff_atadenoise_filter_row8_serial_neon(const uint8_t *src, uint8_t *dst,
                                           const uint8_t **srcf,
                                           int w, int mid, int size,
                                           int thra, int thrb, const float *weights);

void ff_atadenoise_filter_row16_neon(const uint8_t *src, uint8_t *dst,
                                     const uint8_t **srcf,
                                     int w, int mid, int size,
                                     int thra, int thrb, const float *weights);

void ff_atadenoise_filter_row16_serial_neon(const uint8_t *src, uint8_t *dst,
                                            const uint8_t **srcf,
                                            int w, int mid, int size,
                                            int thra, int thrb, const float *weights);

av_cold void ff_atadenoise_init_aarch64(ATADenoiseDSPContext *dsp, int depth,
                                        int algorithm, const float *sigma)
{
    int cpu_flags = av_get_cpu_flags();

    if (!have_neon(cpu_flags))
        return;

    for (int p = 0; p < 4; p++) {
        if (sigma[p] != INT16_MAX)
            continue;

        if (depth <= 8) {
            dsp->filter_row[p] = (algorithm == PARALLEL)
                               ? ff_atadenoise_filter_row8_neon
                               : ff_atadenoise_filter_row8_serial_neon;
        } else {
            dsp->filter_row[p] = (algorithm == PARALLEL)
                               ? ff_atadenoise_filter_row16_neon
                               : ff_atadenoise_filter_row16_serial_neon;
        }
    }
}
