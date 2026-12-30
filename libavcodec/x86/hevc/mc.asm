; /*
; * Provide SSE luma and chroma mc functions for HEVC decoding
; * Copyright (c) 2013 Pierre-Edouard LEPERE
; *
; * This file is part of FFmpeg.
; *
; * FFmpeg is free software; you can redistribute it and/or
; * modify it under the terms of the GNU Lesser General Public
; * License as published by the Free Software Foundation; either
; * version 2.1 of the License, or (at your option) any later version.
; *
; * FFmpeg is distributed in the hope that it will be useful,
; * but WITHOUT ANY WARRANTY; without even the implied warranty of
; * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
; * Lesser General Public License for more details.
; *
; * You should have received a copy of the GNU Lesser General Public
; * License along with FFmpeg; if not, write to the Free Software
; * Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA
; */
%include "libavutil/x86/x86util.asm"

SECTION_RODATA 32
cextern pw_255
cextern pw_512
cextern pw_2048
cextern pw_8192
cextern pw_1023
cextern pw_1024
cextern pw_4096
%define pw_8 pw_512
%define pw_10 pw_2048
%define pw_12 pw_8192
%define pw_bi_10 pw_1024
%define pw_bi_12 pw_4096
%define max_pixels_8 pw_255
%define max_pixels_10 pw_1023
pw_bi_8:                times 16 dw  (1 <<  8)
max_pixels_12:          times 16 dw ((1 << 12)-1)
pb_interleave_eo16:     times 2 db 0, 1, 8, 9, 2, 3, 10, 11, 4, 5, 12, 13, 6, 7, 14, 15
cextern pd_1
cextern pb_0

%macro EPEL_TABLE 4
hevc_epel_filters_%4_%1 times %2 d%3 -2, 58
                        times %2 d%3 10, -2
                        times %2 d%3 -4, 54
                        times %2 d%3 16, -2
                        times %2 d%3 -6, 46
                        times %2 d%3 28, -4
                        times %2 d%3 -4, 36
                        times %2 d%3 36, -4
                        times %2 d%3 -4, 28
                        times %2 d%3 46, -6
                        times %2 d%3 -2, 16
                        times %2 d%3 54, -4
                        times %2 d%3 -2, 10
                        times %2 d%3 58, -2
%endmacro


EPEL_TABLE  8,16, b, avx2
EPEL_TABLE 10, 8, w, avx2

EPEL_TABLE  8, 8, b, sse4
EPEL_TABLE 10, 4, w, sse4
EPEL_TABLE 12, 4, w, sse4

%macro QPEL_TABLE 4
hevc_qpel_filters_%4_%1 times %2 d%3  -1,  4
                        times %2 d%3 -10, 58
                        times %2 d%3  17, -5
                        times %2 d%3   1,  0
                        times %2 d%3  -1,  4
                        times %2 d%3 -11, 40
                        times %2 d%3  40,-11
                        times %2 d%3   4, -1
                        times %2 d%3   0,  1
                        times %2 d%3  -5, 17
                        times %2 d%3  58,-10
                        times %2 d%3   4, -1
%endmacro

QPEL_TABLE  8, 8, b, sse4
QPEL_TABLE 10, 4, w, sse4
QPEL_TABLE 12, 4, w, sse4

QPEL_TABLE  8,16, b, avx2
QPEL_TABLE 10, 8, w, avx2

QPEL_TABLE  4, 1, b, avx512icl_h
QPEL_TABLE  8, 1, b, avx512icl_h
QPEL_TABLE  8, 1, d, avx512icl_v
QPEL_TABLE 16, 1, b, avx512icl_h
QPEL_TABLE 32, 1, b, avx512icl_h
QPEL_TABLE 64, 1, b, avx512icl_h

pb_qpel_shuffle_index: db  0,  1,  2,  3
                       db  1,  2,  3,  4
                       db  2,  3,  4,  5
                       db  3,  4,  5,  6
                       db  4,  5,  6,  7
                       db  5,  6,  7,  8
                       db  6,  7,  8,  9
                       db  7,  8,  9, 10
                       db  8,  9, 10, 11
                       db  9, 10, 11, 12
                       db 10, 11, 12, 13
                       db 11, 12, 13, 14
                       db 12, 13, 14, 15
                       db 13, 14, 15, 16
                       db 14, 15, 16, 17
                       db 15, 16, 17, 18
                       db  4,  5,  6,  7
                       db  5,  6,  7,  8
                       db  6,  7,  8,  9
                       db  7,  8,  9, 10
                       db  8,  9, 10, 11
                       db  9, 10, 11, 12
                       db 10, 11, 12, 13
                       db 11, 12, 13, 14
                       db 12, 13, 14, 15
                       db 13, 14, 15, 16
                       db 14, 15, 16, 17
                       db 15, 16, 17, 18
                       db 16, 17, 18, 19
                       db 17, 18, 19, 20
                       db 18, 19, 20, 21
                       db 19, 20, 21, 22

SECTION .text

%define MAX_PB_SIZE  64

%define hevc_epel_filters_avx2_12 hevc_epel_filters_avx2_10
%define hevc_qpel_filters_avx2_12 hevc_qpel_filters_avx2_10
%define hevc_qpel_filters_sse4_14 hevc_qpel_filters_sse4_10

%define hevc_qpel_filters_avx2_14 hevc_qpel_filters_avx2_10

%if ARCH_X86_64

%macro SIMPLE_BILOAD 4   ;width, tab, r1, r2
%if %1 <= 4
    movq              %3, [%2]                                              ; load data from source2
%elif %1 <= 8
    movdqa            %3, [%2]                                              ; load data from source2
%elif %1 <= 12
%if cpuflag(avx2)
    mova              %3, [%2]
%else
    movdqa            %3, [%2]                                              ; load data from source2
    movq              %4, [%2+16]                                           ; load data from source2
%endif ;avx
%elif %1 <= 16
%if cpuflag(avx2)
    mova              %3, [%2]
%else
    movdqa            %3, [%2]                                              ; load data from source2
    movdqa            %4, [%2+16]                                           ; load data from source2
%endif ; avx
%else ; %1 = 32
    mova              %3, [%2]
    mova              %4, [%2+32]
%endif
%endmacro

%macro SIMPLE_LOAD 4    ;width, bitd, tab, r1
%if %1 == 2 || (%2 == 8 && %1 <= 4)
    movd              %4, [%3]                                               ; load data from source
%elif %1 == 4 || (%2 == 8 && %1 <= 8)
    movq              %4, [%3]                                               ; load data from source
%elif notcpuflag(avx)
    movu              %4, [%3]                                               ; load data from source
%elif %1 <= 8 || (%2 == 8 && %1 <= 16)
    movdqu           %4, [%3]
%else
    movu              %4, [%3]
%endif
%endmacro


%macro EPEL_FILTER 5 ; bit depth, filter index, xmma, xmmb, gprtmp
%if cpuflag(avx2)
%assign %%offset 32
%if PIC
    lea              %5q, [hevc_epel_filters_avx2_%1]
    %define FILTER %5q
%else
    %define FILTER hevc_epel_filters_avx2_%1
%endif
%else
%assign %%offset 16
%if PIC
    lea              %5q, [hevc_epel_filters_sse4_%1]
    %define FILTER %5q
%else
    %define FILTER hevc_epel_filters_sse4_%1
%endif
%endif ;cpuflag(avx2)
    sub              %2q, 1
%if cpuflag(avx2)
    shl              %2q, 6                      ; multiply by 64
  %else
    shl              %2q, 5                      ; multiply by 32
%endif
    mova           %3, [FILTER + %2q]        ; get 2 first values of filters
    mova           %4, [FILTER + %2q+%%offset]     ; get 2 last values of filters
%endmacro

%macro EPEL_HV_FILTER 1
%if cpuflag(avx2)
%assign %%offset 32
%assign %%shift  6
%define %%table  hevc_epel_filters_avx2_%1
%else
%assign %%offset 16
%assign %%shift  5
%define %%table  hevc_epel_filters_sse4_%1
%endif

%if PIC
    lea           r3srcq, [%%table]
    %define FILTER r3srcq
%else
    %define FILTER %%table
%endif
    sub              mxq, 1
    sub              myq, 1
    shl              mxq, %%shift                ; multiply by 32
    shl              myq, %%shift                ; multiply by 32
    mova             m14, [FILTER + mxq]        ; get 2 first values of filters
    mova             m15, [FILTER + mxq+%%offset]     ; get 2 last values of filters

%if cpuflag(avx2)
%define %%table  hevc_epel_filters_avx2_10
%else
%define %%table  hevc_epel_filters_sse4_10
%endif
%if PIC
    lea           r3srcq, [%%table]
    %define FILTER r3srcq
%else
    %define FILTER %%table
%endif
    mova             m12, [FILTER + myq]        ; get 2 first values of filters
    mova             m13, [FILTER + myq+%%offset]     ; get 2 last values of filters
    lea           r3srcq, [srcstrideq*3]
%endmacro

%macro QPEL_FILTER 2

%if cpuflag(avx2)
%assign %%offset 32
%assign %%shift  7
%define %%table  hevc_qpel_filters_avx2_%1
%else
%assign %%offset 16
%assign %%shift  6
%define %%table  hevc_qpel_filters_sse4_%1
%endif

%if PIC
    lea         rfilterq, [%%table]
%else
    %define rfilterq %%table
%endif
    sub              %2q, 1
    shl              %2q, %%shift                        ; multiply by 32
    mova             m12, [rfilterq + %2q]               ; get 4 first values of filters
    mova             m13, [rfilterq + %2q +   %%offset]  ; get 4 first values of filters
    mova             m14, [rfilterq + %2q + 2*%%offset]  ; get 4 first values of filters
    mova             m15, [rfilterq + %2q + 3*%%offset]  ; get 4 first values of filters
%endmacro

%macro EPEL_LOAD 4
%if (%1 == 8 && %4 <= 4)
%define %%load movd
%elif (%1 == 8 && %4 <= 8) || (%1 > 8 && %4 <= 4)
%define %%load movq
%else
%define %%load movdqu
%endif

    %%load            m0, [%2q ]
%ifnum %3
    %%load            m1, [%2q+  %3]
    %%load            m2, [%2q+2*%3]
    %%load            m3, [%2q+3*%3]
%else
    %%load            m1, [%2q+  %3q]
    %%load            m2, [%2q+2*%3q]
    %%load            m3, [%2q+r3srcq]
%endif
%if %1 == 8
%if %4 > 8
    SBUTTERFLY        bw, 0, 1, 7
    SBUTTERFLY        bw, 2, 3, 7
%else
    punpcklbw         m0, m1
    punpcklbw         m2, m3
%endif
%else
%if %4 > 4
    SBUTTERFLY        wd, 0, 1, 7
    SBUTTERFLY        wd, 2, 3, 7
%else
    punpcklwd         m0, m1
    punpcklwd         m2, m3
%endif
%endif
%endmacro


%macro QPEL_H_LOAD 4
%assign %%stride (%1+7)/8
%if %1 == 8
%if %3 <= 4
%define %%load movd
%elif %3 == 8
%define %%load movq
%else
%define %%load movu
%endif
%else
%if %3 == 2
%define %%load movd
%elif %3 == 4
%define %%load movq
%else
%define %%load movu
%endif
%endif
    %%load            m0, [%2-3*%%stride]        ;load data from source
    %%load            m1, [%2-2*%%stride]
    %%load            m2, [%2-%%stride  ]
    %%load            m3, [%2           ]
    %%load            m4, [%2+%%stride  ]
    %%load            m5, [%2+2*%%stride]
    %%load            m6, [%2+3*%%stride]
    %%load            m7, [%2+4*%%stride]

%if %1 == 8
%if %3 > 8
    SBUTTERFLY        wd, 0, 1, %4
    SBUTTERFLY        wd, 2, 3, %4
    SBUTTERFLY        wd, 4, 5, %4
    SBUTTERFLY        wd, 6, 7, %4
%else
    punpcklbw         m0, m1
    punpcklbw         m2, m3
    punpcklbw         m4, m5
    punpcklbw         m6, m7
%endif
%else
%if %3 > 4
    SBUTTERFLY        dq, 0, 1, %4
    SBUTTERFLY        dq, 2, 3, %4
    SBUTTERFLY        dq, 4, 5, %4
    SBUTTERFLY        dq, 6, 7, %4
%else
    punpcklwd         m0, m1
    punpcklwd         m2, m3
    punpcklwd         m4, m5
    punpcklwd         m6, m7
%endif
%endif
%endmacro

%macro QPEL_V_LOAD 5
    lea              %5q, [%2]
    sub              %5q, r3srcq
    movu              m0, [%5q            ]      ;load x- 3*srcstride
    movu              m1, [%5q+   %3q     ]      ;load x- 2*srcstride
    movu              m2, [%5q+ 2*%3q     ]      ;load x-srcstride
    movu              m3, [%2       ]      ;load x
    movu              m4, [%2+   %3q]      ;load x+stride
    movu              m5, [%2+ 2*%3q]      ;load x+2*stride
    movu              m6, [%2+r3srcq]      ;load x+3*stride
    movu              m7, [%2+ 4*%3q]      ;load x+4*stride
%if %1 == 8
%if %4 > 8
    SBUTTERFLY        bw, 0, 1, 8
    SBUTTERFLY        bw, 2, 3, 8
    SBUTTERFLY        bw, 4, 5, 8
    SBUTTERFLY        bw, 6, 7, 8
%else
    punpcklbw         m0, m1
    punpcklbw         m2, m3
    punpcklbw         m4, m5
    punpcklbw         m6, m7
%endif
%else
%if %4 > 4
    SBUTTERFLY        wd, 0, 1, 8
    SBUTTERFLY        wd, 2, 3, 8
    SBUTTERFLY        wd, 4, 5, 8
    SBUTTERFLY        wd, 6, 7, 8
%else
    punpcklwd         m0, m1
    punpcklwd         m2, m3
    punpcklwd         m4, m5
    punpcklwd         m6, m7
%endif
%endif
%endmacro

%macro PEL_12STORE2 3
    movd           [%1], %2
%endmacro
%macro PEL_12STORE4 3
    movq           [%1], %2
%endmacro
%macro PEL_12STORE6 3
    movq           [%1], %2
    psrldq            %2, 8
    movd         [%1+8], %2
%endmacro
%macro PEL_12STORE8 3
    movdqa         [%1], %2
%endmacro
%macro PEL_12STORE12 3
    movdqa         [%1], %2
    movq        [%1+16], %3
%endmacro
%macro PEL_12STORE16 3
%if cpuflag(avx2)
    movu            [%1], %2
%else
    PEL_12STORE8      %1, %2, %3
    movdqa       [%1+16], %3
%endif
%endmacro

%macro PEL_10STORE2 3
    movd           [%1], %2
%endmacro
%macro PEL_10STORE4 3
    movq           [%1], %2
%endmacro
%macro PEL_10STORE6 3
    movq           [%1], %2
    psrldq            %2, 8
    movd         [%1+8], %2
%endmacro
%macro PEL_10STORE8 3
    movdqa         [%1], %2
%endmacro
%macro PEL_10STORE12 3
    movdqa         [%1], %2
    movq        [%1+16], %3
%endmacro
%macro PEL_10STORE16 3
%if cpuflag(avx2)
    movu            [%1], %2
%else
    PEL_10STORE8      %1, %2, %3
    movdqa       [%1+16], %3
%endif
%endmacro

%macro PEL_10STORE32 3
    PEL_10STORE16     %1, %2, %3
    movu         [%1+32], %3
%endmacro

%macro PEL_8STORE2 3
    pextrw          [%1], %2, 0
%endmacro
%macro PEL_8STORE4 3
    movd            [%1], %2
%endmacro
%macro PEL_8STORE6 3
    movd            [%1], %2
    pextrw        [%1+4], %2, 2
%endmacro
%macro PEL_8STORE8 3
    movq           [%1], %2
%endmacro
%macro PEL_8STORE12 3
    movq            [%1], %2
    psrldq            %2, 8
    movd          [%1+8], %2
%endmacro
%macro PEL_8STORE16 3
%if cpuflag(avx2)
    movdqu        [%1], %2
%else
    mova          [%1], %2
%endif ; avx
%endmacro
%macro PEL_8STORE32 3
    movu          [%1], %2
%endmacro

%macro LOOP_END 3
    add              %1q, 2*MAX_PB_SIZE          ; dst += dststride
    add              %2q, %3q                    ; src += srcstride
    dec          heightd                         ; cmp height
    jnz               .loop                      ; height loop
%endmacro


%macro MC_PIXEL_COMPUTE 2-3 ;width, bitdepth
%if %2 == 8
%if cpuflag(avx2) && %0 ==3
%if %1 > 16
    vextracti128 xm1, m0, 1
    pmovzxbw      m1, xm1
    psllw         m1, 14-%2
%endif
    pmovzxbw      m0, xm0
%else ; not avx
%if %1 > 8
    punpckhbw     m1, m0, m2
    psllw         m1, 14-%2
%endif
    punpcklbw     m0, m2
%endif
%endif ;avx
    psllw         m0, 14-%2
