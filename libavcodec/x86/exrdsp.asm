;******************************************************************************
;* X86 Optimized functions for Open Exr Decoder
;* Copyright (c) 2006 Industrial Light & Magic, a division of Lucas Digital Ltd. LLC
;*
;* reorder_pixels, predictor based on patch by John Loy
;* port to ASM by Jokyo Images support by CNC - French National Center for Cinema
;*
;* predictor AVX/AVX2 by Henrik Gramner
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

SECTION_RODATA 32

pb_w7_bcast:   db 14,15,14,15,14,15,14,15,14,15,14,15,14,15,14,15
               db 14,15,14,15,14,15,14,15,14,15,14,15,14,15,14,15
pb_wav_deint:  db 0,1, 4,5, 8,9, 12,13, 2,3, 6,7, 10,11, 14,15
               db 0,1, 4,5, 8,9, 12,13, 2,3, 6,7, 10,11, 14,15

pb_b44_gather: db -1,-1, 1,0, 2,1, -1,2, -1,3, 4,3, 5,4, -1,5
               db -1,6,  7,6, 8,7, -1,8, -1,9, 10,9, 11,10, -1,11
pw_b44_mul:    times 4 dw 0x0040, 0x1000, 0x0400, 0x0100
pw_b44_mask:   dw 0x0000
               times 15 dw 0x003f
pw_b44_bias:   dw 0x0000
               times 15 dw 0x0020
pw_7fff:       times 16 dw 0x7fff
pw_8000:       times 16 dw 0x8000
pw_mask16:     dw 0x0000, 0x0001, 0x0003, 0x0007, 0x000f, 0x001f, 0x003f, 0x007f
               dw 0x00ff, 0x01ff, 0x03ff, 0x07ff, 0x0fff, 0x1fff, 0x3fff, 0x7fff

pf_csc_r:      times 8 dd 0x3fc98fc5        ; 1.5747f
pf_csc_gu:     times 8 dd 0x3e3fcb92        ; 0.1873f
pf_csc_gv:     times 8 dd 0x3eefb7e9        ; 0.4682f
pf_csc_b:      times 8 dd 0x3fed844d        ; 1.8556f
pf_one:        times 8 dd 0x3f800000        ; 1.0f
pf_2p2:        times 8 dd 0x400ccccd        ; 2.2f
pf_48:         times 8 dd 0x42400000        ; 48.0f
pf_khi:        times 8 dd 0x404b21a8        ; (float)log2((double)expf(2.2f))
pf_klo:        times 8 dd 0xb37390c6        ; (float)(log2((double)expf(2.2f)) - K_hi)
pf_cl0:        times 8 dd 0x404b21a6
pf_cl1:        times 8 dd 0xbfcb21a5
pf_cl2:        times 8 dd 0x3f876d96
pf_cl3:        times 8 dd 0xbf4b2655
pf_cl4:        times 8 dd 0x3f21fd84
pf_cl5:        times 8 dd 0xbf067b81
pf_cl6:        times 8 dd 0x3ef56d1e
pf_cl7:        times 8 dd 0xbeeb44a3
pf_cl8:        times 8 dd 0x3e89f91a
pf_ce0:        times 8 dd 0x3f317218
pf_ce1:        times 8 dd 0x3e75fdee
pf_ce2:        times 8 dd 0x3d63576b
pf_ce3:        times 8 dd 0x3c1d9662
pf_ce4:        times 8 dd 0x3aafa26e
pf_ce5:        times 8 dd 0x39212c6c

pd_abs:        times 8 dd 0x7fffffff
pd_sign:       times 8 dd 0x80000000
pd_sqrt05:     times 8 dd 0x3f3504f3
pd_m150:       times 8 dd -150
pd_p150:       times 8 dd 150
pd_127:        times 8 dd 127
pd_tiny_lim:   times 8 dd 0x39b00000
pd_norm_lo:    times 8 dd 0x3c4fffff
pd_norm_hi:    times 8 dd 0x40c00000
pd_1fff:       times 8 dd 0x00001fff
pd_17:         times 8 dd 17
pd_chk_trunc:  times 8 dd 8
pd_chk_rne:    times 8 dd 0x00001008
pd_hsub_trunc: times 8 dd 0x38000000
pd_hsub_rne:   times 8 dd 0x37fff000

cextern pb_15
cextern pb_80
cextern pw_255

SECTION .text

;------------------------------------------------------------------------------
; void ff_reorder_pixels(uint8_t *dst, const uint8_t *src, ptrdiff_t size);
;------------------------------------------------------------------------------

INIT_XMM sse2
cglobal reorder_pixels, 3,4,3, dst, src1, size, src2
    lea                              src2q, [src1q+sizeq] ; src2 = src + 2 * half_size
    add                               dstq, sizeq         ; dst offset by size
    shr                              sizeq, 1             ; half_size
    add                              src1q, sizeq         ; offset src by half_size
    neg                              sizeq                ; size = offset for dst, src1, src2
.loop:
    mova                                m0, [src1q+sizeq]        ; load first part
    movu                                m1, [src2q+sizeq]        ; load second part
    SBUTTERFLY bw, 0, 1, 2                                       ; interleaved
    mova                 [dstq+2*sizeq   ], xm0                  ; copy to dst
    mova                 [dstq+2*sizeq+16], xm1
    add     sizeq, mmsize
    jl .loop
    RET

%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2
cglobal reorder_pixels, 3,4,6, dst, src1, size, src2
    shr             sizeq, 1                ; half_size
    lea             src2q, [src1q + sizeq]
    cmp             sizeq, 64
    jl .tail
.loop64:
    vmovdqa         m0, [src1q]
    vmovdqu         m1, [src2q]
    vmovdqa         m3, [src1q + 32]
    vmovdqu         m4, [src2q + 32]
    vpunpcklbw      m2, m0, m1
    vpunpckhbw      m0, m0, m1
    vmovdqa         [dstq     ], xm2
    vmovdqa         [dstq + 16], xm0
    vperm2i128      m2, m2, m0, 0x31
    vmovdqa         [dstq + 32], m2
    vpunpcklbw      m5, m3, m4
    vpunpckhbw      m3, m3, m4
    vmovdqa         [dstq + 64], xm5
    vmovdqa         [dstq + 80], xm3
    vperm2i128      m5, m5, m3, 0x31
    vmovdqa         [dstq + 96], m5
    add             src1q, 64
    add             src2q, 64
    add             dstq, 128
    sub             sizeq, 64
    cmp             sizeq, 64
    jge .loop64
.tail:
    test            sizeq, sizeq
    jle .done
.loop32:
    vmovdqa         m0, [src1q]
    vmovdqu         m1, [src2q]
    vpunpcklbw      m2, m0, m1
    vpunpckhbw      m0, m0, m1
    vmovdqa         [dstq     ], xm2
    vmovdqa         [dstq + 16], xm0
    vperm2i128      m2, m2, m0, 0x31
    vmovdqa         [dstq + 32], m2
    add             src1q, 32
    add             src2q, 32
    add             dstq, 64
    sub             sizeq, 32
    jg .loop32
.done:
    RET
%endif

;------------------------------------------------------------------------------
; void ff_predictor(uint8_t *src, ptrdiff_t size);
;------------------------------------------------------------------------------

%macro PREDICTOR_SSE 0
cglobal predictor, 2,2,5, src, size
    mova             m0, [pb_80]
    mova            xm1, [pb_15]
    mova            xm2, xm0
    add            srcq, sizeq
    neg           sizeq
.loop:
    pxor             m3, m0, [srcq + sizeq]
    pslldq           m4, m3, 1
    paddb            m3, m4
    pslldq           m4, m3, 2
    paddb            m3, m4
    pslldq           m4, m3, 4
    paddb            m3, m4
    pslldq           m4, m3, 8
    paddb            m2, m3
    paddb            m2, m4
    mova [srcq + sizeq], m2
    pshufb          xm2, xm1
    add           sizeq, mmsize
    jl .loop
    RET
%endmacro

INIT_XMM ssse3
PREDICTOR_SSE

INIT_XMM avx
PREDICTOR_SSE

%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2
cglobal predictor, 2,2,5, src, size
    mova             m0, [pb_80]
    mova            xm1, [pb_15]
    mova            xm2, xm0
    add            srcq, sizeq
    neg           sizeq
.loop:
    pxor             m3, m0, [srcq + sizeq]
    pslldq           m4, m3, 1
    paddb            m3, m4
    pslldq           m4, m3, 2
    paddb            m3, m4
    pslldq           m4, m3, 4
    paddb            m3, m4
    pslldq           m4, m3, 8
    paddb            m3, m4
    paddb           xm2, xm3
    vextracti128    xm4, m3, 1
    mova [srcq + sizeq], xm2
    pshufb          xm2, xm1
    paddb           xm2, xm4
    mova [srcq + sizeq + 16], xm2
    pshufb          xm2, xm1
    add           sizeq, mmsize
    jl .loop
    RET
%endif

