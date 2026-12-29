/*
 * This file is part of FFmpeg.
 *
 * FFmpeg is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 *
 * FFmpeg is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License along
 * with FFmpeg; if not, write to the Free Software Foundation, Inc.,
 * 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
 */

#include <stdlib.h>
#include <string.h>
#include "config_components.h"
#include "checkasm.h"
#include "libavfilter/avfilter.h"
#include "libavfilter/convolution.h"
#include "libavutil/intreadwrite.h"
#include "libavutil/mem_internal.h"

#define MAX_W       512
#define SRC_WIDTH   (MAX_W + 2)
#define SRC_HEIGHT  8
#define SRC_STRIDE  544
#define CANARY_PAD  64
#define DST_BUF_SZ  ((MAX_W + CANARY_PAD) * 2)

static const int test_widths[] = {
    0, 1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 17,
    31, 32, 33, 63, 64, 65, 255, 256, 510, 511, 512
};

static void fill_src(uint8_t *buf, int depth)
{
    const int bpc = depth > 8 ? 2 : 1;
    const unsigned mask = (1U << depth) - 1;
    const int stride = SRC_STRIDE * bpc;

    for (int y = 0; y < SRC_HEIGHT; y++) {
        if (bpc == 1) {
            uint8_t *row = buf + y * stride;
            for (int x = 0; x < SRC_WIDTH; x++)
                row[x] = rnd() & 0xFF;
        } else {
            uint16_t *row = (uint16_t *)(buf + y * stride);
            for (int x = 0; x < SRC_WIDTH; x++)
                row[x] = rnd() & mask;
        }
    }
}

static int compare_dst(const uint8_t *ref, const uint8_t *newp,
                       int w, int bpc, int max_diff)
{
    const int nbytes = w * bpc;

    if (max_diff == 0) {
        if (memcmp(ref, newp, nbytes))
            return 1;
    } else if (bpc == 2) {
        const uint16_t *r16 = (const uint16_t *)ref;
        const uint16_t *n16 = (const uint16_t *)newp;
        for (int x = 0; x < w; x++) {
            if (abs((int)r16[x] - (int)n16[x]) > max_diff)
                return 1;
        }
    } else {
        for (int x = 0; x < w; x++) {
            if (abs((int)ref[x] - (int)newp[x]) > max_diff)
                return 1;
        }
    }

    /* Verify canary guard bytes past width are untouched */
    for (int k = nbytes; k < nbytes + CANARY_PAD; k++) {
        if (newp[k] != 0xAA)
            return 1;
    }
    return 0;
}

static void check_edge_filter(ConvolutionContext *s, int depth,
                              const char *name, int max_diff)
{
    LOCAL_ALIGNED_32(uint8_t, src,     [SRC_HEIGHT * SRC_STRIDE * 2]);
    LOCAL_ALIGNED_32(uint8_t, dst_ref, [DST_BUF_SZ]);
    LOCAL_ALIGNED_32(uint8_t, dst_new, [DST_BUF_SZ]);
    const int bpc = depth > 8 ? 2 : 1;
    const int peak = (1 << depth) - 1;
    const int stride = SRC_STRIDE * bpc;
    const uint8_t *c[49];

    static const struct {
        float scale;
        float delta;
    } params[] = {
        { 2.0f,   10.0f },
        { 1.0f,    0.0f },
        { 0.5f,  -30.0f },
        { 0.25f, 200.0f },
        { 0.0f,   42.0f },
    };

    declare_func(void, uint8_t *dst, int width, float scale, float delta,
                 const int *const matrix, const uint8_t *c[], int peak,
                 int radius, int dstride, int stride, int size);

    fill_src(src, depth);

    if (check_func(s->filter[0], "%s_%dbit", name, depth)) {
        for (size_t pi = 0; pi < FF_ARRAY_ELEMS(params); pi++) {
            const float scale = params[pi].scale;
            const float delta = params[pi].delta;

            for (size_t wi = 0; wi < FF_ARRAY_ELEMS(test_widths); wi++) {
                const int w = test_widths[wi];
                const int y = (int)((pi + wi) % SRC_HEIGHT);

                s->setup[0](1, c, src, stride, 1, SRC_WIDTH, y, SRC_HEIGHT, bpc);
                memset(dst_ref, 0xAA, DST_BUF_SZ);
                memset(dst_new, 0xAA, DST_BUF_SZ);

                call_ref(dst_ref, w, scale, delta, NULL, c, peak, 1, stride, stride, 1);
                call_new(dst_new, w, scale, delta, NULL, c, peak, 1, stride, stride, 1);

                if (compare_dst(dst_ref, dst_new, w, bpc, max_diff)) {
                    fail();
                    break;
                }
            }
        }

        s->setup[0](1, c, src, stride, 1, SRC_WIDTH, 1, SRC_HEIGHT, bpc);
        bench_new(dst_new, MAX_W, 2.0f, 10.0f, NULL, c, peak, 1, stride, stride, 1);
    }
}

static void check_sobel(int depth)
{
    ConvolutionContext s;
    memset(&s, 0, sizeof(s));
    s.scale = 2.0f;
    s.delta = 10.0f;
    s.depth = depth;
    s.nb_planes = 3;
    s.planes = 15;
    ff_sobel_init(&s, s.depth, s.nb_planes);

    /* 8/10/12-bit are bit-exact; 16-bit allows <=1 for FMA contraction variance at -O0 */
    check_edge_filter(&s, depth, "sobel", depth >= 16 ? 1 : 0);
}

