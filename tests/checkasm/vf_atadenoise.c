/*
 * Checkasm tests for atadenoise filter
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
#include <string.h>

#include "checkasm.h"
#include "libavfilter/atadenoise.h"
#include "libavutil/common.h"
#include "libavutil/mem.h"
#include "libavutil/mem_internal.h"

#define MAX_SIZE    129
#define MAX_W       512
#define CANARY_PAD  64
#define ROW_BYTES   ((MAX_W + CANARY_PAD) * 2)

static void fill_temporal_rows(uint8_t *pool, const uint8_t **srcf,
                               int size, int mid, int depth, int mode)
{
    const int bpc = depth > 8 ? 2 : 1;
    const int max_val = (1 << depth) - 1;
    const int noise_amp = FFMAX(1, (1 << depth) / 32);

    for (int f = 0; f < size; f++)
        srcf[f] = pool + (size_t)f * ROW_BYTES;

    if (mode == 0) {
        /* Realistic temporally coherent rows with mixed small/large deltas */
        if (bpc == 1) {
            uint8_t *center = pool + (size_t)mid * ROW_BYTES;
            for (int x = 0; x < MAX_W; x++)
                center[x] = rnd() & 0xFF;

            for (int f = 0; f < size; f++) {
                uint8_t *row;
                if (f == mid)
                    continue;
                row = pool + (size_t)f * ROW_BYTES;
                for (int x = 0; x < MAX_W; x++) {
                    if ((rnd() & 7) == 0) {
                        row[x] = rnd() & 0xFF;
                    } else {
                        int delta = (int)(rnd() % (2 * noise_amp + 1)) - noise_amp;
                        row[x] = av_clip_uint8((int)center[x] + delta);
                    }
                }
            }
        } else {
            uint16_t *center = (uint16_t *)(pool + (size_t)mid * ROW_BYTES);
            for (int x = 0; x < MAX_W; x++)
                center[x] = rnd() & max_val;

            for (int f = 0; f < size; f++) {
                uint16_t *row;
                if (f == mid)
                    continue;
                row = (uint16_t *)(pool + (size_t)f * ROW_BYTES);
                for (int x = 0; x < MAX_W; x++) {
                    if ((rnd() & 7) == 0) {
                        row[x] = rnd() & max_val;
                    } else {
                        int delta = (int)(rnd() % (2 * noise_amp + 1)) - noise_amp;
                        row[x] = av_clip((int)center[x] + delta, 0, max_val);
                    }
                }
            }
        }
    } else {
        /* Max-value & rounding overflow stress (sum = size * max_val > INT16_MAX in 8-bit) */
        for (int f = 0; f < size; f++) {
            if (bpc == 1) {
                uint8_t *row = pool + (size_t)f * ROW_BYTES;
                for (int x = 0; x < MAX_W; x++)
                    row[x] = (x & 1) ? (uint8_t)(max_val - (f & 1)) : (uint8_t)max_val;
            } else {
                uint16_t *row = (uint16_t *)(pool + (size_t)f * ROW_BYTES);
                for (int x = 0; x < MAX_W; x++)
                    row[x] = (x & 1) ? (uint16_t)(max_val - (f & 1)) : (uint16_t)max_val;
            }
        }
    }
}

