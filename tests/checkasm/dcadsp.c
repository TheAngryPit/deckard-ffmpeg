/*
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

#include <stdint.h>
#include <string.h>

#include "libavcodec/dcadata.h"
#include "libavcodec/dcadsp.h"
#include "libavutil/common.h"
#include "libavutil/mem_internal.h"

#include "checkasm.h"

#define N 32
#define BLOCKSIZE 128
#define BUF_SIZE (N * BLOCKSIZE)
#define LFE_HISTORY 8
#define LFE_SIZE (N + LFE_HISTORY + 1)

/* sign_extend(rnd(), 23) would be the correct approach here,
 * but it results in differences that would require a much
 * bigger EPS value, thus we use 16 (simplified as a cast). */
#define randomize(buf, len) do {   \
    for (int i = 0; i < len; i++)  \
        (buf)[i] = (int16_t)rnd(); \
} while (0)

#define EPS 0.0005f

static void test_lfe_fir_float(const DCADSPContext *dca)
{
    LOCAL_ALIGNED_16(float, dst0,  [BUF_SIZE]);
    LOCAL_ALIGNED_16(float, dst1,  [BUF_SIZE]);
    LOCAL_ALIGNED_16(int32_t, lfe, [LFE_SIZE]);

    declare_func(void, float *pcm_samples, const int32_t *lfe_samples,
                       const float *filter_coeff, ptrdiff_t npcmblocks);

    for (int i = 0; i < 2; i++) {
        const float *coeffs = i ? ff_dca_lfe_fir_128 : ff_dca_lfe_fir_64;
        if (check_func(dca->lfe_fir_float[i], "lfe_fir%d_float", i)) {
            memset(dst0, 0, BUF_SIZE * sizeof(float));
            memset(dst1, 0, BUF_SIZE * sizeof(float));
            randomize(lfe, LFE_SIZE);
            call_ref(dst0, lfe + LFE_HISTORY, coeffs, N);
            call_new(dst1, lfe + LFE_HISTORY, coeffs, N);
            if (!float_near_abs_eps_array(dst0, dst1, EPS, BUF_SIZE))
                fail();
            bench_new(dst1, lfe + LFE_HISTORY, coeffs, N);
        }
    }
}

static void test_lfe_fir_fixed(void)
{
    LOCAL_ALIGNED_16(int32_t, dst0, [BUF_SIZE]);
    LOCAL_ALIGNED_16(int32_t, dst1, [BUF_SIZE]);
    LOCAL_ALIGNED_16(int32_t, lfe,  [LFE_SIZE]);
    const int32_t *coeffs = ff_dca_lfe_fir_64_fixed;

    declare_func(void, int32_t *pcm_samples, const int32_t *lfe_samples,
                       const int32_t *filter_coeff, ptrdiff_t npcmblocks);

    memset(dst0, 0, BUF_SIZE * sizeof(int32_t));
    memset(dst1, 0, BUF_SIZE * sizeof(int32_t));
    randomize(lfe, LFE_SIZE);
    call_ref(dst0, lfe + LFE_HISTORY, coeffs, N);
    call_new(dst1, lfe + LFE_HISTORY, coeffs, N);
    if (memcmp(dst0, dst1, BUF_SIZE * sizeof(int32_t)))
        fail();
    bench_new(dst1, lfe + LFE_HISTORY, coeffs, N);
}

static void test_lfe_x96_fixed(const DCADSPContext *dca)
{
    LOCAL_ALIGNED_16(int32_t, dst0, [2 * BUF_SIZE]);
    LOCAL_ALIGNED_16(int32_t, dst1, [2 * BUF_SIZE]);
    LOCAL_ALIGNED_16(int32_t, src,  [BUF_SIZE]);
    int32_t hist0, hist1;

    declare_func(void, int32_t *dst, const int32_t *src, int32_t *hist, ptrdiff_t len);

    if (check_func(dca->lfe_x96_fixed, "lfe_x96_fixed")) {
        randomize(src, BUF_SIZE);
        hist0 = hist1 = (int16_t)rnd();
        call_ref(dst0, src, &hist0, BUF_SIZE);
        call_new(dst1, src, &hist1, BUF_SIZE);
        if (hist0 != hist1 || memcmp(dst0, dst1, 2 * BUF_SIZE * sizeof(int32_t)))
            fail();
        bench_new(dst1, src, &hist1, BUF_SIZE);
    }
}

