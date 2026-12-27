/*
 * VVC DSP init for x86
 *
 * Copyright (C) 2022-2024 Nuo Mi
 * Copyright (c) 2023-2024 Wu Jianhua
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
#include "libavutil/avassert.h"
#include "libavutil/cpu.h"
#include "libavutil/mem_internal.h"
#include "libavutil/x86/cpu.h"
#include "libavcodec/vvc/data.h"
#include "libavcodec/vvc/dec.h"
#include "libavcodec/vvc/ctu.h"
#include "libavcodec/vvc/dsp.h"
#include "libavcodec/vvc/intra.h"
#include "libavcodec/vvc/itx_1d.h"
#include "libavcodec/x86/h26x/h2656dsp.h"

#if ARCH_X86_64

#define bf(fn, bd,  opt) fn##_##bd##_##opt
#define BF(fn, bpc, opt) fn##_##bpc##bpc_##opt

#define DMVR_PROTOTYPES(bd, opt)                                                                    \
void ff_vvc_dmvr_##bd##_##opt(int16_t *dst, const uint8_t *src, ptrdiff_t src_stride,               \
     int height, intptr_t mx, intptr_t my, int width);                                              \
void ff_vvc_dmvr_h_##bd##_##opt(int16_t *dst, const uint8_t *src, ptrdiff_t src_stride,             \
     int height, intptr_t mx, intptr_t my, int width);                                              \
void ff_vvc_dmvr_v_##bd##_##opt(int16_t *dst, const uint8_t *src, ptrdiff_t src_stride,             \
     int height, intptr_t mx, intptr_t my, int width);                                              \
void ff_vvc_dmvr_hv_##bd##_##opt(int16_t *dst, const uint8_t *src, ptrdiff_t src_stride,            \
     int height, intptr_t mx, intptr_t my, int width);                                              \

DMVR_PROTOTYPES( 8, avx2)
DMVR_PROTOTYPES(10, avx2)
DMVR_PROTOTYPES(12, avx2)

#define OF_INIT(BD, OPT) do {                                                      \
void ff_vvc_apply_bdof_## BD ## _ ## OPT(uint8_t *dst, ptrdiff_t dst_stride,       \
                                         const int16_t *src0, const int16_t *src1, \
                                         int w, int h);                            \
    c->inter.apply_bdof = ff_vvc_apply_bdof_## BD ##_## OPT;                       \
} while (0)

#define ALF_BPC_PROTOTYPES(bpc, opt)                                                                                     \
void BF(ff_vvc_alf_classify_grad, bpc, opt)(int *gradient_sum,                                                           \
    const uint8_t *src, ptrdiff_t src_stride, intptr_t width, intptr_t height, intptr_t vb_pos);                         \
void BF(ff_vvc_alf_classify, bpc, opt)(int *class_idx, int *transpose_idx, const int *gradient_sum,                      \
    intptr_t width, intptr_t height, intptr_t vb_pos, intptr_t bit_depth);                                               \

ALF_BPC_PROTOTYPES(8,  avx2)
ALF_BPC_PROTOTYPES(16, avx2)
#if HAVE_AVX512_EXTERNAL
void ff_vvc_alf_classify_grad_16bpc_avx512(int *gradient_sum,
    const uint8_t *src, ptrdiff_t src_stride, intptr_t width, intptr_t height, intptr_t vb_pos);
#endif

#if ARCH_X86_64
#define FW_PUT(name, depth, opt) \
static void vvc_put_ ## name ## _ ## depth ## _##opt(int16_t *dst, const uint8_t *src, ptrdiff_t srcstride,    \
                                                 int height, const int8_t *hf, const int8_t *vf, int width)    \
{                                                                                                              \
    ff_h2656_put_## name ## _ ## depth ## _##opt(dst, 2 * MAX_PB_SIZE, src, srcstride, height, hf, vf, width); \
}

#if HAVE_SSE4_EXTERNAL
#define FW_PUT_TAP(fname, bitd, opt ) \
    FW_PUT(fname##4,   bitd, opt )    \
    FW_PUT(fname##8,   bitd, opt )    \
    FW_PUT(fname##16,  bitd, opt )    \
    FW_PUT(fname##32,  bitd, opt )    \
    FW_PUT(fname##64,  bitd, opt )    \
    FW_PUT(fname##128, bitd, opt )    \

#define FW_PUT_4TAP(fname, bitd, opt) \
    FW_PUT(fname ## 2, bitd, opt)     \
    FW_PUT_TAP(fname,  bitd, opt)

#define FW_PUT_4TAP_SSE4(bitd)       \
    FW_PUT_4TAP(pixels,  bitd, sse4) \
    FW_PUT_4TAP(4tap_h,  bitd, sse4) \
    FW_PUT_4TAP(4tap_v,  bitd, sse4) \
    FW_PUT_4TAP(4tap_hv, bitd, sse4)

#define FW_PUT_8TAP_SSE4(bitd)      \
    FW_PUT_TAP(8tap_h,  bitd, sse4) \
    FW_PUT_TAP(8tap_v,  bitd, sse4) \
    FW_PUT_TAP(8tap_hv, bitd, sse4)

#define FW_PUT_SSE4(bitd)  \
    FW_PUT_4TAP_SSE4(bitd) \
    FW_PUT_8TAP_SSE4(bitd)

FW_PUT_SSE4( 8)
FW_PUT_SSE4(10)
FW_PUT_SSE4(12)
#endif

#if HAVE_AVX2_EXTERNAL
H2656_PEL_PROTOTYPE(pixels16,   8, avx2);
H2656_PEL_PROTOTYPE(4tap_h16,   8, avx2);
H2656_PEL_PROTOTYPE(4tap_v16,   8, avx2);
H2656_PEL_PROTOTYPE(4tap_hv16,  8, avx2);
H2656_PEL_PROTOTYPE(8tap_h16,   8, avx2);
H2656_PEL_PROTOTYPE(8tap_v16,   8, avx2);

#define FW_PUT_TAP_AVX2(n, bitd)        \
    FW_PUT(n ## tap_h32,   bitd, avx2)  \
    FW_PUT(n ## tap_h64,   bitd, avx2)  \
    FW_PUT(n ## tap_h128,  bitd, avx2)  \
    FW_PUT(n ## tap_v32,   bitd, avx2)  \
    FW_PUT(n ## tap_v64,   bitd, avx2)  \
    FW_PUT(n ## tap_v128,  bitd, avx2)

#define FW_PUT_AVX2(bitd) \
    FW_PUT(pixels32,  bitd, avx2) \
    FW_PUT(pixels64,  bitd, avx2) \
    FW_PUT(pixels128, bitd, avx2) \
    FW_PUT_TAP_AVX2(4, bitd)      \
    FW_PUT_TAP_AVX2(8, bitd)      \

FW_PUT_AVX2( 8)
FW_PUT(pixels16,    8, avx2)
FW_PUT(4tap_h16,    8, avx2)
FW_PUT(4tap_v16,    8, avx2)
FW_PUT(4tap_hv16,   8, avx2)
FW_PUT(4tap_hv32,   8, avx2)
FW_PUT(8tap_h16,    8, avx2)
FW_PUT(8tap_v16,    8, avx2)
FW_PUT(8tap_hv16,   8, avx2)
FW_PUT(8tap_hv32,   8, avx2)
FW_PUT(8tap_hv64,   8, avx2)
FW_PUT(8tap_hv128,  8, avx2)

#define VVC_REP_4TAP_HV_8_AVX2(W)                                                                              \
static void vvc_put_4tap_hv##W##_8_avx2(int16_t *dst, const uint8_t *src, ptrdiff_t srcstride,                 \
                                        int height, const int8_t *hf, const int8_t *vf, int width)             \
{                                                                                                              \
    for (int i = 0; i < (W); i += 32)                                                                          \
        ff_h2656_put_4tap_hv32_8_avx2(dst + i, 2 * MAX_PB_SIZE, src + i, srcstride, height, hf, vf, width);    \
}                                                                                                              \
static void vvc_put_uni_4tap_hv##W##_8_avx2(uint8_t *dst, ptrdiff_t dststride, const uint8_t *src,             \
                                            ptrdiff_t srcstride, int height, const int8_t *hf,                 \
                                            const int8_t *vf, int width)                                       \
{                                                                                                              \
    for (int i = 0; i < (W); i += 32)                                                                          \
        ff_h2656_put_uni_4tap_hv32_8_avx2(dst + i, dststride, src + i, srcstride, height, hf, vf, width);      \
}

VVC_REP_4TAP_HV_8_AVX2(64)
VVC_REP_4TAP_HV_8_AVX2(128)
FW_PUT_AVX2(10)
FW_PUT_AVX2(12)

#define FW_PUT_TAP_16BPC_AVX2(n, bitd) \
    FW_PUT(n ## tap_h16,   bitd, avx2) \
    FW_PUT(n ## tap_v16,   bitd, avx2) \
    FW_PUT(n ## tap_hv16,  bitd, avx2) \
    FW_PUT(n ## tap_hv32,  bitd, avx2) \
    FW_PUT(n ## tap_hv64,  bitd, avx2) \
    FW_PUT(n ## tap_hv128, bitd, avx2)

#define FW_PUT_16BPC_AVX2(bitd)     \
    FW_PUT(pixels16, bitd, avx2)    \
    FW_PUT_TAP_16BPC_AVX2(4, bitd)  \
    FW_PUT_TAP_16BPC_AVX2(8, bitd)

FW_PUT_16BPC_AVX2(10)
FW_PUT_16BPC_AVX2(12)

#define ALF_FUNCS(bpc, bd, opt)                                                                                          \
static void bf(vvc_alf_classify, bd, opt)(int *class_idx, int *transpose_idx,                                            \
    const uint8_t *src, ptrdiff_t src_stride, int width, int height, int vb_pos, int *gradient_tmp)                      \
{                                                                                                                        \
    BF(ff_vvc_alf_classify_grad, bpc, opt)(gradient_tmp, src, src_stride, width, height, vb_pos);                        \
    BF(ff_vvc_alf_classify, bpc, opt)(class_idx, transpose_idx, gradient_tmp, width, height, vb_pos, bd);                \
}                                                                                                                        \

ALF_FUNCS(8,  8,  avx2)
ALF_FUNCS(16, 10, avx2)
ALF_FUNCS(16, 12, avx2)

#if HAVE_AVX512_EXTERNAL
#define ALF_CLASSIFY_16BPC_AVX512(bd)                                                                                    \
static void vvc_alf_classify_##bd##_avx512(int *class_idx, int *transpose_idx,                                           \
    const uint8_t *src, ptrdiff_t src_stride, int width, int height, int vb_pos, int *gradient_tmp)                      \
{                                                                                                                        \
    ff_vvc_alf_classify_grad_16bpc_avx512(gradient_tmp, src, src_stride, width, height, vb_pos);                         \
    ff_vvc_alf_classify_16bpc_avx2(class_idx, transpose_idx, gradient_tmp, width, height, vb_pos, bd);                   \
}
ALF_CLASSIFY_16BPC_AVX512(10)
ALF_CLASSIFY_16BPC_AVX512(12)
#endif

#endif

#define SAO_FILTER_FUNC(wd, bitd, opt)                                                                                               \
void ff_vvc_sao_band_filter_##wd##_##bitd##_##opt(uint8_t *_dst, const uint8_t *_src, ptrdiff_t _stride_dst, ptrdiff_t _stride_src,  \
    const int16_t *sao_offset_val, int sao_left_class, int width, int height);                                                       \
void ff_vvc_sao_edge_filter_##wd##_##bitd##_##opt(uint8_t *_dst, const uint8_t *_src, ptrdiff_t stride_dst,                          \
        const int16_t *sao_offset_val, int eo, int width, int height);                                                               \

#define SAO_FILTER_FUNCS(bitd, opt)     \
    SAO_FILTER_FUNC(8,   bitd, opt)     \
    SAO_FILTER_FUNC(16,  bitd, opt)     \
    SAO_FILTER_FUNC(32,  bitd, opt)     \
    SAO_FILTER_FUNC(48,  bitd, opt)     \
    SAO_FILTER_FUNC(64,  bitd, opt)     \
    SAO_FILTER_FUNC(80,  bitd, opt)     \
    SAO_FILTER_FUNC(96,  bitd, opt)     \
    SAO_FILTER_FUNC(112, bitd, opt)     \
    SAO_FILTER_FUNC(128, bitd, opt)     \

SAO_FILTER_FUNCS(8,  avx2)
SAO_FILTER_FUNCS(10, avx2)
SAO_FILTER_FUNCS(12, avx2)

#define SAO_FILTER_INIT(type, bitd, opt) do {                                   \
    c->sao.type##_filter[0] = ff_vvc_sao_##type##_filter_8_##bitd##_##opt;    \
    c->sao.type##_filter[1] = ff_vvc_sao_##type##_filter_16_##bitd##_##opt;   \
    c->sao.type##_filter[2] = ff_vvc_sao_##type##_filter_32_##bitd##_##opt;   \
    c->sao.type##_filter[3] = ff_vvc_sao_##type##_filter_48_##bitd##_##opt;   \
    c->sao.type##_filter[4] = ff_vvc_sao_##type##_filter_64_##bitd##_##opt;   \
    c->sao.type##_filter[5] = ff_vvc_sao_##type##_filter_80_##bitd##_##opt;   \
    c->sao.type##_filter[6] = ff_vvc_sao_##type##_filter_96_##bitd##_##opt;   \
    c->sao.type##_filter[7] = ff_vvc_sao_##type##_filter_112_##bitd##_##opt;  \
    c->sao.type##_filter[8] = ff_vvc_sao_##type##_filter_128_##bitd##_##opt;  \
} while (0)

#define SAO_INIT(bitd, opt) do {                                     \
    SAO_FILTER_INIT(band, bitd, opt);                                \
    SAO_FILTER_INIT(edge, bitd, opt);                                \
} while (0)

#define AVG_INIT(bd, opt) do {                                       \
void bf(ff_vvc_avg, bd, opt)(uint8_t *dst, ptrdiff_t dst_stride,     \
    const int16_t *src0, const int16_t *src1, int width, int height);\
void bf(ff_vvc_w_avg, bd, opt)(uint8_t *dst, ptrdiff_t dst_stride,   \
    const int16_t *src0, const int16_t *src1, int width, int height, \
    int denom, int w0, int w1, int o);                               \
    c->inter.avg    = bf(ff_vvc_avg, bd, opt);                       \
    c->inter.w_avg  = bf(ff_vvc_w_avg, bd, opt);                     \
} while (0)

#define DMVR_INIT(bd) do {                                           \
    c->inter.dmvr[0][0]   = ff_vvc_dmvr_##bd##_avx2;                 \
    c->inter.dmvr[0][1]   = ff_vvc_dmvr_h_##bd##_avx2;               \
    c->inter.dmvr[1][0]   = ff_vvc_dmvr_v_##bd##_avx2;               \
    c->inter.dmvr[1][1]   = ff_vvc_dmvr_hv_##bd##_avx2;              \
} while (0)

#define PEL_LINK(dst, C, W, idx1, idx2, name, D, opt)                              \
    dst[C][W][idx1][idx2] = vvc_put_## name ## _ ## D ## _##opt;                   \
    dst ## _uni[C][W][idx1][idx2] = ff_h2656_put_uni_ ## name ## _ ## D ## _##opt; \

#define MC_TAP_LINKS(pointer, C, my, mx, fname, bitd, opt )          \
    PEL_LINK(pointer, C, 1, my , mx , fname##4 ,  bitd, opt );       \
    PEL_LINK(pointer, C, 2, my , mx , fname##8 ,  bitd, opt );       \
    PEL_LINK(pointer, C, 3, my , mx , fname##16,  bitd, opt );       \
    PEL_LINK(pointer, C, 4, my , mx , fname##32,  bitd, opt );       \
    PEL_LINK(pointer, C, 5, my , mx , fname##64,  bitd, opt );       \
    PEL_LINK(pointer, C, 6, my , mx , fname##128, bitd, opt );

#define MC_8TAP_LINKS(pointer, my, mx, fname, bitd, opt)             \
    MC_TAP_LINKS(pointer, LUMA, my, mx, fname, bitd, opt)

#define MC_8TAP_LINKS_SSE4(bd)                                       \
    MC_8TAP_LINKS(c->inter.put, 0, 0, pixels, bd, sse4);             \
    MC_8TAP_LINKS(c->inter.put, 0, 1, 8tap_h, bd, sse4);             \
    MC_8TAP_LINKS(c->inter.put, 1, 0, 8tap_v, bd, sse4);             \
    MC_8TAP_LINKS(c->inter.put, 1, 1, 8tap_hv, bd, sse4)

#define MC_4TAP_LINKS(pointer, my, mx, fname, bitd, opt)             \
    PEL_LINK(pointer, CHROMA, 0, my , mx , fname##2 ,  bitd, opt );  \
    MC_TAP_LINKS(pointer, CHROMA, my, mx, fname, bitd, opt)          \

#define MC_4TAP_LINKS_SSE4(bd)                                       \
    MC_4TAP_LINKS(c->inter.put, 0, 0, pixels, bd, sse4);             \
    MC_4TAP_LINKS(c->inter.put, 0, 1, 4tap_h, bd, sse4);             \
    MC_4TAP_LINKS(c->inter.put, 1, 0, 4tap_v, bd, sse4);             \
    MC_4TAP_LINKS(c->inter.put, 1, 1, 4tap_hv, bd, sse4)

#define MC_LINK_SSE4(bd)                                             \
    MC_4TAP_LINKS_SSE4(bd)                                           \
    MC_8TAP_LINKS_SSE4(bd)

#define MC_TAP_LINKS_AVX2(C,tap,bd) do {                             \
        PEL_LINK(c->inter.put, C, 4, 0, 0, pixels32,      bd, avx2)  \
        PEL_LINK(c->inter.put, C, 5, 0, 0, pixels64,      bd, avx2)  \
        PEL_LINK(c->inter.put, C, 6, 0, 0, pixels128,     bd, avx2)  \
        PEL_LINK(c->inter.put, C, 4, 0, 1, tap##tap_h32,  bd, avx2)  \
        PEL_LINK(c->inter.put, C, 5, 0, 1, tap##tap_h64,  bd, avx2)  \
        PEL_LINK(c->inter.put, C, 6, 0, 1, tap##tap_h128, bd, avx2)  \
        PEL_LINK(c->inter.put, C, 4, 1, 0, tap##tap_v32,  bd, avx2)  \
        PEL_LINK(c->inter.put, C, 5, 1, 0, tap##tap_v64,  bd, avx2)  \
        PEL_LINK(c->inter.put, C, 6, 1, 0, tap##tap_v128, bd, avx2)  \
    } while (0)

#define MC_LINKS_AVX2(bd)                                            \
    MC_TAP_LINKS_AVX2(LUMA,   8, bd);                                \
    MC_TAP_LINKS_AVX2(CHROMA, 4, bd);

#define MC_TAP_LINKS_16BPC_AVX2(C, tap, bd) do {                     \
        PEL_LINK(c->inter.put, C, 3, 0, 0, pixels16, bd, avx2)       \
        PEL_LINK(c->inter.put, C, 3, 0, 1, tap##tap_h16, bd, avx2)   \
        PEL_LINK(c->inter.put, C, 3, 1, 0, tap##tap_v16, bd, avx2)   \
        PEL_LINK(c->inter.put, C, 3, 1, 1, tap##tap_hv16, bd, avx2)  \
        PEL_LINK(c->inter.put, C, 4, 1, 1, tap##tap_hv32, bd, avx2)  \
        PEL_LINK(c->inter.put, C, 5, 1, 1, tap##tap_hv64, bd, avx2)  \
        PEL_LINK(c->inter.put, C, 6, 1, 1, tap##tap_hv128, bd, avx2) \
    } while (0)

#define MC_LINKS_16BPC_AVX2(bd)                                      \
    MC_TAP_LINKS_16BPC_AVX2(LUMA,   8, bd);                          \
    MC_TAP_LINKS_16BPC_AVX2(CHROMA, 4, bd);

int ff_vvc_sad_avx2(const int16_t *src0, const int16_t *src1, int dx, int dy, int block_w, int block_h);
#define SAD_INIT() c->inter.sad = ff_vvc_sad_avx2

#define ALF_FILTER_INIT(bd, opt) do {                                          \
void bf(ff_vvc_alf_filter_luma, bd, opt)(uint8_t *dst, ptrdiff_t dst_stride,   \
    const uint8_t *src, ptrdiff_t src_stride, int width, int height,           \
    const int16_t *filter, const int16_t *clip, int vb_pos);                   \
void bf(ff_vvc_alf_filter_chroma, bd, opt)(uint8_t *dst, ptrdiff_t dst_stride, \
    const uint8_t *src, ptrdiff_t src_stride, int width, int height,           \
    const int16_t *filter, const int16_t *clip, int vb_pos);                   \
    c->alf.filter[LUMA]   = bf(ff_vvc_alf_filter_luma, bd, opt);               \
    c->alf.filter[CHROMA] = bf(ff_vvc_alf_filter_chroma, bd, opt);             \
} while (0)

#define ALF_INIT(bd, opt) do {                                                 \
    ALF_FILTER_INIT(bd, opt);                                                  \
    c->alf.classify       = bf(vvc_alf_classify, bd, opt);                     \
} while (0)

#endif

#if HAVE_AVX2_EXTERNAL
#define PLANAR_PROTOTYPE(wd, bpc, opt)                                         \
void ff_vvc_pred_planar_w##wd##_##bpc##_##opt(uint8_t *src, const uint8_t *top,\
    const uint8_t *left, int w, int h, ptrdiff_t stride);

#define PLANAR_PROTOTYPES(bpc, opt)                                            \
    PLANAR_PROTOTYPE( 4, bpc, opt)                                             \
    PLANAR_PROTOTYPE( 8, bpc, opt)                                             \
    PLANAR_PROTOTYPE(16, bpc, opt)                                             \
    PLANAR_PROTOTYPE(32, bpc, opt)                                             \
    PLANAR_PROTOTYPE(64, bpc, opt)

PLANAR_PROTOTYPES( 8, avx2)
PLANAR_PROTOTYPES(16, avx2)

void ff_vvc_pred_v_8_avx2(uint8_t *src, const uint8_t *top, int w, int h, ptrdiff_t stride);
void ff_vvc_pred_v_16_avx2(uint8_t *src, const uint8_t *top, int w, int h, ptrdiff_t stride);
void ff_vvc_pred_h_8_avx2(uint8_t *src, const uint8_t *left, int w, int h, ptrdiff_t stride);
void ff_vvc_pred_h_16_avx2(uint8_t *src, const uint8_t *left, int w, int h, ptrdiff_t stride);
void ff_vvc_pred_dc_8_avx2(uint8_t *src, const uint8_t *top, const uint8_t *left, int w, int h, ptrdiff_t stride);
void ff_vvc_pred_dc_16_avx2(uint8_t *src, const uint8_t *top, const uint8_t *left, int w, int h, ptrdiff_t stride);

void ff_vvc_mip_matmul_4_avx2(uint16_t *dst, const int16_t *reduced, const uint8_t *matrix, int ow, int temp0, int max_val);
void ff_vvc_mip_matmul_8_avx2(uint16_t *dst, const int16_t *reduced, const uint8_t *matrix, int ow, int temp0, int max_val);
void ff_vvc_mip_matmul_7_avx2(uint16_t *dst, const int16_t *reduced, const uint8_t *matrix, int ow, int temp0, int max_val);
void ff_vvc_mip_upsample_v_8_avx2(uint8_t *src, const uint8_t *top, int w, int pred_size, int up_ver, ptrdiff_t stride);
void ff_vvc_mip_upsample_v_16_avx2(uint8_t *src, const uint8_t *top, int w, int pred_size, int up_ver, ptrdiff_t stride);

void ff_vvc_pred_angular_v_core_8_avx2(uint8_t *dst, const uint8_t *top, intptr_t wh, ptrdiff_t stride, int64_t pos_dp, const int8_t *filter_tbl);
void ff_vvc_pred_angular_v_core_10_avx2(uint8_t *dst, const uint8_t *top, intptr_t wh, ptrdiff_t stride, int64_t pos_dp, const int8_t *filter_tbl);
void ff_vvc_pred_angular_v_core_12_avx2(uint8_t *dst, const uint8_t *top, intptr_t wh, ptrdiff_t stride, int64_t pos_dp, const int8_t *filter_tbl);
void ff_vvc_transpose_8_avx2(uint8_t *dst, ptrdiff_t dst_stride, const uint8_t *src, int dst_w, int dst_h);
void ff_vvc_transpose_16_avx2(uint8_t *dst, ptrdiff_t dst_stride, const uint8_t *src, int dst_w, int dst_h);
void ff_vvc_pred_pdpc_v_8_avx2(uint8_t *src, const uint8_t *left, int w, int h, ptrdiff_t stride, int inv_angle, int nscale);
void ff_vvc_pred_pdpc_v_16_avx2(uint8_t *src, const uint8_t *left, int w, int h, ptrdiff_t stride, int inv_angle, int nscale);
void ff_vvc_pred_pdpc_h_8_avx2(uint8_t *src, const uint8_t *top, int w, int h, ptrdiff_t stride, int inv_angle, int nscale);
void ff_vvc_pred_pdpc_h_16_avx2(uint8_t *src, const uint8_t *top, int w, int h, ptrdiff_t stride, int inv_angle, int nscale);

/* pred_planar is one pointer taking a runtime width, so dispatch here. */
#define PLANAR_DISPATCH(bpc, pixtype, opt)                                     \
static av_noinline av_cold void vvc_pred_planar_narrow_##bpc(                  \
    uint8_t *_src, const uint8_t *_top, const uint8_t *_left,                  \
    const int w, const int h, const ptrdiff_t stride)                          \
{                                                                              \
    pixtype *src        = (pixtype *)_src;                                     \
    const pixtype *top  = (const pixtype *)_top;                               \
    const pixtype *left = (const pixtype *)_left;                              \
    const int logw  = av_log2(w);                                              \
    const int logh  = av_log2(h);                                              \
    const int size  = w * h;                                                   \
    const int shift = logw + logh + 1;                                         \
    for (int y = 0; y < h; y++)                                                \
        for (int x = 0; x < w; x++) {                                          \
            const int pv = ((h - 1 - y) * top[x]  + (y + 1) * left[h]) << logw;\
            const int ph = ((w - 1 - x) * left[y] + (x + 1) * top[w])  << logh;\
            src[y * stride + x] = (pv + ph + size) >> shift;                   \
        }                                                                      \
}                                                                              \
static void vvc_pred_planar_##bpc##_##opt(uint8_t *_src, const uint8_t *_top,  \
    const uint8_t *_left, const int w, const int h, const ptrdiff_t stride)    \
{                                                                              \
    static void (*const planar[])(uint8_t *src, const uint8_t *top,            \
        const uint8_t *left, int w, int h, ptrdiff_t stride) = {               \
        ff_vvc_pred_planar_w4_##bpc##_##opt,                                   \
        ff_vvc_pred_planar_w8_##bpc##_##opt,                                   \
        ff_vvc_pred_planar_w16_##bpc##_##opt,                                  \
        ff_vvc_pred_planar_w32_##bpc##_##opt,                                  \
        ff_vvc_pred_planar_w64_##bpc##_##opt,                                  \
    };                                                                         \
    if (w < 4) {                                                               \
        vvc_pred_planar_narrow_##bpc(_src, _top, _left, w, h, stride);         \
        return;                                                                \
    }                                                                          \
    av_assert2(w >= 4 && w <= 64 && !(w & (w - 1)));                           \
    planar[av_log2(w) - 2](_src, _top, _left, w, h, stride);                   \
}

