/*
 * AArch64 NEON optimizations for blend filter (31 bit-exact 8-bit & 16-bit kernels)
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

// Common signature (all 8 active args in x0..x7, zero stack args, zero callee-saved spills):
// void ff_blend_<mode>_neon(const uint8_t *top, ptrdiff_t top_linesize,
//                           const uint8_t *bottom, ptrdiff_t bottom_linesize,
//                           uint8_t *dst, ptrdiff_t dst_linesize,
//                           ptrdiff_t width, ptrdiff_t height,
//                           FilterParams *param, SliceParams *sliceparam)
// x0=top, x1=top_ls, x2=bottom, x3=bot_ls, x4=dst, x5=dst_ls, x6=width, x7=height

.macro BLEND_LOOP_BODY name, is16, init_macro, op_macro
function ff_blend_\name\()_neon, export=1
        cmp             x6, #0
        ble             99f
        cmp             x7, #0
        ble             99f
.if \is16
        lsl             x6, x6, #1                      // width_bytes = width * 2
.endif
        \init_macro
1:
        mov             x8, x0                          // t = top
        mov             x9, x2                          // b = bottom
        mov             x10, x4                         // d = dst
        subs            x11, x6, #32
        blt             3f
2:
        ldp             q0, q1, [x8], #32
        ldp             q2, q3, [x9], #32
        \op_macro       v0, v2, v4, v5
        \op_macro       v1, v3, v16, v17
        stp             q0, q1, [x10], #32
        subs            x11, x11, #32
        bge             2b
3:
        adds            x11, x11, #16
        blt             4f
        ldr             q0, [x8], #16
        ldr             q2, [x9], #16
        \op_macro       v0, v2, v4, v5
        str             q0, [x10], #16
        sub             x11, x11, #16
4:
        adds            x11, x11, #16
        ble             9f
        tbz             x11, #3, 5f
        ldr             d0, [x8], #8
        ldr             d2, [x9], #8
        \op_macro       v0, v2, v4, v5
        str             d0, [x10], #8
5:
        tbz             x11, #2, 6f
        ldr             s0, [x8], #4
        ldr             s2, [x9], #4
        \op_macro       v0, v2, v4, v5
        str             s0, [x10], #4
6:
        tbz             x11, #1, 7f
        ldr             h0, [x8], #2
        ldr             h2, [x9], #2
        \op_macro       v0, v2, v4, v5
        str             h0, [x10], #2
7:
.if !\is16
        tbz             x11, #0, 9f
        ldr             b0, [x8]
        ldr             b2, [x9]
        \op_macro       v0, v2, v4, v5
        str             b0, [x10]
.endif
9:
        add             x0, x0, x1
        add             x2, x2, x3
        add             x4, x4, x5
        subs            x7, x7, #1
        bgt             1b
99:
        ret
endfunc
.endm

// ---- Init helpers ----
.macro INIT_NONE
.endm
.macro INIT_B128
        movi            v7.16b, #128
.endm
.macro INIT_B255
        movi            v7.16b, #255
.endm
.macro INIT_W32768
        movi            v7.8h, #128, lsl #8
.endm
.macro INIT_H1
        movi            v7.8h, #1
.endm

// ---- 8-bit element-wise ops (result in \a, \b may be clobbered, \t0/\t1 scratch) ----
.macro OP_ADDITION_8 a, b, t0, t1
        uqadd           \a\().16b, \a\().16b, \b\().16b
.endm
.macro OP_SUBTRACT_8 a, b, t0, t1
        uqsub           \a\().16b, \a\().16b, \b\().16b
.endm
.macro OP_AND_8 a, b, t0, t1
        and             \a\().16b, \a\().16b, \b\().16b
.endm
.macro OP_OR_8 a, b, t0, t1
        orr             \a\().16b, \a\().16b, \b\().16b
.endm
.macro OP_XOR_8 a, b, t0, t1
        eor             \a\().16b, \a\().16b, \b\().16b
.endm
.macro OP_DARKEN_8 a, b, t0, t1
        umin            \a\().16b, \a\().16b, \b\().16b
.endm
.macro OP_LIGHTEN_8 a, b, t0, t1
        umax            \a\().16b, \a\().16b, \b\().16b
.endm
.macro OP_AVERAGE_8 a, b, t0, t1
        uhadd           \a\().16b, \a\().16b, \b\().16b
.endm
.macro OP_DIFFERENCE_8 a, b, t0, t1
        uabd            \a\().16b, \a\().16b, \b\().16b
.endm
.macro OP_GRAINMERGE_8 a, b, t0, t1
        eor             \a\().16b, \a\().16b, v7.16b
        eor             \b\().16b, \b\().16b, v7.16b
        sqadd           \a\().16b, \a\().16b, \b\().16b
        eor             \a\().16b, \a\().16b, v7.16b
.endm
.macro OP_GRAINEXTRACT_8 a, b, t0, t1
        eor             \a\().16b, \a\().16b, v7.16b
        eor             \b\().16b, \b\().16b, v7.16b
        sqsub           \a\().16b, \a\().16b, \b\().16b
        eor             \a\().16b, \a\().16b, v7.16b
.endm
.macro OP_HARDMIX_8 a, b, t0, t1
        uqadd           \a\().16b, \a\().16b, \b\().16b
        cmeq            \a\().16b, \a\().16b, v7.16b
.endm
.macro OP_PHOENIX_8 a, b, t0, t1
        uabd            \a\().16b, \a\().16b, \b\().16b
        mvn             \a\().16b, \a\().16b
.endm
.macro OP_EXTREMITY_8 a, b, t0, t1
        mvn             \a\().16b, \a\().16b
        uabd            \a\().16b, \a\().16b, \b\().16b
.endm
.macro OP_NEGATION_8 a, b, t0, t1
        mvn             \a\().16b, \a\().16b
        uabd            \a\().16b, \a\().16b, \b\().16b
        mvn             \a\().16b, \a\().16b
.endm
// Exact floor(a*b/255) == (((a*b + 1) + ((a*b + 1) >> 8)) >> 8), zero overflow in u16
.macro OP_MULTIPLY_8 a, b, t0, t1
        umull           \t0\().8h,  \a\().8b,  \b\().8b
        umull2          \t1\().8h,  \a\().16b, \b\().16b
        add             \t0\().8h,  \t0\().8h, v7.8h
        add             \t1\().8h,  \t1\().8h, v7.8h
        usra            \t0\().8h,  \t0\().8h, #8
        usra            \t1\().8h,  \t1\().8h, #8
        shrn            \a\().8b,   \t0\().8h, #8
        shrn2           \a\().16b,  \t1\().8h, #8
.endm
.macro OP_SCREEN_8 a, b, t0, t1
        mvn             \a\().16b,  \a\().16b
        mvn             \b\().16b,  \b\().16b
        umull           \t0\().8h,  \a\().8b,  \b\().8b
        umull2          \t1\().8h,  \a\().16b, \b\().16b
        add             \t0\().8h,  \t0\().8h, v7.8h
        add             \t1\().8h,  \t1\().8h, v7.8h
        usra            \t0\().8h,  \t0\().8h, #8
        usra            \t1\().8h,  \t1\().8h, #8
        shrn            \a\().8b,   \t0\().8h, #8
        shrn2           \a\().16b,  \t1\().8h, #8
        mvn             \a\().16b,  \a\().16b
.endm

// ---- 16-bit element-wise ops ----
.macro OP_ADDITION_16 a, b, t0, t1
        uqadd           \a\().8h, \a\().8h, \b\().8h
.endm
.macro OP_SUBTRACT_16 a, b, t0, t1
        uqsub           \a\().8h, \a\().8h, \b\().8h
.endm
.macro OP_DARKEN_16 a, b, t0, t1
        umin            \a\().8h, \a\().8h, \b\().8h
.endm
.macro OP_LIGHTEN_16 a, b, t0, t1
        umax            \a\().8h, \a\().8h, \b\().8h
.endm
.macro OP_AVERAGE_16 a, b, t0, t1
        uhadd           \a\().8h, \a\().8h, \b\().8h
.endm
.macro OP_DIFFERENCE_16 a, b, t0, t1
        uabd            \a\().8h, \a\().8h, \b\().8h
.endm
.macro OP_GRAINMERGE_16 a, b, t0, t1
        eor             \a\().16b, \a\().16b, v7.16b
        eor             \b\().16b, \b\().16b, v7.16b
        sqadd           \a\().8h,  \a\().8h,  \b\().8h
        eor             \a\().16b, \a\().16b, v7.16b
.endm
.macro OP_GRAINEXTRACT_16 a, b, t0, t1
        eor             \a\().16b, \a\().16b, v7.16b
        eor             \b\().16b, \b\().16b, v7.16b
        sqsub           \a\().8h,  \a\().8h,  \b\().8h
        eor             \a\().16b, \a\().16b, v7.16b
.endm
.macro OP_PHOENIX_16 a, b, t0, t1
        uabd            \a\().8h,  \a\().8h,  \b\().8h
        mvn             \a\().16b, \a\().16b
.endm
.macro OP_EXTREMITY_16 a, b, t0, t1
        mvn             \a\().16b, \a\().16b
        uabd            \a\().8h,  \a\().8h,  \b\().8h
.endm
.macro OP_NEGATION_16 a, b, t0, t1
        mvn             \a\().16b, \a\().16b
        uabd            \a\().8h,  \a\().8h,  \b\().8h
        mvn             \a\().16b, \a\().16b
.endm

// ---- Instantiate all 17 8-bit kernels ----
BLEND_LOOP_BODY addition,     0, INIT_NONE,   OP_ADDITION_8
BLEND_LOOP_BODY subtract,     0, INIT_NONE,   OP_SUBTRACT_8
BLEND_LOOP_BODY and,          0, INIT_NONE,   OP_AND_8
BLEND_LOOP_BODY or,           0, INIT_NONE,   OP_OR_8
BLEND_LOOP_BODY xor,          0, INIT_NONE,   OP_XOR_8
BLEND_LOOP_BODY darken,       0, INIT_NONE,   OP_DARKEN_8
BLEND_LOOP_BODY lighten,      0, INIT_NONE,   OP_LIGHTEN_8
BLEND_LOOP_BODY average,      0, INIT_NONE,   OP_AVERAGE_8
BLEND_LOOP_BODY difference,   0, INIT_NONE,   OP_DIFFERENCE_8
BLEND_LOOP_BODY grainmerge,   0, INIT_B128,   OP_GRAINMERGE_8
BLEND_LOOP_BODY grainextract, 0, INIT_B128,   OP_GRAINEXTRACT_8
BLEND_LOOP_BODY hardmix,      0, INIT_B255,   OP_HARDMIX_8
BLEND_LOOP_BODY phoenix,      0, INIT_NONE,   OP_PHOENIX_8
BLEND_LOOP_BODY extremity,    0, INIT_NONE,   OP_EXTREMITY_8
BLEND_LOOP_BODY negation,     0, INIT_NONE,   OP_NEGATION_8
BLEND_LOOP_BODY multiply,     0, INIT_H1,     OP_MULTIPLY_8
BLEND_LOOP_BODY screen,       0, INIT_H1,     OP_SCREEN_8

// ---- Instantiate all 14 16-bit kernels ----
BLEND_LOOP_BODY addition_16,     1, INIT_NONE,   OP_ADDITION_16
BLEND_LOOP_BODY subtract_16,     1, INIT_NONE,   OP_SUBTRACT_16
BLEND_LOOP_BODY and_16,          1, INIT_NONE,   OP_AND_8
BLEND_LOOP_BODY or_16,           1, INIT_NONE,   OP_OR_8
BLEND_LOOP_BODY xor_16,          1, INIT_NONE,   OP_XOR_8
BLEND_LOOP_BODY darken_16,       1, INIT_NONE,   OP_DARKEN_16
BLEND_LOOP_BODY lighten_16,      1, INIT_NONE,   OP_LIGHTEN_16
BLEND_LOOP_BODY average_16,      1, INIT_NONE,   OP_AVERAGE_16
BLEND_LOOP_BODY difference_16,   1, INIT_NONE,   OP_DIFFERENCE_16
BLEND_LOOP_BODY grainmerge_16,   1, INIT_W32768, OP_GRAINMERGE_16
BLEND_LOOP_BODY grainextract_16, 1, INIT_W32768, OP_GRAINEXTRACT_16
BLEND_LOOP_BODY phoenix_16,      1, INIT_NONE,   OP_PHOENIX_16
BLEND_LOOP_BODY extremity_16,    1, INIT_NONE,   OP_EXTREMITY_16
BLEND_LOOP_BODY negation_16,     1, INIT_NONE,   OP_NEGATION_16
