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

#include "libavutil/aarch64/asm.S"

const lut3d_f32_consts, align=4
        .long 0x3b800080        // [0] 256.0f / 65535.0f
        .long 0x3a800080        // [1]  64.0f / 65535.0f
        .long 0x3b000080        // [2] 128.0f / 65535.0f
        .long 0x47000000        // [3] 32768.0f
        .long 0x38000000        // [4] 1.0f / 32768.0f
        .long 64                // [5] OUTPUT_LUT_SIZE_I - 1
        .long 128               // [6] OUTPUT_LUT_SIZE_PT - 1
        .long 390               // [7] OUTPUT_STRIDE_P
endconst

//-----------------------------------------------------------------------------
// Internal 4-pixel float32 3DLUT helpers (called from CPS SWS_UOP_LUT_3D)
// Input/Output: v0.4s = X, v1.4s = Y, v2.4s = Z; x9 = &lut3d->input[0][0][0]
// Preserves: v3..v15, x9, all GPRs except x10..x13, x16, x17
//-----------------------------------------------------------------------------

.macro lut3d_static_f32_px dst, idx
        umov            w10, v19.s[\idx]
        umov            w11, v20.s[\idx]
        umov            w12, v21.s[\idx]
        umov            w13, v22.s[\idx]
        ldr             d16, [x9, x10]
        ldr             d17, [x9, x11]
        ldr             d18, [x9, x12]
        ldr             d23, [x9, x13]
        uxtl            v16.4s, v16.4h
        uxtl            v17.4s, v17.4h
        uxtl            v18.4s, v18.4h
        uxtl            v23.4s, v23.4h
        ucvtf           v16.4s, v16.4s
        ucvtf           v17.4s, v17.4s
        ucvtf           v18.4s, v18.4s
        ucvtf           v23.4s, v23.4s
        fmul            v16.4s, v16.4s, v24.s[\idx]
        fmul            v17.4s, v17.4s, v25.s[\idx]
        fadd            v16.4s, v16.4s, v17.4s
        fmul            v18.4s, v18.4s, v26.s[\idx]
        fadd            v16.4s, v16.4s, v18.4s
        fmul            v23.4s, v23.4s, v27.s[\idx]
        fadd            \dst\().4s, v16.4s, v23.4s
.endm

function lut3d_static_4px_neon, export=0
        fmov            v28.4s, #1.0
        movi            v29.4s, #64
        mov             w10, #6
        dup             v25.4s, w10
        mov             w10, #390
        dup             v26.4s, w10
        mov             w10, #25350
        dup             v27.4s, w10

        fcvtzs          v16.4s, v0.4s           // r_base
        fcvtzs          v17.4s, v1.4s           // g_base
        fcvtzs          v18.4s, v2.4s           // b_base
        scvtf           v19.4s, v16.4s
        fsub            v0.4s,  v0.4s, v19.4s   // f0
        scvtf           v19.4s, v17.4s
        fsub            v1.4s,  v1.4s, v19.4s   // f1
        scvtf           v19.4s, v18.4s
        fsub            v2.4s,  v2.4s, v19.4s   // f2

        // A0 = ((b_base * 65 + g_base) * 65 + r_base) * 6
        shl             v19.4s, v18.4s, #6
        add             v19.4s, v19.4s, v18.4s
        add             v19.4s, v19.4s, v17.4s
        shl             v20.4s, v19.4s, #6
        add             v19.4s, v19.4s, v20.4s
        add             v19.4s, v19.4s, v16.4s
        shl             v20.4s, v19.4s, #2
        shl             v19.4s, v19.4s, #1
        add             v19.4s, v19.4s, v20.4s

        // off0, off1, off2
        cmgt            v16.4s, v29.4s, v16.4s
        cmgt            v17.4s, v29.4s, v17.4s
        cmgt            v18.4s, v29.4s, v18.4s
        and             v16.16b, v16.16b, v25.16b
        and             v17.16b, v17.16b, v26.16b
        and             v18.16b, v18.16b, v27.16b

        // 3-step branchless sort descending by (f0, f1, f2)
        fcmgt           v20.4s, v1.4s,  v0.4s
        mov             v21.16b, v0.16b
        bit             v0.16b,  v1.16b,  v20.16b
        bit             v1.16b,  v21.16b, v20.16b
        mov             v21.16b, v16.16b
        bit             v16.16b, v17.16b, v20.16b
        bit             v17.16b, v21.16b, v20.16b

        fcmgt           v20.4s, v2.4s,  v0.4s
        mov             v21.16b, v0.16b
        bit             v0.16b,  v2.16b,  v20.16b
        bit             v2.16b,  v21.16b, v20.16b
        mov             v21.16b, v16.16b
        bit             v16.16b, v18.16b, v20.16b
        bit             v18.16b, v21.16b, v20.16b

        fcmgt           v20.4s, v2.4s,  v1.4s
        mov             v21.16b, v1.16b
        bit             v1.16b,  v2.16b,  v20.16b
        bit             v2.16b,  v21.16b, v20.16b
        mov             v21.16b, v17.16b
        bit             v17.16b, v18.16b, v20.16b
        bit             v18.16b, v21.16b, v20.16b

        // Vertex byte offsets A0..A3 in v19..v22; weights w0..w3 in v24..v27
        add             v20.4s, v19.4s, v16.4s
        add             v21.4s, v20.4s, v17.4s
        add             v22.4s, v21.4s, v18.4s

        fsub            v24.4s, v28.4s, v0.4s
        fsub            v25.4s, v0.4s,  v1.4s
        fsub            v26.4s, v1.4s,  v2.4s
        mov             v27.16b, v2.16b

        lut3d_static_f32_px v0,  0
        lut3d_static_f32_px v1,  1
        lut3d_static_f32_px v2,  2
        lut3d_static_f32_px v28, 3

        // 4x3 transpose into planar v0 (R), v1 (G), v2 (B)
        trn1            v16.4s, v0.4s,  v1.4s
        trn2            v17.4s, v0.4s,  v1.4s
        trn1            v18.4s, v2.4s,  v28.4s
        trn2            v19.4s, v2.4s,  v28.4s
        zip1            v0.2d,  v16.2d, v18.2d
        zip1            v1.2d,  v17.2d, v19.2d
        zip2            v2.2d,  v16.2d, v18.2d
        ret