;------------------------------------------------------------------------------
; void ff_b44_unpack_block_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t src[14]);
;------------------------------------------------------------------------------

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
INIT_YMM avx2
cglobal b44_unpack_block, 3,5,6, dst, stride, src, tmp, shift
    movzx           shiftd, byte [srcq + 2]
    movzx           tmpd, word [srcq]
    shr             shiftd, 2
    rol             tmpw, 8
    and             shiftd, 15
    vmovq           xm0, [srcq + 2]
    vpinsrd         xm0, xm0, dword [srcq + 10], 2
    vinserti128     m0, m0, xm0, 1
    vpshufb         m0, m0, [pb_b44_gather]
    vpmulhuw        m0, m0, [pw_b44_mul]
    vpand           m0, m0, [pw_b44_mask]
    vpsubw          m0, m0, [pw_b44_bias]
    vmovd           xm5, shiftd
    vpsllw          m0, m0, xm5
    vextracti128    xm2, m0, 1              ; [col2 | col3]
    vpinsrw         xm0, xm0, tmpd, 0       ; [s0, d01, d02, d03 | col1]
    vpsllq          xm4, xm0, 16
    vpaddw          xm4, xm0, xm4
    vpsllq          xm5, xm4, 32
    vpaddw          xm4, xm4, xm5           ; low qword = col0 [s0, s4, s8, s12]
    vpsrldq         xm1, xm0, 8             ; low qword = col1_d
    vpaddw          xm1, xm1, xm4           ; low qword = col1 [s1, s5, s9, s13]
    vpaddw          xm3, xm2, xm1           ; low qword = col2 [s2, s6, s10, s14]
    vpsrldq         xm2, xm2, 8             ; low qword = col3_d
    vpaddw          xm2, xm2, xm3           ; low qword = col3 [s3, s7, s11, s15]
    vpunpcklqdq     xm0, xm4, xm1           ; [col0 | col1]
    vpunpcklqdq     xm2, xm3, xm2           ; [col2 | col3]
    vinserti128     m0, m0, xm2, 1
    vpsraw          m1, m0, 15
    vpxor           m0, m0, [pw_8000]
    vpandn          m1, m1, [pw_7fff]
    vpxor           m0, m0, m1
    vextracti128    xm1, m0, 1              ; [col2 | col3]
    vpsrldq         xm2, xm0, 8             ; [col1 | 0]
    vpsrldq         xm3, xm1, 8             ; [col3 | 0]
    vpunpcklwd      xm0, xm0, xm2           ; [s0,s1, s4,s5, s8,s9, s12,s13]
    vpunpcklwd      xm1, xm1, xm3           ; [s2,s3, s6,s7, s10,s11, s14,s15]
    vpunpckldq      xm2, xm0, xm1           ; [row0 | row1]
    vpunpckhdq      xm3, xm0, xm1           ; [row2 | row3]
    vmovq           [dstq], xm2
    vmovhps         [dstq + strideq], xm2
    lea             dstq, [dstq + strideq*2]
    vmovq           [dstq], xm3
    vmovhps         [dstq + strideq], xm3
    RET

;------------------------------------------------------------------------------
; void ff_wav_decode_14_p1_avx2(uint16_t *r0, uint16_t *r1, int nx);
; void ff_wav_decode_16_p1_avx2(uint16_t *r0, uint16_t *r1, int nx);
;------------------------------------------------------------------------------

%macro WAV_DECODE_P1 1 ; 14 or 16
%if %1 == 14
cglobal wav_decode_%1_p1, 3,5,7, r0, r1, nx, t0, t1
%else
cglobal wav_decode_%1_p1, 3,5,8, r0, r1, nx, t0, t1
    vmovdqa         m7, [pw_8000]
%endif
    cmp             nxd, 32
    jl .tail_pairs
    vmovdqa         m6, [pb_wav_deint]
.loop32:
    vmovdqu         m0, [r0q     ]
    vmovdqu         m1, [r0q + 32]
    vmovdqu         m2, [r1q     ]
    vmovdqu         m3, [r1q + 32]
%if %1 == 14
    vpsraw          m4, m2, 1
    vpsraw          m5, m3, 1
    vpsubw          m4, m0, m4
    vpsubw          m5, m1, m5
    vpaddw          m0, m4, m2
    vpaddw          m1, m5, m3
%else
    ; Defer ^0x8000 on vertical i00: cancels with horizontal ^0x8000 on r0_even!
    vpsrlw          m4, m2, 1
    vpsrlw          m5, m3, 1
    vpsubw          m4, m0, m4
    vpsubw          m5, m1, m5
    vpaddw          m0, m4, m2
    vpaddw          m1, m5, m3
%endif
    vpshufb         m0, m0, m6
    vpshufb         m1, m1, m6
    vpunpcklqdq     m2, m0, m1
    vpunpckhqdq     m3, m0, m1
%if %1 == 14
    vpsraw          m0, m3, 1
    vpsubw          m0, m2, m0
    vpaddw          m2, m0, m3
%else
    vpxor           m3, m3, m7              ; i01 (exact)
    vpsrlw          m0, m3, 1
    vpsubw          m0, m2, m0              ; r0_odd ^ 0x8000
    vpaddw          m2, m0, m3              ; r0_even (exact!)
    vpxor           m0, m0, m7              ; r0_odd (exact)
%endif
    vpunpcklwd      m1, m2, m0
    vpunpckhwd      m3, m2, m0
    vmovdqu         [r0q     ], m1
    vmovdqu         [r0q + 32], m3
    vpshufb         m4, m4, m6
    vpshufb         m5, m5, m6
    vpunpcklqdq     m2, m4, m5
    vpunpckhqdq     m3, m4, m5
%if %1 == 14
    vpsraw          m0, m3, 1
    vpsubw          m0, m2, m0
    vpaddw          m2, m0, m3
%else
    vpsrlw          m0, m3, 1
    vpsubw          m0, m2, m0
    vpaddw          m2, m0, m3
    vpxor           m2, m2, m7
%endif
    vpunpcklwd      m1, m2, m0
    vpunpckhwd      m3, m2, m0
    vmovdqu         [r1q     ], m1
    vmovdqu         [r1q + 32], m3
    add             r0q, 64
    add             r1q, 64
    sub             nxd, 32
    cmp             nxd, 32
    jge .loop32

.tail_pairs:
    cmp             nxd, 2
    jl .tail_odd
.pair_loop:
    vmovd           xm0, [r0q]              ; [r0[0], r0[1]]
    vmovd           xm1, [r1q]              ; [r1[0], r1[1]]
%if %1 == 14
    vpsraw          xm2, xm1, 1
    vpsubw          xm2, xm0, xm2           ; [i10, i11]
    vpaddw          xm0, xm2, xm1           ; [i00, i01]
%else
    vpsrlw          xm2, xm1, 1
    vpsubw          xm2, xm0, xm2           ; [i10, i11]
    vpaddw          xm0, xm2, xm1
    vpxor           xm0, xm0, xm7           ; [i00, i01]
%endif
    vpunpckldq      xm0, xm0, xm2           ; [i00, i01, i10, i11]
    vpsrld          xm3, xm0, 16            ; [i01, 0, i11, 0]
%if %1 == 14
    vpsraw          xm4, xm3, 1
    vpsubw          xm4, xm0, xm4           ; [b0, ?, b1, ?]
    vpaddw          xm5, xm4, xm3           ; [a0, ?, a1, ?]
%else
    vpsrlw          xm4, xm3, 1
    vpsubw          xm4, xm0, xm4           ; [b0, ?, b1, ?]
    vpaddw          xm5, xm4, xm3
    vpxor           xm5, xm5, xm7           ; [a0, ?, a1, ?]
%endif
    vpslld          xm4, xm4, 16            ; [0, b0, 0, b1]
    vpblendw        xm5, xm5, xm4, 0xaa     ; [a0, b0, a1, b1]
    vmovd           [r0q], xm5
    vpextrd         [r1q], xm5, 1
    add             r0q, 4
    add             r1q, 4
    sub             nxd, 2
    cmp             nxd, 2
    jge .pair_loop

.tail_odd:
    test            nxd, 1
    jz .done
    movzx           t0d, word [r0q]
%if %1 == 14
    movsx           t1d, word [r1q]
    mov             nxd, t1d
    sar             nxd, 1
    sub             t0d, nxd
    mov             [r1q], t0w
    add             t0d, t1d
    mov             [r0q], t0w
%else
    movzx           t1d, word [r1q]
    mov             nxd, t1d
    shr             nxd, 1
    sub             t0d, nxd
    mov             [r1q], t0w
    add             t0d, t1d
    xor             t0d, 0x8000
    mov             [r0q], t0w
%endif
.done:
    RET
%endmacro

WAV_DECODE_P1 14
WAV_DECODE_P1 16

;------------------------------------------------------------------------------
; void ff_wav_decode_14_p2_avx2(uint16_t *r0, uint16_t *r1, int nx);
; void ff_wav_decode_16_p2_avx2(uint16_t *r0, uint16_t *r1, int nx);
;------------------------------------------------------------------------------

%macro WAV_DECODE_P2 1 ; 14 or 16
%if %1 == 14
cglobal wav_decode_%1_p2, 3,5,6, r0, r1, nx, t0, t1
%else
cglobal wav_decode_%1_p2, 3,5,7, r0, r1, nx, t0, t1
    vmovdqa         m6, [pw_8000]
%endif
    cmp             nxd, 16
    jl .tail_quads
.loop16:
    vmovdqu         m0, [r0q]               ; [a0,u0,b0,u1, a1,u2,b1,u3 | ...]
    vmovdqu         m1, [r1q]
%if %1 == 14
    vpsraw          m2, m1, 1
    vpsubw          m2, m0, m2              ; i1
    vpaddw          m3, m2, m1              ; i0
%else
    vpsrlw          m2, m1, 1
    vpsubw          m2, m0, m2              ; i1
    vpaddw          m3, m2, m1
    vpxor           m3, m3, m6              ; i0
%endif
    ; Horizontal pass row 0: align b (word 2,6) with a (word 0,4) via vpsrlq 32
    vpsrlq          m4, m3, 32
%if %1 == 14
    vpsraw          m5, m4, 1
    vpsubw          m5, m3, m5              ; r0_b in words 0,4
    vpaddw          m3, m5, m4              ; r0_a in words 0,4
%else
    vpsrlw          m5, m4, 1
    vpsubw          m5, m3, m5
    vpaddw          m3, m5, m4
    vpxor           m3, m3, m6
%endif
    vpsllq          m5, m5, 32              ; r0_b in words 2,6
    vpblendw        m3, m3, m5, 0x44
    vpblendw        m3, m3, m0, 0xaa        ; restore untouched odd words
    vmovdqu         [r0q], m3

    ; Horizontal pass row 1
    vpsrlq          m4, m2, 32
