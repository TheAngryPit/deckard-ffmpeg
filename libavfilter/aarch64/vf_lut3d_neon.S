/*
 * AArch64 NEON optimizations for lut3d / haldclut filters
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

const lut3d_p16_consts, align=4
        .long 0x37800080                // 1.0f / 65535.0f
        .float 65535.0
        .float 0.0
        .float 0.0
endconst

/*
 * Calling convention (all 8 args in x0..x7, pure leaf functions, zero v8..v15):
 *   x0 = dstr  (float* or uint16_t*)
 *   x1 = dstg  (float* or uint16_t*)
 *   x2 = dstb  (float* or uint16_t*)
 *   x3 = srcr  (const float* or const uint16_t*)
 *   x4 = srcg  (const float* or const uint16_t*)
 *   x5 = srcb  (const float* or const uint16_t*)
 *   w6 = width (int)
 *   x7 = const LUT3DNeonParams *p
 *        [x7 +  0] = lut (const struct rgbvec *)
 *        [x7 +  8] = stride_r  (int32: lutsize2 * 12)
 *        [x7 + 12] = stride_g  (int32: lutsize  * 12)
 *        [x7 + 16] = lut_max_f (float) \
 *        [x7 + 20] = scale_r   (float)  | loaded via ldr q31, [x7, #16]
 *        [x7 + 24] = scale_g   (float)  |
 *        [x7 + 28] = scale_b   (float) /
 *        [x7 + 32] = lut_max_i (int32)
 *
 * Permanent constant registers (strictly caller-saved):
 *   x8  = lut base pointer
 *   x16 = lut3d_p16_consts (for p16 variants)
 *   v24 = dup(12)
 *   v25 = dup(stride_g)
 *   v26 = dup(stride_r)
 *   v27 = dup(lut_max_i)
 *   v28 = dup(1.0f)
 *   v29 = dup(0.0f)
 *   v30 = dup(lut_max_f)
 *   v31 = {lut_max_f, scale_r, scale_g, scale_b}
 */

