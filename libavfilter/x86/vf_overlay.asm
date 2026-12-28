;*****************************************************************************
;* x86-optimized functions for overlay filter
;*
;* Copyright (C) 2018 Paul B Mahol
;* Copyright (C) 2018 Henrik Gramner
;* Copyright (C) 2026 Tim Soret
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

SECTION_RODATA 64

pb_1:     times 64 db 1
pw_128:   times 32 dw 128
pw_255:   times 32 dw 255
pw_257:   times 32 dw 257

SECTION .text

;------------------------------------------------------------------------------
; SSE4 baseline (8 pixels / iteration)
;------------------------------------------------------------------------------

INIT_XMM sse4
cglobal overlay_row_44, 5, 7, 6, 0, dst, da, s, a, w, r, x
    xor          xq, xq
    movsxdifnidn wq, wd
    mov          rq, wq
    and          rq, mmsize/2 - 1
    cmp          wq, mmsize/2
    jl .end
    sub          wq, rq
    mova         m3, [pw_255]
    mova         m4, [pw_128]
    mova         m5, [pw_257]
    .loop:
        pmovzxbw    m0, [sq+xq]
        pmovzxbw    m2, [aq+xq]
        pmovzxbw    m1, [dstq+xq]
        pmullw      m0, m2
        pxor        m2, m3
        pmullw      m1, m2
        paddw       m0, m4
        paddw       m0, m1
        pmulhuw     m0, m5
        packuswb    m0, m0
        movq [dstq+xq], m0
        add         xq, mmsize/2
        cmp         xq, wq
        jl .loop

    .end:
    mov    eax, xd
    RET

INIT_XMM sse4
cglobal overlay_row_22, 5, 7, 6, 0, dst, da, s, a, w, r, x
    xor          xq, xq
    movsxdifnidn wq, wd
    sub          wq, 1
    mov          rq, wq
    and          rq, mmsize/2 - 1
    cmp          wq, mmsize/2
    jl .end
    sub          wq, rq
    mova         m3, [pw_255]
    mova         m4, [pw_128]
    mova         m5, [pw_257]
    .loop:
        pmovzxbw    m0, [sq+xq]
        movu        m1, [aq+2*xq]
        pandn       m2, m3, m1
        psllw       m1, 8
        pavgw       m2, m1
        pavgw       m2, m1
        psrlw       m2, 8
        pmovzxbw    m1, [dstq+xq]
        pmullw      m0, m2
        pxor        m2, m3
        pmullw      m1, m2
        paddw       m0, m4
        paddw       m0, m1
        pmulhuw     m0, m5
        packuswb    m0, m0
        movq [dstq+xq], m0
        add         xq, mmsize/2
        cmp         xq, wq
        jl .loop

    .end:
    mov    eax, xd
    RET

INIT_XMM sse4
cglobal overlay_row_20, 6, 7, 7, 0, dst, da, s, a, w, r, x
    mov         daq, aq
    add         daq, rmp
    xor          xq, xq
    movsxdifnidn wq, wd
    sub          wq, 1
    mov          rq, wq
    and          rq, mmsize/2 - 1
    cmp          wq, mmsize/2
    jl .end
    sub          wq, rq
    mova         m3, [pw_255]
    mova         m4, [pw_128]
    mova         m5, [pw_257]
    mova         m6, [pb_1]
    .loop:
        pmovzxbw    m0, [sq+xq]
        movu        m2, [aq+2*xq]
        movu        m1, [daq+2*xq]
        pmaddubsw   m2, m6
        pmaddubsw   m1, m6
        paddw       m2, m1
        psrlw       m2, 2
        pmovzxbw    m1, [dstq+xq]
        pmullw      m0, m2
        pxor        m2, m3
        pmullw      m1, m2
        paddw       m0, m4
        paddw       m0, m1
        pmulhuw     m0, m5
        packuswb    m0, m0
        movq [dstq+xq], m0
        add         xq, mmsize/2
        cmp         xq, wq
        jl .loop

    .end:
    mov    eax, xd
    RET

;------------------------------------------------------------------------------
; AVX2 (16 pixels / iteration + 8-pixel XMM tail)
;------------------------------------------------------------------------------

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL

