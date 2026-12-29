/*
 * AArch64 NEON optimizations for afir filter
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

/*
 * void ff_fcmul_add_neon(float *sum, const float *t, const float *c,
 *                        ptrdiff_t len)
 *
 * For n = 0 .. len - 1:
 *   sum[2*n    ] += t[2*n]*c[2*n]   - t[2*n+1]*c[2*n+1]
 *   sum[2*n + 1] += t[2*n]*c[2*n+1] + t[2*n+1]*c[2*n]
 * Trailing real Nyquist element:
 *   sum[2*len]   += t[2*len] * c[2*len]
 *
 * Zero-ld2/st2 ldp/stp + trn1/trn2 + rev64/eor + fmla pipeline:
 * keeps interleaved [re, im] layout natively in-register, avoiding expensive
 * structure load/store deinterleave/reinterleave penalties on Apple Silicon
 * and ARM Neoverse while staying 100% baseline ARMv8.0 NEON.
 * Pure leaf, strictly caller-saved v0..v7 and v16..v31 (zero v8..v15).
 * x0=sum, x1=t, x2=c, x3=len
 */
function ff_fcmul_add_neon, export=1
        cmp             x3, #0
        b.lt            9f
        mov             x4, x0
        movz            x5, #0x8000, lsl #16
        dup             v31.2d, x5              // [-0.0f, +0.0f, -0.0f, +0.0f]

        /* 4x unrolled: 8 complex floats (64 bytes) per iteration */
        subs            x3, x3, #8
        b.lt            2f
        .p2align 4
1:
        ldp             q0,  q1,  [x1], #32     // t[0..3]
        ldp             q2,  q3,  [x2], #32     // c[0..3]
        ldp             q4,  q5,  [x4], #32     // sum[0..3]
        ldp             q20, q21, [x1], #32     // t[4..7]
        ldp             q22, q23, [x2], #32     // c[4..7]
        ldp             q24, q25, [x4], #32     // sum[4..7]

        trn1            v6.4s,  v0.4s,  v0.4s   // [tr0, tr0, tr1, tr1]
        trn2            v7.4s,  v0.4s,  v0.4s   // [ti0, ti0, ti1, ti1]
        trn1            v16.4s, v1.4s,  v1.4s
        trn2            v17.4s, v1.4s,  v1.4s
        trn1            v26.4s, v20.4s, v20.4s
        trn2            v27.4s, v20.4s, v20.4s
        trn1            v28.4s, v21.4s, v21.4s
        trn2            v29.4s, v21.4s, v21.4s

        fmla            v4.4s,  v6.4s,  v2.4s   // sum += tr * [cr, ci]
        rev64           v2.4s,  v2.4s           // [ci, cr]
        fmla            v5.4s,  v16.4s, v3.4s
        rev64           v3.4s,  v3.4s
        fmla            v24.4s, v26.4s, v22.4s
        rev64           v22.4s, v22.4s
        fmla            v25.4s, v28.4s, v23.4s
        rev64           v23.4s, v23.4s

        eor             v2.16b,  v2.16b,  v31.16b   // [-ci, +cr]
        eor             v3.16b,  v3.16b,  v31.16b
        eor             v22.16b, v22.16b, v31.16b
        eor             v23.16b, v23.16b, v31.16b

        fmla            v4.4s,  v7.4s,  v2.4s   // sum += ti * [-ci, +cr]
        fmla            v5.4s,  v17.4s, v3.4s
        fmla            v24.4s, v27.4s, v22.4s
        fmla            v25.4s, v29.4s, v23.4s

        stp             q4,  q5,  [x0], #32
        stp             q24, q25, [x0], #32

        subs            x3, x3, #8
        b.ge            1b
2:
        adds            x3, x3, #8
        b.eq            8f

        /* 2-complex (16-byte) tail loop */
        subs            x3, x3, #2
        b.lt            4f
3:
        ldr             q0, [x1], #16
        ldr             q2, [x2], #16
        ldr             q4, [x0]
        trn1            v6.4s, v0.4s, v0.4s
        trn2            v7.4s, v0.4s, v0.4s
        fmla            v4.4s, v6.4s, v2.4s
        rev64           v2.4s, v2.4s
        eor             v2.16b, v2.16b, v31.16b
        fmla            v4.4s, v7.4s, v2.4s
        str             q4, [x0], #16
        subs            x3, x3, #2
        b.ge            3b