%if %1 == 14
    vpsraw          m5, m4, 1
    vpsubw          m5, m2, m5              ; r1_b
    vpaddw          m2, m5, m4              ; r1_a
%else
    vpsrlw          m5, m4, 1
    vpsubw          m5, m2, m5
    vpaddw          m2, m5, m4
    vpxor           m2, m2, m6
%endif
    vpsllq          m5, m5, 32
    vpblendw        m2, m2, m5, 0x44
    vpblendw        m2, m2, m1, 0xaa        ; restore untouched odd words
    vmovdqu         [r1q], m2

    add             r0q, 32
    add             r1q, 32
    sub             nxd, 16
    cmp             nxd, 16
    jge .loop16

.tail_quads:
    cmp             nxd, 4
    jl .tail_half
.quad_loop:
    vmovq           xm0, [r0q]              ; [a, u0, b, u1]
    vmovq           xm1, [r1q]
%if %1 == 14
    vpsraw          xm2, xm1, 1
    vpsubw          xm2, xm0, xm2           ; i1
    vpaddw          xm3, xm2, xm1           ; i0
%else
    vpsrlw          xm2, xm1, 1
    vpsubw          xm2, xm0, xm2
    vpaddw          xm3, xm2, xm1
    vpxor           xm3, xm3, xm6
%endif
    vpsrlq          xm4, xm3, 32
%if %1 == 14
    vpsraw          xm5, xm4, 1
    vpsubw          xm5, xm3, xm5
    vpaddw          xm3, xm5, xm4
%else
    vpsrlw          xm5, xm4, 1
    vpsubw          xm5, xm3, xm5
    vpaddw          xm3, xm5, xm4
    vpxor           xm3, xm3, xm6
%endif
    vpsllq          xm5, xm5, 32
    vpblendw        xm3, xm3, xm5, 0x44
    vpblendw        xm3, xm3, xm0, 0xaa
    vmovq           [r0q], xm3

    vpsrlq          xm4, xm2, 32
%if %1 == 14
    vpsraw          xm5, xm4, 1
    vpsubw          xm5, xm2, xm5
    vpaddw          xm2, xm5, xm4
%else
    vpsrlw          xm5, xm4, 1
    vpsubw          xm5, xm2, xm5
    vpaddw          xm2, xm5, xm4
    vpxor           xm2, xm2, xm6
%endif
    vpsllq          xm5, xm5, 32
    vpblendw        xm2, xm2, xm5, 0x44
    vpblendw        xm2, xm2, xm1, 0xaa
    vmovq           [r1q], xm2

    add             r0q, 8
    add             r1q, 8
    sub             nxd, 4
    cmp             nxd, 4
    jge .quad_loop

.tail_half:
    test            nxd, 2
    jz .done
    movzx           t0d, word [r0q]
%if %1 == 14
    movsx           t1d, word [r1q]
    mov             nxd, t1d
    sar             nxd, 1
    sub             t0d, nxd
    mov             [r1q], t0w
    add             t0d, t1d
    mov             [r0q], t0w
%else
    movzx           t1d, word [r1q]
    mov             nxd, t1d
    shr             nxd, 1
    sub             t0d, nxd
    mov             [r1q], t0w
    add             t0d, t1d
    xor             t0d, 0x8000
    mov             [r0q], t0w
%endif
.done:
    RET
%endmacro

WAV_DECODE_P2 14
WAV_DECODE_P2 16

;------------------------------------------------------------------------------
; void ff_wav_decode_14_ox2_p1_avx2(uint16_t *r0, uint16_t *r1, int nx);
; void ff_wav_decode_16_ox2_p1_avx2(uint16_t *r0, uint16_t *r1, int nx);
; Fused dual-halfword (FLOAT/UINT32, ox=2, p=1) Haar inverse wavelet.
; nx = number of 32-bit pixels (2*nx uint16_t elements per row).
;------------------------------------------------------------------------------

%macro WAV_DECODE_OX2_P1 1 ; 14 or 16
%if %1 == 14
cglobal wav_decode_%1_ox2_p1, 3,3,6, r0, r1, nx
%else
cglobal wav_decode_%1_ox2_p1, 3,3,7, r0, r1, nx
    vmovdqa         m6, [pw_8000]
%endif
    cmp             nxd, 16
    jl .tail_pairs
.loop16:
    vmovdqu         m0, [r0q     ]          ; pixels 0..7
    vmovdqu         m1, [r0q + 32]          ; pixels 8..15
    vmovdqu         m2, [r1q     ]
    vmovdqu         m3, [r1q + 32]
%if %1 == 14
    vpsraw          m4, m2, 1
    vpsraw          m5, m3, 1
    vpsubw          m4, m0, m4
    vpsubw          m5, m1, m5
    vpaddw          m0, m4, m2
    vpaddw          m1, m5, m3
%else
    ; Deferred ^0x8000 on vertical i00
    vpsrlw          m4, m2, 1
    vpsrlw          m5, m3, 1
    vpsubw          m4, m0, m4
    vpsubw          m5, m1, m5
    vpaddw          m0, m4, m2
    vpaddw          m1, m5, m3
%endif
    ; Horizontal pass row 0: deinterleave even/odd 32-bit pixels
    vshufps         m2, m0, m1, 0x88        ; [p0,p2,p8,p10 | p4,p6,p12,p14]
    vshufps         m3, m0, m1, 0xdd        ; [p1,p3,p9,p11 | p5,p7,p13,p15]
%if %1 == 14
    vpsraw          m0, m3, 1
    vpsubw          m0, m2, m0
    vpaddw          m2, m0, m3
%else
    vpxor           m3, m3, m6              ; i01 exact
    vpsrlw          m0, m3, 1
    vpsubw          m0, m2, m0              ; r0_odd ^ 0x8000
    vpaddw          m2, m0, m3              ; r0_even exact
    vpxor           m0, m0, m6              ; r0_odd exact
%endif
    vpunpckldq      m1, m2, m0
    vpunpckhdq      m3, m2, m0
    vmovdqu         [r0q     ], m1
    vmovdqu         [r0q + 32], m3

    ; Horizontal pass row 1
    vshufps         m2, m4, m5, 0x88
    vshufps         m3, m4, m5, 0xdd
%if %1 == 14
    vpsraw          m0, m3, 1
    vpsubw          m0, m2, m0
    vpaddw          m2, m0, m3
%else
    vpsrlw          m0, m3, 1
    vpsubw          m0, m2, m0
    vpaddw          m2, m0, m3
    vpxor           m2, m2, m6
%endif
    vpunpckldq      m1, m2, m0
    vpunpckhdq      m3, m2, m0
    vmovdqu         [r1q     ], m1
    vmovdqu         [r1q + 32], m3

    add             r0q, 64
    add             r1q, 64
    sub             nxd, 16
    cmp             nxd, 16
    jge .loop16

.tail_pairs:
    cmp             nxd, 2
    jl .tail_odd
.pair_loop:
    vmovq           xm0, [r0q]              ; [lo0, hi0, lo1, hi1]
    vmovq           xm1, [r1q]
%if %1 == 14
    vpsraw          xm2, xm1, 1
    vpsubw          xm2, xm0, xm2           ; [i10_lo, i10_hi, i11_lo, i11_hi]
    vpaddw          xm0, xm2, xm1           ; [i00_lo, i00_hi, i01_lo, i01_hi]
%else
    vpsrlw          xm2, xm1, 1
    vpsubw          xm2, xm0, xm2
    vpaddw          xm0, xm2, xm1
    vpxor           xm0, xm0, xm6
%endif
    vpunpcklqdq     xm0, xm0, xm2           ; [i00, i01 | i10, i11] (32-bit pixels)
    vpsrlq          xm3, xm0, 32            ; [i01, 0   | i11, 0  ]
%if %1 == 14
    vpsraw          xm4, xm3, 1
    vpsubw          xm4, xm0, xm4           ; [b0, ? | b1, ?]
    vpaddw          xm5, xm4, xm3           ; [a0, ? | a1, ?]
%else
    vpsrlw          xm4, xm3, 1
    vpsubw          xm4, xm0, xm4
    vpaddw          xm5, xm4, xm3
    vpxor           xm5, xm5, xm6
%endif
    vpsllq          xm4, xm4, 32            ; [0, b0 | 0, b1]
    vpblendw        xm5, xm5, xm4, 0xcc     ; [a0, b0 | a1, b1]
    vmovq           [r0q], xm5
    vmovhps         [r1q], xm5
    add             r0q, 8
    add             r1q, 8
    sub             nxd, 2
    cmp             nxd, 2
    jge .pair_loop

.tail_odd:
    test            nxd, 1
    jz .done
    vmovd           xm0, [r0q]              ; [lo0, hi0]
    vmovd           xm1, [r1q]              ; [lo0', hi0']
%if %1 == 14
    vpsraw          xm2, xm1, 1
    vpsubw          xm2, xm0, xm2
    vpaddw          xm0, xm2, xm1
%else
    vpsrlw          xm2, xm1, 1
    vpsubw          xm2, xm0, xm2
    vpaddw          xm0, xm2, xm1
    vpxor           xm0, xm0, xm6
%endif
    vmovd           [r0q], xm0
    vmovd           [r1q], xm2
.done:
    RET
%endmacro

WAV_DECODE_OX2_P1 14
WAV_DECODE_OX2_P1 16

;------------------------------------------------------------------------------
; void ff_pxr24_half_avx2(uint8_t *dst, const uint8_t *hi, const uint8_t *lo, ptrdiff_t width);
;------------------------------------------------------------------------------

cglobal pxr24_half, 4,7,6, dst, hi, lo, w, acc, tmp, tmp2
    vpxor           m0, m0, m0
    cmp             wq, 16
    jl .tail
