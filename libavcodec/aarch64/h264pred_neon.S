/*
 * Copyright (c) 2009 Mans Rullgard <mans@mansr.com>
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

.macro ldcol.8  rd,  rs,  rt,  n=8,  hi=0
.if \n >= 8 || \hi == 0
        ld1             {\rd\().b}[0],  [\rs], \rt
        ld1             {\rd\().b}[1],  [\rs], \rt
        ld1             {\rd\().b}[2],  [\rs], \rt
        ld1             {\rd\().b}[3],  [\rs], \rt
.endif
.if \n >= 8 || \hi == 1
        ld1             {\rd\().b}[4],  [\rs], \rt
        ld1             {\rd\().b}[5],  [\rs], \rt
        ld1             {\rd\().b}[6],  [\rs], \rt
        ld1             {\rd\().b}[7],  [\rs], \rt
.endif
.if \n == 16
        ld1             {\rd\().b}[8],  [\rs], \rt
        ld1             {\rd\().b}[9],  [\rs], \rt
        ld1             {\rd\().b}[10], [\rs], \rt
        ld1             {\rd\().b}[11], [\rs], \rt
        ld1             {\rd\().b}[12], [\rs], \rt
        ld1             {\rd\().b}[13], [\rs], \rt
        ld1             {\rd\().b}[14], [\rs], \rt
        ld1             {\rd\().b}[15], [\rs], \rt
.endif
.endm

function ff_pred16x16_128_dc_neon, export=1
        movi            v0.16b,  #128
        b               .L_pred16x16_dc_end
endfunc

function ff_pred16x16_top_dc_neon, export=1
        sub             x2,  x0,  x1
        ld1             {v0.16b},  [x2]
        uaddlv          h0,  v0.16b
        rshrn           v0.8b,  v0.8h,  #4
        dup             v0.16b, v0.b[0]
        b               .L_pred16x16_dc_end
endfunc

function ff_pred16x16_left_dc_neon, export=1
        sub             x2,  x0,  #1
        ldcol.8         v0,  x2,  x1, 16
        uaddlv          h0,  v0.16b
        rshrn           v0.8b,  v0.8h,  #4
        dup             v0.16b, v0.b[0]
        b               .L_pred16x16_dc_end
endfunc

function ff_pred16x16_dc_neon, export=1
        sub             x2,  x0,  x1
        sub             x3,  x0,  #1
        ld1             {v0.16b}, [x2]
        ldcol.8         v1,  x3,  x1, 16
        uaddlv          h0,  v0.16b
        uaddlv          h1,  v1.16b
        add             v0.4h,  v0.4h,  v1.4h
        rshrn           v0.8b,  v0.8h,  #5
        dup             v0.16b, v0.b[0]
.L_pred16x16_dc_end:
        mov             w3,  #8
6:      st1             {v0.16b}, [x0], x1
        subs            w3,  w3,  #1
        st1             {v0.16b}, [x0], x1
        b.ne            6b
        ret
endfunc

function ff_pred16x16_hor_neon, export=1
        sub             x2,  x0,  #1
        mov             w3,  #16
1:      ld1r            {v0.16b}, [x2], x1
        subs            w3,  w3,  #1
        st1             {v0.16b}, [x0], x1
        b.ne            1b
        ret
endfunc

function ff_pred16x16_vert_neon, export=1
        sub             x2,  x0,  x1
        add             x1,  x1,  x1
        ld1             {v0.16b}, [x2], x1
        mov             w3,  #8
1:      subs            w3,  w3,  #1
        st1             {v0.16b}, [x0], x1
        st1             {v0.16b}, [x2], x1
        b.ne            1b
        ret
endfunc

function ff_pred16x16_plane_neon, export=1
        sub             x3,  x0,  x1
        movrel          x4,  p16weight
        add             x2,  x3,  #8
        sub             x3,  x3,  #1
        ld1             {v0.8b},  [x3]
        ld1             {v2.8b},  [x2], x1
        ldcol.8         v1,  x3,  x1
        add             x3,  x3,  x1
        ldcol.8         v3,  x3,  x1
        rev64           v0.8b,  v0.8b
        rev64           v1.8b,  v1.8b
        uaddl           v7.8h,  v2.8b,  v3.8b
        usubl           v2.8h,  v2.8b,  v0.8b
        usubl           v3.8h,  v3.8b,  v1.8b
        ld1             {v0.8h},     [x4]
        mul             v2.8h,  v2.8h,  v0.8h
        mul             v3.8h,  v3.8h,  v0.8h
        addp            v2.8h,  v2.8h,  v3.8h
        addp            v2.8h,  v2.8h,  v2.8h
        addp            v2.4h,  v2.4h,  v2.4h
        sshll           v3.4s,  v2.4h,  #2
        saddw           v2.4s,  v3.4s,  v2.4h
        rshrn           v4.4h,  v2.4s,  #6
        trn2            v5.4h,  v4.4h,  v4.4h
        add             v2.4h,  v4.4h,  v5.4h
        shl             v3.4h,  v2.4h,  #3
        ext             v7.16b, v7.16b, v7.16b, #14
        sub             v3.4h,  v3.4h,  v2.4h   // 7 * (b + c)
        add             v7.4h,  v7.4h,  v0.4h
        shl             v2.4h,  v7.4h,  #4
        sub             v2.4h,  v2.4h,  v3.4h
        shl             v3.4h,  v4.4h,  #4
        ext             v0.16b, v0.16b, v0.16b, #14
        sub             v6.4h,  v5.4h,  v3.4h
        mov             v0.h[0],  wzr
        mul             v0.8h,  v0.8h,  v4.h[0]
        dup             v1.8h,  v2.h[0]
        dup             v2.8h,  v4.h[0]
        dup             v3.8h,  v6.h[0]
        shl             v2.8h,  v2.8h,  #3
        add             v1.8h,  v1.8h,  v0.8h
        add             v3.8h,  v3.8h,  v2.8h
        mov             w3,  #16
1:
        sqshrun         v0.8b,  v1.8h,  #5
        add             v1.8h,  v1.8h,  v2.8h
        sqshrun2        v0.16b, v1.8h,  #5
        add             v1.8h,  v1.8h,  v3.8h
        subs            w3,  w3,  #1
        st1             {v0.16b}, [x0], x1
        b.ne            1b
        ret
endfunc

const   p16weight, align=4
        .short          1,2,3,4,5,6,7,8
endconst
const   p8weight, align=4
        .short          1,2,3,4,1,2,3,4
endconst

function ff_pred8x8_hor_neon, export=1
        sub             x2,  x0,  #1
        mov             w3,  #8
1:      ld1r            {v0.8b},  [x2], x1
        subs            w3,  w3,  #1
        st1             {v0.8b},  [x0], x1
        b.ne            1b
        ret
endfunc

function ff_pred8x8_vert_neon, export=1
        sub             x2,  x0,  x1
        lsl             x1,  x1,  #1
        ld1             {v0.8b},  [x2], x1
        mov             w3,  #4
1:      subs            w3,  w3,  #1
        st1             {v0.8b},  [x0], x1
        st1             {v0.8b},  [x2], x1
        b.ne            1b
        ret
endfunc

function ff_pred8x8_plane_neon, export=1
        sub             x3,  x0,  x1
        movrel          x4,  p8weight
        movrel          x5,  p16weight
        add             x2,  x3,  #4
        sub             x3,  x3,  #1
        ld1             {v0.s}[0],  [x3]
        ld1             {v2.s}[0],  [x2], x1
        ldcol.8         v0,  x3,  x1,  4,  hi=1
        add             x3,  x3,  x1
        ldcol.8         v3,  x3,  x1,  4
        uaddl           v7.8h,  v2.8b,  v3.8b
        rev32           v0.8b,  v0.8b
        trn1            v2.2s,  v2.2s,  v3.2s
        usubl           v2.8h,  v2.8b,  v0.8b
        ld1             {v6.8h},  [x4]
        mul             v2.8h,  v2.8h,  v6.8h
        ld1             {v0.8h},  [x5]
        saddlp          v2.4s,  v2.8h
        addp            v2.4s,  v2.4s,  v2.4s
        shl             v3.4s,  v2.4s,  #4
        add             v2.4s,  v3.4s,  v2.4s
        rshrn           v5.4h,  v2.4s,  #5
        addp            v2.4h,  v5.4h,  v5.4h
        shl             v3.4h,  v2.4h,  #1
        add             v3.4h,  v3.4h,  v2.4h
        rev64           v7.4h,  v7.4h
        add             v7.4h,  v7.4h,  v0.4h
        shl             v2.4h,  v7.4h,  #4
        sub             v2.4h,  v2.4h,  v3.4h
        ext             v0.16b, v0.16b, v0.16b, #14
        mov             v0.h[0],  wzr
        mul             v0.8h,  v0.8h,  v5.h[0]
        dup             v1.8h,  v2.h[0]
        dup             v2.8h,  v5.h[1]
        add             v1.8h,  v1.8h,  v0.8h
        mov             w3,  #8
1:
        sqshrun         v0.8b,  v1.8h,  #5
        subs            w3,  w3,  #1
        add             v1.8h,  v1.8h,  v2.8h
        st1             {v0.8b},  [x0], x1
        b.ne            1b
        ret
endfunc

function ff_pred8x8_128_dc_neon, export=1
        movi            v0.8b,  #128
        movi            v1.8b,  #128
        b               .L_pred8x8_dc_end
endfunc

function ff_pred8x8_top_dc_neon, export=1
        sub             x2,  x0,  x1
        ld1             {v0.8b},  [x2]
        uaddlp          v0.4h,  v0.8b
        addp            v0.4h,  v0.4h,  v0.4h
        zip1            v0.8h,  v0.8h,  v0.8h
        rshrn           v2.8b,  v0.8h,  #2
        zip1            v0.8b,  v2.8b,  v2.8b
        zip1            v1.8b,  v2.8b,  v2.8b
        b               .L_pred8x8_dc_end
endfunc

function ff_pred8x8_left_dc_neon, export=1
        sub             x2,  x0,  #1
        ldcol.8         v0,  x2,  x1
        uaddlp          v0.4h,  v0.8b
        addp            v0.4h,  v0.4h,  v0.4h
        rshrn           v2.8b,  v0.8h,  #2
        dup             v1.8b,  v2.b[1]
        dup             v0.8b,  v2.b[0]
        b               .L_pred8x8_dc_end
endfunc

function ff_pred8x8_dc_neon, export=1
        sub             x2,  x0,  x1
        sub             x3,  x0,  #1
        ld1             {v0.8b}, [x2]
        ldcol.8         v1,  x3,  x1
        uaddlp          v0.4h,  v0.8b
        uaddlp          v1.4h,  v1.8b
        trn1            v2.2s,  v0.2s,  v1.2s
        trn2            v3.2s,  v0.2s,  v1.2s
        addp            v4.4h,  v2.4h,  v3.4h
        addp            v5.4h,  v4.4h,  v4.4h
        rshrn           v6.8b,  v5.8h,  #3
        rshrn           v7.8b,  v4.8h,  #2
        dup             v0.8b,  v6.b[0]
        dup             v2.8b,  v7.b[2]
        dup             v1.8b,  v7.b[3]
        dup             v3.8b,  v6.b[1]
        zip1            v0.2s,  v0.2s,  v2.2s
        zip1            v1.2s,  v1.2s,  v3.2s
.L_pred8x8_dc_end:
        mov             w3,  #4
        add             x2,  x0,  x1,  lsl #2
6:      subs            w3,  w3,  #1
        st1             {v0.8b},  [x0], x1
        st1             {v1.8b},  [x2], x1
        b.ne            6b
        ret
endfunc

function ff_pred8x8_l0t_dc_neon, export=1
        sub             x2,  x0,  x1
        sub             x3,  x0,  #1
        ld1             {v0.8b},  [x2]
        ldcol.8         v1,  x3,  x1,  4
        zip1            v0.4s,  v0.4s,  v1.4s
        uaddlp          v0.8h,  v0.16b
        addp            v0.8h,  v0.8h,  v0.8h
        addp            v1.4h,  v0.4h,  v0.4h
        rshrn           v2.8b,  v0.8h,  #2
        rshrn           v3.8b,  v1.8h,  #3
        dup             v4.8b,  v3.b[0]
        dup             v6.8b,  v2.b[2]
        dup             v5.8b,  v2.b[0]
        zip1            v0.2s,  v4.2s,  v6.2s
        zip1            v1.2s,  v5.2s,  v6.2s
        b               .L_pred8x8_dc_end
endfunc

function ff_pred8x8_l00_dc_neon, export=1
        sub             x2,  x0,  #1
        ldcol.8         v0,  x2,  x1,  4
        uaddlp          v0.4h,  v0.8b
        addp            v0.4h,  v0.4h,  v0.4h
        rshrn           v0.8b,  v0.8h,  #2
        movi            v1.8b,  #128
        dup             v0.8b,  v0.b[0]
        b               .L_pred8x8_dc_end
endfunc

function ff_pred8x8_0lt_dc_neon, export=1
        add             x3,  x0,  x1,  lsl #2
        sub             x2,  x0,  x1
        sub             x3,  x3,  #1
        ld1             {v0.8b},  [x2]
        ldcol.8         v1,  x3,  x1,  4,  hi=1
        zip1            v0.4s,  v0.4s,  v1.4s
        uaddlp          v0.8h,  v0.16b
        addp            v0.8h,  v0.8h,  v0.8h
        addp            v1.4h,  v0.4h,  v0.4h
        rshrn           v2.8b,  v0.8h,  #2
        rshrn           v3.8b,  v1.8h,  #3
        dup             v4.8b,  v2.b[0]
        dup             v5.8b,  v2.b[3]
        dup             v6.8b,  v2.b[2]
        dup             v7.8b,  v3.b[1]
        zip1            v0.2s,  v4.2s,  v6.2s
        zip1            v1.2s,  v5.2s,  v7.2s
        b               .L_pred8x8_dc_end
endfunc

function ff_pred8x8_0l0_dc_neon, export=1
        add             x2,  x0,  x1,  lsl #2
        sub             x2,  x2,  #1
        ldcol.8         v1,  x2,  x1,  4
        uaddlp          v2.4h,  v1.8b
        addp            v2.4h,  v2.4h,  v2.4h
        rshrn           v1.8b,  v2.8h,  #2
        movi            v0.8b,  #128
        dup             v1.8b,  v1.b[0]
        b               .L_pred8x8_dc_end
endfunc

.macro ldcol.16  rd,  rs,  rt,  n=4,  hi=0
.if \n >= 4 && \hi == 0
        ld1             {\rd\().h}[0],  [\rs], \rt
        ld1             {\rd\().h}[1],  [\rs], \rt
        ld1             {\rd\().h}[2],  [\rs], \rt
        ld1             {\rd\().h}[3],  [\rs], \rt
.endif
.if \n == 8 || \hi == 1
        ld1             {\rd\().h}[4],  [\rs], \rt
        ld1             {\rd\().h}[5],  [\rs], \rt
        ld1             {\rd\().h}[6],  [\rs], \rt
        ld1             {\rd\().h}[7],  [\rs], \rt
.endif
.endm

// slower than C
/*
function ff_pred16x16_128_dc_neon_10, export=1
        movi            v0.8h, #2, lsl #8 // 512, 1 << (bit_depth - 1)

        b               .L_pred16x16_dc_10_end
endfunc
*/

