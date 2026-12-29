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

#include <stdint.h>
#include <string.h>
#include "checkasm.h"
#include "libavfilter/w3fdif.h"
#include "libavutil/mem_internal.h"

#define MAX_PIXELS 512
#define BUF_PIXELS (MAX_PIXELS + 64)
#define BUF_BYTES  (BUF_PIXELS * 2)

static const int widths[] = {
    1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 17, 31, 32, 33,
    63, 64, 65, 127, 128, 255, 256, 512
};

static void fill_pixels(uint8_t *buf, int count, int depth)
{
    const unsigned mask = (1U << depth) - 1;
    if (depth <= 8) {
        for (int i = 0; i < count; i++)
            buf[i] = (i < 4) ? ((i & 1) ? 0 : 255) : (uint8_t)(rnd() & mask);
    } else {
        uint16_t *p = (uint16_t *)buf;
        for (int i = 0; i < count; i++)
            p[i] = (i < 4) ? ((i & 1) ? 0 : (uint16_t)mask) : (uint16_t)(rnd() & mask);
    }
}

static void check_w3fdif(int depth)
{
    W3FDIFDSPContext dsp;
    const int step = depth > 8 ? 2 : 1;
    const int max = ((1 << depth) - 1) * 256 * 128;

    static const int16_t coef_lf_simple[2][2] = {
        { 16384, 16384 },
        { 12345, -6789 },
    };
    static const int16_t coef_lf_complex_std[2][4] = {
        { -852, 17236, 17236, -852 },
        { -1234, 9876, -5432, 3210 },
    };
    /* Sum of positive coefs <= 32768 avoids signed int32 overflow in C at 16-bit */
    static const int16_t coef_lf_complex_16[2][4] = {
        { -852, 16000, 16000, -852 },
        { -1234, 9876, -5432, 3210 },
    };
    static const int16_t coef_hf_simple[2][3] = {
        { -2048, 4096, -2048 },
        { -3000, 5000, -1500 },
    };
    static const int16_t coef_hf_complex[2][5] = {
        { 1016, -3801, 5570, -3801, 1016 },
        { 1200, -4100, 6200, -2900, 800 },
    };

    LOCAL_ALIGNED_32(uint8_t, in_cur_buf, [5 * BUF_BYTES]);
    LOCAL_ALIGNED_32(uint8_t, in_adj_buf, [5 * BUF_BYTES]);
    LOCAL_ALIGNED_32(int32_t, work_ref,   [BUF_PIXELS]);
    LOCAL_ALIGNED_32(int32_t, work_new,   [BUF_PIXELS]);
    LOCAL_ALIGNED_32(uint8_t, out_ref,    [BUF_BYTES]);
    LOCAL_ALIGNED_32(uint8_t, out_new,    [BUF_BYTES]);

    for (int k = 0; k < 5; k++) {
        fill_pixels(in_cur_buf + k * BUF_BYTES, BUF_PIXELS, depth);
        fill_pixels(in_adj_buf + k * BUF_BYTES, BUF_PIXELS, depth);
    }

    ff_w3fdif_init(&dsp, depth);

    /* 1. filter_simple_low */
    if (check_func(dsp.filter_simple_low, "w3fdif%d_simple_low", depth)) {
        declare_func(void, int32_t *work_line, uint8_t *in_lines_cur[2],
                     const int16_t *coef, int linesize);
        uint8_t *in_cur[2];

        for (int ci = 0; ci < 2; ci++) {
            for (int wi = 0; wi < (int)FF_ARRAY_ELEMS(widths); wi++) {
                int w = widths[wi];
                int linesize = w * step;
                int off = (wi & 7) * step;
                for (int k = 0; k < 2; k++)
                    in_cur[k] = in_cur_buf + k * BUF_BYTES + off;

                memset(work_ref, 0x5A, BUF_PIXELS * sizeof(int32_t));
                memset(work_new, 0x5A, BUF_PIXELS * sizeof(int32_t));

                call_ref(work_ref, in_cur, coef_lf_simple[ci], linesize);
                call_new(work_new, in_cur, coef_lf_simple[ci], linesize);

                if (memcmp(work_ref, work_new, (size_t)w * sizeof(int32_t))) {
                    fprintf(stderr, "w3fdif%d_simple_low mismatch ci=%d w=%d off=%d\n",
                            depth, ci, w, off);
                    fail();
                }
#if ARCH_AARCH64
                if (memcmp(work_ref, work_new, BUF_PIXELS * sizeof(int32_t))) {
                    fprintf(stderr, "w3fdif%d_simple_low guard overwrite ci=%d w=%d\n",
                            depth, ci, w);
                    fail();
                }
#endif
            }
        }
#if ARCH_AARCH64
        for (int k = 0; k < 2; k++)
            in_cur[k] = in_cur_buf + k * BUF_BYTES;
        for (int ls = 0; ls < step; ls++) {
            memset(work_ref, 0x5A, BUF_PIXELS * sizeof(int32_t));
            memset(work_new, 0x5A, BUF_PIXELS * sizeof(int32_t));
            call_ref(work_ref, in_cur, coef_lf_simple[0], ls);
            call_new(work_new, in_cur, coef_lf_simple[0], ls);
            if (memcmp(work_ref, work_new, BUF_PIXELS * sizeof(int32_t)))
                fail();
        }
#endif
        for (int k = 0; k < 2; k++)
            in_cur[k] = in_cur_buf + k * BUF_BYTES;
        bench_new(work_new, in_cur, coef_lf_simple[0], MAX_PIXELS * step);
    }

    /* 2. filter_complex_low */
    if (check_func(dsp.filter_complex_low, "w3fdif%d_complex_low", depth)) {
        declare_func(void, int32_t *work_line, uint8_t *in_lines_cur[4],
                     const int16_t *coef, int linesize);
        const int16_t (*coefs)[4] = depth >= 16 ? coef_lf_complex_16 : coef_lf_complex_std;
        uint8_t *in_cur[4];

        for (int ci = 0; ci < 2; ci++) {
            for (int wi = 0; wi < (int)FF_ARRAY_ELEMS(widths); wi++) {
                int w = widths[wi];
                int linesize = w * step;
                int off = (wi & 7) * step;
                for (int k = 0; k < 4; k++)
                    in_cur[k] = in_cur_buf + k * BUF_BYTES + off;

                memset(work_ref, 0x5A, BUF_PIXELS * sizeof(int32_t));
                memset(work_new, 0x5A, BUF_PIXELS * sizeof(int32_t));

                call_ref(work_ref, in_cur, coefs[ci], linesize);
                call_new(work_new, in_cur, coefs[ci], linesize);

                if (memcmp(work_ref, work_new, (size_t)w * sizeof(int32_t))) {
                    fprintf(stderr, "w3fdif%d_complex_low mismatch ci=%d w=%d off=%d\n",
                            depth, ci, w, off);
                    fail();
                }
#if ARCH_AARCH64
                if (memcmp(work_ref, work_new, BUF_PIXELS * sizeof(int32_t))) {
                    fprintf(stderr, "w3fdif%d_complex_low guard overwrite ci=%d w=%d\n",
                            depth, ci, w);
                    fail();
                }
#endif
            }
        }
#if ARCH_AARCH64
        for (int k = 0; k < 4; k++)
            in_cur[k] = in_cur_buf + k * BUF_BYTES;
        for (int ls = 0; ls < step; ls++) {
            memset(work_ref, 0x5A, BUF_PIXELS * sizeof(int32_t));
            memset(work_new, 0x5A, BUF_PIXELS * sizeof(int32_t));
            call_ref(work_ref, in_cur, coefs[0], ls);
            call_new(work_new, in_cur, coefs[0], ls);
            if (memcmp(work_ref, work_new, BUF_PIXELS * sizeof(int32_t)))
                fail();
        }
#endif
        for (int k = 0; k < 4; k++)
            in_cur[k] = in_cur_buf + k * BUF_BYTES;
        bench_new(work_new, in_cur, coefs[0], MAX_PIXELS * step);
    }

    /* 3. filter_simple_high */
    if (check_func(dsp.filter_simple_high, "w3fdif%d_simple_high", depth)) {
        declare_func(void, int32_t *work_line, uint8_t *in_lines_cur[3],
                     uint8_t *in_lines_adj[3], const int16_t *coef, int linesize);
        uint8_t *in_cur[3], *in_adj[3];

        for (int ci = 0; ci < 2; ci++) {
            for (int wi = 0; wi < (int)FF_ARRAY_ELEMS(widths); wi++) {
                int w = widths[wi];
                int linesize = w * step;
                int off = (wi & 7) * step;
                for (int k = 0; k < 3; k++) {
                    in_cur[k] = in_cur_buf + k * BUF_BYTES + off;
                    in_adj[k] = in_adj_buf + k * BUF_BYTES + off;
                }
                for (int i = 0; i < BUF_PIXELS; i++)
                    work_ref[i] = work_new[i] = (int32_t)(rnd() & 0xFFFFFFU) - 0x800000;

                call_ref(work_ref, in_cur, in_adj, coef_hf_simple[ci], linesize);
                call_new(work_new, in_cur, in_adj, coef_hf_simple[ci], linesize);

                if (memcmp(work_ref, work_new, (size_t)w * sizeof(int32_t))) {
                    fprintf(stderr, "w3fdif%d_simple_high mismatch ci=%d w=%d off=%d\n",
                            depth, ci, w, off);
                    fail();
                }
#if ARCH_AARCH64
                if (memcmp(work_ref, work_new, BUF_PIXELS * sizeof(int32_t))) {
                    fprintf(stderr, "w3fdif%d_simple_high guard overwrite ci=%d w=%d\n",
                            depth, ci, w);
                    fail();
                }
#endif
            }
        }
#if ARCH_AARCH64
        for (int k = 0; k < 3; k++) {
            in_cur[k] = in_cur_buf + k * BUF_BYTES;
            in_adj[k] = in_adj_buf + k * BUF_BYTES;
        }
        for (int ls = 0; ls < step; ls++) {
            for (int i = 0; i < BUF_PIXELS; i++)
                work_ref[i] = work_new[i] = (int32_t)(rnd() & 0xFFFFFFU) - 0x800000;
            call_ref(work_ref, in_cur, in_adj, coef_hf_simple[0], ls);
            call_new(work_new, in_cur, in_adj, coef_hf_simple[0], ls);
            if (memcmp(work_ref, work_new, BUF_PIXELS * sizeof(int32_t)))
                fail();
        }
#endif
        for (int k = 0; k < 3; k++) {
            in_cur[k] = in_cur_buf + k * BUF_BYTES;
            in_adj[k] = in_adj_buf + k * BUF_BYTES;
        }
        memset(work_new, 0, BUF_PIXELS * sizeof(int32_t));
        bench_new(work_new, in_cur, in_adj, coef_hf_simple[0], MAX_PIXELS * step);
    }

    /* 4. filter_complex_high */
    if (check_func(dsp.filter_complex_high, "w3fdif%d_complex_high", depth)) {
        declare_func(void, int32_t *work_line, uint8_t *in_lines_cur[5],
                     uint8_t *in_lines_adj[5], const int16_t *coef, int linesize);
        uint8_t *in_cur[5], *in_adj[5];

        for (int ci = 0; ci < 2; ci++) {
            for (int wi = 0; wi < (int)FF_ARRAY_ELEMS(widths); wi++) {
                int w = widths[wi];
                int linesize = w * step;
                int off = (wi & 7) * step;
                for (int k = 0; k < 5; k++) {
                    in_cur[k] = in_cur_buf + k * BUF_BYTES + off;
                    in_adj[k] = in_adj_buf + k * BUF_BYTES + off;
                }
                for (int i = 0; i < BUF_PIXELS; i++)
                    work_ref[i] = work_new[i] = (int32_t)(rnd() & 0xFFFFFFU) - 0x800000;

                call_ref(work_ref, in_cur, in_adj, coef_hf_complex[ci], linesize);
                call_new(work_new, in_cur, in_adj, coef_hf_complex[ci], linesize);

                if (memcmp(work_ref, work_new, (size_t)w * sizeof(int32_t))) {
                    fprintf(stderr, "w3fdif%d_complex_high mismatch ci=%d w=%d off=%d\n",
                            depth, ci, w, off);
                    fail();
                }
#if ARCH_AARCH64
                if (memcmp(work_ref, work_new, BUF_PIXELS * sizeof(int32_t))) {
                    fprintf(stderr, "w3fdif%d_complex_high guard overwrite ci=%d w=%d\n",
                            depth, ci, w);
                    fail();
                }
#endif
            }
        }
#if ARCH_AARCH64
        for (int k = 0; k < 5; k++) {
            in_cur[k] = in_cur_buf + k * BUF_BYTES;
            in_adj[k] = in_adj_buf + k * BUF_BYTES;
        }
        for (int ls = 0; ls < step; ls++) {
            for (int i = 0; i < BUF_PIXELS; i++)
                work_ref[i] = work_new[i] = (int32_t)(rnd() & 0xFFFFFFU) - 0x800000;
            call_ref(work_ref, in_cur, in_adj, coef_hf_complex[0], ls);
            call_new(work_new, in_cur, in_adj, coef_hf_complex[0], ls);
            if (memcmp(work_ref, work_new, BUF_PIXELS * sizeof(int32_t)))
                fail();
        }
#endif
        for (int k = 0; k < 5; k++) {
            in_cur[k] = in_cur_buf + k * BUF_BYTES;
            in_adj[k] = in_adj_buf + k * BUF_BYTES;
        }
        memset(work_new, 0, BUF_PIXELS * sizeof(int32_t));
        bench_new(work_new, in_cur, in_adj, coef_hf_complex[0], MAX_PIXELS * step);
    }

    /* 5. filter_scale */
    if (check_func(dsp.filter_scale, "w3fdif%d_scale", depth)) {
        declare_func(void, uint8_t *out_pixel, const int32_t *work_pixel,
                     int linesize, int max);

        int32_t edge_vals[14];
        const int n_edge = (int)FF_ARRAY_ELEMS(edge_vals);

        edge_vals[0]  = INT32_MIN;
        edge_vals[1]  = -1000000;
        edge_vals[2]  = -32768;
        edge_vals[3]  = -1;
        edge_vals[4]  = 0;
        edge_vals[5]  = 1;
        edge_vals[6]  = 32767;
        edge_vals[7]  = 32768;
        edge_vals[8]  = max - 32768;
        edge_vals[9]  = max - 1;
        edge_vals[10] = max;
        edge_vals[11] = max + 1;
        edge_vals[12] = max <= INT32_MAX - 32768 ? max + 32768 : INT32_MAX;
        edge_vals[13] = INT32_MAX;

        for (int i = 0; i < BUF_PIXELS; i++) {
            if (i < n_edge) {
                work_ref[i] = edge_vals[i];
            } else {
                uint32_t r = rnd();
                /* Mix full-range and in-range work values */
                if ((i & 3) == 0)
                    work_ref[i] = (int32_t)r;
                else
                    work_ref[i] = (int32_t)(r % (uint32_t)max);
            }
        }

        for (int wi = 0; wi < (int)FF_ARRAY_ELEMS(widths); wi++) {
            int w = widths[wi];
            int linesize = w * step;
            int off = (wi & 7) * step;

            memset(out_ref, 0xA5, BUF_BYTES);
            memset(out_new, 0xA5, BUF_BYTES);

            call_ref(out_ref + off, work_ref, linesize, max);
            call_new(out_new + off, work_ref, linesize, max);

            if (memcmp(out_ref, out_new, (size_t)off) ||
                memcmp(out_ref + off, out_new + off, (size_t)linesize)) {
                fprintf(stderr, "w3fdif%d_scale mismatch w=%d off=%d\n", depth, w, off);
                fail();
            }
#if ARCH_AARCH64
            if (memcmp(out_ref, out_new, BUF_BYTES)) {
                fprintf(stderr, "w3fdif%d_scale guard overwrite w=%d off=%d\n", depth, w, off);
                fail();
            }
#endif
        }
#if ARCH_AARCH64
        for (int ls = 0; ls < step; ls++) {
            memset(out_ref, 0xA5, BUF_BYTES);
            memset(out_new, 0xA5, BUF_BYTES);
            call_ref(out_ref, work_ref, ls, max);
            call_new(out_new, work_ref, ls, max);
            if (memcmp(out_ref, out_new, BUF_BYTES))
                fail();
        }
#endif
        bench_new(out_new, work_ref, MAX_PIXELS * step, max);
    }
}

void checkasm_check_vf_w3fdif(void)
{
    static const int depths[] = { 8, 10, 12, 16 };

    for (int i = 0; i < (int)FF_ARRAY_ELEMS(depths); i++) {
        check_w3fdif(depths[i]);
        report("w3fdif%d", depths[i]);
    }
}
