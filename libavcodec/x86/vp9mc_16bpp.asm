;******************************************************************************
;* VP9 MC SIMD optimizations
;*
;* Copyright (c) 2015 Ronald S. Bultje <rsbultje gmail com>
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

cextern pd_64
cextern pw_1023
cextern pw_4095
pb_interleave_eo16: times 2 db 0, 1, 8, 9, 2, 3, 10, 11, 4, 5, 12, 13, 6, 7, 14, 15
%if ARCH_X86_64
pb_h4_01: times 2 db  0,  1,  2,  3,  2,  3,  4,  5,  4,  5,  6,  7,  6,  7,  8,  9
pb_h4_23: times 2 db  4,  5,  6,  7,  6,  7,  8,  9,  8,  9, 10, 11, 10, 11, 12, 13
pb_h4_45: times 2 db  2,  3,  4,  5,  4,  5,  6,  7,  6,  7,  8,  9,  8,  9, 10, 11
pb_h4_67: times 2 db  6,  7,  8,  9,  8,  9, 10, 11, 10, 11, 12, 13, 12, 13, 14, 15
%endif

SECTION .text

%macro filter_h4_fn 1-2 12
cglobal vp9_%1_8tap_1d_h_4_10, 6, 6, %2, dst, dstride, src, sstride, h, filtery
    mova        m5, [pw_1023]
.body:
%if notcpuflag(sse4) && ARCH_X86_64
    pxor       m11, m11
%endif
    mova        m6, [pd_64]
    mova        m7, [filteryq+ 0]
%if ARCH_X86_64 && mmsize > 8
    mova        m8, [filteryq+32]
    mova        m9, [filteryq+64]
    mova       m10, [filteryq+96]
%endif
.loop:
    movh        m0, [srcq-6]
    movh        m1, [srcq-4]
    movh        m2, [srcq-2]
    movh        m3, [srcq+0]
    movh        m4, [srcq+2]
    punpcklwd   m0, m1
    punpcklwd   m2, m3
    pmaddwd     m0, m7
%if ARCH_X86_64 && mmsize > 8
    pmaddwd     m2, m8
%else
    pmaddwd     m2, [filteryq+32]
%endif
    movu        m1, [srcq+4]
    movu        m3, [srcq+6]
    paddd       m0, m2
    movu        m2, [srcq+8]
    add       srcq, sstrideq
    punpcklwd   m4, m1
    punpcklwd   m3, m2
%if ARCH_X86_64 && mmsize > 8
    pmaddwd     m4, m9
    pmaddwd     m3, m10
%else
    pmaddwd     m4, [filteryq+64]
    pmaddwd     m3, [filteryq+96]
%endif
    paddd       m0, m4
    paddd       m0, m3
    paddd       m0, m6
    psrad       m0, 7
%if cpuflag(sse4)
    packusdw    m0, m0
%else
    packssdw    m0, m0
%endif
%ifidn %1, avg
    movh        m1, [dstq]
%endif
    pminsw      m0, m5
%if notcpuflag(sse4)
%if ARCH_X86_64
    pmaxsw      m0, m11
%else
    pxor        m2, m2
    pmaxsw      m0, m2
%endif
%endif
%ifidn %1, avg
    pavgw       m0, m1
%endif
    movh    [dstq], m0
    add       dstq, dstrideq
    dec         hd
    jg .loop
    RET

cglobal vp9_%1_8tap_1d_h_4_12, 6, 6, %2, dst, dstride, src, sstride, h, filtery
    mova        m5, [pw_4095]
    jmp mangle(private_prefix %+ _ %+ vp9_%1_8tap_1d_h_4_10 %+ SUFFIX).body
%endmacro

INIT_XMM sse2
filter_h4_fn put
filter_h4_fn avg

%macro filter_h_fn 1-2 12
%assign %%px mmsize/2
cglobal vp9_%1_8tap_1d_h_ %+ %%px %+ _10, 6, 6, %2, dst, dstride, src, sstride, h, filtery
    mova        m5, [pw_1023]
.body:
%if ARCH_X86_64 && cpuflag(avx2)
    mova       m11, [pb_interleave_eo16]
    mova        m6, [pd_64]
    mova        m7, [filteryq+ 0]
    mova        m8, [filteryq+32]
    mova        m9, [filteryq+64]
    mova       m10, [filteryq+96]
align 16
.loop:
    pmaddwd     m0, m7, [srcq-6]
    pmaddwd     m1, m7, [srcq-4]
    pmaddwd     m2, m8, [srcq-2]
    pmaddwd     m3, m8, [srcq+0]
    paddd       m0, m2
    paddd       m1, m3
    pmaddwd     m4, m9, [srcq+2]
    pmaddwd     m2, m9, [srcq+4]
    paddd       m0, m4
    paddd       m1, m2
    pmaddwd     m3, m10, [srcq+6]
    pmaddwd     m4, m10, [srcq+8]
    add       srcq, sstrideq
    paddd       m0, m3
    paddd       m1, m4
    paddd       m0, m6
    paddd       m1, m6
    psrad       m0, 7
    psrad       m1, 7
    packusdw    m0, m1
    pshufb      m0, m11
    pminsw      m0, m5
