/*
 * Copyright (c) 2026 FFmpeg contributors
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
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "checkasm.h"
#include "libavfilter/avfilter.h"
#include "libavfilter/lut3d.h"
#include "libavutil/common.h"
#include "libavutil/frame.h"
#include "libavutil/intfloat.h"
#include "libavutil/mem.h"
#include "libavutil/pixdesc.h"

#define MAX_W         256
#define MAX_H         16
#define STRIDE_PIXELS 256
#define LUT_SIZE      33
#define PRELUT_TEST_N 256
#define CANARY_F32    (-777.25f)
#define CANARY_U16    0xA55A

static void fill_test_lut(struct rgbvec *lut, int size)
{
    const float inv = 1.0f / (float)(size - 1);
    const int size2 = size * size;

    for (int r = 0; r < size; r++) {
        for (int g = 0; g < size; g++) {
            for (int b = 0; b < size; b++) {
                float fr = r * inv;
                float fg = g * inv;
                float fb = b * inv;
                /* Non-linear color transform with cross-channel coupling */
                struct rgbvec *v = &lut[r * size2 + g * size + b];
                v->r = 0.80f * fr * fr + 0.15f * fg + 0.05f * fb + 0.02f * sinf(fr * 3.14159f);
                v->g = 0.10f * fr + 0.75f * sqrtf(fg) + 0.15f * fb;
                v->b = 0.05f * fr + 0.12f * fg + 0.83f * (fb * 0.5f + fb * fb * 0.5f);
            }
        }
    }
}

static void fill_test_prelut(Lut3DPreLut *prelut)
{
    prelut->size = PRELUT_TEST_N;
    for (int c = 0; c < 3; c++) {
        prelut->min[c]   = -0.1f * c;
        prelut->max[c]   = 1.0f + 0.1f * c;
        prelut->scale[c] = (float)(PRELUT_TEST_N - 1) / (prelut->max[c] - prelut->min[c]);
        for (int i = 0; i < PRELUT_TEST_N; i++) {
            float t = (float)i / (float)(PRELUT_TEST_N - 1);
            /* Smooth monotonic gamma curve */
            prelut->lut[c][i] = powf(t, 0.85f + 0.15f * c);
        }
    }
}

static void fill_pf32_planes(float *planes[4], int has_alpha, int include_special)
{
    static const float edge_rgb[][3] = {
        {  0.0f,   0.0f,   0.0f },
        {  1.0f,   1.0f,   1.0f },
        { -0.5f,   0.5f,   1.5f },
        {  0.37f,  0.37f,  0.37f }, /* r == g == b */
        {  0.62f,  0.62f,  0.21f }, /* r == g > b */
        {  0.71f,  0.29f,  0.29f }, /* r > g == b */
        {  0.48f,  0.19f,  0.48f }, /* b == r > g */
        {  0.81f,  0.53f,  0.17f }, /* r > g > b */
        {  0.81f,  0.17f,  0.53f }, /* r > b > g */
        {  0.53f,  0.17f,  0.81f }, /* b > r > g */
        {  0.17f,  0.53f,  0.81f }, /* b > g > r */
        {  0.17f,  0.81f,  0.53f }, /* g > b > r */
        {  0.53f,  0.81f,  0.17f }, /* g > r > b */
    };
    const int n_edge = (int)FF_ARRAY_ELEMS(edge_rgb);

    for (int y = 0; y < MAX_H; y++) {
        for (int x = 0; x < STRIDE_PIXELS; x++) {
            int idx = y * STRIDE_PIXELS + x;
            float r, g, b;
            if (y == 0 && x < n_edge) {
                r = edge_rgb[x][0];
                g = edge_rgb[x][1];
                b = edge_rgb[x][2];
            } else if (include_special && y == 0 && x == n_edge) {
                r = av_int2float(0x7FC00000U); /* qNaN */
                g = av_int2float(0x7F800000U); /* +Inf */
                b = av_int2float(0xFF800000U); /* -Inf */
            } else if (include_special && y == 0 && x == n_edge + 1) {
                r = av_int2float(0x80000000U); /* -0.0f */
                g = av_int2float(0x7FC00000U); /* qNaN */
                b = 0.5f;
            } else {
                r = ((float)(rnd() & 0xFFFF) / 65535.0f) * 1.30f - 0.15f;
                g = ((float)(rnd() & 0xFFFF) / 65535.0f) * 1.30f - 0.15f;
                b = ((float)(rnd() & 0xFFFF) / 65535.0f) * 1.30f - 0.15f;
            }
            /* GBRP plane order: 0=G, 1=B, 2=R, 3=A */
            planes[0][idx] = g;
            planes[1][idx] = b;
            planes[2][idx] = r;
            if (has_alpha)
                planes[3][idx] = (float)(rnd() & 0xFFFF) / 65535.0f;
        }
    }
}

