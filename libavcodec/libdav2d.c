/*
 * libdav2d AV2 decoder wrapper
 * Copyright (c) 2026 Deckard Player / Deckard FFmpeg contributors
 * Based on libdav1d.c by Ronald S. Bultje and James Almer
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

#include <dav2d/dav2d.h>

#include "libavutil/avassert.h"
#include "libavutil/cpu.h"
#include "libavutil/film_grain_params.h"
#include "libavutil/hdr_dynamic_metadata.h"
#include "libavutil/mastering_display_metadata.h"
#include "libavutil/imgutils.h"
#include "libavutil/mem.h"
#include "libavutil/opt.h"

#include "avcodec.h"
#include "codec_internal.h"
#include "decode.h"
#include "dovi_rpu.h"
#include "internal.h"
#include "itut35.h"

#define FF_DAV2D_MAX_THREADS     256
#define FF_DAV2D_MAX_FRAME_DELAY 256

typedef struct Libdav2dContext {
    AVClass *class;
    Dav2dContext *c;
    AVBufferPool *pool;
    DOVIContext dovi;
    size_t pool_size;

    Dav2dData data;
    AVPacket *pkt_scratch;
    AVPacket *pending_pkt;
    size_t pending_off;
    uint8_t *config_obus;
    size_t config_obus_size;
    int need_config_obus;
    int draining;
    int saw_multi_tu;
    int64_t last_out_pts;
    int64_t last_known_pts;
    int64_t frames_since_known_pts;
    int64_t est_pts_step;

    int max_frame_delay;
    int apply_grain;
    int want_grain;
    int operating_point;
    int all_layers;
} Libdav2dContext;

static const enum AVPixelFormat pix_fmt[][3] = {
    [DAV2D_PIXEL_LAYOUT_I400] = { AV_PIX_FMT_GRAY8,   AV_PIX_FMT_GRAY10,    AV_PIX_FMT_GRAY12 },
    [DAV2D_PIXEL_LAYOUT_I420] = { AV_PIX_FMT_YUV420P, AV_PIX_FMT_YUV420P10, AV_PIX_FMT_YUV420P12 },
    [DAV2D_PIXEL_LAYOUT_I422] = { AV_PIX_FMT_YUV422P, AV_PIX_FMT_YUV422P10, AV_PIX_FMT_YUV422P12 },
    [DAV2D_PIXEL_LAYOUT_I444] = { AV_PIX_FMT_YUV444P, AV_PIX_FMT_YUV444P10, AV_PIX_FMT_YUV444P12 },
};

static const enum AVPixelFormat pix_fmt_rgb[3] = {
    AV_PIX_FMT_GBRP, AV_PIX_FMT_GBRP10, AV_PIX_FMT_GBRP12,
};

static const AVRational av2_sar_table[] = {
    [DAV2D_SAR_UNKNOWN] = {   0,  1 },
    [DAV2D_SAR_1_1]     = {   1,  1 },
    [DAV2D_SAR_12_11]   = {  12, 11 },
    [DAV2D_SAR_10_11]   = {  10, 11 },
    [DAV2D_SAR_16_11]   = {  16, 11 },
    [DAV2D_SAR_40_33]   = {  40, 33 },
    [DAV2D_SAR_24_11]   = {  24, 11 },
    [DAV2D_SAR_20_11]   = {  20, 11 },
    [DAV2D_SAR_32_11]   = {  32, 11 },
    [DAV2D_SAR_80_33]   = {  80, 33 },
    [DAV2D_SAR_18_11]   = {  18, 11 },
    [DAV2D_SAR_15_11]   = {  15, 11 },
    [DAV2D_SAR_64_33]   = {  64, 33 },
    [DAV2D_SAR_160_99]  = { 160, 99 },
    [DAV2D_SAR_4_3]     = {   4,  3 },
    [DAV2D_SAR_3_2]     = {   3,  2 },
    [DAV2D_SAR_2_1]     = {   2,  1 },
};

static void libdav2d_log_callback(void *opaque, const char *fmt, va_list vl)
{
    AVCodecContext *c = opaque;

    av_vlog(c, AV_LOG_ERROR, fmt, vl);
}

static int libdav2d_picture_allocator(Dav2dPicture *p, void *cookie)
{
    Libdav2dContext *dav2d = cookie;
    const int hbd = p->p.bpc > 8;
    const int aligned_w = FFALIGN(p->p.w, 128);
    const int aligned_h = FFALIGN(p->p.h, 128);
    const int has_chroma = p->p.layout != DAV2D_PIXEL_LAYOUT_I400;
    const int ss_ver = p->p.layout == DAV2D_PIXEL_LAYOUT_I420;
    const int ss_hor = p->p.layout != DAV2D_PIXEL_LAYOUT_I444;
    ptrdiff_t y_stride, uv_stride;
    size_t y_sz, uv_sz, pic_size;
    uint8_t *aligned_ptr;
    AVBufferRef *buf;

    if (p->p.w <= 0 || p->p.h <= 0 || aligned_w <= 0 || aligned_h <= 0)
        return DAV2D_ERR(EINVAL);

    y_stride  = (ptrdiff_t)aligned_w << hbd;
    uv_stride = has_chroma ? y_stride >> ss_hor : 0;

    /* Avoid power-of-two cache set aliasing on large superblock strides,
     * matching dav2d_default_picture_alloc while preserving 64-byte alignment. */
    if (!(y_stride & 1023))
        y_stride += DAV2D_PICTURE_ALIGNMENT;
    if (!(uv_stride & 1023) && has_chroma)
        uv_stride += DAV2D_PICTURE_ALIGNMENT;

    y_sz  = (size_t)y_stride * (size_t)aligned_h;
    uv_sz = (size_t)uv_stride * (size_t)(aligned_h >> ss_ver);
    if (y_sz > SIZE_MAX / 2 || uv_sz > SIZE_MAX / 4)
        return DAV2D_ERR(ENOMEM);
    pic_size = y_sz + 2 * uv_sz;
    if (pic_size > INT_MAX - DAV2D_PICTURE_ALIGNMENT * 2)
        return DAV2D_ERR(ENOMEM);

    if (pic_size != dav2d->pool_size) {
        av_buffer_pool_uninit(&dav2d->pool);
        dav2d->pool = av_buffer_pool_init(pic_size + DAV2D_PICTURE_ALIGNMENT * 2, NULL);
        if (!dav2d->pool) {
            dav2d->pool_size = 0;
            return DAV2D_ERR(ENOMEM);
        }
        dav2d->pool_size = pic_size;
    }

    buf = av_buffer_pool_get(dav2d->pool);
    if (!buf)
        return DAV2D_ERR(ENOMEM);

    aligned_ptr = (uint8_t *)FFALIGN((uintptr_t)buf->data, DAV2D_PICTURE_ALIGNMENT);
    p->data[0] = aligned_ptr;
    p->data[1] = has_chroma ? aligned_ptr + y_sz : NULL;
    p->data[2] = has_chroma ? aligned_ptr + y_sz + uv_sz : NULL;
    p->stride[0] = y_stride;
    p->stride[1] = uv_stride;
    p->allocator_data = buf;

    return 0;
}

