/*
 * OpenEXR (.exr) image decoder
 * Copyright (c) 2006 Industrial Light & Magic, a division of Lucas Digital Ltd. LLC
 * Copyright (c) 2009 Jimmy Christensen
 *
 * B44/B44A, Tile, UINT32 added by Jokyo Images support by CNC - French National Center for Cinema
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
 * OpenEXR decoder
 * @author Jimmy Christensen
 *
 * For more information on the OpenEXR format, visit:
 *  http://openexr.com/
 */

#include <float.h>
#include <zlib.h>

#include "libavutil/avassert.h"
#include "libavutil/common.h"
#include "libavutil/imgutils.h"
#include "libavutil/intfloat.h"
#include "libavutil/avstring.h"
#include "libavutil/mem.h"
#include "libavutil/opt.h"
#include "libavutil/intmath.h"
#include "libavutil/float2half.h"
#include "libavutil/half2float.h"

#include "avcodec.h"
#include "bytestream.h"

#if HAVE_BIGENDIAN
#include "bswapdsp.h"
#endif

#include "codec_internal.h"
#include "decode.h"
#include "exrdsp.h"
#include "get_bits.h"
#include "mathops.h"
#include "thread.h"

enum ExrCompr {
    EXR_RAW,
    EXR_RLE,
    EXR_ZIP1,
    EXR_ZIP16,
    EXR_PIZ,
    EXR_PXR24,
    EXR_B44,
    EXR_B44A,
    EXR_DWAA,
    EXR_DWAB,
    EXR_UNKN,
};

enum ExrPixelType {
    EXR_UINT,
    EXR_HALF,
    EXR_FLOAT,
    EXR_UNKNOWN,
};

enum ExrTileLevelMode {
    EXR_TILE_LEVEL_ONE,
    EXR_TILE_LEVEL_MIPMAP,
    EXR_TILE_LEVEL_RIPMAP,
    EXR_TILE_LEVEL_UNKNOWN,
};

enum ExrTileLevelRound {
    EXR_TILE_ROUND_UP,
    EXR_TILE_ROUND_DOWN,
    EXR_TILE_ROUND_UNKNOWN,
};

typedef struct EXRChannel {
    int xsub, ysub;
    enum ExrPixelType pixel_type;
} EXRChannel;

typedef struct EXRTileAttribute {
    int32_t xSize;
    int32_t ySize;
    enum ExrTileLevelMode level_mode;
    enum ExrTileLevelRound level_round;
} EXRTileAttribute;

#define HUF_ENCBITS 16  // literal (value) bit length
#define HUF_ENCSIZE ((1 << HUF_ENCBITS) + 1)  // encoding table size
#define HUF_DECBITS 14  // primary canonical LUT bit depth (OpenEXR HUF_DECBITS)
#define HUF_DECSIZE (1 << HUF_DECBITS)

typedef struct EXRThreadData {
    uint8_t *uncompressed_data;
    int uncompressed_size;

    uint8_t *tmp;
    int tmp_size;

    uint8_t *bitmap;
    uint16_t *lut;
    int lut_prev_end;

    uint8_t *ac_data;
    unsigned ac_size;

    uint8_t *dc_data;
    unsigned dc_size;

    float *dc_float;
    unsigned dc_float_size;

    uint8_t *rle_data;
    unsigned rle_size;

    uint8_t *rle_raw_data;
    unsigned rle_raw_size;

    float block[3][64];

    int ysize, xsize;

    int channel_line_size;

    uint8_t  *huf_len;
    uint32_t *huf_lut;
    uint16_t *huf_sorted_syms;
    uint64_t  huf_first_code[33];
    uint32_t  huf_count[33];
    uint32_t  huf_val_offset[33];
    int       huf_max_len;
    int       huf_run_sym;
    int       huf_run_sym_pos;

    z_stream zstream;
    int zstream_init;
} EXRThreadData;

typedef struct EXRDwabChunk {
    int status; /* 0 = skip, 1 = raw, 2 = dwa, < 0 = error */
    int line;
    int xsize, ysize;
    int vis_xsize, vis_ysize;
    int window_xmin, window_ymin, window_xoffset;
    int bxmin, axmax;
    int data_xoffset_px, data_yoffset;
    int channel_line_size;

    const uint8_t *raw_src;

    uint8_t  *ac_data;
    unsigned  ac_size;
    uint64_t  ac_count;

    uint8_t  *dc_data;
    unsigned  dc_size;
    float    *dc_float;
    unsigned  dc_float_size;
    int       dc_w, dc_h;

    uint8_t  *rle_data;
    unsigned  rle_size;
    uint8_t  *rle_raw_data;
    unsigned  rle_raw_size;
    int64_t   rle_raw_len;
    int       have_rle;

    uint32_t  band_ac_off[33];
} EXRDwabChunk;

typedef struct EXRDwabBand {
    int chunk_idx;
    int by;
} EXRDwabBand;

typedef struct EXRContext {
    AVClass *class;
    AVFrame *picture;
    AVCodecContext *avctx;
    ExrDSPContext dsp;

#if HAVE_BIGENDIAN
    BswapDSPContext bbdsp;
#endif

    enum ExrCompr compression;
    enum ExrPixelType pixel_type;
    int channel_offsets[4]; // 0 = red, 1 = green, 2 = blue and 3 = alpha
    const AVPixFmtDescriptor *desc;

    int w, h;
    uint32_t sar;
    int32_t xmax, xmin;
    int32_t ymax, ymin;
    uint32_t xdelta, ydelta;

    int scan_lines_per_block;

    EXRTileAttribute tile_attr; /* header data attribute of tile */
    int is_tile; /* 0 if scanline, 1 if tile */
    int is_multipart;
    int current_part;

    int is_luma;/* 1 if there is an Y plane */

#define M(chr) (1<<chr - 'A')
    int has_channel; ///< combination of flags representing the channel codes A-Z

    GetByteContext gb;
    const uint8_t *buf;
    int buf_size;

    EXRChannel *channels;
    int nb_channels;
    int current_channel_offset;
    uint32_t chunk_count;

    EXRThreadData *thread_data;

    const char *layer;
    int selected_part;

    uint8_t *offset_table;

    Float2HalfTables f2h_tables;
    Half2FloatTables h2f_tables;

    float dwa_log_base;

    EXRDwabChunk *dwab_chunks;
    int           dwab_chunks_cap;
    EXRDwabBand  *dwab_bands;
    int           dwab_bands_cap;
} EXRContext;

static int exr_zlib_uncompress(EXRThreadData *td, uint8_t *dst,
                               unsigned long *dest_len,
                               const uint8_t *src, int compressed_size)
{
    int ret;

    if (!td->zstream_init) {
        memset(&td->zstream, 0, sizeof(td->zstream));
        if (inflateInit(&td->zstream) != Z_OK)
            return Z_MEM_ERROR;
        td->zstream_init = 1;
    } else {
        if (inflateReset(&td->zstream) != Z_OK)
            return Z_STREAM_ERROR;
    }

    td->zstream.next_in   = src;
    td->zstream.avail_in  = compressed_size;
    td->zstream.next_out  = dst;
    td->zstream.avail_out = *dest_len;

    ret = inflate(&td->zstream, Z_FINISH);
    *dest_len = td->zstream.total_out;
    return (ret == Z_STREAM_END) ? Z_OK : (ret == Z_OK ? Z_BUF_ERROR : ret);
}

static int zip_uncompress(const EXRContext *s, const uint8_t *src, int compressed_size,
                          int uncompressed_size, EXRThreadData *td)
{
    unsigned long dest_len = uncompressed_size;

    if (exr_zlib_uncompress(td, td->tmp, &dest_len, src, compressed_size) != Z_OK ||
        dest_len != uncompressed_size)
        return AVERROR_INVALIDDATA;

    av_assert1(uncompressed_size % 2 == 0);

    s->dsp.predictor(td->tmp, uncompressed_size);
    s->dsp.reorder_pixels(td->uncompressed_data, td->tmp, uncompressed_size);

    return 0;
}

static int rle(uint8_t *dst, const uint8_t *src,
               int compressed_size, int uncompressed_size)
{
    uint8_t *d      = dst;
    const int8_t *s = src;
    int ssize       = compressed_size;
    int dsize       = uncompressed_size;
    uint8_t *dend   = d + dsize;
    int count;

    while (ssize > 0) {
        count = *s++;

        if (count < 0) {
            count = -count;

            if ((dsize -= count) < 0 ||
                (ssize -= count + 1) < 0)
                return AVERROR_INVALIDDATA;

            memcpy(d, s, count);
            d += count;
            s += count;
        } else {
            count++;

            if ((dsize -= count) < 0 ||
                (ssize -= 2) < 0)
                return AVERROR_INVALIDDATA;

            memset(d, (uint8_t)*s++, count);
            d += count;
        }
    }

    if (dend != d)
        return AVERROR_INVALIDDATA;

    return 0;
}

static int rle_uncompress(const EXRContext *ctx, const uint8_t *src, int compressed_size,
                          int uncompressed_size, EXRThreadData *td)
{
    int ret = rle(td->tmp, src, compressed_size, uncompressed_size);
    if (ret < 0)
        return ret;

    av_assert1(uncompressed_size % 2 == 0);

    ctx->dsp.predictor(td->tmp, uncompressed_size);
    ctx->dsp.reorder_pixels(td->uncompressed_data, td->tmp, uncompressed_size);

    return 0;
}

#define USHORT_RANGE (1 << 16)
#define BITMAP_SIZE  (1 << 13)

static uint16_t reverse_lut(const uint8_t *bitmap, uint16_t *lut,
                            int *prev_end, int *is_identity)
{
    int k = 0;

    lut[k++] = 0;
    for (int i = 0; i < BITMAP_SIZE / 8; i++) {
        uint64_t w = AV_RL64(bitmap + i * 8);
        if (i == 0)
            w &= ~1ULL;
        if (!w)
            continue;
        int base = i * 64;
        do {
            lut[k++] = base + ff_ctzll(w);
            w &= w - 1;
        } while (w);
    }

    if (k < *prev_end)
        memset(lut + k, 0, (*prev_end - k) * sizeof(*lut));
    *prev_end    = k;
    *is_identity = (k == USHORT_RANGE);

    return (uint16_t)(k - 1);
}

#if HAVE_BIGENDIAN
static void apply_lut(const uint16_t *lut, uint16_t *dst, int dsize)
{
    int i;

    for (i = 0; i < dsize; ++i)
        dst[i] = lut[dst[i]];
}
#endif

#define SHORT_ZEROCODE_RUN  59
#define LONG_ZEROCODE_RUN   63
#define SHORTEST_LONG_RUN   (2 + LONG_ZEROCODE_RUN - SHORT_ZEROCODE_RUN)
#define LONGEST_LONG_RUN    (255 + SHORTEST_LONG_RUN)

static int huf_unpack_enc_table(GetByteContext *gb,
                                int32_t im, int32_t iM, uint8_t *huf_len)
{
    GetBitContext gbit;
    int ret = init_get_bits8(&gbit, gb->buffer, bytestream2_get_bytes_left(gb));
    if (ret < 0)
        return ret;

    for (; im <= iM; im++) {
        int l;
        if (get_bits_left(&gbit) < 6)
            return AVERROR_INVALIDDATA;
        l = get_bits(&gbit, 6);

        if (l == LONG_ZEROCODE_RUN) {
            int zerun;
            if (get_bits_left(&gbit) < 8)
                return AVERROR_INVALIDDATA;
            zerun = get_bits(&gbit, 8) + SHORTEST_LONG_RUN;

            if (im + zerun > iM + 1)
                return AVERROR_INVALIDDATA;

            memset(huf_len + im, 0, zerun);
            im += zerun - 1;
        } else if (l >= SHORT_ZEROCODE_RUN) {
            int zerun = l - SHORT_ZEROCODE_RUN + 2;

            if (im + zerun > iM + 1)
                return AVERROR_INVALIDDATA;

            memset(huf_len + im, 0, zerun);
            im += zerun - 1;
        } else {
            huf_len[im] = (uint8_t)l;
        }
    }

    bytestream2_skip(gb, (get_bits_count(&gbit) + 7) / 8);
    return 0;
}

static int huf_build_dec_table(const EXRContext *s,
                               EXRThreadData *td, int im, int iM)
{
    const uint8_t *const huf_len = td->huf_len;
    uint32_t count[33] = { 0 };
    uint64_t base_code[33] = { 0 };
    uint32_t next_code[33];
    uint32_t slow_offset[33];
    uint64_t c = 0, prev_end32 = 0;
    uint32_t total_slow = 0;
    int max_len = 0;

    for (int i = im; i <= iM; i++) {
        int l = huf_len[i];
        if (l > 32) {
            avpriv_request_sample(s->avctx, "Too big code length");
            return AVERROR_PATCHWELCOME;
        }
        count[l]++;
        if (l > max_len)
            max_len = l;
    }

    for (int l = 32; l > 0; l--) {
        uint64_t nc = (c + count[l]) >> 1;
        base_code[l] = c;
        c = nc;
    }

    /* Validate Kraft bounds and strict prefix-free non-overlap */
    for (int l = max_len; l > 0; l--) {
        if (!count[l])
            continue;
        if (base_code[l] + count[l] > (1ULL << l))
            return AVERROR_INVALIDDATA;
        uint64_t start32 = base_code[l] << (32 - l);
        if (start32 < prev_end32)
            return AVERROR_INVALIDDATA;
        prev_end32 = (base_code[l] + count[l]) << (32 - l);
    }

    if (prev_end32 != (1ULL << 32)) {
        memset(td->huf_lut, 0, HUF_DECSIZE * sizeof(*td->huf_lut));
    } else if (max_len > HUF_DECBITS) {
        memset(td->huf_lut, 0, (size_t)base_code[HUF_DECBITS] * sizeof(*td->huf_lut));
    }

    td->huf_max_len     = max_len;
    td->huf_run_sym     = iM;
    td->huf_run_sym_pos = -1;

    for (int l = 1; l <= 32; l++) {
        td->huf_first_code[l] = base_code[l];
        td->huf_count[l]      = count[l];
        next_code[l]          = (uint32_t)base_code[l];
    }

    for (int l = HUF_DECBITS + 1; l <= 32; l++) {
        td->huf_val_offset[l] = total_slow;
        slow_offset[l]        = total_slow;
        total_slow           += count[l];
    }

    /* Pure O(N) counting sort into 14-bit primary LUT + canonical slow table */
    for (int i = im; i <= iM; i++) {
        int l = huf_len[i];
        if (!l)
            continue;
        if (l <= HUF_DECBITS) {
            uint32_t code  = next_code[l]++;
            uint32_t entry = ((uint32_t)i << 8) | (uint32_t)l;
            int shift      = HUF_DECBITS - l;
            uint32_t fill  = 1U << shift;
            uint32_t *dst  = td->huf_lut + (code << shift);
            for (uint32_t k = 0; k < fill; k++)
                dst[k] = entry;
        } else {
            uint32_t pos = slow_offset[l]++;
            if (i == iM) {
                td->huf_run_sym_pos      = (int)pos;
                td->huf_sorted_syms[pos] = 0;
            } else {
                td->huf_sorted_syms[pos] = (uint16_t)i;
            }
        }
    }

    return 0;
}

