;*****************************************************************************
;* x86-64 FMA3 / AVX-512F optimized kernels for tonemap filter
;*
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

SECTION_RODATA 64

ps_eps:  times 16 dd 1e-6
ps_one:  times 16 dd 1.0
ps_015:  times 16 dd 0.15
ps_050:  times 16 dd 0.50
ps_006:  times 16 dd 0.06

tail_mask_16:
    dw 0x0000, 0x0001, 0x0003, 0x0007, 0x000f, 0x001f, 0x003f, 0x007f
    dw 0x00ff, 0x01ff, 0x03ff, 0x07ff, 0x0fff, 0x1fff, 0x3fff, 0x7fff

SECTION .text

%if ARCH_X86_64

; ToneMapParams struct offsets:
;   0: cr, 4: cg, 8: cb, 12: desat, 16: p0, 20: p1, 24: p2, 28: p3

; Desaturation helper: modifies r(0), g(1), b(2) in place
; %1 = register prefix (m, xm), %2 = instruction suffix (ps, ss)
%macro DESAT_STEP 2
    vmul%2      %1 %+ 3, %1 %+ 0, %1 %+ 13
    vfmadd231%2 %1 %+ 3, %1 %+ 1, %1 %+ 14
    vfmadd231%2 %1 %+ 3, %1 %+ 2, %1 %+ 15      ; luma = cr*r + cg*g + cb*b
    vsub%2      %1 %+ 4, %1 %+ 3, %1 %+ 12      ; luma - desat
    vmax%2      %1 %+ 4, %1 %+ 4, %1 %+ 6       ; max(luma - desat, 1e-6)
    vmax%2      %1 %+ 5, %1 %+ 3, %1 %+ 6       ; max(luma, 1e-6)
    vdiv%2      %1 %+ 4, %1 %+ 4, %1 %+ 5       ; overbright
    vsub%2      %1 %+ 5, %1 %+ 7, %1 %+ 4       ; 1.0 - overbright
    vmul%2      %1 %+ 3, %1 %+ 3, %1 %+ 4       ; luma * overbright
    vfmadd213%2 %1 %+ 0, %1 %+ 5, %1 %+ 3       ; r = r*(1 - ob) + luma*ob
    vfmadd213%2 %1 %+ 1, %1 %+ 5, %1 %+ 3       ; g = g*(1 - ob) + luma*ob
    vfmadd213%2 %1 %+ 2, %1 %+ 5, %1 %+ 3       ; b = b*(1 - ob) + luma*ob
%endmacro

; Operator core macros: inputs r(0), g(1), b(2); outputs r(0), g(1), b(2)
; %1 = register prefix (m, xm), %2 = instruction suffix (ps, ss), %3 = is_avx512 (0/1)
%macro OP_HABLE 3
    vmax%2      %1 %+ 3, %1 %+ 0, %1 %+ 1
    vmax%2      %1 %+ 4, %1 %+ 2, %1 %+ 6
    vmax%2      %1 %+ 3, %1 %+ 3, %1 %+ 4       ; sig = max(max(r, g), max(b, 1e-6))
    vmovaps     %1 %+ 4, %1 %+ 8                ; c1
    vfmadd213%2 %1 %+ 4, %1 %+ 3, %1 %+ 9       ; num = c1 * sig + c0
    vmovaps     %1 %+ 5, %1 %+ 10               ; 0.15
    vfmadd213%2 %1 %+ 5, %1 %+ 3, %1 %+ 11      ; 0.15 * sig + 0.50
    vfmadd213%2 %1 %+ 5, %1 %+ 3, [ps_006]      ; den = sig*(0.15*sig + 0.50) + 0.06
    vdiv%2      %1 %+ 4, %1 %+ 4, %1 %+ 5       ; scale = num / den
    vmul%2      %1 %+ 0, %1 %+ 0, %1 %+ 4
    vmul%2      %1 %+ 1, %1 %+ 1, %1 %+ 4
    vmul%2      %1 %+ 2, %1 %+ 2, %1 %+ 4
%endmacro

%macro OP_MOBIUS 3
    vmax%2      %1 %+ 3, %1 %+ 0, %1 %+ 1
    vmax%2      %1 %+ 4, %1 %+ 2, %1 %+ 6
    vmax%2      %1 %+ 3, %1 %+ 3, %1 %+ 4       ; sig
    vadd%2      %1 %+ 4, %1 %+ 3, %1 %+ 9       ; sig + a
    vmul%2      %1 %+ 4, %1 %+ 4, %1 %+ 11      ; num = c * (sig + a)
    vadd%2      %1 %+ 5, %1 %+ 3, %1 %+ 10      ; sig + b
    vmul%2      %1 %+ 5, %1 %+ 5, %1 %+ 3       ; den = sig * (sig + b)