static void libdav2d_picture_release(Dav2dPicture *p, void *cookie)
{
    AVBufferRef *buf = p->allocator_data;

    av_buffer_unref(&buf);
}

static void libdav2d_init_params(AVCodecContext *c,
                                 const Dav2dSequenceHeader *seq,
                                 const Dav2dContentInterpretation *ci)
{
    unsigned layout = seq->layout <= DAV2D_PIXEL_LAYOUT_I444
                      ? seq->layout : DAV2D_PIXEL_LAYOUT_I420;
    unsigned hbd = seq->hbd <= 2 ? seq->hbd : 0;

    c->profile = seq->profile;
    c->level   = seq->level;

    if (ci) {
        if (ci->chroma_sample_position_present) {
            switch (ci->chr[0]) {
            case DAV2D_CHR_LEFT:
                c->chroma_sample_location = AVCHROMA_LOC_LEFT;
                break;
            case DAV2D_CHR_CENTER:
                c->chroma_sample_location = AVCHROMA_LOC_CENTER;
                break;
            case DAV2D_CHR_TOPLEFT:
                c->chroma_sample_location = AVCHROMA_LOC_TOPLEFT;
                break;
            case DAV2D_CHR_TOP:
                c->chroma_sample_location = AVCHROMA_LOC_TOP;
                break;
            case DAV2D_CHR_BOTTOMLEFT:
                c->chroma_sample_location = AVCHROMA_LOC_BOTTOMLEFT;
                break;
            case DAV2D_CHR_BOTTOM:
                c->chroma_sample_location = AVCHROMA_LOC_BOTTOM;
                break;
            default:
                c->chroma_sample_location = AVCHROMA_LOC_UNSPECIFIED;
                break;
            }
        }
        if (ci->color_description_present) {
            c->colorspace      = (enum AVColorSpace) ci->color.mtrx;
            c->color_primaries = (enum AVColorPrimaries) ci->color.pri;
            c->color_trc       = (enum AVColorTransferCharacteristic) ci->color.trc;
            c->color_range     = ci->color.range ? AVCOL_RANGE_JPEG : AVCOL_RANGE_MPEG;
        }
        if (ci->timing_info_present && ci->timing.equal_elemental_interval &&
            ci->timing.num_units_in_display_tick && ci->timing.time_scale &&
            ci->timing.num_ticks_per_elemental_duration) {
            int64_t den = (int64_t)ci->timing.num_units_in_display_tick *
                          (int64_t)ci->timing.num_ticks_per_elemental_duration;
            av_reduce(&c->framerate.num, &c->framerate.den,
                      ci->timing.time_scale, den, INT_MAX);
        }
    }

    if (layout == DAV2D_PIXEL_LAYOUT_I444 && c->colorspace == AVCOL_SPC_RGB)
        c->pix_fmt = pix_fmt_rgb[hbd];
    else
        c->pix_fmt = pix_fmt[layout][hbd];
}

