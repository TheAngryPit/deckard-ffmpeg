/*
 * VVC filters DSP
 *
 * Copyright (C) 2024 Zhao Zhili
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

#include "libavutil/cpu.h"
#include "libavutil/mem_internal.h"
#include "libavutil/aarch64/cpu.h"
#include "libavcodec/aarch64/h26x/dsp.h"
#include "libavcodec/vvc/data.h"
#include "libavcodec/vvc/dsp.h"
#include "libavcodec/vvc/dec.h"
#include "libavcodec/vvc/ctu.h"
#include "libavcodec/vvc/intra.h"
#include "libavcodec/vvc/itx_1d.h"

#define BDOF_BLOCK_SIZE         16
#define BDOF_MIN_BLOCK_SIZE     4

void ff_vvc_put_luma_h8_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_h16_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                 const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_h_x16_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                   const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_h8_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_h16_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                 const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_h_x16_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                   const int height, const int8_t *hf, const int8_t *vf, const int width);

void ff_vvc_put_chroma_h8_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                  const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_h16_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                   const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_h_x16_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                     const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_h8_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                  const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_h16_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                   const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_h_x16_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                     const int height, const int8_t *hf, const int8_t *vf, const int width);

void ff_vvc_put_chroma_v4_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                  const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_v8_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                  const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_v16_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                   const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_v_x16_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                     const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_v4_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                  const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_v8_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                  const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_v16_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                   const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_v_x16_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                     const int height, const int8_t *hf, const int8_t *vf, const int width);

void ff_vvc_put_luma_v4_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_v8_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_v16_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                 const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_v_x16_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                   const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_v4_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_v8_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_v16_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                 const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_v_x16_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                   const int height, const int8_t *hf, const int8_t *vf, const int width);

void ff_vvc_put_luma_hv8_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                 const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_hv16_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                  const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_hv_x16_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                    const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_hv8_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                 const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_hv16_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                  const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_hv_x16_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                    const int height, const int8_t *hf, const int8_t *vf, const int width);

void ff_vvc_put_chroma_hv8_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                   const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_hv16_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                    const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_hv_x16_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                      const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_hv8_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                   const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_hv16_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                    const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_hv_x16_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                      const int height, const int8_t *hf, const int8_t *vf, const int width);

void ff_alf_classify_sum_neon(int *sum0, int *sum1, int16_t *grad, uint32_t gshift, uint32_t steps);

#define BIT_DEPTH 8
#include "alf_template.c"
#undef BIT_DEPTH

#define BIT_DEPTH 10
#include "alf_template.c"
#undef BIT_DEPTH

#define BIT_DEPTH 12
#include "alf_template.c"
#undef BIT_DEPTH

int ff_vvc_sad_neon(const int16_t *src0, const int16_t *src1, int dx, int dy,
                    const int block_w, const int block_h);

void ff_vvc_avg_8_neon(uint8_t *dst, ptrdiff_t dst_stride,
                       const int16_t *src0, const int16_t *src1, int width,
                       int height);
void ff_vvc_avg_10_neon(uint8_t *dst, ptrdiff_t dst_stride,
                       const int16_t *src0, const int16_t *src1, int width,
                       int height);
void ff_vvc_avg_12_neon(uint8_t *dst, ptrdiff_t dst_stride,
                        const int16_t *src0, const int16_t *src1, int width,
                        int height);

void ff_vvc_w_avg_8_neon(uint8_t *_dst, ptrdiff_t _dst_stride,
                         const int16_t *src0, const int16_t *src1,
                         int width, int height,
                         uintptr_t w0_w1, uintptr_t offset_shift);
void ff_vvc_w_avg_10_neon(uint8_t *_dst, ptrdiff_t _dst_stride,
                         const int16_t *src0, const int16_t *src1,
                         int width, int height,
                         uintptr_t w0_w1, uintptr_t offset_shift);
void ff_vvc_w_avg_12_neon(uint8_t *_dst, ptrdiff_t _dst_stride,
                          const int16_t *src0, const int16_t *src1,
                          int width, int height,
                          uintptr_t w0_w1, uintptr_t offset_shift);
/* When passing arguments to functions, Apple platforms diverge from the ARM64
 * standard ABI for functions that require passing arguments on the stack. To
 * simplify portability in the assembly function interface, use a different
 * function signature that doesn't require passing arguments on the stack.
 */
#define W_AVG_FUN(bit_depth) \
static void vvc_w_avg_ ## bit_depth(uint8_t *dst, ptrdiff_t dst_stride, \
    const int16_t *src0, const int16_t *src1, int width, int height, \
    int denom, int w0, int w1, int o) \
{ \
    int shift = denom + FFMAX(3, 15 - bit_depth); \
    int offset = (o * (1 << (bit_depth - 8)) + 1) * (1 << (shift - 1)); \
    uintptr_t w0_w1 = ((uintptr_t)w0 << 32) | (uint32_t)w1; \
    uintptr_t offset_shift = ((uintptr_t)offset << 32) | (uint32_t)shift; \
    ff_vvc_w_avg_ ## bit_depth ## _neon(dst, dst_stride, src0, src1, width, height, w0_w1, offset_shift); \
}

W_AVG_FUN(8)
W_AVG_FUN(10)
W_AVG_FUN(12)

#define DMVR_FUN(fn, bd) \
    void ff_vvc_dmvr_ ## fn ## bd ## _neon(int16_t *dst, \
        const uint8_t *_src, ptrdiff_t _src_stride, int height, \
        intptr_t mx, intptr_t my, int width);

DMVR_FUN(, 8)
DMVR_FUN(, 10)
DMVR_FUN(, 12)
DMVR_FUN(h_, 8)
DMVR_FUN(h_, 10)
DMVR_FUN(h_, 12)
DMVR_FUN(v_, 8)
DMVR_FUN(v_, 10)
DMVR_FUN(v_, 12)
DMVR_FUN(hv_, 8)
DMVR_FUN(hv_, 10)
DMVR_FUN(hv_, 12)

#define VVC_PUT_PROTO(name) \
    void ff_vvc_##name##_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride, \
                              const int height, const int8_t *hf, const int8_t *vf, const int width);
#define VVC_PUT_UNI_PROTO(name) \
    void ff_vvc_##name##_neon(uint8_t *_dst, const ptrdiff_t _dst_stride, \
                              const uint8_t *_src, const ptrdiff_t _src_stride, \
                              const int height, const int8_t *hf, const int8_t *vf, const int width);

VVC_PUT_PROTO(put_pixels2_8)
VVC_PUT_PROTO(put_chroma_h2_8)
VVC_PUT_PROTO(put_chroma_v2_8)
VVC_PUT_PROTO(put_chroma_v4_8)
VVC_PUT_PROTO(put_chroma_v8_8)
VVC_PUT_PROTO(put_chroma_v_x16_8)
VVC_PUT_PROTO(put_chroma_hv2_8)

VVC_PUT_UNI_PROTO(put_uni_pixels2_8)
VVC_PUT_UNI_PROTO(put_uni_chroma_h2_8)
VVC_PUT_UNI_PROTO(put_uni_chroma_h4_8)
VVC_PUT_UNI_PROTO(put_uni_chroma_h8_8)
VVC_PUT_UNI_PROTO(put_uni_chroma_h_x16_8)
VVC_PUT_UNI_PROTO(put_uni_chroma_v2_8)
VVC_PUT_UNI_PROTO(put_uni_chroma_v4_8)
VVC_PUT_UNI_PROTO(put_uni_chroma_v8_8)
VVC_PUT_UNI_PROTO(put_uni_chroma_v_x16_8)
VVC_PUT_UNI_PROTO(put_uni_chroma_hv2_8)
VVC_PUT_UNI_PROTO(put_uni_chroma_hv4_8)
VVC_PUT_UNI_PROTO(put_uni_chroma_hv_x8_8)
VVC_PUT_UNI_PROTO(put_uni_luma_v4_8)
VVC_PUT_UNI_PROTO(put_uni_luma_v_x8_8)
VVC_PUT_UNI_PROTO(put_uni_luma_hv4_8)
VVC_PUT_UNI_PROTO(put_uni_luma_hv_x8_8)

VVC_PUT_UNI_PROTO(put_uni_pixels2_16)
VVC_PUT_UNI_PROTO(put_uni_pixels4_16)
VVC_PUT_UNI_PROTO(put_uni_pixels8_16)
VVC_PUT_UNI_PROTO(put_uni_pixels16_16)
VVC_PUT_UNI_PROTO(put_uni_pixels32_16)
VVC_PUT_UNI_PROTO(put_uni_pixels64_16)
VVC_PUT_UNI_PROTO(put_uni_pixels128_16)

