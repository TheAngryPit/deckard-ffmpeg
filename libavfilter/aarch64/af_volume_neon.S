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

#include "libavutil/aarch64/asm.S"

/*
 * void ff_scale_samples_s16_small_neon(uint8_t *dst, const uint8_t *src,
 *                                      int nb_samples, int volume)
 *   dst[i] = av_clip_int16((src[i] * volume + 128) >> 8)
 *   Valid for -32768 <= volume <= 32767. Pure leaf, zero v8..v15.
 *   x0=dst, x1=src, w2=nb_samples, w3=volume
 */
function ff_scale_samples_s16_small_neon, export=1
        cmp             w2, #0
        b.le            9f
        dup             v31.8h, w3

        /* 4x unrolled: 32 int16 samples (64 bytes) per iteration */
        subs            w2, w2, #32
        b.lt            2f
        .p2align 4
1:
        ldp             q0,  q1,  [x1], #32
        ldp             q2,  q3,  [x1], #32
        smull           v4.4s,  v0.4h,  v31.4h
        smull2          v5.4s,  v0.8h,  v31.8h
        smull           v6.4s,  v1.4h,  v31.4h
        smull2          v7.4s,  v1.8h,  v31.8h
        smull           v16.4s, v2.4h,  v31.4h
        smull2          v17.4s, v2.8h,  v31.8h
        smull           v18.4s, v3.4h,  v31.4h
        smull2          v19.4s, v3.8h,  v31.8h
        sqrshrn         v0.4h,  v4.4s,  #8
        sqrshrn2        v0.8h,  v5.4s,  #8
        sqrshrn         v1.4h,  v6.4s,  #8
        sqrshrn2        v1.8h,  v7.4s,  #8
        sqrshrn         v2.4h,  v16.4s, #8
        sqrshrn2        v2.8h,  v17.4s, #8
        sqrshrn         v3.4h,  v18.4s, #8
        sqrshrn2        v3.8h,  v19.4s, #8
        stp             q0,  q1,  [x0], #32
        stp             q2,  q3,  [x0], #32
        subs            w2, w2, #32
        b.ge            1b
2:
        adds            w2, w2, #32
        b.eq            9f

        /* 8-sample (16-byte) tail loop */
        subs            w2, w2, #8
        b.lt            4f
3:
        ldr             q0, [x1], #16
        smull           v4.4s,  v0.4h,  v31.4h
        smull2          v5.4s,  v0.8h,  v31.8h
        sqrshrn         v0.4h,  v4.4s,  #8
        sqrshrn2        v0.8h,  v5.4s,  #8
        str             q0, [x0], #16
        subs            w2, w2, #8
        b.ge            3b
4:
        adds            w2, w2, #8
        b.eq            9f

        /* 4-sample (8-byte) tail */
        cmp             w2, #4
        b.lt            5f
        ldr             d0, [x1], #8
        smull           v4.4s,  v0.4h,  v31.4h
        sqrshrn         v0.4h,  v4.4s,  #8
        str             d0, [x0], #8
        subs            w2, w2, #4
        b.eq            9f
5:
        /* 1..3 scalar tail */
        sxth            w3, w3
        mov             w5, #32767
        mov             w6, #-32768
6:
        ldrsh           w4, [x1], #2
        mul             w4, w4, w3
        add             w4, w4, #128
        asr             w4, w4, #8
        cmp             w4, w5
        csel            w4, w5, w4, gt
        cmp             w4, w6
        csel            w4, w6, w4, lt
        strh            w4, [x0], #2
        subs            w2, w2, #1
        b.gt            6b
9:
        ret
endfunc

/*
 * void ff_scale_samples_s16_neon(uint8_t *dst, const uint8_t *src,
 *                                int nb_samples, int volume)
 *   dst[i] = av_clip_int16(((int64_t)src[i] * volume + 128) >> 8)
 *   Bit-exact for all int32 volume values. Pure leaf, zero v8..v15.
 *   x0=dst, x1=src, w2=nb_samples, w3=volume
 */
function ff_scale_samples_s16_neon, export=1
        cmp             w2, #0
        b.le            9f
        dup             v31.4s, w3

        /* 2x unrolled: 16 int16 samples (32 bytes) per iteration */
        subs            w2, w2, #16
        b.lt            2f
        .p2align 4
1:
        ldp             q0,  q1,  [x1], #32
        sxtl            v2.4s,  v0.4h
        sxtl2           v3.4s,  v0.8h
        sxtl            v4.4s,  v1.4h
        sxtl2           v5.4s,  v1.8h
        smull           v6.2d,  v2.2s,  v31.2s
        smull2          v7.2d,  v2.4s,  v31.4s
        smull           v16.2d, v3.2s,  v31.2s
        smull2          v17.2d, v3.4s,  v31.4s
        smull           v18.2d, v4.2s,  v31.2s
        smull2          v19.2d, v4.4s,  v31.4s
        smull           v20.2d, v5.2s,  v31.2s
        smull2          v21.2d, v5.4s,  v31.4s
        sqrshrn         v2.2s,  v6.2d,  #8
        sqrshrn2        v2.4s,  v7.2d,  #8
        sqrshrn         v3.2s,  v16.2d, #8
        sqrshrn2        v3.4s,  v17.2d, #8
        sqrshrn         v4.2s,  v18.2d, #8
        sqrshrn2        v4.4s,  v19.2d, #8
        sqrshrn         v5.2s,  v20.2d, #8
        sqrshrn2        v5.4s,  v21.2d, #8
        sqxtn           v0.4h,  v2.4s
        sqxtn2          v0.8h,  v3.4s
        sqxtn           v1.4h,  v4.4s
        sqxtn2          v1.8h,  v5.4s
        stp             q0,  q1,  [x0], #32
        subs            w2, w2, #16
        b.ge            1b
