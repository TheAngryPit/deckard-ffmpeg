;******************************************************************************
;* SIMD-optimized VVC intra prediction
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

%if ARCH_X86_64
%if HAVE_AVX2_EXTERNAL

SECTION_RODATA 32

; (w - 1 - x) is a suffix of pw_desc, (x + 1) a prefix of pw_asc. The tail keeps
; the w = 4 group, which is read eight words wide, inside the table.
pw_desc: dw 63, 62, 61, 60, 59, 58, 57, 56, 55, 54, 53, 52, 51, 50, 49, 48
         dw 47, 46, 45, 44, 43, 42, 41, 40, 39, 38, 37, 36, 35, 34, 33, 32
         dw 31, 30, 29, 28, 27, 26, 25, 24, 23, 22, 21, 20, 19, 18, 17, 16
         dw 15, 14, 13, 12, 11, 10,  9,  8,  7,  6,  5,  4,  3,  2,  1,  0
         dw  0,  0,  0,  0,  0,  0,  0,  0
pw_asc:  dw  1,  2,  3,  4,  5,  6,  7,  8,  9, 10, 11, 12, 13, 14, 15, 16
         dw 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32
         dw 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 48
         dw 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 64

pw_hrsw_scale: dw 16384, 8192, 4096, 2048, 1024, 512, 256, 128

ALIGN 32
; 32-bit tables for 10/12-bit pred_planar
pd_desc: dd 63, 62, 61, 60, 59, 58, 57, 56, 55, 54, 53, 52, 51, 50, 49, 48
         dd 47, 46, 45, 44, 43, 42, 41, 40, 39, 38, 37, 36, 35, 34, 33, 32
         dd 31, 30, 29, 28, 27, 26, 25, 24, 23, 22, 21, 20, 19, 18, 17, 16
         dd 15, 14, 13, 12, 11, 10,  9,  8,  7,  6,  5,  4,  3,  2,  1,  0
         dd  0,  0,  0,  0
ALIGN 32
pd_asc:  dd  1,  2,  3,  4,  5,  6,  7,  8,  9, 10, 11, 12, 13, 14, 15, 16
         dd 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32
         dd 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 48
         dd 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 64

ALIGN 32
; PDPC weights shifted left by 9 for pmulhrsw: ((l - val) * wl + 32) >> 6
pw_pdpc_w0: dw 16384,  4096,  1024,     0,     0,     0,     0,     0
            dw     0,     0,     0,     0,     0,     0,     0,     0
pw_pdpc_w1: dw 16384,  8192,  4096,  2048,  1024,   512,     0,     0
            dw     0,     0,     0,     0,     0,     0,     0,     0
pw_pdpc_w2: dw 16384, 16384,  8192,  8192,  4096,  4096,  2048,  2048
            dw  1024,  1024,   512,   512,     0,     0,     0,     0

ALIGN 32
pw_1_intra:    times 16 dw 1
pw_16_intra:   times 16 dw 16
pw_32_intra:   times 16 dw 32
pd_16_intra:   times 8  dd 16
pd_32_intra:   times 8  dd 32
pd_1023_intra: times 8  dd 1023
pd_4095_intra: times 8  dd 4095

cextern pw_255

SECTION .text

;-----------------------------------------------------------------------------
; void ff_vvc_pred_planar_w<w>_8_avx2(uint8_t *src, const uint8_t *top,
;                                     const uint8_t *left, int w, int h,
;                                     ptrdiff_t stride)
;-----------------------------------------------------------------------------

; src[y*stride + x] = (A << logw) + (B << logh) + w*h >> (logw + logh + 1)
;   A = (h-1-y)*top[x] + (y+1)*left[h]
;   B = (w-1-x)*left[y] + (x+1)*top[w]
;
; Factoring 2^min(logw,logh) out of the numerator and hoisting sa, sb, and the
; constant (x+1)*top[w]<<sb into the running accumulator:
;   acc(0)   = (((h-1)*top[x] + left[h]) << sa) + (((x+1)*top[w]) << sb)
;   step     = (left[h] - top[x]) << sa
;   desc     = (w - 1 - x) << sb
;   pred(y)  = pmulhrsw(acc(y) + left[y] * desc, 1 << (14 - sc))
; All intermediates fit in signed 16-bit (max sum = 510 * 64 = 32640 <= 32767),
; eliminating all 3 variable XMM shifts and the rounding add from the inner loop.

; %1 = acc(0), %2 = step<<sa, %3 = desc<<sb, %4 = first col, %5 = width,
; %6 = xm_sa, %7 = xm_sb. Clobbers m6, m7.
%macro PLANAR_INIT 7
    vpbroadcastb    m6, [topq + %5]
    pand            m6, m5                      ; top[w]
    pmullw          m6, [pw_asc + (%4) * 2]     ; (x+1)*top[w]
    psllw           m6, %7                      ; ((x+1)*top[w]) << sb

    vpbroadcastb    %1, [leftq + hq]
    pand            %1, m5                      ; left[h]
    pmovzxbw        m7, [topq + %4]             ; top[x]
    psubw           %2, %1, m7                  ; left[h] - top[x]
    psllw           %2, %6                      ; step << sa

    lea           tmpd, [hq - 1]
    movd           xm3, tmpd
    vpbroadcastw    m3, xm3
    pmullw          m7, m3                      ; (h-1)*top[x]
    paddw           %1, m7                      ; A(0)
    psllw           %1, %6                      ; A(0) << sa
    paddw           %1, m6                      ; acc(0) = (A(0)<<sa) + ((x+1)*top[w]<<sb)

    movu            %3, [pw_desc + (64 - %5 + %4) * 2]
    psllw           %3, %7                      ; (w - 1 - x) << sb
%endmacro

; 2-row unrolled group for widths <= 16 (w = 4, 8, 16), with h == 1 ISP path.
%macro PLANAR_GROUP 2 ; width, first_col
    PLANAR_INIT     m0, m1, m2, %2, %1, xm8, xm9
    lea           srcq, [baseq + %2]
    xor             yd, yd
    cmp             hd, 1
    je %%row1
%%loop:
    vpbroadcastb    m3, [leftq + yq]
    vpbroadcastb    m6, [leftq + yq + 1]
    pand            m3, m5
    pand            m6, m5
    pmullw          m7, m3, m2
    paddw           m7, m0
    paddw           m0, m1
    pmulhrsw        m7, m4
    pmullw          m6, m2
    paddw           m6, m0
    paddw           m0, m1
    pmulhrsw        m6, m4
    packuswb        m7, m6
%if %1 == 4
    movd          [srcq], xm7
    pextrd [srcq+strideq], xm7, 2
%elif %1 == 8
    movq          [srcq], xm7
    movhps [srcq+strideq], xm7
%else
    vpermq          m7, m7, q3120
    movu          [srcq], xm7
    vextracti128 [srcq+strideq], m7, 1
%endif
    lea           srcq, [srcq + strideq * 2]
    add             yd, 2
    cmp             yd, hd
    jl %%loop
    jmp %%done
%%row1:
    vpbroadcastb    m3, [leftq]
    pand            m3, m5
    pmullw          m7, m3, m2
    paddw           m7, m0
    pmulhrsw        m7, m4
    packuswb        m7, m7
%if %1 == 4
    movd          [srcq], xm7
%elif %1 == 8
    movq          [srcq], xm7
%else
    vpermq          m7, m7, q3120
    movu          [srcq], xm7
%endif
%%done:
%endmacro

; Two adjacent groups of 16 columns (32 cols/pass) for w = 32, 64.
%macro PLANAR_GROUP2 2 ; width, first_col
    PLANAR_INIT     m0,  m1,  m2,  %2,      %1, xm8, xm9
    PLANAR_INIT     m10, m11, m12, %2 + 16, %1, xm8, xm9
    lea           srcq, [baseq + %2]
    xor             yd, yd
%%loop:
    vpbroadcastb    m3, [leftq + yq]
    pand            m3, m5
    pmullw          m7, m3, m2
    pmullw          m6, m3, m12
    paddw           m7, m0
    paddw           m6, m10
    pmulhrsw        m7, m4
    pmulhrsw        m6, m4
    packuswb        m7, m6
    vpermq          m7, m7, q3120
    movu        [srcq], m7
    paddw           m0, m1
    paddw          m10, m11
    add           srcq, strideq
    inc             yd
    cmp             yd, hd
    jl %%loop
%endmacro

; %1 = width, %2 = log2(width)
%macro PRED_PLANAR 2
cglobal vvc_pred_planar_w%1_8, 6, 11, 10 + 3 * (%1 > 16), src, top, left, w, h, stride, base, y, tmp, sha, shb
    movsxdifnidn    hq, hd
    bsr           tmpd, hd                      ; logh
    mov          shad, %2
    sub          shad, tmpd                     ; logw - logh
    mov          shbd, tmpd
    sub          shbd, %2                       ; logh - logw
    xor           tmpd, tmpd
    test         shad, shad
    cmovs        shad, tmpd
    test         shbd, shbd
    cmovs        shbd, tmpd
    movd           xm8, shad
    movd           xm9, shbd
    mov           tmpd, %1
    cmp           tmpd, hd
    cmovl         tmpd, hd                      ; max(w,h) = 1 << sc
    bsr           tmpd, tmpd                    ; sc
    lea          baseq, [pw_hrsw_scale]
    vpbroadcastw    m4, [baseq + tmpq * 2]      ; 1 << (14 - sc)
    mova            m5, [pw_255]
    mov          baseq, srcq
%if %1 <= 16
    PLANAR_GROUP %1, 0
%else
%assign %%c 0
%rep %1 / 32
    PLANAR_GROUP2 %1, %%c
%assign %%c %%c + 32
%endrep
%endif
    RET
%endmacro

INIT_XMM avx2
PRED_PLANAR  4, 2
PRED_PLANAR  8, 3
INIT_YMM avx2
PRED_PLANAR 16, 4
PRED_PLANAR 32, 5
PRED_PLANAR 64, 6

