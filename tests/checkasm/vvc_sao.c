/*
 * Copyright (c) 2018 Yingming Fan <yingmingfan@gmail.com>
 *
 * This file is part of FFmpeg.
 *
 * FFmpeg is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 *
 * FFmpeg is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License along
 * with FFmpeg; if not, write to the Free Software Foundation, Inc.,
 * 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
 */

#include <string.h>

#include "checkasm.h"
#include "libavutil/intreadwrite.h"
#include "libavutil/mem_internal.h"

#include "libavcodec/vvc/dsp.h"
#include "libavcodec/vvc/ctu.h"

static const uint32_t pixel_mask[3] = { 0xffffffff, 0x03ff03ff, 0x0fff0fff };
static const uint32_t sao_size[] = {8, 16, 32, 48, 64, 80, 96, 112, 128};

#define SIZEOF_PIXEL ((bit_depth + 7) / 8)
#define PIXEL_STRIDE (2*MAX_CTU_SIZE + AV_INPUT_BUFFER_PADDING_SIZE) //same with sao_edge src_stride
#define BUF_SIZE (PIXEL_STRIDE * (MAX_CTU_SIZE+2) * 2) //+2 for top and bottom row, *2 for high bit depth
#define OFFSET_THRESH (1 << (bit_depth - 5))
#define OFFSET_LENGTH 5

#define randomize_buffers(buf0, buf1, size)                 \
    do {                                                    \
        uint32_t mask = pixel_mask[(bit_depth - 8) >> 1];   \
        int k;                                              \
        for (k = 0; k < size; k += 4) {                     \
            uint32_t r = rnd() & mask;                      \
            AV_WN32A(buf0 + k, r);                          \
            AV_WN32A(buf1 + k, r);                          \
        }                                                   \
    } while (0)

#define randomize_buffers2(buf, size)                       \
    do {                                                    \
        uint32_t max_offset = OFFSET_THRESH;                \
        int k;                                              \
        if (bit_depth == 8) {                               \
            for (k = 0; k < size; k++) {                    \
                uint8_t r = rnd() % max_offset;             \
                buf[k] = r;                                 \
            }                                               \
        } else {                                            \
            for (k = 0; k < size; k++) {                    \
                uint16_t r = rnd() % max_offset;            \
                buf[k] = r;                                 \
            }                                               \
        }                                                   \
    } while (0)