static int huf_decode(const EXRThreadData *td, GetByteContext *gb, uint32_t nbits,
                      int no, uint16_t *out)
{
    const uint32_t *const lut         = td->huf_lut;
    const uint64_t *const first_code  = td->huf_first_code;
    const uint32_t *const count       = td->huf_count;
    const uint32_t *const val_offset  = td->huf_val_offset;
    const uint16_t *const sorted_syms = td->huf_sorted_syms;
    const int max_len                 = td->huf_max_len;
    const int run_sym                 = td->huf_run_sym;
    const int run_sym_pos             = td->huf_run_sym_pos;
    const uint8_t *const buf          = gb->buffer;
    uint64_t bit_pos                  = 0;
    int oe                            = 0;

    if (nbits >= 64 && no > 0) {
        const uint8_t *p            = buf;
        const uint8_t *buf_end_safe = buf + (nbits >> 3) - 8;
        uint64_t bitbuf             = AV_RB64(p);
        int bits_left               = 64;

        while (oe < no) {
            if (bits_left < 22) {
                int used = 64 - bits_left;
                p += used >> 3;
                if (p > buf_end_safe) {
                    bit_pos = (uint64_t)(p - buf) * 8 + (used & 7);
                    goto tail;
                }
                int rem   = used & 7;
                bitbuf    = AV_RB64(p) << rem;
                bits_left = 64 - rem;
            }

            uint32_t entry = lut[bitbuf >> (64 - HUF_DECBITS)];
            int sym;

            if (entry) {
                int n     = (int)(entry & 0xff);
                sym       = (int)(entry >> 8);
                bitbuf  <<= n;
                bits_left -= n;
            } else {
                if (bits_left < 40) {
                    int used = 64 - bits_left;
                    p += used >> 3;
                    if (p > buf_end_safe) {
                        bit_pos = (uint64_t)(p - buf) * 8 + (used & 7);
                        goto tail;
                    }
                    int rem   = used & 7;
                    bitbuf    = AV_RB64(p) << rem;
                    bits_left = 64 - rem;
                }
                sym = -1;
                for (int l = HUF_DECBITS + 1; l <= max_len; l++) {
                    uint64_t code = bitbuf >> (64 - l);
                    uint64_t diff = code - first_code[l];
                    if (diff < count[l]) {
                        uint32_t sp = val_offset[l] + (uint32_t)diff;
                        sym = ((int)sp == run_sym_pos) ? run_sym : sorted_syms[sp];
                        bitbuf    <<= l;
                        bits_left  -= l;
                        break;
                    }
                }
                if (sym < 0)
                    return AVERROR_INVALIDDATA;
            }

            if (sym == run_sym) {
                int run = (int)(bitbuf >> 56);
                bitbuf    <<= 8;
                bits_left  -= 8;

                if (oe == 0 || oe + run > no)
                    return AVERROR_INVALIDDATA;

                uint16_t fill = out[oe - 1];
                if (run >= 4) {
                    uint64_t fill4 = (uint64_t)fill * 0x0001000100010001ULL;
                    while (run >= 4) {
                        AV_WN64(out + oe, fill4);
                        oe  += 4;
                        run -= 4;
                    }
                }
                while (run-- > 0)
                    out[oe++] = fill;
            } else {
                out[oe++] = (uint16_t)sym;
            }
        }
        return 0;
    }

tail:
    if (oe < no && bit_pos < nbits) {
        const uint64_t total_bits = nbits;
        const uint64_t byte_len   = (total_bits + 7) >> 3;
        uint64_t pos              = bit_pos;
        uint64_t byte_pos         = pos >> 3;
        int bit_off               = (int)(pos & 7);
        uint64_t bitbuf           = 0;
        int bits_left             = 0;

        if (byte_pos < byte_len) {
            bitbuf    = (uint64_t)buf[byte_pos++] << (56 + bit_off);
            bits_left = 8 - bit_off;
        }

        while (oe < no && pos < total_bits) {
            while (bits_left <= 56 && byte_pos < byte_len) {
                bitbuf    |= (uint64_t)buf[byte_pos++] << (56 - bits_left);
                bits_left += 8;
            }

            int avail = (int)FFMIN((uint64_t)bits_left, total_bits - pos);
            if (avail <= 0)
                break;

            uint64_t masked = (avail < 64) ? (bitbuf & (~0ULL << (64 - avail))) : bitbuf;
            uint32_t entry  = lut[masked >> (64 - HUF_DECBITS)];
            int sym         = -1;
            int n           = 0;

            if (entry && (int)(entry & 0xff) <= avail) {
                n   = (int)(entry & 0xff);
                sym = (int)(entry >> 8);
            } else {
                int lim = FFMIN(max_len, avail);
                for (int l = HUF_DECBITS + 1; l <= lim; l++) {
                    uint64_t code = masked >> (64 - l);
                    uint64_t diff = code - first_code[l];
                    if (diff < count[l]) {
                        uint32_t sp = val_offset[l] + (uint32_t)diff;
                        sym = ((int)sp == run_sym_pos) ? run_sym : sorted_syms[sp];
                        n   = l;
                        break;
                    }
                }
                if (sym < 0)
                    return AVERROR_INVALIDDATA;
            }

            bitbuf    <<= n;
            bits_left  -= n;
            pos        += n;

            if (sym == run_sym) {
                while (bits_left < 8 && byte_pos < byte_len) {
                    bitbuf    |= (uint64_t)buf[byte_pos++] << (56 - bits_left);
                    bits_left += 8;
                }
                if (pos + 8 > total_bits)
                    return AVERROR_INVALIDDATA;

                int run = (int)(bitbuf >> 56);
                bitbuf    <<= 8;
                bits_left  -= 8;
                pos        += 8;

                if (oe == 0 || oe + run > no)
                    return AVERROR_INVALIDDATA;

                uint16_t fill = out[oe - 1];
                while (run-- > 0)
                    out[oe++] = fill;
            } else {
                out[oe++] = (uint16_t)sym;
            }
        }
    }

    return 0;
}

static int huf_uncompress(const EXRContext *s,
                          EXRThreadData *td,
                          GetByteContext *gb,
                          uint16_t *dst, int dst_size)
{
    int32_t im, iM;
    uint32_t nBits;
    int ret;

    im       = bytestream2_get_le32(gb);
    iM       = bytestream2_get_le32(gb);
    bytestream2_skip(gb, 4);
    nBits = bytestream2_get_le32(gb);
    if (im < 0 || im >= HUF_ENCSIZE ||
        iM < 0 || iM >= HUF_ENCSIZE || im > iM || dst_size < 0)
        return AVERROR_INVALIDDATA;

    bytestream2_skip(gb, 4);

    if (!td->huf_len)
        td->huf_len = av_malloc_array(HUF_ENCSIZE, sizeof(*td->huf_len));
    if (!td->huf_lut)
        td->huf_lut = av_malloc_array(HUF_DECSIZE, sizeof(*td->huf_lut));
    if (!td->huf_sorted_syms)
        td->huf_sorted_syms = av_malloc_array(HUF_ENCSIZE, sizeof(*td->huf_sorted_syms));
    if (!td->huf_len || !td->huf_lut || !td->huf_sorted_syms)
        return AVERROR(ENOMEM);

    if ((ret = huf_unpack_enc_table(gb, im, iM, td->huf_len)) < 0)
        return ret;

    if ((uint64_t)nBits > 8ULL * bytestream2_get_bytes_left(gb))
        return AVERROR_INVALIDDATA;

    if ((ret = huf_build_dec_table(s, td, im, iM)) < 0)
        return ret;
    return huf_decode(td, gb, nBits, dst_size, dst);
}

static inline void wdec14(uint16_t l, uint16_t h, uint16_t *a, uint16_t *b)
{
    int16_t ls = l;
    int16_t hs = h;
    int hi     = hs;
    int ai     = ls + (hi & 1) + (hi >> 1);
    int16_t as = ai;
    int16_t bs = ai - hi;

    *a = as;
    *b = bs;
}

#define NBITS      16
#define A_OFFSET  (1 << (NBITS - 1))
#define MOD_MASK  ((1 << NBITS) - 1)

static inline void wdec16(uint16_t l, uint16_t h, uint16_t *a, uint16_t *b)
{
    int m  = l;
    int d  = h;
    int bb = (m - (d >> 1)) & MOD_MASK;
    int aa = (d + bb - A_OFFSET) & MOD_MASK;
    *b = bb;
    *a = aa;
}

static void wav_decode(const EXRContext *s, uint16_t *in, int nx, int ox,
                       int ny, int oy, uint16_t mx)
{
    int w14 = (mx < (1 << 14));
    int n   = (nx > ny) ? ny : nx;
    int p   = 1;
    int p2;

    while (p <= n)
        p <<= 1;

    p >>= 1;
    p2  = p;
    p >>= 1;

    while (p >= 1) {
        uint16_t *py = in;
        uint16_t *ey = in + oy * (ny - p2);
        uint16_t i00, i01, i10, i11;
        int oy1 = oy * p;
        int oy2 = oy * p2;
        int ox1 = ox * p;
        int ox2 = ox * p2;

        if (p == 1 && ox == 1) {
            if (w14) {
                for (; py <= ey; py += oy2)
                    s->dsp.wav_decode_14_p1(py, py + oy1, nx);
            } else {
                for (; py <= ey; py += oy2)
                    s->dsp.wav_decode_16_p1(py, py + oy1, nx);
            }
        } else if (p == 2 && ox == 1) {
            if (w14) {
                for (; py <= ey; py += oy2)
                    s->dsp.wav_decode_14_p2(py, py + oy1, nx);
            } else {
                for (; py <= ey; py += oy2)
                    s->dsp.wav_decode_16_p2(py, py + oy1, nx);
            }
        } else if (w14) {
            for (; py <= ey; py += oy2) {
                uint16_t *px = py;
                uint16_t *ex = py + ox * (nx - p2);

                for (; px <= ex; px += ox2) {
                    uint16_t *p01 = px + ox1;
                    uint16_t *p10 = px + oy1;
                    uint16_t *p11 = p10 + ox1;

                    wdec14(*px, *p10, &i00, &i10);
                    wdec14(*p01, *p11, &i01, &i11);
                    wdec14(i00, i01, px, p01);
                    wdec14(i10, i11, p10, p11);
                }

                if (nx & p) {
                    uint16_t *p10 = px + oy1;

                    wdec14(*px, *p10, &i00, p10);
                    *px = i00;
                }
            }
        } else {
            for (; py <= ey; py += oy2) {
                uint16_t *px = py;
                uint16_t *ex = py + ox * (nx - p2);

                for (; px <= ex; px += ox2) {
                    uint16_t *p01 = px + ox1;
                    uint16_t *p10 = px + oy1;
                    uint16_t *p11 = p10 + ox1;

                    wdec16(*px, *p10, &i00, &i10);
                    wdec16(*p01, *p11, &i01, &i11);
                    wdec16(i00, i01, px, p01);
                    wdec16(i10, i11, p10, p11);
                }

                if (nx & p) {
                    uint16_t *p10 = px + oy1;

                    wdec16(*px, *p10, &i00, p10);
                    *px = i00;
                }
            }
        }

        if (ny & p) {
            uint16_t *px = py;
            uint16_t *ex = py + ox * (nx - p2);

            if (w14) {
                for (; px <= ex; px += ox2) {
                    uint16_t *p01 = px + ox1;

                    wdec14(*px, *p01, &i00, p01);
                    *px = i00;
                }
            } else {
                for (; px <= ex; px += ox2) {
                    uint16_t *p01 = px + ox1;

                    wdec16(*px, *p01, &i00, p01);
                    *px = i00;
                }
            }
        }

        p2  = p;
        p >>= 1;
    }
}

static void wav_decode_ox2(const EXRContext *s, uint16_t *in, int nx, int ny,
                           uint16_t mx)
{
    const int w14 = (mx < (1 << 14));
    const int oy  = nx * 2;
    int n         = (nx > ny) ? ny : nx;
    int p         = 1;
    int p2;

    while (p <= n)
        p <<= 1;

    p >>= 1;
    p2  = p;
    p >>= 1;

    while (p >= 1) {
        uint16_t *py  = in;
        uint16_t *ey  = in + oy * (ny - p2);
        int oy1       = oy * p;
        int oy2       = oy * p2;

        if (p == 1) {
            if (w14) {
                for (; py <= ey; py += oy2)
                    s->dsp.wav_decode_14_ox2_p1(py, py + oy1, nx);
            } else {
                for (; py <= ey; py += oy2)
                    s->dsp.wav_decode_16_ox2_p1(py, py + oy1, nx);
            }
            if (ny & 1) {
                uint16_t *px = py;
                uint16_t *ex = py + 2 * (nx - 2);
                if (w14) {
                    for (; px <= ex; px += 4) {
                        uint16_t i00;
                        wdec14(px[0], px[2], &i00, &px[2]); px[0] = i00;
                        wdec14(px[1], px[3], &i00, &px[3]); px[1] = i00;
                    }
                } else {
                    for (; px <= ex; px += 4) {
                        uint16_t i00;
                        wdec16(px[0], px[2], &i00, &px[2]); px[0] = i00;
                        wdec16(px[1], px[3], &i00, &px[3]); px[1] = i00;
                    }
                }
            }
        } else {
            int ox1 = 2 * p;
            int ox2 = 2 * p2;
            for (int j = 0; j < 2; j++) {
                uint16_t *pyj = in + j;
                uint16_t *eyj = ey + j;
                uint16_t i00, i01, i10, i11;

                if (w14) {
                    for (; pyj <= eyj; pyj += oy2) {
                        uint16_t *px = pyj;
                        uint16_t *ex = pyj + 2 * (nx - p2);

                        for (; px <= ex; px += ox2) {
                            uint16_t *p01 = px + ox1;
                            uint16_t *p10 = px + oy1;
                            uint16_t *p11 = p10 + ox1;

                            wdec14(*px, *p10, &i00, &i10);
                            wdec14(*p01, *p11, &i01, &i11);
                            wdec14(i00, i01, px, p01);
                            wdec14(i10, i11, p10, p11);
                        }
                        if (nx & p) {
                            uint16_t *p10 = px + oy1;
                            wdec14(*px, *p10, &i00, p10);
                            *px = i00;
                        }
                    }
                    if (ny & p) {
                        uint16_t *px = pyj;
                        uint16_t *ex = pyj + 2 * (nx - p2);
                        for (; px <= ex; px += ox2) {
                            uint16_t *p01 = px + ox1;
                            wdec14(*px, *p01, &i00, p01);
                            *px = i00;
                        }
                    }
                } else {
                    for (; pyj <= eyj; pyj += oy2) {
                        uint16_t *px = pyj;
                        uint16_t *ex = pyj + 2 * (nx - p2);

                        for (; px <= ex; px += ox2) {
                            uint16_t *p01 = px + ox1;
                            uint16_t *p10 = px + oy1;
                            uint16_t *p11 = p10 + ox1;

                            wdec16(*px, *p10, &i00, &i10);
                            wdec16(*p01, *p11, &i01, &i11);
                            wdec16(i00, i01, px, p01);
                            wdec16(i10, i11, p10, p11);
                        }
                        if (nx & p) {
                            uint16_t *p10 = px + oy1;
                            wdec16(*px, *p10, &i00, p10);
                            *px = i00;
                        }
                    }
                    if (ny & p) {
                        uint16_t *px = pyj;
                        uint16_t *ex = pyj + 2 * (nx - p2);
                        for (; px <= ex; px += ox2) {
                            uint16_t *p01 = px + ox1;
                            wdec16(*px, *p01, &i00, p01);
                            *px = i00;
                        }
                    }
                }
            }
        }

        p2  = p;
        p >>= 1;
    }
}