;-----------------------------------------------------------------------------
; void ff_vvc_pred_planar_w<w>_16_avx2(uint8_t *src, const uint8_t *top,
;                                      const uint8_t *left, int w, int h,
;                                      ptrdiff_t stride)
; 10-bit and 12-bit planar intra prediction (stride is in pixels).
; Exact 32-bit arithmetic with hoisted rounding offset (1 << (sc - 1)).
;-----------------------------------------------------------------------------

; %1 = acc(0), %2 = step<<sa, %3 = desc<<sb, %4 = first_col, %5 = width
; Uses m4 = rnd_off (1<<(sc-1)), xm8 = sa, xm9 = sb. Clobbers m3, m6, m7, tmpd.
%macro PLANAR16_INIT 5
    movzx         tmpd, word [topq + (%5) * 2]
    movd           xm6, tmpd
    vpbroadcastd    m6, xm6                     ; top[w]
    pmulld          m6, [pd_asc + (%4) * 4]     ; (x+1)*top[w]
    pslld           m6, xm9                     ; ((x+1)*top[w]) << sb
    paddd           m6, m4                      ; + rnd_off

    movzx         tmpd, word [leftq + hq * 2]
    movd         xm_a0, tmpd
    vpbroadcastd    %1, xm_a0                   ; left[h]
    pmovzxwd        m7, [topq + (%4) * 2]       ; top[x]
    psubd           %2, %1, m7                  ; left[h] - top[x]
    pslld           %2, xm8                     ; step << sa

    lea           tmpd, [hq - 1]
    movd           xm3, tmpd
    vpbroadcastd    m3, xm3                     ; h - 1
    pmulld          m7, m3                      ; (h-1)*top[x]
    paddd           %1, m7                      ; A(0)
    pslld           %1, xm8                     ; A(0) << sa
    paddd           %1, m6                      ; acc(0)

    movu            %3, [pd_desc + (64 - %5 + %4) * 4]
    pslld           %3, xm9                     ; (w - 1 - x) << sb
%endmacro

%macro PLANAR16_GROUP 2 ; width (4 or 8), first_col
%define xm_a0 xm0
    PLANAR16_INIT   m0, m1, m2, %2, %1
    lea           srcq, [baseq + (%2) * 2]
    xor             yd, yd
    cmp             hd, 1
    je %%row1
%%loop:
    movzx         tmpd, word [leftq + yq * 2]
    movd           xm3, tmpd
    vpbroadcastd    m3, xm3
    movzx         tmpd, word [leftq + yq * 2 + 2]
    movd           xm6, tmpd
    vpbroadcastd    m6, xm6

    pmulld          m7, m3, m2
    paddd           m7, m0
    paddd           m0, m1
    psrld           m7, xm5

    pmulld          m6, m2
    paddd           m6, m0
    paddd           m0, m1
    psrld           m6, xm5

    packusdw        m7, m6
%if %1 == 4
    movq          [srcq], xm7
    movhps [srcq+strideq], xm7
%else
    vpermq          m7, m7, q3120
    movu          [srcq], xm7
    vextracti128 [srcq+strideq], m7, 1
%endif
    lea           srcq, [srcq + strideq * 2]
    add             yd, 2
    cmp             yd, hd
    jl %%loop
    jmp %%done
%%row1:
    movzx         tmpd, word [leftq]
    movd           xm3, tmpd
    vpbroadcastd    m3, xm3
    pmulld          m7, m3, m2
    paddd           m7, m0
    psrld           m7, xm5
    packusdw        m7, m7
%if %1 == 4
    movq          [srcq], xm7
%else
    vpermq          m7, m7, q3120
    movu          [srcq], xm7
%endif
%%done:
%endmacro

%macro PLANAR16_GROUP2 2 ; width (16, 32, 64), first_col
%define xm_a0 xm0
    PLANAR16_INIT   m0,  m1,  m2,  %2,     %1
%define xm_a0 xm10
    PLANAR16_INIT   m10, m11, m12, %2 + 8, %1
    lea           srcq, [baseq + (%2) * 2]
    xor             yd, yd
%%loop:
    movzx         tmpd, word [leftq + yq * 2]
    movd           xm3, tmpd
    vpbroadcastd    m3, xm3
    pmulld          m7, m3, m2
    pmulld          m6, m3, m12
    paddd           m7, m0
    paddd           m6, m10
    psrld           m7, xm5
    psrld           m6, xm5
    packusdw        m7, m6
    vpermq          m7, m7, q3120
    movu        [srcq], m7
    paddd           m0, m1
    paddd          m10, m11
    add           srcq, strideq
    inc             yd
    cmp             yd, hd
    jl %%loop
%endmacro

%macro PRED_PLANAR16 2 ; width, log2(width)
cglobal vvc_pred_planar_w%1_16, 6, 11, 10 + 3 * (%1 > 8), src, top, left, w, h, stride, base, y, tmp, sha, shb
    movsxdifnidn    hq, hd
    add        strideq, strideq                 ; byte stride
    bsr           tmpd, hd                      ; logh
    mov           shad, %2
    sub           shad, tmpd                    ; logw - logh
    mov           shbd, tmpd
    sub           shbd, %2                      ; logh - logw
    xor           tmpd, tmpd
    test          shad, shad
    cmovs         shad, tmpd
    test          shbd, shbd
    cmovs         shbd, tmpd
    movd           xm8, shad                    ; sa
    movd           xm9, shbd                    ; sb

    mov           tmpd, %1
    cmp           tmpd, hd
    cmovl         tmpd, hd                      ; max(w, h) = 1 << max_log = 1 << (sc - 1)
    movd           xm4, tmpd
    vpbroadcastd    m4, xm4                     ; rnd_off = max(w, h) = 1 << (sc - 1)
    bsr           tmpd, tmpd                    ; max_log
    inc           tmpd                          ; sc = max_log + 1
    movd           xm5, tmpd                    ; shift count
    mov          baseq, srcq
%if %1 <= 8
    PLANAR16_GROUP %1, 0
%else
%assign %%c 0
%rep %1 / 16
    PLANAR16_GROUP2 %1, %%c
%assign %%c %%c + 16
%endrep
%endif
    RET
%endmacro

INIT_XMM avx2
PRED_PLANAR16  4, 2
INIT_YMM avx2
PRED_PLANAR16  8, 3
PRED_PLANAR16 16, 4
PRED_PLANAR16 32, 5
PRED_PLANAR16 64, 6

;-----------------------------------------------------------------------------
; Shared constant-row fill helper for pred_v and pred_dc
; Inputs: srcq = dst, wd = byte_width (2,4,8,16,32,64,128), hd = height,
;         strideq = byte_stride, m0 (and m1..m3 for pred_v) loaded.
;-----------------------------------------------------------------------------
%macro FILL_CONST_ROWS 4 ; src, stride, h, tmp_s2
    cmp             wd, 32
    je %%w32
    jg %%w_gt32
    cmp             wd, 16
    je %%w16
    cmp             wd, 8
    je %%w8
    cmp             wd, 4
    je %%w4
    ; bw == 2
    movd          tmpd, xm0
%%l2:
    mov        [%1], tmpw
    add             %1, %2
    dec             %3
    jnz %%l2
    RET
%%w4:
    movd          tmpd, xm0
    sub             %3, 4
    jl %%w4_tail
    lea             %4, [%2 * 2]
%%l4_4:
    mov           [%1], tmpd
    mov      [%1 + %2], tmpd
    mov      [%1 + %4], tmpd
    add             %1, %2
    mov      [%1 + %4], tmpd
    lea             %1, [%1 + %2 * 2]
    add             %1, %2
    sub             %3, 4
    jge %%l4_4
%%w4_tail:
    add             %3, 4
    jz %%done
%%l4_1:
    mov           [%1], tmpd
    add             %1, %2
    dec             %3
    jnz %%l4_1
    RET
%%w8:
    sub             %3, 4
    jl %%w8_tail
    lea             %4, [%2 * 2]
%%l8_4:
    movq          [%1], xm0
    movq     [%1 + %2], xm0
    movq     [%1 + %4], xm0
    add             %1, %2
    movq     [%1 + %4], xm0
    lea             %1, [%1 + %2 * 2]
    add             %1, %2
    sub             %3, 4
    jge %%l8_4
%%w8_tail:
    add             %3, 4
    jz %%done
%%l8_1:
    movq          [%1], xm0
    add             %1, %2
    dec             %3
    jnz %%l8_1
    RET
%%w16:
    sub             %3, 4
    jl %%w16_tail
    lea             %4, [%2 * 2]
%%l16_4:
    movu          [%1], xm0
    movu     [%1 + %2], xm0
    movu     [%1 + %4], xm0
    add             %1, %2
    movu     [%1 + %4], xm0
    lea             %1, [%1 + %2 * 2]
    add             %1, %2
    sub             %3, 4
    jge %%l16_4
%%w16_tail:
    add             %3, 4
    jz %%done
%%l16_1:
    movu          [%1], xm0
    add             %1, %2
    dec             %3
    jnz %%l16_1
    RET
%%w32:
    sub             %3, 4
    jl %%w32_tail
    lea             %4, [%2 * 2]
%%l32_4:
    movu          [%1], m0
    movu     [%1 + %2], m0
    movu     [%1 + %4], m0
    add             %1, %2
    movu     [%1 + %4], m0
    lea             %1, [%1 + %2 * 2]
    add             %1, %2
    sub             %3, 4
    jge %%l32_4
%%w32_tail:
    add             %3, 4
    jz %%done
%%l32_1:
    movu          [%1], m0
    add             %1, %2
    dec             %3
    jnz %%l32_1
    RET
%%w_gt32:
    cmp             wd, 64
    je %%w64
    ; bw == 128
%%l128:
    movu      [%1 +  0], m0
    movu      [%1 + 32], m0
    movu      [%1 + 64], m0
    movu      [%1 + 96], m0
    add             %1, %2
    dec             %3
    jnz %%l128
    RET
%%w64:
    sub             %3, 2
    jl %%w64_tail
