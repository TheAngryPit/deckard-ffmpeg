/*
 * Copyright (c) 2023-2024 Nuo Mi
 * Copyright (c) 2023-2024 Wu Jianhua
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
#include "libavcodec/vvc/ctu.h"
#include "libavcodec/vvc/data.h"
#include "libavcodec/vvc/dsp.h"

#include "libavutil/common.h"
#include "libavutil/intreadwrite.h"
#include "libavutil/mem_internal.h"

static const uint32_t pixel_mask[] = { 0xffffffff, 0x03ff03ff, 0x0fff0fff, 0x3fff3fff, 0xffffffff };
static const int sizes[] = { 2, 4, 8, 16, 32, 64, 128 };

#define SIZEOF_PIXEL ((bit_depth + 7) / 8)
#define PIXEL_STRIDE (MAX_CTU_SIZE * 2)
#define EXTRA_BEFORE 3
#define EXTRA_AFTER  4
#define SRC_EXTRA    (EXTRA_BEFORE + EXTRA_AFTER) * 2
#define SRC_BUF_SIZE (PIXEL_STRIDE + SRC_EXTRA) * (PIXEL_STRIDE + SRC_EXTRA)
#define DST_BUF_SIZE (MAX_CTU_SIZE * MAX_CTU_SIZE * 2)
#define SRC_OFFSET   ((PIXEL_STRIDE + EXTRA_BEFORE * 2) * EXTRA_BEFORE)

#define randomize_buffers(buf0, buf1, size, mask)           \
    do {                                                    \
        int k;                                              \
        for (k = 0; k < size; k += 4 / sizeof(*buf0)) {     \
            uint32_t r = rnd() & mask;                      \
            AV_WN32A(buf0 + k, r);                          \
            AV_WN32A(buf1 + k, r);                          \
        }                                                   \
    } while (0)

#define randomize_pixels(buf0, buf1, size)                  \
    do {                                                    \
        uint32_t mask = pixel_mask[(bit_depth - 8) >> 1];   \
        randomize_buffers(buf0, buf1, size, mask);          \
    } while (0)

#define randomize_avg_src(buf0, buf1, size)                 \
    do {                                                    \
        uint32_t mask = 0x3fff3fff;                         \
        randomize_buffers(buf0, buf1, size, mask);          \
    } while (0)

#define randomize_prof_src(buf0, buf1, size)                \
    do {                                                    \
        const int shift   = 14 - bit_depth;                 \
        const int mask16  = 0x3fff >> shift << shift;       \
        uint32_t mask = (mask16 << 16) | mask16;            \
        randomize_buffers(buf0, buf1, size, mask);          \
    } while (0)

static av_noinline void check_put_vvc_luma(void)
{
    LOCAL_ALIGNED_32(int16_t, dst0, [DST_BUF_SIZE / 2]);
    LOCAL_ALIGNED_32(int16_t, dst1, [DST_BUF_SIZE / 2]);
    LOCAL_ALIGNED_32(uint8_t, src0, [SRC_BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, src1, [SRC_BUF_SIZE]);
    VVCDSPContext c;

    declare_func(void, int16_t *dst, const uint8_t *src, const ptrdiff_t src_stride,
        const int height, const int8_t *hf, const int8_t *vf, const int width);

    for (int bit_depth = 8; bit_depth <= 12; bit_depth += 2) {
        randomize_pixels(src0, src1, SRC_BUF_SIZE);
        ff_vvc_dsp_init(&c, bit_depth);
        for (int i = 0; i < 2; i++) {
            for (int j = 0; j < 2; j++) {
                for (int h = 4; h <= MAX_CTU_SIZE; h *= 2) {
                    for (int w = 4; w <= MAX_CTU_SIZE; w *= 2) {
                        const int idx       = av_log2(w) - 1;
                        const int mx        = rnd() % 16;
                        const int my        = rnd() % 16;
                        const int8_t *hf    = ff_vvc_inter_luma_filters[rnd() % 3][mx];
                        const int8_t *vf    = ff_vvc_inter_luma_filters[rnd() % 3][my];
                        const char *type;
                        switch ((j << 1) | i) {
                            case 0: type = "put_luma_pixels"; break; // 0 0
                            case 1: type = "put_luma_h"; break; // 0 1
                            case 2: type = "put_luma_v"; break; // 1 0
                            case 3: type = "put_luma_hv"; break; // 1 1
                        }
                        if (check_func(c.inter.put[LUMA][idx][j][i], "%s_%d_%dx%d", type, bit_depth, w, h)) {
                            memset(dst0, 0, DST_BUF_SIZE);
                            memset(dst1, 0, DST_BUF_SIZE);
                            call_ref(dst0, src0 + SRC_OFFSET, PIXEL_STRIDE, h, hf, vf, w);
                            call_new(dst1, src1 + SRC_OFFSET, PIXEL_STRIDE, h, hf, vf, w);
                            if (memcmp(dst0, dst1, DST_BUF_SIZE))
                                fail();
                            if (w == h)
                                bench_new(dst1, src1 + SRC_OFFSET, PIXEL_STRIDE, h, hf, vf, w);
                        }
                    }
                }
            }
        }
    }
    report("put_luma");
}

static av_noinline void check_put_vvc_luma_uni(void)
{
    LOCAL_ALIGNED_32(uint8_t, dst0, [DST_BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, dst1, [DST_BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, src0, [SRC_BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, src1, [SRC_BUF_SIZE]);

    VVCDSPContext c;
    declare_func(void, uint8_t *dst, ptrdiff_t dststride,
        const uint8_t *src, ptrdiff_t srcstride,  int height,
        const int8_t *hf, const int8_t *vf, int width);

    for (int bit_depth = 8; bit_depth <= 12; bit_depth += 2) {
        ff_vvc_dsp_init(&c, bit_depth);
        randomize_pixels(src0, src1, SRC_BUF_SIZE);
        for (int i = 0; i < 2; i++) {
            for (int j = 0; j < 2; j++) {
                for (int h = 4; h <= MAX_CTU_SIZE; h *= 2) {
                    for (int w = 4; w <= MAX_CTU_SIZE; w *= 2) {
                        const int idx       = av_log2(w) - 1;
                        const int mx        = rnd() % VVC_INTER_LUMA_FACTS;
                        const int my        = rnd() % VVC_INTER_LUMA_FACTS;
                        const int8_t *hf    = ff_vvc_inter_luma_filters[rnd() % VVC_INTER_LUMA_FILTER_TYPES][mx];
                        const int8_t *vf    = ff_vvc_inter_luma_filters[rnd() % VVC_INTER_LUMA_FILTER_TYPES][my];
                        const char *type;

                        switch ((j << 1) | i) {
                            case 0: type = "put_uni_pixels"; break; // 0 0
                            case 1: type = "put_uni_h"; break; // 0 1
                            case 2: type = "put_uni_v"; break; // 1 0
                            case 3: type = "put_uni_hv"; break; // 1 1
                        }

                        if (check_func(c.inter.put_uni[LUMA][idx][j][i], "%s_luma_%d_%dx%d", type, bit_depth, w, h)) {
                            memset(dst0, 0, DST_BUF_SIZE);
                            memset(dst1, 0, DST_BUF_SIZE);
                            call_ref(dst0, PIXEL_STRIDE, src0 + SRC_OFFSET, PIXEL_STRIDE, h, hf, vf, w);
                            call_new(dst1, PIXEL_STRIDE, src1 + SRC_OFFSET, PIXEL_STRIDE, h, hf, vf, w);
                            if (memcmp(dst0, dst1, DST_BUF_SIZE))
                                fail();
                            if (w == h)
                                bench_new(dst1, PIXEL_STRIDE, src1 + SRC_OFFSET, PIXEL_STRIDE, h, hf, vf, w);
                        }
                    }
                }
            }
        }
    }
    report("put_uni_luma");
}

static av_noinline void check_put_vvc_chroma(void)
{
    LOCAL_ALIGNED_32(int16_t, dst0, [DST_BUF_SIZE / 2]);
    LOCAL_ALIGNED_32(int16_t, dst1, [DST_BUF_SIZE / 2]);
    LOCAL_ALIGNED_32(uint8_t, src0, [SRC_BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, src1, [SRC_BUF_SIZE]);
    VVCDSPContext c;

    declare_func(void, int16_t *dst, const uint8_t *src, const ptrdiff_t src_stride,
        const int height, const int8_t *hf, const int8_t *vf, const int width);

    for (int bit_depth = 8; bit_depth <= 12; bit_depth += 2) {
        randomize_pixels(src0, src1, SRC_BUF_SIZE);
        ff_vvc_dsp_init(&c, bit_depth);
        for (int i = 0; i < 2; i++) {
            for (int j = 0; j < 2; j++) {
                for (int h = 2; h <= MAX_CTU_SIZE; h *= 2) {
                    for (int w = 2; w <= MAX_CTU_SIZE; w *= 2) {
                        const int idx       = av_log2(w) - 1;
                        const int mx        = rnd() % VVC_INTER_CHROMA_FACTS;
                        const int my        = rnd() % VVC_INTER_CHROMA_FACTS;
                        const int8_t *hf    = ff_vvc_inter_chroma_filters[rnd() % VVC_INTER_CHROMA_FILTER_TYPES][mx];
                        const int8_t *vf    = ff_vvc_inter_chroma_filters[rnd() % VVC_INTER_CHROMA_FILTER_TYPES][my];
                        const char *type;
                        switch ((j << 1) | i) {
                            case 0: type = "put_chroma_pixels"; break; // 0 0
                            case 1: type = "put_chroma_h"; break; // 0 1
                            case 2: type = "put_chroma_v"; break; // 1 0
                            case 3: type = "put_chroma_hv"; break; // 1 1
                        }
                        if (check_func(c.inter.put[CHROMA][idx][j][i], "%s_%d_%dx%d", type, bit_depth, w, h)) {
                            memset(dst0, 0, DST_BUF_SIZE);
                            memset(dst1, 0, DST_BUF_SIZE);
                            call_ref(dst0, src0 + SRC_OFFSET, PIXEL_STRIDE, h, hf, vf, w);
                            call_new(dst1, src1 + SRC_OFFSET, PIXEL_STRIDE, h, hf, vf, w);
                            if (memcmp(dst0, dst1, DST_BUF_SIZE))
                                fail();
                            if (w == h)
                                bench_new(dst1, src1 + SRC_OFFSET, PIXEL_STRIDE, h, hf, vf, w);
                        }
                    }
                }
            }
        }
    }
    report("put_chroma");
}

static av_noinline void check_put_vvc_chroma_uni(void)
{
    LOCAL_ALIGNED_32(uint8_t, dst0, [DST_BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, dst1, [DST_BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, src0, [SRC_BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, src1, [SRC_BUF_SIZE]);

    VVCDSPContext c;
    declare_func(void, uint8_t *dst, ptrdiff_t dststride,
        const uint8_t *src, ptrdiff_t srcstride, int height,
        const int8_t *hf, const int8_t *vf, int width);

    for (int bit_depth = 8; bit_depth <= 12; bit_depth += 2) {
        ff_vvc_dsp_init(&c, bit_depth);
        randomize_pixels(src0, src1, SRC_BUF_SIZE);
        for (int i = 0; i < 2; i++) {
            for (int j = 0; j < 2; j++) {
                for (int h = 4; h <= MAX_CTU_SIZE; h *= 2) {
                    for (int w = 4; w <= MAX_CTU_SIZE; w *= 2) {
                        const int idx       = av_log2(w) - 1;
                        const int mx        = rnd() % VVC_INTER_CHROMA_FACTS;
                        const int my        = rnd() % VVC_INTER_CHROMA_FACTS;
                        const int8_t *hf    = ff_vvc_inter_chroma_filters[rnd() % VVC_INTER_CHROMA_FILTER_TYPES][mx];
                        const int8_t *vf    = ff_vvc_inter_chroma_filters[rnd() % VVC_INTER_CHROMA_FILTER_TYPES][my];
                        const char *type;

                        switch ((j << 1) | i) {
                            case 0: type = "put_uni_pixels"; break; // 0 0
                            case 1: type = "put_uni_h"; break; // 0 1
                            case 2: type = "put_uni_v"; break; // 1 0
                            case 3: type = "put_uni_hv"; break; // 1 1
                        }

                        if (check_func(c.inter.put_uni[CHROMA][idx][j][i], "%s_chroma_%d_%dx%d", type, bit_depth, w, h)) {
                            memset(dst0, 0, DST_BUF_SIZE);
                            memset(dst1, 0, DST_BUF_SIZE);
                            call_ref(dst0, PIXEL_STRIDE, src0 + SRC_OFFSET, PIXEL_STRIDE, h, hf, vf, w);
                            call_new(dst1, PIXEL_STRIDE, src1 + SRC_OFFSET, PIXEL_STRIDE, h, hf, vf, w);
                            if (memcmp(dst0, dst1, DST_BUF_SIZE))
                                fail();
                            if (w == h)
                                bench_new(dst1, PIXEL_STRIDE, src1 + SRC_OFFSET, PIXEL_STRIDE, h, hf, vf, w);
                        }
                    }
                }
            }
        }
    }
    report("put_uni_chroma");
}

#define AVG_SRC_BUF_SIZE (MAX_CTU_SIZE * MAX_CTU_SIZE)
#define AVG_DST_BUF_SIZE (MAX_PB_SIZE * MAX_PB_SIZE * 2)

static av_noinline void check_avg(void)
{
    LOCAL_ALIGNED_32(int16_t, src00, [AVG_SRC_BUF_SIZE]);
    LOCAL_ALIGNED_32(int16_t, src01, [AVG_SRC_BUF_SIZE]);
    LOCAL_ALIGNED_32(int16_t, src10, [AVG_SRC_BUF_SIZE]);
    LOCAL_ALIGNED_32(int16_t, src11, [AVG_SRC_BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, dst0, [AVG_DST_BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, dst1, [AVG_DST_BUF_SIZE]);
    VVCDSPContext c;

    for (int bit_depth = 8; bit_depth <= 12; bit_depth += 2) {
        randomize_avg_src((uint8_t*)src00, (uint8_t*)src10, AVG_SRC_BUF_SIZE * sizeof(int16_t));
        randomize_avg_src((uint8_t*)src01, (uint8_t*)src11, AVG_SRC_BUF_SIZE * sizeof(int16_t));
        ff_vvc_dsp_init(&c, bit_depth);
        for (int h = 2; h <= MAX_CTU_SIZE; h *= 2) {
            for (int w = 2; w <= MAX_CTU_SIZE; w *= 2) {
                {
                   declare_func(void, uint8_t *dst, ptrdiff_t dst_stride,
                        const int16_t *src0, const int16_t *src1, int width, int height);
                    if (check_func(c.inter.avg, "avg_%d_%dx%d", bit_depth, w, h)) {
                        memset(dst0, 0, AVG_DST_BUF_SIZE);
                        memset(dst1, 0, AVG_DST_BUF_SIZE);
                        call_ref(dst0, MAX_CTU_SIZE * SIZEOF_PIXEL, src00, src01, w, h);
                        call_new(dst1, MAX_CTU_SIZE * SIZEOF_PIXEL, src10, src11, w, h);
                        if (memcmp(dst0, dst1, DST_BUF_SIZE))
                            fail();
                        if (w == h)
                            bench_new(dst0, MAX_CTU_SIZE * SIZEOF_PIXEL, src00, src01, w, h);
                    }
                }
                {
                    declare_func(void, uint8_t *dst, ptrdiff_t dst_stride,
                        const int16_t *src0, const int16_t *src1, int width, int height,
                        int denom, int w0, int w1, int o);
                    {
                        const int denom = rnd() % 8;
                        const int w0    = rnd() % 256 - 128;
                        const int w1    = rnd() % 256 - 128;
                        const int o0    = rnd() % 256 - 128;
                        const int o1    = rnd() % 256 - 128;
                        if (check_func(c.inter.w_avg, "w_avg_%d_%dx%d", bit_depth, w, h)) {
                            memset(dst0, 0, AVG_DST_BUF_SIZE);
                            memset(dst1, 0, AVG_DST_BUF_SIZE);

                            call_ref(dst0, MAX_CTU_SIZE * SIZEOF_PIXEL, src00, src01, w, h, denom, w0, w1, o0 + o1);
                            call_new(dst1, MAX_CTU_SIZE * SIZEOF_PIXEL, src10, src11, w, h, denom, w0, w1, o0 + o1);
                            if (memcmp(dst0, dst1, DST_BUF_SIZE))
                                fail();
                            if (w == h)
                                bench_new(dst0, MAX_CTU_SIZE * SIZEOF_PIXEL, src00, src01, w, h, denom, w0, w1, o0 + o1);
                        }
                    }
                }
            }
        }
    }
    report("avg");
}

#define SR_RANGE 2
static av_noinline void check_dmvr(void)
{
    LOCAL_ALIGNED_32(uint16_t, dst0, [DST_BUF_SIZE]);
    LOCAL_ALIGNED_32(uint16_t, dst1, [DST_BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t,  src0, [SRC_BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t,  src1, [SRC_BUF_SIZE]);
    const int dst_stride = MAX_PB_SIZE * sizeof(int16_t);

    VVCDSPContext c;
    declare_func(void, int16_t *dst, const uint8_t *src, ptrdiff_t src_stride, int height,
        intptr_t mx, intptr_t my, int width);

    for (int bit_depth = 8; bit_depth <= 12; bit_depth += 2) {
        ff_vvc_dsp_init(&c, bit_depth);
        randomize_pixels(src0, src1, SRC_BUF_SIZE);
        for (int i = 0; i < 2; i++) {
            for (int j = 0; j < 2; j++) {
                for (int h = 8; h <= 16; h *= 2) {
                    for (int w = 8; w <= 16; w *= 2) {
                        const int pred_w = w + 2 * SR_RANGE;
                        const int pred_h = h + 2 * SR_RANGE;
                        const int mx     = rnd() % VVC_INTER_LUMA_DMVR_FACTS;
                        const int my     = rnd() % VVC_INTER_LUMA_DMVR_FACTS;
                        const char *type;

                        if (w * h < 128)
                            continue;

                        switch ((j << 1) | i) {
                            case 0: type = "dmvr";    break; // 0 0
                            case 1: type = "dmvr_h";  break; // 0 1
                            case 2: type = "dmvr_v";  break; // 1 0
                            case 3: type = "dmvr_hv"; break; // 1 1
                        }

                        if (check_func(c.inter.dmvr[j][i], "%s_%d_%dx%d", type, bit_depth, pred_w, pred_h)) {
                            memset(dst0, 0, DST_BUF_SIZE);
                            memset(dst1, 0, DST_BUF_SIZE);
                            call_ref(dst0, src0 + SRC_OFFSET, PIXEL_STRIDE, pred_h, mx, my, pred_w);
                            call_new(dst1, src1 + SRC_OFFSET, PIXEL_STRIDE, pred_h, mx, my, pred_w);
                            for (int k = 0; k < pred_h; k++) {
                                if (memcmp(dst0 + k * dst_stride, dst1 + k * dst_stride, pred_w * sizeof(int16_t))) {
                                    fail();
                                    break;
                                }
                            }

                            bench_new(dst1, src1 + SRC_OFFSET, PIXEL_STRIDE, pred_h, mx, my, pred_w);
                        }
                    }
                }
            }
        }
    }
    report("dmvr");
}

#define BDOF_BLOCK_SIZE 16
#define BDOF_SRC_SIZE   (MAX_PB_SIZE* (BDOF_BLOCK_SIZE + 2))
#define BDOF_SRC_OFFSET (MAX_PB_SIZE + 1)
#define BDOF_DST_SIZE   (BDOF_BLOCK_SIZE * BDOF_BLOCK_SIZE * 2)
static av_noinline void check_bdof(void)
{
    LOCAL_ALIGNED_32(uint8_t, dst0, [BDOF_DST_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, dst1, [BDOF_DST_SIZE]);
    LOCAL_ALIGNED_32(uint16_t, src00, [BDOF_SRC_SIZE]);
    LOCAL_ALIGNED_32(uint16_t, src01, [BDOF_SRC_SIZE]);
    LOCAL_ALIGNED_32(uint16_t, src10, [BDOF_SRC_SIZE]);
    LOCAL_ALIGNED_32(uint16_t, src11, [BDOF_SRC_SIZE]);

    VVCDSPContext c;
    declare_func(void, uint8_t *dst, ptrdiff_t dst_stride, const int16_t *src0, const int16_t *src1, int block_w, int block_h);

    for (int bit_depth = 8; bit_depth <= 12; bit_depth += 2) {
        const int dst_stride = BDOF_BLOCK_SIZE * SIZEOF_PIXEL;

        ff_vvc_dsp_init(&c, bit_depth);
        randomize_prof_src(src00, src10, BDOF_SRC_SIZE);
        randomize_prof_src(src01, src11, BDOF_SRC_SIZE);
        for (int h = 8; h <= 16; h *= 2) {
            for (int w = 8; w <= 16; w *= 2) {
                if (w * h < 128)
                    continue;
                if (check_func(c.inter.apply_bdof, "apply_bdof_%d_%dx%d", bit_depth, w, h)) {
                    memset(dst0, 0, BDOF_DST_SIZE);
                    memset(dst1, 0, BDOF_DST_SIZE);
                    call_ref(dst0, dst_stride, src00 + BDOF_SRC_OFFSET, src01 + BDOF_SRC_OFFSET, w, h);
                    call_new(dst1, dst_stride, src10 + BDOF_SRC_OFFSET, src11 + BDOF_SRC_OFFSET, w, h);
                    if (memcmp(dst0, dst1, BDOF_DST_SIZE))
                        fail();
                    bench_new(dst0, dst_stride, src00 + BDOF_SRC_OFFSET, src01 + BDOF_SRC_OFFSET, w, h);
                }
            }
        }
    }
    report("apply_bdof");
}

static av_noinline void check_vvc_sad(void)
{
    const int bit_depth = 10;
    VVCDSPContext c;
    LOCAL_ALIGNED_32(uint16_t, src0, [MAX_CTU_SIZE * MAX_CTU_SIZE * 4]);
    LOCAL_ALIGNED_32(uint16_t, src1, [MAX_CTU_SIZE * MAX_CTU_SIZE * 4]);
    declare_func(int, const int16_t *src0, const int16_t *src1, int dx, int dy, int block_w, int block_h);

    ff_vvc_dsp_init(&c, bit_depth);
    randomize_pixels(src0, src1, MAX_CTU_SIZE * MAX_CTU_SIZE * 4);
    for (int h = 8; h <= 16; h *= 2) {
        for (int w = 8; w <= 16; w *= 2) {
            for(int offy = 0; offy <= 4; offy++) {
                for(int offx = 0; offx <= 4; offx++) {
                    if (w * h < 128)
                        continue;

                    if (check_func(c.inter.sad, "sad_%dx%d", w, h)) {
                        int result0;
                        int result1;

                        result0 =  call_ref(src0 + PIXEL_STRIDE * 2 + 2, src1 + PIXEL_STRIDE * 2 + 2, offx, offy, w, h);
                        result1 =  call_new(src0 + PIXEL_STRIDE * 2 + 2, src1 + PIXEL_STRIDE * 2 + 2, offx, offy, w, h);

                        if (result1 != result0)
                            fail();
                        if(offx == 0 && offy == 0)
                            bench_new(src0 + PIXEL_STRIDE * 2 + 2, src1 + PIXEL_STRIDE * 2 + 2, offx, offy, w, h);
                    }
                }
            }
        }
    }

    report("sad");
}

static av_noinline void check_put_gpm(void)
{
    static const int widths[]  = { 2, 4, 8, 16, 32, 64 };
    static const int heights[] = { 4, 8, 16 };
    LOCAL_ALIGNED_32(uint8_t, dst0, [MAX_PB_SIZE * 64 * 2]);
    LOCAL_ALIGNED_32(uint8_t, dst1, [MAX_PB_SIZE * 64 * 2]);
    LOCAL_ALIGNED_32(int16_t, src0, [MAX_PB_SIZE * 64]);
    LOCAL_ALIGNED_32(int16_t, src1, [MAX_PB_SIZE * 64]);
    LOCAL_ALIGNED_32(uint8_t, weights, [128 * 64]);
    const size_t dst_bytes = MAX_PB_SIZE * 64 * 2;
    VVCDSPContext c;

    declare_func(void, uint8_t *dst, ptrdiff_t dst_stride, int width, int height,
                 const int16_t *src0, const int16_t *src1,
                 const uint8_t *weights, int step_x, int step_y);

    for (int i = 0; i < MAX_PB_SIZE * 64; i++) {
        src0[i] = (int16_t)((rnd() % 32768) - 16384);
        src1[i] = (int16_t)((rnd() % 32768) - 16384);
    }
    for (int i = 0; i < 128 * 64; i++)
        weights[i] = rnd() % 9;

    for (int bit_depth = 8; bit_depth <= 12; bit_depth += 2) {
        static const int step_xs[] = { 1, 2, -1, -2 };
        const ptrdiff_t dst_stride = MAX_PB_SIZE * SIZEOF_PIXEL;
        ff_vvc_dsp_init(&c, bit_depth);
        for (int si = 0; si < FF_ARRAY_ELEMS(step_xs); si++) {
            const int step_x = step_xs[si];
            const int abs_sx = FFABS(step_x);
            const int step_y = (si & 1) ? -(64 * abs_sx) : (64 * abs_sx);
            for (int hi = 0; hi < FF_ARRAY_ELEMS(heights); hi++) {
                const int h = heights[hi];
                for (int wi = 0; wi < FF_ARRAY_ELEMS(widths); wi++) {
                    const int w = widths[wi];
                    const uint8_t *wgt = weights
                        + (step_y < 0 ? (h - 1) * (-step_y) : 0)
                        + (step_x < 0 ? (w - 1) * abs_sx : 0);
                    if (check_func(c.inter.put_gpm, "put_gpm_%dx%d_sx%d_%d", w, h, step_x, bit_depth)) {
                        memset(dst0, 0xaa, dst_bytes);
                        memset(dst1, 0xaa, dst_bytes);
                        call_ref(dst0, dst_stride, w, h, src0, src1, wgt, step_x, step_y);
                        call_new(dst1, dst_stride, w, h, src0, src1, wgt, step_x, step_y);
                        if (memcmp(dst0, dst1, dst_bytes))
                            fail();
                        if (w == 32 && h == 16 && step_x > 0)
                            bench_new(dst1, dst_stride, w, h, src0, src1, wgt, step_x, step_y);
                    }
                }
            }
        }
    }
    report("put_gpm");
}

static av_noinline void check_prof(void)
{
    LOCAL_ALIGNED_32(int16_t, src_buf, [MAX_PB_SIZE * 8]);
    LOCAL_ALIGNED_32(int16_t, dst0_16, [MAX_PB_SIZE * 6]);
    LOCAL_ALIGNED_32(int16_t, dst1_16, [MAX_PB_SIZE * 6]);
    LOCAL_ALIGNED_32(uint8_t, dst0, [MAX_PB_SIZE * 6 * 2]);
    LOCAL_ALIGNED_32(uint8_t, dst1, [MAX_PB_SIZE * 6 * 2]);
    LOCAL_ALIGNED_32(int16_t, dmx, [16]);
    LOCAL_ALIGNED_32(int16_t, dmy, [16]);
    const size_t dst16_bytes = MAX_PB_SIZE * 6 * sizeof(int16_t);
    const size_t dst8_bytes  = MAX_PB_SIZE * 6 * 2;
    const int16_t *src = src_buf + MAX_PB_SIZE + 8;
    VVCDSPContext c;

    for (int i = 0; i < MAX_PB_SIZE * 8; i++)
        src_buf[i] = (int16_t)((rnd() % 32768) - 16384);
    for (int i = 0; i < 16; i++) {
        dmx[i] = (i & 3) == 3 ? (int16_t)((rnd() % 1024) - 512) : (int16_t)((rnd() % 64) - 32);
        dmy[i] = (i & 3) == 3 ? (int16_t)((rnd() % 1024) - 512) : (int16_t)((rnd() % 64) - 32);
    }

    for (int bit_depth = 8; bit_depth <= 12; bit_depth += 2) {
        const ptrdiff_t dst_stride = MAX_PB_SIZE * SIZEOF_PIXEL;
        ff_vvc_dsp_init(&c, bit_depth);
        {
            declare_func(void, int16_t *dst, const int16_t *src, const int16_t *diff_mv_x, const int16_t *diff_mv_y);
            if (check_func(c.inter.apply_prof, "apply_prof_%d", bit_depth)) {
                memset(dst0_16, 0xaa, dst16_bytes);
                memset(dst1_16, 0xaa, dst16_bytes);
                call_ref(dst0_16, src, dmx, dmy);
                call_new(dst1_16, src, dmx, dmy);
                if (memcmp(dst0_16, dst1_16, dst16_bytes))
                    fail();
                bench_new(dst1_16, src, dmx, dmy);
            }
        }
        {
            declare_func(void, uint8_t *dst, ptrdiff_t dst_stride, const int16_t *src,
                         const int16_t *diff_mv_x, const int16_t *diff_mv_y);
            if (check_func(c.inter.apply_prof_uni, "apply_prof_uni_%d", bit_depth)) {
                memset(dst0, 0xaa, dst8_bytes);
                memset(dst1, 0xaa, dst8_bytes);
                call_ref(dst0, dst_stride, src, dmx, dmy);
                call_new(dst1, dst_stride, src, dmx, dmy);
                if (memcmp(dst0, dst1, dst8_bytes))
                    fail();
                bench_new(dst1, dst_stride, src, dmx, dmy);
            }
        }
        {
            static const int denoms[] = { 0, 3, 7 };
            static const int wxs[]    = { -64, 0, 1, 64, 127 };
            static const int oxs[]    = { -128, 0, 127 };
            declare_func(void, uint8_t *dst, ptrdiff_t dst_stride, const int16_t *src,
                         const int16_t *diff_mv_x, const int16_t *diff_mv_y,
                         int denom, int wx, int ox);
            if (check_func(c.inter.apply_prof_uni_w, "apply_prof_uni_w_%d", bit_depth)) {
                for (int di = 0; di < FF_ARRAY_ELEMS(denoms); di++) {
                    for (int wi = 0; wi < FF_ARRAY_ELEMS(wxs); wi++) {
                        for (int oi = 0; oi < FF_ARRAY_ELEMS(oxs); oi++) {
                            memset(dst0, 0xaa, dst8_bytes);
                            memset(dst1, 0xaa, dst8_bytes);
                            call_ref(dst0, dst_stride, src, dmx, dmy, denoms[di], wxs[wi], oxs[oi]);
                            call_new(dst1, dst_stride, src, dmx, dmy, denoms[di], wxs[wi], oxs[oi]);
                            if (memcmp(dst0, dst1, dst8_bytes))
                                fail();
                        }
                    }
                }
                bench_new(dst1, dst_stride, src, dmx, dmy, 3, 64, 16);
            }
        }
    }
    report("apply_prof");
}

void checkasm_check_vvc_mc(void)
{
    check_dmvr();
    check_bdof();
    check_vvc_sad();
    check_put_vvc_luma();
    check_put_vvc_luma_uni();
    check_put_vvc_chroma();
    check_put_vvc_chroma_uni();
    check_avg();
    check_put_gpm();
    check_prof();
}
