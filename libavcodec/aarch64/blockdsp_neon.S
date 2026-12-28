/*
 * AArch64 NEON block DSP functions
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
 * void ff_clear_block_neon(int16_t *block)
 * Clears 64 int16_t elements (128 bytes).
 */
function ff_clear_block_neon, export=1
        movi            v0.16b, #0
        stp             q0, q0, [x0, #0]
        stp             q0, q0, [x0, #32]
        stp             q0, q0, [x0, #64]
        stp             q0, q0, [x0, #96]
        ret
endfunc

/*
 * void ff_clear_blocks_neon(int16_t *blocks)
 * Clears 6 * 64 int16_t elements (768 bytes = 3 * 256 bytes).
 */
function ff_clear_blocks_neon, export=1
        movi            v0.16b, #0
        mov             w1, #3
        .p2align 4
1:      stp             q0, q0, [x0, #0]
        stp             q0, q0, [x0, #32]
        stp             q0, q0, [x0, #64]
        stp             q0, q0, [x0, #96]
        stp             q0, q0, [x0, #128]
        stp             q0, q0, [x0, #160]
        stp             q0, q0, [x0, #192]
        stp             q0, q0, [x0, #224]
        add             x0, x0, #256
        subs            w1, w1, #1
        b.ne            1b
        ret
endfunc

/*
 * void ff_fill_block_tab_16_neon(uint8_t *block, uint8_t value,
 *                                ptrdiff_t line_size, int h)
 * x0 = block, w1 = value, x2 = line_size, w3 = h
 */
function ff_fill_block_tab_16_neon, export=1
        cmp             w3, #0
        b.le            9f
        dup             v0.16b, w1
        cmp             w3, #4
        b.lt            2f
        add             x4, x0, x2
        lsl             x5, x2, #1
        .p2align 4
1:      str             q0, [x0]
        str             q0, [x4]
        add             x0, x0, x5
        add             x4, x4, x5
        str             q0, [x0]
        str             q0, [x4]
        add             x0, x0, x5
        add             x4, x4, x5
        sub             w3, w3, #4
        cmp             w3, #4
        b.ge            1b
2:      cbz             w3, 9f
3:      str             q0, [x0]
        add             x0, x0, x2
        subs            w3, w3, #1
        b.ne            3b
9:      ret
endfunc

/*
 * void ff_fill_block_tab_8_neon(uint8_t *block, uint8_t value,
 *                               ptrdiff_t line_size, int h)
 * x0 = block, w1 = value, x2 = line_size, w3 = h
 */
function ff_fill_block_tab_8_neon, export=1
        cmp             w3, #0
        b.le            9f
        dup             v0.8b, w1
        cmp             w3, #4
        b.lt            2f
        add             x4, x0, x2
        lsl             x5, x2, #1
        .p2align 4
1:      str             d0, [x0]
        str             d0, [x4]
        add             x0, x0, x5
        add             x4, x4, x5
        str             d0, [x0]
        str             d0, [x4]
        add             x0, x0, x5
        add             x4, x4, x5
        sub             w3, w3, #4
        cmp             w3, #4
        b.ge            1b
2:      cbz             w3, 9f
3:      str             d0, [x0]
        add             x0, x0, x2
        subs            w3, w3, #1
        b.ne            3b
9:      ret
endfunc