; Shared blend core: inputs s in %10, d in %11, alpha in %12; constants pw_255=%13, pw_128=%14, pw_257=%15
%macro OVERLAY_BLEND_AVX2 1 ; reg prefix: m (YMM) or xm (XMM)
    vpmullw     %1 %+ 0, %1 %+ 0, %1 %+ 2
    vpxor       %1 %+ 2, %1 %+ 2, %1 %+ 3
    vpmullw     %1 %+ 1, %1 %+ 1, %1 %+ 2
    vpaddw      %1 %+ 0, %1 %+ 0, %1 %+ 4
    vpaddw      %1 %+ 0, %1 %+ 0, %1 %+ 1
    vpmulhuw    %1 %+ 0, %1 %+ 0, %1 %+ 5
    vpackuswb   %1 %+ 0, %1 %+ 0, %1 %+ 0
%endmacro

INIT_YMM avx2
cglobal overlay_row_44, 5, 7, 6, 0, dst, da, s, a, w, limit, idx
    xor        idxq, idxq
    movsxdifnidn wq, wd
    cmp          wq, 8
    jl .end
    vmovdqa      m3, [pw_255]
    vmovdqa      m4, [pw_128]
    vmovdqa      m5, [pw_257]
    lea      limitq, [wq - 16]
    cmp        idxq, limitq
    jg .tail8
.loop16:
    vpmovzxbw    m0, [sq + idxq]
    vpmovzxbw    m2, [aq + idxq]
    vpmovzxbw    m1, [dstq + idxq]
    OVERLAY_BLEND_AVX2 m
    vpermq       m0, m0, 0xD8
    vmovdqu [dstq + idxq], xm0
    add        idxq, 16
    cmp        idxq, limitq
    jle .loop16
.tail8:
    lea      limitq, [wq - 8]
    cmp        idxq, limitq
    jg .end
    vpmovzxbw   xm0, [sq + idxq]
    vpmovzxbw   xm2, [aq + idxq]
    vpmovzxbw   xm1, [dstq + idxq]
    OVERLAY_BLEND_AVX2 xm
    vmovq [dstq + idxq], xm0
    add        idxq, 8
.end:
    mov         eax, idxd
    RET

INIT_YMM avx2
cglobal overlay_row_22, 5, 7, 6, 0, dst, da, s, a, w, limit, idx
    xor        idxq, idxq
    movsxdifnidn wq, wd
    sub          wq, 1
    cmp          wq, 8
    jl .end
    vmovdqa      m3, [pw_255]
    vmovdqa      m4, [pw_128]
    vmovdqa      m5, [pw_257]
    lea      limitq, [wq - 16]
    cmp        idxq, limitq
    jg .tail8
.loop16:
    vpmovzxbw    m0, [sq + idxq]
    vmovdqu      m1, [aq + 2*idxq]
    vpandn       m2, m3, m1
    vpsllw       m1, m1, 8
    vpavgw       m2, m2, m1
    vpavgw       m2, m2, m1
    vpsrlw       m2, m2, 8
    vpmovzxbw    m1, [dstq + idxq]
    OVERLAY_BLEND_AVX2 m
    vpermq       m0, m0, 0xD8
    vmovdqu [dstq + idxq], xm0
    add        idxq, 16
    cmp        idxq, limitq
    jle .loop16
.tail8:
    lea      limitq, [wq - 8]
    cmp        idxq, limitq
    jg .end
    vpmovzxbw   xm0, [sq + idxq]
    vmovdqu     xm1, [aq + 2*idxq]
    vpandn      xm2, xm3, xm1
    vpsllw      xm1, xm1, 8
    vpavgw      xm2, xm2, xm1
    vpavgw      xm2, xm2, xm1
    vpsrlw      xm2, xm2, 8
    vpmovzxbw   xm1, [dstq + idxq]
    OVERLAY_BLEND_AVX2 xm
    vmovq [dstq + idxq], xm0
    add        idxq, 8
.end:
    mov         eax, idxd
    RET

INIT_YMM avx2
cglobal overlay_row_20, 6, 7, 7, 0, dst, da, s, a, w, limit, idx
    mov         daq, aq
    add         daq, limitq
    xor        idxq, idxq
    movsxdifnidn wq, wd
    sub          wq, 1
    cmp          wq, 8
    jl .end
    vmovdqa      m3, [pw_255]
    vmovdqa      m4, [pw_128]
    vmovdqa      m5, [pw_257]
    vmovdqa      m6, [pb_1]
    lea      limitq, [wq - 16]
    cmp        idxq, limitq
    jg .tail8
