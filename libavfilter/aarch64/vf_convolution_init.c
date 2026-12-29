/*
 * AArch64 NEON optimizations for convolution and edge detection filters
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
#include "libavutil/aarch64/cpu.h"
#include "libavfilter/convolution.h"

void ff_filter_3x3_neon(uint8_t *dst, int width,
                        float rdiv, float bias, const int *const matrix,
                        const uint8_t *c[], int peak, int radius,
                        int dstride, int stride, int size);

void ff_filter16_3x3_neon(uint8_t *dst, int width,
                          float rdiv, float bias, const int *const matrix,
                          const uint8_t *c[], int peak, int radius,
                          int dstride, int stride, int size);

void ff_filter_sobel_neon(uint8_t *dst, int width,
                          float scale, float delta, const int *const matrix,
                          const uint8_t *c[], int peak, int radius,
                          int dstride, int stride, int size);

void ff_filter16_sobel_neon(uint8_t *dst, int width,
                            float scale, float delta, const int *const matrix,
                            const uint8_t *c[], int peak, int radius,
                            int dstride, int stride, int size);

void ff_filter_prewitt_neon(uint8_t *dst, int width,
                            float scale, float delta, const int *const matrix,
                            const uint8_t *c[], int peak, int radius,
                            int dstride, int stride, int size);

void ff_filter16_prewitt_neon(uint8_t *dst, int width,
                              float scale, float delta, const int *const matrix,
                              const uint8_t *c[], int peak, int radius,
                              int dstride, int stride, int size);

void ff_filter_roberts_neon(uint8_t *dst, int width,
                            float scale, float delta, const int *const matrix,
                            const uint8_t *c[], int peak, int radius,
                            int dstride, int stride, int size);

void ff_filter_scharr_neon(uint8_t *dst, int width,
                           float scale, float delta, const int *const matrix,
                           const uint8_t *c[], int peak, int radius,
                           int dstride, int stride, int size);

av_cold void ff_convolution_init_aarch64(ConvolutionContext *s)
{
    int cpu_flags = av_get_cpu_flags();

    if (!have_neon(cpu_flags))
        return;

    for (int i = 0; i < 4; i++) {
        if (s->mode[i] == MATRIX_SQUARE && s->matrix_length[i] == 9) {
            if (s->depth == 8)
                s->filter[i] = ff_filter_3x3_neon;
            else
                s->filter[i] = ff_filter16_3x3_neon;
        }
    }
}

av_cold void ff_sobel_init_aarch64(ConvolutionContext *s, int depth, int nb_planes)
{
    int cpu_flags = av_get_cpu_flags();

    if (!have_neon(cpu_flags))
        return;

    for (int i = 0; i < nb_planes && i < 4; i++) {
        if (depth == 8)
            s->filter[i] = ff_filter_sobel_neon;
        else
            s->filter[i] = ff_filter16_sobel_neon;
    }
}

av_cold void ff_prewitt_init_aarch64(ConvolutionContext *s, int depth, int nb_planes)
{
    int cpu_flags = av_get_cpu_flags();

    if (!have_neon(cpu_flags))
        return;

    for (int i = 0; i < nb_planes && i < 4; i++) {
        if (depth == 8)
            s->filter[i] = ff_filter_prewitt_neon;
        else
            s->filter[i] = ff_filter16_prewitt_neon;
    }
}

av_cold void ff_roberts_init_aarch64(ConvolutionContext *s, int depth, int nb_planes)
{
    int cpu_flags = av_get_cpu_flags();

    if (!have_neon(cpu_flags))
        return;

    if (depth == 8) {
        for (int i = 0; i < nb_planes && i < 4; i++)
            s->filter[i] = ff_filter_roberts_neon;
    }
}

av_cold void ff_scharr_init_aarch64(ConvolutionContext *s, int depth, int nb_planes)
{
    int cpu_flags = av_get_cpu_flags();

    if (!have_neon(cpu_flags))
        return;

    if (depth == 8) {
        for (int i = 0; i < nb_planes && i < 4; i++)
            s->filter[i] = ff_filter_scharr_neon;
    }
}
