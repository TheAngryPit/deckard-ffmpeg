/*
 * ARM64 NEON optimized kernels for tonemap filter
 *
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

const tonemap_consts
        .float 1e-6, 1.0, 0.15, 0.50
        .float 0.06, 0.0, 0.0,  0.0
endconst

/*
 * Calling convention (all 8 arguments in registers, pure leaf functions):
 *   x0 = float *dst_r
 *   x1 = float *dst_g
 *   x2 = float *dst_b
 *   x3 = const float *src_r
 *   x4 = const float *src_g
 *   x5 = const float *src_b
 *   x6 = ptrdiff_t width
 *   x7 = const ToneMapParams *p
 *        [x7 +  0] = cr,   [x7 +  4] = cg,   [x7 +  8] = cb,   [x7 + 12] = desat
 *        [x7 + 16] = p0,   [x7 + 20] = p1,   [x7 + 24] = p2,   [x7 + 28] = p3
 *
 * Vector register layout (strictly caller-saved v0..v7, v16..v31; zero v8..v15):
 *   v23 = dup(desat)
 *   v24 = {cr, cg, cb, desat}   (indexed lane multiply via v24.s[0..2])
 *   v25 = dup(1e-6)
 *   v26 = dup(1.0)
 *   v27..v31 = per-operator constants
 *   Stream A (4 px): v0=rA, v1=gA, v2=bA,  temps v3, v4, v5, v20
 *   Stream B (4 px): v6=rB, v7=gB, v16=bB, temps v17, v18, v19, v21
 */

/* Interleaved dual-stream desaturation using fmaxnm + fdiv + zero-cycle mov + fmla */
.macro desat_vec_2x
        fmul            v3.4s,  v0.4s,  v24.s[0]        // cr * rA
        fmul            v17.4s, v6.4s,  v24.s[0]        // cr * rB
        fmla            v3.4s,  v1.4s,  v24.s[1]        // + cg * gA
        fmla            v17.4s, v7.4s,  v24.s[1]        // + cg * gB
        fmla            v3.4s,  v2.4s,  v24.s[2]        // lumaA
        fmla            v17.4s, v16.4s, v24.s[2]        // lumaB
        fsub            v4.4s,  v3.4s,  v23.4s          // lumaA - desat
        fsub            v18.4s, v17.4s, v23.4s          // lumaB - desat
        fmaxnm          v5.4s,  v3.4s,  v25.4s          // denA = max(lumaA, 1e-6)
        fmaxnm          v19.4s, v17.4s, v25.4s          // denB = max(lumaB, 1e-6)
        fmaxnm          v4.4s,  v4.4s,  v25.4s          // numA = max(lumaA - desat, 1e-6)
        fmaxnm          v18.4s, v18.4s, v25.4s          // numB = max(lumaB - desat, 1e-6)
        fdiv            v4.4s,  v4.4s,  v5.4s           // obA = numA / denA
        fdiv            v18.4s, v18.4s, v19.4s          // obB = numB / denB
        fsub            v5.4s,  v26.4s, v4.4s           // 1 - obA
        fsub            v19.4s, v26.4s, v18.4s          // 1 - obB
        fmul            v3.4s,  v3.4s,  v4.4s           // lumaA * obA
        fmul            v17.4s, v17.4s, v18.4s          // lumaB * obB
        mov             v4.16b,  v3.16b
        mov             v18.16b, v17.16b
        mov             v20.16b, v3.16b
        mov             v21.16b, v17.16b
        fmla            v4.4s,  v0.4s,  v5.4s           // rA' = rA*(1-obA) + lumaA*obA
        fmla            v18.4s, v6.4s,  v19.4s          // rB'
        fmla            v20.4s, v1.4s,  v5.4s           // gA'
        fmla            v21.4s, v7.4s,  v19.4s          // gB'
        fmla            v3.4s,  v2.4s,  v5.4s           // bA'
        fmla            v17.4s, v16.4s, v19.4s          // bB'
        mov             v0.16b,  v4.16b
        mov             v6.16b,  v18.16b
        mov             v1.16b,  v20.16b
        mov             v7.16b,  v21.16b
        mov             v2.16b,  v3.16b
        mov             v16.16b, v17.16b
