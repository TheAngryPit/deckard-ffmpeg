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
#include "libavutil/common.h"
#include "libavutil/mem_internal.h"
#include "libavutil/pixdesc.h"
#include "libavfilter/yadif.h"

#define CHECK_REF(j) \
    {   int score = FFABS(cur[mrefs - 1 + (j)] - cur[prefs - 1 - (j)]) \
                  + FFABS(cur[mrefs     + (j)] - cur[prefs     - (j)]) \
                  + FFABS(cur[mrefs + 1 + (j)] - cur[prefs + 1 - (j)]); \
        if (score < spatial_score) { \
            spatial_score = score; \
            spatial_pred = (cur[mrefs + (j)] + cur[prefs - (j)]) >> 1;

#define DEFINE_YADIF_REF(suffix, T, div_shift) \
static void yadif_filter_line_##suffix##_ref(void *dst1, void *prev1, void *cur1, void *next1, \
                                             int w, int prefs, int mrefs, int parity, int mode) \
{ \
    T *dst  = dst1; \
    T *prev = prev1; \
    T *cur  = cur1; \
    T *next = next1; \
    T *prev2 = parity ? prev : cur; \
    T *next2 = parity ? cur  : next; \
    prefs >>= div_shift; \
    mrefs >>= div_shift; \
    for (int x = 0; x < w; x++) { \
        int c = cur[mrefs]; \
        int d = (prev2[0] + next2[0]) >> 1; \
        int e = cur[prefs]; \
        int temporal_diff0 = FFABS(prev2[0] - next2[0]); \
        int temporal_diff1 = (FFABS(prev[mrefs] - c) + FFABS(prev[prefs] - e)) >> 1; \
        int temporal_diff2 = (FFABS(next[mrefs] - c) + FFABS(next[prefs] - e)) >> 1; \
        int diff = FFMAX3(temporal_diff0 >> 1, temporal_diff1, temporal_diff2); \
        int spatial_pred = (c + e) >> 1; \
        int spatial_score = FFABS(cur[mrefs - 1] - cur[prefs - 1]) + FFABS(c - e) \
                          + FFABS(cur[mrefs + 1] - cur[prefs + 1]) - 1; \
        CHECK_REF(-1) CHECK_REF(-2) }} }} \
        CHECK_REF( 1) CHECK_REF( 2) }} }} \
        if (!(mode & 2)) { \
            int b = (prev2[2 * mrefs] + next2[2 * mrefs]) >> 1; \
            int f = (prev2[2 * prefs] + next2[2 * prefs]) >> 1; \
            int mx = FFMAX3(d - e, d - c, FFMIN(b - c, f - e)); \
            int mn = FFMIN3(d - e, d - c, FFMAX(b - c, f - e)); \
            diff = FFMAX3(diff, mn, -mx); \
        } \
        if (spatial_pred > d + diff) \
            spatial_pred = d + diff; \
        else if (spatial_pred < d - diff) \
            spatial_pred = d - diff; \
        dst[0] = spatial_pred; \
        dst++; cur++; prev++; next++; prev2++; next2++; \
    } \
}

DEFINE_YADIF_REF(8,  uint8_t,  0)
DEFINE_YADIF_REF(16, uint16_t, 1)

static void test_yadif_depth(enum AVPixelFormat pix_fmt, const char *name)
{
    const AVPixFmtDescriptor *csp = av_pix_fmt_desc_get(pix_fmt);
    const int depth = csp->comp[0].depth;
    const int df = (depth + 7) / 8;
    const int mask = (1 << depth) - 1;
    const int stride = 320 * df;
    YADIFContext s = { 0 };
    LOCAL_ALIGNED_32(uint8_t, prev_buf, [7 * 320 * 2]);
    LOCAL_ALIGNED_32(uint8_t, cur_buf,  [7 * 320 * 2]);
    LOCAL_ALIGNED_32(uint8_t, next_buf, [7 * 320 * 2]);
    LOCAL_ALIGNED_32(uint8_t, dst0,     [320 * 2]);
    LOCAL_ALIGNED_32(uint8_t, dst1,     [320 * 2]);
    static const int widths[] = { 1, 3, 4, 5, 7, 8, 9, 15, 16, 17, 31, 32, 33, 64, 128, 256 };

    declare_func(void, void *dst, void *prev, void *cur, void *next,
                 int w, int prefs, int mrefs, int parity, int mode);

    s.csp = csp;
    s.filter_line = (depth > 8) ? yadif_filter_line_16_ref : yadif_filter_line_8_ref;
#if ARCH_X86 && HAVE_X86ASM
    ff_yadif_init_x86(&s);
#elif ARCH_AARCH64
    ff_yadif_init_aarch64(&s);
#endif

    if (check_func(s.filter_line, "%s", name)) {
        for (int i = 0; i < 7 * 320; i++) {
            if (df == 1) {
                prev_buf[i] = rnd() & mask;
                cur_buf[i]  = rnd() & mask;
                next_buf[i] = rnd() & mask;
            } else {
                ((uint16_t *)prev_buf)[i] = rnd() & mask;
                ((uint16_t *)cur_buf)[i]  = rnd() & mask;
                ((uint16_t *)next_buf)[i] = rnd() & mask;
            }
        }
        uint8_t *p = prev_buf + 3 * stride + 8 * df;
        uint8_t *c = cur_buf  + 3 * stride + 8 * df;
        uint8_t *n = next_buf + 3 * stride + 8 * df;

        for (int wi = 0; wi < (int)FF_ARRAY_ELEMS(widths); wi++) {
            int w = widths[wi];
            for (int parity = 0; parity <= 1; parity++) {
                for (int mi = 0; mi < 2; mi++) {
                    int mode = mi ? 2 : 0;
                    int prefs = (wi & 1) ? -stride : stride;
                    int mrefs = -stride;
                    for (int k = 0; k < 320 * 2; k++)
                        dst0[k] = dst1[k] = rnd();
                    call_ref(dst0 + 8 * df, p, c, n, w, prefs, mrefs, parity, mode);
                    call_new(dst1 + 8 * df, p, c, n, w, prefs, mrefs, parity, mode);
                    if (memcmp(dst0, dst1, 8 * df) ||
                        memcmp(dst0 + 8 * df, dst1 + 8 * df, w * df))
                        fail();
                }
            }
        }
        bench_new(dst1 + 8 * df, p, c, n, 256, stride, -stride, 0, 0);
    }
}

void checkasm_check_vf_yadif(void)
{
    test_yadif_depth(AV_PIX_FMT_YUV420P,   "yadif_8bit");
    test_yadif_depth(AV_PIX_FMT_YUV420P10, "yadif_10bit");
    test_yadif_depth(AV_PIX_FMT_YUV420P12, "yadif_12bit");
    test_yadif_depth(AV_PIX_FMT_YUV420P14, "yadif_14bit");
    test_yadif_depth(AV_PIX_FMT_YUV420P16, "yadif_16bit");
    report("vf_yadif");
}
