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
#include "libavfilter/psnr.h"
#include "libavutil/mem.h"
#include "libavutil/mem_internal.h"

#define MAX_W 512

static void check_psnr(int depth)
{
    PSNRDSPContext dsp;
    const int is16 = depth > 8;
    const unsigned mask = (1U << depth) - 1;
    static const int widths[] = {
        0, 1, 2, 7, 8, 15, 16, 17, 31, 32, 33,
        63, 64, 65, 127, 128, 129, 255, 256, 512
    };

    LOCAL_ALIGNED_32(uint8_t, buf, [(MAX_W + 32) * 2]);
    LOCAL_ALIGNED_32(uint8_t, ref, [(MAX_W + 32) * 2]);

    declare_func(uint64_t, const uint8_t *buf, const uint8_t *ref, int w);

    ff_psnr_init(&dsp, depth);

    if (check_func(dsp.sse_line, "sse_line_%dbit", depth)) {
        /* 1. Random data across all widths & unaligned offsets */
        for (int ti = 0; ti < (int)FF_ARRAY_ELEMS(widths); ti++) {
            int w = widths[ti];
            int align = (ti & 7) << is16;

            if (!is16) {
                for (int i = 0; i < MAX_W + 32; i++) {
                    buf[i] = rnd() & mask;
                    ref[i] = rnd() & mask;
                }
            } else {
                uint16_t *buf16 = (uint16_t *)buf;
                uint16_t *ref16 = (uint16_t *)ref;
                for (int i = 0; i < MAX_W + 32; i++) {
                    buf16[i] = rnd() & mask;
                    ref16[i] = rnd() & mask;
                }
            }

            uint64_t r_ref = call_ref(buf + align, ref + align, w);
            uint64_t r_new = call_new(buf + align, ref + align, w);
            if (r_ref != r_new) {
                fprintf(stderr, "psnr %dbit random w=%d align=%d: %llu != %llu\n",
                        depth, w, align,
                        (unsigned long long)r_ref, (unsigned long long)r_new);
                fail();
            }
        }

        /* 2. Max-diff overflow regression (catches 15-bit paddd & 16-bit signed diff bugs) */
        if (!is16) {
            memset(buf, 0, MAX_W + 32);
            memset(ref, mask, MAX_W + 32);
        } else {
            uint16_t *buf16 = (uint16_t *)buf;
            uint16_t *ref16 = (uint16_t *)ref;
            for (int i = 0; i < MAX_W + 32; i++) {
                buf16[i] = (i & 1) ? 0 : mask;
                ref16[i] = (i & 1) ? mask : 0;
            }
        }
        for (int ti = 0; ti < (int)FF_ARRAY_ELEMS(widths); ti++) {
            int w = widths[ti];
            uint64_t r_ref = call_ref(buf, ref, w);
            uint64_t r_new = call_new(buf, ref, w);
            if (r_ref != r_new) {
                fprintf(stderr, "psnr %dbit maxdiff w=%d: %llu != %llu\n",
                        depth, w,
                        (unsigned long long)r_ref, (unsigned long long)r_new);
                fail();
            }
        }

        /* 3. Wide 8-bit line 64-bit accumulator overflow check (> UINT32_MAX) */
        if (depth == 8) {
            const int wide_w = 70000;
            uint8_t *wbuf = av_malloc(wide_w);
            uint8_t *wref = av_malloc(wide_w);
            if (wbuf && wref) {
                memset(wbuf, 0, wide_w);
                memset(wref, 255, wide_w);
                uint64_t r_ref = call_ref(wbuf, wref, wide_w);
                uint64_t r_new = call_new(wbuf, wref, wide_w);
                if (r_ref != r_new) {
                    fprintf(stderr, "psnr 8bit wide w=%d: %llu != %llu\n",
                            wide_w,
                            (unsigned long long)r_ref, (unsigned long long)r_new);
                    fail();
                }
            }
            av_free(wbuf);
            av_free(wref);
        }

        bench_new(buf, ref, MAX_W);
    }
}

void checkasm_check_vf_psnr(void)
{
    static const int depths[] = { 8, 10, 12, 14, 15, 16 };
    for (int i = 0; i < (int)FF_ARRAY_ELEMS(depths); i++) {
        check_psnr(depths[i]);
        report("psnr_%dbit", depths[i]);
    }
}