PLANAR_DISPATCH( 8, uint8_t,  avx2)
PLANAR_DISPATCH(16, uint16_t, avx2)

#define VVC_INTRA_X86_WRAPPERS(bd, bpc, pixtype)                               \
static void vvc_pred_mip_##bd##_avx2(uint8_t *_src, const uint8_t *_top,       \
    const uint8_t *_left, const int w, const int h, const ptrdiff_t stride,    \
    int mode_id, int is_transposed)                                            \
{                                                                              \
    static const int boundary_sizes[] = { 2, 4, 4 };                           \
    static const int pred_sizes[]     = { 4, 4, 8 };                           \
    const int size_id       = ff_vvc_get_mip_size_id(w, h);                    \
    const int boundary_size = boundary_sizes[size_id];                         \
    const int pred_size     = pred_sizes[size_id];                             \
    const int in_size       = 2 * boundary_size - (size_id == 2);              \
    const uint8_t *matrix   = ff_vvc_get_mip_matrix(size_id, mode_id);         \
    const int up_hor        = w / pred_size;                                   \
    const int up_ver        = h / pred_size;                                   \
    const pixtype *top      = (const pixtype *)_top;                           \
    const pixtype *left     = (const pixtype *)_left;                          \
    pixtype *src            = (pixtype *)_src;                                 \
    int red_i[8];                                                              \
    int *red_t = red_i;                                                        \
    int *red_l = red_i + boundary_size;                                        \
    LOCAL_ALIGNED_32(int16_t, reduced, [8]);                                   \
    LOCAL_ALIGNED_32(uint16_t, pred, [64]);                                    \
    int off = 1, ow, temp0;                                                    \
                                                                               \
    if (is_transposed)                                                         \
        FFSWAP(int *, red_t, red_l);                                           \
    if (boundary_size == w) {                                                  \
        for (int i = 0; i < w; i++) red_t[i] = top[i];                         \
    } else {                                                                   \
        const int b_dwn = w / boundary_size;                                   \
        const int log2d = av_log2(b_dwn);                                      \
        const int rnd   = 1 << (log2d - 1);                                    \
        for (int i = 0; i < boundary_size; i++) {                              \
            int r = 0;                                                         \
            for (int j = 0; j < b_dwn; j++) r += top[i * b_dwn + j];           \
            red_t[i] = (r + rnd) >> log2d;                                     \
        }                                                                      \
    }                                                                          \
    if (boundary_size == h) {                                                  \
        for (int i = 0; i < h; i++) red_l[i] = left[i];                        \
    } else {                                                                   \
        const int b_dwn = h / boundary_size;                                   \
        const int log2d = av_log2(b_dwn);                                      \
        const int rnd   = 1 << (log2d - 1);                                    \
        for (int i = 0; i < boundary_size; i++) {                              \
            int r = 0;                                                         \
            for (int j = 0; j < b_dwn; j++) r += left[i * b_dwn + j];          \
            red_l[i] = (r + rnd) >> log2d;                                     \
        }                                                                      \
    }                                                                          \
    temp0 = red_i[0];                                                          \
    if (size_id != 2) {                                                        \
        off = 0;                                                               \
        ow  = (1 << (bd - 1)) - temp0;                                         \
    } else {                                                                   \
        ow  = red_i[1] - temp0;                                                \
    }                                                                          \
    reduced[0] = (int16_t)ow;                                                  \
    for (int i = 1; i < in_size; i++) {                                        \
        const int v = red_i[i + off] - temp0;                                  \
        reduced[i]  = (int16_t)v;                                              \
        ow         += v;                                                       \
    }                                                                          \
    if (size_id == 2)                                                          \
        reduced[7] = 0;                                                        \
    ow = 32 - 32 * ow;                                                         \
                                                                               \
    if (size_id == 0)                                                          \
        ff_vvc_mip_matmul_4_avx2(pred, reduced, matrix, ow, temp0, (1 << bd) - 1); \
    else if (size_id == 1)                                                     \
        ff_vvc_mip_matmul_8_avx2(pred, reduced, matrix, ow, temp0, (1 << bd) - 1); \
    else                                                                       \
        ff_vvc_mip_matmul_7_avx2(pred, reduced, matrix, ow, temp0, (1 << bd) - 1); \
                                                                               \
    if (up_hor == 1) {                                                         \
        for (int ry = 0; ry < pred_size; ry++) {                               \
            pixtype *row = src + ((ry + 1) * up_ver - 1) * stride;             \
            for (int rx = 0; rx < pred_size; rx++)                             \
                row[rx] = (pixtype)(is_transposed ? pred[rx * pred_size + ry]  \
                                                  : pred[ry * pred_size + rx]);\
        }                                                                      \
    } else {                                                                   \
        const int log_uh = av_log2(up_hor);                                    \
        const int rnd_uh = up_hor >> 1;                                        \
        for (int ry = 0; ry < pred_size; ry++) {                               \
            const int ay = (ry + 1) * up_ver - 1;                              \
            pixtype *row = src + ay * stride;                                  \
            int bef      = left[ay];                                           \
            for (int rx = 0; rx < pred_size; rx++) {                           \
                const int aft = is_transposed ? pred[rx * pred_size + ry]      \
                                              : pred[ry * pred_size + rx];     \
                for (int k = 1; k < up_hor; k++)                               \
                    row[rx * up_hor + k - 1] =                                 \
                        (pixtype)(((up_hor - k) * bef + k * aft + rnd_uh) >> log_uh); \
                row[(rx + 1) * up_hor - 1] = (pixtype)aft;                     \
                bef = aft;                                                     \
            }                                                                  \
        }                                                                      \
    }                                                                          \
    if (up_ver > 1)                                                            \
        ff_vvc_mip_upsample_v_##bpc##_avx2(_src, _top, w, pred_size, up_ver, stride); \
}                                                                              \
static void vvc_pred_angular_v_##bd##_avx2(uint8_t *src, const uint8_t *top,   \
    const uint8_t *left, const int w, const int h, const ptrdiff_t stride,     \
    const int c_idx, const int mode, const int ref_idx, const int filter_flag, \
    const int need_pdpc)                                                       \
{                                                                              \
    const int dp   = ff_vvc_intra_pred_angle_derive(mode);                     \
    const int pos0 = (1 + ref_idx) * dp;                                       \
    const int8_t *filter_tbl = c_idx ? NULL : ff_vvc_intra_luma_filter[filter_flag][0]; \
    if (w < 4) {                                                               \
        pixtype *dst = (pixtype *)src;                                         \
        const pixtype *tp = (const pixtype *)top - (1 + ref_idx);              \
        int pos = pos0;                                                        \
        for (int y = 0; y < h; y++) {                                          \
            const int idx  = (pos >> 5) + ref_idx;                             \
            const int fact = pos & 31;                                         \
            for (int x = 0; x < w; x++) {                                      \
                const pixtype *p = tp + x + idx;                               \
                if (!fact && (c_idx || !filter_flag))                          \
                    dst[x] = p[1];                                             \
                else if (!c_idx) {                                             \
                    const int8_t *f = ff_vvc_intra_luma_filter[filter_flag][fact]; \
                    dst[x] = av_clip_uintp2((p[0]*f[0] + p[1]*f[1] + p[2]*f[2] + p[3]*f[3] + 32) >> 6, bd); \
                } else                                                         \
                    dst[x] = ((32 - fact) * p[1] + fact * p[2] + 16) >> 5;     \
            }                                                                  \
            dst += stride;                                                     \
            pos += dp;                                                         \
        }                                                                      \
        return;                                                                \
    }                                                                          \
    {                                                                          \
        const intptr_t wh   = ((intptr_t)h << 16) | w;                         \
        const int64_t posdp = ((int64_t)dp << 32) | (uint32_t)pos0;            \
        ff_vvc_pred_angular_v_core_##bd##_avx2(src, top, wh, stride, posdp, filter_tbl); \
    }                                                                          \
    if (need_pdpc) {                                                           \
        const int inv_angle = ff_vvc_intra_inv_angle_derive(dp);               \
        const int nscale    = ff_vvc_nscale_derive(w, h, mode);                \
        ff_vvc_pred_pdpc_v_##bpc##_avx2(src, left, w, h, stride, inv_angle, nscale); \
    }                                                                          \
}                                                                              \
static void vvc_pred_angular_h_##bd##_avx2(uint8_t *src, const uint8_t *top,   \
    const uint8_t *left, const int w, const int h, const ptrdiff_t stride,     \
    const int c_idx, const int mode, const int ref_idx, const int filter_flag, \
    const int need_pdpc)                                                       \
{                                                                              \
    const int dp   = ff_vvc_intra_pred_angle_derive(mode);                     \
    const int pos0 = (1 + ref_idx) * dp;                                       \
    if (w < 4 || h < 4) {                                                      \
        pixtype *dst = (pixtype *)src;                                         \
        const pixtype *lp = (const pixtype *)left - (1 + ref_idx);             \
        for (int y = 0; y < h; y++) {                                          \
            int pos = pos0;                                                    \
            for (int x = 0; x < w; x++) {                                      \
                const int idx  = (pos >> 5) + ref_idx;                         \
                const int fact = pos & 31;                                     \
                const pixtype *p = lp + y + idx;                               \
                if (!fact && (c_idx || !filter_flag))                          \
                    dst[x] = p[1];                                             \
                else if (!c_idx) {                                             \
                    const int8_t *f = ff_vvc_intra_luma_filter[filter_flag][fact]; \
                    dst[x] = av_clip_uintp2((p[0]*f[0] + p[1]*f[1] + p[2]*f[2] + p[3]*f[3] + 32) >> 6, bd); \
                } else                                                         \
                    dst[x] = ((32 - fact) * p[1] + fact * p[2] + 16) >> 5;     \
                pos += dp;                                                     \
            }                                                                  \
            dst += stride;                                                     \
        }                                                                      \
        return;                                                                \
    }                                                                          \
    {                                                                          \
        LOCAL_ALIGNED_32(pixtype, tmp, [64 * 64]);                             \
        const int8_t *filter_tbl = c_idx ? NULL : ff_vvc_intra_luma_filter[filter_flag][0]; \
        const intptr_t wh        = ((intptr_t)w << 16) | h;                    \
        const int64_t posdp      = ((int64_t)dp << 32) | (uint32_t)pos0;       \
        ff_vvc_pred_angular_v_core_##bd##_avx2((uint8_t *)tmp, left, wh, h, posdp, filter_tbl); \
        ff_vvc_transpose_##bpc##_avx2(src, stride, (const uint8_t *)tmp, w, h);\
        if (need_pdpc) {                                                       \
            const int inv_angle = ff_vvc_intra_inv_angle_derive(dp);           \
            const int nscale    = ff_vvc_nscale_derive(w, h, mode);            \
            ff_vvc_pred_pdpc_h_##bpc##_avx2(src, top, w, h, stride, inv_angle, nscale); \
        }                                                                      \
    }                                                                          \
}