%ifidn %1, avg
    pavgw       m0, [dstq]
%endif
    mova    [dstq], m0
    add       dstq, dstrideq
    dec         hd
    jg .loop
    RET
%else
%if notcpuflag(sse4) && ARCH_X86_64
    pxor       m11, m11
%endif
    mova        m6, [pd_64]
    mova        m7, [filteryq+ 0]
%if ARCH_X86_64 && mmsize > 8
    mova        m8, [filteryq+32]
    mova        m9, [filteryq+64]
    mova       m10, [filteryq+96]
%endif
.loop:
    movu        m0, [srcq-6]
    movu        m1, [srcq-4]
    movu        m2, [srcq-2]
    movu        m3, [srcq+0]
    movu        m4, [srcq+2]
    pmaddwd     m0, m7
    pmaddwd     m1, m7
%if ARCH_X86_64 && mmsize > 8
    pmaddwd     m2, m8
    pmaddwd     m3, m8
    pmaddwd     m4, m9
%else
    pmaddwd     m2, [filteryq+32]
    pmaddwd     m3, [filteryq+32]
    pmaddwd     m4, [filteryq+64]
%endif
    paddd       m0, m2
    paddd       m1, m3
    paddd       m0, m4
    movu        m2, [srcq+4]
    movu        m3, [srcq+6]
    movu        m4, [srcq+8]
    add       srcq, sstrideq
%if ARCH_X86_64 && mmsize > 8
    pmaddwd     m2, m9
    pmaddwd     m3, m10
    pmaddwd     m4, m10
%else
    pmaddwd     m2, [filteryq+64]
    pmaddwd     m3, [filteryq+96]
    pmaddwd     m4, [filteryq+96]
%endif
    paddd       m1, m2
    paddd       m0, m3
    paddd       m1, m4
    paddd       m0, m6
    paddd       m1, m6
    psrad       m0, 7
    psrad       m1, 7
%if cpuflag(sse4)
    packusdw    m0, m0
    packusdw    m1, m1
%else
    packssdw    m0, m0
    packssdw    m1, m1
%endif
    punpcklwd   m0, m1
    pminsw      m0, m5
%if notcpuflag(sse4)
%if ARCH_X86_64
    pmaxsw      m0, m11
%else
    pxor        m2, m2
    pmaxsw      m0, m2
%endif
%endif
%ifidn %1, avg
    pavgw       m0, [dstq]
%endif
    mova    [dstq], m0
    add       dstq, dstrideq
    dec         hd
    jg .loop
    RET
%endif

cglobal vp9_%1_8tap_1d_h_ %+ %%px %+ _12, 6, 6, %2, dst, dstride, src, sstride, h, filtery
    mova        m5, [pw_4095]
    jmp mangle(private_prefix %+ _ %+ vp9_%1_8tap_1d_h_ %+ %%px %+ _10 %+ SUFFIX).body
%endmacro

INIT_XMM sse2
filter_h_fn put
filter_h_fn avg
%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2
filter_h_fn put
filter_h_fn avg
%endif

%macro filter_v4_fn 1-2 12
%if ARCH_X86_64
cglobal vp9_%1_8tap_1d_v_4_10, 6, 8, %2, dst, dstride, src, sstride, h, filtery, src4, sstride3
%else
cglobal vp9_%1_8tap_1d_v_4_10, 4, 7, %2, dst, dstride, src, sstride, filtery, src4, sstride3
    mov   filteryq, r5mp
%define hd r4mp
%endif
    mova        m5, [pw_1023]
.body:
%if notcpuflag(sse4) && ARCH_X86_64
    pxor       m11, m11
%endif
    mova        m6, [pd_64]
    lea  sstride3q, [sstrideq*3]
    lea      src4q, [srcq+sstrideq]
    sub       srcq, sstride3q
    mova        m7, [filteryq+  0]
%if ARCH_X86_64 && mmsize > 8
    mova        m8, [filteryq+ 32]
    mova        m9, [filteryq+ 64]
    mova       m10, [filteryq+ 96]
%endif
.loop:
    ; FIXME maybe reuse loads from previous rows, or just
    ; more generally unroll this to prevent multiple loads of
    ; the same data?
    movh        m0, [srcq]
    movh        m1, [srcq+sstrideq]
    movh        m2, [srcq+sstrideq*2]
    movh        m3, [srcq+sstride3q]
    add       srcq, sstrideq
    movh        m4, [src4q]
    punpcklwd   m0, m1
    punpcklwd   m2, m3
    pmaddwd     m0, m7
%if ARCH_X86_64 && mmsize > 8
    pmaddwd     m2, m8
%else
    pmaddwd     m2, [filteryq+ 32]
%endif
    movh        m1, [src4q+sstrideq]
    movh        m3, [src4q+sstrideq*2]
    paddd       m0, m2
    movh        m2, [src4q+sstride3q]
    add      src4q, sstrideq
    punpcklwd   m4, m1
    punpcklwd   m3, m2
%if ARCH_X86_64 && mmsize > 8
    pmaddwd     m4, m9
    pmaddwd     m3, m10
%else
    pmaddwd     m4, [filteryq+ 64]
    pmaddwd     m3, [filteryq+ 96]