function ff_pred16x16_top_dc_neon_10, export=1
        sub             x2,  x0,  x1

        ld1             {v0.8h, v1.8h}, [x2]

        add             v0.8h, v0.8h, v1.8h
        addv            h0, v0.8h

        urshr           v0.4h,  v0.4h,  #4
        dup             v0.8h, v0.h[0]
        b               .L_pred16x16_dc_10_end
endfunc

// slower than C
/*
function ff_pred16x16_left_dc_neon_10, export=1
        sub             x2,  x0,  #2 // access to the "left" column
        ldcol.16        v0,  x2,  x1,  8
        ldcol.16        v1,  x2,  x1,  8 // load "left" column

        add             v0.8h, v0.8h, v1.8h
        addv            h0,  v0.8h

        urshr           v0.4h,  v0.4h,  #4
        dup             v0.8h, v0.h[0]
        b               .L_pred16x16_dc_10_end
endfunc
*/

function ff_pred16x16_dc_neon_10, export=1
        sub             x2,  x0,  x1 // access to the "top" row
        sub             x3,  x0,  #2 // access to the "left" column

        ld1             {v0.8h, v1.8h}, [x2]
        ldcol.16        v2,  x3,  x1,  8
        ldcol.16        v3,  x3,  x1,  8 // load pixels in "top" row and "left" col

        add             v0.8h, v0.8h, v1.8h
        add             v2.8h, v2.8h, v3.8h
        add             v0.8h, v0.8h, v2.8h
        addv            h0, v0.8h

        urshr           v0.4h,  v0.4h,  #5
        dup             v0.8h,  v0.h[0]
.L_pred16x16_dc_10_end:
        mov             v1.16b,  v0.16b
        mov             w3,  #8
6:      st1             {v0.8h, v1.8h}, [x0], x1
        subs            w3,  w3,  #1
        st1             {v0.8h, v1.8h}, [x0], x1
        b.ne            6b
        ret
endfunc

function ff_pred16x16_hor_neon_10, export=1
        sub             x2,  x0,  #2
        add             x3,  x0,  #16

        mov             w4,  #16
1:      ld1r            {v0.8h},  [x2],  x1
        subs            w4,  w4,  #1
        st1             {v0.8h},  [x0],  x1
        st1             {v0.8h},  [x3],  x1
        b.ne            1b
        ret
endfunc

function ff_pred16x16_vert_neon_10, export=1
        sub             x2,  x0,  x1
        add             x1,  x1,  x1

        ld1             {v0.8h, v1.8h},  [x2],  x1

        mov             w3,  #8
1:      subs            w3,  w3,  #1
        st1             {v0.8h, v1.8h},  [x0],  x1
        st1             {v0.8h, v1.8h},  [x2],  x1

        b.ne            1b
        ret
endfunc

function ff_pred16x16_plane_neon_10, export=1
        sub             x3,  x0,  x1
        movrel          x4,  p16weight
        add             x2,  x3,  #16
        sub             x3,  x3,  #2
        ld1             {v0.8h},  [x3]
        ld1             {v2.8h},  [x2], x1
        ldcol.16        v1,  x3,  x1, 8
        add             x3,  x3,  x1
        ldcol.16        v3,  x3,  x1, 8

        rev64           v16.8h,  v0.8h
        rev64           v17.8h,  v1.8h
        ext             v0.16b, v16.16b, v16.16b, #8
        ext             v1.16b, v17.16b, v17.16b, #8

        add             v7.8h,  v2.8h,  v3.8h
        sub             v2.8h,  v2.8h,  v0.8h
        sub             v3.8h,  v3.8h,  v1.8h
        ld1             {v0.8h},     [x4]
        mul             v2.8h,  v2.8h,  v0.8h
        mul             v3.8h,  v3.8h,  v0.8h
        addp            v2.8h,  v2.8h,  v3.8h
        saddlp          v2.4s,  v2.8h
        addp            v2.4s,  v2.4s,  v2.4s
        shl             v3.4s,  v2.4s,  #2
        add             v2.4s,  v3.4s,  v2.4s
        rshrn           v4.4h,  v2.4s,  #6
        trn2            v5.4h,  v4.4h,  v4.4h
        add             v2.4h,  v4.4h,  v5.4h
        shl             v3.4h,  v2.4h,  #3
        ext             v7.16b, v7.16b, v7.16b, #14
        sub             v3.4h,  v3.4h,  v2.4h   // 7 * (b + c)
        add             v7.4h,  v7.4h,  v0.4h
        shl             v2.4h,  v7.4h,  #4
        ssubl           v2.4s,  v2.4h,  v3.4h
        ext             v0.16b, v0.16b, v0.16b, #14
        sxtl            v6.4s,  v5.4h          // c

        mov             v0.h[0],  wzr
        dup             v16.4s, v2.s[0]
        dup             v17.4s, v2.s[0]
        dup             v2.8h,  v4.h[0]        // b
        dup             v3.4s,  v6.s[0]        // c
        sshll           v2.4s,  v2.4h,  #3     // b * 8
        smlal           v16.4s, v0.4h, v4.h[0]
        smlal2          v17.4s, v0.8h, v4.h[0]
        sub             v3.4s,  v3.4s,  v2.4s

        mov             w3,      #16
        mvni            v4.8h,   #0xFC, lsl #8 // 1023 for clipping
1:
        sqshrun         v0.4h,  v16.4s, #5
        sqshrun2        v0.8h,  v17.4s, #5
        add             v16.4s, v16.4s, v2.4s
        add             v17.4s, v17.4s, v2.4s
        sqshrun         v1.4h,  v16.4s, #5
        sqshrun2        v1.8h,  v17.4s, #5
        add             v16.4s, v16.4s, v3.4s
        add             v17.4s, v17.4s, v3.4s

        subs            w3,  w3,  #1

        smin            v0.8h,  v0.8h,  v4.8h
        smin            v1.8h,  v1.8h,  v4.8h

        st1             {v0.8h, v1.8h}, [x0], x1
        b.ne            1b
        ret
endfunc

function ff_pred8x8_hor_neon_10, export=1
        sub             x2,  x0,  #2
        mov             w3,  #8

1:      ld1r            {v0.8h},  [x2], x1
        subs            w3,  w3,  #1
        st1             {v0.8h},  [x0], x1
        b.ne            1b
        ret
endfunc

function ff_pred8x8_vert_neon_10, export=1
        sub             x2,  x0,  x1
        lsl             x1,  x1,  #1

        ld1             {v0.8h},  [x2], x1
        mov             w3,  #4
1:      subs            w3,  w3,  #1
        st1             {v0.8h},  [x0], x1
        st1             {v0.8h},  [x2], x1
        b.ne            1b
        ret
endfunc

function ff_pred8x8_plane_neon_10, export=1
        sub             x3,  x0,  x1
        movrel          x4,  p8weight
        movrel          x5,  p16weight
        add             x2,  x3,  #8
        sub             x3,  x3,  #2
        ld1             {v0.d}[0],  [x3]
        ld1             {v2.d}[0],  [x2], x1
        ldcol.16        v0,  x3,  x1,  hi=1
        add             x3,  x3,  x1
        ldcol.16        v3,  x3,  x1,  4
        add             v7.8h,  v2.8h,  v3.8h
        rev64           v0.8h,  v0.8h
        trn1            v2.2d,  v2.2d,  v3.2d
        sub             v2.8h,  v2.8h,  v0.8h
        ld1             {v6.8h},  [x4]
        mul             v2.8h,  v2.8h,  v6.8h
        ld1             {v0.8h},  [x5]
        saddlp          v2.4s,  v2.8h
        addp            v2.4s,  v2.4s,  v2.4s
        shl             v3.4s,  v2.4s,  #4
        add             v2.4s,  v3.4s,  v2.4s
        rshrn           v5.4h,  v2.4s,  #5
        addp            v2.4h,  v5.4h,  v5.4h
        shl             v3.4h,  v2.4h,  #1
        add             v3.4h,  v3.4h,  v2.4h
        rev64           v7.4h,  v7.4h
        add             v7.4h,  v7.4h,  v0.4h
        shl             v2.4h,  v7.4h,  #4
        ssubl           v2.4s,  v2.4h,  v3.4h
        ext             v0.16b, v0.16b, v0.16b, #14
        mov             v0.h[0],  wzr
        dup             v1.4s,  v2.s[0]
        dup             v2.4s,  v2.s[0]
        dup             v3.8h,  v5.h[1]
        smlal           v1.4s,  v0.4h,  v5.h[0]
        smlal2          v2.4s,  v0.8h,  v5.h[0]
        mov             w3,  #8
        mvni            v4.8h,  #0xFC,  lsl #8 // 1023 for clipping
1:
        sqshrun         v0.4h,  v1.4s,  #5
        sqshrun2        v0.8h,  v2.4s,  #5

        saddw           v1.4s,  v1.4s,  v3.4h
        saddw           v2.4s,  v2.4s,  v3.4h

        subs            w3,  w3,  #1

        smin            v0.8h,  v0.8h,  v4.8h

        st1             {v0.8h},  [x0],  x1
        b.ne            1b
        ret
endfunc

function ff_pred8x8_128_dc_neon_10, export=1
        movi            v0.8h,  #2, lsl #8      // 512, 1 << (bit_depth - 1)
        movi            v1.8h,  #2, lsl #8
        b               .L_pred8x8_dc_10_end
endfunc

function ff_pred8x8_top_dc_neon_10, export=1
        sub             x2,  x0,  x1
        ld1             {v0.8h},  [x2]

        addp            v0.8h,  v0.8h,  v0.8h
        addp            v0.4h,  v0.4h,  v0.4h
        zip1            v0.4h,  v0.4h,  v0.4h
        urshr           v2.4h,  v0.4h,  #2
        zip1            v0.8h,  v2.8h,  v2.8h
        zip1            v1.8h,  v2.8h,  v2.8h
        b               .L_pred8x8_dc_10_end
endfunc