/* Annex-B OBU types used for ISOBMFF (av2C/av02/au02) & multi-TU IVF handling */
#define FF_AV2_OBU_SEQ_HDR         1
#define FF_AV2_OBU_TD              2
#define FF_AV2_OBU_CLOSED_LOOP_KEY 4
#define FF_AV2_OBU_OPEN_LOOP_KEY   5
#define FF_AV2_OBU_META_SHORT      8
#define FF_AV2_OBU_META_GROUP      9
#define FF_AV2_OBU_LCR             16
#define FF_AV2_OBU_ATLAS_SEG       17
#define FF_AV2_OBU_OPS             18
#define FF_AV2_OBU_MSDO            20
#define FF_AV2_OBU_RAS_FRAME       21
#define FF_AV2_OBU_PADDING         25
#define FF_AV2_GLOBAL_XLAYER_ID    31

static const uint8_t ff_av2_td_bytes[2] = { 0x01, 0x08 };

typedef struct Av2ObuSlice {
    const uint8_t *data;
    size_t total_len;
    uint8_t obu_type;
    uint8_t xlayer_id;
    uint8_t is_global_prefix_meta;
} Av2ObuSlice;

static size_t av2_read_uleb128(const uint8_t *buf, size_t sz, uint64_t *val)
{
    uint64_t v = 0;
    unsigned shift = 0;
    for (size_t i = 0; i < sz && i < 8; i++) {
        uint8_t b = buf[i];
        v |= (uint64_t)(b & 0x7fu) << shift;
        if (!(b & 0x80u)) {
            *val = v;
            return i + 1;
        }
        shift += 7;
    }
    return 0;
}

static int av2_parse_next_obu(const uint8_t *buf, size_t sz, Av2ObuSlice *out)
{
    uint64_t obu_len = 0;
    size_t leb = av2_read_uleb128(buf, sz, &obu_len);
    const uint8_t *hdr;
    uint8_t ext_flag, obu_type, xlayer_id;
    size_t hdr_len = 1;

    if (!leb || !obu_len || obu_len > sz - leb)
        return 0;

    hdr = buf + leb;
    ext_flag = (hdr[0] >> 7) & 1u;
    obu_type = (hdr[0] >> 2) & 0x1fu;
    if (ext_flag) {
        if (obu_len < 2)
            return 0;
        xlayer_id = hdr[1] & 0x1fu;
        hdr_len = 2;
    } else if (obu_type == FF_AV2_OBU_TD || obu_type == FF_AV2_OBU_MSDO ||
               obu_type == FF_AV2_OBU_LCR || obu_type == FF_AV2_OBU_OPS ||
               obu_type == FF_AV2_OBU_ATLAS_SEG || obu_type == FF_AV2_OBU_PADDING) {
        xlayer_id = FF_AV2_GLOBAL_XLAYER_ID;
    } else {
        xlayer_id = 0;
    }

    out->data = buf;
    out->total_len = leb + (size_t)obu_len;
    out->obu_type = obu_type;
    out->xlayer_id = xlayer_id;
    out->is_global_prefix_meta = 0;
    if ((obu_type == FF_AV2_OBU_META_SHORT || obu_type == FF_AV2_OBU_META_GROUP) &&
        xlayer_id == FF_AV2_GLOBAL_XLAYER_ID && obu_len > hdr_len) {
        if (!((hdr[hdr_len] >> 7) & 1u))
            out->is_global_prefix_meta = 1;
    }
    return 1;
}

static size_t av2_find_next_td(const uint8_t *buf, size_t sz, size_t start_off)
{
    size_t off = start_off;
    int seen_first_obu = 0;
    while (off < sz) {
        Av2ObuSlice s;
        if (!av2_parse_next_obu(buf + off, sz - off, &s))
            return sz;
        if (seen_first_obu && s.obu_type == FF_AV2_OBU_TD)
            return off;
        seen_first_obu = 1;
        off += s.total_len;
    }
    return sz;
}

static int libdav2d_set_config_obus(AVCodecContext *c,
                                    const uint8_t *extradata,
                                    int extradata_size)
{
    Libdav2dContext *dav2d = c->priv_data;
    Dav2dSequenceHeader seq;
    const uint8_t *cfg_ptr = NULL;
    size_t cfg_len = 0;
    int res;

    if (!extradata || extradata_size <= 0)
        return 0;

    res = dav2d_parse_sequence_header(&seq, extradata, (size_t)extradata_size);
    if (res >= 0) {
        cfg_ptr = extradata;
        cfg_len = (size_t)extradata_size;
    } else if (extradata_size > 2) {
        /* Standard av2-isobmff OutOfBandAV2CodecConfigurationBox ('av2C'):
         * 2-byte prefix (reserved1, config_obus_count_minus1) + Annex-B config_obu[]. */
        res = dav2d_parse_sequence_header(&seq, extradata + 2, (size_t)extradata_size - 2);
        if (res >= 0) {
            cfg_ptr = extradata + 2;
            cfg_len = (size_t)extradata_size - 2;
        }
    }
    if (!cfg_ptr && extradata_size > 4 && (extradata[0] & 0x80)) {
        /* Fallback for 4-byte prefixed configuration records. */
        res = dav2d_parse_sequence_header(&seq, extradata + 4, (size_t)extradata_size - 4);
        if (res >= 0) {
            cfg_ptr = extradata + 4;
            cfg_len = (size_t)extradata_size - 4;
        }
    }
    if (!cfg_ptr)
        return 0; /* In-band au2C or no sequence header OBU in extradata; wait for in-band OBU. */

    /* Keep only valid Annex-B OBUs from the configuration record. */
    {
        size_t valid_len = 0;
        while (valid_len < cfg_len) {
            Av2ObuSlice s;
            if (!av2_parse_next_obu(cfg_ptr + valid_len, cfg_len - valid_len, &s))
                break;
            valid_len += s.total_len;
        }
        if (valid_len > 0) {
            uint8_t *copy = av_malloc(valid_len);
            if (!copy)
                return AVERROR(ENOMEM);
            memcpy(copy, cfg_ptr, valid_len);
            av_free(dav2d->config_obus);
            dav2d->config_obus = copy;
            dav2d->config_obus_size = valid_len;
            dav2d->need_config_obus = 1;
        }
    }

    libdav2d_init_params(c, &seq, NULL);
    return ff_set_dimensions(c, seq.max_width, seq.max_height);
}

