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
#include "libavfilter/maskedclamp.h"
#include "libavutil/mem_internal.h"

#define MAX_W    512
#define BUF_SIZE ((MAX_W + 64) * 2)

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

static void check_maskedclamp(int depth)
{
    static const int widths[] = {
        0, 1, 2, 3, 4, 7, 8, 9, 15, 16, 17, 31, 32, 33,
        63, 64, 65, 127, 128, 129, 255, 256, 512
    };
    const int is16 = depth > 8;
    const int max = (1 << depth) - 1;
    MaskedClampDSPContext dsp;

    LOCAL_ALIGNED_32(uint8_t, bsrc,      [BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, darksrc,   [BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, brightsrc, [BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, dst_ref,   [BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, dst_new,   [BUF_SIZE]);

    declare_func(void, const uint8_t *bsrc, uint8_t *dst,
                 const uint8_t *darksrc, const uint8_t *brightsrc,
                 int w, int undershoot, int overshoot);

    ff_maskedclamp_init(&dsp, depth);

    if (check_func(dsp.maskedclamp, "maskedclamp%d", depth)) {
        fill_random(bsrc,      BUF_SIZE, depth);
        fill_random(darksrc,   BUF_SIZE, depth);
        fill_random(brightsrc, BUF_SIZE, depth);

        /* 1. Random data across all widths, odd tails, and unaligned pointers */
        for (int ti = 0; ti < (int)FF_ARRAY_ELEMS(widths); ti++) {
            const int w = widths[ti];
            const int off = (ti & 7) << is16;
            const int undershoot = rnd() & max;
            const int overshoot  = rnd() & max;

            memset(dst_ref, 0xAA, BUF_SIZE);
            memset(dst_new, 0xAA, BUF_SIZE);

            call_ref(bsrc + off, dst_ref + off, darksrc + off, brightsrc + off,
                     w, undershoot, overshoot);
            call_new(bsrc + off, dst_new + off, darksrc + off, brightsrc + off,
                     w, undershoot, overshoot);

            if (memcmp(dst_ref, dst_new, BUF_SIZE)) {
                fprintf(stderr, "maskedclamp%d mismatch w=%d off=%d u=%d o=%d\n",
                        depth, w, off, undershoot, overshoot);
                fail();
            }
        }

        /* 2. Edge undershoot/overshoot combinations including dark > bright inversions */
        {
            const int edges[][2] = {
                { 0, 0 },
                { 0, max },
                { max, 0 },
                { max, max },
                { 1, 1 },
                { max / 2, max / 2 },
            };
            const unsigned vals[5] = { 0, 1, (unsigned)(max / 2), (unsigned)(max - 1), (unsigned)max };
            if (!is16) {
                for (int i = 0; i < MAX_W; i++) {
                    bsrc[i]      = vals[i % 5];
                    darksrc[i]   = vals[(i / 5) % 5];
                    brightsrc[i] = vals[(i / 25) % 5];
                }
            } else {
                uint16_t *bp  = (uint16_t *)bsrc;
                uint16_t *dp  = (uint16_t *)darksrc;
                uint16_t *brp = (uint16_t *)brightsrc;
                for (int i = 0; i < MAX_W; i++) {
                    bp[i]  = vals[i % 5];
                    dp[i]  = vals[(i / 5) % 5];
                    brp[i] = vals[(i / 25) % 5];
                }
            }
            for (int ei = 0; ei < (int)FF_ARRAY_ELEMS(edges); ei++) {
                memset(dst_ref, 0xAA, BUF_SIZE);
                memset(dst_new, 0xAA, BUF_SIZE);
                call_ref(bsrc, dst_ref, darksrc, brightsrc, 131,
                         edges[ei][0], edges[ei][1]);
                call_new(bsrc, dst_new, darksrc, brightsrc, 131,
                         edges[ei][0], edges[ei][1]);
                if (memcmp(dst_ref, dst_new, BUF_SIZE)) {
                    fprintf(stderr, "maskedclamp%d edge mismatch u=%d o=%d\n",
                            depth, edges[ei][0], edges[ei][1]);
                    fail();
                }
            }
        }

        bench_new(bsrc, dst_new, darksrc, brightsrc, MAX_W, max / 8, max / 8);
    }
}

void checkasm_check_vf_maskedclamp(void)
{
    static const int depths[] = { 8, 10, 12, 16 };
    for (int i = 0; i < (int)FF_ARRAY_ELEMS(depths); i++) {
        check_maskedclamp(depths[i]);
        report("maskedclamp%d", depths[i]);
    }
}
