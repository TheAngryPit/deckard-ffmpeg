/*
 * Copyright (c) 2019 Paul B Mahol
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
#include "libavutil/common.h"
#include "libavutil/cpu.h"
#include "libavutil/x86/cpu.h"
#include "libavfilter/maskedclamp.h"

void ff_maskedclamp8_sse2(const uint8_t *bsrc, uint8_t *dst,
                          const uint8_t *darksrc, const uint8_t *brightsrc,
                          int w, int undershoot, int overshoot);

void ff_maskedclamp16_sse4(const uint8_t *bsrc, uint8_t *dst,
                           const uint8_t *darksrc, const uint8_t *brightsrc,
                           int w, int undershoot, int overshoot);

static void maskedclamp8_sse2_x86(const uint8_t *bsrc, uint8_t *dst,
                                  const uint8_t *darksrc, const uint8_t *brightsrc,
                                  int w, int undershoot, int overshoot)
{
    int aligned_w;

    if (w <= 0)
        return;

    aligned_w = w & ~15;
    if (aligned_w > 0)
        ff_maskedclamp8_sse2(bsrc, dst, darksrc, brightsrc,
                             aligned_w, undershoot, overshoot);
    for (int x = aligned_w; x < w; x++) {
        dst[x] = FFMAX(bsrc[x], darksrc[x] - undershoot);
        dst[x] = FFMIN(dst[x], brightsrc[x] + overshoot);
    }
}

static void maskedclamp16_sse4_x86(const uint8_t *bbsrc, uint8_t *ddst,
                                   const uint8_t *ddarksrc, const uint8_t *bbrightsrc,
                                   int w, int undershoot, int overshoot)
{
    const uint16_t *bsrc = (const uint16_t *)bbsrc;
    const uint16_t *darksrc = (const uint16_t *)ddarksrc;
    const uint16_t *brightsrc = (const uint16_t *)bbrightsrc;
    uint16_t *dst = (uint16_t *)ddst;
    int aligned_w;

    if (w <= 0)
        return;

    aligned_w = w & ~7;
    if (aligned_w > 0)
        ff_maskedclamp16_sse4(bbsrc, ddst, ddarksrc, bbrightsrc,
                              aligned_w, undershoot, overshoot);
    for (int x = aligned_w; x < w; x++) {
        dst[x] = FFMAX(bsrc[x], darksrc[x] - undershoot);
        dst[x] = FFMIN(dst[x], brightsrc[x] + overshoot);
    }
}

av_cold void ff_maskedclamp_init_x86(MaskedClampDSPContext *dsp, int depth)
{
    int cpu_flags = av_get_cpu_flags();

    if (EXTERNAL_SSE2(cpu_flags) && depth <= 8) {
        dsp->maskedclamp = maskedclamp8_sse2_x86;
    }

    if (EXTERNAL_SSE4(cpu_flags) && depth > 8) {
        dsp->maskedclamp = maskedclamp16_sse4_x86;
    }
}
