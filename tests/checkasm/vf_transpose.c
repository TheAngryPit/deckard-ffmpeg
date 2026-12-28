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

#include <string.h>
#include "checkasm.h"
#include "libavutil/mem_internal.h"
#include "libavfilter/transpose.h"

static void transpose_ref(uint8_t *src, ptrdiff_t src_ls,
                          uint8_t *dst, ptrdiff_t dst_ls,
                          int n, int pixstep)
{
    for (int y = 0; y < n; y++) {
        for (int x = 0; x < n; x++) {
            memcpy(dst + y * dst_ls + x * pixstep,
                   src + x * src_ls + y * pixstep,
                   pixstep);
        }
    }
}

static void transpose_8x8_8_ref(uint8_t *s, ptrdiff_t sl, uint8_t *d, ptrdiff_t dl)   { transpose_ref(s, sl, d, dl,  8, 1); }
static void transpose_8x8_16_ref(uint8_t *s, ptrdiff_t sl, uint8_t *d, ptrdiff_t dl)  { transpose_ref(s, sl, d, dl,  8, 2); }
static void transpose_8x8_32_ref(uint8_t *s, ptrdiff_t sl, uint8_t *d, ptrdiff_t dl)  { transpose_ref(s, sl, d, dl,  8, 4); }
static void transpose_16x16_8_ref(uint8_t *s, ptrdiff_t sl, uint8_t *d, ptrdiff_t dl)  { transpose_ref(s, sl, d, dl, 16, 1); }
static void transpose_16x16_16_ref(uint8_t *s, ptrdiff_t sl, uint8_t *d, ptrdiff_t dl) { transpose_ref(s, sl, d, dl, 16, 2); }
static void transpose_16x16_32_ref(uint8_t *s, ptrdiff_t sl, uint8_t *d, ptrdiff_t dl) { transpose_ref(s, sl, d, dl, 16, 4); }

static void test_tile(void (*fn)(uint8_t *, ptrdiff_t, uint8_t *, ptrdiff_t),
                      const char *name, int n, int pixstep)
{
    const ptrdiff_t stride = 128;
    LOCAL_ALIGNED_64(uint8_t, src,  [40 * 128]);
    LOCAL_ALIGNED_64(uint8_t, dst0, [40 * 128]);
    LOCAL_ALIGNED_64(uint8_t, dst1, [40 * 128]);

    declare_func(void, uint8_t *src, ptrdiff_t src_linesize, uint8_t *dst, ptrdiff_t dst_linesize);

    if (!fn)
        return;

    if (check_func(fn, "%s", name)) {
        for (int dir = 0; dir < 4; dir++) {
            int soff = (dir & 1) ? 3 : 0;
            int doff = (dir & 2) ? 5 : 0;
            ptrdiff_t sl = (dir & 1) ? -stride : stride;
            ptrdiff_t dl = (dir & 2) ? -stride : stride;
            uint8_t *sp = src  + (sl < 0 ? 30 * stride : 4 * stride) + soff;
            uint8_t *d0 = dst0 + (dl < 0 ? 30 * stride : 4 * stride) + doff;
            uint8_t *d1 = dst1 + (dl < 0 ? 30 * stride : 4 * stride) + doff;

            for (int i = 0; i < 40 * 128; i++) {
                src[i] = rnd();
                dst0[i] = dst1[i] = rnd();
            }

            call_ref(sp, sl, d0, dl);
            call_new(sp, sl, d1, dl);
            if (memcmp(dst0, dst1, 40 * 128))
                fail();
        }
        bench_new(src + 4 * stride, stride, dst1 + 4 * stride, stride);
    }
}

void checkasm_check_vf_transpose(void)
{
    static const int steps[3] = { 1, 2, 4 };
    static const char *const names8[3]  = { "transpose_8x8_8",   "transpose_8x8_16",   "transpose_8x8_32" };
    static const char *const names16[3] = { "transpose_16x16_8", "transpose_16x16_16", "transpose_16x16_32" };
    void (*const ref8[3])(uint8_t *, ptrdiff_t, uint8_t *, ptrdiff_t)  = {
        transpose_8x8_8_ref, transpose_8x8_16_ref, transpose_8x8_32_ref
    };
    void (*const ref16[3])(uint8_t *, ptrdiff_t, uint8_t *, ptrdiff_t) = {
        transpose_16x16_8_ref, transpose_16x16_16_ref, transpose_16x16_32_ref
    };

    for (int i = 0; i < 3; i++) {
        TransVtable v = { .transpose_8x8 = ref8[i], .transpose_16x16 = ref16[i] };
#if ARCH_X86 && HAVE_X86ASM
        ff_transpose_init_x86(&v, steps[i]);
#elif ARCH_AARCH64
        ff_transpose_init_aarch64(&v, steps[i]);
#endif
        test_tile(v.transpose_8x8,   names8[i],  8,  steps[i]);
        test_tile(v.transpose_16x16, names16[i], 16, steps[i]);
    }
    report("vf_transpose");
}