static int piz_uncompress_to_tmp(const EXRContext *s, const uint8_t *src, int ssize,
                                 int dsize, EXRThreadData *td, int *is_identity)
{
    GetByteContext gb;
    uint16_t maxval, min_non_zero, max_non_zero;
    uint16_t *ptr;
    uint16_t *tmp = (uint16_t *)td->tmp;
    int ret, i;

    if (!td->bitmap)
        td->bitmap = av_malloc(BITMAP_SIZE);
    if (!td->lut) {
        td->lut = av_calloc(USHORT_RANGE, sizeof(*td->lut));
        td->lut_prev_end = 0;
    }
    if (!td->bitmap || !td->lut) {
        av_freep(&td->bitmap);
        av_freep(&td->lut);
        td->lut_prev_end = 0;
        return AVERROR(ENOMEM);
    }

    bytestream2_init(&gb, src, ssize);
    min_non_zero = bytestream2_get_le16(&gb);
    max_non_zero = bytestream2_get_le16(&gb);

    if (max_non_zero >= BITMAP_SIZE)
        return AVERROR_INVALIDDATA;

    memset(td->bitmap, 0, FFMIN(min_non_zero, BITMAP_SIZE));
    if (min_non_zero <= max_non_zero)
        bytestream2_get_buffer(&gb, td->bitmap + min_non_zero,
                               max_non_zero - min_non_zero + 1);
    memset(td->bitmap + max_non_zero + 1, 0, BITMAP_SIZE - max_non_zero - 1);

    if (bytestream2_get_bytes_left(&gb) < 4)
        return AVERROR_INVALIDDATA;

    maxval = reverse_lut(td->bitmap, td->lut, &td->lut_prev_end, is_identity);

    bytestream2_skip(&gb, 4);
    ret = huf_uncompress(s, td, &gb, tmp, dsize / sizeof(uint16_t));
    if (ret)
        return ret;

    ptr = tmp;
    for (i = 0; i < s->nb_channels; i++) {
        EXRChannel *channel = &s->channels[i];

        if (channel->pixel_type == EXR_HALF) {
            wav_decode(s, ptr, td->xsize, 1, td->ysize, td->xsize, maxval);
            ptr += td->xsize * td->ysize;
        } else {
            wav_decode_ox2(s, ptr, td->xsize, td->ysize, maxval);
            ptr += td->xsize * td->ysize * 2;
        }
    }

    return 0;
}

static int piz_uncompress(const EXRContext *s, const uint8_t *src, int ssize,
                          int dsize, EXRThreadData *td)
{
    uint16_t *tmp = (uint16_t *)td->tmp;
    uint16_t *out;
    uint16_t *in;
    int ret, i, j, is_identity = 0;
    int pixel_half_size;/* 1 for half, 2 for float and uint32 */
    EXRChannel *channel;
    int tmp_offset;

    ret = piz_uncompress_to_tmp(s, src, ssize, dsize, td, &is_identity);
    if (ret < 0)
        return ret;

#if HAVE_BIGENDIAN
    if (!is_identity)
        apply_lut(td->lut, tmp, dsize / sizeof(uint16_t));
#endif

    out = (uint16_t *)td->uncompressed_data;
    for (i = 0; i < td->ysize; i++) {
        tmp_offset = 0;
        for (j = 0; j < s->nb_channels; j++) {
            int count;
            channel = &s->channels[j];
            if (channel->pixel_type == EXR_HALF)
                pixel_half_size = 1;
            else
                pixel_half_size = 2;

            in = tmp + tmp_offset * td->xsize * td->ysize + i * td->xsize * pixel_half_size;
            tmp_offset += pixel_half_size;
            count = td->xsize * pixel_half_size;

#if HAVE_BIGENDIAN
            s->bbdsp.bswap16_buf(out, in, count);
#else
            if (is_identity) {
                memcpy(out, in, (size_t)count * sizeof(uint16_t));
            } else {
                const uint16_t *const lut = td->lut;
                int k = 0;
                for (; k <= count - 4; k += 4) {
                    out[k + 0] = lut[in[k + 0]];
                    out[k + 1] = lut[in[k + 1]];
                    out[k + 2] = lut[in[k + 2]];
                    out[k + 3] = lut[in[k + 3]];
                }
                for (; k < count; k++)
                    out[k] = lut[in[k]];
            }
#endif
            out += count;
        }
    }

    return 0;
}

static int pxr24_uncompress(const EXRContext *s, const uint8_t *src,
                            int compressed_size, int uncompressed_size,
                            EXRThreadData *td)
{
    unsigned long dest_len, expected_len = 0;
    const uint8_t *in = td->tmp;
    uint8_t *out;
    int c, i, j;

    for (i = 0; i < s->nb_channels; i++) {
        if (s->channels[i].pixel_type == EXR_FLOAT) {
            expected_len += (td->xsize * td->ysize * 3);/* PRX 24 store float in 24 bit instead of 32 */
        } else if (s->channels[i].pixel_type == EXR_HALF) {
            expected_len += (td->xsize * td->ysize * 2);
        } else {//UINT 32
            expected_len += (td->xsize * td->ysize * 4);
        }
    }

    dest_len = expected_len;

    if (exr_zlib_uncompress(td, td->tmp, &dest_len, src, compressed_size) != Z_OK) {
        return AVERROR_INVALIDDATA;
    } else if (dest_len != expected_len) {
        return AVERROR_INVALIDDATA;
    }

    out = td->uncompressed_data;
    for (i = 0; i < td->ysize; i++)
        for (c = 0; c < s->nb_channels; c++) {
            EXRChannel *channel = &s->channels[c];
            const uint8_t *ptr[4];
            uint32_t pixel = 0;

            switch (channel->pixel_type) {
            case EXR_FLOAT:
                ptr[0] = in;
                ptr[1] = ptr[0] + td->xsize;
                ptr[2] = ptr[1] + td->xsize;
                in     = ptr[2] + td->xsize;

                for (j = 0; j < td->xsize; ++j) {
                    uint32_t diff = ((unsigned)*(ptr[0]++) << 24) |
                                    (*(ptr[1]++) << 16) |
                                    (*(ptr[2]++) << 8);
                    pixel += diff;
                    bytestream_put_le32(&out, pixel);
                }
                break;
            case EXR_HALF:
                ptr[0] = in;
                ptr[1] = ptr[0] + td->xsize;
                in     = ptr[1] + td->xsize;
                s->dsp.pxr24_half(out, ptr[0], ptr[1], td->xsize);
                out += (ptrdiff_t)td->xsize * 2;
                break;
            case EXR_UINT:
                ptr[0] = in;
                ptr[1] = ptr[0] + td->xsize;
                ptr[2] = ptr[1] + td->xsize;
                ptr[3] = ptr[2] + td->xsize;
                in     = ptr[3] + td->xsize;

                for (j = 0; j < td->xsize; ++j) {
                    uint32_t diff = ((uint32_t)*(ptr[0]++) << 24) |
                    (*(ptr[1]++) << 16) |
                    (*(ptr[2]++) << 8 ) |
                    (*(ptr[3]++));
                    pixel += diff;
                    bytestream_put_le32(&out, pixel);
                }
                break;
            default:
                return AVERROR_INVALIDDATA;
            }
        }

    return 0;
}

static inline uint16_t unpack_3_val(const uint8_t b[3])
{
    uint16_t v = ((uint16_t)b[0] << 8) | b[1];

    if (v & 0x8000)
        return v & 0x7fff;
    else
        return ~v;
}

static int b44_uncompress(const EXRContext *s, const uint8_t *src, int compressed_size,
                          int uncompressed_size, EXRThreadData *td) {
    const uint8_t *sr = src;
    int stay_to_uncompress = compressed_size;
    int nb_b44_block_w, nb_b44_block_h;
    int c, iY, iX, y, x;
    int target_channel_offset = 0;
    const ptrdiff_t line_stride = td->channel_line_size;

    /* calc B44 block count */
    nb_b44_block_w = (td->xsize + 3) >> 2;
    nb_b44_block_h = (td->ysize + 3) >> 2;

    for (c = 0; c < s->nb_channels; c++) {
        if (s->channels[c].pixel_type == EXR_HALF) {/* B44 only compress half float data */
            uint8_t *ch_base = td->uncompressed_data + target_channel_offset * td->xsize;
            const int nb_full_w = td->xsize >> 2;
            const int has_tail_w = td->xsize & 3;
            void (*const unpack_blk)(uint8_t *, ptrdiff_t, const uint8_t[14]) = s->dsp.b44_unpack_block;

            for (iY = 0; iY < nb_b44_block_h; iY++) {
                int index_tl_y = iY * 4;
                int bh = FFMIN(4, td->ysize - index_tl_y);
                uint8_t *dst_blk = ch_base + index_tl_y * line_stride;

                if (bh == 4) {
                    for (iX = 0; iX < nb_full_w; iX++, dst_blk += 8) {
                        if (stay_to_uncompress < 3)
                            return AVERROR_INVALIDDATA;
                        if (sr[2] == 0xfc) {
                            uint16_t v = unpack_3_val(sr);
                            uint64_t v4 = (uint64_t)v * 0x0001000100010001ULL;
                            AV_WL64(dst_blk + 0 * line_stride, v4);
                            AV_WL64(dst_blk + 1 * line_stride, v4);
                            AV_WL64(dst_blk + 2 * line_stride, v4);
                            AV_WL64(dst_blk + 3 * line_stride, v4);
                            sr += 3;
                            stay_to_uncompress -= 3;
                        } else {
                            if (stay_to_uncompress < 14)
                                return AVERROR_INVALIDDATA;
                            unpack_blk(dst_blk, line_stride, sr);
                            sr += 14;
                            stay_to_uncompress -= 14;
                        }
                    }
                    if (has_tail_w) {
                        int bw = has_tail_w;
                        if (stay_to_uncompress < 3)
                            return AVERROR_INVALIDDATA;
                        if (sr[2] == 0xfc) {
                            uint16_t v = unpack_3_val(sr);
                            sr += 3;
                            stay_to_uncompress -= 3;
                            for (y = 0; y < 4; y++) {
                                uint8_t *out = dst_blk + y * line_stride;
                                for (x = 0; x < bw; x++)
                                    AV_WL16(out + 2 * x, v);
                            }
                        } else {
                            uint8_t tmp_bytes[32];
                            if (stay_to_uncompress < 14)
                                return AVERROR_INVALIDDATA;
                            unpack_blk(tmp_bytes, 8, sr);
                            sr += 14;
                            stay_to_uncompress -= 14;
                            for (y = 0; y < 4; y++)
                                memcpy(dst_blk + y * line_stride, tmp_bytes + y * 8, bw * 2);
                        }
                    }
                } else {
                    for (iX = 0; iX < nb_b44_block_w; iX++, dst_blk += 8) {
                        int bw = FFMIN(4, td->xsize - iX * 4);
                        if (stay_to_uncompress < 3)
                            return AVERROR_INVALIDDATA;
                        if (sr[2] == 0xfc) {
                            uint16_t v = unpack_3_val(sr);
                            sr += 3;
                            stay_to_uncompress -= 3;
                            for (y = 0; y < bh; y++) {
                                uint8_t *out = dst_blk + y * line_stride;
                                for (x = 0; x < bw; x++)
                                    AV_WL16(out + 2 * x, v);
                            }
                        } else {
                            uint8_t tmp_bytes[32];
                            if (stay_to_uncompress < 14)
                                return AVERROR_INVALIDDATA;
                            unpack_blk(tmp_bytes, 8, sr);
                            sr += 14;
                            stay_to_uncompress -= 14;
                            for (y = 0; y < bh; y++)
                                memcpy(dst_blk + y * line_stride, tmp_bytes + y * 8, bw * 2);
                        }
                    }
                }
            }
            target_channel_offset += 2;
        } else {/* Float or UINT 32 channel */
            if (stay_to_uncompress < td->ysize * td->xsize * 4)
                return AVERROR_INVALIDDATA;

            for (y = 0; y < td->ysize; y++) {
                int index_out = target_channel_offset * td->xsize + y * td->channel_line_size;
                memcpy(&td->uncompressed_data[index_out], sr, td->xsize * 4);
                sr += td->xsize * 4;
            }
            target_channel_offset += 4;

            stay_to_uncompress -= td->ysize * td->xsize * 4;
        }
    }

    return 0;
}

static inline int ac_uncompress(const EXRContext *s, GetByteContext *gb, float *block)
{
    int ret = 0, n = 1;

    if (bytestream2_get_bytes_left(gb) >= 126) {
        const uint8_t *p = gb->buffer;
        while (n < 64) {
            uint16_t val = AV_RN16(p);
            p += 2;

            if (val == 0xff00) {
                n = 64;
            } else if ((val >> 8) == 0xff) {
                n += val & 0xff;
            } else {
                ret = n;
                block[ff_zigzag_direct[n]] = av_int2float(half2float(val, &s->h2f_tables));
                n++;
            }
        }
        gb->buffer = p;
        return ret;
    }

    while (n < 64) {
        uint16_t val = bytestream2_get_ne16(gb);

        if (val == 0xff00) {
            n = 64;
        } else if ((val >> 8) == 0xff) {
            n += val & 0xff;
        } else {
            ret = n;
            block[ff_zigzag_direct[n]] = av_int2float(half2float(val, &s->h2f_tables));
            n++;
        }
    }

    return ret;
}

static inline void convert(float y, float u, float v,
                           float *b, float *g, float *r)
{
#if defined(__clang__)
#pragma STDC FP_CONTRACT OFF
#endif
    *r = y + 1.5747f * v;
    *g = (y - 0.1873f * u) - 0.4682f * v;
    *b = y + 1.8556f * u;
}

static inline float to_linear_pos(float ax, float log_base)
{
    if (ax <= 1.f)
        return powf(ax, 2.2f);
    else
        return powf(log_base, ax - 1.f);
}

static inline float to_linear(float x, float log_base)
{
    return FFSIGN(x) * to_linear_pos(fabsf(x), log_base);
}

