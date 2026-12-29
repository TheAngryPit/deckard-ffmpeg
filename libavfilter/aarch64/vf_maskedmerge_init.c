/*
 * AArch64 NEON optimizations for maskedmerge filter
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

#include <stddef.h>
#include <stdint.h>

#include "libavutil/attributes.h"
#include "libavutil/cpu.h"
#include "libavutil/aarch64/cpu.h"
#include "libavfilter/maskedmerge.h"

void ff_maskedmerge8_line_neon(const uint8_t *bsrc, const uint8_t *osrc,
                               const uint8_t *msrc, uint8_t *dst, int w);
void ff_maskedmerge16_d9_line_neon(const uint8_t *bsrc, const uint8_t *osrc,
                                   const uint8_t *msrc, uint8_t *dst, int w);
void ff_maskedmerge16_d10_line_neon(const uint8_t *bsrc, const uint8_t *osrc,
                                    const uint8_t *msrc, uint8_t *dst, int w);
void ff_maskedmerge16_d12_line_neon(const uint8_t *bsrc, const uint8_t *osrc,
                                    const uint8_t *msrc, uint8_t *dst, int w);
void ff_maskedmerge16_d14_line_neon(const uint8_t *bsrc, const uint8_t *osrc,
                                    const uint8_t *msrc, uint8_t *dst, int w);
void ff_maskedmerge16_d16_line_neon(const uint8_t *bsrc, const uint8_t *osrc,
                                    const uint8_t *msrc, uint8_t *dst, int w);

static void maskedmerge8_neon(const uint8_t *bsrc, const uint8_t *osrc,
                              const uint8_t *msrc, uint8_t *dst,
                              ptrdiff_t blinesize, ptrdiff_t olinesize,
                              ptrdiff_t mlinesize, ptrdiff_t dlinesize,
                              int w, int h,
                              int half, int shift)
{
    if (w <= 0 || h <= 0)
        return;

    for (int y = 0; y < h; y++) {
        ff_maskedmerge8_line_neon(bsrc, osrc, msrc, dst, w);
        bsrc += blinesize;
        osrc += olinesize;
        msrc += mlinesize;
        dst  += dlinesize;
    }
}

#define MASKEDMERGE16_NEON_WRAP(depth)                                         \
static void maskedmerge16_d##depth##_neon(                                     \
    const uint8_t *bsrc, const uint8_t *osrc,                                  \
    const uint8_t *msrc, uint8_t *dst,                                         \
    ptrdiff_t blinesize, ptrdiff_t olinesize,                                  \
    ptrdiff_t mlinesize, ptrdiff_t dlinesize,                                  \
    int w, int h, int half, int shift)                                         \
{                                                                              \
    if (w <= 0 || h <= 0)                                                      \
        return;                                                                \
                                                                               \
    for (int y = 0; y < h; y++) {                                              \
        ff_maskedmerge16_d##depth##_line_neon(bsrc, osrc, msrc, dst, w);       \
        bsrc += blinesize;                                                     \
        osrc += olinesize;                                                     \
        msrc += mlinesize;                                                     \
        dst  += dlinesize;                                                     \
    }                                                                          \
}

MASKEDMERGE16_NEON_WRAP(9)
MASKEDMERGE16_NEON_WRAP(10)
MASKEDMERGE16_NEON_WRAP(12)
MASKEDMERGE16_NEON_WRAP(14)
MASKEDMERGE16_NEON_WRAP(16)

av_cold void ff_maskedmerge_init_aarch64(MaskedMergeContext *s)
{
    int cpu_flags = av_get_cpu_flags();

    if (!have_neon(cpu_flags))
        return;

    switch (s->depth) {
    case 8:
        s->maskedmerge = maskedmerge8_neon;
        break;
    case 9:
        s->maskedmerge = maskedmerge16_d9_neon;
        break;
    case 10:
        s->maskedmerge = maskedmerge16_d10_neon;
        break;
    case 12:
        s->maskedmerge = maskedmerge16_d12_neon;
        break;
    case 14:
        s->maskedmerge = maskedmerge16_d14_neon;
        break;
    case 16:
        s->maskedmerge = maskedmerge16_d16_neon;
        break;
    }
}