%%l64_2:
    movu      [%1 +  0], m0
    movu      [%1 + 32], m0
    movu [%1 + %2 +  0], m0
    movu [%1 + %2 + 32], m0
    lea             %1, [%1 + %2 * 2]
    sub             %3, 2
    jge %%l64_2
%%w64_tail:
    add             %3, 2
    jz %%done
    movu      [%1 +  0], m0
    movu      [%1 + 32], m0
%%done:
    RET
%endmacro

;-----------------------------------------------------------------------------
; void ff_vvc_pred_v_{8,16}_avx2(uint8_t *src, const uint8_t *top,
;                                int w, int h, ptrdiff_t stride)
;-----------------------------------------------------------------------------
%macro PRED_V 1 ; bpc (8 or 16)
INIT_YMM avx2
cglobal vvc_pred_v_%1, 5, 7, 4, src, top, w, h, stride, s2, tmp
%if %1 == 16
    add             wd, wd
    add        strideq, strideq
%endif
    cmp             wd, 32
    je .w32
    jg .w_gt32
    cmp             wd, 16
    je .w16
    cmp             wd, 8
    je .w8
    cmp             wd, 4
    je .w4
    ; bw == 2
    movzx         tmpd, word [topq]
.l2:
    mov         [srcq], tmpw
    add           srcq, strideq
    dec             hd
    jnz .l2
    RET
.w4:
    mov           tmpd, [topq]
    sub             hd, 4
    jl .w4_tail
    lea            s2q, [strideq * 2]
.l4_4:
    mov         [srcq], tmpd
    mov [srcq+strideq], tmpd
    mov [srcq + s2q], tmpd
    add           srcq, strideq
    mov [srcq + s2q], tmpd
    lea           srcq, [srcq + strideq * 2]
    add           srcq, strideq
    sub             hd, 4
    jge .l4_4
.w4_tail:
    add             hd, 4
    jz .done
.l4_1:
    mov         [srcq], tmpd
    add           srcq, strideq
    dec             hd
    jnz .l4_1
    RET
.w8:
    mov           tmpq, [topq]
    sub             hd, 4
    jl .w8_tail
    lea            s2q, [strideq * 2]
.l8_4:
    mov         [srcq], tmpq
    mov [srcq+strideq], tmpq
    mov [srcq + s2q], tmpq
    add           srcq, strideq
    mov [srcq + s2q], tmpq
    lea           srcq, [srcq + strideq * 2]
    add           srcq, strideq
    sub             hd, 4
    jge .l8_4
.w8_tail:
    add             hd, 4
    jz .done
.l8_1:
    mov         [srcq], tmpq
    add           srcq, strideq
    dec             hd
    jnz .l8_1
    RET
.w16:
    movu           xm0, [topq]
    sub             hd, 4
    jl .w16_tail
    lea            s2q, [strideq * 2]
.l16_4:
    movu        [srcq], xm0
    movu [srcq+strideq], xm0
    movu [srcq + s2q], xm0
    add           srcq, strideq
    movu [srcq + s2q], xm0
    lea           srcq, [srcq + strideq * 2]
    add           srcq, strideq
    sub             hd, 4
    jge .l16_4
.w16_tail:
    add             hd, 4
    jz .done
.l16_1:
    movu        [srcq], xm0
    add           srcq, strideq
    dec             hd
    jnz .l16_1
    RET
.w32:
    movu            m0, [topq]
    sub             hd, 4
    jl .w32_tail
    lea            s2q, [strideq * 2]
.l32_4:
    movu        [srcq], m0
    movu [srcq+strideq], m0
    movu [srcq + s2q], m0
    add           srcq, strideq
    movu [srcq + s2q], m0
    lea           srcq, [srcq + strideq * 2]
    add           srcq, strideq
    sub             hd, 4
    jge .l32_4
.w32_tail:
    add             hd, 4
    jz .done
.l32_1:
    movu        [srcq], m0
    add           srcq, strideq
    dec             hd
    jnz .l32_1
    RET
.w_gt32:
    cmp             wd, 64
    je .w64
    ; bw == 128
    movu            m0, [topq +  0]
    movu            m1, [topq + 32]
    movu            m2, [topq + 64]
    movu            m3, [topq + 96]
.l128:
    movu    [srcq +  0], m0
    movu    [srcq + 32], m1
    movu    [srcq + 64], m2
    movu    [srcq + 96], m3
    add           srcq, strideq
    dec             hd
    jnz .l128
    RET
.w64:
    movu            m0, [topq +  0]
    movu            m1, [topq + 32]
    sub             hd, 2
    jl .w64_tail
.l64_2:
    movu    [srcq +  0], m0
    movu    [srcq + 32], m1
    movu [srcq+strideq+ 0], m0
    movu [srcq+strideq+32], m1
    lea           srcq, [srcq + strideq * 2]
    sub             hd, 2
    jge .l64_2
.w64_tail:
    add             hd, 2
    jz .done
    movu    [srcq +  0], m0
    movu    [srcq + 32], m1
.done:
    RET
%endmacro

PRED_V  8
PRED_V 16

;-----------------------------------------------------------------------------
; void ff_vvc_pred_h_{8,16}_avx2(uint8_t *src, const uint8_t *left,
;                                int w, int h, ptrdiff_t stride)
;-----------------------------------------------------------------------------
%macro PRED_H_STORE_ROW 3 ; reg, ptr, bw
%if %3 == 4
    movd          [%2], xm%1
%elif %3 == 8
    movq          [%2], xm%1
%elif %3 == 16
    movu          [%2], xm%1
%elif %3 == 32
    movu          [%2], m%1
%elif %3 == 64
    movu      [%2 + 0], m%1
    movu     [%2 + 32], m%1
%elif %3 == 128
    movu      [%2 + 0], m%1
    movu     [%2 + 32], m%1
    movu     [%2 + 64], m%1
    movu     [%2 + 96], m%1
%endif
%endmacro

%macro PRED_H_LOOP 2 ; bpc, bw
%if %1 == 8
    %define BCAST vpbroadcastb
    %define STEP 1
%else
    %define BCAST vpbroadcastw
    %define STEP 2
%endif
    sub             hd, 4
    jl %%tail
    lea            s2q, [strideq * 2]
%%loop4:
    BCAST           m0, [leftq + 0 * STEP]
    BCAST           m1, [leftq + 1 * STEP]
    BCAST           m2, [leftq + 2 * STEP]
    BCAST           m3, [leftq + 3 * STEP]
    add          leftq, 4 * STEP
    PRED_H_STORE_ROW 0, srcq, %2
    PRED_H_STORE_ROW 1, srcq + strideq, %2
    PRED_H_STORE_ROW 2, srcq + s2q, %2
    add           srcq, strideq
    PRED_H_STORE_ROW 3, srcq + s2q, %2
    lea           srcq, [srcq + strideq * 2]
    add           srcq, strideq
    sub             hd, 4
    jge %%loop4
%%tail:
    add             hd, 4
    jz %%done
%%loop1:
    BCAST           m0, [leftq]
    add          leftq, STEP
    PRED_H_STORE_ROW 0, srcq, %2
    add           srcq, strideq
    dec             hd
    jnz %%loop1
%%done:
    RET
%endmacro

%macro PRED_H 1 ; bpc (8 or 16)
INIT_YMM avx2
cglobal vvc_pred_h_%1, 5, 7, 4, src, left, w, h, stride, s2, tmp
%if %1 == 16
    add             wd, wd
    add        strideq, strideq
%endif
    cmp             wd, 32
    je .w32
    jg .w_gt32
    cmp             wd, 16
    je .w16
    cmp             wd, 8
    je .w8
    cmp             wd, 4
    je .w4
    ; bw == 2 (8-bit w==2)
.l2:
    movzx         tmpd, byte [leftq]
    inc          leftq
    imul          tmpd, 0x0101
    mov         [srcq], tmpw
    add           srcq, strideq
    dec             hd
    jnz .l2
    RET
.w4:
    PRED_H_LOOP %1, 4
.w8:
    PRED_H_LOOP %1, 8
.w16:
    PRED_H_LOOP %1, 16
.w32:
    PRED_H_LOOP %1, 32
.w_gt32:
    cmp             wd, 64
    je .w64
    PRED_H_LOOP %1, 128
.w64:
    PRED_H_LOOP %1, 64
%endmacro

PRED_H  8
PRED_H 16

;-----------------------------------------------------------------------------
; void ff_vvc_pred_dc_{8,16}_avx2(uint8_t *src, const uint8_t *top,
;                                 const uint8_t *left, int w, int h,
;                                 ptrdiff_t stride)
;-----------------------------------------------------------------------------

; Sum %2 unsigned bytes at [%1] into %3d. Assumes m3 == 0. Clobbers m0, m1.
%macro SUM_U8 3 ; ptr, len_d, out_d
    cmp             %2, 16
    je %%s16
    jg %%s_gt16
    cmp             %2, 8
    je %%s8
    cmp             %2, 4
    je %%s4
    movzx           %3, byte [%1]
    movzx         tmpd, byte [%1 + 1]
    add             %3, tmpd
    jmp %%done
%%s4:
    movd           xm0, [%1]
    psadbw         xm0, xm3
    movd            %3, xm0
    jmp %%done
%%s8:
    movq           xm0, [%1]
    psadbw         xm0, xm3
    movd            %3, xm0
    jmp %%done
%%s16:
    psadbw         xm0, xm3, [%1]
    movhlps        xm1, xm0
    paddq          xm0, xm1
    movd            %3, xm0
    jmp %%done
%%s_gt16:
    cmp             %2, 32
    je %%s32
    psadbw          m0, m3, [%1]
    psadbw          m1, m3, [%1 + 32]
    paddq           m0, m1
    jmp %%red_y
%%s32:
    psadbw          m0, m3, [%1]
%%red_y:
    vextracti128   xm1, m0, 1
    paddq          xm0, xm1
    movhlps        xm1, xm0
    paddq          xm0, xm1
    movd            %3, xm0
%%done:
%endmacro

