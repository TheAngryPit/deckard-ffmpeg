/*
 * AArch64 NEON optimizations for lut3d / haldclut filters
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

#include <float.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#include "config.h"
#include "libavutil/attributes.h"
#include "libavutil/common.h"
#include "libavutil/cpu.h"
#include "libavutil/intfloat.h"
#include "libavutil/aarch64/cpu.h"
#include "libavfilter/filters.h"
#include "libavfilter/lut3d.h"

#if HAVE_NEON

/* Layout matches offsets in vf_lut3d_neon.S:
 *   [+ 0] lut        (8B)
 *   [+ 8] stride_r   (4B) = lutsize2 * 12
 *   [+12] stride_g   (4B) = lutsize  * 12
 *   [+16] lut_max_f  (4B) \
 *   [+20] scale_r    (4B)  | 16B-aligned quad loaded via ldr q31, [x7, #16]
 *   [+24] scale_g    (4B)  |
 *   [+28] scale_b    (4B) /
 *   [+32] lut_max_i  (4B)
 */
typedef struct LUT3DNeonParams {
    const struct rgbvec *lut;
    int32_t stride_r;
    int32_t stride_g;
    float   lut_max_f;
    float   scale_r;
    float   scale_g;
    float   scale_b;
    int32_t lut_max_i;
    int32_t reserved;
} LUT3DNeonParams;

typedef void (*lut3d_pf32_row_fn)(float *dstr, float *dstg, float *dstb,
                                  const float *srcr, const float *srcg,
                                  const float *srcb, int width,
                                  const LUT3DNeonParams *p);

typedef void (*lut3d_p16_row_fn)(uint16_t *dstr, uint16_t *dstg, uint16_t *dstb,
                                 const uint16_t *srcr, const uint16_t *srcg,
                                 const uint16_t *srcb, int width,
                                 const LUT3DNeonParams *p);

void ff_lut3d_tetrahedral_pf32_row_neon(float *dstr, float *dstg, float *dstb,
                                        const float *srcr, const float *srcg,
                                        const float *srcb, int width,
                                        const LUT3DNeonParams *p);
void ff_lut3d_tetrahedral_p16_row_neon(uint16_t *dstr, uint16_t *dstg, uint16_t *dstb,
                                       const uint16_t *srcr, const uint16_t *srcg,
                                       const uint16_t *srcb, int width,
                                       const LUT3DNeonParams *p);
void ff_lut3d_trilinear_pf32_row_neon(float *dstr, float *dstg, float *dstb,
                                      const float *srcr, const float *srcg,
                                      const float *srcb, int width,
                                      const LUT3DNeonParams *p);
void ff_lut3d_trilinear_p16_row_neon(uint16_t *dstr, uint16_t *dstg, uint16_t *dstb,
                                     const uint16_t *srcr, const uint16_t *srcg,
                                     const uint16_t *srcb, int width,
                                     const LUT3DNeonParams *p);

static inline float sanitizef_neon(float f)
{
    union av_intfloat32 t;
    t.f = f;
    if ((t.i & 0x7F800000U) == 0x7F800000U) {
        if (t.i & 0x007FFFFFU)
            return 0.0f;
        return (t.i & 0x80000000U) ? -FLT_MAX : FLT_MAX;
    }
    return f;
}

static inline float prelut_1d_linear(const Lut3DPreLut *prelut, int idx, float s)
{
    const int lut_max = prelut->size - 1;
    const float scaled = (s - prelut->min[idx]) * prelut->scale[idx];
    const float x = av_clipf(scaled, 0.0f, (float)lut_max);
    const int prev = (int)x;
    const int next = FFMIN(prev + 1, lut_max);
    const float p = prelut->lut[idx][prev];
    const float n = prelut->lut[idx][next];
    return p + (n - p) * (x - (float)prev);
}

static inline void fill_neon_params(LUT3DNeonParams *p, const LUT3DContext *lut3d)
{
    const float lut_max = (float)(lut3d->lutsize - 1);
    p->lut       = lut3d->lut;
    p->stride_r  = lut3d->lutsize2 * (int32_t)sizeof(struct rgbvec);
    p->stride_g  = lut3d->lutsize  * (int32_t)sizeof(struct rgbvec);
    p->lut_max_f = lut_max;
    p->scale_r   = lut3d->scale.r * lut_max;
    p->scale_g   = lut3d->scale.g * lut_max;
    p->scale_b   = lut3d->scale.b * lut_max;
    p->lut_max_i = lut3d->lutsize - 1;
    p->reserved  = 0;
}