function ff_pred8x8_left_dc_neon_10, export=1
        sub             x2,  x0,  #2
        ldcol.16        v0,  x2,  x1,  8

        addp            v0.8h,  v0.8h,  v0.8h
        addp            v0.4h,  v0.4h,  v0.4h
        urshr           v2.4h,  v0.4h,  #2
        dup             v1.8h,  v2.h[1]
        dup             v0.8h,  v2.h[0]
        b               .L_pred8x8_dc_10_end
endfunc

function ff_pred8x8_dc_neon_10, export=1
        sub             x2,  x0,  x1
        sub             x3,  x0,  #2

        ld1             {v0.8h}, [x2]
        ldcol.16        v1,  x3,  x1, 8

        addp            v0.8h,  v0.8h, v0.8h
        addp            v1.8h,  v1.8h, v1.8h
        trn1            v2.2s,  v0.2s,  v1.2s
        trn2            v3.2s,  v0.2s,  v1.2s
        addp            v4.4h,  v2.4h,  v3.4h
        addp            v5.4h,  v4.4h,  v4.4h
        urshr           v6.4h,  v5.4h,  #3
        urshr           v7.4h,  v4.4h,  #2
        dup             v0.8h,  v6.h[0]
        dup             v2.8h,  v7.h[2]
        dup             v1.8h,  v7.h[3]
        dup             v3.8h,  v6.h[1]
        zip1            v0.2d,  v0.2d,  v2.2d
        zip1            v1.2d,  v1.2d,  v3.2d
.L_pred8x8_dc_10_end:
        mov             w3,  #4
        add             x2,  x0,  x1,  lsl #2

6:      st1             {v0.8h},  [x0], x1
        subs            w3,  w3,  #1
        st1             {v1.8h},  [x2], x1
        b.ne            6b
        ret
endfunc

function ff_pred8x8_l0t_dc_neon_10, export=1
        sub             x2,  x0,  x1
        sub             x3,  x0,  #2

        ld1             {v0.8h},  [x2]
        ldcol.16        v1,  x3,  x1, 4

        addp            v0.8h,  v0.8h,  v0.8h
        addp            v1.4h,  v1.4h,  v1.4h
        addp            v0.4h,  v0.4h,  v0.4h
        addp            v1.4h,  v1.4h,  v1.4h
        add             v1.4h,  v1.4h,  v0.4h

        urshr           v2.4h,  v0.4h,  #2
        urshr           v3.4h,  v1.4h,  #3      // the pred4x4 part

        dup             v4.4h,  v3.h[0]
        dup             v5.4h,  v2.h[0]
        dup             v6.4h,  v2.h[1]

        zip1            v0.2d,  v4.2d,  v6.2d
        zip1            v1.2d,  v5.2d,  v6.2d
        b               .L_pred8x8_dc_10_end
endfunc

function ff_pred8x8_l00_dc_neon_10, export=1
        sub             x2,  x0,  #2

        ldcol.16        v0,  x2,  x1,  4

        addp            v0.4h,  v0.4h,  v0.4h
        addp            v0.4h,  v0.4h,  v0.4h
        urshr           v0.4h,  v0.4h,  #2

        movi            v1.8h,  #2, lsl #8      // 512
        dup             v0.8h,  v0.h[0]
        b               .L_pred8x8_dc_10_end
endfunc

function ff_pred8x8_0lt_dc_neon_10, export=1
        add             x3,  x0,  x1,  lsl #2
        sub             x2,  x0,  x1
        sub             x3,  x3,  #2

        ld1             {v0.8h},  [x2]
        ldcol.16        v1,  x3,  x1,  hi=1

        addp            v0.8h,  v0.8h,  v0.8h
        addp            v1.8h,  v1.8h,  v1.8h
        addp            v0.4h,  v0.4h,  v0.4h
        addp            v1.4h,  v1.4h,  v1.4h
        zip1            v0.2s,  v0.2s,  v1.2s
        add             v1.4h,  v0.4h,  v1.4h

        urshr           v2.4h,  v0.4h,  #2
        urshr           v3.4h,  v1.4h,  #3

        dup             v4.4h,  v2.h[0]
        dup             v5.4h,  v2.h[3]
        dup             v6.4h,  v2.h[1]
        dup             v7.4h,  v3.h[1]

        zip1            v0.2d,  v4.2d,  v6.2d
        zip1            v1.2d,  v5.2d,  v7.2d
        b               .L_pred8x8_dc_10_end
endfunc

function ff_pred8x8_0l0_dc_neon_10, export=1
        add             x2,  x0,  x1,  lsl #2
        sub             x2,  x2,  #2

        ldcol.16        v1,  x2,  x1,  4

        addp            v2.8h,  v1.8h,  v1.8h
        addp            v2.4h,  v2.4h,  v2.4h
        urshr           v1.4h,  v2.4h,  #2

        movi            v0.8h,  #2,  lsl #8     // 512
        dup             v1.8h,  v1.h[0]
        b               .L_pred8x8_dc_10_end
endfunc

/* ============================================================================
 * 4:2:2 Chroma 8x16 Intra Prediction (8-bit & 10-bit)
 * ============================================================================ */

function ff_pred8x16_vert_neon, export=1
        sub             x2, x0, x1
        lsl             x1, x1, #1
        ld1             {v0.8b}, [x2], x1
        mov             w3, #8
1:      subs            w3, w3, #1
        st1             {v0.8b}, [x0], x1
        st1             {v0.8b}, [x2], x1
        b.ne            1b
        ret
endfunc

function ff_pred8x16_hor_neon, export=1
        sub             x2, x0, #1
        mov             w3, #8
1:      ld1r            {v0.8b}, [x2], x1
        ld1r            {v1.8b}, [x2], x1
        subs            w3, w3, #1
        st1             {v0.8b}, [x0], x1
        st1             {v1.8b}, [x0], x1
        b.ne            1b
        ret
endfunc

function ff_pred8x16_128_dc_neon, export=1
        movi            v0.8b, #128
        movi            v1.8b, #128
        movi            v2.8b, #128
        movi            v3.8b, #128
        b               .L_pred8x16_dc_end
endfunc

function ff_pred8x16_top_dc_neon, export=1
        sub             x2, x0, x1
        ld1             {v0.8b}, [x2]
        uaddlp          v0.4h, v0.8b
        addp            v0.4h, v0.4h, v0.4h
        urshr           v0.4h, v0.4h, #2
        dup             v4.8b, v0.b[0]
        dup             v5.8b, v0.b[2]
        zip1            v0.2s, v4.2s, v5.2s
        mov             v1.8b, v0.8b
        mov             v2.8b, v0.8b
        mov             v3.8b, v0.8b
        b               .L_pred8x16_dc_end
endfunc

function ff_pred8x16_left_dc_neon, export=1
        sub             x2, x0, #1
        ldcol.8         v4, x2, x1, 16
        uaddlp          v4.8h, v4.16b
        addp            v4.8h, v4.8h, v4.8h     // [l0, l1, l2, l3, l0, l1, l2, l3]
        urshr           v4.4h, v4.4h, #2
        dup             v0.8b, v4.b[0]
        dup             v1.8b, v4.b[2]
        dup             v2.8b, v4.b[4]
        dup             v3.8b, v4.b[6]
        b               .L_pred8x16_dc_end
endfunc

function ff_pred8x16_dc_neon, export=1
        sub             x2, x0, x1
        sub             x3, x0, #1
        ld1             {v0.8b}, [x2]
        ldcol.8         v1, x3, x1, 16
        uaddlp          v0.4h, v0.8b
        addp            v0.4h, v0.4h, v0.4h     // [t0, t1, t0, t1]
        uaddlp          v1.8h, v1.16b
        addp            v1.8h, v1.8h, v1.8h     // [l0, l1, l2, l3, ...]
        dup             v2.4h, v0.h[1]          // [t1, t1, t1, t1]
        ins             v2.h[0], v0.h[0]        // [t0, t1, t1, t1]
        add             v2.4h, v2.4h, v1.4h     // [t0+l0, t1+l1, t1+l2, t1+l3]
        urshr           v2.4h, v2.4h, #3        // both[0..3]
        urshr           v1.4h, v1.4h, #2        // l_only[0..3]
        urshr           v0.4h, v0.4h, #2        // t_only[0..1]
        dup             v4.8b, v1.b[6]          // l_only[3]
        dup             v5.8b, v2.b[6]          // both[3]
        zip1            v3.2s, v4.2s, v5.2s     // group 3
        dup             v4.8b, v1.b[4]          // l_only[2]
        dup             v5.8b, v2.b[4]          // both[2]
        zip1            v6.2s, v4.2s, v5.2s     // group 2 -> v6
        dup             v4.8b, v2.b[0]          // both[0]
        dup             v5.8b, v0.b[2]          // t_only[1]
        zip1            v0.2s, v4.2s, v5.2s     // group 0
        dup             v4.8b, v1.b[2]          // l_only[1]
        dup             v5.8b, v2.b[2]          // both[1]
        zip1            v1.2s, v4.2s, v5.2s     // group 1
        mov             v2.8b, v6.8b
.L_pred8x16_dc_end:
        add             x2, x0, x1, lsl #2
        add             x3, x0, x1, lsl #3
        add             x4, x3, x1, lsl #2
        mov             w5, #4
6:      st1             {v0.8b}, [x0], x1
        st1             {v1.8b}, [x2], x1
        st1             {v2.8b}, [x3], x1
        st1             {v3.8b}, [x4], x1
        subs            w5, w5, #1
        b.ne            6b
        ret
endfunc

function ff_pred8x16_plane_neon, export=1
        sub             x3, x0, x1
        movrel          x4, p16weight
        add             x2, x3, #4
        sub             x3, x3, #1
        ld1             {v0.s}[0], [x3]         // top[-1..2]
        ld1             {v2.s}[0], [x2]         // top[4..7]
        ldcol.8         v1, x3, x1, 8           // left[-1..6]
        add             x3, x3, x1              // skip left[7]
        ldcol.8         v3, x3, x1, 8           // left[8..15]
        rev32           v0.8b, v0.8b            // [top[2], top[1], top[0], top[-1]]
        rev64           v1.8b, v1.8b            // [left[6]..left[-1]]
        ld1             {v6.8h}, [x4]           // [1,2,3,4,5,6,7,8]
        usubl           v4.8h, v2.8b, v0.8b     // H diffs in lanes 0..3
        usubl           v5.8h, v3.8b, v1.8b     // V diffs in lanes 0..7
        mul             v4.4h, v4.4h, v6.4h
        mul             v5.8h, v5.8h, v6.8h
        saddlp          v4.2s, v4.4h
        addp            v4.2s, v4.2s, v4.2s     // s[0] = H_raw
        saddlp          v5.4s, v5.8h
        addp            v5.4s, v5.4s, v5.4s
        addp            v5.2s, v5.2s, v5.2s     // s[0] = V_raw
        fmov            w5, s4                  // H_raw
        fmov            w6, s5                  // V_raw
        add             w5, w5, w5, lsl #4      // 17*H_raw
        add             w5, w5, #16
        asr             w5, w5, #5              // H
        add             w6, w6, w6, lsl #2      // 5*V_raw
        add             w6, w6, #32
        asr             w6, w6, #6              // V
        umov            w7, v2.b[3]             // top[7]
        umov            w8, v3.b[7]             // left[15]
        add             w7, w7, w8
        add             w7, w7, #1
        lsl             w7, w7, #4              // 16*(top[7]+left[15]+1)
        lsl             w8, w6, #3
        sub             w8, w8, w6              // 7*V
        add             w9, w5, w5, lsl #1      // 3*H
        sub             w7, w7, w8
        sub             w7, w7, w9              // a
        ext             v6.16b, v6.16b, v6.16b, #14
        mov             v6.h[0], wzr            // [0,1,2,3,4,5,6,7]
        dup             v1.8h, w7               // a
        dup             v2.8h, w6               // V
        dup             v3.8h, w5               // H
        mla             v1.8h, v6.8h, v3.8h     // a + i*H
        mov             w3, #16
1:      sqshrun         v0.8b, v1.8h, #5
        add             v1.8h, v1.8h, v2.8h
        subs            w3, w3, #1
        st1             {v0.8b}, [x0], x1
        b.ne            1b
        ret
endfunc

function ff_pred8x16_vert_neon_10, export=1
        sub             x2, x0, x1
        lsl             x1, x1, #1
        ld1             {v0.8h}, [x2], x1
        mov             w3, #8
1:      subs            w3, w3, #1
        st1             {v0.8h}, [x0], x1
        st1             {v0.8h}, [x2], x1
        b.ne            1b
        ret
endfunc

function ff_pred8x16_hor_neon_10, export=1
        sub             x2, x0, #2
        mov             w3, #8