#define randomize24(buf, len) do {                  \
    for (int i = 0; i < (len); i++)                 \
        (buf)[i] = (int32_t)rnd() >> 8;             \
} while (0)

static void test_decor(const DCADSPContext *dca)
{
    LOCAL_ALIGNED_32(int32_t, dst0, [BUF_SIZE]);
    LOCAL_ALIGNED_32(int32_t, dst1, [BUF_SIZE]);
    LOCAL_ALIGNED_32(int32_t, src,  [BUF_SIZE]);
    static const int lens[] = { 1, 7, 8, 13, 256, BUF_SIZE };

    declare_func(void, int32_t *dst, const int32_t *src, int coeff, ptrdiff_t len);

    if (check_func(dca->decor, "decor")) {
        for (int t = 0; t < FF_ARRAY_ELEMS(lens); t++) {
            int len = lens[t];
            int coeff = ((int)(rnd() % 127)) - 64;
            randomize24(dst0, len);
            memcpy(dst1, dst0, len * sizeof(int32_t));
            randomize24(src, len);
            call_ref(dst0, src, coeff, len);
            call_new(dst1, src, coeff, len);
            if (memcmp(dst0, dst1, len * sizeof(int32_t)))
                fail();
        }
        bench_new(dst1, src, 27, 512);
    }
}

