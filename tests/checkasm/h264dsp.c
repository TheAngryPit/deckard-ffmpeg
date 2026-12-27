/*
 * Copyright (c) 2016 Martin Storsjo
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
#include "libavcodec/h264dsp.h"
#include "libavcodec/h264data.h"
#include "libavcodec/h264idct.h"
#include "libavcodec/h264_parse.h"
#include "libavutil/common.h"
#include "libavutil/intreadwrite.h"
#include "libavutil/mem_internal.h"

static const uint32_t pixel_mask[5] = { 0xffffffff, 0x01ff01ff, 0x03ff03ff, 0x0fff0fff, 0x3fff3fff };
static const uint32_t pixel_mask_lf[3] = { 0xff0fff0f, 0x01ff000f, 0x03ff000f };

#define SIZEOF_PIXEL ((bit_depth + 7) / 8)
#define SIZEOF_COEF  (2 * ((bit_depth + 7) / 8))
#define PIXEL_STRIDE 16

#define randomize_buffers(idx)                                               \
    do {                                                                     \
        int x, y;                                                            \
        uint32_t mask = pixel_mask[(idx)];                                   \
        for (y = 0; y < sz; y++) {                                           \
            for (x = 0; x < PIXEL_STRIDE; x += 4) {                          \
                AV_WN32A(src + y * PIXEL_STRIDE + x, rnd() & mask);          \
                AV_WN32A(dst + y * PIXEL_STRIDE + x, rnd() & mask);          \
            }                                                                \
            for (x = 0; x < sz; x++) {                                       \
                if (bit_depth == 8) {                                        \
                    coef[y * sz + x] = src[y * PIXEL_STRIDE + x] -           \
                                       dst[y * PIXEL_STRIDE + x];            \
                } else {                                                     \
                    ((int32_t *)coef)[y * sz + x] =                          \
                        ((uint16_t *)src)[y * (PIXEL_STRIDE/2) + x] -        \
                        ((uint16_t *)dst)[y * (PIXEL_STRIDE/2) + x];         \
                }                                                            \
            }                                                                \
        }                                                                    \
    } while (0)

#define dct4x4_impl(size, dctcoef)                                           \
static void dct4x4_##size(dctcoef *coef)                                     \
{                                                                            \
    int i, y, x;                                                             \
    dctcoef tmp[16];                                                         \
    for (i = 0; i < 4; i++) {                                                \
        const int z0 = coef[i*4 + 0] + coef[i*4 + 3];                        \
        const int z1 = coef[i*4 + 1] + coef[i*4 + 2];                        \
        const int z2 = coef[i*4 + 0] - coef[i*4 + 3];                        \
        const int z3 = coef[i*4 + 1] - coef[i*4 + 2];                        \
        tmp[i + 4*0] =   z0 +   z1;                                          \
        tmp[i + 4*1] = 2*z2 +   z3;                                          \
        tmp[i + 4*2] =   z0 -   z1;                                          \
        tmp[i + 4*3] =   z2 - 2*z3;                                          \
    }                                                                        \
    for (i = 0; i < 4; i++) {                                                \
        const int z0 = tmp[i*4 + 0] + tmp[i*4 + 3];                          \
        const int z1 = tmp[i*4 + 1] + tmp[i*4 + 2];                          \
        const int z2 = tmp[i*4 + 0] - tmp[i*4 + 3];                          \
        const int z3 = tmp[i*4 + 1] - tmp[i*4 + 2];                          \
        coef[i*4 + 0] =   z0 +   z1;                                         \
        coef[i*4 + 1] = 2*z2 +   z3;                                         \
        coef[i*4 + 2] =   z0 -   z1;                                         \
        coef[i*4 + 3] =   z2 - 2*z3;                                         \
    }                                                                        \
    for (y = 0; y < 4; y++) {                                                \
        for (x = 0; x < 4; x++) {                                            \
            const int64_t scale[] = { 13107 * 10, 8066 * 13, 5243 * 16 };    \
            const int idx = (y & 1) + (x & 1);                               \
            coef[y*4 + x] = (coef[y*4 + x] * scale[idx] + (1 << 14)) >> 15;  \
        }                                                                    \
    }                                                                        \
}

#define DCT8_1D(src, srcstride, dst, dststride) do {                         \
    const int a0 = (src)[srcstride * 0] + (src)[srcstride * 7];              \
    const int a1 = (src)[srcstride * 0] - (src)[srcstride * 7];              \
    const int a2 = (src)[srcstride * 1] + (src)[srcstride * 6];              \
    const int a3 = (src)[srcstride * 1] - (src)[srcstride * 6];              \
    const int a4 = (src)[srcstride * 2] + (src)[srcstride * 5];              \
    const int a5 = (src)[srcstride * 2] - (src)[srcstride * 5];              \
    const int a6 = (src)[srcstride * 3] + (src)[srcstride * 4];              \
    const int a7 = (src)[srcstride * 3] - (src)[srcstride * 4];              \
    const int b0 = a0 + a6;                                                  \
    const int b1 = a2 + a4;                                                  \
    const int b2 = a0 - a6;                                                  \
    const int b3 = a2 - a4;                                                  \
    const int b4 = a3 + a5 + (a1 + (a1 >> 1));                               \
    const int b5 = a1 - a7 - (a5 + (a5 >> 1));                               \
    const int b6 = a1 + a7 - (a3 + (a3 >> 1));                               \
    const int b7 = a3 - a5 + (a7 + (a7 >> 1));                               \
    (dst)[dststride * 0] =  b0 +  b1;                                        \
    (dst)[dststride * 1] =  b4 + (b7 >> 2);                                  \
    (dst)[dststride * 2] =  b2 + (b3 >> 1);                                  \
    (dst)[dststride * 3] =  b5 + (b6 >> 2);                                  \
    (dst)[dststride * 4] =  b0  - b1;                                        \
    (dst)[dststride * 5] =  b6 - (b5 >> 2);                                  \
    (dst)[dststride * 6] = (b2 >> 1) - b3;                                   \
    (dst)[dststride * 7] = (b4 >> 2) - b7;                                   \
} while (0)

#define dct8x8_impl(size, dctcoef)                                           \
static void dct8x8_##size(dctcoef *coef)                                     \
{                                                                            \
    int i, x, y;                                                             \
    dctcoef tmp[64];                                                         \
    for (i = 0; i < 8; i++)                                                  \
        DCT8_1D(coef + i, 8, tmp + i, 8);                                    \
                                                                             \
    for (i = 0; i < 8; i++)                                                  \
        DCT8_1D(tmp + 8*i, 1, coef + i, 8);                                  \
                                                                             \
    for (y = 0; y < 8; y++) {                                                \
        for (x = 0; x < 8; x++) {                                            \
            static const int scale[] = {                                     \
                13107 * 20, 11428 * 18, 20972 * 32,                          \
                12222 * 19, 16777 * 25, 15481 * 24,                          \
            };                                                               \
            static const int idxmap[] = {                                    \
                0, 3, 4, 3,                                                  \
                3, 1, 5, 1,                                                  \
                4, 5, 2, 5,                                                  \
                3, 1, 5, 1,                                                  \
            };                                                               \
            const int idx = idxmap[(y & 3) * 4 + (x & 3)];                   \
            coef[y*8 + x] = ((int64_t)coef[y*8 + x] *                        \
                             scale[idx] + (1 << 17)) >> 18;                  \
        }                                                                    \
    }                                                                        \
}

dct4x4_impl(16, int16_t)
dct4x4_impl(32, int32_t)

dct8x8_impl(16, int16_t)
dct8x8_impl(32, int32_t)

static void dct4x4(int16_t *coef, int bit_depth)
{
    if (bit_depth == 8)
        dct4x4_16(coef);
    else
        dct4x4_32((int32_t *) coef);
}

static void dct8x8(int16_t *coef, int bit_depth)
{
    if (bit_depth == 8) {
        dct8x8_16(coef);
    } else {
        dct8x8_32((int32_t *) coef);
    }
}


static void check_idct(void)
{
    static const int depths[5] = { 8, 9, 10, 12, 14 };
    LOCAL_ALIGNED_16(uint8_t, src,  [8 * 8 * 2]);
    LOCAL_ALIGNED_16(uint8_t, dst,  [8 * 8 * 2]);
    LOCAL_ALIGNED_16(uint8_t, dst0, [8 * 8 * 2]);
    LOCAL_ALIGNED_16(uint8_t, dst1_base, [8 * 8 * 2 + 32]);
    LOCAL_ALIGNED_16(int16_t, coef, [8 * 8 * 2]);
    LOCAL_ALIGNED_16(int16_t, subcoef0, [8 * 8 * 2]);
    LOCAL_ALIGNED_16(int16_t, subcoef1, [8 * 8 * 2]);
    H264DSPContext h;
    int bit_depth, sz, align, dc, i;
    declare_func_emms(AV_CPU_FLAG_MMX, void, uint8_t *dst, int16_t *block, ptrdiff_t stride);

    for (i = 0; i < FF_ARRAY_ELEMS(depths); i++) {
        bit_depth = depths[i];
        ff_h264dsp_init(&h, bit_depth, 1);

        for (dc = 0; dc <= 2; dc++) {
            for (sz = 4; sz <= 8; sz += 4) {
                void (*idct)(uint8_t *, int16_t *, ptrdiff_t) = NULL;
                const char fmts[3][28] = {
                    "idct%d_add_%dbpp", "idct%d_dc_add_%dbpp",
                    "add_pixels%d_%dbpp",
                };

                randomize_buffers(i);

                if (sz == 4)
                    dct4x4(coef, bit_depth);
                else
                    dct8x8(coef, bit_depth);

                switch ((sz << 2) | dc) {
                case (4 << 2) | 0: idct = h.idct_add; break;
                case (4 << 2) | 1: idct = h.idct_dc_add; break;
                case (4 << 2) | 2: idct = h.add_pixels4_clear; break;
                case (8 << 2) | 0: idct = h.idct8_add; break;
                case (8 << 2) | 1: idct = h.idct8_dc_add; break;
                case (8 << 2) | 2: idct = h.add_pixels8_clear; break;
                }

                if (check_func(idct, fmts[dc], sz, bit_depth)) {
                    for (align = 0; align < 16; align += sz * SIZEOF_PIXEL) {
                        uint8_t *dst1 = dst1_base + align;
                        if (dc) {
                            memset(subcoef0, 0, sz * sz * SIZEOF_COEF);
                            memcpy(subcoef0, coef, SIZEOF_COEF);
                        } else {
                            memcpy(subcoef0, coef, sz * sz * SIZEOF_COEF);
                        }
                        memcpy(dst0, dst, sz * PIXEL_STRIDE);
                        memcpy(dst1, dst, sz * PIXEL_STRIDE);
                        memcpy(subcoef1, subcoef0, sz * sz * SIZEOF_COEF);
                        call_ref(dst0, subcoef0, PIXEL_STRIDE);
                        call_new(dst1, subcoef1, PIXEL_STRIDE);
                        if (memcmp(dst0, dst1, sz * PIXEL_STRIDE) ||
                            memcmp(subcoef0, subcoef1, sz * sz * SIZEOF_COEF))
                            fail();
                        bench_new(dst1, subcoef1, sz * SIZEOF_PIXEL);
                    }
                }
            }
        }
    }
}

static void check_idct_multiple(void)
{
    LOCAL_ALIGNED_16(uint8_t, dst_full,  [16 * 16 * 2]);
    LOCAL_ALIGNED_16(int16_t, coef_full, [16 * 16 * 2]);
    LOCAL_ALIGNED_16(uint8_t, dst0,  [16 * 16 * 2]);
    LOCAL_ALIGNED_16(uint8_t, dst1,  [16 * 16 * 2]);
    LOCAL_ALIGNED_16(int16_t, coef0, [16 * 16 * 2]);
    LOCAL_ALIGNED_16(int16_t, coef1, [16 * 16 * 2]);
    LOCAL_ALIGNED_16(uint8_t, nnzc,  [15 * 8]);
    H264DSPContext h;
    int bit_depth, i, y, func;
    declare_func_emms(AV_CPU_FLAG_MMX, void, uint8_t *dst, const int *block_offset, int16_t *block, ptrdiff_t stride, const uint8_t nnzc[15*8]);

    for (bit_depth = 8; bit_depth <= 10; bit_depth++) {
        ff_h264dsp_init(&h, bit_depth, 1);
        for (func = 0; func < 3; func++) {
            void (*idct)(uint8_t *, const int *, int16_t *, ptrdiff_t, const uint8_t[]) = NULL;
            const char *name;
            int sz = 4, intra = 0;
            int block_offset[16] = { 0 };
            switch (func) {
            case 0:
                idct = h.idct_add16;
                name = "idct_add16";
                break;
            case 1:
                idct = h.idct_add16intra;
                name = "idct_add16intra";
                intra = 1;
                break;
            case 2:
                idct = h.idct8_add4;
                name = "idct8_add4";
                sz = 8;
                break;
            }
            memset(nnzc, 0, 15 * 8);
            memset(coef_full, 0, 16 * 16 * SIZEOF_COEF);
            for (i = 0; i < 16 * 16; i += sz * sz) {
                uint8_t src[8 * 8 * 2];
                uint8_t dst[8 * 8 * 2];
                int16_t coef[8 * 8 * 2];
                int index = i / sz;
                int block_y = (index / 16) * sz;
                int block_x = index % 16;
                int offset = (block_y * 16 + block_x) * SIZEOF_PIXEL;
                int nnz = rnd() % 3;

                randomize_buffers(bit_depth - 8);
                if (sz == 4)
                    dct4x4(coef, bit_depth);
                else
                    dct8x8(coef, bit_depth);

                for (y = 0; y < sz; y++)
                    memcpy(&dst_full[offset + y * 16 * SIZEOF_PIXEL],
                           &dst[PIXEL_STRIDE * y], sz * SIZEOF_PIXEL);

                if (nnz > 1)
                    nnz = sz * sz;
                memcpy(&coef_full[i * SIZEOF_COEF/sizeof(coef[0])],
                       coef, nnz * SIZEOF_COEF);

                if (intra && nnz == 1)
                    nnz = 0;

                nnzc[scan8[i / 16]] = nnz;
                block_offset[i / 16] = offset;
            }

            if (check_func(idct, "%s_%dbpp", name, bit_depth)) {
                memcpy(coef0, coef_full, 16 * 16 * SIZEOF_COEF);
                memcpy(coef1, coef_full, 16 * 16 * SIZEOF_COEF);
                memcpy(dst0, dst_full, 16 * 16 * SIZEOF_PIXEL);
                memcpy(dst1, dst_full, 16 * 16 * SIZEOF_PIXEL);
                call_ref(dst0, block_offset, coef0, 16 * SIZEOF_PIXEL, nnzc);
                call_new(dst1, block_offset, coef1, 16 * SIZEOF_PIXEL, nnzc);
                if (memcmp(dst0, dst1, 16 * 16 * SIZEOF_PIXEL) ||
                    memcmp(coef0, coef1, 16 * 16 * SIZEOF_COEF))
                    fail();
                bench_new(dst1, block_offset, coef1, 16 * SIZEOF_PIXEL, nnzc);
            }
        }
    }
}

static void check_idct_add8(void)
{
    LOCAL_ALIGNED_16(uint8_t, dst_cb_full, [8 * 16 * 2]);
    LOCAL_ALIGNED_16(uint8_t, dst_cr_full, [8 * 16 * 2]);
    LOCAL_ALIGNED_16(uint8_t, dst0_cb, [8 * 16 * 2]);
    LOCAL_ALIGNED_16(uint8_t, dst0_cr, [8 * 16 * 2]);
    LOCAL_ALIGNED_16(uint8_t, dst1_cb, [8 * 16 * 2]);
    LOCAL_ALIGNED_16(uint8_t, dst1_cr, [8 * 16 * 2]);
    LOCAL_ALIGNED_16(int16_t, coef_full, [48 * 16 * 2]);
    LOCAL_ALIGNED_16(int16_t, coef0, [48 * 16 * 2]);
    LOCAL_ALIGNED_16(int16_t, coef1, [48 * 16 * 2]);
    LOCAL_ALIGNED_16(uint8_t, nnzc, [15 * 8]);
    H264DSPContext h;
    declare_func_emms(AV_CPU_FLAG_MMX, void, uint8_t **dest, const int *block_offset,
                      int16_t *block, ptrdiff_t stride, const uint8_t nnzc[15 * 8]);

    for (int bit_depth = 8; bit_depth <= 10; bit_depth += 2) {
        ptrdiff_t stride = 8 * SIZEOF_PIXEL;
        for (int fmt = 1; fmt <= 2; fmt++) {
            int block_offset[48] = { 0 };
            ff_h264dsp_init(&h, bit_depth, fmt);
            memset(nnzc, 0, 15 * 8);
            memset(coef_full, 0, 48 * 16 * SIZEOF_COEF);
            memset(dst_cb_full, 0, 8 * 16 * 2);
            memset(dst_cr_full, 0, 8 * 16 * 2);

            for (int plane = 0; plane < 2; plane++) {
                uint8_t *dst_plane = plane ? dst_cr_full : dst_cb_full;
                int nblk = (fmt == 2) ? 8 : 4;
                for (int b = 0; b < nblk; b++) {
                    int idx_coef = (plane + 1) * 16 + b;
                    int idx_off  = (b >= 4) ? idx_coef + 4 : idx_coef;
                    int bx = (b & 1) * 4;
                    int by = (b >> 1) * 4;
                    int off = by * stride + bx * SIZEOF_PIXEL;
                    uint8_t src[8 * 8 * 2], dst[8 * 8 * 2];
                    int16_t coef[8 * 8 * 2];
                    int sz = 4;
                    int nnz = rnd() % 3;

                    randomize_buffers(bit_depth - 8);
                    dct4x4(coef, bit_depth);
                    for (int y = 0; y < 4; y++)
                        memcpy(&dst_plane[off + y * stride], &dst[PIXEL_STRIDE * y], 4 * SIZEOF_PIXEL);
                    if (nnz > 1)
                        nnz = 16;
                    memcpy((uint8_t *)coef_full + idx_coef * 16 * SIZEOF_COEF, coef, nnz * SIZEOF_COEF);
                    if (nnz == 1)
                        nnz = 0;
                    nnzc[scan8[idx_off]] = nnz;
                    block_offset[idx_off] = off;
                }
            }

            if (check_func(h.idct_add8, "idct_add8%s_%dbpp", fmt == 2 ? "_422" : "", bit_depth)) {
                uint8_t *dest0[2] = { dst0_cb, dst0_cr };
                uint8_t *dest1[2] = { dst1_cb, dst1_cr };
                memcpy(coef0, coef_full, 48 * 16 * SIZEOF_COEF);
                memcpy(coef1, coef_full, 48 * 16 * SIZEOF_COEF);
                memcpy(dst0_cb, dst_cb_full, 8 * 16 * SIZEOF_PIXEL);
                memcpy(dst0_cr, dst_cr_full, 8 * 16 * SIZEOF_PIXEL);
                memcpy(dst1_cb, dst_cb_full, 8 * 16 * SIZEOF_PIXEL);
                memcpy(dst1_cr, dst_cr_full, 8 * 16 * SIZEOF_PIXEL);
                call_ref(dest0, block_offset, coef0, stride, nnzc);
                call_new(dest1, block_offset, coef1, stride, nnzc);
                if (memcmp(dst0_cb, dst1_cb, 8 * 16 * SIZEOF_PIXEL) ||
                    memcmp(dst0_cr, dst1_cr, 8 * 16 * SIZEOF_PIXEL) ||
                    memcmp(coef0, coef1, 48 * 16 * SIZEOF_COEF))
                    fail();
                bench_new(dest1, block_offset, coef1, stride, nnzc);
            }
        }
    }
}

static void check_idct_dequant(void)
{
    static const int depths[5] = { 8, 9, 10, 12, 14 };
    LOCAL_ALIGNED_16(int16_t, src16, [16]);
    LOCAL_ALIGNED_16(int32_t, src32, [16]);
    LOCAL_ALIGNED_16(int16_t, dst0_16, [16 * 16]);
    LOCAL_ALIGNED_16(int16_t, dst1_16, [16 * 16]);
    LOCAL_ALIGNED_16(int32_t, dst0_32, [16 * 16]);
    LOCAL_ALIGNED_16(int32_t, dst1_32, [16 * 16]);
    H264DSPContext h;
    int bit_depth, i, qmul;
    declare_func(void, int16_t *output, int16_t *input, int qmul);

    qmul = rnd() % 4096;

    for (i = 0; i < FF_ARRAY_ELEMS(depths); i++) {
        bit_depth = depths[i];
        ff_h264dsp_init(&h, bit_depth, 1);

        void *src, *dst_ref, *dst_new;
        if (bit_depth == 8) {
            src     = src16;
            dst_ref = dst0_16;
            dst_new = dst1_16;
            for (int j = 0; j < 16; j++)
                src16[j] = (rnd() % 512) - 256;
        } else {
            src     = src32;
            dst_ref = dst0_32;
            dst_new = dst1_32;
            for (int j = 0; j < 16; j++)
                src32[j] = (rnd() % (1 << (bit_depth + 1))) - (1 << bit_depth);
        }
        memset(dst_ref, 0, 16 * 16 * SIZEOF_COEF);
        memset(dst_new, 0, 16 * 16 * SIZEOF_COEF);

        if (check_func(h.luma_dc_dequant_idct, "luma_dc_dequant_idct_%d", bit_depth)) {

            call_ref(dst_ref, src, qmul);
            call_new(dst_new, src, qmul);
            checkasm_check_dctcoef(dst0, 16*SIZEOF_COEF, dst1, 16*SIZEOF_COEF, 16, 16, "dst");
            bench_new(dst_new, src, qmul);
        }
    }

    {
        declare_func(void, int16_t *block, int qmul);
        for (int fmt = 1; fmt <= 2; fmt++) {
            for (i = 0; i < FF_ARRAY_ELEMS(depths); i++) {
                bit_depth = depths[i];
                ff_h264dsp_init(&h, bit_depth, fmt);

                void *dst_ref, *dst_new;
                if (bit_depth == 8) {
                    dst_ref = dst0_16;
                    dst_new = dst1_16;
                    memset(dst0_16, 0, 16 * 16 * sizeof(int16_t));
                    for (int j = 0; j < 8; j++)
                        dst0_16[j * 16] = (rnd() % 512) - 256;
                    memcpy(dst1_16, dst0_16, 16 * 16 * sizeof(int16_t));
                } else {
                    dst_ref = dst0_32;
                    dst_new = dst1_32;
                    memset(dst0_32, 0, 16 * 16 * sizeof(int32_t));
                    for (int j = 0; j < 8; j++)
                        dst0_32[j * 16] = (rnd() % (1 << (bit_depth + 1))) - (1 << bit_depth);
                    memcpy(dst1_32, dst0_32, 16 * 16 * sizeof(int32_t));
                }

                if (check_func(h.chroma_dc_dequant_idct, "chroma%s_dc_dequant_idct_%d",
                               fmt == 2 ? "422" : "", bit_depth)) {
                    call_ref(dst_ref, qmul);
                    call_new(dst_new, qmul);
                    if (memcmp(dst_ref, dst_new, 8 * 16 * SIZEOF_COEF))
                        fail();
                    bench_new(dst_new, qmul);
                }
            }
        }
    }
}

static void loop_filter_strength_c(int16_t bS[2][4][4], uint8_t nnz[40],
                                   int8_t ref[2][40], int16_t mv[2][40][2],
                                   int bidir, int edges, int step,
                                   int mask_mv0, int mask_mv1, int field)
{
    int mvy_limit = field ? 2 : 4;
    for (int dir = 1; dir >= 0; dir--) {
        int d_idx   = dir ? -8 : -1;
        int limit   = dir ? edges : 4;
        int inc     = dir ? step  : 1;
        int mask_mv = dir ? mask_mv1 : mask_mv0;
        int16_t saved_mv_diff[4] = { 0 };

        for (int y = 0; y < limit; y += inc) {
            int b_idx = y * 8;
            if (dir)
                memset(saved_mv_diff, 0, sizeof(saved_mv_diff));
            if (!(y & mask_mv)) {
                for (int x = 0; x < 4; x++) {
                    int b  = 12 + b_idx + x;
                    int bn = b + d_idx;
                    int d;
                    if (bidir) {
                        int d0 = (ref[0][b] != ref[0][bn]) ||
                                 (ref[1][b] != ref[1][bn]) ||
                                 (abs((int16_t)(mv[0][bn][0] - mv[0][b][0])) >= 4) ||
                                 (abs((int16_t)(mv[0][bn][1] - mv[0][b][1])) >= mvy_limit) ||
                                 (abs((int16_t)(mv[1][bn][0] - mv[1][b][0])) >= 4) ||
                                 (abs((int16_t)(mv[1][bn][1] - mv[1][b][1])) >= mvy_limit);
                        int d1 = (ref[0][b] != ref[1][bn]) ||
                                 (ref[1][b] != ref[0][bn]) ||
                                 (abs((int16_t)(mv[0][bn][0] - mv[1][b][0])) >= 4) ||
                                 (abs((int16_t)(mv[0][bn][1] - mv[1][b][1])) >= mvy_limit) ||
                                 (abs((int16_t)(mv[1][bn][0] - mv[0][b][0])) >= 4) ||
                                 (abs((int16_t)(mv[1][bn][1] - mv[0][b][1])) >= mvy_limit);
                        d = d0 && d1;
                    } else {
                        d = (ref[0][b] != ref[0][bn]) ||
                            (abs((int16_t)(mv[0][b][0] - mv[0][bn][0])) >= 4) ||
                            (abs((int16_t)(mv[0][b][1] - mv[0][bn][1])) >= mvy_limit);
                    }
                    saved_mv_diff[x] = d;
                }
            }
            for (int x = 0; x < 4; x++) {
                int b  = 12 + b_idx + x;
                int bn = b + d_idx;
                int bs = (nnz[b] | nnz[bn]) ? 2 : saved_mv_diff[x];
                if (dir)
                    bS[1][y][x] = bs;
                else
                    bS[0][x][y] = bs;
            }
        }
    }
}

static void check_loop_filter_strength(void)
{
    LOCAL_ALIGNED_16(int16_t, bS0, [2], [4][4]);
    LOCAL_ALIGNED_16(int16_t, bS1, [2], [4][4]);
    LOCAL_ALIGNED_16(uint8_t, nnz, [40]);
    LOCAL_ALIGNED_16(int8_t,  ref, [2], [40]);
    LOCAL_ALIGNED_16(int16_t, mv,  [2], [40][2]);
    H264DSPContext h;

    declare_func_emms(AV_CPU_FLAG_MMX, void, int16_t bS[2][4][4], uint8_t nnz[40],
                      int8_t ref[2][40], int16_t mv[2][40][2],
                      int bidir, int edges, int step,
                      int mask_mv0, int mask_mv1, int field);

    for (int fmt = 1; fmt <= 2; fmt++) {
        ff_h264dsp_init(&h, 8, fmt);
        if (check_func(h.loop_filter_strength ? h.loop_filter_strength : loop_filter_strength_c,
                       "loop_filter_strength%s", fmt == 2 ? "_422" : "")) {
            for (int bidir = 0; bidir <= 1; bidir++) {
                for (int field = 0; field <= 1; field++) {
                    for (int cfg = 0; cfg < 8; cfg++) {
                        int edges    = (cfg == 0) ? 1 : 4;
                        int step     = (cfg & 1) ? 2 : 1;
                        int mask_mv0 = (cfg & 2) ? 3 : 0;
                        int mask_mv1 = (cfg & 4) ? ((cfg & 2) ? 3 : 1) : 0;

                        for (int i = 0; i < 40; i++) {
                            nnz[i] = (rnd() & 3) ? 0 : (rnd() & 15);
                            ref[0][i] = (rnd() % 4) - 1;
                            ref[1][i] = (rnd() % 4) - 1;
                            for (int l = 0; l < 2; l++) {
                                if (ref[l][i] < 0) {
                                    mv[l][i][0] = 0;
                                    mv[l][i][1] = 0;
                                } else {
                                    int base = (rnd() & 3) ? 0 : ((int)(rnd() % 1024) - 512);
                                    mv[l][i][0] = base + (int)(rnd() % 11) - 5;
                                    mv[l][i][1] = base + (int)(rnd() % 11) - 5;
                                }
                            }
                        }

                        memset(bS0, 0x55, sizeof(int16_t) * 2 * 4 * 4);
                        memcpy(bS1, bS0,  sizeof(int16_t) * 2 * 4 * 4);

                        call_ref(bS0, nnz, ref, mv, bidir, edges, step, mask_mv0, mask_mv1, field);
                        call_new(bS1, nnz, ref, mv, bidir, edges, step, mask_mv0, mask_mv1, field);
                        if (memcmp(bS0, bS1, sizeof(int16_t) * 2 * 4 * 4)) {
                            fprintf(stderr, "loop_filter_strength mismatch: bidir=%d field=%d edges=%d step=%d m0=%d m1=%d\n",
                                    bidir, field, edges, step, mask_mv0, mask_mv1);
                            fail();
                        }
                    }
                }
            }
            bench_new(bS1, nnz, ref, mv, 1, 4, 1, 0, 0, 0);
        }
    }
}


static void check_loop_filter(void)
{
    enum {
        N = 35,
    };
    LOCAL_ALIGNED_16(uint8_t, dst, [32 * 16 * 2]);
    LOCAL_ALIGNED_16(uint8_t, dst0, [32 * 16 * 2]);
    LOCAL_ALIGNED_16(uint8_t, dst1, [32 * 16 * 2]);
    H264DSPContext h;
    int bit_depth;
    int alphas[N], betas[N];
    int8_t tc0[N][4];

    declare_func(void, uint8_t *pix, ptrdiff_t stride,
                       int alpha, int beta, int8_t *tc0);

    for (bit_depth = 8; bit_depth <= 10; bit_depth++) {
        uint32_t mask = pixel_mask_lf[bit_depth - 8];
        ff_h264dsp_init(&h, bit_depth, 1);
        for (int i = N, a = 255, c = 250; --i >= 0;) {
            alphas[i] = a << (bit_depth - 8);
            betas[i]  = (i + 2) / 2 << (bit_depth - 8);
            tc0[i][0] = tc0[i][3] = (c + 6) / 10;
            tc0[i][1] = (c + 7) / 15;
            tc0[i][2] = (c + 9) / 20;
            a = a*9/10;
            c = c*9/10;
        }

#define CHECK_LOOP_FILTER(name, align, idc)                             \
        do {                                                            \
            if (check_func(h.name, #name #idc "_%dbpp", bit_depth)) {   \
                for (int j = 0; j < N; ++j) {                           \
                    intptr_t off = 8 * 32 + (j & 15) * 4 * !align;      \
                    for (int i = 0; i < 1024; i += 4) {                 \
                        AV_WN32A(dst + i, rnd() & mask);                \
                    }                                                   \
                    memcpy(dst0, dst, 32 * 16 * 2);                     \
                    memcpy(dst1, dst, 32 * 16 * 2);                     \
                                                                        \
                    call_ref(dst0 + off, 32, alphas[j], betas[j], tc0[j]); \
                    call_new(dst1 + off, 32, alphas[j], betas[j], tc0[j]); \
                    if (memcmp(dst0, dst1, 32 * 16 * SIZEOF_PIXEL)) {   \
                        fprintf(stderr, #name #idc ": j:%d, alpha:%d beta:%d " \
                                "tc0:{%d,%d,%d,%d}\n", j, alphas[j], betas[j], \
                                tc0[j][0], tc0[j][1], tc0[j][2], tc0[j][3]); \
                        fail();                                         \
                    }                                                   \
                    bench_new(dst1 + off, 32, alphas[j], betas[j], tc0[j]);\
                }                                                       \
            }                                                           \
        } while (0)

        CHECK_LOOP_FILTER(v_loop_filter_luma, 1,);
        CHECK_LOOP_FILTER(h_loop_filter_luma, 0,);
        CHECK_LOOP_FILTER(h_loop_filter_luma_mbaff, 0,);
        CHECK_LOOP_FILTER(v_loop_filter_chroma, 1,);
        CHECK_LOOP_FILTER(h_loop_filter_chroma, 0,);
        CHECK_LOOP_FILTER(h_loop_filter_chroma_mbaff, 0,);

        ff_h264dsp_init(&h, bit_depth, 2);
        CHECK_LOOP_FILTER(h_loop_filter_chroma, 0, 422);
        CHECK_LOOP_FILTER(h_loop_filter_chroma_mbaff, 0, 422);
#undef CHECK_LOOP_FILTER
    }
}

static void check_loop_filter_intra(void)
{
    enum {
        N = 35,
    };
    LOCAL_ALIGNED_16(uint8_t, dst, [32 * 16 * 2]);
    LOCAL_ALIGNED_16(uint8_t, dst0, [32 * 16 * 2]);
    LOCAL_ALIGNED_16(uint8_t, dst1, [32 * 16 * 2]);
    H264DSPContext h;
    int bit_depth;
    int alphas[N], betas[N];

    declare_func(void, uint8_t *pix, ptrdiff_t stride,
                       int alpha, int beta);

    for (bit_depth = 8; bit_depth <= 10; bit_depth++) {
        uint32_t mask = pixel_mask_lf[bit_depth - 8];
        ff_h264dsp_init(&h, bit_depth, 1);
        for (int i = N, a = 255; --i >= 0;) {
            alphas[i] = a << (bit_depth - 8);
            betas[i]  = (i + 2) / 2 << (bit_depth - 8);
            a = a*9/10;
        }

#define CHECK_LOOP_FILTER(name, align, idc)                             \
        do {                                                            \
            if (check_func(h.name, #name #idc "_%dbpp", bit_depth)) {   \
                for (int j = 0; j < N; ++j) {                           \
                    intptr_t off = 8 * 32 + (j & 15) * 4 * !align;      \
                    for (int i = 0; i < 1024; i += 4) {                 \
                        AV_WN32A(dst + i, rnd() & mask);                \
                    }                                                   \
                    memcpy(dst0, dst, 32 * 16 * 2);                     \
                    memcpy(dst1, dst, 32 * 16 * 2);                     \
                                                                        \
                    call_ref(dst0 + off, 32, alphas[j], betas[j]);      \
                    call_new(dst1 + off, 32, alphas[j], betas[j]);      \
                    if (memcmp(dst0, dst1, 32 * 16 * SIZEOF_PIXEL)) {   \
                        fprintf(stderr, #name #idc ": j:%d, alpha:%d beta:%d\n", \
                                j, alphas[j], betas[j]);                \
                        fail();                                         \
                    }                                                   \
                    bench_new(dst1 + off, 32, alphas[j], betas[j]);     \
                }                                                       \
            }                                                           \
        } while (0)

        CHECK_LOOP_FILTER(v_loop_filter_luma_intra, 1,);
        CHECK_LOOP_FILTER(h_loop_filter_luma_intra, 0,);
        CHECK_LOOP_FILTER(h_loop_filter_luma_mbaff_intra, 0,);
        CHECK_LOOP_FILTER(v_loop_filter_chroma_intra, 1,);
        CHECK_LOOP_FILTER(h_loop_filter_chroma_intra, 0,);
        CHECK_LOOP_FILTER(h_loop_filter_chroma_mbaff_intra, 0,);

        ff_h264dsp_init(&h, bit_depth, 2);
        CHECK_LOOP_FILTER(h_loop_filter_chroma_intra, 0, 422);
        CHECK_LOOP_FILTER(h_loop_filter_chroma_mbaff_intra, 0, 422);
#undef CHECK_LOOP_FILTER
    }
}

static void check_weight(void)
{
    LOCAL_ALIGNED_16(uint8_t, dst, [32 * 32 * 2]);
    LOCAL_ALIGNED_16(uint8_t, dst0, [32 * 32 * 2]);
    LOCAL_ALIGNED_16(uint8_t, dst1, [32 * 32 * 2]);
    H264DSPContext h;
    declare_func(void, uint8_t *dst, ptrdiff_t stride, int height,
                 int log2_denom, int weight, int offset);

    for (int bit_depth = 8; bit_depth <= 10; bit_depth += 2) {
        ff_h264dsp_init(&h, bit_depth, 1);
        uint32_t mask = pixel_mask[bit_depth - 8];
        for (int w = 16; w >= 2; w >>= 1) {
            int idx = 4 - av_log2(w);

            if (check_func(h.weight_pixels_tab[idx], "weight_%dx%d_%d",
                           w, 16, bit_depth)) {
                for (int hgt = FFMIN(16, 2 * w);
                     hgt >= FFMAX(2, w / 2); hgt >>= 1) {
                    for (int i = 0; i < 32; i++) {
                        int stride = 32 * SIZEOF_PIXEL;
                        int log2_denom = rnd() % 8;
                        int weight = (rnd() % 256) - 128;
                        int offset = (rnd() % 256) - 128;

                        memset(dst, 0, 32 * 32 * 2);
                        for (int y = 0; y < hgt; y++) {
                            for (int x = 0; x < w * SIZEOF_PIXEL; x += 4) {
                                AV_WN32A(dst + y * stride + x, rnd() & mask);
                            }
                        }
                        memcpy(dst0, dst, 32 * 32 * 2);
                        memcpy(dst1, dst, 32 * 32 * 2);
                        call_ref(dst0, stride, hgt, log2_denom, weight, offset);
                        call_new(dst1, stride, hgt, log2_denom, weight, offset);
                        if (memcmp(dst0, dst1, 32 * 32 * 2))
                            fail();
                        bench_new(dst, stride, hgt, log2_denom, weight, offset);
                    }
                }
            }
        }
    }
}

static void check_biweight(void)
{
    LOCAL_ALIGNED_16(uint8_t, dst, [32 * 32 * 2]);
    LOCAL_ALIGNED_16(uint8_t, dst0, [32 * 32 * 2]);
    LOCAL_ALIGNED_16(uint8_t, dst1, [32 * 32 * 2]);
    LOCAL_ALIGNED_16(uint8_t, src, [32 * 32 * 2]);
    LOCAL_ALIGNED_16(uint8_t, src0, [32 * 32 * 2]);
    LOCAL_ALIGNED_16(uint8_t, src1, [32 * 32 * 2]);
    H264DSPContext h;
    declare_func(void, uint8_t *dst, uint8_t *src, ptrdiff_t stride, int height,
                 int log2_denom, int weightd, int weights, int offset);

    for (int bit_depth = 8; bit_depth <= 10; bit_depth += 2) {
        uint32_t mask = pixel_mask[bit_depth - 8];
        ff_h264dsp_init(&h, bit_depth, 1);
        for (int w = 16; w >= 2; w >>= 1) {
            int idx = 4 - av_log2(w);

            if (check_func(h.biweight_pixels_tab[idx], "biweight_%dx%d_%d",
                           w, 16, bit_depth)) {
                for (int hgt = FFMIN(16, 2 * w);
                     hgt >= FFMAX(2, w / 2); hgt >>= 1) {
                    for (int i = 0; i < 32; i++) {
                        int stride = 32 * SIZEOF_PIXEL;
                        // Spec allows for 0 <= log2_denom <= 7 regardless
                        // of bit depth, but x86 asm impl. is bit accurate
                        // only up to 6 for 8bpp.
                        //
                        // In practice, log2_denom > 3 is rarely used.
                        int max_log2_denom_8b = 6;
                        int log2_denom = rnd() %
                            (bit_depth == 8 ? (max_log2_denom_8b + 1) : 8);

                        int weightd, weights;
                        do {
                            weightd = rnd() % 256 - 128;
                            weights = rnd() % 256 - 128;
                        } while (weightd + weights < -128 ||
                                 weightd + weights > (log2_denom == 7 ? 127 : 128));
                        int offset = (rnd() % 256 - 128) + (rnd() % 256 - 128);

                        memset(dst, 0, 32 * 32 * 2);
                        memset(src, 0, 32 * 32 * 2);
                        for (int y = 0; y < hgt; y++) {
                            for (int x = 0; x < w * SIZEOF_PIXEL; x += 4) {
                                AV_WN32A(dst + y * stride + x, rnd() & mask);
                                AV_WN32A(src + y * stride + x, rnd() & mask);
                            }
                        }
                        memcpy(dst0, dst, 32 * 32 * 2);
                        memcpy(dst1, dst, 32 * 32 * 2);
                        memcpy(src0, src, 32 * 32 * 2);
                        memcpy(src1, src, 32 * 32 * 2);
                        call_ref(dst0, src0, stride, hgt, log2_denom, weightd,
                                 weights, offset);
                        call_new(dst1, src1, stride, hgt, log2_denom, weightd,
                                 weights, offset);
                        if (memcmp(dst0, dst1, 32 * 32 * 2))
                            fail();
                        bench_new(dst, src, stride, hgt, log2_denom, weightd,
                                  weights, offset);
                    }
                }
            }
        }
    }
}

void checkasm_check_h264dsp(void)
{
    check_idct();
    check_idct_multiple();
    check_idct_add8();
    check_idct_dequant();
    report("idct");

    check_loop_filter();
    check_loop_filter_strength();
    report("loop_filter");

    check_loop_filter_intra();
    report("loop_filter_intra");

    check_weight();
    report("weight");

    check_biweight();
    report("biweight");
}