%endmacro

%macro EPEL_COMPUTE 4-8 ; bitdepth, width, filter1, filter2, HV/m0, m2, m1, m3
%if %0 == 8
%define %%reg0 %5
%define %%reg2 %6
%define %%reg1 %7
%define %%reg3 %8
%else
%define %%reg0 m0
%define %%reg2 m2
%define %%reg1 m1
%define %%reg3 m3
%endif
%if %1 == 8
%if cpuflag(avx2) && (%0 == 5)
%if %2 > 16
    vperm2i128    m10, m0, m1, q0301
%endif
    vinserti128    m0, m0, xm1, 1
    mova           m1, m10
%if %2 > 16
    vperm2i128    m10, m2, m3, q0301
%endif
    vinserti128    m2, m2, xm3, 1
    mova           m3, m10
%endif
    pmaddubsw      %%reg0, %3   ;x1*c1+x2*c2
    pmaddubsw      %%reg2, %4   ;x3*c3+x4*c4
    paddw          %%reg0, %%reg2
%if %2 > 8
    pmaddubsw      %%reg1, %3
    pmaddubsw      %%reg3, %4
    paddw          %%reg1, %%reg3
%endif
%else
    pmaddwd        %%reg0, %3
    pmaddwd        %%reg2, %4
    paddd          %%reg0, %%reg2
%if %2 > 4
    pmaddwd        %%reg1, %3
    pmaddwd        %%reg3, %4
    paddd          %%reg1, %%reg3
%if %1 != 8
    psrad          %%reg1, %1-8
%endif
%endif
%if %1 != 8
    psrad          %%reg0, %1-8
%endif
    packssdw       %%reg0, %%reg1
%endif
%endmacro

%macro QPEL_HV_COMPUTE 4     ; width, bitdepth, filter idx

%if cpuflag(avx2)
%assign %%offset 32
%define %%table  hevc_qpel_filters_avx2_%2
%else
%assign %%offset 16
%define %%table  hevc_qpel_filters_sse4_%2
%endif

%if PIC
    lea         rfilterq, [%%table]
%else
    %define rfilterq %%table
%endif

%if %2 == 8
    pmaddubsw         m0, [rfilterq + %3q*8   ]   ;x1*c1+x2*c2
    pmaddubsw         m2, [rfilterq + %3q*8+%%offset]   ;x3*c3+x4*c4
    pmaddubsw         m4, [rfilterq + %3q*8+2*%%offset]   ;x5*c5+x6*c6
    pmaddubsw         m6, [rfilterq + %3q*8+3*%%offset]   ;x7*c7+x8*c8
    paddw             m0, m2
    paddw             m4, m6
    paddw             m0, m4
%else
    pmaddwd           m0, [rfilterq + %3q*8   ]
    pmaddwd           m2, [rfilterq + %3q*8+%%offset]
    pmaddwd           m4, [rfilterq + %3q*8+2*%%offset]
    pmaddwd           m6, [rfilterq + %3q*8+3*%%offset]
    paddd             m0, m2
    paddd             m4, m6
    paddd             m0, m4
%if %2 != 8
    psrad             m0, %2-8
%endif
%if %1 > 4
    pmaddwd           m1, [rfilterq + %3q*8   ]
    pmaddwd           m3, [rfilterq + %3q*8+%%offset]
    pmaddwd           m5, [rfilterq + %3q*8+2*%%offset]
    pmaddwd           m7, [rfilterq + %3q*8+3*%%offset]
    paddd             m1, m3
    paddd             m5, m7
    paddd             m1, m5
%if %2 != 8
    psrad             m1, %2-8
%endif
%endif
    p%4               m0, m1
%endif
%endmacro

%macro QPEL_COMPUTE 2-3     ; width, bitdepth
%if %2 == 8
%if cpuflag(avx2) && (%0 == 3)

    vperm2i128 m10, m0,  m1, q0301
    vinserti128 m0, m0, xm1, 1
    SWAP 1, 10

    vperm2i128 m10, m2,  m3, q0301
    vinserti128 m2, m2, xm3, 1
    SWAP 3, 10


    vperm2i128 m10, m4,  m5, q0301
    vinserti128 m4, m4, xm5, 1
    SWAP 5, 10

    vperm2i128 m10, m6,  m7, q0301
    vinserti128 m6, m6, xm7, 1
    SWAP 7, 10
%endif

    pmaddubsw         m0, m12   ;x1*c1+x2*c2
    pmaddubsw         m2, m13   ;x3*c3+x4*c4
    pmaddubsw         m4, m14   ;x5*c5+x6*c6
    pmaddubsw         m6, m15   ;x7*c7+x8*c8
    paddw             m0, m2
    paddw             m4, m6
    paddw             m0, m4
%if %1 > 8
    pmaddubsw         m1, m12
    pmaddubsw         m3, m13
    pmaddubsw         m5, m14
    pmaddubsw         m7, m15
    paddw             m1, m3
    paddw             m5, m7
    paddw             m1, m5
%endif
%else
    pmaddwd           m0, m12
    pmaddwd           m2, m13
    pmaddwd           m4, m14
    pmaddwd           m6, m15
    paddd             m0, m2
    paddd             m4, m6
    paddd             m0, m4
%if %2 != 8
    psrad             m0, %2-8
%endif
%if %1 > 4
    pmaddwd           m1, m12
    pmaddwd           m3, m13
    pmaddwd           m5, m14
    pmaddwd           m7, m15
    paddd             m1, m3
    paddd             m5, m7
    paddd             m1, m5
%if %2 != 8
    psrad             m1, %2-8
%endif
%endif
%endif
%endmacro

%macro BI_COMPUTE 7-8     ; width, bitd, src1l, src1h, scr2l, scr2h, pw
    paddsw            %3, %5
%if %1 > 8
    paddsw            %4, %6
%endif
    UNI_COMPUTE       %1, %2, %3, %4, %7
%if %0 == 8 && cpuflag(avx2) && (%2 == 8)
    vpermq            %3, %3, 216
%endif
%endmacro

%macro UNI_COMPUTE 5
    pmulhrsw          %3, %5
%if %1 > 8 || (%2 > 8 && %1 > 4)
    pmulhrsw          %4, %5
%endif
%if %2 == 8
    packuswb          %3, %4
%else
    CLIPW             %3, [pb_0], [max_pixels_%2]
%if (%1 > 8 && notcpuflag(avx)) || %1 > 16
    CLIPW             %4, [pb_0], [max_pixels_%2]
%endif
%endif
%endmacro


; ******************************
; void put_hevc_mc_pixels(int16_t *dst, ptrdiff_t dststride,
;                         const uint8_t *_src, ptrdiff_t _srcstride,
;                         int height, int mx, int my)
; ******************************

%macro HEVC_BI_PEL_PIXELS 2
cglobal hevc_put_bi_pel_pixels%1_%2, 6, 6, 6, dst, dststride, src, srcstride, src2, height
    pxor              m2, m2
    movdqa            m5, [pw_bi_%2]
.loop:
%if cpuflag(avx2) && %2 == 8 && %1 == 32
    pmovzxbw          m0, [srcq]
    pmovzxbw          m1, [srcq + 16]
    psllw             m0, 6
    psllw             m1, 6
    paddsw            m0, [src2q]
    paddsw            m1, [src2q + 32]
    pmulhrsw          m0, m5
    pmulhrsw          m1, m5
    packuswb          m0, m1
    vpermq            m0, m0, 216
    movu          [dstq], m0
%else
    SIMPLE_LOAD       %1, %2, srcq, m0
    SIMPLE_BILOAD     %1, src2q, m3, m4
    MC_PIXEL_COMPUTE  %1, %2, 1
    BI_COMPUTE        %1, %2, m0, m1, m3, m4, m5, 1
    PEL_%2STORE%1   dstq, m0, m1
%endif
    add             dstq, dststrideq             ; dst += dststride
    add             srcq, srcstrideq             ; src += srcstride
    add            src2q, 2*MAX_PB_SIZE          ; src += srcstride
    dec          heightd                         ; cmp height
    jnz               .loop                      ; height loop
    RET
%endmacro

; Even/odd zero-SBUTTERFLY horizontal helpers for AVX2 bi-prediction
%macro EPEL_H_EO_AVX2 3 ; bitdepth, f01, f23
%if %1 == 8
    movu              m0, [srcq - 1]
    movu              m1, [srcq + 0]
    movu              m2, [srcq + 1]
    movu              m3, [srcq + 2]
    pmaddubsw         m0, %2
    pmaddubsw         m1, %2
    pmaddubsw         m2, %3
    pmaddubsw         m3, %3
    paddw             m0, m2
    paddw             m1, m3
%else
    pmaddwd           m0, %2, [srcq - 2]
    pmaddwd           m1, %2, [srcq + 0]
    pmaddwd           m2, %3, [srcq + 2]
    pmaddwd           m3, %3, [srcq + 4]
    paddd             m0, m2
    paddd             m1, m3
    psrad             m0, %1 - 8
    psrad             m1, %1 - 8
    packssdw          m0, m1
%endif
%endmacro

%macro QPEL_H_EO_AVX2 1 ; bitdepth (filters in m12..m15)
%if %1 == 8
    movu              m0, [srcq - 3]
    movu              m1, [srcq - 2]
    movu              m2, [srcq - 1]
    movu              m3, [srcq + 0]
    pmaddubsw         m0, m12
    pmaddubsw         m1, m12
    pmaddubsw         m2, m13
    pmaddubsw         m3, m13
    paddw             m0, m2
    paddw             m1, m3
    movu              m4, [srcq + 1]
    movu              m5, [srcq + 2]
    movu              m6, [srcq + 3]
    movu              m7, [srcq + 4]
    pmaddubsw         m4, m14
    pmaddubsw         m5, m14
    pmaddubsw         m6, m15
    pmaddubsw         m7, m15
    paddw             m4, m6
    paddw             m5, m7
    paddw             m0, m4
    paddw             m1, m5
%else
    pmaddwd           m0, m12, [srcq - 6]
    pmaddwd           m1, m12, [srcq - 4]
    pmaddwd           m2, m13, [srcq - 2]
    pmaddwd           m3, m13, [srcq + 0]
    paddd             m0, m2
    paddd             m1, m3
    pmaddwd           m4, m14, [srcq + 2]
    pmaddwd           m5, m14, [srcq + 4]
    pmaddwd           m6, m15, [srcq + 6]
    pmaddwd           m7, m15, [srcq + 8]
    paddd             m4, m6
    paddd             m5, m7
    paddd             m0, m4
    paddd             m1, m5
    psrad             m0, %1 - 8
    psrad             m1, %1 - 8
    packssdw          m0, m1
%endif
%endmacro

; Even/odd 8-bit 8-tap horizontal AVX2 helper for bi-pred HV (16px: low=even, high=odd)
%macro QPEL_HV_H_EO8_AVX2 2 ; dst_reg_idx, h_filter_ptr
    vmovdqu          xm%1, [srcq - 3]
    vinserti128       m%1, m%1, [srcq - 2], 1
    vpmaddubsw        m%1, m%1, [%2 + 0*32]
    vmovdqu           xm0, [srcq - 1]
    vinserti128        m0, m0, [srcq + 0], 1
    vpmaddubsw         m0, m0, [%2 + 1*32]
    vmovdqu           xm1, [srcq + 1]
    vinserti128        m1, m1, [srcq + 2], 1
    vpmaddubsw         m1, m1, [%2 + 2*32]
    vpaddw            m%1, m%1, m0
    vmovdqu           xm0, [srcq + 3]
    vinserti128        m0, m0, [srcq + 4], 1
    vpmaddubsw         m0, m0, [%2 + 3*32]
    vpaddw             m1, m1, m0
    vpaddw            m%1, m%1, m1
%endmacro

%macro QPEL_BI_HV_V_ROW_8_AVX2 8 ; p0l, p0h, p1l, p1h, p2l, p2h, src2_off, dst_off
    QPEL_HV_H_EO8_AVX2  2, mxq
    vpmaddwd           m0, %1, [myq + 0*32]
    vpmaddwd           m1, %2, [myq + 0*32]
    vpunpcklwd         %1, m3, m2
    vpunpckhwd         %2, m3, m2
    vmovdqa            m3, m2
    vpmaddwd           m2, %3, [myq + 1*32]
    vpaddd             m0, m0, m2
    vpmaddwd           m2, %4, [myq + 1*32]
    vpaddd             m1, m1, m2
    vpmaddwd           m2, %5, [myq + 2*32]
    vpaddd             m0, m0, m2
    vpmaddwd           m2, %6, [myq + 2*32]
    vpaddd             m1, m1, m2
    vpmaddwd           m2, %1, [myq + 3*32]
    vpaddd             m0, m0, m2
    vpmaddwd           m2, %2, [myq + 3*32]
    vpaddd             m1, m1, m2
    vpsrad             m0, m0, 6
    vpsrad             m1, m1, 6
    vpackssdw          m0, m0, m1
    vpermq             m0, m0, 0xD8
    vpshufb            m0, m0, [pb_interleave_eo16]
    vpaddsw            m0, m0, [src2q + %7]
    vpmulhrsw          m0, m0, [pw_bi_8]
    vextracti128      xm1, m0, 1
    vpackuswb         xm0, xm0, xm1
    vmovdqu   [dstq + %8], xm0
    vmovdqa            m0, %1
    vmovdqa            m1, %2
    vmovdqa            %1, %3
    vmovdqa            %2, %4
    vmovdqa            %3, %5
    vmovdqa            %4, %6
    vmovdqa            %5, m0
    vmovdqa            %6, m1
%endmacro

%macro HEVC_PUT_BI_QPEL_HV_8_AVX2 1 ; width (16/32/48/64)
%if %1 > 16
cglobal hevc_put_bi_qpel_hv%1_8, 8, 10, 16, 48, dst, dststride, src, srcstride, src2, height, mx, my, r3src, rfilter
%else
cglobal hevc_put_bi_qpel_hv%1_8, 8, 10, 16, dst, dststride, src, srcstride, src2, height, mx, my, r3src, rfilter
%endif
    sub               mxq, 1
    sub               myq, 1
    shl               mxq, 7
    shl               myq, 7
    lea          rfilterq, [hevc_qpel_filters_avx2_8]
    add               mxq, rfilterq
    lea          rfilterq, [hevc_qpel_filters_avx2_14]
    add               myq, rfilterq
    lea            r3srcq, [srcstrideq*3]
    sub              srcq, r3srcq
%if %1 > 16
    mov        [rsp +  0], dstq
    mov        [rsp +  8], srcq
    mov        [rsp + 16], src2q
    mov        [rsp + 24], heightd
    mov dword  [rsp + 32], %1 / 16
.strip_loop:
%endif
    QPEL_HV_H_EO8_AVX2  3, mxq
    add              srcq, srcstrideq
    QPEL_HV_H_EO8_AVX2  2, mxq
    add              srcq, srcstrideq
    vpunpcklwd         m4, m3, m2
    vpunpckhwd         m5, m3, m2
    vmovdqa            m3, m2
    QPEL_HV_H_EO8_AVX2  2, mxq
    add              srcq, srcstrideq
    vpunpcklwd        m10, m3, m2
    vpunpckhwd        m11, m3, m2
    vmovdqa            m3, m2
    QPEL_HV_H_EO8_AVX2  2, mxq
    add              srcq, srcstrideq
    vpunpcklwd         m6, m3, m2
    vpunpckhwd         m7, m3, m2
    vmovdqa            m3, m2
    QPEL_HV_H_EO8_AVX2  2, mxq
    add              srcq, srcstrideq
    vpunpcklwd        m12, m3, m2
    vpunpckhwd        m13, m3, m2
    vmovdqa            m3, m2
    QPEL_HV_H_EO8_AVX2  2, mxq
    add              srcq, srcstrideq
    vpunpcklwd         m8, m3, m2
    vpunpckhwd         m9, m3, m2
    vmovdqa            m3, m2
    QPEL_HV_H_EO8_AVX2  2, mxq
    add              srcq, srcstrideq
    vpunpcklwd        m14, m3, m2
    vpunpckhwd        m15, m3, m2
    vmovdqa            m3, m2
    sub           heightd, 2
    jl .tail
ALIGN 32
.loop:
    QPEL_BI_HV_V_ROW_8_AVX2  m4, m5, m6, m7, m8, m9, 0, 0
    add              srcq, srcstrideq
    QPEL_BI_HV_V_ROW_8_AVX2 m10, m11, m12, m13, m14, m15, 2*MAX_PB_SIZE, dststrideq
    add              srcq, srcstrideq
    lea              dstq, [dstq + dststrideq*2]
    add             src2q, 4*MAX_PB_SIZE
    sub           heightd, 2
    jge .loop
.tail:
    test          heightd, 1
    jz .strip_done
    QPEL_BI_HV_V_ROW_8_AVX2  m4, m5, m6, m7, m8, m9, 0, 0