1:      ld1r            {v0.8h}, [x2], x1
        ld1r            {v1.8h}, [x2], x1
        subs            w3, w3, #1
        st1             {v0.8h}, [x0], x1
        st1             {v1.8h}, [x0], x1
        b.ne            1b
        ret
endfunc

function ff_pred8x16_128_dc_neon_10, export=1
        movi            v0.8h, #2, lsl #8
        movi            v1.8h, #2, lsl #8
        movi            v2.8h, #2, lsl #8
        movi            v3.8h, #2, lsl #8
        b               .L_pred8x16_dc_10_end
endfunc

function ff_pred8x16_top_dc_neon_10, export=1
        sub             x2, x0, x1
        ld1             {v0.8h}, [x2]
        addp            v0.8h, v0.8h, v0.8h
        addp            v0.4h, v0.4h, v0.4h
        urshr           v0.4h, v0.4h, #2
        dup             v4.4h, v0.h[0]
        dup             v5.4h, v0.h[1]
        zip1            v0.2d, v4.2d, v5.2d
        mov             v1.16b, v0.16b
        mov             v2.16b, v0.16b
        mov             v3.16b, v0.16b
        b               .L_pred8x16_dc_10_end
endfunc

function ff_pred8x16_left_dc_neon_10, export=1
        sub             x2, x0, #2
        ldcol.16        v4, x2, x1, 8
        ldcol.16        v5, x2, x1, 8
        addp            v4.8h, v4.8h, v5.8h     // [l0a, l0b, l1a, l1b, l2a, l2b, l3a, l3b]
        addp            v4.8h, v4.8h, v4.8h     // [l0, l1, l2, l3, l0, l1, l2, l3]
        urshr           v4.4h, v4.4h, #2
        dup             v0.8h, v4.h[0]
        dup             v1.8h, v4.h[1]
        dup             v2.8h, v4.h[2]
        dup             v3.8h, v4.h[3]
        b               .L_pred8x16_dc_10_end
endfunc

function ff_pred8x16_dc_neon_10, export=1
        sub             x2, x0, x1
        sub             x3, x0, #2
        ld1             {v0.8h}, [x2]
        ldcol.16        v1, x3, x1, 8
        ldcol.16        v2, x3, x1, 8
        addp            v0.8h, v0.8h, v0.8h
        addp            v0.4h, v0.4h, v0.4h     // [t0, t1, t0, t1]
        addp            v1.8h, v1.8h, v2.8h
        addp            v1.8h, v1.8h, v1.8h     // [l0, l1, l2, l3, ...]
        dup             v2.4h, v0.h[1]          // [t1, t1, t1, t1]
        ins             v2.h[0], v0.h[0]        // [t0, t1, t1, t1]
        add             v2.4h, v2.4h, v1.4h     // [t0+l0, t1+l1, t1+l2, t1+l3]
        urshr           v2.4h, v2.4h, #3        // both[0..3]
        urshr           v1.4h, v1.4h, #2        // l_only[0..3]
        urshr           v0.4h, v0.4h, #2        // t_only[0..1]
        dup             v4.4h, v1.h[3]
        dup             v5.4h, v2.h[3]
        zip1            v3.2d, v4.2d, v5.2d     // group 3
        dup             v4.4h, v1.h[2]
        dup             v5.4h, v2.h[2]
        zip1            v6.2d, v4.2d, v5.2d     // group 2
        dup             v4.4h, v2.h[0]
        dup             v5.4h, v0.h[1]
        zip1            v0.2d, v4.2d, v5.2d     // group 0
        dup             v4.4h, v1.h[1]
        dup             v5.4h, v2.h[1]
        zip1            v1.2d, v4.2d, v5.2d     // group 1
        mov             v2.16b, v6.16b
.L_pred8x16_dc_10_end:
        add             x2, x0, x1, lsl #2
        add             x3, x0, x1, lsl #3
        add             x4, x3, x1, lsl #2
        mov             w5, #4
6:      st1             {v0.8h}, [x0], x1
        st1             {v1.8h}, [x2], x1
        st1             {v2.8h}, [x3], x1
        st1             {v3.8h}, [x4], x1
        subs            w5, w5, #1
        b.ne            6b
        ret
endfunc

function ff_pred8x16_plane_neon_10, export=1
        sub             x3, x0, x1
        movrel          x4, p16weight
        add             x2, x3, #8
        sub             x3, x3, #2
        ld1             {v0.d}[0], [x3]         // top[-1..2]
        ld1             {v2.d}[0], [x2]         // top[4..7]
        ldcol.16        v1, x3, x1, 8           // left[-1..6]
        add             x3, x3, x1              // skip left[7]
        ldcol.16        v3, x3, x1, 8           // left[8..15]
        rev64           v0.4h, v0.4h            // [top[2], top[1], top[0], top[-1]]
        rev64           v16.8h, v1.8h
        ext             v1.16b, v16.16b, v16.16b, #8 // [left[6]..left[-1]]
        ld1             {v6.8h}, [x4]           // [1,2,3,4,5,6,7,8]
        sub             v4.4h, v2.4h, v0.4h
        sub             v5.8h, v3.8h, v1.8h
        mul             v4.4h, v4.4h, v6.4h
        mul             v5.8h, v5.8h, v6.8h
        saddlp          v4.2s, v4.4h
        addp            v4.2s, v4.2s, v4.2s
        saddlp          v5.4s, v5.8h
        addp            v5.4s, v5.4s, v5.4s
        addp            v5.2s, v5.2s, v5.2s
        fmov            w5, s4                  // H_raw
        fmov            w6, s5                  // V_raw
        add             w5, w5, w5, lsl #4      // 17*H_raw
        add             w5, w5, #16
        asr             w5, w5, #5              // H
        add             w6, w6, w6, lsl #2      // 5*V_raw
        add             w6, w6, #32
        asr             w6, w6, #6              // V
        umov            w7, v2.h[3]             // top[7]
        umov            w8, v3.h[7]             // left[15]
        add             w7, w7, w8
        add             w7, w7, #1
        lsl             w7, w7, #4              // 16*(top[7]+left[15]+1)
        lsl             w8, w6, #3
        sub             w8, w8, w6              // 7*V
        add             w9, w5, w5, lsl #1      // 3*H
        sub             w7, w7, w8
        sub             w7, w7, w9              // a
        ext             v6.16b, v6.16b, v6.16b, #14
        mov             v6.h[0], wzr            // [0,1,2,3,4,5,6,7]
        dup             v1.4s, w7               // a (lo 4)
        dup             v2.4s, w7               // a (hi 4)
        dup             v3.4s, w6               // V
        fmov            s7, w5                  // v7.h[0] = H
        smlal           v1.4s, v6.4h, v7.h[0]
        smlal2          v2.4s, v6.8h, v7.h[0]
        mvni            v4.8h, #0xFC, lsl #8    // 1023
        mov             w3, #16
1:      sqshrun         v0.4h, v1.4s, #5
        sqshrun2        v0.8h, v2.4s, #5
        add             v1.4s, v1.4s, v3.4s
        add             v2.4s, v2.4s, v3.4s
        subs            w3, w3, #1
        umin            v0.8h, v0.8h, v4.8h
        st1             {v0.8h}, [x0], x1
        b.ne            1b
        ret
endfunc

/* ============================================================================
 * 4x4 Luma Intra Prediction (8-bit & 10-bit)
 * void ff_pred4x4_*_neon[_10](uint8_t *src, const uint8_t *topright, ptrdiff_t stride)
 * ============================================================================ */

function ff_pred4x4_dc_neon, export=1
        sub             x3, x0, x2
        ldr             s0, [x3]                // t0..t3
        sub             x4, x0, #1
        ldcol.8         v1, x4, x2, 4           // l0..l3
        ins             v0.s[1], v1.s[0]        // [t0..t3, l0..l3]
        uaddlv          h0, v0.8b
        urshr           v0.4h, v0.4h, #3
        dup             v0.8b, v0.b[0]
        add             x3, x0, x2, lsl #1
        str             s0, [x0]
        str             s0, [x0, x2]
        str             s0, [x3]
        str             s0, [x3, x2]
        ret
endfunc

function ff_pred4x4_down_left_neon, export=1
        sub             x3, x0, x2
        ldr             s0, [x3]                // t0..t3
        ldr             s1, [x1]                // t4..t7
        ins             v0.s[1], v1.s[0]        // [t0..t7]
        dup             v3.8b, v0.b[7]
        ext             v1.8b, v0.8b, v3.8b, #1 // [t1..t7, t7]
        ext             v2.8b, v0.8b, v3.8b, #2 // [t2..t7, t7, t7]
        uhadd           v0.8b, v0.8b, v2.8b
        urhadd          v0.8b, v0.8b, v1.8b     // r[0..6]
        ext             v1.8b, v0.8b, v0.8b, #1
        ext             v2.8b, v0.8b, v0.8b, #2
        ext             v3.8b, v0.8b, v0.8b, #3
        add             x3, x0, x2, lsl #1
        str             s0, [x0]
        str             s1, [x0, x2]
        str             s2, [x3]
        str             s3, [x3, x2]
        ret
endfunc

function ff_pred4x4_down_right_neon, export=1
        sub             x3, x0, x2              // row -1
        sub             x4, x3, #1              // lt
        ldr             s1, [x3]                // t0..t3
        ld1             {v0.b}[15], [x4], x2    // lt
        ld1             {v0.b}[14], [x4], x2    // l0
        ld1             {v0.b}[13], [x4], x2    // l1
        ld1             {v0.b}[12], [x4], x2    // l2
        ld1             {v0.b}[11], [x4]        // l3
        ext             v2.16b, v0.16b, v1.16b, #11 // [l3,l2,l1,l0,lt,t0,t1,t2,t3]
        ext             v3.16b, v0.16b, v1.16b, #12 // [l2,l1,l0,lt,t0,t1,t2,t3]
        ext             v4.16b, v0.16b, v1.16b, #13 // [l1,l0,lt,t0,t1,t2,t3]
        uhadd           v2.8b, v2.8b, v4.8b
        urhadd          v2.8b, v2.8b, v3.8b     // r[0..6]
        ext             v3.8b, v2.8b, v2.8b, #1
        ext             v4.8b, v2.8b, v2.8b, #2
        ext             v5.8b, v2.8b, v2.8b, #3
        add             x3, x0, x2, lsl #1
        str             s5, [x0]
        str             s4, [x0, x2]
        str             s3, [x3]
        str             s2, [x3, x2]
        ret
endfunc

function ff_pred4x4_vertical_left_neon, export=1
        sub             x3, x0, x2
        ldr             s0, [x3]                // t0..t3
        ldr             s1, [x1]                // t4..t7
        ins             v0.s[1], v1.s[0]        // [t0..t7]
        ext             v1.8b, v0.8b, v0.8b, #1 // [t1..t7, _]
        ext             v2.8b, v0.8b, v0.8b, #2 // [t2..t7, _, _]
        urhadd          v3.8b, v0.8b, v1.8b     // a[0..6]
        uhadd           v0.8b, v0.8b, v2.8b
        urhadd          v0.8b, v0.8b, v1.8b     // b[0..5]
        ext             v4.8b, v3.8b, v3.8b, #1 // row 2 = a[1..4]
        ext             v5.8b, v0.8b, v0.8b, #1 // row 3 = b[1..4]
        add             x3, x0, x2, lsl #1
        str             s3, [x0]
        str             s0, [x0, x2]
        str             s4, [x3]
        str             s5, [x3, x2]
        ret
endfunc

function ff_pred4x4_vertical_right_neon, export=1
        sub             x3, x0, x2
        sub             x4, x3, #1
        ldr             s1, [x3]                // t0..t3
        ld1             {v0.b}[15], [x4], x2    // lt
        ld1             {v0.b}[14], [x4], x2    // l0
        ld1             {v0.b}[13], [x4], x2    // l1
        ld1             {v0.b}[12], [x4]        // l2
        ext             v2.16b, v0.16b, v1.16b, #12 // [l2,l1,l0,lt,t0,t1,t2,t3]
        ext             v3.8b, v2.8b, v2.8b, #1 // [l1,l0,lt,t0,t1,t2,t3,_]
        ext             v4.8b, v2.8b, v2.8b, #2 // [l0,lt,t0,t1,t2,t3,_,_]
        urhadd          v5.8b, v2.8b, v3.8b     // a: a[3..6] = row 0
        uhadd           v2.8b, v2.8b, v4.8b
        urhadd          v2.8b, v2.8b, v3.8b     // b[0..5]
        ext             v6.8b, v5.8b, v5.8b, #3 // row 0 = a[3..6]
        ext             v7.8b, v2.8b, v2.8b, #2 // row 1 = b[2..5]
        dup             v4.8b, v2.b[1]
        ext             v3.8b, v4.8b, v6.8b, #7 // [b[1], a[3], a[4], a[5]]
        dup             v4.8b, v2.b[0]
        ext             v4.8b, v4.8b, v7.8b, #7 // [b[0], b[2], b[3], b[4]]
        add             x3, x0, x2, lsl #1
        str             s6, [x0]
        str             s7, [x0, x2]
        str             s3, [x3]
        str             s4, [x3, x2]
        ret