VVC_INTRA_X86_WRAPPERS( 8,  8, uint8_t)
VVC_INTRA_X86_WRAPPERS(10, 16, uint16_t)
VVC_INTRA_X86_WRAPPERS(12, 16, uint16_t)

#define INTRA_INIT(bd, bpc, opt) do {                                          \
    c->intra.pred_planar    = vvc_pred_planar_##bpc##_##opt;                   \
    c->intra.pred_dc        = ff_vvc_pred_dc_##bpc##_##opt;                    \
    c->intra.pred_v         = ff_vvc_pred_v_##bpc##_##opt;                     \
    c->intra.pred_h         = ff_vvc_pred_h_##bpc##_##opt;                     \
    c->intra.pred_mip       = vvc_pred_mip_##bd##_##opt;                       \
    c->intra.pred_angular_v = vvc_pred_angular_v_##bd##_##opt;                 \
    c->intra.pred_angular_h = vvc_pred_angular_h_##bd##_##opt;                 \
} while (0)

void ff_vvc_add_residual_8_avx2(uint8_t *dst, const int *res, int w, int h, ptrdiff_t stride);
void ff_vvc_add_residual_10_avx2(uint8_t *dst, const int *res, int w, int h, ptrdiff_t stride);
void ff_vvc_add_residual_12_avx2(uint8_t *dst, const int *res, int w, int h, ptrdiff_t stride);
void ff_vvc_itx_scale_avx2(int *coeffs, int count, int shift);