.strip_done:
%if %1 > 16
    dec dword  [rsp + 32]
    jz .done
    mov              dstq, [rsp +  0]
    add              dstq, 16
    mov        [rsp +  0], dstq
    mov              srcq, [rsp +  8]
    add              srcq, 16
    mov        [rsp +  8], srcq
    mov             src2q, [rsp + 16]
    add             src2q, 32
    mov        [rsp + 16], src2q
    mov           heightd, [rsp + 24]
    jmp .strip_loop
.done:
%endif
    RET
%endmacro

%macro QPEL_HV_H_EO_AVX2 2 ; bitdepth (>8), filter_ptr_reg (clobbers m0..m7)
    mova              m4, [%2 + 0*32]
    mova              m5, [%2 + 1*32]
    mova              m6, [%2 + 2*32]
    mova              m7, [%2 + 3*32]
    pmaddwd           m0, m4, [srcq - 6]
    pmaddwd           m1, m4, [srcq - 4]
    pmaddwd           m2, m5, [srcq - 2]
    pmaddwd           m3, m5, [srcq + 0]
    paddd             m0, m2
    paddd             m1, m3
    pmaddwd           m2, m6, [srcq + 2]
    pmaddwd           m3, m6, [srcq + 4]
    paddd             m0, m2
    paddd             m1, m3
    pmaddwd           m2, m7, [srcq + 6]
    pmaddwd           m3, m7, [srcq + 8]
    paddd             m0, m2
    paddd             m1, m3
    psrad             m0, %1 - 8
    psrad             m1, %1 - 8
    packssdw          m0, m1
%endmacro


; ******************************
; void put_hevc_epel_hX(int16_t *dst, ptrdiff_t dststride,
;                       const uint8_t *_src, ptrdiff_t _srcstride,
;                       int height, int mx, int my, int width);
; ******************************


%macro EPEL_BI_V_ROW_AVX2 7 ; width, bitd, p_lo, p_hi, src_off, src2_off, dst_off
%if %2 == 8
    pmaddubsw         m0, %3, m9
    pmaddubsw         m1, %4, m9
    movu              m2, [srcq + %5]
    punpcklbw         %3, m8, m2
    punpckhbw         %4, m8, m2
    mova              m8, m2
    pmaddubsw         m2, %3, m10
    pmaddubsw         m3, %4, m10
    paddw             m0, m2
    paddw             m1, m3
    mova             xm2, [src2q + %6 +  0]
    vinserti128       m2, m2, [src2q + %6 + 32], 1
    mova             xm3, [src2q + %6 + 16]
    vinserti128       m3, m3, [src2q + %6 + 48], 1
    paddsw            m0, m2
    paddsw            m1, m3
    pmulhrsw          m0, m11
    pmulhrsw          m1, m11
    packuswb          m0, m1
%else
    pmaddwd           m0, %3, m9
    pmaddwd           m1, %4, m9
    movu              m2, [srcq + %5]
    punpcklwd         %3, m8, m2
    punpckhwd         %4, m8, m2
    mova              m8, m2
    pmaddwd           m2, %3, m10
    pmaddwd           m3, %4, m10
    paddd             m0, m2
    paddd             m1, m3
    psrad             m0, %2 - 8
    psrad             m1, %2 - 8
    packssdw          m0, m1
    paddsw            m0, [src2q + %6]
    pmulhrsw          m0, m11
    pmaxsw            m0, m12
    pminsw            m0, [max_pixels_%2]
%endif
    PEL_%2STORE%1   dstq + %7, m0, m1
%endmacro

%macro HEVC_PUT_HEVC_EPEL 2
%if cpuflag(avx2)
%define XMM_REGS  11
%else
%define XMM_REGS  8
%endif

cglobal hevc_put_bi_epel_h%1_%2, 7, 8, XMM_REGS, dst, dststride, src, srcstride, src2, height, mx, rfilter
%assign %%stride ((%2 + 7)/8)
    movdqa            m6, [pw_bi_%2]
    EPEL_FILTER       %2, mx, m4, m5, rfilter
%if cpuflag(avx2) && %2 > 8
    mova              m7, [pb_interleave_eo16]
    pxor              m8, m8
    mova              m9, [max_pixels_%2]
%endif
.loop:
%if cpuflag(avx2)
    EPEL_H_EO_AVX2    %2, m4, m5
%if %2 == 8
    SBUTTERFLY        wd, 0, 1, 2
    mova             xm2, [src2q +  0]
    vinserti128       m2, m2, [src2q + 32], 1
    mova             xm3, [src2q + 16]
    vinserti128       m3, m3, [src2q + 48], 1
    paddsw            m0, m2
    paddsw            m1, m3
    pmulhrsw          m0, m6
    pmulhrsw          m1, m6
    packuswb          m0, m1
%else
    pshufb            m0, m7
    paddsw            m0, [src2q]
    pmulhrsw          m0, m6
    CLIPW             m0, m8, m9
%endif
%else
    EPEL_LOAD         %2, srcq-%%stride, %%stride, %1
    EPEL_COMPUTE      %2, %1, m4, m5, 1
    SIMPLE_BILOAD     %1, src2q, m2, m3
    BI_COMPUTE        %1, %2, m0, m1, m2, m3, m6, 1
%endif
    PEL_%2STORE%1   dstq, m0, m1
    add             dstq, dststrideq             ; dst += dststride
    add             srcq, srcstrideq             ; src += srcstride
    add            src2q, 2*MAX_PB_SIZE          ; src += srcstride
    dec          heightd                         ; cmp height
    jnz               .loop                      ; height loop
    RET

; ******************************
; void put_hevc_epel_v(int16_t *dst, ptrdiff_t dststride,
;                      const uint8_t *_src, ptrdiff_t _srcstride,
;                      int height, int mx, int my, int width)
; ******************************

%if cpuflag(avx2)
cglobal hevc_put_bi_epel_v%1_%2, 6, 8, 13, dst, dststride, src, srcstride, src2, height, r3src, my
    movifnidn        myd, mym
    mova             m11, [pw_bi_%2]
    sub             srcq, srcstrideq
    EPEL_FILTER       %2, my, m9, m10, r3src
    movu              m0, [srcq]
    movu              m1, [srcq + srcstrideq]
    movu              m8, [srcq + srcstrideq*2]
    lea           r3srcq, [srcstrideq*3]
    add             srcq, r3srcq
%if %2 == 8
    punpcklbw         m4, m0, m1
    punpckhbw         m5, m0, m1
    punpcklbw         m6, m1, m8
    punpckhbw         m7, m1, m8
%else
    pxor             m12, m12
    punpcklwd         m4, m0, m1
    punpckhwd         m5, m0, m1
    punpcklwd         m6, m1, m8
    punpckhwd         m7, m1, m8
%endif
    sub          heightd, 2
    jl .tail
.loop:
    EPEL_BI_V_ROW_AVX2 %1, %2, m4, m5, 0, 0, 0
    EPEL_BI_V_ROW_AVX2 %1, %2, m6, m7, srcstrideq, 2*MAX_PB_SIZE, dststrideq
    lea             dstq, [dstq + dststrideq*2]
    lea             srcq, [srcq + srcstrideq*2]
    add            src2q, 4*MAX_PB_SIZE
    sub          heightd, 2
    jge .loop
.tail:
    test         heightd, 1
    jz .done
    EPEL_BI_V_ROW_AVX2 %1, %2, m4, m5, 0, 0, 0
.done:
    RET
%else
cglobal hevc_put_bi_epel_v%1_%2, 6, 8, XMM_REGS, dst, dststride, src, srcstride, src2, height, r3src, my
    movifnidn        myd, mym
    movdqa            m6, [pw_bi_%2]
    sub             srcq, srcstrideq
    EPEL_FILTER       %2, my, m4, m5, r3src
    lea           r3srcq, [srcstrideq*3]
.loop:
    EPEL_LOAD         %2, srcq, srcstride, %1
    EPEL_COMPUTE      %2, %1, m4, m5, 1
    SIMPLE_BILOAD     %1, src2q, m2, m3
    BI_COMPUTE        %1, %2, m0, m1, m2, m3, m6, 1
    PEL_%2STORE%1   dstq, m0, m1
    add             dstq, dststrideq             ; dst += dststride
    add             srcq, srcstrideq             ; src += srcstride
    add            src2q, 2*MAX_PB_SIZE          ; src += srcstride
    dec          heightd                         ; cmp height
    jnz               .loop                      ; height loop
    RET
%endif
%endmacro


; ******************************
; void put_hevc_epel_hv(int16_t *dst, ptrdiff_t dststride,
;                       const uint8_t *_src, ptrdiff_t _srcstride,
;                       int height, int mx, int my, int width)
; ******************************

%macro HEVC_PUT_HEVC_EPEL_HV 2

cglobal hevc_put_bi_epel_hv%1_%2, 8, 9, 16, dst, dststride, src, srcstride, src2, height, mx, my, r3src
%assign %%stride ((%2 + 7)/8)
    sub             srcq, srcstrideq
    EPEL_HV_FILTER    %2
%if cpuflag(avx2)
    EPEL_H_EO_AVX2    %2, m14, m15
%if %2 == 8
    mova              m8, m1
%endif
    mova              m4, m0
    add             srcq, srcstrideq
    EPEL_H_EO_AVX2    %2, m14, m15
%if %2 == 8
    mova              m9, m1
%endif
    mova              m5, m0
    add             srcq, srcstrideq
    EPEL_H_EO_AVX2    %2, m14, m15
%if %2 == 8
    mova             m10, m1
%endif
    mova              m6, m0
    add             srcq, srcstrideq
.loop:
    EPEL_H_EO_AVX2    %2, m14, m15
%if %2 == 8
    mova             m11, m1
%endif
    mova              m7, m0
    punpcklwd         m0, m4, m5
    punpcklwd         m2, m6, m7
    punpckhwd         m1, m4, m5
    punpckhwd         m3, m6, m7
    EPEL_COMPUTE      14, %1, m12, m13
%if %2 == 8
    punpcklwd         m4, m8, m9
    punpcklwd         m2, m10, m11
    punpckhwd         m8, m8, m9
    punpckhwd         m3, m10, m11
    EPEL_COMPUTE      14, %1, m12, m13, m4, m2, m8, m3
    punpcklwd         m2, m0, m4
    punpckhwd         m4, m0, m4
    mova             xm0, [src2q +  0]
    vinserti128       m0, m0, [src2q + 32], 1
    mova             xm1, [src2q + 16]
    vinserti128       m1, m1, [src2q + 48], 1
    BI_COMPUTE        %1, %2, m2, m4, m0, m1, [pw_bi_%2]
    mova              m0, m2
%else
    pshufb            m0, [pb_interleave_eo16]
    SIMPLE_BILOAD     %1, src2q, m8, m9
    BI_COMPUTE        %1, %2, m0, m1, m8, m9, [pw_bi_%2]
%endif
    PEL_%2STORE%1   dstq, m0, m4
    mova              m4, m5
    mova              m5, m6
    mova              m6, m7
%if %2 == 8
    mova              m8, m9
    mova              m9, m10
    mova             m10, m11
%endif
    add             dstq, dststrideq
    add             srcq, srcstrideq
    add            src2q, 2*MAX_PB_SIZE
    dec          heightd
    jnz               .loop
    RET
%else
    EPEL_LOAD         %2, srcq-%%stride, %%stride, %1
    EPEL_COMPUTE      %2, %1, m14, m15
%if (%1 > 8 && (%2 == 8))
    SWAP              m8, m1
%endif
    SWAP              m4, m0
    add             srcq, srcstrideq
    EPEL_LOAD         %2, srcq-%%stride, %%stride, %1
    EPEL_COMPUTE      %2, %1, m14, m15
%if (%1 > 8 && (%2 == 8))
    SWAP              m9, m1
%endif
    SWAP              m5, m0
    add             srcq, srcstrideq
    EPEL_LOAD         %2, srcq-%%stride, %%stride, %1
    EPEL_COMPUTE      %2, %1, m14, m15
%if (%1 > 8 && (%2 == 8))
    SWAP             m10, m1
%endif
    SWAP              m6, m0
    add             srcq, srcstrideq
.loop:
    EPEL_LOAD         %2, srcq-%%stride, %%stride, %1
    EPEL_COMPUTE      %2, %1, m14, m15
%if (%1 > 8 && (%2 == 8))
    SWAP             m11, m1
%endif
    SWAP              m7, m0
    punpcklwd         m0, m4, m5
    punpcklwd         m2, m6, m7
%if %1 > 4
    punpckhwd         m1, m4, m5
    punpckhwd         m3, m6, m7
%endif
    EPEL_COMPUTE      14, %1, m12, m13
%if (%1 > 8 && (%2 == 8))
    punpcklwd         m4, m8, m9
    punpcklwd         m2, m10, m11
    punpckhwd         m8, m8, m9
    punpckhwd         m3, m10, m11
    EPEL_COMPUTE      14, %1, m12, m13, m4, m2, m8, m3
    SIMPLE_BILOAD     %1, src2q, m8, m3
    BI_COMPUTE        %1, %2, m0, m4, m8, m3, [pw_bi_%2]
%else
    SIMPLE_BILOAD     %1, src2q, m8, m9
    BI_COMPUTE        %1, %2, m0, m1, m8, m9, [pw_bi_%2]
%endif
    PEL_%2STORE%1   dstq, m0, m4
    mova              m4, m5
    mova              m5, m6
    mova              m6, m7
%if (%1 > 8 && (%2 == 8))
    mova              m8, m9
    mova              m9, m10
    mova             m10, m11
%endif
    add             dstq, dststrideq             ; dst += dststride
    add             srcq, srcstrideq             ; src += srcstride
    add            src2q, 2*MAX_PB_SIZE          ; src += srcstride
    dec          heightd                         ; cmp height
    jnz               .loop                      ; height loop
    RET
%endif
%endmacro

; ******************************
; void put_hevc_qpel_hX_X_X(int16_t *dst, ptrdiff_t dststride,
;                           const uint8_t *_src, ptrdiff_t _srcstride,
;                       int height, int mx, int my, int width)
; ******************************

%macro QPEL_BI_V_ROW_AVX2 11 ; width, bitd, p0l, p0h, p1l, p1h, p2l, p2h, src_off, src2_off, dst_off
%if %2 == 8
    pmaddubsw         m0, %3, [rfilterq +  0]
    pmaddubsw         m1, %4, [rfilterq +  0]
    movu              m2, [srcq + %9]
    punpcklbw         %3, m3, m2
    punpckhbw         %4, m3, m2
    mova              m3, m2
    pmaddubsw         m2, %5, [rfilterq + 32]
    paddw             m0, m2
    pmaddubsw         m2, %6, [rfilterq + 32]
    paddw             m1, m2
    pmaddubsw         m2, %7, [rfilterq + 64]
    paddw             m0, m2
    pmaddubsw         m2, %8, [rfilterq + 64]
    paddw             m1, m2
    pmaddubsw         m2, %3, [rfilterq + 96]
    paddw             m0, m2
    pmaddubsw         m2, %4, [rfilterq + 96]
    paddw             m1, m2
    mova             xm2, [src2q + %10 +  0]
    vinserti128       m2, m2, [src2q + %10 + 32], 1
    paddsw            m0, m2
    pmulhrsw          m0, [pw_bi_8]
    mova             xm2, [src2q + %10 + 16]
    vinserti128       m2, m2, [src2q + %10 + 48], 1
    paddsw            m1, m2
    pmulhrsw          m1, [pw_bi_8]
    packuswb          m0, m1
%else
    pmaddwd           m0, %3, [rfilterq +  0]
    pmaddwd           m1, %4, [rfilterq +  0]
    movu              m2, [srcq + %9]
    punpcklwd         %3, m3, m2
    punpckhwd         %4, m3, m2
    mova              m3, m2
    pmaddwd           m2, %5, [rfilterq + 32]
    paddd             m0, m2
    pmaddwd           m2, %6, [rfilterq + 32]
    paddd             m1, m2
    pmaddwd           m2, %7, [rfilterq + 64]
    paddd             m0, m2
    pmaddwd           m2, %8, [rfilterq + 64]
    paddd             m1, m2
    pmaddwd           m2, %3, [rfilterq + 96]
    paddd             m0, m2
    pmaddwd           m2, %4, [rfilterq + 96]
    paddd             m1, m2
    psrad             m0, %2 - 8
    psrad             m1, %2 - 8
    packssdw          m0, m1
    paddsw            m0, [src2q + %10]
    pmulhrsw          m0, [pw_bi_%2]
    pxor              m2, m2
    pmaxsw            m0, m2
    pminsw            m0, [max_pixels_%2]
%endif
    PEL_%2STORE%1   dstq + %11, m0, m1
%endmacro

%macro HEVC_PUT_HEVC_QPEL 2

cglobal hevc_put_bi_qpel_h%1_%2, 7, 8, 16 , dst, dststride, src, srcstride, src2, height, mx, rfilter
    movdqa            m9, [pw_bi_%2]
    QPEL_FILTER       %2, mx
%if cpuflag(avx2) && %2 > 8
    mova             m10, [pb_interleave_eo16]
    pxor              m8, m8
    mova             m11, [max_pixels_%2]
%endif
.loop:
%if cpuflag(avx2)
    QPEL_H_EO_AVX2    %2
