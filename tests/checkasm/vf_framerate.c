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
#include "libavfilter/framerate.h"
#include "libavutil/mem_internal.h"

#define MAX_W    256
#define MAX_H    16
#define GUARD    64
#define STRIDE   (MAX_W * 2 + 128)
#define BUF_SIZE (GUARD + (MAX_H + 2) * STRIDE)

static void fill_plane(uint8_t *buf, int depth)
{
    const unsigned mask = (1U << depth) - 1;

    if (depth == 8) {
        for (int i = 0; i < BUF_SIZE; i++)
            buf[i] = (i < GUARD + 16) ? ((i & 1) ? 0 : 255) : (uint8_t)(rnd() & mask);
    } else {
        uint16_t *p = (uint16_t *)buf;
        int n = BUF_SIZE / 2;
        for (int i = 0; i < n; i++)
            p[i] = (i < (GUARD / 2) + 16) ? ((i & 1) ? 0 : (uint16_t)mask) : (uint16_t)(rnd() & mask);
    }
}

static void check_framerate(int depth)
{
    FrameRateContext s = { 0 };
    const int step = depth == 8 ? 1 : 2;
    const int fmax = 1 << (depth == 8 ? BLEND_FACTOR_DEPTH(8) : BLEND_FACTOR_DEPTH(16));
    const int half = fmax >> 1;

    static const int widths[] = {
        1, 2, 3, 5, 7, 8, 9, 15, 16, 17, 31, 32, 33,
        63, 64, 65, 127, 128, 255, 256
    };
    static const int heights[] = { 1, 2, 3, 7, 16 };
    int factors[4];

    factors[0] = 1;
    factors[1] = fmax - 1;
    factors[2] = half;
    factors[3] = 1 + (int)(rnd() % (uint32_t)(fmax - 1));

    LOCAL_ALIGNED_32(uint8_t, src1,    [BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, src2,    [BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, dst_ref, [BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, dst_new, [BUF_SIZE]);

    declare_func(void, const uint8_t *src1, ptrdiff_t src1_linesize,
                 const uint8_t *src2, ptrdiff_t src2_linesize,
                 uint8_t *dst, ptrdiff_t dst_linesize,
                 ptrdiff_t width, ptrdiff_t height,
                 int factor1, int factor2, int half);

    s.bitdepth = depth;
    ff_framerate_init(&s);

    fill_plane(src1, depth);
    fill_plane(src2, depth);

    if (check_func(s.blend, "blend_frames_%dbit", depth)) {
        /* 1. Sweep widths (including odd/tail widths), heights, unaligned offsets, and factors */
        for (int wi = 0; wi < (int)FF_ARRAY_ELEMS(widths); wi++) {
            int w_bytes = widths[wi] * step;
            int h = heights[(size_t)wi % FF_ARRAY_ELEMS(heights)];
            int off1 = (wi & 7) * step;
            int off2 = ((wi + 3) & 7) * step;
            int offd = ((wi + 5) & 7) * step;
            int f2 = factors[wi & 3];
            int f1 = fmax - f2;

            memset(dst_ref, 0xA5, BUF_SIZE);
            memset(dst_new, 0xA5, BUF_SIZE);

            call_ref(src1 + GUARD + off1, STRIDE, src2 + GUARD + off2, STRIDE,
                     dst_ref + GUARD + offd, STRIDE, w_bytes, h, f1, f2, half);
            call_new(src1 + GUARD + off1, STRIDE, src2 + GUARD + off2, STRIDE,
                     dst_new + GUARD + offd, STRIDE, w_bytes, h, f1, f2, half);

            if (memcmp(dst_ref, dst_new, (size_t)(GUARD + offd))) {
                fprintf(stderr, "framerate %dbit leading guard clobber w=%d h=%d\n",
                        depth, widths[wi], h);
                fail();
            }
            for (int y = 0; y < h; y++) {
                if (memcmp(dst_ref + GUARD + offd + (size_t)y * STRIDE,
                           dst_new + GUARD + offd + (size_t)y * STRIDE,
                           (size_t)w_bytes)) {
                    fprintf(stderr, "framerate %dbit mismatch w=%d h=%d y=%d f1=%d f2=%d\n",
                            depth, widths[wi], h, y, f1, f2);
                    fail();
                }
            }
#if ARCH_AARCH64
            if (memcmp(dst_ref, dst_new, BUF_SIZE)) {
                fprintf(stderr, "framerate %dbit trailing guard overwrite w=%d h=%d\n",
                        depth, widths[wi], h);
                fail();
            }
#endif
        }

        /* 2. All edge & random factors at full multi-row block + unequal & negative strides */
        for (int fi = 0; fi < (int)FF_ARRAY_ELEMS(factors); fi++) {
            int f2 = factors[fi];
            int f1 = fmax - f2;
            int h = MAX_H;
            int w_bytes = (MAX_W - 1) * step;
            ptrdiff_t s1_ls = (fi & 1) ? -STRIDE : STRIDE;
            ptrdiff_t s2_ls = (fi & 2) ? -STRIDE : STRIDE;
            ptrdiff_t d_ls  = (fi == 3) ? -STRIDE : STRIDE;
            const uint8_t *p1 = src1 + GUARD + (s1_ls < 0 ? (h - 1) * STRIDE : 0);
            const uint8_t *p2 = src2 + GUARD + (s2_ls < 0 ? (h - 1) * STRIDE : 0);
            uint8_t *dr = dst_ref + GUARD + (d_ls < 0 ? (h - 1) * STRIDE : 0);
            uint8_t *dn = dst_new + GUARD + (d_ls < 0 ? (h - 1) * STRIDE : 0);

            memset(dst_ref, 0x5A, BUF_SIZE);
            memset(dst_new, 0x5A, BUF_SIZE);

            call_ref(p1, s1_ls, p2, s2_ls, dr, d_ls, w_bytes, h, f1, f2, half);
            call_new(p1, s1_ls, p2, s2_ls, dn, d_ls, w_bytes, h, f1, f2, half);

            for (int y = 0; y < h; y++) {
                if (memcmp(dr + y * d_ls, dn + y * d_ls, (size_t)w_bytes)) {
                    fprintf(stderr, "framerate %dbit stride mismatch fi=%d y=%d f1=%d f2=%d\n",
                            depth, fi, y, f1, f2);
                    fail();
                }
            }
#if ARCH_AARCH64
            if (memcmp(dst_ref, dst_new, BUF_SIZE)) {
                fprintf(stderr, "framerate %dbit stride guard overwrite fi=%d\n", depth, fi);
                fail();
            }
#endif
        }

#if ARCH_AARCH64
        /* 3. ARM64 strict edge cases: factors (0, fmax)/(fmax, 0), half=0, w=0, h=0, odd byte width for 16-bit */
        {
            int extra_f[3][3];
            extra_f[0][0] = fmax; extra_f[0][1] = 0;    extra_f[0][2] = half;
            extra_f[1][0] = 0;    extra_f[1][1] = fmax; extra_f[1][2] = half;
            extra_f[2][0] = half; extra_f[2][1] = half; extra_f[2][2] = 0;
            for (int ei = 0; ei < 3; ei++) {
                int w_bytes = 75 * step;
                memset(dst_ref, 0x3C, BUF_SIZE);
                memset(dst_new, 0x3C, BUF_SIZE);
                call_ref(src1 + GUARD, STRIDE, src2 + GUARD, STRIDE,
                         dst_ref + GUARD, STRIDE, w_bytes, 5,
                         extra_f[ei][0], extra_f[ei][1], extra_f[ei][2]);
                call_new(src1 + GUARD, STRIDE, src2 + GUARD, STRIDE,
                         dst_new + GUARD, STRIDE, w_bytes, 5,
                         extra_f[ei][0], extra_f[ei][1], extra_f[ei][2]);
                if (memcmp(dst_ref, dst_new, BUF_SIZE)) {
                    fprintf(stderr, "framerate %dbit extra edge ei=%d mismatch\n", depth, ei);
                    fail();
                }
            }
            /* Zero width / zero height / odd 1-byte width for 16-bit */
            memset(dst_ref, 0x3C, BUF_SIZE);
            memset(dst_new, 0x3C, BUF_SIZE);
            call_ref(src1 + GUARD, STRIDE, src2 + GUARD, STRIDE,
                     dst_ref + GUARD, STRIDE, 0, 4, half, half, half);
            call_new(src1 + GUARD, STRIDE, src2 + GUARD, STRIDE,
                     dst_new + GUARD, STRIDE, 0, 4, half, half, half);
            call_ref(src1 + GUARD, STRIDE, src2 + GUARD, STRIDE,
                     dst_ref + GUARD, STRIDE, 32, 0, half, half, half);
            call_new(src1 + GUARD, STRIDE, src2 + GUARD, STRIDE,
                     dst_new + GUARD, STRIDE, 32, 0, half, half, half);
            if (step == 2) {
                call_ref(src1 + GUARD, STRIDE, src2 + GUARD, STRIDE,
                         dst_ref + GUARD, STRIDE, 1, 4, half, half, half);
                call_new(src1 + GUARD, STRIDE, src2 + GUARD, STRIDE,
                         dst_new + GUARD, STRIDE, 1, 4, half, half, half);
            }
            if (memcmp(dst_ref, dst_new, BUF_SIZE))
                fail();
        }
#endif

        bench_new(src1 + GUARD, STRIDE, src2 + GUARD, STRIDE,
                  dst_new + GUARD, STRIDE, MAX_W * step, MAX_H,
                  half, half, half);
    }
}

void checkasm_check_vf_framerate(void)
{
    static const int depths[] = { 8, 10, 12, 16 };

    for (int i = 0; i < (int)FF_ARRAY_ELEMS(depths); i++) {
        check_framerate(depths[i]);
        report("framerate_%dbit", depths[i]);
    }
}
