;*****************************************************************************
;* SSSE3-optimized HEVC dequant code
;*****************************************************************************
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

%include "libavutil/x86/x86util.asm"

SECTION .text

INIT_XMM ssse3
; void ff_hevc_dequant_8_ssse3(int16_t *coeffs, int16_t log2_size)
cglobal hevc_dequant_8, 2, 3+UNIX64, 3

; coeffs, log2_size (in ecx), tmp/size
%if WIN64
    DECLARE_REG_TMP 1,0,2
    ; r0 is the shift register (ecx) on win64
    xchg          r0, r1
%elif ARCH_X86_64
    DECLARE_REG_TMP 0,3,1
    ; r3 is ecx
    mov          t1d, r1d
%else
    ; r1 is ecx
    DECLARE_REG_TMP 0,1,2
%endif

    mov          t2d, 256
    shl          t2d, t1b
    movd          m0, t2d
    add          t1d, t1d
    SPLATW        m0, m0
    mov          t2d, 1
    shl          t2d, t1b
.loop:
    mova          m1, [t0]
    mova          m2, [t0+mmsize]
    pmulhrsw      m1, m0
    pmulhrsw      m2, m0
    mova        [t0], m1
    mova [t0+mmsize], m2
    add           t0, 2*mmsize
    sub          t2d, mmsize
    jg         .loop
    RET

%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2

; void ff_hevc_dequant_8_avx2(int16_t *coeffs, int16_t log2_size)
cglobal hevc_dequant_8, 2, 3+UNIX64, 5
%if WIN64
    DECLARE_REG_TMP 1,0,2
    xchg          r0, r1
%elif ARCH_X86_64
    DECLARE_REG_TMP 0,3,1
    mov          t1d, r1d
%else
    DECLARE_REG_TMP 0,1,2
%endif
    movzx        t1d, t1w
    mov          t2d, 256
    shl          t2d, t1b
    vmovd        xm0, t2d
    vpbroadcastw  m0, xm0
    cmp          t1d, 2
    je           .s4
    add          t1d, t1d
    mov          t2d, 2
    shl          t2d, t1b
.loop:
    vmovdqu       m1, [t0]
    vmovdqu       m2, [t0 + 32]
    vmovdqu       m3, [t0 + 64]
    vmovdqu       m4, [t0 + 96]
    vpmulhrsw     m1, m1, m0
    vpmulhrsw     m2, m2, m0
    vpmulhrsw     m3, m3, m0
    vpmulhrsw     m4, m4, m0
    vmovdqu [t0],      m1
    vmovdqu [t0 + 32], m2
    vmovdqu [t0 + 64], m3
    vmovdqu [t0 + 96], m4
    add           t0, 128
    sub          t2d, 128
    jg         .loop
    RET
.s4:
    vmovdqu       m1, [t0]
    vpmulhrsw     m1, m1, m0
    vmovdqu     [t0], m1
    RET

; void ff_hevc_dequant_10_avx2(int16_t *coeffs, int16_t log2_size)
cglobal hevc_dequant_10, 2, 3+UNIX64, 5
%if WIN64
    DECLARE_REG_TMP 1,0,2
    xchg          r0, r1
%elif ARCH_X86_64
    DECLARE_REG_TMP 0,3,1
    mov          t1d, r1d
%else
    DECLARE_REG_TMP 0,1,2
%endif
    movzx        t1d, t1w
    cmp          t1d, 5
    je         .done
    mov          t2d, 1024
    shl          t2d, t1b
    vmovd        xm0, t2d
    vpbroadcastw  m0, xm0
    cmp          t1d, 2
    je           .s4
    add          t1d, t1d
    mov          t2d, 2
    shl          t2d, t1b
.loop:
    vmovdqu       m1, [t0]
    vmovdqu       m2, [t0 + 32]
    vmovdqu       m3, [t0 + 64]
    vmovdqu       m4, [t0 + 96]
    vpmulhrsw     m1, m1, m0
    vpmulhrsw     m2, m2, m0
    vpmulhrsw     m3, m3, m0
    vpmulhrsw     m4, m4, m0
    vmovdqu [t0],      m1
    vmovdqu [t0 + 32], m2
    vmovdqu [t0 + 64], m3
    vmovdqu [t0 + 96], m4
    add           t0, 128
    sub          t2d, 128
    jg         .loop
.done:
    RET
.s4:
    vmovdqu       m1, [t0]
    vpmulhrsw     m1, m1, m0
    vmovdqu     [t0], m1
    RET

; void ff_hevc_dequant_12_avx2(int16_t *coeffs, int16_t log2_size)
cglobal hevc_dequant_12, 2, 3, 5, coeffs, log2, cnt
    movzx      log2d, log2w
    cmp        log2d, 3
    je         .done
    cmp        log2d, 2
    je           .s4
    cmp        log2d, 4
    je          .s16
    ; log2 == 5 (32x32, shift = -2 -> left shift by 2, 2048 bytes = 16 * 128B)
    mov         cntd, 16
.loop32:
    vmovdqu       m1, [coeffsq]
    vmovdqu       m2, [coeffsq + 32]
    vmovdqu       m3, [coeffsq + 64]
    vmovdqu       m4, [coeffsq + 96]
    vpsllw        m1, m1, 2
    vpsllw        m2, m2, 2
    vpsllw        m3, m3, 2
    vpsllw        m4, m4, 2
    vmovdqu [coeffsq],      m1
    vmovdqu [coeffsq + 32], m2
    vmovdqu [coeffsq + 64], m3
    vmovdqu [coeffsq + 96], m4
    add      coeffsq, 128
    dec         cntd
    jnz      .loop32
.done:
    RET
.s16:
    ; log2 == 4 (16x16, shift = -1 -> left shift by 1, 512 bytes = 4 * 128B)
    mov         cntd, 4
.loop16:
    vmovdqu       m1, [coeffsq]
    vmovdqu       m2, [coeffsq + 32]
    vmovdqu       m3, [coeffsq + 64]
    vmovdqu       m4, [coeffsq + 96]
    vpsllw        m1, m1, 1
    vpsllw        m2, m2, 1
    vpsllw        m3, m3, 1
    vpsllw        m4, m4, 1
    vmovdqu [coeffsq],      m1
    vmovdqu [coeffsq + 32], m2
    vmovdqu [coeffsq + 64], m3
    vmovdqu [coeffsq + 96], m4
    add      coeffsq, 128
    dec         cntd
    jnz      .loop16
    RET
.s4:
    ; log2 == 2 (4x4, shift = 1 -> vpmulhrsw with 16384, 32 bytes = 1 YMM)
    mov         cntd, 16384
    vmovd        xm0, cntd
    vpbroadcastw  m0, xm0
    vmovdqu       m1, [coeffsq]
    vpmulhrsw     m1, m1, m0
    vmovdqu [coeffsq], m1
    RET
%endif ; HAVE_AVX2_EXTERNAL