%if %2 == 8
    SBUTTERFLY        wd, 0, 1, 2
    mova            xm10, [src2q +  0]
    vinserti128      m10, m10, [src2q + 32], 1
    mova            xm11, [src2q + 16]
    vinserti128      m11, m11, [src2q + 48], 1
    paddsw            m0, m10
    paddsw            m1, m11
    pmulhrsw          m0, m9
    pmulhrsw          m1, m9
    packuswb          m0, m1
%else
    pshufb            m0, m10
    paddsw            m0, [src2q]
    pmulhrsw          m0, m9
    CLIPW             m0, m8, m11
%endif
%else
    QPEL_H_LOAD       %2, srcq, %1, 10
    QPEL_COMPUTE      %1, %2, 1
%if %2 > 8
    packssdw          m0, m1
%endif
    SIMPLE_BILOAD     %1, src2q, m10, m11
    BI_COMPUTE        %1, %2, m0, m1, m10, m11, m9, 1
%endif
    PEL_%2STORE%1   dstq, m0, m1
    add             dstq, dststrideq             ; dst += dststride
    add             srcq, srcstrideq             ; src += srcstride
    add            src2q, 2*MAX_PB_SIZE          ; src += srcstride
    dec          heightd                         ; cmp height
    jnz               .loop                      ; height loop
    RET


; ******************************
; void put_hevc_qpel_vX_X_X(int16_t *dst, ptrdiff_t dststride,
;                           const uint8_t *_src, ptrdiff_t _srcstride,
;                       int height, int mx, int my, int width)
; ******************************


%if cpuflag(avx2)
cglobal hevc_put_bi_qpel_v%1_%2, 6, 9, 16, dst, dststride, src, srcstride, src2, height, r3src, my, rfilter
    movifnidn        myd, mym
    lea         rfilterq, [hevc_qpel_filters_avx2_%2]
    sub              myq, 1
    shl              myq, 7
    add         rfilterq, myq
    lea              myq, [dststrideq*3]
    lea           r3srcq, [srcstrideq*3]
    sub             srcq, r3srcq
    movu              m0, [srcq]
    movu              m1, [srcq + srcstrideq]
    movu              m2, [srcq + srcstrideq*2]
    movu              m3, [srcq + r3srcq]
%if %2 == 8
    punpcklbw         m4, m0, m1
    punpckhbw         m5, m0, m1
    punpcklbw        m10, m1, m2
    punpckhbw        m11, m1, m2
    punpcklbw         m6, m2, m3
    punpckhbw         m7, m2, m3
%else
    punpcklwd         m4, m0, m1
    punpckhwd         m5, m0, m1
    punpcklwd        m10, m1, m2
    punpckhwd        m11, m1, m2
    punpcklwd         m6, m2, m3
    punpckhwd         m7, m2, m3
%endif
    lea             srcq, [srcq + srcstrideq*4]
    movu              m0, [srcq]
    movu              m1, [srcq + srcstrideq]
    movu              m2, [srcq + srcstrideq*2]
%if %2 == 8
    punpcklbw        m12, m3, m0
    punpckhbw        m13, m3, m0
    punpcklbw         m8, m0, m1
    punpckhbw         m9, m0, m1
    punpcklbw        m14, m1, m2
    punpckhbw        m15, m1, m2
%else
    punpcklwd        m12, m3, m0
    punpckhwd        m13, m3, m0
    punpcklwd         m8, m0, m1
    punpckhwd         m9, m0, m1
    punpcklwd        m14, m1, m2
    punpckhwd        m15, m1, m2
%endif
    mova              m3, m2
    add             srcq, r3srcq
    sub          heightd, 6
    jl .tail
ALIGN 32
.loop:
    QPEL_BI_V_ROW_AVX2 %1, %2,  m4,  m5,  m6,  m7,  m8,  m9, 0,            0,             0
    QPEL_BI_V_ROW_AVX2 %1, %2, m10, m11, m12, m13, m14, m15, srcstrideq,   2*MAX_PB_SIZE, dststrideq
    QPEL_BI_V_ROW_AVX2 %1, %2,  m6,  m7,  m8,  m9,  m4,  m5, 2*srcstrideq, 4*MAX_PB_SIZE, 2*dststrideq
    add             srcq, r3srcq
    add             dstq, myq
    add            src2q, 6*MAX_PB_SIZE
    QPEL_BI_V_ROW_AVX2 %1, %2, m12, m13, m14, m15, m10, m11, 0,            0,             0
    QPEL_BI_V_ROW_AVX2 %1, %2,  m8,  m9,  m4,  m5,  m6,  m7, srcstrideq,   2*MAX_PB_SIZE, dststrideq
    QPEL_BI_V_ROW_AVX2 %1, %2, m14, m15, m10, m11, m12, m13, 2*srcstrideq, 4*MAX_PB_SIZE, 2*dststrideq
    add             srcq, r3srcq
    add             dstq, myq
    add            src2q, 6*MAX_PB_SIZE
    sub          heightd, 6
    jge .loop
.tail:
    add          heightd, 6
    jz .done
    QPEL_BI_V_ROW_AVX2 %1, %2,  m4,  m5,  m6,  m7,  m8,  m9, 0,            0,             0
    dec          heightd
    jz .done
    QPEL_BI_V_ROW_AVX2 %1, %2, m10, m11, m12, m13, m14, m15, srcstrideq,   2*MAX_PB_SIZE, dststrideq
    dec          heightd
    jz .done
    QPEL_BI_V_ROW_AVX2 %1, %2,  m6,  m7,  m8,  m9,  m4,  m5, 2*srcstrideq, 4*MAX_PB_SIZE, 2*dststrideq
    dec          heightd
    jz .done
    add             srcq, r3srcq
    add             dstq, myq
    add            src2q, 6*MAX_PB_SIZE
    QPEL_BI_V_ROW_AVX2 %1, %2, m12, m13, m14, m15, m10, m11, 0,            0,             0
    dec          heightd
    jz .done
    QPEL_BI_V_ROW_AVX2 %1, %2,  m8,  m9,  m4,  m5,  m6,  m7, srcstrideq,   2*MAX_PB_SIZE, dststrideq
.done:
    RET
%else
cglobal hevc_put_bi_qpel_v%1_%2, 6, 10, 16, dst, dststride, src, srcstride, src2, height, r3src, my, rfilter
    movifnidn        myd, mym
    movdqa            m9, [pw_bi_%2]
    lea           r3srcq, [srcstrideq*3]
    QPEL_FILTER       %2, my
.loop:
    QPEL_V_LOAD       %2, srcq, srcstride, %1, r9
    QPEL_COMPUTE      %1, %2, 1
%if %2 > 8
    packssdw          m0, m1
%endif
    SIMPLE_BILOAD     %1, src2q, m10, m11
    BI_COMPUTE        %1, %2, m0, m1, m10, m11, m9, 1
    PEL_%2STORE%1   dstq, m0, m1
    add             dstq, dststrideq             ; dst += dststride
    add             srcq, srcstrideq             ; src += srcstride
    add            src2q, 2*MAX_PB_SIZE          ; src += srcstride
    dec          heightd                         ; cmp height
    jnz               .loop                      ; height loop
    RET
%endif
%endmacro


; ******************************
; void put_hevc_qpel_hvX_X(int16_t *dst, ptrdiff_t dststride,
;                          const uint8_t *_src, ptrdiff_t _srcstride,
;                       int height, int mx, int my)
; ******************************
%macro QPEL_BI_HV_ROW_AVX2 10 ; width, bitdepth, r0..r7
    QPEL_HV_H_EO_AVX2 %2, mxq
    mova             %10, m0
    punpcklwd         m0, %3, %4
    punpcklwd         m2, %5, %6
    punpcklwd         m4, %7, %8
    punpcklwd         m6, %9, %10
    punpckhwd         m1, %3, %4
    punpckhwd         m3, %5, %6
    punpckhwd         m5, %7, %8
    punpckhwd         m7, %9, %10
    pmaddwd           m0, [myq + 0*32]
    pmaddwd           m2, [myq + 1*32]
    pmaddwd           m4, [myq + 2*32]
    pmaddwd           m6, [myq + 3*32]
    paddd             m0, m2
    paddd             m4, m6
    paddd             m0, m4
    psrad             m0, 6
    pmaddwd           m1, [myq + 0*32]
    pmaddwd           m3, [myq + 1*32]
    pmaddwd           m5, [myq + 2*32]
    pmaddwd           m7, [myq + 3*32]
    paddd             m1, m3
    paddd             m5, m7
    paddd             m1, m5
    psrad             m1, 6
    packssdw          m0, m1
    pshufb            m0, [pb_interleave_eo16]
    paddsw            m0, [src2q]
    pmulhrsw          m0, [pw_bi_%2]
    CLIPW             m0, [pb_0], [max_pixels_%2]
    PEL_%2STORE%1   dstq, m0, m1
    add             dstq, dststrideq
    add             srcq, srcstrideq
    add            src2q, 2*MAX_PB_SIZE
%endmacro

%macro HEVC_PUT_HEVC_QPEL_HV 2

cglobal hevc_put_bi_qpel_hv%1_%2, 8, 10, 16, dst, dststride, src, srcstride, src2, height, mx, my, r3src, rfilter
%if cpuflag(avx2)
    sub              mxq, 1
    sub              myq, 1
    shl              mxq, 7                      ; * 128 (4*32)
    shl              myq, 7
    lea         rfilterq, [hevc_qpel_filters_avx2_%2]
    add              mxq, rfilterq
    add              myq, rfilterq
    lea           r3srcq, [srcstrideq*3]
    sub             srcq, r3srcq
    QPEL_HV_H_EO_AVX2 %2, mxq
    mova              m8, m0
    add             srcq, srcstrideq
    QPEL_HV_H_EO_AVX2 %2, mxq
    mova              m9, m0
    add             srcq, srcstrideq
    QPEL_HV_H_EO_AVX2 %2, mxq
    mova             m10, m0
    add             srcq, srcstrideq
    QPEL_HV_H_EO_AVX2 %2, mxq
    mova             m11, m0
    add             srcq, srcstrideq
    QPEL_HV_H_EO_AVX2 %2, mxq
    mova             m12, m0
    add             srcq, srcstrideq
    QPEL_HV_H_EO_AVX2 %2, mxq
    mova             m13, m0
    add             srcq, srcstrideq
    QPEL_HV_H_EO_AVX2 %2, mxq
    mova             m14, m0
    add             srcq, srcstrideq
    cmp          heightd, 8
    jl             .tail
.loop8:
    QPEL_BI_HV_ROW_AVX2 %1, %2, m8,  m9,  m10, m11, m12, m13, m14, m15
    QPEL_BI_HV_ROW_AVX2 %1, %2, m9,  m10, m11, m12, m13, m14, m15, m8
    QPEL_BI_HV_ROW_AVX2 %1, %2, m10, m11, m12, m13, m14, m15, m8,  m9
    QPEL_BI_HV_ROW_AVX2 %1, %2, m11, m12, m13, m14, m15, m8,  m9,  m10
    QPEL_BI_HV_ROW_AVX2 %1, %2, m12, m13, m14, m15, m8,  m9,  m10, m11
    QPEL_BI_HV_ROW_AVX2 %1, %2, m13, m14, m15, m8,  m9,  m10, m11, m12
    QPEL_BI_HV_ROW_AVX2 %1, %2, m14, m15, m8,  m9,  m10, m11, m12, m13
    QPEL_BI_HV_ROW_AVX2 %1, %2, m15, m8,  m9,  m10, m11, m12, m13, m14
    sub          heightd, 8
    cmp          heightd, 8
    jge           .loop8
    test         heightd, heightd
    jz             .done
.tail:
    QPEL_BI_HV_ROW_AVX2 %1, %2, m8,  m9,  m10, m11, m12, m13, m14, m15
    mova              m8, m9
    mova              m9, m10
    mova             m10, m11
    mova             m11, m12
    mova             m12, m13
    mova             m13, m14
    mova             m14, m15
    dec          heightd
    jnz            .tail
.done:
    RET
%else
%assign %%shift  3
    sub              mxq, 1
    sub              myq, 1
    shl              mxq, %%shift                ; multiply by 32
    shl              myq, %%shift                ; multiply by 32
    lea           r3srcq, [srcstrideq*3]
    sub             srcq, r3srcq
    QPEL_H_LOAD       %2, srcq, %1, 15
    QPEL_HV_COMPUTE   %1, %2, mx, ackssdw
    SWAP              m8, m0
    add             srcq, srcstrideq
    QPEL_H_LOAD       %2, srcq, %1, 15
    QPEL_HV_COMPUTE   %1, %2, mx, ackssdw
    SWAP              m9, m0
    add             srcq, srcstrideq
    QPEL_H_LOAD       %2, srcq, %1, 15
    QPEL_HV_COMPUTE   %1, %2, mx, ackssdw
    SWAP             m10, m0
    add             srcq, srcstrideq
    QPEL_H_LOAD       %2, srcq, %1, 15
    QPEL_HV_COMPUTE   %1, %2, mx, ackssdw
    SWAP             m11, m0
    add             srcq, srcstrideq
    QPEL_H_LOAD       %2, srcq, %1, 15
    QPEL_HV_COMPUTE   %1, %2, mx, ackssdw
    SWAP             m12, m0
    add             srcq, srcstrideq
    QPEL_H_LOAD       %2, srcq, %1, 15
    QPEL_HV_COMPUTE   %1, %2, mx, ackssdw
    SWAP             m13, m0
    add             srcq, srcstrideq
    QPEL_H_LOAD       %2, srcq, %1, 15
    QPEL_HV_COMPUTE   %1, %2, mx, ackssdw
    SWAP             m14, m0
    add             srcq, srcstrideq
.loop:
    QPEL_H_LOAD       %2, srcq, %1, 15
    QPEL_HV_COMPUTE   %1, %2, mx, ackssdw
    SWAP             m15, m0
    punpcklwd         m0, m8, m9
    punpcklwd         m2, m10, m11
    punpcklwd         m4, m12, m13
    punpcklwd         m6, m14, m15
%if %1 > 4
    punpckhwd         m1, m8, m9
    punpckhwd         m3, m10, m11
    punpckhwd         m5, m12, m13
    punpckhwd         m7, m14, m15
%endif
    QPEL_HV_COMPUTE   %1, 14, my, ackssdw
    SIMPLE_BILOAD     %1, src2q, m8, m9 ;m9 not used in this case
    BI_COMPUTE        %1, %2, m0, m1, m8, m9, [pw_bi_%2]
    PEL_%2STORE%1   dstq, m0, m1

%if %1 <= 4
    movq              m8, m9
    movq              m9, m10
    movq             m10, m11
    movq             m11, m12
    movq             m12, m13
    movq             m13, m14
    movq             m14, m15
%else
    movdqa            m8, m9
    movdqa            m9, m10
    movdqa           m10, m11
    movdqa           m11, m12
    movdqa           m12, m13
    movdqa           m13, m14
    movdqa           m14, m15
%endif
    add             dstq, dststrideq             ; dst += dststride
    add             srcq, srcstrideq             ; src += srcstride
    add            src2q, 2*MAX_PB_SIZE          ; src += srcstride
    dec          heightd                         ; cmp height
    jnz               .loop                      ; height loop
    RET
%endif
%endmacro

%macro WEIGHTING_FUNCS 2
%if WIN64 || ARCH_X86_32
cglobal hevc_put_uni_w%1_%2, 4, 5, 7, dst, dststride, src, height, denom, wx, ox
    mov             r4d, denomm
%define SHIFT  r4d
%else
cglobal hevc_put_uni_w%1_%2, 6, 6, 7, dst, dststride, src, height, denom, wx, ox
%define SHIFT  denomd
%endif
    lea           SHIFT, [SHIFT+14-%2]          ; shift = 14 - bitd + denom
%if %1 <= 4
    pxor             m1, m1
%endif
    movd             m2, wxm        ; WX
    movd             m4, SHIFT      ; shift
%if %1 <= 4
    punpcklwd        m2, m1
%else
    punpcklwd        m2, m2
%endif
    dec           SHIFT
    movdqu           m5, [pd_1]
    movd             m6, SHIFT
    pshufd           m2, m2, 0
    mov           SHIFT, oxm
    pslld            m5, m6
%if %2 != 8
    shl           SHIFT, %2-8       ; ox << (bitd - 8)
%endif
    movd             m3, SHIFT      ; OX
    pshufd           m3, m3, 0
%if WIN64 || ARCH_X86_32
    mov           SHIFT, heightm
%endif
.loop:
   SIMPLE_LOAD        %1, 10, srcq, m0
%if %1 <= 4
    punpcklwd         m0, m1
    pmaddwd           m0, m2
    paddd             m0, m5
    psrad             m0, m4
    paddd             m0, m3
%else
    pmulhw            m6, m0, m2
    pmullw            m0, m2
    punpckhwd         m1, m0, m6
    punpcklwd         m0, m6
    paddd             m0, m5
    paddd             m1, m5
    psrad             m0, m4
    psrad             m1, m4
    paddd             m0, m3
    paddd             m1, m3