; Sum %2 unsigned 16-bit words at [%1] into %3d. Assumes m3 == pw_1. Clobbers m0, m1.
%macro SUM_U16 3 ; ptr, len_d, out_d
    cmp             %2, 16
    je %%s16
    jg %%s_gt16
    cmp             %2, 8
    je %%s8
    cmp             %2, 4
    je %%s4
    movzx           %3, word [%1]
    movzx         tmpd, word [%1 + 2]
    add             %3, tmpd
    jmp %%done
%%s4:
    movq           xm0, [%1]
    pmaddwd        xm0, xm3
    pshufd         xm1, xm0, q0001
    paddd          xm0, xm1
    movd            %3, xm0
    jmp %%done
%%s8:
    pmaddwd        xm0, xm3, [%1]
    pshufd         xm1, xm0, q1032
    paddd          xm0, xm1
    pshufd         xm1, xm0, q0001
    paddd          xm0, xm1
    movd            %3, xm0
    jmp %%done
%%s_gt16:
    cmp             %2, 32
    je %%s32
    movu            m0, [%1]
    paddw           m0, [%1 + 32]
    paddw           m0, [%1 + 64]
    paddw           m0, [%1 + 96]
    pmaddwd         m0, m3
    jmp %%red_y
%%s32:
    movu            m0, [%1]
    paddw           m0, [%1 + 32]
    pmaddwd         m0, m3
    jmp %%red_y
%%s16:
    pmaddwd         m0, m3, [%1]
%%red_y:
    vextracti128   xm1, m0, 1
    paddd          xm0, xm1
    pshufd         xm1, xm0, q1032
    paddd          xm0, xm1
    pshufd         xm1, xm0, q0001
    paddd          xm0, xm1
    movd            %3, xm0
%%done:
%endmacro

INIT_YMM avx2
cglobal vvc_pred_dc_8, 6, 9, 4, src, top, left, w, h, stride, sum, cnt, tmp
    pxor            m3, m3
    cmp             wd, hd
    jg .top_only
    jl .left_only
    SUM_U8        topq, wd, sumd
    SUM_U8       leftq, hd, cntd
    add           sumd, cntd
    lea           cntd, [wq * 2]
    jmp .finish
.top_only:
    SUM_U8        topq, wd, sumd
    mov           cntd, wd
    jmp .finish
.left_only:
    SUM_U8       leftq, hd, sumd
    mov           cntd, hd
.finish:
    mov           tmpd, cntd
    shr           tmpd, 1
    add           sumd, tmpd
    bsr           tmpd, cntd
    movd           xm0, sumd
    movd           xm1, tmpd
    psrld          xm0, xm1
    vpbroadcastb    m0, xm0
    FILL_CONST_ROWS srcq, strideq, hd, sumq

INIT_YMM avx2
cglobal vvc_pred_dc_16, 6, 9, 4, src, top, left, w, h, stride, sum, cnt, tmp
    mova            m3, [pw_1_intra]
    cmp             wd, hd
    jg .top_only
    jl .left_only
    SUM_U16       topq, wd, sumd
    SUM_U16      leftq, hd, cntd
    add           sumd, cntd
    lea           cntd, [wq * 2]
    jmp .finish
.top_only:
    SUM_U16       topq, wd, sumd
    mov           cntd, wd
    jmp .finish
.left_only:
    SUM_U16      leftq, hd, sumd
    mov           cntd, hd
.finish:
    mov           tmpd, cntd
    shr           tmpd, 1
    add           sumd, tmpd
    bsr           tmpd, cntd
    movd           xm0, sumd
    movd           xm1, tmpd
    psrld          xm0, xm1
    vpbroadcastw    m0, xm0
    add             wd, wd
    add        strideq, strideq
    FILL_CONST_ROWS srcq, strideq, hd, sumq

;-----------------------------------------------------------------------------
; MIP matrix-vector multiplication kernels (all bit depths 8/10/12)
; void ff_vvc_mip_matmul_{4,8,7}_avx2(uint16_t *dst, const int16_t *reduced,
;                                     const uint8_t *matrix, int ow,
;                                     int temp0, int max_val)
;-----------------------------------------------------------------------------

INIT_YMM avx2
cglobal vvc_mip_matmul_4, 6, 6, 8, dst, red, mat, ow, temp0, maxv
    vpbroadcastq    m0, [redq]                  ; 4x (r0, r1, r2, r3)
    movd           xm4, owd
    vpbroadcastd    m4, xm4
    movd           xm5, temp0d
    vpbroadcastd    m5, xm5
    movd           xm6, maxvd
    vpbroadcastd    m6, xm6
    pxor            m7, m7

    ; Rows 0..7
    pmovzxbw        m1, [matq +  0]             ; rows 0..3
    pmaddwd         m1, m0
    pmovzxbw        m2, [matq + 16]             ; rows 4..7
    pmaddwd         m2, m0
    phaddd          m1, m2                      ; lo:[0,1,4,5], hi:[2,3,6,7]
    vpermq          m1, m1, q3120               ; [0..7]
    paddd           m1, m4
    psrad           m1, 6
    paddd           m1, m5
    pmaxsd          m1, m7
    pminsd          m1, m6

    ; Rows 8..15
    pmovzxbw        m2, [matq + 32]             ; rows 8..11
    pmaddwd         m2, m0
    pmovzxbw        m3, [matq + 48]             ; rows 12..15
    pmaddwd         m3, m0
    phaddd          m2, m3
    vpermq          m2, m2, q3120               ; [8..15]
    paddd           m2, m4
    psrad           m2, 6
    paddd           m2, m5
    pmaxsd          m2, m7
    pminsd          m2, m6

    packusdw        m1, m2
    vpermq          m1, m1, q3120
    movu        [dstq], m1
    RET

; Helper: finish 8 dot-products of 8-elem rows in m1, m2, m3, m8 -> m1 in order [0..7]
%macro MIP8_REDUCE_8ROWS 0
    phaddd          m1, m2                      ; lo:[r0a,r0b,r2a,r2b], hi:[r1a,r1b,r3a,r3b]
    phaddd          m3, m8                      ; lo:[r4a,r4b,r6a,r6b], hi:[r5a,r5b,r7a,r7b]
    phaddd          m1, m3                      ; lo:[r0,r2,r4,r6], hi:[r1,r3,r5,r7]
    vextracti128   xm2, m1, 1                   ; [r1,r3,r5,r7]
    punpckldq      xm3, xm1, xm2                ; [r0,r1,r2,r3]
    punpckhdq      xm1, xm1, xm2                ; [r4,r5,r6,r7]
    vinserti128     m1, m3, xm1, 1              ; [r0..r7]
    paddd           m1, m4
    psrad           m1, 6
    paddd           m1, m5
    pmaxsd          m1, m7
    pminsd          m1, m6
%endmacro

INIT_YMM avx2
cglobal vvc_mip_matmul_8, 6, 6, 10, dst, red, mat, ow, temp0, maxv
    vbroadcasti128  m0, [redq]                  ; 2x (r0..r7)
    movd           xm4, owd
    vpbroadcastd    m4, xm4
    movd           xm5, temp0d
    vpbroadcastd    m5, xm5
    movd           xm6, maxvd
    vpbroadcastd    m6, xm6
    pxor            m7, m7

    ; Rows 0..7
    pmovzxbw        m1, [matq +  0]
    pmaddwd         m1, m0
    pmovzxbw        m2, [matq + 16]
    pmaddwd         m2, m0
    pmovzxbw        m3, [matq + 32]
    pmaddwd         m3, m0
    pmovzxbw        m8, [matq + 48]
    pmaddwd         m8, m0
    MIP8_REDUCE_8ROWS
    mova            m9, m1

    ; Rows 8..15
    pmovzxbw        m1, [matq + 64]
    pmaddwd         m1, m0
    pmovzxbw        m2, [matq + 80]
    pmaddwd         m2, m0
    pmovzxbw        m3, [matq + 96]
    pmaddwd         m3, m0
    pmovzxbw        m8, [matq + 112]
    pmaddwd         m8, m0
    MIP8_REDUCE_8ROWS

    packusdw        m9, m1
    vpermq          m9, m9, q3120
    movu        [dstq], m9
    RET

; Load 2 rows of 7 bytes (with red[7] == 0) at matq + %2 and matq + %2 + 7
%macro MIP7_LOAD_PAIR 2 ; dst_reg, off
    movq         xm%1, [matq + %2]
    movq          xm9, [matq + %2 + 7]
    punpcklqdq   xm%1, xm9
    pmovzxbw      m%1, xm%1
    pmaddwd       m%1, m0
%endmacro

INIT_YMM avx2
cglobal vvc_mip_matmul_7, 6, 7, 10, dst, red, mat, ow, temp0, maxv, cnt
    vbroadcasti128  m0, [redq]                  ; 2x (r0..r6, 0)
    movd           xm4, owd
    vpbroadcastd    m4, xm4
    movd           xm5, temp0d
    vpbroadcastd    m5, xm5
    movd           xm6, maxvd
    vpbroadcastd    m6, xm6
    pxor            m7, m7

    mov           cntd, 7                       ; 7 * 8 = 56 rows (safe +1 read)
.loop:
    MIP7_LOAD_PAIR   1,  0
    MIP7_LOAD_PAIR   2, 14
    MIP7_LOAD_PAIR   3, 28
    MIP7_LOAD_PAIR   8, 42
    MIP8_REDUCE_8ROWS
    packusdw        m1, m1
    vpermq          m1, m1, q3120
    movu        [dstq], xm1
    add           matq, 56
    add           dstq, 16
    dec           cntd
    jnz .loop

    ; Final 8 rows (56..63): row 63 ends at matq + 56, avoid over-read!
    MIP7_LOAD_PAIR   1,  0
    MIP7_LOAD_PAIR   2, 14
    MIP7_LOAD_PAIR   3, 28
    movq           xm8, [matq + 42]             ; row 62 (bytes 434..441)
    movq           xm9, [matq + 48]             ; bytes 440..447
    psrldq         xm9, 1                       ; row 63 in bytes 0..6, 0 in byte 7
    punpcklqdq     xm8, xm9
    pmovzxbw        m8, xm8
    pmaddwd         m8, m0
    MIP8_REDUCE_8ROWS
    packusdw        m1, m1
    vpermq          m1, m1, q3120
    movu        [dstq], xm1
    RET