static void check_sao_band(VVCDSPContext *h, int bit_depth)
{
    PIXEL_RECT(dst0, MAX_CTU_SIZE, MAX_CTU_SIZE);
    PIXEL_RECT(dst1, MAX_CTU_SIZE, MAX_CTU_SIZE);
    LOCAL_ALIGNED_32(uint8_t, src0, [BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, src1, [BUF_SIZE]);
    int16_t offset_val[OFFSET_LENGTH];
    const int left_class = rnd()%32;
    const int walign = 16;

    for (int i = 0; i < FF_ARRAY_ELEMS(sao_size); i++) {
        const int block_size = sao_size[i];
        const int prev_size = i > 0 ? sao_size[i - 1] : 0;
        ptrdiff_t stride = PIXEL_STRIDE*SIZEOF_PIXEL;
        declare_func(void, uint8_t *dst, const uint8_t *src, ptrdiff_t dst_stride, ptrdiff_t src_stride,
                     const int16_t *sao_offset_val, int sao_left_class, int width, int height);

        if (check_func(h->sao.band_filter[i], "vvc_sao_band_%d_%d", block_size, bit_depth)) {

            for (int w = prev_size + 4; w <= block_size; w += 4) {
                randomize_buffers(src0, src1, BUF_SIZE);
                randomize_buffers2(offset_val, OFFSET_LENGTH);
                CLEAR_PIXEL_RECT(dst0);
                CLEAR_PIXEL_RECT(dst1);

                call_ref(dst0, src0, dst0_stride, stride, offset_val, left_class, w, block_size);
                call_new(dst1, src1, dst1_stride, stride, offset_val, left_class, w, block_size);
                checkasm_check_pixel_padded_align(dst0, dst0_stride, dst1, dst1_stride, w, block_size, "dst", walign, 1);
            }
            bench_new(dst1, src1, dst1_stride, stride, offset_val, left_class, block_size, block_size);
        }
    }
}

static void check_sao_edge(VVCDSPContext *h, int bit_depth)
{
    PIXEL_RECT(dst0, MAX_CTU_SIZE, MAX_CTU_SIZE);
    PIXEL_RECT(dst1, MAX_CTU_SIZE, MAX_CTU_SIZE);
    LOCAL_ALIGNED_32(uint8_t, src0, [BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, src1, [BUF_SIZE]);
    int16_t offset_val[OFFSET_LENGTH];
    const int eo = rnd()%4;
    const int walign = 16;

    for (int i = 0; i < FF_ARRAY_ELEMS(sao_size); i++) {
        int block_size = sao_size[i];
        int prev_size = i > 0 ? sao_size[i - 1] : 0;
        int offset = (AV_INPUT_BUFFER_PADDING_SIZE + PIXEL_STRIDE)*SIZEOF_PIXEL;
        declare_func(void, uint8_t *dst, const uint8_t *src, ptrdiff_t stride_dst,
                     const int16_t *sao_offset_val, int eo, int width, int height);

        if (check_func(h->sao.edge_filter[i], "vvc_sao_edge_%d_%d", block_size, bit_depth)) {
            for (int w = prev_size + 4; w <= block_size; w += 4) {
                randomize_buffers(src0, src1, BUF_SIZE);
                randomize_buffers2(offset_val, OFFSET_LENGTH);
                CLEAR_PIXEL_RECT(dst0);
                CLEAR_PIXEL_RECT(dst1);

                call_ref(dst0, src0 + offset, dst0_stride, offset_val, eo, w, block_size);
                call_new(dst1, src1 + offset, dst1_stride, offset_val, eo, w, block_size);
                checkasm_check_pixel_padded_align(dst0, dst0_stride, dst1, dst1_stride, w, block_size, "dst", walign, 1);
            }
            bench_new(dst1, src1 + offset, dst1_stride, offset_val, eo, block_size, block_size);
        }
    }
}

static void check_lmcs(VVCDSPContext *h, int bit_depth)
{
    static const int widths[]  = { 1, 2, 4, 7, 8, 12, 16, 24, 32, 64, 128 };
    static const int heights[] = { 1, 4, 16, 64 };
    LOCAL_ALIGNED_32(uint8_t, dst0, [BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, dst1, [BUF_SIZE]);
    uint8_t  lut8[256];
    uint16_t lut16[4096];
    const void *lut = (bit_depth == 8) ? (const void *)lut8 : (const void *)lut16;
    const ptrdiff_t stride = PIXEL_STRIDE * SIZEOF_PIXEL;
    const int max_pix = (1 << bit_depth) - 1;

    declare_func(void, uint8_t *dst, ptrdiff_t dst_stride, int width, int height, const void *lut);

    if (bit_depth == 8) {
        for (int i = 0; i < 256; i++)
            lut8[i] = rnd() & 0xff;
    } else {
        for (int i = 0; i <= max_pix; i++)
            lut16[i] = rnd() & max_pix;
    }

    for (int hi = 0; hi < FF_ARRAY_ELEMS(heights); hi++) {
        const int height = heights[hi];
        for (int wi = 0; wi < FF_ARRAY_ELEMS(widths); wi++) {
            const int width = widths[wi];
            if (check_func(h->lmcs.filter, "vvc_lmcs_%dx%d_%d", width, height, bit_depth)) {
                randomize_buffers(dst0, dst1, BUF_SIZE);
                // Force boundary pixel values (0 and max_pix) in row 0 to verify ASan-safe gather
                if (bit_depth == 8) {
                    dst0[0] = dst1[0] = 0;
                    dst0[width - 1] = dst1[width - 1] = 255;
                } else {
                    ((uint16_t *)dst0)[0] = ((uint16_t *)dst1)[0] = 0;
                    ((uint16_t *)dst0)[width - 1] = ((uint16_t *)dst1)[width - 1] = max_pix;
                }
                call_ref(dst0, stride, width, height, lut);
                call_new(dst1, stride, width, height, lut);
                if (memcmp(dst0, dst1, BUF_SIZE))
                    fail();
                if (width == 64 && height == 64)
                    bench_new(dst1, stride, width, height, lut);
            }
        }
    }
}

#define LF_STRIDE 64
#define LF_ROWS   32
#define LF_BUF_BYTES (LF_STRIDE * LF_ROWS * 2)

static void fill_lf_buf(uint8_t *b0, uint8_t *b1, int bit_depth, int mode)
{
    const int max_pix = (1 << bit_depth) - 1;
    const int base = (rnd() % (max_pix / 2)) + (max_pix / 4);
    memset(b0, 0, LF_BUF_BYTES);
    memset(b1, 0, LF_BUF_BYTES);
    for (int r = 0; r < LF_ROWS; r++) {
        for (int c = 0; c < LF_STRIDE; c++) {
            int v;
            if (mode == 0) {
                // Very smooth: triggers large / strong deblocking
                v = base + ((int)(rnd() % 5) - 2);
            } else if (mode == 1) {
                // Edge jump across center: triggers strong / weak
                int side = (r >= 16 || c >= 16) ? 1 : -1;
                v = base + side * (4 << (bit_depth - 8)) + ((int)(rnd() % 7) - 3);
            } else if (mode == 2) {
                // Noisy medium delta: exercises weak active/inactive per-lane blend
                v = base + ((int)(rnd() % (40 << (bit_depth - 8))) - (20 << (bit_depth - 8)));
            } else {
                v = rnd() & max_pix;
            }
            v = av_clip(v, 0, max_pix);
            if (bit_depth == 8) {
                b0[r * LF_STRIDE + c] = b1[r * LF_STRIDE + c] = (uint8_t)v;
            } else {
                ((uint16_t *)b0)[r * LF_STRIDE + c] = ((uint16_t *)b1)[r * LF_STRIDE + c] = (uint16_t)v;
            }
        }
    }
}

static void check_lf(VVCDSPContext *h, int bit_depth)
{
    static const uint8_t luma_lens[][2] = {
        { 1, 1 }, { 2, 2 }, { 3, 3 },
        { 3, 5 }, { 5, 3 }, { 5, 5 },
        { 3, 7 }, { 7, 3 }, { 5, 7 }, { 7, 5 }, { 7, 7 },
    };
    static const uint8_t chroma_lens[][2] = {
        { 0, 3 }, { 1, 1 }, { 1, 3 }, { 3, 1 }, { 3, 3 },
    };
    LOCAL_ALIGNED_32(uint8_t, buf0, [LF_BUF_BYTES]);
    LOCAL_ALIGNED_32(uint8_t, buf1, [LF_BUF_BYTES]);
    const ptrdiff_t stride = LF_STRIDE * SIZEOF_PIXEL;
    const ptrdiff_t center = (16 * LF_STRIDE + 16) * SIZEOF_PIXEL;

    for (int vertical = 0; vertical <= 1; vertical++) {
        declare_func(void, uint8_t *pix, ptrdiff_t stride, const int32_t *beta, const int32_t *tc,
                     const uint8_t *no_p, const uint8_t *no_q,
                     const uint8_t *max_len_p, const uint8_t *max_len_q, int hor_ctu_edge);
        if (check_func(h->lf.filter_luma[vertical], "vvc_lf_luma_%c_%d", vertical ? 'v' : 'h', bit_depth)) {
            for (int mode = 0; mode < 4; mode++) {
                for (int li = 0; li < FF_ARRAY_ELEMS(luma_lens); li++) {
                    for (int flags = 0; flags < 4; flags++) {
                        for (int hce = 0; hce <= 1; hce++) {
                            int32_t beta[2] = { 80, 64 };
                            int32_t tc[2]   = { mode == 3 ? 0 : (16 + (li * 7)), 24 + (mode * 11) };
                            uint8_t no_p[2] = { flags & 1, (flags ^ 1) & 1 };
                            uint8_t no_q[2] = { (flags >> 1) & 1, ((flags >> 1) ^ 1) & 1 };
                            uint8_t mp[2]   = { luma_lens[li][0], luma_lens[(li + 3) % FF_ARRAY_ELEMS(luma_lens)][0] };
                            uint8_t mq[2]   = { luma_lens[li][1], luma_lens[(li + 3) % FF_ARRAY_ELEMS(luma_lens)][1] };
                            fill_lf_buf(buf0, buf1, bit_depth, mode);
                            call_ref(buf0 + center, stride, beta, tc, no_p, no_q, mp, mq, hce);
                            call_new(buf1 + center, stride, beta, tc, no_p, no_q, mp, mq, hce);
                            if (memcmp(buf0, buf1, LF_BUF_BYTES))
                                fail();
                        }
                    }
                }
            }
            {
                int32_t beta[2] = { 80, 80 }, tc[2] = { 48, 48 };
                uint8_t no_p[2] = { 0, 0 }, no_q[2] = { 0, 0 };
                uint8_t mp[2] = { 7, 3 }, mq[2] = { 7, 3 };
                fill_lf_buf(buf0, buf1, bit_depth, 0);
                bench_new(buf1 + center, stride, beta, tc, no_p, no_q, mp, mq, 0);
            }
        }
    }

    for (int vertical = 0; vertical <= 1; vertical++) {
        declare_func(void, uint8_t *pix, ptrdiff_t stride, const int32_t *beta, const int32_t *tc,
                     const uint8_t *no_p, const uint8_t *no_q,
                     const uint8_t *max_len_p, const uint8_t *max_len_q, int shift);
        if (check_func(h->lf.filter_chroma[vertical], "vvc_lf_chroma_%c_%d", vertical ? 'v' : 'h', bit_depth)) {
            for (int shift = 0; shift <= 1; shift++) {
                for (int mode = 0; mode < 4; mode++) {
                    for (int li = 0; li < FF_ARRAY_ELEMS(chroma_lens); li++) {
                        for (int flags = 0; flags < 4; flags++) {
                            int32_t beta[4] = { 80, 72, 64, 56 };
                            int32_t tc[4]   = { 24, 32, mode == 3 ? 0 : 16, 40 };
                            uint8_t no_p[4] = { flags & 1, (flags ^ 1) & 1, flags & 1, 0 };
                            uint8_t no_q[4] = { (flags >> 1) & 1, ((flags >> 1) ^ 1) & 1, 0, (flags >> 1) & 1 };
                            uint8_t mp[4], mq[4];
                            for (int k = 0; k < 4; k++) {
                                mp[k] = chroma_lens[(li + k) % FF_ARRAY_ELEMS(chroma_lens)][0];
                                mq[k] = chroma_lens[(li + k) % FF_ARRAY_ELEMS(chroma_lens)][1];
                            }
                            fill_lf_buf(buf0, buf1, bit_depth, mode);
                            call_ref(buf0 + center, stride, beta, tc, no_p, no_q, mp, mq, shift);
                            call_new(buf1 + center, stride, beta, tc, no_p, no_q, mp, mq, shift);
                            if (memcmp(buf0, buf1, LF_BUF_BYTES))
                                fail();
                        }
                    }
                }
            }
            {
                int32_t beta[4] = { 80, 80, 80, 80 }, tc[4] = { 48, 48, 48, 48 };
                uint8_t no_p[4] = { 0, 0, 0, 0 }, no_q[4] = { 0, 0, 0, 0 };
                uint8_t mp[4] = { 3, 1, 3, 1 }, mq[4] = { 3, 3, 3, 3 };
                fill_lf_buf(buf0, buf1, bit_depth, 0);
                bench_new(buf1 + center, stride, beta, tc, no_p, no_q, mp, mq, 1);
            }
        }
    }
}

void checkasm_check_vvc_sao(void)
{
    int bit_depth;

    for (bit_depth = 8; bit_depth <= 12; bit_depth += 2) {
        VVCDSPContext h;

        ff_vvc_dsp_init(&h, bit_depth);
        check_sao_band(&h, bit_depth);
    }
    report("sao_band");

    for (bit_depth = 8; bit_depth <= 12; bit_depth += 2) {
        VVCDSPContext h;

        ff_vvc_dsp_init(&h, bit_depth);
        check_sao_edge(&h, bit_depth);
    }
    report("sao_edge");

    for (bit_depth = 8; bit_depth <= 12; bit_depth += 2) {
        VVCDSPContext h;

        ff_vvc_dsp_init(&h, bit_depth);
        check_lmcs(&h, bit_depth);
    }
    report("lmcs");

    for (bit_depth = 8; bit_depth <= 12; bit_depth += 2) {
        VVCDSPContext h;

        ff_vvc_dsp_init(&h, bit_depth);
        check_lf(&h, bit_depth);
    }
    report("lf");
}