%if %3
    vcmpps      k1, %1 %+ 3, %1 %+ 8, 14        ; k1 = (sig > j) [GT_OQ]
    vmovaps     %1 %+ 3, %1 %+ 7                ; scale = 1.0f
    vdivps      %1 %+ 3{k1}, %1 %+ 4, %1 %+ 5   ; if (sig > j) scale = num / den
%else
    vdiv%2      %1 %+ 4, %1 %+ 4, %1 %+ 5       ; mobius_scale = num / den
    vcmp%2      %1 %+ 5, %1 %+ 3, %1 %+ 8, 14   ; mask = (sig > j) [GT_OQ]
    vblendvps   %1 %+ 3, %1 %+ 7, %1 %+ 4, %1 %+ 5
%endif
    vmul%2      %1 %+ 0, %1 %+ 0, %1 %+ 3
    vmul%2      %1 %+ 1, %1 %+ 1, %1 %+ 3
    vmul%2      %1 %+ 2, %1 %+ 2, %1 %+ 3
%endmacro

%macro OP_REINHARD 3
    vmax%2      %1 %+ 3, %1 %+ 0, %1 %+ 1
    vmax%2      %1 %+ 4, %1 %+ 2, %1 %+ 6
    vmax%2      %1 %+ 3, %1 %+ 3, %1 %+ 4       ; sig
    vadd%2      %1 %+ 3, %1 %+ 3, %1 %+ 8       ; sig + param
    vdiv%2      %1 %+ 3, %1 %+ 9, %1 %+ 3       ; scale = num / (sig + param)
    vmul%2      %1 %+ 0, %1 %+ 0, %1 %+ 3
    vmul%2      %1 %+ 1, %1 %+ 1, %1 %+ 3
    vmul%2      %1 %+ 2, %1 %+ 2, %1 %+ 3
%endmacro

%macro OP_CLIP 3
    vmax%2      %1 %+ 3, %1 %+ 0, %1 %+ 1
    vmax%2      %1 %+ 4, %1 %+ 2, %1 %+ 6
    vmax%2      %1 %+ 3, %1 %+ 3, %1 %+ 4       ; sig
    vmul%2      %1 %+ 4, %1 %+ 3, %1 %+ 8       ; sig * param
    vmax%2      %1 %+ 4, %1 %+ 4, %1 %+ 9       ; max(sig * param, 0.0)
    vmin%2      %1 %+ 4, %1 %+ 4, %1 %+ 7       ; min(..., 1.0)
    vdiv%2      %1 %+ 3, %1 %+ 4, %1 %+ 3       ; scale = mapped / sig
    vmul%2      %1 %+ 0, %1 %+ 0, %1 %+ 3
    vmul%2      %1 %+ 1, %1 %+ 1, %1 %+ 3
    vmul%2      %1 %+ 2, %1 %+ 2, %1 %+ 3
%endmacro

%macro OP_LINEAR 3
    vmul%2      %1 %+ 0, %1 %+ 0, %1 %+ 8
    vmul%2      %1 %+ 1, %1 %+ 1, %1 %+ 8
    vmul%2      %1 %+ 2, %1 %+ 2, %1 %+ 8
%endmacro

; Constant setup macros for each operator
%macro LOAD_CONSTS_hable 0
    vmovaps      m6, [ps_eps]
    vmovaps      m7, [ps_one]
    vbroadcastss m8,  [pq + 16]                 ; c1
    vbroadcastss m9,  [pq + 20]                 ; c0
    vmovaps      m10, [ps_015]
    vmovaps      m11, [ps_050]
%endmacro

%macro LOAD_CONSTS_mobius 0
    vmovaps      m6, [ps_eps]
    vmovaps      m7, [ps_one]
    vbroadcastss m8,  [pq + 16]                 ; j
    vbroadcastss m9,  [pq + 20]                 ; a
    vbroadcastss m10, [pq + 24]                 ; b
    vbroadcastss m11, [pq + 28]                 ; c
%endmacro

%macro LOAD_CONSTS_reinhard 0
    vmovaps      m6, [ps_eps]
    vmovaps      m7, [ps_one]
    vbroadcastss m8,  [pq + 16]                 ; param
    vbroadcastss m9,  [pq + 20]                 ; num = (peak + param) / peak
%endmacro