void ff_vvc_itx_matmul_4_avx2(int *coeffs, ptrdiff_t step, size_t nz, const int8_t *matrix);
void ff_vvc_itx_matmul_8_avx2(int *coeffs, ptrdiff_t step, size_t nz, const int8_t *matrix);
void ff_vvc_itx_matmul_16_avx2(int *coeffs, ptrdiff_t step, size_t nz, const int8_t *matrix);
void ff_vvc_itx_matmul_32_avx2(int *coeffs, ptrdiff_t step, size_t nz, const int8_t *matrix);

void ff_vvc_inv_dct2_8_avx2(int *coeffs, ptrdiff_t step, size_t nz);
void ff_vvc_inv_dct2_16_avx2(int *coeffs, ptrdiff_t step, size_t nz);
void ff_vvc_inv_dct2_32_avx2(int *coeffs, ptrdiff_t step, size_t nz);
void ff_vvc_inv_dct2_64_avx2(int *coeffs, ptrdiff_t step, size_t nz);

#define COL_ITX_PROTOS(M)                                                      \
void ff_vvc_itx_col_matmul_4_##M##_avx2(int *coeffs, ptrdiff_t stride, size_t nz, const int8_t *matrix, int shift0, int maxv); \
void ff_vvc_itx_col_matmul_8_##M##_avx2(int *coeffs, ptrdiff_t stride, size_t nz, const int8_t *matrix, int shift0, int maxv); \
void ff_vvc_itx_col_matmul_16_##M##_avx2(int *coeffs, ptrdiff_t stride, size_t nz, const int8_t *matrix, int shift0, int maxv);\
void ff_vvc_itx_col_matmul_32_##M##_avx2(int *coeffs, ptrdiff_t stride, size_t nz, const int8_t *matrix, int shift0, int maxv);\
void ff_vvc_itx_col_dct2_4_##M##_avx2(int *coeffs, ptrdiff_t stride, size_t nz, int shift0, int maxv);  \
void ff_vvc_itx_col_dct2_8_##M##_avx2(int *coeffs, ptrdiff_t stride, size_t nz, int shift0, int maxv);  \
void ff_vvc_itx_col_dct2_16_##M##_avx2(int *coeffs, ptrdiff_t stride, size_t nz, int shift0, int maxv); \
void ff_vvc_itx_col_dct2_32_##M##_avx2(int *coeffs, ptrdiff_t stride, size_t nz, int shift0, int maxv); \
void ff_vvc_itx_col_dct2_64_##M##_avx2(int *coeffs, ptrdiff_t stride, size_t nz, int shift0, int maxv);