#define VVC_INTER_16BPC_PROTOS(bd) \
    VVC_PUT_PROTO(put_pixels2_##bd) \
    VVC_PUT_PROTO(put_pixels4_##bd) \
    VVC_PUT_PROTO(put_pixels8_##bd) \
    VVC_PUT_PROTO(put_pixels16_##bd) \
    VVC_PUT_PROTO(put_pixels32_##bd) \
    VVC_PUT_PROTO(put_pixels64_##bd) \
    VVC_PUT_PROTO(put_pixels128_##bd) \
    VVC_PUT_PROTO(put_luma_h4_##bd) \
    VVC_PUT_PROTO(put_luma_hv4_##bd) \
    VVC_PUT_PROTO(put_chroma_h2_##bd) \
    VVC_PUT_PROTO(put_chroma_h4_##bd) \
    VVC_PUT_PROTO(put_chroma_v2_##bd) \
    VVC_PUT_PROTO(put_chroma_hv2_##bd) \
    VVC_PUT_PROTO(put_chroma_hv4_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_luma_h4_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_luma_h8_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_luma_h_x8_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_luma_v4_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_luma_v_x8_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_luma_hv4_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_luma_hv_x8_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_chroma_h2_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_chroma_h4_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_chroma_h8_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_chroma_h_x8_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_chroma_v2_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_chroma_v4_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_chroma_v_x8_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_chroma_hv2_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_chroma_hv4_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_chroma_hv_x8_##bd)

VVC_INTER_16BPC_PROTOS(10)
VVC_INTER_16BPC_PROTOS(12)

#define APPLY_BDOF_FUNC(bd) \
    void ff_vvc_apply_bdof_ ## bd ## _neon(uint8_t *_dst, ptrdiff_t _dst_stride, \
        const int16_t *_src0, const int16_t *_src1, \
        int block_w, int block_h);

APPLY_BDOF_FUNC(8)
APPLY_BDOF_FUNC(10)
APPLY_BDOF_FUNC(12)

void ff_vvc_pred_v_8_neon(uint8_t *src, const uint8_t *top, const int w, const int h, const ptrdiff_t stride);
void ff_vvc_pred_v_16_neon(uint8_t *src, const uint8_t *top, const int w, const int h, const ptrdiff_t stride);
void ff_vvc_pred_h_8_neon(uint8_t *src, const uint8_t *left, const int w, const int h, const ptrdiff_t stride);
void ff_vvc_pred_h_16_neon(uint8_t *src, const uint8_t *left, const int w, const int h, const ptrdiff_t stride);
void ff_vvc_pred_dc_8_neon(uint8_t *src, const uint8_t *top, const uint8_t *left, const int w, const int h, const ptrdiff_t stride);
void ff_vvc_pred_dc_16_neon(uint8_t *src, const uint8_t *top, const uint8_t *left, const int w, const int h, const ptrdiff_t stride);
void ff_vvc_pred_planar_8_neon(uint8_t *src, const uint8_t *top, const uint8_t *left, const int w, const int h, const ptrdiff_t stride);
void ff_vvc_pred_planar_16_neon(uint8_t *src, const uint8_t *top, const uint8_t *left, const int w, const int h, const ptrdiff_t stride);

void ff_vvc_transpose_8_neon(uint8_t *dst, ptrdiff_t dst_stride, const uint8_t *src, int dst_w, int dst_h);
void ff_vvc_transpose_16_neon(uint8_t *dst, ptrdiff_t dst_stride, const uint8_t *src, int dst_w, int dst_h);
void ff_vvc_pred_pdpc_v_8_neon(uint8_t *src, const uint8_t *left, int w, int h, ptrdiff_t stride, int inv_angle, int nscale);
void ff_vvc_pred_pdpc_v_16_neon(uint8_t *src, const uint8_t *left, int w, int h, ptrdiff_t stride, int inv_angle, int nscale);
void ff_vvc_pred_pdpc_h_8_neon(uint8_t *src, const uint8_t *top, int w, int h, ptrdiff_t stride, int inv_angle, int nscale);
void ff_vvc_pred_pdpc_h_16_neon(uint8_t *src, const uint8_t *top, int w, int h, ptrdiff_t stride, int inv_angle, int nscale);

#define VVC_INTRA_WRAPPERS(bd, bpc, pixtype) \
void ff_vvc_pred_mip_core_##bd##_neon(uint8_t *src, const uint8_t *top, const uint8_t *left, \
                                      int w, int h, ptrdiff_t stride, const uint8_t *matrix, int flags); \
void ff_vvc_pred_angular_v_core_##bd##_neon(uint8_t *dst, const uint8_t *top, int w, int h, \
                                            ptrdiff_t stride, int pos0, int dp, const int8_t *filter_tbl); \
static void vvc_pred_mip_##bd##_neon(uint8_t *src, const uint8_t *top, const uint8_t *left, \
                                     const int w, const int h, const ptrdiff_t stride, \
                                     int mode_id, int is_transposed) \
{ \
    const int size_id = ff_vvc_get_mip_size_id(w, h); \
    const uint8_t *matrix = ff_vvc_get_mip_matrix(size_id, mode_id); \
    ff_vvc_pred_mip_core_##bd##_neon(src, top, left, w, h, stride, matrix, \
                                     size_id | (is_transposed << 2)); \
} \
static void vvc_pred_angular_v_##bd##_neon(uint8_t *src, const uint8_t *top, const uint8_t *left, \
                                           const int w, const int h, const ptrdiff_t stride, \
                                           const int c_idx, const int mode, const int ref_idx, \
                                           const int filter_flag, const int need_pdpc) \
{ \
    const int dp = ff_vvc_intra_pred_angle_derive(mode); \
    const int pos0 = (1 + ref_idx) * dp; \
    const int8_t *filter_tbl = c_idx ? NULL : ff_vvc_intra_luma_filter[filter_flag][0]; \
    if (w < 4) { \
        pixtype *dst = (pixtype *)src; \
        const pixtype *tp = (const pixtype *)top - (1 + ref_idx); \
        int pos = pos0; \
        for (int y = 0; y < h; y++) { \
            const int idx = (pos >> 5) + ref_idx; \
            const int fact = pos & 31; \
            for (int x = 0; x < w; x++) { \
                const pixtype *p = tp + x + idx; \
                if (!fact && (c_idx || !filter_flag)) \
                    dst[x] = p[1]; \
                else if (!c_idx) { \
                    const int8_t *f = ff_vvc_intra_luma_filter[filter_flag][fact]; \
                    dst[x] = av_clip_uintp2((p[0]*f[0] + p[1]*f[1] + p[2]*f[2] + p[3]*f[3] + 32) >> 6, bd); \
                } else \
                    dst[x] = ((32 - fact) * p[1] + fact * p[2] + 16) >> 5; \
            } \
            dst += stride; \
            pos += dp; \
        } \
        return; \
    } \
    ff_vvc_pred_angular_v_core_##bd##_neon(src, top, w, h, stride, pos0, dp, filter_tbl); \
    if (need_pdpc) { \
        const int inv_angle = ff_vvc_intra_inv_angle_derive(dp); \
        const int nscale = ff_vvc_nscale_derive(w, h, mode); \
        ff_vvc_pred_pdpc_v_##bpc##_neon(src, left, w, h, stride, inv_angle, nscale); \
    } \
} \
static void vvc_pred_angular_h_##bd##_neon(uint8_t *src, const uint8_t *top, const uint8_t *left, \
                                           const int w, const int h, const ptrdiff_t stride, \
                                           const int c_idx, const int mode, const int ref_idx, \
                                           const int filter_flag, const int need_pdpc) \
{ \
    const int dp = ff_vvc_intra_pred_angle_derive(mode); \
    const int pos0 = (1 + ref_idx) * dp; \
    if (w < 4 || h < 4) { \
        pixtype *dst = (pixtype *)src; \
        const pixtype *lp = (const pixtype *)left - (1 + ref_idx); \
        for (int y = 0; y < h; y++) { \
            int pos = pos0; \
            for (int x = 0; x < w; x++) { \
                const int idx = (pos >> 5) + ref_idx; \
                const int fact = pos & 31; \
                const pixtype *p = lp + y + idx; \
                if (!fact && (c_idx || !filter_flag)) \
                    dst[x] = p[1]; \
                else if (!c_idx) { \
                    const int8_t *f = ff_vvc_intra_luma_filter[filter_flag][fact]; \
                    dst[x] = av_clip_uintp2((p[0]*f[0] + p[1]*f[1] + p[2]*f[2] + p[3]*f[3] + 32) >> 6, bd); \
                } else \
                    dst[x] = ((32 - fact) * p[1] + fact * p[2] + 16) >> 5; \
                pos += dp; \
            } \
            dst += stride; \
        } \
        return; \
    } \
    { \
        LOCAL_ALIGNED_16(pixtype, tmp, [64 * 64]); \
        const int8_t *filter_tbl = c_idx ? NULL : ff_vvc_intra_luma_filter[filter_flag][0]; \
        ff_vvc_pred_angular_v_core_##bd##_neon((uint8_t *)tmp, left, h, w, h, pos0, dp, filter_tbl); \
        ff_vvc_transpose_##bpc##_neon(src, stride, (const uint8_t *)tmp, w, h); \
        if (need_pdpc) { \
            const int inv_angle = ff_vvc_intra_inv_angle_derive(dp); \
            const int nscale = ff_vvc_nscale_derive(w, h, mode); \
            ff_vvc_pred_pdpc_h_##bpc##_neon(src, top, w, h, stride, inv_angle, nscale); \
        } \
    } \
}

VVC_INTRA_WRAPPERS(8,  8,  uint8_t)
VVC_INTRA_WRAPPERS(10, 16, uint16_t)
VVC_INTRA_WRAPPERS(12, 16, uint16_t)

void ff_vvc_add_residual_8_neon(uint8_t *dst, const int *res, int w, int h, ptrdiff_t stride);
void ff_vvc_add_residual_10_neon(uint8_t *dst, const int *res, int w, int h, ptrdiff_t stride);
void ff_vvc_add_residual_12_neon(uint8_t *dst, const int *res, int w, int h, ptrdiff_t stride);
void ff_vvc_itx_scale_neon(int *coeffs, int count, int shift);

void ff_vvc_itx_matmul_4_neon(int *coeffs, ptrdiff_t step, size_t nz, const int8_t *matrix);
void ff_vvc_itx_matmul_8_neon(int *coeffs, ptrdiff_t step, size_t nz, const int8_t *matrix);
void ff_vvc_itx_matmul_16_neon(int *coeffs, ptrdiff_t step, size_t nz, const int8_t *matrix);
void ff_vvc_itx_matmul_32_neon(int *coeffs, ptrdiff_t step, size_t nz, const int8_t *matrix);

void ff_vvc_inv_dct2_8_neon(int *coeffs, ptrdiff_t step, size_t nz);
void ff_vvc_inv_dct2_16_neon(int *coeffs, ptrdiff_t step, size_t nz);
void ff_vvc_inv_dct2_32_neon(int *coeffs, ptrdiff_t step, size_t nz);
void ff_vvc_inv_dct2_64_neon(int *coeffs, ptrdiff_t step, size_t nz);

void ff_vvc_itx_col_matmul_4_neon(int *coeffs, ptrdiff_t stride, size_t nz, const int8_t *matrix, int shift0, int maxv);
void ff_vvc_itx_col_matmul_8_neon(int *coeffs, ptrdiff_t stride, size_t nz, const int8_t *matrix, int shift0, int maxv);
void ff_vvc_itx_col_matmul_16_neon(int *coeffs, ptrdiff_t stride, size_t nz, const int8_t *matrix, int shift0, int maxv);
void ff_vvc_itx_col_matmul_32_neon(int *coeffs, ptrdiff_t stride, size_t nz, const int8_t *matrix, int shift0, int maxv);
void ff_vvc_itx_col_dct2_4_neon(int *coeffs, ptrdiff_t stride, size_t nz, int shift0, int maxv);
void ff_vvc_itx_col_dct2_8_neon(int *coeffs, ptrdiff_t stride, size_t nz, int shift0, int maxv);
void ff_vvc_itx_col_dct2_16_neon(int *coeffs, ptrdiff_t stride, size_t nz, int shift0, int maxv);
void ff_vvc_itx_col_dct2_32_neon(int *coeffs, ptrdiff_t stride, size_t nz, int shift0, int maxv);
void ff_vvc_itx_col_dct2_64_neon(int *coeffs, ptrdiff_t stride, size_t nz, int shift0, int maxv);

#define ITX_MATMUL_NEON_WRAPPER(type, S) \
static void vvc_inv_##type##_##S##_neon(int *coeffs, ptrdiff_t step, size_t nz) \
{ \
    ff_vvc_itx_matmul_##S##_neon(coeffs, step, nz, &ff_vvc_##type##_##S##x##S[0][0]); \
}

ITX_MATMUL_NEON_WRAPPER(dst7,  4)
ITX_MATMUL_NEON_WRAPPER(dst7,  8)
ITX_MATMUL_NEON_WRAPPER(dst7, 16)
ITX_MATMUL_NEON_WRAPPER(dst7, 32)
ITX_MATMUL_NEON_WRAPPER(dct8,  4)
ITX_MATMUL_NEON_WRAPPER(dct8,  8)
ITX_MATMUL_NEON_WRAPPER(dct8, 16)
ITX_MATMUL_NEON_WRAPPER(dct8, 32)

static void vvc_itx_2d_neon(int *coeffs, const int w, const int h,
    const size_t nzw, const size_t nzh,
    const enum VVCTxType trh, const enum VVCTxType trv,
    const int shift0, const int shift1, const int log2_transform_range)
{
    static void (*const col_dct2[])(int *, ptrdiff_t, size_t, int, int) = {
        ff_vvc_itx_col_dct2_4_neon,  ff_vvc_itx_col_dct2_8_neon,
        ff_vvc_itx_col_dct2_16_neon, ff_vvc_itx_col_dct2_32_neon,
        ff_vvc_itx_col_dct2_64_neon,
    };
    static void (*const col_mm[])(int *, ptrdiff_t, size_t, const int8_t *, int, int) = {
        ff_vvc_itx_col_matmul_4_neon,  ff_vvc_itx_col_matmul_8_neon,
        ff_vvc_itx_col_matmul_16_neon, ff_vvc_itx_col_matmul_32_neon,
    };
    static const int8_t *const dst7_mats[] = {
        &ff_vvc_dst7_4x4[0][0], &ff_vvc_dst7_8x8[0][0],
        &ff_vvc_dst7_16x16[0][0], &ff_vvc_dst7_32x32[0][0],
    };
    static const int8_t *const dct8_mats[] = {
        &ff_vvc_dct8_4x4[0][0], &ff_vvc_dct8_8x8[0][0],
        &ff_vvc_dct8_16x16[0][0], &ff_vvc_dct8_32x32[0][0],
    };
    static vvc_itx_1d_fn const itx_1d_tab[VVC_N_TX_TYPE][VVC_N_TX_SIZE] = {
        [VVC_DCT2] = {
            ff_vvc_inv_dct2_2, ff_vvc_inv_dct2_4, ff_vvc_inv_dct2_8_neon,
            ff_vvc_inv_dct2_16_neon, ff_vvc_inv_dct2_32_neon, ff_vvc_inv_dct2_64_neon,
        },
        [VVC_DST7] = {
            NULL, vvc_inv_dst7_4_neon, vvc_inv_dst7_8_neon,
            vvc_inv_dst7_16_neon, vvc_inv_dst7_32_neon, NULL,
        },
        [VVC_DCT8] = {
            NULL, vvc_inv_dct8_4_neon, vvc_inv_dct8_8_neon,
            vvc_inv_dct8_16_neon, vvc_inv_dct8_32_neon, NULL,
        },
    };
    const int log2_h  = av_log2(h);
    const int log2_w  = av_log2(w);
    const int max_val = (1 << log2_transform_range) - 1;
    const int add0    = 1 << (shift0 - 1);
    size_t x = 0;

    if (h >= 4) {
        const int idx = log2_h - 2;
        if (trv == VVC_DCT2) {
            for (; x + 4 <= nzw; x += 4)
                col_dct2[idx](coeffs + x, w, nzh, shift0, max_val);
        } else {
            const int8_t *mat = (trv == VVC_DST7) ? dst7_mats[idx] : dct8_mats[idx];
            for (; x + 4 <= nzw; x += 4)
                col_mm[idx](coeffs + x, w, nzh, mat, shift0, max_val);
        }
    }
    if (x < nzw) {
        const vvc_itx_1d_fn fn_v = itx_1d_tab[trv][log2_h - 1];
        for (; x < nzw; x++) {
            fn_v(coeffs + x, w, nzh);
            for (int y = 0; y < h; y++) {
                int *p = coeffs + y * w + x;
                *p = av_clip_intp2((*p + add0) >> shift0, log2_transform_range);
            }
        }
    }
    if ((int)nzw < w) {
        for (int y = 0; y < h; y++)
            memset(coeffs + y * w + nzw, 0, sizeof(*coeffs) * (w - nzw));
    }

    {
        const vvc_itx_1d_fn fn_h = itx_1d_tab[trh][log2_w - 1];
        for (int y = 0; y < h; y++)
            fn_h(coeffs + y * w, 1, nzw);
    }
    ff_vvc_itx_scale_neon(coeffs, w * h, shift1);
}

void ff_vvc_lmcs_filter_8_neon(uint8_t *dst, ptrdiff_t dst_stride, int width, int height, const void *lut);
void ff_vvc_lmcs_filter_16_neon(uint8_t *dst, ptrdiff_t dst_stride, int width, int height, const void *lut);

void ff_vvc_alf_recon_coeff_and_clip_8_neon(int16_t *coeff, int16_t *clip, const int *class_idx,
    const int *transpose_idx, int size, const int16_t *coeff_set, const uint8_t *clip_idx_set, const uint8_t *class_to_filt);
void ff_vvc_alf_recon_coeff_and_clip_10_neon(int16_t *coeff, int16_t *clip, const int *class_idx,
    const int *transpose_idx, int size, const int16_t *coeff_set, const uint8_t *clip_idx_set, const uint8_t *class_to_filt);
void ff_vvc_alf_recon_coeff_and_clip_12_neon(int16_t *coeff, int16_t *clip, const int *class_idx,
    const int *transpose_idx, int size, const int16_t *coeff_set, const uint8_t *clip_idx_set, const uint8_t *class_to_filt);

void ff_vvc_alf_filter_cc_row_8_neon(uint8_t *dst, const uint8_t *s0, const uint8_t *s1,
    const uint8_t *s2, const uint8_t *s3, int width, const int16_t *filter, int hs);
void ff_vvc_alf_filter_cc_row_10_neon(uint8_t *dst, const uint8_t *s0, const uint8_t *s1,
    const uint8_t *s2, const uint8_t *s3, int width, const int16_t *filter, int hs);
void ff_vvc_alf_filter_cc_row_12_neon(uint8_t *dst, const uint8_t *s0, const uint8_t *s1,
    const uint8_t *s2, const uint8_t *s3, int width, const int16_t *filter, int hs);

void ff_vvc_put_gpm_8_neon(uint8_t *dst, ptrdiff_t dst_stride, intptr_t dim,
    const int16_t *src0, const int16_t *src1, const uint8_t *weights, intptr_t step_xy);
void ff_vvc_put_gpm_10_neon(uint8_t *dst, ptrdiff_t dst_stride, intptr_t dim,
    const int16_t *src0, const int16_t *src1, const uint8_t *weights, intptr_t step_xy);
void ff_vvc_put_gpm_12_neon(uint8_t *dst, ptrdiff_t dst_stride, intptr_t dim,
    const int16_t *src0, const int16_t *src1, const uint8_t *weights, intptr_t step_xy);

void ff_vvc_apply_prof_neon(int16_t *dst, const int16_t *src, const int16_t *diff_mv_x, const int16_t *diff_mv_y);
void ff_vvc_apply_prof_uni_8_neon(uint8_t *dst, ptrdiff_t dst_stride, const int16_t *src, const int16_t *diff_mv_x, const int16_t *diff_mv_y);
void ff_vvc_apply_prof_uni_10_neon(uint8_t *dst, ptrdiff_t dst_stride, const int16_t *src, const int16_t *diff_mv_x, const int16_t *diff_mv_y);
void ff_vvc_apply_prof_uni_12_neon(uint8_t *dst, ptrdiff_t dst_stride, const int16_t *src, const int16_t *diff_mv_x, const int16_t *diff_mv_y);
void ff_vvc_apply_prof_uni_w_8_neon(uint8_t *dst, ptrdiff_t dst_stride, const int16_t *src, const int16_t *diff_mv_x, const int16_t *diff_mv_y, int64_t wx_ox, int shift);
void ff_vvc_apply_prof_uni_w_10_neon(uint8_t *dst, ptrdiff_t dst_stride, const int16_t *src, const int16_t *diff_mv_x, const int16_t *diff_mv_y, int64_t wx_ox, int shift);
void ff_vvc_apply_prof_uni_w_12_neon(uint8_t *dst, ptrdiff_t dst_stride, const int16_t *src, const int16_t *diff_mv_x, const int16_t *diff_mv_y, int64_t wx_ox, int shift);

void ff_vvc_lf_luma_strong_h_8_neon(uint8_t *pix, ptrdiff_t stride, int tc, int flags);
void ff_vvc_lf_luma_strong_h_16_neon(uint8_t *pix, ptrdiff_t stride, int tc, int flags);
void ff_vvc_lf_luma_strong_v_8_neon(uint8_t *pix, ptrdiff_t stride, int tc, int flags);
void ff_vvc_lf_luma_strong_v_16_neon(uint8_t *pix, ptrdiff_t stride, int tc, int flags);
void ff_vvc_lf_luma_weak_h_8_neon(uint8_t *pix, ptrdiff_t stride, int tc, int flags);
void ff_vvc_lf_luma_weak_h_10_neon(uint8_t *pix, ptrdiff_t stride, int tc, int flags);
void ff_vvc_lf_luma_weak_h_12_neon(uint8_t *pix, ptrdiff_t stride, int tc, int flags);
void ff_vvc_lf_luma_weak_v_8_neon(uint8_t *pix, ptrdiff_t stride, int tc, int flags);
void ff_vvc_lf_luma_weak_v_10_neon(uint8_t *pix, ptrdiff_t stride, int tc, int flags);
void ff_vvc_lf_luma_weak_v_12_neon(uint8_t *pix, ptrdiff_t stride, int tc, int flags);
void ff_vvc_lf_luma_large_h_8_neon(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int mp, int mq);
void ff_vvc_lf_luma_large_h_16_neon(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int mp, int mq);
void ff_vvc_lf_luma_large_v_8_neon(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int mp, int mq);
void ff_vvc_lf_luma_large_v_16_neon(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int mp, int mq);

void ff_vvc_lf_chroma_strong_h_8_neon(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int sz);
void ff_vvc_lf_chroma_strong_h_16_neon(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int sz);
void ff_vvc_lf_chroma_strong_v_8_neon(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int sz);
void ff_vvc_lf_chroma_strong_v_16_neon(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int sz);
void ff_vvc_lf_chroma_weak_h_8_neon(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int sz);
void ff_vvc_lf_chroma_weak_h_10_neon(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int sz);
void ff_vvc_lf_chroma_weak_h_12_neon(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int sz);
void ff_vvc_lf_chroma_weak_v_8_neon(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int sz);
void ff_vvc_lf_chroma_weak_v_10_neon(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int sz);
void ff_vvc_lf_chroma_weak_v_12_neon(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int sz);

#define VVC_TC_SCALE_8(t)  (((t) + 2) >> 2)
#define VVC_TC_SCALE_10(t) (t)
#define VVC_TC_SCALE_12(t) ((t) << 2)

#define VVC_FILTER_NEON_WRAPPERS(bd, bpc, pixtype) \
static void vvc_alf_filter_cc_##bd##_neon(uint8_t *dst, ptrdiff_t dst_stride, \
    const uint8_t *luma, ptrdiff_t luma_stride, int width, int height, \
    int hs, int vs, const int16_t *filter, int vb_pos) \
{ \
    for (int y = 0; y < height; y++) { \
        const int pos = y << vs; \
        if (!vs && (pos == vb_pos || pos == vb_pos + 1)) \
            continue; \
        { \
            const uint8_t *src = luma + (ptrdiff_t)pos * luma_stride; \
            const uint8_t *s0 = src - luma_stride; \
            const uint8_t *s1 = src; \
            const uint8_t *s2 = src + luma_stride; \
            const uint8_t *s3 = src + 2 * luma_stride; \
            if (pos == vb_pos - 2 || pos == vb_pos + 1) \
                s3 = s2; \
            else if (pos == vb_pos - 1 || pos == vb_pos) \
                s3 = s2 = s0 = s1; \
            ff_vvc_alf_filter_cc_row_##bd##_neon(dst + y * dst_stride, \
                                                 s0, s1, s2, s3, \
                                                 width, filter, hs); \
        } \
    } \
} \
\
static void vvc_put_gpm_##bd##_neon(uint8_t *dst, ptrdiff_t dst_stride, \
    int width, int height, const int16_t *src0, const int16_t *src1, \
    const uint8_t *weights, int step_x, int step_y) \
{ \
    const int sx_code      = (step_x == 1) ? 0 : (step_x == 2) ? 1 : \
                             (step_x == -1) ? 2 : 3; \
    const intptr_t dim     = ((intptr_t)height << 16) | width; \
    const intptr_t step_xy = ((intptr_t)step_y << 2) | sx_code; \
    ff_vvc_put_gpm_##bd##_neon(dst, dst_stride, dim, src0, src1, weights, step_xy); \
} \
\
static void vvc_apply_prof_uni_w_##bd##_neon(uint8_t *dst, ptrdiff_t dst_stride, \
    const int16_t *src, const int16_t *diff_mv_x, const int16_t *diff_mv_y, \
    int denom, int wx, int _ox) \
{ \
    const int shift     = denom + FFMAX(2, 14 - bd); \
    const int ox        = _ox * (1 << (bd - 8)); \
    const int64_t wx_ox = ((int64_t)ox << 32) | (uint32_t)wx; \
    ff_vvc_apply_prof_uni_w_##bd##_neon(dst, dst_stride, src, diff_mv_x, diff_mv_y, wx_ox, shift); \
} \
\
static av_always_inline void vvc_lf_luma_##bd##_neon(uint8_t *_pix, \
    ptrdiff_t stride, const int32_t *_beta, const int32_t *_tc, \
    const uint8_t *_no_p, const uint8_t *_no_q, \
    const uint8_t *_max_len_p, const uint8_t *_max_len_q, \
    int hor_ctu_edge, int vertical) \
{ \
    const ptrdiff_t xstride = vertical ? 1 : (stride / (ptrdiff_t)sizeof(pixtype)); \
    const ptrdiff_t ystride = vertical ? (stride / (ptrdiff_t)sizeof(pixtype)) : 1; \
    for (int i = 0; i < 2; i++) { \
        const int tc = VVC_TC_SCALE_##bd(_tc[i]); \
        if (!tc) \
            continue; \
        { \
            pixtype *pix = (pixtype *)_pix + i * 4 * ystride; \
            uint8_t *bpix = (uint8_t *)pix; \
            const int p0  = pix[-1 * xstride], p1 = pix[-2 * xstride], p2 = pix[-3 * xstride]; \
            const int q0  = pix[ 0 * xstride], q1 = pix[ 1 * xstride], q2 = pix[ 2 * xstride]; \
            const int tp0 = pix[-1 * xstride + 3 * ystride], tp1 = pix[-2 * xstride + 3 * ystride], tp2 = pix[-3 * xstride + 3 * ystride]; \
            const int tq0 = pix[ 0 * xstride + 3 * ystride], tq1 = pix[ 1 * xstride + 3 * ystride], tq2 = pix[ 2 * xstride + 3 * ystride]; \
            const int dp0 = abs(p2 - 2 * p1 + p0); \
            const int dq0 = abs(q2 - 2 * q1 + q0); \
            const int dp3 = abs(tp2 - 2 * tp1 + tp0); \
            const int dq3 = abs(tq2 - 2 * tq1 + tq0); \
            const int d0  = dp0 + dq0; \
            const int d3  = dp3 + dq3; \
            const int tc25 = (tc * 5 + 1) >> 1; \
            const int no_p = _no_p[i], no_q = _no_q[i]; \
            int max_len_p = _max_len_p[i], max_len_q = _max_len_q[i]; \
            const int large_p = (max_len_p > 3 && !hor_ctu_edge); \
            const int large_q = (max_len_q > 3); \
            const int beta   = _beta[i] << (bd - 8); \
            const int beta_3 = beta >> 3; \
            const int beta_2 = beta >> 2; \
            const int base_flags = (no_p ? 1 : 0) | (no_q ? 2 : 0); \
\
            if (large_p || large_q) { \
                const int dp0l = large_p ? ((dp0 + abs(pix[-6*xstride] - 2*pix[-5*xstride] + pix[-4*xstride]) + 1) >> 1) : dp0; \
                const int dq0l = large_q ? ((dq0 + abs(pix[ 5*xstride] - 2*pix[ 4*xstride] + pix[ 3*xstride]) + 1) >> 1) : dq0; \
                const int dp3l = large_p ? ((dp3 + abs(pix[-6*xstride + 3*ystride] - 2*pix[-5*xstride + 3*ystride] + pix[-4*xstride + 3*ystride]) + 1) >> 1) : dp3; \
                const int dq3l = large_q ? ((dq3 + abs(pix[ 5*xstride + 3*ystride] - 2*pix[ 4*xstride + 3*ystride] + pix[ 3*xstride + 3*ystride]) + 1) >> 1) : dq3; \
                const int d0l  = dp0l + dq0l; \
                const int d3l  = dp3l + dq3l; \
                const int beta53 = (beta * 3) >> 5; \
                const int beta_4 = beta >> 4; \
                max_len_p = large_p ? max_len_p : 3; \
                max_len_q = large_q ? max_len_q : 3; \
                if (d0l + d3l < beta) { \
                    const int p3  = pix[-4 * xstride], q3  = pix[3 * xstride]; \
                    const int tp3 = pix[-4 * xstride + 3 * ystride], tq3 = pix[3 * xstride + 3 * ystride]; \
                    const int sp0l = abs(p3 - p0) + (max_len_p == 7 ? abs(pix[-8*xstride] - pix[-7*xstride] - pix[-6*xstride] + pix[-5*xstride]) : 0); \
                    const int sq0l = abs(q0 - q3) + (max_len_q == 7 ? abs(pix[ 4*xstride] - pix[ 5*xstride] - pix[ 6*xstride] + pix[ 7*xstride]) : 0); \
                    const int sp3l = abs(tp3 - tp0) + (max_len_p == 7 ? abs(pix[-8*xstride + 3*ystride] - pix[-7*xstride + 3*ystride] - pix[-6*xstride + 3*ystride] + pix[-5*xstride + 3*ystride]) : 0); \
                    const int sq3l = abs(tq0 - tq3) + (max_len_q == 7 ? abs(pix[ 4*xstride + 3*ystride] - pix[ 5*xstride + 3*ystride] - pix[ 6*xstride + 3*ystride] + pix[ 7*xstride + 3*ystride]) : 0); \
                    const int sp0 = large_p ? ((sp0l + abs(p3  - pix[(-max_len_p - 1)*xstride]) + 1) >> 1) : sp0l; \
                    const int sp3 = large_p ? ((sp3l + abs(tp3 - pix[(-max_len_p - 1)*xstride + 3*ystride]) + 1) >> 1) : sp3l; \
                    const int sq0 = large_q ? ((sq0l + abs(q3  - pix[max_len_q*xstride]) + 1) >> 1) : sq0l; \
                    const int sq3 = large_q ? ((sq3l + abs(tq3 - pix[max_len_q*xstride + 3*ystride]) + 1) >> 1) : sq3l; \
                    if (sp0 + sq0 < beta53 && abs(p0 - q0) < tc25 && \
                        sp3 + sq3 < beta53 && abs(tp0 - tq0) < tc25 && \
                        (d0l << 1) < beta_4 && (d3l << 1) < beta_4) { \
                        if (vertical) \
                            ff_vvc_lf_luma_large_v_##bpc##_neon(bpix, stride, tc, base_flags, max_len_p, max_len_q); \
                        else \
                            ff_vvc_lf_luma_large_h_##bpc##_neon(bpix, stride, tc, base_flags, max_len_p, max_len_q); \
                        continue; \
                    } \
                } \
            } \
            if (d0 + d3 < beta) { \
                if (max_len_p > 2 && max_len_q > 2 && \
                    abs(pix[-4*xstride] - p0) + abs(pix[3*xstride] - q0) < beta_3 && abs(p0 - q0) < tc25 && \
                    abs(pix[-4*xstride + 3*ystride] - tp0) + abs(pix[3*xstride + 3*ystride] - tq0) < beta_3 && abs(tp0 - tq0) < tc25 && \
                    (d0 << 1) < beta_2 && (d3 << 1) < beta_2) { \
                    if (vertical) \
                        ff_vvc_lf_luma_strong_v_##bpc##_neon(bpix, stride, tc, base_flags); \
                    else \
                        ff_vvc_lf_luma_strong_h_##bpc##_neon(bpix, stride, tc, base_flags); \
                } else { \
                    int wflags = base_flags; \
                    if (max_len_p > 1 && max_len_q > 1) { \
                        if (dp0 + dp3 < ((beta + (beta >> 1)) >> 3)) \
                            wflags |= 4; \
                        if (dq0 + dq3 < ((beta + (beta >> 1)) >> 3)) \
                            wflags |= 8; \
                    } \
                    if (vertical) \
                        ff_vvc_lf_luma_weak_v_##bd##_neon(bpix, stride, tc, wflags); \
                    else \
                        ff_vvc_lf_luma_weak_h_##bd##_neon(bpix, stride, tc, wflags); \
                } \
            } \
        } \
    } \
} \
\
static void vvc_h_lf_luma_##bd##_neon(uint8_t *pix, ptrdiff_t stride, \
    const int32_t *beta, const int32_t *tc, const uint8_t *no_p, const uint8_t *no_q, \
    const uint8_t *max_len_p, const uint8_t *max_len_q, int hor_ctu_edge) \
{ \
    vvc_lf_luma_##bd##_neon(pix, stride, beta, tc, no_p, no_q, max_len_p, max_len_q, hor_ctu_edge, 0); \
} \
\
static void vvc_v_lf_luma_##bd##_neon(uint8_t *pix, ptrdiff_t stride, \
    const int32_t *beta, const int32_t *tc, const uint8_t *no_p, const uint8_t *no_q, \
    const uint8_t *max_len_p, const uint8_t *max_len_q, int hor_ctu_edge) \
{ \
    vvc_lf_luma_##bd##_neon(pix, stride, beta, tc, no_p, no_q, max_len_p, max_len_q, hor_ctu_edge, 1); \
} \
\
static av_always_inline void vvc_lf_chroma_##bd##_neon(uint8_t *_pix, \
    ptrdiff_t stride, const int32_t *_beta, const int32_t *_tc, \
    const uint8_t *_no_p, const uint8_t *_no_q, \
    const uint8_t *_max_len_p, const uint8_t *_max_len_q, \
    int shift, int vertical) \
{ \
    const ptrdiff_t xstride = vertical ? 1 : (stride / (ptrdiff_t)sizeof(pixtype)); \
    const ptrdiff_t ystride = vertical ? (stride / (ptrdiff_t)sizeof(pixtype)) : 1; \
    const int size = shift ? 2 : 4; \
    const int end  = 8 / size; \
    const ptrdiff_t nstep = shift ? ystride : 3 * ystride; \
    for (int i = 0; i < end; i++) { \
        const int tc = VVC_TC_SCALE_##bd(_tc[i]); \
        if (!tc) \
            continue; \
        { \
            uint8_t max_len_p = _max_len_p[i], max_len_q = _max_len_q[i]; \
            if (!max_len_p || !max_len_q) \
                continue; \
            { \
                pixtype *pix  = (pixtype *)_pix + i * size * ystride; \
                uint8_t *bpix = (uint8_t *)pix; \
                const int base_flags = (_no_p[i] ? 1 : 0) | (_no_q[i] ? 2 : 0); \
                if (max_len_q == 3) { \
                    const int beta   = _beta[i] << (bd - 8); \
                    const int beta_3 = beta >> 3; \
                    const int beta_2 = beta >> 2; \
                    const int tc25   = (tc * 5 + 1) >> 1; \
                    const int p1 = pix[-2*xstride], p0 = pix[-1*xstride]; \
                    const int q0 = pix[ 0*xstride], q1 = pix[ 1*xstride], q2 = pix[2*xstride]; \
                    const int p2 = (max_len_p == 1) ? p1 : pix[-3*xstride]; \
                    const int p3 = (max_len_p == 1) ? p1 : pix[-4*xstride]; \
                    const int p1n = pix[-2*xstride + nstep], p0n = pix[-1*xstride + nstep]; \
                    const int p2n = (max_len_p == 1) ? p1n : pix[-3*xstride + nstep]; \
                    const int q0n = pix[0*xstride + nstep], q1n = pix[1*xstride + nstep], q2n = pix[2*xstride + nstep]; \
                    const int d0 = abs(p2 - 2*p1 + p0) + abs(q2 - 2*q1 + q0); \
                    const int d1 = abs(p2n - 2*p1n + p0n) + abs(q2n - 2*q1n + q0n); \
                    if (d0 + d1 < beta) { \
                        const int p3n = (max_len_p == 1) ? p1n : pix[-4*xstride + nstep]; \
                        const int q3n = pix[3*xstride + nstep]; \
                        const int dsam0 = (d0 << 1) < beta_2 && (abs(p3 - p0) + abs(q0 - pix[3*xstride]) < beta_3) && abs(p0 - q0) < tc25; \
                        const int dsam1 = (d1 << 1) < beta_2 && (abs(p3n - p0n) + abs(q0n - q3n) < beta_3) && abs(p0n - q0n) < tc25; \
                        if (!dsam0 || !dsam1) \
                            max_len_p = max_len_q = 1; \
                    } else { \
                        max_len_p = max_len_q = 1; \
                    } \
                } \
                if (max_len_q == 3) { \
                    const int sflags = base_flags | (max_len_p == 3 ? 0 : 4); \
                    if (vertical) \
                        ff_vvc_lf_chroma_strong_v_##bpc##_neon(bpix, stride, tc, sflags, size); \
                    else \
                        ff_vvc_lf_chroma_strong_h_##bpc##_neon(bpix, stride, tc, sflags, size); \
                } else { \
                    if (vertical) \
                        ff_vvc_lf_chroma_weak_v_##bd##_neon(bpix, stride, tc, base_flags, size); \
                    else \
                        ff_vvc_lf_chroma_weak_h_##bd##_neon(bpix, stride, tc, base_flags, size); \
                } \
            } \
        } \
    } \
} \
\
static void vvc_h_lf_chroma_##bd##_neon(uint8_t *pix, ptrdiff_t stride, \
    const int32_t *beta, const int32_t *tc, const uint8_t *no_p, const uint8_t *no_q, \
    const uint8_t *max_len_p, const uint8_t *max_len_q, int shift) \
{ \
    vvc_lf_chroma_##bd##_neon(pix, stride, beta, tc, no_p, no_q, max_len_p, max_len_q, shift, 0); \
} \
\
static void vvc_v_lf_chroma_##bd##_neon(uint8_t *pix, ptrdiff_t stride, \
    const int32_t *beta, const int32_t *tc, const uint8_t *no_p, const uint8_t *no_q, \
    const uint8_t *max_len_p, const uint8_t *max_len_q, int shift) \
{ \
    vvc_lf_chroma_##bd##_neon(pix, stride, beta, tc, no_p, no_q, max_len_p, max_len_q, shift, 1); \
}