static void fill_p16_planes(uint16_t *planes[4], int has_alpha)
{
    static const uint16_t edge_rgb[][3] = {
        {     0,     0,     0 },
        { 65535, 65535, 65535 },
        { 32768, 32768, 32768 },
        { 40000, 40000, 10000 },
        { 50000, 15000, 15000 },
        { 55000, 30000, 10000 },
        { 55000, 10000, 30000 },
        { 30000, 10000, 55000 },
        { 10000, 30000, 55000 },
        { 10000, 55000, 30000 },
        { 30000, 55000, 10000 },
    };
    const int n_edge = (int)FF_ARRAY_ELEMS(edge_rgb);

    for (int y = 0; y < MAX_H; y++) {
        for (int x = 0; x < STRIDE_PIXELS; x++) {
            int idx = y * STRIDE_PIXELS + x;
            uint16_t r, g, b;
            if (y == 0 && x < n_edge) {
                r = edge_rgb[x][0];
                g = edge_rgb[x][1];
                b = edge_rgb[x][2];
            } else {
                r = (uint16_t)(rnd() & 0xFFFF);
                g = (uint16_t)(rnd() & 0xFFFF);
                b = (uint16_t)(rnd() & 0xFFFF);
            }
            planes[0][idx] = g;
            planes[1][idx] = b;
            planes[2][idx] = r;
            if (has_alpha)
                planes[3][idx] = (uint16_t)(rnd() & 0xFFFF);
        }
    }
}

static void setup_frame(AVFrame *f, void *planes[4], int w, int h,
                        int elem_size, int has_alpha, int neg_linesize)
{
    const int stride = STRIDE_PIXELS * elem_size;
    memset(f, 0, sizeof(*f));
    f->width  = w;
    f->height = h;
    for (int p = 0; p < (has_alpha ? 4 : 3); p++) {
        uint8_t *base = (uint8_t *)planes[p];
        if (neg_linesize) {
            f->data[p]     = base + (ptrdiff_t)(h - 1) * stride;
            f->linesize[p] = -stride;
        } else {
            f->data[p]     = base;
            f->linesize[p] = stride;
        }
    }
}

static void check_lut3d_fmt(struct rgbvec *lut, Lut3DPreLut *prelut_data,
                            int interp_mode, const char *interp_name,
                            enum AVPixelFormat pix_fmt, const char *fmt_name)
{
    const AVPixFmtDescriptor *desc = av_pix_fmt_desc_get(pix_fmt);
    const int isfloat   = !!(desc->flags & AV_PIX_FMT_FLAG_FLOAT);
    const int has_alpha = !!(desc->flags & AV_PIX_FMT_FLAG_ALPHA);
    const int elem_size = isfloat ? (int)sizeof(float) : (int)sizeof(uint16_t);
    const size_t plane_bytes = (size_t)STRIDE_PIXELS * MAX_H * elem_size;
    static const int widths[] = { 1, 2, 3, 4, 5, 7, 8, 9, 13, 15, 16, 17, 31, 33, 63, 64, 127, 256 };