.loop16:
    vmovdqu         xm1, [loq]
    vmovdqu         xm2, [hiq]
    vpunpcklbw      xm3, xm1, xm2
    vpunpckhbw      xm4, xm1, xm2
    vinserti128     m1, m3, xm4, 1
    vpslldq         m2, m1, 2
    vpaddw          m1, m1, m2
    vpslldq         m2, m1, 4
    vpaddw          m1, m1, m2
    vpslldq         m2, m1, 8
    vpaddw          m1, m1, m2
    vpshufb         m2, m1, [pb_w7_bcast]
    vperm2i128      m3, m2, m2, 0x08
    vpaddw          m1, m1, m3
    vpaddw          m1, m1, m0
    vmovdqu         [dstq], m1
    vperm2i128      m3, m2, m2, 0x01
    vpaddw          m3, m3, m2
    vpaddw          m0, m0, m3
    add             loq, 16
    add             hiq, 16
    add             dstq, 32
    sub             wq, 16
    cmp             wq, 16
    jge .loop16
.tail:
    test            wq, wq
    jle .done
    vpextrw         accd, xm0, 0
.scalar:
    movzx           tmpd, byte [hiq]
    movzx           tmp2d, byte [loq]
    shl             tmpd, 8
    or              tmpd, tmp2d
    add             accd, tmpd
    mov             [dstq], accw
    inc             hiq
    inc             loq
    add             dstq, 2
    dec             wq
    jnz .scalar
.done:
    RET
%endif

;------------------------------------------------------------------------------
; void ff_dwa_idct_8x8_avx(float *block, const float coef[7]);
; Bit-exact IEEE-754 single-precision non-FMA 8x8 float IDCT
;------------------------------------------------------------------------------

%if ARCH_X86_64 && HAVE_AVX_EXTERNAL
%macro DWA_IDCT_1D_AVX 16 ; r0..r7, t0..t7 (reads coefq)
    vbroadcastss    %9,  [coefq + 8]        ; c
    vbroadcastss    %10, [coefq + 20]       ; f
    vmulps          %11, %9,  %3            ; alpha0 = c * r2
    vmulps          %12, %10, %3            ; alpha1 = f * r2
    vmulps          %13, %9,  %7            ; alpha2 = c * r6
    vmulps          %14, %10, %7            ; alpha3 = f * r6
    vaddps          %3,  %11, %14           ; r2 = theta1 = alpha0 + alpha3
    vsubps          %7,  %12, %13           ; r6 = theta2 = alpha1 - alpha2

    vbroadcastss    %9,  [coefq + 0]        ; a
    vaddps          %10, %1,  %5            ; r0 + r4
    vsubps          %11, %1,  %5            ; r0 - r4
    vmulps          %10, %9,  %10           ; theta0
    vmulps          %11, %9,  %11           ; theta3
    vaddps          %1,  %10, %3            ; r0 = gamma0
    vsubps          %5,  %10, %3            ; r4 = gamma3
    vaddps          %3,  %11, %7            ; r2 = gamma1
    vsubps          %7,  %11, %7            ; r6 = gamma2

    vbroadcastss    %13, [coefq + 4]        ; b
    vbroadcastss    %14, [coefq + 12]       ; d
    vbroadcastss    %15, [coefq + 16]       ; e
    vbroadcastss    %16, [coefq + 24]       ; g

    ; Term 1 (* r1)
    vmulps          %9,  %13, %2            ; b * r1
    vmulps          %10, %14, %2            ; d * r1
    vmulps          %11, %15, %2            ; e * r1
    vmulps          %12, %16, %2            ; g * r1

    ; Term 2 (* r3), using %2 (r1) as temp
    vmulps          %2,  %14, %4            ; d * r3
    vaddps          %9,  %9,  %2
    vmulps          %2,  %16, %4            ; g * r3
    vsubps          %10, %10, %2
    vmulps          %2,  %13, %4            ; b * r3
    vsubps          %11, %11, %2
    vmulps          %2,  %15, %4            ; e * r3
    vsubps          %12, %12, %2

    ; Term 3 (* r5), using %4 (r3) as temp
    vmulps          %4,  %15, %6            ; e * r5
    vaddps          %9,  %9,  %4
    vmulps          %4,  %13, %6            ; b * r5
    vsubps          %10, %10, %4
    vmulps          %4,  %16, %6            ; g * r5
    vaddps          %11, %11, %4
    vmulps          %4,  %14, %6            ; d * r5
    vaddps          %12, %12, %4

    ; Term 4 (* r7), using %6 (r5) as temp
    vmulps          %6,  %16, %8            ; g * r7
    vaddps          %9,  %9,  %6            ; beta0
    vmulps          %6,  %15, %8            ; e * r7
    vsubps          %10, %10, %6            ; beta1
    vmulps          %6,  %14, %8            ; d * r7
    vaddps          %11, %11, %6            ; beta2
    vmulps          %6,  %13, %8            ; b * r7
    vsubps          %12, %12, %6            ; beta3

    ; Final butterfly: r0=g0, r2=g1, r6=g2, r4=g3; t0..t3 = beta0..3
    vsubps          %8,  %1,  %9            ; out7 = g0 - beta0
    vaddps          %1,  %1,  %9            ; out0 = g0 + beta0
    vaddps          %2,  %3,  %10           ; out1 = g1 + beta1
    vsubps          %13, %3,  %10           ; out6 = g1 - beta1 (temp)
    vaddps          %3,  %7,  %11           ; out2 = g2 + beta2
    vsubps          %6,  %7,  %11           ; out5 = g2 - beta2
    vmovaps         %7,  %13                ; out6
    vaddps          %4,  %5,  %12           ; out3 = g3 + beta3
    vsubps          %5,  %5,  %12           ; out4 = g3 - beta3
%endmacro

%macro TRANSPOSE8X8PS 16 ; in0..7, out0..7
    vunpcklps       %9,  %1, %2
    vunpckhps       %10, %1, %2
    vunpcklps       %11, %3, %4
    vunpckhps       %12, %3, %4
    vunpcklps       %13, %5, %6
    vunpckhps       %14, %5, %6
    vunpcklps       %15, %7, %8
    vunpckhps       %16, %7, %8
    vshufps         %1,  %9,  %11, 0x44
    vshufps         %2,  %9,  %11, 0xee
    vshufps         %3,  %10, %12, 0x44
    vshufps         %4,  %10, %12, 0xee
    vshufps         %5,  %13, %15, 0x44
    vshufps         %6,  %13, %15, 0xee
    vshufps         %7,  %14, %16, 0x44
    vshufps         %8,  %14, %16, 0xee
    vperm2f128      %9,  %1, %5, 0x20
    vperm2f128      %10, %2, %6, 0x20
    vperm2f128      %11, %3, %7, 0x20
    vperm2f128      %12, %4, %8, 0x20
    vperm2f128      %13, %1, %5, 0x31
    vperm2f128      %14, %2, %6, 0x31
    vperm2f128      %15, %3, %7, 0x31
    vperm2f128      %16, %4, %8, 0x31
%endmacro

INIT_YMM avx
cglobal dwa_idct_8x8, 2,2,16, blk, coef
    vmovups         m0, [blkq + 0*32]
    vmovups         m1, [blkq + 1*32]
    vmovups         m2, [blkq + 2*32]
    vmovups         m3, [blkq + 3*32]
    vmovups         m4, [blkq + 4*32]
    vmovups         m5, [blkq + 5*32]
    vmovups         m6, [blkq + 6*32]
    vmovups         m7, [blkq + 7*32]

    DWA_IDCT_1D_AVX m0, m1, m2, m3, m4, m5, m6, m7, m8, m9, m10, m11, m12, m13, m14, m15
    TRANSPOSE8X8PS  m0, m1, m2, m3, m4, m5, m6, m7, m8, m9, m10, m11, m12, m13, m14, m15
    DWA_IDCT_1D_AVX m8, m9, m10, m11, m12, m13, m14, m15, m0, m1, m2, m3, m4, m5, m6, m7
    TRANSPOSE8X8PS  m8, m9, m10, m11, m12, m13, m14, m15, m0, m1, m2, m3, m4, m5, m6, m7

    vmovups         [blkq + 0*32], m0
    vmovups         [blkq + 1*32], m1
    vmovups         [blkq + 2*32], m2
    vmovups         [blkq + 3*32], m3
    vmovups         [blkq + 4*32], m4
    vmovups         [blkq + 5*32], m5
    vmovups         [blkq + 6*32], m6
    vmovups         [blkq + 7*32], m7
    RET

;------------------------------------------------------------------------------
; void ff_exr_float_to_half_f16c(uint16_t *dst, const float *src, ptrdiff_t n);
;------------------------------------------------------------------------------

%assign cpuflags_f16c cpuflags_avx
INIT_YMM f16c
cglobal exr_float_to_half, 3,4,4, dst, src, n, tmp
    cmp             nq, 32
    jl .loop8_check
.loop32:
    vmovups         m0, [srcq     ]
    vmovups         m1, [srcq + 32]
    vmovups         m2, [srcq + 64]
    vmovups         m3, [srcq + 96]
    vcvtps2ph       [dstq     ], m0, 0x00
    vcvtps2ph       [dstq + 16], m1, 0x00
    vcvtps2ph       [dstq + 32], m2, 0x00
    vcvtps2ph       [dstq + 48], m3, 0x00
    add             srcq, 128
    add             dstq, 64
    sub             nq, 32
    cmp             nq, 32
    jge .loop32
.loop8_check:
    cmp             nq, 8
    jl .tail4
.loop8:
    vmovups         m0, [srcq]
    vcvtps2ph       [dstq], m0, 0x00
    add             srcq, 32
    add             dstq, 16
    sub             nq, 8
    cmp             nq, 8
    jge .loop8
.tail4:
    cmp             nq, 4
    jl .tail1
    vmovups         xm0, [srcq]
    vcvtps2ph       [dstq], xm0, 0x00
    add             srcq, 16
    add             dstq, 8
    sub             nq, 4
.tail1:
    test            nq, nq
    jle .done