COL_ITX_PROTOS(4)
COL_ITX_PROTOS(8)

#define ITX_MATMUL_WRAPPER(type, S)                                            \
static void vvc_inv_##type##_##S##_avx2(int *coeffs, ptrdiff_t step, size_t nz)\
{                                                                              \
    ff_vvc_itx_matmul_##S##_avx2(coeffs, step, nz, &ff_vvc_##type##_##S##x##S[0][0]); \
}

ITX_MATMUL_WRAPPER(dst7,  4)
ITX_MATMUL_WRAPPER(dst7,  8)
ITX_MATMUL_WRAPPER(dst7, 16)
ITX_MATMUL_WRAPPER(dst7, 32)
ITX_MATMUL_WRAPPER(dct8,  4)
ITX_MATMUL_WRAPPER(dct8,  8)
ITX_MATMUL_WRAPPER(dct8, 16)
ITX_MATMUL_WRAPPER(dct8, 32)

static void vvc_itx_2d_avx2(int *coeffs, const int w, const int h,
    const size_t nzw, const size_t nzh,
    const enum VVCTxType trh, const enum VVCTxType trv,
    const int shift0, const int shift1, const int log2_transform_range)
{
    static void (*const col_dct2_8[])(int *, ptrdiff_t, size_t, int, int) = {
        ff_vvc_itx_col_dct2_4_8_avx2,  ff_vvc_itx_col_dct2_8_8_avx2,
        ff_vvc_itx_col_dct2_16_8_avx2, ff_vvc_itx_col_dct2_32_8_avx2,
        ff_vvc_itx_col_dct2_64_8_avx2,
    };
    static void (*const col_dct2_4[])(int *, ptrdiff_t, size_t, int, int) = {
        ff_vvc_itx_col_dct2_4_4_avx2,  ff_vvc_itx_col_dct2_8_4_avx2,
        ff_vvc_itx_col_dct2_16_4_avx2, ff_vvc_itx_col_dct2_32_4_avx2,
        ff_vvc_itx_col_dct2_64_4_avx2,
    };
    static void (*const col_mm_8[])(int *, ptrdiff_t, size_t, const int8_t *, int, int) = {
        ff_vvc_itx_col_matmul_4_8_avx2,  ff_vvc_itx_col_matmul_8_8_avx2,
        ff_vvc_itx_col_matmul_16_8_avx2, ff_vvc_itx_col_matmul_32_8_avx2,
    };
    static void (*const col_mm_4[])(int *, ptrdiff_t, size_t, const int8_t *, int, int) = {
        ff_vvc_itx_col_matmul_4_4_avx2,  ff_vvc_itx_col_matmul_8_4_avx2,
        ff_vvc_itx_col_matmul_16_4_avx2, ff_vvc_itx_col_matmul_32_4_avx2,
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
            ff_vvc_inv_dct2_2, ff_vvc_inv_dct2_4, ff_vvc_inv_dct2_8_avx2,
            ff_vvc_inv_dct2_16_avx2, ff_vvc_inv_dct2_32_avx2, ff_vvc_inv_dct2_64_avx2,
        },
        [VVC_DST7] = {
            NULL, vvc_inv_dst7_4_avx2, vvc_inv_dst7_8_avx2,
            vvc_inv_dst7_16_avx2, vvc_inv_dst7_32_avx2, NULL,
        },
        [VVC_DCT8] = {
            NULL, vvc_inv_dct8_4_avx2, vvc_inv_dct8_8_avx2,
            vvc_inv_dct8_16_avx2, vvc_inv_dct8_32_avx2, NULL,
        },
    };
    const int log2_h = av_log2(h);
    const int log2_w = av_log2(w);
    const int max_val = (1 << log2_transform_range) - 1;
    const int add0    = 1 << (shift0 - 1);
    size_t x = 0;

    if (h >= 4) {
        const int idx = log2_h - 2;
        if (trv == VVC_DCT2) {
            for (; x + 8 <= nzw; x += 8)
                col_dct2_8[idx](coeffs + x, w, nzh, shift0, max_val);
            if (x + 4 <= nzw) {
                col_dct2_4[idx](coeffs + x, w, nzh, shift0, max_val);
                x += 4;
            }
        } else {
            const int8_t *mat = (trv == VVC_DST7) ? dst7_mats[idx] : dct8_mats[idx];
            for (; x + 8 <= nzw; x += 8)
                col_mm_8[idx](coeffs + x, w, nzh, mat, shift0, max_val);
            if (x + 4 <= nzw) {
                col_mm_4[idx](coeffs + x, w, nzh, mat, shift0, max_val);
                x += 4;
            }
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
    ff_vvc_itx_scale_avx2(coeffs, w * h, shift1);
}

#define ITX_INIT(bd, opt) do {                                                 \
    c->itx.add_residual                 = ff_vvc_add_residual_##bd##_##opt;    \
    c->itx.itx[VVC_DCT2][VVC_TX_SIZE_8]  = ff_vvc_inv_dct2_8_##opt;            \
    c->itx.itx[VVC_DCT2][VVC_TX_SIZE_16] = ff_vvc_inv_dct2_16_##opt;           \
    c->itx.itx[VVC_DCT2][VVC_TX_SIZE_32] = ff_vvc_inv_dct2_32_##opt;           \
    c->itx.itx[VVC_DCT2][VVC_TX_SIZE_64] = ff_vvc_inv_dct2_64_##opt;           \
    c->itx.itx[VVC_DST7][VVC_TX_SIZE_4]  = vvc_inv_dst7_4_##opt;               \
    c->itx.itx[VVC_DST7][VVC_TX_SIZE_8]  = vvc_inv_dst7_8_##opt;               \
    c->itx.itx[VVC_DST7][VVC_TX_SIZE_16] = vvc_inv_dst7_16_##opt;              \
    c->itx.itx[VVC_DST7][VVC_TX_SIZE_32] = vvc_inv_dst7_32_##opt;              \
    c->itx.itx[VVC_DCT8][VVC_TX_SIZE_4]  = vvc_inv_dct8_4_##opt;               \
    c->itx.itx[VVC_DCT8][VVC_TX_SIZE_8]  = vvc_inv_dct8_8_##opt;               \
    c->itx.itx[VVC_DCT8][VVC_TX_SIZE_16] = vvc_inv_dct8_16_##opt;              \
    c->itx.itx[VVC_DCT8][VVC_TX_SIZE_32] = vvc_inv_dct8_32_##opt;              \
    c->itx.itx_2d                        = vvc_itx_2d_##opt;                   \
} while (0)