%macro LOAD_CONSTS_clip 0
    vmovaps      m6, [ps_eps]
    vmovaps      m7, [ps_one]
    vbroadcastss m8,  [pq + 16]                 ; param
    vxorps       m9, m9, m9                     ; 0.0f
%endmacro

%macro LOAD_CONSTS_linear 0
    vmovaps      m6, [ps_eps]
    vmovaps      m7, [ps_one]
    vbroadcastss m8,  [pq + 16]                 ; scale = param / peak
%endmacro

;-----------------------------------------------------------------------------
; FMA3 8-wide (+ 4-wide XMM + scalar VEX tail) generator
; %1 = lower-case op name, %2 = upper-case OP macro suffix
;-----------------------------------------------------------------------------
%macro TONEMAP_FMA3_FN 2
cglobal tonemap_%1, 8, 9, 16, dst_r, dst_g, dst_b, src_r, src_g, src_b, width, p, idx
    test        widthq, widthq
    jle .done

    LOAD_CONSTS_%1
    vmovss      xm0, [pq + 12]
    vxorps      xm1, xm1, xm1
    vcomiss     xm0, xm1
    ja .desat_init

    ; --- No-desat path ---
    xor         idxq, idxq
    sub         widthq, 8
    jl .nod_tail_check

    align 16
.nod_loop8:
    vmovups     m0, [src_rq + idxq*4]
    vmovups     m1, [src_gq + idxq*4]
    vmovups     m2, [src_bq + idxq*4]
    OP_%2       m, ps, 0
    vmovups     [dst_rq + idxq*4], m0
    vmovups     [dst_gq + idxq*4], m1
    vmovups     [dst_bq + idxq*4], m2
    add         idxq, 8
    cmp         idxq, widthq
    jle .nod_loop8

.nod_tail_check:
    add         widthq, 8
    sub         widthq, idxq
    jz .done
    cmp         widthq, 4
    jl .nod_scalar

    vmovups     xm0, [src_rq + idxq*4]
    vmovups     xm1, [src_gq + idxq*4]
    vmovups     xm2, [src_bq + idxq*4]
    OP_%2       xm, ps, 0
    vmovups     [dst_rq + idxq*4], xm0
    vmovups     [dst_gq + idxq*4], xm1
    vmovups     [dst_bq + idxq*4], xm2
    add         idxq, 4
    sub         widthq, 4
    jz .done

.nod_scalar:
    vmovss      xm0, [src_rq + idxq*4]
    vmovss      xm1, [src_gq + idxq*4]
    vmovss      xm2, [src_bq + idxq*4]
    OP_%2       xm, ss, 0
    vmovss      [dst_rq + idxq*4], xm0
    vmovss      [dst_gq + idxq*4], xm1
    vmovss      [dst_bq + idxq*4], xm2
    inc         idxq
    dec         widthq
    jnz .nod_scalar
    RET

    ; --- Desat path ---
.desat_init:
    vbroadcastss m12, [pq + 12]                 ; desat
    vbroadcastss m13, [pq +  0]                 ; cr
    vbroadcastss m14, [pq +  4]                 ; cg
    vbroadcastss m15, [pq +  8]                 ; cb

    xor         idxq, idxq
    sub         widthq, 8
    jl .des_tail_check

    align 16
.des_loop8:
    vmovups     m0, [src_rq + idxq*4]
    vmovups     m1, [src_gq + idxq*4]
    vmovups     m2, [src_bq + idxq*4]
    DESAT_STEP  m, ps
    OP_%2       m, ps, 0
    vmovups     [dst_rq + idxq*4], m0
    vmovups     [dst_gq + idxq*4], m1
    vmovups     [dst_bq + idxq*4], m2
    add         idxq, 8
    cmp         idxq, widthq
    jle .des_loop8

.des_tail_check:
    add         widthq, 8
    sub         widthq, idxq
    jz .done
    cmp         widthq, 4
    jl .des_scalar

    vmovups     xm0, [src_rq + idxq*4]
    vmovups     xm1, [src_gq + idxq*4]
    vmovups     xm2, [src_bq + idxq*4]
    DESAT_STEP  xm, ps
    OP_%2       xm, ps, 0
    vmovups     [dst_rq + idxq*4], xm0
    vmovups     [dst_gq + idxq*4], xm1
    vmovups     [dst_bq + idxq*4], xm2
    add         idxq, 4
    sub         widthq, 4
    jz .done

.des_scalar:
    vmovss      xm0, [src_rq + idxq*4]
    vmovss      xm1, [src_gq + idxq*4]
    vmovss      xm2, [src_bq + idxq*4]
    DESAT_STEP  xm, ss
    OP_%2       xm, ss, 0
    vmovss      [dst_rq + idxq*4], xm0
    vmovss      [dst_gq + idxq*4], xm1
    vmovss      [dst_bq + idxq*4], xm2
    inc         idxq
    dec         widthq
    jnz .des_scalar