static int dwa_unpack_streams(const EXRContext *s, EXRThreadData *td,
                              const uint8_t *src, int compressed_size,
                              int64_t uncompressed_size, int xsize, int ysize,
                              uint8_t **ac_data, unsigned *ac_size_cap, uint64_t *ac_count_out,
                              uint8_t **dc_data, unsigned *dc_size_cap,
                              float **dc_float, unsigned *dc_float_cap,
                              uint8_t **rle_data, unsigned *rle_size_cap,
                              uint8_t **rle_raw_data, unsigned *rle_raw_cap,
                              int64_t *rle_raw_len_out, int *have_rle_out)
{
    int64_t version, lo_usize, lo_size;
    int64_t ac_size, dc_size, rle_usize, rle_csize, rle_raw_size;
    int64_t ac_count, dc_count, ac_compression;
    const int dc_w = (xsize + 7) >> 3;
    const int dc_h = (ysize + 7) >> 3;
    GetByteContext gb;
    int skip, ret;

    *have_rle_out    = 0;
    *rle_raw_len_out = 0;
    *ac_count_out    = 0;

    if (compressed_size <= 88)
        return AVERROR_INVALIDDATA;

    version = AV_RL64(src + 0);
    if (version != 2)
        return AVERROR_INVALIDDATA;

    if (s->nb_channels < 3) {
        avpriv_request_sample(s->avctx, "Gray DWA");
        return AVERROR_PATCHWELCOME;
    }

    lo_usize       = AV_RL64(src + 8);
    lo_size        = AV_RL64(src + 16);
    ac_size        = AV_RL64(src + 24);
    dc_size        = AV_RL64(src + 32);
    rle_csize      = AV_RL64(src + 40);
    rle_usize      = AV_RL64(src + 48);
    rle_raw_size   = AV_RL64(src + 56);
    ac_count       = AV_RL64(src + 64);
    dc_count       = AV_RL64(src + 72);
    ac_compression = AV_RL64(src + 80);

    if (   compressed_size < (uint64_t)(lo_size | ac_size | dc_size | rle_csize)
        || ac_count > (uint64_t)INT_MAX / 2
    )
        return AVERROR_INVALIDDATA;

    if (ac_size <= 0) {
        avpriv_request_sample(s->avctx, "Zero ac_size");
        return AVERROR_INVALIDDATA;
    }

    if ((uint64_t)rle_raw_size > INT_MAX) {
        avpriv_request_sample(s->avctx, "Too big rle_raw_size");
        return AVERROR_INVALIDDATA;
    }

    if (xsize % 8 || ysize % 8) {
        avpriv_request_sample(s->avctx, "odd dimensions DWA");
    }

    bytestream2_init(&gb, src + 88, compressed_size - 88);
    skip = bytestream2_get_le16(&gb);
    if (skip < 2 || compressed_size < 88LL + skip + lo_size + ac_size + dc_size + rle_csize)
        return AVERROR_INVALIDDATA;

    bytestream2_skip(&gb, skip - 2);

    if (lo_size > 0) {
        if (lo_usize > uncompressed_size)
            return AVERROR_INVALIDDATA;
        bytestream2_skip(&gb, (unsigned int)lo_size);
    }

    if (ac_size > 0) {
        unsigned long dest_len;
        GetByteContext agb = gb;

        if (ac_count > 3LL * xsize * s->scan_lines_per_block)
            return AVERROR_INVALIDDATA;

        dest_len = (unsigned long)(ac_count * 2LL);

        av_fast_padded_malloc(ac_data, ac_size_cap, dest_len);
        if (!*ac_data)
            return AVERROR(ENOMEM);

        switch (ac_compression) {
        case 0:
            ret = huf_uncompress(s, td, &agb, (uint16_t *)*ac_data, (int)ac_count);
            if (ret < 0)
                return ret;
            break;
        case 1:
            if (exr_zlib_uncompress(td, *ac_data, &dest_len, agb.buffer, (int)ac_size) != Z_OK ||
                dest_len != (unsigned long)(ac_count * 2LL))
                return AVERROR_INVALIDDATA;
            break;
        default:
            return AVERROR_INVALIDDATA;
        }

        *ac_count_out = (uint64_t)ac_count;
        bytestream2_skip(&gb, (int)ac_size);
    }

    {
        unsigned long dest_len;
        GetByteContext agb = gb;

        if (dc_count != (int64_t)dc_w * dc_h * 3)
            return AVERROR_INVALIDDATA;

        dest_len = (unsigned long)(dc_count * 2LL);

        av_fast_padded_malloc(dc_data, dc_size_cap, FFALIGN(dest_len, 64) * 2);
        if (!*dc_data)
            return AVERROR(ENOMEM);

        if (exr_zlib_uncompress(td, *dc_data + FFALIGN(dest_len, 64), &dest_len, agb.buffer, (int)dc_size) != Z_OK ||
            dest_len != (unsigned long)(dc_count * 2LL))
            return AVERROR_INVALIDDATA;

        s->dsp.predictor(*dc_data + FFALIGN(dest_len, 64), dest_len);
        s->dsp.reorder_pixels(*dc_data, *dc_data + FFALIGN(dest_len, 64), dest_len);

        av_fast_padded_malloc(dc_float, dc_float_cap, (size_t)dc_count * sizeof(float));
        if (!*dc_float)
            return AVERROR(ENOMEM);

        s->dsp.half_to_float(*dc_float, (const uint16_t *)*dc_data, (ptrdiff_t)dc_count);
        bytestream2_skip(&gb, (int)dc_size);
    }

    if (rle_raw_size > 0 && rle_csize > 0 && rle_usize > 0) {
        unsigned long dest_len = (unsigned long)rle_usize;

        if (2LL * xsize * ysize > rle_raw_size)
            return AVERROR_INVALIDDATA;

        av_fast_padded_malloc(rle_data, rle_size_cap, (size_t)rle_usize);
        if (!*rle_data)
            return AVERROR(ENOMEM);

        av_fast_padded_malloc(rle_raw_data, rle_raw_cap, (size_t)rle_raw_size);
        if (!*rle_raw_data)
            return AVERROR(ENOMEM);

        if (exr_zlib_uncompress(td, *rle_data, &dest_len, gb.buffer, (int)rle_csize) != Z_OK ||
            dest_len != (unsigned long)rle_usize)
            return AVERROR_INVALIDDATA;

        ret = rle(*rle_raw_data, *rle_data, (int)rle_usize, (int)rle_raw_size);
        if (ret < 0)
            return ret;
        bytestream2_skip(&gb, (int)rle_csize);

        *rle_raw_len_out = rle_raw_size;
        *have_rle_out    = 1;
    }

    return 0;
}

static inline int dwa_decode_block_3ch(const EXRContext *s, EXRThreadData *td,
                                       GetByteContext *agb, const float *dc_float,
                                       int bx, int by, int dc_w, int dc_h,
                                       float dc_out_3[3])
{
    const float a = s->dsp.dwa_idct_coefs[0];
    int ch_dc_only[3];
    int all_dc_only = 1;

    for (int j = 0; j < 3; j++) {
        float *block      = td->block[j];
        const int idx     = bx + by * dc_w + dc_w * dc_h * j;
        float dc_f        = dc_float[idx];
        uint32_t dc_bits  = av_float2int(dc_f);

        if (bytestream2_get_bytes_left(agb) >= 2 && AV_RN16(agb->buffer) == 0xff00) {
            agb->buffer += 2;
            if (dc_bits == 0) {
                ch_dc_only[j] = 1;
                dc_out_3[j]   = 0.f;
            } else if (dc_f != 0.f) {
                ch_dc_only[j] = 1;
                dc_out_3[j]   = a * (a * dc_f);
            } else {
                memset(block, 0, 64 * sizeof(float));
                block[0] = dc_f;
                s->dsp.dwa_idct_8x8(block, s->dsp.dwa_idct_coefs);
                ch_dc_only[j] = 0;
                all_dc_only   = 0;
            }
        } else {
            int last_ac;
            memset(block, 0, 64 * sizeof(float));
            block[0] = dc_f;
            last_ac  = ac_uncompress(s, agb, block);
            if (!last_ac && dc_bits == 0) {
                ch_dc_only[j] = 1;
                dc_out_3[j]   = 0.f;
            } else if (!last_ac && dc_f != 0.f) {
                ch_dc_only[j] = 1;
                dc_out_3[j]   = a * (a * dc_f);
            } else {
                s->dsp.dwa_idct_8x8(block, s->dsp.dwa_idct_coefs);
                ch_dc_only[j] = 0;
                all_dc_only   = 0;
            }
        }
    }

    if (!all_dc_only) {
        for (int j = 0; j < 3; j++) {
            if (ch_dc_only[j]) {
                float v = dc_out_3[j];
                if (av_float2int(v) == 0) {
                    memset(td->block[j], 0, 64 * sizeof(float));
                } else {
                    for (int k = 0; k < 64; k++)
                        td->block[j][k] = v;
                }
            }
        }
    }

    return all_dc_only;
}

static int dwa_uncompress(const EXRContext *s, const uint8_t *src, int compressed_size,
                          int uncompressed_size, EXRThreadData *td)
{
    const int dc_w = (td->xsize + 7) >> 3;
    const int dc_h = (td->ysize + 7) >> 3;
    const int o    = (s->nb_channels == 4);
    uint64_t ac_count = 0;
    int64_t rle_raw_size = 0;
    int have_rle = 0, ret;
    GetByteContext agb;

    ret = dwa_unpack_streams(s, td, src, compressed_size, uncompressed_size,
                             td->xsize, td->ysize,
                             &td->ac_data, &td->ac_size, &ac_count,
                             &td->dc_data, &td->dc_size,
                             &td->dc_float, &td->dc_float_size,
                             &td->rle_data, &td->rle_size,
                             &td->rle_raw_data, &td->rle_raw_size,
                             &rle_raw_size, &have_rle);
    if (ret < 0)
        return ret;

    bytestream2_init(&agb, td->ac_data, (int)(ac_count * 2));

    for (int y = 0; y < td->ysize; y += 8) {
        const int by = y >> 3;
        const int bh = FFMIN(8, td->ysize - y);
        const ptrdiff_t row_stride = (ptrdiff_t)td->xsize * s->nb_channels;

        for (int x = 0; x < td->xsize; x += 8) {
            const int bx = x >> 3;
            const int bw = FFMIN(8, td->xsize - x);
            float dc_out_3[3];
            int all_dc = dwa_decode_block_3ch(s, td, &agb, td->dc_float,
                                              bx, by, dc_w, dc_h, dc_out_3);

            if (s->pixel_type == EXR_HALF) {
                uint16_t *bo = ((uint16_t *)td->uncompressed_data) +
                    (ptrdiff_t)y * row_stride + (ptrdiff_t)td->xsize * (o + 0) + x;
                uint16_t *go = ((uint16_t *)td->uncompressed_data) +
                    (ptrdiff_t)y * row_stride + (ptrdiff_t)td->xsize * (o + 1) + x;
                uint16_t *ro = ((uint16_t *)td->uncompressed_data) +
                    (ptrdiff_t)y * row_stride + (ptrdiff_t)td->xsize * (o + 2) + x;

                if (all_dc) {
                    float bf, gf, rf;
                    uint16_t bhv, ghv, rhv;
                    convert(dc_out_3[0], dc_out_3[1], dc_out_3[2], &bf, &gf, &rf);
                    bhv = float2half(av_float2int(to_linear(bf, s->dwa_log_base)), &s->f2h_tables);
                    ghv = float2half(av_float2int(to_linear(gf, s->dwa_log_base)), &s->f2h_tables);
                    rhv = float2half(av_float2int(to_linear(rf, s->dwa_log_base)), &s->f2h_tables);

                    if (bw == 8) {
                        uint64_t b4 = (uint64_t)bhv * 0x0001000100010001ULL;
                        uint64_t g4 = (uint64_t)ghv * 0x0001000100010001ULL;
                        uint64_t r4 = (uint64_t)rhv * 0x0001000100010001ULL;
                        for (int yy = 0; yy < bh; yy++) {
                            AV_WN64(bo, b4); AV_WN64(bo + 4, b4);
                            AV_WN64(go, g4); AV_WN64(go + 4, g4);
                            AV_WN64(ro, r4); AV_WN64(ro + 4, r4);
                            bo += row_stride;
                            go += row_stride;
                            ro += row_stride;
                        }
                    } else {
                        for (int yy = 0; yy < bh; yy++) {
                            for (int xx = 0; xx < bw; xx++) {
                                bo[xx] = bhv;
                                go[xx] = ghv;
                                ro[xx] = rhv;
                            }
                            bo += row_stride;
                            go += row_stride;
                            ro += row_stride;
                        }
                    }
                } else {
                    uint16_t tr[64], tg[64], tb[64];
                    s->dsp.dwa_csc_to_linear_half(tr, tg, tb,
                                                  td->block[0], td->block[1], td->block[2],
                                                  &s->f2h_tables);
                    for (int yy = 0; yy < bh; yy++) {
                        memcpy(bo, tb + yy * 8, (size_t)bw * sizeof(uint16_t));
                        memcpy(go, tg + yy * 8, (size_t)bw * sizeof(uint16_t));
                        memcpy(ro, tr + yy * 8, (size_t)bw * sizeof(uint16_t));
                        bo += row_stride;
                        go += row_stride;
                        ro += row_stride;
                    }
                }
            } else {
                float *bo = ((float *)td->uncompressed_data) +
                    (ptrdiff_t)y * row_stride + (ptrdiff_t)td->xsize * (o + 0) + x;
                float *go = ((float *)td->uncompressed_data) +
                    (ptrdiff_t)y * row_stride + (ptrdiff_t)td->xsize * (o + 1) + x;
                float *ro = ((float *)td->uncompressed_data) +
                    (ptrdiff_t)y * row_stride + (ptrdiff_t)td->xsize * (o + 2) + x;

                if (all_dc) {
                    float bf, gf, rf;
                    convert(dc_out_3[0], dc_out_3[1], dc_out_3[2], &bf, &gf, &rf);
                    bf = to_linear(bf, s->dwa_log_base);
                    gf = to_linear(gf, s->dwa_log_base);
                    rf = to_linear(rf, s->dwa_log_base);
                    for (int yy = 0; yy < bh; yy++) {
                        for (int xx = 0; xx < bw; xx++) {
                            bo[xx] = bf;
                            go[xx] = gf;
                            ro[xx] = rf;
                        }
                        bo += row_stride;
                        go += row_stride;
                        ro += row_stride;
                    }
                } else {
                    float tr[64], tg[64], tb[64];
                    s->dsp.dwa_csc_to_linear_float(tr, tg, tb,
                                                   td->block[0], td->block[1], td->block[2]);
                    for (int yy = 0; yy < bh; yy++) {
                        memcpy(bo, tb + yy * 8, (size_t)bw * sizeof(float));
                        memcpy(go, tg + yy * 8, (size_t)bw * sizeof(float));
                        memcpy(ro, tr + yy * 8, (size_t)bw * sizeof(float));
                        bo += row_stride;
                        go += row_stride;
                        ro += row_stride;
                    }
                }
            }
        }
    }

    if (s->nb_channels < 4 || !have_rle)
        return 0;

    if (s->pixel_type == EXR_HALF) {
        for (int y = 0; y < td->ysize; y++) {
            uint16_t *ao = ((uint16_t *)td->uncompressed_data) + y * td->xsize * s->nb_channels;
            uint8_t *ai0 = td->rle_raw_data + y * td->xsize;
            uint8_t *ai1 = td->rle_raw_data + y * td->xsize + rle_raw_size / 2;

            for (int x = 0; x < td->xsize; x++)
                ao[x] = ai0[x] | (ai1[x] << 8);
        }
    } else {
        uint16_t alpha_h[256];
        for (int y = 0; y < td->ysize; y++) {
            float *ao    = ((float *)td->uncompressed_data) + y * td->xsize * s->nb_channels;
            uint8_t *ai0 = td->rle_raw_data + y * td->xsize;
            uint8_t *ai1 = td->rle_raw_data + y * td->xsize + rle_raw_size / 2;
            int x = 0;
            while (x < td->xsize) {
                int chunk = FFMIN(256, td->xsize - x);
                for (int k = 0; k < chunk; k++)
                    alpha_h[k] = ai0[x + k] | (ai1[x + k] << 8);
                s->dsp.half_to_float(ao + x, alpha_h, chunk);
                x += chunk;
            }
        }
    }

    return 0;
}

static int dwab_decode_phase1(AVCodecContext *avctx, void *tdata,
                              int jobnr, int threadnr)
{
    const EXRContext *s = avctx->priv_data;
    EXRThreadData *td   = &s->thread_data[threadnr];
    EXRDwabChunk *ck    = &s->dwab_chunks[jobnr];
    const uint8_t *buf  = s->buf;
    int buf_size        = s->buf_size;
    int step            = s->desc->comp[0].step;
    const int hdr       = s->is_multipart ? 12 : 8;
    uint64_t line_offset, uncompressed_size;
    uint32_t data_size;
    const uint8_t *src;
    int line, window_xmin, window_xmax, window_ymin, window_ymax, ret;

    ck->status = 0;
    line_offset = AV_RL64(s->gb.buffer + jobnr * 8);

    if (buf_size < hdr || line_offset > (uint64_t)(buf_size - hdr)) {
        ck->status = AVERROR_INVALIDDATA;
        return AVERROR_INVALIDDATA;
    }

    src = buf + line_offset + hdr;
    line = AV_RL32(src - 8);

    if (line < s->ymin || line > s->ymax) {
        ck->status = AVERROR_INVALIDDATA;
        return AVERROR_INVALIDDATA;
    }

    data_size = AV_RL32(src - 4);
    if (data_size <= 0 || data_size > (uint64_t)(buf_size - line_offset - hdr)) {
        ck->status = AVERROR_INVALIDDATA;
        return AVERROR_INVALIDDATA;
    }

    ck->line  = line;
    ck->ysize = FFMIN(s->scan_lines_per_block, s->ymax - line + 1);
    ck->xsize = s->xdelta;

    if (ck->xsize * (uint64_t)s->current_channel_offset > INT_MAX ||
        av_image_check_size2(ck->xsize, ck->ysize, s->avctx->max_pixels, AV_PIX_FMT_NONE, 0, s->avctx) < 0) {
        ck->status = AVERROR_INVALIDDATA;
        return AVERROR_INVALIDDATA;
    }

    ck->channel_line_size = ck->xsize * s->current_channel_offset;
    uncompressed_size     = ck->channel_line_size * (uint64_t)ck->ysize;

    if (data_size > uncompressed_size || line_offset > (uint64_t)(buf_size - data_size)) {
        ck->status = AVERROR_INVALIDDATA;
        return AVERROR_INVALIDDATA;
    }

    window_xmin = FFMIN(avctx->width,  FFMAX(0, s->xmin));
    window_xmax = FFMIN(avctx->width,  FFMAX(0, s->xmin + ck->xsize));
    window_ymin = FFMIN(avctx->height, FFMAX(0, line));
    window_ymax = FFMIN(avctx->height, FFMAX(0, line + ck->ysize));
    ck->vis_xsize = window_xmax - window_xmin;
    ck->vis_ysize = window_ymax - window_ymin;

    if (ck->vis_xsize <= 0 || ck->vis_ysize <= 0) {
        ck->status = 0;
        return 0;
    }

    ck->window_xmin     = 0;
    ck->window_ymin     = window_ymin;
    ck->window_xoffset  = FFMAX(0, s->xmin);
    ck->bxmin           = ck->window_xoffset * step;
    ck->axmax           = FFMAX(0, (avctx->width - (s->xmax + 1))) * step;
    ck->data_xoffset_px = FFABS(FFMIN(0, s->xmin));
    ck->data_yoffset    = FFABS(FFMIN(0, line));

    if (avctx->max_pixels && uncompressed_size > (uint64_t)avctx->max_pixels * 16ULL) {
        ck->status = AVERROR_INVALIDDATA;
        return AVERROR_INVALIDDATA;
    }

    ck->dc_w = (ck->xsize + 7) >> 3;
    ck->dc_h = (ck->ysize + 7) >> 3;
    av_assert1(ck->dc_h <= 32);

    if (data_size == uncompressed_size) {
        ck->raw_src = src;
        ck->status  = 1;
        return 0;
    }

    ret = dwa_unpack_streams(s, td, src, (int)data_size, (int64_t)uncompressed_size,
                             ck->xsize, ck->ysize,
                             &ck->ac_data, &ck->ac_size, &ck->ac_count,
                             &ck->dc_data, &ck->dc_size,
                             &ck->dc_float, &ck->dc_float_size,
                             &ck->rle_data, &ck->rle_size,
                             &ck->rle_raw_data, &ck->rle_raw_size,
                             &ck->rle_raw_len, &ck->have_rle);
    if (ret < 0) {
        av_log(avctx, AV_LOG_ERROR, "decode_block() failed.\n");
        ck->status = ret;
        return ret;
    }

    /* Index per-band byte offsets in ac_data so Phase 2 can execute all bands in parallel */
    {
        const uint8_t *ac_p   = ck->ac_data;
        const uint8_t *ac_end = ck->ac_data + ck->ac_count * 2;
        const int blocks_per_band = ck->dc_w * 3;

        for (int by = 0; by < ck->dc_h; by++) {
            ck->band_ac_off[by] = (uint32_t)(ac_p - ck->ac_data);
            for (int b = 0; b < blocks_per_band; b++) {
                int n = 1;
                while (n < 64 && ac_p + 2 <= ac_end) {
                    uint16_t val = AV_RN16(ac_p);
                    ac_p += 2;
                    if (val == 0xff00) {
                        n = 64;
                    } else if ((val >> 8) == 0xff) {
                        n += val & 0xff;
                    } else {
                        n++;
                    }
                }
            }
        }
        ck->band_ac_off[ck->dc_h] = (uint32_t)(ac_p - ck->ac_data);
    }

    ck->status = 2;
    return 0;
}