;-----------------------------------------------------------------------------
; MIP vertical 1D upsampling (all widths 4..64, up_ver in {2, 4, 8, 16})
; void ff_vvc_mip_upsample_v_{8,16}_avx2(uint8_t *src, const uint8_t *top,
;                                        int w, int pred_size, int up_ver,
;                                        ptrdiff_t stride)
;-----------------------------------------------------------------------------
%macro MIP_UP_V 1 ; bpc (8 or 16)
INIT_YMM avx2
cglobal vvc_mip_upsample_v_%1, 6, 12, 8, src, top, w, psize, upv, stride, bef, aft, row, k, x, tmp
%if %1 == 16
    add        strideq, strideq                 ; byte stride
%endif
    movsxdifnidn  upvq, upvd
    mov           befq, topq
    mov           tmpq, upvq
    dec           tmpq
    imul          tmpq, strideq
    lea           aftq, [srcq + tmpq]           ; src + (up_ver - 1) * stride

    cmp           upvd, 2
    je .up2

    ; General up_ver in {4, 8, 16}
    mov           tmpd, upvd
    shr           tmpd, 1
    movd           xm5, tmpd
    vpbroadcastw    m5, xm5                     ; rnd = up_ver / 2
    bsr           tmpd, upvd
    movd           xm6, tmpd                    ; shift = log2(up_ver)

.seg_loop:
    mov             kd, 1
    mov           rowq, srcq
.k_loop:
    mov           tmpd, upvd
    sub           tmpd, kd
    movd           xm3, tmpd
    vpbroadcastw    m3, xm3                     ; factor - k
    movd           xm4, kd
    vpbroadcastw    m4, xm4                     ; k

    xor             xd, xd
    cmp             wd, 16
    jl .k_lt16
.k_x16:
%if %1 == 8
    pmovzxbw        m0, [befq + xq]
    pmovzxbw        m1, [aftq + xq]
%else
    movu            m0, [befq + xq * 2]
    movu            m1, [aftq + xq * 2]
%endif
    pmullw          m0, m3
    pmullw          m1, m4
    paddw           m0, m1
    paddw           m0, m5
    psrlw           m0, xm6
%if %1 == 8
    packuswb        m0, m0
    vpermq          m0, m0, q3120
    movu   [rowq + xq], xm0
%else
    movu [rowq + xq*2], m0
%endif
    add             xd, 16
    cmp             xd, wd
    jl .k_x16
    jmp .k_next

.k_lt16:
    cmp             wd, 8
    je .k_w8
    ; w == 4
%if %1 == 8
    movd           xm0, [befq]
    movd           xm1, [aftq]
    pmovzxbw       xm0, xm0
    pmovzxbw       xm1, xm1
%else
    movq           xm0, [befq]
    movq           xm1, [aftq]
%endif
    pmullw         xm0, xm3
    pmullw         xm1, xm4
    paddw          xm0, xm1
    paddw          xm0, xm5
    psrlw          xm0, xm6
%if %1 == 8
    packuswb       xm0, xm0
    movd        [rowq], xm0
%else
    movq        [rowq], xm0
%endif
    jmp .k_next

.k_w8:
%if %1 == 8
    pmovzxbw       xm0, [befq]
    pmovzxbw       xm1, [aftq]
%else
    movu           xm0, [befq]
    movu           xm1, [aftq]
%endif
    pmullw         xm0, xm3
    pmullw         xm1, xm4
    paddw          xm0, xm1
    paddw          xm0, xm5
    psrlw          xm0, xm6
%if %1 == 8
    packuswb       xm0, xm0
    movq        [rowq], xm0
%else
    movu        [rowq], xm0
%endif

.k_next:
    add           rowq, strideq
    inc             kd
    cmp             kd, upvd
    jl .k_loop

    mov           befq, aftq
    lea           srcq, [aftq + strideq]
    mov           tmpq, upvq
    imul          tmpq, strideq
    add           aftq, tmpq
    dec         psized
    jnz .seg_loop
    RET

.up2:
    ; Ultra-fast pavgb / pavgw path for up_ver == 2
.up2_seg:
    xor             xd, xd
%if %1 == 8
    cmp             wd, 32
    jl .up2_8_lt32
.up2_8_x32:
    movu            m0, [befq + xq]
    pavgb           m0, [aftq + xq]
    movu   [srcq + xq], m0
    add             xd, 32
    cmp             xd, wd
    jl .up2_8_x32
    jmp .up2_next
.up2_8_lt32:
    cmp             wd, 16
    je .up2_8_w16
    cmp             wd, 8
    je .up2_8_w8
    movd           xm0, [befq]
    movd           xm1, [aftq]
    pavgb          xm0, xm1
    movd        [srcq], xm0
    jmp .up2_next
.up2_8_w8:
    movq           xm0, [befq]
    movq           xm1, [aftq]
    pavgb          xm0, xm1
    movq        [srcq], xm0
    jmp .up2_next
.up2_8_w16:
    movu           xm0, [befq]
    pavgb          xm0, [aftq]
    movu        [srcq], xm0
%else
    cmp             wd, 16
    jl .up2_16_lt16
.up2_16_x16:
    movu            m0, [befq + xq * 2]
    pavgw           m0, [aftq + xq * 2]
    movu [srcq + xq*2], m0
    add             xd, 16
    cmp             xd, wd
    jl .up2_16_x16
    jmp .up2_next
.up2_16_lt16:
    cmp             wd, 8
    je .up2_16_w8
    movq           xm0, [befq]
    movq           xm1, [aftq]
    pavgw          xm0, xm1
    movq        [srcq], xm0
    jmp .up2_next
.up2_16_w8:
    movu           xm0, [befq]
    pavgw          xm0, [aftq]
    movu        [srcq], xm0
%endif
.up2_next:
    mov           befq, aftq
    lea           srcq, [aftq + strideq]
    lea           aftq, [aftq + strideq * 2]
    dec         psized
    jnz .up2_seg
    RET
%endmacro

MIP_UP_V  8
MIP_UP_V 16

;-----------------------------------------------------------------------------
; Angular intra prediction core (vertical direction; horizontal uses transpose)
; void ff_vvc_pred_angular_v_core_{8,10,12}_avx2(
;     uint8_t *dst, const uint8_t *top, intptr_t wh, ptrdiff_t stride,
;     int64_t pos_dp, const int8_t *filter_tbl)
;   wh     = (h << 16) | w    (w, h in {4, 8, 16, 32, 64})
;   pos_dp = ((uint64_t)(uint32_t)dp << 32) | (uint32_t)pos0
;   stride is in PIXELS.
;-----------------------------------------------------------------------------

; Copy %1 bytes from [refq] to [dstq] (bw in 4, 8, 16, 32, 64, 128)
%macro ANG_COPY_ROW 2 ; bpc, w_reg_d
    cmp             %2, 32
    je %%c32
    jg %%c_gt32
    cmp             %2, 16
    je %%c16
    cmp             %2, 8
    je %%c8
    ; 4 bytes
    mov           tmpd, [refq]
    mov         [dstq], tmpd
    jmp %%cdone
%%c8:
    movq           xm0, [refq]
    movq        [dstq], xm0
    jmp %%cdone
%%c16:
    movu           xm0, [refq]
    movu        [dstq], xm0
    jmp %%cdone
%%c32:
    movu            m0, [refq]
    movu        [dstq], m0
    jmp %%cdone
%%c_gt32:
    cmp             %2, 64
    je %%c64
    movu            m0, [refq +  0]
    movu            m1, [refq + 32]
    movu            m2, [refq + 64]
    movu            m3, [refq + 96]
    movu    [dstq +  0], m0
    movu    [dstq + 32], m1
    movu    [dstq + 64], m2
    movu    [dstq + 96], m3
    jmp %%cdone
%%c64:
    movu            m0, [refq +  0]
    movu            m1, [refq + 32]
    movu    [dstq +  0], m0
    movu    [dstq + 32], m1
%%cdone:
%endmacro

INIT_YMM avx2
cglobal vvc_pred_angular_v_core_8, 6, 12, 12, dst, top, dim, stride, posdp, ftbl, h, pos, dp, ref, x, tmp
    mov             hd, dimd
    shr             hd, 16
    and            dimd, 0xffff                  ; dimd = w (4..64)
    mov           posd, posdpd
    sar         posdpq, 32
    mov            dpd, posdpd
    test         ftblq, ftblq
    jz .chroma

    mova           m11, [pw_32_intra]
.luma_row:
    mov           tmpd, posd
    sar           tmpd, 5
    movsxd        tmpq, tmpd
    mov             xd, posd
    and             xd, 31                      ; fact
    add           posd, dpd
    test            xd, xd
    jnz .luma_filt
    cmp dword  [ftblq], 0x00004000              ; cubic {0, 64, 0, 0}?
    jne .luma_filt
    lea           refq, [topq + tmpq]
    ANG_COPY_ROW     8, dimd
    add           dstq, strideq
    dec             hd
    jnz .luma_row
    RET

.luma_filt:
    lea           refq, [topq + tmpq - 1]
    vpbroadcastw    m9, [ftblq + xq * 4 + 0]    ; [f0, f1]
    vpbroadcastw   m10, [ftblq + xq * 4 + 2]    ; [f2, f3]
    xor             xd, xd
    cmp            dimd, 32
    jl .l8_lt32
