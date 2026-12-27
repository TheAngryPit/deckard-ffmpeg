;*****************************************************************************
;* MMX/SSE2/AVX-optimized 10-bit H.264 iDCT code
;*****************************************************************************
;* Copyright (C) 2005-2011 x264 project
;*
;* Authors: Daniel Kang <daniel.d.kang@gmail.com>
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

pd_32_y:   times  8 dd 32
pd_128_y:  times  8 dd 128
pw_1023_y: times 16 dw 1023

SECTION .text

cextern pw_1023
%define pw_pixel_max pw_1023
cextern pd_32

;-----------------------------------------------------------------------------
; void ff_h264_idct_add_10(pixel *dst, int16_t *block, ptrdiff_t stride)
;-----------------------------------------------------------------------------
%macro STORE_DIFFx2 6
    psrad       %1, 6
    psrad       %2, 6
    packssdw    %1, %2
    movq        %3, [%5]
    movhps      %3, [%5+%6]
    paddsw      %1, %3
    CLIPW       %1, %4, [pw_pixel_max]
    movq      [%5], %1
    movhps [%5+%6], %1
%endmacro

%macro STORE_DIFF16 5
    psrad       %1, 6
    psrad       %2, 6
    packssdw    %1, %2
    paddsw      %1, [%5]
    CLIPW       %1, %3, %4
    mova      [%5], %1
%endmacro

;dst, in, stride
%macro IDCT4_ADD_10 3
    mova  m0, [%2+ 0]
    mova  m1, [%2+16]
    mova  m2, [%2+32]
    mova  m3, [%2+48]
    IDCT4_1D d,0,1,2,3,4,5
    TRANSPOSE4x4D 0,1,2,3,4
    paddd m0, [pd_32]
    IDCT4_1D d,0,1,2,3,4,5
    pxor  m5, m5
    mova [%2+ 0], m5
    mova [%2+16], m5
    mova [%2+32], m5
    mova [%2+48], m5
    STORE_DIFFx2 m0, m1, m4, m5, %1, %3
    lea   %1, [%1+%3*2]
    STORE_DIFFx2 m2, m3, m4, m5, %1, %3
%endmacro

%macro IDCT_ADD_10 0
cglobal h264_idct_add_10, 3,3
    IDCT4_ADD_10 r0, r1, r2
    RET
%endmacro

INIT_XMM sse2
IDCT_ADD_10
%if HAVE_AVX_EXTERNAL
INIT_XMM avx
IDCT_ADD_10
%endif

;-----------------------------------------------------------------------------
; void ff_h264_idct_add16_10(pixel *dst, const int *block_offset,
;                            int16_t *block, ptrdiff_t stride,
;                            const uint8_t nnzc[6*8])
;-----------------------------------------------------------------------------
;;;;;;; NO FATE SAMPLES TRIGGER THIS
%macro ADD4x4IDCT 0
add4x4_idct %+ SUFFIX:
    add   r5, r0
    mova  m0, [r2+ 0]
    mova  m1, [r2+16]
    mova  m2, [r2+32]
    mova  m3, [r2+48]
    IDCT4_1D d,0,1,2,3,4,5
    TRANSPOSE4x4D 0,1,2,3,4
    paddd m0, [pd_32]
    IDCT4_1D d,0,1,2,3,4,5
    pxor  m5, m5
    mova  [r2+ 0], m5
    mova  [r2+16], m5
    mova  [r2+32], m5
    mova  [r2+48], m5
    STORE_DIFFx2 m0, m1, m4, m5, r5, r3
    lea   r5, [r5+r3*2]
    STORE_DIFFx2 m2, m3, m4, m5, r5, r3
    ret
%endmacro

INIT_XMM sse2
ALIGN 16
ADD4x4IDCT
%if HAVE_AVX_EXTERNAL
INIT_XMM avx
ALIGN 16
ADD4x4IDCT
%endif

%macro ADD16_OP 2
    cmp          byte [r4+%2], 0
    jz .skipblock%1
    mov         r5d, [r1+%1*4]
    call add4x4_idct %+ SUFFIX
.skipblock%1:
%if %1<15
    add          r2, 64
%endif
%endmacro

%macro IDCT_ADD16_10 0
cglobal h264_idct_add16_10, 5,6
    ADD16_OP 0, 4+1*8
    ADD16_OP 1, 5+1*8
    ADD16_OP 2, 4+2*8
    ADD16_OP 3, 5+2*8
    ADD16_OP 4, 6+1*8
    ADD16_OP 5, 7+1*8
    ADD16_OP 6, 6+2*8
    ADD16_OP 7, 7+2*8
    ADD16_OP 8, 4+3*8
    ADD16_OP 9, 5+3*8
    ADD16_OP 10, 4+4*8
    ADD16_OP 11, 5+4*8
    ADD16_OP 12, 6+3*8
    ADD16_OP 13, 7+3*8
    ADD16_OP 14, 6+4*8
    ADD16_OP 15, 7+4*8
    RET
%endmacro

INIT_XMM sse2
IDCT_ADD16_10
%if HAVE_AVX_EXTERNAL
INIT_XMM avx
IDCT_ADD16_10
%endif

;-----------------------------------------------------------------------------
; void ff_h264_idct_dc_add_10(pixel *dst, int16_t *block, ptrdiff_t stride)
;-----------------------------------------------------------------------------
%macro IDCT_DC_ADD_OP_10 3
    pxor      m5, m5
%if avx_enabled
    paddw     m1, m0, [%1+0   ]
    paddw     m2, m0, [%1+%2  ]
    paddw     m3, m0, [%1+%2*2]
    paddw     m4, m0, [%1+%3  ]
%else
    mova      m1, [%1+0   ]
    mova      m2, [%1+%2  ]
    mova      m3, [%1+%2*2]
    mova      m4, [%1+%3  ]
    paddw     m1, m0
    paddw     m2, m0
    paddw     m3, m0
    paddw     m4, m0
%endif
    CLIPW     m1, m5, m6
    CLIPW     m2, m5, m6
    CLIPW     m3, m5, m6
    CLIPW     m4, m5, m6
    mova [%1+0   ], m1
    mova [%1+%2  ], m2
    mova [%1+%2*2], m3
    mova [%1+%3  ], m4
