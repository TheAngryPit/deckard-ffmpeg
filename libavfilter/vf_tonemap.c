/*
 * Copyright (c) 2017 Vittorio Giovara <vittorio.giovara@gmail.com>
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

/**
 * @file
 * tonemap algorithms
 */

#include <float.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

#include "libavutil/csp.h"
#include "libavutil/imgutils.h"
#include "libavutil/internal.h"
#include "libavutil/intfloat.h"
#include "libavutil/intreadwrite.h"
#include "libavutil/opt.h"
#include "libavutil/pixdesc.h"

#include "avfilter.h"
#include "colorspace.h"
#include "filters.h"
#include "tonemapdsp.h"
#include "video.h"

enum TonemapAlgorithm {
    TONEMAP_NONE,
    TONEMAP_LINEAR,
    TONEMAP_GAMMA,
    TONEMAP_CLIP,
    TONEMAP_REINHARD,
    TONEMAP_HABLE,
    TONEMAP_MOBIUS,
    TONEMAP_MAX,
};

typedef struct TonemapContext {
    const AVClass *class;

    /* enum TonemapAlgorithm */
    int tonemap;
    double param;
    double desat;
    double peak;

    const AVLumaCoefficients *coeffs;
    ToneMapDSPContext dsp;
} TonemapContext;

static av_cold int init(AVFilterContext *ctx)
{
    TonemapContext *s = ctx->priv;

    switch(s->tonemap) {
    case TONEMAP_GAMMA:
        if (isnan(s->param))
            s->param = 1.8f;
        break;
    case TONEMAP_REINHARD:
        if (!isnan(s->param))
            s->param = (1.0f - s->param) / s->param;
        break;
    case TONEMAP_MOBIUS:
        if (isnan(s->param))
            s->param = 0.3f;
        break;
    }

    if (isnan(s->param))
        s->param = 1.0f;

    ff_tonemapdsp_init(&s->dsp);

    return 0;
}

static void tonemap_gamma_row(float *dst_r, float *dst_g, float *dst_b,
                              const float *src_r, const float *src_g, const float *src_b,
                              ptrdiff_t width, const ToneMapParams *p,
                              double inv_peak, double inv_param, float low_scale)
{
    const float desat = p->desat;

    if (desat > 0.0f) {
        const float cr = p->cr, cg = p->cg, cb = p->cb;
        for (ptrdiff_t x = 0; x < width; x++) {
            float r = src_r[x], g = src_g[x], b = src_b[x];
            float luma = cr * r + cg * g + cb * b;
            float overbright = FFMAX(luma - desat, 1e-6f) / FFMAX(luma, 1e-6f);
            float one_minus_ob = 1.0f - overbright;
            float luma_ob = luma * overbright;
            float sig, scale;

            r = r * one_minus_ob + luma_ob;
            g = g * one_minus_ob + luma_ob;
            b = b * one_minus_ob + luma_ob;
            sig = FFMAX(FFMAX3(r, g, b), 1e-6f);
            scale = sig > 0.05f ? (float)pow(sig * inv_peak, inv_param) / sig : low_scale;
            dst_r[x] = r * scale;
            dst_g[x] = g * scale;
            dst_b[x] = b * scale;
        }
    } else {
        for (ptrdiff_t x = 0; x < width; x++) {
            float r = src_r[x], g = src_g[x], b = src_b[x];
            float sig = FFMAX(FFMAX3(r, g, b), 1e-6f);
            float scale = sig > 0.05f ? (float)pow(sig * inv_peak, inv_param) / sig : low_scale;
            dst_r[x] = r * scale;
            dst_g[x] = g * scale;
            dst_b[x] = b * scale;
        }
    }
}

typedef struct ThreadData {
    AVFrame *in, *out;
    const AVPixFmtDescriptor *desc;
    const AVPixFmtDescriptor *odesc;
    ToneMapParams params;
    double gamma_inv_peak;
    double gamma_inv_param;
    float gamma_low_scale;
} ThreadData;

