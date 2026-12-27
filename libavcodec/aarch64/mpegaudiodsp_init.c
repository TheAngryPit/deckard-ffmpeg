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

#include <stddef.h>
#include <stdint.h>

#include "libavutil/attributes.h"
#include "libavutil/mem_internal.h"
#include "libavutil/thread.h"
#include "libavutil/aarch64/cpu.h"
#include "libavcodec/mpegaudiodsp.h"
#include "config.h"

void ff_mpadsp_apply_window_fixed_neon(int32_t *synth_buf, int32_t *window,
                                       int *dither, int16_t *samples, ptrdiff_t incr);
void ff_mpadsp_apply_window_float_neon(float *synth_buf, float *window,
                                       int *dither, float *samples, ptrdiff_t incr);
void ff_dct32_float_neon(float *out, const float *in);
void ff_four_imdct36_float_neon(float *out, float *buf, float *in, float *win);

DECLARE_ALIGNED(16, static float, mdct_win_neon)[2][4][4 * 40];
static AVOnce mdct_win_neon_once = AV_ONCE_INIT;

static av_cold void init_mdct_win_neon(void)
{
    int i, j;
    for (j = 0; j < 4; j++) {
        for (i = 0; i < 40; i++) {
            mdct_win_neon[0][j][4 * i    ] = ff_mdct_win_float[j    ][i];
            mdct_win_neon[0][j][4 * i + 1] = ff_mdct_win_float[j + 4][i];
            mdct_win_neon[0][j][4 * i + 2] = ff_mdct_win_float[j    ][i];
            mdct_win_neon[0][j][4 * i + 3] = ff_mdct_win_float[j + 4][i];
            mdct_win_neon[1][j][4 * i    ] = ff_mdct_win_float[0    ][i];
            mdct_win_neon[1][j][4 * i + 1] = ff_mdct_win_float[4    ][i];
            mdct_win_neon[1][j][4 * i + 2] = ff_mdct_win_float[j    ][i];
            mdct_win_neon[1][j][4 * i + 3] = ff_mdct_win_float[j + 4][i];
        }
    }
}

static void imdct36_blocks_float_neon(float *out, float *buf, float *in,
                                      int count, int switch_point, int block_type)
{
    int align_end = count - (count & 3);
    int j;

    for (j = 0; j < align_end; j += 4) {
        float *win = mdct_win_neon[switch_point && j < 4][block_type];
        ff_four_imdct36_float_neon(out, buf, in, win);
        in  += 4 * 18;
        buf += 4 * 18;
        out += 4;
    }
    if (j < count)
        ff_imdct36_blocks_float(out, buf, in, count - j,
                                switch_point && j == 0, block_type);
}

av_cold void ff_mpadsp_init_aarch64(MPADSPContext *s)
{
    int cpu_flags = av_get_cpu_flags();

    if (have_neon(cpu_flags)) {
        ff_thread_once(&mdct_win_neon_once, &init_mdct_win_neon);
        s->apply_window_fixed   = ff_mpadsp_apply_window_fixed_neon;
        s->apply_window_float   = ff_mpadsp_apply_window_float_neon;
        s->dct32_float          = ff_dct32_float_neon;
        s->imdct36_blocks_float = imdct36_blocks_float_neon;
    }
}
