/*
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

#include "config.h"

#include "libavutil/attributes.h"
#include "libavutil/cpu.h"
#include "libavutil/x86/cpu.h"
#include "libavfilter/tonemapdsp.h"

#define DECL_TONEMAP_FNS(opt)                                                           \
void ff_tonemap_hable_##opt(float *dst_r, float *dst_g, float *dst_b,                   \
                            const float *src_r, const float *src_g, const float *src_b, \
                            ptrdiff_t width, const ToneMapParams *p);                   \
void ff_tonemap_mobius_##opt(float *dst_r, float *dst_g, float *dst_b,                  \
                             const float *src_r, const float *src_g, const float *src_b,\
                             ptrdiff_t width, const ToneMapParams *p);                  \
void ff_tonemap_reinhard_##opt(float *dst_r, float *dst_g, float *dst_b,                \
                               const float *src_r, const float *src_g, const float *src_b,\
                               ptrdiff_t width, const ToneMapParams *p);                \
void ff_tonemap_clip_##opt(float *dst_r, float *dst_g, float *dst_b,                    \
                           const float *src_r, const float *src_g, const float *src_b,  \
                           ptrdiff_t width, const ToneMapParams *p);                    \
void ff_tonemap_linear_##opt(float *dst_r, float *dst_g, float *dst_b,                  \
                             const float *src_r, const float *src_g, const float *src_b,\
                             ptrdiff_t width, const ToneMapParams *p)

DECL_TONEMAP_FNS(fma3);
DECL_TONEMAP_FNS(avx512);

av_cold void ff_tonemapdsp_init_x86(ToneMapDSPContext *dsp)
{
#if ARCH_X86_64
    int cpu_flags = av_get_cpu_flags();

#if HAVE_FMA3_EXTERNAL
    if (EXTERNAL_FMA3_FAST(cpu_flags)) {
        dsp->tonemap_hable    = ff_tonemap_hable_fma3;
        dsp->tonemap_mobius   = ff_tonemap_mobius_fma3;
        dsp->tonemap_reinhard = ff_tonemap_reinhard_fma3;
        dsp->tonemap_clip     = ff_tonemap_clip_fma3;
        dsp->tonemap_linear   = ff_tonemap_linear_fma3;
    }
#endif

#if HAVE_AVX512_EXTERNAL
    if (EXTERNAL_AVX512(cpu_flags)) {
        dsp->tonemap_hable    = ff_tonemap_hable_avx512;
        dsp->tonemap_mobius   = ff_tonemap_mobius_avx512;
        dsp->tonemap_reinhard = ff_tonemap_reinhard_avx512;
        dsp->tonemap_clip     = ff_tonemap_clip_avx512;
        dsp->tonemap_linear   = ff_tonemap_linear_avx512;
    }
#endif
#endif /* ARCH_X86_64 */
}
