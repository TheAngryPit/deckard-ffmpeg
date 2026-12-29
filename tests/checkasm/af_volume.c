/*
 * Copyright (c) 2026 FFmpeg contributors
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

#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "checkasm.h"
#include "libavfilter/af_volume.h"
#include "libavutil/common.h"
#include "libavutil/mem_internal.h"
#include "libavutil/samplefmt.h"

#define BENCH_SAMPLES 1024
#define MAX_SAMPLES   (BENCH_SAMPLES + 64)
#define CANARY_S16    ((int16_t)0x5AA5)
#define CANARY_S32    ((int32_t)0x5AA53CC3)

static void fill_s16_samples(int16_t *buf, int n)
{
    static const int16_t edges[] = {
        0, 1, -1, 2, -2, 3, -3, 127, -127, 128, -128, 255, -255, 256, -256,
        16383, -16383, 16384, -16384, 32766, -32767, 32767, -32768
    };
    const int n_edges = (int)FF_ARRAY_ELEMS(edges);

    for (int i = 0; i < n; i++) {
        if (i < n_edges)
            buf[i] = edges[i];
        else
            buf[i] = (int16_t)(rnd() & 0xFFFF);
    }
}

static void fill_s32_samples(int32_t *buf, int n)
{
    static const int32_t edges[] = {
        0, 1, -1, 2, -2, 3, -3, 127, -127, 128, -128, 255, -255, 256, -256,
        32767, -32768, 65535, -65536, 0x3FFFFFFF, -0x40000000,
        INT32_MAX - 1, INT32_MAX, INT32_MIN + 1, INT32_MIN
    };
    const int n_edges = (int)FF_ARRAY_ELEMS(edges);

    for (int i = 0; i < n; i++) {
        if (i < n_edges)
            buf[i] = edges[i];
        else
            buf[i] = (int32_t)rnd();
    }
}

static void check_scale_s16(int init_vol, const int *test_vols, int nb_vols,
                            const char *name)
{
    static const int raw_lens[] = {
        0, 1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 17, 24, 31, 32, 33, 47, 64, 65, 127, 256, BENCH_SAMPLES
    };
    LOCAL_ALIGNED_32(int16_t, src, [MAX_SAMPLES]);
    LOCAL_ALIGNED_32(int16_t, ref, [MAX_SAMPLES]);
    LOCAL_ALIGNED_32(int16_t, out, [MAX_SAMPLES]);
    VolumeContext vol = { 0 };

    declare_func(void, uint8_t *dst, const uint8_t *src, int nb_samples, int volume);

    vol.sample_fmt = AV_SAMPLE_FMT_S16;
    vol.volume_i   = init_vol;
    ff_volume_init(&vol);

    if (check_func(vol.scale_samples, "%s", name)) {
        const int align = FFMAX(1, vol.samples_align);
        fill_s16_samples(src, MAX_SAMPLES);

        for (int vi = 0; vi < nb_vols; vi++) {
            const int v = test_vols[vi];
            for (size_t li = 0; li < FF_ARRAY_ELEMS(raw_lens); li++) {
                int len = raw_lens[li];
                if (align > 1 && len > 0)
                    len = FFALIGN(len, align);
                if (len > BENCH_SAMPLES)
                    len = BENCH_SAMPLES;

                for (int i = 0; i < len + 32; i++)
                    ref[i] = out[i] = CANARY_S16;

                call_ref((uint8_t *)ref, (const uint8_t *)src, len, v);
                call_new((uint8_t *)out, (const uint8_t *)src, len, v);

                if (memcmp(ref, out, (size_t)(len + 32) * sizeof(int16_t))) {
                    for (int i = 0; i < len + 32; i++) {
                        if (ref[i] != out[i]) {
                            fprintf(stderr, "af_volume %s vol=%d len=%d idx=%d (src=%d): %d != %d\n",
                                    name, v, len, i, i < len ? src[i] : 0, ref[i], out[i]);
                            break;
                        }
                    }
                    fail();
                    goto bench;
                }
            }

            /* In-place test (dst == src) */
            {
                int len = FFALIGN(65, align);
                memcpy(ref, src, (size_t)(len + 32) * sizeof(int16_t));
                memcpy(out, src, (size_t)(len + 32) * sizeof(int16_t));
                call_ref((uint8_t *)ref, (const uint8_t *)ref, len, v);
                call_new((uint8_t *)out, (const uint8_t *)out, len, v);
                if (memcmp(ref, out, (size_t)(len + 32) * sizeof(int16_t))) {
                    fprintf(stderr, "af_volume %s in-place vol=%d len=%d failed\n", name, v, len);
                    fail();
                    goto bench;
                }
            }
        }

bench:
        bench_new((uint8_t *)out, (const uint8_t *)src, BENCH_SAMPLES, init_vol);
    }
}

