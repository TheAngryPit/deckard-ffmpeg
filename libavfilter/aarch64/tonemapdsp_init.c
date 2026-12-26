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
#include "libavutil/aarch64/cpu.h"
#include "libavfilter/tonemapdsp.h"

#define DECL_TONEMAP_NEON_FNS                                                            \
void ff_tonemap_hable_neon(float *dst_r, float *dst_g, float *dst_b,                     \
                           const float *src_r, const float *src_g, const float *src_b,   \
                           ptrdiff_t width, const ToneMapParams *p);                     \
void ff_tonemap_mobius_neon(float *dst_r, float *dst_g, float *dst_b,                    \
                            const float *src_r, const float *src_g, const float *src_b,  \
                            ptrdiff_t width, const ToneMapParams *p);                    \
void ff_tonemap_reinhard_neon(float *dst_r, float *dst_g, float *dst_b,                  \
                              const float *src_r, const float *src_g, const float *src_b,\
                              ptrdiff_t width, const ToneMapParams *p);                  \
void ff_tonemap_clip_neon(float *dst_r, float *dst_g, float *dst_b,                      \
                          const float *src_r, const float *src_g, const float *src_b,    \
                          ptrdiff_t width, const ToneMapParams *p);                      \
void ff_tonemap_linear_neon(float *dst_r, float *dst_g, float *dst_b,                    \
                            const float *src_r, const float *src_g, const float *src_b,  \
                            ptrdiff_t width, const ToneMapParams *p)

DECL_TONEMAP_NEON_FNS;

av_cold void ff_tonemapdsp_init_aarch64(ToneMapDSPContext *dsp)
{
#if HAVE_NEON
    int cpu_flags = av_get_cpu_flags();

    if (have_neon(cpu_flags)) {
        dsp->tonemap_hable    = ff_tonemap_hable_neon;
        dsp->tonemap_mobius   = ff_tonemap_mobius_neon;
        dsp->tonemap_reinhard = ff_tonemap_reinhard_neon;
        dsp->tonemap_clip     = ff_tonemap_clip_neon;
        dsp->tonemap_linear   = ff_tonemap_linear_neon;
    }
#endif
}