%endif
    paddd       m0, m4
    paddd       m0, m3
    paddd       m0, m6
    psrad       m0, 7
%if cpuflag(sse4)
    packusdw    m0, m0
%else
    packssdw    m0, m0
%endif
%ifidn %1, avg
    movh        m1, [dstq]
%endif
    pminsw      m0, m5
%if notcpuflag(sse4)
%if ARCH_X86_64
    pmaxsw      m0, m11
%else
    pxor        m2, m2
    pmaxsw      m0, m2
%endif
%endif
%ifidn %1, avg
    pavgw       m0, m1
%endif
    movh    [dstq], m0
    add       dstq, dstrideq
    dec         hd
    jg .loop
    RET

%if ARCH_X86_64
cglobal vp9_%1_8tap_1d_v_4_12, 6, 8, %2, dst, dstride, src, sstride, h, filtery, src4, sstride3
%else
cglobal vp9_%1_8tap_1d_v_4_12, 4, 7, %2, dst, dstride, src, sstride, filtery, src4, sstride3
    mov   filteryq, r5mp
%endif
    mova        m5, [pw_4095]
    jmp mangle(private_prefix %+ _ %+ vp9_%1_8tap_1d_v_4_10 %+ SUFFIX).body
%endmacro

INIT_XMM sse2
filter_v4_fn put
filter_v4_fn avg

%macro filter_v_fn 1-2 13
%assign %%px mmsize/2
%if ARCH_X86_64 && cpuflag(avx2)
cglobal vp9_%1_8tap_1d_v_ %+ %%px %+ _10, 6, 10, 16, dst, dstride, src, sstride, h, filtery, sstride3, dst0, h0, pmax
    lea      pmaxq, [pw_1023]
.body:
    mova       m13, [pd_64]
    mova        m8, [filteryq+  0]
    mova        m9, [filteryq+ 32]
    mova       m10, [filteryq+ 64]
    mova       m11, [filteryq+ 96]
    lea  sstride3q, [sstrideq*3]
    sub       srcq, sstride3q
    lea   filteryq, [srcq+16]
    lea      dst0q, [dstq+16]
    mov        h0d, hd
.strip:
    movu       xm0, [srcq]
    movu       xm1, [srcq+sstrideq]
    movu       xm2, [srcq+sstrideq*2]
    movu       xm3, [srcq+sstride3q]
    lea       srcq, [srcq+sstrideq*4]
    movu       xm4, [srcq]
    movu       xm5, [srcq+sstrideq]
    movu      xm12, [srcq+sstrideq*2]
    add       srcq, sstride3q
    vinserti128 m6, m0, xm1, 1
    vinserti128 m7, m1, xm2, 1
    punpcklwd   m0, m6, m7
    punpckhwd   m1, m6, m7
    vinserti128 m6, m2, xm3, 1
    vinserti128 m7, m3, xm4, 1
    punpcklwd   m2, m6, m7
    punpckhwd   m3, m6, m7
    vinserti128 m6, m4, xm5, 1
    vinserti128 m7, m5, xm12, 1
    punpcklwd   m4, m6, m7
    punpckhwd   m5, m6, m7
align 16
.loop:
    movu       xm6, [srcq]
    movu       xm7, [srcq+sstrideq]
    lea       srcq, [srcq+sstrideq*2]
    vinserti128 m14, m12, xm6, 1
    mova       xm12, xm7
    vinserti128  m6,  m6, xm7, 1
    punpckhwd    m7, m14, m6
    punpcklwd    m6, m14, m6
    pmaddwd      m0, m8
    pmaddwd      m1, m8
    pmaddwd     m14, m4, m10
    pmaddwd     m15, m5, m10
    paddd        m0, m14
    paddd        m1, m15
    pmaddwd     m14, m2, m9
    pmaddwd     m15, m6, m11
    paddd       m14, m15
    paddd        m0, m14
    pmaddwd     m14, m3, m9
    pmaddwd     m15, m7, m11
    paddd       m14, m15
    paddd        m1, m14
    paddd        m0, m13
    paddd        m1, m13
    psrad        m0, 7
    psrad        m1, 7
    packusdw     m0, m1
    pminsw       m0, [pmaxq]
%ifidn %1, avg
    mova       xm14, [dstq]
    vinserti128 m14, m14, [dstq+dstrideq], 1
    pavgw        m0, m14
%endif
    mova        [dstq], xm0
    vextracti128 [dstq+dstrideq], m0, 1
    mova         m0, m2
    mova         m1, m3
    mova         m2, m4
    mova         m3, m5
    mova         m4, m6
    mova         m5, m7
    lea        dstq, [dstq+dstrideq*2]
    sub          hd, 2
    jg .loop
    test      dst0q, dst0q
    jz .done
    mov        srcq, filteryq
    mov        dstq, dst0q
    mov          hd, h0d
    xor       dst0d, dst0d
    jmp .strip
.done:
    RET

cglobal vp9_%1_8tap_1d_v_ %+ %%px %+ _12, 6, 10, 16, dst, dstride, src, sstride, h, filtery, sstride3, dst0, h0, pmax
    lea      pmaxq, [pw_4095]
    jmp mangle(private_prefix %+ _ %+ vp9_%1_8tap_1d_v_ %+ %%px %+ _10 %+ SUFFIX).body