static int tonemap_slice(AVFilterContext *ctx, void *arg, int jobnr, int nb_jobs)
{
    TonemapContext *s = ctx->priv;
    ThreadData *td = arg;
    AVFrame *in = td->in;
    AVFrame *out = td->out;
    const AVPixFmtDescriptor *desc = td->desc;
    const AVPixFmtDescriptor *odesc = td->odesc;
    const int slice_start = ff_slice_pos(in->height, jobnr, nb_jobs);
    const int slice_end = ff_slice_pos(in->height, jobnr + 1, nb_jobs);
    const int in_map[3]  = { desc->comp[0].plane,  desc->comp[1].plane,  desc->comp[2].plane  };
    const int out_map[3] = { odesc->comp[0].plane, odesc->comp[1].plane, odesc->comp[2].plane };
    const ptrdiff_t width = out->width;
    tonemap_row_fn row_fn = NULL;

    switch (s->tonemap) {
    case TONEMAP_HABLE:    row_fn = s->dsp.tonemap_hable;    break;
    case TONEMAP_MOBIUS:   row_fn = s->dsp.tonemap_mobius;   break;
    case TONEMAP_REINHARD: row_fn = s->dsp.tonemap_reinhard; break;
    case TONEMAP_CLIP:     row_fn = s->dsp.tonemap_clip;     break;
    case TONEMAP_LINEAR:   row_fn = s->dsp.tonemap_linear;   break;
    case TONEMAP_NONE:
        if (td->params.desat > 0.0f)
            row_fn = s->dsp.tonemap_linear;
        break;
    default:
        break;
    }

    if (row_fn) {
        for (int y = slice_start; y < slice_end; y++) {
            const float *src_r = (const float *)(in->data[in_map[0]] + y * in->linesize[in_map[0]]);
            const float *src_g = (const float *)(in->data[in_map[1]] + y * in->linesize[in_map[1]]);
            const float *src_b = (const float *)(in->data[in_map[2]] + y * in->linesize[in_map[2]]);
            float *dst_r = (float *)(out->data[out_map[0]] + y * out->linesize[out_map[0]]);
            float *dst_g = (float *)(out->data[out_map[1]] + y * out->linesize[out_map[1]]);
            float *dst_b = (float *)(out->data[out_map[2]] + y * out->linesize[out_map[2]]);

            row_fn(dst_r, dst_g, dst_b, src_r, src_g, src_b, width, &td->params);
        }
    } else if (s->tonemap == TONEMAP_GAMMA) {
        for (int y = slice_start; y < slice_end; y++) {
            const float *src_r = (const float *)(in->data[in_map[0]] + y * in->linesize[in_map[0]]);
            const float *src_g = (const float *)(in->data[in_map[1]] + y * in->linesize[in_map[1]]);
            const float *src_b = (const float *)(in->data[in_map[2]] + y * in->linesize[in_map[2]]);
            float *dst_r = (float *)(out->data[out_map[0]] + y * out->linesize[out_map[0]]);
            float *dst_g = (float *)(out->data[out_map[1]] + y * out->linesize[out_map[1]]);
            float *dst_b = (float *)(out->data[out_map[2]] + y * out->linesize[out_map[2]]);

            tonemap_gamma_row(dst_r, dst_g, dst_b, src_r, src_g, src_b, width, &td->params,
                              td->gamma_inv_peak, td->gamma_inv_param, td->gamma_low_scale);
        }
    } else {
        const size_t row_bytes = (size_t)width * sizeof(float);
        for (int y = slice_start; y < slice_end; y++) {
            memcpy(out->data[out_map[0]] + y * out->linesize[out_map[0]],
                   in->data[in_map[0]]   + y * in->linesize[in_map[0]], row_bytes);
            memcpy(out->data[out_map[1]] + y * out->linesize[out_map[1]],
                   in->data[in_map[1]]   + y * in->linesize[in_map[1]], row_bytes);
            memcpy(out->data[out_map[2]] + y * out->linesize[out_map[2]],
                   in->data[in_map[2]]   + y * in->linesize[in_map[2]], row_bytes);
        }
    }

    return 0;
}