.loop16:
    vpmovzxbw    m0, [sq + idxq]
    vmovdqu      m2, [aq + 2*idxq]
    vmovdqu      m1, [daq + 2*idxq]
    vpmaddubsw   m2, m2, m6
    vpmaddubsw   m1, m1, m6
    vpaddw       m2, m2, m1
    vpsrlw       m2, m2, 2
    vpmovzxbw    m1, [dstq + idxq]
    OVERLAY_BLEND_AVX2 m
    vpermq       m0, m0, 0xD8
    vmovdqu [dstq + idxq], xm0
    add        idxq, 16
    cmp        idxq, limitq
    jle .loop16
.tail8:
    lea      limitq, [wq - 8]
    cmp        idxq, limitq
    jg .end
    vpmovzxbw   xm0, [sq + idxq]
    vmovdqu     xm2, [aq + 2*idxq]
    vmovdqu     xm1, [daq + 2*idxq]
    vpmaddubsw  xm2, xm2, xm6
    vpmaddubsw  xm1, xm1, xm6
    vpaddw      xm2, xm2, xm1
    vpsrlw      xm2, xm2, 2
    vpmovzxbw   xm1, [dstq + idxq]
    OVERLAY_BLEND_AVX2 xm
    vmovq [dstq + idxq], xm0
    add        idxq, 8
.end:
    mov         eax, idxd
    RET

;------------------------------------------------------------------------------
; AVX-512 (32 pixels / iteration + 16-pixel YMM + 8-pixel XMM tail)
;------------------------------------------------------------------------------

%if HAVE_AVX512_EXTERNAL

%macro OVERLAY_BLEND_AVX512 1 ; m (ZMM), ym (YMM), or xm (XMM)
    vpmullw     %1 %+ 0, %1 %+ 0, %1 %+ 2
    vpxord      %1 %+ 2, %1 %+ 2, %1 %+ 3
    vpmullw     %1 %+ 1, %1 %+ 1, %1 %+ 2
    vpaddw      %1 %+ 0, %1 %+ 0, %1 %+ 4
    vpaddw      %1 %+ 0, %1 %+ 0, %1 %+ 1
    vpmulhuw    %1 %+ 0, %1 %+ 0, %1 %+ 5
%endmacro

INIT_ZMM avx512
cglobal overlay_row_44, 5, 7, 6, 0, dst, da, s, a, w, limit, idx
    xor        idxq, idxq
    movsxdifnidn wq, wd
    cmp          wq, 8
    jl .end
    vmovdqa64    m3, [pw_255]
    vmovdqa64    m4, [pw_128]
    vmovdqa64    m5, [pw_257]
    lea      limitq, [wq - 32]
    cmp        idxq, limitq
    jg .tail16
.loop32:
    vpmovzxbw    m0, [sq + idxq]
    vpmovzxbw    m2, [aq + idxq]
    vpmovzxbw    m1, [dstq + idxq]
    OVERLAY_BLEND_AVX512 m
    vpmovwb [dstq + idxq], m0
    add        idxq, 32
    cmp        idxq, limitq
    jle .loop32
.tail16:
    lea      limitq, [wq - 16]
    cmp        idxq, limitq
    jg .tail8
    vpmovzxbw   ym0, [sq + idxq]
    vpmovzxbw   ym2, [aq + idxq]
    vpmovzxbw   ym1, [dstq + idxq]
    OVERLAY_BLEND_AVX512 ym
    vpmovwb [dstq + idxq], ym0
    add        idxq, 16
.tail8:
    lea      limitq, [wq - 8]
    cmp        idxq, limitq
    jg .end
    vpmovzxbw   xm0, [sq + idxq]
    vpmovzxbw   xm2, [aq + idxq]
    vpmovzxbw   xm1, [dstq + idxq]
    OVERLAY_BLEND_AVX512 xm
    vpmovwb [dstq + idxq], xm0
    add        idxq, 8
.end:
    mov         eax, idxd
    RET

INIT_ZMM avx512
cglobal overlay_row_22, 5, 7, 6, 0, dst, da, s, a, w, limit, idx
    xor        idxq, idxq
    movsxdifnidn wq, wd
    sub          wq, 1
    cmp          wq, 8
    jl .end
    vmovdqa64    m3, [pw_255]
    vmovdqa64    m4, [pw_128]
    vmovdqa64    m5, [pw_257]
    lea      limitq, [wq - 32]
    cmp        idxq, limitq
    jg .tail16
