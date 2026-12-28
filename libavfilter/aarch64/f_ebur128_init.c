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

#include "libavutil/attributes.h"
#include "libavutil/cpu.h"
#include "libavutil/aarch64/cpu.h"
#include "libavfilter/f_ebur128.h"

void ff_ebur128_filter_channels_neon(const EBUR128DSPContext *dsp,
                                     const double *samples,
                                     double *cache_400, double *cache_3000,
                                     double *sum_400, double *sum_3000,
                                     int nb_channels);

double ff_ebur128_find_peak_1ch_neon(double *ch_peaks, int nb_channels,
                                     const double *samples, int nb_samples);
double ff_ebur128_find_peak_2ch_neon(double *ch_peaks, int nb_channels,
                                     const double *samples, int nb_samples);
double ff_ebur128_find_peak_neon(double *ch_peaks, int nb_channels,
                                 const double *samples, int nb_samples);

av_cold void ff_ebur128_init_aarch64(EBUR128DSPContext *dsp, int nb_channels)
{
    int cpu_flags = av_get_cpu_flags();

    if (!have_neon(cpu_flags))
        return;

    if (nb_channels >= 1)
        dsp->filter_channels = ff_ebur128_filter_channels_neon;

    if (nb_channels == 1)
        dsp->find_peak = ff_ebur128_find_peak_1ch_neon;
    else if (nb_channels == 2)
        dsp->find_peak = ff_ebur128_find_peak_2ch_neon;
    else if (nb_channels > 2)
        dsp->find_peak = ff_ebur128_find_peak_neon;
}