.endm

.macro desat_vec_1x
        fmul            v3.4s,  v0.4s,  v24.s[0]
        fmla            v3.4s,  v1.4s,  v24.s[1]
        fmla            v3.4s,  v2.4s,  v24.s[2]        // luma
        fsub            v4.4s,  v3.4s,  v23.4s
        fmaxnm          v5.4s,  v3.4s,  v25.4s          // den
        fmaxnm          v4.4s,  v4.4s,  v25.4s          // num
        fdiv            v4.4s,  v4.4s,  v5.4s           // ob
        fsub            v5.4s,  v26.4s, v4.4s           // 1 - ob
        fmul            v3.4s,  v3.4s,  v4.4s           // luma * ob
        mov             v4.16b,  v3.16b
        mov             v20.16b, v3.16b
        fmla            v4.4s,  v0.4s,  v5.4s
        fmla            v20.4s, v1.4s,  v5.4s
        fmla            v3.4s,  v2.4s,  v5.4s
        mov             v0.16b, v4.16b
        mov             v1.16b, v20.16b
        mov             v2.16b, v3.16b
.endm

.macro desat_scalar
        fmul            s3, s0, s24
        mov             s4, v24.s[1]
        mov             s5, v24.s[2]
        fmadd           s3, s1, s4, s3
        fmadd           s3, s2, s5, s3                  // luma
        fsub            s4, s3, s23
        fmaxnm          s4, s4, s25                     // num
        fmaxnm          s5, s3, s25                     // den
        fdiv            s4, s4, s5                      // ob
        fsub            s5, s26, s4                     // 1 - ob
        fmul            s3, s3, s4                      // luma * ob
        fmadd           s0, s0, s5, s3
        fmadd           s1, s1, s5, s3
        fmadd           s2, s2, s5, s3
.endm

/* ==================== HABLE ====================
 * v27 = {c1, c0, 0.15, _}, v28 = dup(c0), v29 = dup(0.50), v30 = dup(0.06)
 */
