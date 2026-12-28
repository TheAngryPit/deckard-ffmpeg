/*
 * AArch64 NEON optimizations for yadif filter (8-bit, 9..12-bit, 13..16-bit)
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
#include "libavfilter/yadif.h"

void ff_yadif_filter_line_neon(void *dst, void *prev, void *cur, void *next,
                               int w, int prefs, int mrefs, int parity, int mode);
void ff_yadif_filter_line_10bit_neon(void *dst, void *prev, void *cur, void *next,
                                     int w, int prefs, int mrefs, int parity, int mode);
void ff_yadif_filter_line_16bit_neon(void *dst, void *prev, void *cur, void *next,
                                     int w, int prefs, int mrefs, int parity, int mode);

av_cold void ff_yadif_init_aarch64(YADIFContext *yadif)
{
    int cpu_flags = av_get_cpu_flags();
    int bit_depth = (!yadif->csp) ? 8 : yadif->csp->comp[0].depth;

    if (!have_neon(cpu_flags))
        return;

    if (bit_depth >= 13)
        yadif->filter_line = ff_yadif_filter_line_16bit_neon;
    else if (bit_depth >= 9)
        yadif->filter_line = ff_yadif_filter_line_10bit_neon;
    else
        yadif->filter_line = ff_yadif_filter_line_neon;
}
