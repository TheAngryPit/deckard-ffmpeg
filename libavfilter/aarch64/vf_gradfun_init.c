/*
 * AArch64 NEON optimizations for gradfun filter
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
#include "libavfilter/gradfun.h"

void ff_gradfun_filter_line_neon(uint8_t *dst, const uint8_t *src,
                                 const uint16_t *dc, int width, int thresh,
                                 const uint16_t *dithers);
void ff_gradfun_blur_line_neon(uint16_t *dc, uint16_t *buf,
                               const uint16_t *buf1, const uint8_t *src,
                               int src_linesize, int width);

av_cold void ff_gradfun_init_aarch64(GradFunContext *gf)
{
    int cpu_flags = av_get_cpu_flags();

    if (have_neon(cpu_flags)) {
        gf->filter_line = ff_gradfun_filter_line_neon;
        gf->blur_line   = ff_gradfun_blur_line_neon;
    }
}