static void test_dmix(const DCADSPContext *dca)
{
    LOCAL_ALIGNED_32(int32_t, dst0, [BUF_SIZE]);
    LOCAL_ALIGNED_32(int32_t, dst1, [BUF_SIZE]);
    LOCAL_ALIGNED_32(int32_t, dst2_0, [BUF_SIZE]);
    LOCAL_ALIGNED_32(int32_t, dst2_1, [BUF_SIZE]);
    LOCAL_ALIGNED_32(int32_t, src,  [BUF_SIZE]);
    static const int lens[] = { 1, 7, 8, 13, 256, 512 };

    if (check_func(dca->dmix_sub, "dmix_sub")) {
        declare_func(void, int32_t *dst, const int32_t *src, int coeff, ptrdiff_t len);
        for (int t = 0; t < FF_ARRAY_ELEMS(lens); t++) {
            int len = lens[t];
            int coeff = (int16_t)rnd();
            randomize24(dst0, len);
            memcpy(dst1, dst0, len * sizeof(int32_t));
            randomize24(src, len);
            call_ref(dst0, src, coeff, len);
            call_new(dst1, src, coeff, len);
            if (memcmp(dst0, dst1, len * sizeof(int32_t)))
                fail();
        }
        bench_new(dst1, src, 12345, 512);
    }

    if (check_func(dca->dmix_add, "dmix_add")) {
        declare_func(void, int32_t *dst, const int32_t *src, int coeff, ptrdiff_t len);
        for (int t = 0; t < FF_ARRAY_ELEMS(lens); t++) {
            int len = lens[t];
            int coeff = (int16_t)rnd();
            randomize24(dst0, len);
            memcpy(dst1, dst0, len * sizeof(int32_t));
            randomize24(src, len);
            call_ref(dst0, src, coeff, len);
            call_new(dst1, src, coeff, len);
            if (memcmp(dst0, dst1, len * sizeof(int32_t)))
                fail();
        }
        bench_new(dst1, src, -12345, 512);
    }

    if (check_func(dca->dmix_scale, "dmix_scale")) {
        declare_func(void, int32_t *dst, int scale, ptrdiff_t len);
        for (int t = 0; t < FF_ARRAY_ELEMS(lens); t++) {
            int len = lens[t];
            int scale = (int16_t)rnd();
            randomize24(dst0, len);
            memcpy(dst1, dst0, len * sizeof(int32_t));
            call_ref(dst0, scale, len);
            call_new(dst1, scale, len);
            if (memcmp(dst0, dst1, len * sizeof(int32_t)))
                fail();
        }
        bench_new(dst1, 23170, 512);
    }

    if (check_func(dca->dmix_scale_inv, "dmix_scale_inv")) {
        declare_func(void, int32_t *dst, int scale_inv, ptrdiff_t len);
        for (int t = 0; t < FF_ARRAY_ELEMS(lens); t++) {
            int len = lens[t];
            int scale = (int32_t)rnd() >> 12;
            randomize24(dst0, len);
            memcpy(dst1, dst0, len * sizeof(int32_t));
            call_ref(dst0, scale, len);
            call_new(dst1, scale, len);
            if (memcmp(dst0, dst1, len * sizeof(int32_t)))
                fail();
        }
        bench_new(dst1, 65536, 512);
    }

    if (check_func(dca->dmix_sub_xch, "dmix_sub_xch")) {
        declare_func(void, int32_t *dst1, int32_t *dst2, const int32_t *src, ptrdiff_t len);
        for (int t = 0; t < FF_ARRAY_ELEMS(lens); t++) {
            int len = lens[t];
            randomize24(dst0, len);
            memcpy(dst1, dst0, len * sizeof(int32_t));
            randomize24(dst2_0, len);
            memcpy(dst2_1, dst2_0, len * sizeof(int32_t));
            randomize24(src, len);
            call_ref(dst0, dst2_0, src, len);
            call_new(dst1, dst2_1, src, len);
            if (memcmp(dst0, dst1, len * sizeof(int32_t)) ||
                memcmp(dst2_0, dst2_1, len * sizeof(int32_t)))
                fail();
        }
        bench_new(dst1, dst2_1, src, 512);
    }
}

static void test_decode_hf_joint(const DCADSPContext *dca)
{
    LOCAL_ALIGNED_32(int32_t, dst0_buf, [32 * 64]);
    LOCAL_ALIGNED_32(int32_t, dst1_buf, [32 * 64]);
    LOCAL_ALIGNED_32(int32_t, src_buf,  [32 * 64]);
    int32_t *dst0[32], *dst1[32], *src[32];
    int32_t vq_index[32];
    int32_t scale_hf[32][2];
    int32_t scale_joint[32];
    static const int lens[] = { 1, 7, 8, 16, 25, 32 };

    for (int i = 0; i < 32; i++) {
        dst0[i] = dst0_buf + i * 64;
        dst1[i] = dst1_buf + i * 64;
        src[i]  = src_buf  + i * 64;
        vq_index[i] = rnd() & 1023;
        scale_hf[i][0] = (int32_t)rnd() >> 12;
        scale_hf[i][1] = 0;
        scale_joint[i] = (int32_t)rnd() >> 13;
    }

    if (check_func(dca->decode_hf, "decode_hf")) {
        declare_func(void, int32_t **dst, const int32_t *vq_index,
                     const int8_t hf_vq[1024][32], int32_t scale_factors[32][2],
                     ptrdiff_t sb_start, ptrdiff_t sb_end, ptrdiff_t ofs, ptrdiff_t len);
        for (int t = 0; t < FF_ARRAY_ELEMS(lens); t++) {
            int len = lens[t];
            memset(dst0_buf, 0, sizeof(int32_t) * 32 * 64);
            memset(dst1_buf, 0, sizeof(int32_t) * 32 * 64);
            call_ref(dst0, vq_index, ff_dca_high_freq_vq, scale_hf, 8, 32, 4, len);
            call_new(dst1, vq_index, ff_dca_high_freq_vq, scale_hf, 8, 32, 4, len);
            if (memcmp(dst0_buf, dst1_buf, sizeof(int32_t) * 32 * 64))
                fail();
        }
        bench_new(dst1, vq_index, ff_dca_high_freq_vq, scale_hf, 8, 32, 4, 32);
    }

    if (check_func(dca->decode_joint, "decode_joint")) {
        declare_func(void, int32_t **dst, int32_t **src, const int32_t *scale_factors,
                     ptrdiff_t sb_start, ptrdiff_t sb_end, ptrdiff_t ofs, ptrdiff_t len);
        randomize24(src_buf, 32 * 64);
        for (int t = 0; t < FF_ARRAY_ELEMS(lens); t++) {
            int len = lens[t];
            memset(dst0_buf, 0, sizeof(int32_t) * 32 * 64);
            memset(dst1_buf, 0, sizeof(int32_t) * 32 * 64);
            call_ref(dst0, src, scale_joint, 4, 28, 3, len);
            call_new(dst1, src, scale_joint, 4, 28, 3, len);
            if (memcmp(dst0_buf, dst1_buf, sizeof(int32_t) * 32 * 64))
                fail();
        }
        bench_new(dst1, src, scale_joint, 4, 28, 3, 32);
    }
}