static int libdav2d_parse_extradata(AVCodecContext *c)
{
    return libdav2d_set_config_obus(c, c->extradata, c->extradata_size);
}

static av_cold int libdav2d_init(AVCodecContext *c)
{
    Libdav2dContext *dav2d = c->priv_data;
    Dav2dSettings s;
    int threads = c->thread_count;
    const AVPacketSideData *sd;
    int res;

    av_log(c, AV_LOG_VERBOSE, "libdav2d %s\n", dav2d_version());

    dav2d_default_settings(&s);
    s.logger.cookie = c;
    s.logger.callback = libdav2d_log_callback;
    s.allocator.cookie = dav2d;
    s.allocator.alloc_picture_callback = libdav2d_picture_allocator;
    s.allocator.release_picture_callback = libdav2d_picture_release;
    s.frame_size_limit = (unsigned)FFMIN(c->max_pixels, UINT_MAX);

    if (dav2d->apply_grain >= 0)
        dav2d->want_grain = dav2d->apply_grain;
    else
        dav2d->want_grain = !(c->export_side_data & AV_CODEC_EXPORT_DATA_FILM_GRAIN);
    /* Apply film grain lazily in libdav2d_receive_frame() so seek-discarded
     * reference frames never pay display-only film-grain synthesis cost. */
    s.apply_grain = 0;

    s.all_layers = dav2d->all_layers;
    if (dav2d->operating_point >= 0)
        s.operating_point = dav2d->operating_point;
    s.strict_std_compliance = c->strict_std_compliance > 0;

    s.n_threads = threads > 0 ? (unsigned)FFMIN(threads, FF_DAV2D_MAX_THREADS) : 0;
    if (dav2d->max_frame_delay > 0 && (c->flags & AV_CODEC_FLAG_LOW_DELAY))
        av_log(c, AV_LOG_WARNING, "Low delay mode requested, forcing max_frame_delay 1\n");
    s.max_frame_delay = (c->flags & AV_CODEC_FLAG_LOW_DELAY) ? 1 : (unsigned)dav2d->max_frame_delay;
    av_log(c, AV_LOG_DEBUG, "Using %u threads, %u max_frame_delay\n",
           s.n_threads, s.max_frame_delay);

    if (c->skip_frame >= AVDISCARD_NONKEY)
        s.decode_frame_type = DAV2D_DECODEFRAMETYPE_KEY;
    else if (c->skip_frame >= AVDISCARD_NONINTRA)
        s.decode_frame_type = DAV2D_DECODEFRAMETYPE_INTRA;
    else if (c->skip_frame >= AVDISCARD_NONREF)
        s.decode_frame_type = DAV2D_DECODEFRAMETYPE_REFERENCE;

    res = libdav2d_parse_extradata(c);
    if (res < 0)
        return res;

    res = dav2d_open(&dav2d->c, &s);
    if (res < 0)
        return AVERROR(ENOMEM);

    res = dav2d_get_frame_delay(&s);
    if (res < 0)
        return AVERROR_EXTERNAL;
    c->delay = res > 1 ? res : 0;

    dav2d->dovi.logctx = c;
    dav2d->dovi.cfg.dv_profile = 10;
    dav2d->last_out_pts = AV_NOPTS_VALUE;
    dav2d->last_known_pts = AV_NOPTS_VALUE;
    sd = ff_get_coded_side_data(c, AV_PKT_DATA_DOVI_CONF);
    if (sd && sd->size >= sizeof(dav2d->dovi.cfg))
        dav2d->dovi.cfg = *(AVDOVIDecoderConfigurationRecord *) sd->data;

    return 0;
}

static void libdav2d_flush(AVCodecContext *c)
{
    Libdav2dContext *dav2d = c->priv_data;

    dav2d_data_unref(&dav2d->data);
    if (dav2d->pkt_scratch)
        av_packet_unref(dav2d->pkt_scratch);
    av_packet_free(&dav2d->pending_pkt);
    dav2d->pending_off = 0;
    if (dav2d->config_obus_size > 0)
        dav2d->need_config_obus = 1;
    dav2d->draining = 0;
    dav2d->last_out_pts = AV_NOPTS_VALUE;
    dav2d->last_known_pts = AV_NOPTS_VALUE;
    dav2d->frames_since_known_pts = 0;
    dav2d->est_pts_step = 0;
    dav2d_flush(dav2d->c);
}