%endmacro

INIT_MMX mmxext
cglobal h264_idct_dc_add_10,3,3
    movd      m0, [r1]
    mov dword [r1], 0
    paddd     m0, [pd_32]
    psrad     m0, 6
    lea       r1, [r2*3]
    pshufw    m0, m0, 0
    mova      m6, [pw_pixel_max]
    IDCT_DC_ADD_OP_10 r0, r2, r1
    RET

;-----------------------------------------------------------------------------
; void ff_h264_idct8_dc_add_10(pixel *dst, int16_t *block, ptrdiff_t stride)
;-----------------------------------------------------------------------------
%macro IDCT8_DC_ADD 0
cglobal h264_idct8_dc_add_10,3,4,7
    movd      m0, [r1]
    mov dword[r1], 0
    paddd     m0, [pd_32]
    psrad     m0, 6
    lea       r1, [r2*3]
    SPLATW    m0, m0, 0
    mova      m6, [pw_pixel_max]
    IDCT_DC_ADD_OP_10 r0, r2, r1
    lea       r0, [r0+r2*4]
    IDCT_DC_ADD_OP_10 r0, r2, r1
    RET
%endmacro

INIT_XMM sse2
IDCT8_DC_ADD
%if HAVE_AVX_EXTERNAL
INIT_XMM avx
IDCT8_DC_ADD
%endif

;-----------------------------------------------------------------------------
; void ff_h264_idct_add16intra_10(pixel *dst, const int *block_offset,
;                                 int16_t *block, ptrdiff_t stride,
;                                 const uint8_t nnzc[6*8])
;-----------------------------------------------------------------------------
%macro AC 1
.ac%1:
    mov  r5d, [r1+(%1+0)*4]
    call add4x4_idct %+ SUFFIX
    mov  r5d, [r1+(%1+1)*4]
    add  r2, 64
    call add4x4_idct %+ SUFFIX
    add  r2, 64
    jmp .skipadd%1
%endmacro

%assign last_block 16
%macro ADD16_OP_INTRA 2
    cmp      word [r4+%2], 0
    jnz .ac%1
    mov      r5d, [r2+ 0]
    or       r5d, [r2+64]
    jz .skipblock%1
    mov      r5d, [r1+(%1+0)*4]
    call idct_dc_add %+ SUFFIX
.skipblock%1:
%if %1<last_block-2
    add       r2, 128
%endif
.skipadd%1:
%endmacro

%macro IDCT_ADD16INTRA_10 0
idct_dc_add %+ SUFFIX:
    add       r5, r0
    movq      m0, [r2+ 0]
    movhps    m0, [r2+64]
    mov dword [r2+ 0], 0
    mov dword [r2+64], 0
    paddd     m0, [pd_32]
    psrad     m0, 6
    pshufhw   m0, m0, 0
    pshuflw   m0, m0, 0
    lea       r6, [r3*3]
    mova      m6, [pw_pixel_max]
    IDCT_DC_ADD_OP_10 r5, r3, r6
    ret

cglobal h264_idct_add16intra_10,5,7,8
    ADD16_OP_INTRA 0, 4+1*8
    ADD16_OP_INTRA 2, 4+2*8
    ADD16_OP_INTRA 4, 6+1*8
    ADD16_OP_INTRA 6, 6+2*8
    ADD16_OP_INTRA 8, 4+3*8
    ADD16_OP_INTRA 10, 4+4*8
    ADD16_OP_INTRA 12, 6+3*8
    ADD16_OP_INTRA 14, 6+4*8
    RET
    AC 8
    AC 10
    AC 12
    AC 14
    AC 0
    AC 2
    AC 4
    AC 6
%endmacro

INIT_XMM sse2
IDCT_ADD16INTRA_10
%if HAVE_AVX_EXTERNAL
INIT_XMM avx
IDCT_ADD16INTRA_10
%endif

%assign last_block 36
;-----------------------------------------------------------------------------
; void ff_h264_idct_add8_10(pixel **dst, const int *block_offset,
;                           int16_t *block, ptrdiff_t stride,
;                           const uint8_t nnzc[6*8])
;-----------------------------------------------------------------------------
%macro IDCT_ADD8 0
cglobal h264_idct_add8_10,5,8,7
%if ARCH_X86_64
    mov      r7, r0
%endif
    add      r2, 1024
    mov      r0, [r0]
    ADD16_OP_INTRA 16, 4+ 6*8
    ADD16_OP_INTRA 18, 4+ 7*8
    add      r2, 1024-128*2
%if ARCH_X86_64
    mov      r0, [r7+gprsize]
%else
    mov      r0, r0m
    mov      r0, [r0+gprsize]
%endif
    ADD16_OP_INTRA 32, 4+11*8
    ADD16_OP_INTRA 34, 4+12*8
    RET
    AC 16
    AC 18
    AC 32
    AC 34

%endmacro ; IDCT_ADD8

INIT_XMM sse2
IDCT_ADD8
%if HAVE_AVX_EXTERNAL
INIT_XMM avx
IDCT_ADD8
%endif

;-----------------------------------------------------------------------------
; void ff_h264_idct_add8_422_10(pixel **dst, const int *block_offset,
;                               int16_t *block, ptrdiff_t stride,
;                               const uint8_t nnzc[6*8])
;-----------------------------------------------------------------------------
%assign last_block 44

%macro IDCT_ADD8_422 0

cglobal h264_idct_add8_422_10, 5, 8, 7
%if ARCH_X86_64
    mov      r7, r0
%endif

    add      r2, 1024
    mov      r0, [r0]
    ADD16_OP_INTRA 16, 4+ 6*8
    ADD16_OP_INTRA 18, 4+ 7*8
    ADD16_OP_INTRA 24, 4+ 8*8 ; i+4
    ADD16_OP_INTRA 26, 4+ 9*8 ; i+4
    add      r2, 1024-128*4

%if ARCH_X86_64
    mov      r0, [r7+gprsize]
%else
    mov      r0, r0m
    mov      r0, [r0+gprsize]