static int dwab_decode_phase2_band(AVCodecContext *avctx, void *tdata,
                                   int jobnr, int threadnr)
{
    const EXRContext *s  = avctx->priv_data;
    AVFrame *const p     = s->picture;
    EXRThreadData *td    = &s->thread_data[threadnr];
    const EXRDwabBand bd = s->dwab_bands[jobnr];
    const EXRDwabChunk *ck = &s->dwab_chunks[bd.chunk_idx];
    const int by         = bd.by;
    const int y0         = by * 8;
    const int bh         = FFMIN(8, ck->ysize - y0);
    const int step       = s->desc->comp[0].step;
    const int r_plane    = s->desc->comp[0].plane;
    const int g_plane    = s->desc->comp[1].plane;
    const int b_plane    = s->desc->comp[2].plane;
    const int a_plane    = (s->nb_channels == 4) ? s->desc->comp[3].plane : -1;
    const int vis_x0     = ck->data_xoffset_px;
    const int vis_x1     = ck->data_xoffset_px + ck->vis_xsize;
    int yy_start, yy_end;

    /* Clip band rows [y0, y0 + bh) to visible frame rows [0, avctx->height) */
    yy_start = FFMAX(0, -ck->line - y0);
    yy_end   = FFMIN(bh, avctx->height - ck->line - y0);
    if (yy_start >= yy_end)
        return 0;

    if (ck->status == 1) {
        /* Raw uncompressed fallback chunk */
        const int data_xoffset = ck->data_xoffset_px * step;
        for (int c = 0; c < s->desc->nb_components; c++) {
            int plane = s->desc->comp[c].plane;
            int ch_off = s->channel_offsets[c];
            for (int yy = yy_start; yy < yy_end; yy++) {
                int fy = ck->line + y0 + yy;
                uint8_t *dst_row = p->data[plane] + fy * p->linesize[plane];
                const uint8_t *src_row = ck->raw_src +
                    (ptrdiff_t)(y0 + yy) * ck->channel_line_size +
                    (ptrdiff_t)ck->xsize * ch_off + data_xoffset;
                if (ck->bxmin)
                    memset(dst_row, 0, ck->bxmin);
                memcpy(dst_row + ck->window_xoffset * step, src_row, (size_t)ck->vis_xsize * step);
                if (ck->axmax)
                    memset(dst_row + (ck->window_xoffset + ck->vis_xsize) * step, 0, ck->axmax);
            }
        }
        return 0;
    }

    /* Zero left/right display window padding for RGB planes on visible rows in this band */
    if (ck->bxmin || ck->axmax) {
        for (int yy = yy_start; yy < yy_end; yy++) {
            int fy = ck->line + y0 + yy;
            const int planes3[3] = { r_plane, g_plane, b_plane };
            for (int c = 0; c < 3; c++) {
                uint8_t *dst_row = p->data[planes3[c]] + fy * p->linesize[planes3[c]];
                if (ck->bxmin)
                    memset(dst_row, 0, ck->bxmin);
                if (ck->axmax)
                    memset(dst_row + (ck->window_xoffset + ck->vis_xsize) * step, 0, ck->axmax);
            }
        }
    }

    {
        GetByteContext agb;
        uint32_t off = ck->band_ac_off[by];
        bytestream2_init(&agb, ck->ac_data + off, (int)(ck->ac_count * 2 - off));

        const int full_vis_x = (vis_x0 == 0 && vis_x1 == ck->xsize && ck->window_xoffset == 0);

        for (int x = 0; x < ck->xsize; x += 8) {
            const int bx = x >> 3;
            const int bw = FFMIN(8, ck->xsize - x);
            float dc_out_3[3];
            int all_dc = dwa_decode_block_3ch(s, td, &agb, ck->dc_float,
                                              bx, by, ck->dc_w, ck->dc_h, dc_out_3);

            int xx0 = full_vis_x ? 0  : FFMAX(0, vis_x0 - x);
            int xx1 = full_vis_x ? bw : FFMIN(bw, vis_x1 - x);
            int cw  = xx1 - xx0;
            if (cw <= 0)
                continue;

            int dst_x = ck->window_xoffset + (x + xx0 - vis_x0);

            if (s->pixel_type == EXR_HALF) {
                if (all_dc) {
                    float bf, gf, rf;
                    uint16_t bhv, ghv, rhv;
                    convert(dc_out_3[0], dc_out_3[1], dc_out_3[2], &bf, &gf, &rf);
                    bhv = float2half(av_float2int(to_linear(bf, s->dwa_log_base)), &s->f2h_tables);
                    ghv = float2half(av_float2int(to_linear(gf, s->dwa_log_base)), &s->f2h_tables);
                    rhv = float2half(av_float2int(to_linear(rf, s->dwa_log_base)), &s->f2h_tables);

                    if (cw == 8) {
                        uint64_t b4 = (uint64_t)bhv * 0x0001000100010001ULL;
                        uint64_t g4 = (uint64_t)ghv * 0x0001000100010001ULL;
                        uint64_t r4 = (uint64_t)rhv * 0x0001000100010001ULL;
                        for (int yy = yy_start; yy < yy_end; yy++) {
                            int fy = ck->line + y0 + yy;
                            uint16_t *ro = (uint16_t *)(p->data[r_plane] + fy * p->linesize[r_plane]) + dst_x;
                            uint16_t *go = (uint16_t *)(p->data[g_plane] + fy * p->linesize[g_plane]) + dst_x;
                            uint16_t *bo = (uint16_t *)(p->data[b_plane] + fy * p->linesize[b_plane]) + dst_x;
                            AV_WN64(ro, r4); AV_WN64(ro + 4, r4);
                            AV_WN64(go, g4); AV_WN64(go + 4, g4);
                            AV_WN64(bo, b4); AV_WN64(bo + 4, b4);
                        }
                    } else {
                        for (int yy = yy_start; yy < yy_end; yy++) {
                            int fy = ck->line + y0 + yy;
                            uint16_t *ro = (uint16_t *)(p->data[r_plane] + fy * p->linesize[r_plane]) + dst_x;
                            uint16_t *go = (uint16_t *)(p->data[g_plane] + fy * p->linesize[g_plane]) + dst_x;
                            uint16_t *bo = (uint16_t *)(p->data[b_plane] + fy * p->linesize[b_plane]) + dst_x;
                            for (int xx = 0; xx < cw; xx++) {
                                ro[xx] = rhv;
                                go[xx] = ghv;
                                bo[xx] = bhv;
                            }
                        }
                    }
                } else {
                    uint16_t tr[64], tg[64], tb[64];
                    s->dsp.dwa_csc_to_linear_half(tr, tg, tb,
                                                  td->block[0], td->block[1], td->block[2],
                                                  &s->f2h_tables);
                    for (int yy = yy_start; yy < yy_end; yy++) {
                        int fy = ck->line + y0 + yy;
                        uint16_t *ro = (uint16_t *)(p->data[r_plane] + fy * p->linesize[r_plane]) + dst_x;
                        uint16_t *go = (uint16_t *)(p->data[g_plane] + fy * p->linesize[g_plane]) + dst_x;
                        uint16_t *bo = (uint16_t *)(p->data[b_plane] + fy * p->linesize[b_plane]) + dst_x;
                        memcpy(ro, tr + yy * 8 + xx0, (size_t)cw * sizeof(uint16_t));
                        memcpy(go, tg + yy * 8 + xx0, (size_t)cw * sizeof(uint16_t));
                        memcpy(bo, tb + yy * 8 + xx0, (size_t)cw * sizeof(uint16_t));
                    }
                }
            } else {
                if (all_dc) {
                    float bf, gf, rf;
                    convert(dc_out_3[0], dc_out_3[1], dc_out_3[2], &bf, &gf, &rf);
                    bf = to_linear(bf, s->dwa_log_base);
                    gf = to_linear(gf, s->dwa_log_base);
                    rf = to_linear(rf, s->dwa_log_base);
                    for (int yy = yy_start; yy < yy_end; yy++) {
                        int fy = ck->line + y0 + yy;
                        float *ro = (float *)(p->data[r_plane] + fy * p->linesize[r_plane]) + dst_x;
                        float *go = (float *)(p->data[g_plane] + fy * p->linesize[g_plane]) + dst_x;
                        float *bo = (float *)(p->data[b_plane] + fy * p->linesize[b_plane]) + dst_x;
                        for (int xx = 0; xx < cw; xx++) {
                            ro[xx] = rf;
                            go[xx] = gf;
                            bo[xx] = bf;
                        }
                    }
                } else {
                    float tr[64], tg[64], tb[64];
                    s->dsp.dwa_csc_to_linear_float(tr, tg, tb,
                                                   td->block[0], td->block[1], td->block[2]);
                    for (int yy = yy_start; yy < yy_end; yy++) {
                        int fy = ck->line + y0 + yy;
                        float *ro = (float *)(p->data[r_plane] + fy * p->linesize[r_plane]) + dst_x;
                        float *go = (float *)(p->data[g_plane] + fy * p->linesize[g_plane]) + dst_x;
                        float *bo = (float *)(p->data[b_plane] + fy * p->linesize[b_plane]) + dst_x;
                        memcpy(ro, tr + yy * 8 + xx0, (size_t)cw * sizeof(float));
                        memcpy(go, tg + yy * 8 + xx0, (size_t)cw * sizeof(float));
                        memcpy(bo, tb + yy * 8 + xx0, (size_t)cw * sizeof(float));
                    }
                }
            }
        }
    }

    /* Alpha plane for this band (if 4-channel RGBA) */
    if (a_plane >= 0) {
        for (int yy = yy_start; yy < yy_end; yy++) {
            int y  = y0 + yy;
            int fy = ck->line + y;
            uint8_t *dst_row = p->data[a_plane] + fy * p->linesize[a_plane];
            uint8_t *ptr_x   = dst_row + ck->window_xoffset * step;

            if (ck->bxmin)
                memset(dst_row, 0, ck->bxmin);

            if (!ck->have_rle) {
                memset(ptr_x, 0, (size_t)ck->vis_xsize * step);
            } else if (s->pixel_type == EXR_HALF) {
                uint16_t *ao = (uint16_t *)ptr_x;
                const uint8_t *ai0 = ck->rle_raw_data + (ptrdiff_t)y * ck->xsize + vis_x0;
                const uint8_t *ai1 = ai0 + ck->rle_raw_len / 2;
                for (int x = 0; x < ck->vis_xsize; x++)
                    ao[x] = ai0[x] | (ai1[x] << 8);
            } else {
                float *ao = (float *)ptr_x;
                const uint8_t *ai0 = ck->rle_raw_data + (ptrdiff_t)y * ck->xsize + vis_x0;
                const uint8_t *ai1 = ai0 + ck->rle_raw_len / 2;
                uint16_t alpha_h[256];
                int x = 0;
                while (x < ck->vis_xsize) {
                    int chunk = FFMIN(256, ck->vis_xsize - x);
                    for (int k = 0; k < chunk; k++)
                        alpha_h[k] = ai0[x + k] | (ai1[x + k] << 8);
                    s->dsp.half_to_float(ao + x, alpha_h, chunk);
                    x += chunk;
                }
            }

            if (ck->axmax)
                memset(ptr_x + (size_t)ck->vis_xsize * step, 0, ck->axmax);
        }
    }

    return 0;
}