.l8_x32:
    movu            m0, [refq + xq + 0]
    movu            m1, [refq + xq + 1]
    movu            m2, [refq + xq + 2]
    movu            m3, [refq + xq + 3]
    punpcklbw       m4, m0, m1
    punpckhbw       m0, m1
    punpcklbw       m5, m2, m3
    punpckhbw       m2, m3
    pmaddubsw       m4, m9
    pmaddubsw       m5, m10
    paddsw          m4, m5
    paddw           m4, m11
    psraw           m4, 6
    pmaddubsw       m0, m9
    pmaddubsw       m2, m10
    paddsw          m0, m2
    paddw           m0, m11
    psraw           m0, 6
    packuswb        m4, m0
    movu   [dstq + xq], m4
    add             xd, 32
    cmp             xd, dimd
    jl .l8_x32
    add           dstq, strideq
    dec             hd
    jnz .luma_row
    RET

.l8_lt32:
    cmp            dimd, 16
    je .l8_w16
    cmp            dimd, 8
    je .l8_w8
    ; w == 4
    movd           xm0, [refq + 0]
    movd           xm1, [refq + 1]
    movd           xm2, [refq + 2]
    movd           xm3, [refq + 3]
    punpcklbw      xm0, xm1
    punpcklbw      xm2, xm3
    pmaddubsw      xm0, xm9
    pmaddubsw      xm2, xm10
    paddsw         xm0, xm2
    paddw          xm0, xm11
    psraw          xm0, 6
    packuswb       xm0, xm0
    movd        [dstq], xm0
    add           dstq, strideq
    dec             hd
    jnz .luma_row
    RET

.l8_w8:
    movq           xm0, [refq + 0]
    movq           xm1, [refq + 1]
    movq           xm2, [refq + 2]
    movq           xm3, [refq + 3]
    punpcklbw      xm0, xm1
    punpcklbw      xm2, xm3
    pmaddubsw      xm0, xm9
    pmaddubsw      xm2, xm10
    paddsw         xm0, xm2
    paddw          xm0, xm11
    psraw          xm0, 6
    packuswb       xm0, xm0
    movq        [dstq], xm0
    add           dstq, strideq
    dec             hd
    jnz .luma_row
    RET

.l8_w16:
    movu           xm0, [refq + 0]
    movu           xm1, [refq + 1]
    movu           xm2, [refq + 2]
    movu           xm3, [refq + 3]
    punpcklbw      xm4, xm0, xm1
    punpckhbw      xm0, xm1
    punpcklbw      xm5, xm2, xm3
    punpckhbw      xm2, xm3
    pmaddubsw      xm4, xm9
    pmaddubsw      xm5, xm10
    paddsw         xm4, xm5
    paddw          xm4, xm11
    psraw          xm4, 6
    pmaddubsw      xm0, xm9
    pmaddubsw      xm2, xm10
    paddsw         xm0, xm2
    paddw          xm0, xm11
    psraw          xm0, 6
    packuswb       xm4, xm0
    movu        [dstq], xm4
    add           dstq, strideq
    dec             hd
    jnz .luma_row
    RET

.chroma:
    mova           m11, [pw_16_intra]
.chroma_row:
    mov           tmpd, posd
    sar           tmpd, 5
    movsxd        tmpq, tmpd
    mov             xd, posd
    and             xd, 31
    add           posd, dpd
    lea           refq, [topq + tmpq]
    test            xd, xd
    jnz .chroma_filt
    ANG_COPY_ROW     8, dimd
    add           dstq, strideq
    dec             hd
    jnz .chroma_row
    RET

.chroma_filt:
    mov           tmpd, 32
    sub           tmpd, xd
    shl             xd, 8
    or            tmpd, xd                      ; (fact << 8) | (32 - fact)
    movd           xm9, tmpd
    vpbroadcastw    m9, xm9
    xor             xd, xd
    cmp            dimd, 32
    jl .c8_lt32
.c8_x32:
    movu            m0, [refq + xq + 0]
    movu            m1, [refq + xq + 1]
    punpcklbw       m4, m0, m1
    punpckhbw       m0, m1
    pmaddubsw       m4, m9
    paddw           m4, m11
    psraw           m4, 5
    pmaddubsw       m0, m9
    paddw           m0, m11
    psraw           m0, 5
    packuswb        m4, m0
    movu   [dstq + xq], m4
    add             xd, 32
    cmp             xd, dimd
    jl .c8_x32
    add           dstq, strideq
    dec             hd
    jnz .chroma_row
    RET

.c8_lt32:
    cmp            dimd, 16
    je .c8_w16
    cmp            dimd, 8
    je .c8_w8
    movd           xm0, [refq + 0]
    movd           xm1, [refq + 1]
    punpcklbw      xm0, xm1
    pmaddubsw      xm0, xm9
    paddw          xm0, xm11
    psraw          xm0, 5
    packuswb       xm0, xm0
    movd        [dstq], xm0
    add           dstq, strideq
    dec             hd
    jnz .chroma_row
    RET

.c8_w8:
    movq           xm0, [refq + 0]
    movq           xm1, [refq + 1]
    punpcklbw      xm0, xm1
    pmaddubsw      xm0, xm9
    paddw          xm0, xm11
    psraw          xm0, 5
    packuswb       xm0, xm0
    movq        [dstq], xm0
    add           dstq, strideq
    dec             hd
    jnz .chroma_row
    RET

.c8_w16:
    movu           xm0, [refq + 0]
    movu           xm1, [refq + 1]
    punpcklbw      xm4, xm0, xm1
    punpckhbw      xm0, xm1
    pmaddubsw      xm4, xm9
    paddw          xm4, xm11
    psraw          xm4, 5
    pmaddubsw      xm0, xm9
    paddw          xm0, xm11
    psraw          xm0, 5
    packuswb       xm4, xm0
    movu        [dstq], xm4
    add           dstq, strideq
    dec             hd
    jnz .chroma_row
    RET

; 10-bit and 12-bit angular vertical core
%macro PRED_ANGULAR_V_CORE_16 2 ; bd, max_sym
INIT_YMM avx2
cglobal vvc_pred_angular_v_core_%1, 6, 12, 14, dst, top, dim, stride, posdp, ftbl, h, pos, dp, ref, x, tmp
    mov             hd, dimd
    shr             hd, 16
    and            dimd, 0xffff                  ; dimd = w (4..64)
    add        strideq, strideq                 ; byte stride
    mov           posd, posdpd
    sar         posdpq, 32
    mov            dpd, posdpd
    pxor           m12, m12                     ; 0
    mova           m13, [%2]                    ; max_val (1023 or 4095)
    test         ftblq, ftblq
    jz .chroma

    mova           m11, [pd_32_intra]
.luma_row:
    mov           tmpd, posd
    sar           tmpd, 5
    movsxd        tmpq, tmpd
    mov             xd, posd
    and             xd, 31
    add           posd, dpd
    test            xd, xd
    jnz .luma_filt
    cmp dword  [ftblq], 0x00004000
    jne .luma_filt
    lea           refq, [topq + tmpq * 2]
    lea           tmpd, [dimq * 2]
    ANG_COPY_ROW    16, tmpd
    add           dstq, strideq
    dec             hd
    jnz .luma_row
    RET

.luma_filt:
    lea           refq, [topq + tmpq * 2 - 2]
    pmovsxbw       xm9, [ftblq + xq * 4]        ; [f0, f1, f2, f3] as int16
    pshufd        xm10, xm9, q1111
    vpbroadcastd    m9, xm9                     ; [f0, f1]
    vpbroadcastd   m10, xm10                    ; [f2, f3]
    xor             xd, xd
    cmp            dimd, 16
    jl .l16_lt16
.l16_x16:
    movu            m0, [refq + xq * 2 + 0]
    movu            m1, [refq + xq * 2 + 2]
    movu            m2, [refq + xq * 2 + 4]
    movu            m3, [refq + xq * 2 + 6]
    punpcklwd       m4, m0, m1
    punpckhwd       m0, m1
    punpcklwd       m5, m2, m3
    punpckhwd       m2, m3
    pmaddwd         m4, m9
    pmaddwd         m5, m10
    paddd           m4, m5
    paddd           m4, m11
    psrad           m4, 6
    pmaxsd          m4, m12
    pminsd          m4, m13
    pmaddwd         m0, m9
    pmaddwd         m2, m10
    paddd           m0, m2
    paddd           m0, m11
    psrad           m0, 6
    pmaxsd          m0, m12
    pminsd          m0, m13
    packusdw        m4, m0
    movu [dstq + xq*2], m4
    add             xd, 16
    cmp             xd, dimd
    jl .l16_x16
    add           dstq, strideq
    dec             hd
    jnz .luma_row
    RET

.l16_lt16:
    cmp            dimd, 8
    je .l16_w8
    ; w == 4
    movq           xm0, [refq + 0]
    movq           xm1, [refq + 2]
    movq           xm2, [refq + 4]
    movq           xm3, [refq + 6]
    punpcklwd      xm0, xm1
    punpcklwd      xm2, xm3
    pmaddwd        xm0, xm9
    pmaddwd        xm2, xm10
    paddd          xm0, xm2
    paddd          xm0, xm11
    psrad          xm0, 6
    pmaxsd         xm0, xm12
    pminsd         xm0, xm13
    packusdw       xm0, xm0
    movq        [dstq], xm0
    add           dstq, strideq
    dec             hd
    jnz .luma_row
    RET

.l16_w8:
    movu           xm0, [refq + 0]
    movu           xm1, [refq + 2]
    movu           xm2, [refq + 4]
    movu           xm3, [refq + 6]
    punpcklwd      xm4, xm0, xm1
    punpckhwd      xm0, xm1
    punpcklwd      xm5, xm2, xm3
    punpckhwd      xm2, xm3
    pmaddwd        xm4, xm9
    pmaddwd        xm5, xm10
    paddd          xm4, xm5
    paddd          xm4, xm11
    psrad          xm4, 6
    pmaxsd         xm4, xm12
    pminsd         xm4, xm13
    pmaddwd        xm0, xm9
    pmaddwd        xm2, xm10
    paddd          xm0, xm2
    paddd          xm0, xm11
    psrad          xm0, 6
    pmaxsd         xm0, xm12
    pminsd         xm0, xm13
    packusdw       xm4, xm0
    movu        [dstq], xm4
    add           dstq, strideq
    dec             hd
    jnz .luma_row
    RET

