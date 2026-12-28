;******************************************************************************
;* Vorbis x86 optimizations
;* Copyright (C) 2006 Loren Merritt <lorenm@u.washington.edu>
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

pdw_80000000: times 4 dd 0x80000000
pw_tail_mask: dw 0x0000, 0x0001, 0x0003, 0x0007, 0x000f, 0x001f, 0x003f, 0x007f
              dw 0x00ff, 0x01ff, 0x03ff, 0x07ff, 0x0fff, 0x1fff, 0x3fff, 0x7fff

SECTION .text

INIT_XMM sse
cglobal vorbis_inverse_coupling, 3, 3, 6, mag, ang, block_size
    mova                     m5, [pdw_80000000]
    shl             block_sized, 2
    add                    magq, block_sizeq
    add                    angq, block_sizeq
    neg             block_sizeq

align 16
.loop:
    mova                     m0, [magq+block_sizeq]
    mova                     m1, [angq+block_sizeq]
    xorps                    m2, m2
    xorps                    m3, m3
    cmpltps                  m2, m0     ; m < 0.0
    cmpltps                  m3, m1     ; a < 0.0
    andps                    m2, m5     ; keep only the sign bit
    xorps                    m1, m2
    mova                     m4, m3
    andps                    m3, m1
    andnps                   m4, m1
    addps                    m3, m0     ; a = m + ((a < 0) & (a ^ sign(m)))
    subps                    m0, m4     ; m = m + ((a > 0) & (a ^ sign(m)))
    mova     [angq+block_sizeq], m3
    mova     [magq+block_sizeq], m0
    add             block_sizeq, mmsize
    jl .loop
    RET

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
INIT_YMM avx2
cglobal vorbis_inverse_coupling, 3, 4, 6, mag, ang, block_size, cnt
    test            block_sizeq, block_sizeq
    jle                    .end
    vxorps                   m4, m4, m4
    vbroadcastss             m5, [pdw_80000000]
    mov                    cntq, block_sizeq
    and                    cntq, ~7
    jz                    .tail
    shl                    cntq, 2
    add                    magq, cntq
    add                    angq, cntq
    neg                    cntq

align 16
.loop:
    vmovups                  m0, [magq + cntq]
    vmovups                  m1, [angq + cntq]
    vcmpltps                 m2, m4, m0         ; 0.0 < m
    vcmpltps                 m3, m4, m1         ; 0.0 < a
    vandps                   m2, m2, m5         ; sign bit iff m > 0.0
    vxorps                   m1, m1, m2         ; a' = (m > 0) ? -a : +a
    vandps                   m2, m3, m1         ; (a > 0) ? a' : 0
    vandnps                  m3, m3, m1         ; (a <= 0) ? a' : 0
    vaddps                   m2, m2, m0         ; ang = m + ((a > 0) ? a' : 0)
    vsubps                   m0, m0, m3         ; mag = m - ((a <= 0) ? a' : 0)
    vmovups       [angq + cntq], m2
    vmovups       [magq + cntq], m0
    add                    cntq, mmsize
    jl                    .loop

.tail:
    and             block_sized, 7
    jz                     .end
    cmp             block_sized, 4
    jl                  .scalar
    vmovups                 xm0, [magq]
    vmovups                 xm1, [angq]
    vcmpltps                xm2, xm4, xm0
    vcmpltps                xm3, xm4, xm1
    vandps                  xm2, xm2, xm5
    vxorps                  xm1, xm1, xm2
    vandps                  xm2, xm3, xm1
    vandnps                 xm3, xm3, xm1
    vaddps                  xm2, xm2, xm0
    vsubps                  xm0, xm0, xm3
    vmovups              [angq], xm2
    vmovups              [magq], xm0
    add                    magq, 16
    add                    angq, 16
    sub             block_sized, 4
    jz                     .end

.scalar:
    vmovss                  xm0, [magq]
    vmovss                  xm1, [angq]
    vcmpltss                xm2, xm4, xm0
    vcmpltss                xm3, xm4, xm1
    vandps                  xm2, xm2, xm5
    vxorps                  xm1, xm1, xm2
    vandps                  xm2, xm3, xm1
    vandnps                 xm3, xm3, xm1
    vaddss                  xm2, xm2, xm0
    vsubss                  xm0, xm0, xm3
    vmovss               [angq], xm2
    vmovss               [magq], xm0
    add                    magq, 4
    add                    angq, 4
    dec             block_sized
    jnz                 .scalar

.end:
    RET
%endif

%if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
INIT_ZMM avx512
cglobal vorbis_inverse_coupling, 3, 4, 5, mag, ang, block_size, cnt
    test            block_sizeq, block_sizeq
    jle                    .end
    vpxord                   m3, m3, m3
    vbroadcastss             m4, [pdw_80000000]
    mov                    cntq, block_sizeq
    and                    cntq, ~15
    jz                    .tail
    shl                    cntq, 2
    add                    magq, cntq
    add                    angq, cntq
    neg                    cntq

align 16
.loop:
    vmovups                  m0, [magq + cntq]
    vmovups                  m1, [angq + cntq]
    vcmpps                   k1, m3, m0, 1      ; 0.0 < m
    vcmpps                   k2, m3, m1, 1      ; 0.0 < a
    knotw                    k3, k2             ; !(0.0 < a)
    vpxord               m1{k1}, m1, m4         ; a' = (m > 0) ? -a : +a
    vmovaps                  m2, m0
    vaddps               m2{k2}, m0, m1         ; ang = (a > 0) ? (m + a') : m
    vsubps               m0{k3}, m0, m1         ; mag = (a <= 0) ? (m - a') : m
    vmovups       [angq + cntq], m2
    vmovups       [magq + cntq], m0
    add                    cntq, mmsize
    jl                    .loop

.tail:
    and             block_sized, 15
    jz                     .end
    lea                    cntq, [pw_tail_mask]
    kmovw                    k4, [cntq + block_sizeq * 2]
    vmovups           m0{k4}{z}, [magq]
    vmovups           m1{k4}{z}, [angq]
    vcmpps                   k1, m3, m0, 1
    vcmpps                   k2, m3, m1, 1
    knotw                    k3, k2
    vpxord               m1{k1}, m1, m4
    vmovaps                  m2, m0
    vaddps               m2{k2}, m0, m1
    vsubps               m0{k3}, m0, m1
    vmovups           [angq]{k4}, m2
    vmovups           [magq]{k4}, m0

.end:
    RET
%endif