VVC_FILTER_NEON_WRAPPERS( 8,  8, uint8_t)
VVC_FILTER_NEON_WRAPPERS(10, 16, uint16_t)
VVC_FILTER_NEON_WRAPPERS(12, 16, uint16_t)

void ff_vvc_dsp_init_aarch64(VVCDSPContext *const c, const int bd)
{
    int cpu_flags = av_get_cpu_flags();
    if (!have_neon(cpu_flags))
        return;

    if (bd == 8) {
        c->inter.put[0][1][0][0] = ff_vvc_put_pel_pixels4_8_neon;
        c->inter.put[0][2][0][0] = ff_vvc_put_pel_pixels8_8_neon;
        c->inter.put[0][3][0][0] = ff_vvc_put_pel_pixels16_8_neon;
        c->inter.put[0][4][0][0] = ff_vvc_put_pel_pixels32_8_neon;
        c->inter.put[0][5][0][0] = ff_vvc_put_pel_pixels64_8_neon;
        c->inter.put[0][6][0][0] = ff_vvc_put_pel_pixels128_8_neon;

        c->inter.put[0][1][0][1] = ff_vvc_put_qpel_h4_8_neon;
        c->inter.put[0][2][0][1] = ff_vvc_put_qpel_h8_8_neon;
        c->inter.put[0][3][0][1] = ff_vvc_put_qpel_h16_8_neon;
        c->inter.put[0][4][0][1] =
        c->inter.put[0][5][0][1] =
        c->inter.put[0][6][0][1] = ff_vvc_put_qpel_h32_8_neon;

        c->inter.put[0][1][1][0] = ff_vvc_put_qpel_v4_8_neon;
        c->inter.put[0][2][1][0] =
        c->inter.put[0][3][1][0] =
        c->inter.put[0][4][1][0] =
        c->inter.put[0][5][1][0] =
        c->inter.put[0][6][1][0] = ff_vvc_put_qpel_v8_8_neon;

        c->inter.put[0][1][1][1] = ff_vvc_put_qpel_hv4_8_neon;
        c->inter.put[0][2][1][1] = ff_vvc_put_qpel_hv8_8_neon;
        c->inter.put[0][3][1][1] = ff_vvc_put_qpel_hv16_8_neon;
        c->inter.put[0][4][1][1] = ff_vvc_put_qpel_hv32_8_neon;
        c->inter.put[0][5][1][1] = ff_vvc_put_qpel_hv64_8_neon;
        c->inter.put[0][6][1][1] = ff_vvc_put_qpel_hv128_8_neon;

        c->inter.put[1][0][0][0] = ff_vvc_put_pixels2_8_neon;
        c->inter.put[1][1][0][0] = ff_vvc_put_pel_pixels4_8_neon;
        c->inter.put[1][2][0][0] = ff_vvc_put_pel_pixels8_8_neon;
        c->inter.put[1][3][0][0] = ff_vvc_put_pel_pixels16_8_neon;
        c->inter.put[1][4][0][0] = ff_vvc_put_pel_pixels32_8_neon;
        c->inter.put[1][5][0][0] = ff_vvc_put_pel_pixels64_8_neon;
        c->inter.put[1][6][0][0] = ff_vvc_put_pel_pixels128_8_neon;

        c->inter.put[1][0][0][1] = ff_vvc_put_chroma_h2_8_neon;
        c->inter.put[1][1][0][1] = ff_vvc_put_epel_h4_8_neon;
        c->inter.put[1][2][0][1] = ff_vvc_put_epel_h8_8_neon;
        c->inter.put[1][3][0][1] = ff_vvc_put_epel_h16_8_neon;
        c->inter.put[1][4][0][1] =
        c->inter.put[1][5][0][1] =
        c->inter.put[1][6][0][1] = ff_vvc_put_epel_h32_8_neon;

        c->inter.put[1][0][1][0] = ff_vvc_put_chroma_v2_8_neon;
        c->inter.put[1][1][1][0] = ff_vvc_put_chroma_v4_8_neon;
        c->inter.put[1][2][1][0] = ff_vvc_put_chroma_v8_8_neon;
        c->inter.put[1][3][1][0] =
        c->inter.put[1][4][1][0] =
        c->inter.put[1][5][1][0] =
        c->inter.put[1][6][1][0] = ff_vvc_put_chroma_v_x16_8_neon;

        c->inter.put[1][0][1][1] = ff_vvc_put_chroma_hv2_8_neon;
        c->inter.put[1][1][1][1] = ff_vvc_put_epel_hv4_8_neon;
        c->inter.put[1][2][1][1] = ff_vvc_put_epel_hv8_8_neon;
        c->inter.put[1][3][1][1] = ff_vvc_put_epel_hv16_8_neon;
        c->inter.put[1][4][1][1] = ff_vvc_put_epel_hv32_8_neon;
        c->inter.put[1][5][1][1] = ff_vvc_put_epel_hv64_8_neon;
        c->inter.put[1][6][1][1] = ff_vvc_put_epel_hv128_8_neon;

        c->inter.put_uni[0][1][0][0] = ff_vvc_put_pel_uni_pixels4_8_neon;
        c->inter.put_uni[0][2][0][0] = ff_vvc_put_pel_uni_pixels8_8_neon;
        c->inter.put_uni[0][3][0][0] = ff_vvc_put_pel_uni_pixels16_8_neon;
        c->inter.put_uni[0][4][0][0] = ff_vvc_put_pel_uni_pixels32_8_neon;
        c->inter.put_uni[0][5][0][0] = ff_vvc_put_pel_uni_pixels64_8_neon;
        c->inter.put_uni[0][6][0][0] = ff_vvc_put_pel_uni_pixels128_8_neon;

        c->inter.put_uni[0][1][0][1] = ff_vvc_put_qpel_uni_h4_8_neon;
        c->inter.put_uni[0][2][0][1] = ff_vvc_put_qpel_uni_h8_8_neon;
        c->inter.put_uni[0][3][0][1] = ff_vvc_put_qpel_uni_h16_8_neon;
        c->inter.put_uni[0][4][0][1] =
        c->inter.put_uni[0][5][0][1] =
        c->inter.put_uni[0][6][0][1] = ff_vvc_put_qpel_uni_h32_8_neon;

        c->inter.put_uni[0][1][1][0] = ff_vvc_put_uni_luma_v4_8_neon;
        c->inter.put_uni[0][2][1][0] =
        c->inter.put_uni[0][3][1][0] =
        c->inter.put_uni[0][4][1][0] =
        c->inter.put_uni[0][5][1][0] =
        c->inter.put_uni[0][6][1][0] = ff_vvc_put_uni_luma_v_x8_8_neon;

        c->inter.put_uni[0][1][1][1] = ff_vvc_put_uni_luma_hv4_8_neon;
        c->inter.put_uni[0][2][1][1] =
        c->inter.put_uni[0][3][1][1] =
        c->inter.put_uni[0][4][1][1] =
        c->inter.put_uni[0][5][1][1] =
        c->inter.put_uni[0][6][1][1] = ff_vvc_put_uni_luma_hv_x8_8_neon;

        c->inter.put_uni[1][0][0][0] = ff_vvc_put_uni_pixels2_8_neon;
        c->inter.put_uni[1][1][0][0] = ff_vvc_put_pel_uni_pixels4_8_neon;
        c->inter.put_uni[1][2][0][0] = ff_vvc_put_pel_uni_pixels8_8_neon;
        c->inter.put_uni[1][3][0][0] = ff_vvc_put_pel_uni_pixels16_8_neon;
        c->inter.put_uni[1][4][0][0] = ff_vvc_put_pel_uni_pixels32_8_neon;
        c->inter.put_uni[1][5][0][0] = ff_vvc_put_pel_uni_pixels64_8_neon;
        c->inter.put_uni[1][6][0][0] = ff_vvc_put_pel_uni_pixels128_8_neon;

        c->inter.put_uni[1][0][0][1] = ff_vvc_put_uni_chroma_h2_8_neon;
        c->inter.put_uni[1][1][0][1] = ff_vvc_put_uni_chroma_h4_8_neon;
        c->inter.put_uni[1][2][0][1] = ff_vvc_put_uni_chroma_h8_8_neon;
        c->inter.put_uni[1][3][0][1] =
        c->inter.put_uni[1][4][0][1] =
        c->inter.put_uni[1][5][0][1] =
        c->inter.put_uni[1][6][0][1] = ff_vvc_put_uni_chroma_h_x16_8_neon;

        c->inter.put_uni[1][0][1][0] = ff_vvc_put_uni_chroma_v2_8_neon;
        c->inter.put_uni[1][1][1][0] = ff_vvc_put_uni_chroma_v4_8_neon;
        c->inter.put_uni[1][2][1][0] = ff_vvc_put_uni_chroma_v8_8_neon;
        c->inter.put_uni[1][3][1][0] =
        c->inter.put_uni[1][4][1][0] =
        c->inter.put_uni[1][5][1][0] =
        c->inter.put_uni[1][6][1][0] = ff_vvc_put_uni_chroma_v_x16_8_neon;

        c->inter.put_uni[1][0][1][1] = ff_vvc_put_uni_chroma_hv2_8_neon;
        c->inter.put_uni[1][1][1][1] = ff_vvc_put_uni_chroma_hv4_8_neon;
        c->inter.put_uni[1][2][1][1] =
        c->inter.put_uni[1][3][1][1] =
        c->inter.put_uni[1][4][1][1] =
        c->inter.put_uni[1][5][1][1] =
        c->inter.put_uni[1][6][1][1] = ff_vvc_put_uni_chroma_hv_x8_8_neon;

        c->inter.put_uni_w[0][1][0][0] = ff_vvc_put_pel_uni_w_pixels4_8_neon;
        c->inter.put_uni_w[0][2][0][0] = ff_vvc_put_pel_uni_w_pixels8_8_neon;
        c->inter.put_uni_w[0][3][0][0] = ff_vvc_put_pel_uni_w_pixels16_8_neon;
        c->inter.put_uni_w[0][4][0][0] = ff_vvc_put_pel_uni_w_pixels32_8_neon;
        c->inter.put_uni_w[0][5][0][0] = ff_vvc_put_pel_uni_w_pixels64_8_neon;
        c->inter.put_uni_w[0][6][0][0] = ff_vvc_put_pel_uni_w_pixels128_8_neon;

        c->inter.avg = ff_vvc_avg_8_neon;
        c->inter.w_avg = vvc_w_avg_8;
        c->inter.dmvr[0][0] = ff_vvc_dmvr_8_neon;
        c->inter.dmvr[0][1] = ff_vvc_dmvr_h_8_neon;
        c->inter.dmvr[1][0] = ff_vvc_dmvr_v_8_neon;
        c->inter.dmvr[1][1] = ff_vvc_dmvr_hv_8_neon;
        c->inter.apply_bdof = ff_vvc_apply_bdof_8_neon;

        c->sao.band_filter[0] = ff_h26x_sao_band_filter_8x8_8_neon;
        for (int i = 1; i < FF_ARRAY_ELEMS(c->sao.band_filter); i++)
            c->sao.band_filter[i] = ff_h26x_sao_band_filter_16x16_8_neon;
        c->sao.edge_filter[0] = ff_vvc_sao_edge_filter_8x8_8_neon;
        for (int i = 1; i < FF_ARRAY_ELEMS(c->sao.edge_filter); i++)
            c->sao.edge_filter[i] = ff_vvc_sao_edge_filter_16x16_8_neon;
        c->alf.filter[LUMA] = alf_filter_luma_8_neon;
        c->alf.filter[CHROMA] = alf_filter_chroma_8_neon;
        c->alf.classify = alf_classify_8_neon;

        c->intra.pred_v         = ff_vvc_pred_v_8_neon;
        c->intra.pred_h         = ff_vvc_pred_h_8_neon;
        c->intra.pred_dc        = ff_vvc_pred_dc_8_neon;
        c->intra.pred_planar    = ff_vvc_pred_planar_8_neon;
        c->intra.pred_mip       = vvc_pred_mip_8_neon;
        c->intra.pred_angular_v = vvc_pred_angular_v_8_neon;
        c->intra.pred_angular_h = vvc_pred_angular_h_8_neon;
        c->itx.add_residual     = ff_vvc_add_residual_8_neon;
        c->lmcs.filter          = ff_vvc_lmcs_filter_8_neon;
        c->alf.recon_coeff_and_clip = ff_vvc_alf_recon_coeff_and_clip_8_neon;
        c->alf.filter_cc        = vvc_alf_filter_cc_8_neon;
        c->inter.put_gpm        = vvc_put_gpm_8_neon;
        c->inter.apply_prof     = ff_vvc_apply_prof_neon;
        c->inter.apply_prof_uni = ff_vvc_apply_prof_uni_8_neon;
        c->inter.apply_prof_uni_w = vvc_apply_prof_uni_w_8_neon;
        c->lf.filter_luma[0]    = vvc_h_lf_luma_8_neon;
        c->lf.filter_luma[1]    = vvc_v_lf_luma_8_neon;
        c->lf.filter_chroma[0]  = vvc_h_lf_chroma_8_neon;
        c->lf.filter_chroma[1]  = vvc_v_lf_chroma_8_neon;

        if (have_i8mm(cpu_flags)) {
            c->inter.put[0][1][0][1] = ff_vvc_put_qpel_h4_8_neon_i8mm;
            c->inter.put[0][2][0][1] = ff_vvc_put_qpel_h8_8_neon_i8mm;
            c->inter.put[0][3][0][1] = ff_vvc_put_qpel_h16_8_neon_i8mm;
            c->inter.put[0][4][0][1] = ff_vvc_put_qpel_h32_8_neon_i8mm;
            c->inter.put[0][5][0][1] = ff_vvc_put_qpel_h64_8_neon_i8mm;
            c->inter.put[0][6][0][1] = ff_vvc_put_qpel_h128_8_neon_i8mm;

            c->inter.put[0][1][1][1] = ff_vvc_put_qpel_hv4_8_neon_i8mm;
            c->inter.put[0][2][1][1] = ff_vvc_put_qpel_hv8_8_neon_i8mm;
            c->inter.put[0][3][1][1] = ff_vvc_put_qpel_hv16_8_neon_i8mm;
            c->inter.put[0][4][1][1] = ff_vvc_put_qpel_hv32_8_neon_i8mm;
            c->inter.put[0][5][1][1] = ff_vvc_put_qpel_hv64_8_neon_i8mm;
            c->inter.put[0][6][1][1] = ff_vvc_put_qpel_hv128_8_neon_i8mm;

            c->inter.put[1][1][0][1] = ff_vvc_put_epel_h4_8_neon_i8mm;
            c->inter.put[1][2][0][1] = ff_vvc_put_epel_h8_8_neon_i8mm;
            c->inter.put[1][3][0][1] = ff_vvc_put_epel_h16_8_neon_i8mm;
            c->inter.put[1][4][0][1] = ff_vvc_put_epel_h32_8_neon_i8mm;
            c->inter.put[1][5][0][1] = ff_vvc_put_epel_h64_8_neon_i8mm;
            c->inter.put[1][6][0][1] = ff_vvc_put_epel_h128_8_neon_i8mm;

            c->inter.put[1][1][1][1] = ff_vvc_put_epel_hv4_8_neon_i8mm;
            c->inter.put[1][2][1][1] = ff_vvc_put_epel_hv8_8_neon_i8mm;
            c->inter.put[1][3][1][1] = ff_vvc_put_epel_hv16_8_neon_i8mm;
            c->inter.put[1][4][1][1] = ff_vvc_put_epel_hv32_8_neon_i8mm;
            c->inter.put[1][5][1][1] = ff_vvc_put_epel_hv64_8_neon_i8mm;
            c->inter.put[1][6][1][1] = ff_vvc_put_epel_hv128_8_neon_i8mm;
        }
        if (have_sme2(cpu_flags) && have_sme_i16i64(cpu_flags)) {
            c->alf.filter[LUMA] = alf_filter_luma_8_sme2;
        }
    } else if (bd == 10) {
        c->inter.avg = ff_vvc_avg_10_neon;
        c->inter.w_avg = vvc_w_avg_10;
        c->inter.dmvr[0][0] = ff_vvc_dmvr_10_neon;
        c->inter.dmvr[0][1] = ff_vvc_dmvr_h_10_neon;
        c->inter.dmvr[1][0] = ff_vvc_dmvr_v_10_neon;
        c->inter.dmvr[1][1] = ff_vvc_dmvr_hv_10_neon;
        c->inter.apply_bdof = ff_vvc_apply_bdof_10_neon;

        c->inter.put[0][1][0][0] = ff_vvc_put_pixels4_10_neon;
        c->inter.put[0][2][0][0] = ff_vvc_put_pixels8_10_neon;
        c->inter.put[0][3][0][0] = ff_vvc_put_pixels16_10_neon;
        c->inter.put[0][4][0][0] = ff_vvc_put_pixels32_10_neon;
        c->inter.put[0][5][0][0] = ff_vvc_put_pixels64_10_neon;
        c->inter.put[0][6][0][0] = ff_vvc_put_pixels128_10_neon;

        c->inter.put[1][0][0][0] = ff_vvc_put_pixels2_10_neon;
        c->inter.put[1][1][0][0] = ff_vvc_put_pixels4_10_neon;
        c->inter.put[1][2][0][0] = ff_vvc_put_pixels8_10_neon;
        c->inter.put[1][3][0][0] = ff_vvc_put_pixels16_10_neon;
        c->inter.put[1][4][0][0] = ff_vvc_put_pixels32_10_neon;
        c->inter.put[1][5][0][0] = ff_vvc_put_pixels64_10_neon;
        c->inter.put[1][6][0][0] = ff_vvc_put_pixels128_10_neon;

        c->inter.put[1][0][0][1] = ff_vvc_put_chroma_h2_10_neon;
        c->inter.put[1][1][0][1] = ff_vvc_put_chroma_h4_10_neon;
        c->inter.put[1][2][0][1] = ff_vvc_put_chroma_h8_10_neon;
        c->inter.put[1][3][0][1] = ff_vvc_put_chroma_h16_10_neon;
        c->inter.put[1][4][0][1] =
        c->inter.put[1][5][0][1] =
        c->inter.put[1][6][0][1] = ff_vvc_put_chroma_h_x16_10_neon;

        c->inter.put[0][1][0][1] = ff_vvc_put_luma_h4_10_neon;
        c->inter.put[0][2][0][1] = ff_vvc_put_luma_h8_10_neon;
        c->inter.put[0][3][0][1] = ff_vvc_put_luma_h16_10_neon;
        c->inter.put[0][4][0][1] =
        c->inter.put[0][5][0][1] =
        c->inter.put[0][6][0][1] = ff_vvc_put_luma_h_x16_10_neon;

        c->inter.put[1][0][1][0] = ff_vvc_put_chroma_v2_10_neon;
        c->inter.put[1][1][1][0] = ff_vvc_put_chroma_v4_10_neon;
        c->inter.put[1][2][1][0] = ff_vvc_put_chroma_v8_10_neon;
        c->inter.put[1][3][1][0] = ff_vvc_put_chroma_v16_10_neon;
        c->inter.put[1][4][1][0] =
        c->inter.put[1][5][1][0] =
        c->inter.put[1][6][1][0] = ff_vvc_put_chroma_v_x16_10_neon;

        c->inter.put[0][1][1][0] = ff_vvc_put_luma_v4_10_neon;
        c->inter.put[0][2][1][0] = ff_vvc_put_luma_v8_10_neon;
        c->inter.put[0][3][1][0] = ff_vvc_put_luma_v16_10_neon;
        c->inter.put[0][4][1][0] =
        c->inter.put[0][5][1][0] =
        c->inter.put[0][6][1][0] = ff_vvc_put_luma_v_x16_10_neon;

        c->inter.put[0][1][1][1] = ff_vvc_put_luma_hv4_10_neon;
        c->inter.put[0][2][1][1] = ff_vvc_put_luma_hv8_10_neon;
        c->inter.put[0][3][1][1] = ff_vvc_put_luma_hv16_10_neon;
        c->inter.put[0][4][1][1] =
        c->inter.put[0][5][1][1] =
        c->inter.put[0][6][1][1] = ff_vvc_put_luma_hv_x16_10_neon;

        c->inter.put[1][0][1][1] = ff_vvc_put_chroma_hv2_10_neon;
        c->inter.put[1][1][1][1] = ff_vvc_put_chroma_hv4_10_neon;
        c->inter.put[1][2][1][1] = ff_vvc_put_chroma_hv8_10_neon;
        c->inter.put[1][3][1][1] = ff_vvc_put_chroma_hv16_10_neon;
        c->inter.put[1][4][1][1] =
        c->inter.put[1][5][1][1] =
        c->inter.put[1][6][1][1] = ff_vvc_put_chroma_hv_x16_10_neon;

        c->inter.put_uni[0][1][0][0] = ff_vvc_put_uni_pixels4_16_neon;
        c->inter.put_uni[0][2][0][0] = ff_vvc_put_uni_pixels8_16_neon;
        c->inter.put_uni[0][3][0][0] = ff_vvc_put_uni_pixels16_16_neon;
        c->inter.put_uni[0][4][0][0] = ff_vvc_put_uni_pixels32_16_neon;
        c->inter.put_uni[0][5][0][0] = ff_vvc_put_uni_pixels64_16_neon;
        c->inter.put_uni[0][6][0][0] = ff_vvc_put_uni_pixels128_16_neon;

        c->inter.put_uni[0][1][0][1] = ff_vvc_put_uni_luma_h4_10_neon;
        c->inter.put_uni[0][2][0][1] = ff_vvc_put_uni_luma_h8_10_neon;
        c->inter.put_uni[0][3][0][1] =
        c->inter.put_uni[0][4][0][1] =
        c->inter.put_uni[0][5][0][1] =
        c->inter.put_uni[0][6][0][1] = ff_vvc_put_uni_luma_h_x8_10_neon;

        c->inter.put_uni[0][1][1][0] = ff_vvc_put_uni_luma_v4_10_neon;
        c->inter.put_uni[0][2][1][0] =
        c->inter.put_uni[0][3][1][0] =
        c->inter.put_uni[0][4][1][0] =
        c->inter.put_uni[0][5][1][0] =
        c->inter.put_uni[0][6][1][0] = ff_vvc_put_uni_luma_v_x8_10_neon;

        c->inter.put_uni[0][1][1][1] = ff_vvc_put_uni_luma_hv4_10_neon;
        c->inter.put_uni[0][2][1][1] =
        c->inter.put_uni[0][3][1][1] =
        c->inter.put_uni[0][4][1][1] =
        c->inter.put_uni[0][5][1][1] =
        c->inter.put_uni[0][6][1][1] = ff_vvc_put_uni_luma_hv_x8_10_neon;

        c->inter.put_uni[1][0][0][0] = ff_vvc_put_uni_pixels2_16_neon;
        c->inter.put_uni[1][1][0][0] = ff_vvc_put_uni_pixels4_16_neon;
        c->inter.put_uni[1][2][0][0] = ff_vvc_put_uni_pixels8_16_neon;
        c->inter.put_uni[1][3][0][0] = ff_vvc_put_uni_pixels16_16_neon;
        c->inter.put_uni[1][4][0][0] = ff_vvc_put_uni_pixels32_16_neon;
        c->inter.put_uni[1][5][0][0] = ff_vvc_put_uni_pixels64_16_neon;
        c->inter.put_uni[1][6][0][0] = ff_vvc_put_uni_pixels128_16_neon;

        c->inter.put_uni[1][0][0][1] = ff_vvc_put_uni_chroma_h2_10_neon;
        c->inter.put_uni[1][1][0][1] = ff_vvc_put_uni_chroma_h4_10_neon;
        c->inter.put_uni[1][2][0][1] = ff_vvc_put_uni_chroma_h8_10_neon;
        c->inter.put_uni[1][3][0][1] =
        c->inter.put_uni[1][4][0][1] =
        c->inter.put_uni[1][5][0][1] =
        c->inter.put_uni[1][6][0][1] = ff_vvc_put_uni_chroma_h_x8_10_neon;

        c->inter.put_uni[1][0][1][0] = ff_vvc_put_uni_chroma_v2_10_neon;
        c->inter.put_uni[1][1][1][0] = ff_vvc_put_uni_chroma_v4_10_neon;
        c->inter.put_uni[1][2][1][0] =
        c->inter.put_uni[1][3][1][0] =
        c->inter.put_uni[1][4][1][0] =
        c->inter.put_uni[1][5][1][0] =
        c->inter.put_uni[1][6][1][0] = ff_vvc_put_uni_chroma_v_x8_10_neon;

        c->inter.put_uni[1][0][1][1] = ff_vvc_put_uni_chroma_hv2_10_neon;
        c->inter.put_uni[1][1][1][1] = ff_vvc_put_uni_chroma_hv4_10_neon;
        c->inter.put_uni[1][2][1][1] =
        c->inter.put_uni[1][3][1][1] =
        c->inter.put_uni[1][4][1][1] =
        c->inter.put_uni[1][5][1][1] =
        c->inter.put_uni[1][6][1][1] = ff_vvc_put_uni_chroma_hv_x8_10_neon;

        c->sao.band_filter[0] = ff_h26x_sao_band_filter_8x8_10_neon;
        for (int i = 1; i < FF_ARRAY_ELEMS(c->sao.band_filter); i++)
            c->sao.band_filter[i] = ff_h26x_sao_band_filter_16x16_10_neon;
        c->sao.edge_filter[0] = ff_vvc_sao_edge_filter_8x8_10_neon;
        for (int i = 1; i < FF_ARRAY_ELEMS(c->sao.edge_filter); i++)
            c->sao.edge_filter[i] = ff_vvc_sao_edge_filter_16x16_10_neon;

        c->alf.filter[LUMA] = alf_filter_luma_10_neon;
        c->alf.filter[CHROMA] = alf_filter_chroma_10_neon;
        c->alf.classify = alf_classify_10_neon;

        c->intra.pred_v         = ff_vvc_pred_v_16_neon;
        c->intra.pred_h         = ff_vvc_pred_h_16_neon;
        c->intra.pred_dc        = ff_vvc_pred_dc_16_neon;
        c->intra.pred_planar    = ff_vvc_pred_planar_16_neon;
        c->intra.pred_mip       = vvc_pred_mip_10_neon;
        c->intra.pred_angular_v = vvc_pred_angular_v_10_neon;
        c->intra.pred_angular_h = vvc_pred_angular_h_10_neon;
        c->itx.add_residual     = ff_vvc_add_residual_10_neon;
        c->lmcs.filter          = ff_vvc_lmcs_filter_16_neon;
        c->alf.recon_coeff_and_clip = ff_vvc_alf_recon_coeff_and_clip_10_neon;
        c->alf.filter_cc        = vvc_alf_filter_cc_10_neon;
        c->inter.put_gpm        = vvc_put_gpm_10_neon;
        c->inter.apply_prof     = ff_vvc_apply_prof_neon;
        c->inter.apply_prof_uni = ff_vvc_apply_prof_uni_10_neon;
        c->inter.apply_prof_uni_w = vvc_apply_prof_uni_w_10_neon;
        c->lf.filter_luma[0]    = vvc_h_lf_luma_10_neon;
        c->lf.filter_luma[1]    = vvc_v_lf_luma_10_neon;
        c->lf.filter_chroma[0]  = vvc_h_lf_chroma_10_neon;
        c->lf.filter_chroma[1]  = vvc_v_lf_chroma_10_neon;
        if (have_sme2(cpu_flags) && have_sme_i16i64(cpu_flags)) {
            c->alf.filter[LUMA] = alf_filter_luma_10_sme2;
        }
    } else if (bd == 12) {
        c->inter.avg = ff_vvc_avg_12_neon;
        c->inter.w_avg = vvc_w_avg_12;
        c->inter.dmvr[0][0] = ff_vvc_dmvr_12_neon;
        c->inter.dmvr[0][1] = ff_vvc_dmvr_h_12_neon;
        c->inter.dmvr[1][0] = ff_vvc_dmvr_v_12_neon;
        c->inter.dmvr[1][1] = ff_vvc_dmvr_hv_12_neon;
        c->inter.apply_bdof = ff_vvc_apply_bdof_12_neon;

        c->inter.put[0][1][0][0] = ff_vvc_put_pixels4_12_neon;
        c->inter.put[0][2][0][0] = ff_vvc_put_pixels8_12_neon;
        c->inter.put[0][3][0][0] = ff_vvc_put_pixels16_12_neon;
        c->inter.put[0][4][0][0] = ff_vvc_put_pixels32_12_neon;
        c->inter.put[0][5][0][0] = ff_vvc_put_pixels64_12_neon;
        c->inter.put[0][6][0][0] = ff_vvc_put_pixels128_12_neon;

        c->inter.put[1][0][0][0] = ff_vvc_put_pixels2_12_neon;
        c->inter.put[1][1][0][0] = ff_vvc_put_pixels4_12_neon;
        c->inter.put[1][2][0][0] = ff_vvc_put_pixels8_12_neon;
        c->inter.put[1][3][0][0] = ff_vvc_put_pixels16_12_neon;
        c->inter.put[1][4][0][0] = ff_vvc_put_pixels32_12_neon;
        c->inter.put[1][5][0][0] = ff_vvc_put_pixels64_12_neon;
        c->inter.put[1][6][0][0] = ff_vvc_put_pixels128_12_neon;

        c->inter.put[1][0][0][1] = ff_vvc_put_chroma_h2_12_neon;
        c->inter.put[1][1][0][1] = ff_vvc_put_chroma_h4_12_neon;
        c->inter.put[1][2][0][1] = ff_vvc_put_chroma_h8_12_neon;
        c->inter.put[1][3][0][1] = ff_vvc_put_chroma_h16_12_neon;
        c->inter.put[1][4][0][1] =
        c->inter.put[1][5][0][1] =
        c->inter.put[1][6][0][1] = ff_vvc_put_chroma_h_x16_12_neon;

        c->inter.put[0][1][0][1] = ff_vvc_put_luma_h4_12_neon;
        c->inter.put[0][2][0][1] = ff_vvc_put_luma_h8_12_neon;
        c->inter.put[0][3][0][1] = ff_vvc_put_luma_h16_12_neon;
        c->inter.put[0][4][0][1] =
        c->inter.put[0][5][0][1] =
        c->inter.put[0][6][0][1] = ff_vvc_put_luma_h_x16_12_neon;

        c->inter.put[0][1][1][1] = ff_vvc_put_luma_hv4_12_neon;
        c->inter.put[0][2][1][1] = ff_vvc_put_luma_hv8_12_neon;
        c->inter.put[0][3][1][1] = ff_vvc_put_luma_hv16_12_neon;
        c->inter.put[0][4][1][1] =
        c->inter.put[0][5][1][1] =
        c->inter.put[0][6][1][1] = ff_vvc_put_luma_hv_x16_12_neon;

        c->inter.put[0][1][1][0] = ff_vvc_put_luma_v4_12_neon;
        c->inter.put[0][2][1][0] = ff_vvc_put_luma_v8_12_neon;
        c->inter.put[0][3][1][0] = ff_vvc_put_luma_v16_12_neon;
        c->inter.put[0][4][1][0] =
        c->inter.put[0][5][1][0] =
        c->inter.put[0][6][1][0] = ff_vvc_put_luma_v_x16_12_neon;

        c->inter.put[1][0][1][0] = ff_vvc_put_chroma_v2_12_neon;
        c->inter.put[1][1][1][0] = ff_vvc_put_chroma_v4_12_neon;
        c->inter.put[1][2][1][0] = ff_vvc_put_chroma_v8_12_neon;
        c->inter.put[1][3][1][0] = ff_vvc_put_chroma_v16_12_neon;
        c->inter.put[1][4][1][0] =
        c->inter.put[1][5][1][0] =
        c->inter.put[1][6][1][0] = ff_vvc_put_chroma_v_x16_12_neon;

        c->inter.put[1][0][1][1] = ff_vvc_put_chroma_hv2_12_neon;
        c->inter.put[1][1][1][1] = ff_vvc_put_chroma_hv4_12_neon;
        c->inter.put[1][2][1][1] = ff_vvc_put_chroma_hv8_12_neon;
        c->inter.put[1][3][1][1] = ff_vvc_put_chroma_hv16_12_neon;
        c->inter.put[1][4][1][1] =
        c->inter.put[1][5][1][1] =
        c->inter.put[1][6][1][1] = ff_vvc_put_chroma_hv_x16_12_neon;

        c->inter.put_uni[0][1][0][0] = ff_vvc_put_uni_pixels4_16_neon;
        c->inter.put_uni[0][2][0][0] = ff_vvc_put_uni_pixels8_16_neon;
        c->inter.put_uni[0][3][0][0] = ff_vvc_put_uni_pixels16_16_neon;
        c->inter.put_uni[0][4][0][0] = ff_vvc_put_uni_pixels32_16_neon;
        c->inter.put_uni[0][5][0][0] = ff_vvc_put_uni_pixels64_16_neon;
        c->inter.put_uni[0][6][0][0] = ff_vvc_put_uni_pixels128_16_neon;

        c->inter.put_uni[0][1][0][1] = ff_vvc_put_uni_luma_h4_12_neon;
        c->inter.put_uni[0][2][0][1] = ff_vvc_put_uni_luma_h8_12_neon;
        c->inter.put_uni[0][3][0][1] =
        c->inter.put_uni[0][4][0][1] =
        c->inter.put_uni[0][5][0][1] =
        c->inter.put_uni[0][6][0][1] = ff_vvc_put_uni_luma_h_x8_12_neon;

        c->inter.put_uni[0][1][1][0] = ff_vvc_put_uni_luma_v4_12_neon;
        c->inter.put_uni[0][2][1][0] =
        c->inter.put_uni[0][3][1][0] =
        c->inter.put_uni[0][4][1][0] =
        c->inter.put_uni[0][5][1][0] =
        c->inter.put_uni[0][6][1][0] = ff_vvc_put_uni_luma_v_x8_12_neon;

        c->inter.put_uni[0][1][1][1] = ff_vvc_put_uni_luma_hv4_12_neon;
        c->inter.put_uni[0][2][1][1] =
        c->inter.put_uni[0][3][1][1] =
        c->inter.put_uni[0][4][1][1] =
        c->inter.put_uni[0][5][1][1] =
        c->inter.put_uni[0][6][1][1] = ff_vvc_put_uni_luma_hv_x8_12_neon;

        c->inter.put_uni[1][0][0][0] = ff_vvc_put_uni_pixels2_16_neon;
        c->inter.put_uni[1][1][0][0] = ff_vvc_put_uni_pixels4_16_neon;
        c->inter.put_uni[1][2][0][0] = ff_vvc_put_uni_pixels8_16_neon;
        c->inter.put_uni[1][3][0][0] = ff_vvc_put_uni_pixels16_16_neon;
        c->inter.put_uni[1][4][0][0] = ff_vvc_put_uni_pixels32_16_neon;
        c->inter.put_uni[1][5][0][0] = ff_vvc_put_uni_pixels64_16_neon;
        c->inter.put_uni[1][6][0][0] = ff_vvc_put_uni_pixels128_16_neon;

        c->inter.put_uni[1][0][0][1] = ff_vvc_put_uni_chroma_h2_12_neon;
        c->inter.put_uni[1][1][0][1] = ff_vvc_put_uni_chroma_h4_12_neon;
        c->inter.put_uni[1][2][0][1] = ff_vvc_put_uni_chroma_h8_12_neon;
        c->inter.put_uni[1][3][0][1] =
        c->inter.put_uni[1][4][0][1] =
        c->inter.put_uni[1][5][0][1] =
        c->inter.put_uni[1][6][0][1] = ff_vvc_put_uni_chroma_h_x8_12_neon;

        c->inter.put_uni[1][0][1][0] = ff_vvc_put_uni_chroma_v2_12_neon;
        c->inter.put_uni[1][1][1][0] = ff_vvc_put_uni_chroma_v4_12_neon;
        c->inter.put_uni[1][2][1][0] =
        c->inter.put_uni[1][3][1][0] =
        c->inter.put_uni[1][4][1][0] =
        c->inter.put_uni[1][5][1][0] =
        c->inter.put_uni[1][6][1][0] = ff_vvc_put_uni_chroma_v_x8_12_neon;

        c->inter.put_uni[1][0][1][1] = ff_vvc_put_uni_chroma_hv2_12_neon;
        c->inter.put_uni[1][1][1][1] = ff_vvc_put_uni_chroma_hv4_12_neon;
        c->inter.put_uni[1][2][1][1] =
        c->inter.put_uni[1][3][1][1] =
        c->inter.put_uni[1][4][1][1] =
        c->inter.put_uni[1][5][1][1] =
        c->inter.put_uni[1][6][1][1] = ff_vvc_put_uni_chroma_hv_x8_12_neon;

        c->sao.band_filter[0] = ff_h26x_sao_band_filter_8x8_12_neon;
        for (int i = 1; i < FF_ARRAY_ELEMS(c->sao.band_filter); i++)
            c->sao.band_filter[i] = ff_h26x_sao_band_filter_16x16_12_neon;
        c->sao.edge_filter[0] = ff_vvc_sao_edge_filter_8x8_12_neon;
        for (int i = 1; i < FF_ARRAY_ELEMS(c->sao.edge_filter); i++)
            c->sao.edge_filter[i] = ff_vvc_sao_edge_filter_16x16_12_neon;

        c->alf.filter[LUMA] = alf_filter_luma_12_neon;
        c->alf.filter[CHROMA] = alf_filter_chroma_12_neon;
        c->alf.classify = alf_classify_12_neon;

        c->intra.pred_v         = ff_vvc_pred_v_16_neon;
        c->intra.pred_h         = ff_vvc_pred_h_16_neon;
        c->intra.pred_dc        = ff_vvc_pred_dc_16_neon;
        c->intra.pred_planar    = ff_vvc_pred_planar_16_neon;
        c->intra.pred_mip       = vvc_pred_mip_12_neon;
        c->intra.pred_angular_v = vvc_pred_angular_v_12_neon;
        c->intra.pred_angular_h = vvc_pred_angular_h_12_neon;
        c->itx.add_residual     = ff_vvc_add_residual_12_neon;
        c->lmcs.filter          = ff_vvc_lmcs_filter_16_neon;
        c->alf.recon_coeff_and_clip = ff_vvc_alf_recon_coeff_and_clip_12_neon;
        c->alf.filter_cc        = vvc_alf_filter_cc_12_neon;
        c->inter.put_gpm        = vvc_put_gpm_12_neon;
        c->inter.apply_prof     = ff_vvc_apply_prof_neon;
        c->inter.apply_prof_uni = ff_vvc_apply_prof_uni_12_neon;
        c->inter.apply_prof_uni_w = vvc_apply_prof_uni_w_12_neon;
        c->lf.filter_luma[0]    = vvc_h_lf_luma_12_neon;
        c->lf.filter_luma[1]    = vvc_v_lf_luma_12_neon;
        c->lf.filter_chroma[0]  = vvc_h_lf_chroma_12_neon;
        c->lf.filter_chroma[1]  = vvc_v_lf_chroma_12_neon;
        if (have_sme2(cpu_flags) && have_sme_i16i64(cpu_flags)) {
            c->alf.filter[LUMA] = alf_filter_luma_12_sme2;
        }
    }

    c->itx.itx[VVC_DCT2][VVC_TX_SIZE_8]  = ff_vvc_inv_dct2_8_neon;
    c->itx.itx[VVC_DCT2][VVC_TX_SIZE_16] = ff_vvc_inv_dct2_16_neon;
    c->itx.itx[VVC_DCT2][VVC_TX_SIZE_32] = ff_vvc_inv_dct2_32_neon;
    c->itx.itx[VVC_DCT2][VVC_TX_SIZE_64] = ff_vvc_inv_dct2_64_neon;
    c->itx.itx[VVC_DST7][VVC_TX_SIZE_4]  = vvc_inv_dst7_4_neon;
    c->itx.itx[VVC_DST7][VVC_TX_SIZE_8]  = vvc_inv_dst7_8_neon;
    c->itx.itx[VVC_DST7][VVC_TX_SIZE_16] = vvc_inv_dst7_16_neon;
    c->itx.itx[VVC_DST7][VVC_TX_SIZE_32] = vvc_inv_dst7_32_neon;
    c->itx.itx[VVC_DCT8][VVC_TX_SIZE_4]  = vvc_inv_dct8_4_neon;
    c->itx.itx[VVC_DCT8][VVC_TX_SIZE_8]  = vvc_inv_dct8_8_neon;
    c->itx.itx[VVC_DCT8][VVC_TX_SIZE_16] = vvc_inv_dct8_16_neon;
    c->itx.itx[VVC_DCT8][VVC_TX_SIZE_32] = vvc_inv_dct8_32_neon;
    c->itx.itx_2d                        = vvc_itx_2d_neon;

    c->inter.sad = ff_vvc_sad_neon;
}
