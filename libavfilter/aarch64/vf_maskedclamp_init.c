/*
 * AArch64 NEON optimizations for maskedclamp filter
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
#include "libavfilter/maskedclamp.h"

void ff_maskedclamp8_neon(const uint8_t *bsrc, uint8_t *dst,
                          const uint8_t *darksrc, const uint8_t *brightsrc,
                          int w, int undershoot, int overshoot);
void ff_maskedclamp16_neon(const uint8_t *bsrc, uint8_t *dst,
                           const uint8_t *darksrc, const uint8_t *brightsrc,
                           int w, int undershoot, int overshoot);

av_cold void ff_maskedclamp_init_aarch64(MaskedClampDSPContext *dsp, int depth)
{
    int cpu_flags = av_get_cpu_flags();

    if (have_neon(cpu_flags)) {
        if (depth <= 8)
            dsp->maskedclamp = ff_maskedclamp8_neon;
        else
            dsp->maskedclamp = ff_maskedclamp16_neon;
    }
}