static void libdav2d_data_free(const uint8_t *data, void *opaque)
{
    AVBufferRef *buf = opaque;

    av_buffer_unref(&buf);
}

static void libdav2d_user_data_free(const uint8_t *data, void *opaque)
{
    AVPacket *pkt = opaque;

    av_assert0(data == opaque);
    av_packet_free(&pkt);
}

static int libdav2d_wrap_tu(AVCodecContext *c, Dav2dData *data,
                            const uint8_t *buf, size_t sz,
                            AVPacket *owned_pkt, AVBufferRef *shared_buf,
                            int pkt_is_key)
{
    Libdav2dContext *dav2d = c->priv_data;
    Av2ObuSlice first;
    int first_valid = av2_parse_next_obu(buf, sz, &first);
    int has_leading_td = first_valid && first.obu_type == FF_AV2_OBU_TD;
    int has_seq_hdr = 0, has_rap = 0;
    int inject_td, inject_cfg, res;

    if (first_valid) {
        size_t off = 0;
        while (off < sz) {
            Av2ObuSlice s;
            if (!av2_parse_next_obu(buf + off, sz - off, &s))
                break;
            if (s.obu_type == FF_AV2_OBU_SEQ_HDR)
                has_seq_hdr = 1;
            else if (s.obu_type == FF_AV2_OBU_CLOSED_LOOP_KEY ||
                     s.obu_type == FF_AV2_OBU_OPEN_LOOP_KEY ||
                     s.obu_type == FF_AV2_OBU_RAS_FRAME)
                has_rap = 1;
            off += s.total_len;
        }
    }

    inject_td = first_valid && !has_leading_td;
    inject_cfg = (dav2d->config_obus_size > 0) && !has_seq_hdr &&
                 (dav2d->need_config_obus || pkt_is_key || has_rap);

    if (!inject_td && !inject_cfg) {
        if (owned_pkt && owned_pkt->buf) {
            res = dav2d_data_wrap(data, buf, sz, libdav2d_data_free, owned_pkt->buf);
            if (res < 0) {
                av_packet_free(&owned_pkt);
                return res;
            }
            owned_pkt->buf = NULL;
        } else if (shared_buf) {
            AVBufferRef *ref = av_buffer_ref(shared_buf);
            if (!ref) {
                av_packet_free(&owned_pkt);
                return AVERROR(ENOMEM);
            }
            res = dav2d_data_wrap(data, buf, sz, libdav2d_data_free, ref);
            if (res < 0) {
                av_buffer_unref(&ref);
                av_packet_free(&owned_pkt);
                return res;
            }
        } else {
            uint8_t *dst = dav2d_data_create(data, sz);
            if (!dst) {
                av_packet_free(&owned_pkt);
                return AVERROR(ENOMEM);
            }
            memcpy(dst, buf, sz);
        }
    } else {
        /* Assemble Annex-B Temporal Unit per av2-isobmff / AV2 §7.3.5:
         * TD + global config OBUs + sample global prefix metadata + grouped HLS config OBUs + remaining sample OBUs. */
        size_t max_sz = sz + (inject_td ? sizeof(ff_av2_td_bytes) : 0) +
                        (inject_cfg ? dav2d->config_obus_size : 0);
        uint8_t *dst = dav2d_data_create(data, max_sz);
        uint8_t *out = dst;
        size_t sample_off = 0;

        if (!dst) {
            av_packet_free(&owned_pkt);
            return AVERROR(ENOMEM);
        }

        if (has_leading_td) {
            memcpy(out, first.data, first.total_len);
            out += first.total_len;
            sample_off = first.total_len;
        } else if (inject_td) {
            memcpy(out, ff_av2_td_bytes, sizeof(ff_av2_td_bytes));
            out += sizeof(ff_av2_td_bytes);
        }

        if (inject_cfg) {
            size_t cfg_off = 0;
            /* 1) Global-scope config OBUs (xlayer_id == 31) */
            while (cfg_off < dav2d->config_obus_size) {
                Av2ObuSlice cs;
                if (!av2_parse_next_obu(dav2d->config_obus + cfg_off,
                                        dav2d->config_obus_size - cfg_off, &cs) ||
                    cs.xlayer_id != FF_AV2_GLOBAL_XLAYER_ID)
                    break;
                memcpy(out, cs.data, cs.total_len);
                out += cs.total_len;
                cfg_off += cs.total_len;
            }
            /* 2) Sample global prefix metadata OBUs */
            while (sample_off < sz) {
                Av2ObuSlice ss;
                if (!av2_parse_next_obu(buf + sample_off, sz - sample_off, &ss) ||
                    !ss.is_global_prefix_meta)
                    break;
                memcpy(out, ss.data, ss.total_len);
                out += ss.total_len;
                sample_off += ss.total_len;
            }
            /* 3) Grouped HLS config OBUs (xlayer_id < 31, including Sequence Header) */
            if (cfg_off < dav2d->config_obus_size) {
                size_t rem = dav2d->config_obus_size - cfg_off;
                memcpy(out, dav2d->config_obus + cfg_off, rem);
                out += rem;
            }
            dav2d->need_config_obus = 0;
        }

        if (sample_off < sz) {
            memcpy(out, buf + sample_off, sz - sample_off);
            out += sz - sample_off;
        }
        data->sz = (size_t)(out - dst);
    }

    if (owned_pkt) {
        res = dav2d_data_wrap_user_data(data, (const uint8_t *)owned_pkt,
                                        libdav2d_user_data_free, owned_pkt);
        if (res < 0) {
            av_packet_free(&owned_pkt);
            dav2d_data_unref(data);
            return res;
        }
    }
    return 0;
}