%else
%if ARCH_X86_64
cglobal vp9_%1_8tap_1d_v_ %+ %%px %+ _10, 6, 8, %2, dst, dstride, src, sstride, h, filtery, src4, sstride3
%else
cglobal vp9_%1_8tap_1d_v_ %+ %%px %+ _10, 4, 7, %2, dst, dstride, src, sstride, filtery, src4, sstride3
    mov   filteryq, r5mp
%define hd r4mp
%endif
    mova        m5, [pw_1023]
.body:
%if notcpuflag(sse4) && ARCH_X86_64
    pxor       m12, m12
%endif
%if ARCH_X86_64
    mova       m11, [pd_64]
%endif
    lea  sstride3q, [sstrideq*3]
    lea      src4q, [srcq+sstrideq]
    sub       srcq, sstride3q
    mova        m7, [filteryq+  0]
%if ARCH_X86_64 && mmsize > 8
    mova        m8, [filteryq+ 32]
    mova        m9, [filteryq+ 64]
    mova       m10, [filteryq+ 96]
%endif
.loop:
    ; FIXME maybe reuse loads from previous rows, or just
    ; more generally unroll this to prevent multiple loads of
    ; the same data?
    movu        m0, [srcq]
    movu        m1, [srcq+sstrideq]
    movu        m2, [srcq+sstrideq*2]
    movu        m3, [srcq+sstride3q]
    add       srcq, sstrideq
    movu        m4, [src4q]
    SBUTTERFLY  wd, 0, 1, 6
    SBUTTERFLY  wd, 2, 3, 6
    pmaddwd     m0, m7
    pmaddwd     m1, m7
%if ARCH_X86_64 && mmsize > 8
    pmaddwd     m2, m8
    pmaddwd     m3, m8
%else
    pmaddwd     m2, [filteryq+ 32]
    pmaddwd     m3, [filteryq+ 32]
%endif
    paddd       m0, m2
    paddd       m1, m3
    movu        m2, [src4q+sstrideq]
    movu        m3, [src4q+sstrideq*2]
    SBUTTERFLY  wd, 4, 2, 6
%if ARCH_X86_64 && mmsize > 8
    pmaddwd     m4, m9
    pmaddwd     m2, m9
%else
    pmaddwd     m4, [filteryq+ 64]
    pmaddwd     m2, [filteryq+ 64]
%endif
    paddd       m0, m4
    paddd       m1, m2
    movu        m4, [src4q+sstride3q]
    add      src4q, sstrideq
    SBUTTERFLY  wd, 3, 4, 6
%if ARCH_X86_64 && mmsize > 8
    pmaddwd     m3, m10
    pmaddwd     m4, m10
%else
    pmaddwd     m3, [filteryq+ 96]
    pmaddwd     m4, [filteryq+ 96]
%endif
    paddd       m0, m3
    paddd       m1, m4
%if ARCH_X86_64
    paddd       m0, m11
    paddd       m1, m11
%else
    paddd       m0, [pd_64]
    paddd       m1, [pd_64]
%endif
    psrad       m0, 7
    psrad       m1, 7
%if cpuflag(sse4)
    packusdw    m0, m1
%else
    packssdw    m0, m1
%endif
    pminsw      m0, m5
%if notcpuflag(sse4)
%if ARCH_X86_64
    pmaxsw      m0, m12
%else
    pxor        m2, m2
    pmaxsw      m0, m2
%endif
%endif
%ifidn %1, avg
    pavgw       m0, [dstq]
%endif
    mova    [dstq], m0
    add       dstq, dstrideq
    dec         hd
    jg .loop
    RET

%if ARCH_X86_64
cglobal vp9_%1_8tap_1d_v_ %+ %%px %+ _12, 6, 8, %2, dst, dstride, src, sstride, h, filtery, src4, sstride3
%else
cglobal vp9_%1_8tap_1d_v_ %+ %%px %+ _12, 4, 7, %2, dst, dstride, src, sstride, filtery, src4, sstride3
    mov   filteryq, r5mp
%endif
    mova        m5, [pw_4095]
    jmp mangle(private_prefix %+ _ %+ vp9_%1_8tap_1d_v_ %+ %%px %+ _10 %+ SUFFIX).body
%endif
%endmacro

INIT_XMM sse2
filter_v_fn put
filter_v_fn avg
%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2
filter_v_fn put
filter_v_fn avg

%if ARCH_X86_64

;******************************************************************************
; Narrow-width (w=8 and w=4) 10/12-bit AVX2 MC kernels (2-row YMM + fused 2D hv_4)
;******************************************************************************

%macro filter_h8_avx2_fn 1
cglobal vp9_%1_8tap_1d_h_8_10, 6, 6, 15, dst, dstride, src, sstride, h, filtery
    vmovdqa     m5, [pw_1023]
.body:
    vmovdqa     m6, [pd_64]
    vmovdqa     m7, [filteryq+ 0]
    vmovdqa     m8, [filteryq+32]
    vmovdqa     m9, [filteryq+64]
    vmovdqa    m10, [filteryq+96]
    vmovdqa    m11, [pb_interleave_eo16]
    cmp         hd, 2
    jl .tail
