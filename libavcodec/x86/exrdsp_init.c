/*
 * OpenEXR (.exr) image decoder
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
#include "libavutil/x86/cpu.h"
#include "libavcodec/exrdsp.h"

void ff_reorder_pixels_sse2(uint8_t *dst, const uint8_t *src, ptrdiff_t size);

void ff_reorder_pixels_avx2(uint8_t *dst, const uint8_t *src, ptrdiff_t size);

void ff_predictor_ssse3(uint8_t *src, ptrdiff_t size);

void ff_predictor_avx(uint8_t *src, ptrdiff_t size);

void ff_predictor_avx2(uint8_t *src, ptrdiff_t size);

#if ARCH_X86_64 && HAVE_AVX_EXTERNAL
void ff_dwa_idct_8x8_avx(float *block, const float coef[7]);
void ff_exr_float_to_half_f16c(uint16_t *dst, const float *src, ptrdiff_t n);
void ff_exr_half_to_float_f16c(float *dst, const uint16_t *src, ptrdiff_t n);
#endif

#if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
void ff_b44_unpack_block_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t src[14]);
void ff_wav_decode_14_p1_avx2(uint16_t *r0, uint16_t *r1, int nx);
void ff_wav_decode_16_p1_avx2(uint16_t *r0, uint16_t *r1, int nx);
void ff_wav_decode_14_p2_avx2(uint16_t *r0, uint16_t *r1, int nx);
void ff_wav_decode_16_p2_avx2(uint16_t *r0, uint16_t *r1, int nx);
void ff_wav_decode_14_ox2_p1_avx2(uint16_t *r0, uint16_t *r1, int nx);
void ff_wav_decode_16_ox2_p1_avx2(uint16_t *r0, uint16_t *r1, int nx);
void ff_pxr24_half_avx2(uint8_t *dst, const uint8_t *hi, const uint8_t *lo, ptrdiff_t width);
void ff_exr_reorder_and_predict_avx2(uint8_t *dst, const uint8_t *src, ptrdiff_t size);
int64_t ff_exr_rle_compress_avx2(uint8_t *out, int64_t out_size, const uint8_t *in, int64_t in_size);
#endif

#if ARCH_X86_64 && HAVE_AVX2_EXTERNAL && HAVE_FMA3_EXTERNAL
void ff_dwa_csc_to_linear_float_avx2(float *dst_r, float *dst_g, float *dst_b,
                                     const float *y, const float *u, const float *v);
uint64_t ff_dwa_csc_to_linear_half_core_avx2(uint16_t *dst_r, uint16_t *dst_g, uint16_t *dst_b,
                                             const float *y, const float *u, const float *v,
                                             uint64_t mask[3], int mode_rne);

static void dwa_csc_to_linear_half_avx2(uint16_t *dst_r, uint16_t *dst_g, uint16_t *dst_b,
                                        const float *y, const float *u, const float *v,
                                        const struct Float2HalfTables *f2h)
{
    uint64_t mask[3];
    uint64_t any = ff_dwa_csc_to_linear_half_core_avx2(dst_r, dst_g, dst_b, y, u, v, mask,
                                                       HAVE_FAST_FLOAT16);
    if (any)
        ff_exr_dwa_csc_to_linear_half_fixup(dst_r, dst_g, dst_b, y, u, v, f2h, mask);
}
#endif

#if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
void ff_exr_reorder_and_predict_avx512(uint8_t *dst, const uint8_t *src, ptrdiff_t size);
void ff_exr_float_to_half_avx512(uint16_t *dst, const float *src, ptrdiff_t n);
void ff_exr_half_to_float_avx512(float *dst, const uint16_t *src, ptrdiff_t n);
void ff_dwa_csc_to_linear_float_avx512(float *dst_r, float *dst_g, float *dst_b,
                                       const float *y, const float *u, const float *v);
uint64_t ff_dwa_csc_to_linear_half_core_avx512(uint16_t *dst_r, uint16_t *dst_g, uint16_t *dst_b,
                                               const float *y, const float *u, const float *v,
                                               uint64_t mask[3], int mode_rne);

static void dwa_csc_to_linear_half_avx512(uint16_t *dst_r, uint16_t *dst_g, uint16_t *dst_b,
                                          const float *y, const float *u, const float *v,
                                          const struct Float2HalfTables *f2h)
{
    uint64_t mask[3];
    uint64_t any = ff_dwa_csc_to_linear_half_core_avx512(dst_r, dst_g, dst_b, y, u, v, mask,
                                                         HAVE_FAST_FLOAT16);
    if (any)
        ff_exr_dwa_csc_to_linear_half_fixup(dst_r, dst_g, dst_b, y, u, v, f2h, mask);
}
#endif

av_cold void ff_exrdsp_init_x86(ExrDSPContext *dsp)
{
    int cpu_flags = av_get_cpu_flags();

    if (EXTERNAL_SSE2(cpu_flags)) {
        dsp->reorder_pixels = ff_reorder_pixels_sse2;
    }
    if (EXTERNAL_SSSE3(cpu_flags)) {
        dsp->predictor = ff_predictor_ssse3;
    }
    if (EXTERNAL_AVX(cpu_flags)) {
        dsp->predictor = ff_predictor_avx;
#if ARCH_X86_64 && HAVE_AVX_EXTERNAL
        dsp->dwa_idct_8x8 = ff_dwa_idct_8x8_avx;
#endif
    }
    if (EXTERNAL_F16C_FAST(cpu_flags)) {
#if ARCH_X86_64 && HAVE_AVX_EXTERNAL
        dsp->float_to_half = ff_exr_float_to_half_f16c;
        dsp->half_to_float = ff_exr_half_to_float_f16c;
#endif
    }
    if (EXTERNAL_AVX2_FAST(cpu_flags)) {
        dsp->reorder_pixels = ff_reorder_pixels_avx2;
        dsp->predictor      = ff_predictor_avx2;
#if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
        dsp->b44_unpack_block    = ff_b44_unpack_block_avx2;
        dsp->wav_decode_14_p1    = ff_wav_decode_14_p1_avx2;
        dsp->wav_decode_16_p1    = ff_wav_decode_16_p1_avx2;
        dsp->wav_decode_14_p2    = ff_wav_decode_14_p2_avx2;
        dsp->wav_decode_16_p2    = ff_wav_decode_16_p2_avx2;
        dsp->wav_decode_14_ox2_p1 = ff_wav_decode_14_ox2_p1_avx2;
        dsp->wav_decode_16_ox2_p1 = ff_wav_decode_16_ox2_p1_avx2;
        dsp->pxr24_half          = ff_pxr24_half_avx2;
        dsp->reorder_and_predict = ff_exr_reorder_and_predict_avx2;
        dsp->rle_compress        = ff_exr_rle_compress_avx2;
#endif
    }
    if (EXTERNAL_AVX2_FAST(cpu_flags) && EXTERNAL_FMA3_FAST(cpu_flags)) {
#if ARCH_X86_64 && HAVE_AVX2_EXTERNAL && HAVE_FMA3_EXTERNAL
        dsp->dwa_csc_to_linear_half  = dwa_csc_to_linear_half_avx2;
        dsp->dwa_csc_to_linear_float = ff_dwa_csc_to_linear_float_avx2;
#endif
    }
    if (EXTERNAL_AVX512(cpu_flags)) {
#if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
        dsp->reorder_and_predict     = ff_exr_reorder_and_predict_avx512;
        dsp->float_to_half           = ff_exr_float_to_half_avx512;
        dsp->half_to_float           = ff_exr_half_to_float_avx512;
        dsp->dwa_csc_to_linear_half  = dwa_csc_to_linear_half_avx512;
        dsp->dwa_csc_to_linear_float = ff_dwa_csc_to_linear_float_avx512;
#endif
    }
}