endfunc

function ff_pred4x4_horizontal_down_neon, export=1
        sub             x3, x0, x2
        sub             x4, x3, #1
        ldr             s1, [x3]                // t0..t3
        ld1             {v0.b}[15], [x4], x2    // lt
        ld1             {v0.b}[14], [x4], x2    // l0
        ld1             {v0.b}[13], [x4], x2    // l1
        ld1             {v0.b}[12], [x4], x2    // l2
        ld1             {v0.b}[11], [x4]        // l3
        ext             v2.16b, v0.16b, v1.16b, #11 // [l3,l2,l1,l0,lt,t0,t1,t2]
        ext             v3.8b, v2.8b, v2.8b, #1
        ext             v4.8b, v2.8b, v2.8b, #2
        urhadd          v5.8b, v2.8b, v3.8b     // a[0..3]
        uhadd           v2.8b, v2.8b, v4.8b
        urhadd          v2.8b, v2.8b, v3.8b     // b[0..5]
        zip1            v6.8b, v5.8b, v2.8b     // z[0..7] = [a0,b0,a1,b1,a2,b2,a3,b3]
        ext             v5.8b, v2.8b, v2.8b, #4 // [b4, b5, ...]
        ext             v7.8b, v6.8b, v5.8b, #6 // [a3, b3, b4, b5] = row 0
        ext             v3.8b, v6.8b, v6.8b, #4 // z[4..7] = row 1
        ext             v4.8b, v6.8b, v6.8b, #2 // z[2..5] = row 2
        add             x3, x0, x2, lsl #1
        str             s7, [x0]
        str             s3, [x0, x2]
        str             s4, [x3]
        str             s6, [x3, x2]
        ret
endfunc

function ff_pred4x4_horizontal_up_neon, export=1
        sub             x4, x0, #1
        ldcol.8         v0, x4, x2, 4           // l0..l3
        dup             v3.8b, v0.b[3]          // l3 x8
        ins             v0.s[1], v3.s[0]        // [l0,l1,l2,l3,l3,l3,l3,l3]
        ext             v1.8b, v0.8b, v3.8b, #1 // [l1,l2,l3,l3,l3,l3,l3,l3]
        ext             v2.8b, v0.8b, v3.8b, #2 // [l2,l3,l3,l3,l3,l3,l3,l3]
        urhadd          v4.8b, v0.8b, v1.8b     // a
        uhadd           v0.8b, v0.8b, v2.8b
        urhadd          v0.8b, v0.8b, v1.8b     // b
        zip1            v5.8b, v4.8b, v0.8b     // [a0,b0,a1,b1,a2,b2,l3,l3]
        ext             v6.8b, v5.8b, v5.8b, #2 // row 1
        ext             v7.8b, v5.8b, v5.8b, #4 // row 2
        add             x3, x0, x2, lsl #1
        str             s5, [x0]
        str             s6, [x0, x2]
        str             s7, [x3]
        str             s3, [x3, x2]
        ret
endfunc

function ff_pred4x4_dc_neon_10, export=1
        sub             x3, x0, x2
        ldr             d0, [x3]                // t0..t3
        sub             x4, x0, #2
        ldcol.16        v1, x4, x2, 4           // l0..l3
        ins             v0.d[1], v1.d[0]        // [t0..t3, l0..l3]
        uaddlv          s0, v0.8h
        urshr           v0.2s, v0.2s, #3
        dup             v0.4h, v0.h[0]
        add             x3, x0, x2, lsl #1
        str             d0, [x0]
        str             d0, [x0, x2]
        str             d0, [x3]
        str             d0, [x3, x2]
        ret
endfunc

function ff_pred4x4_down_left_neon_10, export=1
        sub             x3, x0, x2
        ldr             d0, [x3]                // t0..t3
        ldr             d1, [x1]                // t4..t7
        ins             v0.d[1], v1.d[0]        // [t0..t7]
        dup             v3.8h, v0.h[7]
        ext             v1.16b, v0.16b, v3.16b, #2 // [t1..t7, t7]
        ext             v2.16b, v0.16b, v3.16b, #4 // [t2..t7, t7, t7]
        uhadd           v0.8h, v0.8h, v2.8h
        urhadd          v0.8h, v0.8h, v1.8h     // r[0..6]
        ext             v1.16b, v0.16b, v0.16b, #2
        ext             v2.16b, v0.16b, v0.16b, #4
        ext             v3.16b, v0.16b, v0.16b, #6
        add             x3, x0, x2, lsl #1
        str             d0, [x0]
        str             d1, [x0, x2]
        str             d2, [x3]
        str             d3, [x3, x2]
        ret
endfunc

function ff_pred4x4_down_right_neon_10, export=1
        sub             x3, x0, x2
        sub             x4, x3, #2
        ldr             d1, [x3]                // t0..t3
        ld1             {v0.h}[7], [x4], x2     // lt
        ld1             {v0.h}[6], [x4], x2     // l0
        ld1             {v0.h}[5], [x4], x2     // l1
        ld1             {v0.h}[4], [x4], x2     // l2
        ld1             {v0.h}[3], [x4]         // l3
        ext             v2.16b, v0.16b, v1.16b, #6  // [l3,l2,l1,l0,lt,t0,t1,t2]
        ext             v3.16b, v0.16b, v1.16b, #8  // [l2,l1,l0,lt,t0,t1,t2,t3]
        ext             v4.16b, v0.16b, v1.16b, #10 // [l1,l0,lt,t0,t1,t2,t3,_]
        uhadd           v2.8h, v2.8h, v4.8h
        urhadd          v2.8h, v2.8h, v3.8h     // r[0..6]
        ext             v3.16b, v2.16b, v2.16b, #2
        ext             v4.16b, v2.16b, v2.16b, #4
        ext             v5.16b, v2.16b, v2.16b, #6
        add             x3, x0, x2, lsl #1
        str             d5, [x0]
        str             d4, [x0, x2]
        str             d3, [x3]
        str             d2, [x3, x2]
        ret
endfunc

function ff_pred4x4_vertical_left_neon_10, export=1
        sub             x3, x0, x2
        ldr             d0, [x3]                // t0..t3
        ldr             d1, [x1]                // t4..t7
        ins             v0.d[1], v1.d[0]        // [t0..t7]
        ext             v1.16b, v0.16b, v0.16b, #2
        ext             v2.16b, v0.16b, v0.16b, #4
        urhadd          v3.8h, v0.8h, v1.8h     // a[0..6]
        uhadd           v0.8h, v0.8h, v2.8h
        urhadd          v0.8h, v0.8h, v1.8h     // b[0..5]
        ext             v4.16b, v3.16b, v3.16b, #2
        ext             v5.16b, v0.16b, v0.16b, #2
        add             x3, x0, x2, lsl #1
        str             d3, [x0]
        str             d0, [x0, x2]
        str             d4, [x3]
        str             d5, [x3, x2]
        ret
endfunc

function ff_pred4x4_vertical_right_neon_10, export=1
        sub             x3, x0, x2
        sub             x4, x3, #2
        ldr             d1, [x3]                // t0..t3
        ld1             {v0.h}[7], [x4], x2     // lt
        ld1             {v0.h}[6], [x4], x2     // l0
        ld1             {v0.h}[5], [x4], x2     // l1
        ld1             {v0.h}[4], [x4]         // l2
        ext             v2.16b, v0.16b, v1.16b, #8  // [l2,l1,l0,lt,t0,t1,t2,t3]
        ext             v3.16b, v2.16b, v2.16b, #2
        ext             v4.16b, v2.16b, v2.16b, #4
        urhadd          v5.8h, v2.8h, v3.8h     // a
        uhadd           v2.8h, v2.8h, v4.8h
        urhadd          v2.8h, v2.8h, v3.8h     // b[0..5]
        ext             v6.16b, v5.16b, v5.16b, #6  // row 0 = a[3..6]
        ext             v7.16b, v2.16b, v2.16b, #4  // row 1 = b[2..5]
        dup             v4.8h, v2.h[1]
        ext             v3.16b, v4.16b, v6.16b, #14 // [b[1], a[3], a[4], a[5]]
        dup             v4.8h, v2.h[0]
        ext             v4.16b, v4.16b, v7.16b, #14 // [b[0], b[2], b[3], b[4]]
        add             x3, x0, x2, lsl #1
        str             d6, [x0]
        str             d7, [x0, x2]
        str             d3, [x3]
        str             d4, [x3, x2]
        ret
endfunc

function ff_pred4x4_horizontal_down_neon_10, export=1
        sub             x3, x0, x2
        sub             x4, x3, #2
        ldr             d1, [x3]                // t0..t3
        ld1             {v0.h}[7], [x4], x2     // lt
        ld1             {v0.h}[6], [x4], x2     // l0
        ld1             {v0.h}[5], [x4], x2     // l1
        ld1             {v0.h}[4], [x4], x2     // l2
        ld1             {v0.h}[3], [x4]         // l3
        ext             v2.16b, v0.16b, v1.16b, #6  // [l3,l2,l1,l0,lt,t0,t1,t2]
        ext             v3.16b, v2.16b, v2.16b, #2
        ext             v4.16b, v2.16b, v2.16b, #4
        urhadd          v5.8h, v2.8h, v3.8h     // a[0..3]
        uhadd           v2.8h, v2.8h, v4.8h
        urhadd          v2.8h, v2.8h, v3.8h     // b[0..5]
        zip1            v6.8h, v5.8h, v2.8h     // z[0..7] = [a0,b0,a1,b1,a2,b2,a3,b3]
        ext             v5.16b, v2.16b, v2.16b, #8  // [b4, b5, ...]
        ext             v7.16b, v6.16b, v5.16b, #12 // [a3, b3, b4, b5] = row 0
        ext             v3.16b, v6.16b, v6.16b, #8  // row 1
        ext             v4.16b, v6.16b, v6.16b, #4  // row 2
        add             x3, x0, x2, lsl #1
        str             d7, [x0]
        str             d3, [x0, x2]
        str             d4, [x3]
        str             d6, [x3, x2]
        ret
endfunc

function ff_pred4x4_horizontal_up_neon_10, export=1
        sub             x4, x0, #2
        ldcol.16        v0, x4, x2, 4           // l0..l3
        dup             v3.8h, v0.h[3]          // l3 x8
        ins             v0.d[1], v3.d[0]        // [l0,l1,l2,l3,l3,l3,l3,l3]
        ext             v1.16b, v0.16b, v3.16b, #2
        ext             v2.16b, v0.16b, v3.16b, #4
        urhadd          v4.8h, v0.8h, v1.8h     // a
        uhadd           v0.8h, v0.8h, v2.8h
        urhadd          v0.8h, v0.8h, v1.8h     // b
        zip1            v5.8h, v4.8h, v0.8h     // [a0,b0,a1,b1,a2,b2,l3,l3]
        ext             v6.16b, v5.16b, v5.16b, #4
        ext             v7.16b, v5.16b, v5.16b, #8
        add             x3, x0, x2, lsl #1
        str             d5, [x0]
        str             d6, [x0, x2]
        str             d7, [x3]
        str             d3, [x3, x2]
        ret
endfunc

/* ============================================================================
 * 8x8 Luma Intra Prediction (pred8x8l — 8-bit & 10-bit)
 * void ff_pred8x8l_*_neon[_10](uint8_t *src, int has_topleft, int has_topright, ptrdiff_t stride)
 * ============================================================================ */

// Load filtered t0..t7 into \dst.8b (8-bit). Clobbers x4, x5, v16..v19.
.macro pred8x8l_load_top_8 dst
        sub             x4, x0, x3
        ldr             d16, [x4]               // raw t0..t7
        dup             v17.8b, v16.b[0]        // default left = t0
        cbz             w1, 101f
        sub             x5, x4, #1
        ld1             {v17.b}[7], [x5]
101:
        ext             v17.8b, v17.8b, v16.8b, #7 // [lt_or_t0, t0..t6]
        dup             v18.8b, v16.b[7]        // default right = t7
        cbz             w2, 102f
        add             x5, x4, #8
        ld1             {v18.b}[0], [x5]
102:
        ext             v18.8b, v16.8b, v18.8b, #1 // [t1..t7, t8_or_t7]
        uhadd           \dst\().8b, v17.8b, v18.8b
        urhadd          \dst\().8b, \dst\().8b, v16.8b