    AVFilterContext ctx;
    LUT3DContext lut3d;
    void *src_p[4] = { NULL }, *ref_p[4] = { NULL }, *new_p[4] = { NULL };
    int alloc_ok = 1;

    declare_func(int, AVFilterContext *ctx, void *arg, int jobnr, int nb_jobs);

    for (int p = 0; p < (has_alpha ? 4 : 3); p++) {
        src_p[p] = av_mallocz(plane_bytes);
        ref_p[p] = av_mallocz(plane_bytes);
        new_p[p] = av_mallocz(plane_bytes);
        if (!src_p[p] || !ref_p[p] || !new_p[p])
            alloc_ok = 0;
    }
    if (!alloc_ok) {
        fail();
        goto cleanup;
    }

    memset(&ctx, 0, sizeof(ctx));
    memset(&lut3d, 0, sizeof(lut3d));
    ctx.priv            = &lut3d;
    lut3d.lut           = lut;
    lut3d.lutsize       = LUT_SIZE;
    lut3d.lutsize2      = LUT_SIZE * LUT_SIZE;
    lut3d.scale.r       = 0.92f;
    lut3d.scale.g       = 1.00f;
    lut3d.scale.b       = 0.87f;
    lut3d.interpolation = interp_mode;

    ff_lut3d_init_interp(&lut3d, desc);