%endif

    ADD16_OP_INTRA 32, 4+11*8
    ADD16_OP_INTRA 34, 4+12*8
    ADD16_OP_INTRA 40, 4+13*8 ; i+4
    ADD16_OP_INTRA 42, 4+14*8 ; i+4
RET
    AC 16
    AC 18
    AC 24 ; i+4
    AC 26 ; i+4
    AC 32
    AC 34
    AC 40 ; i+4
    AC 42 ; i+4

%endmacro

INIT_XMM sse2
IDCT_ADD8_422
%if HAVE_AVX_EXTERNAL
INIT_XMM avx
IDCT_ADD8_422
%endif

;-----------------------------------------------------------------------------
; void ff_h264_idct8_add_10(pixel *dst, int16_t *block, ptrdiff_t stride)
;-----------------------------------------------------------------------------
%macro IDCT8_1D 2
    SWAP      0, 1
    psrad     m4, m5, 1
    psrad     m1, m0, 1
    paddd     m4, m5
    paddd     m1, m0
    paddd     m4, m7
    paddd     m1, m5
    psubd     m4, m0
    paddd     m1, m3

    psubd     m0, m3
    psubd     m5, m3
    paddd     m0, m7
    psubd     m5, m7
    psrad     m3, 1
    psrad     m7, 1
    psubd     m0, m3
    psubd     m5, m7

    SWAP      1, 7
    psrad     m1, m7, 2
    psrad     m3, m4, 2
    paddd     m3, m0
    psrad     m0, 2
    paddd     m1, m5
    psrad     m5, 2
    psubd     m0, m4
    psubd     m7, m5

    SWAP      5, 6
    psrad     m4, m2, 1
    psrad     m6, m5, 1
    psubd     m4, m5
    paddd     m6, m2

    mova      m2, %1
    mova      m5, %2
    SUMSUB_BA d, 5, 2
    SUMSUB_BA d, 6, 5
    SUMSUB_BA d, 4, 2
    SUMSUB_BA d, 7, 6
    SUMSUB_BA d, 0, 4
    SUMSUB_BA d, 3, 2
    SUMSUB_BA d, 1, 5
    SWAP      7, 6, 4, 5, 2, 3, 1, 0 ; 70315246 -> 01234567
%endmacro

%macro IDCT8_1D_FULL 1
    mova         m7, [%1+112*2]
    mova         m6, [%1+ 96*2]
    mova         m5, [%1+ 80*2]
    mova         m3, [%1+ 48*2]
    mova         m2, [%1+ 32*2]
    mova         m1, [%1+ 16*2]
    IDCT8_1D   [%1], [%1+ 64*2]
%endmacro

; %1=int16_t *block, %2=int16_t *dstblock
%macro IDCT8_ADD_SSE_START 2
    IDCT8_1D_FULL %1
%if ARCH_X86_64
    TRANSPOSE4x4D  0,1,2,3,8
    mova    [%2    ], m0
    TRANSPOSE4x4D  4,5,6,7,8
    mova    [%2+8*2], m4
%else
    mova         [%1], m7
    TRANSPOSE4x4D   0,1,2,3,7
    mova           m7, [%1]
    mova    [%2     ], m0
    mova    [%2+16*2], m1
    mova    [%2+32*2], m2
    mova    [%2+48*2], m3
    TRANSPOSE4x4D   4,5,6,7,3
    mova    [%2+ 8*2], m4
    mova    [%2+24*2], m5
    mova    [%2+40*2], m6
    mova    [%2+56*2], m7
%endif
%endmacro

; %1=uint8_t *dst, %2=int16_t *block, %3=ptrdiff_t stride
%macro IDCT8_ADD_SSE_END 3
    IDCT8_1D_FULL %2
    mova  [%2     ], m6
    mova  [%2+16*2], m7

    pxor         m7, m7
    STORE_DIFFx2 m0, m1, m6, m7, %1, %3
    lea          %1, [%1+%3*2]
    STORE_DIFFx2 m2, m3, m6, m7, %1, %3
    mova         m0, [%2     ]
    mova         m1, [%2+16*2]
    lea          %1, [%1+%3*2]
    STORE_DIFFx2 m4, m5, m6, m7, %1, %3
    lea          %1, [%1+%3*2]
    STORE_DIFFx2 m0, m1, m6, m7, %1, %3
%endmacro

%macro IDCT8_ADD 0
cglobal h264_idct8_add_10, 3,4,16
%if UNIX64 == 0
    %assign pad 16-gprsize-(stack_offset&15)
    sub  rsp, pad
    call h264_idct8_add1_10 %+ SUFFIX
    add  rsp, pad
    RET
%endif

ALIGN 16
; TODO: does not need to use stack
h264_idct8_add1_10 %+ SUFFIX:
%assign pad 256+16-gprsize
    sub          rsp, pad
    add   dword [r1], 32

%if ARCH_X86_64
    IDCT8_ADD_SSE_START r1, rsp
    SWAP 1,  9
    SWAP 2, 10
    SWAP 3, 11
    SWAP 5, 13
    SWAP 6, 14
    SWAP 7, 15
    IDCT8_ADD_SSE_START r1+16, rsp+128
    PERMUTE 1,9, 2,10, 3,11, 5,1, 6,2, 7,3, 9,13, 10,14, 11,15, 13,5, 14,6, 15,7
    IDCT8_1D [rsp], [rsp+128]
    SWAP 0,  8
    SWAP 1,  9
    SWAP 2, 10
    SWAP 3, 11
    SWAP 4, 12
    SWAP 5, 13
    SWAP 6, 14
    SWAP 7, 15
    IDCT8_1D [rsp+16], [rsp+144]
    psrad         m8, 6
    psrad         m0, 6
    packssdw      m8, m0
    paddsw        m8, [r0]
    pxor          m0, m0
    mova    [r1+  0], m0
    mova    [r1+ 16], m0
    mova    [r1+ 32], m0
    mova    [r1+ 48], m0
    mova    [r1+ 64], m0
    mova    [r1+ 80], m0
    mova    [r1+ 96], m0
    mova    [r1+112], m0
    mova    [r1+128], m0
    mova    [r1+144], m0
    mova    [r1+160], m0
    mova    [r1+176], m0
    mova    [r1+192], m0
    mova    [r1+208], m0
    mova    [r1+224], m0
    mova    [r1+240], m0
    CLIPW         m8, m0, [pw_pixel_max]
    mova        [r0], m8
    mova          m8, [pw_pixel_max]
    STORE_DIFF16  m9, m1, m0, m8, r0+r2
    lea           r0, [r0+r2*2]
    STORE_DIFF16 m10, m2, m0, m8, r0
    STORE_DIFF16 m11, m3, m0, m8, r0+r2
    lea           r0, [r0+r2*2]
    STORE_DIFF16 m12, m4, m0, m8, r0
    STORE_DIFF16 m13, m5, m0, m8, r0+r2
    lea           r0, [r0+r2*2]
    STORE_DIFF16 m14, m6, m0, m8, r0
    STORE_DIFF16 m15, m7, m0, m8, r0+r2