.scalar:
    vmovss          xm0, [srcq]
    vcvtps2ph       xm0, xm0, 0x00
    vmovd           tmpd, xm0
    mov             [dstq], tmpw
    add             srcq, 4
    add             dstq, 2
    dec             nq
    jnz .scalar
.done:
    RET

;------------------------------------------------------------------------------
; void ff_exr_half_to_float_f16c(float *dst, const uint16_t *src, ptrdiff_t n);
;------------------------------------------------------------------------------

cglobal exr_half_to_float, 3,4,4, dst, src, n, tmp
    cmp             nq, 32
    jl .loop8_check
.loop32:
    vcvtph2ps       m0, [srcq     ]
    vcvtph2ps       m1, [srcq + 16]
    vcvtph2ps       m2, [srcq + 32]
    vcvtph2ps       m3, [srcq + 48]
    vmovups         [dstq     ], m0
    vmovups         [dstq + 32], m1
    vmovups         [dstq + 64], m2
    vmovups         [dstq + 96], m3
    add             srcq, 64
    add             dstq, 128
    sub             nq, 32
    cmp             nq, 32
    jge .loop32
.loop8_check:
    cmp             nq, 8
    jl .tail4
.loop8:
    vcvtph2ps       m0, [srcq]
    vmovups         [dstq], m0
    add             srcq, 16
    add             dstq, 32
    sub             nq, 8
    cmp             nq, 8
    jge .loop8
.tail4:
    cmp             nq, 4
    jl .tail1
    vmovq           xm0, [srcq]
    vcvtph2ps       xm0, xm0
    vmovups         [dstq], xm0
    add             srcq, 8
    add             dstq, 16
    sub             nq, 4
.tail1:
    test            nq, nq
    jle .done
.scalar:
    movzx           tmpd, word [srcq]
    vmovd           xm0, tmpd
    vcvtph2ps       xm0, xm0
    vmovss          [dstq], xm0
    add             srcq, 2
    add             dstq, 4
    dec             nq
    jnz .scalar
.done:
    RET
%endif

;------------------------------------------------------------------------------
; void ff_exr_reorder_and_predict_avx2(uint8_t *dst, const uint8_t *src, ptrdiff_t size);
;------------------------------------------------------------------------------

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
INIT_YMM avx2
cglobal exr_reorder_and_predict, 3,7,6, dst, src, size, t2, nodd, tmp, val
    test            sizeq, sizeq
    jle .done
    movzx           tmpd, byte [srcq]
    mov             [dstq], tmpb            ; dst[0] = src[0]
    cmp             sizeq, 1
    je .done

    lea             tmpq, [sizeq + 1]
    shr             tmpq, 1                 ; half = (size + 1) >> 1
    lea             t2q, [dstq + tmpq]      ; t2 = dst + half
    mov             noddq, sizeq
    shr             noddq, 1                ; n_odd = size >> 1
    dec             tmpq
    movzx           vald, byte [srcq + tmpq*2] ; src[2 * (half - 1)]
    movzx           tmpd, byte [srcq + 1]
    sub             tmpd, vald
    xor             tmpd, 0x80
    mov             [t2q], tmpb             ; t2[0] = (src[1] - src[2*(half-1)]) ^ 0x80

    add             srcq, 2
    inc             dstq
    inc             t2q
    dec             noddq
    jz .check_odd

    cmp             noddq, 16
    jl .scalar_loop

    vmovdqa         m4, [pb_80]
    vmovdqa         m5, [pw_255]
    cmp             noddq, 32
    jl .tail16
.loop32:
    vmovdqu         m0, [srcq     ]
    vmovdqu         m1, [srcq + 32]
    vpsubb          m0, m0, [srcq - 2]
    vpsubb          m1, m1, [srcq + 30]
    vpxor           m0, m0, m4
    vpxor           m1, m1, m4
    vpand           m2, m0, m5
    vpand           m3, m1, m5
    vpackuswb       m2, m2, m3
    vpermq          m2, m2, 0xd8
    vmovdqu         [dstq], m2

    vpsrlw          m0, m0, 8
    vpsrlw          m1, m1, 8
    vpackuswb       m0, m0, m1
    vpermq          m0, m0, 0xd8
    vmovdqu         [t2q], m0

    add             srcq, 64
    add             dstq, 32
    add             t2q, 32
    sub             noddq, 32
    cmp             noddq, 32
    jge .loop32

.tail16:
    cmp             noddq, 16
    jl .scalar_pairs
    vmovdqu         xm0, [srcq     ]
    vmovdqu         xm1, [srcq + 16]
    vpsubb          xm0, xm0, [srcq - 2]
    vpsubb          xm1, xm1, [srcq + 14]
    vpxor           xm0, xm0, xm4
    vpxor           xm1, xm1, xm4
    vpand           xm2, xm0, xm5
    vpand           xm3, xm1, xm5
    vpackuswb       xm2, xm2, xm3
    vmovdqu         [dstq], xm2

    vpsrlw          xm0, xm0, 8
    vpsrlw          xm1, xm1, 8
    vpackuswb       xm0, xm0, xm1
    vmovdqu         [t2q], xm0

    add             srcq, 32
    add             dstq, 16
    add             t2q, 16
    sub             noddq, 16

.scalar_pairs:
    test            noddq, noddq
    jle .check_odd
.scalar_loop:
    movzx           tmpd, byte [srcq]
    movzx           vald, byte [srcq - 2]
    sub             tmpd, vald
    xor             tmpd, 0x80
    mov             [dstq], tmpb

    movzx           tmpd, byte [srcq + 1]
    movzx           vald, byte [srcq - 1]
    sub             tmpd, vald
    xor             tmpd, 0x80
    mov             [t2q], tmpb

    add             srcq, 2
    inc             dstq
    inc             t2q
    dec             noddq
    jnz .scalar_loop

.check_odd:
    test            sizeq, 1
    jz .done
    movzx           tmpd, byte [srcq]
    movzx           vald, byte [srcq - 2]
    sub             tmpd, vald
    xor             tmpd, 0x80
    mov             [dstq], tmpb
.done:
    RET

;------------------------------------------------------------------------------
; int64_t ff_exr_rle_compress_avx2(uint8_t *out, int64_t out_size,
;                                  const uint8_t *in, int64_t in_size);
;------------------------------------------------------------------------------

cglobal exr_rle_compress, 4,11,3, out, out_size, in, rem, o, cnt, maxc, lim, tmp, tmp2, tmp3
    xor             od, od
.main_loop:
    test            remq, remq
    jle .done
    cmp             remq, 3
    jl .short_lit

    movzx           tmpd, byte [inq]
    cmp             tmpb, byte [inq + 1]
    jne .start_lit
    cmp             tmpb, byte [inq + 2]
    jne .start_lit

    ; Repeat run >= 3
    mov             maxcq, 128
    cmp             remq, maxcq
    cmovl           maxcq, remq
    mov             cntq, 3
    vmovd           xm0, tmpd
    vpbroadcastb    m0, xm0
.run_vec32:
    lea             limq, [cntq + 32]
    cmp             limq, maxcq
    jg .run_vec16
    vpcmpeqb        m1, m0, [inq + cntq]
    vpmovmskb       tmp2d, m1
    not             tmp2d
    test            tmp2d, tmp2d
    jnz .run_found
    add             cntq, 32
    jmp .run_vec32
.run_vec16:
    lea             limq, [cntq + 16]
    cmp             limq, maxcq
    jg .run_scalar
    vpcmpeqb        xm1, xm0, [inq + cntq]
    vpmovmskb       tmp2d, xm1
    xor             tmp2d, 0xffff
    test            tmp2d, tmp2d
    jnz .run_found
    add             cntq, 16
.run_scalar:
    cmp             cntq, maxcq
    jge .emit_run
    cmp             tmpb, byte [inq + cntq]
    jne .emit_run
    inc             cntq
    jmp .run_scalar
.run_found:
    bsf             tmp2d, tmp2d
    add             cntq, tmp2q
.emit_run:
    lea             limq, [oq + 2]
    cmp             limq, out_sizeq
    jg .overflow
    lea             tmp2d, [cntd - 1]
    mov             byte [outq + oq], tmp2b
    mov             byte [outq + oq + 1], tmpb
    add             oq, 2
    add             inq, cntq
    sub             remq, cntq
    jmp .main_loop

.start_lit:
    mov             maxcq, 127
    cmp             remq, maxcq
    cmovl           maxcq, remq
    lea             limq, [remq - 2]
    cmp             limq, maxcq
    cmovg           limq, maxcq
    mov             cntq, 1
.lit_vec32:
    lea             tmp2q, [cntq + 32]
    cmp             tmp2q, limq
    jg .lit_vec16
    vmovdqu         m0, [inq + cntq]
    vmovdqu         m1, [inq + cntq + 1]
    vmovdqu         m2, [inq + cntq + 2]
    vpcmpeqb        m0, m0, m1
    vpcmpeqb        m1, m1, m2
    vpand           m0, m0, m1
    vpmovmskb       tmp2d, m0
    test            tmp2d, tmp2d
    jnz .lit_found
    add             cntq, 32
    jmp .lit_vec32
.lit_vec16:
    lea             tmp2q, [cntq + 16]
    cmp             tmp2q, limq
    jg .lit_scalar
    vmovdqu         xm0, [inq + cntq]
    vmovdqu         xm1, [inq + cntq + 1]
    vmovdqu         xm2, [inq + cntq + 2]
    vpcmpeqb        xm0, xm0, xm1
    vpcmpeqb        xm1, xm1, xm2
    vpand           xm0, xm0, xm1
    vpmovmskb       tmp2d, xm0
    test            tmp2d, tmp2d
    jnz .lit_found
    add             cntq, 16
.lit_scalar:
    cmp             cntq, limq
    jge .lit_reach_lim
    movzx           tmpd, byte [inq + cntq]
    cmp             tmpb, byte [inq + cntq + 1]
    jne .lit_next
    cmp             tmpb, byte [inq + cntq + 2]
    je .emit_lit