.macro lut3d_load_consts is_p16
        ldr             x8, [x7]
        ldr             w9, [x7, #8]
        ldr             w10, [x7, #12]
        ldr             q31, [x7, #16]
        ldr             w11, [x7, #32]
        mov             w12, #12
        dup             v26.4s, w9              // stride_r
        dup             v25.4s, w10             // stride_g
        dup             v27.4s, w11             // lut_max_i
        dup             v24.4s, w12             // 12 (sizeof(rgbvec))
        dup             v30.4s, v31.s[0]        // lut_max_f
        movi            v29.4s, #0              // 0.0f
        fmov            v28.4s, #1.0            // 1.0f
.if \is_p16
        movrel          x16, lut3d_p16_consts
.endif
.endm

/* Scale & clamp v0(r), v1(g), v2(b) to [0, lut_max_f], then compute:
 *   v0, v1, v2   = d_r, d_g, d_b
 *   v3, v4, v5   = prev_r_off, prev_g_off, prev_b_off (byte offsets)
 *   v6, v7, v16  = next_r_off, next_g_off, next_b_off (byte offsets)
 */
.macro lut3d_prep_coords
        fmul            v0.4s,  v0.4s,  v31.s[1]
        fmul            v1.4s,  v1.4s,  v31.s[2]
        fmul            v2.4s,  v2.4s,  v31.s[3]
        fmaxnm          v0.4s,  v0.4s,  v29.4s
        fmaxnm          v1.4s,  v1.4s,  v29.4s
        fmaxnm          v2.4s,  v2.4s,  v29.4s
        fminnm          v0.4s,  v0.4s,  v30.4s
        fminnm          v1.4s,  v1.4s,  v30.4s
        fminnm          v2.4s,  v2.4s,  v30.4s

        movi            v23.4s, #1
        fcvtzs          v3.4s,  v0.4s           // prev_r
        fcvtzs          v4.4s,  v1.4s           // prev_g
        fcvtzs          v5.4s,  v2.4s           // prev_b
        scvtf           v6.4s,  v3.4s
        scvtf           v7.4s,  v4.4s
        scvtf           v16.4s, v5.4s
        fsub            v0.4s,  v0.4s,  v6.4s   // d_r
        fsub            v1.4s,  v1.4s,  v7.4s   // d_g
        fsub            v2.4s,  v2.4s,  v16.4s  // d_b
        add             v6.4s,  v3.4s,  v23.4s
        add             v7.4s,  v4.4s,  v23.4s
        add             v16.4s, v5.4s,  v23.4s
        smin            v6.4s,  v6.4s,  v27.4s  // next_r
        smin            v7.4s,  v7.4s,  v27.4s  // next_g
        smin            v16.4s, v16.4s, v27.4s  // next_b

        mul             v3.4s,  v3.4s,  v26.4s  // prev_r * stride_r
        mul             v6.4s,  v6.4s,  v26.4s  // next_r * stride_r
        mul             v4.4s,  v4.4s,  v25.4s  // prev_g * stride_g
        mul             v7.4s,  v7.4s,  v25.4s  // next_g * stride_g
        mul             v5.4s,  v5.4s,  v24.4s  // prev_b * 12
        mul             v16.4s, v16.4s, v24.4s  // next_b * 12
.endm

/* Branchless tetrahedral vertex offsets + sorted weights for 4 pixels:
 *   Outputs:
 *     v17 = off_c000, v18 = off_ca, v19 = off_cb, v20 = off_c111
 *     v21 = w0 (1-x0), v22 = w1 (x0-x1), v23 = w2 (x1-x2), v16 = w3 (x2)
 */
.macro lut3d_tetra_offsets_weights
        add             v17.4s, v3.4s,  v4.4s
        add             v17.4s, v17.4s, v5.4s   // off_c000
        add             v20.4s, v6.4s,  v7.4s
        add             v20.4s, v20.4s, v16.4s  // off_c111

        fcmgt           v21.4s, v0.4s,  v1.4s   // m_rg: d_r > d_g
        fcmgt           v22.4s, v1.4s,  v2.4s   // m_gb: d_g > d_b
        fcmgt           v23.4s, v2.4s,  v0.4s   // m_br: d_b > d_r

        // r> = m_rg & ~m_br ; r< = m_br & ~m_rg
        bic             v18.16b, v21.16b, v23.16b
        bsl             v18.16b, v6.16b,  v3.16b
        bic             v19.16b, v23.16b, v21.16b
        bsl             v19.16b, v3.16b,  v6.16b

        // g> = m_gb & ~m_rg ; g< = m_rg & ~m_gb
        bic             v3.16b,  v22.16b, v21.16b
        bsl             v3.16b,  v7.16b,  v4.16b
        add             v18.4s,  v18.4s,  v3.4s
        bic             v6.16b,  v21.16b, v22.16b
        bsl             v6.16b,  v4.16b,  v7.16b
        add             v19.4s,  v19.4s,  v6.4s

        // b> = m_br & ~m_gb ; b< = m_gb & ~m_br
        bic             v3.16b,  v23.16b, v22.16b
        bsl             v3.16b,  v16.16b, v5.16b
        add             v18.4s,  v18.4s,  v3.4s
        bic             v6.16b,  v22.16b, v23.16b
        bsl             v6.16b,  v5.16b,  v16.16b
        add             v19.4s,  v19.4s,  v6.4s

        // Sort d_r, d_g, d_b -> x0 >= x1 >= x2
        fminnm          v3.4s,  v0.4s,  v1.4s
        fmaxnm          v4.4s,  v0.4s,  v1.4s
        fminnm          v16.4s, v3.4s,  v2.4s   // x2 = w3
        fmaxnm          v3.4s,  v3.4s,  v2.4s
        fmaxnm          v5.4s,  v4.4s,  v2.4s   // x0
        fminnm          v6.4s,  v4.4s,  v3.4s   // x1

        fsub            v21.4s, v28.4s, v5.4s   // w0 = 1 - x0
        fsub            v22.4s, v5.4s,  v6.4s   // w1 = x0 - x1
        fsub            v23.4s, v6.4s,  v16.4s  // w2 = x1 - x2
.endm

/* Interleaved 2-pixel AoS {r,g,b} gather & FMA for tetrahedral interpolation.
 * Each LUT entry is 12 bytes (ldr d + ldr s, never over-reads past lut end).
 * Writes v\out_a, v\out_b; uses scratch v4..v7 and x9..x14.
 */
.macro tetra_gather_pair out_a, out_b, d_idx, s_a, s_b
        umov            x9,  v17.d[\d_idx]
        umov            x10, v18.d[\d_idx]
        umov            x11, v19.d[\d_idx]
        umov            x12, v20.d[\d_idx]

        // Vertex 0 (c000)
        add             x13, x8, w9, uxtw
        lsr             x9,  x9, #32
        add             x14, x8, w9, uxtw
        ldr             d\out_a, [x13]
        ldr             s4,      [x13, #8]
        ldr             d\out_b, [x14]
        ldr             s5,      [x14, #8]
        ins             v\out_a\().s[2], v4.s[0]
        ins             v\out_b\().s[2], v5.s[0]
        fmul            v\out_a\().4s, v\out_a\().4s, v21.s[\s_a]
        fmul            v\out_b\().4s, v\out_b\().4s, v21.s[\s_b]

        // Vertex 1 (ca)
        add             x13, x8, w10, uxtw
        lsr             x10, x10, #32
        add             x14, x8, w10, uxtw
        ldr             d4,  [x13]
        ldr             s6,  [x13, #8]
        ldr             d5,  [x14]
        ldr             s7,  [x14, #8]
        ins             v4.s[2], v6.s[0]
        ins             v5.s[2], v7.s[0]
        fmla            v\out_a\().4s, v4.4s, v22.s[\s_a]
        fmla            v\out_b\().4s, v5.4s, v22.s[\s_b]

        // Vertex 2 (cb)
        add             x13, x8, w11, uxtw
        lsr             x11, x11, #32
        add             x14, x8, w11, uxtw
        ldr             d4,  [x13]
        ldr             s6,  [x13, #8]
        ldr             d5,  [x14]
        ldr             s7,  [x14, #8]
        ins             v4.s[2], v6.s[0]
        ins             v5.s[2], v7.s[0]
        fmla            v\out_a\().4s, v4.4s, v23.s[\s_a]
        fmla            v\out_b\().4s, v5.4s, v23.s[\s_b]

        // Vertex 3 (c111)
        add             x13, x8, w12, uxtw
        lsr             x12, x12, #32
        add             x14, x8, w12, uxtw
        ldr             d4,  [x13]
        ldr             s6,  [x13, #8]
        ldr             d5,  [x14]
        ldr             s7,  [x14, #8]
        ins             v4.s[2], v6.s[0]
        ins             v5.s[2], v7.s[0]
        fmla            v\out_a\().4s, v4.4s, v16.s[\s_a]
        fmla            v\out_b\().4s, v5.4s, v16.s[\s_b]
.endm

/* Transpose 4x AoS {r,g,b,0} (v0..v3) -> 3x SoA (v0=r[0..3], v1=g[0..3], v2=b[0..3]) */
.macro lut3d_transpose_4x3
        trn1            v4.4s, v0.4s, v1.4s     // {r0, r1, b0, b1}
        trn2            v5.4s, v0.4s, v1.4s     // {g0, g1,  0,  0}
        trn1            v6.4s, v2.4s, v3.4s     // {r2, r3, b2, b3}
        trn2            v7.4s, v2.4s, v3.4s     // {g2, g3,  0,  0}
        zip1            v0.2d, v4.2d, v6.2d     // {r0, r1, r2, r3}
        zip1            v1.2d, v5.2d, v7.2d     // {g0, g1, g2, g3}
        zip2            v2.2d, v4.2d, v6.2d     // {b0, b1, b2, b3}
.endm

.macro lut3d_load4 is_p16
.if \is_p16
        ldr             d23, [x16]
        ldr             d0,  [x3], #8
        ldr             d1,  [x4], #8
        ldr             d2,  [x5], #8
        uxtl            v0.4s, v0.4h
        uxtl            v1.4s, v1.4h
        uxtl            v2.4s, v2.4h
        ucvtf           v0.4s, v0.4s
        ucvtf           v1.4s, v1.4s
        ucvtf           v2.4s, v2.4s
        fmul            v0.4s, v0.4s, v23.s[0]
        fmul            v1.4s, v1.4s, v23.s[0]
        fmul            v2.4s, v2.4s, v23.s[0]
.else
        ldr             q0, [x3], #16
        ldr             q1, [x4], #16
        ldr             q2, [x5], #16
.endif
.endm

.macro lut3d_store4 is_p16
.if \is_p16
        ldr             d23, [x16]
        dup             v7.4s, v23.s[1]         // 65535.0f
        fmul            v0.4s, v0.4s, v7.4s
        fmul            v1.4s, v1.4s, v7.4s
        fmul            v2.4s, v2.4s, v7.4s
        fmaxnm          v0.4s, v0.4s, v29.4s
        fmaxnm          v1.4s, v1.4s, v29.4s
        fmaxnm          v2.4s, v2.4s, v29.4s
        fminnm          v0.4s, v0.4s, v7.4s
        fminnm          v1.4s, v1.4s, v7.4s
        fminnm          v2.4s, v2.4s, v7.4s
        fcvtzs          v0.4s, v0.4s
        fcvtzs          v1.4s, v1.4s
        fcvtzs          v2.4s, v2.4s
        xtn             v0.4h, v0.4s
        xtn             v1.4h, v1.4s
        xtn             v2.4h, v2.4s
        str             d0, [x0], #8
        str             d1, [x1], #8
        str             d2, [x2], #8
.else
        str             q0, [x0], #16
        str             q1, [x1], #16
        str             q2, [x2], #16
.endif
.endm

.macro lut3d_load1 is_p16
.if \is_p16
        ldr             d23, [x16]
        ldrh            w9,  [x3], #2
        ldrh            w10, [x4], #2
        ldrh            w11, [x5], #2
        ucvtf           s0,  w9
        ucvtf           s1,  w10
        ucvtf           s2,  w11
        fmul            v0.4s, v0.4s, v23.s[0]
        fmul            v1.4s, v1.4s, v23.s[0]
        fmul            v2.4s, v2.4s, v23.s[0]
.else
        ldr             s0, [x3], #4
        ldr             s1, [x4], #4
        ldr             s2, [x5], #4
.endif
.endm

.macro lut3d_store1 is_p16
.if \is_p16
        ldr             d23, [x16]
        dup             v7.4s, v23.s[1]
        fmul            v0.4s, v0.4s, v7.4s
        fmaxnm          v0.4s, v0.4s, v29.4s
        fminnm          v0.4s, v0.4s, v7.4s
        fcvtzs          v0.4s, v0.4s
        xtn             v0.4h, v0.4s
        st1             {v0.h}[0], [x0], #2
        st1             {v0.h}[1], [x1], #2
        st1             {v0.h}[2], [x2], #2
.else
        str             s0,        [x0], #4
        st1             {v0.s}[1], [x1], #4
        st1             {v0.s}[2], [x2], #4
.endif
.endm

.macro lut3d_tetrahedral_fn fmt, is_p16
function ff_lut3d_tetrahedral_\fmt\()_row_neon, export=1
        cmp             w6, #0
        b.le            9f

        lut3d_load_consts \is_p16

        subs            w6, w6, #4
        b.lt            2f
        .p2align 4
1:
        lut3d_load4 \is_p16
        lut3d_prep_coords
        lut3d_tetra_offsets_weights
        tetra_gather_pair 0, 1, 0, 0, 1
        tetra_gather_pair 2, 3, 1, 2, 3
        lut3d_transpose_4x3
        lut3d_store4 \is_p16
        subs            w6, w6, #4
        b.ge            1b
2:
        adds            w6, w6, #4
        b.eq            9f
3:
        lut3d_load1 \is_p16
        lut3d_prep_coords
        lut3d_tetra_offsets_weights

        umov            w9,  v17.s[0]
        umov            w10, v18.s[0]
        umov            w11, v19.s[0]
        umov            w12, v20.s[0]

        add             x13, x8, w9,  uxtw
        add             x14, x8, w10, uxtw
        ldr             d0,  [x13]
        ldr             s4,  [x13, #8]
        ldr             d5,  [x14]
        ldr             s6,  [x14, #8]
        ins             v0.s[2], v4.s[0]
        ins             v5.s[2], v6.s[0]
        fmul            v0.4s, v0.4s, v21.s[0]
        fmla            v0.4s, v5.4s, v22.s[0]

        add             x13, x8, w11, uxtw
        add             x14, x8, w12, uxtw
        ldr             d4,  [x13]
        ldr             s6,  [x13, #8]
        ldr             d5,  [x14]
        ldr             s7,  [x14, #8]
        ins             v4.s[2], v6.s[0]
        ins             v5.s[2], v7.s[0]
        fmla            v0.4s, v4.4s, v23.s[0]
        fmla            v0.4s, v5.4s, v16.s[0]

        lut3d_store1 \is_p16
        subs            w6, w6, #1
        b.gt            3b
9:
        ret
endfunc
.endm

lut3d_tetrahedral_fn pf32, 0
lut3d_tetrahedral_fn p16,  1

/* ======================== TRILINEAR INTERPOLATION ======================== */

/* Trilinear 8-vertex AoS {r,g,b} interpolation for 1 pixel at \lane.
 * Uses v17=p000_off, v18=dr_off, v19=dg_off, v16=db_off,
 *      v20=d_r, v21=d_g, v22=d_b, x8=lut.
 * Writes v\out_v; uses scratch v4..v7, v23, x9..x15.
 */
.macro trilin_pixel out_v, lane
        umov            w9,  v17.s[\lane]       // p000_off
        umov            w10, v18.s[\lane]       // dr_off
        umov            w11, v19.s[\lane]       // dg_off
        umov            w12, v16.s[\lane]       // db_off

        add             x9,  x8,  w9,  uxtw     // p000
        add             x13, x9,  w10, uxtw     // p100
        add             x14, x9,  w11, uxtw     // p010
        add             x15, x13, w11, uxtw     // p110

        // c00 = lerp(c000, c100, d_r)
        ldr             d4,  [x9]
        ldr             s23, [x9, #8]
        ins             v4.s[2], v23.s[0]
        ldr             d5,  [x13]
        ldr             s23, [x13, #8]
        ins             v5.s[2], v23.s[0]
        fsub            v5.4s, v5.4s, v4.4s
        fmla            v4.4s, v5.4s, v20.s[\lane]

        // c10 = lerp(c010, c110, d_r) ; c0 = lerp(c00, c10, d_g)
        ldr             d5,  [x14]
        ldr             s23, [x14, #8]
        ins             v5.s[2], v23.s[0]
        ldr             d6,  [x15]
        ldr             s23, [x15, #8]
        ins             v6.s[2], v23.s[0]
        fsub            v6.4s, v6.4s, v5.4s
        fmla            v5.4s, v6.4s, v20.s[\lane]
        fsub            v5.4s, v5.4s, v4.4s
        fmla            v4.4s, v5.4s, v21.s[\lane]

        add             x9,  x9,  w12, uxtw     // p001
        add             x13, x13, w12, uxtw     // p101
        add             x14, x14, w12, uxtw     // p011
        add             x15, x15, w12, uxtw     // p111

        // c01 = lerp(c001, c101, d_r)
        ldr             d5,  [x9]
        ldr             s23, [x9, #8]
        ins             v5.s[2], v23.s[0]
        ldr             d6,  [x13]
        ldr             s23, [x13, #8]
        ins             v6.s[2], v23.s[0]
        fsub            v6.4s, v6.4s, v5.4s
        fmla            v5.4s, v6.4s, v20.s[\lane]

        // c11 = lerp(c011, c111, d_r) ; c1 = lerp(c01, c11, d_g)
        ldr             d6,  [x14]
        ldr             s23, [x14, #8]
        ins             v6.s[2], v23.s[0]
        ldr             d7,  [x15]
        ldr             s23, [x15, #8]
        ins             v7.s[2], v23.s[0]
        fsub            v7.4s, v7.4s, v6.4s
        fmla            v6.4s, v7.4s, v20.s[\lane]
        fsub            v6.4s, v6.4s, v5.4s
        fmla            v5.4s, v6.4s, v21.s[\lane]

        // c = lerp(c0, c1, d_b)
        fsub            v5.4s, v5.4s, v4.4s
        fmla            v4.4s, v5.4s, v22.s[\lane]
        mov             v\out_v\().16b, v4.16b
.endm

.macro lut3d_trilin_offsets
        add             v17.4s, v3.4s,  v4.4s
        add             v17.4s, v17.4s, v5.4s   // p000_off
        sub             v18.4s, v6.4s,  v3.4s   // dr_off
        sub             v19.4s, v7.4s,  v4.4s   // dg_off
        sub             v16.4s, v16.4s, v5.4s   // db_off
        mov             v20.16b, v0.16b         // d_r
        mov             v21.16b, v1.16b         // d_g
        mov             v22.16b, v2.16b         // d_b
.endm

.macro lut3d_trilinear_fn fmt, is_p16
function ff_lut3d_trilinear_\fmt\()_row_neon, export=1
        cmp             w6, #0
        b.le            9f

        lut3d_load_consts \is_p16

        subs            w6, w6, #4
        b.lt            2f
        .p2align 4
1:
        lut3d_load4 \is_p16
        lut3d_prep_coords
        lut3d_trilin_offsets
        trilin_pixel 0, 0
        trilin_pixel 1, 1
        trilin_pixel 2, 2
        trilin_pixel 3, 3
        lut3d_transpose_4x3
        lut3d_store4 \is_p16
        subs            w6, w6, #4
        b.ge            1b
2:
        adds            w6, w6, #4
        b.eq            9f
3:
        lut3d_load1 \is_p16
        lut3d_prep_coords
        lut3d_trilin_offsets
        trilin_pixel 0, 0
        lut3d_store1 \is_p16
        subs            w6, w6, #1
        b.gt            3b
9:
        ret
endfunc
.endm

lut3d_trilinear_fn pf32, 0
lut3d_trilinear_fn p16,  1
