;*****************************************************************************
;* Copyright (c) 2015 Rodger Combs <rodger.combs@gmail.com>
;* Copyright (c) 2026 Tim Soret
;*
;* This file is part of FFmpeg.
;*
;* FFmpeg is free software; you can redistribute it and/or
;* modify it under the terms of the GNU Lesser General Public
;* License as published by the Free Software Foundation; either
;* version 2.1 of the License, or (at your option) any later version.
;*
;* FFmpeg is distributed in the hope that it will be useful,
;* but WITHOUT ANY WARRANTY; without even the implied warranty of
;* MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
;* Lesser General Public License for more details.
;*
;* You should have received a copy of the GNU Lesser General Public
;* License along with FFmpeg; if not, write to the Free Software
;* Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA
;******************************************************************************

%include "x86util.asm"

SECTION .text

%macro AES_ROUND_4 3 ; op, key_off, kreg
    mova      %3, [r0 + (%2)]
    aes%1     m0, %3
    aes%1     m1, %3
    aes%1     m2, %3
    aes%1     m3, %3
%endmacro

%macro AES_ROUNDS_4 3 ; op, rounds, kreg
    mova      %3, [r0 + 8*2*(%2) - 0x70]
    pxor      m0, %3
    pxor      m1, %3
    pxor      m2, %3
    pxor      m3, %3
%if %2 > 10
%if %2 > 12
    AES_ROUND_4 %1,  0x60, %3
    AES_ROUND_4 %1,  0x50, %3
%endif
    AES_ROUND_4 %1,  0x40, %3
    AES_ROUND_4 %1,  0x30, %3
%endif
    AES_ROUND_4 %1,  0x20, %3
    AES_ROUND_4 %1,  0x10, %3
    AES_ROUND_4 %1,  0x00, %3
    AES_ROUND_4 %1, -0x10, %3
    AES_ROUND_4 %1, -0x20, %3
    AES_ROUND_4 %1, -0x30, %3
    AES_ROUND_4 %1, -0x40, %3
    AES_ROUND_4 %1, -0x50, %3
    AES_ROUND_4 %1, -0x60, %3
%endmacro

%macro AES_ROUNDS_1 2 ; op, rounds
    pxor      m0, [r0 + 8*2*(%2) - 0x70]
%if %2 > 10
%if %2 > 12
    aes%1     m0, [r0 + 0x60]
    aes%1     m0, [r0 + 0x50]
%endif
    aes%1     m0, [r0 + 0x40]
    aes%1     m0, [r0 + 0x30]
%endif
    aes%1     m0, [r0 + 0x20]
    aes%1     m0, [r0 + 0x10]
    aes%1     m0, [r0 + 0x00]
    aes%1     m0, [r0 - 0x10]
    aes%1     m0, [r0 - 0x20]
    aes%1     m0, [r0 - 0x30]
    aes%1     m0, [r0 - 0x40]
    aes%1     m0, [r0 - 0x50]
    aes%1     m0, [r0 - 0x60]
    aes%1last m0, [r0 - 0x70]
%endmacro

;-----------------------------------------------------------------------------
; void ff_aes_[en|de]crypt_N_aesni(AVAES *a, uint8_t *dst, const uint8_t *src,
;                                  int count, uint8_t *iv, int rounds)
;-----------------------------------------------------------------------------
%macro AES_CRYPT 2
%ifidn %1, dec
%if ARCH_X86_64
cglobal aes_%1rypt_%2, 5, 5, 10
%else
cglobal aes_%1rypt_%2, 5, 5, 5
%endif
%else
cglobal aes_%1rypt_%2, 5, 5, 5
%endif
    test     r3d, r3d
    jle .ret
    add       r0, 0x70
    test      r4, r4
    jnz .cbc

    ; ECB mode: 4-way parallel block loop + 1-block tail
    sub      r3d, 4
    jl .ecb_tail_init
ALIGN 16
.ecb4_loop:
    movu      m0, [r2]
    movu      m1, [r2 + 16]
    movu      m2, [r2 + 32]
    movu      m3, [r2 + 48]
    AES_ROUNDS_4 %1, %2, m4
    mova      m4, [r0 - 0x70]
    aes%1last m0, m4
    aes%1last m1, m4
    aes%1last m2, m4
    aes%1last m3, m4
    movu    [r1],      m0
    movu    [r1 + 16], m1
    movu    [r1 + 32], m2
    movu    [r1 + 48], m3
    add       r2, 64
    add       r1, 64
    sub      r3d, 4
    jge .ecb4_loop
.ecb_tail_init:
    add      r3d, 4
    jz .ret
.ecb1_loop:
    movu      m0, [r2]
    AES_ROUNDS_1 %1, %2
    movu    [r1], m0
    add       r2, 16
    add       r1, 16
    dec      r3d
    jnz .ecb1_loop
    RET

.cbc:
%ifidn %1, enc
    ; CBC encrypt (serial, branchless 1-way)
    movu      m1, [r4]
ALIGN 16
.cbc_enc_loop:
    movu      m0, [r2]
    pxor      m0, m1
    AES_ROUNDS_1 enc, %2
    mova      m1, m0
    movu    [r1], m0
    add       r2, 16
    add       r1, 16
    dec      r3d
    jnz .cbc_enc_loop
    movu    [r4], m1
    RET
%else
    ; CBC decrypt: 4-way parallel on x86-64 (in-place dst == src safe) + 1-block tail
    movu      m4, [r4]
%if ARCH_X86_64
    sub      r3d, 4
    jl .cbc_dec_tail_init
ALIGN 16
.cbc_dec4_loop:
    movu      m0, [r2]
    movu      m1, [r2 + 16]
    movu      m2, [r2 + 32]
    movu      m3, [r2 + 48]
    mova      m5, m0
    mova      m6, m1
    mova      m7, m2
    mova      m8, m3
    AES_ROUNDS_4 dec, %2, m9
    mova      m9, [r0 - 0x70]
    pxor      m4, m9
    pxor      m5, m9
    pxor      m6, m9
    pxor      m7, m9
    aesdeclast m0, m4
    aesdeclast m1, m5
    aesdeclast m2, m6
    aesdeclast m3, m7
    mova      m4, m8
    movu    [r1],      m0
    movu    [r1 + 16], m1
    movu    [r1 + 32], m2
    movu    [r1 + 48], m3
    add       r2, 64
    add       r1, 64
    sub      r3d, 4
    jge .cbc_dec4_loop
.cbc_dec_tail_init:
    add      r3d, 4
    jz .cbc_dec_done
%endif
.cbc_dec1_loop:
    movu      m0, [r2]
    mova      m1, m0
    AES_ROUNDS_1 dec, %2
    pxor      m0, m4
    mova      m4, m1
    movu    [r1], m0
    add       r2, 16
    add       r1, 16
    dec      r3d
    jnz .cbc_dec1_loop
.cbc_dec_done:
    movu    [r4], m4
%endif
.ret:
    RET
%endmacro

INIT_XMM aesni
AES_CRYPT enc, 10
AES_CRYPT enc, 12
AES_CRYPT enc, 14
AES_CRYPT dec, 10
AES_CRYPT dec, 12
AES_CRYPT dec, 14