.lit_next:
    inc             cntq
    jmp .lit_scalar
.lit_found:
    bsf             tmp2d, tmp2d
    add             cntq, tmp2q
    jmp .emit_lit
.lit_reach_lim:
    mov             cntq, maxcq
    jmp .emit_lit
.short_lit:
    mov             cntq, remq
.emit_lit:
    lea             limq, [oq + cntq + 1]
    cmp             limq, out_sizeq
    jg .overflow
    mov             tmpd, cntd
    neg             tmpd
    mov             byte [outq + oq], tmpb
    lea             tmp2q, [outq + oq + 1]
    mov             tmp3q, inq
    mov             oq, limq
    add             inq, cntq
    sub             remq, cntq

    cmp             cntq, 32
    jl .copy16
.copy32:
    vmovdqu         m0, [tmp3q]
    vmovdqu         [tmp2q], m0
    add             tmp3q, 32
    add             tmp2q, 32
    sub             cntq, 32
    cmp             cntq, 32
    jge .copy32
.copy16:
    test            cntq, 16
    jz .copy8
    vmovdqu         xm0, [tmp3q]
    vmovdqu         [tmp2q], xm0
    add             tmp3q, 16
    add             tmp2q, 16
.copy8:
    test            cntq, 8
    jz .copy4
    mov             tmpq, [tmp3q]
    mov             [tmp2q], tmpq
    add             tmp3q, 8
    add             tmp2q, 8
.copy4:
    test            cntq, 4
    jz .copy2
    mov             tmpd, [tmp3q]
    mov             [tmp2q], tmpd
    add             tmp3q, 4
    add             tmp2q, 4
.copy2:
    test            cntq, 2
    jz .copy1
    mov             tmpw, [tmp3q]
    mov             [tmp2q], tmpw
    add             tmp3q, 2
    add             tmp2q, 2
.copy1:
    test            cntq, 1
    jz .main_loop
    mov             tmpb, [tmp3q]
    mov             [tmp2q], tmpb
    jmp .main_loop
.done:
    mov             rax, oq
    RET
.overflow:
    mov             rax, -1
    RET
%endif

;------------------------------------------------------------------------------
; Fused DWAA/DWAB CSC + to_linear (AVX2 + FMA3)
;------------------------------------------------------------------------------

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL && HAVE_FMA3_EXTERNAL

; Input: m0 = x, m9 = 0.0f
; Output: m0 = |x|, m1 = sign (0x80000000 where !(x > 0)), m3 = exp2(frac), m8 = k_f
; Clobbers: m2, m4, m5, m6, m7
%macro DWA_TO_LINEAR_CORE_AVX2 0
    vcmpps          m1, m0, m9, 0x1a        ; NGT_UQ: !(x > 0)
    vpand           m1, m1, [pd_sign]       ; sign bit
    vpand           m0, m0, [pd_abs]        ; ax = |x|
    vcmpps          m2, m0, [pf_one], 0x16  ; NLE_UQ: !(ax <= 1.0f) (gt1 or NaN)

    ; Branch 1 (ax <= 1.0f): 2.2f * log2(ax) = k_lo + frac_lo
    vpsubd          m3, m0, [pd_sqrt05]
    vpsrad          m3, m3, 23              ; ei
    vpslld          m4, m3, 23
    vpsubd          m4, m0, m4              ; mi in [sqrt(0.5), sqrt(2))
    vsubps          m4, m4, [pf_one]        ; f = m - 1.0f
    vcvtdq2ps       m3, m3                  ; ef

    vmovaps         m5, [pf_cl8]
    vfmadd213ps     m5, m4, [pf_cl7]
    vfmadd213ps     m5, m4, [pf_cl6]
    vfmadd213ps     m5, m4, [pf_cl5]
    vfmadd213ps     m5, m4, [pf_cl4]
    vfmadd213ps     m5, m4, [pf_cl3]
    vfmadd213ps     m5, m4, [pf_cl2]
    vfmadd213ps     m5, m4, [pf_cl1]
    vfmadd213ps     m5, m4, [pf_cl0]
    vmulps          m5, m5, m4              ; q = 2.2f * log2(1 + f)

    vmovaps         m6, [pf_2p2]
    vmulps          m7, m3, m6              ; p_hi = ef * 2.2f
    vfmsub213ps     m3, m6, m7              ; p_lo = fma(ef, 2.2f, -p_hi)
    vroundps        m8, m7, 0x08            ; k1 = rintf(p_hi)
    vsubps          m7, m7, m8              ; p_hi - k1
    vaddps          m5, m5, m3              ; q + p_lo
    vaddps          m7, m7, m5              ; r_lo
    vroundps        m4, m7, 0x08            ; k2 = rintf(r_lo)
    vsubps          m7, m7, m4              ; frac_lo = r_lo - k2
    vaddps          m8, m8, m4              ; k_lo = k1 + k2

    ; Branch 2 (ax > 1.0f or NaN): K * (ax - 1.0f) = k_hi + frac_hi
    vsubps          m3, m0, [pf_one]        ; d = ax - 1.0f
    vmovaps         m4, [pf_48]
    vminps          m3, m4, m3              ; min(48.0f, d) (preserves NaN!)
    vmovaps         m5, [pf_khi]
    vmulps          m4, m3, m5              ; p_hi = d * K_hi
    vmovaps         m6, m3
    vfmsub213ps     m6, m5, m4              ; p_err = fma(d, K_hi, -p_hi)
    vfmadd231ps     m6, m3, [pf_klo]        ; p_lo  = fma(d, K_lo, p_err)
    vroundps        m5, m4, 0x08            ; k1 = rintf(p_hi)
    vsubps          m4, m4, m5
    vaddps          m4, m4, m6              ; r_hi
    vroundps        m6, m4, 0x08            ; k2 = rintf(r_hi)
    vsubps          m4, m4, m6              ; frac_hi
    vaddps          m5, m5, m6              ; k_hi

    ; Select branch via m2 (gt1 or NaN)
    vblendvps       m7, m7, m4, m2          ; frac
    vblendvps       m8, m8, m5, m2          ; k_f

    ; Shared exp2(frac), degree 6
    vmovaps         m3, [pf_ce5]
    vfmadd213ps     m3, m7, [pf_ce4]
    vfmadd213ps     m3, m7, [pf_ce3]
    vfmadd213ps     m3, m7, [pf_ce2]
    vfmadd213ps     m3, m7, [pf_ce1]
    vfmadd213ps     m3, m7, [pf_ce0]
    vfmadd213ps     m3, m7, [pf_one]        ; m = exp2(frac)
%endmacro

%macro DWA_FINISH_FLOAT_AVX2 1 ; dst_mem
    vcvtps2dq       m8, m8
    vpmaxsd         m8, m8, [pd_m150]
    vpminsd         m8, m8, [pd_p150]
    vpsrad          m4, m8, 1               ; k1 = k >> 1
    vpsubd          m5, m8, m4              ; k2 = k - k1
    vpaddd          m4, m4, [pd_127]
    vpaddd          m5, m5, [pd_127]
    vpslld          m4, m4, 23
    vpslld          m5, m5, 23
    vmulps          m3, m3, m4
    vmulps          m3, m3, m5
    vorps           m3, m3, m1
    vmovups         %1, m3
%endmacro

; Uses m13 = chk_off, m14 = hsub, cntq = iter (0..7), maskq, tmpd
%macro DWA_FINISH_HALF_AVX2 2 ; dst_reg, ch_off (0, 8, or 16)
    vcvtps2dq       m8, m8
    vpslld          m8, m8, 23
    vpaddd          m3, m3, m8              ; f_approx bits

    vmovdqa         m4, [pd_tiny_lim]
    vpcmpgtd        m4, m4, m0              ; is_tiny = (ax < 0x39b00000)
    vmovdqa         m5, [pd_norm_lo]
    vpcmpgtd        m5, m0, m5              ; ax >= 0x3c500000
    vmovdqa         m6, [pd_norm_hi]
    vpcmpgtd        m6, m6, m0              ; ax < 0x40c00000
    vpand           m5, m5, m6              ; in_normal_range

    vpaddd          m6, m3, m13             ; f_approx + chk_off
    vpand           m6, m6, [pd_1fff]
    vmovdqa         m7, [pd_17]
    vpcmpgtd        m6, m7, m6              ; near_bndry = (chk <= 16)
    vpandn          m6, m6, m5              ; safe_normal = in_normal_range & ~near_bndry
    vpor            m5, m4, m6              ; safe = is_tiny | safe_normal
    vmovmskps       tmpd, m5
    xor             tmpd, 0xff              ; fail mask (bit i = 1 -> needs fixup)
    mov             byte [maskq + cntq + %2], tmpb

    vpsubd          m3, m3, m14             ; f_approx - 0x38000000 + bias
    vpsrld          m3, m3, 13
    vpandn          m3, m4, m3              ; zero magnitude if is_tiny
    vpsrld          m1, m1, 16              ; sign16
    vpor            m3, m3, m1
    vextracti128    xm4, m3, 1
    vpackusdw       xm3, xm3, xm4
    vmovdqu         [%1], xm3
%endmacro

INIT_YMM avx2
; void ff_dwa_csc_to_linear_float_avx2(float *dr, float *dg, float *db,
;                                      const float *y, const float *u, const float *v);
cglobal dwa_csc_to_linear_float, 6,7,13, dr, dg, db, y, u, v, cnt
    vpxor           m9, m9, m9
    xor             cntd, cntd
