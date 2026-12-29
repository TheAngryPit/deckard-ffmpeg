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
#include "libavfilter/gradfun.h"
#include "libavutil/mem_internal.h"

#define FILTER_MAX_W 512
#define FILTER_BUF_W (FILTER_MAX_W + 64)
#define BLUR_MAX_W   256
#define BLUR_BUF_N   (BLUR_MAX_W + 32)
#define SRC_STRIDE   (BLUR_MAX_W * 2 + 64)

DECLARE_ALIGNED(16, static const uint16_t, gradfun_dither)[8][8] = {
    { 0x00, 0x60, 0x18, 0x78, 0x06, 0x66, 0x1E, 0x7E },
    { 0x40, 0x20, 0x58, 0x38, 0x46, 0x26, 0x5E, 0x3E },
    { 0x10, 0x70, 0x08, 0x68, 0x16, 0x76, 0x0E, 0x6E },
    { 0x50, 0x30, 0x48, 0x28, 0x56, 0x36, 0x4E, 0x2E },
    { 0x04, 0x64, 0x1C, 0x7C, 0x02, 0x62, 0x1A, 0x7A },
    { 0x44, 0x24, 0x5C, 0x3C, 0x42, 0x22, 0x5A, 0x3A },
    { 0x14, 0x74, 0x0C, 0x6C, 0x12, 0x72, 0x0A, 0x6A },
    { 0x54, 0x34, 0x4C, 0x2C, 0x52, 0x32, 0x4A, 0x2A },
};

static void check_filter_line(GradFunContext *gf)
{
    static const int widths[] = {
        0, 1, 2, 3, 5, 7, 8, 9, 15, 16, 17, 23, 24,
        31, 32, 33, 63, 64, 65, 127, 128, 255, 256, 512
    };
    static const int thresholds[] = {
        512, 768, 1000, 1024, 4096, 27306, 64250
    };

    LOCAL_ALIGNED_32(uint8_t,  src,     [FILTER_BUF_W]);
    LOCAL_ALIGNED_32(uint8_t,  dst_ref, [FILTER_BUF_W]);
    LOCAL_ALIGNED_32(uint8_t,  dst_new, [FILTER_BUF_W]);
    LOCAL_ALIGNED_32(uint16_t, dc,      [FILTER_BUF_W / 2 + 16]);

    declare_func(void, uint8_t *dst, const uint8_t *src, const uint16_t *dc,
                 int width, int thresh, const uint16_t *dithers);

    if (check_func(gf->filter_line, "filter_line")) {
        for (int i = 0; i < FILTER_BUF_W; i++)
            src[i] = rnd() & 0xFF;
        for (int i = 0; i < FILTER_BUF_W / 2 + 16; i++)
            dc[i] = rnd() % (255 * 128 + 1);

        /* 1. Random inputs across widths, odd tails, unaligned offsets, and full thresh range */
        for (int ti = 0; ti < (int)FF_ARRAY_ELEMS(widths); ti++) {
            const int w = widths[ti];
            const int off = ti & 7;
            const int dc_off = ti & 3;
            const int thresh = thresholds[ti % FF_ARRAY_ELEMS(thresholds)];
            const uint16_t *dith = gradfun_dither[ti & 7];

            memset(dst_ref, 0xAA, FILTER_BUF_W);
            memset(dst_new, 0xAA, FILTER_BUF_W);

            call_ref(dst_ref + off, src + off, dc + dc_off, w, thresh, dith);
            call_new(dst_new + off, src + off, dc + dc_off, w, thresh, dith);

            if (memcmp(dst_ref, dst_new, FILTER_BUF_W)) {
                fprintf(stderr, "gradfun filter_line mismatch w=%d off=%d thresh=%d\n",
                        w, off, thresh);
                fail();
            }
        }

        /* 2. Extreme delta & high-strength (thresh=512..1000) overflow regression */
        for (int i = 0; i < FILTER_BUF_W; i++)
            src[i] = (i & 1) ? 255 : 0;
        for (int i = 0; i < FILTER_BUF_W / 2 + 16; i++)
            dc[i] = (i & 1) ? 0 : (255 << 7);

        for (int ti = 0; ti < (int)FF_ARRAY_ELEMS(thresholds); ti++) {
            const int thresh = thresholds[ti];
            memset(dst_ref, 0xAA, FILTER_BUF_W);
            memset(dst_new, 0xAA, FILTER_BUF_W);
            call_ref(dst_ref, src, dc, 69, thresh, gradfun_dither[ti & 7]);
            call_new(dst_new, src, dc, 69, thresh, gradfun_dither[ti & 7]);
            if (memcmp(dst_ref, dst_new, FILTER_BUF_W)) {
                fprintf(stderr, "gradfun filter_line extreme mismatch thresh=%d\n", thresh);
                fail();
            }
        }

        bench_new(dst_new, src, dc, FILTER_MAX_W, 27306, gradfun_dither[0]);
    }
}

