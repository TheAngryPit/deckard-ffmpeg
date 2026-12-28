/*
 * AArch64 NEON optimizations for yadif filter (8-bit, 9..12-bit, 13..16-bit)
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

// Common signature:
// void ff_yadif_filter_line_*_neon(void *dst, void *prev, void *cur, void *next,
//                                  int w, int prefs, int mrefs, int parity, int mode)
// x0=dst, x1=prev, x2=cur, x3=next, w4=w, w5=prefs, w6=mrefs, w7=parity, [sp,#0]=mode
// Note: [sp, #0] is the ONLY stack argument -> identical offset on Apple Darwin & Linux AAPCS64!

// ============================================================================
// 8-bit YADIF: 8 pixels/iter in signed 16-bit (.8h) + 1-pixel tail for w < 8
// ============================================================================
.macro YADIF8_LOAD_8 vreg, base, off
        add             x17, \base, \off
        ldr             d\vreg, [x17]
        uxtl            v\vreg\().8h, v\vreg\().8b
.endm

.macro YADIF8_LOAD_1 vreg, base, off
        add             x17, \base, \off
        ldr             b\vreg, [x17]
        uxtl            v\vreg\().8h, v\vreg\().8b
.endm

.macro YADIF8_BODY is_vec
        // Pointers:
        // x11 = cur + mrefs,  x12 = cur + prefs
        // x13 = prev + mrefs, x14 = prev + prefs
        // x15 = next + mrefs, x16 = next + prefs
        // x9  = prev2,        x10 = next2
        add             x11, x2, x6
        add             x12, x2, x5
        add             x13, x1, x6
        add             x14, x1, x5
        add             x15, x3, x6
        add             x16, x3, x5

.if \is_vec
        // c = cur[mrefs] (v8), e = cur[prefs] (v9)
        ldr             d8,  [x11]
        ldr             d9,  [x12]
        // prev2[0] (v2), next2[0] (v3)
        ldr             d2,  [x9]
        ldr             d3,  [x10]
        // prev[mrefs] (v4), prev[prefs] (v5), next[mrefs] (v6), next[prefs] (v7)
        ldr             d4,  [x13]
        ldr             d5,  [x14]
        ldr             d6,  [x15]
        ldr             d7,  [x16]
.else
        ldr             b8,  [x11]
        ldr             b9,  [x12]
        ldr             b2,  [x9]
        ldr             b3,  [x10]
        ldr             b4,  [x13]
        ldr             b5,  [x14]
        ldr             b6,  [x15]
        ldr             b7,  [x16]
.endif
        uxtl            v8.8h, v8.8b                    // c
        uxtl            v9.8h, v9.8b                    // e
        uxtl            v2.8h, v2.8b                    // prev2[0]
        uxtl            v3.8h, v3.8b                    // next2[0]
        uhadd           v10.8h, v2.8h, v3.8h            // d = (prev2 + next2) >> 1
        sabd            v11.8h, v2.8h, v3.8h
        ushr            v11.8h, v11.8h, #1              // temporal_diff0 >> 1

        uxtl            v4.8h, v4.8b
        uxtl            v5.8h, v5.8b
        sabd            v4.8h, v4.8h, v8.8h
        sabd            v5.8h, v5.8h, v9.8h
        uhadd           v4.8h, v4.8h, v5.8h             // temporal_diff1
        smax            v11.8h, v11.8h, v4.8h

        uxtl            v6.8h, v6.8b
        uxtl            v7.8h, v7.8b
        sabd            v6.8h, v6.8h, v8.8h
        sabd            v7.8h, v7.8h, v9.8h
        uhadd           v6.8h, v6.8h, v7.8h             // temporal_diff2
        smax            v11.8h, v11.8h, v6.8h           // diff

        // Spatial j = 0: pred = (c + e) >> 1 (v1), score = |c-e| + |m-1 - p-1| + |m+1 - p+1| - 1 (v0)
        uhadd           v1.8h, v8.8h, v9.8h
        sabd            v0.8h, v8.8h, v9.8h

        // Load cur[mrefs - 3 .. +3] and cur[prefs - 3 .. +3] strictly in-bounds (0 OOB reads!)
.if \is_vec
        ldur            d20, [x11, #-3]                 // m[-3]
        ldur            d21, [x11, #3]                  // m[+3]
        ldur            d22, [x12, #-3]                 // p[-3]
        ldur            d23, [x12, #3]                  // p[+3]
        ldur            d12, [x11, #-1]                 // m[-1]
        ldur            d14, [x11, #1]                  // m[+1]
        ldur            d15, [x12, #-1]                 // p[-1]
        ldur            d13, [x12, #1]                  // p[+1]
        ldur            d24, [x11, #-2]                 // m[-2]
        ldur            d25, [x11, #2]                  // m[+2]
        ldur            d26, [x12, #-2]                 // p[-2]
        ldur            d27, [x12, #2]                  // p[+2]
.else
        ldur            b20, [x11, #-3]                 // m[-3]
        ldur            b21, [x11, #3]                  // m[+3]
        ldur            b22, [x12, #-3]                 // p[-3]
        ldur            b23, [x12, #3]                  // p[+3]
        ldur            b12, [x11, #-1]                 // m[-1]
        ldur            b14, [x11, #1]                  // m[+1]
        ldur            b15, [x12, #-1]                 // p[-1]
        ldur            b13, [x12, #1]                  // p[+1]
        ldur            b24, [x11, #-2]                 // m[-2]
        ldur            b25, [x11, #2]                  // m[+2]
        ldur            b26, [x12, #-2]                 // p[-2]
        ldur            b27, [x12, #2]                  // p[+2]
.endif
        uxtl            v12.8h, v12.8b                  // m[-1]
        uxtl            v13.8h, v13.8b                  // p[+1]
        uxtl            v14.8h, v14.8b                  // m[+1]
        uxtl            v15.8h, v15.8b                  // p[-1]
        uxtl            v20.8h, v20.8b                  // m[-3]
        uxtl            v21.8h, v21.8b                  // m[+3]
        uxtl            v22.8h, v22.8b                  // p[-3]
        uxtl            v23.8h, v23.8b                  // p[+3]
        uxtl            v24.8h, v24.8b                  // m[-2]
        uxtl            v25.8h, v25.8b                  // m[+2]
        uxtl            v26.8h, v26.8b                  // p[-2]
        uxtl            v27.8h, v27.8b                  // p[+2]

        sabd            v2.8h, v12.8h, v15.8h           // |m[-1] - p[-1]|
        sabd            v3.8h, v14.8h, v13.8h           // |m[+1] - p[+1]|
        add             v0.8h, v0.8h, v2.8h
        add             v0.8h, v0.8h, v3.8h
        sub             v0.8h, v0.8h, v31.8h            // spatial_score -= 1

        // j = -1 (CHECK1): |m[-2]-p[0]| + |m[-1]-p[+1]| + |m[0]-p[+2]|, pred=(m[-1]+p[+1])>>1
        sabd            v2.8h, v24.8h, v9.8h
        sabd            v3.8h, v12.8h, v13.8h
        sabd            v4.8h, v8.8h,  v27.8h
        uhadd           v5.8h, v12.8h, v13.8h
        add             v2.8h, v2.8h, v3.8h
        add             v2.8h, v2.8h, v4.8h
        cmgt            v6.8h, v0.8h, v2.8h             // mask1 = (score < spatial_score)
        smin            v0.8h, v0.8h, v2.8h
        bit             v1.16b, v5.16b, v6.16b

        // j = -2 (CHECK2 nested in j=-1): |m[-3]-p[+1]| + |m[-2]-p[+2]| + |m[-1]-p[+3]|, pred=(m[-2]+p[+2])>>1
        sabd            v2.8h, v20.8h, v13.8h
        sabd            v3.8h, v24.8h, v27.8h
        sabd            v4.8h, v12.8h, v23.8h
        uhadd           v5.8h, v24.8h, v27.8h
        add             v2.8h, v2.8h, v3.8h
        add             v2.8h, v2.8h, v4.8h
        cmgt            v3.8h, v0.8h, v2.8h
        and             v3.16b, v3.16b, v6.16b          // mask2 = (score < spatial_score) & mask1
        bit             v0.16b, v2.16b, v3.16b
        bit             v1.16b, v5.16b, v3.16b

        // j = +1 (CHECK1): |m[0]-p[-2]| + |m[+1]-p[-1]| + |m[+2]-p[0]|, pred=(m[+1]+p[-1])>>1
        sabd            v2.8h, v8.8h,  v26.8h
        sabd            v3.8h, v14.8h, v15.8h
        sabd            v4.8h, v25.8h, v9.8h
        uhadd           v5.8h, v14.8h, v15.8h
        add             v2.8h, v2.8h, v3.8h
        add             v2.8h, v2.8h, v4.8h
        cmgt            v6.8h, v0.8h, v2.8h             // mask1
        smin            v0.8h, v0.8h, v2.8h
        bit             v1.16b, v5.16b, v6.16b

        // j = +2 (CHECK2 nested in j=+1): |m[+1]-p[-3]| + |m[+2]-p[-2]| + |m[+3]-p[-1]|, pred=(m[+2]+p[-2])>>1
        sabd            v2.8h, v14.8h, v22.8h
        sabd            v3.8h, v25.8h, v26.8h
        sabd            v4.8h, v21.8h, v15.8h
        uhadd           v5.8h, v25.8h, v26.8h
        add             v2.8h, v2.8h, v3.8h
        add             v2.8h, v2.8h, v4.8h
        cmgt            v3.8h, v0.8h, v2.8h
        and             v3.16b, v3.16b, v6.16b
        bit             v1.16b, v5.16b, v3.16b

        // Spatial interlacing check if !(mode & 2)
        tbnz            w8, #1, 5f
        lsl             x13, x6, #1                     // 2 * mrefs
        lsl             x14, x5, #1                     // 2 * prefs
.if \is_vec
        YADIF8_LOAD_8   2, x9,  x13
        YADIF8_LOAD_8   4, x10, x13
        YADIF8_LOAD_8   3, x9,  x14
        YADIF8_LOAD_8   5, x10, x14
.else
        YADIF8_LOAD_1   2, x9,  x13
        YADIF8_LOAD_1   4, x10, x13
        YADIF8_LOAD_1   3, x9,  x14
        YADIF8_LOAD_1   5, x10, x14
.endif
        uhadd           v2.8h, v2.8h, v4.8h             // b
        uhadd           v3.8h, v3.8h, v5.8h             // f
        sub             v2.8h, v2.8h, v8.8h             // b - c
        sub             v3.8h, v3.8h, v9.8h             // f - e
        sub             v4.8h, v10.8h, v8.8h            // d - c
        sub             v5.8h, v10.8h, v9.8h            // d - e
        smin            v6.8h, v2.8h, v3.8h             // min(b-c, f-e)
        smax            v2.8h, v2.8h, v3.8h             // max(b-c, f-e)
        smax            v6.8h, v6.8h, v4.8h
        smin            v2.8h, v2.8h, v4.8h
        smax            v6.8h, v6.8h, v5.8h             // max
        smin            v2.8h, v2.8h, v5.8h             // min
        neg             v6.8h, v6.8h                    // -max
        smax            v11.8h, v11.8h, v2.8h
        smax            v11.8h, v11.8h, v6.8h

5:
        sub             v2.8h, v10.8h, v11.8h           // d - diff
        add             v3.8h, v10.8h, v11.8h           // d + diff
        smax            v1.8h, v1.8h, v2.8h
        smin            v1.8h, v1.8h, v3.8h
        sqxtun          v1.8b, v1.8h
.if \is_vec
        str             d1, [x0]
.else
        str             b1, [x0]
.endif
.endm

function ff_yadif_filter_line_neon, export=1
        ldr             w8, [sp, #0]                    // mode (read before stack adjust!)
        cmp             w4, #0
        ble             99f

        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]

        sxtw            x5, w5                          // prefs
        sxtw            x6, w6                          // mrefs
        cmp             w7, #0
        csel            x9,  x1, x2, ne                 // prev2 = parity ? prev : cur
        csel            x10, x2, x3, ne                 // next2 = parity ? cur  : next
        movi            v31.8h, #1

        cmp             w4, #8
        blt             20f
10:
        YADIF8_BODY     1
        subs            w4, w4, #8
        ble             90f
        cmp             w4, #8
        bge             12f
        sxtw            x17, w4                         // last partial 8-px overlapping step
        add             x0,  x0,  x17
        add             x1,  x1,  x17
        add             x2,  x2,  x17
        add             x3,  x3,  x17
        add             x9,  x9,  x17
        add             x10, x10, x17
        mov             w4, #8
        b               10b
12:
        add             x0,  x0,  #8
        add             x1,  x1,  #8
        add             x2,  x2,  #8
        add             x3,  x3,  #8
        add             x9,  x9,  #8
        add             x10, x10, #8
        b               10b

20:
        YADIF8_BODY     0
        add             x0,  x0,  #1
        add             x1,  x1,  #1
        add             x2,  x2,  #1
        add             x3,  x3,  #1
        add             x9,  x9,  #1
        add             x10, x10, #1
        subs            w4, w4, #1
        bgt             20b

90:
        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
99:
        ret
endfunc

// ============================================================================
// 9..12-bit YADIF: 8 pixels/iter in signed 16-bit (.8h), max score=12285 <= 32767
// ============================================================================
.macro YADIF10_BODY is_vec
        add             x11, x2, x6
        add             x12, x2, x5
        add             x13, x1, x6
        add             x14, x1, x5
        add             x15, x3, x6
        add             x16, x3, x5

.if \is_vec
        ldr             q8,  [x11]                      // c
        ldr             q9,  [x12]                      // e
        ldr             q2,  [x9]                       // prev2[0]
        ldr             q3,  [x10]                      // next2[0]
        ldr             q4,  [x13]
        ldr             q5,  [x14]
        ldr             q6,  [x15]
        ldr             q7,  [x16]
.else
        ldr             h8,  [x11]
        ldr             h9,  [x12]
        ldr             h2,  [x9]
        ldr             h3,  [x10]
        ldr             h4,  [x13]
        ldr             h5,  [x14]
        ldr             h6,  [x15]
        ldr             h7,  [x16]
.endif
        uhadd           v10.8h, v2.8h, v3.8h            // d
        sabd            v11.8h, v2.8h, v3.8h
        ushr            v11.8h, v11.8h, #1              // temporal_diff0 >> 1

        sabd            v4.8h, v4.8h, v8.8h
        sabd            v5.8h, v5.8h, v9.8h
        uhadd           v4.8h, v4.8h, v5.8h
        smax            v11.8h, v11.8h, v4.8h

        sabd            v6.8h, v6.8h, v8.8h
        sabd            v7.8h, v7.8h, v9.8h
        uhadd           v6.8h, v6.8h, v7.8h
        smax            v11.8h, v11.8h, v6.8h

        uhadd           v1.8h, v8.8h, v9.8h
        sabd            v0.8h, v8.8h, v9.8h

.if \is_vec
        ldur            q20, [x11, #-6]                 // m[-3]
        ldur            q21, [x11, #6]                  // m[+3]
        ldur            q22, [x12, #-6]                 // p[-3]
        ldur            q23, [x12, #6]                  // p[+3]
        ldur            q12, [x11, #-2]                 // m[-1]
        ldur            q14, [x11, #2]                  // m[+1]
        ldur            q15, [x12, #-2]                 // p[-1]
        ldur            q13, [x12, #2]                  // p[+1]
        ldur            q24, [x11, #-4]                 // m[-2]
        ldur            q25, [x11, #4]                  // m[+2]
        ldur            q26, [x12, #-4]                 // p[-2]
        ldur            q27, [x12, #4]                  // p[+2]
.else
        ldur            h20, [x11, #-6]
        ldur            h21, [x11, #6]
        ldur            h22, [x12, #-6]
        ldur            h23, [x12, #6]
        ldur            h12, [x11, #-2]
        ldur            h14, [x11, #2]
        ldur            h15, [x12, #-2]
        ldur            h13, [x12, #2]
        ldur            h24, [x11, #-4]
        ldur            h25, [x11, #4]
        ldur            h26, [x12, #-4]
        ldur            h27, [x12, #4]
.endif
        sabd            v2.8h, v12.8h, v15.8h
        sabd            v3.8h, v14.8h, v13.8h
        add             v0.8h, v0.8h, v2.8h
        add             v0.8h, v0.8h, v3.8h
        sub             v0.8h, v0.8h, v31.8h

        // j = -1
        sabd            v2.8h, v24.8h, v9.8h
        sabd            v3.8h, v12.8h, v13.8h
        sabd            v4.8h, v8.8h,  v27.8h
        uhadd           v5.8h, v12.8h, v13.8h
        add             v2.8h, v2.8h, v3.8h
        add             v2.8h, v2.8h, v4.8h
        cmgt            v6.8h, v0.8h, v2.8h
        smin            v0.8h, v0.8h, v2.8h
        bit             v1.16b, v5.16b, v6.16b

        // j = -2
        sabd            v2.8h, v20.8h, v13.8h
        sabd            v3.8h, v24.8h, v27.8h
        sabd            v4.8h, v12.8h, v23.8h
        uhadd           v5.8h, v24.8h, v27.8h
        add             v2.8h, v2.8h, v3.8h
        add             v2.8h, v2.8h, v4.8h
        cmgt            v3.8h, v0.8h, v2.8h
        and             v3.16b, v3.16b, v6.16b
        bit             v0.16b, v2.16b, v3.16b
        bit             v1.16b, v5.16b, v3.16b

        // j = +1
        sabd            v2.8h, v8.8h,  v26.8h
        sabd            v3.8h, v14.8h, v15.8h
        sabd            v4.8h, v25.8h, v9.8h
        uhadd           v5.8h, v14.8h, v15.8h
        add             v2.8h, v2.8h, v3.8h
        add             v2.8h, v2.8h, v4.8h
        cmgt            v6.8h, v0.8h, v2.8h
        smin            v0.8h, v0.8h, v2.8h
        bit             v1.16b, v5.16b, v6.16b

        // j = +2
        sabd            v2.8h, v14.8h, v22.8h
        sabd            v3.8h, v25.8h, v26.8h
        sabd            v4.8h, v21.8h, v15.8h
        uhadd           v5.8h, v25.8h, v26.8h
        add             v2.8h, v2.8h, v3.8h
        add             v2.8h, v2.8h, v4.8h
        cmgt            v3.8h, v0.8h, v2.8h
        and             v3.16b, v3.16b, v6.16b
        bit             v1.16b, v5.16b, v3.16b

        tbnz            w8, #1, 5f
        lsl             x13, x6, #1
        lsl             x14, x5, #1
        add             x15, x9,  x13
        add             x16, x10, x13
        add             x17, x9,  x14
.if \is_vec
        ldr             q2, [x15]
        ldr             q4, [x16]
        ldr             q3, [x17]
        add             x17, x10, x14
        ldr             q5, [x17]
.else
        ldr             h2, [x15]
        ldr             h4, [x16]
        ldr             h3, [x17]
        add             x17, x10, x14
        ldr             h5, [x17]
.endif
        uhadd           v2.8h, v2.8h, v4.8h
        uhadd           v3.8h, v3.8h, v5.8h
        sub             v2.8h, v2.8h, v8.8h
        sub             v3.8h, v3.8h, v9.8h
        sub             v4.8h, v10.8h, v8.8h
        sub             v5.8h, v10.8h, v9.8h
        smin            v6.8h, v2.8h, v3.8h
        smax            v2.8h, v2.8h, v3.8h
        smax            v6.8h, v6.8h, v4.8h
        smin            v2.8h, v2.8h, v4.8h
        smax            v6.8h, v6.8h, v5.8h
        smin            v2.8h, v2.8h, v5.8h
        neg             v6.8h, v6.8h
        smax            v11.8h, v11.8h, v2.8h
        smax            v11.8h, v11.8h, v6.8h

5:
        sub             v2.8h, v10.8h, v11.8h
        add             v3.8h, v10.8h, v11.8h
        smax            v1.8h, v1.8h, v2.8h
        smin            v1.8h, v1.8h, v3.8h
.if \is_vec
        str             q1, [x0]
.else
        str             h1, [x0]
.endif
.endm

function ff_yadif_filter_line_10bit_neon, export=1
        ldr             w8, [sp, #0]
        cmp             w4, #0
        ble             99f

        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]

        sxtw            x5, w5
        sxtw            x6, w6
        cmp             w7, #0
        csel            x9,  x1, x2, ne
        csel            x10, x2, x3, ne
        movi            v31.8h, #1

        cmp             w4, #8
        blt             20f
10:
        YADIF10_BODY    1
        subs            w4, w4, #8
        ble             90f
        cmp             w4, #8
        bge             12f
        sxtw            x17, w4
        lsl             x17, x17, #1                    // rem * 2 bytes
        add             x0,  x0,  x17
        add             x1,  x1,  x17
        add             x2,  x2,  x17
        add             x3,  x3,  x17
        add             x9,  x9,  x17
        add             x10, x10, x17
        mov             w4, #8
        b               10b
12:
        add             x0,  x0,  #16
        add             x1,  x1,  #16
        add             x2,  x2,  #16
        add             x3,  x3,  #16
        add             x9,  x9,  #16
        add             x10, x10, #16
        b               10b

20:
        YADIF10_BODY    0
        add             x0,  x0,  #2
        add             x1,  x1,  #2
        add             x2,  x2,  #2
        add             x3,  x3,  #2
        add             x9,  x9,  #2
        add             x10, x10, #2
        subs            w4, w4, #1
        bgt             20b

90:
        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
99:
        ret
endfunc

// ============================================================================
// 13..16-bit YADIF: 4 pixels/iter in signed 32-bit (.4s), zero overflow up to 16-bit
// ============================================================================
.macro YADIF16_BODY is_vec
        add             x11, x2, x6
        add             x12, x2, x5
        add             x13, x1, x6
        add             x14, x1, x5
        add             x15, x3, x6
        add             x16, x3, x5

.if \is_vec
        ldr             d8,  [x11]
        ldr             d9,  [x12]
        ldr             d2,  [x9]
        ldr             d3,  [x10]
        ldr             d4,  [x13]
        ldr             d5,  [x14]
        ldr             d6,  [x15]
        ldr             d7,  [x16]
.else
        ldr             h8,  [x11]
        ldr             h9,  [x12]
        ldr             h2,  [x9]
        ldr             h3,  [x10]
        ldr             h4,  [x13]
        ldr             h5,  [x14]
        ldr             h6,  [x15]
        ldr             h7,  [x16]
.endif
        uxtl            v8.4s, v8.4h
        uxtl            v9.4s, v9.4h
        uxtl            v2.4s, v2.4h
        uxtl            v3.4s, v3.4h
        uhadd           v10.4s, v2.4s, v3.4s
        sabd            v11.4s, v2.4s, v3.4s
        ushr            v11.4s, v11.4s, #1

        uxtl            v4.4s, v4.4h
        uxtl            v5.4s, v5.4h
        sabd            v4.4s, v4.4s, v8.4s
        sabd            v5.4s, v5.4s, v9.4s
        uhadd           v4.4s, v4.4s, v5.4s
        smax            v11.4s, v11.4s, v4.4s

        uxtl            v6.4s, v6.4h
        uxtl            v7.4s, v7.4h
        sabd            v6.4s, v6.4s, v8.4s
        sabd            v7.4s, v7.4s, v9.4s
        uhadd           v6.4s, v6.4s, v7.4s
        smax            v11.4s, v11.4s, v6.4s

        uhadd           v1.4s, v8.4s, v9.4s
        sabd            v0.4s, v8.4s, v9.4s

.if \is_vec
        ldur            d20, [x11, #-6]
        ldur            d21, [x11, #6]
        ldur            d22, [x12, #-6]
        ldur            d23, [x12, #6]
        ldur            d12, [x11, #-2]
        ldur            d14, [x11, #2]
        ldur            d15, [x12, #-2]
        ldur            d13, [x12, #2]
        ldur            d24, [x11, #-4]
        ldur            d25, [x11, #4]
        ldur            d26, [x12, #-4]
        ldur            d27, [x12, #4]
.else
        ldur            h20, [x11, #-6]
        ldur            h21, [x11, #6]
        ldur            h22, [x12, #-6]
        ldur            h23, [x12, #6]
        ldur            h12, [x11, #-2]
        ldur            h14, [x11, #2]
        ldur            h15, [x12, #-2]
        ldur            h13, [x12, #2]
        ldur            h24, [x11, #-4]
        ldur            h25, [x11, #4]
        ldur            h26, [x12, #-4]
        ldur            h27, [x12, #4]
.endif
        uxtl            v12.4s, v12.4h
        uxtl            v13.4s, v13.4h
        uxtl            v14.4s, v14.4h
        uxtl            v15.4s, v15.4h
        uxtl            v20.4s, v20.4h
        uxtl            v21.4s, v21.4h
        uxtl            v22.4s, v22.4h
        uxtl            v23.4s, v23.4h
        uxtl            v24.4s, v24.4h
        uxtl            v25.4s, v25.4h
        uxtl            v26.4s, v26.4h
        uxtl            v27.4s, v27.4h

        sabd            v2.4s, v12.4s, v15.4s
        sabd            v3.4s, v14.4s, v13.4s
        add             v0.4s, v0.4s, v2.4s
        add             v0.4s, v0.4s, v3.4s
        sub             v0.4s, v0.4s, v31.4s

        // j = -1
        sabd            v2.4s, v24.4s, v9.4s
        sabd            v3.4s, v12.4s, v13.4s
        sabd            v4.4s, v8.4s,  v27.4s
        uhadd           v5.4s, v12.4s, v13.4s
        add             v2.4s, v2.4s, v3.4s
        add             v2.4s, v2.4s, v4.4s
        cmgt            v6.4s, v0.4s, v2.4s
        smin            v0.4s, v0.4s, v2.4s
        bit             v1.16b, v5.16b, v6.16b

        // j = -2
        sabd            v2.4s, v20.4s, v13.4s
        sabd            v3.4s, v24.4s, v27.4s
        sabd            v4.4s, v12.4s, v23.4s
        uhadd           v5.4s, v24.4s, v27.4s
        add             v2.4s, v2.4s, v3.4s
        add             v2.4s, v2.4s, v4.4s
        cmgt            v3.4s, v0.4s, v2.4s
        and             v3.16b, v3.16b, v6.16b
        bit             v0.16b, v2.16b, v3.16b
        bit             v1.16b, v5.16b, v3.16b

        // j = +1
        sabd            v2.4s, v8.4s,  v26.4s
        sabd            v3.4s, v14.4s, v15.4s
        sabd            v4.4s, v25.4s, v9.4s
        uhadd           v5.4s, v14.4s, v15.4s
        add             v2.4s, v2.4s, v3.4s
        add             v2.4s, v2.4s, v4.4s
        cmgt            v6.4s, v0.4s, v2.4s
        smin            v0.4s, v0.4s, v2.4s
        bit             v1.16b, v5.16b, v6.16b

        // j = +2
        sabd            v2.4s, v14.4s, v22.4s
        sabd            v3.4s, v25.4s, v26.4s
        sabd            v4.4s, v21.4s, v15.4s
        uhadd           v5.4s, v25.4s, v26.4s
        add             v2.4s, v2.4s, v3.4s
        add             v2.4s, v2.4s, v4.4s
        cmgt            v3.4s, v0.4s, v2.4s
        and             v3.16b, v3.16b, v6.16b
        bit             v1.16b, v5.16b, v3.16b

        tbnz            w8, #1, 5f
        lsl             x13, x6, #1
        lsl             x14, x5, #1
        add             x15, x9,  x13
        add             x16, x10, x13
        add             x17, x9,  x14
.if \is_vec
        ldr             d2, [x15]
        ldr             d4, [x16]
        ldr             d3, [x17]
        add             x17, x10, x14
        ldr             d5, [x17]
.else
        ldr             h2, [x15]
        ldr             h4, [x16]
        ldr             h3, [x17]
        add             x17, x10, x14
        ldr             h5, [x17]
.endif
        uxtl            v2.4s, v2.4h
        uxtl            v4.4s, v4.4h
        uxtl            v3.4s, v3.4h
        uxtl            v5.4s, v5.4h
        uhadd           v2.4s, v2.4s, v4.4s
        uhadd           v3.4s, v3.4s, v5.4s
        sub             v2.4s, v2.4s, v8.4s
        sub             v3.4s, v3.4s, v9.4s
        sub             v4.4s, v10.4s, v8.4s
        sub             v5.4s, v10.4s, v9.4s
        smin            v6.4s, v2.4s, v3.4s
        smax            v2.4s, v2.4s, v3.4s
        smax            v6.4s, v6.4s, v4.4s
        smin            v2.4s, v2.4s, v4.4s
        smax            v6.4s, v6.4s, v5.4s
        smin            v2.4s, v2.4s, v5.4s
        neg             v6.4s, v6.4s
        smax            v11.4s, v11.4s, v2.4s
        smax            v11.4s, v11.4s, v6.4s

5:
        sub             v2.4s, v10.4s, v11.4s
        add             v3.4s, v10.4s, v11.4s
        smax            v1.4s, v1.4s, v2.4s
        smin            v1.4s, v1.4s, v3.4s
        sqxtun          v1.4h, v1.4s
.if \is_vec
        str             d1, [x0]
.else
        str             h1, [x0]
.endif
.endm

function ff_yadif_filter_line_16bit_neon, export=1
        ldr             w8, [sp, #0]
        cmp             w4, #0
        ble             99f

        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]

        sxtw            x5, w5
        sxtw            x6, w6
        cmp             w7, #0
        csel            x9,  x1, x2, ne
        csel            x10, x2, x3, ne
        movi            v31.4s, #1

        cmp             w4, #4
        blt             20f
10:
        YADIF16_BODY    1
        subs            w4, w4, #4
        ble             90f
        cmp             w4, #4
        bge             12f
        sxtw            x17, w4
        lsl             x17, x17, #1
        add             x0,  x0,  x17
        add             x1,  x1,  x17
        add             x2,  x2,  x17
        add             x3,  x3,  x17
        add             x9,  x9,  x17
        add             x10, x10, x17
        mov             w4, #4
        b               10b
12:
        add             x0,  x0,  #8
        add             x1,  x1,  #8
        add             x2,  x2,  #8
        add             x3,  x3,  #8
        add             x9,  x9,  #8
        add             x10, x10, #8
        b               10b

20:
        YADIF16_BODY    0
        add             x0,  x0,  #2
        add             x1,  x1,  #2
        add             x2,  x2,  #2
        add             x3,  x3,  #2
        add             x9,  x9,  #2
        add             x10, x10, #2
        subs            w4, w4, #1
        bgt             20b

90:
        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
99:
        ret
endfunc
