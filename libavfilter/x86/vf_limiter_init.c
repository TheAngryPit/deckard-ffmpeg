/*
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
#include "libavutil/x86/cpu.h"

#include "libavfilter/limiter.h"

void ff_limiter_8bit_sse2(const uint8_t *src, uint8_t *dst,
                          ptrdiff_t slinesize, ptrdiff_t dlinesize,
                          int w, int h, int min, int max);
void ff_limiter_16bit_sse4(const uint8_t *src, uint8_t *dst,
                           ptrdiff_t slinesize, ptrdiff_t dlinesize,
                           int w, int h, int min, int max);

static void limiter_8bit_sse2_x86(const uint8_t *src, uint8_t *dst,
                                  ptrdiff_t slinesize, ptrdiff_t dlinesize,
                                  int w, int h, int min, int max)
{
    int aligned_w;

    if (w <= 0 || h <= 0)
        return;

    aligned_w = w & ~15;
    if (aligned_w > 0)
        ff_limiter_8bit_sse2(src, dst, slinesize, dlinesize,
                             aligned_w, h, min, max);
    if (aligned_w < w) {
        for (int y = 0; y < h; y++) {
            for (int x = aligned_w; x < w; x++)
                dst[x] = av_clip(src[x], min, max);
            src += slinesize;
            dst += dlinesize;
        }
    }
}

static void limiter_16bit_sse4_x86(const uint8_t *ssrc, uint8_t *ddst,
                                   ptrdiff_t slinesize, ptrdiff_t dlinesize,
                                   int w, int h, int min, int max)
{
    int aligned_w;

    if (w <= 0 || h <= 0)
        return;

    aligned_w = w & ~7;
    if (aligned_w > 0)
        ff_limiter_16bit_sse4(ssrc, ddst, slinesize, dlinesize,
                              aligned_w, h, min, max);
    if (aligned_w < w) {
        const uint16_t *src = (const uint16_t *)ssrc;
        uint16_t *dst = (uint16_t *)ddst;
        ptrdiff_t sstep = slinesize / (ptrdiff_t)sizeof(uint16_t);
        ptrdiff_t dstep = dlinesize / (ptrdiff_t)sizeof(uint16_t);
        for (int y = 0; y < h; y++) {
            for (int x = aligned_w; x < w; x++)
                dst[x] = av_clip(src[x], min, max);
            src += sstep;
            dst += dstep;
        }
    }
}

av_cold void ff_limiter_init_x86(LimiterDSPContext *dsp, int bpp)
{
    int cpu_flags = av_get_cpu_flags();

    if (EXTERNAL_SSE2(cpu_flags)) {
        if (bpp <= 8) {
            dsp->limiter = limiter_8bit_sse2_x86;
        }
    }
    if (EXTERNAL_SSE4(cpu_flags)) {
        if (bpp > 8) {
            dsp->limiter = limiter_16bit_sse4_x86;
        }
    }
}