.loop:
    vmovups         m10, [yq + cntq]
    vmovups         m11, [uq + cntq]
    vmovups         m12, [vq + cntq]

    ; R = y + 1.5747f * v (strict non-FMA)
    vmulps          m0, m12, [pf_csc_r]
    vaddps          m0, m10, m0
    DWA_TO_LINEAR_CORE_AVX2
    DWA_FINISH_FLOAT_AVX2 [drq + cntq]

    ; G = (y - 0.1873f * u) - 0.4682f * v (strict non-FMA)
    vmulps          m0, m11, [pf_csc_gu]
    vsubps          m0, m10, m0
    vmulps          m1, m12, [pf_csc_gv]
    vsubps          m0, m0, m1
    DWA_TO_LINEAR_CORE_AVX2
    DWA_FINISH_FLOAT_AVX2 [dgq + cntq]

    ; B = y + 1.8556f * u (strict non-FMA)
    vmulps          m0, m11, [pf_csc_b]
    vaddps          m0, m10, m0
    DWA_TO_LINEAR_CORE_AVX2
    DWA_FINISH_FLOAT_AVX2 [dbq + cntq]

    add             cntq, 32
    cmp             cntq, 256
    jl .loop
    RET

; uint64_t ff_dwa_csc_to_linear_half_core_avx2(uint16_t *dr, uint16_t *dg, uint16_t *db,
;                                              const float *y, const float *u, const float *v,
;                                              uint64_t mask[3], int mode_rne);
cglobal dwa_csc_to_linear_half_core, 8,10,15, dr, dg, db, y, u, v, mask, mode, cnt, tmp
    vpxor           m9, m9, m9
    test            moded, moded
    jnz .rne
    vmovdqa         m13, [pd_chk_trunc]
    vmovdqa         m14, [pd_hsub_trunc]
    jmp .start
.rne:
    vmovdqa         m13, [pd_chk_rne]
    vmovdqa         m14, [pd_hsub_rne]
.start:
    xor             cntd, cntd
.loop:
    vmovups         m10, [yq]
    vmovups         m11, [uq]
    vmovups         m12, [vq]

    ; R = y + 1.5747f * v (strict non-FMA)
    vmulps          m0, m12, [pf_csc_r]
    vaddps          m0, m10, m0
    DWA_TO_LINEAR_CORE_AVX2
    DWA_FINISH_HALF_AVX2 drq, 0

    ; G = (y - 0.1873f * u) - 0.4682f * v (strict non-FMA)
    vmulps          m0, m11, [pf_csc_gu]
    vsubps          m0, m10, m0
    vmulps          m1, m12, [pf_csc_gv]
    vsubps          m0, m0, m1
    DWA_TO_LINEAR_CORE_AVX2
    DWA_FINISH_HALF_AVX2 dgq, 8

    ; B = y + 1.8556f * u (strict non-FMA)
    vmulps          m0, m11, [pf_csc_b]
    vaddps          m0, m10, m0
    DWA_TO_LINEAR_CORE_AVX2
    DWA_FINISH_HALF_AVX2 dbq, 16

    add             yq, 32
    add             uq, 32
    add             vq, 32
    add             drq, 16
    add             dgq, 16
    add             dbq, 16
    inc             cntq
    cmp             cntq, 8
    jl .loop

    mov             cntq, [maskq]
    or              cntq, [maskq + 8]
    or              cntq, [maskq + 16]
    mov             rax, cntq
    RET
%endif

;------------------------------------------------------------------------------
; AVX-512 kernels: ff_exr_reorder_and_predict_avx512, ff_exr_float_to_half_avx512
;------------------------------------------------------------------------------

%if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
INIT_ZMM avx512
cglobal exr_reorder_and_predict, 3,7,5, dst, src, size, t2, nodd, tmp, val
    test            sizeq, sizeq
    jle .done
    movzx           tmpd, byte [srcq]
    mov             [dstq], tmpb            ; dst[0] = src[0]
    cmp             sizeq, 1
    je .done

    lea             tmpq, [sizeq + 1]
    shr             tmpq, 1                 ; half = (size + 1) >> 1
    lea             t2q, [dstq + tmpq]      ; t2 = dst + half
    mov             noddq, sizeq
    shr             noddq, 1                ; n_odd = size >> 1
    dec             tmpq
    movzx           vald, byte [srcq + tmpq*2] ; src[2 * (half - 1)]
    movzx           tmpd, byte [srcq + 1]
    sub             tmpd, vald
    xor             tmpd, 0x80
    mov             [t2q], tmpb             ; t2[0] = (src[1] - src[2*(half-1)]) ^ 0x80

    add             srcq, 2
    inc             dstq
    inc             t2q
    dec             noddq
    jz .check_odd

    cmp             noddq, 16
    jl .scalar_loop

    mov             tmpd, 0x80
    vpbroadcastb    m4, tmpd                ; m4 = all 0x80
    cmp             noddq, 64
    jl .tail32
.loop64:
    vmovdqu8        m0, [srcq     ]
    vmovdqu8        m1, [srcq + 64]
    vpsubb          m0, m0, [srcq - 2]
    vpsubb          m1, m1, [srcq + 62]
    vpxorq          m0, m0, m4
    vpxorq          m1, m1, m4

    vpmovwb         ym2, m0
    vpmovwb         ym3, m1
    vinserti64x4    m2, m2, ym3, 1
    vmovdqu8        [dstq], m2

    vpsrlw          m0, m0, 8
    vpsrlw          m1, m1, 8
    vpmovwb         ym0, m0
    vpmovwb         ym3, m1
    vinserti64x4    m0, m0, ym3, 1
    vmovdqu8        [t2q], m0

    add             srcq, 128
    add             dstq, 64
    add             t2q, 64
    sub             noddq, 64
    cmp             noddq, 64
    jge .loop64

.tail32:
    cmp             noddq, 32
    jl .tail16
    vmovdqu8        m0, [srcq]
    vpsubb          m0, m0, [srcq - 2]
    vpxorq          m0, m0, m4
    vpmovwb         ym2, m0
    vmovdqu8        [dstq], ym2
    vpsrlw          m0, m0, 8
    vpmovwb         ym0, m0
    vmovdqu8        [t2q], ym0

    add             srcq, 64
    add             dstq, 32
    add             t2q, 32
    sub             noddq, 32

.tail16:
    cmp             noddq, 16
    jl .scalar_pairs
    vmovdqu8        ym0, [srcq]
    vpsubb          ym0, ym0, [srcq - 2]
    vpxorq          ym0, ym0, ym4
    vpmovwb         xm2, ym0
    vmovdqu8        [dstq], xm2
    vpsrlw          ym0, ym0, 8
    vpmovwb         xm0, ym0
    vmovdqu8        [t2q], xm0

    add             srcq, 32
    add             dstq, 16
    add             t2q, 16
    sub             noddq, 16

.scalar_pairs:
    test            noddq, noddq
    jle .check_odd
.scalar_loop:
    movzx           tmpd, byte [srcq]
    movzx           vald, byte [srcq - 2]
    sub             tmpd, vald
    xor             tmpd, 0x80
    mov             [dstq], tmpb

    movzx           tmpd, byte [srcq + 1]
    movzx           vald, byte [srcq - 1]
    sub             tmpd, vald
    xor             tmpd, 0x80
    mov             [t2q], tmpb

    add             srcq, 2
    inc             dstq
    inc             t2q
    dec             noddq
    jnz .scalar_loop

.check_odd:
    test            sizeq, 1
    jz .done
    movzx           tmpd, byte [srcq]
    movzx           vald, byte [srcq - 2]
    sub             tmpd, vald
    xor             tmpd, 0x80
    mov             [dstq], tmpb
.done:
    RET

cglobal exr_float_to_half, 3,4,4, dst, src, n, tmp
    cmp             nq, 64
    jl .loop16_check
.loop64:
    vmovups         m0, [srcq      ]
    vmovups         m1, [srcq +  64]
    vmovups         m2, [srcq + 128]
    vmovups         m3, [srcq + 192]
    vcvtps2ph       [dstq     ], m0, 0x00
    vcvtps2ph       [dstq + 32], m1, 0x00
    vcvtps2ph       [dstq + 64], m2, 0x00
    vcvtps2ph       [dstq + 96], m3, 0x00
    add             srcq, 256
    add             dstq, 128
    sub             nq, 64
    cmp             nq, 64
    jge .loop64
.loop16_check:
    cmp             nq, 16
    jl .tail
.loop16:
    vmovups         m0, [srcq]
    vcvtps2ph       [dstq], m0, 0x00
    add             srcq, 64
    add             dstq, 32
    sub             nq, 16
    cmp             nq, 16
    jge .loop16
.tail:
    test            nq, nq
    jle .done
    lea             tmpq, [pw_mask16]
    kmovw           k1, word [tmpq + nq*2]
    vmovups         m0{k1}{z}, [srcq]
    vcvtps2ph       [dstq]{k1}, m0, 0x00
.done:
    RET

;------------------------------------------------------------------------------
; void ff_exr_half_to_float_avx512(float *dst, const uint16_t *src, ptrdiff_t n);
;------------------------------------------------------------------------------

cglobal exr_half_to_float, 3,4,4, dst, src, n, tmp
    cmp             nq, 64
    jl .loop16_check
.loop64:
    vcvtph2ps       m0, [srcq     ]
    vcvtph2ps       m1, [srcq + 32]
    vcvtph2ps       m2, [srcq + 64]
    vcvtph2ps       m3, [srcq + 96]
    vmovups         [dstq      ], m0
    vmovups         [dstq +  64], m1
    vmovups         [dstq + 128], m2
    vmovups         [dstq + 192], m3
    add             srcq, 128
    add             dstq, 256
    sub             nq, 64
    cmp             nq, 64
    jge .loop64
.loop16_check:
    cmp             nq, 16
    jl .tail
.loop16:
    vcvtph2ps       m0, [srcq]
    vmovups         [dstq], m0
    add             srcq, 32
    add             dstq, 64
    sub             nq, 16
    cmp             nq, 16
    jge .loop16
.tail:
    test            nq, nq
    jle .done
    lea             tmpq, [pw_mask16]
    kmovw           k1, word [tmpq + nq*2]
    vcvtph2ps       m0{k1}{z}, [srcq]
    vmovups         [dstq]{k1}, m0
