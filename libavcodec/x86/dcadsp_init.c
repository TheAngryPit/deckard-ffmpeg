/*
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

#include "libavutil/attributes.h"
#include "libavutil/cpu.h"
#include "libavutil/x86/cpu.h"
#include "libavcodec/dcadsp.h"

#define LFE_FIR_FLOAT_FUNC(opt)                                               \
void ff_lfe_fir0_float_##opt(float *pcm_samples, const int32_t *lfe_samples,   \
                             const float *filter_coeff, ptrdiff_t npcmblocks); \
void ff_lfe_fir1_float_##opt(float *pcm_samples, const int32_t *lfe_samples,   \
                             const float *filter_coeff, ptrdiff_t npcmblocks);

LFE_FIR_FLOAT_FUNC(sse2)
LFE_FIR_FLOAT_FUNC(sse3)
LFE_FIR_FLOAT_FUNC(avx)
LFE_FIR_FLOAT_FUNC(fma3)

#if ARCH_X86_64
void ff_lfe_fir_fixed_avx2(int32_t *pcm_samples, const int32_t *lfe_samples,
                           const int32_t *filter_coeff, ptrdiff_t npcmblocks);
void ff_lfe_x96_fixed_avx2(int32_t *dst, const int32_t *src,
                           int32_t *hist, ptrdiff_t len);
void ff_decor_avx2(int32_t *dst, const int32_t *src, int coeff, ptrdiff_t len);
void ff_dmix_sub_avx2(int32_t *dst, const int32_t *src, int coeff, ptrdiff_t len);
void ff_dmix_add_avx2(int32_t *dst, const int32_t *src, int coeff, ptrdiff_t len);
void ff_dmix_scale_avx2(int32_t *dst, int scale, ptrdiff_t len);
void ff_dmix_scale_inv_avx2(int32_t *dst, int scale_inv, ptrdiff_t len);
void ff_dmix_sub_xch_avx2(int32_t *dst1, int32_t *dst2,
                          const int32_t *src, ptrdiff_t len);
void ff_decode_hf_avx2(int32_t **dst, const int32_t *vq_index,
                       const int8_t hf_vq[1024][32], int32_t scale_factors[32][2],
                       ptrdiff_t sb_start, ptrdiff_t sb_end,
                       ptrdiff_t ofs, ptrdiff_t len);
void ff_decode_joint_avx2(int32_t **dst, int32_t **src,
                          const int32_t *scale_factors,
                          ptrdiff_t sb_start, ptrdiff_t sb_end,
                          ptrdiff_t ofs, ptrdiff_t len);
void ff_assemble_freq_bands_avx2(int32_t *dst, int32_t *src0, int32_t *src1,
                                 const int32_t *coeff, ptrdiff_t len);
#endif

av_cold void ff_dcadsp_init_x86(DCADSPContext *s)
{
    int cpu_flags = av_get_cpu_flags();

    if (EXTERNAL_SSE2(cpu_flags))
        s->lfe_fir_float[0] = ff_lfe_fir0_float_sse2;
    if (EXTERNAL_SSE3(cpu_flags))
        s->lfe_fir_float[1] = ff_lfe_fir1_float_sse3;
    if (EXTERNAL_AVX(cpu_flags)) {
        s->lfe_fir_float[0] = ff_lfe_fir0_float_avx;
        s->lfe_fir_float[1] = ff_lfe_fir1_float_avx;
    }
    if (EXTERNAL_FMA3(cpu_flags))
        s->lfe_fir_float[0] = ff_lfe_fir0_float_fma3;
#if ARCH_X86_64
    if (EXTERNAL_AVX2_FAST(cpu_flags)) {
        s->decode_hf           = ff_decode_hf_avx2;
        s->decode_joint        = ff_decode_joint_avx2;
        s->lfe_fir_fixed       = ff_lfe_fir_fixed_avx2;
        s->lfe_x96_fixed       = ff_lfe_x96_fixed_avx2;
        s->decor               = ff_decor_avx2;
        s->dmix_sub_xch        = ff_dmix_sub_xch_avx2;
        s->dmix_sub            = ff_dmix_sub_avx2;
        s->dmix_add            = ff_dmix_add_avx2;
        s->dmix_scale          = ff_dmix_scale_avx2;
        s->dmix_scale_inv      = ff_dmix_scale_inv_avx2;
        s->assemble_freq_bands = ff_assemble_freq_bands_avx2;
    }
#endif
}