align 16
.loop2:
    vmovdqu   xm12, [srcq-6]
    vinserti128 m12, m12, [srcq+sstrideq-6], 1
    vmovdqu   xm13, [srcq+8]
    vinserti128 m13, m13, [srcq+sstrideq+8], 1
    lea       srcq, [srcq+sstrideq*2]
    vpsrldq    m14, m13, 2
    vpmaddwd    m0, m12, m7
    vpalignr    m2, m14, m12, 2
    vpmaddwd    m1, m2, m7
    vpalignr    m2, m14, m12, 4
    vpalignr    m3, m14, m12, 6
    vpmaddwd    m2, m2, m8
    vpmaddwd    m3, m3, m8
    vpaddd      m0, m0, m2
    vpaddd      m1, m1, m3
    vpalignr    m2, m14, m12, 8
    vpalignr    m3, m14, m12, 10
    vpmaddwd    m2, m2, m9
    vpmaddwd    m3, m3, m9
    vpaddd      m0, m0, m2
    vpaddd      m1, m1, m3
    vpalignr    m2, m14, m12, 12
    vpmaddwd    m2, m2, m10
    vpmaddwd    m3, m13, m10
    vpaddd      m0, m0, m2
    vpaddd      m1, m1, m3
    vpaddd      m0, m0, m6
    vpaddd      m1, m1, m6
    vpsrad      m0, m0, 7
    vpsrad      m1, m1, 7
    vpackusdw   m0, m0, m1
    vpshufb     m0, m0, m11
    vpminsw     m0, m0, m5
%ifidn %1, avg
    vmovdqu    xm2, [dstq]
    vinserti128 m2, m2, [dstq+dstrideq], 1
    vpavgw      m0, m0, m2
%endif
    vmovdqu [dstq], xm0
    vextracti128 [dstq+dstrideq], m0, 1
    lea       dstq, [dstq+dstrideq*2]
    sub         hd, 2
    cmp         hd, 2
    jge .loop2
.tail:
    test        hd, hd
    jz .done
    vmovdqu   xm12, [srcq-6]
    vmovdqu   xm13, [srcq+8]
    vpsrldq   xm14, xm13, 2
    vpmaddwd   xm0, xm12, xm7
    vpalignr   xm2, xm14, xm12, 2
    vpmaddwd   xm1, xm2, xm7
    vpalignr   xm2, xm14, xm12, 4
    vpalignr   xm3, xm14, xm12, 6
    vpmaddwd   xm2, xm2, xm8
    vpmaddwd   xm3, xm3, xm8
    vpaddd     xm0, xm0, xm2
    vpaddd     xm1, xm1, xm3
    vpalignr   xm2, xm14, xm12, 8
    vpalignr   xm3, xm14, xm12, 10
    vpmaddwd   xm2, xm2, xm9
    vpmaddwd   xm3, xm3, xm9
    vpaddd     xm0, xm0, xm2
    vpaddd     xm1, xm1, xm3
    vpalignr   xm2, xm14, xm12, 12
    vpmaddwd   xm2, xm2, xm10
    vpmaddwd   xm3, xm13, xm10
    vpaddd     xm0, xm0, xm2
    vpaddd     xm1, xm1, xm3
    vpaddd     xm0, xm0, xm6
    vpaddd     xm1, xm1, xm6
    vpsrad     xm0, xm0, 7
    vpsrad     xm1, xm1, 7
    vpackusdw  xm0, xm0, xm1
    vpshufb    xm0, xm0, xm11
    vpminsw    xm0, xm0, xm5
%ifidn %1, avg
    vpavgw     xm0, xm0, [dstq]
%endif
    vmovdqu [dstq], xm0
.done:
    RET

cglobal vp9_%1_8tap_1d_h_8_12, 6, 6, 15, dst, dstride, src, sstride, h, filtery
    vmovdqa     m5, [pw_4095]
    jmp mangle(private_prefix %+ _ %+ vp9_%1_8tap_1d_h_8_10 %+ SUFFIX).body
%endmacro

filter_h8_avx2_fn put
filter_h8_avx2_fn avg

%macro filter_v8_avx2_fn 1
cglobal vp9_%1_8tap_1d_v_8_10, 6, 8, 16, dst, dstride, src, sstride, h, filtery, sstride3, pmax
    lea      pmaxq, [pw_1023]
.body:
    vmovdqa    m13, [pd_64]
    vmovdqa     m8, [filteryq+  0]
    vmovdqa     m9, [filteryq+ 32]
    vmovdqa    m10, [filteryq+ 64]
    vmovdqa    m11, [filteryq+ 96]
    lea  sstride3q, [sstrideq*3]
    sub       srcq, sstride3q
    vmovdqu    xm0, [srcq]
    vmovdqu    xm1, [srcq+sstrideq]
    vmovdqu    xm2, [srcq+sstrideq*2]
    vmovdqu    xm3, [srcq+sstride3q]
    lea       srcq, [srcq+sstrideq*4]
    vmovdqu    xm4, [srcq]
    vmovdqu    xm5, [srcq+sstrideq]
    vmovdqu   xm12, [srcq+sstrideq*2]
    add       srcq, sstride3q
    vinserti128 m6, m0, xm1, 1
    vinserti128 m7, m1, xm2, 1
    vpunpcklwd  m0, m6, m7
    vpunpckhwd  m1, m6, m7
    vinserti128 m6, m2, xm3, 1
    vinserti128 m7, m3, xm4, 1
    vpunpcklwd  m2, m6, m7
    vpunpckhwd  m3, m6, m7
    vinserti128 m6, m4, xm5, 1
    vinserti128 m7, m5, xm12, 1
    vpunpcklwd  m4, m6, m7
    vpunpckhwd  m5, m6, m7
