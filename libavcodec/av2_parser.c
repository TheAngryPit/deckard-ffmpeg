/*
 * AV2 parser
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

#include <stddef.h>
#include <stdint.h>

#include "avcodec.h"
#include "parser_internal.h"

/* AV2 Annex-B OBU types relevant for lightweight container parsing */
#define AV2_OBU_SEQ_HDR         1
#define AV2_OBU_TD              2
#define AV2_OBU_CLOSED_LOOP_KEY 4
#define AV2_OBU_OPEN_LOOP_KEY   5
#define AV2_OBU_INTRA           6
#define AV2_OBU_REGULAR_FRAME   7
#define AV2_OBU_RAS_FRAME       21

static size_t av2_read_uleb128(const uint8_t *buf, size_t sz, uint64_t *out)
{
    uint64_t val = 0;
    unsigned shift = 0;
    for (size_t i = 0; i < sz && i < 8; i++) {
        uint8_t b = buf[i];
        val |= (uint64_t)(b & 0x7fu) << shift;
        if (!(b & 0x80u)) {
            *out = val;
            return i + 1;
        }
        shift += 7;
    }
    return 0;
}

static int av2_parser_parse(AVCodecParserContext *ctx,
                            AVCodecContext *avctx,
                            const uint8_t **out_data, int *out_size,
                            const uint8_t *data, int size)
{
    size_t pos = 0;
    size_t sz = size > 0 ? (size_t)size : 0;

    *out_data = data;
    *out_size = size;

    ctx->key_frame         = -1;
    ctx->pict_type         = AV_PICTURE_TYPE_NONE;
    ctx->picture_structure = AV_PICTURE_STRUCTURE_UNKNOWN;

    while (pos < sz) {
        uint64_t obu_len = 0;
        size_t leb = av2_read_uleb128(data + pos, sz - pos, &obu_len);
        uint8_t hdr, obu_type;

        if (!leb || !obu_len || obu_len > sz - pos - leb)
            break;

        hdr = data[pos + leb];
        obu_type = (hdr >> 2) & 0x1fu;

        switch (obu_type) {
        case AV2_OBU_CLOSED_LOOP_KEY:
        case AV2_OBU_OPEN_LOOP_KEY:
            ctx->key_frame         = 1;
            ctx->pict_type         = AV_PICTURE_TYPE_I;
            ctx->picture_structure = AV_PICTURE_STRUCTURE_FRAME;
            break;
        case AV2_OBU_INTRA:
        case AV2_OBU_RAS_FRAME:
            if (ctx->key_frame < 0)
                ctx->key_frame = (obu_type == AV2_OBU_RAS_FRAME) ? 1 : 0;
            ctx->pict_type         = AV_PICTURE_TYPE_I;
            ctx->picture_structure = AV_PICTURE_STRUCTURE_FRAME;
            break;
        case AV2_OBU_REGULAR_FRAME:
            if (ctx->key_frame < 0)
                ctx->key_frame = 0;
            if (ctx->pict_type == AV_PICTURE_TYPE_NONE)
                ctx->pict_type = AV_PICTURE_TYPE_P;
            ctx->picture_structure = AV_PICTURE_STRUCTURE_FRAME;
            break;
        default:
            break;
        }

        pos += leb + (size_t)obu_len;
    }

    return size;
}

const FFCodecParser ff_av2_parser = {
    PARSER_CODEC_LIST(AV_CODEC_ID_AV2),
    .parse = av2_parser_parse,
};
