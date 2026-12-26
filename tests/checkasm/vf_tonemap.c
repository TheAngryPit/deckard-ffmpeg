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
#include "libavfilter/tonemapdsp.h"
#include "libavutil/common.h"
#include "libavutil/mem_internal.h"

#define BENCH_WIDTH 1920
#define MAX_WIDTH   (BENCH_WIDTH + 32)
#define CANARY_VAL  -999.25f

static void fill_hdr_row(float *r, float *g, float *b, int w)
{
    static const float edge_cases[][3] = {
        {  0.0f,    0.0f,    0.0f   },
        { -1.5f,   -0.25f,  -0.01f  },
        { -0.1f,    0.5f,    0.2f   },
        {  1e-7f,   1e-8f,   0.0f   },
        {  1e-6f,   1e-6f,   1e-6f  },
        {  0.05f,   0.10f,   0.02f  },
        {  0.299f,  0.300f,  0.301f },
        {  1.0f,    1.0f,    1.0f   },
        {  2.0f,    1.5f,    0.5f   },
        {  4.0f,    6.0f,    1.2f   },
        { 10.0f,    9.5f,    8.0f   },
        { 12.5f,    0.0f,   -0.5f   },
    };
    const int n_edge = (int)FF_ARRAY_ELEMS(edge_cases);

    for (int i = 0; i < w; i++) {
        if (i < n_edge) {
            r[i] = edge_cases[i][0];
            g[i] = edge_cases[i][1];
            b[i] = edge_cases[i][2];
        } else {
            /* Realistic HDR range [-0.25, 10.0] */
            r[i] = ((float)(rnd() & 0xFFFF) / 65535.0f) * 10.25f - 0.25f;
            g[i] = ((float)(rnd() & 0xFFFF) / 65535.0f) * 10.25f - 0.25f;
            b[i] = ((float)(rnd() & 0xFFFF) / 65535.0f) * 10.25f - 0.25f;
        }
    }
}

static void check_op(tonemap_row_fn fn, const char *name, const ToneMapParams *base_p)
{
    static const int test_widths[] = { 1, 3, 4, 7, 8, 9, 15, 16, 17, 31, 33, 255, 257, BENCH_WIDTH };
    static const float desat_vals[] = { 0.0f, 2.0f };
    static const char *const desat_names[] = { "nodesat", "desat" };

    LOCAL_ALIGNED_32(float, src_r, [MAX_WIDTH]);
    LOCAL_ALIGNED_32(float, src_g, [MAX_WIDTH]);
    LOCAL_ALIGNED_32(float, src_b, [MAX_WIDTH]);
    LOCAL_ALIGNED_32(float, ref_r, [MAX_WIDTH]);
    LOCAL_ALIGNED_32(float, ref_g, [MAX_WIDTH]);
    LOCAL_ALIGNED_32(float, ref_b, [MAX_WIDTH]);
    LOCAL_ALIGNED_32(float, new_r, [MAX_WIDTH]);
    LOCAL_ALIGNED_32(float, new_g, [MAX_WIDTH]);
    LOCAL_ALIGNED_32(float, new_b, [MAX_WIDTH]);

    declare_func(void, float *dst_r, float *dst_g, float *dst_b,
                 const float *src_r, const float *src_g, const float *src_b,
                 ptrdiff_t width, const ToneMapParams *p);

    for (int d = 0; d < 2; d++) {
        ToneMapParams p = *base_p;
        p.desat = desat_vals[d];

        if (check_func(fn, "tonemap_%s_%s", name, desat_names[d])) {
            for (size_t wi = 0; wi < FF_ARRAY_ELEMS(test_widths); wi++) {
                const int w = test_widths[wi];

                fill_hdr_row(src_r, src_g, src_b, w);
                for (int k = 0; k < w + 16; k++) {
                    ref_r[k] = new_r[k] = CANARY_VAL;
                    ref_g[k] = new_g[k] = CANARY_VAL;
                    ref_b[k] = new_b[k] = CANARY_VAL;
                }

                call_ref(ref_r, ref_g, ref_b, src_r, src_g, src_b, w, &p);
                call_new(new_r, new_g, new_b, src_r, src_g, src_b, w, &p);

                if (!float_near_abs_eps_array(ref_r, new_r, 1e-5f, w) ||
                    !float_near_abs_eps_array(ref_g, new_g, 1e-5f, w) ||
                    !float_near_abs_eps_array(ref_b, new_b, 1e-5f, w)) {
                    fail();
                    break;
                }

                /* Verify zero out-of-bounds writes past width */
                for (int k = w; k < w + 16; k++) {
                    if (new_r[k] != CANARY_VAL || new_g[k] != CANARY_VAL || new_b[k] != CANARY_VAL) {
                        fail();
                        break;
                    }
                }
            }

            fill_hdr_row(src_r, src_g, src_b, BENCH_WIDTH);
            bench_new(new_r, new_g, new_b, src_r, src_g, src_b, BENCH_WIDTH, &p);
        }
    }

    report("%s", name);
}

void checkasm_check_vf_tonemap(void)
{
    ToneMapDSPContext dsp;
    const double peak = 10.0;
    ToneMapParams p;

    ff_tonemapdsp_init(&dsp);

    /* BT.2020 luma coefficients */
    memset(&p, 0, sizeof(p));
    p.cr = 0.2627f;
    p.cg = 0.6780f;
    p.cb = 0.0593f;

    /* Hable */
    {
        ToneMapParams ph = p;
        double hp = (peak * (0.14 * peak + 1.0 / 60.0)) /
                    (peak * (0.15 * peak + 0.50) + 0.06);
        ph.p0 = (float)(0.14 / hp);
        ph.p1 = (float)((1.0 / 60.0) / hp);
        check_op(dsp.tonemap_hable, "hable", &ph);
    }

    /* Mobius */
    {
        ToneMapParams pm = p;
        double j = 0.3;
        double a = -j * j * (peak - 1.0) / (j * j - 2.0 * j + peak);
        double b = (j * j - 2.0 * j * peak + peak) / FFMAX(peak - 1.0, 1e-6);
        double c = (b * b + 2.0 * b * j + j * j) / (b - a);
        pm.p0 = (float)j;
        pm.p1 = (float)a;
        pm.p2 = (float)b;
        pm.p3 = (float)c;
        check_op(dsp.tonemap_mobius, "mobius", &pm);
    }

    /* Reinhard */
    {
        ToneMapParams pr = p;
        double param = 1.0;
        pr.p0 = (float)param;
        pr.p1 = (float)((peak + param) / peak);
        check_op(dsp.tonemap_reinhard, "reinhard", &pr);
    }

    /* Clip */
    {
        ToneMapParams pc = p;
        pc.p0 = 1.0f;
        check_op(dsp.tonemap_clip, "clip", &pc);
    }

    /* Linear */
    {
        ToneMapParams pl = p;
        pl.p0 = (float)(1.0 / peak);
        check_op(dsp.tonemap_linear, "linear", &pl);
    }
}
