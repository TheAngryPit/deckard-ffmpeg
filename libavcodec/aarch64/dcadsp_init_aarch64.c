/*
 * AArch64 NEON optimised DCA DSP functions
 * Copyright (c) 2026 Jeongkeun Kim <variety0724@gmail.com>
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
#include "libavutil/cpu.h"
#include "libavutil/aarch64/cpu.h"
#include "libavcodec/dcadsp.h"

void ff_lfe_fir0_float_neon(float *pcm_samples, const int32_t *lfe_samples,
                            const float *filter_coeff, ptrdiff_t npcmblocks);
void ff_lfe_fir1_float_neon(float *pcm_samples, const int32_t *lfe_samples,
                            const float *filter_coeff, ptrdiff_t npcmblocks);
void ff_lfe_fir_fixed_neon(int32_t *pcm_samples, const int32_t *lfe_samples,
                           const int32_t *filter_coeff, ptrdiff_t npcmblocks);
void ff_lfe_x96_fixed_neon(int32_t *dst, const int32_t *src,
                           int32_t *hist, ptrdiff_t len);
void ff_decor_neon(int32_t *dst, const int32_t *src, int coeff, ptrdiff_t len);
void ff_dmix_sub_neon(int32_t *dst, const int32_t *src, int coeff, ptrdiff_t len);
void ff_dmix_add_neon(int32_t *dst, const int32_t *src, int coeff, ptrdiff_t len);
void ff_dmix_scale_neon(int32_t *dst, int scale, ptrdiff_t len);
void ff_dmix_scale_inv_neon(int32_t *dst, int scale_inv, ptrdiff_t len);
void ff_dmix_sub_xch_neon(int32_t *dst1, int32_t *dst2,
                          const int32_t *src, ptrdiff_t len);
void ff_decode_hf_neon(int32_t **dst, const int32_t *vq_index,
                       const int8_t hf_vq[1024][32], int32_t scale_factors[32][2],
                       ptrdiff_t sb_start, ptrdiff_t sb_end,
                       ptrdiff_t ofs, ptrdiff_t len);
void ff_decode_joint_neon(int32_t **dst, int32_t **src,
                          const int32_t *scale_factors,
                          ptrdiff_t sb_start, ptrdiff_t sb_end,
                          ptrdiff_t ofs, ptrdiff_t len);
void ff_assemble_freq_bands_neon(int32_t *dst, int32_t *src0, int32_t *src1,
                                 const int32_t *coeff, ptrdiff_t len);

av_cold void ff_dcadsp_init_aarch64(DCADSPContext *s)
{
    int cpu_flags = av_get_cpu_flags();

    if (have_neon(cpu_flags)) {
        s->decode_hf           = ff_decode_hf_neon;
        s->decode_joint        = ff_decode_joint_neon;
        s->lfe_fir_float[0]    = ff_lfe_fir0_float_neon;
        s->lfe_fir_float[1]    = ff_lfe_fir1_float_neon;
        s->lfe_fir_fixed       = ff_lfe_fir_fixed_neon;
        s->lfe_x96_fixed       = ff_lfe_x96_fixed_neon;
        s->decor               = ff_decor_neon;
        s->dmix_sub_xch        = ff_dmix_sub_xch_neon;
        s->dmix_sub            = ff_dmix_sub_neon;
        s->dmix_add            = ff_dmix_add_neon;
        s->dmix_scale          = ff_dmix_scale_neon;
        s->dmix_scale_inv      = ff_dmix_scale_inv_neon;
        s->assemble_freq_bands = ff_assemble_freq_bands_neon;
    }
}
