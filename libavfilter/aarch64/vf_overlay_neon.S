/*
 * AArch64 NEON optimizations for overlay filter (bit-exact FAST_DIV255)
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

#include "libavutil/aarch64/asm.S"

// Exact bit-identical FAST_DIV255(s * a + d * (255 - a)):
// x = s * a + d * (~a) <= 65025; t = x + 128 <= 65153; (t + (t >> 8)) >> 8 <= 255
.macro BLEND_16PX sreg, dreg, areg, c128, t0, t1, inva, out
        mvn             \inva\().16b, \areg\().16b
        umull           \t0\().8h,  \sreg\().8b,  \areg\().8b
        umull2          \t1\().8h,  \sreg\().16b, \areg\().16b
        umlal           \t0\().8h,  \dreg\().8b,  \inva\().8b
        umlal2          \t1\().8h,  \dreg\().16b, \inva\().16b
        add             \t0\().8h,  \t0\().8h,    \c128\().8h
        add             \t1\().8h,  \t1\().8h,    \c128\().8h
        usra            \t0\().8h,  \t0\().8h,    #8
        usra            \t1\().8h,  \t1\().8h,    #8
        shrn            \out\().8b, \t0\().8h,    #8
        shrn2           \out\().16b, \t1\().8h,   #8
.endm

.macro BLEND_8PX sreg, dreg, areg, c128, t0, inva, out
        mvn             \inva\().8b, \areg\().8b
        umull           \t0\().8h,   \sreg\().8b, \areg\().8b
        umlal           \t0\().8h,   \dreg\().8b, \inva\().8b
        add             \t0\().8h,   \t0\().8h,   \c128\().8h
        usra            \t0\().8h,   \t0\().8h,   #8
        shrn            \out\().8b,  \t0\().8h,   #8
.endm

// ============================================================================
// int ff_overlay_row_44_neon(uint8_t *d, uint8_t *da, uint8_t *s, uint8_t *a,
//                            int w, ptrdiff_t alinesize)
// x0=d, x1=da, x2=s, x3=a, w4=w, x5=alinesize -> returns w0 = pixels processed
// ============================================================================
function ff_overlay_row_44_neon, export=1
        mov             w6, #0                          // x = 0
        cmp             w4, #8
        blt             9f
        movi            v7.8h, #128

        subs            w4, w4, #16
        blt             2f
1:
        ldr             q0, [x2], #16
        ldr             q1, [x0]
        ldr             q2, [x3], #16
        BLEND_16PX      v0, v1, v2, v7, v3, v4, v5, v6
        str             q6, [x0], #16
        add             w6, w6, #16
        subs            w4, w4, #16
        bge             1b
2:
        adds            w4, w4, #8
        blt             9f
        ldr             d0, [x2]
        ldr             d1, [x0]
        ldr             d2, [x3]
        BLEND_8PX       v0, v1, v2, v7, v3, v5, v6
        str             d6, [x0]
        add             w6, w6, #8
9:
        mov             w0, w6
        ret
endfunc

// ============================================================================
// int ff_overlay_row_22_neon(uint8_t *d, uint8_t *da, uint8_t *s, uint8_t *a,
//                            int w, ptrdiff_t alinesize)
// alpha_h = (a[0] + a[1]) >> 1; alpha = (a[0] + alpha_h) >> 1
// Stops strictly before last chroma pixel (w - 1).
// ============================================================================
function ff_overlay_row_22_neon, export=1
        mov             w6, #0
        sub             w4, w4, #1
        cmp             w4, #8
        blt             9f
        movi            v7.8h, #128

        subs            w4, w4, #16
        blt             2f
1:
        ldr             q0, [x2], #16
        ldr             q1, [x0]
        ld2             {v16.16b, v17.16b}, [x3], #32
        uhadd           v17.16b, v16.16b, v17.16b
        uhadd           v2.16b,  v16.16b, v17.16b
        BLEND_16PX      v0, v1, v2, v7, v3, v4, v5, v6
        str             q6, [x0], #16
        add             w6, w6, #16
        subs            w4, w4, #16
        bge             1b
2:
        adds            w4, w4, #8
        blt             9f
        ldr             d0, [x2]
        ldr             d1, [x0]
        ld2             {v16.8b, v17.8b}, [x3]
        uhadd           v17.8b, v16.8b, v17.8b
        uhadd           v2.8b,  v16.8b, v17.8b
        BLEND_8PX       v0, v1, v2, v7, v3, v5, v6
        str             d6, [x0]
        add             w6, w6, #8
9:
        mov             w0, w6
        ret
endfunc

// ============================================================================
// int ff_overlay_row_20_neon(uint8_t *d, uint8_t *da, uint8_t *s, uint8_t *a,
//                            int w, ptrdiff_t alinesize)
// alpha = (a[0] + a[1] + a2[0] + a2[1]) >> 2
// Stops strictly before last chroma pixel (w - 1).
// ============================================================================
function ff_overlay_row_20_neon, export=1
        mov             w6, #0
        sub             w4, w4, #1
        cmp             w4, #8
        blt             9f
        add             x1, x3, x5                      // a2 = a + alinesize
        movi            v7.8h, #128

        subs            w4, w4, #16
        blt             2f
1:
        ldr             q0, [x2], #16
        ldr             q1, [x0]
        ldp             q16, q17, [x3], #32
        ldp             q18, q19, [x1], #32
        uaddlp          v16.8h, v16.16b
        uaddlp          v17.8h, v17.16b
        uadalp          v16.8h, v18.16b
        uadalp          v17.8h, v19.16b
        shrn            v2.8b,  v16.8h, #2
        shrn2           v2.16b, v17.8h, #2
        BLEND_16PX      v0, v1, v2, v7, v3, v4, v5, v6
        str             q6, [x0], #16
        add             w6, w6, #16
        subs            w4, w4, #16
        bge             1b
2:
        adds            w4, w4, #8
        blt             9f
        ldr             d0, [x2]
        ldr             d1, [x0]
        ldr             q16, [x3]
        ldr             q18, [x1]
        uaddlp          v16.8h, v16.16b
        uadalp          v16.8h, v18.16b
        shrn            v2.8b,  v16.8h, #2
        BLEND_8PX       v0, v1, v2, v7, v3, v5, v6
        str             d6, [x0]
        add             w6, w6, #8
9:
        mov             w0, w6
        ret
endfunc