%else
    IDCT8_ADD_SSE_START r1,    rsp
    IDCT8_ADD_SSE_START r1+16, rsp+128
    lea           r3, [r0+8]
    IDCT8_ADD_SSE_END r0, rsp,    r2
    IDCT8_ADD_SSE_END r3, rsp+16, r2
    mova    [r1+  0], m7
    mova    [r1+ 16], m7
    mova    [r1+ 32], m7
    mova    [r1+ 48], m7
    mova    [r1+ 64], m7
    mova    [r1+ 80], m7
    mova    [r1+ 96], m7
    mova    [r1+112], m7
    mova    [r1+128], m7
    mova    [r1+144], m7
    mova    [r1+160], m7
    mova    [r1+176], m7
    mova    [r1+192], m7
    mova    [r1+208], m7
    mova    [r1+224], m7
    mova    [r1+240], m7
%endif ; ARCH_X86_64

    add          rsp, pad
    ret
%endmacro

INIT_XMM sse2
IDCT8_ADD
%if HAVE_AVX_EXTERNAL
INIT_XMM avx
IDCT8_ADD
%endif

;-----------------------------------------------------------------------------
; void ff_h264_idct8_add4_10(pixel **dst, const int *block_offset,
;                            int16_t *block, ptrdiff_t stride,
;                            const uint8_t nnzc[6*8])
;-----------------------------------------------------------------------------
;;;;;;; NO FATE SAMPLES TRIGGER THIS
%macro IDCT8_ADD4_OP 2
    cmp       byte [r4+%2], 0
    jz .skipblock%1
    mov      r0d, [r6+%1*4]
    add       r0, r5
    call h264_idct8_add1_10 %+ SUFFIX
.skipblock%1:
%if %1<12
    add       r1, 256
%endif
%endmacro

%macro IDCT8_ADD4 0
cglobal h264_idct8_add4_10, 0,7,16
    %assign pad 16-gprsize-(stack_offset&15)
    SUB      rsp, pad
    mov       r5, r0mp
    mov       r6, r1mp
    mov       r1, r2mp
    mov      r2d, r3m
    movifnidn r4, r4mp
    IDCT8_ADD4_OP  0, 4+1*8
    IDCT8_ADD4_OP  4, 6+1*8
    IDCT8_ADD4_OP  8, 4+3*8
    IDCT8_ADD4_OP 12, 6+3*8
    ADD       rsp, pad
    RET
%endmacro ; IDCT8_ADD4

INIT_XMM sse2
IDCT8_ADD4
%if HAVE_AVX_EXTERNAL
INIT_XMM avx
IDCT8_ADD4
%endif

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
; 256-bit YMM AVX2 10-bit H.264 8x8 IDCT: entire 8x8 int32 block in m0..m7, ZERO stack spills!
%macro IDCT8_1D_YMM 2
    SWAP      0, 1
    psrad     m4, m5, 1
    psrad     m1, m0, 1
    paddd     m4, m5
    paddd     m1, m0
    paddd     m4, m7
    paddd     m1, m5
    psubd     m4, m0
    paddd     m1, m3

    psubd     m0, m3
    psubd     m5, m3
    paddd     m0, m7
    psubd     m5, m7
    psrad     m3, 1
    psrad     m7, 1
    psubd     m0, m3
    psubd     m5, m7

    SWAP      1, 7
    psrad     m1, m7, 2
    psrad     m3, m4, 2
    paddd     m3, m0
    psrad     m0, 2
    paddd     m1, m5
    psrad     m5, 2
    psubd     m0, m4
    psubd     m7, m5

    SWAP      5, 6
    psrad     m4, m2, 1
    psrad     m6, m5, 1
    psubd     m4, m5
    paddd     m6, m2

    movu      m2, %1
    movu      m5, %2
    SUMSUB_BA d, 5, 2
    SUMSUB_BA d, 6, 5
    SUMSUB_BA d, 4, 2
    SUMSUB_BA d, 7, 6
    SUMSUB_BA d, 0, 4
    SUMSUB_BA d, 3, 2
    SUMSUB_BA d, 1, 5
    SWAP      7, 6, 4, 5, 2, 3, 1, 0 ; 70315246 -> 01234567
%endmacro

; Full in-register 8x8 int32 YMM transpose on m0..m7 using m8..m11
%macro TRANSPOSE8x8D_YMM 0
    punpckldq  m8, m0, m1
    punpckhdq  m9, m0, m1
    punpckldq m10, m2, m3
    punpckhdq m11, m2, m3
    punpcklqdq m0, m8, m10
    punpckhqdq m1, m8, m10
    punpcklqdq m2, m9, m11
    punpckhqdq m3, m9, m11

    punpckldq  m8, m4, m5
    punpckhdq  m9, m4, m5
    punpckldq m10, m6, m7
    punpckhdq m11, m6, m7
    punpcklqdq m4, m8, m10
    punpckhqdq m5, m8, m10
    punpcklqdq m6, m9, m11
    punpckhqdq m7, m9, m11

    vperm2i128  m8, m0, m4, 0x20
    vperm2i128  m4, m0, m4, 0x31
    vperm2i128  m9, m1, m5, 0x20
    vperm2i128  m5, m1, m5, 0x31
    vperm2i128 m10, m2, m6, 0x20
    vperm2i128  m6, m2, m6, 0x31
    vperm2i128 m11, m3, m7, 0x20
    vperm2i128  m7, m3, m7, 0x31
    mova        m0, m8
    mova        m1, m9
    mova        m2, m10
    mova        m3, m11