void ff_vvc_lmcs_filter_8_avx2(uint8_t *dst, ptrdiff_t dst_stride, int width, int height, const void *lut);
void ff_vvc_lmcs_filter_10_avx2(uint8_t *dst, ptrdiff_t dst_stride, int width, int height, const void *lut);
void ff_vvc_lmcs_filter_12_avx2(uint8_t *dst, ptrdiff_t dst_stride, int width, int height, const void *lut);

void ff_vvc_alf_recon_coeff_and_clip_8_avx2(int16_t *coeff, int16_t *clip, const int *class_idx,
    const int *transpose_idx, int size, const int16_t *coeff_set, const uint8_t *clip_idx_set, const uint8_t *class_to_filt);
void ff_vvc_alf_recon_coeff_and_clip_10_avx2(int16_t *coeff, int16_t *clip, const int *class_idx,
    const int *transpose_idx, int size, const int16_t *coeff_set, const uint8_t *clip_idx_set, const uint8_t *class_to_filt);
void ff_vvc_alf_recon_coeff_and_clip_12_avx2(int16_t *coeff, int16_t *clip, const int *class_idx,
    const int *transpose_idx, int size, const int16_t *coeff_set, const uint8_t *clip_idx_set, const uint8_t *class_to_filt);

void ff_vvc_alf_filter_cc_row_8_avx2(uint8_t *dst, const uint8_t *s0, const uint8_t *s1,
    const uint8_t *s2, const uint8_t *s3, int width, const int16_t *filter, int hs);
void ff_vvc_alf_filter_cc_row_10_avx2(uint8_t *dst, const uint8_t *s0, const uint8_t *s1,
    const uint8_t *s2, const uint8_t *s3, int width, const int16_t *filter, int hs);
void ff_vvc_alf_filter_cc_row_12_avx2(uint8_t *dst, const uint8_t *s0, const uint8_t *s1,
    const uint8_t *s2, const uint8_t *s3, int width, const int16_t *filter, int hs);

void ff_vvc_put_gpm_8_avx2(uint8_t *dst, ptrdiff_t dst_stride, intptr_t dim,
    const int16_t *src0, const int16_t *src1, const uint8_t *weights, intptr_t step_xy);
void ff_vvc_put_gpm_10_avx2(uint8_t *dst, ptrdiff_t dst_stride, intptr_t dim,
    const int16_t *src0, const int16_t *src1, const uint8_t *weights, intptr_t step_xy);
void ff_vvc_put_gpm_12_avx2(uint8_t *dst, ptrdiff_t dst_stride, intptr_t dim,
    const int16_t *src0, const int16_t *src1, const uint8_t *weights, intptr_t step_xy);

void ff_vvc_apply_prof_avx2(int16_t *dst, const int16_t *src, const int16_t *diff_mv_x, const int16_t *diff_mv_y);
void ff_vvc_apply_prof_uni_8_avx2(uint8_t *dst, ptrdiff_t dst_stride, const int16_t *src, const int16_t *diff_mv_x, const int16_t *diff_mv_y);
void ff_vvc_apply_prof_uni_10_avx2(uint8_t *dst, ptrdiff_t dst_stride, const int16_t *src, const int16_t *diff_mv_x, const int16_t *diff_mv_y);
void ff_vvc_apply_prof_uni_12_avx2(uint8_t *dst, ptrdiff_t dst_stride, const int16_t *src, const int16_t *diff_mv_x, const int16_t *diff_mv_y);
void ff_vvc_apply_prof_uni_w_8_avx2(uint8_t *dst, ptrdiff_t dst_stride, const int16_t *src, const int16_t *diff_mv_x, const int16_t *diff_mv_y, int64_t wx_ox, int shift);
void ff_vvc_apply_prof_uni_w_10_avx2(uint8_t *dst, ptrdiff_t dst_stride, const int16_t *src, const int16_t *diff_mv_x, const int16_t *diff_mv_y, int64_t wx_ox, int shift);
void ff_vvc_apply_prof_uni_w_12_avx2(uint8_t *dst, ptrdiff_t dst_stride, const int16_t *src, const int16_t *diff_mv_x, const int16_t *diff_mv_y, int64_t wx_ox, int shift);

void ff_vvc_lf_luma_strong_h_8_avx2(uint8_t *pix, ptrdiff_t stride, int tc, int flags);
void ff_vvc_lf_luma_strong_h_16_avx2(uint8_t *pix, ptrdiff_t stride, int tc, int flags);
void ff_vvc_lf_luma_strong_v_8_avx2(uint8_t *pix, ptrdiff_t stride, int tc, int flags);
void ff_vvc_lf_luma_strong_v_16_avx2(uint8_t *pix, ptrdiff_t stride, int tc, int flags);
void ff_vvc_lf_luma_weak_h_8_avx2(uint8_t *pix, ptrdiff_t stride, int tc, int flags);
void ff_vvc_lf_luma_weak_h_10_avx2(uint8_t *pix, ptrdiff_t stride, int tc, int flags);
void ff_vvc_lf_luma_weak_h_12_avx2(uint8_t *pix, ptrdiff_t stride, int tc, int flags);
void ff_vvc_lf_luma_weak_v_8_avx2(uint8_t *pix, ptrdiff_t stride, int tc, int flags);
void ff_vvc_lf_luma_weak_v_10_avx2(uint8_t *pix, ptrdiff_t stride, int tc, int flags);
void ff_vvc_lf_luma_weak_v_12_avx2(uint8_t *pix, ptrdiff_t stride, int tc, int flags);
void ff_vvc_lf_luma_large_h_8_avx2(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int mp, int mq);
void ff_vvc_lf_luma_large_h_16_avx2(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int mp, int mq);
void ff_vvc_lf_luma_large_v_8_avx2(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int mp, int mq);
void ff_vvc_lf_luma_large_v_16_avx2(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int mp, int mq);

void ff_vvc_lf_chroma_strong_h_8_avx2(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int sz);
void ff_vvc_lf_chroma_strong_h_16_avx2(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int sz);
void ff_vvc_lf_chroma_strong_v_8_avx2(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int sz);
void ff_vvc_lf_chroma_strong_v_16_avx2(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int sz);
void ff_vvc_lf_chroma_weak_h_8_avx2(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int sz);
void ff_vvc_lf_chroma_weak_h_10_avx2(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int sz);
void ff_vvc_lf_chroma_weak_h_12_avx2(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int sz);
void ff_vvc_lf_chroma_weak_v_8_avx2(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int sz);
void ff_vvc_lf_chroma_weak_v_10_avx2(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int sz);
void ff_vvc_lf_chroma_weak_v_12_avx2(uint8_t *pix, ptrdiff_t stride, int tc, int flags, int sz);

#define VVC_TC_SCALE_8(t)  (((t) + 2) >> 2)
#define VVC_TC_SCALE_10(t) (t)
#define VVC_TC_SCALE_12(t) ((t) << 2)

#define VVC_FILTER_X86_WRAPPERS(bd, bpc, pixtype)                              \
static void vvc_alf_filter_cc_##bd##_avx2(uint8_t *dst, ptrdiff_t dst_stride,  \
    const uint8_t *luma, ptrdiff_t luma_stride, int width, int height,         \
    int hs, int vs, const int16_t *filter, int vb_pos)                         \
{                                                                              \
    for (int y = 0; y < height; y++) {                                         \
        const int pos = y << vs;                                               \
        if (!vs && (pos == vb_pos || pos == vb_pos + 1))                       \
            continue;                                                          \
        {                                                                      \
            const uint8_t *src = luma + (ptrdiff_t)pos * luma_stride;          \
            const uint8_t *s0 = src - luma_stride;                             \
            const uint8_t *s1 = src;                                           \
            const uint8_t *s2 = src + luma_stride;                             \
            const uint8_t *s3 = src + 2 * luma_stride;                         \
            if (pos == vb_pos - 2 || pos == vb_pos + 1)                        \
                s3 = s2;                                                       \
            else if (pos == vb_pos - 1 || pos == vb_pos)                       \
                s3 = s2 = s0 = s1;                                             \
            ff_vvc_alf_filter_cc_row_##bd##_avx2(dst + y * dst_stride,         \
                                                 s0, s1, s2, s3,               \
                                                 width, filter, hs);           \
        }                                                                      \
    }                                                                          \
}                                                                              \
                                                                               \
static void vvc_put_gpm_##bd##_avx2(uint8_t *dst, ptrdiff_t dst_stride,        \
    int width, int height, const int16_t *src0, const int16_t *src1,           \
    const uint8_t *weights, int step_x, int step_y)                            \
{                                                                              \
    const int sx_code      = (step_x == 1) ? 0 : (step_x == 2) ? 1 :           \
                             (step_x == -1) ? 2 : 3;                           \
    const intptr_t dim     = ((intptr_t)height << 16) | width;                 \
    const intptr_t step_xy = ((intptr_t)step_y << 2) | sx_code;                \
    ff_vvc_put_gpm_##bd##_avx2(dst, dst_stride, dim, src0, src1, weights, step_xy); \
}                                                                              \
                                                                               \
static void vvc_apply_prof_uni_w_##bd##_avx2(uint8_t *dst, ptrdiff_t dst_stride, \
    const int16_t *src, const int16_t *diff_mv_x, const int16_t *diff_mv_y,    \
    int denom, int wx, int _ox)                                                \
{                                                                              \
    const int shift     = denom + FFMAX(2, 14 - bd);                           \
    const int ox        = _ox * (1 << (bd - 8));                               \
    const int64_t wx_ox = ((int64_t)ox << 32) | (uint32_t)wx;                  \
    ff_vvc_apply_prof_uni_w_##bd##_avx2(dst, dst_stride, src, diff_mv_x, diff_mv_y, wx_ox, shift); \
}                                                                              \
                                                                               \
