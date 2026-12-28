/*
 * AArch64 NEON V210 decoder DSP init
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

#include <stdint.h>

#include "config.h"
#include "libavutil/attributes.h"
#include "libavutil/aarch64/cpu.h"
#include "libavcodec/v210dec.h"

void ff_v210_planar_unpack_aligned_neon(const uint32_t *src, uint16_t *y,
                                        uint16_t *u, uint16_t *v, int width);
void ff_v210_planar_unpack_unaligned_neon(const uint32_t *src, uint16_t *y,
                                          uint16_t *u, uint16_t *v, int width);

av_cold void ff_v210_aarch64_init(V210DecContext *s)
{
    int cpu_flags = av_get_cpu_flags();

    if (have_neon(cpu_flags)) {
        if (s->aligned_input)
            s->unpack_frame = ff_v210_planar_unpack_aligned_neon;
        else
            s->unpack_frame = ff_v210_planar_unpack_unaligned_neon;
    }
}