static void check_scale_s32(int init_vol, const int *test_vols, int nb_vols,
                            const char *name)
{
    static const int raw_lens[] = {
        0, 1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 17, 24, 31, 32, 33, 47, 64, 65, 127, 256, BENCH_SAMPLES
    };
    LOCAL_ALIGNED_32(int32_t, src, [MAX_SAMPLES]);
    LOCAL_ALIGNED_32(int32_t, ref, [MAX_SAMPLES]);
    LOCAL_ALIGNED_32(int32_t, out, [MAX_SAMPLES]);
    VolumeContext vol = { 0 };
    /* ARM64 NEON uses exact int64 + sqrshrn (bit-exact with C).
     * x86 SSE2/AVX uses double cvtpd2dq (round-to-nearest-even vs round-half-up),
     * and SSSE3 Atom clips to [-INT_MAX, INT_MAX], differing by at most 1 LSB. */
#if ARCH_AARCH64
    const int64_t max_diff = 0;
#else
    const int64_t max_diff = 1;
#endif

    declare_func(void, uint8_t *dst, const uint8_t *src, int nb_samples, int volume);

    vol.sample_fmt = AV_SAMPLE_FMT_S32;
    vol.volume_i   = init_vol;
    ff_volume_init(&vol);

    if (check_func(vol.scale_samples, "%s", name)) {
        const int align = FFMAX(1, vol.samples_align);
        fill_s32_samples(src, MAX_SAMPLES);

        for (int vi = 0; vi < nb_vols; vi++) {
            const int v = test_vols[vi];
            for (size_t li = 0; li < FF_ARRAY_ELEMS(raw_lens); li++) {
                int len = raw_lens[li];
                if (align > 1 && len > 0)
                    len = FFALIGN(len, align);
                if (len > BENCH_SAMPLES)
                    len = BENCH_SAMPLES;

                for (int i = 0; i < len + 32; i++)
                    ref[i] = out[i] = CANARY_S32;

                call_ref((uint8_t *)ref, (const uint8_t *)src, len, v);
                call_new((uint8_t *)out, (const uint8_t *)src, len, v);

                for (int i = 0; i < len; i++) {
                    int64_t d = (int64_t)ref[i] - (int64_t)out[i];
                    if (d < -max_diff || d > max_diff) {
                        fprintf(stderr, "af_volume %s vol=%d len=%d idx=%d (src=%d): %d != %d\n",
                                name, v, len, i, src[i], ref[i], out[i]);
                        fail();
                        goto bench;
                    }
                }
                for (int i = len; i < len + 32; i++) {
                    if (out[i] != CANARY_S32) {
                        fprintf(stderr, "af_volume %s OOB write at idx=%d (len=%d)\n", name, i, len);
                        fail();
                        goto bench;
                    }
                }
            }

            /* In-place test (dst == src) */
            {
                int len = FFALIGN(65, align);
                memcpy(ref, src, (size_t)(len + 32) * sizeof(int32_t));
                memcpy(out, src, (size_t)(len + 32) * sizeof(int32_t));
                call_ref((uint8_t *)ref, (const uint8_t *)ref, len, v);
                call_new((uint8_t *)out, (const uint8_t *)out, len, v);
                for (int i = 0; i < len; i++) {
                    int64_t d = (int64_t)ref[i] - (int64_t)out[i];
                    if (d < -max_diff || d > max_diff) {
                        fprintf(stderr, "af_volume %s in-place vol=%d len=%d idx=%d: %d != %d\n",
                                name, v, len, i, ref[i], out[i]);
                        fail();
                        goto bench;
                    }
                }
            }
        }

bench:
        bench_new((uint8_t *)out, (const uint8_t *)src, BENCH_SAMPLES, init_vol);
    }
}

void checkasm_check_af_volume(void)
{
    static const int vols_s16_small[] = {
        0, 1, 127, 128, 255, 256, 257, 512, 4096, 32767, -1, -128, -256, -32768
    };
    static const int vols_s16_large[] = {
        0, 1, 256, 32768, 65535, 65536, 1000000, INT32_MAX,
        -1, -32768, -32769, -65536, INT32_MIN
    };
    static const int vols_s32_pos[] = {
        0, 1, 127, 128, 255, 256, 257, 512, 32767, 65536, 1000000, INT32_MAX
    };
    static const int vols_s32_neg[] = {
        -1, -128, -256, -32768, -65536, -1000000, INT32_MIN
    };

    check_scale_s16(512, vols_s16_small, (int)FF_ARRAY_ELEMS(vols_s16_small),
                    "scale_samples_s16_small");
    report("scale_samples_s16_small");

    check_scale_s16(65536, vols_s16_large, (int)FF_ARRAY_ELEMS(vols_s16_large),
                    "scale_samples_s16");
    report("scale_samples_s16");

    check_scale_s32(512, vols_s32_pos, (int)FF_ARRAY_ELEMS(vols_s32_pos),
                    "scale_samples_s32");
    check_scale_s32(-512, vols_s32_neg, (int)FF_ARRAY_ELEMS(vols_s32_neg),
                    "scale_samples_s32_neg");
    report("scale_samples_s32");
}
