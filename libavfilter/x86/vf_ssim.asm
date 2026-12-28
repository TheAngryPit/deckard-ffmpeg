;*****************************************************************************
;* x86-optimized functions for ssim filter
;*
;* Copyright (C) 2015 Ronald S. Bultje <rsbultje@gmail.com>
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

SECTION_RODATA

pw_1: times 8 dw 1
ssim_c1: times 4 dd 416 ;(.01*.01*255*255*64 + .5)
ssim_c2: times 4 dd 235963 ;(.03*.03*255*255*64*63 + .5)

SECTION .text

%macro SSIM_4X4_LINE 1
%if ARCH_X86_64
cglobal ssim_4x4_line, 6, 8, %1, buf, buf_stride, ref, ref_stride, sums, w, buf_stride3, ref_stride3
    test              wd, wd
    jle .end
%else
cglobal ssim_4x4_line, 5, 7, %1, buf, buf_stride, ref, ref_stride, sums, buf_stride3, ref_stride3
%define wd r5mp
    cmp       dword r5m, 0
    jle .end
%endif
    lea     ref_stride3q, [ref_strideq*3]
    lea     buf_stride3q, [buf_strideq*3]
%if notcpuflag(xop)
    pxor              m7, m7
    mova             m15, [pw_1]
%endif

.loop:
%if cpuflag(xop)
    pmovzxbw          m0, [bufq+buf_strideq*0]
    pmovzxbw          m1, [refq+ref_strideq*0]
    pmaddwd           m4, m0, m0
    pmaddwd           m6, m0, m1
    pmovzxbw          m2, [bufq+buf_strideq*1]
    vpmadcswd         m4, m1, m1, m4
    pmovzxbw          m3, [refq+ref_strideq*1]
    paddw             m0, m2
    vpmadcswd         m4, m2, m2, m4
    vpmadcswd         m6, m2, m3, m6
    paddw             m1, m3
    vpmadcswd         m4, m3, m3, m4

    pmovzxbw          m2, [bufq+buf_strideq*2]
    pmovzxbw          m3, [refq+ref_strideq*2]
    vpmadcswd         m4, m2, m2, m4
    vpmadcswd         m6, m2, m3, m6
    pmovzxbw          m5, [bufq+buf_stride3q]
    pmovzxbw          m7, [refq+ref_stride3q]
    vpmadcswd         m4, m3, m3, m4
    vpmadcswd         m6, m5, m7, m6
    paddw             m0, m2
    paddw             m1, m3
    vpmadcswd         m4, m5, m5, m4
    paddw             m0, m5
    paddw             m1, m7
    vpmadcswd         m4, m7, m7, m4
%else
    movh              m0, [bufq+buf_strideq*0]  ; a1
    movh              m1, [refq+ref_strideq*0]  ; b1
    movh              m2, [bufq+buf_strideq*1]  ; a2
    movh              m3, [refq+ref_strideq*1]  ; b2
    punpcklbw         m0, m7                    ; s1 [word]
    punpcklbw         m1, m7                    ; s2 [word]
    punpcklbw         m2, m7                    ; s1 [word]
    punpcklbw         m3, m7                    ; s2 [word]
    pmaddwd           m4, m0, m0                ; a1 * a1
    pmaddwd           m5, m1, m1                ; b1 * b1
    pmaddwd           m8, m2, m2                ; a2 * a2
    pmaddwd           m9, m3, m3                ; b2 * b2
    paddd             m4, m5                    ; ss
    paddd             m8, m9                    ; ss
    pmaddwd           m6, m0, m1                ; a1 * b1 = ss12
    pmaddwd           m5, m2, m3                ; a2 * b2 = ss12
    paddw             m0, m2
    paddw             m1, m3
    paddd             m6, m5                    ; s12
    paddd             m4, m8                    ; ss

    movh              m2, [bufq+buf_strideq*2]  ; a3
    movh              m3, [refq+ref_strideq*2]  ; b3
    movh              m5, [bufq+buf_stride3q]   ; a4
    movh              m8, [refq+ref_stride3q]   ; b4
    punpcklbw         m2, m7                    ; s1 [word]
    punpcklbw         m3, m7                    ; s2 [word]
    punpcklbw         m5, m7                    ; s1 [word]
    punpcklbw         m8, m7                    ; s2 [word]
    pmaddwd           m9, m2, m2                ; a3 * a3
    pmaddwd          m10, m3, m3                ; b3 * b3
    pmaddwd          m12, m5, m5                ; a4 * a4
    pmaddwd          m13, m8, m8                ; b4 * b4
    pmaddwd          m11, m2, m3                ; a3 * b3 = ss12
    pmaddwd          m14, m5, m8                ; a4 * b4 = ss12
    paddd             m9, m10
    paddd            m12, m13
    paddw             m0, m2
    paddw             m1, m3
    paddw             m0, m5
    paddw             m1, m8
    paddd             m6, m11
    paddd             m4, m9
    paddd             m6, m14
    paddd             m4, m12