%endmacro

%macro STORE_IDCT8_10_ROW 4 ; ymm_row, dst_expr, zero_xmm, max_xmm (clobbers xm8)
    psrad        %1, 6
    vextracti128 xm8, %1, 1
    packssdw     x%1, x%1, xm8
    paddsw       x%1, [%2]
    CLIPW        x%1, %3, %4
    movu        [%2], x%1
%endmacro

INIT_YMM avx2
cglobal h264_idct8_add_10, 3,4,12
    call h264_idct8_add1_10_avx2
    RET

ALIGN 16
h264_idct8_add1_10_avx2:
    add   dword [r1], 32
    movu         m7, [r1+224]
    movu         m6, [r1+192]
    movu         m5, [r1+160]
    movu         m3, [r1+ 96]
    movu         m2, [r1+ 64]
    movu         m1, [r1+ 32]
    IDCT8_1D_YMM [r1], [r1+128]

    TRANSPOSE8x8D_YMM

    mova         m8, m0
    mova         m9, m4
    IDCT8_1D_YMM m8, m9

    pxor         m9, m9
    mova       xm10, [pw_pixel_max]
    movu   [r1+  0], m9
    movu   [r1+ 32], m9
    movu   [r1+ 64], m9
    movu   [r1+ 96], m9
    movu   [r1+128], m9
    movu   [r1+160], m9
    movu   [r1+192], m9
    movu   [r1+224], m9

    lea          r3, [r2*3]
    ; Row 0..3
    psrad        m0, 6
    vextracti128 xm8, m0, 1
    packssdw    xm0, xm0, xm8
    paddsw      xm0, [r0]
    CLIPW       xm0, xm9, xm10
    movu       [r0], xm0

    psrad        m1, 6
    vextracti128 xm8, m1, 1
    packssdw    xm1, xm1, xm8
    paddsw      xm1, [r0+r2]
    CLIPW       xm1, xm9, xm10
    movu    [r0+r2], xm1

    psrad        m2, 6
    vextracti128 xm8, m2, 1
    packssdw    xm2, xm2, xm8
    paddsw      xm2, [r0+r2*2]
    CLIPW       xm2, xm9, xm10
    movu  [r0+r2*2], xm2

    psrad        m3, 6
    vextracti128 xm8, m3, 1
    packssdw    xm3, xm3, xm8
    paddsw      xm3, [r0+r3]
    CLIPW       xm3, xm9, xm10
    movu    [r0+r3], xm3

    lea          r0, [r0+r2*4]
    ; Row 4..7
    psrad        m4, 6
    vextracti128 xm8, m4, 1
    packssdw    xm4, xm4, xm8
    paddsw      xm4, [r0]
    CLIPW       xm4, xm9, xm10
    movu       [r0], xm4

    psrad        m5, 6
    vextracti128 xm8, m5, 1
    packssdw    xm5, xm5, xm8
    paddsw      xm5, [r0+r2]
    CLIPW       xm5, xm9, xm10
    movu    [r0+r2], xm5

    psrad        m6, 6
    vextracti128 xm8, m6, 1
    packssdw    xm6, xm6, xm8
    paddsw      xm6, [r0+r2*2]
    CLIPW       xm6, xm9, xm10
    movu  [r0+r2*2], xm6

    psrad        m7, 6
    vextracti128 xm8, m7, 1
    packssdw    xm7, xm7, xm8
    paddsw      xm7, [r0+r3]
    CLIPW       xm7, xm9, xm10
    movu    [r0+r3], xm7
    ret

cglobal h264_idct8_add4_10, 5,7,12
    mov          r5, r0
    mov          r6, r1
    mov          r1, r2
    mov          r2, r3
    cmp byte [r4+4+1*8], 0
    jz .skip0
    mov         r0d, [r6+0*4]
    add          r0, r5
    call h264_idct8_add1_10_avx2
.skip0:
    add          r1, 256
    cmp byte [r4+6+1*8], 0
    jz .skip4
    mov         r0d, [r6+4*4]
    add          r0, r5
    call h264_idct8_add1_10_avx2
.skip4:
    add          r1, 256
    cmp byte [r4+4+3*8], 0
    jz .skip8
    mov         r0d, [r6+8*4]
    add          r0, r5
    call h264_idct8_add1_10_avx2
.skip8:
    add          r1, 256
    cmp byte [r4+6+3*8], 0
    jz .skip12
    mov         r0d, [r6+12*4]
    add          r0, r5
    call h264_idct8_add1_10_avx2
.skip12:
    RET