%endif
    packssdw          m0, m1
%if %2 == 8
    packuswb          m0, m0
%else
    CLIPW             m0, [pb_0], [max_pixels_%2]
%endif
    PEL_%2STORE%1   dstq, m0, m1
    add             dstq, dststrideq             ; dst += dststride
    add             srcq, 2*MAX_PB_SIZE          ; src += srcstride
    dec          heightd                         ; cmp height
    jnz               .loop                      ; height loop
    RET

cglobal hevc_put_bi_w%1_%2, 4, 6, 6, dst, dststride, src, src2, height, denom, wx0, wx1, ox
    movifnidn        r5d, denomm
    movd              m3, wx0m         ; WX0
    lea              r5d, [r5d+14-%2]  ; shift = 14 - bitd + denom
    movd              m2, wx1m         ; WX1
    movd              m0, r5d          ; shift
    punpcklwd         m2, m3
    inc              r5d
    movd              m5, r5d          ; shift+1
    pshufd            m2, m2, 0
    mov              r5d, oxm
%if %2 != 8
    shl              r5d, %2-8         ; ox << (bitd - 8)
%endif
    inc              r5d
    movd              m4, r5d          ; offset
    pshufd            m4, m4, 0
%if UNIX64
%define h heightd
%else
    mov              r5d, heightm
%define h r5d
%endif
    pslld             m4, m0

.loop:
   SIMPLE_LOAD        %1, 10, srcq,  m0
   SIMPLE_LOAD        %1, 10, src2q, m1
%if %1 <= 4
    punpcklwd         m0, m1
    pmaddwd           m0, m2
    paddd             m0, m4
    psrad             m0, m5
%else
    SBUTTERFLY        wd, 0, 1, 3
    pmaddwd           m0, m2
    pmaddwd           m1, m2
    paddd             m0, m4
    paddd             m1, m4
    psrad             m0, m5
    psrad             m1, m5
%endif
    packssdw          m0, m1
%if %2 == 8
    packuswb          m0, m0
%else
     CLIPW            m0, [pb_0], [max_pixels_%2]
%endif
    PEL_%2STORE%1   dstq, m0, m1
    add             dstq, dststrideq             ; dst += dststride
    add             srcq, 2*MAX_PB_SIZE          ; src += srcstride
    add            src2q, 2*MAX_PB_SIZE          ; src2 += srcstride
    dec                h                         ; cmp height
    jnz               .loop                      ; height loop
    RET
%endmacro

INIT_XMM sse4                                    ; adds ff_ and _sse4 to function name

WEIGHTING_FUNCS 4, 8
WEIGHTING_FUNCS 6, 8
WEIGHTING_FUNCS 8, 8

WEIGHTING_FUNCS 4, 10
WEIGHTING_FUNCS 6, 10
WEIGHTING_FUNCS 8, 10

WEIGHTING_FUNCS 4, 12
WEIGHTING_FUNCS 6, 12
WEIGHTING_FUNCS 8, 12

HEVC_BI_PEL_PIXELS  4, 8
HEVC_BI_PEL_PIXELS  6, 8
HEVC_BI_PEL_PIXELS  8, 8
HEVC_BI_PEL_PIXELS 12, 8
HEVC_BI_PEL_PIXELS 16, 8

HEVC_BI_PEL_PIXELS 4, 10
HEVC_BI_PEL_PIXELS 6, 10
HEVC_BI_PEL_PIXELS 8, 10

HEVC_BI_PEL_PIXELS 4, 12
HEVC_BI_PEL_PIXELS 6, 12
HEVC_BI_PEL_PIXELS 8, 12

HEVC_PUT_HEVC_EPEL 4,  8
HEVC_PUT_HEVC_EPEL 6,  8
HEVC_PUT_HEVC_EPEL 8,  8
HEVC_PUT_HEVC_EPEL 12, 8
HEVC_PUT_HEVC_EPEL 16, 8


HEVC_PUT_HEVC_EPEL 4, 10
HEVC_PUT_HEVC_EPEL 6, 10
HEVC_PUT_HEVC_EPEL 8, 10

HEVC_PUT_HEVC_EPEL 4, 12
HEVC_PUT_HEVC_EPEL 6, 12
HEVC_PUT_HEVC_EPEL 8, 12

HEVC_PUT_HEVC_EPEL_HV 4,  8
HEVC_PUT_HEVC_EPEL_HV 6,  8
HEVC_PUT_HEVC_EPEL_HV 8,  8
HEVC_PUT_HEVC_EPEL_HV 16, 8

HEVC_PUT_HEVC_EPEL_HV 4, 10
HEVC_PUT_HEVC_EPEL_HV 6, 10
HEVC_PUT_HEVC_EPEL_HV 8, 10

HEVC_PUT_HEVC_EPEL_HV 4, 12
HEVC_PUT_HEVC_EPEL_HV 6, 12
HEVC_PUT_HEVC_EPEL_HV 8, 12

HEVC_PUT_HEVC_QPEL 4,  8
HEVC_PUT_HEVC_QPEL 8,  8
HEVC_PUT_HEVC_QPEL 12, 8
HEVC_PUT_HEVC_QPEL 16, 8

HEVC_PUT_HEVC_QPEL 4, 10
HEVC_PUT_HEVC_QPEL 8, 10

HEVC_PUT_HEVC_QPEL 4, 12
HEVC_PUT_HEVC_QPEL 8, 12

HEVC_PUT_HEVC_QPEL_HV 4, 8
HEVC_PUT_HEVC_QPEL_HV 8, 8

HEVC_PUT_HEVC_QPEL_HV 4, 10
HEVC_PUT_HEVC_QPEL_HV 8, 10

HEVC_PUT_HEVC_QPEL_HV 4, 12
HEVC_PUT_HEVC_QPEL_HV 8, 12

; 8-bit w=16 1-YMM AVX2 bi-prediction kernels
%macro HEVC_BI_QPEL_V16_2ROWS_AVX2 6 ; p0l, p0h, p1l, p1h, p2l, p2h
    vpmaddubsw        m0, m%1, m12
    vpmaddubsw        m1, m%2, m12
    vmovdqu          xm2, [srcq]
    vinserti128       m3, m10, xm2, 1
    vmovdqu         xm10, [srcq + srcstrideq]
    vinserti128       m2, m2, xm10, 1
    vpunpcklbw       m%1, m3, m2
    vpunpckhbw       m%2, m3, m2
    vpmaddubsw        m2, m%3, m13
    vpmaddubsw        m3, m%4, m13
    vpaddw            m0, m0, m2
    vpaddw            m1, m1, m3
    vpmaddubsw        m2, m%5, m14
    vpmaddubsw        m3, m%6, m14
    vpaddw            m0, m0, m2
    vpaddw            m1, m1, m3
    vpmaddubsw        m2, m%1, m15
    vpmaddubsw        m3, m%2, m15
    vpaddw            m0, m0, m2
    vpaddw            m1, m1, m3
    mova             xm2, [src2q +  0]
    vinserti128       m2, m2, [src2q + 2*MAX_PB_SIZE +  0], 1
    mova             xm3, [src2q + 16]
    vinserti128       m3, m3, [src2q + 2*MAX_PB_SIZE + 16], 1
    vpaddsw           m0, m0, m2
    vpaddsw           m1, m1, m3
    vpmulhrsw         m0, m0, m11
    vpmulhrsw         m1, m1, m11
    vpackuswb         m0, m0, m1
    vmovdqu       [dstq], xm0
    vextracti128 [dstq + dststrideq], m0, 1
%endmacro

%macro HEVC_BI_QPEL_V16_1ROW_AVX2 6 ; p0l, p0h, p1l, p1h, p2l, p2h
    vpmaddubsw       xm0, xm%1, xm12
    vpmaddubsw       xm1, xm%2, xm12
    vmovdqu          xm2, [srcq]
    vpunpcklbw       xm3, xm10, xm2
    vpunpckhbw       xm2, xm10, xm2
    vpmaddubsw       xm3, xm3, xm15
    vpmaddubsw       xm2, xm2, xm15
    vpaddw           xm0, xm0, xm3
    vpaddw           xm1, xm1, xm2
    vpmaddubsw       xm2, xm%3, xm13
    vpmaddubsw       xm3, xm%4, xm13
    vpaddw           xm0, xm0, xm2
    vpaddw           xm1, xm1, xm3
    vpmaddubsw       xm2, xm%5, xm14
    vpmaddubsw       xm3, xm%6, xm14
    vpaddw           xm0, xm0, xm2
    vpaddw           xm1, xm1, xm3
    vpaddsw          xm0, xm0, [src2q +  0]
    vpaddsw          xm1, xm1, [src2q + 16]
    vpmulhrsw        xm0, xm0, xm11
    vpmulhrsw        xm1, xm1, xm11
    vpackuswb        xm0, xm0, xm1
    vmovdqu       [dstq], xm0
%endmacro

%macro HEVC_BI_W16_8_AVX2 0
cglobal hevc_put_bi_pel_pixels16_8, 6, 6, 4, dst, dststride, src, srcstride, src2, height
    mova              m3, [pw_bi_8]
    sub          heightd, 2
    jl .tail
ALIGN 16
.loop:
    pmovzxbw          m0, [srcq]
    pmovzxbw          m1, [srcq + srcstrideq]
    psllw             m0, 6
    psllw             m1, 6
    paddsw            m0, [src2q]
    paddsw            m1, [src2q + 2*MAX_PB_SIZE]
    pmulhrsw          m0, m3
    pmulhrsw          m1, m3
    vextracti128     xm2, m0, 1
    packuswb         xm0, xm2
    vextracti128     xm2, m1, 1
    packuswb         xm1, xm2
    movu          [dstq], xm0
    movu [dstq + dststrideq], xm1
    lea             dstq, [dstq + dststrideq*2]
    lea             srcq, [srcq + srcstrideq*2]
    add            src2q, 4*MAX_PB_SIZE
    sub          heightd, 2
    jge .loop
.tail:
    test         heightd, 1
    jz .done
    pmovzxbw          m0, [srcq]
    psllw             m0, 6
    paddsw            m0, [src2q]
    pmulhrsw          m0, m3
    vextracti128     xm2, m0, 1
    packuswb         xm0, xm2
    movu          [dstq], xm0
.done:
    RET

cglobal hevc_put_bi_epel_h16_8, 7, 8, 7, dst, dststride, src, srcstride, src2, height, mx, rfilter
    mova              m6, [pw_bi_8]
    EPEL_FILTER        8, mx, m4, m5, rfilter
    mova              m3, [pb_interleave_eo16]
ALIGN 16
.loop:
    vmovdqu          xm0, [srcq - 1]
    vinserti128       m0, m0, [srcq + 0], 1
    vmovdqu          xm1, [srcq + 1]
    vinserti128       m1, m1, [srcq + 2], 1
    vpmaddubsw        m0, m0, m4
    vpmaddubsw        m1, m1, m5
    vpaddw            m0, m0, m1
    vpermq            m0, m0, 0xD8
    vpshufb           m0, m0, m3
    vpaddsw           m0, m0, [src2q]
    vpmulhrsw         m0, m0, m6
    vextracti128     xm1, m0, 1
    vpackuswb        xm0, xm0, xm1
    vmovdqu       [dstq], xm0
    add             dstq, dststrideq
    add             srcq, srcstrideq
    add            src2q, 2*MAX_PB_SIZE
    dec          heightd
    jnz .loop
    RET

cglobal hevc_put_bi_epel_v16_8, 6, 8, 10, dst, dststride, src, srcstride, src2, height, r3src, my
    movifnidn        myd, mym
    mova              m9, [pw_bi_8]
    sub             srcq, srcstrideq
    EPEL_FILTER        8, my, m7, m8, r3src
    movu             xm0, [srcq]
    movu             xm1, [srcq + srcstrideq]
    movu             xm6, [srcq + srcstrideq*2]
    vinserti128       m2, m0, xm1, 1
    vinserti128       m3, m1, xm6, 1
    vpunpcklbw        m4, m2, m3
    vpunpckhbw        m5, m2, m3
    lea           r3srcq, [srcstrideq*3]
    add             srcq, r3srcq
    sub          heightd, 2
    jl .tail
ALIGN 32
.loop:
    vpmaddubsw        m0, m4, m7
    vpmaddubsw        m1, m5, m7
    vmovdqu          xm2, [srcq]
    vinserti128       m3, m6, xm2, 1
    vmovdqu          xm6, [srcq + srcstrideq]
    vinserti128       m2, m2, xm6, 1
    vpunpcklbw        m4, m3, m2
    vpunpckhbw        m5, m3, m2
    vpmaddubsw        m2, m4, m8
    vpmaddubsw        m3, m5, m8
    vpaddw            m0, m0, m2
    vpaddw            m1, m1, m3
    mova             xm2, [src2q +  0]
    vinserti128       m2, m2, [src2q + 2*MAX_PB_SIZE +  0], 1
    mova             xm3, [src2q + 16]
    vinserti128       m3, m3, [src2q + 2*MAX_PB_SIZE + 16], 1
    vpaddsw           m0, m0, m2
    vpaddsw           m1, m1, m3
    vpmulhrsw         m0, m0, m9
    vpmulhrsw         m1, m1, m9
    vpackuswb         m0, m0, m1
    vmovdqu       [dstq], xm0
    vextracti128 [dstq + dststrideq], m0, 1
    lea             dstq, [dstq + dststrideq*2]
    lea             srcq, [srcq + srcstrideq*2]
    add            src2q, 4*MAX_PB_SIZE
    sub          heightd, 2
    jge .loop
.tail:
    test         heightd, 1
    jz .done
    vmovdqu          xm2, [srcq]
    vpunpcklbw       xm3, xm6, xm2
    vpunpckhbw       xm2, xm6, xm2
    vpmaddubsw       xm0, xm4, xm7
    vpmaddubsw       xm1, xm5, xm7
    vpmaddubsw       xm3, xm3, xm8
    vpmaddubsw       xm2, xm2, xm8
    vpaddw           xm0, xm0, xm3
    vpaddw           xm1, xm1, xm2
    vpaddsw          xm0, xm0, [src2q +  0]
    vpaddsw          xm1, xm1, [src2q + 16]
    vpmulhrsw        xm0, xm0, xm9
    vpmulhrsw        xm1, xm1, xm9
    vpackuswb        xm0, xm0, xm1
    vmovdqu       [dstq], xm0
.done:
    RET

cglobal hevc_put_bi_epel_hv16_8, 8, 9, 16, dst, dststride, src, srcstride, src2, height, mx, my, r3src
    sub             srcq, srcstrideq
    EPEL_HV_FILTER     8
    mova              m8, [pw_bi_8]
    mova              m9, [pb_interleave_eo16]
    vmovdqu          xm0, [srcq - 1]
    vinserti128       m0, m0, [srcq + 0], 1
    vmovdqu          xm1, [srcq + 1]
    vinserti128       m1, m1, [srcq + 2], 1
    vpmaddubsw        m0, m0, m14
    vpmaddubsw        m1, m1, m15
    vpaddw            m4, m0, m1
    add             srcq, srcstrideq
    vmovdqu          xm0, [srcq - 1]
    vinserti128       m0, m0, [srcq + 0], 1
    vmovdqu          xm1, [srcq + 1]
    vinserti128       m1, m1, [srcq + 2], 1
    vpmaddubsw        m0, m0, m14
    vpmaddubsw        m1, m1, m15
    vpaddw            m5, m0, m1
    add             srcq, srcstrideq
    vmovdqu          xm0, [srcq - 1]
    vinserti128       m0, m0, [srcq + 0], 1
    vmovdqu          xm1, [srcq + 1]
    vinserti128       m1, m1, [srcq + 2], 1
    vpmaddubsw        m0, m0, m14
    vpmaddubsw        m1, m1, m15
    vpaddw            m6, m0, m1
    add             srcq, srcstrideq
ALIGN 32
.loop:
    vmovdqu          xm0, [srcq - 1]
    vinserti128       m0, m0, [srcq + 0], 1
    vmovdqu          xm1, [srcq + 1]
    vinserti128       m1, m1, [srcq + 2], 1
    vpmaddubsw        m0, m0, m14
    vpmaddubsw        m1, m1, m15
    vpaddw            m7, m0, m1
    punpcklwd         m0, m4, m5
    punpcklwd         m2, m6, m7
    punpckhwd         m1, m4, m5
    punpckhwd         m3, m6, m7
    pmaddwd           m0, m12
    pmaddwd           m2, m13
    paddd             m0, m2
    psrad             m0, 6
    pmaddwd           m1, m12
    pmaddwd           m3, m13
    paddd             m1, m3
    psrad             m1, 6
    packssdw          m0, m1
    vpermq            m0, m0, 0xD8
    vpshufb           m0, m0, m9
    vpaddsw           m0, m0, [src2q]
    vpmulhrsw         m0, m0, m8
    vextracti128     xm1, m0, 1
    vpackuswb        xm0, xm0, xm1
    vmovdqu       [dstq], xm0
    mova              m4, m5
    mova              m5, m6
    mova              m6, m7
    add             dstq, dststrideq
    add             srcq, srcstrideq
    add            src2q, 2*MAX_PB_SIZE
    dec          heightd
    jnz .loop
    RET