static int decode_block(AVCodecContext *avctx, void *tdata,
                        int jobnr, int threadnr)
{
    const EXRContext *s = avctx->priv_data;
    AVFrame *const p = s->picture;
    EXRThreadData *td = &s->thread_data[threadnr];
    const uint8_t *channel_buffer[4] = { 0 };
    const uint8_t *buf = s->buf;
    uint64_t line_offset, uncompressed_size;
    uint8_t *ptr;
    uint32_t data_size;
    int line, col = 0;
    uint64_t tile_x, tile_y, tile_level_x, tile_level_y;
    const uint8_t *src;
    int step = s->desc->comp[0].step;
    int bxmin = 0, axmax = 0, window_xoffset = 0;
    int window_xmin, window_xmax, window_ymin, window_ymax;
    int data_xoffset, data_yoffset, data_window_offset, xsize, ysize;
    int i, x, buf_size = s->buf_size;
    int c, rgb_channel_count;
    int ret;

    line_offset = AV_RL64(s->gb.buffer + jobnr * 8);

    if (s->is_tile) {
        if (buf_size < 20 || line_offset > buf_size - 20)
            return AVERROR_INVALIDDATA;

        src  = buf + line_offset + 20;
        if (s->is_multipart)
            src += 4;

        tile_x = AV_RL32(src - 20);
        tile_y = AV_RL32(src - 16);
        tile_level_x = AV_RL32(src - 12);
        tile_level_y = AV_RL32(src - 8);

        data_size = AV_RL32(src - 4);
        if (data_size <= 0 || data_size > buf_size - line_offset - 20)
            return AVERROR_INVALIDDATA;

        if (tile_level_x || tile_level_y) { /* tile level, is not the full res level */
            avpriv_report_missing_feature(s->avctx, "Subres tile before full res tile");
            return AVERROR_PATCHWELCOME;
        }

        if (tile_x && s->tile_attr.xSize + (int64_t)FFMAX(s->xmin, 0) >= INT_MAX / tile_x )
            return AVERROR_INVALIDDATA;
        if (tile_y && s->tile_attr.ySize + (int64_t)FFMAX(s->ymin, 0) >= INT_MAX / tile_y )
            return AVERROR_INVALIDDATA;

        line = s->ymin + s->tile_attr.ySize * tile_y;
        col = s->tile_attr.xSize * tile_x;

        if (line < s->ymin || line > s->ymax ||
            s->xmin + col  < s->xmin ||  s->xmin + col  > s->xmax)
            return AVERROR_INVALIDDATA;

        td->ysize = FFMIN(s->tile_attr.ySize, s->ydelta - tile_y * s->tile_attr.ySize);
        td->xsize = FFMIN(s->tile_attr.xSize, s->xdelta - tile_x * s->tile_attr.xSize);

        if (td->xsize * (uint64_t)s->current_channel_offset > INT_MAX ||
            av_image_check_size2(td->xsize, td->ysize, s->avctx->max_pixels, AV_PIX_FMT_NONE, 0, s->avctx) < 0)
            return AVERROR_INVALIDDATA;

        td->channel_line_size = td->xsize * s->current_channel_offset;/* uncompress size of one line */
        uncompressed_size = td->channel_line_size * (uint64_t)td->ysize;/* uncompress size of the block */
    } else {
        if (buf_size < 8 || line_offset > buf_size - 8)
            return AVERROR_INVALIDDATA;

        src  = buf + line_offset + 8;
        if (s->is_multipart)
            src += 4;
        line = AV_RL32(src - 8);

        if (line < s->ymin || line > s->ymax)
            return AVERROR_INVALIDDATA;

        data_size = AV_RL32(src - 4);
        if (data_size <= 0 || data_size > buf_size - line_offset - 8)
            return AVERROR_INVALIDDATA;

        td->ysize          = FFMIN(s->scan_lines_per_block, s->ymax - line + 1); /* s->ydelta - line ?? */
        td->xsize          = s->xdelta;

        if (td->xsize * (uint64_t)s->current_channel_offset > INT_MAX ||
            av_image_check_size2(td->xsize, td->ysize, s->avctx->max_pixels, AV_PIX_FMT_NONE, 0, s->avctx) < 0)
            return AVERROR_INVALIDDATA;

        td->channel_line_size = td->xsize * s->current_channel_offset;/* uncompress size of one line */
        uncompressed_size = td->channel_line_size * (uint64_t)td->ysize;/* uncompress size of the block */

        if ((s->compression == EXR_RAW && (data_size != uncompressed_size ||
                                           line_offset > buf_size - uncompressed_size)) ||
            (s->compression != EXR_RAW && (data_size > uncompressed_size ||
                                           line_offset > buf_size - data_size))) {
            return AVERROR_INVALIDDATA;
        }
    }

    window_xmin = FFMIN(avctx->width, FFMAX(0, s->xmin + col));
    window_xmax = FFMIN(avctx->width, FFMAX(0, s->xmin + col + td->xsize));
    window_ymin = FFMIN(avctx->height, FFMAX(0, line ));
    window_ymax = FFMIN(avctx->height, FFMAX(0, line + td->ysize));
    xsize = window_xmax - window_xmin;
    ysize = window_ymax - window_ymin;

    /* tile or scanline not visible skip decoding */
    if (xsize <= 0 || ysize <= 0)
        return 0;

    /* is the first tile or is a scanline */
    if(col == 0) {
        window_xmin = 0;
        /* pixels to add at the left of the display window */
        window_xoffset = FFMAX(0, s->xmin);
        /* bytes to add at the left of the display window */
        bxmin = window_xoffset * step;
    }

    /* is the last tile or is a scanline */
    if(col + td->xsize == s->xdelta) {
        window_xmax = avctx->width;
         /* bytes to add at the right of the display window */
        axmax = FFMAX(0, (avctx->width - (s->xmax + 1))) * step;
    }

    if (avctx->max_pixels && uncompressed_size > avctx->max_pixels * 16LL)
        return AVERROR_INVALIDDATA;

    {
        const int needs_tmp = s->compression != EXR_DWAA &&
                              s->compression != EXR_DWAB &&
                              s->compression != EXR_B44  &&
                              s->compression != EXR_B44A;
        if (needs_tmp && (data_size < uncompressed_size || s->is_tile)) {
            av_fast_padded_malloc(&td->tmp, &td->tmp_size, uncompressed_size);
            if (!td->tmp)
                return AVERROR(ENOMEM);
        }
    }

    /* Fast path: little-endian planar scanline PIZ fuses apply_lut directly from td->tmp into AVFrame */
    if (!HAVE_BIGENDIAN &&
        !s->is_tile &&
        s->compression == EXR_PIZ &&
        data_size < uncompressed_size &&
        !s->is_luma &&
        (s->desc->flags & AV_PIX_FMT_FLAG_FLOAT) &&
        (s->desc->flags & AV_PIX_FMT_FLAG_PLANAR) &&
        (s->pixel_type == EXR_HALF || s->pixel_type == EXR_FLOAT) &&
        step == (s->pixel_type == EXR_HALF ? 2 : 4)) {
        int is_identity = 0;
        const int pixel_half_size = (s->pixel_type == EXR_HALF) ? 1 : 2;
        const int data_xoffset_px = FFABS(FFMIN(0, s->xmin + col));
        const uint16_t *const tmp_u16 = (const uint16_t *)td->tmp;

        data_yoffset = FFABS(FFMIN(0, line));

        ret = piz_uncompress_to_tmp(s, src, data_size, uncompressed_size, td, &is_identity);
        if (ret < 0) {
            av_log(avctx, AV_LOG_ERROR, "decode_block() failed.\n");
            return ret;
        }

        for (c = 0; c < s->desc->nb_components; c++) {
            int plane      = s->desc->comp[c].plane;
            int ch_half    = s->channel_offsets[c] >> 1;
            int count      = xsize * pixel_half_size;
            const uint16_t *ch_base = tmp_u16 + (ptrdiff_t)ch_half * td->xsize * td->ysize +
                                      (ptrdiff_t)data_yoffset * td->xsize * pixel_half_size +
                                      (ptrdiff_t)data_xoffset_px * pixel_half_size;
            ptr = p->data[plane] + window_ymin * p->linesize[plane] +
                  (window_xmin * step) + s->desc->comp[c].offset;

            for (i = 0; i < ysize; i++, ptr += p->linesize[plane],
                                        ch_base += (ptrdiff_t)td->xsize * pixel_half_size) {
                uint16_t *dst_u16 = (uint16_t *)(ptr + window_xoffset * step);

                if (bxmin)
                    memset(ptr, 0, bxmin);

                if (is_identity) {
                    memcpy(dst_u16, ch_base, (size_t)count * sizeof(uint16_t));
                } else {
                    const uint16_t *const lut = td->lut;
                    int k = 0;
                    for (; k <= count - 4; k += 4) {
                        dst_u16[k + 0] = lut[ch_base[k + 0]];
                        dst_u16[k + 1] = lut[ch_base[k + 1]];
                        dst_u16[k + 2] = lut[ch_base[k + 2]];
                        dst_u16[k + 3] = lut[ch_base[k + 3]];
                    }
                    for (; k < count; k++)
                        dst_u16[k] = lut[ch_base[k]];
                }

                if (axmax)
                    memset((uint8_t *)(dst_u16 + count), 0, axmax);
            }
        }
        return 0;
    }

    if (data_size < uncompressed_size) {
        av_fast_padded_malloc(&td->uncompressed_data,
                              &td->uncompressed_size, uncompressed_size + 64);/* Force 64 padding for AVX2 reorder_pixels dst */

        if (!td->uncompressed_data)
            return AVERROR(ENOMEM);

        ret = AVERROR_INVALIDDATA;
        switch (s->compression) {
        case EXR_ZIP1:
        case EXR_ZIP16:
            ret = zip_uncompress(s, src, data_size, uncompressed_size, td);
            break;
        case EXR_PIZ:
            ret = piz_uncompress(s, src, data_size, uncompressed_size, td);
            break;
        case EXR_PXR24:
            ret = pxr24_uncompress(s, src, data_size, uncompressed_size, td);
            break;
        case EXR_RLE:
            ret = rle_uncompress(s, src, data_size, uncompressed_size, td);
            break;
        case EXR_B44:
        case EXR_B44A:
            ret = b44_uncompress(s, src, data_size, uncompressed_size, td);
            break;
        case EXR_DWAA:
        case EXR_DWAB:
            ret = dwa_uncompress(s, src, data_size, uncompressed_size, td);
            break;
        }
        if (ret < 0) {
            av_log(avctx, AV_LOG_ERROR, "decode_block() failed.\n");
            return ret;
        }
        src = td->uncompressed_data;
    }

    /* offsets to crop data outside display window */
    data_xoffset = FFABS(FFMIN(0, s->xmin + col)) * (s->pixel_type == EXR_HALF ? 2 : 4);
    data_yoffset = FFABS(FFMIN(0, line));
    data_window_offset = (data_yoffset * td->channel_line_size) + data_xoffset;

    if (s->channel_offsets[3] >= 0)
        channel_buffer[3] = src + (td->xsize * s->channel_offsets[3]) + data_window_offset;
    if (!s->is_luma) {
        channel_buffer[0] = src + (td->xsize * s->channel_offsets[0]) + data_window_offset;
        channel_buffer[1] = src + (td->xsize * s->channel_offsets[1]) + data_window_offset;
        channel_buffer[2] = src + (td->xsize * s->channel_offsets[2]) + data_window_offset;
        rgb_channel_count = 3;
    } else { /* put y data in the first channel_buffer and if needed, alpha in the second */
        channel_buffer[0] = src + (td->xsize * s->channel_offsets[1]) + data_window_offset;
        if (!(s->desc->flags & AV_PIX_FMT_FLAG_PLANAR))
            channel_buffer[1] = channel_buffer[3];
        rgb_channel_count = 1;
    }

    if (s->desc->flags & AV_PIX_FMT_FLAG_FLOAT) {
        const int is_planar = !!(s->desc->flags & AV_PIX_FMT_FLAG_PLANAR);
        for (c = 0; c < s->desc->nb_components; c++) {
            int plane = s->desc->comp[c].plane;
            ptr = p->data[plane] + window_ymin * p->linesize[plane] + (window_xmin * step) + s->desc->comp[c].offset;

            for (i = 0; i < ysize; i++, ptr += p->linesize[plane]) {
                const uint8_t *src = channel_buffer[c];
                uint8_t *ptr_x = ptr + window_xoffset * step;

                // Zero out the start if xmin is not 0
                if (bxmin && (is_planar || !c))
                    memset(ptr, 0, bxmin);

                if (s->pixel_type == EXR_FLOAT) {
                    if (!HAVE_BIGENDIAN && step == 4) {
                        memcpy(ptr_x, src, (size_t)xsize * 4);
                        ptr_x += (size_t)xsize * 4;
                    } else {
                        for (int x = 0; x < xsize; x++, ptr_x += step)
                            AV_WN32A(ptr_x, bytestream_get_le32(&src));
                    }
                } else if (s->pixel_type == EXR_HALF) {
                    if (!HAVE_BIGENDIAN && step == 2) {
                        memcpy(ptr_x, src, (size_t)xsize * 2);
                        ptr_x += (size_t)xsize * 2;
                    } else {
                        for (int x = 0; x < xsize; x++, ptr_x += step)
                            AV_WN16A(ptr_x, bytestream_get_le16(&src));
                    }
                }

                // Zero out the end if xmax+1 is not w
                if (axmax && (is_planar || !c))
                    memset(ptr_x, 0, axmax);
                channel_buffer[c] += td->channel_line_size;
            }
        }
    } else {

        av_assert1(s->pixel_type == EXR_UINT);
        ptr = p->data[0] + window_ymin * p->linesize[0] + (window_xmin * s->desc->nb_components * 2);

        for (i = 0; i < ysize; i++, ptr += p->linesize[0]) {

            const uint8_t * a;
            const uint8_t *rgb[3];
            uint16_t *ptr_x;

            for (c = 0; c < rgb_channel_count; c++) {
                rgb[c] = channel_buffer[c];
            }

            if (channel_buffer[3])
                a = channel_buffer[3];

            ptr_x = (uint16_t *) ptr;

            // Zero out the start if xmin is not 0
            memset(ptr_x, 0, bxmin);
            ptr_x += window_xoffset * s->desc->nb_components;

            for (x = 0; x < xsize; x++) {
                for (c = 0; c < rgb_channel_count; c++) {
                    *ptr_x++ = bytestream_get_le32(&rgb[c]) >> 16;
                }

                if (channel_buffer[3])
                    *ptr_x++ = bytestream_get_le32(&a) >> 16;
            }

            // Zero out the end if xmax+1 is not w
            memset(ptr_x, 0, axmax);

            channel_buffer[0] += td->channel_line_size;
            channel_buffer[1] += td->channel_line_size;
            channel_buffer[2] += td->channel_line_size;
            if (channel_buffer[3])
                channel_buffer[3] += td->channel_line_size;
        }
    }

    return 0;
}

static void skip_header_chunk(EXRContext *s)
{
    GetByteContext *gb = &s->gb;

    while (bytestream2_get_bytes_left(gb) > 0) {
        if (!bytestream2_peek_byte(gb))
            break;

        // Process unknown variables
        for (int i = 0; i < 2; i++) // value_name and value_type
            while (bytestream2_get_byte(gb) != 0);

        // Skip variable length
        bytestream2_skip(gb, bytestream2_get_le32(gb));
    }
}

/**
 * Check if the variable name corresponds to its data type.
 *
 * @param s              the EXRContext
 * @param value_name     name of the variable to check
 * @param value_type     type of the variable to check
 * @param minimum_length minimum length of the variable data
 *
 * @return bytes to read containing variable data
 *         -1 if variable is not found
 *         0 if buffer ended prematurely
 */
static int check_header_variable(EXRContext *s,
                                 const char *value_name,
                                 const char *value_type,
                                 unsigned int minimum_length)
{
    GetByteContext *gb = &s->gb;
    int var_size = -1;

    if (bytestream2_get_bytes_left(gb) >= minimum_length &&
        !strcmp(gb->buffer, value_name)) {
        // found value_name, jump to value_type (null terminated strings)
        gb->buffer += strlen(value_name) + 1;
        if (!strcmp(gb->buffer, value_type)) {
            gb->buffer += strlen(value_type) + 1;
            var_size = bytestream2_get_le32(gb);
            // don't go read past boundaries
            if (var_size > bytestream2_get_bytes_left(gb))
                var_size = 0;
        } else {
            // value_type not found, reset the buffer
            gb->buffer -= strlen(value_name) + 1;
            av_log(s->avctx, AV_LOG_WARNING,
                   "Unknown data type %s for header variable %s.\n",
                   value_type, value_name);
        }
    }

    return var_size;
}