static int filter_frame(AVFilterLink *link, AVFrame *in)
{
    AVFilterContext *ctx = link->dst;
    TonemapContext *s = ctx->priv;
    AVFilterLink *outlink = ctx->outputs[0];
    ThreadData td;
    AVFrame *out;
    const AVPixFmtDescriptor *desc = av_pix_fmt_desc_get(link->format);
    const AVPixFmtDescriptor *odesc = av_pix_fmt_desc_get(outlink->format);
    int ret, x, y;
    double peak = s->peak;

    if (!desc || !odesc) {
        av_frame_free(&in);
        return AVERROR_BUG;
    }

    out = ff_get_video_buffer(outlink, outlink->w, outlink->h);
    if (!out) {
        av_frame_free(&in);
        return AVERROR(ENOMEM);
    }

    ret = av_frame_copy_props(out, in);
    if (ret < 0) {
        av_frame_free(&in);
        av_frame_free(&out);
        return ret;
    }

    /* input and output transfer will be linear */
    if (in->color_trc == AVCOL_TRC_UNSPECIFIED) {
        av_log(ctx, AV_LOG_WARNING, "Untagged transfer, assuming linear light\n");
        out->color_trc = AVCOL_TRC_LINEAR;
    } else if (in->color_trc != AVCOL_TRC_LINEAR)
        av_log(ctx, AV_LOG_WARNING, "Tonemapping works on linear light only\n");

    /* read peak from side data if not passed in */
    if (!peak) {
        peak = ff_determine_signal_peak(in);
        av_log(ctx, AV_LOG_DEBUG, "Computed signal peak: %f\n", peak);
    }

    /* load original color space even if pixel format is RGB to compute overbrights */
    s->coeffs = av_csp_luma_coeffs_from_avcsp(in->colorspace);
    if (s->desat > 0 && (in->colorspace == AVCOL_SPC_UNSPECIFIED || !s->coeffs)) {
        if (in->colorspace == AVCOL_SPC_UNSPECIFIED)
            av_log(ctx, AV_LOG_WARNING, "Missing color space information, ");
        else if (!s->coeffs)
            av_log(ctx, AV_LOG_WARNING, "Unsupported color space '%s', ",
                   av_color_space_name(in->colorspace));
        av_log(ctx, AV_LOG_WARNING, "desaturation is disabled\n");
        s->desat = 0;
    }

    /* hoist per-frame invariants for row DSP kernels */
    memset(&td, 0, sizeof(td));
    td.out = out;
    td.in = in;
    td.desc = desc;
    td.odesc = odesc;
    td.params.desat = (float)s->desat;
    if (s->desat > 0 && s->coeffs) {
        td.params.cr = (float)av_q2d(s->coeffs->cr);
        td.params.cg = (float)av_q2d(s->coeffs->cg);
        td.params.cb = (float)av_q2d(s->coeffs->cb);
    }

    switch (s->tonemap) {
    default:
    case TONEMAP_NONE:
        td.params.p0 = 1.0f;
        break;
    case TONEMAP_LINEAR:
        td.params.p0 = (float)(s->param / peak);
        break;
    case TONEMAP_GAMMA:
        td.gamma_inv_peak  = 1.0 / peak;
        td.gamma_inv_param = 1.0 / s->param;
        td.gamma_low_scale = (float)(pow(0.05 / peak, 1.0 / s->param) / 0.05);
        break;
    case TONEMAP_CLIP:
        td.params.p0 = (float)s->param;
        break;
    case TONEMAP_REINHARD:
        td.params.p0 = (float)s->param;
        td.params.p1 = (float)((peak + s->param) / peak);
        break;
    case TONEMAP_HABLE: {
        double hp = (peak * (0.14 * peak + 1.0 / 60.0)) /
                    (peak * (0.15 * peak + 0.50) + 0.06);
        td.params.p0 = (float)(0.14 / hp);
        td.params.p1 = (float)((1.0 / 60.0) / hp);
        break;
    }
    case TONEMAP_MOBIUS: {
        double j = s->param;
        double a = -j * j * (peak - 1.0) / (j * j - 2.0 * j + peak);
        double b = (j * j - 2.0 * j * peak + peak) / FFMAX(peak - 1.0, 1e-6);
        double c = (b * b + 2.0 * b * j + j * j) / (b - a);
        td.params.p0 = (float)j;
        td.params.p1 = (float)a;
        td.params.p2 = (float)b;
        td.params.p3 = (float)c;
        break;
    }
    }

    ff_filter_execute(ctx, tonemap_slice, &td, NULL,
                      FFMIN(in->height, ff_filter_get_nb_threads(ctx)));

    /* copy/generate alpha if needed */
    if (desc->flags & AV_PIX_FMT_FLAG_ALPHA && odesc->flags & AV_PIX_FMT_FLAG_ALPHA) {
        av_image_copy_plane(out->data[3], out->linesize[3],
                            in->data[3], in->linesize[3],
                            out->width * odesc->comp[3].step, outlink->h);
    } else if (odesc->flags & AV_PIX_FMT_FLAG_ALPHA) {
        for (y = 0; y < out->height; y++) {
            for (x = 0; x < out->width; x++) {
                AV_WN32(out->data[3] + x * odesc->comp[3].step + y * out->linesize[3],
                        av_float2int(1.0f));
            }
        }
    }

    av_frame_free(&in);

    ff_update_hdr_metadata(out, peak);

    return ff_filter_frame(outlink, out);
}

