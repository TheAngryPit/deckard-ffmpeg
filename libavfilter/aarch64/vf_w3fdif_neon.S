/*
 * AArch64 NEON optimizations for w3fdif filter (8-bit and 9..16-bit)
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
// Helper macros for 8-bit taps (v0.h[idx] holds int16_t coefficients)
// ============================================================================

// Low-pass 32 px tap: loads 32B from [ptr], widens u8->s16, smull/smlal into v16..v23
.macro LOW8_TAP32 op, ptr, idx
        ldp             q1, q2, [\ptr], #32
        uxtl            v3.8h,  v1.8b
        uxtl2           v4.8h,  v1.16b
        uxtl            v5.8h,  v2.8b
        uxtl2           v6.8h,  v2.16b
        \op             v16.4s, v3.4h, v0.h[\idx]
        \op\()2         v17.4s, v3.8h, v0.h[\idx]
        \op             v18.4s, v4.4h, v0.h[\idx]
        \op\()2         v19.4s, v4.8h, v0.h[\idx]
        \op             v20.4s, v5.4h, v0.h[\idx]
        \op\()2         v21.4s, v5.8h, v0.h[\idx]
        \op             v22.4s, v6.4h, v0.h[\idx]
        \op\()2         v23.4s, v6.8h, v0.h[\idx]
.endm

// Low-pass 16 px tap: loads 16B from [ptr], accumulates into v16..v19
.macro LOW8_TAP16 op, ptr, idx
        ldr             q1, [\ptr], #16
        uxtl            v3.8h,  v1.8b
        uxtl2           v4.8h,  v1.16b
        \op             v16.4s, v3.4h, v0.h[\idx]
        \op\()2         v17.4s, v3.8h, v0.h[\idx]
        \op             v18.4s, v4.4h, v0.h[\idx]
        \op\()2         v19.4s, v4.8h, v0.h[\idx]
.endm

// Low-pass 8 px tap: loads 8B from [ptr], accumulates into v16..v17
.macro LOW8_TAP8 op, ptr, idx
        ldr             d1, [\ptr], #8
        uxtl            v3.8h,  v1.8b
        \op             v16.4s, v3.4h, v0.h[\idx]
        \op\()2         v17.4s, v3.8h, v0.h[\idx]
.endm

// Low-pass 4 px tap: loads 4B from [ptr], accumulates into v16
.macro LOW8_TAP4 op, ptr, idx
        ldr             s1, [\ptr], #4
        uxtl            v3.8h,  v1.8b
        \op             v16.4s, v3.4h, v0.h[\idx]
.endm

// High-pass 32 px tap: uaddl(cur + adj) -> 0..510 (fits s16), smull/smlal into v16..v23
// Clobbers v1..v7, v24 (leaves v25..v31 intact for work_line preload)
.macro HIGH8_TAP32 op, cur, adj, idx
        ldp             q1, q2, [\cur], #32
        ldp             q3, q4, [\adj], #32
        uaddl           v5.8h,  v1.8b,  v3.8b
        uaddl2          v6.8h,  v1.16b, v3.16b
        uaddl           v7.8h,  v2.8b,  v4.8b
        uaddl2          v24.8h, v2.16b, v4.16b
        \op             v16.4s, v5.4h,  v0.h[\idx]
        \op\()2         v17.4s, v5.8h,  v0.h[\idx]
        \op             v18.4s, v6.4h,  v0.h[\idx]
        \op\()2         v19.4s, v6.8h,  v0.h[\idx]
        \op             v20.4s, v7.4h,  v0.h[\idx]
        \op\()2         v21.4s, v7.8h,  v0.h[\idx]
        \op             v22.4s, v24.4h, v0.h[\idx]
        \op\()2         v23.4s, v24.8h, v0.h[\idx]
.endm

.macro HIGH8_TAP16 op, cur, adj, idx
        ldr             q1, [\cur], #16
        ldr             q3, [\adj], #16
        uaddl           v5.8h,  v1.8b,  v3.8b
        uaddl2          v6.8h,  v1.16b, v3.16b
        \op             v16.4s, v5.4h,  v0.h[\idx]
        \op\()2         v17.4s, v5.8h,  v0.h[\idx]
        \op             v18.4s, v6.4h,  v0.h[\idx]
        \op\()2         v19.4s, v6.8h,  v0.h[\idx]
.endm

.macro HIGH8_TAP8 op, cur, adj, idx
        ldr             d1, [\cur], #8
        ldr             d3, [\adj], #8
        uaddl           v5.8h,  v1.8b,  v3.8b
        \op             v16.4s, v5.4h,  v0.h[\idx]
        \op\()2         v17.4s, v5.8h,  v0.h[\idx]
.endm

.macro HIGH8_TAP4 op, cur, adj, idx
        ldr             s1, [\cur], #4
        ldr             s3, [\adj], #4
        uaddl           v5.8h,  v1.8b,  v3.8b
        \op             v16.4s, v5.4h,  v0.h[\idx]
.endm

// ============================================================================
// Helper macros for 16-bit taps (v0.s[0..3] holds sign-extended int32_t coefs)
// Uses uxtl / uaddl to 32-bit so full 0..65535 unsigned uint16_t is bit-exact.
// ============================================================================

.macro LOW16_TAP16 op, ptr, coperand
        ldp             q1, q2, [\ptr], #32
        uxtl            v3.4s, v1.4h
        uxtl2           v4.4s, v1.8h
        uxtl            v5.4s, v2.4h
        uxtl2           v6.4s, v2.8h
        \op             v16.4s, v3.4s, \coperand
        \op             v17.4s, v4.4s, \coperand
        \op             v18.4s, v5.4s, \coperand
        \op             v19.4s, v6.4s, \coperand
.endm

.macro LOW16_TAP8 op, ptr, coperand
        ldr             q1, [\ptr], #16
        uxtl            v3.4s, v1.4h
        uxtl2           v4.4s, v1.8h
        \op             v16.4s, v3.4s, \coperand
        \op             v17.4s, v4.4s, \coperand
.endm

.macro LOW16_TAP4 op, ptr, coperand
        ldr             d1, [\ptr], #8
        uxtl            v3.4s, v1.4h
        \op             v16.4s, v3.4s, \coperand
.endm

// Clobbers v1..v7, v24 (leaves v25..v29 intact for work_line preload & coef[4])
.macro HIGH16_TAP16 op, cur, adj, coperand
        ldp             q1, q2, [\cur], #32
        ldp             q3, q4, [\adj], #32
        uaddl           v5.4s,  v1.4h, v3.4h
        uaddl2          v6.4s,  v1.8h, v3.8h
        uaddl           v7.4s,  v2.4h, v4.4h
        uaddl2          v24.4s, v2.8h, v4.8h
        \op             v16.4s, v5.4s,  \coperand
        \op             v17.4s, v6.4s,  \coperand
        \op             v18.4s, v7.4s,  \coperand
        \op             v19.4s, v24.4s, \coperand
.endm

.macro HIGH16_TAP8 op, cur, adj, coperand
        ldr             q1, [\cur], #16
        ldr             q3, [\adj], #16
        uaddl           v5.4s,  v1.4h, v3.4h
        uaddl2          v6.4s,  v1.8h, v3.8h
        \op             v16.4s, v5.4s, \coperand
        \op             v17.4s, v6.4s, \coperand
.endm

.macro HIGH16_TAP4 op, cur, adj, coperand
        ldr             d1, [\cur], #8
        ldr             d3, [\adj], #8
        uaddl           v5.4s,  v1.4h, v3.4h
        \op             v16.4s, v5.4s, \coperand
.endm

// ============================================================================
// 8-BIT KERNELS
// ============================================================================

// void ff_w3fdif_simple_low_neon(int32_t *work_line, uint8_t *in_lines_cur[2],
//                                const int16_t *coef, int linesize)
// x0=work_line, x1=in_lines_cur, x2=coef, w3=linesize
function ff_w3fdif_simple_low_neon, export=1
        cmp             w3, #0
        b.le            99f
        ldr             s0, [x2]                // v0.h[0..1] = coef[0..1] (exact 4B)
        ldp             x4, x5, [x1]            // cur0, cur1

        subs            w3, w3, #32
        b.lt            2f
        .p2align 4
1:
        LOW8_TAP32      smull, x4, 0
        LOW8_TAP32      smlal, x5, 1
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        stp             q20, q21, [x0, #64]
        stp             q22, q23, [x0, #96]
        add             x0, x0, #128
        subs            w3, w3, #32
        b.ge            1b
2:
        adds            w3, w3, #16
        b.lt            3f
        LOW8_TAP16      smull, x4, 0
        LOW8_TAP16      smlal, x5, 1
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        add             x0, x0, #64
        sub             w3, w3, #16
3:
        adds            w3, w3, #8
        b.lt            4f
        LOW8_TAP8       smull, x4, 0
        LOW8_TAP8       smlal, x5, 1
        stp             q16, q17, [x0], #32
        sub             w3, w3, #8
4:
        adds            w3, w3, #4
        b.lt            5f
        LOW8_TAP4       smull, x4, 0
        LOW8_TAP4       smlal, x5, 1
        str             q16, [x0], #16
        sub             w3, w3, #4
5:
        adds            w3, w3, #4
        b.le            99f
        smov            w6, v0.h[0]
        smov            w7, v0.h[1]
6:
        ldrb            w9,  [x4], #1
        ldrb            w10, [x5], #1
        mul             w11, w9, w6
        madd            w11, w10, w7, w11
        str             w11, [x0], #4
        subs            w3, w3, #1
        b.gt            6b
99:
        ret
endfunc

// void ff_w3fdif_complex_low_neon(int32_t *work_line, uint8_t *in_lines_cur[4],
//                                 const int16_t *coef, int linesize)
// x0=work_line, x1=in_lines_cur, x2=coef, w3=linesize
function ff_w3fdif_complex_low_neon, export=1
        cmp             w3, #0
        b.le            99f
        ldr             d0, [x2]                // v0.h[0..3] = coef[0..3] (exact 8B)
        ldp             x4, x5, [x1]            // cur0, cur1
        ldp             x6, x7, [x1, #16]       // cur2, cur3

        subs            w3, w3, #32
        b.lt            2f
        .p2align 4
1:
        LOW8_TAP32      smull, x4, 0
        LOW8_TAP32      smlal, x5, 1
        LOW8_TAP32      smlal, x6, 2
        LOW8_TAP32      smlal, x7, 3
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        stp             q20, q21, [x0, #64]
        stp             q22, q23, [x0, #96]
        add             x0, x0, #128
        subs            w3, w3, #32
        b.ge            1b
2:
        adds            w3, w3, #16
        b.lt            3f
        LOW8_TAP16      smull, x4, 0
        LOW8_TAP16      smlal, x5, 1
        LOW8_TAP16      smlal, x6, 2
        LOW8_TAP16      smlal, x7, 3
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        add             x0, x0, #64
        sub             w3, w3, #16
3:
        adds            w3, w3, #8
        b.lt            4f
        LOW8_TAP8       smull, x4, 0
        LOW8_TAP8       smlal, x5, 1
        LOW8_TAP8       smlal, x6, 2
        LOW8_TAP8       smlal, x7, 3
        stp             q16, q17, [x0], #32
        sub             w3, w3, #8
4:
        adds            w3, w3, #4
        b.lt            5f
        LOW8_TAP4       smull, x4, 0
        LOW8_TAP4       smlal, x5, 1
        LOW8_TAP4       smlal, x6, 2
        LOW8_TAP4       smlal, x7, 3
        str             q16, [x0], #16
        sub             w3, w3, #4
5:
        adds            w3, w3, #4
        b.le            99f
        smov            w9,  v0.h[0]
        smov            w10, v0.h[1]
        smov            w11, v0.h[2]
        smov            w12, v0.h[3]
6:
        ldrb            w13, [x4], #1
        ldrb            w14, [x5], #1
        mul             w15, w13, w9
        madd            w15, w14, w10, w15
        ldrb            w13, [x6], #1
        ldrb            w14, [x7], #1
        madd            w15, w13, w11, w15
        madd            w15, w14, w12, w15
        str             w15, [x0], #4
        subs            w3, w3, #1
        b.gt            6b
99:
        ret
endfunc

// void ff_w3fdif_simple_high_neon(int32_t *work_line, uint8_t *in_lines_cur[3],
//                                 uint8_t *in_lines_adj[3], const int16_t *coef, int linesize)
// x0=work_line, x1=in_lines_cur, x2=in_lines_adj, x3=coef, w4=linesize
function ff_w3fdif_simple_high_neon, export=1
        cmp             w4, #0
        b.le            99f
        ldr             s0, [x3]                // coef[0..1] (4B)
        ldrh            w9, [x3, #4]            // coef[2] (exact 6B total)
        ins             v0.h[2], w9
        ldp             x5, x6, [x1]            // cur0, cur1
        ldr             x7, [x1, #16]           // cur2
        ldp             x9, x10, [x2]           // adj0, adj1
        ldr             x11, [x2, #16]          // adj2

        subs            w4, w4, #32
        b.lt            2f
        .p2align 4
1:
        HIGH8_TAP32     smull, x5, x9,  0
        HIGH8_TAP32     smlal, x6, x10, 1
        ldp             q25, q26, [x0]
        ldp             q27, q28, [x0, #32]
        HIGH8_TAP32     smlal, x7, x11, 2
        ldp             q29, q30, [x0, #64]
        ldp             q31, q1,  [x0, #96]
        add             v16.4s, v16.4s, v25.4s
        add             v17.4s, v17.4s, v26.4s
        add             v18.4s, v18.4s, v27.4s
        add             v19.4s, v19.4s, v28.4s
        add             v20.4s, v20.4s, v29.4s
        add             v21.4s, v21.4s, v30.4s
        add             v22.4s, v22.4s, v31.4s
        add             v23.4s, v23.4s, v1.4s
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        stp             q20, q21, [x0, #64]
        stp             q22, q23, [x0, #96]
        add             x0, x0, #128
        subs            w4, w4, #32
        b.ge            1b
2:
        adds            w4, w4, #16
        b.lt            3f
        HIGH8_TAP16     smull, x5, x9,  0
        HIGH8_TAP16     smlal, x6, x10, 1
        HIGH8_TAP16     smlal, x7, x11, 2
        ldp             q25, q26, [x0]
        ldp             q27, q28, [x0, #32]
        add             v16.4s, v16.4s, v25.4s
        add             v17.4s, v17.4s, v26.4s
        add             v18.4s, v18.4s, v27.4s
        add             v19.4s, v19.4s, v28.4s
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        add             x0, x0, #64
        sub             w4, w4, #16
3:
        adds            w4, w4, #8
        b.lt            4f
        HIGH8_TAP8      smull, x5, x9,  0
        HIGH8_TAP8      smlal, x6, x10, 1
        HIGH8_TAP8      smlal, x7, x11, 2
        ldp             q25, q26, [x0]
        add             v16.4s, v16.4s, v25.4s
        add             v17.4s, v17.4s, v26.4s
        stp             q16, q17, [x0], #32
        sub             w4, w4, #8
4:
        adds            w4, w4, #4
        b.lt            5f
        HIGH8_TAP4      smull, x5, x9,  0
        HIGH8_TAP4      smlal, x6, x10, 1
        HIGH8_TAP4      smlal, x7, x11, 2
        ldr             q25, [x0]
        add             v16.4s, v16.4s, v25.4s
        str             q16, [x0], #16
        sub             w4, w4, #4
5:
        adds            w4, w4, #4
        b.le            99f
        smov            w12, v0.h[0]
        smov            w13, v0.h[1]
        smov            w14, v0.h[2]
6:
        ldr             w15, [x0]
        ldrb            w16, [x5],  #1
        ldrb            w17, [x9],  #1
        add             w16, w16, w17
        madd            w15, w16, w12, w15
        ldrb            w16, [x6],  #1
        ldrb            w17, [x10], #1
        add             w16, w16, w17
        madd            w15, w16, w13, w15
        ldrb            w16, [x7],  #1
        ldrb            w17, [x11], #1
        add             w16, w16, w17
        madd            w15, w16, w14, w15
        str             w15, [x0], #4
        subs            w4, w4, #1
        b.gt            6b
99:
        ret
endfunc

// void ff_w3fdif_complex_high_neon(int32_t *work_line, uint8_t *in_lines_cur[5],
//                                  uint8_t *in_lines_adj[5], const int16_t *coef, int linesize)
// x0=work_line, x1=in_lines_cur, x2=in_lines_adj, x3=coef, w4=linesize
function ff_w3fdif_complex_high_neon, export=1
        cmp             w4, #0
        b.le            99f
        ldr             d0, [x3]                // coef[0..3] (8B)
        ldrh            w15, [x3, #8]           // coef[4] (exact 10B total)
        ins             v0.h[4], w15
        ldp             x5,  x6,  [x1]          // cur0, cur1
        ldp             x7,  x8,  [x1, #16]     // cur2, cur3
        ldr             x9,  [x1, #32]          // cur4
        ldp             x10, x11, [x2]          // adj0, adj1
        ldp             x12, x13, [x2, #16]     // adj2, adj3
        ldr             x14, [x2, #32]          // adj4

        subs            w4, w4, #32
        b.lt            2f
        .p2align 4
1:
        HIGH8_TAP32     smull, x5, x10, 0
        HIGH8_TAP32     smlal, x6, x11, 1
        HIGH8_TAP32     smlal, x7, x12, 2
        HIGH8_TAP32     smlal, x8, x13, 3
        ldp             q25, q26, [x0]
        ldp             q27, q28, [x0, #32]
        HIGH8_TAP32     smlal, x9, x14, 4
        ldp             q29, q30, [x0, #64]
        ldp             q31, q1,  [x0, #96]
        add             v16.4s, v16.4s, v25.4s
        add             v17.4s, v17.4s, v26.4s
        add             v18.4s, v18.4s, v27.4s
        add             v19.4s, v19.4s, v28.4s
        add             v20.4s, v20.4s, v29.4s
        add             v21.4s, v21.4s, v30.4s
        add             v22.4s, v22.4s, v31.4s
        add             v23.4s, v23.4s, v1.4s
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        stp             q20, q21, [x0, #64]
        stp             q22, q23, [x0, #96]
        add             x0, x0, #128
        subs            w4, w4, #32
        b.ge            1b
2:
        adds            w4, w4, #16
        b.lt            3f
        HIGH8_TAP16     smull, x5, x10, 0
        HIGH8_TAP16     smlal, x6, x11, 1
        HIGH8_TAP16     smlal, x7, x12, 2
        HIGH8_TAP16     smlal, x8, x13, 3
        HIGH8_TAP16     smlal, x9, x14, 4
        ldp             q25, q26, [x0]
        ldp             q27, q28, [x0, #32]
        add             v16.4s, v16.4s, v25.4s
        add             v17.4s, v17.4s, v26.4s
        add             v18.4s, v18.4s, v27.4s
        add             v19.4s, v19.4s, v28.4s
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        add             x0, x0, #64
        sub             w4, w4, #16
3:
        adds            w4, w4, #8
        b.lt            4f
        HIGH8_TAP8      smull, x5, x10, 0
        HIGH8_TAP8      smlal, x6, x11, 1
        HIGH8_TAP8      smlal, x7, x12, 2
        HIGH8_TAP8      smlal, x8, x13, 3
        HIGH8_TAP8      smlal, x9, x14, 4
        ldp             q25, q26, [x0]
        add             v16.4s, v16.4s, v25.4s
        add             v17.4s, v17.4s, v26.4s
        stp             q16, q17, [x0], #32
        sub             w4, w4, #8
4:
        adds            w4, w4, #4
        b.lt            5f
        HIGH8_TAP4      smull, x5, x10, 0
        HIGH8_TAP4      smlal, x6, x11, 1
        HIGH8_TAP4      smlal, x7, x12, 2
        HIGH8_TAP4      smlal, x8, x13, 3
        HIGH8_TAP4      smlal, x9, x14, 4
        ldr             q25, [x0]
        add             v16.4s, v16.4s, v25.4s
        str             q16, [x0], #16
        sub             w4, w4, #4
5:
        adds            w4, w4, #4
        b.le            99f
6:
        ldr             w1,  [x0]
        smov            w15, v0.h[0]
        ldrb            w16, [x5],  #1
        ldrb            w17, [x10], #1
        add             w16, w16, w17
        madd            w1,  w16, w15, w1
        smov            w15, v0.h[1]
        ldrb            w16, [x6],  #1
        ldrb            w17, [x11], #1
        add             w16, w16, w17
        madd            w1,  w16, w15, w1
        smov            w15, v0.h[2]
        ldrb            w16, [x7],  #1
        ldrb            w17, [x12], #1
        add             w16, w16, w17
        madd            w1,  w16, w15, w1
        smov            w15, v0.h[3]
        ldrb            w16, [x8],  #1
        ldrb            w17, [x13], #1
        add             w16, w16, w17
        madd            w1,  w16, w15, w1
        smov            w15, v0.h[4]
        ldrb            w16, [x9],  #1
        ldrb            w17, [x14], #1
        add             w16, w16, w17
        madd            w1,  w16, w15, w1
        str             w1,  [x0], #4
        subs            w4, w4, #1
        b.gt            6b
99:
        ret
endfunc

// void ff_w3fdif_scale_neon(uint8_t *out_pixel, const int32_t *work_pixel,
//                           int linesize, int max)
// x0=out_pixel, x1=work_pixel, w2=linesize, w3=max (unused for 8-bit)
function ff_w3fdif_scale_neon, export=1
        cmp             w2, #0
        b.le            99f

        subs            w2, w2, #32
        b.lt            2f
        .p2align 4
1:
        ldp             q0, q1, [x1]
        ldp             q2, q3, [x1, #32]
        ldp             q4, q5, [x1, #64]
        ldp             q6, q7, [x1, #96]
        add             x1, x1, #128
        sqshrun         v0.4h,  v0.4s, #15
        sqshrun2        v0.8h,  v1.4s, #15
        sqshrun         v2.4h,  v2.4s, #15
        sqshrun2        v2.8h,  v3.4s, #15
        sqshrun         v4.4h,  v4.4s, #15
        sqshrun2        v4.8h,  v5.4s, #15
        sqshrun         v6.4h,  v6.4s, #15
        sqshrun2        v6.8h,  v7.4s, #15
        uqxtn           v0.8b,  v0.8h
        uqxtn2          v0.16b, v2.8h
        uqxtn           v4.8b,  v4.8h
        uqxtn2          v4.16b, v6.8h
        stp             q0, q4, [x0], #32
        subs            w2, w2, #32
        b.ge            1b
2:
        adds            w2, w2, #16
        b.lt            3f
        ldp             q0, q1, [x1]
        ldp             q2, q3, [x1, #32]
        add             x1, x1, #64
        sqshrun         v0.4h,  v0.4s, #15
        sqshrun2        v0.8h,  v1.4s, #15
        sqshrun         v2.4h,  v2.4s, #15
        sqshrun2        v2.8h,  v3.4s, #15
        uqxtn           v0.8b,  v0.8h
        uqxtn2          v0.16b, v2.8h
        str             q0, [x0], #16
        sub             w2, w2, #16
3:
        adds            w2, w2, #8
        b.lt            4f
        ldp             q0, q1, [x1], #32
        sqshrun         v0.4h,  v0.4s, #15
        sqshrun2        v0.8h,  v1.4s, #15
        uqxtn           v0.8b,  v0.8h
        str             d0, [x0], #8
        sub             w2, w2, #8
4:
        adds            w2, w2, #4
        b.lt            5f
        ldr             q0, [x1], #16
        sqshrun         v0.4h,  v0.4s, #15
        uqxtn           v0.8b,  v0.8h
        str             s0, [x0], #4
        sub             w2, w2, #4
5:
        adds            w2, w2, #4
        b.le            99f
        mov             w5, #255
6:
        ldr             w4, [x1], #4
        asr             w4, w4, #15
        cmp             w4, #0
        csel            w4, wzr, w4, lt
        cmp             w4, w5
        csel            w4, w5, w4, gt
        strb            w4, [x0], #1
        subs            w2, w2, #1
        b.gt            6b
99:
        ret
endfunc

// ============================================================================
// 9..16-BIT KERNELS (linesize is in bytes; num_pixels = linesize / 2)
// ============================================================================

// void ff_w3fdif_simple_low16_neon(int32_t *work_line, uint8_t *in_lines_cur[2],
//                                  const int16_t *coef, int linesize)
// x0=work_line, x1=in_lines_cur, x2=coef, w3=linesize (bytes)
// Uses 16x16->32 widening umull/umlal (fast path when coef[0..1] >= 0, 100% of
// PH-2071 broadcast video) or exact bias-shifted eor-0x8000 + smlal (general
// signed int16 coefs), processing 32 pixels/iter at full 4-pipe widening rate.
function ff_w3fdif_simple_low16_neon, export=1
        asr             w3, w3, #1              // num_pixels = linesize / 2
        cmp             w3, #0
        b.le            99f
        ldrsh           w6, [x2]                // coef[0]
        ldrsh           w7, [x2, #2]            // coef[1]
        ldr             s1, [x2]                // v1.h[0..1] = coef[0..1] (exact 4B)
        ldp             x4, x5, [x1]            // cur0, cur1

        orr             w9, w6, w7
        tbnz            w9, #31, 10f            // negative coef -> signed bias path

        // Fast path: coef[0] >= 0 && coef[1] >= 0 -> direct umull/umlal (0 uxtl!)
        subs            w3, w3, #32
        b.lt            2f
        .p2align 4
1:
        ldp             q2,  q3,  [x4], #32
        ldp             q4,  q5,  [x4], #32
        ldp             q6,  q7,  [x5], #32
        ldp             q24, q25, [x5], #32
        umull           v16.4s, v2.4h,  v1.h[0]
        umull2          v17.4s, v2.8h,  v1.h[0]
        umull           v18.4s, v3.4h,  v1.h[0]
        umull2          v19.4s, v3.8h,  v1.h[0]
        umull           v20.4s, v4.4h,  v1.h[0]
        umull2          v21.4s, v4.8h,  v1.h[0]
        umull           v22.4s, v5.4h,  v1.h[0]
        umull2          v23.4s, v5.8h,  v1.h[0]
        umlal           v16.4s, v6.4h,  v1.h[1]
        umlal2          v17.4s, v6.8h,  v1.h[1]
        umlal           v18.4s, v7.4h,  v1.h[1]
        umlal2          v19.4s, v7.8h,  v1.h[1]
        umlal           v20.4s, v24.4h, v1.h[1]
        umlal2          v21.4s, v24.8h, v1.h[1]
        umlal           v22.4s, v25.4h, v1.h[1]
        umlal2          v23.4s, v25.8h, v1.h[1]
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        stp             q20, q21, [x0, #64]
        stp             q22, q23, [x0, #96]
        add             x0, x0, #128
        subs            w3, w3, #32
        b.ge            1b
2:
        adds            w3, w3, #32
        b.eq            99f
        b               20f

        // General signed coef path: x_u16 * c_s16 == ((s16)(x ^ 0x8000)) * c + (c << 15)
10:
        add             w9, w6, w7
        lsl             w9, w9, #15
        dup             v30.4s, w9              // bias = (coef[0] + coef[1]) << 15
        movi            v31.8h, #0x80, lsl #8   // 0x8000
        subs            w3, w3, #32
        b.lt            12f
        .p2align 4
11:
        ldp             q2,  q3,  [x4], #32
        ldp             q4,  q5,  [x4], #32
        ldp             q6,  q7,  [x5], #32
        ldp             q24, q25, [x5], #32
        eor             v2.16b,  v2.16b,  v31.16b
        eor             v3.16b,  v3.16b,  v31.16b
        eor             v4.16b,  v4.16b,  v31.16b
        eor             v5.16b,  v5.16b,  v31.16b
        eor             v6.16b,  v6.16b,  v31.16b
        eor             v7.16b,  v7.16b,  v31.16b
        eor             v24.16b, v24.16b, v31.16b
        eor             v25.16b, v25.16b, v31.16b
        mov             v16.16b, v30.16b
        mov             v17.16b, v30.16b
        mov             v18.16b, v30.16b
        mov             v19.16b, v30.16b
        mov             v20.16b, v30.16b
        mov             v21.16b, v30.16b
        mov             v22.16b, v30.16b
        mov             v23.16b, v30.16b
        smlal           v16.4s, v2.4h,  v1.h[0]
        smlal2          v17.4s, v2.8h,  v1.h[0]
        smlal           v18.4s, v3.4h,  v1.h[0]
        smlal2          v19.4s, v3.8h,  v1.h[0]
        smlal           v20.4s, v4.4h,  v1.h[0]
        smlal2          v21.4s, v4.8h,  v1.h[0]
        smlal           v22.4s, v5.4h,  v1.h[0]
        smlal2          v23.4s, v5.8h,  v1.h[0]
        smlal           v16.4s, v6.4h,  v1.h[1]
        smlal2          v17.4s, v6.8h,  v1.h[1]
        smlal           v18.4s, v7.4h,  v1.h[1]
        smlal2          v19.4s, v7.8h,  v1.h[1]
        smlal           v20.4s, v24.4h, v1.h[1]
        smlal2          v21.4s, v24.8h, v1.h[1]
        smlal           v22.4s, v25.4h, v1.h[1]
        smlal2          v23.4s, v25.8h, v1.h[1]
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        stp             q20, q21, [x0, #64]
        stp             q22, q23, [x0, #96]
        add             x0, x0, #128
        subs            w3, w3, #32
        b.ge            11b
12:
        adds            w3, w3, #32
        b.eq            99f

20:
        sxtl            v0.4s, v1.4h
        subs            w3, w3, #16
        b.lt            22f
        LOW16_TAP16     mul, x4, v0.s[0]
        LOW16_TAP16     mla, x5, v0.s[1]
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        add             x0, x0, #64
        sub             w3, w3, #16
22:
        adds            w3, w3, #8
        b.lt            23f
        LOW16_TAP8      mul, x4, v0.s[0]
        LOW16_TAP8      mla, x5, v0.s[1]
        stp             q16, q17, [x0], #32
        sub             w3, w3, #8
23:
        adds            w3, w3, #4
        b.lt            24f
        LOW16_TAP4      mul, x4, v0.s[0]
        LOW16_TAP4      mla, x5, v0.s[1]
        str             q16, [x0], #16
        sub             w3, w3, #4
24:
        adds            w3, w3, #4
        b.le            99f
25:
        ldrh            w9,  [x4], #2
        ldrh            w10, [x5], #2
        mul             w11, w9, w6
        madd            w11, w10, w7, w11
        str             w11, [x0], #4
        subs            w3, w3, #1
        b.gt            25b
99:
        ret
endfunc

// void ff_w3fdif_complex_low16_neon(int32_t *work_line, uint8_t *in_lines_cur[4],
//                                   const int16_t *coef, int linesize)
// x0=work_line, x1=in_lines_cur, x2=coef, w3=linesize (bytes)
// Uses exact bias-shifted eor-0x8000 + widening smlal (32 pixels/iter) for
// 2x widening multiply throughput and zero uxtl instructions.
function ff_w3fdif_complex_low16_neon, export=1
        asr             w3, w3, #1
        cmp             w3, #0
        b.le            99f
        ldr             d1, [x2]                // v1.h[0..3] = coef[0..3] (exact 8B)
        sxtl            v0.4s, v1.4h            // v0.s[0..3] = (int32_t)coef[0..3]
        addv            s30, v0.4s              // sum_c = coef[0]+coef[1]+coef[2]+coef[3]
        dup             v30.4s, v30.s[0]
        shl             v30.4s, v30.4s, #15     // bias = sum_c << 15
        movi            v31.8h, #0x80, lsl #8   // 0x8000
        ldp             x4, x5, [x1]
        ldp             x6, x7, [x1, #16]

        subs            w3, w3, #32
        b.lt            2f
        .p2align 4
1:
        mov             v16.16b, v30.16b
        mov             v17.16b, v30.16b
        mov             v18.16b, v30.16b
        mov             v19.16b, v30.16b
        mov             v20.16b, v30.16b
        mov             v21.16b, v30.16b
        mov             v22.16b, v30.16b
        mov             v23.16b, v30.16b

        ldp             q2, q3, [x4], #32
        ldp             q4, q5, [x4], #32
        eor             v2.16b, v2.16b, v31.16b
        eor             v3.16b, v3.16b, v31.16b
        eor             v4.16b, v4.16b, v31.16b
        eor             v5.16b, v5.16b, v31.16b
        smlal           v16.4s, v2.4h, v1.h[0]
        smlal2          v17.4s, v2.8h, v1.h[0]
        smlal           v18.4s, v3.4h, v1.h[0]
        smlal2          v19.4s, v3.8h, v1.h[0]
        smlal           v20.4s, v4.4h, v1.h[0]
        smlal2          v21.4s, v4.8h, v1.h[0]
        smlal           v22.4s, v5.4h, v1.h[0]
        smlal2          v23.4s, v5.8h, v1.h[0]

        ldp             q2, q3, [x5], #32
        ldp             q4, q5, [x5], #32
        eor             v2.16b, v2.16b, v31.16b
        eor             v3.16b, v3.16b, v31.16b
        eor             v4.16b, v4.16b, v31.16b
        eor             v5.16b, v5.16b, v31.16b
        smlal           v16.4s, v2.4h, v1.h[1]
        smlal2          v17.4s, v2.8h, v1.h[1]
        smlal           v18.4s, v3.4h, v1.h[1]
        smlal2          v19.4s, v3.8h, v1.h[1]
        smlal           v20.4s, v4.4h, v1.h[1]
        smlal2          v21.4s, v4.8h, v1.h[1]
        smlal           v22.4s, v5.4h, v1.h[1]
        smlal2          v23.4s, v5.8h, v1.h[1]

        ldp             q2, q3, [x6], #32
        ldp             q4, q5, [x6], #32
        eor             v2.16b, v2.16b, v31.16b
        eor             v3.16b, v3.16b, v31.16b
        eor             v4.16b, v4.16b, v31.16b
        eor             v5.16b, v5.16b, v31.16b
        smlal           v16.4s, v2.4h, v1.h[2]
        smlal2          v17.4s, v2.8h, v1.h[2]
        smlal           v18.4s, v3.4h, v1.h[2]
        smlal2          v19.4s, v3.8h, v1.h[2]
        smlal           v20.4s, v4.4h, v1.h[2]
        smlal2          v21.4s, v4.8h, v1.h[2]
        smlal           v22.4s, v5.4h, v1.h[2]
        smlal2          v23.4s, v5.8h, v1.h[2]

        ldp             q2, q3, [x7], #32
        ldp             q4, q5, [x7], #32
        eor             v2.16b, v2.16b, v31.16b
        eor             v3.16b, v3.16b, v31.16b
        eor             v4.16b, v4.16b, v31.16b
        eor             v5.16b, v5.16b, v31.16b
        smlal           v16.4s, v2.4h, v1.h[3]
        smlal2          v17.4s, v2.8h, v1.h[3]
        smlal           v18.4s, v3.4h, v1.h[3]
        smlal2          v19.4s, v3.8h, v1.h[3]
        smlal           v20.4s, v4.4h, v1.h[3]
        smlal2          v21.4s, v4.8h, v1.h[3]
        smlal           v22.4s, v5.4h, v1.h[3]
        smlal2          v23.4s, v5.8h, v1.h[3]

        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        stp             q20, q21, [x0, #64]
        stp             q22, q23, [x0, #96]
        add             x0, x0, #128
        subs            w3, w3, #32
        b.ge            1b
2:
        adds            w3, w3, #16
        b.lt            22f
        LOW16_TAP16     mul, x4, v0.s[0]
        LOW16_TAP16     mla, x5, v0.s[1]
        LOW16_TAP16     mla, x6, v0.s[2]
        LOW16_TAP16     mla, x7, v0.s[3]
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        add             x0, x0, #64
        sub             w3, w3, #16
22:
        adds            w3, w3, #8
        b.lt            3f
        LOW16_TAP8      mul, x4, v0.s[0]
        LOW16_TAP8      mla, x5, v0.s[1]
        LOW16_TAP8      mla, x6, v0.s[2]
        LOW16_TAP8      mla, x7, v0.s[3]
        stp             q16, q17, [x0], #32
        sub             w3, w3, #8
3:
        adds            w3, w3, #4
        b.lt            4f
        LOW16_TAP4      mul, x4, v0.s[0]
        LOW16_TAP4      mla, x5, v0.s[1]
        LOW16_TAP4      mla, x6, v0.s[2]
        LOW16_TAP4      mla, x7, v0.s[3]
        str             q16, [x0], #16
        sub             w3, w3, #4
4:
        adds            w3, w3, #4
        b.le            99f
        umov            w9,  v0.s[0]
        umov            w10, v0.s[1]
        umov            w11, v0.s[2]
        umov            w12, v0.s[3]
5:
        ldrh            w13, [x4], #2
        ldrh            w14, [x5], #2
        mul             w15, w13, w9
        madd            w15, w14, w10, w15
        ldrh            w13, [x6], #2
        ldrh            w14, [x7], #2
        madd            w15, w13, w11, w15
        madd            w15, w14, w12, w15
        str             w15, [x0], #4
        subs            w3, w3, #1
        b.gt            5b
99:
        ret
endfunc

// void ff_w3fdif_simple_high16_neon(int32_t *work_line, uint8_t *in_lines_cur[3],
//                                   uint8_t *in_lines_adj[3], const int16_t *coef, int linesize)
// x0=work_line, x1=in_lines_cur, x2=in_lines_adj, x3=coef, w4=linesize (bytes)
function ff_w3fdif_simple_high16_neon, export=1
        asr             w4, w4, #1
        cmp             w4, #0
        b.le            99f
        ldr             s1, [x3]                // coef[0..1] (4B)
        ldrh            w9, [x3, #4]            // coef[2] (exact 6B total)
        ins             v1.h[2], w9
        sxtl            v0.4s, v1.4h            // v0.s[0..2] = (int32_t)coef[0..2]
        ldp             x5, x6, [x1]
        ldr             x7, [x1, #16]
        ldp             x9, x10, [x2]
        ldr             x11, [x2, #16]

        subs            w4, w4, #16
        b.lt            2f
        .p2align 4
1:
        HIGH16_TAP16    mul, x5, x9,  v0.s[0]
        HIGH16_TAP16    mla, x6, x10, v0.s[1]
        ldp             q25, q26, [x0]
        ldp             q27, q28, [x0, #32]
        HIGH16_TAP16    mla, x7, x11, v0.s[2]
        add             v16.4s, v16.4s, v25.4s
        add             v17.4s, v17.4s, v26.4s
        add             v18.4s, v18.4s, v27.4s
        add             v19.4s, v19.4s, v28.4s
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        add             x0, x0, #64
        subs            w4, w4, #16
        b.ge            1b
2:
        adds            w4, w4, #8
        b.lt            3f
        HIGH16_TAP8     mul, x5, x9,  v0.s[0]
        HIGH16_TAP8     mla, x6, x10, v0.s[1]
        HIGH16_TAP8     mla, x7, x11, v0.s[2]
        ldp             q25, q26, [x0]
        add             v16.4s, v16.4s, v25.4s
        add             v17.4s, v17.4s, v26.4s
        stp             q16, q17, [x0], #32
        sub             w4, w4, #8
3:
        adds            w4, w4, #4
        b.lt            4f
        HIGH16_TAP4     mul, x5, x9,  v0.s[0]
        HIGH16_TAP4     mla, x6, x10, v0.s[1]
        HIGH16_TAP4     mla, x7, x11, v0.s[2]
        ldr             q25, [x0]
        add             v16.4s, v16.4s, v25.4s
        str             q16, [x0], #16
        sub             w4, w4, #4
4:
        adds            w4, w4, #4
        b.le            99f
        umov            w12, v0.s[0]
        umov            w13, v0.s[1]
        umov            w14, v0.s[2]
5:
        ldr             w15, [x0]
        ldrh            w16, [x5],  #2
        ldrh            w17, [x9],  #2
        add             w16, w16, w17
        madd            w15, w16, w12, w15
        ldrh            w16, [x6],  #2
        ldrh            w17, [x10], #2
        add             w16, w16, w17
        madd            w15, w16, w13, w15
        ldrh            w16, [x7],  #2
        ldrh            w17, [x11], #2
        add             w16, w16, w17
        madd            w15, w16, w14, w15
        str             w15, [x0], #4
        subs            w4, w4, #1
        b.gt            5b
99:
        ret
endfunc

// void ff_w3fdif_complex_high16_neon(int32_t *work_line, uint8_t *in_lines_cur[5],
//                                    uint8_t *in_lines_adj[5], const int16_t *coef, int linesize)
// x0=work_line, x1=in_lines_cur, x2=in_lines_adj, x3=coef, w4=linesize (bytes)
function ff_w3fdif_complex_high16_neon, export=1
        asr             w4, w4, #1
        cmp             w4, #0
        b.le            99f
        ldr             d1, [x3]                // coef[0..3] (8B)
        sxtl            v0.4s, v1.4h            // v0.s[0..3] = (int32_t)coef[0..3]
        ldrsh           w15, [x3, #8]           // coef[4] (exact 10B total)
        dup             v29.4s, w15
        ldp             x5,  x6,  [x1]
        ldp             x7,  x8,  [x1, #16]
        ldr             x9,  [x1, #32]
        ldp             x10, x11, [x2]
        ldp             x12, x13, [x2, #16]
        ldr             x14, [x2, #32]

        subs            w4, w4, #16
        b.lt            2f
        .p2align 4
1:
        HIGH16_TAP16    mul, x5, x10, v0.s[0]
        HIGH16_TAP16    mla, x6, x11, v0.s[1]
        HIGH16_TAP16    mla, x7, x12, v0.s[2]
        HIGH16_TAP16    mla, x8, x13, v0.s[3]
        ldp             q25, q26, [x0]
        ldp             q27, q28, [x0, #32]
        HIGH16_TAP16    mla, x9, x14, v29.4s
        add             v16.4s, v16.4s, v25.4s
        add             v17.4s, v17.4s, v26.4s
        add             v18.4s, v18.4s, v27.4s
        add             v19.4s, v19.4s, v28.4s
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        add             x0, x0, #64
        subs            w4, w4, #16
        b.ge            1b
2:
        adds            w4, w4, #8
        b.lt            3f
        HIGH16_TAP8     mul, x5, x10, v0.s[0]
        HIGH16_TAP8     mla, x6, x11, v0.s[1]
        HIGH16_TAP8     mla, x7, x12, v0.s[2]
        HIGH16_TAP8     mla, x8, x13, v0.s[3]
        HIGH16_TAP8     mla, x9, x14, v29.4s
        ldp             q25, q26, [x0]
        add             v16.4s, v16.4s, v25.4s
        add             v17.4s, v17.4s, v26.4s
        stp             q16, q17, [x0], #32
        sub             w4, w4, #8
3:
        adds            w4, w4, #4
        b.lt            4f
        HIGH16_TAP4     mul, x5, x10, v0.s[0]
        HIGH16_TAP4     mla, x6, x11, v0.s[1]
        HIGH16_TAP4     mla, x7, x12, v0.s[2]
        HIGH16_TAP4     mla, x8, x13, v0.s[3]
        HIGH16_TAP4     mla, x9, x14, v29.4s
        ldr             q25, [x0]
        add             v16.4s, v16.4s, v25.4s
        str             q16, [x0], #16
        sub             w4, w4, #4
4:
        adds            w4, w4, #4
        b.le            99f
5:
        ldr             w1,  [x0]
        umov            w15, v0.s[0]
        ldrh            w16, [x5],  #2
        ldrh            w17, [x10], #2
        add             w16, w16, w17
        madd            w1,  w16, w15, w1
        umov            w15, v0.s[1]
        ldrh            w16, [x6],  #2
        ldrh            w17, [x11], #2
        add             w16, w16, w17
        madd            w1,  w16, w15, w1
        umov            w15, v0.s[2]
        ldrh            w16, [x7],  #2
        ldrh            w17, [x12], #2
        add             w16, w16, w17
        madd            w1,  w16, w15, w1
        umov            w15, v0.s[3]
        ldrh            w16, [x8],  #2
        ldrh            w17, [x13], #2
        add             w16, w16, w17
        madd            w1,  w16, w15, w1
        umov            w15, v29.s[0]
        ldrh            w16, [x9],  #2
        ldrh            w17, [x14], #2
        add             w16, w16, w17
        madd            w1,  w16, w15, w1
        str             w1,  [x0], #4
        subs            w4, w4, #1
        b.gt            5b
99:
        ret
endfunc

// void ff_w3fdif_scale16_neon(uint8_t *out_pixel, const int32_t *work_pixel,
//                             int linesize, int max)
// x0=out_pixel, x1=work_pixel, w2=linesize (bytes), w3=max
function ff_w3fdif_scale16_neon, export=1
        asr             w2, w2, #1              // num_pixels = linesize / 2
        cmp             w2, #0
        b.le            99f
        cmp             w3, #0
        csel            w3, wzr, w3, lt
        lsr             w3, w3, #15             // max_u16 = max >> 15 (0..65535)
        dup             v16.8h, w3

        subs            w2, w2, #32
        b.lt            2f
        .p2align 4
1:
        ldp             q0, q1, [x1]
        ldp             q2, q3, [x1, #32]
        ldp             q4, q5, [x1, #64]
        ldp             q6, q7, [x1, #96]
        add             x1, x1, #128
        sqshrun         v0.4h, v0.4s, #15
        sqshrun2        v0.8h, v1.4s, #15
        sqshrun         v2.4h, v2.4s, #15
        sqshrun2        v2.8h, v3.4s, #15
        sqshrun         v4.4h, v4.4s, #15
        sqshrun2        v4.8h, v5.4s, #15
        sqshrun         v6.4h, v6.4s, #15
        sqshrun2        v6.8h, v7.4s, #15
        umin            v0.8h, v0.8h, v16.8h
        umin            v2.8h, v2.8h, v16.8h
        umin            v4.8h, v4.8h, v16.8h
        umin            v6.8h, v6.8h, v16.8h
        stp             q0, q2, [x0]
        stp             q4, q6, [x0, #32]
        add             x0, x0, #64
        subs            w2, w2, #32
        b.ge            1b
2:
        adds            w2, w2, #16
        b.lt            3f
        ldp             q0, q1, [x1]
        ldp             q2, q3, [x1, #32]
        add             x1, x1, #64
        sqshrun         v0.4h, v0.4s, #15
        sqshrun2        v0.8h, v1.4s, #15
        sqshrun         v2.4h, v2.4s, #15
        sqshrun2        v2.8h, v3.4s, #15
        umin            v0.8h, v0.8h, v16.8h
        umin            v2.8h, v2.8h, v16.8h
        stp             q0, q2, [x0], #32
        sub             w2, w2, #16
3:
        adds            w2, w2, #8
        b.lt            4f
        ldp             q0, q1, [x1], #32
        sqshrun         v0.4h, v0.4s, #15
        sqshrun2        v0.8h, v1.4s, #15
        umin            v0.8h, v0.8h, v16.8h
        str             q0, [x0], #16
        sub             w2, w2, #8
4:
        adds            w2, w2, #4
        b.lt            5f
        ldr             q0, [x1], #16
        sqshrun         v0.4h, v0.4s, #15
        umin            v0.4h, v0.4h, v16.4h
        str             d0, [x0], #8
        sub             w2, w2, #4
5:
        adds            w2, w2, #4
        b.le            99f
6:
        ldr             w4, [x1], #4
        asr             w4, w4, #15
        cmp             w4, #0
        csel            w4, wzr, w4, lt
        cmp             w4, w3
        csel            w4, w3, w4, gt
        strh            w4, [x0], #2
        subs            w2, w2, #1
        b.gt            6b
99:
        ret
endfunc
