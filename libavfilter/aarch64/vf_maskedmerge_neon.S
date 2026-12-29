/*
 * AArch64 NEON optimizations for maskedmerge filter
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

// void ff_maskedmerge8_line_neon(const uint8_t *bsrc, const uint8_t *osrc,
//                                const uint8_t *msrc, uint8_t *dst, int w)
// Exact formula: dst[x] = (bsrc[x] * (255 - msrc[x]) + osrc[x] * msrc[x] + 127) / 255
// Using bit-exact division-free identity for 0 <= num0 <= 65025:
//   v = num0 + 128; dst = (v + (v >> 8)) >> 8  (verified exact for all 256^3 inputs)
// x0=bsrc, x1=osrc, x2=msrc, x3=dst, w4=w
function ff_maskedmerge8_line_neon, export=1
        cmp             w4, #0
        b.le            99f

        movi            v30.8h, #128

        subs            w4, w4, #32
        b.lt            2f
        .p2align 4
1:
        ldp             q0, q1, [x0], #32       // bsrc[0..31]
        ldp             q2, q3, [x1], #32       // osrc[0..31]
        ldp             q4, q5, [x2], #32       // msrc[0..31]
        mvn             v6.16b, v4.16b          // 255 - m0
        mvn             v7.16b, v5.16b          // 255 - m1

        umull           v16.8h, v0.8b,  v6.8b   // b0_lo * (255 - m0_lo)
        umull2          v17.8h, v0.16b, v6.16b  // b0_hi * (255 - m0_hi)
        umull           v18.8h, v1.8b,  v7.8b   // b1_lo * (255 - m1_lo)
        umull2          v19.8h, v1.16b, v7.16b  // b1_hi * (255 - m1_hi)

        umlal           v16.8h, v2.8b,  v4.8b   // + o0_lo * m0_lo
        umlal2          v17.8h, v2.16b, v4.16b  // + o0_hi * m0_hi
        umlal           v18.8h, v3.8b,  v5.8b   // + o1_lo * m1_lo
        umlal2          v19.8h, v3.16b, v5.16b  // + o1_hi * m1_hi

        add             v16.8h, v16.8h, v30.8h  // + 128
        add             v17.8h, v17.8h, v30.8h
        add             v18.8h, v18.8h, v30.8h
        add             v19.8h, v19.8h, v30.8h

        usra            v16.8h, v16.8h, #8      // v + (v >> 8)
        usra            v17.8h, v17.8h, #8
        usra            v18.8h, v18.8h, #8
        usra            v19.8h, v19.8h, #8

        shrn            v20.8b,  v16.8h, #8     // >> 8
        shrn2           v20.16b, v17.8h, #8
        shrn            v21.8b,  v18.8h, #8
        shrn2           v21.16b, v19.8h, #8

        stp             q20, q21, [x3], #32
        subs            w4, w4, #32
        b.ge            1b
2:
        adds            w4, w4, #32
        cbz             w4, 99f

        cmp             w4, #16
        b.lt            3f
        ldr             q0, [x0], #16
        ldr             q2, [x1], #16
        ldr             q4, [x2], #16
        mvn             v6.16b, v4.16b
        umull           v16.8h, v0.8b,  v6.8b
        umull2          v17.8h, v0.16b, v6.16b
        umlal           v16.8h, v2.8b,  v4.8b
        umlal2          v17.8h, v2.16b, v4.16b
        add             v16.8h, v16.8h, v30.8h
        add             v17.8h, v17.8h, v30.8h
        usra            v16.8h, v16.8h, #8
        usra            v17.8h, v17.8h, #8
        shrn            v20.8b,  v16.8h, #8
        shrn2           v20.16b, v17.8h, #8
        str             q20, [x3], #16
        sub             w4, w4, #16
3:
        cmp             w4, #8
        b.lt            4f
        ldr             d0, [x0], #8
        ldr             d2, [x1], #8
        ldr             d4, [x2], #8
        mvn             v6.8b, v4.8b
        umull           v16.8h, v0.8b, v6.8b
        umlal           v16.8h, v2.8b, v4.8b
        add             v16.8h, v16.8h, v30.8h
        usra            v16.8h, v16.8h, #8
        shrn            v20.8b, v16.8h, #8
        str             d20, [x3], #8
        sub             w4, w4, #8
4:
        cbz             w4, 99f
        mov             w8, #255
5:
        ldrb            w5, [x0], #1
        ldrb            w6, [x1], #1
        ldrb            w7, [x2], #1
        sub             w9, w8, w7
        mul             w5, w5, w9
        madd            w5, w6, w7, w5
        add             w5, w5, #128
        add             w5, w5, w5, lsr #8
        lsr             w5, w5, #8
        strb            w5, [x3], #1
        subs            w4, w4, #1
        b.gt            5b
99:
        ret
endfunc

// void ff_maskedmerge16_d{9,10,12,14,16}_line_neon(const uint8_t *bsrc,
//                                                  const uint8_t *osrc,
//                                                  const uint8_t *msrc,
//                                                  uint8_t *dst, int w)
// Exact formula for depth D (mmax = (1 << D) - 1, hhalf = mmax / 2):
//   dst[x] = (bsrc[x] * (mmax - msrc[x]) + osrc[x] * msrc[x] + hhalf) / mmax
// Bit-exact division-free identity for 0 <= num0 <= mmax^2 (no uint32 overflow even at D=16):
//   v = num0 + (1 << (D - 1)); dst = (v + (v >> D)) >> D
// x0=bsrc, x1=osrc, x2=msrc, x3=dst, w4=w (uint16_t count)
.macro MASKEDMERGE16_LINE depth, mmax, half1
function ff_maskedmerge16_d\depth\()_line_neon, export=1
        cmp             w4, #0
        b.le            99f

        mov             w8, #\mmax
        mov             w9, #\half1
        dup             v30.8h, w8
        dup             v31.4s, w9

        subs            w4, w4, #16
        b.lt            2f
        .p2align 4
1:
        ldp             q0, q1, [x0], #32       // bsrc[0..15]
        ldp             q2, q3, [x1], #32       // osrc[0..15]
        ldp             q4, q5, [x2], #32       // msrc[0..15]
        sub             v6.8h, v30.8h, v4.8h    // max - m0
        sub             v7.8h, v30.8h, v5.8h    // max - m1

        umull           v16.4s, v0.4h, v6.4h    // b0_lo * (max - m0_lo)
        umull2          v17.4s, v0.8h, v6.8h    // b0_hi * (max - m0_hi)
        umull           v18.4s, v1.4h, v7.4h    // b1_lo * (max - m1_lo)
        umull2          v19.4s, v1.8h, v7.8h    // b1_hi * (max - m1_hi)

        umlal           v16.4s, v2.4h, v4.4h    // + o0_lo * m0_lo
        umlal2          v17.4s, v2.8h, v4.8h    // + o0_hi * m0_hi
        umlal           v18.4s, v3.4h, v5.4h    // + o1_lo * m1_lo
        umlal2          v19.4s, v3.8h, v5.8h    // + o1_hi * m1_hi

        add             v16.4s, v16.4s, v31.4s  // + half1
        add             v17.4s, v17.4s, v31.4s
        add             v18.4s, v18.4s, v31.4s
        add             v19.4s, v19.4s, v31.4s

        usra            v16.4s, v16.4s, #\depth // v + (v >> D)
        usra            v17.4s, v17.4s, #\depth
        usra            v18.4s, v18.4s, #\depth
        usra            v19.4s, v19.4s, #\depth

        shrn            v20.4h, v16.4s, #\depth // >> D
        shrn2           v20.8h, v17.4s, #\depth
        shrn            v21.4h, v18.4s, #\depth
        shrn2           v21.8h, v19.4s, #\depth

        stp             q20, q21, [x3], #32
        subs            w4, w4, #16
        b.ge            1b
2:
        adds            w4, w4, #16
        cbz             w4, 99f

        cmp             w4, #8
        b.lt            3f
        ldr             q0, [x0], #16
        ldr             q2, [x1], #16
        ldr             q4, [x2], #16
        sub             v6.8h, v30.8h, v4.8h
        umull           v16.4s, v0.4h, v6.4h
        umull2          v17.4s, v0.8h, v6.8h
        umlal           v16.4s, v2.4h, v4.4h
        umlal2          v17.4s, v2.8h, v4.8h
        add             v16.4s, v16.4s, v31.4s
        add             v17.4s, v17.4s, v31.4s
        usra            v16.4s, v16.4s, #\depth
        usra            v17.4s, v17.4s, #\depth
        shrn            v20.4h, v16.4s, #\depth
        shrn2           v20.8h, v17.4s, #\depth
        str             q20, [x3], #16
        sub             w4, w4, #8
3:
        cmp             w4, #4
        b.lt            4f
        ldr             d0, [x0], #8
        ldr             d2, [x1], #8
        ldr             d4, [x2], #8
        sub             v6.4h, v30.4h, v4.4h
        umull           v16.4s, v0.4h, v6.4h
        umlal           v16.4s, v2.4h, v4.4h
        add             v16.4s, v16.4s, v31.4s
        usra            v16.4s, v16.4s, #\depth
        shrn            v20.4h, v16.4s, #\depth
        str             d20, [x3], #8
        sub             w4, w4, #4
4:
        cbz             w4, 99f
5:
        ldrh            w5, [x0], #2
        ldrh            w6, [x1], #2
        ldrh            w7, [x2], #2
        sub             w10, w8, w7
        mul             w5, w5, w10
        madd            w5, w6, w7, w5
        add             w5, w5, w9
        add             w5, w5, w5, lsr #\depth
        lsr             w5, w5, #\depth
        strh            w5, [x3], #2
        subs            w4, w4, #1
        b.gt            5b
99:
        ret
endfunc
.endm

MASKEDMERGE16_LINE  9,   511,   256
MASKEDMERGE16_LINE 10,  1023,   512
MASKEDMERGE16_LINE 12,  4095,  2048
MASKEDMERGE16_LINE 14, 16383,  8192
MASKEDMERGE16_LINE 16, 65535, 32768
