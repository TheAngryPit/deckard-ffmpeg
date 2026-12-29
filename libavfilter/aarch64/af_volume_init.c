/*
 * AArch64 NEON optimizations for volume filter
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
#include "libavutil/samplefmt.h"
#include "libavutil/aarch64/cpu.h"
#include "libavfilter/af_volume.h"

#if HAVE_NEON
void ff_scale_samples_s16_small_neon(uint8_t *dst, const uint8_t *src,
                                     int nb_samples, int volume);
void ff_scale_samples_s16_neon(uint8_t *dst, const uint8_t *src,
                               int nb_samples, int volume);
void ff_scale_samples_s32_neon(uint8_t *dst, const uint8_t *src,
                               int nb_samples, int volume);
#endif

av_cold void ff_volume_init_aarch64(VolumeContext *vol)
{
#if HAVE_NEON
    int cpu_flags = av_get_cpu_flags();
    enum AVSampleFormat sample_fmt = av_get_packed_sample_fmt(vol->sample_fmt);

    if (!have_neon(cpu_flags))
        return;

    if (sample_fmt == AV_SAMPLE_FMT_S16) {
        if (vol->volume_i >= -32768 && vol->volume_i < 32768)
            vol->scale_samples = ff_scale_samples_s16_small_neon;
        else
            vol->scale_samples = ff_scale_samples_s16_neon;
        vol->samples_align = 1;
    } else if (sample_fmt == AV_SAMPLE_FMT_S32) {
        vol->scale_samples = ff_scale_samples_s32_neon;
        vol->samples_align = 1;
    }
#endif
}