.loop32:
    vpmovzxbw    m0, [sq + idxq]
    vmovdqu8     m1, [aq + 2*idxq]
    vpandnd      m2, m3, m1
    vpsllw       m1, m1, 8
    vpavgw       m2, m2, m1
    vpavgw       m2, m2, m1
    vpsrlw       m2, m2, 8
    vpmovzxbw    m1, [dstq + idxq]
    OVERLAY_BLEND_AVX512 m
    vpmovwb [dstq + idxq], m0
    add        idxq, 32
    cmp        idxq, limitq
    jle .loop32
.tail16:
    lea      limitq, [wq - 16]
    cmp        idxq, limitq
    jg .tail8
    vpmovzxbw   ym0, [sq + idxq]
    vmovdqu8    ym1, [aq + 2*idxq]
    vpandnd     ym2, ym3, ym1
    vpsllw      ym1, ym1, 8
    vpavgw      ym2, ym2, ym1
    vpavgw      ym2, ym2, ym1
    vpsrlw      ym2, ym2, 8
    vpmovzxbw   ym1, [dstq + idxq]
    OVERLAY_BLEND_AVX512 ym
    vpmovwb [dstq + idxq], ym0
    add        idxq, 16
.tail8:
    lea      limitq, [wq - 8]
    cmp        idxq, limitq
    jg .end
    vpmovzxbw   xm0, [sq + idxq]
    vmovdqu8    xm1, [aq + 2*idxq]
    vpandnd     xm2, xm3, xm1
    vpsllw      xm1, xm1, 8
    vpavgw      xm2, xm2, xm1
    vpavgw      xm2, xm2, xm1
    vpsrlw      xm2, xm2, 8
    vpmovzxbw   xm1, [dstq + idxq]
    OVERLAY_BLEND_AVX512 xm
    vpmovwb [dstq + idxq], xm0
    add        idxq, 8
.end:
    mov         eax, idxd
    RET

INIT_ZMM avx512
cglobal overlay_row_20, 6, 7, 7, 0, dst, da, s, a, w, limit, idx
    mov         daq, aq
    add         daq, limitq
    xor        idxq, idxq
    movsxdifnidn wq, wd
    sub          wq, 1
    cmp          wq, 8
    jl .end
    vmovdqa64    m3, [pw_255]
    vmovdqa64    m4, [pw_128]
    vmovdqa64    m5, [pw_257]
    vmovdqa64    m6, [pb_1]
    lea      limitq, [wq - 32]
    cmp        idxq, limitq
    jg .tail16
.loop32:
    vpmovzxbw    m0, [sq + idxq]
    vmovdqu8     m2, [aq + 2*idxq]
    vmovdqu8     m1, [daq + 2*idxq]
    vpmaddubsw   m2, m2, m6
    vpmaddubsw   m1, m1, m6
    vpaddw       m2, m2, m1
    vpsrlw       m2, m2, 2
    vpmovzxbw    m1, [dstq + idxq]
    OVERLAY_BLEND_AVX512 m
    vpmovwb [dstq + idxq], m0
    add        idxq, 32
    cmp        idxq, limitq
    jle .loop32
.tail16:
    lea      limitq, [wq - 16]
    cmp        idxq, limitq
    jg .tail8
    vpmovzxbw   ym0, [sq + idxq]
    vmovdqu8    ym2, [aq + 2*idxq]
    vmovdqu8    ym1, [daq + 2*idxq]
    vpmaddubsw  ym2, ym2, ym6
    vpmaddubsw  ym1, ym1, ym6
    vpaddw      ym2, ym2, ym1
    vpsrlw      ym2, ym2, 2
    vpmovzxbw   ym1, [dstq + idxq]
    OVERLAY_BLEND_AVX512 ym
    vpmovwb [dstq + idxq], ym0
    add        idxq, 16
.tail8:
    lea      limitq, [wq - 8]
    cmp        idxq, limitq
    jg .end
    vpmovzxbw   xm0, [sq + idxq]
    vmovdqu8    xm2, [aq + 2*idxq]
    vmovdqu8    xm1, [daq + 2*idxq]
    vpmaddubsw  xm2, xm2, xm6
    vpmaddubsw  xm1, xm1, xm6
    vpaddw      xm2, xm2, xm1
    vpsrlw      xm2, xm2, 2
    vpmovzxbw   xm1, [dstq + idxq]
    OVERLAY_BLEND_AVX512 xm
    vpmovwb [dstq + idxq], xm0
    add        idxq, 8
.end:
    mov         eax, idxd
    RET
%endif ; HAVE_AVX512_EXTERNAL
%endif ; ARCH_X86_64 && HAVE_AVX2_EXTERNAL
