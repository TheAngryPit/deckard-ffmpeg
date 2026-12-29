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
#include "libavfilter/maskedmerge.h"
#include "libavutil/mem_internal.h"

#define WIDTH    256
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

static void fill_edges(uint8_t *bsrc, uint8_t *osrc, uint8_t *msrc,
                       size_t bytes, int depth)
{
    const unsigned max  = (1U << depth) - 1;
    const unsigned half = max / 2;
    const unsigned vals[6] = { 0, 1, half, half + 1, max - 1, max };

    if (depth <= 8) {
        for (size_t i = 0; i < bytes; i++) {
            bsrc[i] = vals[i % 6];
            osrc[i] = vals[(i / 6) % 6];
            msrc[i] = vals[(i / 36) % 6];
        }
    } else {
        uint16_t *bp = (uint16_t *)bsrc;
        uint16_t *op = (uint16_t *)osrc;
        uint16_t *mp = (uint16_t *)msrc;
        for (size_t i = 0; i < bytes / 2; i++) {
            bp[i] = vals[i % 6];
            op[i] = vals[(i / 6) % 6];
            mp[i] = vals[(i / 36) % 6];
        }
    }
}

static void check_maskedmerge(int depth)
{
    static const int widths[] = {
        0, 1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 17, 23,
        31, 32, 33, 63, 64, 65, 127, 128, 255, 256
    };
    const int is16 = depth > 8;
    MaskedMergeContext s;

    LOCAL_ALIGNED_32(uint8_t, bsrc,    [BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, osrc,    [BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, msrc,    [BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, dst_ref, [BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, dst_new, [BUF_SIZE]);

    declare_func(void, const uint8_t *bsrc, const uint8_t *osrc,
                 const uint8_t *msrc, uint8_t *dst,
                 ptrdiff_t blinesize, ptrdiff_t olinesize,
                 ptrdiff_t mlinesize, ptrdiff_t dlinesize,
                 int w, int h, int half, int shift);

    memset(&s, 0, sizeof(s));
    s.depth = depth;
    s.max   = (1 << depth) - 1;
    s.half  = s.max / 2;
    ff_maskedmerge_init(&s);

    if (check_func(s.maskedmerge, "maskedmerge%d", depth)) {
        fill_random(bsrc, BUF_SIZE, depth);
        fill_random(osrc, BUF_SIZE, depth);
        fill_random(msrc, BUF_SIZE, depth);

        /* 1. Random data across all widths, unaligned offsets, and +/- strides */
        for (int ti = 0; ti < (int)FF_ARRAY_ELEMS(widths); ti++) {
            const int w = widths[ti];
            const int h = (ti & 1) ? 1 : HEIGHT;
            const int off = (ti & 7) << is16;
            const int neg = (ti & 2) && h > 1;
            const ptrdiff_t bs = neg ? -STRIDE : STRIDE;
            const ptrdiff_t os = neg ? -STRIDE : STRIDE;
            const ptrdiff_t ms = neg ? -STRIDE : STRIDE;
            const ptrdiff_t ds = neg ? -STRIDE : STRIDE;
            const ptrdiff_t base = (neg ? HEIGHT : 0) * STRIDE + off;

            memset(dst_ref, 0xAA, BUF_SIZE);
            memset(dst_new, 0xAA, BUF_SIZE);

            call_ref(bsrc + base, osrc + base, msrc + base, dst_ref + base,
                     bs, os, ms, ds, w, h, s.half, s.max);
            call_new(bsrc + base, osrc + base, msrc + base, dst_new + base,
                     bs, os, ms, ds, w, h, s.half, s.max);

            if (memcmp(dst_ref, dst_new, BUF_SIZE)) {
                fprintf(stderr, "maskedmerge%d mismatch w=%d h=%d off=%d neg=%d\n",
                        depth, w, h, off, neg);
                fail();
            }
        }

        /* 2. Zero-height safety guard */
        memset(dst_ref, 0xAA, BUF_SIZE);
        memset(dst_new, 0xAA, BUF_SIZE);
        call_ref(bsrc, osrc, msrc, dst_ref, STRIDE, STRIDE, STRIDE, STRIDE,
                 WIDTH, 0, s.half, s.max);
        call_new(bsrc, osrc, msrc, dst_new, STRIDE, STRIDE, STRIDE, STRIDE,
                 WIDTH, 0, s.half, s.max);
        if (memcmp(dst_ref, dst_new, BUF_SIZE)) {
            fprintf(stderr, "maskedmerge%d modified dst on h=0\n", depth);
            fail();
        }

        /* 3. Edge-value rounding & overflow stress (0, 1, half, half+1, max-1, max) */
        fill_edges(bsrc, osrc, msrc, BUF_SIZE, depth);
        memset(dst_ref, 0xAA, BUF_SIZE);
        memset(dst_new, 0xAA, BUF_SIZE);
        call_ref(bsrc, osrc, msrc, dst_ref, STRIDE, STRIDE, STRIDE, STRIDE,
                 217, 2, s.half, s.max);
        call_new(bsrc, osrc, msrc, dst_new, STRIDE, STRIDE, STRIDE, STRIDE,
                 217, 2, s.half, s.max);
        if (memcmp(dst_ref, dst_new, BUF_SIZE)) {
            fprintf(stderr, "maskedmerge%d edge-value mismatch\n", depth);
            fail();
        }

        bench_new(bsrc, osrc, msrc, dst_new, STRIDE, STRIDE, STRIDE, STRIDE,
                  WIDTH, HEIGHT, s.half, s.max);
    }
}

void checkasm_check_vf_maskedmerge(void)
{
    static const int depths[] = { 8, 9, 10, 12, 14, 16 };
    for (int i = 0; i < (int)FF_ARRAY_ELEMS(depths); i++) {
        check_maskedmerge(depths[i]);
        report("maskedmerge%d", depths[i]);
    }
}