;-----------------------------------------------------------------------------
; AVX2 10-bit 4x4 DC Hadamard + Dequant (luma 4x4, chroma 2x2, chroma422 2x4)
;-----------------------------------------------------------------------------
INIT_YMM avx2
cglobal h264_luma_dc_dequant_idct_10, 3, 3, 8
    movu          xm0, [r1+ 0]
    movu          xm1, [r1+16]
    movu          xm2, [r1+32]
    movu          xm3, [r1+48]
    ; Column 4-point Hadamard
    paddd         xm4, xm0, xm2         ; z0
    psubd         xm5, xm0, xm2         ; z1
    psubd         xm6, xm1, xm3         ; z2
    paddd         xm7, xm1, xm3         ; z3
    paddd         xm0, xm4, xm7
    paddd         xm1, xm5, xm6
    psubd         xm2, xm5, xm6
    psubd         xm3, xm4, xm7
    ; Transpose 4x4 int32
    punpckldq     xm4, xm0, xm1
    punpckhdq     xm5, xm0, xm1
    punpckldq     xm6, xm2, xm3
    punpckhdq     xm7, xm2, xm3
    punpcklqdq    xm0, xm4, xm6
    punpckhqdq    xm1, xm4, xm6
    punpcklqdq    xm2, xm5, xm7
    punpckhqdq    xm3, xm5, xm7
    ; Row 4-point Hadamard
    paddd         xm4, xm0, xm2
    psubd         xm5, xm0, xm2
    psubd         xm6, xm1, xm3
    paddd         xm7, xm1, xm3
    paddd         xm0, xm4, xm7         ; x_offset 0   (0)
    paddd         xm1, xm5, xm6         ; x_offset 32  (128B)
    psubd         xm2, xm5, xm6         ; x_offset 128 (512B)
    psubd         xm3, xm4, xm7         ; x_offset 160 (640B)
    ; Pack into 2 YMMs, multiply by qmul, +128, >>8
    vinserti128    m0, m0, xm1, 1
    vinserti128    m2, m2, xm3, 1
    movd          xm4, r2d
    vpbroadcastd   m4, xm4
    mova           m5, [pd_128_y]
    pmulld         m0, m4
    pmulld         m2, m4
    paddd          m0, m5
    paddd          m2, m5
    psrad          m0, 8
    psrad          m2, 8
    vextracti128  xm1, m0, 1
    vextracti128  xm3, m2, 1
    movd       [r0+  0], xm0
    pextrd     [r0+ 64], xm0, 1
    pextrd     [r0+256], xm0, 2
    pextrd     [r0+320], xm0, 3
    movd       [r0+128], xm1
    pextrd     [r0+192], xm1, 1
    pextrd     [r0+384], xm1, 2
    pextrd     [r0+448], xm1, 3
    movd       [r0+512], xm2
    pextrd     [r0+576], xm2, 1
    pextrd     [r0+768], xm2, 2
    pextrd     [r0+832], xm2, 3
    movd       [r0+640], xm3
    pextrd     [r0+704], xm3, 1
    pextrd     [r0+896], xm3, 2
    pextrd     [r0+960], xm3, 3
    RET

INIT_XMM avx2
cglobal h264_chroma_dc_dequant_idct_10, 2, 7, 0
    mov           r2d, [r0+  0]         ; a
    mov           r3d, [r0+ 64]         ; b
    mov           r4d, [r0+128]         ; c
    mov           r5d, [r0+192]         ; d
    sub           r2d, r3d              ; e = a - b
    lea           r3d, [r2+r3*2]        ; a' = a + b
    sub           r4d, r5d              ; b' = c - d
    lea           r5d, [r4+r5*2]        ; c' = c + d
    ; [a'+c', e+b', a'-c', e-b']
    lea           r6d, [r3+r5]          ; a'+c'
    sub           r3d, r5d              ; a'-c'
    lea           r5d, [r2+r4]          ; e+b'
    sub           r2d, r4d              ; e-b'
    imul          r6d, r1d
    imul          r5d, r1d
    imul          r3d, r1d
    imul          r2d, r1d
    sar           r6d, 7
    sar           r5d, 7
    sar           r3d, 7
    sar           r2d, 7
    mov       [r0+  0], r6d
    mov       [r0+ 64], r5d
    mov       [r0+128], r3d
    mov       [r0+192], r2d
    RET

INIT_YMM avx2
cglobal h264_chroma422_dc_dequant_idct_10, 2, 2, 5
    movd          xm0, [r0+  0]
    pinsrd        xm0, [r0+128], 1
    pinsrd        xm0, [r0+256], 2
    pinsrd        xm0, [r0+384], 3
    movd          xm1, [r0+ 64]
    pinsrd        xm1, [r0+192], 1
    pinsrd        xm1, [r0+320], 2
    pinsrd        xm1, [r0+448], 3
    paddd         xm2, xm0, xm1         ; i=0: [t00, t10, t20, t30]
    psubd         xm3, xm0, xm1         ; i=1: [t01, t11, t21, t31]
    vinserti128    m0, m2, xm3, 1
    pshufd         m1, m0, 0x4E         ; [t2, t3, t0, t1]
    paddd          m2, m0, m1           ; [z0, z3, z0, z3]
    psubd          m3, m0, m1           ; [z1, z2, -z1, -z2]
    punpckldq      m0, m2, m3           ; [z0, z1, z3, z2]
    pshufd         m1, m0, 0x4E         ; [z3, z2, z0, z1]
    paddd          m2, m0, m1           ; [z0+z3, z1+z2, ...]
    psubd          m3, m0, m1           ; [z0-z3, z1-z2, ...]
    pshufd         m3, m3, 0x01         ; [z1-z2, z0-z3, ...]
    punpcklqdq     m0, m2, m3           ; [z0+z3, z1+z2, z1-z2, z0-z3]
    movd          xm4, r1d
    vpbroadcastd   m4, xm4
    pmulld         m0, m4
    paddd          m0, [pd_128_y]
    psrad          m0, 8
    vextracti128  xm1, m0, 1
    movd      [r0+  0], xm0
    pextrd    [r0+128], xm0, 1
    pextrd    [r0+256], xm0, 2
    pextrd    [r0+384], xm0, 3
    movd      [r0+ 64], xm1
    pextrd    [r0+192], xm1, 1
    pextrd    [r0+320], xm1, 2
    pextrd    [r0+448], xm1, 3
    RET

;-----------------------------------------------------------------------------
; AVX2 10-bit 4x4 IDCT DC-only & 2-wide YMM 4x4 IDCTs
;-----------------------------------------------------------------------------
INIT_XMM avx2
cglobal h264_idct_dc_add_10, 3, 4, 5
    mov           r3d, [r1]
    mov   dword  [r1], 0
    add           r3d, 32
    sar           r3d, 6
    movd           m0, r3d
    vpbroadcastw   m0, m0
    lea            r3, [r2*3]
    movq           m1, [r0]
    movhps         m1, [r0+r2]
    movq           m2, [r0+r2*2]
    movhps         m2, [r0+r3]
    paddw          m1, m0
    paddw          m2, m0
    pxor           m3, m3
    mova           m4, [pw_pixel_max]
    CLIPW          m1, m3, m4
    CLIPW          m2, m3, m4
    movq         [r0], m1
    movhps    [r0+r2], m1
    movq    [r0+r2*2], m2
    movhps    [r0+r3], m2
    RET