%endif

    ; m0 = [word] s1 a,a,a,a,b,b,b,b
    ; m1 = [word] s2 a,a,a,a,b,b,b,b
    ; m4 = [dword] ss a,a,b,b
    ; m6 = [dword] s12 a,a,b,b

%if cpuflag(xop)
    vphaddwq          m0, m0                    ; [dword] s1  a, 0, b, 0
    vphaddwq          m1, m1                    ; [dword] s2  a, 0, b, 0
    vphadddq          m4, m4                    ; [dword] ss  a, 0, b, 0
    vphadddq          m6, m6                    ; [dword] s12 a, 0, b, 0
    punpckhdq     m2, m0, m1                    ; [dword] s1  b, s2 b, 0, 0
    punpckldq         m0, m1                    ; [dword] s1  a, s2 a, 0, 0
    punpckhdq     m3, m4, m6                    ; [dword] ss  b, s12 b, 0, 0
    punpckldq         m4, m6                    ; [dword] ss  a, s12 a, 0, 0
    punpcklqdq    m1, m2, m3                    ; [dword] b s1, s2, ss, s12
    punpcklqdq        m0, m4                    ; [dword] a s1, s2, ss, s12
%else
    pmaddwd           m0, m15                   ; [dword] s1 a,a,b,b
    pmaddwd           m1, m15                   ; [dword] s2 a,a,b,b
    phaddd            m0, m4                    ; [dword] s1 a, b, ss a, b
    phaddd            m1, m6                    ; [dword] s2 a, b, s12 a, b
    punpckhdq     m2, m0, m1                    ; [dword] ss a, s12 a, ss b, s12 b
    punpckldq         m0, m1                    ; [dword] s1 a, s2 a, s1 b, s2 b
    punpckhqdq    m1, m0, m2                    ; [dword] b s1, s2, ss, s12
    punpcklqdq        m0, m2                    ; [dword] a s1, s2, ss, s12
%endif

    mova  [sumsq+     0], m0
    mova  [sumsq+mmsize], m1

    add             bufq, mmsize/2
    add             refq, mmsize/2
    add            sumsq, mmsize*2
    sub               wd, mmsize/8
    jg .loop
.end:
    RET
%endmacro

%if ARCH_X86_64
INIT_XMM ssse3
SSIM_4X4_LINE 16
%endif
%if HAVE_XOP_EXTERNAL
INIT_XMM xop
SSIM_4X4_LINE 8
%endif

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
INIT_YMM avx2
cglobal ssim_4x4_line, 6, 8, 11, buf, buf_stride, ref, ref_stride, sums, w, buf_stride3, ref_stride3
    test              wd, wd
    jle .end
    lea     ref_stride3q, [ref_strideq*3]
    lea     buf_stride3q, [buf_strideq*3]
    vbroadcasti128   m10, [pw_1]

    sub               wd, 4
    jl .tail2
