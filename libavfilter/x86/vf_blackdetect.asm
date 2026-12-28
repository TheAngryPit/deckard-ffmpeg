;*****************************************************************************
;* x86-optimized functions for blackdetect filter
;*
;* Copyright (C) 2025 Niklas Haas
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
;*****************************************************************************

%include "libavutil/x86/x86util.asm"

SECTION .text

%macro count_pixels_fn 1 ; depth
cglobal blackdetect_%1, 5, 7, 2, src, stride, width, height, threshold
        test widthq, widthq
        jle .zero
        test heightq, heightq
        jle .zero
        movd xm1, thresholdd
    %if %1 == 8
        vpbroadcastb m1, xm1
    %else
        vpbroadcastw m1, xm1
        shl widthq, 1
    %endif
        add srcq, widthq
        neg widthq
    %if WIN64
        mov r5q, srcq
        %define ptrq r5q
        %define hq   heightq
        %define strq strideq
        %define xq   r0q        ; rcx
    %elif UNIX64
        mov r5q, heightq
        %define ptrq srcq
        %define hq   r5q
        %define strq strideq
        %define xq   r3q        ; rcx
    %else
        mov r5q, strideq
        %define ptrq srcq
        %define hq   heightq
        %define strq r5q
        %define xq   r1q        ; ecx
    %endif
        xor r4d, r4d
        mov xq, widthq
        jmp .start
.loop:
        popcnt r6d, r6d
        add r4d, r6d
.start:
        movu m0, [ptrq + xq]
    %if %1 == 8
        pmaxub m0, m1
        pcmpeqb m0, m1
    %else
        pmaxuw m0, m1
        pcmpeqw m0, m1
    %endif
        pmovmskb r6d, m0
        add xq, mmsize
        jl .loop
        ; handle tail by shifting away unused high elements (standard shl cl, no BMI2 required)
        shl r6d, cl
        popcnt r6d, r6d
        add r4d, r6d
        add ptrq, strq
        mov xq, widthq
        dec hq
        jg .start
    %if %1 > 8
        shr r4d, 1
    %endif
        mov eax, r4d
        RET
.zero:
        xor eax, eax
        RET
    %undef ptrq
    %undef hq
    %undef strq
    %undef xq
%endmacro

%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2
count_pixels_fn 8
count_pixels_fn 16
%endif

%if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
%macro count_pixels_avx512_fn 1 ; depth
cglobal blackdetect_%1, 5, 8, 2, src, stride, width, height, threshold, sum, mask, tail
        test widthq, widthq
        jle .zero
        test heightq, heightq
        jle .zero
        movd xm1, thresholdd
    %if %1 == 8
        vpbroadcastb m1, xm1
        mov taild, widthd
        and taild, 63
        and widthq, ~63
    %else
        vpbroadcastw m1, xm1
        mov taild, widthd
        and taild, 31
        and widthq, ~31
        shl widthq, 1
    %endif
        test taild, taild
        jz .no_tail_mask
        ; build exact tail opmask k1 without clobbering srcq (rcx on Win64) or heightq (rcx on Unix64)
        mov r4q, rcx
        mov ecx, taild
    %if %1 == 8
        mov maskq, 1
        shl maskq, cl
        dec maskq
        kmovq k1, maskq
    %else
        mov maskd, 1
        shl maskd, cl
        dec maskd
        kmovd k1, maskd
    %endif
        mov rcx, r4q
.no_tail_mask:
        xor sumd, sumd
.row:
        xor r4d, r4d
        test widthq, widthq
        jz .tail
.loop:
    %if %1 == 8
        vpcmpub k2, m1, [srcq + r4q], 5
        kmovq maskq, k2
        popcnt maskq, maskq
    %else
        vpcmpuw k2, m1, [srcq + r4q], 5
        kmovd maskd, k2
        popcnt maskd, maskd
    %endif
        add sumd, maskd
        add r4q, 64
        cmp r4q, widthq
        jl .loop
.tail:
        test taild, taild
        jz .next_row
    %if %1 == 8
        vmovdqu8 m0{k1}{z}, [srcq + r4q]
        vpcmpub k2{k1}, m1, m0, 5
        kmovq maskq, k2
        popcnt maskq, maskq
    %else
        vmovdqu16 m0{k1}{z}, [srcq + r4q]
        vpcmpuw k2{k1}, m1, m0, 5
        kmovd maskd, k2
        popcnt maskd, maskd
    %endif
        add sumd, maskd
.next_row:
        add srcq, strideq
        dec heightq
        jg .row
        mov eax, sumd
        RET
.zero:
        xor eax, eax
        RET
%endmacro

INIT_ZMM avx512
count_pixels_avx512_fn 8
count_pixels_avx512_fn 16
%endif