static int libdav2d_receive_frame_internal(AVCodecContext *c, Dav2dPicture *p)
{
    Libdav2dContext *dav2d = c->priv_data;
    Dav2dData *data = &dav2d->data;
    int res;

    if (!data->sz && !dav2d->draining) {
        if (dav2d->pending_pkt) {
            AVPacket *pp = dav2d->pending_pkt;
            size_t next_off = av2_find_next_td(pp->data, (size_t)pp->size, dav2d->pending_off);
            size_t tu_sz = next_off - dav2d->pending_off;
            const uint8_t *tu_ptr = pp->data + dav2d->pending_off;
            int is_last = (next_off >= (size_t)pp->size);

            if (is_last) {
                dav2d->pending_pkt = NULL;
                dav2d->pending_off = 0;
                res = libdav2d_wrap_tu(c, data, tu_ptr, tu_sz, pp, NULL,
                                       !!(pp->flags & AV_PKT_FLAG_KEY));
            } else {
                dav2d->pending_off = next_off;
                res = libdav2d_wrap_tu(c, data, tu_ptr, tu_sz, NULL, pp->buf, 0);
            }
            if (res < 0)
                return res;
        } else {
            AVPacket *pkt;
            if (!dav2d->pkt_scratch) {
                dav2d->pkt_scratch = av_packet_alloc();
                if (!dav2d->pkt_scratch)
                    return AVERROR(ENOMEM);
            }
            pkt = dav2d->pkt_scratch;

            res = ff_decode_get_packet(c, pkt);
            if (res < 0 && res != AVERROR_EOF)
                return res;

            if (res == AVERROR_EOF) {
                dav2d->draining = 1;
                dav2d_send_data(dav2d->c, NULL);
            } else if (pkt->size) {
                size_t new_ed_sz = 0;
                const uint8_t *new_ed;
                AVPacket *owned;
                size_t first_tu_end;

                if (c->skip_frame >= AVDISCARD_ALL) {
                    av_packet_unref(pkt);
                    return AVERROR(EAGAIN);
                }

                new_ed = av_packet_get_side_data(pkt, AV_PKT_DATA_NEW_EXTRADATA, &new_ed_sz);
                if (new_ed && new_ed_sz > 0 && new_ed_sz <= INT_MAX) {
                    res = libdav2d_set_config_obus(c, new_ed, (int)new_ed_sz);
                    if (res < 0) {
                        av_packet_unref(pkt);
                        return res;
                    }
                }

                owned = av_packet_alloc();
                if (!owned) {
                    av_packet_unref(pkt);
                    return AVERROR(ENOMEM);
                }
                av_packet_move_ref(owned, pkt);

                first_tu_end = av2_find_next_td(owned->data, (size_t)owned->size, 0);
                if (first_tu_end < (size_t)owned->size) {
                    /* Multi-TU superframe packet (e.g. SVT-AV2 IVF): split on Temporal
                     * Delimiter boundaries so earlier buffered pyramid frames do not
                     * inherit the final displayed frame's PTS and jump backwards on output. */
                    dav2d->saw_multi_tu = 1;
                    dav2d->pending_pkt = owned;
                    dav2d->pending_off = first_tu_end;
                    res = libdav2d_wrap_tu(c, data, owned->data, first_tu_end,
                                           NULL, owned->buf, 0);
                } else {
                    res = libdav2d_wrap_tu(c, data, owned->data, (size_t)owned->size,
                                           owned, NULL, !!(owned->flags & AV_PKT_FLAG_KEY));
                }
                if (res < 0)
                    return res;
            } else {
                return AVERROR(EAGAIN);
            }
        }
    }

    if (data->sz) {
        res = dav2d_send_data(dav2d->c, data);
        if (res < 0) {
            if (res == DAV2D_ERR(EINVAL))
                res = AVERROR_INVALIDDATA;
            if (res != DAV2D_ERR(EAGAIN)) {
                dav2d_data_unref(data);
                return res;
            }
        }
    }

    res = dav2d_get_picture(dav2d->c, p);
    if (res < 0) {
        if (res == DAV2D_EOF) {
            res = AVERROR_EOF;
        } else if (res == DAV2D_ERR(EINVAL)) {
            dav2d_data_unref(data);
            res = AVERROR_INVALIDDATA;
        } else if (res == DAV2D_ERR(EAGAIN)) {
            res = (dav2d->draining || c->internal->draining) ? AVERROR_EOF : 1;
        }
    }

    return res;
}