.loop4:
    vpmovzxbw         m0, [bufq+buf_strideq*0]
    vpmovzxbw         m1, [refq+ref_strideq*0]
    vpmovzxbw         m2, [bufq+buf_strideq*1]
    vpmovzxbw         m3, [refq+ref_strideq*1]
    vpmaddwd          m4, m0, m0
    vpmaddwd          m5, m1, m1
    vpmaddwd          m8, m2, m2
    vpmaddwd          m9, m3, m3
    vpaddd            m4, m4, m5
    vpaddd            m8, m8, m9
    vpmaddwd          m6, m0, m1
    vpmaddwd          m5, m2, m3
    vpaddw            m0, m0, m2
    vpaddw            m1, m1, m3
    vpaddd            m4, m4, m8
    vpaddd            m6, m6, m5

    vpmovzxbw         m2, [bufq+buf_strideq*2]
    vpmovzxbw         m3, [refq+ref_strideq*2]
    vpmaddwd          m8, m2, m2
    vpmaddwd          m9, m3, m3
    vpmaddwd          m5, m2, m3
    vpaddw            m0, m0, m2
    vpaddw            m1, m1, m3
    vpaddd            m8, m8, m9
    vpaddd            m6, m6, m5
    vpaddd            m4, m4, m8

    vpmovzxbw         m2, [bufq+buf_stride3q]
    vpmovzxbw         m3, [refq+ref_stride3q]
    vpmaddwd          m8, m2, m2
    vpmaddwd          m9, m3, m3
    vpmaddwd          m5, m2, m3
    vpaddw            m0, m0, m2
    vpaddw            m1, m1, m3
    vpaddd            m8, m8, m9
    vpaddd            m6, m6, m5
    vpaddd            m4, m4, m8

    vpmaddwd          m0, m0, m10
    vpmaddwd          m1, m1, m10
    vphaddd           m0, m0, m4
    vphaddd           m1, m1, m6
    vpunpckhdq        m2, m0, m1
    vpunpckldq        m0, m0, m1
    vpunpckhqdq       m1, m0, m2
    vpunpcklqdq       m0, m0, m2

    movu      [sumsq+ 0], xm0
    movu      [sumsq+16], xm1
    vextracti128 [sumsq+32], m0, 1
    vextracti128 [sumsq+48], m1, 1

    add             bufq, 16
    add             refq, 16
    add            sumsq, 64
    sub               wd, 4
    jge .loop4

.tail2:
    add               wd, 4
    cmp               wd, 2
    jl .tail1

    vpmovzxbw        xm0, [bufq+buf_strideq*0]
    vpmovzxbw        xm1, [refq+ref_strideq*0]
    vpmovzxbw        xm2, [bufq+buf_strideq*1]
    vpmovzxbw        xm3, [refq+ref_strideq*1]
    vpmaddwd         xm4, xm0, xm0
    vpmaddwd         xm5, xm1, xm1
    vpmaddwd         xm8, xm2, xm2
    vpmaddwd         xm9, xm3, xm3
    vpaddd           xm4, xm4, xm5
    vpaddd           xm8, xm8, xm9
    vpmaddwd         xm6, xm0, xm1
    vpmaddwd         xm5, xm2, xm3
    vpaddw           xm0, xm0, xm2
    vpaddw           xm1, xm1, xm3
    vpaddd           xm4, xm4, xm8
    vpaddd           xm6, xm6, xm5

    vpmovzxbw        xm2, [bufq+buf_strideq*2]
    vpmovzxbw        xm3, [refq+ref_strideq*2]
    vpmaddwd         xm8, xm2, xm2
    vpmaddwd         xm9, xm3, xm3
    vpmaddwd         xm5, xm2, xm3
    vpaddw           xm0, xm0, xm2
    vpaddw           xm1, xm1, xm3
    vpaddd           xm8, xm8, xm9
    vpaddd           xm6, xm6, xm5
    vpaddd           xm4, xm4, xm8

    vpmovzxbw        xm2, [bufq+buf_stride3q]
    vpmovzxbw        xm3, [refq+ref_stride3q]
    vpmaddwd         xm8, xm2, xm2
    vpmaddwd         xm9, xm3, xm3
    vpmaddwd         xm5, xm2, xm3
    vpaddw           xm0, xm0, xm2
    vpaddw           xm1, xm1, xm3
    vpaddd           xm8, xm8, xm9
    vpaddd           xm6, xm6, xm5
    vpaddd           xm4, xm4, xm8

    vpmaddwd         xm0, xm0, xm10
    vpmaddwd         xm1, xm1, xm10
    vphaddd          xm0, xm0, xm4
    vphaddd          xm1, xm1, xm6
    vpunpckhdq       xm2, xm0, xm1
    vpunpckldq       xm0, xm0, xm1
    vpunpckhqdq      xm1, xm0, xm2
    vpunpcklqdq      xm0, xm0, xm2

    movu      [sumsq+ 0], xm0
    movu      [sumsq+16], xm1
    add             bufq, 8
    add             refq, 8
    add            sumsq, 32
    sub               wd, 2