cglobal hevc_put_bi_qpel_h16_8, 7, 8, 10, dst, dststride, src, srcstride, src2, height, mx, rfilter
    lea         rfilterq, [hevc_qpel_filters_avx2_8]
    sub              mxq, 1
    shl              mxq, 7
    mova              m4, [rfilterq + mxq +  0]
    mova              m5, [rfilterq + mxq + 32]
    mova              m6, [rfilterq + mxq + 64]
    mova              m7, [rfilterq + mxq + 96]
    mova              m8, [pw_bi_8]
    mova              m9, [pb_interleave_eo16]
ALIGN 16
.loop:
    vmovdqu          xm0, [srcq - 3]
    vinserti128       m0, m0, [srcq - 2], 1
    vpmaddubsw        m0, m0, m4
    vmovdqu          xm1, [srcq - 1]
    vinserti128       m1, m1, [srcq + 0], 1
    vpmaddubsw        m1, m1, m5
    vpaddw            m0, m0, m1
    vmovdqu          xm2, [srcq + 1]
    vinserti128       m2, m2, [srcq + 2], 1
    vpmaddubsw        m2, m2, m6
    vmovdqu          xm3, [srcq + 3]
    vinserti128       m3, m3, [srcq + 4], 1
    vpmaddubsw        m3, m3, m7
    vpaddw            m2, m2, m3
    vpaddw            m0, m0, m2
    vpermq            m0, m0, 0xD8
    vpshufb           m0, m0, m9
    vpaddsw           m0, m0, [src2q]
    vpmulhrsw         m0, m0, m8
    vextracti128     xm1, m0, 1
    vpackuswb        xm0, xm0, xm1
    vmovdqu       [dstq], xm0
    add             dstq, dststrideq
    add             srcq, srcstrideq
    add            src2q, 2*MAX_PB_SIZE
    dec          heightd
    jnz .loop
    RET

cglobal hevc_put_bi_qpel_v16_8, 6, 9, 16, dst, dststride, src, srcstride, src2, height, r3src, my, rfilter
    movifnidn        myd, mym
    QPEL_FILTER        8, my
    mova             m11, [pw_bi_8]
    lea           r3srcq, [srcstrideq*3]
    sub             srcq, r3srcq
    vmovdqu          xm0, [srcq]
    vmovdqu          xm1, [srcq + srcstrideq]
    vmovdqu          xm2, [srcq + srcstrideq*2]
    vmovdqu          xm3, [srcq + r3srcq]
    vinserti128       m0, m0, xm1, 1
    vinserti128       m1, m1, xm2, 1
    vpunpcklbw        m4, m0, m1
    vpunpckhbw        m5, m0, m1
    lea             srcq, [srcq + srcstrideq*4]
    vmovdqu          xm0, [srcq]
    vinserti128       m2, m2, xm3, 1
    vinserti128       m3, m3, xm0, 1
    vpunpcklbw        m6, m2, m3
    vpunpckhbw        m7, m2, m3
    vmovdqu          xm1, [srcq + srcstrideq]
    vmovdqu         xm10, [srcq + srcstrideq*2]
    vinserti128       m0, m0, xm1, 1
    vinserti128       m1, m1, xm10, 1
    vpunpcklbw        m8, m0, m1
    vpunpckhbw        m9, m0, m1
    add             srcq, r3srcq
    sub          heightd, 6
    jl .tail
ALIGN 32
.loop:
    HEVC_BI_QPEL_V16_2ROWS_AVX2 4, 5, 6, 7, 8, 9
    lea             srcq, [srcq + srcstrideq*2]
    lea             dstq, [dstq + dststrideq*2]
    add            src2q, 4*MAX_PB_SIZE
    HEVC_BI_QPEL_V16_2ROWS_AVX2 6, 7, 8, 9, 4, 5
    lea             srcq, [srcq + srcstrideq*2]
    lea             dstq, [dstq + dststrideq*2]
    add            src2q, 4*MAX_PB_SIZE
    HEVC_BI_QPEL_V16_2ROWS_AVX2 8, 9, 4, 5, 6, 7
    lea             srcq, [srcq + srcstrideq*2]
    lea             dstq, [dstq + dststrideq*2]
    add            src2q, 4*MAX_PB_SIZE
    sub          heightd, 6
    jge .loop
.tail:
    add          heightd, 6
    jz .done
    cmp          heightd, 2
    jl .tail1_0
    HEVC_BI_QPEL_V16_2ROWS_AVX2 4, 5, 6, 7, 8, 9
    lea             srcq, [srcq + srcstrideq*2]
    lea             dstq, [dstq + dststrideq*2]
    add            src2q, 4*MAX_PB_SIZE
    sub          heightd, 2
    jz .done
    cmp          heightd, 2
    jl .tail1_1
    HEVC_BI_QPEL_V16_2ROWS_AVX2 6, 7, 8, 9, 4, 5
    lea             srcq, [srcq + srcstrideq*2]
    lea             dstq, [dstq + dststrideq*2]
    add            src2q, 4*MAX_PB_SIZE
    sub          heightd, 2
    jz .done
    HEVC_BI_QPEL_V16_1ROW_AVX2  8, 9, 4, 5, 6, 7
    RET
.tail1_0:
    HEVC_BI_QPEL_V16_1ROW_AVX2  4, 5, 6, 7, 8, 9
    RET
.tail1_1:
    HEVC_BI_QPEL_V16_1ROW_AVX2  6, 7, 8, 9, 4, 5
.done:
    RET
%endmacro

%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2  ; adds ff_ and _avx2 to function name & enables 256b registers : m0 for 256b, xm0 for 128b. cpuflag(avx2) = 1 / notcpuflag(avx) = 0

HEVC_BI_W16_8_AVX2

HEVC_BI_PEL_PIXELS 32, 8
HEVC_BI_PEL_PIXELS 16, 10
HEVC_BI_PEL_PIXELS 16, 12

HEVC_PUT_HEVC_EPEL 32, 8
HEVC_PUT_HEVC_EPEL 16, 10
HEVC_PUT_HEVC_EPEL 16, 12

HEVC_PUT_HEVC_EPEL_HV 16, 10
HEVC_PUT_HEVC_EPEL_HV 16, 12
HEVC_PUT_HEVC_EPEL_HV 32, 8

HEVC_PUT_HEVC_QPEL 32, 8

HEVC_PUT_HEVC_QPEL 16, 10
HEVC_PUT_HEVC_QPEL 16, 12

HEVC_PUT_BI_QPEL_HV_8_AVX2 16
HEVC_PUT_BI_QPEL_HV_8_AVX2 32
HEVC_PUT_BI_QPEL_HV_8_AVX2 48
HEVC_PUT_BI_QPEL_HV_8_AVX2 64
HEVC_PUT_HEVC_QPEL_HV 16, 10
HEVC_PUT_HEVC_QPEL_HV 16, 12

;-----------------------------------------------------------------------------
; AVX2 10-bit & 12-bit Weighted Prediction (16 pixels/row in YMM)
;-----------------------------------------------------------------------------
%macro WEIGHTING_FUNCS_16_AVX2 1 ; bitd (10 or 12)
cglobal hevc_put_uni_w16_%1, 4, 6, 9, dst, dststride, src, height, denom, wx, ox
    movifnidn        r4d, denomm
    lea              r4d, [r4d + 14 - %1]       ; shift = 14 - bitd + denom
    vmovd            xm2, wxm
    vpbroadcastw      m2, xm2                   ; WX
    vmovd            xm4, r4d                   ; shift
    dec              r4d
    vmovd            xm6, r4d                   ; shift - 1
    vpbroadcastd      m5, [pd_1]
    vpslld            m5, m5, xm6               ; 1 << (shift - 1)
    mov              r4d, oxm
    shl              r4d, %1 - 8                ; ox << (bitd - 8)
    vmovd            xm3, r4d
    vpbroadcastd      m3, xm3                   ; OX
    vpxor             m7, m7, m7
    vmovdqa           m8, [max_pixels_%1]
.loop:
    vmovdqu           m0, [srcq]
    vpmulhw           m6, m0, m2
    vpmullw           m0, m0, m2
    vpunpckhwd        m1, m0, m6
    vpunpcklwd        m0, m0, m6
    vpaddd            m0, m0, m5
    vpaddd            m1, m1, m5
    vpsrad            m0, m0, xm4
    vpsrad            m1, m1, xm4
    vpaddd            m0, m0, m3
    vpaddd            m1, m1, m3
    vpackssdw         m0, m0, m1
    vpmaxsw           m0, m0, m7
    vpminsw           m0, m0, m8
    vmovdqu       [dstq], m0
    add             dstq, dststrideq
    add             srcq, 2*MAX_PB_SIZE
    dec          heightd
    jnz            .loop
    RET

cglobal hevc_put_bi_w16_%1, 4, 6, 8, dst, dststride, src, src2, height, denom, wx0, wx1, ox
    movifnidn        r5d, denomm
    vmovd            xm3, wx0m                  ; WX0
    lea              r5d, [r5d + 14 - %1]       ; shift = 14 - bitd + denom
    vmovd            xm2, wx1m                  ; WX1
    vmovd            xm0, r5d                   ; shift
    vpunpcklwd       xm2, xm2, xm3              ; [WX1, WX0]
    vpbroadcastd      m2, xm2
    inc              r5d
    vmovd            xm5, r5d                   ; shift + 1
    mov              r5d, oxm
    shl              r5d, %1 - 8                ; ox << (bitd - 8)
    inc              r5d
    vmovd            xm4, r5d
    vpbroadcastd      m4, xm4
    vpslld            m4, m4, xm0               ; offset = ((ox<<(bd-8)) + 1) << shift
    movifnidn        r4d, heightm
    vpxor             m6, m6, m6
    vmovdqa           m7, [max_pixels_%1]
.loop:
    vmovdqu           m0, [srcq]
    vmovdqu           m1, [src2q]
    vpunpckhwd        m3, m0, m1
    vpunpcklwd        m0, m0, m1
    vpmaddwd          m0, m0, m2
    vpmaddwd          m3, m3, m2
    vpaddd            m0, m0, m4
    vpaddd            m3, m3, m4
    vpsrad            m0, m0, xm5
    vpsrad            m3, m3, xm5
    vpackssdw         m0, m0, m3
    vpmaxsw           m0, m0, m6
    vpminsw           m0, m0, m7
    vmovdqu       [dstq], m0
    add             dstq, dststrideq
    add             srcq, 2*MAX_PB_SIZE
    add            src2q, 2*MAX_PB_SIZE
    dec              r4d
    jnz            .loop
    RET
%endmacro

WEIGHTING_FUNCS_16_AVX2 10
WEIGHTING_FUNCS_16_AVX2 12

;-----------------------------------------------------------------------------
; 2-Row-Parallel AVX2 Small-Width (w=8) 10-bit & 12-bit HEVC MC
; Packs row y (low 128b) + row y+1 (high 128b) in each YMM -> 2x throughput!
;-----------------------------------------------------------------------------
%macro STORE_2ROWS_8_HBD 5 ; mode (0=put,1=uni,2=bi), bd, m_zero, m_max, m_round
%if %1 == 0
    vmovdqu       [dstq], xm0
    vextracti128  [dstq + 2*MAX_PB_SIZE], m0, 1
%elif %1 == 1
    vpmulhrsw      m0, m0, %5
    vpmaxsw        m0, m0, %3
    vpminsw        m0, m0, %4
    vmovdqu       [dstq], xm0
    vextracti128  [dstq + dststrideq], m0, 1
%else
    vmovdqu       xm1, [src2q]
    vinserti128    m1, m1, [src2q + 2*MAX_PB_SIZE], 1
    vpaddsw        m0, m0, m1
    vpmulhrsw      m0, m0, %5
    vpmaxsw        m0, m0, %3
    vpminsw        m0, m0, %4
    vmovdqu       [dstq], xm0
    vextracti128  [dstq + dststrideq], m0, 1
%endif
%endmacro

%macro STORE_1ROW_8_HBD 5 ; mode (0=put,1=uni,2=bi), bd, xm_zero, xm_max, xm_round
%if %1 == 0
    vmovdqu       [dstq], xm0
%elif %1 == 1
    vpmulhrsw     xm0, xm0, %5
    vpmaxsw       xm0, xm0, %3
    vpminsw       xm0, xm0, %4
    vmovdqu       [dstq], xm0
%else
    vpaddsw       xm0, xm0, [src2q]
    vpmulhrsw     xm0, xm0, %5
    vpmaxsw       xm0, xm0, %3
    vpminsw       xm0, xm0, %4
    vmovdqu       [dstq], xm0
%endif
%endmacro

%macro ADVANCE_2ROWS_8_HBD 1 ; mode (0=put,1=uni,2=bi)
%if %1 == 0
    add          dstq, 4*MAX_PB_SIZE
%else
    lea          dstq, [dstq + dststrideq*2]
%endif
    lea          srcq, [srcq + srcstrideq*2]
%if %1 == 2
    add         src2q, 4*MAX_PB_SIZE
%endif
%endmacro

%macro PEL_PIXELS8_HBD_AVX2 1 ; bd (10 or 12)
cglobal hevc_put_pel_pixels8_%1, 4, 4, 2, dst, src, srcstride, height
    sub       heightd, 2
    jl .tail
.loop:
    vmovdqu       xm0, [srcq]
    vinserti128    m0, m0, [srcq + srcstrideq], 1
    vpsllw         m0, m0, 14 - %1
    vmovdqu    [dstq], xm0
    vextracti128 [dstq + 2*MAX_PB_SIZE], m0, 1
    add          dstq, 4*MAX_PB_SIZE
    lea          srcq, [srcq + srcstrideq*2]
    sub       heightd, 2
    jge .loop
.tail:
    test      heightd, 1
    jz .done
    vmovdqu       xm0, [srcq]
    vpsllw        xm0, xm0, 14 - %1
    vmovdqu    [dstq], xm0
.done:
    RET

cglobal hevc_put_uni_pel_pixels8_%1, 5, 5, 2, dst, dststride, src, srcstride, height
    sub       heightd, 2
    jl .tail
.loop:
    vmovdqu       xm0, [srcq]
    vmovdqu       xm1, [srcq + srcstrideq]
    vmovdqu    [dstq], xm0
    vmovdqu [dstq + dststrideq], xm1
    lea          dstq, [dstq + dststrideq*2]
    lea          srcq, [srcq + srcstrideq*2]
    sub       heightd, 2
    jge .loop
.tail:
    test      heightd, 1
    jz .done
    vmovdqu       xm0, [srcq]
    vmovdqu    [dstq], xm0
.done:
    RET

cglobal hevc_put_bi_pel_pixels8_%1, 6, 6, 5, dst, dststride, src, srcstride, src2, height
    vpxor          m2, m2, m2
    vmovdqa        m3, [max_pixels_%1]
    vmovdqa        m4, [pw_bi_%1]
    sub       heightd, 2
    jl .tail
.loop:
    vmovdqu       xm0, [srcq]
    vinserti128    m0, m0, [srcq + srcstrideq], 1
    vpsllw         m0, m0, 14 - %1
    STORE_2ROWS_8_HBD 2, %1, m2, m3, m4
    ADVANCE_2ROWS_8_HBD 2
    sub       heightd, 2
    jge .loop
.tail:
    test      heightd, 1
    jz .done
    vmovdqu       xm0, [srcq]
    vpsllw        xm0, xm0, 14 - %1
    STORE_1ROW_8_HBD 2, %1, xm2, xm3, xm4
.done:
    RET
%endmacro

; 2-row horizontal EPEL helper (result in %3, even/odd packed in-lane)
%macro EPEL_H8_2ROWS_EO_HBD 5 ; bd, f01, f23, dst_m, src_ptr
    vmovdqu       xm0, [%5 - 2]
    vinserti128    m0, m0, [%5 + srcstrideq - 2], 1
    vmovdqu       xm1, [%5 + 0]
    vinserti128    m1, m1, [%5 + srcstrideq + 0], 1
    vmovdqu       xm2, [%5 + 2]
    vinserti128    m2, m2, [%5 + srcstrideq + 2], 1
    vmovdqu       xm3, [%5 + 4]
    vinserti128    m3, m3, [%5 + srcstrideq + 4], 1
    vpmaddwd       m0, m0, %2
    vpmaddwd       m1, m1, %2
    vpmaddwd       m2, m2, %3
    vpmaddwd       m3, m3, %3
    vpaddd         m0, m0, m2
    vpaddd         m1, m1, m3
    vpsrad         m0, m0, %1 - 8
    vpsrad         m1, m1, %1 - 8
    vpackssdw      %4, m0, m1
%endmacro

%macro EPEL_H8_1ROW_EO_HBD 5 ; bd, f01_x, f23_x, dst_xm, src_ptr
    vpmaddwd      xm0, %2, [%5 - 2]
    vpmaddwd      xm1, %2, [%5 + 0]
    vpmaddwd      xm2, %3, [%5 + 2]
    vpmaddwd      xm3, %3, [%5 + 4]
    vpaddd        xm0, xm0, xm2
    vpaddd        xm1, xm1, xm3
    vpsrad        xm0, xm0, %1 - 8
    vpsrad        xm1, xm1, %1 - 8
    vpackssdw      %4, xm0, xm1