endfunc

.macro lut3d_lerp_x_quad qreg, idx
        ext             v27.16b, \qreg\().16b, \qreg\().16b, #6
        uxtl            \qreg\().4s, \qreg\().4h
        uxtl            v27.4s,  v27.4h
        ucvtf           \qreg\().4s, \qreg\().4s
        ucvtf           v27.4s,  v27.4s
        fsub            v27.4s,  v27.4s, \qreg\().4s
        fmul            v27.4s,  v27.4s, v24.s[\idx]
        fadd            \qreg\().4s, \qreg\().4s, v27.4s
.endm

.macro lut3d_dynamic_f32_px dst, idx
        umov            w10, v19.s[\idx]
        umov            w11, v20.s[\idx]
        umov            w12, v21.s[\idx]
        umov            w13, v22.s[\idx]
        ldr             q16, [x16, x10]
        ldr             q17, [x16, x11]
        ldr             q18, [x16, x12]
        ldr             q23, [x16, x13]

        lut3d_lerp_x_quad v16, \idx             // c00
        lut3d_lerp_x_quad v17, \idx             // c01
        lut3d_lerp_x_quad v18, \idx             // c10
        lut3d_lerp_x_quad v23, \idx             // c11

        fsub            v17.4s, v17.4s, v16.4s
        fmul            v17.4s, v17.4s, v25.s[\idx]
        fadd            v16.4s, v16.4s, v17.4s  // c0

        fsub            v23.4s, v23.4s, v18.4s
        fmul            v23.4s, v23.4s, v25.s[\idx]
        fadd            v18.4s, v18.4s, v23.4s  // c1

        fsub            v18.4s, v18.4s, v16.4s
        fmul            v18.4s, v18.4s, v26.s[\idx]
        fadd            \dst\().4s, v16.4s, v18.4s
.endm