.tail1:
    test              wd, wd
    jle .end

    vmovd            xm0, [bufq+buf_strideq*0]
    vmovd            xm1, [refq+ref_strideq*0]
    vpmovzxbw        xm0, xm0
    vpmovzxbw        xm1, xm1
    vmovd            xm2, [bufq+buf_strideq*1]
    vmovd            xm3, [refq+ref_strideq*1]
    vpmovzxbw        xm2, xm2
    vpmovzxbw        xm3, xm3
    vpmaddwd         xm4, xm0, xm0
    vpmaddwd         xm5, xm1, xm1
    vpmaddwd         xm8, xm2, xm2
    vpmaddwd         xm9, xm3, xm3
    vpaddd           xm4, xm4, xm5
    vpaddd           xm8, xm8, xm9
    vpmaddwd         xm6, xm0, xm1
    vpmaddwd         xm5, xm2, xm3
    vpaddw           xm0, xm0, xm2
    vpaddw           xm1, xm1, xm3
    vpaddd           xm4, xm4, xm8
    vpaddd           xm6, xm6, xm5

    vmovd            xm2, [bufq+buf_strideq*2]
    vmovd            xm3, [refq+ref_strideq*2]
    vpmovzxbw        xm2, xm2
    vpmovzxbw        xm3, xm3
    vpmaddwd         xm8, xm2, xm2
    vpmaddwd         xm9, xm3, xm3
    vpmaddwd         xm5, xm2, xm3
    vpaddw           xm0, xm0, xm2
    vpaddw           xm1, xm1, xm3
    vpaddd           xm8, xm8, xm9
    vpaddd           xm6, xm6, xm5
    vpaddd           xm4, xm4, xm8

    vmovd            xm2, [bufq+buf_stride3q]
    vmovd            xm3, [refq+ref_stride3q]
    vpmovzxbw        xm2, xm2
    vpmovzxbw        xm3, xm3
    vpmaddwd         xm8, xm2, xm2
    vpmaddwd         xm9, xm3, xm3
    vpmaddwd         xm5, xm2, xm3
    vpaddw           xm0, xm0, xm2
    vpaddw           xm1, xm1, xm3
    vpaddd           xm8, xm8, xm9
    vpaddd           xm6, xm6, xm5
    vpaddd           xm4, xm4, xm8

    vpmaddwd         xm0, xm0, xm10
    vpmaddwd         xm1, xm1, xm10
    vphaddd          xm0, xm0, xm4
    vphaddd          xm1, xm1, xm6
    vpunpckhdq       xm2, xm0, xm1
    vpunpckldq       xm0, xm0, xm1
    vpunpcklqdq      xm0, xm0, xm2

    movu         [sumsq], xm0
.end:
    RET
%endif