static int run_pf32_slice_neon(AVFilterContext *ctx, void *arg,
                               int jobnr, int nb_jobs,
                               lut3d_pf32_row_fn row_fn)
{
    const LUT3DContext *lut3d = ctx->priv;
    const Lut3DPreLut *prelut = &lut3d->prelut;
    const ThreadData *td = arg;
    const AVFrame *in  = td->in;
    const AVFrame *out = td->out;
    const int width = in->width;
    const int slice_start = ff_slice_pos(in->height, jobnr, nb_jobs);
    const int slice_end   = ff_slice_pos(in->height, jobnr + 1, nb_jobs);
    const int has_alpha   = in->linesize[3] && out != in && in->data[3] && out->data[3];
    LUT3DNeonParams p;
    uint8_t *grow, *brow, *rrow, *arow;
    const uint8_t *srcgrow, *srcbrow, *srcrrow, *srcarow;

    if (width <= 0 || slice_start >= slice_end)
        return 0;

    fill_neon_params(&p, lut3d);

    grow    = out->data[0] + (ptrdiff_t)slice_start * out->linesize[0];
    brow    = out->data[1] + (ptrdiff_t)slice_start * out->linesize[1];
    rrow    = out->data[2] + (ptrdiff_t)slice_start * out->linesize[2];
    arow    = has_alpha ? out->data[3] + (ptrdiff_t)slice_start * out->linesize[3] : NULL;
    srcgrow = in->data[0]  + (ptrdiff_t)slice_start * in->linesize[0];
    srcbrow = in->data[1]  + (ptrdiff_t)slice_start * in->linesize[1];
    srcrrow = in->data[2]  + (ptrdiff_t)slice_start * in->linesize[2];
    srcarow = has_alpha ? in->data[3]  + (ptrdiff_t)slice_start * in->linesize[3] : NULL;

    for (int y = slice_start; y < slice_end; y++) {
        float *dstg = (float *)grow;
        float *dstb = (float *)brow;
        float *dstr = (float *)rrow;
        const float *srcg = (const float *)srcgrow;
        const float *srcb = (const float *)srcbrow;
        const float *srcr = (const float *)srcrrow;

        if (prelut->size <= 0) {
            row_fn(dstr, dstg, dstb, srcr, srcg, srcb, width, &p);
        } else {
            float tr[64], tg[64], tb[64];
            for (int x = 0; x < width; x += 64) {
                int n = FFMIN(64, width - x);
                for (int i = 0; i < n; i++) {
                    tr[i] = prelut_1d_linear(prelut, 0, sanitizef_neon(srcr[x + i]));
                    tg[i] = prelut_1d_linear(prelut, 1, sanitizef_neon(srcg[x + i]));
                    tb[i] = prelut_1d_linear(prelut, 2, sanitizef_neon(srcb[x + i]));
                }
                row_fn(dstr + x, dstg + x, dstb + x, tr, tg, tb, n, &p);
            }
        }

        if (has_alpha) {
            memcpy(arow, srcarow, (size_t)width * sizeof(float));
            arow    += out->linesize[3];
            srcarow += in->linesize[3];
        }

        grow    += out->linesize[0];
        brow    += out->linesize[1];
        rrow    += out->linesize[2];
        srcgrow += in->linesize[0];
        srcbrow += in->linesize[1];
        srcrrow += in->linesize[2];
    }

    return 0;
}