static av_always_inline void vvc_lf_luma_##bd##_avx2(uint8_t *_pix,            \
    ptrdiff_t stride, const int32_t *_beta, const int32_t *_tc,                \
    const uint8_t *_no_p, const uint8_t *_no_q,                                \
    const uint8_t *_max_len_p, const uint8_t *_max_len_q,                      \
    int hor_ctu_edge, int vertical)                                            \
{                                                                              \
    const ptrdiff_t xstride = vertical ? 1 : (stride / (ptrdiff_t)sizeof(pixtype)); \
    const ptrdiff_t ystride = vertical ? (stride / (ptrdiff_t)sizeof(pixtype)) : 1; \
    for (int i = 0; i < 2; i++) {                                              \
        const int tc = VVC_TC_SCALE_##bd(_tc[i]);                              \
        if (!tc)                                                               \
            continue;                                                          \
        {                                                                      \
            pixtype *pix = (pixtype *)_pix + i * 4 * ystride;                  \
            uint8_t *bpix = (uint8_t *)pix;                                    \
            const int p0  = pix[-1 * xstride], p1 = pix[-2 * xstride], p2 = pix[-3 * xstride]; \
            const int q0  = pix[ 0 * xstride], q1 = pix[ 1 * xstride], q2 = pix[ 2 * xstride]; \
            const int tp0 = pix[-1 * xstride + 3 * ystride], tp1 = pix[-2 * xstride + 3 * ystride], tp2 = pix[-3 * xstride + 3 * ystride]; \
            const int tq0 = pix[ 0 * xstride + 3 * ystride], tq1 = pix[ 1 * xstride + 3 * ystride], tq2 = pix[ 2 * xstride + 3 * ystride]; \
            const int dp0 = abs(p2 - 2 * p1 + p0);                             \
            const int dq0 = abs(q2 - 2 * q1 + q0);                             \
            const int dp3 = abs(tp2 - 2 * tp1 + tp0);                          \
            const int dq3 = abs(tq2 - 2 * tq1 + tq0);                          \
            const int d0  = dp0 + dq0;                                         \
            const int d3  = dp3 + dq3;                                         \
            const int tc25 = (tc * 5 + 1) >> 1;                                \
            const int no_p = _no_p[i], no_q = _no_q[i];                        \
            int max_len_p = _max_len_p[i], max_len_q = _max_len_q[i];          \
            const int large_p = (max_len_p > 3 && !hor_ctu_edge);              \
            const int large_q = (max_len_q > 3);                               \
            const int beta   = _beta[i] << (bd - 8);                           \
            const int beta_3 = beta >> 3;                                      \
            const int beta_2 = beta >> 2;                                      \
            const int base_flags = (no_p ? 1 : 0) | (no_q ? 2 : 0);            \
                                                                               \
            if (large_p || large_q) {                                          \
                const int dp0l = large_p ? ((dp0 + abs(pix[-6*xstride] - 2*pix[-5*xstride] + pix[-4*xstride]) + 1) >> 1) : dp0; \
                const int dq0l = large_q ? ((dq0 + abs(pix[ 5*xstride] - 2*pix[ 4*xstride] + pix[ 3*xstride]) + 1) >> 1) : dq0; \
                const int dp3l = large_p ? ((dp3 + abs(pix[-6*xstride + 3*ystride] - 2*pix[-5*xstride + 3*ystride] + pix[-4*xstride + 3*ystride]) + 1) >> 1) : dp3; \
                const int dq3l = large_q ? ((dq3 + abs(pix[ 5*xstride + 3*ystride] - 2*pix[ 4*xstride + 3*ystride] + pix[ 3*xstride + 3*ystride]) + 1) >> 1) : dq3; \
                const int d0l  = dp0l + dq0l;                                  \
                const int d3l  = dp3l + dq3l;                                  \
                const int beta53 = (beta * 3) >> 5;                            \
                const int beta_4 = beta >> 4;                                  \
                max_len_p = large_p ? max_len_p : 3;                           \
                max_len_q = large_q ? max_len_q : 3;                           \
                if (d0l + d3l < beta) {                                        \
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
                    if (sp0 + sq0 < beta53 && abs(p0 - q0) < tc25 &&           \
                        sp3 + sq3 < beta53 && abs(tp0 - tq0) < tc25 &&         \
                        (d0l << 1) < beta_4 && (d3l << 1) < beta_4) {          \
                        if (vertical)                                          \
                            ff_vvc_lf_luma_large_v_##bpc##_avx2(bpix, stride, tc, base_flags, max_len_p, max_len_q); \
                        else                                                   \
                            ff_vvc_lf_luma_large_h_##bpc##_avx2(bpix, stride, tc, base_flags, max_len_p, max_len_q); \
                        continue;                                              \
                    }                                                          \
                }                                                              \
            }                                                                  \
            if (d0 + d3 < beta) {                                              \
                if (max_len_p > 2 && max_len_q > 2 &&                          \
                    abs(pix[-4*xstride] - p0) + abs(pix[3*xstride] - q0) < beta_3 && abs(p0 - q0) < tc25 && \
                    abs(pix[-4*xstride + 3*ystride] - tp0) + abs(pix[3*xstride + 3*ystride] - tq0) < beta_3 && abs(tp0 - tq0) < tc25 && \
                    (d0 << 1) < beta_2 && (d3 << 1) < beta_2) {                \
                    if (vertical)                                              \
                        ff_vvc_lf_luma_strong_v_##bpc##_avx2(bpix, stride, tc, base_flags); \
                    else                                                       \
                        ff_vvc_lf_luma_strong_h_##bpc##_avx2(bpix, stride, tc, base_flags); \
                } else {                                                       \
                    int wflags = base_flags;                                   \
                    if (max_len_p > 1 && max_len_q > 1) {                      \
                        if (dp0 + dp3 < ((beta + (beta >> 1)) >> 3))           \
                            wflags |= 4;                                       \
                        if (dq0 + dq3 < ((beta + (beta >> 1)) >> 3))           \
                            wflags |= 8;                                       \
                    }                                                          \
                    if (vertical)                                              \
                        ff_vvc_lf_luma_weak_v_##bd##_avx2(bpix, stride, tc, wflags); \
                    else                                                       \
                        ff_vvc_lf_luma_weak_h_##bd##_avx2(bpix, stride, tc, wflags); \
                }                                                              \
            }                                                                  \
        }                                                                      \
    }                                                                          \
}                                                                              \
                                                                               \
static void vvc_h_lf_luma_##bd##_avx2(uint8_t *pix, ptrdiff_t stride,          \
    const int32_t *beta, const int32_t *tc, const uint8_t *no_p, const uint8_t *no_q, \
    const uint8_t *max_len_p, const uint8_t *max_len_q, int hor_ctu_edge)      \
{                                                                              \
    vvc_lf_luma_##bd##_avx2(pix, stride, beta, tc, no_p, no_q, max_len_p, max_len_q, hor_ctu_edge, 0); \
}                                                                              \
                                                                               \
static void vvc_v_lf_luma_##bd##_avx2(uint8_t *pix, ptrdiff_t stride,          \
    const int32_t *beta, const int32_t *tc, const uint8_t *no_p, const uint8_t *no_q, \
    const uint8_t *max_len_p, const uint8_t *max_len_q, int hor_ctu_edge)      \
{                                                                              \
    vvc_lf_luma_##bd##_avx2(pix, stride, beta, tc, no_p, no_q, max_len_p, max_len_q, hor_ctu_edge, 1); \
}                                                                              \
                                                                               \
static av_always_inline void vvc_lf_chroma_##bd##_avx2(uint8_t *_pix,          \
    ptrdiff_t stride, const int32_t *_beta, const int32_t *_tc,                \
    const uint8_t *_no_p, const uint8_t *_no_q,                                \
    const uint8_t *_max_len_p, const uint8_t *_max_len_q,                      \
    int shift, int vertical)                                                   \
{                                                                              \
    const ptrdiff_t xstride = vertical ? 1 : (stride / (ptrdiff_t)sizeof(pixtype)); \
    const ptrdiff_t ystride = vertical ? (stride / (ptrdiff_t)sizeof(pixtype)) : 1; \
    const int size = shift ? 2 : 4;                                            \
    const int end  = 8 / size;                                                 \
    const ptrdiff_t nstep = shift ? ystride : 3 * ystride;                     \
    for (int i = 0; i < end; i++) {                                            \
        const int tc = VVC_TC_SCALE_##bd(_tc[i]);                              \
        if (!tc)                                                               \
            continue;                                                          \
        {                                                                      \
            uint8_t max_len_p = _max_len_p[i], max_len_q = _max_len_q[i];      \
            if (!max_len_p || !max_len_q)                                      \
                continue;                                                      \
            {                                                                  \
                pixtype *pix  = (pixtype *)_pix + i * size * ystride;          \
                uint8_t *bpix = (uint8_t *)pix;                                \
                const int base_flags = (_no_p[i] ? 1 : 0) | (_no_q[i] ? 2 : 0);\
                if (max_len_q == 3) {                                          \
                    const int beta   = _beta[i] << (bd - 8);                   \
                    const int beta_3 = beta >> 3;                              \
                    const int beta_2 = beta >> 2;                              \
                    const int tc25   = (tc * 5 + 1) >> 1;                      \
                    const int p1 = pix[-2*xstride], p0 = pix[-1*xstride];      \
                    const int q0 = pix[ 0*xstride], q1 = pix[ 1*xstride], q2 = pix[2*xstride]; \
                    const int p2 = (max_len_p == 1) ? p1 : pix[-3*xstride];    \
                    const int p3 = (max_len_p == 1) ? p1 : pix[-4*xstride];    \
                    const int p1n = pix[-2*xstride + nstep], p0n = pix[-1*xstride + nstep]; \
                    const int p2n = (max_len_p == 1) ? p1n : pix[-3*xstride + nstep]; \
                    const int q0n = pix[0*xstride + nstep], q1n = pix[1*xstride + nstep], q2n = pix[2*xstride + nstep]; \
                    const int d0 = abs(p2 - 2*p1 + p0) + abs(q2 - 2*q1 + q0);  \
                    const int d1 = abs(p2n - 2*p1n + p0n) + abs(q2n - 2*q1n + q0n); \
                    if (d0 + d1 < beta) {                                      \
                        const int p3n = (max_len_p == 1) ? p1n : pix[-4*xstride + nstep]; \
                        const int q3n = pix[3*xstride + nstep];                \
                        const int dsam0 = (d0 << 1) < beta_2 && (abs(p3 - p0) + abs(q0 - pix[3*xstride]) < beta_3) && abs(p0 - q0) < tc25; \
                        const int dsam1 = (d1 << 1) < beta_2 && (abs(p3n - p0n) + abs(q0n - q3n) < beta_3) && abs(p0n - q0n) < tc25; \
                        if (!dsam0 || !dsam1)                                  \
                            max_len_p = max_len_q = 1;                         \
                    } else {                                                   \
                        max_len_p = max_len_q = 1;                             \
                    }                                                          \
                }                                                              \
                if (max_len_q == 3) {                                          \
                    const int sflags = base_flags | (max_len_p == 3 ? 0 : 4);  \
                    if (vertical)                                              \
                        ff_vvc_lf_chroma_strong_v_##bpc##_avx2(bpix, stride, tc, sflags, size); \
                    else                                                       \
                        ff_vvc_lf_chroma_strong_h_##bpc##_avx2(bpix, stride, tc, sflags, size); \
                } else {                                                       \
                    if (vertical)                                              \
                        ff_vvc_lf_chroma_weak_v_##bd##_avx2(bpix, stride, tc, base_flags, size); \
                    else                                                       \
                        ff_vvc_lf_chroma_weak_h_##bd##_avx2(bpix, stride, tc, base_flags, size); \
                }                                                              \
            }                                                                  \
        }                                                                      \
    }                                                                          \
}                                                                              \
                                                                               \
