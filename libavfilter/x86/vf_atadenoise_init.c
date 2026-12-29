/*
 * Copyright (C) 2019 Paul B Mahol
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
#include "libavutil/common.h"
#include "libavutil/cpu.h"
#include "libavutil/x86/cpu.h"
#include "libavfilter/atadenoise.h"

void ff_atadenoise_filter_row8_sse4(const uint8_t *src, uint8_t *dst,
                                    const uint8_t **srcf,
                                    int w, int mid, int size,
                                    int thra, int thrb, const float *weights);

void ff_atadenoise_filter_row8_serial_sse4(const uint8_t *src, uint8_t *dst,
                                           const uint8_t **srcf,
                                           int w, int mid, int size,
                                           int thra, int thrb, const float *weights);

#if ARCH_X86_64
/*
 * The SSE4 assembly kernels process fixed 8-byte chunks via movq without tail
 * handling, assume mid == size - 1 - mid >= 1, and use signed 16-bit compares
 * (pcmpgtw) for thra/thrb. Guard the fast path to w & ~7 and valid parameters
 * and handle any tail safely in scalar C to prevent OOB reads/writes.
 */
static void filter_row8_sse4(const uint8_t *src, uint8_t *dst,
                             const uint8_t **srcf,
                             int w, int mid, int size,
                             int thra, int thrb, const float *weights)
{
    int x = 0;

    if (w >= 8 && size <= 129 && mid > 0 && mid < size - 1 &&
        (size - 1 - mid) == mid &&
        (unsigned)thra <= INT16_MAX && (unsigned)thrb <= INT16_MAX) {
        int w8 = w & ~7;
        ff_atadenoise_filter_row8_sse4(src, dst, srcf, w8, mid, size,
                                       thra, thrb, weights);
        x = w8;
    }

    for (; x < w; x++) {
        const int srcx = src[x];
        unsigned lsumdiff = 0, rsumdiff = 0;
        unsigned sum = srcx;
        int l = 0, r = 0;

        for (int j = mid - 1, i = mid + 1; j >= 0 && i < size; j--, i++) {
            int srcjx = srcf[j][x];
            unsigned ldiff = FFABS(srcx - srcjx);
            lsumdiff += ldiff;
            if (ldiff > (unsigned)thra || lsumdiff > (unsigned)thrb)
                break;
            l++;
            sum += srcjx;

            int srcix = srcf[i][x];
            unsigned rdiff = FFABS(srcx - srcix);
            rsumdiff += rdiff;
            if (rdiff > (unsigned)thra || rsumdiff > (unsigned)thrb)
                break;
            r++;
            sum += srcix;
        }

        dst[x] = (sum + ((r + l + 1) >> 1)) / (r + l + 1);
    }
}

static void filter_row8_serial_sse4(const uint8_t *src, uint8_t *dst,
                                    const uint8_t **srcf,
                                    int w, int mid, int size,
                                    int thra, int thrb, const float *weights)
{
    int x = 0;

    if (w >= 8 && size <= 129 && mid > 0 && mid < size - 1 &&
        (unsigned)thra <= INT16_MAX && (unsigned)thrb <= INT16_MAX) {
        int w8 = w & ~7;
        ff_atadenoise_filter_row8_serial_sse4(src, dst, srcf, w8, mid, size,
                                              thra, thrb, weights);
        x = w8;
    }

    for (; x < w; x++) {
        const int srcx = src[x];
        unsigned lsumdiff = 0, rsumdiff = 0;
        unsigned sum = srcx;
        int l = 0, r = 0;

        for (int j = mid - 1; j >= 0; j--) {
            int srcjx = srcf[j][x];
            unsigned ldiff = FFABS(srcx - srcjx);
            lsumdiff += ldiff;
            if (ldiff > (unsigned)thra || lsumdiff > (unsigned)thrb)
                break;
            l++;
            sum += srcjx;
        }

        for (int i = mid + 1; i < size; i++) {
            int srcix = srcf[i][x];
            unsigned rdiff = FFABS(srcx - srcix);
            rsumdiff += rdiff;
            if (rdiff > (unsigned)thra || rsumdiff > (unsigned)thrb)
                break;
            r++;
            sum += srcix;
        }

        dst[x] = (sum + ((r + l + 1) >> 1)) / (r + l + 1);
    }
}
#endif

av_cold void ff_atadenoise_init_x86(ATADenoiseDSPContext *dsp, int depth, int algorithm, const float *sigma)
{
#if ARCH_X86_64
    int cpu_flags = av_get_cpu_flags();

    for (int p = 0; p < 4; p++) {
        if (EXTERNAL_SSE4(cpu_flags) && depth <= 8 && algorithm == PARALLEL && sigma[p] == INT16_MAX) {
            dsp->filter_row[p] = filter_row8_sse4;
        }

        if (EXTERNAL_SSE4(cpu_flags) && depth <= 8 && algorithm == SERIAL && sigma[p] == INT16_MAX) {
            dsp->filter_row[p] = filter_row8_serial_sse4;
        }
    }
#endif
}