%endmacro

%macro EPEL_H8_HBD_AVX2 2 ; mode (0=put,1=uni,2=bi), bd
%if %1 == 0
cglobal hevc_put_epel_h8_%2, 5, 6, 7, dst, src, srcstride, height, mx, rfilter
%elif %1 == 1
cglobal hevc_put_uni_epel_h8_%2, 6, 7, 10, dst, dststride, src, srcstride, height, mx, rfilter
%else
cglobal hevc_put_bi_epel_h8_%2, 7, 8, 10, dst, dststride, src, srcstride, src2, height, mx, rfilter
%endif
    EPEL_FILTER    %2, mx, m4, m5, rfilter
    vmovdqa        m6, [pb_interleave_eo16]
%if %1 == 1
    vpxor          m7, m7, m7
    vmovdqa        m8, [max_pixels_%2]
    vmovdqa        m9, [pw_%2]
%elif %1 == 2
    vpxor          m7, m7, m7
    vmovdqa        m8, [max_pixels_%2]
    vmovdqa        m9, [pw_bi_%2]
%endif
    sub       heightd, 2
    jl .tail
.loop:
    EPEL_H8_2ROWS_EO_HBD %2, m4, m5, m0, srcq
    vpshufb        m0, m0, m6
    STORE_2ROWS_8_HBD %1, %2, m7, m8, m9
    ADVANCE_2ROWS_8_HBD %1
    sub       heightd, 2
    jge .loop
.tail:
    test      heightd, 1
    jz .done
    EPEL_H8_1ROW_EO_HBD %2, xm4, xm5, xm0, srcq
    vpshufb       xm0, xm0, xm6
    STORE_1ROW_8_HBD %1, %2, xm7, xm8, xm9
.done:
    RET
%endmacro

%macro EPEL_V8_HBD_AVX2 2 ; mode (0=put,1=uni,2=bi), bd
%if %1 == 0
cglobal hevc_put_epel_v8_%2, 4, 7, 11, dst, src, srcstride, height, r3src, my, rfilter
%elif %1 == 1
cglobal hevc_put_uni_epel_v8_%2, 5, 8, 14, dst, dststride, src, srcstride, height, r3src, my, rfilter
%else
cglobal hevc_put_bi_epel_v8_%2, 6, 9, 14, dst, dststride, src, srcstride, src2, height, r3src, my, rfilter
%endif
    movifnidn     myd, mym
    EPEL_FILTER    %2, my, m9, m10, rfilter
%if %1 == 1
    vpxor         m11, m11, m11
    vmovdqa       m12, [max_pixels_%2]
    vmovdqa       m13, [pw_%2]
%elif %1 == 2
    vpxor         m11, m11, m11
    vmovdqa       m12, [max_pixels_%2]
    vmovdqa       m13, [pw_bi_%2]
%endif
    sub          srcq, srcstrideq
    vmovdqu       xm0, [srcq]
    vmovdqu       xm1, [srcq + srcstrideq]
    vmovdqu       xm8, [srcq + srcstrideq*2]
    lea        r3srcq, [srcstrideq*3]
    add          srcq, r3srcq
    vinserti128    m0, m0, xm1, 1
    vinserti128    m1, m1, xm8, 1
    vpunpcklwd     m4, m0, m1
    vpunpckhwd     m5, m0, m1
    sub       heightd, 2
    jl .tail
.loop:
    vmovdqu       xm2, [srcq]
    vinserti128    m0, m8, xm2, 1
    vmovdqu       xm8, [srcq + srcstrideq]
    vinserti128    m1, m2, xm8, 1
    vpunpcklwd     m6, m0, m1
    vpunpckhwd     m7, m0, m1
    vpmaddwd       m0, m4, m9
    vpmaddwd       m1, m5, m9
    vpmaddwd       m2, m6, m10
    vpmaddwd       m3, m7, m10
    vpaddd         m0, m0, m2
    vpaddd         m1, m1, m3
    vpsrad         m0, m0, %2 - 8
    vpsrad         m1, m1, %2 - 8
    vpackssdw      m0, m0, m1
    vmovdqa        m4, m6
    vmovdqa        m5, m7
    STORE_2ROWS_8_HBD %1, %2, m11, m12, m13
    ADVANCE_2ROWS_8_HBD %1
    sub       heightd, 2
    jge .loop
.tail:
    test      heightd, 1
    jz .done
    vmovdqu       xm2, [srcq]
    vpunpcklwd    xm6, xm8, xm2
    vpunpckhwd    xm7, xm8, xm2
    vpmaddwd      xm0, xm4, xm9
    vpmaddwd      xm1, xm5, xm9
    vpmaddwd      xm2, xm6, xm10
    vpmaddwd      xm3, xm7, xm10
    vpaddd        xm0, xm0, xm2
    vpaddd        xm1, xm1, xm3
    vpsrad        xm0, xm0, %2 - 8
    vpsrad        xm1, xm1, %2 - 8
    vpackssdw     xm0, xm0, xm1
    STORE_1ROW_8_HBD %1, %2, xm11, xm12, xm13
.done:
    RET
%endmacro

%macro EPEL_HV8_HBD_AVX2 2 ; mode (0=put,1=uni,2=bi), bd
%if %1 == 0
cglobal hevc_put_epel_hv8_%2, 6, 7, 16, dst, src, srcstride, height, mx, my, r3src
%elif %1 == 1
cglobal hevc_put_uni_epel_hv8_%2, 7, 8, 16, dst, dststride, src, srcstride, height, mx, my, r3src
%else
cglobal hevc_put_bi_epel_hv8_%2, 8, 9, 16, dst, dststride, src, srcstride, src2, height, mx, my, r3src
%endif
    sub          srcq, srcstrideq
    EPEL_HV_FILTER %2
%if %1 == 1
    vpxor          m9, m9, m9
    vmovdqa       m10, [max_pixels_%2]
    vmovdqa       m11, [pw_%2]
%elif %1 == 2
    vpxor          m9, m9, m9
    vmovdqa       m10, [max_pixels_%2]
    vmovdqa       m11, [pw_bi_%2]
%endif
    ; Preload 3 horizontal rows (-1, 0, +1)
    EPEL_H8_2ROWS_EO_HBD %2, m14, m15, m6, srcq
    lea          srcq, [srcq + srcstrideq*2]
    EPEL_H8_1ROW_EO_HBD  %2, xm14, xm15, xm8, srcq
    add          srcq, srcstrideq
    vextracti128  xm1, m6, 1                    ; h_0
    vinserti128    m1, m1, xm8, 1               ; [h_0 | h_1]
    vpunpcklwd     m4, m6, m1                   ; [(h_-1, h_0) | (h_0, h_1)] lo
    vpunpckhwd     m5, m6, m1                   ; [(h_-1, h_0) | (h_0, h_1)] hi
    sub       heightd, 2
    jl .tail
.loop:
    EPEL_H8_2ROWS_EO_HBD %2, m14, m15, m2, srcq ; [h_{y+2} | h_{y+3}]
    vinserti128    m0, m8, xm2, 1               ; [h_{y+1} | h_{y+2}]
    vextracti128  xm8, m2, 1                    ; h_{y+3}
    vpunpcklwd     m6, m0, m2
    vpunpckhwd     m7, m0, m2
    vpmaddwd       m0, m4, m12
    vpmaddwd       m1, m5, m12
    vpmaddwd       m2, m6, m13
    vpmaddwd       m3, m7, m13
    vpaddd         m0, m0, m2
    vpaddd         m1, m1, m3
    vpsrad         m0, m0, 6
    vpsrad         m1, m1, 6
    vpackssdw      m0, m0, m1
    vpshufb        m0, m0, [pb_interleave_eo16]
    vmovdqa        m4, m6
    vmovdqa        m5, m7
    STORE_2ROWS_8_HBD %1, %2, m9, m10, m11
    ADVANCE_2ROWS_8_HBD %1
    sub       heightd, 2
    jge .loop
.tail:
    test      heightd, 1
    jz .done
    EPEL_H8_1ROW_EO_HBD %2, xm14, xm15, xm2, srcq
    vpunpcklwd    xm6, xm8, xm2
    vpunpckhwd    xm7, xm8, xm2
    vpmaddwd      xm0, xm4, xm12
    vpmaddwd      xm1, xm5, xm12
    vpmaddwd      xm2, xm6, xm13
    vpmaddwd      xm3, xm7, xm13
    vpaddd        xm0, xm0, xm2
    vpaddd        xm1, xm1, xm3
    vpsrad        xm0, xm0, 6
    vpsrad        xm1, xm1, 6
    vpackssdw     xm0, xm0, xm1
    vpshufb       xm0, xm0, [pb_interleave_eo16]
    STORE_1ROW_8_HBD %1, %2, xm9, xm10, xm11
.done:
    RET
%endmacro

; 2-row horizontal QPEL helper (result in %3, clobbers m0..m3; filter base in %2)
%macro QPEL_H8_2ROWS_EO_HBD 4 ; bd, filter_ptr, dst_m, src_ptr
    vmovdqu       xm0, [%4 - 6]
    vinserti128    m0, m0, [%4 + srcstrideq - 6], 1
    vmovdqu       xm1, [%4 - 4]
    vinserti128    m1, m1, [%4 + srcstrideq - 4], 1
    vpmaddwd       m0, m0, [%2 + 0*32]
    vpmaddwd       m1, m1, [%2 + 0*32]
    vmovdqu       xm2, [%4 - 2]
    vinserti128    m2, m2, [%4 + srcstrideq - 2], 1
    vmovdqu       xm3, [%4 + 0]
    vinserti128    m3, m3, [%4 + srcstrideq + 0], 1
    vpmaddwd       m2, m2, [%2 + 1*32]
    vpmaddwd       m3, m3, [%2 + 1*32]
    vpaddd         m0, m0, m2
    vpaddd         m1, m1, m3
    vmovdqu       xm2, [%4 + 2]
    vinserti128    m2, m2, [%4 + srcstrideq + 2], 1
    vmovdqu       xm3, [%4 + 4]
    vinserti128    m3, m3, [%4 + srcstrideq + 4], 1
    vpmaddwd       m2, m2, [%2 + 2*32]
    vpmaddwd       m3, m3, [%2 + 2*32]
    vpaddd         m0, m0, m2
    vpaddd         m1, m1, m3
    vmovdqu       xm2, [%4 + 6]
    vinserti128    m2, m2, [%4 + srcstrideq + 6], 1
    vmovdqu       xm3, [%4 + 8]
    vinserti128    m3, m3, [%4 + srcstrideq + 8], 1
    vpmaddwd       m2, m2, [%2 + 3*32]
    vpmaddwd       m3, m3, [%2 + 3*32]
    vpaddd         m0, m0, m2
    vpaddd         m1, m1, m3
    vpsrad         m0, m0, %1 - 8
    vpsrad         m1, m1, %1 - 8
    vpackssdw      %3, m0, m1
%endmacro

%macro QPEL_H8_1ROW_EO_HBD 4 ; bd, filter_ptr, dst_xm, src_ptr
    vmovdqa       xm2, [%2 + 0*32]
    vpmaddwd      xm0, xm2, [%4 - 6]
    vpmaddwd      xm1, xm2, [%4 - 4]
    vmovdqa       xm3, [%2 + 1*32]
    vpmaddwd      xm2, xm3, [%4 - 2]
    vpmaddwd      xm3, xm3, [%4 + 0]
    vpaddd        xm0, xm0, xm2
    vpaddd        xm1, xm1, xm3
    vmovdqa       xm3, [%2 + 2*32]
    vpmaddwd      xm2, xm3, [%4 + 2]
    vpmaddwd      xm3, xm3, [%4 + 4]
    vpaddd        xm0, xm0, xm2
    vpaddd        xm1, xm1, xm3
    vmovdqa       xm3, [%2 + 3*32]
    vpmaddwd      xm2, xm3, [%4 + 6]
    vpmaddwd      xm3, xm3, [%4 + 8]
    vpaddd        xm0, xm0, xm2
    vpaddd        xm1, xm1, xm3
    vpsrad        xm0, xm0, %1 - 8
    vpsrad        xm1, xm1, %1 - 8
    vpackssdw      %3, xm0, xm1
%endmacro

%macro QPEL_H8_HBD_AVX2 2 ; mode (0=put,1=uni,2=bi), bd
%if %1 == 0
cglobal hevc_put_qpel_h8_%2, 5, 6, 5, dst, src, srcstride, height, mx, rfilter
%elif %1 == 1
cglobal hevc_put_uni_qpel_h8_%2, 6, 7, 8, dst, dststride, src, srcstride, height, mx, rfilter
%else
cglobal hevc_put_bi_qpel_h8_%2, 7, 8, 8, dst, dststride, src, srcstride, src2, height, mx, rfilter
%endif
    lea      rfilterq, [hevc_qpel_filters_avx2_%2]
    sub           mxq, 1
    shl           mxq, 7
    add      rfilterq, mxq
    vmovdqa        m4, [pb_interleave_eo16]
%if %1 == 1
    vpxor          m5, m5, m5
    vmovdqa        m6, [max_pixels_%2]
    vmovdqa        m7, [pw_%2]
%elif %1 == 2
    vpxor          m5, m5, m5
    vmovdqa        m6, [max_pixels_%2]
    vmovdqa        m7, [pw_bi_%2]
%endif
    sub       heightd, 2
    jl .tail
.loop:
    QPEL_H8_2ROWS_EO_HBD %2, rfilterq, m0, srcq
    vpshufb        m0, m0, m4
    STORE_2ROWS_8_HBD %1, %2, m5, m6, m7
    ADVANCE_2ROWS_8_HBD %1
    sub       heightd, 2
    jge .loop
.tail:
    test      heightd, 1
    jz .done
    QPEL_H8_1ROW_EO_HBD %2, rfilterq, xm0, srcq
    vpshufb       xm0, xm0, xm4
    STORE_1ROW_8_HBD %1, %2, xm5, xm6, xm7
.done:
    RET
%endmacro

%macro QPEL_V8_2ROWS_STEP_HBD 8 ; mode, bd, p0l, p0h, p1l, p1h, p2l, p2h
    vpmaddwd       m0, m%3, [rfilterq + 0*32]
    vpmaddwd       m1, m%4, [rfilterq + 0*32]
    vmovdqu       xm2, [srcq]
    vinserti128    m3, m10, xm2, 1
    vmovdqu      xm10, [srcq + srcstrideq]
    vinserti128    m2, m2, xm10, 1
    vpunpcklwd    m%3, m3, m2
    vpunpckhwd    m%4, m3, m2
    vpmaddwd       m2, m%5, [rfilterq + 1*32]
    vpmaddwd       m3, m%6, [rfilterq + 1*32]
    vpaddd         m0, m0, m2
    vpaddd         m1, m1, m3
    vpmaddwd       m2, m%7, [rfilterq + 2*32]
    vpmaddwd       m3, m%8, [rfilterq + 2*32]
    vpaddd         m0, m0, m2
    vpaddd         m1, m1, m3
    vpmaddwd       m2, m%3, [rfilterq + 3*32]
    vpmaddwd       m3, m%4, [rfilterq + 3*32]
    vpaddd         m0, m0, m2
    vpaddd         m1, m1, m3
    vpsrad         m0, m0, %2 - 8
    vpsrad         m1, m1, %2 - 8
    vpackssdw      m0, m0, m1
    STORE_2ROWS_8_HBD %1, %2, m11, m12, m13
    ADVANCE_2ROWS_8_HBD %1
%endmacro

%macro QPEL_V8_1ROW_STEP_HBD 8 ; mode, bd, p0l, p0h, p1l, p1h, p2l, p2h
    vpmaddwd      xm0, xm%3, [rfilterq + 0*32]
    vpmaddwd      xm1, xm%4, [rfilterq + 0*32]
    vmovdqu       xm2, [srcq]
    vpunpcklwd    xm3, xm10, xm2
    vpunpckhwd    xm2, xm10, xm2
    vpmaddwd      xm3, xm3, [rfilterq + 3*32]
    vpmaddwd      xm2, xm2, [rfilterq + 3*32]
    vpaddd        xm0, xm0, xm3
    vpaddd        xm1, xm1, xm2
    vpmaddwd      xm2, xm%5, [rfilterq + 1*32]
    vpmaddwd      xm3, xm%6, [rfilterq + 1*32]
    vpaddd        xm0, xm0, xm2
    vpaddd        xm1, xm1, xm3
    vpmaddwd      xm2, xm%7, [rfilterq + 2*32]
    vpmaddwd      xm3, xm%8, [rfilterq + 2*32]
    vpaddd        xm0, xm0, xm2
    vpaddd        xm1, xm1, xm3
    vpsrad        xm0, xm0, %2 - 8
    vpsrad        xm1, xm1, %2 - 8
    vpackssdw     xm0, xm0, xm1
    STORE_1ROW_8_HBD %1, %2, xm11, xm12, xm13
