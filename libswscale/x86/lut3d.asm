;******************************************************************************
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

%include "libavutil/x86/x86util.asm"

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL

SECTION_RODATA

align 32
pw_0x8000:      times 16 dw 0x8000
pw_1023:        times 16 dw 1023
pw_1024:        times 16 dw 1024
pw_255:         times 16 dw 255
pw_256:         times 16 dw 256
pw_6:           times 16 dw 6
pw_390:         times 16 dw 390
pw_25350:       times 16 dw 25350
pd_bias10:      times 8  dd 1024 * 32768
pd_bias9:       times 8  dd 512 * 32768
pd_bias8:       times 8  dd 256 * 32768
pd_32768:       times 8  dd 32768
pd_out_strides: dd 6, 390, 50310, 0, 6, 390, 50310, 0
pd_out_fmask:   dd 1023, 511, 511, 0, 1023, 511, 511, 0
pd_out_fscale:  dd 1024, 512, 512, 0, 1024, 512, 512, 0

SECTION .text

;---------------------------------------------------------
; Shared static 8-pixel tetrahedral lookup macros (0-diff bit-exact)

%macro RGBA64_STATIC_PAIR 3 ; dst, pair_idx (0..3), shuf_imm
        vpshufd     m12, m0,  %3
        vpshufd     m13, m1,  %3

        mov         idx0d, [rsp +  0 + 4 * %2]
        mov         idx1d, [rsp + 16 + 4 * %2]
        vmovq       xm8, [lutq + idx0q]
        vmovq       xm9, [lutq + idx1q]
        vinserti128 m8,  m8,  xm9, 1

        mov         idx0d, [rsp + 32 + 4 * %2]
        mov         idx1d, [rsp + 48 + 4 * %2]
        vmovq       xm9,  [lutq + idx0q]
        vmovq       xm10, [lutq + idx1q]
        vinserti128 m9,   m9,  xm10, 1

        vpunpcklwd  m8,  m8,  m9
        vpxor       m8,  m8,  m14
        vpmaddwd    m8,  m8,  m12

        mov         idx0d, [rsp + 64 + 4 * %2]
        mov         idx1d, [rsp + 80 + 4 * %2]
        vmovq       xm9,  [lutq + idx0q]
        vmovq       xm10, [lutq + idx1q]
        vinserti128 m9,   m9,  xm10, 1

        mov         idx0d, [rsp +  96 + 4 * %2]
        mov         idx1d, [rsp + 112 + 4 * %2]
        vmovq       xm10, [lutq + idx0q]
        vmovq       xm11, [lutq + idx1q]
        vinserti128 m10,  m10, xm11, 1

        vpunpcklwd  m9,  m9,  m10
        vpxor       m9,  m9,  m14
        vpmaddwd    m9,  m9,  m13

        vpaddd      m8,  m8,  m9
        vpaddd      m8,  m8,  m15
        vpsrld      m8,  m8,  10
        vpackusdw   %1,  m8,  m8
%endmacro