static int parse_itut_t35_metadata(Libdav2dContext *dav2d,
                                   const Dav2dITUTT35 *itut_t35,
                                   AVCodecContext *c,
                                   AVFrame *frame)
{
    FFITUTT35 itut35 = { .country_code = itut_t35->country_code };
    FFITUTT35Aux aux = { .dovi = &dav2d->dovi };
    int res;

    res = ff_itut_t35_parse_buffer(&itut35, itut_t35->payload, itut_t35->payload_size,
                                   FF_ITUT_T35_FLAG_COUNTRY_CODE);
    if (res <= 0)
        return res;

    return ff_itut_t35_parse_payload_to_frame(&itut35, &aux, c, frame);
}

static int libdav2d_receive_frame(AVCodecContext *c, AVFrame *frame)
{
    Libdav2dContext *dav2d = c->priv_data;
    Dav2dPicture pic = { 0 }, *p = &pic;
    const AVPacket *pkt;
    enum Dav2dEventFlags event_flags = 0;
    int res;

    do {
        res = libdav2d_receive_frame_internal(c, p);
    } while (res > 0);

    if (res < 0)
        return res;

    if (dav2d->want_grain && p->frame_hdr->film_grain.present && p->fgm) {
        const AVPacket *upkt = (const AVPacket *)p->m.user_data.data;
        if (!(upkt && (upkt->flags & AV_PKT_FLAG_DISCARD))) {
            Dav2dPicture grained = { 0 };
            res = dav2d_apply_grain(dav2d->c, &grained, p);
            if (res < 0) {
                dav2d_picture_unref(p);
                return res == DAV2D_ERR(ENOMEM) ? AVERROR(ENOMEM) : AVERROR_EXTERNAL;
            }
            dav2d_picture_unref(p);
            pic = grained;
        }
    }

    av_assert0(p->data[0] && p->allocator_data);

    frame->buf[0] = av_buffer_ref(p->allocator_data);
    if (!frame->buf[0]) {
        dav2d_picture_unref(p);
        return AVERROR(ENOMEM);
    }

    frame->data[0] = p->data[0];
    frame->data[1] = p->data[1];
    frame->data[2] = p->data[2];
    frame->linesize[0] = (int)p->stride[0];
    frame->linesize[1] = (int)p->stride[1];
    frame->linesize[2] = (int)p->stride[1];

    dav2d_get_event_flags(dav2d->c, &event_flags);
    if (c->pix_fmt == AV_PIX_FMT_NONE || (event_flags & DAV2D_EVENT_FLAG_NEW_SEQUENCE) || p->ci)
        libdav2d_init_params(c, p->seq_hdr, p->ci);

    res = ff_decode_frame_props(c, frame);
    if (res < 0)
        goto fail;

    frame->width  = p->p.w;
    frame->height = p->p.h;
    if (c->width != p->p.w || c->height != p->p.h) {
        res = ff_set_dimensions(c, p->p.w, p->p.h);
        if (res < 0)
            goto fail;
    }

    if (p->ci && p->ci->aspect_ratio_info_present) {
        AVRational sar = { 0, 1 };
        if (p->ci->sar.type == DAV2D_SAR_EXPLICIT && p->ci->sar.w && p->ci->sar.h) {
            av_reduce(&sar.num, &sar.den, p->ci->sar.w, p->ci->sar.h, INT_MAX);
        } else if (p->ci->sar.type < FF_ARRAY_ELEMS(av2_sar_table)) {
            sar = av2_sar_table[p->ci->sar.type];
        }
        frame->sample_aspect_ratio = sar;
        ff_set_sar(c, sar);
    }

    pkt = (const AVPacket *)p->m.user_data.data;
    if (pkt) {
        res = ff_decode_frame_props_from_pkt(c, frame, pkt);
        if (res < 0)
            goto fail;
        if (frame->pts != AV_NOPTS_VALUE) {
            if (dav2d->last_known_pts != AV_NOPTS_VALUE &&
                dav2d->frames_since_known_pts > 0 &&
                frame->pts > dav2d->last_known_pts) {
                int64_t delta = frame->pts - dav2d->last_known_pts;
                int64_t step = delta / dav2d->frames_since_known_pts;
                if (step > 0)
                    dav2d->est_pts_step = step;
            }
            dav2d->last_known_pts = frame->pts;
            dav2d->frames_since_known_pts = 1;
            dav2d->last_out_pts = frame->pts;
        }
    } else if (dav2d->saw_multi_tu) {
        frame->pts = AV_NOPTS_VALUE;
        frame->pkt_dts = AV_NOPTS_VALUE;
        if (dav2d->last_out_pts != AV_NOPTS_VALUE && dav2d->est_pts_step > 0) {
            frame->pts = dav2d->last_out_pts + dav2d->est_pts_step;
            dav2d->last_out_pts = frame->pts;
        }
        dav2d->frames_since_known_pts++;
    }

    if (p->frame_hdr->frame_type == DAV2D_FRAME_TYPE_KEY)
        frame->flags |= AV_FRAME_FLAG_KEY;
    else
        frame->flags &= ~AV_FRAME_FLAG_KEY;

    switch (p->frame_hdr->frame_type) {
    case DAV2D_FRAME_TYPE_KEY:
    case DAV2D_FRAME_TYPE_INTRA:
        frame->pict_type = AV_PICTURE_TYPE_I;
        break;
    case DAV2D_FRAME_TYPE_INTER:
        frame->pict_type = AV_PICTURE_TYPE_P;
        break;
    case DAV2D_FRAME_TYPE_SWITCH:
        frame->pict_type = AV_PICTURE_TYPE_SP;
        break;
    default:
        res = AVERROR_INVALIDDATA;
        goto fail;
    }

    if (p->mastering_display) {
        AVMasteringDisplayMetadata *mastering;

        res = ff_decode_mastering_display_new(c, frame, &mastering);
        if (res < 0)
            goto fail;

        if (mastering) {
            for (int i = 0; i < 3; i++) {
                mastering->display_primaries[i][0] = av_make_q(p->mastering_display->primaries[i][0], 1 << 16);
                mastering->display_primaries[i][1] = av_make_q(p->mastering_display->primaries[i][1], 1 << 16);
            }
            mastering->white_point[0] = av_make_q(p->mastering_display->white_point[0], 1 << 16);
            mastering->white_point[1] = av_make_q(p->mastering_display->white_point[1], 1 << 16);

            mastering->max_luminance = av_make_q(p->mastering_display->max_luminance, 1 << 8);
            mastering->min_luminance = av_make_q(p->mastering_display->min_luminance, 1 << 14);

            mastering->has_primaries = 1;
            mastering->has_luminance = 1;
        }
    }

    if (p->content_light) {
        AVContentLightMetadata *light;

        res = ff_decode_content_light_new(c, frame, &light);
        if (res < 0)
            goto fail;

        if (light) {
            light->MaxCLL  = p->content_light->max_content_light_level;
            light->MaxFALL = p->content_light->max_frame_average_light_level;
        }
    }

    if (p->itut_t35) {
        for (size_t i = 0; i < p->n_itut_t35; i++) {
            res = parse_itut_t35_metadata(dav2d, &p->itut_t35[i], c, frame);
            if (res < 0)
                goto fail;
        }
    }

    res = ff_attach_decode_data(c, frame);
    if (res < 0)
        goto fail;

    res = 0;
fail:
    dav2d_picture_unref(p);
    if (res < 0)
        av_frame_unref(frame);
    return res;
}

