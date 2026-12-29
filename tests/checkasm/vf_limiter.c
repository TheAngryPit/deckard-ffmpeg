/*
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

#include <string.h>
#include "checkasm.h"
#include "libavfilter/limiter.h"
#include "libavutil/common.h"
#include "libavutil/mem_internal.h"

#define WIDTH    512
#define HEIGHT   4
#define STRIDE   (WIDTH * 2 + 64)
#define BUF_SIZE (STRIDE * (HEIGHT + 2))

static void fill_random(uint8_t *buf, size_t bytes, int depth)
{
    const unsigned mask = (1U << depth) - 1;
    if (depth <= 8) {
        for (size_t i = 0; i < bytes; i++)
            buf[i] = rnd() & mask;
    } else {
        uint16_t *p = (uint16_t *)buf;
        for (size_t i = 0; i < bytes / 2; i++)
            p[i] = rnd() & mask;
    }
}

static void check_limiter(int depth)
{
    static const int widths[] = {
        0, 1, 2, 3, 4, 7, 8, 9, 15, 16, 17, 31, 32, 33,
        63, 64, 65, 127, 128, 129, 255, 256, 512
    };
    const int is16 = depth > 8;
    const int full_range = (1 << depth) - 1;
    LimiterDSPContext dsp;

    LOCAL_ALIGNED_32(uint8_t, src,     [BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, dst_ref, [BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, dst_new, [BUF_SIZE]);

    declare_func(void, const uint8_t *src, uint8_t *dst,
                 ptrdiff_t slinesize, ptrdiff_t dlinesize,
                 int w, int h, int min, int max);

    ff_limiter_init(&dsp, depth);

    if (check_func(dsp.limiter, "limiter_%dbit", depth)) {
        fill_random(src, BUF_SIZE, depth);

        /* 1. Random ranges across odd widths, unaligned offsets, and +/- linesizes */
        for (int ti = 0; ti < (int)FF_ARRAY_ELEMS(widths); ti++) {
            const int w = widths[ti];
            const int h = (ti & 1) ? 1 : HEIGHT;
            const int off = (ti & 7) << is16;
            const int neg = (ti & 2) && h > 1;
            const ptrdiff_t ss = neg ? -STRIDE : STRIDE;
            const ptrdiff_t ds = neg ? -STRIDE : STRIDE;
            const ptrdiff_t base = (neg ? HEIGHT : 0) * STRIDE + off;
            const int a = rnd() & full_range;
            const int b = rnd() & full_range;
            const int lo = FFMIN(a, b);
            const int hi = FFMAX(a, b);

            memset(dst_ref, 0xAA, BUF_SIZE);
            memset(dst_new, 0xAA, BUF_SIZE);

            call_ref(src + base, dst_ref + base, ss, ds, w, h, lo, hi);
            call_new(src + base, dst_new + base, ss, ds, w, h, lo, hi);

            if (memcmp(dst_ref, dst_new, BUF_SIZE)) {
                fprintf(stderr, "limiter_%dbit mismatch w=%d h=%d off=%d neg=%d [%d,%d]\n",
                        depth, w, h, off, neg, lo, hi);
                fail();
            }
        }

        /* 2. Zero-height safety guard */
        memset(dst_ref, 0xAA, BUF_SIZE);
        memset(dst_new, 0xAA, BUF_SIZE);
        call_ref(src, dst_ref, STRIDE, STRIDE, WIDTH, 0, 0, full_range);
        call_new(src, dst_new, STRIDE, STRIDE, WIDTH, 0, 0, full_range);
        if (memcmp(dst_ref, dst_new, BUF_SIZE)) {
            fprintf(stderr, "limiter_%dbit modified dst on h=0\n", depth);
            fail();
        }

        /* 3. Broadcast legal range & extreme clamping + in-place (src == dst) */
        {
            const int ranges[][2] = {
                { 16 << (depth - 8), 235 << (depth - 8) },
                { 16 << (depth - 8), 240 << (depth - 8) },
                { 0, 0 },
                { full_range, full_range },
                { 0, full_range },
                { full_range / 2, full_range / 2 },
            };
            for (int ri = 0; ri < (int)FF_ARRAY_ELEMS(ranges); ri++) {
                memcpy(dst_ref, src, BUF_SIZE);
                memcpy(dst_new, src, BUF_SIZE);
                call_ref(dst_ref, dst_ref, STRIDE, STRIDE, 135, HEIGHT,
                         ranges[ri][0], ranges[ri][1]);
                call_new(dst_new, dst_new, STRIDE, STRIDE, 135, HEIGHT,
                         ranges[ri][0], ranges[ri][1]);
                if (memcmp(dst_ref, dst_new, BUF_SIZE)) {
                    fprintf(stderr, "limiter_%dbit inplace mismatch [%d,%d]\n",
                            depth, ranges[ri][0], ranges[ri][1]);
                    fail();
                }
            }
        }

        bench_new(src, dst_new, STRIDE, STRIDE, WIDTH, HEIGHT,
                  16 << (depth - 8), 235 << (depth - 8));
    }
}

void checkasm_check_vf_limiter(void)
{
    static const int depths[] = { 8, 10, 12, 16 };
    for (int i = 0; i < (int)FF_ARRAY_ELEMS(depths); i++) {
        check_limiter(depths[i]);
        report("limiter_%dbit", depths[i]);
    }
}