#if CONFIG_CONVOLUTION_FILTER
static void check_convolution_3x3(int depth)
{
    LOCAL_ALIGNED_32(uint8_t, src,     [SRC_HEIGHT * SRC_STRIDE * 2]);
    LOCAL_ALIGNED_32(uint8_t, dst_ref, [DST_BUF_SZ]);
    LOCAL_ALIGNED_32(uint8_t, dst_new, [DST_BUF_SZ]);
    const int bpc = depth > 8 ? 2 : 1;
    const int peak = (1 << depth) - 1;
    const int stride = SRC_STRIDE * bpc;
    const uint8_t *c[49];
    ConvolutionContext s;

    static const struct {
        int matrix[9];
        float rdiv;
        float bias;
        int only_8bit;
    } cases[] = {
        { {  1,  2,  1,  2,  4,  2,  1,  2,  1 }, 1.0f / 16.0f,    0.0f, 0 },
        { {  1,  1,  1,  1,  1,  1,  1,  1,  1 }, 1.0f / 9.0f,     0.0f, 0 },
        { {  1,  1,  1,  1,  1,  1,  1,  1,  1 }, 1.0f / 9.0f,   128.0f, 1 },
        { {  0, -1,  0, -1,  5, -1,  0, -1,  0 }, 1.0f,            0.0f, 0 },
        { { -2, -1,  0, -1,  1,  1,  0,  1,  2 }, 1.0f,          128.0f, 0 },
        { { -1, -1, -1, -1,  8, -1, -1, -1, -1 }, 0.5f,          -20.0f, 0 },
        { { 50000, -40000, 32768, -32769, 100000, -50000, 10000, -10000, 5000 },
          1.0f / 65536.0f, 128.0f, 1 },
    };

    declare_func(void, uint8_t *dst, int width, float rdiv, float bias,
                 const int *const matrix, const uint8_t *c[], int peak,
                 int radius, int dstride, int stride, int size);

    memset(&s, 0, sizeof(s));
    s.depth = depth;
    s.nb_planes = 3;
    s.bpc = bpc;
    s.max = peak;
    ff_convolution_3x3_init(&s);

    fill_src(src, depth);

    if (check_func(s.filter[0], "filter_3x3_%dbit", depth)) {
        for (size_t ci = 0; ci < FF_ARRAY_ELEMS(cases); ci++) {
            if (cases[ci].only_8bit && depth > 8)
                continue;

            for (size_t wi = 0; wi < FF_ARRAY_ELEMS(test_widths); wi++) {
                const int w = test_widths[wi];
                const int y = (int)((ci + wi) % SRC_HEIGHT);

                s.setup[0](1, c, src, stride, 1, SRC_WIDTH, y, SRC_HEIGHT, bpc);
                memset(dst_ref, 0xAA, DST_BUF_SZ);
                memset(dst_new, 0xAA, DST_BUF_SZ);

                call_ref(dst_ref, w, cases[ci].rdiv, cases[ci].bias,
                         cases[ci].matrix, c, peak, 1, stride, stride, 1);
                call_new(dst_new, w, cases[ci].rdiv, cases[ci].bias,
                         cases[ci].matrix, c, peak, 1, stride, stride, 1);

                if (compare_dst(dst_ref, dst_new, w, bpc, 0)) {
                    fail();
                    break;
                }
            }
        }

        s.setup[0](1, c, src, stride, 1, SRC_WIDTH, 1, SRC_HEIGHT, bpc);
        bench_new(dst_new, MAX_W, cases[0].rdiv, cases[0].bias,
                  cases[0].matrix, c, peak, 1, stride, stride, 1);
    }
}
#endif

#if CONFIG_PREWITT_FILTER
static void check_prewitt(int depth)
{
    ConvolutionContext s;
    memset(&s, 0, sizeof(s));
    s.scale = 2.0f;
    s.delta = 10.0f;
    s.depth = depth;
    s.nb_planes = 3;
    s.planes = 15;
    ff_prewitt_init(&s, s.depth, s.nb_planes);

    check_edge_filter(&s, depth, "prewitt", depth >= 16 ? 1 : 0);
}
#endif

#if CONFIG_ROBERTS_FILTER
static void check_roberts(void)
{
    ConvolutionContext s;
    memset(&s, 0, sizeof(s));
    s.scale = 2.0f;
    s.delta = 10.0f;
    s.depth = 8;
    s.nb_planes = 3;
    s.planes = 15;
    ff_roberts_init(&s, s.depth, s.nb_planes);

    check_edge_filter(&s, 8, "roberts", 0);
}
#endif

#if CONFIG_SCHARR_FILTER
static void check_scharr(void)
{
    ConvolutionContext s;
    memset(&s, 0, sizeof(s));
    s.scale = 2.0f;
    s.delta = 10.0f;
    s.depth = 8;
    s.nb_planes = 3;
    s.planes = 15;
    ff_scharr_init(&s, s.depth, s.nb_planes);

    check_edge_filter(&s, 8, "scharr", 0);
}
#endif

void checkasm_check_vf_sobel(void)
{
    static const int depths[] = { 8, 10, 12, 16 };

    for (size_t i = 0; i < FF_ARRAY_ELEMS(depths); i++)
        check_sobel(depths[i]);
    report("convolution:sobel");

#if CONFIG_CONVOLUTION_FILTER
    for (size_t i = 0; i < FF_ARRAY_ELEMS(depths); i++)
        check_convolution_3x3(depths[i]);
    report("convolution:filter_3x3");
#endif

#if CONFIG_PREWITT_FILTER
    for (size_t i = 0; i < FF_ARRAY_ELEMS(depths); i++)
        check_prewitt(depths[i]);
    report("convolution:prewitt");
#endif

#if CONFIG_ROBERTS_FILTER
    check_roberts();
    report("convolution:roberts");
#endif

#if CONFIG_SCHARR_FILTER
    check_scharr();
    report("convolution:scharr");
#endif
}