.chroma:
    mova           m11, [pd_16_intra]
.chroma_row:
    mov           tmpd, posd
    sar           tmpd, 5
    movsxd        tmpq, tmpd
    mov             xd, posd
    and             xd, 31
    add           posd, dpd
    lea           refq, [topq + tmpq * 2]
    test            xd, xd
    jnz .chroma_filt
    lea           tmpd, [dimq * 2]
    ANG_COPY_ROW    16, tmpd
    add           dstq, strideq
    dec             hd
    jnz .chroma_row
    RET

.chroma_filt:
    mov           tmpd, 32
    sub           tmpd, xd
    shl             xd, 16
    or            tmpd, xd                      ; (fact << 16) | (32 - fact)
    movd           xm9, tmpd
    vpbroadcastd    m9, xm9
    xor             xd, xd
    cmp            dimd, 16
    jl .c16_lt16
.c16_x16:
    movu            m0, [refq + xq * 2 + 0]
    movu            m1, [refq + xq * 2 + 2]
    punpcklwd       m4, m0, m1
    punpckhwd       m0, m1
    pmaddwd         m4, m9
    paddd           m4, m11
    psrad           m4, 5
    pmaddwd         m0, m9
    paddd           m0, m11
    psrad           m0, 5
    packusdw        m4, m0
    movu [dstq + xq*2], m4
    add             xd, 16
    cmp             xd, dimd
    jl .c16_x16
    add           dstq, strideq
    dec             hd
    jnz .chroma_row
    RET

.c16_lt16:
    cmp            dimd, 8
    je .c16_w8
    movq           xm0, [refq + 0]
    movq           xm1, [refq + 2]
    punpcklwd      xm0, xm1
    pmaddwd        xm0, xm9
    paddd          xm0, xm11
    psrad          xm0, 5
    packusdw       xm0, xm0
    movq        [dstq], xm0
    add           dstq, strideq
    dec             hd
    jnz .chroma_row
    RET

.c16_w8:
    movu           xm0, [refq + 0]
    movu           xm1, [refq + 2]
    punpcklwd      xm4, xm0, xm1
    punpckhwd      xm0, xm1
    pmaddwd        xm4, xm9
    paddd          xm4, xm11
    psrad          xm4, 5
    pmaddwd        xm0, xm9
    paddd          xm0, xm11
    psrad          xm0, 5
    packusdw       xm4, xm0
    movu        [dstq], xm4
    add           dstq, strideq
    dec             hd
    jnz .chroma_row
    RET
%endmacro

PRED_ANGULAR_V_CORE_16 10, pd_1023_intra
PRED_ANGULAR_V_CORE_16 12, pd_4095_intra

;-----------------------------------------------------------------------------
; Block transpose for pred_angular_h: dst[y*dst_stride + x] = src[x*dst_h + y]
; void ff_vvc_transpose_{8,16}_avx2(uint8_t *dst, ptrdiff_t dst_stride,
;                                   const uint8_t *src, int dst_w, int dst_h)
; dst_stride is in PIXELS; dst_w, dst_h in {4, 8, 16, 32, 64}.
;-----------------------------------------------------------------------------

INIT_XMM avx2
cglobal vvc_transpose_8, 5, 13, 12, dst, dstr, src, dw, dh, sstr, y, x, sp, dp, s3, d3, tmp
    movsxdifnidn   dwq, dwd
    movsxdifnidn   dhq, dhd
    mov          sstrq, dhq                     ; src row stride = dst_h bytes
    cmp            dwd, 4
    je .t4
    cmp            dhd, 4
    je .t4

    ; 8x8 tile loop
    lea            s3q, [sstrq * 3]
    lea            d3q, [dstrq * 3]
    xor             yd, yd
.y8:
    xor             xd, xd
.x8:
    mov           tmpq, xq
    imul          tmpq, sstrq
    lea            spq, [srcq + tmpq]
    add            spq, yq                      ; src + x*dst_h + y
    mov           tmpq, yq
    imul          tmpq, dstrq
    lea            dpq, [dstq + tmpq]
    add            dpq, xq                      ; dst + y*dstr + x

    movq            m0, [spq]
    movq            m1, [spq + sstrq]
    movq            m2, [spq + sstrq * 2]
    movq            m3, [spq + s3q]
    lea            spq, [spq + sstrq * 4]
    movq            m4, [spq]
    movq            m5, [spq + sstrq]
    movq            m6, [spq + sstrq * 2]
    movq            m7, [spq + s3q]

    punpcklbw       m8, m0, m1
    punpcklbw       m9, m2, m3
    punpcklbw      m10, m4, m5
    punpcklbw      m11, m6, m7

    punpcklwd       m0, m8, m9
    punpckhwd       m1, m8, m9
    punpcklwd       m2, m10, m11
    punpckhwd       m3, m10, m11

    punpckldq       m4, m0, m2
    punpckhdq       m5, m0, m2
    punpckldq       m6, m1, m3
    punpckhdq       m7, m1, m3

    movq         [dpq], m4
    movhps [dpq+dstrq], m4
    movq [dpq+dstrq*2], m5
    movhps [dpq + d3q], m5
    lea            dpq, [dpq + dstrq * 4]
    movq         [dpq], m6
    movhps [dpq+dstrq], m6
    movq [dpq+dstrq*2], m7
    movhps [dpq + d3q], m7

    add             xd, 8
    cmp             xd, dwd
    jl .x8
    add             yd, 8
    cmp             yd, dhd
    jl .y8
    RET

.t4:
    lea            s3q, [sstrq * 3]
    lea            d3q, [dstrq * 3]
    xor             yd, yd
.y4:
    xor             xd, xd
.x4:
    mov           tmpq, xq
    imul          tmpq, sstrq
    lea            spq, [srcq + tmpq]
    add            spq, yq
    mov           tmpq, yq
    imul          tmpq, dstrq
    lea            dpq, [dstq + tmpq]
    add            dpq, xq

    movd            m0, [spq]
    movd            m1, [spq + sstrq]
    movd            m2, [spq + sstrq * 2]
    movd            m3, [spq + s3q]
    punpcklbw       m4, m0, m1
    punpcklbw       m5, m2, m3
    punpcklwd       m0, m4, m5
    movd         [dpq], m0
    pextrd [dpq+dstrq], m0, 1
    pextrd [dpq+dstrq*2], m0, 2
    pextrd [dpq + d3q], m0, 3

    add             xd, 4
    cmp             xd, dwd
    jl .x4
    add             yd, 4
    cmp             yd, dhd
    jl .y4
    RET

INIT_XMM avx2
cglobal vvc_transpose_16, 5, 13, 12, dst, dstr, src, dw, dh, sstr, y, x, sp, dp, s3, d3, tmp
    movsxdifnidn   dwq, dwd
    movsxdifnidn   dhq, dhd
    add          dstrq, dstrq                   ; byte dst stride
    lea          sstrq, [dhq * 2]               ; byte src stride
    cmp            dwd, 4
    je .t4
    cmp            dhd, 4
    je .t4

    ; 8x8 word tile loop
    lea            s3q, [sstrq * 3]
    lea            d3q, [dstrq * 3]
    xor             yd, yd
.y8:
    xor             xd, xd
.x8:
    mov           tmpq, xq
    imul          tmpq, sstrq
    lea            spq, [srcq + tmpq]
    lea            spq, [spq + yq * 2]
    mov           tmpq, yq
    imul          tmpq, dstrq
    lea            dpq, [dstq + tmpq]
    lea            dpq, [dpq + xq * 2]

    ; Top 4 rows of 8 words -> m0..m3 hold cols 0..7 top halves
    movu            m0, [spq]
    movu            m1, [spq + sstrq]
    movu            m2, [spq + sstrq * 2]
    movu            m3, [spq + s3q]
    punpcklwd       m4, m0, m1
    punpckhwd       m5, m0, m1
    punpcklwd       m6, m2, m3
    punpckhwd       m7, m2, m3
    punpckldq       m0, m4, m6                  ; lo64: col0[0..3], hi64: col1[0..3]
    punpckhdq       m1, m4, m6                  ; lo64: col2[0..3], hi64: col3[0..3]
    punpckldq       m2, m5, m7                  ; lo64: col4[0..3], hi64: col5[0..3]
    punpckhdq       m3, m5, m7                  ; lo64: col6[0..3], hi64: col7[0..3]

    ; Bottom 4 rows of 8 words -> m8..m11 hold cols 0..7 bottom halves
    lea            spq, [spq + sstrq * 4]
    movu            m4, [spq]
    movu            m5, [spq + sstrq]
    movu            m6, [spq + sstrq * 2]
    movu            m7, [spq + s3q]
    punpcklwd       m8, m4, m5
    punpckhwd       m9, m4, m5
    punpcklwd      m10, m6, m7
    punpckhwd      m11, m6, m7
    punpckldq       m4, m8, m10
    punpckhdq       m5, m8, m10
    punpckldq       m6, m9, m11
    punpckhdq       m7, m9, m11

    ; Combine and store 8 rows of 8 words
    punpcklqdq      m8, m0, m4
    punpckhqdq      m9, m0, m4
    punpcklqdq     m10, m1, m5
    punpckhqdq     m11, m1, m5
    movu         [dpq], m8
    movu   [dpq+dstrq], m9
    movu [dpq+dstrq*2], m10
    movu   [dpq + d3q], m11

    lea            dpq, [dpq + dstrq * 4]
    punpcklqdq      m8, m2, m6
    punpckhqdq      m9, m2, m6
    punpcklqdq     m10, m3, m7
    punpckhqdq     m11, m3, m7
    movu         [dpq], m8
    movu   [dpq+dstrq], m9
    movu [dpq+dstrq*2], m10
    movu   [dpq + d3q], m11

    add             xd, 8
    cmp             xd, dwd
    jl .x8
    add             yd, 8
    cmp             yd, dhd
    jl .y8
    RET