.endm

// Load filtered t8..t15 into \dst.8b (8-bit). Assumes x4 = src - stride, d16 = raw t0..t7.
.macro pred8x8l_load_tr_8 dst
        dup             \dst\().8b, v16.b[7]    // fallback: raw t7
        cbz             w2, 103f
        add             x5, x4, #8
        ldr             d17, [x5]               // raw t8..t15
        ext             v18.8b, v16.8b, v17.8b, #7 // [t7, t8..t14]
        dup             v19.8b, v17.b[7]
        ext             v19.8b, v17.8b, v19.8b, #1 // [t9..t15, t15]
        uhadd           \dst\().8b, v18.8b, v19.8b
        urhadd          \dst\().8b, \dst\().8b, v17.8b
103:
.endm

// Load filtered l0..l7 into \dst.8b (8-bit). Also leaves raw l0..l7 in d20, raw lt in w6 (if w1!=0).
.macro pred8x8l_load_left_8 dst
        sub             x4, x0, #1
        ldcol.8         v20, x4, x3, 8          // raw l0..l7
        dup             v17.8b, v20.b[0]
        cbz             w1, 104f
        sub             x5, x0, x3
        sub             x5, x5, #1
        ld1             {v17.b}[7], [x5]
104:
        ext             v17.8b, v17.8b, v20.8b, #7 // [lt_or_l0, l0..l6]
        dup             v18.8b, v20.b[7]
        ext             v18.8b, v20.8b, v18.8b, #1 // [l1..l7, l7]
        uhadd           \dst\().8b, v17.8b, v18.8b
        urhadd          \dst\().8b, \dst\().8b, v20.8b
.endm

// Load filtered t0..t7 into \dst.8h (10-bit). Leaves x4 = src - stride, q16 = raw t0..t7.
.macro pred8x8l_load_top_10 dst
        sub             x4, x0, x3
        ldr             q16, [x4]               // raw t0..t7
        dup             v17.8h, v16.h[0]
        cbz             w1, 201f
        sub             x5, x4, #2
        ld1             {v17.h}[7], [x5]
201:
        ext             v17.16b, v17.16b, v16.16b, #14 // [lt_or_t0, t0..t6]
        dup             v18.8h, v16.h[7]
        cbz             w2, 202f
        add             x5, x4, #16
        ld1             {v18.h}[0], [x5]
202:
        ext             v18.16b, v16.16b, v18.16b, #2  // [t1..t7, t8_or_t7]
        uhadd           \dst\().8h, v17.8h, v18.8h
        urhadd          \dst\().8h, \dst\().8h, v16.8h
.endm

// Load filtered t8..t15 into \dst.8h (10-bit). Assumes x4 = src - stride, q16 = raw t0..t7.
.macro pred8x8l_load_tr_10 dst
        dup             \dst\().8h, v16.h[7]    // fallback: raw t7
        cbz             w2, 203f
        add             x5, x4, #16
        ldr             q17, [x5]               // raw t8..t15
        ext             v18.16b, v16.16b, v17.16b, #14 // [t7, t8..t14]
        dup             v19.8h, v17.h[7]
        ext             v19.16b, v17.16b, v19.16b, #2  // [t9..t15, t15]
        uhadd           \dst\().8h, v18.8h, v19.8h
        urhadd          \dst\().8h, \dst\().8h, v17.8h
203:
.endm

// Load filtered l0..l7 into \dst.8h (10-bit). Leaves q20 = raw l0..l7.
.macro pred8x8l_load_left_10 dst
        sub             x4, x0, #2
        ldcol.16        v20, x4, x3, 8          // raw l0..l7
        dup             v17.8h, v20.h[0]
        cbz             w1, 204f
        sub             x5, x0, x3
        sub             x5, x5, #2
        ld1             {v17.h}[7], [x5]
204:
        ext             v17.16b, v17.16b, v20.16b, #14 // [lt_or_l0, l0..l6]
        dup             v18.8h, v20.h[7]
        ext             v18.16b, v20.16b, v18.16b, #2  // [l1..l7, l7]
        uhadd           \dst\().8h, v17.8h, v18.8h
        urhadd          \dst\().8h, \dst\().8h, v20.8h
.endm

// Store 8 rows of 8 bytes (v0..v7.8b) at [x0] with stride x3
.macro st8x8_8
        add             x4, x0, x3, lsl #1
        add             x5, x0, x3, lsl #2
        add             x6, x5, x3, lsl #1
        str             d0, [x0]
        str             d1, [x0, x3]
        str             d2, [x4]
        str             d3, [x4, x3]
        str             d4, [x5]
        str             d5, [x5, x3]
        str             d6, [x6]
        str             d7, [x6, x3]
.endm

// Store 8 rows of 8 halfwords (v0..v7.8h) at [x0] with stride x3
.macro st8x8_10
        add             x4, x0, x3, lsl #1
        add             x5, x0, x3, lsl #2
        add             x6, x5, x3, lsl #1
        str             q0, [x0]
        str             q1, [x0, x3]
        str             q2, [x4]
        str             q3, [x4, x3]
        str             q4, [x5]
        str             q5, [x5, x3]
        str             q6, [x6]
        str             q7, [x6, x3]
.endm

function ff_pred8x8l_vertical_neon, export=1
        pred8x8l_load_top_8 v0
        add             x4, x0, x3, lsl #1
        add             x5, x0, x3, lsl #2
        add             x6, x5, x3, lsl #1
        str             d0, [x0]
        str             d0, [x0, x3]
        str             d0, [x4]
        str             d0, [x4, x3]
        str             d0, [x5]
        str             d0, [x5, x3]
        str             d0, [x6]
        str             d0, [x6, x3]
        ret
endfunc

function ff_pred8x8l_horizontal_neon, export=1
        pred8x8l_load_left_8 v16
        dup             v0.8b, v16.b[0]
        dup             v1.8b, v16.b[1]
        dup             v2.8b, v16.b[2]
        dup             v3.8b, v16.b[3]
        dup             v4.8b, v16.b[4]
        dup             v5.8b, v16.b[5]
        dup             v6.8b, v16.b[6]
        dup             v7.8b, v16.b[7]
        st8x8_8
        ret
endfunc

function ff_pred8x8l_dc_neon, export=1
        pred8x8l_load_top_8 v0
        pred8x8l_load_left_8 v1
        ins             v0.d[1], v1.d[0]
        uaddlv          h0, v0.16b
        urshr           v0.4h, v0.4h, #4
        dup             v0.8b, v0.b[0]
        add             x4, x0, x3, lsl #1
        add             x5, x0, x3, lsl #2
        add             x6, x5, x3, lsl #1
        str             d0, [x0]
        str             d0, [x0, x3]
        str             d0, [x4]
        str             d0, [x4, x3]
        str             d0, [x5]
        str             d0, [x5, x3]
        str             d0, [x6]
        str             d0, [x6, x3]
        ret
endfunc

function ff_pred8x8l_top_dc_neon, export=1
        pred8x8l_load_top_8 v0
        uaddlv          h0, v0.8b
        urshr           v0.4h, v0.4h, #3
        dup             v0.8b, v0.b[0]
        add             x4, x0, x3, lsl #1
        add             x5, x0, x3, lsl #2
        add             x6, x5, x3, lsl #1
        str             d0, [x0]
        str             d0, [x0, x3]
        str             d0, [x4]
        str             d0, [x4, x3]
        str             d0, [x5]
        str             d0, [x5, x3]
        str             d0, [x6]
        str             d0, [x6, x3]
        ret
endfunc

function ff_pred8x8l_left_dc_neon, export=1
        pred8x8l_load_left_8 v0
        uaddlv          h0, v0.8b
        urshr           v0.4h, v0.4h, #3
        dup             v0.8b, v0.b[0]
        add             x4, x0, x3, lsl #1
        add             x5, x0, x3, lsl #2
        add             x6, x5, x3, lsl #1
        str             d0, [x0]
        str             d0, [x0, x3]
        str             d0, [x4]
        str             d0, [x4, x3]
        str             d0, [x5]
        str             d0, [x5, x3]
        str             d0, [x6]
        str             d0, [x6, x3]
        ret
endfunc

function ff_pred8x8l_down_left_neon, export=1
        pred8x8l_load_top_8 v0
        pred8x8l_load_tr_8  v1
        ins             v0.d[1], v1.d[0]        // T[0..15]
        dup             v3.16b, v0.b[15]
        ext             v1.16b, v0.16b, v3.16b, #1 // T1
        ext             v2.16b, v0.16b, v3.16b, #2 // T2
        uhadd           v0.16b, v0.16b, v2.16b
        urhadd          v0.16b, v0.16b, v1.16b  // R[0..14]
        ext             v1.16b, v0.16b, v0.16b, #1
        ext             v2.16b, v0.16b, v0.16b, #2
        ext             v3.16b, v0.16b, v0.16b, #3
        ext             v4.16b, v0.16b, v0.16b, #4
        ext             v5.16b, v0.16b, v0.16b, #5
        ext             v6.16b, v0.16b, v0.16b, #6
        ext             v7.16b, v0.16b, v0.16b, #7
        st8x8_8
        ret
endfunc