#define OFFSET(x) offsetof(TonemapContext, x)
#define FLAGS AV_OPT_FLAG_VIDEO_PARAM | AV_OPT_FLAG_FILTERING_PARAM
static const AVOption tonemap_options[] = {
    { "tonemap",      "tonemap algorithm selection", OFFSET(tonemap), AV_OPT_TYPE_INT, {.i64 = TONEMAP_NONE}, TONEMAP_NONE, TONEMAP_MAX - 1, FLAGS, .unit = "tonemap" },
    {     "none",     0, 0, AV_OPT_TYPE_CONST, {.i64 = TONEMAP_NONE},              0, 0, FLAGS, .unit = "tonemap" },
    {     "linear",   0, 0, AV_OPT_TYPE_CONST, {.i64 = TONEMAP_LINEAR},            0, 0, FLAGS, .unit = "tonemap" },
    {     "gamma",    0, 0, AV_OPT_TYPE_CONST, {.i64 = TONEMAP_GAMMA},             0, 0, FLAGS, .unit = "tonemap" },
    {     "clip",     0, 0, AV_OPT_TYPE_CONST, {.i64 = TONEMAP_CLIP},              0, 0, FLAGS, .unit = "tonemap" },
    {     "reinhard", 0, 0, AV_OPT_TYPE_CONST, {.i64 = TONEMAP_REINHARD},          0, 0, FLAGS, .unit = "tonemap" },
    {     "hable",    0, 0, AV_OPT_TYPE_CONST, {.i64 = TONEMAP_HABLE},             0, 0, FLAGS, .unit = "tonemap" },
    {     "mobius",   0, 0, AV_OPT_TYPE_CONST, {.i64 = TONEMAP_MOBIUS},            0, 0, FLAGS, .unit = "tonemap" },
    { "param",        "tonemap parameter", OFFSET(param), AV_OPT_TYPE_DOUBLE, {.dbl = NAN}, DBL_MIN, DBL_MAX, FLAGS },
    { "desat",        "desaturation strength", OFFSET(desat), AV_OPT_TYPE_DOUBLE, {.dbl = 2}, 0, DBL_MAX, FLAGS },
    { "peak",         "signal peak override", OFFSET(peak), AV_OPT_TYPE_DOUBLE, {.dbl = 0}, 0, DBL_MAX, FLAGS },
    { NULL }
};

AVFILTER_DEFINE_CLASS(tonemap);

static const AVFilterPad tonemap_inputs[] = {
    {
        .name         = "default",
        .type         = AVMEDIA_TYPE_VIDEO,
        .filter_frame = filter_frame,
    },
};

const FFFilter ff_vf_tonemap = {
    .p.name          = "tonemap",
    .p.description   = NULL_IF_CONFIG_SMALL("Conversion to/from different dynamic ranges."),
    .p.priv_class    = &tonemap_class,
    .p.flags         = AVFILTER_FLAG_SLICE_THREADS,
    .init            = init,
    .priv_size       = sizeof(TonemapContext),
    FILTER_INPUTS(tonemap_inputs),
    FILTER_OUTPUTS(ff_video_default_filterpad),
    FILTER_PIXFMTS(AV_PIX_FMT_GBRPF32, AV_PIX_FMT_GBRAPF32),
};
