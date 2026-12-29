/*
 * AArch64 NEON optimizations for atadenoise filter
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

// ============================================================================
// void ff_atadenoise_filter_row8_neon(const uint8_t *src, uint8_t *dst,
//                                     const uint8_t **srcf,
//                                     int w, int mid, int size,
//                                     int thra, int thrb, const float *weights)
//
// 8-bit PARALLEL algorithm: 16 px/iter + 8 px tail + scalar tail.
// Pure leaf function: touches ONLY caller-saved x0..x17 and v0..v7, v16..v31.
// ============================================================================
function ff_atadenoise_filter_row8_neon, export=1
        cmp             w3, #0
        b.le            99f

        sub             w9, w4, #1
        add             x16, x2, w9, sxtw #3    // &srcf[mid - 1]
        sub             w8, w5, #1
        sub             w8, w8, w4              // size - 1 - mid
        cmp             w8, w4
        csel            w8, w8, w4, lt          // n_pairs = min(mid, size - 1 - mid)
        mov             x14, #0                 // byte offset

        cmp             w8, #0
        b.le            30f
        cmp             w5, #255
        b.hi            30f

        // Unsigned clamp thra/thrb to 0xFFFF for uint16 cmhi (preserves w6/w7 for scalar tail)
        mov             w15, #0xffff
        cmp             w6, w15
        csel            w9, w6, w15, lo
        dup             v0.8h, w9               // thra
        cmp             w7, w15
        csel            w9, w7, w15, lo
        dup             v1.8h, w9               // thrb
        movi            v2.8h, #1               // ones
        movi            v3.16b, #0xff           // active mask

        cmp             w3, #16
        b.lt            10f

        // 16 pixels/iter
1:
        ldr             q24, [x0, x14]          // src[x..x+15]
        uxtl            v4.8h,  v24.8b          // src_lo
        uxtl2           v5.8h,  v24.16b         // src_hi
        mov             v6.16b,  v4.16b         // sum_lo
        mov             v7.16b,  v5.16b         // sum_hi
        mov             v16.16b, v2.16b         // cnt_lo = 1
        mov             v17.16b, v2.16b         // cnt_hi = 1
        movi            v18.16b, #0             // lsumdiff_lo = 0
        movi            v19.16b, #0             // lsumdiff_hi = 0
        movi            v20.16b, #0             // rsumdiff_lo = 0
        movi            v21.16b, #0             // rsumdiff_hi = 0
        mov             v22.16b, v3.16b         // mask_lo = 0xFFFF
        mov             v23.16b, v3.16b         // mask_hi = 0xFFFF
        mov             x10, x16                // &srcf[mid - 1]
        add             x11, x16, #16           // &srcf[mid + 1]
        mov             w9, w8                  // t = n_pairs
2:
        // Left frame j
        ldr             x12, [x10], #-8
        ldr             q24, [x12, x14]
        uxtl            v25.8h, v24.8b
        uxtl2           v26.8h, v24.16b
        uabd            v27.8h, v25.8h, v4.8h   // ldiff_lo
        uabd            v28.8h, v26.8h, v5.8h   // ldiff_hi
        uqadd           v18.8h, v18.8h, v27.8h  // lsumdiff_lo += ldiff_lo
        uqadd           v19.8h, v19.8h, v28.8h  // lsumdiff_hi += ldiff_hi
        cmhi            v27.8h, v27.8h, v0.8h   // ldiff > thra
        cmhi            v28.8h, v28.8h, v0.8h
        cmhi            v29.8h, v18.8h, v1.8h   // lsumdiff > thrb
        cmhi            v30.8h, v19.8h, v1.8h
        orr             v27.16b, v27.16b, v29.16b
        orr             v28.16b, v28.16b, v30.16b
        bic             v22.16b, v22.16b, v27.16b
        bic             v23.16b, v23.16b, v28.16b
        and             v25.16b, v25.16b, v22.16b
        and             v26.16b, v26.16b, v23.16b
        add             v6.8h,  v6.8h,  v25.8h
        add             v7.8h,  v7.8h,  v26.8h
        sub             v16.8h, v16.8h, v22.8h
        sub             v17.8h, v17.8h, v23.8h

        // Right frame i
        ldr             x12, [x11], #8
        ldr             q24, [x12, x14]
        uxtl            v25.8h, v24.8b
        uxtl2           v26.8h, v24.16b
        uabd            v27.8h, v25.8h, v4.8h   // rdiff_lo
        uabd            v28.8h, v26.8h, v5.8h   // rdiff_hi
        uqadd           v20.8h, v20.8h, v27.8h  // rsumdiff_lo += rdiff_lo
        uqadd           v21.8h, v21.8h, v28.8h  // rsumdiff_hi += rdiff_hi
        cmhi            v27.8h, v27.8h, v0.8h   // rdiff > thra
        cmhi            v28.8h, v28.8h, v0.8h
        cmhi            v29.8h, v20.8h, v1.8h   // rsumdiff > thrb
        cmhi            v30.8h, v21.8h, v1.8h
        orr             v27.16b, v27.16b, v29.16b
        orr             v28.16b, v28.16b, v30.16b
        bic             v22.16b, v22.16b, v27.16b
        bic             v23.16b, v23.16b, v28.16b
        and             v25.16b, v25.16b, v22.16b
        and             v26.16b, v26.16b, v23.16b
        add             v6.8h,  v6.8h,  v25.8h
        add             v7.8h,  v7.8h,  v26.8h
        sub             v16.8h, v16.8h, v22.8h
        sub             v17.8h, v17.8h, v23.8h

        orr             v31.16b, v22.16b, v23.16b
        umaxp           v31.4s,  v31.4s,  v31.4s
        fmov            x15, d31
        cbz             x15, 3f

        subs            w9, w9, #1
        b.gt            2b
3:
        ushr            v24.8h, v16.8h, #1
        ushr            v25.8h, v17.8h, #1
        add             v6.8h,  v6.8h,  v24.8h  // sum_lo + (cnt_lo >> 1)
        add             v7.8h,  v7.8h,  v25.8h  // sum_hi + (cnt_hi >> 1)

        uxtl            v24.4s, v6.4h
        uxtl2           v25.4s, v6.8h
        uxtl            v26.4s, v7.4h
        uxtl2           v27.4s, v7.8h
        uxtl            v28.4s, v16.4h
        uxtl2           v29.4s, v16.8h
        uxtl            v30.4s, v17.4h
        uxtl2           v31.4s, v17.8h
        ucvtf           v24.4s, v24.4s
        ucvtf           v25.4s, v25.4s
        ucvtf           v26.4s, v26.4s
        ucvtf           v27.4s, v27.4s
        ucvtf           v28.4s, v28.4s
        ucvtf           v29.4s, v29.4s
        ucvtf           v30.4s, v30.4s
        ucvtf           v31.4s, v31.4s
        fdiv            v24.4s, v24.4s, v28.4s
        fdiv            v25.4s, v25.4s, v29.4s
        fdiv            v26.4s, v26.4s, v30.4s
        fdiv            v27.4s, v27.4s, v31.4s
        fcvtzu          v24.4s, v24.4s
        fcvtzu          v25.4s, v25.4s
        fcvtzu          v26.4s, v26.4s
        fcvtzu          v27.4s, v27.4s
        xtn             v24.4h,  v24.4s
        xtn2            v24.8h,  v25.4s
        xtn             v26.4h,  v26.4s
        xtn2            v26.8h,  v27.4s
        xtn             v24.8b,  v24.8h
        xtn2            v24.16b, v26.8h
        str             q24, [x1, x14]

        add             x14, x14, #16
        sub             w3, w3, #16
        cmp             w3, #16
        b.ge            1b

        // 8-pixel tail
10:
        cmp             w3, #8
        b.lt            30f

        ldr             d24, [x0, x14]
        uxtl            v4.8h,   v24.8b
        mov             v6.16b,  v4.16b
        mov             v16.16b, v2.16b
        movi            v18.16b, #0
        movi            v20.16b, #0
        mov             v22.16b, v3.16b
        mov             x10, x16
        add             x11, x16, #16
        mov             w9, w8
12:
        ldr             x12, [x10], #-8
        ldr             d24, [x12, x14]
        uxtl            v25.8h, v24.8b
        uabd            v27.8h, v25.8h, v4.8h
        uqadd           v18.8h, v18.8h, v27.8h
        cmhi            v27.8h, v27.8h, v0.8h
        cmhi            v29.8h, v18.8h, v1.8h
        orr             v27.16b, v27.16b, v29.16b
        bic             v22.16b, v22.16b, v27.16b
        and             v25.16b, v25.16b, v22.16b
        add             v6.8h,  v6.8h,  v25.8h
        sub             v16.8h, v16.8h, v22.8h

        ldr             x12, [x11], #8
        ldr             d24, [x12, x14]
        uxtl            v25.8h, v24.8b
        uabd            v27.8h, v25.8h, v4.8h
        uqadd           v20.8h, v20.8h, v27.8h
        cmhi            v27.8h, v27.8h, v0.8h
        cmhi            v29.8h, v20.8h, v1.8h
        orr             v27.16b, v27.16b, v29.16b
        bic             v22.16b, v22.16b, v27.16b
        and             v25.16b, v25.16b, v22.16b
        add             v6.8h,  v6.8h,  v25.8h
        sub             v16.8h, v16.8h, v22.8h

        umaxp           v31.4s, v22.4s, v22.4s
        fmov            x15, d31
        cbz             x15, 13f

        subs            w9, w9, #1
        b.gt            12b
13:
        ushr            v24.8h, v16.8h, #1
        add             v6.8h,  v6.8h,  v24.8h
        uxtl            v24.4s, v6.4h
        uxtl2           v25.4s, v6.8h
        uxtl            v28.4s, v16.4h
        uxtl2           v29.4s, v16.8h
        ucvtf           v24.4s, v24.4s
        ucvtf           v25.4s, v25.4s
        ucvtf           v28.4s, v28.4s
        ucvtf           v29.4s, v29.4s
        fdiv            v24.4s, v24.4s, v28.4s
        fdiv            v25.4s, v25.4s, v29.4s
        fcvtzu          v24.4s, v24.4s
        fcvtzu          v25.4s, v25.4s
        xtn             v24.4h, v24.4s
        xtn2            v24.8h, v25.4s
        xtn             v24.8b, v24.8h
        str             d24, [x1, x14]
        add             x14, x14, #8
        sub             w3, w3, #8

        // Scalar tail (1..7 pixels, also fallback for n_pairs <= 0 or size > 255)
30:
        cbz             w3, 99f
31:
        ldrb            w13, [x0, x14]          // srcx
        mov             w15, w13                // sum
        mov             w2,  #1                 // cnt
        cmp             w8,  #0
        b.le            33f
        mov             w4,  #0                 // lsumdiff
        mov             w5,  #0                 // rsumdiff
        mov             x10, x16
        add             x11, x16, #16
        mov             w9,  w8
32:
        ldr             x12, [x10], #-8
        ldrb            w12, [x12, x14]
        subs            w17, w13, w12
        cneg            w17, w17, mi
        add             w4,  w4,  w17
        cmp             w17, w6
        b.hi            33f
        cmp             w4,  w7
        b.hi            33f
        add             w2,  w2,  #1
        add             w15, w15, w12

        ldr             x12, [x11], #8
        ldrb            w12, [x12, x14]
        subs            w17, w13, w12
        cneg            w17, w17, mi
        add             w5,  w5,  w17
        cmp             w17, w6
        b.hi            33f
        cmp             w5,  w7
        b.hi            33f
        add             w2,  w2,  #1
        add             w15, w15, w12

        subs            w9,  w9,  #1
        b.gt            32b
33:
        add             w15, w15, w2, lsr #1
        udiv            w15, w15, w2
        strb            w15, [x1, x14]
        add             x14, x14, #1
        subs            w3,  w3,  #1
        b.gt            31b

99:
        ret
endfunc

// ============================================================================
// void ff_atadenoise_filter_row8_serial_neon(const uint8_t *src, uint8_t *dst,
//                                            const uint8_t **srcf,
//                                            int w, int mid, int size,
//                                            int thra, int thrb, const float *weights)
//
// 8-bit SERIAL algorithm: 16 px/iter + 8 px tail + scalar tail.
// ============================================================================
function ff_atadenoise_filter_row8_serial_neon, export=1
        cmp             w3, #0
        b.le            99f

        sub             w9, w4, #1
        add             x16, x2, w9, sxtw #3    // &srcf[mid - 1]
        mov             w8,  w4                 // n_left = mid
        mov             w15, w5                 // save size for >255 check
        sub             w5,  w5, #1
        sub             w5,  w5, w4             // n_right = size - 1 - mid
        mov             x14, #0

        cmp             w15, #255
        b.hi            30f

        mov             w15, #0xffff
        cmp             w6, w15
        csel            w9, w6, w15, lo
        dup             v0.8h, w9               // thra
        cmp             w7, w15
        csel            w9, w7, w15, lo
        dup             v1.8h, w9               // thrb
        movi            v2.8h, #1               // ones
        movi            v3.16b, #0xff           // active mask

        cmp             w3, #16
        b.lt            10f

        // 16 pixels/iter
1:
        ldr             q24, [x0, x14]
        uxtl            v4.8h,   v24.8b         // src_lo
        uxtl2           v5.8h,   v24.16b        // src_hi
        mov             v6.16b,  v4.16b         // sum_lo
        mov             v7.16b,  v5.16b         // sum_hi
        mov             v16.16b, v2.16b         // cnt_lo = 1
        mov             v17.16b, v2.16b         // cnt_hi = 1

        // Left temporal loop: j = mid - 1 down to 0
        cmp             w8, #0
        b.le            3f
        movi            v18.16b, #0             // lsumdiff_lo
        movi            v19.16b, #0             // lsumdiff_hi
        mov             v22.16b, v3.16b         // mask_lo
        mov             v23.16b, v3.16b         // mask_hi
        mov             x10, x16
        mov             w9,  w8
2:
        ldr             x12, [x10], #-8
        ldr             q24, [x12, x14]
        uxtl            v25.8h, v24.8b
        uxtl2           v26.8h, v24.16b
        uabd            v27.8h, v25.8h, v4.8h
        uabd            v28.8h, v26.8h, v5.8h
        uqadd           v18.8h, v18.8h, v27.8h
        uqadd           v19.8h, v19.8h, v28.8h
        cmhi            v27.8h, v27.8h, v0.8h
        cmhi            v28.8h, v28.8h, v0.8h
        cmhi            v29.8h, v18.8h, v1.8h
        cmhi            v30.8h, v19.8h, v1.8h
        orr             v27.16b, v27.16b, v29.16b
        orr             v28.16b, v28.16b, v30.16b
        bic             v22.16b, v22.16b, v27.16b
        bic             v23.16b, v23.16b, v28.16b
        and             v25.16b, v25.16b, v22.16b
        and             v26.16b, v26.16b, v23.16b
        add             v6.8h,  v6.8h,  v25.8h
        add             v7.8h,  v7.8h,  v26.8h
        sub             v16.8h, v16.8h, v22.8h
        sub             v17.8h, v17.8h, v23.8h

        orr             v31.16b, v22.16b, v23.16b
        umaxp           v31.4s,  v31.4s,  v31.4s
        fmov            x15, d31
        cbz             x15, 3f

        subs            w9, w9, #1
        b.gt            2b

        // Right temporal loop: i = mid + 1 up to size - 1
3:
        cmp             w5, #0
        b.le            5f
        movi            v18.16b, #0             // rsumdiff_lo
        movi            v19.16b, #0             // rsumdiff_hi
        mov             v22.16b, v3.16b         // mask_lo
        mov             v23.16b, v3.16b         // mask_hi
        add             x10, x16, #16
        mov             w9,  w5
4:
        ldr             x12, [x10], #8
        ldr             q24, [x12, x14]
        uxtl            v25.8h, v24.8b
        uxtl2           v26.8h, v24.16b
        uabd            v27.8h, v25.8h, v4.8h
        uabd            v28.8h, v26.8h, v5.8h
        uqadd           v18.8h, v18.8h, v27.8h
        uqadd           v19.8h, v19.8h, v28.8h
        cmhi            v27.8h, v27.8h, v0.8h
        cmhi            v28.8h, v28.8h, v0.8h
        cmhi            v29.8h, v18.8h, v1.8h
        cmhi            v30.8h, v19.8h, v1.8h
        orr             v27.16b, v27.16b, v29.16b
        orr             v28.16b, v28.16b, v30.16b
        bic             v22.16b, v22.16b, v27.16b
        bic             v23.16b, v23.16b, v28.16b
        and             v25.16b, v25.16b, v22.16b
        and             v26.16b, v26.16b, v23.16b
        add             v6.8h,  v6.8h,  v25.8h
        add             v7.8h,  v7.8h,  v26.8h
        sub             v16.8h, v16.8h, v22.8h
        sub             v17.8h, v17.8h, v23.8h

        orr             v31.16b, v22.16b, v23.16b
        umaxp           v31.4s,  v31.4s,  v31.4s
        fmov            x15, d31
        cbz             x15, 5f

        subs            w9, w9, #1
        b.gt            4b

5:
        ushr            v24.8h, v16.8h, #1
        ushr            v25.8h, v17.8h, #1
        add             v6.8h,  v6.8h,  v24.8h
        add             v7.8h,  v7.8h,  v25.8h
        uxtl            v24.4s, v6.4h
        uxtl2           v25.4s, v6.8h
        uxtl            v26.4s, v7.4h
        uxtl2           v27.4s, v7.8h
        uxtl            v28.4s, v16.4h
        uxtl2           v29.4s, v16.8h
        uxtl            v30.4s, v17.4h
        uxtl2           v31.4s, v17.8h
        ucvtf           v24.4s, v24.4s
        ucvtf           v25.4s, v25.4s
        ucvtf           v26.4s, v26.4s
        ucvtf           v27.4s, v27.4s
        ucvtf           v28.4s, v28.4s
        ucvtf           v29.4s, v29.4s
        ucvtf           v30.4s, v30.4s
        ucvtf           v31.4s, v31.4s
        fdiv            v24.4s, v24.4s, v28.4s
        fdiv            v25.4s, v25.4s, v29.4s
        fdiv            v26.4s, v26.4s, v30.4s
        fdiv            v27.4s, v27.4s, v31.4s
        fcvtzu          v24.4s, v24.4s
        fcvtzu          v25.4s, v25.4s
        fcvtzu          v26.4s, v26.4s
        fcvtzu          v27.4s, v27.4s
        xtn             v24.4h,  v24.4s
        xtn2            v24.8h,  v25.4s
        xtn             v26.4h,  v26.4s
        xtn2            v26.8h,  v27.4s
        xtn             v24.8b,  v24.8h
        xtn2            v24.16b, v26.8h
        str             q24, [x1, x14]

        add             x14, x14, #16
        sub             w3, w3, #16
        cmp             w3, #16
        b.ge            1b

        // 8-pixel tail
10:
        cmp             w3, #8
        b.lt            30f

        ldr             d24, [x0, x14]
        uxtl            v4.8h,   v24.8b
        mov             v6.16b,  v4.16b
        mov             v16.16b, v2.16b

        cmp             w8, #0
        b.le            13f
        movi            v18.16b, #0
        mov             v22.16b, v3.16b
        mov             x10, x16
        mov             w9,  w8
12:
        ldr             x12, [x10], #-8
        ldr             d24, [x12, x14]
        uxtl            v25.8h, v24.8b
        uabd            v27.8h, v25.8h, v4.8h
        uqadd           v18.8h, v18.8h, v27.8h
        cmhi            v27.8h, v27.8h, v0.8h
        cmhi            v29.8h, v18.8h, v1.8h
        orr             v27.16b, v27.16b, v29.16b
        bic             v22.16b, v22.16b, v27.16b
        and             v25.16b, v25.16b, v22.16b
        add             v6.8h,  v6.8h,  v25.8h
        sub             v16.8h, v16.8h, v22.8h
        umaxp           v31.4s, v22.4s, v22.4s
        fmov            x15, d31
        cbz             x15, 13f
        subs            w9, w9, #1
        b.gt            12b

13:
        cmp             w5, #0
        b.le            15f
        movi            v18.16b, #0
        mov             v22.16b, v3.16b
        add             x10, x16, #16
        mov             w9,  w5
14:
        ldr             x12, [x10], #8
        ldr             d24, [x12, x14]
        uxtl            v25.8h, v24.8b
        uabd            v27.8h, v25.8h, v4.8h
        uqadd           v18.8h, v18.8h, v27.8h
        cmhi            v27.8h, v27.8h, v0.8h
        cmhi            v29.8h, v18.8h, v1.8h
        orr             v27.16b, v27.16b, v29.16b
        bic             v22.16b, v22.16b, v27.16b
        and             v25.16b, v25.16b, v22.16b
        add             v6.8h,  v6.8h,  v25.8h
        sub             v16.8h, v16.8h, v22.8h
        umaxp           v31.4s, v22.4s, v22.4s
        fmov            x15, d31
        cbz             x15, 15f
        subs            w9, w9, #1
        b.gt            14b

15:
        ushr            v24.8h, v16.8h, #1
        add             v6.8h,  v6.8h,  v24.8h
        uxtl            v24.4s, v6.4h
        uxtl2           v25.4s, v6.8h
        uxtl            v28.4s, v16.4h
        uxtl2           v29.4s, v16.8h
        ucvtf           v24.4s, v24.4s
        ucvtf           v25.4s, v25.4s
        ucvtf           v28.4s, v28.4s
        ucvtf           v29.4s, v29.4s
        fdiv            v24.4s, v24.4s, v28.4s
        fdiv            v25.4s, v25.4s, v29.4s
        fcvtzu          v24.4s, v24.4s
        fcvtzu          v25.4s, v25.4s
        xtn             v24.4h, v24.4s
        xtn2            v24.8h, v25.4s
        xtn             v24.8b, v24.8h
        str             d24, [x1, x14]
        add             x14, x14, #8
        sub             w3, w3, #8

        // Scalar tail (1..7 pixels)
30:
        cbz             w3, 99f
31:
        ldrb            w13, [x0, x14]
        mov             w15, w13
        mov             w2,  #1

        cmp             w8,  #0
        b.le            33f
        mov             w4,  #0
        mov             x10, x16
        mov             w9,  w8
32:
        ldr             x12, [x10], #-8
        ldrb            w12, [x12, x14]
        subs            w17, w13, w12
        cneg            w17, w17, mi
        add             w4,  w4,  w17
        cmp             w17, w6
        b.hi            33f
        cmp             w4,  w7
        b.hi            33f
        add             w2,  w2,  #1
        add             w15, w15, w12
        subs            w9,  w9,  #1
        b.gt            32b

33:
        cmp             w5,  #0
        b.le            35f
        mov             w4,  #0
        add             x10, x16, #16
        mov             w9,  w5
34:
        ldr             x12, [x10], #8
        ldrb            w12, [x12, x14]
        subs            w17, w13, w12
        cneg            w17, w17, mi
        add             w4,  w4,  w17
        cmp             w17, w6
        b.hi            35f
        cmp             w4,  w7
        b.hi            35f
        add             w2,  w2,  #1
        add             w15, w15, w12
        subs            w9,  w9,  #1
        b.gt            34b

35:
        add             w15, w15, w2, lsr #1
        udiv            w15, w15, w2
        strb            w15, [x1, x14]
        add             x14, x14, #1
        subs            w3,  w3,  #1
        b.gt            31b

99:
        ret
endfunc

// ============================================================================
// void ff_atadenoise_filter_row16_neon(const uint8_t *src, uint8_t *dst,
//                                      const uint8_t **srcf,
//                                      int w, int mid, int size,
//                                      int thra, int thrb, const float *weights)
//
// 9..16-bit HDR PARALLEL algorithm: 8 px/iter + 4 px tail + scalar tail.
// Uses full uint32x4 accumulators (handles thrb up to 327679 and 16-bit max).
// ============================================================================
function ff_atadenoise_filter_row16_neon, export=1
        cmp             w3, #0
        b.le            99f

        sub             w9, w4, #1
        add             x16, x2, w9, sxtw #3    // &srcf[mid - 1]
        sub             w8, w5, #1
        sub             w8, w8, w4              // size - 1 - mid
        cmp             w8, w4
        csel            w8, w8, w4, lt          // n_pairs = min(mid, size - 1 - mid)
        mov             x14, #0                 // byte offset (2 * x)

        cmp             w8, #0
        b.le            30f
        cmp             w5, #255
        b.hi            30f

        dup             v0.4s, w6               // (uint32_t)thra
        dup             v1.4s, w7               // (uint32_t)thrb
        movi            v2.4s, #1               // ones
        movi            v3.16b, #0xff           // active mask

        cmp             w3, #8
        b.lt            10f

        // 8 uint16 pixels/iter (16 bytes)
1:
        ldr             q24, [x0, x14]
        uxtl            v4.4s,   v24.4h         // src_lo (4 px)
        uxtl2           v5.4s,   v24.8h         // src_hi (4 px)
        mov             v6.16b,  v4.16b         // sum_lo
        mov             v7.16b,  v5.16b         // sum_hi
        mov             v16.16b, v2.16b         // cnt_lo = 1
        mov             v17.16b, v2.16b         // cnt_hi = 1
        movi            v18.16b, #0             // lsumdiff_lo
        movi            v19.16b, #0             // lsumdiff_hi
        movi            v20.16b, #0             // rsumdiff_lo
        movi            v21.16b, #0             // rsumdiff_hi
        mov             v22.16b, v3.16b         // mask_lo
        mov             v23.16b, v3.16b         // mask_hi
        mov             x10, x16
        add             x11, x16, #16
        mov             w9,  w8
2:
        // Left frame j
        ldr             x12, [x10], #-8
        ldr             q24, [x12, x14]
        uxtl            v25.4s, v24.4h
        uxtl2           v26.4s, v24.8h
        uabd            v27.4s, v25.4s, v4.4s
        uabd            v28.4s, v26.4s, v5.4s
        uqadd           v18.4s, v18.4s, v27.4s
        uqadd           v19.4s, v19.4s, v28.4s
        cmhi            v27.4s, v27.4s, v0.4s
        cmhi            v28.4s, v28.4s, v0.4s
        cmhi            v29.4s, v18.4s, v1.4s
        cmhi            v30.4s, v19.4s, v1.4s
        orr             v27.16b, v27.16b, v29.16b
        orr             v28.16b, v28.16b, v30.16b
        bic             v22.16b, v22.16b, v27.16b
        bic             v23.16b, v23.16b, v28.16b
        and             v25.16b, v25.16b, v22.16b
        and             v26.16b, v26.16b, v23.16b
        add             v6.4s,  v6.4s,  v25.4s
        add             v7.4s,  v7.4s,  v26.4s
        sub             v16.4s, v16.4s, v22.4s
        sub             v17.4s, v17.4s, v23.4s

        // Right frame i
        ldr             x12, [x11], #8
        ldr             q24, [x12, x14]
        uxtl            v25.4s, v24.4h
        uxtl2           v26.4s, v24.8h
        uabd            v27.4s, v25.4s, v4.4s
        uabd            v28.4s, v26.4s, v5.4s
        uqadd           v20.4s, v20.4s, v27.4s
        uqadd           v21.4s, v21.4s, v28.4s
        cmhi            v27.4s, v27.4s, v0.4s
        cmhi            v28.4s, v28.4s, v0.4s
        cmhi            v29.4s, v20.4s, v1.4s
        cmhi            v30.4s, v21.4s, v1.4s
        orr             v27.16b, v27.16b, v29.16b
        orr             v28.16b, v28.16b, v30.16b
        bic             v22.16b, v22.16b, v27.16b
        bic             v23.16b, v23.16b, v28.16b
        and             v25.16b, v25.16b, v22.16b
        and             v26.16b, v26.16b, v23.16b
        add             v6.4s,  v6.4s,  v25.4s
        add             v7.4s,  v7.4s,  v26.4s
        sub             v16.4s, v16.4s, v22.4s
        sub             v17.4s, v17.4s, v23.4s

        orr             v31.16b, v22.16b, v23.16b
        umaxp           v31.4s,  v31.4s,  v31.4s
        fmov            x15, d31
        cbz             x15, 3f

        subs            w9, w9, #1
        b.gt            2b
3:
        ushr            v24.4s, v16.4s, #1
        ushr            v25.4s, v17.4s, #1
        add             v6.4s,  v6.4s,  v24.4s
        add             v7.4s,  v7.4s,  v25.4s
        ucvtf           v6.4s,  v6.4s
        ucvtf           v7.4s,  v7.4s
        ucvtf           v16.4s, v16.4s
        ucvtf           v17.4s, v17.4s
        fdiv            v6.4s,  v6.4s,  v16.4s
        fdiv            v7.4s,  v7.4s,  v17.4s
        fcvtzu          v6.4s,  v6.4s
        fcvtzu          v7.4s,  v7.4s
        xtn             v6.4h,  v6.4s
        xtn2            v6.8h,  v7.4s
        str             q6, [x1, x14]

        add             x14, x14, #16
        sub             w3, w3, #8
        cmp             w3, #8
        b.ge            1b

        // 4-pixel tail (8 bytes)
10:
        cmp             w3, #4
        b.lt            30f

        ldr             d24, [x0, x14]
        uxtl            v4.4s,   v24.4h
        mov             v6.16b,  v4.16b
        mov             v16.16b, v2.16b
        movi            v18.16b, #0
        movi            v20.16b, #0
        mov             v22.16b, v3.16b
        mov             x10, x16
        add             x11, x16, #16
        mov             w9,  w8
12:
        ldr             x12, [x10], #-8
        ldr             d24, [x12, x14]
        uxtl            v25.4s, v24.4h
        uabd            v27.4s, v25.4s, v4.4s
        uqadd           v18.4s, v18.4s, v27.4s
        cmhi            v27.4s, v27.4s, v0.4s
        cmhi            v29.4s, v18.4s, v1.4s
        orr             v27.16b, v27.16b, v29.16b
        bic             v22.16b, v22.16b, v27.16b
        and             v25.16b, v25.16b, v22.16b
        add             v6.4s,  v6.4s,  v25.4s
        sub             v16.4s, v16.4s, v22.4s

        ldr             x12, [x11], #8
        ldr             d24, [x12, x14]
        uxtl            v25.4s, v24.4h
        uabd            v27.4s, v25.4s, v4.4s
        uqadd           v20.4s, v20.4s, v27.4s
        cmhi            v27.4s, v27.4s, v0.4s
        cmhi            v29.4s, v20.4s, v1.4s
        orr             v27.16b, v27.16b, v29.16b
        bic             v22.16b, v22.16b, v27.16b
        and             v25.16b, v25.16b, v22.16b
        add             v6.4s,  v6.4s,  v25.4s
        sub             v16.4s, v16.4s, v22.4s

        umaxp           v31.4s, v22.4s, v22.4s
        fmov            x15, d31
        cbz             x15, 13f

        subs            w9, w9, #1
        b.gt            12b
13:
        ushr            v24.4s, v16.4s, #1
        add             v6.4s,  v6.4s,  v24.4s
        ucvtf           v6.4s,  v6.4s
        ucvtf           v16.4s, v16.4s
        fdiv            v6.4s,  v6.4s,  v16.4s
        fcvtzu          v6.4s,  v6.4s
        xtn             v6.4h,  v6.4s
        str             d6, [x1, x14]
        add             x14, x14, #8
        sub             w3, w3, #4

        // Scalar tail (1..3 pixels)
30:
        cbz             w3, 99f
31:
        ldrh            w13, [x0, x14]
        mov             w15, w13
        mov             w2,  #1
        cmp             w8,  #0
        b.le            33f
        mov             w4,  #0
        mov             w5,  #0
        mov             x10, x16
        add             x11, x16, #16
        mov             w9,  w8
32:
        ldr             x12, [x10], #-8
        ldrh            w12, [x12, x14]
        subs            w17, w13, w12
        cneg            w17, w17, mi
        add             w4,  w4,  w17
        cmp             w17, w6
        b.hi            33f
        cmp             w4,  w7
        b.hi            33f
        add             w2,  w2,  #1
        add             w15, w15, w12

        ldr             x12, [x11], #8
        ldrh            w12, [x12, x14]
        subs            w17, w13, w12
        cneg            w17, w17, mi
        add             w5,  w5,  w17
        cmp             w17, w6
        b.hi            33f
        cmp             w5,  w7
        b.hi            33f
        add             w2,  w2,  #1
        add             w15, w15, w12

        subs            w9,  w9,  #1
        b.gt            32b
33:
        add             w15, w15, w2, lsr #1
        udiv            w15, w15, w2
        strh            w15, [x1, x14]
        add             x14, x14, #2
        subs            w3,  w3,  #1
        b.gt            31b

99:
        ret
endfunc

// ============================================================================
// void ff_atadenoise_filter_row16_serial_neon(const uint8_t *src, uint8_t *dst,
//                                             const uint8_t **srcf,
//                                             int w, int mid, int size,
//                                             int thra, int thrb, const float *weights)
//
// 9..16-bit HDR SERIAL algorithm: 8 px/iter + 4 px tail + scalar tail.
// ============================================================================
function ff_atadenoise_filter_row16_serial_neon, export=1
        cmp             w3, #0
        b.le            99f

        sub             w9, w4, #1
        add             x16, x2, w9, sxtw #3    // &srcf[mid - 1]
        mov             w8,  w4                 // n_left = mid
        mov             w15, w5                 // save size
        sub             w5,  w5, #1
        sub             w5,  w5, w4             // n_right = size - 1 - mid
        mov             x14, #0

        cmp             w15, #255
        b.hi            30f

        dup             v0.4s, w6               // (uint32_t)thra
        dup             v1.4s, w7               // (uint32_t)thrb
        movi            v2.4s, #1
        movi            v3.16b, #0xff

        cmp             w3, #8
        b.lt            10f

        // 8 uint16 pixels/iter
1:
        ldr             q24, [x0, x14]
        uxtl            v4.4s,   v24.4h
        uxtl2           v5.4s,   v24.8h
        mov             v6.16b,  v4.16b
        mov             v7.16b,  v5.16b
        mov             v16.16b, v2.16b
        mov             v17.16b, v2.16b

        // Left temporal loop
        cmp             w8, #0
        b.le            3f
        movi            v18.16b, #0
        movi            v19.16b, #0
        mov             v22.16b, v3.16b
        mov             v23.16b, v3.16b
        mov             x10, x16
        mov             w9,  w8
2:
        ldr             x12, [x10], #-8
        ldr             q24, [x12, x14]
        uxtl            v25.4s, v24.4h
        uxtl2           v26.4s, v24.8h
        uabd            v27.4s, v25.4s, v4.4s
        uabd            v28.4s, v26.4s, v5.4s
        uqadd           v18.4s, v18.4s, v27.4s
        uqadd           v19.4s, v19.4s, v28.4s
        cmhi            v27.4s, v27.4s, v0.4s
        cmhi            v28.4s, v28.4s, v0.4s
        cmhi            v29.4s, v18.4s, v1.4s
        cmhi            v30.4s, v19.4s, v1.4s
        orr             v27.16b, v27.16b, v29.16b
        orr             v28.16b, v28.16b, v30.16b
        bic             v22.16b, v22.16b, v27.16b
        bic             v23.16b, v23.16b, v28.16b
        and             v25.16b, v25.16b, v22.16b
        and             v26.16b, v26.16b, v23.16b
        add             v6.4s,  v6.4s,  v25.4s
        add             v7.4s,  v7.4s,  v26.4s
        sub             v16.4s, v16.4s, v22.4s
        sub             v17.4s, v17.4s, v23.4s

        orr             v31.16b, v22.16b, v23.16b
        umaxp           v31.4s,  v31.4s,  v31.4s
        fmov            x15, d31
        cbz             x15, 3f

        subs            w9, w9, #1
        b.gt            2b

        // Right temporal loop
3:
        cmp             w5, #0
        b.le            5f
        movi            v18.16b, #0
        movi            v19.16b, #0
        mov             v22.16b, v3.16b
        mov             v23.16b, v3.16b
        add             x10, x16, #16
        mov             w9,  w5
4:
        ldr             x12, [x10], #8
        ldr             q24, [x12, x14]
        uxtl            v25.4s, v24.4h
        uxtl2           v26.4s, v24.8h
        uabd            v27.4s, v25.4s, v4.4s
        uabd            v28.4s, v26.4s, v5.4s
        uqadd           v18.4s, v18.4s, v27.4s
        uqadd           v19.4s, v19.4s, v28.4s
        cmhi            v27.4s, v27.4s, v0.4s
        cmhi            v28.4s, v28.4s, v0.4s
        cmhi            v29.4s, v18.4s, v1.4s
        cmhi            v30.4s, v19.4s, v1.4s
        orr             v27.16b, v27.16b, v29.16b
        orr             v28.16b, v28.16b, v30.16b
        bic             v22.16b, v22.16b, v27.16b
        bic             v23.16b, v23.16b, v28.16b
        and             v25.16b, v25.16b, v22.16b
        and             v26.16b, v26.16b, v23.16b
        add             v6.4s,  v6.4s,  v25.4s
        add             v7.4s,  v7.4s,  v26.4s
        sub             v16.4s, v16.4s, v22.4s
        sub             v17.4s, v17.4s, v23.4s

        orr             v31.16b, v22.16b, v23.16b
        umaxp           v31.4s,  v31.4s,  v31.4s
        fmov            x15, d31
        cbz             x15, 5f

        subs            w9, w9, #1
        b.gt            4b

5:
        ushr            v24.4s, v16.4s, #1
        ushr            v25.4s, v17.4s, #1
        add             v6.4s,  v6.4s,  v24.4s
        add             v7.4s,  v7.4s,  v25.4s
        ucvtf           v6.4s,  v6.4s
        ucvtf           v7.4s,  v7.4s
        ucvtf           v16.4s, v16.4s
        ucvtf           v17.4s, v17.4s
        fdiv            v6.4s,  v6.4s,  v16.4s
        fdiv            v7.4s,  v7.4s,  v17.4s
        fcvtzu          v6.4s,  v6.4s
        fcvtzu          v7.4s,  v7.4s
        xtn             v6.4h,  v6.4s
        xtn2            v6.8h,  v7.4s
        str             q6, [x1, x14]

        add             x14, x14, #16
        sub             w3, w3, #8
        cmp             w3, #8
        b.ge            1b

        // 4-pixel tail
10:
        cmp             w3, #4
        b.lt            30f

        ldr             d24, [x0, x14]
        uxtl            v4.4s,   v24.4h
        mov             v6.16b,  v4.16b
        mov             v16.16b, v2.16b

        cmp             w8, #0
        b.le            13f
        movi            v18.16b, #0
        mov             v22.16b, v3.16b
        mov             x10, x16
        mov             w9,  w8
12:
        ldr             x12, [x10], #-8
        ldr             d24, [x12, x14]
        uxtl            v25.4s, v24.4h
        uabd            v27.4s, v25.4s, v4.4s
        uqadd           v18.4s, v18.4s, v27.4s
        cmhi            v27.4s, v27.4s, v0.4s
        cmhi            v29.4s, v18.4s, v1.4s
        orr             v27.16b, v27.16b, v29.16b
        bic             v22.16b, v22.16b, v27.16b
        and             v25.16b, v25.16b, v22.16b
        add             v6.4s,  v6.4s,  v25.4s
        sub             v16.4s, v16.4s, v22.4s
        umaxp           v31.4s, v22.4s, v22.4s
        fmov            x15, d31
        cbz             x15, 13f
        subs            w9, w9, #1
        b.gt            12b

13:
        cmp             w5, #0
        b.le            15f
        movi            v18.16b, #0
        mov             v22.16b, v3.16b
        add             x10, x16, #16
        mov             w9,  w5
14:
        ldr             x12, [x10], #8
        ldr             d24, [x12, x14]
        uxtl            v25.4s, v24.4h
        uabd            v27.4s, v25.4s, v4.4s
        uqadd           v18.4s, v18.4s, v27.4s
        cmhi            v27.4s, v27.4s, v0.4s
        cmhi            v29.4s, v18.4s, v1.4s
        orr             v27.16b, v27.16b, v29.16b
        bic             v22.16b, v22.16b, v27.16b
        and             v25.16b, v25.16b, v22.16b
        add             v6.4s,  v6.4s,  v25.4s
        sub             v16.4s, v16.4s, v22.4s
        umaxp           v31.4s, v22.4s, v22.4s
        fmov            x15, d31
        cbz             x15, 15f
        subs            w9, w9, #1
        b.gt            14b

15:
        ushr            v24.4s, v16.4s, #1
        add             v6.4s,  v6.4s,  v24.4s
        ucvtf           v6.4s,  v6.4s
        ucvtf           v16.4s, v16.4s
        fdiv            v6.4s,  v6.4s,  v16.4s
        fcvtzu          v6.4s,  v6.4s
        xtn             v6.4h,  v6.4s
        str             d6, [x1, x14]
        add             x14, x14, #8
        sub             w3, w3, #4

        // Scalar tail (1..3 pixels)
30:
        cbz             w3, 99f
31:
        ldrh            w13, [x0, x14]
        mov             w15, w13
        mov             w2,  #1

        cmp             w8,  #0
        b.le            33f
        mov             w4,  #0
        mov             x10, x16
        mov             w9,  w8
32:
        ldr             x12, [x10], #-8
        ldrh            w12, [x12, x14]
        subs            w17, w13, w12
        cneg            w17, w17, mi
        add             w4,  w4,  w17
        cmp             w17, w6
        b.hi            33f
        cmp             w4,  w7
        b.hi            33f
        add             w2,  w2,  #1
        add             w15, w15, w12
        subs            w9,  w9,  #1
        b.gt            32b

33:
        cmp             w5,  #0
        b.le            35f
        mov             w4,  #0
        add             x10, x16, #16
        mov             w9,  w5
34:
        ldr             x12, [x10], #8
        ldrh            w12, [x12, x14]
        subs            w17, w13, w12
        cneg            w17, w17, mi
        add             w4,  w4,  w17
        cmp             w17, w6
        b.hi            35f
        cmp             w4,  w7
        b.hi            35f
        add             w2,  w2,  #1
        add             w15, w15, w12
        subs            w9,  w9,  #1
        b.gt            34b

35:
        add             w15, w15, w2, lsr #1
        udiv            w15, w15, w2
        strh            w15, [x1, x14]
        add             x14, x14, #2
        subs            w3,  w3,  #1
        b.gt            31b

99:
        ret
endfunc