    if (check_func(lut3d.interp, "lut3d_%s_%s", interp_name, fmt_name)) {
        for (int use_prelut = 0; use_prelut < 2; use_prelut++) {
            if (use_prelut) {
                lut3d.prelut = *prelut_data;
            } else {
                memset(&lut3d.prelut, 0, sizeof(lut3d.prelut));
            }

            if (isfloat) {
                float *sp[4] = { src_p[0], src_p[1], src_p[2], src_p[3] };
                fill_pf32_planes(sp, has_alpha, !use_prelut);
            } else {
                uint16_t *sp[4] = { src_p[0], src_p[1], src_p[2], src_p[3] };
                fill_p16_planes(sp, has_alpha);
            }

            for (size_t wi = 0; wi < FF_ARRAY_ELEMS(widths); wi++) {
                const int w = widths[wi];
                const int h = (wi & 1) ? 7 : 4;
                const int neg_ls = (int)(wi & 1);
                const int nb_jobs = (wi % 3 == 0) ? 3 : 1;

                AVFrame in_f, ref_f, new_f;
                ThreadData td_ref, td_new;

                for (int p = 0; p < (has_alpha ? 4 : 3); p++) {
                    if (isfloat) {
                        float *rp = (float *)ref_p[p];
                        float *np = (float *)new_p[p];
                        for (int k = 0; k < STRIDE_PIXELS * MAX_H; k++)
                            rp[k] = np[k] = CANARY_F32;
                    } else {
                        uint16_t *rp = (uint16_t *)ref_p[p];
                        uint16_t *np = (uint16_t *)new_p[p];
                        for (int k = 0; k < STRIDE_PIXELS * MAX_H; k++)
                            rp[k] = np[k] = CANARY_U16;
                    }
                }

                setup_frame(&in_f,  src_p, w, h, elem_size, has_alpha, neg_ls);
                setup_frame(&ref_f, ref_p, w, h, elem_size, has_alpha, neg_ls);
                setup_frame(&new_f, new_p, w, h, elem_size, has_alpha, neg_ls);

                td_ref.in = &in_f; td_ref.out = &ref_f;
                td_new.in = &in_f; td_new.out = &new_f;

                for (int job = 0; job < nb_jobs; job++) {
                    call_ref(&ctx, &td_ref, job, nb_jobs);
                    call_new(&ctx, &td_new, job, nb_jobs);
                }

                for (int p = 0; p < (has_alpha ? 4 : 3); p++) {
                    for (int y = 0; y < h; y++) {
                        if (isfloat) {
                            const float *rp = (const float *)ref_p[p] + y * STRIDE_PIXELS;
                            const float *np = (const float *)new_p[p] + y * STRIDE_PIXELS;
                            if (p == 3) {
                                if (memcmp(rp, np, (size_t)w * sizeof(float))) {
                                    fprintf(stderr, "vf_lut3d %s %s prelut=%d alpha mismatch w=%d y=%d neg=%d\n",
                                            interp_name, fmt_name, use_prelut, w, y, neg_ls);
                                    fail();
                                    goto done_checks;
                                }
                            } else if (!float_near_abs_eps_array(rp, np, 1e-5f, w)) {
                                fprintf(stderr, "vf_lut3d %s %s prelut=%d plane=%d mismatch w=%d y=%d neg=%d\n",
                                        interp_name, fmt_name, use_prelut, p, w, y, neg_ls);
                                fail();
                                goto done_checks;
                            }
#if ARCH_AARCH64
                            for (int x = w; x < STRIDE_PIXELS; x++) {
                                if (np[x] != CANARY_F32) {
                                    fprintf(stderr, "vf_lut3d %s %s OOB write at x=%d (w=%d)\n",
                                            interp_name, fmt_name, x, w);
                                    fail();
                                    goto done_checks;
                                }
                            }
#endif
                        } else {
                            const uint16_t *rp = (const uint16_t *)ref_p[p] + y * STRIDE_PIXELS;
                            const uint16_t *np = (const uint16_t *)new_p[p] + y * STRIDE_PIXELS;
                            int tol = (p == 3) ? 0 : 1;
                            for (int x = 0; x < w; x++) {
                                if (abs((int)rp[x] - (int)np[x]) > tol) {
                                    fprintf(stderr, "vf_lut3d %s %s prelut=%d plane=%d mismatch w=%d (%d,%d): %u vs %u\n",
                                            interp_name, fmt_name, use_prelut, p, w, x, y, rp[x], np[x]);
                                    fail();
                                    goto done_checks;
                                }
                            }
#if ARCH_AARCH64
                            for (int x = w; x < STRIDE_PIXELS; x++) {
                                if (np[x] != CANARY_U16) {
                                    fprintf(stderr, "vf_lut3d %s %s OOB write at x=%d (w=%d)\n",
                                            interp_name, fmt_name, x, w);
                                    fail();
                                    goto done_checks;
                                }
                            }
#endif
                        }
                    }
                }
            }

            /* In-place (direct == 1) test with non-multiple-of-4 width */
            {
                const int w = 37, h = 5;
                AVFrame ref_f, new_f;
                ThreadData td_ref, td_new;
                for (int p = 0; p < (has_alpha ? 4 : 3); p++) {
                    memcpy(ref_p[p], src_p[p], plane_bytes);
                    memcpy(new_p[p], src_p[p], plane_bytes);
                }
                setup_frame(&ref_f, ref_p, w, h, elem_size, has_alpha, 0);
                setup_frame(&new_f, new_p, w, h, elem_size, has_alpha, 0);
                td_ref.in = td_ref.out = &ref_f;
                td_new.in = td_new.out = &new_f;
                call_ref(&ctx, &td_ref, 0, 1);
                call_new(&ctx, &td_new, 0, 1);
                for (int p = 0; p < (has_alpha ? 4 : 3); p++) {
                    for (int y = 0; y < h; y++) {
                        if (isfloat) {
                            const float *rp = (const float *)ref_p[p] + y * STRIDE_PIXELS;
                            const float *np = (const float *)new_p[p] + y * STRIDE_PIXELS;
                            if (!float_near_abs_eps_array(rp, np, 1e-5f, w)) {
                                fail();
                                goto done_checks;
                            }
                        } else {
                            const uint16_t *rp = (const uint16_t *)ref_p[p] + y * STRIDE_PIXELS;
                            const uint16_t *np = (const uint16_t *)new_p[p] + y * STRIDE_PIXELS;
                            int tol = (p == 3) ? 0 : 1;
                            for (int x = 0; x < w; x++) {
                                if (abs((int)rp[x] - (int)np[x]) > tol) {
                                    fail();
                                    goto done_checks;
                                }
                            }
                        }
                    }
                }
            }
        }

done_checks:
        /* Benchmark on common no-prelut 256x16 frame */
        memset(&lut3d.prelut, 0, sizeof(lut3d.prelut));
        if (isfloat) {
            float *sp[4] = { src_p[0], src_p[1], src_p[2], src_p[3] };
            fill_pf32_planes(sp, has_alpha, 0);
        } else {
            uint16_t *sp[4] = { src_p[0], src_p[1], src_p[2], src_p[3] };
            fill_p16_planes(sp, has_alpha);
        }
        {
            AVFrame in_f, out_f;
            ThreadData td;
            setup_frame(&in_f,  src_p, MAX_W, MAX_H, elem_size, has_alpha, 0);
            setup_frame(&out_f, new_p, MAX_W, MAX_H, elem_size, has_alpha, 0);
            td.in  = &in_f;
            td.out = &out_f;
            bench_new(&ctx, &td, 0, 1);
        }
    }

cleanup:
    for (int p = 0; p < 4; p++) {
        av_freep(&src_p[p]);
        av_freep(&ref_p[p]);
        av_freep(&new_p[p]);
    }
}