static int decode_header(EXRContext *s, AVFrame *frame)
{
    AVDictionary *metadata = NULL;
    GetByteContext *gb = &s->gb;
    int magic_number, version, flags;
    int layer_match = 0;
    int ret;
    int dup_channels = 0;

    s->current_channel_offset = 0;
    s->xmin               = ~0;
    s->xmax               = ~0;
    s->ymin               = ~0;
    s->ymax               = ~0;
    s->xdelta             = ~0;
    s->ydelta             = ~0;
    s->channel_offsets[0] = -1;
    s->channel_offsets[1] = -1;
    s->channel_offsets[2] = -1;
    s->channel_offsets[3] = -1;
    s->pixel_type         = EXR_UNKNOWN;
    s->compression        = EXR_UNKN;
    s->nb_channels        = 0;
    s->w                  = 0;
    s->h                  = 0;
    s->tile_attr.xSize    = -1;
    s->tile_attr.ySize    = -1;
    s->is_tile            = 0;
    s->is_multipart       = 0;
    s->is_luma            = 0;
    s->has_channel        = 0;
    s->current_part       = 0;

    if (bytestream2_get_bytes_left(gb) < 10) {
        av_log(s->avctx, AV_LOG_ERROR, "Header too short to parse.\n");
        return AVERROR_INVALIDDATA;
    }

    magic_number = bytestream2_get_le32(gb);
    if (magic_number != 20000630) {
        /* As per documentation of OpenEXR, it is supposed to be
         * int 20000630 little-endian */
        av_log(s->avctx, AV_LOG_ERROR, "Wrong magic number %d.\n", magic_number);
        return AVERROR_INVALIDDATA;
    }

    version = bytestream2_get_byte(gb);
    if (version != 2) {
        avpriv_report_missing_feature(s->avctx, "Version %d", version);
        return AVERROR_PATCHWELCOME;
    }

    flags = bytestream2_get_le24(gb);

    if (flags & 0x02)
        s->is_tile = 1;
    if (flags & 0x10)
        s->is_multipart = 1;
    if (flags & 0x08) {
        avpriv_report_missing_feature(s->avctx, "deep data");
        return AVERROR_PATCHWELCOME;
    }

    // Parse the header
    while (bytestream2_get_bytes_left(gb) > 0) {
        int var_size;

        while (s->is_multipart && s->current_part < s->selected_part &&
               bytestream2_get_bytes_left(gb) > 0) {
            if (bytestream2_peek_byte(gb)) {
                skip_header_chunk(s);
            } else {
                bytestream2_skip(gb, 1);
                if (!bytestream2_peek_byte(gb))
                    break;
            }
            bytestream2_skip(gb, 1);
            s->current_part++;
        }

        if (!bytestream2_peek_byte(gb)) {
            if (!s->is_multipart)
                break;
            bytestream2_skip(gb, 1);
            if (s->current_part == s->selected_part) {
                while (bytestream2_get_bytes_left(gb) > 0) {
                    if (bytestream2_peek_byte(gb)) {
                        skip_header_chunk(s);
                    } else {
                        bytestream2_skip(gb, 1);
                        if (!bytestream2_peek_byte(gb))
                            break;
                    }
                }
            }
            if (!bytestream2_peek_byte(gb))
                break;
            s->current_part++;
        }

        if ((var_size = check_header_variable(s, "channels",
                                              "chlist", 38)) >= 0) {
            GetByteContext ch_gb;
            if (!var_size) {
                ret = AVERROR_INVALIDDATA;
                goto fail;
            }

            bytestream2_init(&ch_gb, gb->buffer, var_size);

            while (bytestream2_get_bytes_left(&ch_gb) >= 19) {
                EXRChannel *channel;
                enum ExrPixelType current_pixel_type;
                int channel_index = -1;
                int xsub, ysub;

                if (strcmp(s->layer, "") != 0) {
                    if (strncmp(ch_gb.buffer, s->layer, strlen(s->layer)) == 0) {
                        layer_match = 1;
                        av_log(s->avctx, AV_LOG_INFO,
                               "Channel match layer : %s.\n", ch_gb.buffer);
                        ch_gb.buffer += strlen(s->layer);
                        if (*ch_gb.buffer == '.')
                            ch_gb.buffer++;         /* skip dot if not given */
                    } else {
                        layer_match = 0;
                        av_log(s->avctx, AV_LOG_INFO,
                               "Channel doesn't match layer : %s.\n", ch_gb.buffer);
                    }
                } else {
                    layer_match = 1;
                }

                if (layer_match) { /* only search channel if the layer match is valid */
                    if (strlen(ch_gb.buffer) == 1) {
                        int ch_chr = av_toupper(*ch_gb.buffer);
                        if (ch_chr >= 'A' && ch_chr <= 'Z')
                            s->has_channel |= M(ch_chr);
                        av_log(s->avctx, AV_LOG_DEBUG, "%c\n", ch_chr);
                    }

                    if (!av_strcasecmp(ch_gb.buffer, "R") ||
                        !av_strcasecmp(ch_gb.buffer, "X") ||
                        !av_strcasecmp(ch_gb.buffer, "U")) {
                        channel_index = 0;
                    } else if (!av_strcasecmp(ch_gb.buffer, "G") ||
                               !av_strcasecmp(ch_gb.buffer, "V")) {
                        channel_index = 1;
                    } else if (!av_strcasecmp(ch_gb.buffer, "Y")) {
                        channel_index = 1;
                    } else if (!av_strcasecmp(ch_gb.buffer, "B") ||
                               !av_strcasecmp(ch_gb.buffer, "Z") ||
                               !av_strcasecmp(ch_gb.buffer, "W")) {
                        channel_index = 2;
                    } else if (!av_strcasecmp(ch_gb.buffer, "A")) {
                        channel_index = 3;
                    } else {
                        av_log(s->avctx, AV_LOG_WARNING,
                               "Unsupported channel %.256s.\n", ch_gb.buffer);
                    }
                }

                /* skip until you get a 0 */
                while (bytestream2_get_bytes_left(&ch_gb) > 0 &&
                       bytestream2_get_byte(&ch_gb))
                    continue;

                if (bytestream2_get_bytes_left(&ch_gb) < 4) {
                    av_log(s->avctx, AV_LOG_ERROR, "Incomplete header.\n");
                    ret = AVERROR_INVALIDDATA;
                    goto fail;
                }

                current_pixel_type = bytestream2_get_le32(&ch_gb);
                if (current_pixel_type >= EXR_UNKNOWN) {
                    avpriv_report_missing_feature(s->avctx, "Pixel type %d",
                                                  current_pixel_type);
                    ret = AVERROR_PATCHWELCOME;
                    goto fail;
                }

                bytestream2_skip(&ch_gb, 4);
                xsub = bytestream2_get_le32(&ch_gb);
                ysub = bytestream2_get_le32(&ch_gb);

                if (xsub != 1 || ysub != 1) {
                    avpriv_report_missing_feature(s->avctx,
                                                  "Subsampling %dx%d",
                                                  xsub, ysub);
                    ret = AVERROR_PATCHWELCOME;
                    goto fail;
                }

                if (channel_index >= 0 && s->channel_offsets[channel_index] == -1) { /* channel has not been previously assigned */
                    if (s->pixel_type != EXR_UNKNOWN &&
                        s->pixel_type != current_pixel_type) {
                        av_log(s->avctx, AV_LOG_ERROR,
                               "RGB channels not of the same depth.\n");
                        ret = AVERROR_INVALIDDATA;
                        goto fail;
                    }
                    s->pixel_type                     = current_pixel_type;
                    s->channel_offsets[channel_index] = s->current_channel_offset;
                } else if (channel_index >= 0) {
                    av_log(s->avctx, AV_LOG_WARNING,
                            "Multiple channels with index %d.\n", channel_index);
                    if (++dup_channels > 10) {
                        ret = AVERROR_INVALIDDATA;
                        goto fail;
                    }
                }

                av_assert0(s->nb_channels < INT_MAX); // Impossible due to size of the bitstream
                EXRChannel *new_channels = av_realloc_array(s->channels,
                                                            s->nb_channels + 1,
                                                            sizeof(EXRChannel));
                if (!new_channels) {
                    ret = AVERROR(ENOMEM);
                    goto fail;
                }
                s->nb_channels ++;
                s->channels = new_channels;

                channel             = &s->channels[s->nb_channels - 1];
                channel->pixel_type = current_pixel_type;
                channel->xsub       = xsub;
                channel->ysub       = ysub;

                if (current_pixel_type == EXR_HALF) {
                    s->current_channel_offset += 2;
                } else {/* Float or UINT32 */
                    s->current_channel_offset += 4;
                }
            }
            if        (!((M('R') + M('G') + M('B')) & ~s->has_channel)) {
                s->is_luma = 0;
            } else if (!((M('X') + M('Y') + M('Z')) & ~s->has_channel)) {
                s->is_luma = 0;
            } else if (!((M('Y') + M('U') + M('V')) & ~s->has_channel)) {
                s->is_luma = 0;
            } else if (!((M('Y')                  ) & ~s->has_channel) &&
                       !((M('R') + M('G') + M('B') + M('U') + M('V') + M('X') + M('Z')) &  s->has_channel)) {
                s->is_luma = 1;
            } else {
                avpriv_request_sample(s->avctx, "Uncommon channel combination");
                ret = AVERROR_PATCHWELCOME;
                goto fail;
            }

            /* Check if all channels are set with an offset or if the channels
             * are causing an overflow  */
            if (!s->is_luma) {/* if we expected to have at least 3 channels */
                if (FFMIN3(s->channel_offsets[0],
                           s->channel_offsets[1],
                           s->channel_offsets[2]) < 0) {
                    if (s->channel_offsets[0] < 0)
                        av_log(s->avctx, AV_LOG_ERROR, "Missing red channel.\n");
                    if (s->channel_offsets[1] < 0)
                        av_log(s->avctx, AV_LOG_ERROR, "Missing green channel.\n");
                    if (s->channel_offsets[2] < 0)
                        av_log(s->avctx, AV_LOG_ERROR, "Missing blue channel.\n");
                    ret = AVERROR_INVALIDDATA;
                    goto fail;
                }
            }

            // skip one last byte and update main gb
            gb->buffer = ch_gb.buffer + 1;
            continue;
        } else if ((var_size = check_header_variable(s, "dataWindow", "box2i",
                                                     31)) >= 0) {
            int xmin, ymin, xmax, ymax;
            if (!var_size) {
                ret = AVERROR_INVALIDDATA;
                goto fail;
            }

            xmin   = bytestream2_get_le32(gb);
            ymin   = bytestream2_get_le32(gb);
            xmax   = bytestream2_get_le32(gb);
            ymax   = bytestream2_get_le32(gb);

            if (xmin > xmax || ymin > ymax ||
                ymax == INT_MAX || xmax == INT_MAX ||
                (unsigned)xmax - xmin >= INT_MAX ||
                (unsigned)ymax - ymin >= INT_MAX) {
                ret = AVERROR_INVALIDDATA;
                goto fail;
            }
            s->xmin = xmin;
            s->xmax = xmax;
            s->ymin = ymin;
            s->ymax = ymax;
            s->xdelta = (s->xmax - s->xmin) + 1;
            s->ydelta = (s->ymax - s->ymin) + 1;

            continue;
        } else if ((var_size = check_header_variable(s, "displayWindow",
                                                     "box2i", 34)) >= 0) {
            int32_t sx, sy, dx, dy;

            if (!var_size) {
                ret = AVERROR_INVALIDDATA;
                goto fail;
            }

            sx = bytestream2_get_le32(gb);
            sy = bytestream2_get_le32(gb);
            dx = bytestream2_get_le32(gb);
            dy = bytestream2_get_le32(gb);

            s->w = (unsigned)dx - sx + 1;
            s->h = (unsigned)dy - sy + 1;

            continue;
        } else if ((var_size = check_header_variable(s, "lineOrder",
                                                     "lineOrder", 25)) >= 0) {
            int line_order;
            if (!var_size) {
                ret = AVERROR_INVALIDDATA;
                goto fail;
            }

            line_order = bytestream2_get_byte(gb);
            av_log(s->avctx, AV_LOG_DEBUG, "line order: %d.\n", line_order);
            if (line_order > 2) {
                av_log(s->avctx, AV_LOG_ERROR, "Unknown line order.\n");
                ret = AVERROR_INVALIDDATA;
                goto fail;
            }

            continue;
        } else if ((var_size = check_header_variable(s, "pixelAspectRatio",
                                                     "float", 31)) >= 0) {
            if (!var_size) {
                ret = AVERROR_INVALIDDATA;
                goto fail;
            }

            s->sar = bytestream2_get_le32(gb);

            continue;
        } else if ((var_size = check_header_variable(s, "compression",
                                                     "compression", 29)) >= 0) {
            if (!var_size) {
                ret = AVERROR_INVALIDDATA;
                goto fail;
            }

            if (s->compression == EXR_UNKN)
                s->compression = bytestream2_get_byte(gb);
            else {
                bytestream2_skip(gb, 1);
                av_log(s->avctx, AV_LOG_WARNING,
                       "Found more than one compression attribute.\n");
            }

            continue;
        } else if ((var_size = check_header_variable(s, "tiles",
                                                     "tiledesc", 22)) >= 0) {
            uint8_t tileLevel;

            if (!s->is_tile)
                av_log(s->avctx, AV_LOG_WARNING,
                       "Found tile attribute and scanline flags. Exr will be interpreted as scanline.\n");

            s->tile_attr.xSize = bytestream2_get_le32(gb);
            s->tile_attr.ySize = bytestream2_get_le32(gb);

            tileLevel = bytestream2_get_byte(gb);
            s->tile_attr.level_mode = tileLevel & 0x0f;
            s->tile_attr.level_round = (tileLevel >> 4) & 0x0f;

            if (s->tile_attr.level_mode >= EXR_TILE_LEVEL_UNKNOWN) {
                avpriv_report_missing_feature(s->avctx, "Tile level mode %d",
                                              s->tile_attr.level_mode);
                ret = AVERROR_PATCHWELCOME;
                goto fail;
            }

            if (s->tile_attr.level_round >= EXR_TILE_ROUND_UNKNOWN) {
                avpriv_report_missing_feature(s->avctx, "Tile level round %d",
                                              s->tile_attr.level_round);
                ret = AVERROR_PATCHWELCOME;
                goto fail;
            }

            continue;
        } else if ((var_size = check_header_variable(s, "writer",
                                                     "string", 1)) >= 0) {
            uint8_t key[256] = { 0 };

            bytestream2_get_buffer(gb, key, FFMIN(sizeof(key) - 1, var_size));
            av_dict_set(&metadata, "writer", key, 0);

            continue;
        } else if ((var_size = check_header_variable(s, "framesPerSecond",
                                                     "rational", 33)) >= 0) {
            if (!var_size) {
                ret = AVERROR_INVALIDDATA;
                goto fail;
            }

            s->avctx->framerate.num = bytestream2_get_le32(gb);
            s->avctx->framerate.den = bytestream2_get_le32(gb);

            continue;
        } else if ((var_size = check_header_variable(s, "chunkCount",
                                                     "int", 23)) >= 0) {

            s->chunk_count = bytestream2_get_le32(gb);

            continue;
        } else if ((var_size = check_header_variable(s, "type",
                                                     "string", 16)) >= 0) {
            uint8_t key[256] = { 0 };

            bytestream2_get_buffer(gb, key, FFMIN(sizeof(key) - 1, var_size));
            if (strncmp("scanlineimage", key, var_size) &&
                strncmp("tiledimage", key, var_size)) {
                ret = AVERROR_PATCHWELCOME;
                goto fail;
            }

            continue;
        } else if ((var_size = check_header_variable(s, "preview",
                                                     "preview", 16)) >= 0) {
            uint32_t pw = bytestream2_get_le32(gb);
            uint32_t ph = bytestream2_get_le32(gb);
            uint64_t psize = pw * (uint64_t)ph;
            if (psize > INT64_MAX / 4) {
                ret = AVERROR_INVALIDDATA;
                goto fail;
            }
            psize *= 4;

            if ((int64_t)psize >= bytestream2_get_bytes_left(gb)) {
                ret = AVERROR_INVALIDDATA;
                goto fail;
            }

            bytestream2_skip(gb, psize);

            continue;
        }

        // Check if there are enough bytes for a header
        if (bytestream2_get_bytes_left(gb) <= 9) {
            av_log(s->avctx, AV_LOG_ERROR, "Incomplete header\n");
            ret = AVERROR_INVALIDDATA;
            goto fail;
        }

        // Process unknown variables
        {
            uint8_t name[256] = { 0 };
            uint8_t type[256] = { 0 };
            uint8_t value[8192] = { 0 };
            int i = 0, size;

            while (bytestream2_get_bytes_left(gb) > 0 &&
                   bytestream2_peek_byte(gb) && i < 255) {
                name[i++] = bytestream2_get_byte(gb);
            }

            bytestream2_skip(gb, 1);
            i = 0;
            while (bytestream2_get_bytes_left(gb) > 0 &&
                   bytestream2_peek_byte(gb) && i < 255) {
                type[i++] = bytestream2_get_byte(gb);
            }
            bytestream2_skip(gb, 1);
            size = bytestream2_get_le32(gb);

            bytestream2_get_buffer(gb, value, FFMIN(sizeof(value) - 1, size));
            if (size > sizeof(value) - 1)
                bytestream2_skip(gb, size - (sizeof(value) - 1));
            if (!strcmp(type, "string"))
                av_dict_set(&metadata, name, value, 0);
        }
    }

    if (s->compression == EXR_UNKN) {
        av_log(s->avctx, AV_LOG_ERROR, "Missing compression attribute.\n");
        ret = AVERROR_INVALIDDATA;
        goto fail;
    }

    if (s->is_tile) {
        if (s->tile_attr.xSize < 1 || s->tile_attr.ySize < 1) {
            av_log(s->avctx, AV_LOG_ERROR, "Invalid tile attribute.\n");
            ret = AVERROR_INVALIDDATA;
            goto fail;
        }
    }

    if (bytestream2_get_bytes_left(gb) <= 0) {
        av_log(s->avctx, AV_LOG_ERROR, "Incomplete frame.\n");
        ret = AVERROR_INVALIDDATA;
        goto fail;
    }

    frame->metadata = metadata;

    // aaand we are done
    bytestream2_skip(gb, 1);
    return 0;
fail:
    av_dict_free(&metadata);
    return ret;
}

