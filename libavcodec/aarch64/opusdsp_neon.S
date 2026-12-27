/*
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

function ff_opus_deemphasis_neon, export=1
        ld1             {v4.4s}, [x2], #16
        ld1             {v5.4s}, [x2], #16
        ld1             {v6.4s}, [x2], #16
        ld1             {v7.4s}, [x2]

        fmul            v0.4s, v4.4s, v0.s[0]

1:      ld1             {v1.4s, v2.4s}, [x1], #32

        fmla            v0.4s, v5.4s, v1.s[0]
        fmul            v3.4s, v7.4s, v2.s[2]

        fmla            v0.4s, v6.4s, v1.s[1]
        fmla            v3.4s, v6.4s, v2.s[1]

        fmla            v0.4s, v7.4s, v1.s[2]
        fmla            v3.4s, v5.4s, v2.s[0]

        fadd            v1.4s, v1.4s, v0.4s
        fadd            v2.4s, v2.4s, v3.4s

        fmla            v2.4s, v4.4s, v1.s[3]

        st1             {v1.4s, v2.4s}, [x0], #32
        fmul            v0.4s, v4.4s, v2.s[3]

        subs            w3, w3, #8
        b.gt            1b

        mov             s0, v2.s[3]

        ret
endfunc

function ff_opus_postfilter_neon, export=1
        ld1             {v0.4s}, [x2]
        sub             x5, x0, w1, sxtw #2
        sub             x5, x5, #8                      // data - period - 2
        dup             v1.4s, v0.s[1]                  // g1
        dup             v2.4s, v0.s[2]                  // g2
        dup             v0.4s, v0.s[0]                  // g0

        ldr             q3, [x5], #16                   // [p-2, p-1, p+0, p+1]
        subs            w3, w3, #8
        b.lt            2f
1:
        ldp             q4, q5, [x5], #32               // [p+2..p+5], [p+6..p+9]
        ldp             q16, q17, [x0]
        ext             v6.16b,  v3.16b, v4.16b, #4     // x3[0..3]
        ext             v7.16b,  v3.16b, v4.16b, #8     // x2[0..3]
        ext             v18.16b, v3.16b, v4.16b, #12    // x1[0..3]
        ext             v21.16b, v4.16b, v5.16b, #4     // x3[4..7]
        ext             v22.16b, v4.16b, v5.16b, #8     // x2[4..7]
        ext             v23.16b, v4.16b, v5.16b, #12    // x1[4..7]
        fadd            v19.4s,  v3.4s,  v4.4s          // x4 + x0 [0..3]
        fadd            v20.4s,  v6.4s,  v18.4s         // x3 + x1 [0..3]
        fadd            v24.4s,  v4.4s,  v5.4s          // x4 + x0 [4..7]
        fadd            v25.4s,  v21.4s, v23.4s         // x3 + x1 [4..7]
        fmla            v16.4s,  v7.4s,  v0.4s
        fmla            v17.4s,  v22.4s, v0.4s
        fmla            v16.4s,  v20.4s, v1.4s
        fmla            v17.4s,  v25.4s, v1.4s
        fmla            v16.4s,  v19.4s, v2.4s
        fmla            v17.4s,  v24.4s, v2.4s
        stp             q16, q17, [x0], #32
        mov             v3.16b,  v5.16b
        subs            w3, w3, #8
        b.ge            1b
2:
        adds            w3, w3, #8
        b.le            3f
        ldr             q4, [x5]
        ldr             q16, [x0]
        ext             v6.16b,  v3.16b, v4.16b, #4
        ext             v7.16b,  v3.16b, v4.16b, #8
        ext             v18.16b, v3.16b, v4.16b, #12
        fadd            v19.4s,  v3.4s,  v4.4s
        fadd            v20.4s,  v6.4s,  v18.4s
        fmla            v16.4s,  v7.4s,  v0.4s
        fmla            v16.4s,  v20.4s, v1.4s
        fmla            v16.4s,  v19.4s, v2.4s
        str             q16, [x0]
3:
        ret
endfunc