static void vvc_h_lf_chroma_##bd##_avx2(uint8_t *pix, ptrdiff_t stride,        \
    const int32_t *beta, const int32_t *tc, const uint8_t *no_p, const uint8_t *no_q, \
    const uint8_t *max_len_p, const uint8_t *max_len_q, int shift)             \
{                                                                              \
    vvc_lf_chroma_##bd##_avx2(pix, stride, beta, tc, no_p, no_q, max_len_p, max_len_q, shift, 0); \
}                                                                              \
                                                                               \
static void vvc_v_lf_chroma_##bd##_avx2(uint8_t *pix, ptrdiff_t stride,        \
    const int32_t *beta, const int32_t *tc, const uint8_t *no_p, const uint8_t *no_q, \
    const uint8_t *max_len_p, const uint8_t *max_len_q, int shift)             \
{                                                                              \
    vvc_lf_chroma_##bd##_avx2(pix, stride, beta, tc, no_p, no_q, max_len_p, max_len_q, shift, 1); \
}

VVC_FILTER_X86_WRAPPERS( 8,  8, uint8_t)
VVC_FILTER_X86_WRAPPERS(10, 16, uint16_t)
VVC_FILTER_X86_WRAPPERS(12, 16, uint16_t)

#define FILTER_EXTRA_INIT(bd, opt) do {                                        \
    c->lmcs.filter               = ff_vvc_lmcs_filter_##bd##_##opt;            \
    c->alf.recon_coeff_and_clip  = ff_vvc_alf_recon_coeff_and_clip_##bd##_##opt; \
    c->alf.filter_cc             = vvc_alf_filter_cc_##bd##_##opt;             \
    c->inter.put_gpm             = vvc_put_gpm_##bd##_##opt;                   \
    c->inter.apply_prof          = ff_vvc_apply_prof_##opt;                    \
    c->inter.apply_prof_uni      = ff_vvc_apply_prof_uni_##bd##_##opt;         \
    c->inter.apply_prof_uni_w    = vvc_apply_prof_uni_w_##bd##_##opt;          \
    c->lf.filter_luma[0]         = vvc_h_lf_luma_##bd##_##opt;                 \
    c->lf.filter_luma[1]         = vvc_v_lf_luma_##bd##_##opt;                 \
    c->lf.filter_chroma[0]       = vvc_h_lf_chroma_##bd##_##opt;               \
    c->lf.filter_chroma[1]       = vvc_v_lf_chroma_##bd##_##opt;               \
} while (0)
#endif


#endif // ARCH_X86_64

av_cold void ff_vvc_dsp_init_x86(VVCDSPContext *const c, const int bd)
{
#if ARCH_X86_64
    const int cpu_flags = av_get_cpu_flags();

    switch (bd) {
    case 8:
#if HAVE_SSE4_EXTERNAL
        if (EXTERNAL_SSE4(cpu_flags)) {
            MC_LINK_SSE4(8);
        }
#endif
#if HAVE_AVX2_EXTERNAL
        if (EXTERNAL_AVX2_FAST(cpu_flags)) {
            // inter
            AVG_INIT(8, avx2);
            DMVR_INIT(8);
            MC_LINKS_AVX2(8);
            PEL_LINK(c->inter.put, LUMA,   3, 0, 0, pixels16,   8, avx2);
            PEL_LINK(c->inter.put, LUMA,   3, 0, 1, 8tap_h16,   8, avx2);
            PEL_LINK(c->inter.put, LUMA,   3, 1, 0, 8tap_v16,   8, avx2);
            PEL_LINK(c->inter.put, LUMA,   3, 1, 1, 8tap_hv16,  8, avx2);
            PEL_LINK(c->inter.put, LUMA,   4, 1, 1, 8tap_hv32,  8, avx2);
            PEL_LINK(c->inter.put, LUMA,   5, 1, 1, 8tap_hv64,  8, avx2);
            PEL_LINK(c->inter.put, LUMA,   6, 1, 1, 8tap_hv128, 8, avx2);
            PEL_LINK(c->inter.put, CHROMA, 3, 0, 0, pixels16,   8, avx2);
            PEL_LINK(c->inter.put, CHROMA, 3, 0, 1, 4tap_h16,   8, avx2);
            PEL_LINK(c->inter.put, CHROMA, 3, 1, 0, 4tap_v16,   8, avx2);
            PEL_LINK(c->inter.put, CHROMA, 3, 1, 1, 4tap_hv16,  8, avx2);
            PEL_LINK(c->inter.put, CHROMA, 4, 1, 1, 4tap_hv32,  8, avx2);
            c->inter.put[CHROMA][5][1][1]     = vvc_put_4tap_hv64_8_avx2;
            c->inter.put_uni[CHROMA][5][1][1] = vvc_put_uni_4tap_hv64_8_avx2;
            c->inter.put[CHROMA][6][1][1]     = vvc_put_4tap_hv128_8_avx2;
            c->inter.put_uni[CHROMA][6][1][1] = vvc_put_uni_4tap_hv128_8_avx2;
            OF_INIT(8, avx2);
            SAD_INIT();

            // intra & itx
            INTRA_INIT(8, 8, avx2);
            ITX_INIT(8, avx2);

            // filter
            ALF_INIT(8, avx2);
            SAO_INIT(8, avx2);
            FILTER_EXTRA_INIT(8, avx2);
        }
#endif
#if HAVE_AVX512_EXTERNAL
        if (EXTERNAL_AVX512(cpu_flags)) {
            ALF_FILTER_INIT(8, avx512);
        }
#endif
        break;
    case 10:
#if HAVE_SSE4_EXTERNAL
        if (EXTERNAL_SSE4(cpu_flags)) {
            MC_LINK_SSE4(10);
        }
#endif
#if HAVE_AVX2_EXTERNAL
        if (EXTERNAL_AVX2_FAST(cpu_flags)) {
            // inter
            AVG_INIT(10, avx2);
            DMVR_INIT(10);
            MC_LINKS_AVX2(10);
            MC_LINKS_16BPC_AVX2(10);
            OF_INIT(10, avx2);
            SAD_INIT();

            // intra & itx
            INTRA_INIT(10, 16, avx2);
            ITX_INIT(10, avx2);

            // filter
            ALF_INIT(10, avx2);
            SAO_INIT(10, avx2);
            FILTER_EXTRA_INIT(10, avx2);
        }
#endif
#if HAVE_AVX512_EXTERNAL
        if (EXTERNAL_AVX512(cpu_flags)) {
            ALF_FILTER_INIT(10, avx512);
            c->alf.classify = vvc_alf_classify_10_avx512;
        }
#endif
        break;
    case 12:
#if HAVE_SSE4_EXTERNAL
        if (EXTERNAL_SSE4(cpu_flags)) {
            MC_LINK_SSE4(12);
        }
#endif
#if HAVE_AVX2_EXTERNAL
        if (EXTERNAL_AVX2_FAST(cpu_flags)) {
            // inter
            AVG_INIT(12, avx2);
            DMVR_INIT(12);
            MC_LINKS_AVX2(12);
            MC_LINKS_16BPC_AVX2(12);
            OF_INIT(12, avx2);
            SAD_INIT();

            // intra & itx
            INTRA_INIT(12, 16, avx2);
            ITX_INIT(12, avx2);

            // filter
            ALF_INIT(12, avx2);
            SAO_INIT(12, avx2);
            FILTER_EXTRA_INIT(12, avx2);
        }
#endif
#if HAVE_AVX512_EXTERNAL
        if (EXTERNAL_AVX512(cpu_flags)) {
            ALF_FILTER_INIT(12, avx512);
            c->alf.classify = vvc_alf_classify_12_avx512;
        }
#endif
        break;
    default:
        break;
    }
#endif
}
