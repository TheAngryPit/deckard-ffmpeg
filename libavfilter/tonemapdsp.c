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

#include "config.h"

#include "libavutil/attributes.h"
#include "libavutil/common.h"
#include "tonemapdsp.h"

#define TONEMAP_EPS 1e-6f

static av_always_inline void desat_pixel(float *r, float *g, float *b,
                                         float cr, float cg, float cb, float desat)
{
    float luma = cr * *r + cg * *g + cb * *b;
    float num = FFMAX(luma - desat, TONEMAP_EPS);
    float den = FFMAX(luma, TONEMAP_EPS);
    float overbright = num / den;
    float one_minus_ob = 1.0f - overbright;
    float luma_ob = luma * overbright;
    *r = *r * one_minus_ob + luma_ob;
    *g = *g * one_minus_ob + luma_ob;
    *b = *b * one_minus_ob + luma_ob;
}

static void tonemap_hable_c(float *dst_r, float *dst_g, float *dst_b,
                            const float *src_r, const float *src_g, const float *src_b,
                            ptrdiff_t width, const ToneMapParams *p)
{
    const float c1 = p->p0;
    const float c0 = p->p1;
    const float desat = p->desat;

    if (desat > 0.0f) {
        const float cr = p->cr, cg = p->cg, cb = p->cb;
        for (ptrdiff_t x = 0; x < width; x++) {
            float r = src_r[x], g = src_g[x], b = src_b[x];
            float sig, scale;
            desat_pixel(&r, &g, &b, cr, cg, cb, desat);
            sig = FFMAX(FFMAX3(r, g, b), TONEMAP_EPS);
            scale = (c1 * sig + c0) / (sig * (0.15f * sig + 0.50f) + 0.06f);
            dst_r[x] = r * scale;
            dst_g[x] = g * scale;
            dst_b[x] = b * scale;
        }
    } else {
        for (ptrdiff_t x = 0; x < width; x++) {
            float r = src_r[x], g = src_g[x], b = src_b[x];
            float sig = FFMAX(FFMAX3(r, g, b), TONEMAP_EPS);
            float scale = (c1 * sig + c0) / (sig * (0.15f * sig + 0.50f) + 0.06f);
            dst_r[x] = r * scale;
            dst_g[x] = g * scale;
            dst_b[x] = b * scale;
        }
    }
}

static void tonemap_mobius_c(float *dst_r, float *dst_g, float *dst_b,
                             const float *src_r, const float *src_g, const float *src_b,
                             ptrdiff_t width, const ToneMapParams *p)
{
    const float j = p->p0;
    const float a = p->p1;
    const float mb = p->p2;
    const float c = p->p3;
    const float desat = p->desat;

    if (desat > 0.0f) {
        const float cr = p->cr, cg = p->cg, cb = p->cb;
        for (ptrdiff_t x = 0; x < width; x++) {
            float r = src_r[x], g = src_g[x], b = src_b[x];
            float sig, scale;
            desat_pixel(&r, &g, &b, cr, cg, cb, desat);
            sig = FFMAX(FFMAX3(r, g, b), TONEMAP_EPS);
            scale = sig > j ? (c * (sig + a)) / (sig * (sig + mb)) : 1.0f;
            dst_r[x] = r * scale;
            dst_g[x] = g * scale;
            dst_b[x] = b * scale;
        }
    } else {
        for (ptrdiff_t x = 0; x < width; x++) {
            float r = src_r[x], g = src_g[x], b = src_b[x];
            float sig = FFMAX(FFMAX3(r, g, b), TONEMAP_EPS);
            float scale = sig > j ? (c * (sig + a)) / (sig * (sig + mb)) : 1.0f;
            dst_r[x] = r * scale;
            dst_g[x] = g * scale;
            dst_b[x] = b * scale;
        }
    }
}