function ff_pred8x8l_down_right_neon, export=1
        pred8x8l_load_top_8 v21                 // t0..t7 (raw t0 in v16.b[0])
        umov            w7, v16.b[0]            // raw t0
        pred8x8l_load_left_8 v22                // l0..l7 (raw l0 in v20.b[0])
        umov            w8, v20.b[0]            // raw l0
        sub             x5, x0, x3
        ldrb            w9, [x5, #-1]           // raw lt
        add             w7, w7, w8
        add             w7, w7, w9, lsl #1
        add             w7, w7, #2
        lsr             w7, w7, #2              // filtered lt
        rev64           v22.8b, v22.8b          // [l7..l0]
        mov             v23.b[15], w7
        ext             v24.16b, v23.16b, v21.16b, #15 // [lt, t0..t7] (9 bytes)
        mov             v25.8b, v22.8b
        ins             v25.d[1], v24.d[0]      // V0 = [l7..l0, lt, t0..t6] (16B)
        dup             v23.16b, v21.b[7]       // t7
        ext             v26.16b, v25.16b, v23.16b, #1 // V1 = [l6..l0, lt, t0..t7]
        ext             v27.16b, v25.16b, v23.16b, #2 // V2 = [l5..l0, lt, t0..t7, t7]
        uhadd           v25.16b, v25.16b, v27.16b
        urhadd          v25.16b, v25.16b, v26.16b // R[0..14]
        ext             v0.16b, v25.16b, v25.16b, #7
        ext             v1.16b, v25.16b, v25.16b, #6
        ext             v2.16b, v25.16b, v25.16b, #5
        ext             v3.16b, v25.16b, v25.16b, #4
        ext             v4.16b, v25.16b, v25.16b, #3
        ext             v5.16b, v25.16b, v25.16b, #2
        ext             v6.16b, v25.16b, v25.16b, #1
        mov             v7.8b, v25.8b
        st8x8_8
        ret
endfunc

function ff_pred8x8l_vertical_left_neon, export=1
        pred8x8l_load_top_8 v0
        pred8x8l_load_tr_8  v1
        ins             v0.d[1], v1.d[0]        // T[0..15]
        ext             v1.16b, v0.16b, v0.16b, #1
        ext             v2.16b, v0.16b, v0.16b, #2
        urhadd          v22.16b, v0.16b, v1.16b // A[0..14]
        uhadd           v23.16b, v0.16b, v2.16b
        urhadd          v23.16b, v23.16b, v1.16b // B[0..13]
        mov             v0.8b, v22.8b
        mov             v1.8b, v23.8b
        ext             v2.16b, v22.16b, v22.16b, #1
        ext             v3.16b, v23.16b, v23.16b, #1
        ext             v4.16b, v22.16b, v22.16b, #2
        ext             v5.16b, v23.16b, v23.16b, #2
        ext             v6.16b, v22.16b, v22.16b, #3
        ext             v7.16b, v23.16b, v23.16b, #3
        st8x8_8
        ret
endfunc

function ff_pred8x8l_vertical_right_neon, export=1
        pred8x8l_load_top_8 v21
        umov            w7, v16.b[0]
        pred8x8l_load_left_8 v22
        umov            w8, v20.b[0]
        sub             x5, x0, x3
        ldrb            w9, [x5, #-1]
        add             w7, w7, w8
        add             w7, w7, w9, lsl #1
        add             w7, w7, #2
        lsr             w7, w7, #2              // filtered lt
        rev64           v22.8b, v22.8b          // [l7, l6, l5, l4, l3, l2, l1, l0]
        mov             v23.b[0], w7
        ext             v22.8b, v22.8b, v23.8b, #1 // [l6, l5, l4, l3, l2, l1, l0, lt]
        ins             v22.d[1], v21.d[0]      // V0 = [l6..l0, lt, t0..t7]
        ext             v23.16b, v22.16b, v22.16b, #1
        ext             v24.16b, v22.16b, v22.16b, #2
        urhadd          v25.16b, v22.16b, v23.16b // A: A[7..14]
        uhadd           v26.16b, v22.16b, v24.16b
        urhadd          v26.16b, v26.16b, v23.16b // B: B[0..13]
        // Even rows: [B[1], B[3], B[5], A[7..14]]
        ext             v28.16b, v25.16b, v25.16b, #7 // [A7..A14, ...]
        mov             v29.b[13], v26.b[1]
        mov             v29.b[14], v26.b[3]
        mov             v29.b[15], v26.b[5]
        ext             v29.16b, v29.16b, v28.16b, #13 // [B1, B3, B5, A7..A14]
        // Odd rows: [B[0], B[2], B[4], B[6..13]]
        ext             v28.16b, v26.16b, v26.16b, #6  // [B6..B13, ...]
        mov             v30.b[13], v26.b[0]
        mov             v30.b[14], v26.b[2]
        mov             v30.b[15], v26.b[4]
        ext             v30.16b, v30.16b, v28.16b, #13 // [B0, B2, B4, B6..B13]
        ext             v0.16b, v29.16b, v29.16b, #3
        ext             v1.16b, v30.16b, v30.16b, #3
        ext             v2.16b, v29.16b, v29.16b, #2
        ext             v3.16b, v30.16b, v30.16b, #2
        ext             v4.16b, v29.16b, v29.16b, #1
        ext             v5.16b, v30.16b, v30.16b, #1
        mov             v6.8b, v29.8b
        mov             v7.8b, v30.8b
        st8x8_8
        ret
endfunc

function ff_pred8x8l_horizontal_down_neon, export=1
        pred8x8l_load_top_8 v21
        umov            w7, v16.b[0]
        pred8x8l_load_left_8 v22
        umov            w8, v20.b[0]
        sub             x5, x0, x3
        ldrb            w9, [x5, #-1]
        add             w7, w7, w8
        add             w7, w7, w9, lsl #1
        add             w7, w7, #2
        lsr             w7, w7, #2              // filtered lt
        rev64           v22.8b, v22.8b          // [l7..l0]
        mov             v23.b[15], w7
        ext             v23.16b, v23.16b, v21.16b, #15 // [lt, t0..t6, t7]
        ins             v22.d[1], v23.d[0]      // V0 = [l7..l0, lt, t0..t6]
        ext             v24.16b, v22.16b, v22.16b, #1
        ext             v25.16b, v22.16b, v22.16b, #2
        urhadd          v26.16b, v22.16b, v24.16b // A[0..7]
        uhadd           v27.16b, v22.16b, v25.16b
        urhadd          v27.16b, v27.16b, v24.16b // B[0..13]
        zip1            v28.16b, v26.16b, v27.16b // Z[0..15] = [A0,B0..A7,B7]
        ext             v29.16b, v27.16b, v27.16b, #8 // [B8..B13, ...]
        ext             v30.16b, v28.16b, v29.16b, #8 // [A4,B4,A5,B5,A6,B6,A7,B7, B8..B13, ...]
        mov             v7.8b, v28.8b
        ext             v6.16b, v28.16b, v28.16b, #2
        ext             v5.16b, v28.16b, v28.16b, #4
        ext             v4.16b, v28.16b, v28.16b, #6
        mov             v3.8b, v30.8b
        ext             v2.16b, v30.16b, v30.16b, #2
        ext             v1.16b, v30.16b, v30.16b, #4
        ext             v0.16b, v30.16b, v30.16b, #6
        st8x8_8
        ret
endfunc

function ff_pred8x8l_horizontal_up_neon, export=1
        pred8x8l_load_left_8 v21                // [l0..l7]
        dup             v7.8b, v21.b[7]         // l7 x8
        ext             v22.8b, v21.8b, v7.8b, #1
        ext             v23.8b, v21.8b, v7.8b, #2
        urhadd          v24.8b, v21.8b, v22.8b  // A[0..7]
        uhadd           v25.8b, v21.8b, v23.8b
        urhadd          v25.8b, v25.8b, v22.8b  // B[0..7]
        zip1            v0.16b, v24.16b, v25.16b // Z[0..15] = [A0,B0..A6,B6,l7,l7]
        ext             v1.16b, v0.16b, v0.16b, #2
        ext             v2.16b, v0.16b, v0.16b, #4
        ext             v3.16b, v0.16b, v0.16b, #6
        ext             v4.16b, v0.16b, v0.16b, #8
        dup             v26.16b, v21.b[7]
        ext             v5.16b, v0.16b, v26.16b, #10
        ext             v6.16b, v0.16b, v26.16b, #12
        st8x8_8
        ret
endfunc

/* --- 10-bit pred8x8l --- */

function ff_pred8x8l_vertical_neon_10, export=1
        pred8x8l_load_top_10 v0
        add             x4, x0, x3, lsl #1
        add             x5, x0, x3, lsl #2
        add             x6, x5, x3, lsl #1
        str             q0, [x0]
        str             q0, [x0, x3]
        str             q0, [x4]
        str             q0, [x4, x3]
        str             q0, [x5]
        str             q0, [x5, x3]
        str             q0, [x6]
        str             q0, [x6, x3]
        ret
endfunc

function ff_pred8x8l_horizontal_neon_10, export=1
        pred8x8l_load_left_10 v16
        dup             v0.8h, v16.h[0]
        dup             v1.8h, v16.h[1]
        dup             v2.8h, v16.h[2]
        dup             v3.8h, v16.h[3]
        dup             v4.8h, v16.h[4]
        dup             v5.8h, v16.h[5]
        dup             v6.8h, v16.h[6]
        dup             v7.8h, v16.h[7]
        st8x8_10
        ret
endfunc

function ff_pred8x8l_dc_neon_10, export=1
        pred8x8l_load_top_10 v0
        pred8x8l_load_left_10 v1
        uaddlv          s0, v0.8h
        uaddlv          s1, v1.8h
        add             v0.2s, v0.2s, v1.2s
        urshr           v0.2s, v0.2s, #4
        dup             v0.8h, v0.h[0]
        add             x4, x0, x3, lsl #1
        add             x5, x0, x3, lsl #2
        add             x6, x5, x3, lsl #1
        str             q0, [x0]
        str             q0, [x0, x3]
        str             q0, [x4]
        str             q0, [x4, x3]
        str             q0, [x5]
        str             q0, [x5, x3]
        str             q0, [x6]
        str             q0, [x6, x3]
        ret
endfunc

function ff_pred8x8l_top_dc_neon_10, export=1
        pred8x8l_load_top_10 v0
        uaddlv          s0, v0.8h
        urshr           v0.2s, v0.2s, #3
        dup             v0.8h, v0.h[0]
        add             x4, x0, x3, lsl #1
        add             x5, x0, x3, lsl #2
        add             x6, x5, x3, lsl #1
        str             q0, [x0]
        str             q0, [x0, x3]
        str             q0, [x4]
        str             q0, [x4, x3]
        str             q0, [x5]
        str             q0, [x5, x3]
        str             q0, [x6]
        str             q0, [x6, x3]
        ret
endfunc

function ff_pred8x8l_left_dc_neon_10, export=1
        pred8x8l_load_left_10 v0
        uaddlv          s0, v0.8h
        urshr           v0.2s, v0.2s, #3
        dup             v0.8h, v0.h[0]
        add             x4, x0, x3, lsl #1
        add             x5, x0, x3, lsl #2
        add             x6, x5, x3, lsl #1
        str             q0, [x0]
        str             q0, [x0, x3]
        str             q0, [x4]
        str             q0, [x4, x3]
        str             q0, [x5]
        str             q0, [x5, x3]
        str             q0, [x6]
        str             q0, [x6, x3]
        ret
endfunc

function ff_pred8x8l_128_dc_neon_10, export=1
        movi            v0.8h, #2, lsl #8
        add             x4, x0, x3, lsl #1
        add             x5, x0, x3, lsl #2
        add             x6, x5, x3, lsl #1
        str             q0, [x0]
        str             q0, [x0, x3]
        str             q0, [x4]
        str             q0, [x4, x3]
        str             q0, [x5]
        str             q0, [x5, x3]
        str             q0, [x6]
        str             q0, [x6, x3]
        ret
endfunc

function ff_pred8x8l_down_left_neon_10, export=1
        pred8x8l_load_top_10 v21                // t0..t7
        pred8x8l_load_tr_10  v22                // t8..t15
        dup             v23.8h, v22.h[7]        // t15 x8
        ext             v24.16b, v21.16b, v22.16b, #2  // t1..t8
        ext             v25.16b, v21.16b, v22.16b, #4  // t2..t9
        ext             v26.16b, v22.16b, v23.16b, #2  // t9..t15, t15
        ext             v27.16b, v22.16b, v23.16b, #4  // t10..t15, t15, t15
        uhadd           v0.8h, v21.8h, v25.8h
        urhadd          v0.8h, v0.8h, v24.8h    // R[0..7]
        uhadd           v28.8h, v22.8h, v27.8h
        urhadd          v28.8h, v28.8h, v26.8h  // R[8..14]
        ext             v1.16b, v0.16b, v28.16b, #2
        ext             v2.16b, v0.16b, v28.16b, #4
        ext             v3.16b, v0.16b, v28.16b, #6
        ext             v4.16b, v0.16b, v28.16b, #8
        ext             v5.16b, v0.16b, v28.16b, #10
        ext             v6.16b, v0.16b, v28.16b, #12
        ext             v7.16b, v0.16b, v28.16b, #14
        st8x8_10
        ret
endfunc

function ff_pred8x8l_down_right_neon_10, export=1
        pred8x8l_load_top_10 v21                // t0..t7
        umov            w7, v16.h[0]            // raw t0
        pred8x8l_load_left_10 v22               // l0..l7
        umov            w8, v20.h[0]            // raw l0
        sub             x5, x0, x3
        ldrh            w9, [x5, #-2]           // raw lt
        add             w7, w7, w8
        add             w7, w7, w9, lsl #1
        add             w7, w7, #2
        lsr             w7, w7, #2              // filtered lt
        rev64           v23.8h, v22.8h
        ext             v22.16b, v23.16b, v23.16b, #8 // [l7..l0]
        mov             v23.h[7], w7
        ext             v24.16b, v23.16b, v21.16b, #14 // [lt, t0..t6]
        // Low 8 = V0_lo = [l7..l0], High 8 = V0_hi = [lt, t0..t6], extra = t7
        dup             v23.8h, v21.h[7]        // t7
        ext             v25.16b, v22.16b, v24.16b, #2  // V1_lo = [l6..l0, lt]
        ext             v26.16b, v22.16b, v24.16b, #4  // V2_lo = [l5..l0, lt, t0]
        ext             v27.16b, v24.16b, v23.16b, #2  // V1_hi = [t0..t7]
        ext             v28.16b, v24.16b, v23.16b, #4  // V2_hi = [t1..t7, t7]
        uhadd           v7.8h, v22.8h, v26.8h
        urhadd          v7.8h, v7.8h, v25.8h    // R[0..7]
        uhadd           v29.8h, v24.8h, v28.8h
        urhadd          v29.8h, v29.8h, v27.8h  // R[8..14]
        ext             v6.16b, v7.16b, v29.16b, #2
        ext             v5.16b, v7.16b, v29.16b, #4
        ext             v4.16b, v7.16b, v29.16b, #6
        ext             v3.16b, v7.16b, v29.16b, #8
        ext             v2.16b, v7.16b, v29.16b, #10
        ext             v1.16b, v7.16b, v29.16b, #12
        ext             v0.16b, v7.16b, v29.16b, #14
        st8x8_10
        ret
endfunc

function ff_pred8x8l_vertical_left_neon_10, export=1
        pred8x8l_load_top_10 v21                // t0..t7
        pred8x8l_load_tr_10  v22                // t8..t15
        ext             v23.16b, v21.16b, v22.16b, #2  // t1..t8
        ext             v24.16b, v21.16b, v22.16b, #4  // t2..t9
        ext             v25.16b, v22.16b, v22.16b, #2  // t9..t15, _
        ext             v26.16b, v22.16b, v22.16b, #4  // t10..t15, _, _
        urhadd          v0.8h, v21.8h, v23.8h   // A[0..7]
        urhadd          v27.8h, v22.8h, v25.8h  // A[8..14]
        uhadd           v1.8h, v21.8h, v24.8h
        urhadd          v1.8h, v1.8h, v23.8h    // B[0..7]
        uhadd           v28.8h, v22.8h, v26.8h
        urhadd          v28.8h, v28.8h, v25.8h  // B[8..13]
        ext             v2.16b, v0.16b, v27.16b, #2
        ext             v3.16b, v1.16b, v28.16b, #2
        ext             v4.16b, v0.16b, v27.16b, #4
        ext             v5.16b, v1.16b, v28.16b, #4
        ext             v6.16b, v0.16b, v27.16b, #6
        ext             v7.16b, v1.16b, v28.16b, #6
        st8x8_10
        ret
endfunc

function ff_pred8x8l_vertical_right_neon_10, export=1
        pred8x8l_load_top_10 v21                // t0..t7
        umov            w7, v16.h[0]
        pred8x8l_load_left_10 v22               // l0..l7
        umov            w8, v20.h[0]
        sub             x5, x0, x3
        ldrh            w9, [x5, #-2]
        add             w7, w7, w8
        add             w7, w7, w9, lsl #1
        add             w7, w7, #2
        lsr             w7, w7, #2              // filtered lt
        rev64           v23.8h, v22.8h
        ext             v22.16b, v23.16b, v23.16b, #8  // [l7..l0]
        mov             v23.h[0], w7
        ext             v22.16b, v22.16b, v23.16b, #2  // V0_lo = [l6..l0, lt], V0_hi = v21 = [t0..t7]
        ext             v24.16b, v22.16b, v21.16b, #2  // V1_lo = [l5..l0, lt, t0]
        ext             v25.16b, v22.16b, v21.16b, #4  // V2_lo = [l4..l0, lt, t0, t1]
        ext             v26.16b, v21.16b, v21.16b, #2  // V1_hi = [t1..t7, _]
        ext             v27.16b, v21.16b, v21.16b, #4  // V2_hi = [t2..t7, _, _]
        // A[7..14] = urhadd([lt, t0..t6], [t0..t7])!
        ext             v28.16b, v22.16b, v21.16b, #14 // [lt, t0..t6]
        urhadd          v0.8h, v28.8h, v21.8h   // Row 0 = A[7..14]!
        // B[0..7] = lowpass(V0_lo, V1_lo, V2_lo)
        uhadd           v29.8h, v22.8h, v25.8h
        urhadd          v29.8h, v29.8h, v24.8h  // B[0..7]
        // B[6..13] = lowpass([l0, lt, t0..t5], [lt, t0..t6], [t0..t7])!
        ext             v30.16b, v22.16b, v21.16b, #12 // [l0, lt, t0..t5]
        uhadd           v1.8h, v30.8h, v21.8h
        urhadd          v1.8h, v1.8h, v28.8h    // Row 1 = B[6..13]!
        // Prefix [B1, B3, B5] at v24.h[5,6,7], [B0, B2, B4] at v25.h[5,6,7]
        mov             v24.h[5], v29.h[1]
        mov             v24.h[6], v29.h[3]
        mov             v24.h[7], v29.h[5]
        mov             v25.h[5], v29.h[0]
        mov             v25.h[6], v29.h[2]
        mov             v25.h[7], v29.h[4]
        ext             v2.16b, v24.16b, v0.16b, #14
        ext             v3.16b, v25.16b, v1.16b, #14
        ext             v4.16b, v24.16b, v0.16b, #12
        ext             v5.16b, v25.16b, v1.16b, #12
        ext             v6.16b, v24.16b, v0.16b, #10
        ext             v7.16b, v25.16b, v1.16b, #10
        st8x8_10
        ret
endfunc

function ff_pred8x8l_horizontal_down_neon_10, export=1
        pred8x8l_load_top_10 v21                // t0..t7
        umov            w7, v16.h[0]
        pred8x8l_load_left_10 v22               // l0..l7
        umov            w8, v20.h[0]
        sub             x5, x0, x3
        ldrh            w9, [x5, #-2]
        add             w7, w7, w8
        add             w7, w7, w9, lsl #1
        add             w7, w7, #2
        lsr             w7, w7, #2              // filtered lt
        rev64           v23.8h, v22.8h
        ext             v22.16b, v23.16b, v23.16b, #8  // V0_lo = [l7..l0]
        mov             v23.h[7], w7
        ext             v24.16b, v23.16b, v21.16b, #14 // V0_hi = [lt, t0..t6]
        ext             v25.16b, v22.16b, v24.16b, #2  // V1_lo = [l6..l0, lt]
        ext             v26.16b, v22.16b, v24.16b, #4  // V2_lo = [l5..l0, lt, t0]
        ext             v27.16b, v24.16b, v24.16b, #2  // [t0..t6, _]
        ext             v28.16b, v24.16b, v24.16b, #4  // [t1..t6, _, _]
        urhadd          v29.8h, v22.8h, v25.8h  // A[0..7]
        uhadd           v30.8h, v22.8h, v26.8h
        urhadd          v30.8h, v30.8h, v25.8h  // B[0..7]
        uhadd           v31.8h, v24.8h, v28.8h
        urhadd          v31.8h, v31.8h, v27.8h  // B[8..13]
        zip1            v7.8h, v29.8h, v30.8h   // Z[0..7]  = row 7
        zip2            v3.8h, v29.8h, v30.8h   // Z[8..15] = row 3
        ext             v6.16b, v7.16b, v3.16b, #4
        ext             v5.16b, v7.16b, v3.16b, #8
        ext             v4.16b, v7.16b, v3.16b, #12
        ext             v2.16b, v3.16b, v31.16b, #4
        ext             v1.16b, v3.16b, v31.16b, #8
        ext             v0.16b, v3.16b, v31.16b, #12
        st8x8_10
        ret
endfunc

function ff_pred8x8l_horizontal_up_neon_10, export=1
        pred8x8l_load_left_10 v21               // [l0..l7]
        dup             v7.8h, v21.h[7]         // l7 x8 (row 7)
        ext             v22.16b, v21.16b, v7.16b, #2
        ext             v23.16b, v21.16b, v7.16b, #4
        urhadd          v24.8h, v21.8h, v22.8h  // A[0..7]
        uhadd           v25.8h, v21.8h, v23.8h
        urhadd          v25.8h, v25.8h, v22.8h  // B[0..7]
        zip1            v0.8h, v24.8h, v25.8h   // Z[0..7]  = row 0
        zip2            v4.8h, v24.8h, v25.8h   // Z[8..15] = row 4
        ext             v1.16b, v0.16b, v4.16b, #4
        ext             v2.16b, v0.16b, v4.16b, #8
        ext             v3.16b, v0.16b, v4.16b, #12
        ext             v5.16b, v4.16b, v7.16b, #4
        ext             v6.16b, v4.16b, v7.16b, #8
        st8x8_10
        ret
endfunc

/* ============================================================================
 * VP7 / VP8 TrueMotion (TM_VP8_PRED) 8-bit Intra Prediction (4x4, 8x8, 16x16)
 * Zero-widening pure 8-bit saturating uqsub/uqadd:
 *   p = uqsub(left, tl) = max(left - tl, 0)
 *   n = uqsub(tl, left) = max(tl - left, 0)
 *   uqsub(uqadd(top, p), n) == av_clip_uint8(top + left - tl)
 * ============================================================================ */

/*
 * void ff_pred4x4_tm_vp8_neon(uint8_t *src, const uint8_t *topright, ptrdiff_t stride)
 * x0 = src, x1 = topright (unused), x2 = stride
 */
function ff_pred4x4_tm_vp8_neon, export=1
        sub             x3, x0, x2              // top = src - stride
        ldr             s0, [x3]                // top[0..3]
        ldurb           w4, [x3, #-1]           // tl  = src[-1 - stride]
        sub             x5, x0, #1              // &src[-1]
        ld1             {v3.b}[0], [x5], x2
        ld1             {v3.b}[1], [x5], x2
        ld1             {v3.b}[2], [x5], x2
        ld1             {v3.b}[3], [x5]
        dup             v0.4s, v0.s[0]
        dup             v2.8b, w4
        uqsub           v4.8b, v3.8b, v2.8b
        uqsub           v5.8b, v2.8b, v3.8b
        zip1            v4.8b,  v4.8b,  v4.8b
        zip1            v5.8b,  v5.8b,  v5.8b
        zip1            v4.16b, v4.16b, v4.16b
        zip1            v5.16b, v5.16b, v5.16b
        uqadd           v0.16b, v0.16b, v4.16b
        uqsub           v0.16b, v0.16b, v5.16b
        st1             {v0.s}[0], [x0], x2
        st1             {v0.s}[1], [x0], x2
        st1             {v0.s}[2], [x0], x2
        st1             {v0.s}[3], [x0]
        ret
endfunc

.macro h264_tm8_4rows i0, i1, i2, i3, p0, p1
        dup             v6.8b,  v4.b[\i0]
        dup             v7.8b,  v4.b[\i1]
        dup             v16.8b, v4.b[\i2]
        dup             v17.8b, v4.b[\i3]
        dup             v18.8b, v5.b[\i0]
        dup             v19.8b, v5.b[\i1]
        dup             v20.8b, v5.b[\i2]
        dup             v21.8b, v5.b[\i3]
        uqadd           v6.8b,  v0.8b,  v6.8b
        uqadd           v7.8b,  v0.8b,  v7.8b
        uqadd           v16.8b, v0.8b,  v16.8b
        uqadd           v17.8b, v0.8b,  v17.8b
        uqsub           v6.8b,  v6.8b,  v18.8b
        uqsub           v7.8b,  v7.8b,  v19.8b
        uqsub           v16.8b, v16.8b, v20.8b
        uqsub           v17.8b, v17.8b, v21.8b
        str             d6,  [\p0]
        str             d7,  [\p0, x1]
        str             d16, [\p1]
        str             d17, [\p1, x1]
.endm

/*
 * void ff_pred8x8_tm_vp8_neon(uint8_t *src, ptrdiff_t stride)
 * x0 = src, x1 = stride
 */
function ff_pred8x8_tm_vp8_neon, export=1
        sub             x2, x0, x1              // top = src - stride
        ldr             d0, [x2]                // top[0..7]
        ldurb           w4, [x2, #-1]           // tl  = src[-1 - stride]
        sub             x3, x0, #1
        ldcol.8         v3, x3, x1, 8
        dup             v2.8b, w4
        add             x5, x0, x1, lsl #1
        add             x6, x5, x1, lsl #1
        add             x7, x6, x1, lsl #1
        uqsub           v4.8b, v3.8b, v2.8b
        uqsub           v5.8b, v2.8b, v3.8b
        h264_tm8_4rows  0, 1, 2, 3, x0, x5
        h264_tm8_4rows  4, 5, 6, 7, x6, x7
        ret
endfunc

.macro h264_tm16_4rows i0, i1, i2, i3
        dup             v6.16b,  v4.b[\i0]
        dup             v7.16b,  v4.b[\i1]
        dup             v16.16b, v4.b[\i2]
        dup             v17.16b, v4.b[\i3]
        dup             v18.16b, v5.b[\i0]
        dup             v19.16b, v5.b[\i1]
        dup             v20.16b, v5.b[\i2]
        dup             v21.16b, v5.b[\i3]
        uqadd           v6.16b,  v0.16b, v6.16b
        uqadd           v7.16b,  v0.16b, v7.16b
        uqadd           v16.16b, v0.16b, v16.16b
        uqadd           v17.16b, v0.16b, v17.16b
        uqsub           v6.16b,  v6.16b,  v18.16b
        uqsub           v7.16b,  v7.16b,  v19.16b
        uqsub           v16.16b, v16.16b, v20.16b
        uqsub           v17.16b, v17.16b, v21.16b
        str             q6,  [x0]
        str             q7,  [x0, x1]
        add             x0,  x0,  x4
        str             q16, [x5]
        str             q17, [x5, x1]
        add             x5,  x5,  x4
.endm

/*
 * void ff_pred16x16_tm_vp8_neon(uint8_t *src, ptrdiff_t stride)
 * x0 = src, x1 = stride
 */
function ff_pred16x16_tm_vp8_neon, export=1
        sub             x2, x0, x1              // top = src - stride
        ldr             q0, [x2]                // top[0..15]
        ldurb           w4, [x2, #-1]           // tl  = src[-1 - stride]
        sub             x3, x0, #1
        ldcol.8         v3, x3, x1, 16
        dup             v2.16b, w4
        add             x5, x0, x1, lsl #1
        lsl             x4, x1, #2
        uqsub           v4.16b, v3.16b, v2.16b
        uqsub           v5.16b, v2.16b, v3.16b
        h264_tm16_4rows  0,  1,  2,  3
        h264_tm16_4rows  4,  5,  6,  7
        h264_tm16_4rows  8,  9, 10, 11
        h264_tm16_4rows 12, 13, 14, 15
        ret
endfunc
