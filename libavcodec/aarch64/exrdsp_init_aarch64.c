/*
 * AArch64 NEON optimized functions for OpenEXR decoder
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

#include "config.h"
#include "libavutil/attributes.h"
#include "libavutil/aarch64/cpu.h"
#include "libavcodec/exrdsp.h"

void ff_reorder_pixels_neon(uint8_t *dst, const uint8_t *src, ptrdiff_t size);
void ff_predictor_neon(uint8_t *src, ptrdiff_t size);
void ff_b44_unpack_block_neon(uint8_t *dst, ptrdiff_t stride, const uint8_t src[14]);
void ff_wav_decode_14_p1_neon(uint16_t *r0, uint16_t *r1, int nx);
void ff_wav_decode_16_p1_neon(uint16_t *r0, uint16_t *r1, int nx);
void ff_wav_decode_14_p2_neon(uint16_t *r0, uint16_t *r1, int nx);
void ff_wav_decode_16_p2_neon(uint16_t *r0, uint16_t *r1, int nx);
void ff_wav_decode_14_ox2_p1_neon(uint16_t *r0, uint16_t *r1, int nx);
void ff_wav_decode_16_ox2_p1_neon(uint16_t *r0, uint16_t *r1, int nx);
void ff_pxr24_half_neon(uint8_t *dst, const uint8_t *hi, const uint8_t *lo, ptrdiff_t width);
void ff_dwa_idct_8x8_neon(float *block, const float coef[7]);
void ff_exr_reorder_and_predict_neon(uint8_t *dst, const uint8_t *src, ptrdiff_t size);
void ff_exr_float_to_half_neon(uint16_t *dst, const float *src, ptrdiff_t n);
void ff_exr_half_to_float_neon(float *dst, const uint16_t *src, ptrdiff_t n);
void ff_dwa_csc_to_linear_float_neon(float *dst_r, float *dst_g, float *dst_b,
                                     const float *y, const float *u, const float *v);
uint64_t ff_dwa_csc_to_linear_half_core_neon(uint16_t *dst_r, uint16_t *dst_g, uint16_t *dst_b,
                                             const float *y, const float *u, const float *v,
                                             uint64_t mask[3], int mode_rne);
int64_t ff_exr_rle_compress_neon(uint8_t *out, int64_t out_size, const uint8_t *in, int64_t in_size);

static void dwa_csc_to_linear_half_neon(uint16_t *dst_r, uint16_t *dst_g, uint16_t *dst_b,
                                        const float *y, const float *u, const float *v,
                                        const struct Float2HalfTables *f2h)
{
    uint64_t mask[3];
    uint64_t any = ff_dwa_csc_to_linear_half_core_neon(dst_r, dst_g, dst_b, y, u, v, mask,
                                                       HAVE_FAST_FLOAT16);
    if (any)
        ff_exr_dwa_csc_to_linear_half_fixup(dst_r, dst_g, dst_b, y, u, v, f2h, mask);
}

av_cold void ff_exrdsp_init_aarch64(ExrDSPContext *c)
{
    int cpu_flags = av_get_cpu_flags();

    if (have_neon(cpu_flags)) {
        c->reorder_pixels          = ff_reorder_pixels_neon;
        c->predictor               = ff_predictor_neon;
        c->b44_unpack_block        = ff_b44_unpack_block_neon;
        c->wav_decode_14_p1        = ff_wav_decode_14_p1_neon;
        c->wav_decode_16_p1        = ff_wav_decode_16_p1_neon;
        c->wav_decode_14_p2        = ff_wav_decode_14_p2_neon;
        c->wav_decode_16_p2        = ff_wav_decode_16_p2_neon;
        c->wav_decode_14_ox2_p1    = ff_wav_decode_14_ox2_p1_neon;
        c->wav_decode_16_ox2_p1    = ff_wav_decode_16_ox2_p1_neon;
        c->pxr24_half              = ff_pxr24_half_neon;
        c->dwa_idct_8x8            = ff_dwa_idct_8x8_neon;
        c->reorder_and_predict     = ff_exr_reorder_and_predict_neon;
        c->float_to_half           = ff_exr_float_to_half_neon;
        c->half_to_float           = ff_exr_half_to_float_neon;
        c->dwa_csc_to_linear_half  = dwa_csc_to_linear_half_neon;
        c->dwa_csc_to_linear_float = ff_dwa_csc_to_linear_float_neon;
        c->rle_compress            = ff_exr_rle_compress_neon;
    }
}
