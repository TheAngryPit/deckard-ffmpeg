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

#include <math.h>
#include <string.h>
#include "checkasm.h"
#include "libavfilter/ssim.h"
#include "libavutil/mem_internal.h"

#define MAX_BLOCKS 128
#define STRIDE     (MAX_BLOCKS * 4 + 64)
#define SUM_BUF_N  (MAX_BLOCKS + 16)

static void ssim_4x4_ref(const uint8_t *main_buf, ptrdiff_t main_stride,
                         const uint8_t *ref_buf, ptrdiff_t ref_stride,
                         int (*sums)[4], int width)
{
    for (int z = 0; z < width; z++) {
        uint32_t s1 = 0, s2 = 0, ss = 0, s12 = 0;
        for (int y = 0; y < 4; y++) {
            for (int x = 0; x < 4; x++) {
                int a = main_buf[x + y * main_stride];
                int b = ref_buf[x + y * ref_stride];
                s1  += a;
                s2  += b;
                ss  += a * a + b * b;
                s12 += a * b;
            }
        }
        sums[z][0] = s1;
        sums[z][1] = s2;
        sums[z][2] = ss;
        sums[z][3] = s12;
        main_buf += 4;
        ref_buf  += 4;
    }
}

static void check_ssim_4x4_line(SSIMDSPContext *dsp)
{
    static const int widths[] = {
        0, 1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 17, 31, 32, 64, 128
    };
    LOCAL_ALIGNED_32(uint8_t, buf, [8 * STRIDE]);
    LOCAL_ALIGNED_32(uint8_t, ref, [8 * STRIDE]);
    LOCAL_ALIGNED_32(int, sums_ref, [SUM_BUF_N * 4]);
    LOCAL_ALIGNED_32(int, sums_new, [SUM_BUF_N * 4]);

    declare_func(void, const uint8_t *buf, ptrdiff_t buf_stride,
                 const uint8_t *ref, ptrdiff_t ref_stride,
                 int (*sums)[4], int w);

    for (int i = 0; i < 8 * STRIDE; i++) {
        buf[i] = rnd() & 0xFF;
        ref[i] = rnd() & 0xFF;
    }

    if (check_func(dsp->ssim_4x4_line, "ssim_4x4_line")) {
        for (int ti = 0; ti < (int)FF_ARRAY_ELEMS(widths); ti++) {
            int w = widths[ti];
            int align = ti & 7;
            ptrdiff_t bs = (ti & 1) ? -STRIDE : STRIDE;
            ptrdiff_t rs = (ti & 2) ? -STRIDE : STRIDE;
            const uint8_t *bp = buf + 4 * STRIDE + align;
            const uint8_t *rp = ref + 4 * STRIDE + align;

            memset(sums_ref, 0x5A, sizeof(int) * SUM_BUF_N * 4);
            memset(sums_new, 0x5A, sizeof(int) * SUM_BUF_N * 4);

            call_ref(bp, bs, rp, rs, (int (*)[4])sums_ref, w);
            call_new(bp, bs, rp, rs, (int (*)[4])sums_new, w);

            if (w > 0 && memcmp(sums_ref, sums_new, (size_t)w * sizeof(int[4]))) {
                fprintf(stderr, "ssim_4x4_line mismatch at w=%d align=%d bs=%td rs=%td\n",
                        w, align, bs, rs);
                fail();
            }
            if (w == 0 && memcmp(sums_ref, sums_new, sizeof(int) * SUM_BUF_N * 4)) {
                fprintf(stderr, "ssim_4x4_line modified output buffer for w=0\n");
                fail();
            }
        }
        bench_new(buf, STRIDE, ref, STRIDE, (int (*)[4])sums_new, MAX_BLOCKS);
    }
}

static void check_ssim_end_line(SSIMDSPContext *dsp)
{
    static const int widths[] = {
        0, 1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 17, 31, 32, 64, 128
    };
    LOCAL_ALIGNED_32(uint8_t, buf, [8 * STRIDE]);
    LOCAL_ALIGNED_32(uint8_t, ref, [8 * STRIDE]);
    LOCAL_ALIGNED_32(int, sum0, [SUM_BUF_N * 4]);
    LOCAL_ALIGNED_32(int, sum1, [SUM_BUF_N * 4]);

    declare_func_float(double, const int (*sum0)[4], const int (*sum1)[4], int w);

    for (int i = 0; i < 8 * STRIDE; i++) {
        buf[i] = rnd() & 0xFF;
        ref[i] = rnd() & 0xFF;
    }

    memset(sum0, 0, sizeof(int) * SUM_BUF_N * 4);
    memset(sum1, 0, sizeof(int) * SUM_BUF_N * 4);
    ssim_4x4_ref(buf, STRIDE, ref, STRIDE, (int (*)[4])sum0, MAX_BLOCKS + 8);
    ssim_4x4_ref(buf + 4 * STRIDE, STRIDE, ref + 4 * STRIDE, STRIDE,
                 (int (*)[4])sum1, MAX_BLOCKS + 8);

    if (check_func(dsp->ssim_end_line, "ssim_end_line")) {
        for (int ti = 0; ti < (int)FF_ARRAY_ELEMS(widths); ti++) {
            int w = widths[ti];
            /* Test both 32-byte aligned (off=0) and 16-byte-only aligned (off=1) sum pointers */
            for (int off = 0; off <= 1; off++) {
                const int (*s0)[4] = (const int (*)[4])sum0 + off;
                const int (*s1)[4] = (const int (*)[4])sum1 + off;
                double r_ref = call_ref(s0, s1, w);
                double r_new = call_new(s0, s1, w);
                double eps = 1e-5 * FFMAX(1.0, fabs(r_ref));
                if ((w == 0 && r_new != 0.0) || fabs(r_ref - r_new) > eps || isnan(r_new)) {
                    fprintf(stderr, "ssim_end_line mismatch w=%d off=%d: %.10f != %.10f\n",
                            w, off, r_ref, r_new);
                    fail();
                }
            }
        }
        bench_new((const int (*)[4])sum0, (const int (*)[4])sum1, MAX_BLOCKS);
    }
}

void checkasm_check_vf_ssim(void)
{
    SSIMDSPContext dsp;
    ff_ssim_init(&dsp);

    check_ssim_4x4_line(&dsp);
    report("ssim_4x4_line");

    check_ssim_end_line(&dsp);
    report("ssim_end_line");
}