align 16
.loop:
    vmovdqu    xm6, [srcq]
    vmovdqu    xm7, [srcq+sstrideq]
    lea       srcq, [srcq+sstrideq*2]
    vinserti128 m14, m12, xm6, 1
    vmovdqa   xm12, xm7
    vinserti128 m6,  m6, xm7, 1
    vpunpckhwd  m7, m14, m6
    vpunpcklwd  m6, m14, m6
    vpmaddwd    m0, m0, m8
    vpmaddwd    m1, m1, m8
    vpmaddwd   m14, m4, m10
    vpmaddwd   m15, m5, m10
    vpaddd      m0, m0, m14
    vpaddd      m1, m1, m15
    vpmaddwd   m14, m2, m9
    vpmaddwd   m15, m6, m11
    vpaddd     m14, m14, m15
    vpaddd      m0, m0, m14
    vpmaddwd   m14, m3, m9
    vpmaddwd   m15, m7, m11
    vpaddd     m14, m14, m15
    vpaddd      m1, m1, m14
    vpaddd      m0, m0, m13
    vpaddd      m1, m1, m13
    vpsrad      m0, m0, 7
    vpsrad      m1, m1, 7
    vpackusdw   m0, m0, m1
    vpminsw     m0, m0, [pmaxq]
%ifidn %1, avg
    vmovdqu   xm14, [dstq]
    vinserti128 m14, m14, [dstq+dstrideq], 1
    vpavgw      m0, m0, m14
%endif
    vmovdqu [dstq], xm0
    vextracti128 [dstq+dstrideq], m0, 1
    vmovdqa     m0, m2
    vmovdqa     m1, m3
    vmovdqa     m2, m4
    vmovdqa     m3, m5
    vmovdqa     m4, m6
    vmovdqa     m5, m7
    lea       dstq, [dstq+dstrideq*2]
    sub         hd, 2
    jg .loop
    RET

cglobal vp9_%1_8tap_1d_v_8_12, 6, 8, 16, dst, dstride, src, sstride, h, filtery, sstride3, pmax
    lea      pmaxq, [pw_4095]
    jmp mangle(private_prefix %+ _ %+ vp9_%1_8tap_1d_v_8_10 %+ SUFFIX).body
%endmacro

filter_v8_avx2_fn put
filter_v8_avx2_fn avg

%macro filter_h4_avx2_fn 1
cglobal vp9_%1_8tap_1d_h_4_10, 6, 6, 15, dst, dstride, src, sstride, h, filtery
    vmovdqa     m5, [pw_1023]
.body:
    vmovdqa     m6, [pd_64]
    vmovdqa     m7, [filteryq+ 0]
    vmovdqa     m8, [filteryq+32]
    vmovdqa     m9, [filteryq+64]
    vmovdqa    m10, [filteryq+96]
    vmovdqa    m11, [pb_h4_01]
    vmovdqa    m12, [pb_h4_23]
    vmovdqa    m13, [pb_h4_45]
    vmovdqa    m14, [pb_h4_67]
    cmp         hd, 2
    jl .tail
align 16
.loop2:
    vmovdqu    xm0, [srcq-6]
    vinserti128 m0, m0, [srcq+sstrideq-6], 1
    vmovdqu    xm1, [srcq]
    vinserti128 m1, m1, [srcq+sstrideq], 1
    lea       srcq, [srcq+sstrideq*2]
    vpshufb     m2, m0, m11
    vpshufb     m3, m0, m12
    vpmaddwd    m2, m2, m7
    vpmaddwd    m3, m3, m8
    vpaddd      m0, m2, m3
    vpshufb     m2, m1, m13
    vpshufb     m3, m1, m14
    vpmaddwd    m2, m2, m9
    vpmaddwd    m3, m3, m10
    vpaddd      m2, m2, m3
    vpaddd      m0, m0, m2
    vpaddd      m0, m0, m6
    vpsrad      m0, m0, 7
    vpackusdw   m0, m0, m0
    vpminsw     m0, m0, m5
%ifidn %1, avg
    vmovq      xm1, [dstq]
    vmovq      xm2, [dstq+dstrideq]
    vinserti128 m1, m1, xm2, 1
    vpavgw      m0, m0, m1
%endif
    vmovq   [dstq], xm0
    vextracti128 xm1, m0, 1
    vmovq [dstq+dstrideq], xm1
    lea       dstq, [dstq+dstrideq*2]
    sub         hd, 2
    cmp         hd, 2
    jge .loop2