static void test_assemble_freq_bands(const DCADSPContext *dca)
{
    LOCAL_ALIGNED_32(int32_t, dst0,  [2 * 512]);
    LOCAL_ALIGNED_32(int32_t, dst1,  [2 * 512]);
    LOCAL_ALIGNED_32(int32_t, b0_0,  [512 + 16]);
    LOCAL_ALIGNED_32(int32_t, b0_1,  [512 + 16]);
    LOCAL_ALIGNED_32(int32_t, b1_0,  [512 + 16]);
    LOCAL_ALIGNED_32(int32_t, b1_1,  [512 + 16]);
    static const int lens[] = { 1, 7, 8, 13, 64, 512 };

    declare_func(void, int32_t *dst, int32_t *src0, int32_t *src1,
                 const int32_t *coeff, ptrdiff_t len);

    if (check_func(dca->assemble_freq_bands, "assemble_freq_bands")) {
        for (int t = 0; t < FF_ARRAY_ELEMS(lens); t++) {
            int len = lens[t];
            randomize24(b0_0, len + 8);
            memcpy(b0_1, b0_0, (len + 8) * sizeof(int32_t));
            randomize24(b1_0, len);
            memcpy(b1_1, b1_0, len * sizeof(int32_t));
            memset(dst0, 0, 2 * len * sizeof(int32_t));
            memset(dst1, 0, 2 * len * sizeof(int32_t));
            call_ref(dst0, b0_0 + 8, b1_0, ff_dca_xll_band_coeff, len);
            call_new(dst1, b0_1 + 8, b1_1, ff_dca_xll_band_coeff, len);
            if (memcmp(dst0, dst1, 2 * len * sizeof(int32_t)))
                fail();
        }
        bench_new(dst1, b0_1 + 8, b1_1, ff_dca_xll_band_coeff, 512);
    }
}

void checkasm_check_dcadsp(void)
{
    DCADSPContext dca;

    ff_dcadsp_init(&dca);

    test_lfe_fir_float(&dca);
    report("lfe_fir_float");

    if (check_func(dca.lfe_fir_fixed, "lfe_fir_fixed"))
        test_lfe_fir_fixed();
    report("lfe_fir_fixed");

    test_lfe_x96_fixed(&dca);
    report("lfe_x96_fixed");

    test_decor(&dca);
    report("decor");

    test_dmix(&dca);
    report("dmix");

    test_decode_hf_joint(&dca);
    report("decode_hf_joint");

    test_assemble_freq_bands(&dca);
    report("assemble_freq_bands");
}