.done:
    RET
%endmacro

%if HAVE_FMA3_EXTERNAL
INIT_YMM fma3
TONEMAP_FMA3_FN hable,    HABLE
TONEMAP_FMA3_FN mobius,   MOBIUS
TONEMAP_FMA3_FN reinhard, REINHARD
TONEMAP_FMA3_FN clip,     CLIP
TONEMAP_FMA3_FN linear,   LINEAR
%endif

;-----------------------------------------------------------------------------
; AVX-512F 16-wide (+ opmask k7 masked tail) generator
; %1 = lower-case op name, %2 = upper-case OP macro suffix
;-----------------------------------------------------------------------------
%macro TONEMAP_AVX512_FN 2
cglobal tonemap_%1, 8, 9, 16, dst_r, dst_g, dst_b, src_r, src_g, src_b, width, p, idx
    test        widthq, widthq
    jle .done

    LOAD_CONSTS_%1
    vmovss      xm0, [pq + 12]
    vxorps      xm1, xm1, xm1
    vcomiss     xm0, xm1
    ja .desat_init

    ; --- No-desat path ---
    xor         idxq, idxq
    sub         widthq, 16
    jl .nod_tail

    align 16
.nod_loop16:
    vmovups     m0, [src_rq + idxq*4]
    vmovups     m1, [src_gq + idxq*4]
    vmovups     m2, [src_bq + idxq*4]
    OP_%2       m, ps, 1
    vmovups     [dst_rq + idxq*4], m0
    vmovups     [dst_gq + idxq*4], m1
    vmovups     [dst_bq + idxq*4], m2
    add         idxq, 16
    cmp         idxq, widthq
    jle .nod_loop16

.nod_tail:
    add         widthq, 16
    sub         widthq, idxq
    jz .done
    lea         pq, [tail_mask_16]
    kmovw       k7, [pq + widthq*2]
    vmovups     m0{k7}{z}, [src_rq + idxq*4]
    vmovups     m1{k7}{z}, [src_gq + idxq*4]
    vmovups     m2{k7}{z}, [src_bq + idxq*4]
    OP_%2       m, ps, 1
    vmovups     [dst_rq + idxq*4]{k7}, m0
    vmovups     [dst_gq + idxq*4]{k7}, m1
    vmovups     [dst_bq + idxq*4]{k7}, m2
    RET

    ; --- Desat path ---
.desat_init:
    vbroadcastss m12, [pq + 12]                 ; desat
    vbroadcastss m13, [pq +  0]                 ; cr
    vbroadcastss m14, [pq +  4]                 ; cg
    vbroadcastss m15, [pq +  8]                 ; cb

    xor         idxq, idxq
    sub         widthq, 16
    jl .des_tail

    align 16
.des_loop16:
    vmovups     m0, [src_rq + idxq*4]
    vmovups     m1, [src_gq + idxq*4]
    vmovups     m2, [src_bq + idxq*4]
    DESAT_STEP  m, ps
    OP_%2       m, ps, 1
    vmovups     [dst_rq + idxq*4], m0
    vmovups     [dst_gq + idxq*4], m1
    vmovups     [dst_bq + idxq*4], m2
    add         idxq, 16
    cmp         idxq, widthq
    jle .des_loop16

.des_tail:
    add         widthq, 16
    sub         widthq, idxq
    jz .done
    lea         pq, [tail_mask_16]
    kmovw       k7, [pq + widthq*2]
    vmovups     m0{k7}{z}, [src_rq + idxq*4]
    vmovups     m1{k7}{z}, [src_gq + idxq*4]
    vmovups     m2{k7}{z}, [src_bq + idxq*4]
    DESAT_STEP  m, ps
    OP_%2       m, ps, 1
    vmovups     [dst_rq + idxq*4]{k7}, m0
    vmovups     [dst_gq + idxq*4]{k7}, m1
    vmovups     [dst_bq + idxq*4]{k7}, m2

.done:
    RET
%endmacro

%if HAVE_AVX512_EXTERNAL
INIT_ZMM avx512
TONEMAP_AVX512_FN hable,    HABLE
TONEMAP_AVX512_FN mobius,   MOBIUS
TONEMAP_AVX512_FN reinhard, REINHARD
TONEMAP_AVX512_FN clip,     CLIP
TONEMAP_AVX512_FN linear,   LINEAR
%endif

%endif ; ARCH_X86_64