.done:
    RET

;------------------------------------------------------------------------------
; Fused DWAA/DWAB CSC + to_linear (AVX-512F)
;------------------------------------------------------------------------------

; Input: m0 = x, m9 = 0.0f
; Output: m0 = |x|, m1 = sign, m3 = exp2(frac), m8 = k_f
; Clobbers: m2, m4, m5, m6, m7, k1, k2
%macro DWA_TO_LINEAR_CORE_AVX512 0
    vcmpps          k1, m0, m9, 0x1a        ; NGT_UQ: !(x > 0)
    vpbroadcastd    m1{k1}{z}, dword [pd_sign]
    vpandd          m0, m0, [pd_abs]{1to16} ; ax = |x|
    vcmpps          k2, m0, [pf_one]{1to16}, 0x16 ; NLE_UQ: !(ax <= 1.0f)

    ; Branch 1 (ax <= 1.0f)
    vpsubd          m3, m0, [pd_sqrt05]{1to16}
    vpsrad          m3, m3, 23              ; ei
    vpslld          m4, m3, 23
    vpsubd          m4, m0, m4              ; mi
    vsubps          m4, m4, [pf_one]{1to16} ; f = m - 1.0f
    vcvtdq2ps       m3, m3                  ; ef

    vbroadcastss    m5, [pf_cl8]
    vfmadd213ps     m5, m4, [pf_cl7]{1to16}
    vfmadd213ps     m5, m4, [pf_cl6]{1to16}
    vfmadd213ps     m5, m4, [pf_cl5]{1to16}
    vfmadd213ps     m5, m4, [pf_cl4]{1to16}
    vfmadd213ps     m5, m4, [pf_cl3]{1to16}
    vfmadd213ps     m5, m4, [pf_cl2]{1to16}
    vfmadd213ps     m5, m4, [pf_cl1]{1to16}
    vfmadd213ps     m5, m4, [pf_cl0]{1to16}
    vmulps          m5, m5, m4              ; q

    vbroadcastss    m6, [pf_2p2]
    vmulps          m7, m3, m6              ; p_hi = ef * 2.2f
    vfmsub213ps     m3, m6, m7              ; p_lo = fma(ef, 2.2f, -p_hi)
    vrndscaleps     m8, m7, 0x08            ; k1
    vsubps          m7, m7, m8
    vaddps          m5, m5, m3
    vaddps          m7, m7, m5              ; r_lo
    vrndscaleps     m4, m7, 0x08            ; k2
    vsubps          m7, m7, m4              ; frac_lo
    vaddps          m8, m8, m4              ; k_lo

    ; Branch 2 (ax > 1.0f or NaN)
    vsubps          m3, m0, [pf_one]{1to16} ; d = ax - 1.0f
    vbroadcastss    m4, [pf_48]
    vminps          m3, m4, m3              ; min(48.0f, d) (preserves NaN!)
    vbroadcastss    m5, [pf_khi]
    vmulps          m4, m3, m5              ; p_hi = d * K_hi
    vmovaps         m6, m3
    vfmsub213ps     m6, m5, m4              ; p_err
    vfmadd231ps     m6, m3, [pf_klo]{1to16} ; p_lo
    vrndscaleps     m5, m4, 0x08            ; k1
    vsubps          m4, m4, m5
    vaddps          m4, m4, m6              ; r_hi
    vrndscaleps     m6, m4, 0x08            ; k2
    vsubps          m4, m4, m6              ; frac_hi
    vaddps          m5, m5, m6              ; k_hi

    ; Select branch via k2
    vblendmps       m7{k2}, m7, m4          ; frac
    vblendmps       m8{k2}, m8, m5          ; k_f

    ; Shared exp2(frac), degree 6
    vbroadcastss    m3, [pf_ce5]
    vfmadd213ps     m3, m7, [pf_ce4]{1to16}
    vfmadd213ps     m3, m7, [pf_ce3]{1to16}
    vfmadd213ps     m3, m7, [pf_ce2]{1to16}
    vfmadd213ps     m3, m7, [pf_ce1]{1to16}
    vfmadd213ps     m3, m7, [pf_ce0]{1to16}
    vfmadd213ps     m3, m7, [pf_one]{1to16} ; m = exp2(frac)
%endmacro

%macro DWA_FINISH_FLOAT_AVX512 1 ; dst_mem
    vcvtps2dq       m8, m8
    vpmaxsd         m8, m8, [pd_m150]{1to16}
    vpminsd         m8, m8, [pd_p150]{1to16}
    vpsrad          m4, m8, 1
    vpsubd          m5, m8, m4
    vpaddd          m4, m4, [pd_127]{1to16}
    vpaddd          m5, m5, [pd_127]{1to16}
    vpslld          m4, m4, 23
    vpslld          m5, m5, 23
    vmulps          m3, m3, m4
    vmulps          m3, m3, m5
    vpord           m3, m3, m1
    vmovups         %1, m3
%endmacro

%macro DWA_FINISH_HALF_AVX512 2 ; dst_reg, ch_off (0, 8, or 16)
    vcvtps2dq       m8, m8
    vpslld          m8, m8, 23
    vpaddd          m3, m3, m8              ; f_approx bits

    vpcmpd          k3, m0, [pd_tiny_lim]{1to16}, 1 ; is_tiny: ax < 0x39b00000
    vpcmpd          k4, m0, [pd_norm_lo]{1to16},  6 ; ax >= 0x3c500000
    vpcmpd          k5, m0, [pd_norm_hi]{1to16},  1 ; ax < 0x40c00000
    kandw           k4, k4, k5                      ; in_normal_range

    vpaddd          m6, m3, m13                     ; f_approx + chk_off
    vpandd          m6, m6, [pd_1fff]{1to16}
    vpcmpd          k5, m6, [pd_17]{1to16},       1 ; near_bndry: chk < 17
    kandnw          k4, k5, k4                      ; safe_normal = ~near_bndry & in_normal_range
    korw            k4, k3, k4                      ; safe = is_tiny | safe_normal
    knotw           k4, k4                          ; fail = ~safe
    kmovw           [maskq + cntq*2 + %2], k4

    vpsubd          m3, m3, m14
    vpsrld          m3, m3, 13
    knotw           k3, k3                          ; ~is_tiny
    vmovdqa32       m3{k3}{z}, m3                   ; zero if is_tiny
    vpsrld          m1, m1, 16                      ; sign16
    vpord           m3, m3, m1
    vpmovdw         [%1], m3
%endmacro

cglobal dwa_csc_to_linear_float, 6,7,13, dr, dg, db, y, u, v, cnt
    vpxord          m9, m9, m9
    xor             cntd, cntd
.loop:
    vmovups         m10, [yq + cntq]
    vmovups         m11, [uq + cntq]
    vmovups         m12, [vq + cntq]

    ; R = y + 1.5747f * v (strict non-FMA)
    vmulps          m0, m12, [pf_csc_r]{1to16}
    vaddps          m0, m10, m0
    DWA_TO_LINEAR_CORE_AVX512
    DWA_FINISH_FLOAT_AVX512 [drq + cntq]

    ; G = (y - 0.1873f * u) - 0.4682f * v (strict non-FMA)
    vmulps          m0, m11, [pf_csc_gu]{1to16}
    vsubps          m0, m10, m0
    vmulps          m1, m12, [pf_csc_gv]{1to16}
    vsubps          m0, m0, m1
    DWA_TO_LINEAR_CORE_AVX512
    DWA_FINISH_FLOAT_AVX512 [dgq + cntq]

    ; B = y + 1.8556f * u (strict non-FMA)
    vmulps          m0, m11, [pf_csc_b]{1to16}
    vaddps          m0, m10, m0
    DWA_TO_LINEAR_CORE_AVX512
    DWA_FINISH_FLOAT_AVX512 [dbq + cntq]

    add             cntq, 64
    cmp             cntq, 256
    jl .loop
    RET

cglobal dwa_csc_to_linear_half_core, 8,9,15, dr, dg, db, y, u, v, mask, mode, cnt
    vpxord          m9, m9, m9
    test            moded, moded
    jnz .rne
    vpbroadcastd    m13, dword [pd_chk_trunc]
    vpbroadcastd    m14, dword [pd_hsub_trunc]
    jmp .start
.rne:
    vpbroadcastd    m13, dword [pd_chk_rne]
    vpbroadcastd    m14, dword [pd_hsub_rne]
.start:
    xor             cntd, cntd
.loop:
    vmovups         m10, [yq]
    vmovups         m11, [uq]
    vmovups         m12, [vq]

    ; R = y + 1.5747f * v (strict non-FMA)
    vmulps          m0, m12, [pf_csc_r]{1to16}
    vaddps          m0, m10, m0
    DWA_TO_LINEAR_CORE_AVX512
    DWA_FINISH_HALF_AVX512 drq, 0

    ; G = (y - 0.1873f * u) - 0.4682f * v (strict non-FMA)
    vmulps          m0, m11, [pf_csc_gu]{1to16}
    vsubps          m0, m10, m0
    vmulps          m1, m12, [pf_csc_gv]{1to16}
    vsubps          m0, m0, m1
    DWA_TO_LINEAR_CORE_AVX512
    DWA_FINISH_HALF_AVX512 dgq, 8

    ; B = y + 1.8556f * u (strict non-FMA)
    vmulps          m0, m11, [pf_csc_b]{1to16}
    vaddps          m0, m10, m0
    DWA_TO_LINEAR_CORE_AVX512
    DWA_FINISH_HALF_AVX512 dbq, 16

    add             yq, 64
    add             uq, 64
    add             vq, 64
    add             drq, 32
    add             dgq, 32
    add             dbq, 32
    inc             cntq
    cmp             cntq, 4
    jl .loop

    mov             cntq, [maskq]
    or              cntq, [maskq + 8]
    or              cntq, [maskq + 16]
    mov             rax, cntq
    RET
%endif