function lut3d_dynamic_4px_neon, export=0
        str             x30, [sp, #-16]!
        bl              lut3d_static_4px_neon

        movrel          x10, lut3d_f32_consts
        ldp             q28, q29, [x10]

        // Tone map LUT interpolation
        fmul            v16.4s, v0.4s,  v28.s[0]
        fcvtzs          v17.4s, v16.4s          // Ix
        scvtf           v18.4s, v17.4s
        fsub            v0.4s,  v16.4s, v18.4s  // If

        movz            x16, #0x2c0c
        movk            x16, #0x007c, lsl #16   // 8137740
        add             x16, x9, x16            // &lut3d->tone_map[0]

        shl             v17.4s, v17.4s, #2      // Ix * 4
        umov            w10, v17.s[0]
        umov            w11, v17.s[1]
        umov            w12, v17.s[2]
        umov            w13, v17.s[3]
        ldr             d18, [x16, x10]
        ldr             d19, [x16, x11]
        ldr             d20, [x16, x12]
        ldr             d21, [x16, x13]
        uxtl            v18.4s, v18.4h
        uxtl            v19.4s, v19.4h
        uxtl            v20.4s, v20.4h
        uxtl            v21.4s, v21.4h
        ucvtf           v18.4s, v18.4s
        ucvtf           v19.4s, v19.4s
        ucvtf           v20.4s, v20.4s
        ucvtf           v21.4s, v21.4s

        trn1            v16.4s, v18.4s, v19.4s
        trn2            v17.4s, v18.4s, v19.4s
        trn1            v18.4s, v20.4s, v21.4s
        trn2            v19.4s, v20.4s, v21.4s
        zip1            v22.2d, v16.2d, v18.2d  // a.x
        zip1            v23.2d, v17.2d, v19.2d  // a.y
        zip2            v24.2d, v16.2d, v18.2d  // b.x
        zip2            v25.2d, v17.2d, v19.2d  // b.y

        fsub            v25.4s, v25.4s, v23.4s
        fmul            v25.4s, v0.4s,  v25.4s
        fadd            v23.4s, v23.4s, v25.4s  // k
        dup             v26.4s, v28.s[3]        // 32768.0f
        fsub            v26.4s, v26.4s, v23.4s  // bias = 32768.0f - k
        fmul            v23.4s, v23.4s, v29.s[0]// scale = k / 32768.0f

        fsub            v24.4s, v24.4s, v22.4s
        fmul            v24.4s, v0.4s,  v24.4s
        fadd            v0.4s,  v22.4s, v24.4s  // rgb.x
        fmul            v1.4s,  v23.4s, v1.4s
        fadd            v1.4s,  v26.4s, v1.4s   // rgb.y
        fmul            v2.4s,  v23.4s, v2.4s
        fadd            v2.4s,  v26.4s, v2.4s   // rgb.z

        fmul            v0.4s,  v0.4s,  v28.s[1]
        fmul            v1.4s,  v1.4s,  v28.s[2]
        fmul            v2.4s,  v2.4s,  v28.s[2]

        // Output 3DLUT trilinear interpolation (129x129x65)
        movz            x16, #0x2486
        movk            x16, #0x0019, lsl #16   // 1647750
        add             x16, x9, x16            // &lut3d->output[0][0][0]

        fcvtzs          v16.4s, v0.4s           // lo0
        fcvtzs          v17.4s, v1.4s           // lo1
        fcvtzs          v18.4s, v2.4s           // lo2
        scvtf           v19.4s, v16.4s
        fsub            v24.4s, v0.4s,  v19.4s  // w0
        movi            v27.4s, #64
        cmgt            v19.4s, v27.4s, v16.4s  // lo0 < 64
        and             v24.16b, v24.16b, v19.16b
        scvtf           v19.4s, v17.4s
        fsub            v25.4s, v1.4s,  v19.4s  // w1
        scvtf           v19.4s, v18.4s
        fsub            v26.4s, v2.4s,  v19.4s  // w2

        // P00 = ((lo2 * 129 + lo1) * 65 + lo0) * 6
        shl             v19.4s, v18.4s, #7
        add             v19.4s, v19.4s, v18.4s
        add             v19.4s, v19.4s, v17.4s
        shl             v20.4s, v19.4s, #6
        add             v19.4s, v19.4s, v20.4s
        add             v19.4s, v19.4s, v16.4s
        shl             v20.4s, v19.4s, #2
        shl             v19.4s, v19.4s, #1
        add             v19.4s, v19.4s, v20.4s

        movi            v27.4s, #128
        cmgt            v17.4s, v27.4s, v17.4s
        cmgt            v18.4s, v27.4s, v18.4s
        mov             w10, #390
        dup             v20.4s, w10
        mov             w10, #50310
        dup             v21.4s, w10
        and             v17.16b, v17.16b, v20.16b
        and             v18.16b, v18.16b, v21.16b
        add             v20.4s, v19.4s, v17.4s  // P01
        add             v21.4s, v19.4s, v18.4s  // P10
        add             v22.4s, v20.4s, v18.4s  // P11

        lut3d_dynamic_f32_px v0,  0
        lut3d_dynamic_f32_px v1,  1
        lut3d_dynamic_f32_px v2,  2
        lut3d_dynamic_f32_px v28, 3

        trn1            v16.4s, v0.4s,  v1.4s
        trn2            v17.4s, v0.4s,  v1.4s
        trn1            v18.4s, v2.4s,  v28.4s
        trn2            v19.4s, v2.4s,  v28.4s
        zip1            v0.2d,  v16.2d, v18.2d
        zip1            v1.2d,  v17.2d, v19.2d
        zip2            v2.2d,  v16.2d, v18.2d

        ldr             x30, [sp], #16
        ret
endfunc

//-----------------------------------------------------------------------------
// CPS SWS_UOP_LUT_3D entry points (block_size = 8, F32, xyz / xyzw)
// Preserves v3, v7 (alpha), v8..v15 (callee-saved), and all CPS live GPRs.
//-----------------------------------------------------------------------------

.macro lut3d_cps_body helper
        stp             x9,  x10, [sp, #-48]!
        stp             x11, x12, [sp, #16]
        stp             x13, x30, [sp, #32]
        ldr             x9,  [x1, #24]          // &lut3d->input[0][0][0]
        bl              \helper
        mov             v16.16b, v0.16b
        mov             v17.16b, v1.16b
        mov             v18.16b, v2.16b
        mov             v0.16b,  v4.16b
        mov             v1.16b,  v5.16b
        mov             v2.16b,  v6.16b
        mov             v4.16b,  v16.16b
        mov             v5.16b,  v17.16b
        mov             v6.16b,  v18.16b
        bl              \helper
        mov             v16.16b, v0.16b
        mov             v17.16b, v1.16b
        mov             v18.16b, v2.16b
        mov             v0.16b,  v4.16b
        mov             v1.16b,  v5.16b
        mov             v2.16b,  v6.16b
        mov             v4.16b,  v16.16b
        mov             v5.16b,  v17.16b
        mov             v6.16b,  v18.16b
        ldp             x13, x30, [sp, #32]
        ldp             x11, x12, [sp, #16]
        ldp             x9,  x10, [sp], #48
        ldr             x0,  [x1], #32          // cont = (impl++)->cont
        br              x0
.endm

function ff_sws_lut_3d_static_8_f32_neon, export=1, jumpable=1
        lut3d_cps_body lut3d_static_4px_neon
endfunc

function ff_sws_lut_3d_dynamic_8_f32_neon, export=1, jumpable=1
        lut3d_cps_body lut3d_dynamic_4px_neon
endfunc

//-----------------------------------------------------------------------------
// Legacy RGBA64 3DLUT row kernels (0-diff bit-exact with libswscale/lut3d.c)
// void ff_sws_lut3d_rgba64_{static,dynamic}_row_neon(
//     const v3u16_t *lut_base, const uint16_t *in, uint16_t *out, int w);
//   w is a positive multiple of 4.
//-----------------------------------------------------------------------------

.macro rgba64_static_prep_4px
        ld4             {v0.4h, v1.4h, v2.4h, v3.4h}, [x1], #32
        ushr            v4.4h,  v0.4h,  #10     // Rx (0..63)
        ushr            v5.4h,  v1.4h,  #10     // Gx (0..63)
        ushr            v6.4h,  v2.4h,  #10     // Bx (0..63)
        and             v0.8b,  v0.8b,  v24.8b  // Rf (0..1023)
        and             v1.8b,  v1.8b,  v24.8b  // Gf (0..1023)
        and             v2.8b,  v2.8b,  v24.8b  // Bf (0..1023)

        uxtl            v4.4s,  v4.4h
        uxtl            v5.4s,  v5.4h
        uxtl            v6.4s,  v6.4h

        // A0 = ((Bx * 65 + Gx) * 65 + Rx) * 6
        shl             v19.4s, v6.4s,  #6
        add             v19.4s, v19.4s, v6.4s
        add             v19.4s, v19.4s, v5.4s
        shl             v20.4s, v19.4s, #6
        add             v19.4s, v19.4s, v20.4s
        add             v19.4s, v19.4s, v4.4s
        shl             v20.4s, v19.4s, #2
        shl             v19.4s, v19.4s, #1
        add             v19.4s, v19.4s, v20.4s

        // Branchless 3-step sort in 16-bit (4 pixels)
        mov             v16.8b, v26.8b          // off0 = 6
        mov             v17.8b, v27.8b          // off1 = 390
        mov             v18.8b, v28.8b          // off2 = 25350

        cmgt            v20.4h, v1.4h,  v0.4h
        mov             v21.8b, v0.8b
        bit             v0.8b,  v1.8b,  v20.8b
        bit             v1.8b,  v21.8b, v20.8b
        mov             v21.8b, v16.8b
        bit             v16.8b, v17.8b, v20.8b
        bit             v17.8b, v21.8b, v20.8b

        cmgt            v20.4h, v2.4h,  v0.4h
        mov             v21.8b, v0.8b
        bit             v0.8b,  v2.8b,  v20.8b
        bit             v2.8b,  v21.8b, v20.8b
        mov             v21.8b, v16.8b
        bit             v16.8b, v18.8b, v20.8b
        bit             v18.8b, v21.8b, v20.8b

        cmgt            v20.4h, v2.4h,  v1.4h
        mov             v21.8b, v1.8b
        bit             v1.8b,  v2.8b,  v20.8b
        bit             v2.8b,  v21.8b, v20.8b
        mov             v21.8b, v17.8b
        bit             v17.8b, v18.8b, v20.8b
        bit             v18.8b, v21.8b, v20.8b

        // Vertex byte offsets A0..A3 in v19..v22
        uxtl            v16.4s, v16.4h
        add             v20.4s, v19.4s, v16.4s
        uxtl            v17.4s, v17.4h
        add             v21.4s, v20.4s, v17.4s
        uxtl            v18.4s, v18.4h
        add             v22.4s, v21.4s, v18.4s

        // Barycentric weights a, b, c, d in v0, v1, v2, v4 (all in v0..v7)
        mov             v4.8b,  v2.8b
        sub             v2.4h,  v1.4h,  v2.4h
        sub             v1.4h,  v0.4h,  v1.4h
        sub             v0.4h,  v25.4h, v0.4h
.endm

.macro rgba64_static_px dst, idx
        umov            w10, v19.s[\idx]
        umov            w11, v20.s[\idx]
        umov            w12, v21.s[\idx]
        umov            w13, v22.s[\idx]
        ldr             d16, [x0, x10]
        ldr             d17, [x0, x11]
        ldr             d18, [x0, x12]
        ldr             d23, [x0, x13]
        umull           v16.4s, v16.4h, v0.h[\idx]
        umlal           v16.4s, v17.4h, v1.h[\idx]
        umlal           v16.4s, v18.4h, v2.h[\idx]
        umlal           v16.4s, v23.4h, v4.h[\idx]
        shrn            \dst\().4h, v16.4s, #10
        mov             \dst\().h[3], v3.h[\idx]
.endm

function ff_sws_lut3d_rgba64_static_row_neon, export=1
        mov             w4, #1023
        dup             v24.4h, w4
        mov             w4, #1024
        dup             v25.4h, w4
        mov             w4, #6
        dup             v26.4h, w4
        mov             w4, #390
        dup             v27.4h, w4
        mov             w4, #25350
        dup             v28.4h, w4
1:
        rgba64_static_prep_4px
        rgba64_static_px v5,  0
        rgba64_static_px v6,  1
        rgba64_static_px v7,  2
        rgba64_static_px v16, 3
        stp             d5,  d6,  [x2], #16
        stp             d7,  d16, [x2], #16
        subs            w3,  w3,  #4
        b.gt            1b
        ret
endfunc

.macro lerp6_u16_neon dst, a, b, wi, wf, shift
        umull           v29.4s, \a\().4h, v6.h[\wi]
        umull2          v30.4s, \a\().8h, v6.h[\wi]
        umlal           v29.4s, \b\().4h, v6.h[\wf]
        umlal2          v30.4s, \b\().8h, v6.h[\wf]
        shrn            \dst\().4h, v29.4s, #\shift
        shrn2           \dst\().8h, v30.4s, #\shift
.endm

.macro rgba64_dynamic_px idx
        umov            w10, v19.s[\idx]
        umov            w11, v20.s[\idx]
        umov            w12, v21.s[\idx]
        umov            w13, v22.s[\idx]
        ldr             d16, [x0, x10]
        ldr             d17, [x0, x11]
        ldr             d18, [x0, x12]
        ldr             d23, [x0, x13]
        umull           v16.4s, v16.4h, v0.h[\idx]
        umlal           v16.4s, v17.4h, v1.h[\idx]
        umlal           v16.4s, v18.4h, v2.h[\idx]
        umlal           v16.4s, v23.4h, v4.h[\idx]
        shrn            v16.4h, v16.4s, #10

        // apply_tone_map (exact integer math)
        umov            w10, v16.h[0]           // ipt.x
        lsr             w11, w10, #8            // Ix
        and             w10, w10, #255          // If
        sub             w12, w6,  w10           // xi = 256 - If
        add             x11, x9,  x11, lsl #2
        ldr             x11, [x11]              // {w0.x, w0.y, w1.x, w1.y}
        and             w13, w11, #0xffff       // w0.x
        ubfx            x16, x11, #32, #16      // w1.x
        mul             w13, w13, w12
        madd            w13, w16, w10, w13
        lsr             w13, w13, #8            // w13 = ipt.x' = w.x
        ubfx            x16, x11, #16, #16      // w0.y
        lsr             x11, x11, #48           // w1.y
        mul             w16, w16, w12
        madd            w16, w11, w10, w16
        lsr             w16, w16, #8            // w16 = w.y
        mov             w17, #32768
        sub             w17, w17, w16           // base = 32768 - w.y
        umov            w10, v16.h[1]           // ipt.y
        umov            w11, v16.h[2]           // ipt.z
        mul             w10, w10, w16
        mul             w11, w11, w16
        add             w10, w17, w10, lsr #15  // w10 = ipt.y'
        add             w11, w17, w11, lsr #15  // w11 = ipt.z'

        // lookup_output (4 adjacent 128-bit loads + 6-lane trilinear)
        lsr             w12, w13, #10           // Ix (0..63)
        and             w13, w13, #1023         // If
        lsr             w16, w10, #9            // Px (0..127)
        and             w10, w10, #511          // Pf
        lsr             w17, w11, #9            // Tx (0..127)
        and             w11, w11, #511          // Tf

        add             w16, w16, w17
        add             w16, w16, w17, lsl #7   // Tx * 129 + Px
        add             w12, w12, w16
        add             w12, w12, w16, lsl #6   // (Tx * 129 + Px) * 65 + Ix
        add             x12, x12, x12, lsl #1
        lsl             x12, x12, #1            // * 6
        add             x12, x8,  x12           // ptr00

        ldr             q16, [x12]              // q00 = [c000, c001]
        add             x16, x12, #390
        ldr             q17, [x16]              // q01 = [c010, c011]
        add             x17, x12, x15
        ldr             q18, [x17]              // q10 = [c100, c101]
        add             x17, x17, #390
        ldr             q23, [x17]              // q11 = [c110, c111]

        // Pack 6 weights into v6.8h (in v0..v7)
        sub             w16, w7,  w11           // 512 - Tf
        ins             v6.h[0],  w16
        ins             v6.h[1],  w11
        sub             w16, w7,  w10           // 512 - Pf
        ins             v6.h[2],  w16
        ins             v6.h[3],  w10
        sub             w16, w5,  w13           // 1024 - If
        ins             v6.h[4],  w16
        ins             v6.h[5],  w13

        lerp6_u16_neon  v16, v16, v18, 0, 1, 9  // [c00, c01]
        lerp6_u16_neon  v17, v17, v23, 0, 1, 9  // [c10, c11]
        lerp6_u16_neon  v16, v16, v17, 2, 3, 9  // [c0,  c1]

        ext             v17.16b, v16.16b, v16.16b, #6
        umull           v29.4s,  v16.4h,  v6.h[4]
        umlal           v29.4s,  v17.4h,  v6.h[5]
        shrn            v16.4h,  v29.4s,  #10
        mov             v16.h[3], v3.h[\idx]    // alpha passthrough
        str             d16, [x2], #8
.endm

function ff_sws_lut3d_rgba64_dynamic_row_neon, export=1
        movz            x8,  #0x2486
        movk            x8,  #0x0019, lsl #16   // 1647750
        add             x8,  x0, x8             // &lut3d->output[0][0][0]
        movz            x9,  #0x2c0c
        movk            x9,  #0x007c, lsl #16   // 8137740
        add             x9,  x0, x9             // &lut3d->tone_map[0]
        mov             w5,  #1024
        mov             w6,  #256
        mov             w7,  #512
        mov             x15, #50310

        mov             w4,  #1023
        dup             v24.4h, w4
        dup             v25.4h, w5
        mov             w4,  #6
        dup             v26.4h, w4
        mov             w4,  #390
        dup             v27.4h, w4
        mov             w4,  #25350
        dup             v28.4h, w4
1:
        rgba64_static_prep_4px
        rgba64_dynamic_px 0
        rgba64_dynamic_px 1
        rgba64_dynamic_px 2
        rgba64_dynamic_px 3
        subs            w3,  w3,  #4
        b.gt            1b
        ret
endfunc
