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

#ifndef AVFILTER_TONEMAPDSP_H
#define AVFILTER_TONEMAPDSP_H

#include <stddef.h>

/*
 * Fixed-layout per-frame hoisted parameters for planar float32 tonemapping.
 * Offsets are ABI-stable (8 contiguous floats, 32 bytes total) for direct
 * vector broadcast loads in x86-64 NASM and ARM64 GAS NEON kernels.
 *
 * Operator-specific parameters (p0..p3):
 *   hable:    p0 = 0.14 / hable(peak), p1 = (1.0 / 60.0) / hable(peak)
 *   mobius:   p0 = j, p1 = a, p2 = b, p3 = (b*b + 2*b*j + j*j) / (b - a)
 *   reinhard: p0 = param, p1 = (peak + param) / peak
 *   clip:     p0 = param
 *   linear:   p0 = param / peak
 */
typedef struct ToneMapParams {
    float cr;     /* offset  0 */
    float cg;     /* offset  4 */
    float cb;     /* offset  8 */
    float desat;  /* offset 12 */
    float p0;     /* offset 16 */
    float p1;     /* offset 20 */
    float p2;     /* offset 24 */
    float p3;     /* offset 28 */
} ToneMapParams;

typedef void (*tonemap_row_fn)(float *dst_r, float *dst_g, float *dst_b,
                               const float *src_r, const float *src_g, const float *src_b,
                               ptrdiff_t width, const ToneMapParams *p);

typedef struct ToneMapDSPContext {
    tonemap_row_fn tonemap_hable;
    tonemap_row_fn tonemap_mobius;
    tonemap_row_fn tonemap_reinhard;
    tonemap_row_fn tonemap_clip;
    tonemap_row_fn tonemap_linear;
} ToneMapDSPContext;

void ff_tonemapdsp_init(ToneMapDSPContext *dsp);

/* internal */
void ff_tonemapdsp_init_x86(ToneMapDSPContext *dsp);
void ff_tonemapdsp_init_aarch64(ToneMapDSPContext *dsp);

#endif /* AVFILTER_TONEMAPDSP_H */