2:
        adds            w2, w2, #16
        b.eq            9f

        /* 8-sample (16-byte) tail */
        cmp             w2, #8
        b.lt            3f
        ldr             q0, [x1], #16
        sxtl            v2.4s,  v0.4h
        sxtl2           v3.4s,  v0.8h
        smull           v6.2d,  v2.2s,  v31.2s
        smull2          v7.2d,  v2.4s,  v31.4s
        smull           v16.2d, v3.2s,  v31.2s
        smull2          v17.2d, v3.4s,  v31.4s
        sqrshrn         v2.2s,  v6.2d,  #8
        sqrshrn2        v2.4s,  v7.2d,  #8
        sqrshrn         v3.2s,  v16.2d, #8
        sqrshrn2        v3.4s,  v17.2d, #8
        sqxtn           v0.4h,  v2.4s
        sqxtn2          v0.8h,  v3.4s
        str             q0, [x0], #16
        subs            w2, w2, #8
        b.eq            9f
3:
        /* 4-sample (8-byte) tail */
        cmp             w2, #4
        b.lt            4f
        ldr             d0, [x1], #8
        sxtl            v2.4s,  v0.4h
        smull           v6.2d,  v2.2s,  v31.2s
        smull2          v7.2d,  v2.4s,  v31.4s
        sqrshrn         v2.2s,  v6.2d,  #8
        sqrshrn2        v2.4s,  v7.2d,  #8
        sqxtn           v0.4h,  v2.4s
        str             d0, [x0], #8
        subs            w2, w2, #4
        b.eq            9f
4:
        /* 1..3 scalar tail (exact 64-bit) */
        mov             x5, #32767
        mov             x6, #-32768
5:
        ldrsh           w4, [x1], #2
        smull           x4, w4, w3
        add             x4, x4, #128
        asr             x4, x4, #8
        cmp             x4, x5
        csel            x4, x5, x4, gt
        cmp             x4, x6
        csel            x4, x6, x4, lt
        strh            w4, [x0], #2
        subs            w2, w2, #1
        b.gt            5b
9:
        ret
endfunc

/*
 * void ff_scale_samples_s32_neon(uint8_t *dst, const uint8_t *src,
 *                                int nb_samples, int volume)
 *   dst[i] = av_clipl_int32(((int64_t)src[i] * volume + 128) >> 8)
 *   Bit-exact for all int32 sample & volume values. Pure leaf, zero v8..v15.
 *   x0=dst, x1=src, w2=nb_samples, w3=volume
 */
function ff_scale_samples_s32_neon, export=1
        cmp             w2, #0
        b.le            9f
        dup             v31.4s, w3

        /* 4x unrolled: 16 int32 samples (64 bytes) per iteration */
        subs            w2, w2, #16
        b.lt            2f
        .p2align 4
1:
        ldp             q0,  q1,  [x1], #32
        ldp             q2,  q3,  [x1], #32
        smull           v4.2d,  v0.2s,  v31.2s
        smull2          v5.2d,  v0.4s,  v31.4s
        smull           v6.2d,  v1.2s,  v31.2s
        smull2          v7.2d,  v1.4s,  v31.4s
        smull           v16.2d, v2.2s,  v31.2s
        smull2          v17.2d, v2.4s,  v31.4s
        smull           v18.2d, v3.2s,  v31.2s
        smull2          v19.2d, v3.4s,  v31.4s
        sqrshrn         v0.2s,  v4.2d,  #8
        sqrshrn2        v0.4s,  v5.2d,  #8
        sqrshrn         v1.2s,  v6.2d,  #8
        sqrshrn2        v1.4s,  v7.2d,  #8
        sqrshrn         v2.2s,  v16.2d, #8
        sqrshrn2        v2.4s,  v17.2d, #8
        sqrshrn         v3.2s,  v18.2d, #8
        sqrshrn2        v3.4s,  v19.2d, #8
        stp             q0,  q1,  [x0], #32
        stp             q2,  q3,  [x0], #32
        subs            w2, w2, #16
        b.ge            1b
2:
        adds            w2, w2, #16
        b.eq            9f

        /* 4-sample (16-byte) tail loop */
        subs            w2, w2, #4
        b.lt            4f
3:
        ldr             q0, [x1], #16
        smull           v4.2d,  v0.2s,  v31.2s
        smull2          v5.2d,  v0.4s,  v31.4s
        sqrshrn         v0.2s,  v4.2d,  #8
        sqrshrn2        v0.4s,  v5.2d,  #8
        str             q0, [x0], #16
        subs            w2, w2, #4
        b.ge            3b
4:
        adds            w2, w2, #4
        b.eq            9f

        /* 1..3 scalar tail (exact 64-bit) */
        mov             w5, #0x7fffffff
        mov             w6, #0x80000000
        sxtw            x6, w6
5:
        ldr             w4, [x1], #4
        smull           x4, w4, w3
        add             x4, x4, #128
        asr             x4, x4, #8
        cmp             x4, x5
        csel            x4, x5, x4, gt
        cmp             x4, x6
        csel            x4, x6, x4, lt
        str             w4, [x0], #4
        subs            w2, w2, #1
        b.gt            5b
9:
        ret
endfunc