%macro RGBA64_STATIC_8PX 0
        vmovdqu      m0,  [inq +  0]        ; [px0, px1 | px2, px3]
        vmovdqu      m1,  [inq + 32]        ; [px4, px5 | px6, px7]
        vpunpcklwd   m2,  m0,  m1
        vpunpckhwd   m3,  m0,  m1
        vpunpcklwd   m4,  m2,  m3
        vpunpckhwd   m5,  m2,  m3
        vextracti128 xm6, m4,  1
        vextracti128 xm7, m5,  1
        vpunpcklqdq  xm0, xm4, xm6          ; R[0,1,4,5, 2,3,6,7]
        vpunpckhqdq  xm1, xm4, xm6          ; G[0,1,4,5, 2,3,6,7]
        vpunpcklqdq  xm2, xm5, xm7          ; B[0,1,4,5, 2,3,6,7]

        vpsrlw       xm3, xm0, 10           ; Rx (0..63)
        vpsrlw       xm4, xm1, 10           ; Gx (0..63)
        vpsrlw       xm5, xm2, 10           ; Bx (0..63)
        vpand        xm0, xm0, [pw_1023]    ; Rf (0..1023)
        vpand        xm1, xm1, [pw_1023]    ; Gf (0..1023)
        vpand        xm2, xm2, [pw_1023]    ; Bf (0..1023)

        vpmovzxwd    m3,  xm3
        vpmovzxwd    m4,  xm4
        vpmovzxwd    m5,  xm5
        vpslld       m6,  m5,  6
        vpaddd       m6,  m6,  m5
        vpaddd       m6,  m6,  m4
        vpslld       m7,  m6,  6
        vpaddd       m6,  m6,  m7
        vpaddd       m6,  m6,  m3
        vpslld       m7,  m6,  2
        vpslld       m6,  m6,  1
        vpaddd       m6,  m6,  m7
        vmovdqu      [rsp + 0], m6          ; A0

        ; Branchless 3-step sort network in 16-bit XMM (8 pixels)
        vmovdqa      xm3, [pw_6]
        vmovdqa      xm4, [pw_390]
        vmovdqa      xm5, [pw_25350]

        vpcmpgtw     xm7, xm1, xm0
        vpmaxsw      xm8, xm0, xm1
        vpminsw      xm1, xm0, xm1
        vmovdqa      xm0, xm8
        vpblendvb    xm8, xm3, xm4, xm7
        vpblendvb    xm4, xm4, xm3, xm7
        vmovdqa      xm3, xm8

        vpcmpgtw     xm7, xm2, xm0
        vpmaxsw      xm8, xm0, xm2
        vpminsw      xm2, xm0, xm2
        vmovdqa      xm0, xm8
        vpblendvb    xm8, xm3, xm5, xm7
        vpblendvb    xm5, xm5, xm3, xm7
        vmovdqa      xm3, xm8

        vpcmpgtw     xm7, xm2, xm1
        vpmaxsw      xm8, xm1, xm2
        vpminsw      xm2, xm1, xm2
        vmovdqa      xm1, xm8
        vpblendvb    xm8, xm4, xm5, xm7
        vpblendvb    xm5, xm5, xm4, xm7
        vmovdqa      xm4, xm8

        vpmovzxwd    m3,  xm3
        vpaddd       m6,  m6,  m3
        vmovdqu      [rsp + 32], m6         ; A1
        vpmovzxwd    m4,  xm4
        vpaddd       m6,  m6,  m4
        vmovdqu      [rsp + 64], m6         ; A2
        vpmovzxwd    m5,  xm5
        vpaddd       m6,  m6,  m5
        vmovdqu      [rsp + 96], m6         ; A3

        ; Pack {a, b} in m0 and {c, d} in m1
        vmovdqa      xm3, xm2               ; d = f2
        vpsubw       xm2, xm1, xm2          ; c = f1 - f2
        vpsubw       xm1, xm0, xm1          ; b = f0 - f1
        vmovdqa      xm6, [pw_1024]
        vpsubw       xm0, xm6, xm0          ; a = 1024 - f0
        vpunpcklwd   xm4, xm0, xm1
        vpunpckhwd   xm5, xm0, xm1
        vinserti128  m0,  m4,  xm5, 1
        vpunpcklwd   xm4, xm2, xm3
        vpunpckhwd   xm5, xm2, xm3
        vinserti128  m1,  m4,  xm5, 1

        vmovdqa      m15, [pd_bias10]
        RGBA64_STATIC_PAIR m2, 0, 0x00
        RGBA64_STATIC_PAIR m3, 1, 0x55
        RGBA64_STATIC_PAIR m4, 2, 0xaa
        RGBA64_STATIC_PAIR m5, 3, 0xff
%endmacro

%macro LERP6_U16 6 ; dst, a, b, w_vec, bias_vec, shift (clobbers m12, m13)
        vpxor       %2,  %2,  m14
        vpxor       %3,  %3,  m14
        vpunpcklwd  m12, %2,  %3
        vpunpckhwd  m13, %2,  %3
        vpmaddwd    m12, m12, %4
        vpmaddwd    m13, m13, %4
        vpaddd      m12, m12, %5
        vpaddd      m13, m13, %5
        vpsrld      m12, m12, %6
        vpsrld      m13, m13, %6
        vpackusdw   %1,  m12, m13
%endmacro