static void check_blur_line(GradFunContext *gf)
{
    static const int widths[] = {
        0, 1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 17,
        31, 32, 33, 63, 64, 65, 127, 128, 255, 256
    };

    LOCAL_ALIGNED_32(uint16_t, dc_ref,   [BLUR_BUF_N]);
    LOCAL_ALIGNED_32(uint16_t, dc_new,   [BLUR_BUF_N]);
    LOCAL_ALIGNED_32(uint16_t, buf_init, [BLUR_BUF_N]);
    LOCAL_ALIGNED_32(uint16_t, buf_ref,  [BLUR_BUF_N]);
    LOCAL_ALIGNED_32(uint16_t, buf_new,  [BLUR_BUF_N]);
    LOCAL_ALIGNED_32(uint16_t, buf1,     [BLUR_BUF_N]);
    LOCAL_ALIGNED_32(uint8_t,  src,      [SRC_STRIDE * 4]);

    declare_func(void, uint16_t *dc, uint16_t *buf, const uint16_t *buf1,
                 const uint8_t *src, int src_linesize, int width);

    if (check_func(gf->blur_line, "blur_line")) {
        for (int i = 0; i < SRC_STRIDE * 4; i++)
            src[i] = rnd() & 0xFF;
        for (int i = 0; i < BLUR_BUF_N; i++) {
            buf_init[i] = (i & 3) ? (rnd() & 0xFFFF) : (0xFF00 | (rnd() & 0xFF));
            buf1[i]     = (i & 3) ? (rnd() & 0xFFFF) : (0xFF00 | (rnd() & 0xFF));
        }

        /* Test 16B-aligned src (x86 movdqa), unaligned src/stride (x86 movdqu), and +/- strides */
        for (int ti = 0; ti < (int)FF_ARRAY_ELEMS(widths); ti++) {
            const int w = widths[ti];
            int src_off, stride;
            switch (ti & 3) {
            case 0:  src_off = 0; stride =  SRC_STRIDE;       break; /* aligned + */
            case 1:  src_off = 3; stride =  SRC_STRIDE + 5;   break; /* unaligned + */
            case 2:  src_off = 0; stride = -SRC_STRIDE;       break; /* aligned - */
            default: src_off = 7; stride = -(SRC_STRIDE + 3); break; /* unaligned - */
            }
            const uint8_t *sp = src + 2 * SRC_STRIDE + src_off;

            memcpy(buf_ref, buf_init, sizeof(uint16_t) * BLUR_BUF_N);
            memcpy(buf_new, buf_init, sizeof(uint16_t) * BLUR_BUF_N);
            memset(dc_ref, 0xAA, sizeof(uint16_t) * BLUR_BUF_N);
            memset(dc_new, 0xAA, sizeof(uint16_t) * BLUR_BUF_N);

            call_ref(dc_ref, buf_ref, buf1, sp, stride, w);
            call_new(dc_new, buf_new, buf1, sp, stride, w);

            if (memcmp(dc_ref, dc_new, sizeof(uint16_t) * BLUR_BUF_N) ||
                memcmp(buf_ref, buf_new, sizeof(uint16_t) * BLUR_BUF_N)) {
                fprintf(stderr, "gradfun blur_line mismatch w=%d src_off=%d stride=%d\n",
                        w, src_off, stride);
                fail();
            }
        }

        bench_new(dc_new, buf_new, buf1, src, SRC_STRIDE, BLUR_MAX_W);
    }
}

void checkasm_check_vf_gradfun(void)
{
    GradFunContext gf;
    memset(&gf, 0, sizeof(gf));
    ff_gradfun_init(&gf);

    check_filter_line(&gf);
    report("filter_line");

    check_blur_line(&gf);
    report("blur_line");
}