INIT_XMM sse4
cglobal ssim_end_line, 3, 3, 7, sum0, sum1, w
    pxor              m0, m0
    pxor              m6, m6
    test              wd, wd
    jle              .end
.loop:
    mova              m1, [sum0q+mmsize*0]
    mova              m2, [sum0q+mmsize*1]
    mova              m3, [sum0q+mmsize*2]
    mova              m4, [sum0q+mmsize*3]
    paddd             m1, [sum1q+mmsize*0]
    paddd             m2, [sum1q+mmsize*1]
    paddd             m3, [sum1q+mmsize*2]
    paddd             m4, [sum1q+mmsize*3]
    paddd             m1, m2
    paddd             m2, m3
    paddd             m3, m4
    paddd             m4, [sum0q+mmsize*4]
    paddd             m4, [sum1q+mmsize*4]
    TRANSPOSE4x4D      1, 2, 3, 4, 5

    ; m1 = fs1, m2 = fs2, m3 = fss, m4 = fs12
    pslld             m3, 6
    pslld             m4, 6
    pmulld            m5, m1, m2                ; fs1 * fs2
    pmulld            m1, m1                    ; fs1 * fs1
    pmulld            m2, m2                    ; fs2 * fs2
    psubd             m3, m1
    psubd             m4, m5                    ; covariance
    psubd             m3, m2                    ; variance

    ; m1 = fs1 * fs1, m2 = fs2 * fs2, m3 = variance, m4 = covariance, m5 = fs1 * fs2
    paddd             m4, m4                    ; 2 * covariance
    paddd             m5, m5                    ; 2 * fs1 * fs2
    paddd             m1, m2                    ; fs1 * fs1 + fs2 * fs2
    paddd             m3, [ssim_c2]             ; variance + ssim_c2
    paddd             m4, [ssim_c2]             ; 2 * covariance + ssim_c2
    paddd             m5, [ssim_c1]             ; 2 * fs1 * fs2 + ssim_c1
    paddd             m1, [ssim_c1]             ; fs1 * fs1 + fs2 * fs2 + ssim_c1

    ; convert to float
    cvtdq2ps          m3, m3
    cvtdq2ps          m4, m4
    cvtdq2ps          m5, m5
    cvtdq2ps          m1, m1
    mulps             m4, m5
    mulps             m3, m1
    divps             m4, m3                    ; ssim_endl
    mova              m5, m4
    cvtps2pd          m3, m5
    movhlps           m5, m5
    cvtps2pd          m5, m5
    addpd             m0, m3                    ; ssim
    addpd             m6, m5                    ; ssim
    add            sum0q, mmsize*4
    add            sum1q, mmsize*4
    sub               wd, 4
    jg .loop

    ; subpd the ones we added too much
    test              wd, wd
    jz               .end
    add               wd, 4
    cmp               wd, 1
    jz               .skip3
    cmp               wd, 2
    jz               .skip2
.skip1:               ; 3 valid => skip 1 invalid
    psrldq            m5, 8
    subpd             m6, m5
    jmp              .end
.skip2:               ; 2 valid => skip 2 invalid
    subpd             m6, m5
    jmp              .end
.skip3:               ; 1 valid => skip 3 invalid
    psrldq            m3, 8
    subpd             m0, m3
    subpd             m6, m5

.end:
    addpd             m0, m6
    movhlps           m4, m0
    addpd             m0, m4
%if ARCH_X86_32
    movsd            r0m, m0
    fld        qword r0m
%endif
    RET

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
INIT_YMM avx2
cglobal ssim_end_line, 3, 3, 10, sum0, sum1, w
    vxorpd            m0, m0, m0
    test              wd, wd
    jle .ret
    vxorpd            m6, m6, m6
    vpbroadcastd      m8, [ssim_c2]
    vpbroadcastd      m9, [ssim_c1]

    sub               wd, 8
    jl .tail_setup