static int run_p16_slice_neon(AVFilterContext *ctx, void *arg,
                              int jobnr, int nb_jobs,
                              lut3d_p16_row_fn p16_row_fn,
                              lut3d_pf32_row_fn pf32_row_fn)
{
    const LUT3DContext *lut3d = ctx->priv;
    const Lut3DPreLut *prelut = &lut3d->prelut;
    const ThreadData *td = arg;
    const AVFrame *in  = td->in;
    const AVFrame *out = td->out;
    const int width = in->width;
    const int slice_start = ff_slice_pos(in->height, jobnr, nb_jobs);
    const int slice_end   = ff_slice_pos(in->height, jobnr + 1, nb_jobs);
    const int has_alpha   = in->linesize[3] && out != in && in->data[3] && out->data[3];
    const float scale_f   = 1.0f / 65535.0f;
    LUT3DNeonParams p;
    uint8_t *grow, *brow, *rrow, *arow;
    const uint8_t *srcgrow, *srcbrow, *srcrrow, *srcarow;

    if (width <= 0 || slice_start >= slice_end)
        return 0;

    fill_neon_params(&p, lut3d);

    grow    = out->data[0] + (ptrdiff_t)slice_start * out->linesize[0];
    brow    = out->data[1] + (ptrdiff_t)slice_start * out->linesize[1];
    rrow    = out->data[2] + (ptrdiff_t)slice_start * out->linesize[2];
    arow    = has_alpha ? out->data[3] + (ptrdiff_t)slice_start * out->linesize[3] : NULL;
    srcgrow = in->data[0]  + (ptrdiff_t)slice_start * in->linesize[0];
    srcbrow = in->data[1]  + (ptrdiff_t)slice_start * in->linesize[1];
    srcrrow = in->data[2]  + (ptrdiff_t)slice_start * in->linesize[2];
    srcarow = has_alpha ? in->data[3]  + (ptrdiff_t)slice_start * in->linesize[3] : NULL;

    for (int y = slice_start; y < slice_end; y++) {
        uint16_t *dstg = (uint16_t *)grow;
        uint16_t *dstb = (uint16_t *)brow;
        uint16_t *dstr = (uint16_t *)rrow;
        const uint16_t *srcg = (const uint16_t *)srcgrow;
        const uint16_t *srcb = (const uint16_t *)srcbrow;
        const uint16_t *srcr = (const uint16_t *)srcrrow;

        if (prelut->size <= 0) {
            p16_row_fn(dstr, dstg, dstb, srcr, srcg, srcb, width, &p);
        } else {
            float tr[64], tg[64], tb[64];
            float or_[64], og[64], ob[64];
            for (int x = 0; x < width; x += 64) {
                int n = FFMIN(64, width - x);
                for (int i = 0; i < n; i++) {
                    tr[i] = prelut_1d_linear(prelut, 0, srcr[x + i] * scale_f);
                    tg[i] = prelut_1d_linear(prelut, 1, srcg[x + i] * scale_f);
                    tb[i] = prelut_1d_linear(prelut, 2, srcb[x + i] * scale_f);
                }
                pf32_row_fn(or_, og, ob, tr, tg, tb, n, &p);
                for (int i = 0; i < n; i++) {
                    dstr[x + i] = (uint16_t)av_clipf(or_[i] * 65535.0f, 0.0f, 65535.0f);
                    dstg[x + i] = (uint16_t)av_clipf(og[i]  * 65535.0f, 0.0f, 65535.0f);
                    dstb[x + i] = (uint16_t)av_clipf(ob[i]  * 65535.0f, 0.0f, 65535.0f);
                }
            }
        }

        if (has_alpha) {
            memcpy(arow, srcarow, (size_t)width * sizeof(uint16_t));
            arow    += out->linesize[3];
            srcarow += in->linesize[3];
        }

        grow    += out->linesize[0];
        brow    += out->linesize[1];
        rrow    += out->linesize[2];
        srcgrow += in->linesize[0];
        srcbrow += in->linesize[1];
        srcrrow += in->linesize[2];
    }

    return 0;
}

static int interp_tetrahedral_pf32_neon(AVFilterContext *ctx, void *arg,
                                        int jobnr, int nb_jobs)
{
    return run_pf32_slice_neon(ctx, arg, jobnr, nb_jobs,
                               ff_lut3d_tetrahedral_pf32_row_neon);
}

static int interp_trilinear_pf32_neon(AVFilterContext *ctx, void *arg,
                                      int jobnr, int nb_jobs)
{
    return run_pf32_slice_neon(ctx, arg, jobnr, nb_jobs,
                               ff_lut3d_trilinear_pf32_row_neon);
}

static int interp_tetrahedral_p16_neon(AVFilterContext *ctx, void *arg,
                                       int jobnr, int nb_jobs)
{
    return run_p16_slice_neon(ctx, arg, jobnr, nb_jobs,
                              ff_lut3d_tetrahedral_p16_row_neon,
                              ff_lut3d_tetrahedral_pf32_row_neon);
}

static int interp_trilinear_p16_neon(AVFilterContext *ctx, void *arg,
                                     int jobnr, int nb_jobs)
{
    return run_p16_slice_neon(ctx, arg, jobnr, nb_jobs,
                              ff_lut3d_trilinear_p16_row_neon,
                              ff_lut3d_trilinear_pf32_row_neon);
}

#endif /* HAVE_NEON */

av_cold void ff_lut3d_init_aarch64(LUT3DContext *s, const AVPixFmtDescriptor *desc)
{
#if HAVE_NEON
    int cpu_flags = av_get_cpu_flags();
    int planar    = desc->flags & AV_PIX_FMT_FLAG_PLANAR;
    int isfloat   = desc->flags & AV_PIX_FMT_FLAG_FLOAT;
    int depth     = desc->comp[0].depth;

    if (!have_neon(cpu_flags) || !planar)
        return;

    if (s->interpolation == INTERPOLATE_TETRAHEDRAL) {
        if (isfloat)
            s->interp = interp_tetrahedral_pf32_neon;
        else if (depth == 16)
            s->interp = interp_tetrahedral_p16_neon;
    } else if (s->interpolation == INTERPOLATE_TRILINEAR) {
        if (isfloat)
            s->interp = interp_trilinear_pf32_neon;
        else if (depth == 16)
            s->interp = interp_trilinear_p16_neon;
    }
#endif
}