.macro load_consts_hable
        movrel          x9, tonemap_consts
        ldr             q20, [x9]                       // {1e-6, 1.0, 0.15, 0.50}
        ldr             s30, [x9, #16]                  // 0.06
        dup             v25.4s, v20.s[0]                // 1e-6
        dup             v26.4s, v20.s[1]                // 1.0
        dup             v29.4s, v20.s[3]                // 0.50
        dup             v30.4s, v30.s[0]                // 0.06
        ldr             d27, [x7, #16]                  // {c1, c0}
        ins             v27.s[2], v20.s[2]              // v27 = {c1, c0, 0.15, _}
        dup             v28.4s, v27.s[1]                // c0
.endm

.macro op_hable_vec_2x
        fmaxnm          v3.4s,  v0.4s,  v1.4s
        fmaxnm          v17.4s, v6.4s,  v7.4s
        fmaxnm          v4.4s,  v2.4s,  v25.4s
        fmaxnm          v18.4s, v16.4s, v25.4s
        fmaxnm          v3.4s,  v3.4s,  v4.4s           // sigA
        fmaxnm          v17.4s, v17.4s, v18.4s          // sigB
        mov             v4.16b,  v28.16b                // c0
        mov             v18.16b, v28.16b                // c0
        mov             v5.16b,  v29.16b                // 0.50
        mov             v19.16b, v29.16b                // 0.50
        fmla            v4.4s,  v3.4s,  v27.s[0]        // numA = c1*sigA + c0
        fmla            v18.4s, v17.4s, v27.s[0]        // numB = c1*sigB + c0
        fmla            v5.4s,  v3.4s,  v27.s[2]        // 0.15*sigA + 0.50
        fmla            v19.4s, v17.4s, v27.s[2]        // 0.15*sigB + 0.50
        mov             v20.16b, v30.16b                // 0.06
        mov             v21.16b, v30.16b                // 0.06
        fmla            v20.4s, v5.4s,  v3.4s           // denA
        fmla            v21.4s, v19.4s, v17.4s          // denB
        fdiv            v4.4s,  v4.4s,  v20.4s          // scaleA
        fdiv            v18.4s, v18.4s, v21.4s          // scaleB
        fmul            v0.4s,  v0.4s,  v4.4s
        fmul            v6.4s,  v6.4s,  v18.4s
        fmul            v1.4s,  v1.4s,  v4.4s
        fmul            v7.4s,  v7.4s,  v18.4s
        fmul            v2.4s,  v2.4s,  v4.4s
        fmul            v16.4s, v16.4s, v18.4s
.endm

.macro op_hable_vec_1x
        fmaxnm          v3.4s,  v0.4s,  v1.4s
        fmaxnm          v4.4s,  v2.4s,  v25.4s
        fmaxnm          v3.4s,  v3.4s,  v4.4s           // sig
        mov             v4.16b, v28.16b
        fmla            v4.4s,  v3.4s,  v27.s[0]        // num
        mov             v5.16b, v29.16b
        fmla            v5.4s,  v3.4s,  v27.s[2]
        mov             v20.16b, v30.16b
        fmla            v20.4s, v5.4s,  v3.4s           // den
        fdiv            v4.4s,  v4.4s,  v20.4s          // scale
        fmul            v0.4s,  v0.4s,  v4.4s
        fmul            v1.4s,  v1.4s,  v4.4s
        fmul            v2.4s,  v2.4s,  v4.4s
.endm

.macro op_hable_scalar
        fmaxnm          s3, s0, s1
        fmaxnm          s4, s2, s25
        fmaxnm          s3, s3, s4                      // sig
        mov             s5, v27.s[2]                    // 0.15
        fmadd           s4, s27, s3, s28                // num
        fmadd           s5, s5,  s3, s29                // 0.15*sig + 0.50
        fmadd           s5, s5,  s3, s30                // den
        fdiv            s4, s4,  s5                     // scale
        fmul            s0, s0,  s4
        fmul            s1, s1,  s4
        fmul            s2, s2,  s4
.endm

/* ==================== MOBIUS ==================== */
.macro load_consts_mobius
        movrel          x9, tonemap_consts
        ldr             d20, [x9]                       // {1e-6, 1.0}
        dup             v25.4s, v20.s[0]                // 1e-6
        dup             v26.4s, v20.s[1]                // 1.0
        ldr             q20, [x7, #16]                  // {j, a, b, c}
        dup             v27.4s, v20.s[0]                // j
        dup             v28.4s, v20.s[1]                // a
        dup             v29.4s, v20.s[2]                // b
        dup             v30.4s, v20.s[3]                // c
.endm

.macro op_mobius_vec_2x
        fmaxnm          v3.4s,  v0.4s,  v1.4s
        fmaxnm          v17.4s, v6.4s,  v7.4s
        fmaxnm          v4.4s,  v2.4s,  v25.4s
        fmaxnm          v18.4s, v16.4s, v25.4s
        fmaxnm          v3.4s,  v3.4s,  v4.4s           // sigA
        fmaxnm          v17.4s, v17.4s, v18.4s          // sigB
        fadd            v4.4s,  v3.4s,  v28.4s          // sigA + a
        fadd            v18.4s, v17.4s, v28.4s          // sigB + a
        fadd            v5.4s,  v3.4s,  v29.4s          // sigA + b
        fadd            v19.4s, v17.4s, v29.4s          // sigB + b
        fmul            v4.4s,  v4.4s,  v30.s[0]        // numA
        fmul            v18.4s, v18.4s, v30.s[0]        // numB
        fmul            v5.4s,  v5.4s,  v3.4s           // denA
        fmul            v19.4s, v19.4s, v17.4s          // denB
        fcmgt           v3.4s,  v3.4s,  v27.4s          // maskA = (sigA > j)
        fcmgt           v17.4s, v17.4s, v27.4s          // maskB = (sigB > j)
        fdiv            v4.4s,  v4.4s,  v5.4s           // mobius_scaleA
        fdiv            v18.4s, v18.4s, v19.4s          // mobius_scaleB
        bsl             v3.16b,  v4.16b,  v26.16b       // scaleA
        bsl             v17.16b, v18.16b, v26.16b       // scaleB
        fmul            v0.4s,  v0.4s,  v3.4s
        fmul            v6.4s,  v6.4s,  v17.4s
        fmul            v1.4s,  v1.4s,  v3.4s
        fmul            v7.4s,  v7.4s,  v17.4s
        fmul            v2.4s,  v2.4s,  v3.4s
        fmul            v16.4s, v16.4s, v17.4s
.endm

.macro op_mobius_vec_1x
        fmaxnm          v3.4s,  v0.4s,  v1.4s
        fmaxnm          v4.4s,  v2.4s,  v25.4s
        fmaxnm          v3.4s,  v3.4s,  v4.4s           // sig
        fadd            v4.4s,  v3.4s,  v28.4s
        fadd            v5.4s,  v3.4s,  v29.4s
        fmul            v4.4s,  v4.4s,  v30.s[0]        // num
        fmul            v5.4s,  v5.4s,  v3.4s           // den
        fcmgt           v3.4s,  v3.4s,  v27.4s
        fdiv            v4.4s,  v4.4s,  v5.4s
        bsl             v3.16b, v4.16b, v26.16b
        fmul            v0.4s,  v0.4s,  v3.4s
        fmul            v1.4s,  v1.4s,  v3.4s
        fmul            v2.4s,  v2.4s,  v3.4s
.endm

.macro op_mobius_scalar
        fmaxnm          s3, s0, s1
        fmaxnm          s4, s2, s25
        fmaxnm          s3, s3, s4                      // sig
        fadd            s4, s3, s28
        fmul            s4, s4, s30                     // num
        fadd            s5, s3, s29
        fmul            s5, s5, s3                      // den
        fdiv            s4, s4, s5                      // mobius_scale
        fcmp            s3, s27
        fcsel           s4, s4, s26, gt                 // scale
        fmul            s0, s0, s4
        fmul            s1, s1, s4
        fmul            s2, s2, s4
.endm

/* ==================== REINHARD ==================== */
.macro load_consts_reinhard
        movrel          x9, tonemap_consts
        ldr             d20, [x9]                       // {1e-6, 1.0}
        dup             v25.4s, v20.s[0]                // 1e-6
        dup             v26.4s, v20.s[1]                // 1.0
        ldr             d20, [x7, #16]                  // {param, num}
        dup             v27.4s, v20.s[0]                // param
        dup             v28.4s, v20.s[1]                // num
.endm

.macro op_reinhard_vec_2x
        fmaxnm          v3.4s,  v0.4s,  v1.4s
        fmaxnm          v17.4s, v6.4s,  v7.4s
        fmaxnm          v4.4s,  v2.4s,  v25.4s
        fmaxnm          v18.4s, v16.4s, v25.4s
        fmaxnm          v3.4s,  v3.4s,  v4.4s           // sigA
        fmaxnm          v17.4s, v17.4s, v18.4s          // sigB
        fadd            v3.4s,  v3.4s,  v27.4s          // sigA + param
        fadd            v17.4s, v17.4s, v27.4s          // sigB + param
        fdiv            v3.4s,  v28.4s, v3.4s           // scaleA
        fdiv            v17.4s, v28.4s, v17.4s          // scaleB
        fmul            v0.4s,  v0.4s,  v3.4s
        fmul            v6.4s,  v6.4s,  v17.4s
        fmul            v1.4s,  v1.4s,  v3.4s
        fmul            v7.4s,  v7.4s,  v17.4s
        fmul            v2.4s,  v2.4s,  v3.4s
        fmul            v16.4s, v16.4s, v17.4s
.endm

.macro op_reinhard_vec_1x
        fmaxnm          v3.4s,  v0.4s,  v1.4s
        fmaxnm          v4.4s,  v2.4s,  v25.4s
        fmaxnm          v3.4s,  v3.4s,  v4.4s           // sig
        fadd            v3.4s,  v3.4s,  v27.4s          // sig + param
        fdiv            v3.4s,  v28.4s, v3.4s           // scale
        fmul            v0.4s,  v0.4s,  v3.4s
        fmul            v1.4s,  v1.4s,  v3.4s
        fmul            v2.4s,  v2.4s,  v3.4s
.endm

.macro op_reinhard_scalar
        fmaxnm          s3, s0, s1
        fmaxnm          s4, s2, s25
        fmaxnm          s3, s3, s4                      // sig
        fadd            s3, s3, s27                     // sig + param
        fdiv            s3, s28, s3                     // scale
        fmul            s0, s0, s3
        fmul            s1, s1, s3
        fmul            s2, s2, s3
.endm

/* ==================== CLIP ====================
 * Identity for sig > 0: av_clipf(sig * param, 0, 1) / sig == min(max(param, 0), 1 / sig)
 */
.macro load_consts_clip
        movrel          x9, tonemap_consts
        ldr             d20, [x9]                       // {1e-6, 1.0}
        dup             v25.4s, v20.s[0]                // 1e-6
        dup             v26.4s, v20.s[1]                // 1.0
        ldr             s27, [x7, #16]                  // param
        movi            v28.4s, #0                      // 0.0f
        fmaxnm          s27, s27, s28                   // max(param, 0.0f)
        dup             v27.4s, v27.s[0]
.endm

.macro op_clip_vec_2x
        fmaxnm          v3.4s,  v0.4s,  v1.4s
        fmaxnm          v17.4s, v6.4s,  v7.4s
        fmaxnm          v4.4s,  v2.4s,  v25.4s
        fmaxnm          v18.4s, v16.4s, v25.4s
        fmaxnm          v3.4s,  v3.4s,  v4.4s           // sigA
        fmaxnm          v17.4s, v17.4s, v18.4s          // sigB
        fdiv            v4.4s,  v26.4s, v3.4s           // 1 / sigA
        fdiv            v18.4s, v26.4s, v17.4s          // 1 / sigB
        fminnm          v4.4s,  v4.4s,  v27.4s          // scaleA
        fminnm          v18.4s, v18.4s, v27.4s          // scaleB
        fmul            v0.4s,  v0.4s,  v4.4s
        fmul            v6.4s,  v6.4s,  v18.4s
        fmul            v1.4s,  v1.4s,  v4.4s
        fmul            v7.4s,  v7.4s,  v18.4s
        fmul            v2.4s,  v2.4s,  v4.4s
        fmul            v16.4s, v16.4s, v18.4s
.endm

.macro op_clip_vec_1x
        fmaxnm          v3.4s,  v0.4s,  v1.4s
        fmaxnm          v4.4s,  v2.4s,  v25.4s
        fmaxnm          v3.4s,  v3.4s,  v4.4s           // sig
        fdiv            v4.4s,  v26.4s, v3.4s           // 1 / sig
        fminnm          v4.4s,  v4.4s,  v27.4s          // scale
        fmul            v0.4s,  v0.4s,  v4.4s
        fmul            v1.4s,  v1.4s,  v4.4s
        fmul            v2.4s,  v2.4s,  v4.4s
.endm

.macro op_clip_scalar
        fmaxnm          s3, s0, s1
        fmaxnm          s4, s2, s25
        fmaxnm          s3, s3, s4                      // sig
        fdiv            s4, s26, s3                     // 1 / sig
        fminnm          s4, s4, s27                     // scale
        fmul            s0, s0, s4
        fmul            s1, s1, s4
        fmul            s2, s2, s4
.endm

/* ==================== LINEAR ==================== */
.macro load_consts_linear
        movrel          x9, tonemap_consts
        ldr             d20, [x9]                       // {1e-6, 1.0}
        dup             v25.4s, v20.s[0]                // 1e-6
        dup             v26.4s, v20.s[1]                // 1.0
        ldr             s27, [x7, #16]                  // scale
        dup             v27.4s, v27.s[0]
.endm

.macro op_linear_vec_2x
        fmul            v0.4s,  v0.4s,  v27.s[0]
        fmul            v6.4s,  v6.4s,  v27.s[0]
        fmul            v1.4s,  v1.4s,  v27.s[0]
        fmul            v7.4s,  v7.4s,  v27.s[0]
        fmul            v2.4s,  v2.4s,  v27.s[0]
        fmul            v16.4s, v16.4s, v27.s[0]
.endm

.macro op_linear_vec_1x
        fmul            v0.4s, v0.4s, v27.s[0]
        fmul            v1.4s, v1.4s, v27.s[0]
        fmul            v2.4s, v2.4s, v27.s[0]
.endm

.macro op_linear_scalar
        fmul            s0, s0, s27
        fmul            s1, s1, s27
        fmul            s2, s2, s27
.endm

.macro tonemap_neon_fn op
function ff_tonemap_\op\()_neon, export=1
        cmp             x6, #0
        b.le            9f

        load_consts_\op
        ldr             q24, [x7]                       // {cr, cg, cb, desat}
        dup             v23.4s, v24.s[3]                // desat
        fcmp            s23, #0.0
        b.gt            5f

        /* --- No-desat path (2x interleaved 8-wide + 4-wide + scalar tail) --- */
        subs            x6, x6, #8
        b.lt            2f
1:
        ldp             q0,  q6,  [x3], #32
        ldp             q1,  q7,  [x4], #32
        ldp             q2,  q16, [x5], #32
        op_\op\()_vec_2x
        stp             q0,  q6,  [x0], #32
        stp             q1,  q7,  [x1], #32
        stp             q2,  q16, [x2], #32
        subs            x6, x6, #8
        b.ge            1b
2:
        adds            x6, x6, #8
        b.eq            9f
        cmp             x6, #4
        b.lt            3f
        ldr             q0, [x3], #16
        ldr             q1, [x4], #16
        ldr             q2, [x5], #16
        op_\op\()_vec_1x
        str             q0, [x0], #16
        str             q1, [x1], #16
        str             q2, [x2], #16
        subs            x6, x6, #4
        b.eq            9f
3:
4:
        ldr             s0, [x3], #4
        ldr             s1, [x4], #4
        ldr             s2, [x5], #4
        op_\op\()_scalar
        str             s0, [x0], #4
        str             s1, [x1], #4
        str             s2, [x2], #4
        subs            x6, x6, #1
        b.gt            4b
        ret

        /* --- Desat path --- */
5:
        subs            x6, x6, #8
        b.lt            7f
6:
        ldp             q0,  q6,  [x3], #32
        ldp             q1,  q7,  [x4], #32
        ldp             q2,  q16, [x5], #32
        desat_vec_2x
        op_\op\()_vec_2x
        stp             q0,  q6,  [x0], #32
        stp             q1,  q7,  [x1], #32
        stp             q2,  q16, [x2], #32
        subs            x6, x6, #8
        b.ge            6b
7:
        adds            x6, x6, #8
        b.eq            9f
        cmp             x6, #4
        b.lt            8f
        ldr             q0, [x3], #16
        ldr             q1, [x4], #16
        ldr             q2, [x5], #16
        desat_vec_1x
        op_\op\()_vec_1x
        str             q0, [x0], #16
        str             q1, [x1], #16
        str             q2, [x2], #16
        subs            x6, x6, #4
        b.eq            9f
8:
80:
        ldr             s0, [x3], #4
        ldr             s1, [x4], #4
        ldr             s2, [x5], #4
        desat_scalar
        op_\op\()_scalar
        str             s0, [x0], #4
        str             s1, [x1], #4
        str             s2, [x2], #4
        subs            x6, x6, #1
        b.gt            80b
9:
        ret
endfunc
.endm

tonemap_neon_fn hable
tonemap_neon_fn mobius
tonemap_neon_fn reinhard
tonemap_neon_fn clip
tonemap_neon_fn linear