.loop:
    movu              m1, [sum0q+ 0]
    movu              m2, [sum0q+32]
    movu              m3, [sum0q+64]
    movu              m4, [sum0q+96]
    movu             xm5, [sum0q+128]
    vpaddd            m1, m1, [sum1q+ 0]
    vpaddd            m2, m2, [sum1q+32]
    vpaddd            m3, m3, [sum1q+64]
    vpaddd            m4, m4, [sum1q+96]
    vpaddd           xm5, xm5, [sum1q+128]

    vperm2i128        m7, m1, m2, 0x21
    vpaddd            m1, m1, m7
    vperm2i128        m7, m2, m3, 0x21
    vpaddd            m2, m2, m7
    vperm2i128        m7, m3, m4, 0x21
    vpaddd            m3, m3, m7
    vperm2i128        m7, m4, m5, 0x21
    vpaddd            m4, m4, m7

    TRANSPOSE4x4D      1, 2, 3, 4, 5

    vpslld            m3, m3, 6
    vpslld            m4, m4, 6
    vpmulld           m5, m1, m2
    vpmulld           m1, m1, m1
    vpmulld           m2, m2, m2
    vpsubd            m3, m3, m1
    vpsubd            m4, m4, m5
    vpsubd            m3, m3, m2

    vpaddd            m4, m4, m4
    vpaddd            m5, m5, m5
    vpaddd            m1, m1, m2
    vpaddd            m3, m3, m8
    vpaddd            m4, m4, m8
    vpaddd            m5, m5, m9
    vpaddd            m1, m1, m9

    vcvtdq2ps         m3, m3
    vcvtdq2ps         m4, m4
    vcvtdq2ps         m5, m5
    vcvtdq2ps         m1, m1
    vmulps            m4, m4, m5
    vmulps            m3, m3, m1
    vdivps            m4, m4, m3

    vcvtps2pd         m3, xm4
    vextractf128     xm4, m4, 1
    vcvtps2pd         m4, xm4
    vaddpd            m0, m0, m3
    vaddpd            m6, m6, m4

    add            sum0q, 128
    add            sum1q, 128
    sub               wd, 8
    jge .loop

.tail_setup:
    vaddpd            m0, m0, m6
    vextractf128     xm1, m0, 1
    vaddpd           xm0, xm0, xm1
    vunpckhpd        xm1, xm0, xm0
    vaddsd           xm0, xm0, xm1

    add               wd, 8
    jz .ret

.tail:
    movu             xm1, [sum0q+ 0]
    vpaddd           xm1, xm1, [sum1q+ 0]
    vpaddd           xm1, xm1, [sum0q+16]
    vpaddd           xm1, xm1, [sum1q+16]
    vpshufd          xm2, xm1, 0x55
    vpshufd          xm3, xm1, 0xAA
    vpshufd          xm4, xm1, 0xFF

    vpslld           xm3, xm3, 6
    vpslld           xm4, xm4, 6
    vpmulld          xm5, xm1, xm2
    vpmulld          xm1, xm1, xm1
    vpmulld          xm2, xm2, xm2
    vpsubd           xm3, xm3, xm1
    vpsubd           xm4, xm4, xm5
    vpsubd           xm3, xm3, xm2

    vpaddd           xm4, xm4, xm4
    vpaddd           xm5, xm5, xm5
    vpaddd           xm1, xm1, xm2
    vpaddd           xm3, xm3, xm8
    vpaddd           xm4, xm4, xm8
    vpaddd           xm5, xm5, xm9
    vpaddd           xm1, xm1, xm9

    vcvtdq2ps        xm3, xm3
    vcvtdq2ps        xm4, xm4
    vcvtdq2ps        xm5, xm5
    vcvtdq2ps        xm1, xm1
    vmulss           xm4, xm4, xm5
    vmulss           xm3, xm3, xm1
    vdivss           xm4, xm4, xm3
    vcvtss2sd        xm4, xm4, xm4
    vaddsd           xm0, xm0, xm4

    add            sum0q, 16
    add            sum1q, 16
    dec               wd
    jg .tail
.ret:
    RET
%endif
