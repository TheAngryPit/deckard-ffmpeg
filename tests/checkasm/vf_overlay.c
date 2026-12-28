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
 * Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
 */

#include <string.h>
#include "checkasm.h"
#include "libavutil/intreadwrite.h"
#include "libavutil/mem_internal.h"
#include "libavfilter/vf_overlay.h"

#define FAST_DIV255_REF(x) ((((x) + 128) + (((x) + 128) >> 8)) >> 8)
#define MAX_W 512

static int overlay_row_44_ref(uint8_t *d, uint8_t *da, uint8_t *s, uint8_t *a,
                              int w, ptrdiff_t alinesize)
{
    for (int k = 0; k < w; k++)
        d[k] = FAST_DIV255_REF(d[k] * (255 - a[k]) + s[k] * a[k]);
    return w;
}

static int overlay_row_22_ref(uint8_t *d, uint8_t *da, uint8_t *s, uint8_t *a,
                              int w, ptrdiff_t alinesize)
{
    int limit = w > 0 ? w - 1 : 0;
    for (int k = 0; k < limit; k++) {
        int a0 = a[2 * k], a1 = a[2 * k + 1];
        int alpha = (a0 + ((a0 + a1) >> 1)) >> 1;
        d[k] = FAST_DIV255_REF(d[k] * (255 - alpha) + s[k] * alpha);
    }
    return limit;
}

static int overlay_row_20_ref(uint8_t *d, uint8_t *da, uint8_t *s, uint8_t *a,
                              int w, ptrdiff_t alinesize)
{
    int limit = w > 0 ? w - 1 : 0;
    const uint8_t *a2 = a + alinesize;
    for (int k = 0; k < limit; k++) {
        int alpha = (a[2 * k] + a[2 * k + 1] + a2[2 * k] + a2[2 * k + 1]) >> 2;
        d[k] = FAST_DIV255_REF(d[k] * (255 - alpha) + s[k] * alpha);
    }
    return limit;
}

static void check_row(int (*fn)(uint8_t *, uint8_t *, uint8_t *, uint8_t *, int, ptrdiff_t),
                      int (*ref)(uint8_t *, uint8_t *, uint8_t *, uint8_t *, int, ptrdiff_t),
                      const char *name, int hsub, int vsub)
{
    LOCAL_ALIGNED_32(uint8_t, dst0, [MAX_W + 64]);
    LOCAL_ALIGNED_32(uint8_t, dst1, [MAX_W + 64]);
    LOCAL_ALIGNED_32(uint8_t, src,  [MAX_W + 64]);
    LOCAL_ALIGNED_32(uint8_t, abuf, [3 * (2 * MAX_W + 64)]);
    const ptrdiff_t alinesize = 2 * MAX_W + 64;
    static const int widths[] = { 1, 7, 8, 9, 15, 16, 17, 23, 24, 31, 32, 33, 47, 63, 64, 65, 127, 256, 511, 512 };

    declare_func(int, uint8_t *d, uint8_t *da, uint8_t *s, uint8_t *a, int w, ptrdiff_t alinesize);

    if (!fn)
        return;

    if (check_func(fn, "%s", name)) {
        for (int ti = 0; ti < (int)FF_ARRAY_ELEMS(widths); ti++) {
            int w = widths[ti];
            int align = (ti & 7);
            ptrdiff_t als = (ti & 1) ? -alinesize : alinesize;
            uint8_t *a_ptr = abuf + alinesize + align;

            for (int i = 0; i < MAX_W + 64; i++) {
                dst0[i] = dst1[i] = rnd();
                src[i] = rnd();
            }
            for (int i = 0; i < 3 * (2 * MAX_W + 64); i++)
                abuf[i] = rnd();

            int c = call_new(dst1 + align, NULL, src + align, a_ptr, w, als);
            int max_c = (hsub || vsub) ? (w > 0 ? w - 1 : 0) : w;
            if (c < 0 || c > max_c)
                fail();
            if (c > 0)
                ref(dst0 + align, NULL, src + align, a_ptr, (hsub || vsub) ? c + 1 : c, als);
            if (memcmp(dst0, dst1, MAX_W + 64))
                fail();
        }
        bench_new(dst1, NULL, src, abuf + alinesize, (hsub || vsub) ? 513 : 512, alinesize);
    }
}

static void init_overlay_ctx(AVFilterContext *ctx, OverlayContext *s,
                             AVFilterLink *links[2], AVFilterLink *l0, AVFilterLink *l1,
                             int fmt, enum AVPixelFormat main_fmt, enum AVAlphaMode ov_alpha,
                             int set_ref)
{
    memset(ctx, 0, sizeof(*ctx));
    memset(s, 0, sizeof(*s));
    memset(l0, 0, sizeof(*l0));
    memset(l1, 0, sizeof(*l1));
    l0->format = main_fmt;
    l0->alpha_mode = AVALPHA_MODE_STRAIGHT;
    l1->format = AV_PIX_FMT_YUVA420P;
    l1->alpha_mode = ov_alpha;
    links[0] = l0;
    links[1] = l1;
    ctx->priv = s;
    ctx->inputs = links;
    s->format = fmt;
    s->main_has_alpha = 0;
    if (set_ref) {
        s->blend_row[0] = overlay_row_44_ref;
        if (fmt == OVERLAY_FORMAT_YUV420)
            s->blend_row[1] = s->blend_row[2] = overlay_row_20_ref;
        else if (fmt == OVERLAY_FORMAT_YUV422)
            s->blend_row[1] = s->blend_row[2] = overlay_row_22_ref;
        else
            s->blend_row[1] = s->blend_row[2] = overlay_row_44_ref;
    }
#if ARCH_X86 && HAVE_X86ASM
    ff_overlay_init_x86(ctx);
#elif ARCH_AARCH64
    ff_overlay_init_aarch64(ctx);
#endif
}

void checkasm_check_vf_overlay(void)
{
    AVFilterContext ctx;
    OverlayContext s;
    AVFilterLink *links[2], l0, l1;

    /* Upstream bug regression check: premultiplied overlay on straight main must NOT bind straight-alpha SIMD */
    init_overlay_ctx(&ctx, &s, links, &l0, &l1, OVERLAY_FORMAT_YUV420,
                     AV_PIX_FMT_YUV420P, AVALPHA_MODE_PREMULTIPLIED, 0);
    if (s.blend_row[0] || s.blend_row[1] || s.blend_row[2]) {
        fprintf(stderr, "vf_overlay: premultiplied overlay erroneously bound straight-alpha SIMD!\n");
        fail();
    }

    init_overlay_ctx(&ctx, &s, links, &l0, &l1, OVERLAY_FORMAT_YUV444,
                     AV_PIX_FMT_YUV444P, AVALPHA_MODE_STRAIGHT, 1);
    check_row(s.blend_row[0], overlay_row_44_ref, "overlay_row_44", 0, 0);

    init_overlay_ctx(&ctx, &s, links, &l0, &l1, OVERLAY_FORMAT_YUV422,
                     AV_PIX_FMT_YUV422P, AVALPHA_MODE_STRAIGHT, 1);
    check_row(s.blend_row[1], overlay_row_22_ref, "overlay_row_22", 1, 0);

    init_overlay_ctx(&ctx, &s, links, &l0, &l1, OVERLAY_FORMAT_YUV420,
                     AV_PIX_FMT_YUV420P, AVALPHA_MODE_STRAIGHT, 1);
    check_row(s.blend_row[1], overlay_row_20_ref, "overlay_row_20", 1, 1);

    report("vf_overlay");
}