%endmacro

%macro QPEL_V8_HBD_AVX2 2 ; mode (0=put,1=uni,2=bi), bd
%if %1 == 0
cglobal hevc_put_qpel_v8_%2, 4, 7, 11, dst, src, srcstride, height, r3src, my, rfilter
%elif %1 == 1
cglobal hevc_put_uni_qpel_v8_%2, 5, 8, 14, dst, dststride, src, srcstride, height, r3src, my, rfilter
%else
cglobal hevc_put_bi_qpel_v8_%2, 6, 9, 14, dst, dststride, src, srcstride, src2, height, r3src, my, rfilter
%endif
    movifnidn     myd, mym
    lea      rfilterq, [hevc_qpel_filters_avx2_%2]
    sub           myq, 1
    shl           myq, 7
    add      rfilterq, myq
%if %1 == 1
    vpxor         m11, m11, m11
    vmovdqa       m12, [max_pixels_%2]
    vmovdqa       m13, [pw_%2]
%elif %1 == 2
    vpxor         m11, m11, m11
    vmovdqa       m12, [max_pixels_%2]
    vmovdqa       m13, [pw_bi_%2]
%endif
    lea        r3srcq, [srcstrideq*3]
    sub          srcq, r3srcq
    vmovdqu       xm0, [srcq]
    vmovdqu       xm1, [srcq + srcstrideq]
    vmovdqu       xm2, [srcq + srcstrideq*2]
    vmovdqu       xm3, [srcq + r3srcq]
    vinserti128    m0, m0, xm1, 1
    vinserti128    m1, m1, xm2, 1
    vpunpcklwd     m4, m0, m1
    vpunpckhwd     m5, m0, m1
    lea          srcq, [srcq + srcstrideq*4]
    vmovdqu       xm0, [srcq]
    vinserti128    m2, m2, xm3, 1
    vinserti128    m3, m3, xm0, 1
    vpunpcklwd     m6, m2, m3
    vpunpckhwd     m7, m2, m3
    vmovdqu       xm1, [srcq + srcstrideq]
    vmovdqu      xm10, [srcq + srcstrideq*2]
    vinserti128    m0, m0, xm1, 1
    vinserti128    m1, m1, xm10, 1
    vpunpcklwd     m8, m0, m1
    vpunpckhwd     m9, m0, m1
    add          srcq, r3srcq
    sub       heightd, 6
    jl .tail
.loop:
    QPEL_V8_2ROWS_STEP_HBD %1, %2, 4, 5, 6, 7, 8, 9
    QPEL_V8_2ROWS_STEP_HBD %1, %2, 6, 7, 8, 9, 4, 5
    QPEL_V8_2ROWS_STEP_HBD %1, %2, 8, 9, 4, 5, 6, 7
    sub       heightd, 6
    jge .loop
.tail:
    add       heightd, 6
    jz .done
    cmp       heightd, 2
    jl .tail1_0
    QPEL_V8_2ROWS_STEP_HBD %1, %2, 4, 5, 6, 7, 8, 9
    sub       heightd, 2
    jz .done
    cmp       heightd, 2
    jl .tail1_1
    QPEL_V8_2ROWS_STEP_HBD %1, %2, 6, 7, 8, 9, 4, 5
    sub       heightd, 2
    jz .done
    QPEL_V8_1ROW_STEP_HBD  %1, %2, 8, 9, 4, 5, 6, 7
    RET
.tail1_0:
    QPEL_V8_1ROW_STEP_HBD  %1, %2, 4, 5, 6, 7, 8, 9
    RET
.tail1_1:
    QPEL_V8_1ROW_STEP_HBD  %1, %2, 6, 7, 8, 9, 4, 5
.done:
    RET
%endmacro

%macro QPEL_HV8_2ROWS_STEP_HBD 8 ; mode, bd, p0l, p0h, p1l, p1h, p2l, p2h
    QPEL_H8_2ROWS_EO_HBD %2, mxq, m14, srcq
    vpmaddwd       m0, m%3, [myq + 0*32]
    vpmaddwd       m1, m%4, [myq + 0*32]
    vinserti128    m3, m10, xm14, 1
    vextracti128 xm10, m14, 1
    vpunpcklwd    m%3, m3, m14
    vpunpckhwd    m%4, m3, m14
    vpmaddwd       m2, m%5, [myq + 1*32]
    vpmaddwd       m3, m%6, [myq + 1*32]
    vpaddd         m0, m0, m2
    vpaddd         m1, m1, m3
    vpmaddwd       m2, m%7, [myq + 2*32]
    vpmaddwd       m3, m%8, [myq + 2*32]
    vpaddd         m0, m0, m2
    vpaddd         m1, m1, m3
    vpmaddwd       m2, m%3, [myq + 3*32]
    vpmaddwd       m3, m%4, [myq + 3*32]
    vpaddd         m0, m0, m2
    vpaddd         m1, m1, m3
    vpsrad         m0, m0, 6
    vpsrad         m1, m1, 6
    vpackssdw      m0, m0, m1
    vpshufb        m0, m0, [pb_interleave_eo16]
    STORE_2ROWS_8_HBD %1, %2, m11, m12, m13
    ADVANCE_2ROWS_8_HBD %1
%endmacro

%macro QPEL_HV8_1ROW_STEP_HBD 8 ; mode, bd, p0l, p0h, p1l, p1h, p2l, p2h
    QPEL_H8_1ROW_EO_HBD %2, mxq, xm14, srcq
    vpmaddwd      xm0, xm%3, [myq + 0*32]
    vpmaddwd      xm1, xm%4, [myq + 0*32]
    vpunpcklwd    xm3, xm10, xm14
    vpunpckhwd    xm2, xm10, xm14
    vpmaddwd      xm3, xm3, [myq + 3*32]
    vpmaddwd      xm2, xm2, [myq + 3*32]
    vpaddd        xm0, xm0, xm3
    vpaddd        xm1, xm1, xm2
    vpmaddwd      xm2, xm%5, [myq + 1*32]
    vpmaddwd      xm3, xm%6, [myq + 1*32]
    vpaddd        xm0, xm0, xm2
    vpaddd        xm1, xm1, xm3
    vpmaddwd      xm2, xm%7, [myq + 2*32]
    vpmaddwd      xm3, xm%8, [myq + 2*32]
    vpaddd        xm0, xm0, xm2
    vpaddd        xm1, xm1, xm3
    vpsrad        xm0, xm0, 6
    vpsrad        xm1, xm1, 6
    vpackssdw     xm0, xm0, xm1
    vpshufb       xm0, xm0, [pb_interleave_eo16]
    STORE_1ROW_8_HBD %1, %2, xm11, xm12, xm13
%endmacro

%macro QPEL_HV8_HBD_AVX2 2 ; mode (0=put,1=uni,2=bi), bd
%if %1 == 0
cglobal hevc_put_qpel_hv8_%2, 6, 8, 15, dst, src, srcstride, height, mx, my, r3src, rfilter
%elif %1 == 1
cglobal hevc_put_uni_qpel_hv8_%2, 7, 9, 15, dst, dststride, src, srcstride, height, mx, my, r3src, rfilter
%else
cglobal hevc_put_bi_qpel_hv8_%2, 8, 10, 15, dst, dststride, src, srcstride, src2, height, mx, my, r3src, rfilter
%endif
    sub           mxq, 1
    sub           myq, 1
    shl           mxq, 7
    shl           myq, 7
    lea      rfilterq, [hevc_qpel_filters_avx2_%2]
    add           mxq, rfilterq
    add           myq, rfilterq
%if %1 == 1
    vpxor         m11, m11, m11
    vmovdqa       m12, [max_pixels_%2]
    vmovdqa       m13, [pw_%2]
%elif %1 == 2
    vpxor         m11, m11, m11
    vmovdqa       m12, [max_pixels_%2]
    vmovdqa       m13, [pw_bi_%2]
%endif
    lea        r3srcq, [srcstrideq*3]
    sub          srcq, r3srcq
    ; Preload 7 horizontal rows (-3..+3) in 3x2-row + 1x1-row passes!
    QPEL_H8_2ROWS_EO_HBD %2, mxq, m6, srcq      ; [r_-3 | r_-2]
    lea          srcq, [srcq + srcstrideq*2]
    QPEL_H8_2ROWS_EO_HBD %2, mxq, m7, srcq      ; [r_-1 | r_0]
    lea          srcq, [srcq + srcstrideq*2]
    QPEL_H8_2ROWS_EO_HBD %2, mxq, m8, srcq      ; [r_1  | r_2]
    lea          srcq, [srcq + srcstrideq*2]
    QPEL_H8_1ROW_EO_HBD  %2, mxq, xm10, srcq    ; r_3
    add          srcq, srcstrideq
    vperm2i128     m0, m6, m7, 0x21             ; [r_-2 | r_-1]
    vpunpcklwd     m4, m6, m0
    vpunpckhwd     m5, m6, m0
    vperm2i128     m0, m7, m8, 0x21             ; [r_0  | r_1]
    vpunpcklwd     m6, m7, m0
    vpunpckhwd     m7, m7, m0
    vextracti128  xm0, m8, 1                    ; r_2
    vinserti128    m0, m0, xm10, 1              ; [r_2  | r_3]
    vpunpcklwd     m9, m8, m0
    vpunpckhwd    m14, m8, m0
    vmovdqa        m8, m9
    vmovdqa        m9, m14
    sub       heightd, 6
    jl .tail
.loop:
    QPEL_HV8_2ROWS_STEP_HBD %1, %2, 4, 5, 6, 7, 8, 9
    QPEL_HV8_2ROWS_STEP_HBD %1, %2, 6, 7, 8, 9, 4, 5
    QPEL_HV8_2ROWS_STEP_HBD %1, %2, 8, 9, 4, 5, 6, 7
    sub       heightd, 6
    jge .loop
.tail:
    add       heightd, 6
    jz .done
    cmp       heightd, 2
    jl .tail1_0
    QPEL_HV8_2ROWS_STEP_HBD %1, %2, 4, 5, 6, 7, 8, 9
    sub       heightd, 2
    jz .done
    cmp       heightd, 2
    jl .tail1_1
    QPEL_HV8_2ROWS_STEP_HBD %1, %2, 6, 7, 8, 9, 4, 5
    sub       heightd, 2
    jz .done
    QPEL_HV8_1ROW_STEP_HBD  %1, %2, 8, 9, 4, 5, 6, 7
    RET
.tail1_0:
    QPEL_HV8_1ROW_STEP_HBD  %1, %2, 4, 5, 6, 7, 8, 9
    RET
.tail1_1:
    QPEL_HV8_1ROW_STEP_HBD  %1, %2, 6, 7, 8, 9, 4, 5
.done:
    RET
%endmacro

%macro HEVC_MC8_HBD_AVX2 1 ; bd (10 or 12)
PEL_PIXELS8_HBD_AVX2 %1
EPEL_H8_HBD_AVX2  0, %1
EPEL_H8_HBD_AVX2  1, %1
EPEL_H8_HBD_AVX2  2, %1
EPEL_V8_HBD_AVX2  0, %1
EPEL_V8_HBD_AVX2  1, %1
EPEL_V8_HBD_AVX2  2, %1
EPEL_HV8_HBD_AVX2 0, %1
EPEL_HV8_HBD_AVX2 1, %1
EPEL_HV8_HBD_AVX2 2, %1
QPEL_H8_HBD_AVX2  0, %1
QPEL_H8_HBD_AVX2  1, %1
QPEL_H8_HBD_AVX2  2, %1
QPEL_V8_HBD_AVX2  0, %1
QPEL_V8_HBD_AVX2  1, %1
QPEL_V8_HBD_AVX2  2, %1
QPEL_HV8_HBD_AVX2 0, %1
QPEL_HV8_HBD_AVX2 1, %1
QPEL_HV8_HBD_AVX2 2, %1
%endmacro

HEVC_MC8_HBD_AVX2 10
HEVC_MC8_HBD_AVX2 12

%endif ;AVX2
%endif ; ARCH_X86_64

%macro QPEL_FILTER_H 5
%define %%table hevc_qpel_filters_avx512icl_h_%1
%assign %%offset 4
    dec %2q
    shl %2q, 3
%if PIC
    lea %5q, [%%table]
    %define FILTER %5q
%else
    %define FILTER %%table
%endif
    vpbroadcastd m%3, [FILTER + %2q + 0*%%offset]
    vpbroadcastd m%4, [FILTER + %2q + 1*%%offset]
%endmacro

%macro QPEL_FILTER_V 5
    vpbroadcastd m%3, [%5 + %2q + 4*%4]
%endmacro

%macro QPEL_LOAD_SHUF 2
    movu m%1, [pb_qpel_shuffle_index +  0]
    movu m%2, [pb_qpel_shuffle_index + 64]
%endmacro

; required: m0-m5
; %1: dst register index
; %2: name for src
; %3: optional offset
%macro QPEL_H_LOAD_COMPUTE 2-3
%assign %%offset 0
%if %0 == 3
%assign %%offset %3
%endif
    pxor            m%1, m%1
%if mmsize == 64
    movu            ym4, [%2q + %%offset - 3]
%else
    movu            xm4, [%2q + %%offset - 3]
%endif
    vpermb           m5, m2, m4
    vpermb           m4, m3, m4
    vpdpbusd        m%1, m5, m0
    vpdpbusd        m%1, m4, m1
%endmacro

%macro HEVC_PUT_HEVC_QPEL_AVX512ICL 2
cglobal hevc_put_qpel_h%1_%2, 5, 6, 8, dst, src, srcstride, height, mx, tmp
    QPEL_FILTER_H   %1, mx, 0, 1, tmp
    QPEL_LOAD_SHUF   2, 3
.loop:
    QPEL_H_LOAD_COMPUTE   6, src
%if %1 == 4
    vpmovdw             xm6, m6
    movq             [dstq], xm6
%else
    vpmovdw          [dstq], m6
%endif
%if %1 > 16
    QPEL_H_LOAD_COMPUTE   7, src, 16
    vpmovdw     [dstq + 32], m7
%endif
%if %1 > 32
    QPEL_H_LOAD_COMPUTE   6, src, 32
    QPEL_H_LOAD_COMPUTE   7, src, 48
    vpmovdw     [dstq + 64], m6
    vpmovdw     [dstq + 96], m7
%endif
    LOOP_END            dst, src, srcstride
    RET
%endmacro

%macro HEVC_PUT_HEVC_QPEL_HV_AVX512ICL 2
cglobal hevc_put_qpel_hv%1_%2, 6, 7, 27, dst, src, srcstride, height, mx, my, tmp
%assign %%shift 6
%assign %%extra 7
    QPEL_FILTER_H    %1, mx, 0, 1, tmp
    QPEL_LOAD_SHUF    2, 3
    lea            tmpq, [srcstrideq*3]
    sub            srcq, tmpq
    sub             myq, 1
    shl             myq, 5
%define %%table hevc_qpel_filters_avx512icl_v_%1
%if PIC
    lea tmpq, [%%table]
    %define FILTER tmpq
%else
    %define FILTER %%table
%endif
%assign %%i 6
%assign %%j 0
%rep %1
    QPEL_FILTER_V %1, my, %%i, %%j, FILTER
    %assign %%i %%i+1
    %assign %%j %%j+1
%endrep
%rep %%extra
    QPEL_H_LOAD_COMPUTE %%i, src
    add srcq, srcstrideq
%assign %%i %%i+1
%endrep
.loop:
    QPEL_H_LOAD_COMPUTE %%i, src
    vpmulld           m22, m14, m6
    vpmulld           m23, m15, m7
    vpmulld           m24, m16, m8
    vpmulld           m25, m17, m9
    vpaddd            m26, m22, m23
    vpaddd            m24, m25
    vpaddd            m26, m24
    vpmulld           m22, m18, m10
    vpmulld           m23, m19, m11
    vpmulld           m24, m20, m12
    vpmulld           m25, m21, m13
    vpaddd            m22, m22, m23
    vpaddd            m24, m25
    vpaddd            m26, m24
    vpaddd            m22, m26
    mova              m14, m15
    mova              m15, m16
    mova              m16, m17
    mova              m17, m18
    mova              m18, m19
    mova              m19, m20
    mova              m20, m21
    vpsrad            m22, %%shift
    vpmovdw        [dstq], m22
    LOOP_END          dst, src, srcstride

    RET
%endmacro

%if ARCH_X86_64
%if HAVE_AVX512ICL_EXTERNAL

INIT_XMM avx512icl
HEVC_PUT_HEVC_QPEL_AVX512ICL 4, 8

INIT_YMM avx512icl
HEVC_PUT_HEVC_QPEL_AVX512ICL 8, 8
HEVC_PUT_HEVC_QPEL_HV_AVX512ICL 8, 8

INIT_ZMM avx512icl
HEVC_PUT_HEVC_QPEL_AVX512ICL 16, 8
HEVC_PUT_HEVC_QPEL_AVX512ICL 32, 8
HEVC_PUT_HEVC_QPEL_AVX512ICL 64, 8

%endif
%endif