%macro RGBA64_DYNAMIC_PAIR 1 ; pair_reg_idx (2..5)
        ; Tone map 2 pixels packed in m%1 ([I_a,P_a,T_a,_ | I_b,P_b,T_b,_])
        vpsrlw       m8,  m%1, 8
        vextracti128 xm9, m8,  1
        vpextrw      idx0d, xm8, 0          ; Ix_a
        vpextrw      idx1d, xm9, 0          ; Ix_b
        vpand        m9,  m%1, [pw_255]     ; word 0 = If

        vmovq        xm10, [tmlutq + idx0q * 4]
        vmovq        xm11, [tmlutq + idx1q * 4]
        vinserti128  m10,  m10, xm11, 1
        vpshuflw     m10,  m10, 0xd8        ; [w0x,w1x,w0y,w1y, ... | ...]
        vpxor        m10,  m10, m14

        vmovdqa      m11, [pw_256]
        vpsubw       m11, m11, m9
        vpunpcklwd   m11, m11, m9
        vpshufd      m11, m11, 0x00         ; {256-If, If}
        vpmaddwd     m10, m10, m11
        vpaddd       m10, m10, [pd_bias8]
        vpsrld       m10, m10, 8            ; dword 0 = w.x, dword 1 = w.y

        vpxor        m8,  m8,  m8
        vpunpcklwd   m7,  m%1, m8           ; [I, P, T, _ | I, P, T, _] u32
        vpshufd      m11, m10, 0x55         ; w.y
        vpmulld      m7,  m7,  m11
        vpsrld       m7,  m7,  15
        vmovdqa      m12, [pd_32768]
        vpsubd       m11, m12, m11          ; base = 32768 - w.y
        vpaddd       m7,  m7,  m11
        vpblendd     m7,  m7,  m10, 0x11    ; [I', P', T', _ | I', P', T', _]

        ; Output 3DLUT trilinear indices & weights
        vpsrld       m8,  m7,  9
        vpsrld       m9,  m7,  10
        vpblendd     m8,  m8,  m9,  0x11    ; [Ix, Px, Tx, _ | ...]
        vpmulld      m8,  m8,  [pd_out_strides]
        vpshufd      m9,  m8,  0x4e
        vpaddd       m8,  m8,  m9
        vpshufd      m9,  m8,  0x01
        vpaddd       m8,  m8,  m9
        vmovd        idx0d, xm8
        vextracti128 xm9, m8,  1
        vmovd        idx1d, xm9

        vpand        m9,  m7,  [pd_out_fmask]  ; [If, Pf, Tf, 0 | ...]
        vmovdqa      m10, [pd_out_fscale]
        vpsubd       m10, m10, m9              ; [1024-If, 512-Pf, 512-Tf, 0 | ...]
        vpslld       m9,  m9,  16
        vpor         m10, m10, m9              ; [{1024-If,If}, {512-Pf,Pf}, {512-Tf,Tf}, 0]
        vpshufd      m6,  m10, 0xaa            ; w_Tf
        vpshufd      m1,  m10, 0x55            ; w_Pf
        vpshufd      m0,  m10, 0x00            ; w_If

        ; 4 adjacent 128-bit loads per pixel
        vmovdqu      xm8,  [outlutq + idx0q]
        vinserti128  m8,   m8,  [outlutq + idx1q], 1
        vmovdqu      xm9,  [outlutq + idx0q + 50310]
        vinserti128  m9,   m9,  [outlutq + idx1q + 50310], 1
        vmovdqu      xm10, [outlutq + idx0q + 390]
        vinserti128  m10,  m10, [outlutq + idx1q + 390], 1
        vmovdqu      xm11, [outlutq + idx0q + 50700]
        vinserti128  m11,  m11, [outlutq + idx1q + 50700], 1

        vmovdqa      m15, [pd_bias9]
        LERP6_U16    m8,  m8,  m9,  m6, m15, 9 ; c00 / c01
        LERP6_U16    m10, m10, m11, m6, m15, 9 ; c10 / c11
        LERP6_U16    m8,  m8,  m10, m1, m15, 9 ; c0  / c1

        vpsrldq      m9,  m8,  6
        vpxor        m8,  m8,  m14
        vpxor        m9,  m9,  m14
        vpunpcklwd   m8,  m8,  m9
        vpmaddwd     m8,  m8,  m0
        vpaddd       m8,  m8,  [pd_bias10]
        vpsrld       m8,  m8,  10
        vpackusdw    m%1, m8,  m8
%endmacro

INIT_YMM avx2

; void ff_sws_lut3d_rgba64_static_row_avx2(const v3u16_t *lut,
;                                          const uint16_t *in,
;                                          uint16_t *out, int w)
cglobal sws_lut3d_rgba64_static_row, 4, 6, 16, 128, lut, in, out, w, idx0, idx1
        vmovdqa      m14, [pw_0x8000]
.loop:
        RGBA64_STATIC_8PX
        vpunpcklqdq  m2,  m2,  m3
        vpunpcklqdq  m4,  m4,  m5
        vpblendw     m2,  m2,  [inq +  0], 0x88
        vpblendw     m4,  m4,  [inq + 32], 0x88
        vmovdqu      [outq +  0], m2
        vmovdqu      [outq + 32], m4
        add          inq,  64
        add          outq, 64
        sub          wd,   8
        jg           .loop
        RET

; void ff_sws_lut3d_rgba64_dynamic_row_avx2(const v3u16_t *lut,
;                                           const uint16_t *in,
;                                           uint16_t *out, int w)
cglobal sws_lut3d_rgba64_dynamic_row, 4, 8, 16, 128, lut, in, out, w, idx0, idx1, outlut, tmlut
        lea          outlutq, [lutq + 1647750] ; &lut3d->output[0][0][0]
        lea          tmlutq,  [lutq + 8137740] ; &lut3d->tone_map[0]
        vmovdqa      m14, [pw_0x8000]
.loop:
        RGBA64_STATIC_8PX
        RGBA64_DYNAMIC_PAIR 2
        RGBA64_DYNAMIC_PAIR 3
        RGBA64_DYNAMIC_PAIR 4
        RGBA64_DYNAMIC_PAIR 5
        vpunpcklqdq  m2,  m2,  m3
        vpunpcklqdq  m4,  m4,  m5
        vpblendw     m2,  m2,  [inq +  0], 0x88
        vpblendw     m4,  m4,  [inq + 32], 0x88
        vmovdqu      [outq +  0], m2
        vmovdqu      [outq + 32], m4
        add          inq,  64
        add          outq, 64
        sub          wd,   8
        jg           .loop
        RET

%endif ; ARCH_X86_64 && HAVE_AVX2_EXTERNAL