4:
        adds            x3, x3, #2
        b.eq            8f

        /* 1-complex (8-byte) scalar tail */
        ldp             s2, s3, [x1], #8
        ldp             s4, s5, [x2], #8
        ldp             s0, s1, [x0]
        fmadd           s0, s2, s4, s0
        fmadd           s1, s2, s5, s1
        fmsub           s0, s3, s5, s0
        fmadd           s1, s3, s4, s1
        stp             s0, s1, [x0], #8
8:
        /* Trailing real Nyquist element: sum[2*len] += t[2*len] * c[2*len] */
        ldr             s2, [x1]
        ldr             s4, [x2]
        ldr             s0, [x0]
        fmadd           s0, s2, s4, s0
        str             s0, [x0]
9:
        ret
endfunc

/*
 * void ff_dcmul_add_neon(double *sum, const double *t, const double *c,
 *                        ptrdiff_t len)
 *
 * Zero-ld2/st2 ldp/stp + trn1/trn2 + ext/eor + fmla pipeline:
 * 4x unrolled (4 complex doubles = 64 bytes/iter) + 1-complex tail
 * + trailing real Nyquist element sum[2*len] += t[2*len] * c[2*len].
 * Pure leaf, strictly caller-saved v0..v7 and v16..v31 (zero v8..v15).
 * x0=sum, x1=t, x2=c, x3=len
 */
function ff_dcmul_add_neon, export=1
        cmp             x3, #0
        b.lt            9f
        mov             x4, x0
        movz            x5, #0x8000, lsl #48
        movi            v31.2d, #0
        ins             v31.d[0], x5            // [-0.0, +0.0]

        /* 4x unrolled: 4 complex doubles (64 bytes) per iteration */
        subs            x3, x3, #4
        b.lt            2f
        .p2align 4
1:
        ldp             q0,  q1,  [x1], #32     // t[0..1]
        ldp             q2,  q3,  [x2], #32     // c[0..1]
        ldp             q4,  q5,  [x4], #32     // sum[0..1]
        ldp             q20, q21, [x1], #32     // t[2..3]
        ldp             q22, q23, [x2], #32     // c[2..3]
        ldp             q24, q25, [x4], #32     // sum[2..3]

        trn1            v6.2d,  v0.2d,  v0.2d   // [tr0, tr0]
        trn2            v7.2d,  v0.2d,  v0.2d   // [ti0, ti0]
        trn1            v16.2d, v1.2d,  v1.2d
        trn2            v17.2d, v1.2d,  v1.2d
        trn1            v26.2d, v20.2d, v20.2d
        trn2            v27.2d, v20.2d, v20.2d
        trn1            v28.2d, v21.2d, v21.2d
        trn2            v29.2d, v21.2d, v21.2d

        fmla            v4.2d,  v6.2d,  v2.2d
        ext             v2.16b,  v2.16b,  v2.16b,  #8
        fmla            v5.2d,  v16.2d, v3.2d
        ext             v3.16b,  v3.16b,  v3.16b,  #8
        fmla            v24.2d, v26.2d, v22.2d
        ext             v22.16b, v22.16b, v22.16b, #8
        fmla            v25.2d, v28.2d, v23.2d
        ext             v23.16b, v23.16b, v23.16b, #8

        eor             v2.16b,  v2.16b,  v31.16b
        eor             v3.16b,  v3.16b,  v31.16b
        eor             v22.16b, v22.16b, v31.16b
        eor             v23.16b, v23.16b, v31.16b

        fmla            v4.2d,  v7.2d,  v2.2d
        fmla            v5.2d,  v17.2d, v3.2d
        fmla            v24.2d, v27.2d, v22.2d
        fmla            v25.2d, v29.2d, v23.2d

        stp             q4,  q5,  [x0], #32
        stp             q24, q25, [x0], #32

        subs            x3, x3, #4
        b.ge            1b
2:
        adds            x3, x3, #4
        b.eq            8f

        /* 1-complex (16-byte) tail loop */
3:
        ldr             q0, [x1], #16
        ldr             q2, [x2], #16
        ldr             q4, [x0]
        trn1            v6.2d, v0.2d, v0.2d
        trn2            v7.2d, v0.2d, v0.2d
        fmla            v4.2d, v6.2d, v2.2d
        ext             v2.16b, v2.16b, v2.16b, #8
        eor             v2.16b, v2.16b, v31.16b
        fmla            v4.2d, v7.2d, v2.2d
        str             q4, [x0], #16
        subs            x3, x3, #1
        b.gt            3b
8:
        /* Trailing real Nyquist element: sum[2*len] += t[2*len] * c[2*len] */
        ldr             d2, [x1]
        ldr             d4, [x2]
        ldr             d0, [x0]
        fmadd           d0, d2, d4, d0
        str             d0, [x0]
9:
        ret
endfunc