.tail:
    test        hd, hd
    jz .done
    vmovdqu    xm0, [srcq-6]
    vmovdqu    xm1, [srcq]
    vpshufb    xm2, xm0, xm11
    vpshufb    xm3, xm0, xm12
    vpmaddwd   xm2, xm2, xm7
    vpmaddwd   xm3, xm3, xm8
    vpaddd     xm0, xm2, xm3
    vpshufb    xm2, xm1, xm13
    vpshufb    xm3, xm1, xm14
    vpmaddwd   xm2, xm2, xm9
    vpmaddwd   xm3, xm3, xm10
    vpaddd     xm2, xm2, xm3
    vpaddd     xm0, xm0, xm2
    vpaddd     xm0, xm0, xm6
    vpsrad     xm0, xm0, 7
    vpackusdw  xm0, xm0, xm0
    vpminsw    xm0, xm0, xm5
%ifidn %1, avg
    vmovq      xm1, [dstq]
    vpavgw     xm0, xm0, xm1
%endif
    vmovq   [dstq], xm0
.done:
    RET

cglobal vp9_%1_8tap_1d_h_4_12, 6, 6, 15, dst, dstride, src, sstride, h, filtery
    vmovdqa     m5, [pw_4095]
    jmp mangle(private_prefix %+ _ %+ vp9_%1_8tap_1d_h_4_10 %+ SUFFIX).body
%endmacro

filter_h4_avx2_fn put
filter_h4_avx2_fn avg

%macro filter_v4_avx2_fn 1
cglobal vp9_%1_8tap_1d_v_4_10, 6, 7, 16, dst, dstride, src, sstride, h, filtery, sstride3
    vmovdqa     m5, [pw_1023]
.body:
    vmovdqa     m6, [pd_64]
    vmovdqa     m8, [filteryq+  0]
    vmovdqa     m9, [filteryq+ 32]
    vmovdqa    m10, [filteryq+ 64]
    vmovdqa    m11, [filteryq+ 96]
    lea  sstride3q, [sstrideq*3]
    sub       srcq, sstride3q
    vmovq      xm0, [srcq]
    vmovq      xm1, [srcq+sstrideq]
    vmovq      xm2, [srcq+sstrideq*2]
    vmovq      xm3, [srcq+sstride3q]
    lea       srcq, [srcq+sstrideq*4]
    vmovq      xm4, [srcq]
    vmovq      xm7, [srcq+sstrideq]
    vmovq     xm12, [srcq+sstrideq*2]
    add       srcq, sstride3q
    vinserti128 m13, m0, xm1, 1
    vinserti128 m14, m1, xm2, 1
    vpunpcklwd  m0, m13, m14
    vinserti128 m13, m2, xm3, 1
    vinserti128 m14, m3, xm4, 1
    vpunpcklwd  m1, m13, m14
    vinserti128 m13, m4, xm7, 1
    vinserti128 m14, m7, xm12, 1
    vpunpcklwd  m2, m13, m14
    vmovdqa    xm4, xm12
align 16
.loop:
    vmovq      xm3, [srcq]
    vmovq      xm7, [srcq+sstrideq]
    lea       srcq, [srcq+sstrideq*2]
    vinserti128 m12, m4, xm3, 1
    vmovdqa    xm4, xm7
    vinserti128 m13, m3, xm7, 1
    vpunpcklwd  m3, m12, m13
    vpmaddwd   m12, m0, m8
    vpmaddwd   m13, m1, m9
    vpmaddwd   m14, m2, m10
    vpmaddwd   m15, m3, m11
    vpaddd     m12, m12, m13
    vpaddd     m14, m14, m15
    vpaddd     m12, m12, m14
    vpaddd     m12, m12, m6
    vpsrad     m12, m12, 7
    vpackusdw  m12, m12, m12
    vpminsw    m12, m12, m5
%ifidn %1, avg
    vmovq     xm13, [dstq]
    vmovq     xm14, [dstq+dstrideq]
    vinserti128 m13, m13, xm14, 1
    vpavgw     m12, m12, m13
%endif
    vmovq   [dstq], xm12
    vextracti128 xm13, m12, 1
    vmovq [dstq+dstrideq], xm13
    vmovdqa     m0, m1
    vmovdqa     m1, m2
    vmovdqa     m2, m3
    lea       dstq, [dstq+dstrideq*2]
    sub         hd, 2
    jg .loop
    RET

cglobal vp9_%1_8tap_1d_v_4_12, 6, 7, 16, dst, dstride, src, sstride, h, filtery, sstride3
    vmovdqa     m5, [pw_4095]
    jmp mangle(private_prefix %+ _ %+ vp9_%1_8tap_1d_v_4_10 %+ SUFFIX).body
%endmacro

filter_v4_avx2_fn put
filter_v4_avx2_fn avg

; Helper macro: H-filter 2 rows of 4x16-bit pixels into dst_ym (low/high 64 bits).
; Uses m4=pmax, m5=pd_64, filterxq; clobbers m12..m15; advances srcq += 2*sstrideq.
%macro H4_2ROWS_AVX2 1
    vmovdqu   xm12, [srcq-6]
    vinserti128 m12, m12, [srcq+sstrideq-6], 1
    vmovdqu   xm13, [srcq]
    vinserti128 m13, m13, [srcq+sstrideq], 1
    lea       srcq, [srcq+sstrideq*2]
    vpshufb    m14, m12, [pb_h4_01]
    vpshufb    m15, m12, [pb_h4_23]
    vpmaddwd   m14, m14, [filterxq+ 0]
    vpmaddwd   m15, m15, [filterxq+32]
    vpaddd     m14, m14, m15
    vpshufb    m12, m13, [pb_h4_45]
    vpshufb    m13, m13, [pb_h4_67]
    vpmaddwd   m12, m12, [filterxq+64]
    vpmaddwd   m13, m13, [filterxq+96]
    vpaddd     m12, m12, m13
    vpaddd     m14, m14, m12
    vpaddd     m14, m14, m5
    vpsrad     m14, m14, 7
    vpackusdw  m14, m14, m14
    vpminsw     %1, m14, m4