static int decode_frame(AVCodecContext *avctx, AVFrame *picture,
                        int *got_frame, AVPacket *avpkt)
{
    EXRContext *s = avctx->priv_data;
    GetByteContext *gb = &s->gb;
    uint8_t *ptr;

    int i, y, ret, ymax;
    int planes;
    int out_line_size;
    int64_t nb_blocks;   /* nb scanline or nb tile */
    uint64_t start_offset_table;
    uint64_t start_next_scanline;

    bytestream2_init(gb, avpkt->data, avpkt->size);

    if ((ret = decode_header(s, picture)) < 0)
        return ret;

    if (s->compression == EXR_DWAA ||
        s->compression == EXR_DWAB) {
        for (int i = 0; i<s->nb_channels; i++) {
            EXRChannel *channel = &s->channels[i];
            if (channel->pixel_type != s->pixel_type) {
                avpriv_request_sample(s->avctx, "mixed pixel type DWA");
                return AVERROR_PATCHWELCOME;
            }
        }
    }

    switch (s->pixel_type) {
    case EXR_HALF:
        if (s->channel_offsets[3] >= 0) {
            if (!s->is_luma) {
                avctx->pix_fmt = AV_PIX_FMT_GBRAPF16;
            } else {
                avctx->pix_fmt = AV_PIX_FMT_YAF16;
            }
        } else {
            if (!s->is_luma) {
                avctx->pix_fmt = AV_PIX_FMT_GBRPF16;
            } else {
                avctx->pix_fmt = AV_PIX_FMT_GRAYF16;
            }
        }
        break;
    case EXR_FLOAT:
        if (s->channel_offsets[3] >= 0) {
            if (!s->is_luma) {
                avctx->pix_fmt = AV_PIX_FMT_GBRAPF32;
            } else {
                avctx->pix_fmt = AV_PIX_FMT_YAF32;
            }
        } else {
            if (!s->is_luma) {
                avctx->pix_fmt = AV_PIX_FMT_GBRPF32;
            } else {
                avctx->pix_fmt = AV_PIX_FMT_GRAYF32;
            }
        }
        break;
    case EXR_UINT:
        if (s->channel_offsets[3] >= 0) {
            if (!s->is_luma) {
                avctx->pix_fmt = AV_PIX_FMT_RGBA64;
            } else {
                avctx->pix_fmt = AV_PIX_FMT_YA16;
            }
        } else {
            if (!s->is_luma) {
                avctx->pix_fmt = AV_PIX_FMT_RGB48;
            } else {
                avctx->pix_fmt = AV_PIX_FMT_GRAY16;
            }
        }
        break;
    default:
        av_log(avctx, AV_LOG_ERROR, "Missing channel list.\n");
        return AVERROR_INVALIDDATA;
    }

    if (s->channel_offsets[3] >= 0)
        avctx->alpha_mode = AVALPHA_MODE_PREMULTIPLIED;

    avctx->color_trc = AVCOL_TRC_LINEAR;

    switch (s->compression) {
    case EXR_RAW:
    case EXR_RLE:
    case EXR_ZIP1:
        s->scan_lines_per_block = 1;
        break;
    case EXR_PXR24:
    case EXR_ZIP16:
        s->scan_lines_per_block = 16;
        break;
    case EXR_PIZ:
    case EXR_B44:
    case EXR_B44A:
    case EXR_DWAA:
        s->scan_lines_per_block = 32;
        break;
    case EXR_DWAB:
        s->scan_lines_per_block = 256;
        break;
    default:
        avpriv_report_missing_feature(avctx, "Compression %d", s->compression);
        return AVERROR_PATCHWELCOME;
    }

    /* Verify the xmin, xmax, ymin and ymax before setting the actual image size.
     * It's possible for the data window can larger or outside the display window */
    if (s->xmin > s->xmax  || s->ymin > s->ymax ||
        s->ydelta == 0xFFFFFFFF || s->xdelta == 0xFFFFFFFF) {
        av_log(avctx, AV_LOG_ERROR, "Wrong or missing size information.\n");
        return AVERROR_INVALIDDATA;
    }

    if ((ret = ff_set_dimensions(avctx, s->w, s->h)) < 0)
        return ret;

    ff_set_sar(s->avctx, av_d2q(av_int2float(s->sar), 255));

    if (avctx->skip_frame >= AVDISCARD_ALL)
        return avpkt->size;

    s->desc          = av_pix_fmt_desc_get(avctx->pix_fmt);
    if (!s->desc)
        return AVERROR_INVALIDDATA;

    planes           = av_pix_fmt_count_planes(avctx->pix_fmt);
    out_line_size    = avctx->width * s->desc->comp[0].step;

    if (s->is_tile) {
        if (s->tile_attr.ySize <= 0 || s->tile_attr.xSize <= 0)
            return AVERROR_INVALIDDATA;
        nb_blocks = ((s->xdelta + s->tile_attr.xSize - 1) / s->tile_attr.xSize) *
        (int64_t)((s->ydelta + s->tile_attr.ySize - 1) / s->tile_attr.ySize);
    } else { /* scanline */
        nb_blocks = (s->ydelta + s->scan_lines_per_block - 1) /
        s->scan_lines_per_block;
    }

    if ((ret = ff_thread_get_buffer(avctx, picture, 0)) < 0)
        return ret;

    if (bytestream2_get_bytes_left(gb)/8 < nb_blocks)
        return AVERROR_INVALIDDATA;

    if (avctx->max_pixels) {
        int64_t block_pixels = s->is_tile
            ? (int64_t)FFMIN(s->tile_attr.xSize, s->xdelta) *
                      FFMIN(s->tile_attr.ySize, s->ydelta)
            : (int64_t)s->xdelta *
                      FFMIN(s->scan_lines_per_block, s->ydelta);
        if (nb_blocks > avctx->max_pixels / FFMAX(block_pixels, 1))
            return AVERROR_INVALIDDATA;
    }

    // check offset table and recreate it if need
    if (!s->is_tile && bytestream2_peek_le64(gb) == 0) {
        PutByteContext offset_table_writer;

        av_log(s->avctx, AV_LOG_DEBUG, "recreating invalid scanline offset table\n");

        s->offset_table = av_realloc_f(s->offset_table, nb_blocks, 8);
        if (!s->offset_table)
            return AVERROR(ENOMEM);

        start_offset_table = bytestream2_tell(gb);
        start_next_scanline = start_offset_table + nb_blocks * 8;
        bytestream2_init_writer(&offset_table_writer, s->offset_table, nb_blocks * 8);

        for (y = 0; y < nb_blocks; y++) {
            /* write offset of prev scanline in offset table */
            bytestream2_put_le64(&offset_table_writer, start_next_scanline);

            /* get len of next scanline */
            bytestream2_seek(gb, start_next_scanline + 4, SEEK_SET);/* skip line number */
            start_next_scanline += (bytestream2_get_le32(gb) + 8);
        }
        bytestream2_init(gb, s->offset_table, nb_blocks * 8);
    }

    // save pointer we are going to use in decode_block
    s->buf      = avpkt->data;
    s->buf_size = avpkt->size;

    // Zero out the start if ymin is not 0
    for (i = 0; i < planes; i++) {
        ptr = picture->data[i];
        for (y = 0; y < FFMIN(s->ymin, s->h); y++) {
            memset(ptr, 0, out_line_size);
            ptr += picture->linesize[i];
        }
    }

    s->picture = picture;

    {
        const int elem_bytes = (s->pixel_type == EXR_HALF) ? 2 : 4;
        const int o_ch       = (s->nb_channels == 4);
        const int use_dwab_mt =
            !HAVE_BIGENDIAN &&
            s->compression == EXR_DWAB &&
            !s->is_tile &&
            (avctx->active_thread_type & FF_THREAD_SLICE) &&
            avctx->thread_count > 1 &&
            nb_blocks > 0 &&
            nb_blocks < avctx->thread_count * 2 &&
            !s->is_luma &&
            (s->pixel_type == EXR_HALF || s->pixel_type == EXR_FLOAT) &&
            (s->desc->flags & AV_PIX_FMT_FLAG_FLOAT) &&
            (s->desc->flags & AV_PIX_FMT_FLAG_PLANAR) &&
            s->desc->comp[0].step == elem_bytes &&
            s->desc->comp[0].offset == 0 &&
            s->desc->comp[1].offset == 0 &&
            s->desc->comp[2].offset == 0 &&
            (s->nb_channels == 3 || (s->nb_channels == 4 && s->desc->nb_components == 4 &&
                                     s->desc->comp[3].offset == 0 && s->channel_offsets[3] == 0)) &&
            s->channel_offsets[2] == o_ch * elem_bytes &&
            s->channel_offsets[1] == (o_ch + 1) * elem_bytes &&
            s->channel_offsets[0] == (o_ch + 2) * elem_bytes;

        if (use_dwab_mt) {
            if (nb_blocks > s->dwab_chunks_cap) {
                EXRDwabChunk *new_ck = av_realloc_array(s->dwab_chunks, (size_t)nb_blocks, sizeof(*new_ck));
                if (!new_ck)
                    return AVERROR(ENOMEM);
                memset(new_ck + s->dwab_chunks_cap, 0,
                       (size_t)(nb_blocks - s->dwab_chunks_cap) * sizeof(*new_ck));
                s->dwab_chunks     = new_ck;
                s->dwab_chunks_cap = (int)nb_blocks;
            }

            /* Phase 1: parallel chunk AC Huffman + DC zlib + RLE alpha + band offset indexing */
            avctx->execute2(avctx, dwab_decode_phase1, s->thread_data, NULL, (int)nb_blocks);

            int total_bands = 0;
            for (int c = 0; c < nb_blocks; c++) {
                if (s->dwab_chunks[c].status > 0)
                    total_bands += s->dwab_chunks[c].dc_h;
            }

            if (total_bands > 0) {
                if (total_bands > s->dwab_bands_cap) {
                    EXRDwabBand *new_bd = av_realloc_array(s->dwab_bands, (size_t)total_bands, sizeof(*new_bd));
                    if (!new_bd)
                        return AVERROR(ENOMEM);
                    s->dwab_bands     = new_bd;
                    s->dwab_bands_cap = total_bands;
                }

                int bi = 0;
                for (int c = 0; c < nb_blocks; c++) {
                    if (s->dwab_chunks[c].status > 0) {
                        for (int by = 0; by < s->dwab_chunks[c].dc_h; by++) {
                            s->dwab_bands[bi].chunk_idx = c;
                            s->dwab_bands[bi].by        = by;
                            bi++;
                        }
                    }
                }

                /* Phase 2: parallel 8-row band IDCT + fused CSC/to_linear + direct AVFrame write */
                avctx->execute2(avctx, dwab_decode_phase2_band, s->thread_data, NULL, total_bands);
            }
        } else {
            avctx->execute2(avctx, decode_block, s->thread_data, NULL, nb_blocks);
        }
    }

    ymax = FFMAX(0, s->ymax + 1);
    // Zero out the end if ymax+1 is not h
    if (ymax < avctx->height)
        for (i = 0; i < planes; i++) {
            ptr = picture->data[i] + (ymax * picture->linesize[i]);
            for (y = ymax; y < avctx->height; y++) {
                memset(ptr, 0, out_line_size);
                ptr += picture->linesize[i];
            }
        }

    picture->pict_type = AV_PICTURE_TYPE_I;
    *got_frame = 1;

    return avpkt->size;
}

static av_cold int decode_init(AVCodecContext *avctx)
{
    EXRContext *s = avctx->priv_data;

    ff_init_float2half_tables(&s->f2h_tables);
    ff_init_half2float_tables(&s->h2f_tables);
    s->dwa_log_base = expf(2.2f);

    s->avctx              = avctx;

    ff_exrdsp_init(&s->dsp);

#if HAVE_BIGENDIAN
    ff_bswapdsp_init(&s->bbdsp);
#endif

    // allocate thread data, used for non EXR_RAW compression types
    s->thread_data = av_calloc(avctx->thread_count, sizeof(*s->thread_data));
    if (!s->thread_data)
        return AVERROR(ENOMEM);

    return 0;
}

static av_cold int decode_end(AVCodecContext *avctx)
{
    EXRContext *s = avctx->priv_data;
    int i;
    for (i = 0; i < avctx->thread_count; i++) {
        EXRThreadData *td = &s->thread_data[i];
        av_freep(&td->uncompressed_data);
        av_freep(&td->tmp);
        av_freep(&td->bitmap);
        av_freep(&td->lut);
        av_freep(&td->huf_len);
        av_freep(&td->huf_lut);
        av_freep(&td->huf_sorted_syms);
        av_freep(&td->ac_data);
        av_freep(&td->dc_data);
        av_freep(&td->dc_float);
        av_freep(&td->rle_data);
        av_freep(&td->rle_raw_data);
        if (td->zstream_init) {
            inflateEnd(&td->zstream);
            td->zstream_init = 0;
        }
    }

    for (i = 0; i < s->dwab_chunks_cap; i++) {
        EXRDwabChunk *ck = &s->dwab_chunks[i];
        av_freep(&ck->ac_data);
        av_freep(&ck->dc_data);
        av_freep(&ck->dc_float);
        av_freep(&ck->rle_data);
        av_freep(&ck->rle_raw_data);
    }
    av_freep(&s->dwab_chunks);
    av_freep(&s->dwab_bands);
    s->dwab_chunks_cap = 0;
    s->dwab_bands_cap  = 0;

    av_freep(&s->thread_data);
    av_freep(&s->channels);
    av_freep(&s->offset_table);

    return 0;
}

#define OFFSET(x) offsetof(EXRContext, x)
#define VD AV_OPT_FLAG_VIDEO_PARAM | AV_OPT_FLAG_DECODING_PARAM
static const AVOption options[] = {
    { "layer", "Set the decoding layer", OFFSET(layer),
        AV_OPT_TYPE_STRING, { .str = "" }, 0, 0, VD },
    { "part",  "Set the decoding part", OFFSET(selected_part),
        AV_OPT_TYPE_INT, { .i64 = 0 }, 0, INT_MAX, VD },
    { NULL },
};

static const AVClass exr_class = {
    .class_name = "EXR",
    .item_name  = av_default_item_name,
    .option     = options,
    .version    = LIBAVUTIL_VERSION_INT,
};

const FFCodec ff_exr_decoder = {
    .p.name           = "exr",
    CODEC_LONG_NAME("OpenEXR image"),
    .p.type           = AVMEDIA_TYPE_VIDEO,
    .p.id             = AV_CODEC_ID_EXR,
    .priv_data_size   = sizeof(EXRContext),
    .init             = decode_init,
    .close            = decode_end,
    FF_CODEC_DECODE_CB(decode_frame),
    .p.capabilities   = AV_CODEC_CAP_DR1 | AV_CODEC_CAP_FRAME_THREADS |
                        AV_CODEC_CAP_SLICE_THREADS,
    .caps_internal    = FF_CODEC_CAP_SKIP_FRAME_FILL_PARAM,
    .p.priv_class     = &exr_class,
};
