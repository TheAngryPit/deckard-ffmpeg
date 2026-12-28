/*
 * AArch64 NEON optimizations for transpose filter (8-bit, 16-bit, 32-bit)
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
// void ff_transpose_8x8_8_neon(uint8_t *src, ptrdiff_t src_linesize,
//                              uint8_t *dst, ptrdiff_t dst_linesize)
// ============================================================================
function ff_transpose_8x8_8_neon, export=1
        ld1             {v0.8b}, [x0], x1
        ld1             {v1.8b}, [x0], x1
        ld1             {v2.8b}, [x0], x1
        ld1             {v3.8b}, [x0], x1
        ld1             {v4.8b}, [x0], x1
        ld1             {v5.8b}, [x0], x1
        ld1             {v6.8b}, [x0], x1
        ld1             {v7.8b}, [x0]

        trn1            v16.8b, v0.8b, v1.8b
        trn2            v17.8b, v0.8b, v1.8b
        trn1            v18.8b, v2.8b, v3.8b
        trn2            v19.8b, v2.8b, v3.8b
        trn1            v20.8b, v4.8b, v5.8b
        trn2            v21.8b, v4.8b, v5.8b
        trn1            v22.8b, v6.8b, v7.8b
        trn2            v23.8b, v6.8b, v7.8b

        trn1            v0.4h,  v16.4h, v18.4h
        trn1            v1.4h,  v17.4h, v19.4h
        trn2            v2.4h,  v16.4h, v18.4h
        trn2            v3.4h,  v17.4h, v19.4h
        trn1            v4.4h,  v20.4h, v22.4h
        trn1            v5.4h,  v21.4h, v23.4h
        trn2            v6.4h,  v20.4h, v22.4h
        trn2            v7.4h,  v21.4h, v23.4h

        trn1            v16.2s, v0.2s, v4.2s
        trn1            v17.2s, v1.2s, v5.2s
        trn1            v18.2s, v2.2s, v6.2s
        trn1            v19.2s, v3.2s, v7.2s
        trn2            v20.2s, v0.2s, v4.2s
        trn2            v21.2s, v1.2s, v5.2s
        trn2            v22.2s, v2.2s, v6.2s
        trn2            v23.2s, v3.2s, v7.2s

        st1             {v16.8b}, [x2], x3
        st1             {v17.8b}, [x2], x3
        st1             {v18.8b}, [x2], x3
        st1             {v19.8b}, [x2], x3
        st1             {v20.8b}, [x2], x3
        st1             {v21.8b}, [x2], x3
        st1             {v22.8b}, [x2], x3
        st1             {v23.8b}, [x2]
        ret
endfunc

// ============================================================================
// void ff_transpose_16x16_8_neon(uint8_t *src, ptrdiff_t src_linesize,
//                                uint8_t *dst, ptrdiff_t dst_linesize)
// Full-register 16x16 byte transpose in v0..v31 (zero spills beyond d8..d15).
// ============================================================================
function ff_transpose_16x16_8_neon, export=1
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]

        ld1             {v0.16b},  [x0], x1
        ld1             {v1.16b},  [x0], x1
        ld1             {v2.16b},  [x0], x1
        ld1             {v3.16b},  [x0], x1
        ld1             {v4.16b},  [x0], x1
        ld1             {v5.16b},  [x0], x1
        ld1             {v6.16b},  [x0], x1
        ld1             {v7.16b},  [x0], x1
        ld1             {v8.16b},  [x0], x1
        ld1             {v9.16b},  [x0], x1
        ld1             {v10.16b}, [x0], x1
        ld1             {v11.16b}, [x0], x1
        ld1             {v12.16b}, [x0], x1
        ld1             {v13.16b}, [x0], x1
        ld1             {v14.16b}, [x0], x1
        ld1             {v15.16b}, [x0]

        // Stage 1: 8-bit pairs -> v16..v31
        trn1            v16.16b, v0.16b,  v1.16b
        trn2            v17.16b, v0.16b,  v1.16b
        trn1            v18.16b, v2.16b,  v3.16b
        trn2            v19.16b, v2.16b,  v3.16b
        trn1            v20.16b, v4.16b,  v5.16b
        trn2            v21.16b, v4.16b,  v5.16b
        trn1            v22.16b, v6.16b,  v7.16b
        trn2            v23.16b, v6.16b,  v7.16b
        trn1            v24.16b, v8.16b,  v9.16b
        trn2            v25.16b, v8.16b,  v9.16b
        trn1            v26.16b, v10.16b, v11.16b
        trn2            v27.16b, v10.16b, v11.16b
        trn1            v28.16b, v12.16b, v13.16b
        trn2            v29.16b, v12.16b, v13.16b
        trn1            v30.16b, v14.16b, v15.16b
        trn2            v31.16b, v14.16b, v15.16b

        // Stage 2: 16-bit pairs -> v0..v15 (sorted by col mod 4)
        trn1            v0.8h,  v16.8h, v18.8h
        trn1            v1.8h,  v17.8h, v19.8h
        trn2            v2.8h,  v16.8h, v18.8h
        trn2            v3.8h,  v17.8h, v19.8h
        trn1            v4.8h,  v20.8h, v22.8h
        trn1            v5.8h,  v21.8h, v23.8h
        trn2            v6.8h,  v20.8h, v22.8h
        trn2            v7.8h,  v21.8h, v23.8h
        trn1            v8.8h,  v24.8h, v26.8h
        trn1            v9.8h,  v25.8h, v27.8h
        trn2            v10.8h, v24.8h, v26.8h
        trn2            v11.8h, v25.8h, v27.8h
        trn1            v12.8h, v28.8h, v30.8h
        trn1            v13.8h, v29.8h, v31.8h
        trn2            v14.8h, v28.8h, v30.8h
        trn2            v15.8h, v29.8h, v31.8h

        // Stage 3: 32-bit pairs -> v16..v31
        trn1            v16.4s, v0.4s,  v4.4s
        trn1            v17.4s, v1.4s,  v5.4s
        trn1            v18.4s, v2.4s,  v6.4s
        trn1            v19.4s, v3.4s,  v7.4s
        trn2            v20.4s, v0.4s,  v4.4s
        trn2            v21.4s, v1.4s,  v5.4s
        trn2            v22.4s, v2.4s,  v6.4s
        trn2            v23.4s, v3.4s,  v7.4s
        trn1            v24.4s, v8.4s,  v12.4s
        trn1            v25.4s, v9.4s,  v13.4s
        trn1            v26.4s, v10.4s, v14.4s
        trn1            v27.4s, v11.4s, v15.4s
        trn2            v28.4s, v8.4s,  v12.4s
        trn2            v29.4s, v9.4s,  v13.4s
        trn2            v30.4s, v10.4s, v14.4s
        trn2            v31.4s, v11.4s, v15.4s

        // Stage 4: 64-bit pairs -> v0..v15 (exact columns 0..15)
        trn1            v0.2d,  v16.2d, v24.2d
        trn1            v1.2d,  v17.2d, v25.2d
        trn1            v2.2d,  v18.2d, v26.2d
        trn1            v3.2d,  v19.2d, v27.2d
        trn1            v4.2d,  v20.2d, v28.2d
        trn1            v5.2d,  v21.2d, v29.2d
        trn1            v6.2d,  v22.2d, v30.2d
        trn1            v7.2d,  v23.2d, v31.2d
        trn2            v8.2d,  v16.2d, v24.2d
        trn2            v9.2d,  v17.2d, v25.2d
        trn2            v10.2d, v18.2d, v26.2d
        trn2            v11.2d, v19.2d, v27.2d
        trn2            v12.2d, v20.2d, v28.2d
        trn2            v13.2d, v21.2d, v29.2d
        trn2            v14.2d, v22.2d, v30.2d
        trn2            v15.2d, v23.2d, v31.2d

        st1             {v0.16b},  [x2], x3
        st1             {v1.16b},  [x2], x3
        st1             {v2.16b},  [x2], x3
        st1             {v3.16b},  [x2], x3
        st1             {v4.16b},  [x2], x3
        st1             {v5.16b},  [x2], x3
        st1             {v6.16b},  [x2], x3
        st1             {v7.16b},  [x2], x3
        st1             {v8.16b},  [x2], x3
        st1             {v9.16b},  [x2], x3
        st1             {v10.16b}, [x2], x3
        st1             {v11.16b}, [x2], x3
        st1             {v12.16b}, [x2], x3
        st1             {v13.16b}, [x2], x3
        st1             {v14.16b}, [x2], x3
        st1             {v15.16b}, [x2]

        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
        ret
endfunc

// ============================================================================
// void ff_transpose_8x8_16_neon(uint8_t *src, ptrdiff_t src_linesize,
//                               uint8_t *dst, ptrdiff_t dst_linesize)
// ============================================================================
function ff_transpose_8x8_16_neon, export=1
        ld1             {v0.8h}, [x0], x1
        ld1             {v1.8h}, [x0], x1
        ld1             {v2.8h}, [x0], x1
        ld1             {v3.8h}, [x0], x1
        ld1             {v4.8h}, [x0], x1
        ld1             {v5.8h}, [x0], x1
        ld1             {v6.8h}, [x0], x1
        ld1             {v7.8h}, [x0]

        trn1            v16.8h, v0.8h, v1.8h
        trn2            v17.8h, v0.8h, v1.8h
        trn1            v18.8h, v2.8h, v3.8h
        trn2            v19.8h, v2.8h, v3.8h
        trn1            v20.8h, v4.8h, v5.8h
        trn2            v21.8h, v4.8h, v5.8h
        trn1            v22.8h, v6.8h, v7.8h
        trn2            v23.8h, v6.8h, v7.8h

        trn1            v0.4s,  v16.4s, v18.4s
        trn1            v1.4s,  v17.4s, v19.4s
        trn2            v2.4s,  v16.4s, v18.4s
        trn2            v3.4s,  v17.4s, v19.4s
        trn1            v4.4s,  v20.4s, v22.4s
        trn1            v5.4s,  v21.4s, v23.4s
        trn2            v6.4s,  v20.4s, v22.4s
        trn2            v7.4s,  v21.4s, v23.4s

        trn1            v16.2d, v0.2d, v4.2d
        trn1            v17.2d, v1.2d, v5.2d
        trn1            v18.2d, v2.2d, v6.2d
        trn1            v19.2d, v3.2d, v7.2d
        trn2            v20.2d, v0.2d, v4.2d
        trn2            v21.2d, v1.2d, v5.2d
        trn2            v22.2d, v2.2d, v6.2d
        trn2            v23.2d, v3.2d, v7.2d

        st1             {v16.8h}, [x2], x3
        st1             {v17.8h}, [x2], x3
        st1             {v18.8h}, [x2], x3
        st1             {v19.8h}, [x2], x3
        st1             {v20.8h}, [x2], x3
        st1             {v21.8h}, [x2], x3
        st1             {v22.8h}, [x2], x3
        st1             {v23.8h}, [x2]
        ret
endfunc

// ============================================================================
// void ff_transpose_8x8_32_neon(uint8_t *src, ptrdiff_t src_linesize,
//                               uint8_t *dst, ptrdiff_t dst_linesize)
// Four 4x4 32-bit NEON transposes in caller-saved registers (zero spills).
// ============================================================================
.macro TRANSPOSE_4X4_32 sptr, sstr, dptr, dstr, soff, doff
        add             x4, \sptr, #\soff
        ld1             {v0.4s}, [x4], \sstr
        ld1             {v1.4s}, [x4], \sstr
        ld1             {v2.4s}, [x4], \sstr
        ld1             {v3.4s}, [x4]
        trn1            v4.4s, v0.4s, v1.4s
        trn2            v5.4s, v0.4s, v1.4s
        trn1            v6.4s, v2.4s, v3.4s
        trn2            v7.4s, v2.4s, v3.4s
        trn1            v0.2d, v4.2d, v6.2d
        trn1            v1.2d, v5.2d, v7.2d
        trn2            v2.2d, v4.2d, v6.2d
        trn2            v3.2d, v5.2d, v7.2d
        add             x5, \dptr, #\doff
        st1             {v0.4s}, [x5], \dstr
        st1             {v1.4s}, [x5], \dstr
        st1             {v2.4s}, [x5], \dstr
        st1             {v3.4s}, [x5]
.endm

function ff_transpose_8x8_32_neon, export=1
        add             x6, x0, x1, lsl #2              // src + 4 * src_linesize
        add             x7, x2, x3, lsl #2              // dst + 4 * dst_linesize
        TRANSPOSE_4X4_32 x0, x1, x2, x3,  0,  0
        TRANSPOSE_4X4_32 x0, x1, x7, x3, 16,  0
        TRANSPOSE_4X4_32 x6, x1, x2, x3,  0, 16
        TRANSPOSE_4X4_32 x6, x1, x7, x3, 16, 16
        ret
endfunc
