/*
 * Copyright (c) 2017 Google Inc.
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

// All public functions in this file have the following signature:
// typedef void (*vp9_mc_func)(uint8_t *dst, ptrdiff_t dst_stride,
//                            const uint8_t *ref, ptrdiff_t ref_stride,
//                            int h, int mx, int my);

function ff_vp9_avg64_16_neon, export=1
        mov             x5,  x0
        sub             x1,  x1,  #64
        sub             x3,  x3,  #64
1:
        ld1             {v4.8h,  v5.8h,  v6.8h,  v7.8h},  [x2], #64
        ld1             {v0.8h,  v1.8h,  v2.8h,  v3.8h},  [x0], #64
        ld1             {v20.8h, v21.8h, v22.8h, v23.8h}, [x2], x3
        urhadd          v0.8h,  v0.8h,  v4.8h
        urhadd          v1.8h,  v1.8h,  v5.8h
        ld1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x0], x1
        urhadd          v2.8h,  v2.8h,  v6.8h
        urhadd          v3.8h,  v3.8h,  v7.8h
        subs            w4,  w4,  #1
        urhadd          v16.8h, v16.8h, v20.8h
        urhadd          v17.8h, v17.8h, v21.8h
        st1             {v0.8h,  v1.8h,  v2.8h,  v3.8h},  [x5], #64
        urhadd          v18.8h, v18.8h, v22.8h
        urhadd          v19.8h, v19.8h, v23.8h
        st1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x5], x1
        b.ne            1b
        ret
endfunc

function ff_vp9_avg32_16_neon, export=1
        mov             x5,  x0
1:
        ld1             {v4.8h,  v5.8h,  v6.8h,  v7.8h},  [x2], x3
        ld1             {v0.8h,  v1.8h,  v2.8h,  v3.8h},  [x0], x1
        ld1             {v20.8h, v21.8h, v22.8h, v23.8h}, [x2], x3
        urhadd          v0.8h,  v0.8h,  v4.8h
        urhadd          v1.8h,  v1.8h,  v5.8h
        ld1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x0], x1
        urhadd          v2.8h,  v2.8h,  v6.8h
        urhadd          v3.8h,  v3.8h,  v7.8h
        subs            w4,  w4,  #2
        urhadd          v16.8h, v16.8h, v20.8h
        urhadd          v17.8h, v17.8h, v21.8h
        st1             {v0.8h,  v1.8h,  v2.8h,  v3.8h},  [x5], x1
        urhadd          v18.8h, v18.8h, v22.8h
        urhadd          v19.8h, v19.8h, v23.8h
        st1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x5], x1
        b.ne            1b
        ret
endfunc

function ff_vp9_avg16_16_neon, export=1
1:
        ld1             {v2.8h, v3.8h},  [x2], x3
        ld1             {v0.8h, v1.8h},  [x0]
        urhadd          v0.8h,  v0.8h,  v2.8h
        urhadd          v1.8h,  v1.8h,  v3.8h
        subs            w4,  w4,  #1
        st1             {v0.8h, v1.8h},  [x0], x1
        b.ne            1b
        ret
endfunc

function ff_vp9_avg8_16_neon, export=1
        mov             x5,  x0
1:
        ld1             {v2.8h},  [x2], x3
        ld1             {v0.8h},  [x0], x1
        ld1             {v3.8h},  [x2], x3
        urhadd          v0.8h,  v0.8h,  v2.8h
        ld1             {v1.8h},  [x0], x1
        urhadd          v1.8h,  v1.8h,  v3.8h
        subs            w4,  w4,  #2
        st1             {v0.8h},  [x5], x1
        st1             {v1.8h},  [x5], x1
        b.ne            1b
        ret
endfunc

function ff_vp9_avg4_16_neon, export=1
        mov             x5,  x0
1:
        ld1             {v2.4h},  [x2], x3
        ld1             {v0.4h},  [x0], x1
        ld1             {v3.4h},  [x2], x3
        urhadd          v0.4h,  v0.4h,  v2.4h
        ld1             {v1.4h},  [x0], x1
        urhadd          v1.4h,  v1.4h,  v3.4h
        subs            w4,  w4,  #2
        st1             {v0.4h},  [x5], x1
        st1             {v1.8b},  [x5], x1
        b.ne            1b
        ret
endfunc


// Extract a vector from src1-src2 and src4-src5 (src1-src3 and src4-src6
// for size >= 16), and multiply-accumulate into dst1..dst8 using pre-broadcast
// vector filter tap register \freg (zero scalar-indexed smlal!).
.macro extmlal_vec dst1, dst2, dst3, dst4, dst5, dst6, dst7, dst8, src1, src2, src3, src4, src5, src6, offset, freg, size
        ext             v20.16b, \src1\().16b, \src2\().16b, #(2*\offset)
        ext             v22.16b, \src4\().16b, \src5\().16b, #(2*\offset)
        smlal           \dst1\().4s, v20.4h, \freg\().4h
        smlal           \dst5\().4s, v22.4h, \freg\().4h
.if \size >= 16
        ext             v21.16b, \src2\().16b, \src3\().16b, #(2*\offset)
        ext             v23.16b, \src5\().16b, \src6\().16b, #(2*\offset)
.endif
.if \size >= 8
        smlal2          \dst2\().4s, v20.8h, \freg\().8h
        smlal2          \dst6\().4s, v22.8h, \freg\().8h
.endif
.if \size >= 16
        smlal           \dst3\().4s, v21.4h, \freg\().4h
        smlal           \dst7\().4s, v23.4h, \freg\().4h
        smlal2          \dst4\().4s, v21.8h, \freg\().8h
        smlal2          \dst8\().4s, v23.8h, \freg\().8h
.endif
.endm

// Instantiate a horizontal filter function for the given size.
// Pre-broadcasts the 8 filter taps into v8..v15 for pure vector-by-vector
// smull/smlal (plus dual-accumulator latency split for size 4 and 8).
.macro do_8tap_h type, size
function \type\()_8tap_\size\()h
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]
        sub             x2,  x2,  #6
        add             x6,  x0,  x1
        add             x7,  x2,  x3
        add             x1,  x1,  x1
        add             x3,  x3,  x3
.if \size >= 16
        sub             x1,  x1,  x5
        sub             x3,  x3,  x5
        sub             x3,  x3,  #16
.endif
        // Load & broadcast all 8 filter taps into v8..v15
        ld1             {v0.8h},  [x9]
        dup             v8.8h,  v0.h[0]
        dup             v9.8h,  v0.h[1]
        dup             v10.8h, v0.h[2]
        dup             v11.8h, v0.h[3]
        dup             v12.8h, v0.h[4]
        dup             v13.8h, v0.h[5]
        dup             v14.8h, v0.h[6]
        dup             v15.8h, v0.h[7]
1:
.if \size >= 16
        mov             x9,  x5
        ld1             {v5.8h,  v6.8h,  v7.8h},  [x2], #48
        ld1             {v16.8h, v17.8h, v18.8h}, [x7], #48
.else
        ld1             {v5.8h,  v6.8h},  [x2]
        ld1             {v16.8h, v17.8h}, [x7]
.endif
2:
.if \size >= 16
        smull           v1.4s,  v5.4h,  v8.4h
        smull           v24.4s, v16.4h, v8.4h
        smull2          v2.4s,  v5.8h,  v8.8h
        smull2          v25.4s, v16.8h, v8.8h
        smull           v3.4s,  v6.4h,  v8.4h
        smull           v26.4s, v17.4h, v8.4h
        smull2          v4.4s,  v6.8h,  v8.8h
        smull2          v27.4s, v17.8h, v8.8h
        extmlal_vec     v1,  v2,  v3,  v4,  v24, v25, v26, v27, v5,  v6,  v7,  v16, v17, v18, 1, v9,  \size
        extmlal_vec     v1,  v2,  v3,  v4,  v24, v25, v26, v27, v5,  v6,  v7,  v16, v17, v18, 2, v10, \size
        extmlal_vec     v1,  v2,  v3,  v4,  v24, v25, v26, v27, v5,  v6,  v7,  v16, v17, v18, 3, v11, \size
        extmlal_vec     v1,  v2,  v3,  v4,  v24, v25, v26, v27, v5,  v6,  v7,  v16, v17, v18, 4, v12, \size
        extmlal_vec     v1,  v2,  v3,  v4,  v24, v25, v26, v27, v5,  v6,  v7,  v16, v17, v18, 5, v13, \size
        extmlal_vec     v1,  v2,  v3,  v4,  v24, v25, v26, v27, v5,  v6,  v7,  v16, v17, v18, 6, v14, \size
        extmlal_vec     v1,  v2,  v3,  v4,  v24, v25, v26, v27, v5,  v6,  v7,  v16, v17, v18, 7, v15, \size
.else
        // Dual-accumulator latency split (even taps -> v1/v2,v24/v25; odd taps -> v3/v4,v26/v27)
        smull           v1.4s,  v5.4h,  v8.4h
        smull           v24.4s, v16.4h, v8.4h
.if \size >= 8
        smull2          v2.4s,  v5.8h,  v8.8h
        smull2          v25.4s, v16.8h, v8.8h
.endif
        ext             v20.16b, v5.16b,  v6.16b,  #2
        ext             v22.16b, v16.16b, v17.16b, #2
        smull           v3.4s,  v20.4h, v9.4h
        smull           v26.4s, v22.4h, v9.4h
.if \size >= 8
        smull2          v4.4s,  v20.8h, v9.8h
        smull2          v27.4s, v22.8h, v9.8h
.endif
        extmlal_vec     v1,  v2,  v3,  v4,  v24, v25, v26, v27, v5,  v6,  v7,  v16, v17, v18, 2, v10, \size
        extmlal_vec     v3,  v4,  v1,  v2,  v26, v27, v24, v25, v5,  v6,  v7,  v16, v17, v18, 3, v11, \size
        extmlal_vec     v1,  v2,  v3,  v4,  v24, v25, v26, v27, v5,  v6,  v7,  v16, v17, v18, 4, v12, \size
        extmlal_vec     v3,  v4,  v1,  v2,  v26, v27, v24, v25, v5,  v6,  v7,  v16, v17, v18, 5, v13, \size
        extmlal_vec     v1,  v2,  v3,  v4,  v24, v25, v26, v27, v5,  v6,  v7,  v16, v17, v18, 6, v14, \size
        extmlal_vec     v3,  v4,  v1,  v2,  v26, v27, v24, v25, v5,  v6,  v7,  v16, v17, v18, 7, v15, \size
        add             v1.4s,  v1.4s,  v3.4s
        add             v24.4s, v24.4s, v26.4s
.if \size >= 8
        add             v2.4s,  v2.4s,  v4.4s
        add             v25.4s, v25.4s, v27.4s
.endif
.endif

        // Round, shift and saturate
        sqrshrun        v1.4h,  v1.4s,  #7
        sqrshrun        v24.4h, v24.4s, #7
.if \size >= 8
        sqrshrun2       v1.8h,  v2.4s,  #7
        sqrshrun2       v24.8h, v25.4s, #7
        umin            v1.8h,  v1.8h,  v31.8h
        umin            v24.8h, v24.8h, v31.8h
.if \size >= 16
        sqrshrun        v2.4h,  v3.4s,  #7
        sqrshrun        v25.4h, v26.4s, #7
        sqrshrun2       v2.8h,  v4.4s,  #7
        sqrshrun2       v25.8h, v27.4s, #7
        umin            v2.8h,  v2.8h,  v31.8h
        umin            v25.8h, v25.8h, v31.8h
.endif
.else
        umin            v1.4h,  v1.4h,  v31.4h
        umin            v24.4h, v24.4h, v31.4h
.endif
        // Average
.ifc \type,avg
.if \size >= 16
        ld1             {v3.8h,  v4.8h},  [x0]
        ld1             {v29.8h, v30.8h}, [x6]
        urhadd          v1.8h,  v1.8h,  v3.8h
        urhadd          v2.8h,  v2.8h,  v4.8h
        urhadd          v24.8h, v24.8h, v29.8h
        urhadd          v25.8h, v25.8h, v30.8h
.elseif \size >= 8
        ld1             {v3.8h},  [x0]
        ld1             {v4.8h},  [x6]
        urhadd          v1.8h,  v1.8h,  v3.8h
        urhadd          v24.8h, v24.8h, v4.8h
.else
        ld1             {v3.4h},  [x0]
        ld1             {v4.4h},  [x6]
        urhadd          v1.4h,  v1.4h,  v3.4h
        urhadd          v24.4h, v24.4h, v4.4h
.endif
.endif
        // Store and loop horizontally (for size >= 16)
.if \size >= 16
        subs            x9,  x9,  #32
        st1             {v1.8h,  v2.8h},  [x0], #32
        st1             {v24.8h, v25.8h}, [x6], #32
        b.eq            3f
        mov             v5.16b,  v7.16b
        mov             v16.16b, v18.16b
        ld1             {v6.8h,  v7.8h},  [x2], #32
        ld1             {v17.8h, v18.8h}, [x7], #32
        b               2b
.elseif \size == 8
        st1             {v1.8h},  [x0]
        st1             {v24.8h}, [x6]
.else // \size == 4
        st1             {v1.4h},  [x0]
        st1             {v24.4h}, [x6]
.endif
3:
        // Loop vertically
        add             x0,  x0,  x1
        add             x6,  x6,  x1
        add             x2,  x2,  x3
        add             x7,  x7,  x3
        subs            w4,  w4,  #2
        b.ne            1b
        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
        ret
endfunc
.endm

.macro do_8tap_h_size size
do_8tap_h put, \size
do_8tap_h avg, \size
.endm

do_8tap_h_size 4
do_8tap_h_size 8
do_8tap_h_size 16

.macro do_8tap_h_func type, filter, offset, size, bpp
function ff_vp9_\type\()_\filter\()\size\()_h_\bpp\()_neon, export=1
        mvni            v31.8h, #((0xff << (\bpp - 8)) & 0xff), lsl #8
        movrel          x6,  X(ff_vp9_subpel_filters), 256*\offset
        add             x9,  x6,  w5, uxtw #4
        mov             x5,  #2*\size
.if \size >= 16
        b               \type\()_8tap_16h
.else
        b               \type\()_8tap_\size\()h
.endif
endfunc
.endm

.macro do_8tap_h_filters size, bpp
do_8tap_h_func put, regular, 1, \size, \bpp
do_8tap_h_func avg, regular, 1, \size, \bpp
do_8tap_h_func put, sharp,   2, \size, \bpp
do_8tap_h_func avg, sharp,   2, \size, \bpp
do_8tap_h_func put, smooth,  0, \size, \bpp
do_8tap_h_func avg, smooth,  0, \size, \bpp
.endm

.macro do_8tap_h_filters_bpp bpp
do_8tap_h_filters 64, \bpp
do_8tap_h_filters 32, \bpp
do_8tap_h_filters 16, \bpp
do_8tap_h_filters 8,  \bpp
do_8tap_h_filters 4,  \bpp
.endm

do_8tap_h_filters_bpp 10
do_8tap_h_filters_bpp 12


// Vertical filters (vector-by-vector smull/smlal with pre-broadcast v8..v15)

// Round, shift and saturate and store reg1-reg4
.macro do_store4 reg1, reg2, reg3, reg4, tmp1, tmp2, tmp3, tmp4, minreg, type
        sqrshrun        \reg1\().4h,  \reg1\().4s, #7
        sqrshrun        \reg2\().4h,  \reg2\().4s, #7
        sqrshrun        \reg3\().4h,  \reg3\().4s, #7
        sqrshrun        \reg4\().4h,  \reg4\().4s, #7
.ifc \type,avg
        ld1             {\tmp1\().4h},  [x7], x1
        ld1             {\tmp2\().4h},  [x7], x1
        ld1             {\tmp3\().4h},  [x7], x1
        ld1             {\tmp4\().4h},  [x7], x1
.endif
        umin            \reg1\().4h,  \reg1\().4h,  \minreg\().4h
        umin            \reg2\().4h,  \reg2\().4h,  \minreg\().4h
        umin            \reg3\().4h,  \reg3\().4h,  \minreg\().4h
        umin            \reg4\().4h,  \reg4\().4h,  \minreg\().4h
.ifc \type,avg
        urhadd          \reg1\().4h,  \reg1\().4h,  \tmp1\().4h
        urhadd          \reg2\().4h,  \reg2\().4h,  \tmp2\().4h
        urhadd          \reg3\().4h,  \reg3\().4h,  \tmp3\().4h
        urhadd          \reg4\().4h,  \reg4\().4h,  \tmp4\().4h
.endif
        st1             {\reg1\().4h},  [x0], x1
        st1             {\reg2\().4h},  [x0], x1
        st1             {\reg3\().4h},  [x0], x1
        st1             {\reg4\().4h},  [x0], x1
.endm

// Round, shift and saturate and store reg1-8, where
// reg1-2, reg3-4 etc pairwise correspond to 4 rows.
.macro do_store8 reg1, reg2, reg3, reg4, reg5, reg6, reg7, reg8, minreg, type
        sqrshrun        \reg1\().4h,  \reg1\().4s, #7
        sqrshrun2       \reg1\().8h,  \reg2\().4s, #7
        sqrshrun        \reg2\().4h,  \reg3\().4s, #7
        sqrshrun2       \reg2\().8h,  \reg4\().4s, #7
        sqrshrun        \reg3\().4h,  \reg5\().4s, #7
        sqrshrun2       \reg3\().8h,  \reg6\().4s, #7
        sqrshrun        \reg4\().4h,  \reg7\().4s, #7
        sqrshrun2       \reg4\().8h,  \reg8\().4s, #7
.ifc \type,avg
        ld1             {\reg5\().8h},  [x7], x1
        ld1             {\reg6\().8h},  [x7], x1
        ld1             {\reg7\().8h},  [x7], x1
        ld1             {\reg8\().8h},  [x7], x1
.endif
        umin            \reg1\().8h,  \reg1\().8h,  \minreg\().8h
        umin            \reg2\().8h,  \reg2\().8h,  \minreg\().8h
        umin            \reg3\().8h,  \reg3\().8h,  \minreg\().8h
        umin            \reg4\().8h,  \reg4\().8h,  \minreg\().8h
.ifc \type,avg
        urhadd          \reg1\().8h,  \reg1\().8h,  \reg5\().8h
        urhadd          \reg2\().8h,  \reg2\().8h,  \reg6\().8h
        urhadd          \reg3\().8h,  \reg3\().8h,  \reg7\().8h
        urhadd          \reg4\().8h,  \reg4\().8h,  \reg8\().8h
.endif
        st1             {\reg1\().8h},  [x0], x1
        st1             {\reg2\().8h},  [x0], x1
        st1             {\reg3\().8h},  [x0], x1
        st1             {\reg4\().8h},  [x0], x1
.endm

// Evaluate 8-tap filter twice in parallel using vector-by-vector v8..v15 (dual accumulators).
.macro convolve4 dst1, dst2, src1, src2, src3, src4, src5, src6, src7, src8, src9, tmp1, tmp2
        smull           \dst1\().4s, \src1\().4h, v8.4h
        smull           \dst2\().4s, \src2\().4h, v8.4h
        smull           \tmp1\().4s, \src2\().4h, v9.4h
        smull           \tmp2\().4s, \src3\().4h, v9.4h
        smlal           \dst1\().4s, \src3\().4h, v10.4h
        smlal           \dst2\().4s, \src4\().4h, v10.4h
        smlal           \tmp1\().4s, \src4\().4h, v11.4h
        smlal           \tmp2\().4s, \src5\().4h, v11.4h
        smlal           \dst1\().4s, \src5\().4h, v12.4h
        smlal           \dst2\().4s, \src6\().4h, v12.4h
        smlal           \tmp1\().4s, \src6\().4h, v13.4h
        smlal           \tmp2\().4s, \src7\().4h, v13.4h
        smlal           \dst1\().4s, \src7\().4h, v14.4h
        smlal           \dst2\().4s, \src8\().4h, v14.4h
        smlal           \tmp1\().4s, \src8\().4h, v15.4h
        smlal           \tmp2\().4s, \src9\().4h, v15.4h
        add             \dst1\().4s, \dst1\().4s, \tmp1\().4s
        add             \dst2\().4s, \dst2\().4s, \tmp2\().4s
.endm

// Evaluate 8-tap filter twice in parallel (8 pixels x 2 rows) using vector-by-vector v8..v15.
.macro convolve8 dst1, dst2, dst3, dst4, src1, src2, src3, src4, src5, src6, src7, src8, src9
        smull           \dst1\().4s, \src1\().4h, v8.4h
        smull2          \dst2\().4s, \src1\().8h, v8.8h
        smull           \dst3\().4s, \src2\().4h, v8.4h
        smull2          \dst4\().4s, \src2\().8h, v8.8h
        smlal           \dst1\().4s, \src2\().4h, v9.4h
        smlal2          \dst2\().4s, \src2\().8h, v9.8h
        smlal           \dst3\().4s, \src3\().4h, v9.4h
        smlal2          \dst4\().4s, \src3\().8h, v9.8h
        smlal           \dst1\().4s, \src3\().4h, v10.4h
        smlal2          \dst2\().4s, \src3\().8h, v10.8h
        smlal           \dst3\().4s, \src4\().4h, v10.4h
        smlal2          \dst4\().4s, \src4\().8h, v10.8h
        smlal           \dst1\().4s, \src4\().4h, v11.4h
        smlal2          \dst2\().4s, \src4\().8h, v11.8h
        smlal           \dst3\().4s, \src5\().4h, v11.4h
        smlal2          \dst4\().4s, \src5\().8h, v11.8h
        smlal           \dst1\().4s, \src5\().4h, v12.4h
        smlal2          \dst2\().4s, \src5\().8h, v12.8h
        smlal           \dst3\().4s, \src6\().4h, v12.4h
        smlal2          \dst4\().4s, \src6\().8h, v12.8h
        smlal           \dst1\().4s, \src6\().4h, v13.4h
        smlal2          \dst2\().4s, \src6\().8h, v13.8h
        smlal           \dst3\().4s, \src7\().4h, v13.4h
        smlal2          \dst4\().4s, \src7\().8h, v13.8h
        smlal           \dst1\().4s, \src7\().4h, v14.4h
        smlal2          \dst2\().4s, \src7\().8h, v14.8h
        smlal           \dst3\().4s, \src8\().4h, v14.4h
        smlal2          \dst4\().4s, \src8\().8h, v14.8h
        smlal           \dst1\().4s, \src8\().4h, v15.4h
        smlal2          \dst2\().4s, \src8\().8h, v15.8h
        smlal           \dst3\().4s, \src9\().4h, v15.4h
        smlal2          \dst4\().4s, \src9\().8h, v15.8h
.endm

// Instantiate a vertical filter function for filtering 8 pixels at a time.
.macro do_8tap_8v type
function \type\()_8tap_8v
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]
        sub             x2,  x2,  x3, lsl #1
        sub             x2,  x2,  x3
        ld1             {v0.8h},  [x6]
        dup             v8.8h,  v0.h[0]
        dup             v9.8h,  v0.h[1]
        dup             v10.8h, v0.h[2]
        dup             v11.8h, v0.h[3]
        dup             v12.8h, v0.h[4]
        dup             v13.8h, v0.h[5]
        dup             v14.8h, v0.h[6]
        dup             v15.8h, v0.h[7]
1:
.ifc \type,avg
        mov             x7,  x0
.endif
        mov             x6,  x4

        ld1             {v17.8h}, [x2], x3
        ld1             {v18.8h}, [x2], x3
        ld1             {v19.8h}, [x2], x3
        ld1             {v20.8h}, [x2], x3
        ld1             {v21.8h}, [x2], x3
        ld1             {v22.8h}, [x2], x3
        ld1             {v23.8h}, [x2], x3
2:
        ld1             {v24.8h}, [x2], x3
        ld1             {v25.8h}, [x2], x3
        ld1             {v26.8h}, [x2], x3
        ld1             {v27.8h}, [x2], x3

        convolve8       v2,  v3,  v4,  v5,  v17, v18, v19, v20, v21, v22, v23, v24, v25
        convolve8       v6,  v7,  v30, v31, v19, v20, v21, v22, v23, v24, v25, v26, v27
        do_store8       v2,  v3,  v4,  v5,  v6,  v7,  v30, v31, v1,  \type

        subs            x6,  x6,  #4
        b.eq            8f

        ld1             {v16.8h}, [x2], x3
        ld1             {v17.8h}, [x2], x3
        ld1             {v18.8h}, [x2], x3
        ld1             {v19.8h}, [x2], x3
        convolve8       v2,  v3,  v4,  v5,  v21, v22, v23, v24, v25, v26, v27, v16, v17
        convolve8       v6,  v7,  v20, v21, v23, v24, v25, v26, v27, v16, v17, v18, v19
        do_store8       v2,  v3,  v4,  v5,  v6,  v7,  v20, v21, v1,  \type

        subs            x6,  x6,  #4
        b.eq            8f

        ld1             {v20.8h}, [x2], x3
        ld1             {v21.8h}, [x2], x3
        ld1             {v22.8h}, [x2], x3
        ld1             {v23.8h}, [x2], x3
        convolve8       v2,  v3,  v4,  v5,  v25, v26, v27, v16, v17, v18, v19, v20, v21
        convolve8       v6,  v7,  v24, v25, v27, v16, v17, v18, v19, v20, v21, v22, v23
        do_store8       v2,  v3,  v4,  v5,  v6,  v7,  v24, v25, v1,  \type

        subs            x6,  x6,  #4
        b.ne            2b

8:
        subs            x5,  x5,  #8
        b.eq            9f
        msub            x0,  x1,  x4, x0
        msub            x2,  x3,  x4, x2
        sub             x2,  x2,  x3, lsl #3
        add             x2,  x2,  x3
        add             x2,  x2,  #16
        add             x0,  x0,  #16
        b               1b
9:
        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
        ret
endfunc
.endm

do_8tap_8v put
do_8tap_8v avg


// Instantiate a vertical filter function for filtering a 4 pixels wide slice.
.macro do_8tap_4v type
function \type\()_8tap_4v
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]
        sub             x2,  x2,  x3, lsl #1
        sub             x2,  x2,  x3
        ld1             {v0.8h},  [x6]
        dup             v8.8h,  v0.h[0]
        dup             v9.8h,  v0.h[1]
        dup             v10.8h, v0.h[2]
        dup             v11.8h, v0.h[3]
        dup             v12.8h, v0.h[4]
        dup             v13.8h, v0.h[5]
        dup             v14.8h, v0.h[6]
        dup             v15.8h, v0.h[7]
.ifc \type,avg
        mov             x7,  x0
.endif
        ld1             {v16.4h}, [x2], x3
        ld1             {v17.4h}, [x2], x3
        ld1             {v18.4h}, [x2], x3
        ld1             {v19.4h}, [x2], x3
        ld1             {v20.4h}, [x2], x3
        ld1             {v21.4h}, [x2], x3
        ld1             {v22.4h}, [x2], x3
1:
        ld1             {v23.4h}, [x2], x3
        ld1             {v24.4h}, [x2], x3
        ld1             {v25.4h}, [x2], x3
        ld1             {v26.4h}, [x2], x3

        convolve4       v2,  v3,  v16, v17, v18, v19, v20, v21, v22, v23, v24, v30, v31
        convolve4       v4,  v5,  v18, v19, v20, v21, v22, v23, v24, v25, v26, v30, v31
        do_store4       v2,  v3,  v4,  v5,  v28, v29, v30, v31, v1,  \type

        subs            x4,  x4,  #4
        b.eq            9f
        mov             v16.8b, v20.8b
        mov             v17.8b, v21.8b
        mov             v18.8b, v22.8b
        mov             v19.8b, v23.8b
        mov             v20.8b, v24.8b
        mov             v21.8b, v25.8b
        mov             v22.8b, v26.8b
        b               1b
9:
        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
        ret
endfunc
.endm

do_8tap_4v put
do_8tap_4v avg


.macro do_8tap_v_func type, filter, offset, size, bpp
function ff_vp9_\type\()_\filter\()\size\()_v_\bpp\()_neon, export=1
        uxtw            x4,  w4
        mvni            v1.8h, #((0xff << (\bpp - 8)) & 0xff), lsl #8
        movrel          x5,  X(ff_vp9_subpel_filters), 256*\offset
        add             x6,  x5,  w6, uxtw #4
        mov             x5,  #\size
.if \size >= 8
        b               \type\()_8tap_8v
.else
        b               \type\()_8tap_4v
.endif
endfunc
.endm

.macro do_8tap_v_filters size, bpp
do_8tap_v_func put, regular, 1, \size, \bpp
do_8tap_v_func avg, regular, 1, \size, \bpp
do_8tap_v_func put, sharp,   2, \size, \bpp
do_8tap_v_func avg, sharp,   2, \size, \bpp
do_8tap_v_func put, smooth,  0, \size, \bpp
do_8tap_v_func avg, smooth,  0, \size, \bpp
.endm

.macro do_8tap_v_filters_bpp bpp
do_8tap_v_filters 64, \bpp
do_8tap_v_filters 32, \bpp
do_8tap_v_filters 16, \bpp
do_8tap_v_filters 8,  \bpp
do_8tap_v_filters 4,  \bpp
.endm

do_8tap_v_filters_bpp 10
do_8tap_v_filters_bpp 12


// =========================================================================
// Register-Fused 2D 8-tap HV (zero stack temp buffer, pure vector smull/smlal)
// =========================================================================

// H-filter 1 row of 8 pixels from [src_ptr] into dst_v.8h, advancing src_ptr += stride.
// Uses v0..v7 = H filter taps, v31 = max_pixel; clobbers v25..v30.
.macro hfilter_row8 dst_v, src_ptr, stride_reg
        ld1             {v25.8h, v26.8h}, [\src_ptr]
        add             \src_ptr, \src_ptr, \stride_reg
        smull           v27.4s, v25.4h, v0.4h
        smull2          v28.4s, v25.8h, v0.8h
        ext             v29.16b, v25.16b, v26.16b, #2
        smull           v30.4s, v29.4h, v1.4h
        smull2          \dst_v\().4s, v29.8h, v1.8h
        ext             v29.16b, v25.16b, v26.16b, #4
        smlal           v27.4s, v29.4h, v2.4h
        smlal2          v28.4s, v29.8h, v2.8h
        ext             v29.16b, v25.16b, v26.16b, #6
        smlal           v30.4s, v29.4h, v3.4h
        smlal2          \dst_v\().4s, v29.8h, v3.8h
        ext             v29.16b, v25.16b, v26.16b, #8
        smlal           v27.4s, v29.4h, v4.4h
        smlal2          v28.4s, v29.8h, v4.8h
        ext             v29.16b, v25.16b, v26.16b, #10
        smlal           v30.4s, v29.4h, v5.4h
        smlal2          \dst_v\().4s, v29.8h, v5.8h
        ext             v29.16b, v25.16b, v26.16b, #12
        smlal           v27.4s, v29.4h, v6.4h
        smlal2          v28.4s, v29.8h, v6.8h
        ext             v29.16b, v25.16b, v26.16b, #14
        smlal           v30.4s, v29.4h, v7.4h
        smlal2          \dst_v\().4s, v29.8h, v7.8h
        add             v27.4s, v27.4s, v30.4s
        add             v28.4s, v28.4s, \dst_v\().4s
        sqrshrun        \dst_v\().4h, v27.4s, #7
        sqrshrun2       \dst_v\().8h, v28.4s, #7
        umin            \dst_v\().8h, \dst_v\().8h, v31.8h
.endm

// H-filter 1 row of 4 pixels from [src_ptr] into dst_v.4h, advancing src_ptr += stride.
// Uses v0..v7 = H filter taps, v31 = max_pixel; clobbers v25..v29.
.macro hfilter_row4 dst_v, src_ptr, stride_reg
        ld1             {v25.8h, v26.8h}, [\src_ptr]
        add             \src_ptr, \src_ptr, \stride_reg
        smull           v27.4s, v25.4h, v0.4h
        ext             v29.16b, v25.16b, v26.16b, #2
        smull           v28.4s, v29.4h, v1.4h
        ext             v29.16b, v25.16b, v26.16b, #4
        smlal           v27.4s, v29.4h, v2.4h
        ext             v29.16b, v25.16b, v26.16b, #6
        smlal           v28.4s, v29.4h, v3.4h
        ext             v29.16b, v25.16b, v26.16b, #8
        smlal           v27.4s, v29.4h, v4.4h
        ext             v29.16b, v25.16b, v26.16b, #10
        smlal           v28.4s, v29.4h, v5.4h
        ext             v29.16b, v25.16b, v26.16b, #12
        smlal           v27.4s, v29.4h, v6.4h
        ext             v29.16b, v25.16b, v26.16b, #14
        smlal           v28.4s, v29.4h, v7.4h
        add             v27.4s, v27.4s, v28.4s
        sqrshrun        \dst_v\().4h, v27.4s, #7
        umin            \dst_v\().4h, \dst_v\().4h, v31.4h
.endm

// Fused 2D 8-tap HV for widths >= 8 (8 pixels/strip, 2 rows/iter, zero stack temp!)
// Inputs: x0=dst, x1=dstride, x2=src, x3=sstride, x4=h, x5=width, x10=hfilter, x11=vfilter, v31=pmax
.macro do_8tap_8hv type
function \type\()_8tap_8hv
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]
        ld1             {v0.8h},  [x10]
        dup             v7.8h,  v0.h[7]
        dup             v6.8h,  v0.h[6]
        dup             v5.8h,  v0.h[5]
        dup             v4.8h,  v0.h[4]
        dup             v3.8h,  v0.h[3]
        dup             v2.8h,  v0.h[2]
        dup             v1.8h,  v0.h[1]
        dup             v0.8h,  v0.h[0]
        ld1             {v8.8h},  [x11]
        dup             v15.8h, v8.h[7]
        dup             v14.8h, v8.h[6]
        dup             v13.8h, v8.h[5]
        dup             v12.8h, v8.h[4]
        dup             v11.8h, v8.h[3]
        dup             v10.8h, v8.h[2]
        dup             v9.8h,  v8.h[1]
        dup             v8.8h,  v8.h[0]
        sub             x2,  x2,  #6
        sub             x2,  x2,  x3, lsl #1
        sub             x2,  x2,  x3
1:
        mov             x7,  x0
        mov             x12, x2
        mov             x6,  x4
        // Prologue: H-filter 7 initial rows into v16..v22
        hfilter_row8    v16, x2, x3
        hfilter_row8    v17, x2, x3
        hfilter_row8    v18, x2, x3
        hfilter_row8    v19, x2, x3
        hfilter_row8    v20, x2, x3
        hfilter_row8    v21, x2, x3
        hfilter_row8    v22, x2, x3
2:
        // H-filter 2 new rows into v23, v24
        hfilter_row8    v23, x2, x3
        hfilter_row8    v24, x2, x3
        // V-filter 2 output rows from v16..v24 using v8..v15
        convolve8       v25, v26, v27, v28, v16, v17, v18, v19, v20, v21, v22, v23, v24
        sqrshrun        v25.4h, v25.4s, #7
        sqrshrun2       v25.8h, v26.4s, #7
        sqrshrun        v27.4h, v27.4s, #7
        sqrshrun2       v27.8h, v28.4s, #7
        umin            v25.8h, v25.8h, v31.8h
        umin            v27.8h, v27.8h, v31.8h
.ifc \type,avg
        add             x13, x0, x1
        ld1             {v29.8h}, [x0]
        ld1             {v30.8h}, [x13]
        urhadd          v25.8h, v25.8h, v29.8h
        urhadd          v27.8h, v27.8h, v30.8h
.endif
        st1             {v25.8h}, [x0], x1
        st1             {v27.8h}, [x0], x1
        // Slide 7-row register window by 2 rows
        mov             v16.16b, v18.16b
        mov             v17.16b, v19.16b
        mov             v18.16b, v20.16b
        mov             v19.16b, v21.16b
        mov             v20.16b, v22.16b
        mov             v21.16b, v23.16b
        mov             v22.16b, v24.16b
        subs            x6,  x6,  #2
        b.ne            2b
        subs            x5,  x5,  #8
        b.eq            9f
        add             x0,  x7,  #16
        add             x2,  x12, #16
        b               1b
9:
        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
        ret
endfunc
.endm

do_8tap_8hv put
do_8tap_8hv avg

// Fused 2D 8-tap HV for width == 4 (zero stack temp buffer!)
.macro do_8tap_4hv type
function \type\()_8tap_4hv
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]
        ld1             {v0.8h},  [x10]
        dup             v7.8h,  v0.h[7]
        dup             v6.8h,  v0.h[6]
        dup             v5.8h,  v0.h[5]
        dup             v4.8h,  v0.h[4]
        dup             v3.8h,  v0.h[3]
        dup             v2.8h,  v0.h[2]
        dup             v1.8h,  v0.h[1]
        dup             v0.8h,  v0.h[0]
        ld1             {v8.8h},  [x11]
        dup             v15.8h, v8.h[7]
        dup             v14.8h, v8.h[6]
        dup             v13.8h, v8.h[5]
        dup             v12.8h, v8.h[4]
        dup             v11.8h, v8.h[3]
        dup             v10.8h, v8.h[2]
        dup             v9.8h,  v8.h[1]
        dup             v8.8h,  v8.h[0]
        sub             x2,  x2,  #6
        sub             x2,  x2,  x3, lsl #1
        sub             x2,  x2,  x3
        hfilter_row4    v16, x2, x3
        hfilter_row4    v17, x2, x3
        hfilter_row4    v18, x2, x3
        hfilter_row4    v19, x2, x3
        hfilter_row4    v20, x2, x3
        hfilter_row4    v21, x2, x3
        hfilter_row4    v22, x2, x3
2:
        hfilter_row4    v23, x2, x3
        hfilter_row4    v24, x2, x3
        convolve4       v25, v26, v16, v17, v18, v19, v20, v21, v22, v23, v24, v27, v28
        sqrshrun        v25.4h, v25.4s, #7
        sqrshrun        v26.4h, v26.4s, #7
        umin            v25.4h, v25.4h, v31.4h
        umin            v26.4h, v26.4h, v31.4h
.ifc \type,avg
        add             x13, x0, x1
        ld1             {v29.4h}, [x0]
        ld1             {v30.4h}, [x13]
        urhadd          v25.4h, v25.4h, v29.4h
        urhadd          v26.4h, v26.4h, v30.4h
.endif
        st1             {v25.4h}, [x0], x1
        st1             {v26.4h}, [x0], x1
        mov             v16.8b, v18.8b
        mov             v17.8b, v19.8b
        mov             v18.8b, v20.8b
        mov             v19.8b, v21.8b
        mov             v20.8b, v22.8b
        mov             v21.8b, v23.8b
        mov             v22.8b, v24.8b
        subs            x4,  x4,  #2
        b.ne            2b
        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
        ret
endfunc
.endm

do_8tap_4hv put
do_8tap_4hv avg

.macro do_8tap_hv_func type, filter, offset, size, bpp
function ff_vp9_\type\()_\filter\()\size\()_hv_\bpp\()_neon, export=1
        uxtw            x4,  w4
        mvni            v31.8h, #((0xff << (\bpp - 8)) & 0xff), lsl #8
        movrel          x9,  X(ff_vp9_subpel_filters), 256*\offset
        add             x10, x9,  w5, uxtw #4
        add             x11, x9,  w6, uxtw #4
        mov             x5,  #\size
.if \size >= 8
        b               \type\()_8tap_8hv
.else
        b               \type\()_8tap_4hv
.endif
endfunc
.endm

.macro do_8tap_hv_filters size, bpp
do_8tap_hv_func put, regular, 1, \size, \bpp
do_8tap_hv_func avg, regular, 1, \size, \bpp
do_8tap_hv_func put, sharp,   2, \size, \bpp
do_8tap_hv_func avg, sharp,   2, \size, \bpp
do_8tap_hv_func put, smooth,  0, \size, \bpp
do_8tap_hv_func avg, smooth,  0, \size, \bpp
.endm

.macro do_8tap_hv_filters_bpp bpp
do_8tap_hv_filters 64, \bpp
do_8tap_hv_filters 32, \bpp
do_8tap_hv_filters 16, \bpp
do_8tap_hv_filters 8,  \bpp
do_8tap_hv_filters 4,  \bpp
.endm

do_8tap_hv_filters_bpp 10
do_8tap_hv_filters_bpp 12


// =========================================================================
// 10/12-bit Bilinear MC NEON (exact uint16_t: ((16-m)*a + m*b + 8) >> 4)
// Max sum = 16*4095 = 65520 <= 65535; urshr #4 rounds in infinite precision.
// Identical bit-exact output for both 10-bit and 12-bit, zero stack buffer!
// =========================================================================

.macro do_bilin_h type, size
function ff_vp9_\type\()_bilin_\size\()_h_16_neon, export=1
        mov             w7,  #16
        sub             w7,  w7,  w5
        dup             v0.8h, w7                   // 16 - mx
        dup             v1.8h, w5                   // mx
1:
.if \size == 4
        ldr             d2,  [x2]
        ldr             d3,  [x2, #2]
        add             x2,  x2,  x3
        mul             v2.4h, v2.4h, v0.4h
        mla             v2.4h, v3.4h, v1.4h
        urshr           v2.4h, v2.4h, #4
.ifc \type,avg
        ldr             d4,  [x0]
        urhadd          v2.4h, v2.4h, v4.4h
.endif
        str             d2,  [x0]
        add             x0,  x0,  x1
.elseif \size == 8
        ldr             q2,  [x2]
        ldr             q3,  [x2, #2]
        add             x2,  x2,  x3
        mul             v2.8h, v2.8h, v0.8h
        mla             v2.8h, v3.8h, v1.8h
        urshr           v2.8h, v2.8h, #4
.ifc \type,avg
        ldr             q4,  [x0]
        urhadd          v2.8h, v2.8h, v4.8h
.endif
        str             q2,  [x0]
        add             x0,  x0,  x1
.else
        mov             x8,  x0
        mov             x9,  x2
        mov             x10, #(\size / 16)
2:
        ldp             q2,  q4,  [x9]
        ldr             q3,  [x9, #2]
        ldr             q5,  [x9, #18]
        add             x9,  x9,  #32
        mul             v2.8h, v2.8h, v0.8h
        mul             v4.8h, v4.8h, v0.8h
        mla             v2.8h, v3.8h, v1.8h
        mla             v4.8h, v5.8h, v1.8h
        urshr           v2.8h, v2.8h, #4
        urshr           v4.8h, v4.8h, #4
.ifc \type,avg
        ldp             q6,  q7,  [x8]
        urhadd          v2.8h, v2.8h, v6.8h
        urhadd          v4.8h, v4.8h, v7.8h
.endif
        stp             q2,  q4,  [x8], #32
        subs            x10, x10, #1
        b.ne            2b
        add             x0,  x0,  x1
        add             x2,  x2,  x3
.endif
        subs            w4,  w4,  #1
        b.ne            1b
        ret
endfunc
.endm

.macro do_bilin_v type, size
function ff_vp9_\type\()_bilin_\size\()_v_16_neon, export=1
        mov             w7,  #16
        sub             w7,  w7,  w6
        dup             v0.8h, w7                   // 16 - my
        dup             v1.8h, w6                   // my
.if \size == 4
        ldr             d2,  [x2]
        add             x2,  x2,  x3
1:
        ldr             d3,  [x2]
        add             x2,  x2,  x3
        mul             v4.4h, v2.4h, v0.4h
        mla             v4.4h, v3.4h, v1.4h
        urshr           v4.4h, v4.4h, #4
.ifc \type,avg
        ldr             d5,  [x0]
        urhadd          v4.4h, v4.4h, v5.4h
.endif
        str             d4,  [x0]
        add             x0,  x0,  x1
        mov             v2.8b, v3.8b
        subs            w4,  w4,  #1
        b.ne            1b
.elseif \size == 8
        ldr             q2,  [x2]
        add             x2,  x2,  x3
1:
        ldr             q3,  [x2]
        add             x2,  x2,  x3
        mul             v4.8h, v2.8h, v0.8h
        mla             v4.8h, v3.8h, v1.8h
        urshr           v4.8h, v4.8h, #4
.ifc \type,avg
        ldr             q5,  [x0]
        urhadd          v4.8h, v4.8h, v5.8h
.endif
        str             q4,  [x0]
        add             x0,  x0,  x1
        mov             v2.16b, v3.16b
        subs            w4,  w4,  #1
        b.ne            1b
.else
        mov             x10, #(\size / 16)
1:
        mov             x8,  x0
        mov             x9,  x2
        mov             w11, w4
        ldp             q2,  q3,  [x9]
        add             x9,  x9,  x3
2:
        ldp             q4,  q5,  [x9]
        add             x9,  x9,  x3
        mul             v6.8h,  v2.8h, v0.8h
        mul             v7.8h,  v3.8h, v0.8h
        mla             v6.8h,  v4.8h, v1.8h
        mla             v7.8h,  v5.8h, v1.8h
        urshr           v6.8h,  v6.8h, #4
        urshr           v7.8h,  v7.8h, #4
.ifc \type,avg
        ldp             q16, q17, [x8]
        urhadd          v6.8h,  v6.8h, v16.8h
        urhadd          v7.8h,  v7.8h, v17.8h
.endif
        stp             q6,  q7,  [x8]
        add             x8,  x8,  x1
        mov             v2.16b, v4.16b
        mov             v3.16b, v5.16b
        subs            w11, w11, #1
        b.ne            2b
        add             x0,  x0,  #32
        add             x2,  x2,  #32
        subs            x10, x10, #1
        b.ne            1b
.endif
        ret
endfunc
.endm

// Register-fused 2D bilinear HV (zero stack buffer, 1-row register window)
.macro do_bilin_hv type, size
function ff_vp9_\type\()_bilin_\size\()_hv_16_neon, export=1
        mov             w7,  #16
        sub             w8,  w7,  w5
        sub             w9,  w7,  w6
        dup             v0.8h, w8                   // 16 - mx
        dup             v1.8h, w5                   // mx
        dup             v2.8h, w9                   // 16 - my
        dup             v3.8h, w6                   // my
.if \size == 4
        ldr             d4,  [x2]
        ldr             d5,  [x2, #2]
        add             x2,  x2,  x3
        mul             v4.4h, v4.4h, v0.4h
        mla             v4.4h, v5.4h, v1.4h
        urshr           v4.4h, v4.4h, #4            // H(row 0)
1:
        ldr             d6,  [x2]
        ldr             d7,  [x2, #2]
        add             x2,  x2,  x3
        mul             v6.4h, v6.4h, v0.4h
        mla             v6.4h, v7.4h, v1.4h
        urshr           v6.4h, v6.4h, #4            // H(row y+1)
        mul             v16.4h, v4.4h, v2.4h
        mla             v16.4h, v6.4h, v3.4h
        urshr           v16.4h, v16.4h, #4
.ifc \type,avg
        ldr             d17, [x0]
        urhadd          v16.4h, v16.4h, v17.4h
.endif
        str             d16, [x0]
        add             x0,  x0,  x1
        mov             v4.8b, v6.8b
        subs            w4,  w4,  #1
        b.ne            1b
.elseif \size == 8
        ldr             q4,  [x2]
        ldr             q5,  [x2, #2]
        add             x2,  x2,  x3
        mul             v4.8h, v4.8h, v0.8h
        mla             v4.8h, v5.8h, v1.8h
        urshr           v4.8h, v4.8h, #4
1:
        ldr             q6,  [x2]
        ldr             q7,  [x2, #2]
        add             x2,  x2,  x3
        mul             v6.8h, v6.8h, v0.8h
        mla             v6.8h, v7.8h, v1.8h
        urshr           v6.8h, v6.8h, #4
        mul             v16.8h, v4.8h, v2.8h
        mla             v16.8h, v6.8h, v3.8h
        urshr           v16.8h, v16.8h, #4
.ifc \type,avg
        ldr             q17, [x0]
        urhadd          v16.8h, v16.8h, v17.8h
.endif
        str             q16, [x0]
        add             x0,  x0,  x1
        mov             v4.16b, v6.16b
        subs            w4,  w4,  #1
        b.ne            1b
.else
        mov             x10, #(\size / 16)
1:
        mov             x8,  x0
        mov             x9,  x2
        mov             w11, w4
        ldp             q4,  q5,  [x9]
        ldr             q6,  [x9, #2]
        ldr             q7,  [x9, #18]
        add             x9,  x9,  x3
        mul             v4.8h, v4.8h, v0.8h
        mul             v5.8h, v5.8h, v0.8h
        mla             v4.8h, v6.8h, v1.8h
        mla             v5.8h, v7.8h, v1.8h
        urshr           v4.8h, v4.8h, #4
        urshr           v5.8h, v5.8h, #4
2:
        ldp             q6,  q7,  [x9]
        ldr             q16, [x9, #2]
        ldr             q17, [x9, #18]
        add             x9,  x9,  x3
        mul             v6.8h,  v6.8h,  v0.8h
        mul             v7.8h,  v7.8h,  v0.8h
        mla             v6.8h,  v16.8h, v1.8h
        mla             v7.8h,  v17.8h, v1.8h
        urshr           v6.8h,  v6.8h,  #4
        urshr           v7.8h,  v7.8h,  #4
        mul             v18.8h, v4.8h,  v2.8h
        mul             v19.8h, v5.8h,  v2.8h
        mla             v18.8h, v6.8h,  v3.8h
        mla             v19.8h, v7.8h,  v3.8h
        urshr           v18.8h, v18.8h, #4
        urshr           v19.8h, v19.8h, #4
.ifc \type,avg
        ldp             q20, q21, [x8]
        urhadd          v18.8h, v18.8h, v20.8h
        urhadd          v19.8h, v19.8h, v21.8h
.endif
        stp             q18, q19, [x8]
        add             x8,  x8,  x1
        mov             v4.16b, v6.16b
        mov             v5.16b, v7.16b
        subs            w11, w11, #1
        b.ne            2b
        add             x0,  x0,  #32
        add             x2,  x2,  #32
        subs            x10, x10, #1
        b.ne            1b
.endif
        ret
endfunc
.endm

.macro do_bilin_size size
do_bilin_h  put, \size
do_bilin_h  avg, \size
do_bilin_v  put, \size
do_bilin_v  avg, \size
do_bilin_hv put, \size
do_bilin_hv avg, \size
.endm

do_bilin_size 64
do_bilin_size 32
do_bilin_size 16
do_bilin_size 8
do_bilin_size 4