%endmacro

%macro filter_hv4_avx2_fn 1
cglobal vp9_%1_8tap_2d_hv_4_10, 7, 8, 16, dst, dstride, src, sstride, h, filterx, filtery, sstride3
    vmovdqa     m4, [pw_1023]
.body:
    vmovdqa     m5, [pd_64]
    vmovdqa     m8, [filteryq+  0]
    vmovdqa     m9, [filteryq+ 32]
    vmovdqa    m10, [filteryq+ 64]
    vmovdqa    m11, [filteryq+ 96]
    lea  sstride3q, [sstrideq*3]
    sub       srcq, sstride3q
    ; Prologue: H-filter 7 rows (r0..r6) in registers
    H4_2ROWS_AVX2 m6                    ; m6 = {r0, r1}
    vextracti128 xm7, m6, 1             ; xm7 = r1
    H4_2ROWS_AVX2 m1                    ; m1 = {r2, r3}
    vextracti128 xm2, m1, 1             ; xm2 = r3
    vinserti128 m12, m7, xm1, 1         ; {r1, r2}
    vpunpcklwd  m0, m6, m12             ; {r0:r1, r1:r2}
    H4_2ROWS_AVX2 m6                    ; m6 = {r4, r5}
    vextracti128 xm7, m6, 1             ; xm7 = r5
    vinserti128 m12, m2, xm6, 1         ; {r3, r4}
    vpunpcklwd  m1, m1, m12             ; {r2:r3, r3:r4}
    ; Single row r6 -> xm3
    vmovdqu   xm12, [srcq-6]
    vmovdqu   xm13, [srcq]
    add       srcq, sstrideq
    vpshufb   xm14, xm12, [pb_h4_01]
    vpshufb   xm15, xm12, [pb_h4_23]
    vpmaddwd  xm14, xm14, [filterxq+ 0]
    vpmaddwd  xm15, xm15, [filterxq+32]
    vpaddd    xm14, xm14, xm15
    vpshufb   xm12, xm13, [pb_h4_45]
    vpshufb   xm13, xm13, [pb_h4_67]
    vpmaddwd  xm12, xm12, [filterxq+64]
    vpmaddwd  xm13, xm13, [filterxq+96]
    vpaddd    xm12, xm12, xm13
    vpaddd    xm14, xm14, xm12
    vpaddd    xm14, xm14, xm5
    vpsrad    xm14, xm14, 7
    vpackusdw xm14, xm14, xm14
    vpminsw    xm3, xm14, xm4           ; xm3 = r6
    vinserti128 m12, m7, xm3, 1         ; {r5, r6}
    vpunpcklwd  m2, m6, m12             ; {r4:r5, r5:r6}
align 16
.loop:
    H4_2ROWS_AVX2 m6                    ; m6 = {r7, r8}
    vinserti128 m12, m3, xm6, 1         ; {r6, r7}
    vextracti128 xm3, m6, 1             ; xm3 = r8
    vpunpcklwd  m7, m12, m6             ; {r6:r7, r7:r8}
    vpmaddwd   m12, m0, m8
    vpmaddwd   m13, m1, m9
    vpmaddwd   m14, m2, m10
    vpmaddwd   m15, m7, m11
    vpaddd     m12, m12, m13
    vpaddd     m14, m14, m15
    vpaddd     m12, m12, m14
    vpaddd     m12, m12, m5
    vpsrad     m12, m12, 7
    vpackusdw  m12, m12, m12
    vpminsw    m12, m12, m4
%ifidn %1, avg
    vmovq     xm13, [dstq]
    vmovq     xm14, [dstq+dstrideq]
    vinserti128 m13, m13, xm14, 1
    vpavgw     m12, m12, m13
%endif
    vmovq   [dstq], xm12
    vextracti128 xm13, m12, 1
    vmovq [dstq+dstrideq], xm13
    vmovdqa     m0, m1
    vmovdqa     m1, m2
    vmovdqa     m2, m7
    lea       dstq, [dstq+dstrideq*2]
    sub         hd, 2
    jg .loop
    RET

cglobal vp9_%1_8tap_2d_hv_4_12, 7, 8, 16, dst, dstride, src, sstride, h, filterx, filtery, sstride3
    vmovdqa     m4, [pw_4095]
    jmp mangle(private_prefix %+ _ %+ vp9_%1_8tap_2d_hv_4_10 %+ SUFFIX).body
%endmacro

filter_hv4_avx2_fn put
filter_hv4_avx2_fn avg

%endif ; ARCH_X86_64
%endif ; HAVE_AVX2_EXTERNAL
