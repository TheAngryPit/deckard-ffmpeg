/*
 * Copyright (c) 2026 Shreesh Adiga <16567adigashreesh@gmail.com>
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

#if HAVE_ARM_AES
ENABLE_ARM_AES

.macro aesenc x, y
        aese            \x, \y
        aesmc           \x, \x
.endm

.macro aesenclast x, y
        aese            \x, \y
.endm

.macro aesdec x, y
        aesd            \x, \y
        aesimc          \x, \x
.endm

.macro aesdeclast x, y
        aesd            \x, \y
.endm

.macro aesenc4 k
        aese            v0.16b, \k
        aesmc           v0.16b, v0.16b
        aese            v1.16b, \k
        aesmc           v1.16b, v1.16b
        aese            v2.16b, \k
        aesmc           v2.16b, v2.16b
        aese            v3.16b, \k
        aesmc           v3.16b, v3.16b
.endm

.macro aesenclast4 k
        aese            v0.16b, \k
        aese            v1.16b, \k
        aese            v2.16b, \k
        aese            v3.16b, \k
.endm

.macro aesdec4 k
        aesd            v0.16b, \k
        aesimc          v0.16b, v0.16b
        aesd            v1.16b, \k
        aesimc          v1.16b, v1.16b
        aesd            v2.16b, \k
        aesimc          v2.16b, v2.16b
        aesd            v3.16b, \k
        aesimc          v3.16b, v3.16b
.endm

.macro aesdeclast4 k
        aesd            v0.16b, \k
        aesd            v1.16b, \k
        aesd            v2.16b, \k
        aesd            v3.16b, \k
.endm

.macro AES_ROUNDS_1 op, rounds
  .if \rounds > 10
    .if \rounds > 12
        aes\op          v0.16b, v31.16b
        aes\op          v0.16b, v30.16b
    .endif
        aes\op          v0.16b, v29.16b
        aes\op          v0.16b, v28.16b
  .endif
        aes\op          v0.16b, v27.16b
        aes\op          v0.16b, v26.16b
        aes\op          v0.16b, v25.16b
        aes\op          v0.16b, v24.16b
        aes\op          v0.16b, v23.16b
        aes\op          v0.16b, v22.16b
        aes\op          v0.16b, v21.16b
        aes\op          v0.16b, v20.16b
        aes\op          v0.16b, v19.16b
        aes\op\()last   v0.16b, v18.16b
.endm

.macro AES_ROUNDS_4 op, rounds
  .if \rounds > 10
    .if \rounds > 12
        aes\op\()4      v31.16b
        aes\op\()4      v30.16b
    .endif
        aes\op\()4      v29.16b
        aes\op\()4      v28.16b
  .endif
        aes\op\()4      v27.16b
        aes\op\()4      v26.16b
        aes\op\()4      v25.16b
        aes\op\()4      v24.16b
        aes\op\()4      v23.16b
        aes\op\()4      v22.16b
        aes\op\()4      v21.16b
        aes\op\()4      v20.16b
        aes\op\()4      v19.16b
        aes\op\()last4  v18.16b
.endm

.macro AES_CRYPT op, rounds
//-----------------------------------------------------------------------------
// void ff_aes_[enc|dec]rypt_N_neon(AVAES *a, uint8_t *dst, const uint8_t *src,
//                                  int count, uint8_t *iv, int rounds)
// Uses caller-saved NEON registers v0..v7, v16..v31 only (zero spills).
//-----------------------------------------------------------------------------
function ff_aes_\op\()rypt_\rounds\()_neon, export=1
        cmp             w3, #0
        b.le            9f
  .if \rounds == 14
        ldr             q31, [x0, #0xe0]
        ldp             q29, q30, [x0, #0xc0]
        ldp             q27, q28, [x0, #0xa0]
  .elseif \rounds == 12
        ldr             q29, [x0, #0xc0]
        ldp             q27, q28, [x0, #0xa0]
  .else
        ldr             q27, [x0, #0xa0]
  .endif
        ldp             q25, q26, [x0, #0x80]
        ldp             q23, q24, [x0, #0x60]
        ldp             q21, q22, [x0, #0x40]
        ldp             q19, q20, [x0, #0x20]
        ldp             q17, q18, [x0]
        cbnz            x4, 4f

        // ECB mode: 4-way parallel block loop + 1-block tail
        subs            w3, w3, #4
        b.lt            2f
        .p2align 4
1:
        ldp             q0, q1, [x2]
        ldp             q2, q3, [x2, #32]
        add             x2, x2, #64
        AES_ROUNDS_4    \op, \rounds
        eor             v0.16b, v0.16b, v17.16b
        eor             v1.16b, v1.16b, v17.16b
        eor             v2.16b, v2.16b, v17.16b
        eor             v3.16b, v3.16b, v17.16b
        stp             q0, q1, [x1]
        stp             q2, q3, [x1, #32]
        add             x1, x1, #64
        subs            w3, w3, #4
        b.ge            1b
2:
        adds            w3, w3, #4
        b.eq            9f
3:
        ldr             q0, [x2], #16
        AES_ROUNDS_1    \op, \rounds
        eor             v0.16b, v0.16b, v17.16b
        str             q0, [x1], #16
        subs            w3, w3, #1
        b.ne            3b
        ret

        // CBC mode
4:
        ldr             q4, [x4]
  .ifc \op, enc
5:
        ldr             q0, [x2], #16
        eor             v0.16b, v0.16b, v4.16b
        AES_ROUNDS_1    enc, \rounds
        eor             v4.16b, v0.16b, v17.16b
        str             q4, [x1], #16
        subs            w3, w3, #1
        b.ne            5b
        str             q4, [x4]
  .else
        // CBC decrypt: 4-way parallel block loop + 1-block tail (in-place safe)
        // Fire AES_ROUNDS_4 on cycle 1; reload ciphertext from L1 before stp (in-place safe!)
        subs            w3, w3, #4
        b.lt            6f
        .p2align 4
5:
        ldp             q0, q1, [x2]
        ldp             q2, q3, [x2, #32]
        AES_ROUNDS_4    dec, \rounds
        ldp             q5, q6, [x2]
        ldp             q7, q16, [x2, #32]
        add             x2, x2, #64
        eor             v0.16b, v0.16b, v17.16b
        eor             v1.16b, v1.16b, v17.16b
        eor             v2.16b, v2.16b, v17.16b
        eor             v3.16b, v3.16b, v17.16b
        eor             v0.16b, v0.16b, v4.16b
        eor             v1.16b, v1.16b, v5.16b
        eor             v2.16b, v2.16b, v6.16b
        eor             v3.16b, v3.16b, v7.16b
        mov             v4.16b, v16.16b
        stp             q0, q1, [x1]
        stp             q2, q3, [x1, #32]
        add             x1, x1, #64
        subs            w3, w3, #4
        b.ge            5b
6:
        adds            w3, w3, #4
        b.eq            8f
7:
        ldr             q0, [x2], #16
        mov             v5.16b, v0.16b
        eor             v4.16b, v4.16b, v17.16b
        AES_ROUNDS_1    dec, \rounds
        eor             v0.16b, v0.16b, v4.16b
        mov             v4.16b, v5.16b
        str             q0, [x1], #16
        subs            w3, w3, #1
        b.ne            7b
8:
        str             q4, [x4]
  .endif
9:
        ret
endfunc
.endm

AES_CRYPT enc, 10
AES_CRYPT enc, 12
AES_CRYPT enc, 14
AES_CRYPT dec, 10
AES_CRYPT dec, 12
AES_CRYPT dec, 14

DISABLE_ARM_AES
#endif