static av_cold int libdav2d_close(AVCodecContext *c)
{
    Libdav2dContext *dav2d = c->priv_data;

    av_buffer_pool_uninit(&dav2d->pool);
    ff_dovi_ctx_unref(&dav2d->dovi);
    dav2d_data_unref(&dav2d->data);
    av_packet_free(&dav2d->pkt_scratch);
    av_packet_free(&dav2d->pending_pkt);
    av_freep(&dav2d->config_obus);
    dav2d_close(&dav2d->c);

    return 0;
}

#define OFFSET(x) offsetof(Libdav2dContext, x)
#define VD AV_OPT_FLAG_VIDEO_PARAM | AV_OPT_FLAG_DECODING_PARAM
static const AVOption libdav2d_options[] = {
    { "max_frame_delay", "Max frame delay", OFFSET(max_frame_delay), AV_OPT_TYPE_INT, { .i64 = 0 }, 0, FF_DAV2D_MAX_FRAME_DELAY, VD },
    { "filmgrain", "Apply Film Grain", OFFSET(apply_grain), AV_OPT_TYPE_BOOL, { .i64 = -1 }, -1, 1, VD },
    { "oppoint", "Select an operating point of the scalable bitstream", OFFSET(operating_point), AV_OPT_TYPE_INT, { .i64 = -1 }, -1, 31, VD },
    { "alllayers", "Output all spatial layers", OFFSET(all_layers), AV_OPT_TYPE_BOOL, { .i64 = 1 }, 0, 1, VD },
    { NULL }
};

static const AVClass libdav2d_class = {
    .class_name = "libdav2d decoder",
    .item_name  = av_default_item_name,
    .option     = libdav2d_options,
    .version    = LIBAVUTIL_VERSION_INT,
};

const FFCodec ff_libdav2d_decoder = {
    .p.name         = "libdav2d",
    CODEC_LONG_NAME("dav2d AV2 decoder by VideoLAN"),
    .p.type         = AVMEDIA_TYPE_VIDEO,
    .p.id           = AV_CODEC_ID_AV2,
    .priv_data_size = sizeof(Libdav2dContext),
    .init           = libdav2d_init,
    .close          = libdav2d_close,
    .flush          = libdav2d_flush,
    FF_CODEC_RECEIVE_FRAME_CB(libdav2d_receive_frame),
    .p.capabilities = AV_CODEC_CAP_DELAY | AV_CODEC_CAP_OTHER_THREADS,
    .caps_internal  = FF_CODEC_CAP_SETS_FRAME_PROPS |
                      FF_CODEC_CAP_AUTO_THREADS,
    .p.priv_class   = &libdav2d_class,
    .p.wrapper_name = "libdav2d",
};