INIT_YMM avx2
cglobal h264_idct_add_10, 3, 3, 6
    movu          xm0, [r1+ 0]
    movu          xm1, [r1+16]
    movu          xm2, [r1+32]
    movu          xm3, [r1+48]
    IDCT4_1D      d, 0, 1, 2, 3, 4, 5
    ; In-lane 4x4 transpose on xm0..xm3 (note SWAP already updated xm0..xm5!)
    punpckldq     xm4, xm0, xm1
    punpckhdq     xm5, xm0, xm1
    punpckldq     xm0, xm2, xm3
    punpckhdq     xm1, xm2, xm3
    punpcklqdq    xm2, xm4, xm0
    punpckhqdq    xm3, xm4, xm0
    punpcklqdq    xm4, xm5, xm1
    punpckhqdq    xm5, xm5, xm1
    ; Reload into xm0..xm3 cleanly
    mova          xm0, xm2
    mova          xm1, xm3
    mova          xm2, xm4
    mova          xm3, xm5
    paddd         xm0, [pd_32]
    IDCT4_1D      d, 0, 1, 2, 3, 4, 5
    pxor           m5, m5
    movu      [r1+ 0], m5
    movu      [r1+32], m5
    psrad         xm0, 6
    psrad         xm1, 6
    psrad         xm2, 6
    psrad         xm3, 6
    packssdw      xm0, xm0, xm1
    packssdw      xm2, xm2, xm3
    movq          xm4, [r0]
    movhps        xm4, [r0+r2]
    paddsw        xm0, xm4
    mova          xm1, [pw_pixel_max]
    CLIPW         xm0, xm5, xm1
    movq         [r0], xm0
    movhps    [r0+r2], xm0
    lea            r0, [r0+r2*2]
    movq          xm4, [r0]
    movhps        xm4, [r0+r2]
    paddsw        xm2, xm4
    CLIPW         xm2, xm5, xm1
    movq         [r0], xm2
    movhps    [r0+r2], xm2
    RET

; Helper: single 4x4 IDCT add (r5 = dst_off, r0 = dst_base, r2 = block, r3 = stride)
; Clobbers r5, m0..m5. Caller must preserve/declare 6 xmms.
ALIGN 16
add4x4_idct_10_avx2_helper:
    RESET_MM_PERMUTATION
    add            r5, r0
    movu          xm0, [r2+ 0]
    movu          xm1, [r2+16]
    movu          xm2, [r2+32]
    movu          xm3, [r2+48]
    IDCT4_1D      d, 0, 1, 2, 3, 4, 5
    punpckldq     xm4, xm0, xm1
    punpckhdq     xm5, xm0, xm1
    punpckldq     xm0, xm2, xm3
    punpckhdq     xm1, xm2, xm3
    punpcklqdq    xm2, xm4, xm0
    punpckhqdq    xm3, xm4, xm0
    punpcklqdq    xm4, xm5, xm1
    punpckhqdq    xm5, xm5, xm1
    mova          xm0, xm2
    mova          xm1, xm3
    mova          xm2, xm4
    mova          xm3, xm5
    paddd         xm0, [pd_32]
    IDCT4_1D      d, 0, 1, 2, 3, 4, 5
    pxor           m5, m5
    movu      [r2+ 0], m5
    movu      [r2+32], m5
    psrad         xm0, 6
    psrad         xm1, 6
    psrad         xm2, 6
    psrad         xm3, 6
    packssdw      xm0, xm0, xm1
    packssdw      xm2, xm2, xm3
    movq          xm4, [r5]
    movhps        xm4, [r5+r3]
    paddsw        xm0, xm4
    mova          xm1, [pw_pixel_max]
    CLIPW         xm0, xm5, xm1
    movq         [r5], xm0
    movhps    [r5+r3], xm0
    lea            r5, [r5+r3*2]
    movq          xm4, [r5]
    movhps        xm4, [r5+r3]
    paddsw        xm2, xm4
    CLIPW         xm2, xm5, xm1
    movq         [r5], xm2
    movhps    [r5+r3], xm2
    ret

; Helper: 2-wide parallel YMM 4x4 IDCT add!
; Inputs: r5 = dst_off_A, r6 = dst_off_B, r0 = dst_base, r2 = block_A (block_B = r2+64), r3 = stride
; Clobbers r5, r6, m0..m5.
ALIGN 16
add4x4_idct_x2_10_avx2_helper:
    RESET_MM_PERMUTATION
    add            r5, r0
    add            r6, r0
    movu          xm0, [r2+ 0]
    vinserti128    m0, m0, [r2+64+ 0], 1
    movu          xm1, [r2+16]
    vinserti128    m1, m1, [r2+64+16], 1
    movu          xm2, [r2+32]
    vinserti128    m2, m2, [r2+64+32], 1
    movu          xm3, [r2+48]
    vinserti128    m3, m3, [r2+64+48], 1
    IDCT4_1D      d, 0, 1, 2, 3, 4, 5
    TRANSPOSE4x4D 0, 1, 2, 3, 4
    paddd          m0, [pd_32_y]
    IDCT4_1D      d, 0, 1, 2, 3, 4, 5
    pxor           m5, m5
    movu      [r2+ 0], m5
    movu      [r2+32], m5
    movu      [r2+64], m5
    movu      [r2+96], m5
    psrad          m0, 6
    psrad          m1, 6
    psrad          m2, 6
    psrad          m3, 6
    packssdw       m0, m0, m1           ; [A.r0, A.r1 | B.r0, B.r1]
    packssdw       m2, m2, m3           ; [A.r2, A.r3 | B.r2, B.r3]
    movq          xm1, [r5]
    movhps        xm1, [r5+r3]
    movq          xm4, [r6]
    movhps        xm4, [r6+r3]
    vinserti128    m1, m1, xm4, 1
    paddsw         m0, m0, m1
    mova           m4, [pw_1023_y]
    CLIPW          m0, m5, m4
    movq         [r5], xm0
    movhps    [r5+r3], xm0
    vextracti128  xm1, m0, 1
    movq         [r6], xm1
    movhps    [r6+r3], xm1
    lea            r5, [r5+r3*2]
    lea            r6, [r6+r3*2]
    movq          xm3, [r5]
    movhps        xm3, [r5+r3]
    movq          xm1, [r6]
    movhps        xm1, [r6+r3]
    vinserti128    m3, m3, xm1, 1
    paddsw         m2, m2, m3
    CLIPW          m2, m5, m4
    movq         [r5], xm2
    movhps    [r5+r3], xm2
    vextracti128  xm3, m2, 1
    movq         [r6], xm3
    movhps    [r6+r3], xm3
    ret