static void tonemap_reinhard_c(float *dst_r, float *dst_g, float *dst_b,
                               const float *src_r, const float *src_g, const float *src_b,
                               ptrdiff_t width, const ToneMapParams *p)
{
    const float param = p->p0;
    const float num = p->p1;
    const float desat = p->desat;

    if (desat > 0.0f) {
        const float cr = p->cr, cg = p->cg, cb = p->cb;
        for (ptrdiff_t x = 0; x < width; x++) {
            float r = src_r[x], g = src_g[x], b = src_b[x];
            float sig, scale;
            desat_pixel(&r, &g, &b, cr, cg, cb, desat);
            sig = FFMAX(FFMAX3(r, g, b), TONEMAP_EPS);
            scale = num / (sig + param);
            dst_r[x] = r * scale;
            dst_g[x] = g * scale;
            dst_b[x] = b * scale;
        }
    } else {
        for (ptrdiff_t x = 0; x < width; x++) {
            float r = src_r[x], g = src_g[x], b = src_b[x];
            float sig = FFMAX(FFMAX3(r, g, b), TONEMAP_EPS);
            float scale = num / (sig + param);
            dst_r[x] = r * scale;
            dst_g[x] = g * scale;
            dst_b[x] = b * scale;
        }
    }
}

static void tonemap_clip_c(float *dst_r, float *dst_g, float *dst_b,
                           const float *src_r, const float *src_g, const float *src_b,
                           ptrdiff_t width, const ToneMapParams *p)
{
    const float param = p->p0;
    const float desat = p->desat;

    if (desat > 0.0f) {
        const float cr = p->cr, cg = p->cg, cb = p->cb;
        for (ptrdiff_t x = 0; x < width; x++) {
            float r = src_r[x], g = src_g[x], b = src_b[x];
            float sig, mapped, scale;
            desat_pixel(&r, &g, &b, cr, cg, cb, desat);
            sig = FFMAX(FFMAX3(r, g, b), TONEMAP_EPS);
            mapped = av_clipf(sig * param, 0.0f, 1.0f);
            scale = mapped / sig;
            dst_r[x] = r * scale;
            dst_g[x] = g * scale;
            dst_b[x] = b * scale;
        }
    } else {
        for (ptrdiff_t x = 0; x < width; x++) {
            float r = src_r[x], g = src_g[x], b = src_b[x];
            float sig = FFMAX(FFMAX3(r, g, b), TONEMAP_EPS);
            float mapped = av_clipf(sig * param, 0.0f, 1.0f);
            float scale = mapped / sig;
            dst_r[x] = r * scale;
            dst_g[x] = g * scale;
            dst_b[x] = b * scale;
        }
    }
}

static void tonemap_linear_c(float *dst_r, float *dst_g, float *dst_b,
                             const float *src_r, const float *src_g, const float *src_b,
                             ptrdiff_t width, const ToneMapParams *p)
{
    const float scale = p->p0;
    const float desat = p->desat;

    if (desat > 0.0f) {
        const float cr = p->cr, cg = p->cg, cb = p->cb;
        for (ptrdiff_t x = 0; x < width; x++) {
            float r = src_r[x], g = src_g[x], b = src_b[x];
            desat_pixel(&r, &g, &b, cr, cg, cb, desat);
            dst_r[x] = r * scale;
            dst_g[x] = g * scale;
            dst_b[x] = b * scale;
        }
    } else {
        for (ptrdiff_t x = 0; x < width; x++) {
            dst_r[x] = src_r[x] * scale;
            dst_g[x] = src_g[x] * scale;
            dst_b[x] = src_b[x] * scale;
        }
    }
}

av_cold void ff_tonemapdsp_init(ToneMapDSPContext *dsp)
{
    dsp->tonemap_hable    = tonemap_hable_c;
    dsp->tonemap_mobius   = tonemap_mobius_c;
    dsp->tonemap_reinhard = tonemap_reinhard_c;
    dsp->tonemap_clip     = tonemap_clip_c;
    dsp->tonemap_linear   = tonemap_linear_c;

#if ARCH_X86 && HAVE_X86ASM
    ff_tonemapdsp_init_x86(dsp);
#elif ARCH_AARCH64
    ff_tonemapdsp_init_aarch64(dsp);
#endif
}