static void check_filter_row(int depth, int algorithm)
{
    static const int sizes[] = { 3, 5, 9, 15, 33 };
    static const int widths[] = {
        0, 1, 2, 3, 7, 8, 9, 15, 16, 17,
        31, 32, 33, 63, 64, 65, 255, 256, 257, 512
    };
    static const char *const alg_names[] = { "parallel", "serial" };

    LOCAL_ALIGNED_32(uint8_t, dst_ref, [ROW_BYTES]);
    LOCAL_ALIGNED_32(uint8_t, dst_new, [ROW_BYTES]);
    const uint8_t *srcf[MAX_SIZE];
    float weights[MAX_SIZE];
    float sigma[4] = { INT16_MAX, INT16_MAX, INT16_MAX, INT16_MAX };
    ATADenoiseDSPContext dsp;
    const int bpc = depth > 8 ? 2 : 1;
    const int scale = 1 << depth;
    uint8_t *pool;

    declare_func(void, const uint8_t *src, uint8_t *dst,
                 const uint8_t **srcf, int w, int mid, int size,
                 int thra, int thrb, const float *weights);

    ff_atadenoise_init_dsp(&dsp, depth, algorithm, sigma);

    if (!check_func(dsp.filter_row[0], "filter_row_%dbit_%s", depth, alg_names[algorithm]))
        return;

    pool = av_mallocz((size_t)MAX_SIZE * ROW_BYTES);
    if (!pool) {
        fail();
        return;
    }

    for (int i = 0; i < MAX_SIZE; i++)
        weights[i] = 1.0f;

    /* 1. Multi-size, multi-threshold, multi-width tests (including odd & tiny widths) */
    for (size_t si = 0; si < FF_ARRAY_ELEMS(sizes); si++) {
        const int size = sizes[si];
        const int mid = size / 2;
        const int thra_cases[4] = {
            0,
            FFMAX(1, (int)(0.02f * scale) - 1),
            FFMAX(2, (int)(0.10f * scale) - 1),
            (int)(0.30f * scale) - 1,
        };
        const int thrb_cases[4] = {
            0,
            FFMAX(1, (int)(0.04f * scale) - 1),
            FFMAX(4, (int)(0.50f * scale) - 1),
            (int)(5.00f * scale) - 1,
        };

        fill_temporal_rows(pool, srcf, size, mid, depth, 0);

        for (int ti = 0; ti < 4; ti++) {
            const int thra = thra_cases[ti];
            const int thrb = thrb_cases[ti];

            for (size_t wi = 0; wi < FF_ARRAY_ELEMS(widths); wi++) {
                const int w = widths[wi];
                const int nbytes = w * bpc;

                memset(dst_ref, 0xAA, ROW_BYTES);
                memset(dst_new, 0xAA, ROW_BYTES);

                call_ref(srcf[mid], dst_ref, srcf, w, mid, size, thra, thrb, weights);
                call_new(srcf[mid], dst_new, srcf, w, mid, size, thra, thrb, weights);

                if (memcmp(dst_ref, dst_new, nbytes)) {
                    fail();
                    goto done;
                }
                for (int k = nbytes; k < nbytes + CANARY_PAD; k++) {
                    if (dst_new[k] != 0xAA) {
                        fail();
                        goto done;
                    }
                }
            }
        }
    }

    /* 2. Max window (size=129) sum overflow & exact division rounding check */
    {
        const int size = MAX_SIZE;
        const int mid = size / 2;
        const int thra = FFMAX(4, (int)(0.05f * scale));
        const int thrb = FFMAX(16, (int)(0.50f * scale));

        fill_temporal_rows(pool, srcf, size, mid, depth, 1);

        for (size_t wi = 0; wi < FF_ARRAY_ELEMS(widths); wi++) {
            const int w = widths[wi];
            const int nbytes = w * bpc;

            memset(dst_ref, 0xAA, ROW_BYTES);
            memset(dst_new, 0xAA, ROW_BYTES);

            call_ref(srcf[mid], dst_ref, srcf, w, mid, size, thra, thrb, weights);
            call_new(srcf[mid], dst_new, srcf, w, mid, size, thra, thrb, weights);

            if (memcmp(dst_ref, dst_new, nbytes)) {
                fail();
                goto done;
            }
            for (int k = nbytes; k < nbytes + CANARY_PAD; k++) {
                if (dst_new[k] != 0xAA) {
                    fail();
                    goto done;
                }
            }
        }
    }

    /* 3. Benchmark default window (size=9, w=512) */
    {
        const int size = 9;
        const int mid = size / 2;
        const int thra = FFMAX(1, (int)(0.02f * scale) - 1);
        const int thrb = FFMAX(1, (int)(0.04f * scale) - 1);

        fill_temporal_rows(pool, srcf, size, mid, depth, 0);
        bench_new(srcf[mid], dst_new, srcf, MAX_W, mid, size, thra, thrb, weights);
    }

done:
    av_free(pool);
}

void checkasm_check_vf_atadenoise(void)
{
    static const int depths[] = { 8, 10, 12, 16 };

    for (size_t i = 0; i < FF_ARRAY_ELEMS(depths); i++) {
        check_filter_row(depths[i], PARALLEL);
        report("atadenoise_%dbit_parallel", depths[i]);

        check_filter_row(depths[i], SERIAL);
        report("atadenoise_%dbit_serial", depths[i]);
    }
}