; Helper: 2-wide DC-only add for adjacent intra/chroma pair (r5 = dst_off_A, r0 = dst_base, r2 = block_A, r3 = stride)
; Clobbers r5, r6, m0..m5.
ALIGN 16
idct_dc_add_x2_10_avx2_helper:
    RESET_MM_PERMUTATION
    add            r5, r0
    movd          xm0, [r2+ 0]
    movd          xm1, [r2+64]
    mov   dword [r2+ 0], 0
    mov   dword [r2+64], 0
    punpckldq     xm0, xm1
    paddd         xm0, [pd_32]
    psrad         xm0, 6
    pshuflw       xm1, xm0, 0xAA        ; dcB x4
    pshuflw       xm0, xm0, 0x00        ; dcA x4
    punpcklqdq    xm0, xm1              ; [dcA x4, dcB x4]
    vinserti128    m0, m0, xm0, 1       ; 2 rows of [dcA x4, dcB x4]
    lea            r6, [r3*3]
    movu          xm1, [r5]
    vinserti128    m1, m1, [r5+r3], 1
    movu          xm2, [r5+r3*2]
    vinserti128    m2, m2, [r5+r6], 1
    paddw          m1, m0
    paddw          m2, m0
    pxor           m3, m3
    mova           m4, [pw_1023_y]
    CLIPW          m1, m3, m4
    CLIPW          m2, m3, m4
    movu         [r5], xm1
    vextracti128 [r5+r3], m1, 1
    movu    [r5+r3*2], xm2
    vextracti128 [r5+r6], m2, 1
    ret

%macro ADD16_PAIR_AVX2 2
    cmp word [r4+%2], 0
    jz .skip_%1
    cmp byte [r4+%2], 0
    jz .only_hi_%1
    cmp byte [r4+%2+1], 0
    jz .only_lo_%1
    mov           r5d, [r1+(%1+0)*4]
    mov           r6d, [r1+(%1+1)*4]
    call add4x4_idct_x2_10_avx2_helper
    jmp .skip_%1
.only_lo_%1:
    mov           r5d, [r1+(%1+0)*4]
    call add4x4_idct_10_avx2_helper
    jmp .skip_%1
.only_hi_%1:
    add            r2, 64
    mov           r5d, [r1+(%1+1)*4]
    call add4x4_idct_10_avx2_helper
    sub            r2, 64
.skip_%1:
%if %1 < 14
    add            r2, 128
%endif
%endmacro

cglobal h264_idct_add16_10, 5, 7, 6
    ADD16_PAIR_AVX2  0, 4+1*8
    ADD16_PAIR_AVX2  2, 4+2*8
    ADD16_PAIR_AVX2  4, 6+1*8
    ADD16_PAIR_AVX2  6, 6+2*8
    ADD16_PAIR_AVX2  8, 4+3*8
    ADD16_PAIR_AVX2 10, 4+4*8
    ADD16_PAIR_AVX2 12, 6+3*8
    ADD16_PAIR_AVX2 14, 6+4*8
    RET

%macro ADD16_INTRA_PAIR_AVX2 3 ; blk_idx, nnz_off, advance
    cmp word [r4+%2], 0
    jnz .ac_%1
    mov           r5d, [r2+ 0]
    or            r5d, [r2+64]
    jz .done_%1
    mov           r5d, [r1+(%1+0)*4]
    call idct_dc_add_x2_10_avx2_helper
    jmp .done_%1
.ac_%1:
    mov           r5d, [r1+(%1+0)*4]
    mov           r6d, [r1+(%1+1)*4]
    call add4x4_idct_x2_10_avx2_helper
.done_%1:
%if %3
    add            r2, 128
%endif
%endmacro

cglobal h264_idct_add16intra_10, 5, 7, 6
    ADD16_INTRA_PAIR_AVX2  0, 4+1*8, 1
    ADD16_INTRA_PAIR_AVX2  2, 4+2*8, 1
    ADD16_INTRA_PAIR_AVX2  4, 6+1*8, 1
    ADD16_INTRA_PAIR_AVX2  6, 6+2*8, 1
    ADD16_INTRA_PAIR_AVX2  8, 4+3*8, 1
    ADD16_INTRA_PAIR_AVX2 10, 4+4*8, 1
    ADD16_INTRA_PAIR_AVX2 12, 6+3*8, 1
    ADD16_INTRA_PAIR_AVX2 14, 6+4*8, 0
    RET

cglobal h264_idct_add8_10, 5, 8, 6
    mov            r7, r0
    add            r2, 1024
    mov            r0, [r7]
    ADD16_INTRA_PAIR_AVX2 16, 4+ 6*8, 1
    ADD16_INTRA_PAIR_AVX2 18, 4+ 7*8, 1
    add            r2, 1024-128*2
    mov            r0, [r7+gprsize]
    ADD16_INTRA_PAIR_AVX2 32, 4+11*8, 1
    ADD16_INTRA_PAIR_AVX2 34, 4+12*8, 0
    RET

cglobal h264_idct_add8_422_10, 5, 8, 6
    mov            r7, r0
    add            r2, 1024
    mov            r0, [r7]
    ADD16_INTRA_PAIR_AVX2 16, 4+ 6*8, 1
    ADD16_INTRA_PAIR_AVX2 18, 4+ 7*8, 1
    ADD16_INTRA_PAIR_AVX2 24, 4+ 8*8, 1
    ADD16_INTRA_PAIR_AVX2 26, 4+ 9*8, 1
    add            r2, 1024-128*4
    mov            r0, [r7+gprsize]
    ADD16_INTRA_PAIR_AVX2 32, 4+11*8, 1
    ADD16_INTRA_PAIR_AVX2 34, 4+12*8, 1
    ADD16_INTRA_PAIR_AVX2 40, 4+13*8, 1
    ADD16_INTRA_PAIR_AVX2 42, 4+14*8, 0
    RET
%endif ; ARCH_X86_64 && HAVE_AVX2_EXTERNAL