void checkasm_check_vf_lut3d(void)
{
    struct rgbvec *lut = av_malloc_array(LUT_SIZE * LUT_SIZE * LUT_SIZE, sizeof(*lut));
    Lut3DPreLut prelut = { 0 };
    int ok = lut != NULL;

    for (int c = 0; c < 3; c++) {
        prelut.lut[c] = av_malloc_array(PRELUT_TEST_N, sizeof(float));
        if (!prelut.lut[c])
            ok = 0;
    }

    if (!ok) {
        fail();
        goto end;
    }

    fill_test_lut(lut, LUT_SIZE);
    fill_test_prelut(&prelut);

    check_lut3d_fmt(lut, &prelut, INTERPOLATE_TETRAHEDRAL, "tetrahedral", AV_PIX_FMT_GBRPF32,  "gbrpf32");
    check_lut3d_fmt(lut, &prelut, INTERPOLATE_TETRAHEDRAL, "tetrahedral", AV_PIX_FMT_GBRAPF32, "gbrapf32");
    check_lut3d_fmt(lut, &prelut, INTERPOLATE_TETRAHEDRAL, "tetrahedral", AV_PIX_FMT_GBRP16,   "gbrp16");
    check_lut3d_fmt(lut, &prelut, INTERPOLATE_TETRAHEDRAL, "tetrahedral", AV_PIX_FMT_GBRAP16,  "gbrap16");
    report("tetrahedral");

    check_lut3d_fmt(lut, &prelut, INTERPOLATE_TRILINEAR, "trilinear", AV_PIX_FMT_GBRPF32,  "gbrpf32");
    check_lut3d_fmt(lut, &prelut, INTERPOLATE_TRILINEAR, "trilinear", AV_PIX_FMT_GBRAPF32, "gbrapf32");
    check_lut3d_fmt(lut, &prelut, INTERPOLATE_TRILINEAR, "trilinear", AV_PIX_FMT_GBRP16,   "gbrp16");
    check_lut3d_fmt(lut, &prelut, INTERPOLATE_TRILINEAR, "trilinear", AV_PIX_FMT_GBRAP16,  "gbrap16");
    report("trilinear");

end:
    av_freep(&lut);
    for (int c = 0; c < 3; c++)
        av_freep(&prelut.lut[c]);
}