.t4:
    lea            s3q, [sstrq * 3]
    lea            d3q, [dstrq * 3]
    xor             yd, yd
.y4:
    xor             xd, xd
.x4:
    mov           tmpq, xq
    imul          tmpq, sstrq
    lea            spq, [srcq + tmpq]
    lea            spq, [spq + yq * 2]
    mov           tmpq, yq
    imul          tmpq, dstrq
    lea            dpq, [dstq + tmpq]
    lea            dpq, [dpq + xq * 2]

    movq            m0, [spq]
    movq            m1, [spq + sstrq]
    movq            m2, [spq + sstrq * 2]
    movq            m3, [spq + s3q]
    punpcklwd       m4, m0, m1
    punpcklwd       m5, m2, m3
    punpckldq       m0, m4, m5
    punpckhdq       m1, m4, m5
    movq         [dpq], m0
    movhps [dpq+dstrq], m0
    movq [dpq+dstrq*2], m1
    movhps [dpq + d3q], m1

    add             xd, 4
    cmp             xd, dwd
    jl .x4
    add             yd, 4
    cmp             yd, dhd
    jl .y4
    RET

;-----------------------------------------------------------------------------
; PDPC horizontal pass (blends top rows 0..min(h, 3<<nscale)-1 across width w)
; void ff_vvc_pred_pdpc_h_{8,16}_avx2(uint8_t *src, const uint8_t *top,
;                                     int w, int h, ptrdiff_t stride,
;                                     int inv_angle, int nscale)
;-----------------------------------------------------------------------------
%macro PRED_PDPC_H 1 ; bpc (8 or 16)
INIT_YMM avx2
cglobal vvc_pred_pdpc_h_%1, 7, 12, 4, src, top, w, h, stride, inva, nsc, cnt, sum, x, ref, tmp
%if %1 == 16
    add        strideq, strideq
%endif
    ; cnt = min(h, 3 << nscale)
    mov           cntd, 3
    test          nscd, nscd
    jz .got_cnt
    shl           cntd, 1
    cmp           nscd, 1
    je .got_cnt
    shl           cntd, 1
.got_cnt:
    cmp           cntd, hd
    cmovg         cntd, hd
    ; Weight table pointer in nscq: pw_pdpc_w0 + nscale * 32
    shl           nscd, 5
    lea           tmpq, [pw_pdpc_w0]
    add           nscq, tmpq

    mov           sumd, invad
    add           sumd, 256
    xor             hd, hd                      ; y = 0
.row_loop:
    vpbroadcastw    m3, [nscq + hq * 2]         ; wt << 9
    mov           tmpd, sumd
    sar           tmpd, 9
    movsxd        tmpq, tmpd
%if %1 == 8
    lea           refq, [topq + tmpq]
%else
    lea           refq, [topq + tmpq * 2]
%endif
    add           sumd, invad

    xor             xd, xd
    cmp             wd, 16
    jl .lt16
.x16:
%if %1 == 8
    pmovzxbw        m0, [srcq + xq]
    pmovzxbw        m1, [refq + xq]
%else
    movu            m0, [srcq + xq * 2]
    movu            m1, [refq + xq * 2]
%endif
    psubw           m1, m0
    pmulhrsw        m1, m3
    paddw           m0, m1
%if %1 == 8
    packuswb        m0, m0
    vpermq          m0, m0, q3120
    movu   [srcq + xq], xm0
%else
    movu [srcq + xq*2], m0
%endif
    add             xd, 16
    cmp             xd, wd
    jl .x16
    jmp .next_row

.lt16:
    cmp             wd, 8
    je .w8
    ; w == 4
%if %1 == 8
    movd           xm0, [srcq]
    movd           xm1, [refq]
    pmovzxbw       xm0, xm0
    pmovzxbw       xm1, xm1
%else
    movq           xm0, [srcq]
    movq           xm1, [refq]
%endif
    psubw          xm1, xm0
    pmulhrsw       xm1, xm3
    paddw          xm0, xm1
%if %1 == 8
    packuswb       xm0, xm0
    movd        [srcq], xm0
%else
    movq        [srcq], xm0
%endif
    jmp .next_row

.w8:
%if %1 == 8
    pmovzxbw       xm0, [srcq]
    pmovzxbw       xm1, [refq]
%else
    movu           xm0, [srcq]
    movu           xm1, [refq]
%endif
    psubw          xm1, xm0
    pmulhrsw       xm1, xm3
    paddw          xm0, xm1
%if %1 == 8
    packuswb       xm0, xm0
    movq        [srcq], xm0
%else
    movu        [srcq], xm0
%endif

.next_row:
    add           srcq, strideq
    inc             hd
    cmp             hd, cntd
    jl .row_loop
    RET
%endmacro

PRED_PDPC_H  8
PRED_PDPC_H 16

;-----------------------------------------------------------------------------
; PDPC vertical pass (blends left cols 0..min(w, 3<<nscale)-1 across height h)
; void ff_vvc_pred_pdpc_v_{8,16}_avx2(uint8_t *src, const uint8_t *left,
;                                     int w, int h, ptrdiff_t stride,
;                                     int inv_angle, int nscale)
;-----------------------------------------------------------------------------
%macro PRED_PDPC_V 1 ; bpc (8 or 16)
INIT_YMM avx2
cglobal vvc_pred_pdpc_v_%1, 7, 11, 4, -80, src, left, w, h, stride, inva, nsc, cnt, sum, x, tmp
%if %1 == 16
    add        strideq, strideq
%endif
    ; cnt = min(w, 3 << nscale) -> in {3, 4, 6, 8, 12}
    mov           cntd, 3
    test          nscd, nscd
    jz .got_cnt
    shl           cntd, 1
    cmp           nscd, 1
    je .got_cnt
    shl           cntd, 1
.got_cnt:
    cmp           cntd, wd
    cmovg         cntd, wd

    ; Load weight vector m3 = pw_pdpc_w[nscale] (16 words, zeros past 3<<nscale)
    shl           nscd, 5
    lea           tmpq, [pw_pdpc_w0]
    movu            m3, [tmpq + nscq]

    ; Precompute byte offsets off[0..cnt-1] into [rsp + 32 + x*4]
    mov           sumd, invad
    add           sumd, 256
    xor             xd, xd
.off_loop:
    mov           tmpd, sumd
    sar           tmpd, 9
%if %1 == 16
    add           tmpd, tmpd
%endif
    mov [rsp + 32 + xq * 4], tmpd
    add           sumd, invad
    inc             xd
    cmp             xd, cntd
    jl .off_loop

    ; Dispatch on width bucket: w==4 (<=4 cols), w==8 (<=8 cols), w>=16 (<=12 cols)
    cmp             wd, 4
    je .loop_w4
    cmp             wd, 8
    je .loop_w8
    ; w >= 16: cnt <= 12, store 16 words cleanly (lanes >= cnt have weight 0!)
    pxor            m1, m1
    movu         [rsp], m1                      ; zero gather buffer
.row_w16:
    xor             xd, xd
.g16:
    movsxd        tmpq, dword [rsp + 32 + xq * 4]
%if %1 == 8
    movzx         tmpd, byte [leftq + tmpq]
%else
    movzx         tmpd, word [leftq + tmpq]
%endif
    mov  [rsp + xq * 2], tmpw
    inc             xd
    cmp             xd, cntd
    jl .g16
%if %1 == 8
    pmovzxbw        m0, [srcq]
%else
    movu            m0, [srcq]
%endif
    movu            m1, [rsp]
    psubw           m1, m0
    pmulhrsw        m1, m3
    paddw           m0, m1
%if %1 == 8
    packuswb        m0, m0
    vpermq          m0, m0, q3120
    movu        [srcq], xm0
    inc          leftq
%else
    movu        [srcq], m0
    add          leftq, 2
%endif
    add           srcq, strideq
    dec             hd
    jnz .row_w16
    RET

.loop_w8:
    pxor           xm1, xm1
    movu         [rsp], xm1
.row_w8:
    xor             xd, xd
.g8:
    movsxd        tmpq, dword [rsp + 32 + xq * 4]
%if %1 == 8
    movzx         tmpd, byte [leftq + tmpq]
%else
    movzx         tmpd, word [leftq + tmpq]
%endif
    mov  [rsp + xq * 2], tmpw
    inc             xd
    cmp             xd, cntd
    jl .g8
%if %1 == 8
    pmovzxbw       xm0, [srcq]
%else
    movu           xm0, [srcq]
%endif
    movu           xm1, [rsp]
    psubw          xm1, xm0
    pmulhrsw       xm1, xm3
    paddw          xm0, xm1
%if %1 == 8
    packuswb       xm0, xm0
    movq        [srcq], xm0
    inc          leftq
%else
    movu        [srcq], xm0
    add          leftq, 2
%endif
    add           srcq, strideq
    dec             hd
    jnz .row_w8
    RET

.loop_w4:
    pxor           xm1, xm1
    movq         [rsp], xm1
.row_w4:
    xor             xd, xd
.g4:
    movsxd        tmpq, dword [rsp + 32 + xq * 4]
%if %1 == 8
    movzx         tmpd, byte [leftq + tmpq]
%else
    movzx         tmpd, word [leftq + tmpq]
%endif
    mov  [rsp + xq * 2], tmpw
    inc             xd
    cmp             xd, cntd
    jl .g4
%if %1 == 8
    movd           xm0, [srcq]
    pmovzxbw       xm0, xm0
%else
    movq           xm0, [srcq]
%endif
    movq           xm1, [rsp]
    psubw          xm1, xm0
    pmulhrsw       xm1, xm3
    paddw          xm0, xm1
%if %1 == 8
    packuswb       xm0, xm0
    movd        [srcq], xm0
    inc          leftq
%else
    movq        [srcq], xm0
    add          leftq, 2
%endif
    add           srcq, strideq
    dec             hd
    jnz .row_w4
    RET
%endmacro

PRED_PDPC_V  8
PRED_PDPC_V 16

%endif ; HAVE_AVX2_EXTERNAL
%endif ; ARCH_X86_64
