/*
 * Copyright (C) 2016 foo86
 *
 * This file is part of FFmpeg.
 *
 * FFmpeg is free software; you can redistribute it and/or
 * modify it under the terms of the GNU Lesser General Public
 * License as published by the Free Software Foundation; either
 * version 2.1 of the License, or (at your option) any later version.
 *
 * FFmpeg is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
 * Lesser General Public License for more details.
 *
 * You should have received a copy of the GNU Lesser General Public
 * License along with FFmpeg; if not, write to the Free Software
 * Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA
 */

#include <stdlib.h>

#include "libavutil/mem_internal.h"
#include "dcadct.h"
#include "dcamath.h"

static av_always_inline void sum_a_clip(const int *input, int *output, int len)
{
    int i;
    for (i = 0; i < len; i++)
        output[i] = clip23(input[2 * i] + input[2 * i + 1]);
}

static av_always_inline void sum_b_clip(const int *input, int *output, int len)
{
    int i;
    output[0] = clip23(input[0]);
    for (i = 1; i < len; i++)
        output[i] = clip23(input[2 * i] + input[2 * i - 1]);
}

static av_always_inline void sum_c_clip(const int *input, int *output, int len)
{
    int i;
    for (i = 0; i < len; i++)
        output[i] = clip23(input[2 * i]);
}

static av_always_inline void sum_d_clip(const int *input, int *output, int len)
{
    int i;
    output[0] = clip23(input[1]);
    for (i = 1; i < len; i++)
        output[i] = clip23(input[2 * i - 1] + input[2 * i + 1]);
}

static av_always_inline void dct_a_clip(const int *input, int *output)
{
    int64_t x0 = input[0], x1 = input[1], x2 = input[2], x3 = input[3];
    int64_t x4 = input[4], x5 = input[5], x6 = input[6], x7 = input[7];

    output[0] = clip23(norm23(x0 * 8348215 + x1 * 8027397 + x2 * 7398092 + x3 * 6484482 +
                              x4 * 5321677 + x5 * 3954362 + x6 * 2435084 + x7 *  822227));
    output[1] = clip23(norm23(x0 * 8027397 + x1 * 5321677 + x2 *  822227 - x3 * 3954362 -
                              x4 * 7398092 - x5 * 8348215 - x6 * 6484482 - x7 * 2435084));
    output[2] = clip23(norm23(x0 * 7398092 + x1 *  822227 - x2 * 6484482 - x3 * 8027397 -
                              x4 * 2435084 + x5 * 5321677 + x6 * 8348215 + x7 * 3954362));
    output[3] = clip23(norm23(x0 * 6484482 - x1 * 3954362 - x2 * 8027397 + x3 *  822227 +
                              x4 * 8348215 + x5 * 2435084 - x6 * 7398092 - x7 * 5321677));
    output[4] = clip23(norm23(x0 * 5321677 - x1 * 7398092 - x2 * 2435084 + x3 * 8348215 -
                              x4 *  822227 - x5 * 8027397 + x6 * 3954362 + x7 * 6484482));
    output[5] = clip23(norm23(x0 * 3954362 - x1 * 8348215 + x2 * 5321677 + x3 * 2435084 -
                              x4 * 8027397 + x5 * 6484482 + x6 *  822227 - x7 * 7398092));
    output[6] = clip23(norm23(x0 * 2435084 - x1 * 6484482 + x2 * 8348215 - x3 * 7398092 +
                              x4 * 3954362 + x5 *  822227 - x6 * 5321677 + x7 * 8027397));
    output[7] = clip23(norm23(x0 *  822227 - x1 * 2435084 + x2 * 3954362 - x3 * 5321677 +
                              x4 * 6484482 - x5 * 7398092 + x6 * 8027397 - x7 * 8348215));
}

static av_always_inline void dct_b_clip(const int *input, int *output)
{
    int64_t x0 = (int64_t)input[0] * (INT64_C(1) << 23);
    int64_t x1 = input[1], x2 = input[2], x3 = input[3];
    int64_t x4 = (int64_t)5931642 * input[4];
    int64_t x5 = input[5], x6 = input[6], x7 = input[7];

    int64_t p0 = x2 * 7750063 + x6 * 3210181;
    int64_t p1 = x2 * 3210181 - x6 * 7750063;
    int64_t x0p = x0 + x4;
    int64_t x0m = x0 - x4;

    int64_t e0 = x0p + p0;
    int64_t e1 = x0m + p1;
    int64_t e2 = x0m - p1;
    int64_t e3 = x0p - p0;

    int64_t o0 = x1 * 8227423 + x3 * 6974873 + x5 * 4660461 + x7 * 1636536;
    int64_t o1 = x1 * 6974873 - x3 * 1636536 - x5 * 8227423 - x7 * 4660461;
    int64_t o2 = x1 * 4660461 - x3 * 8227423 + x5 * 1636536 + x7 * 6974873;
    int64_t o3 = x1 * 1636536 - x3 * 4660461 + x5 * 6974873 - x7 * 8227423;

    output[0] = clip23(norm23(e0 + o0));
    output[7] = clip23(norm23(e0 - o0));
    output[1] = clip23(norm23(e1 + o1));
    output[6] = clip23(norm23(e1 - o1));
    output[2] = clip23(norm23(e2 + o2));
    output[5] = clip23(norm23(e2 - o2));
    output[3] = clip23(norm23(e3 + o3));
    output[4] = clip23(norm23(e3 - o3));
}

static av_always_inline void mod_a_clip(const int *input, int *output)
{
    static const int cos_mod[16] = {
          4199362,   4240198,   4323885,   4454708,
          4639772,   4890013,   5221943,   5660703,
         -6245623,  -7040975,  -8158494,  -9809974,
        -12450076, -17261920, -28585092, -85479984
    };

    int i;
    for (i = 0; i < 8; i++) {
        int a = input[i];
        int b = input[8 + i];
        output[     i] = clip23(mul23(cos_mod[     i], a + b));
        output[15 - i] = clip23(mul23(cos_mod[15 - i], a - b));
    }
}

static av_always_inline void mod_b_clip(const int *input, int *output)
{
    static const int cos_mod[8] = {
        4214598,  4383036,  4755871,  5425934,
        6611520,  8897610, 14448934, 42791536
    };

    int i;
    for (i = 0; i < 8; i++) {
        int a = input[i];
        int b = mul23(cos_mod[i], input[8 + i]);
        output[     i] = clip23(a + b);
        output[15 - i] = clip23(a - b);
    }
}

static void imdct_half_32(int32_t *output, const int32_t *input)
{
    static const int cos_mod_c[32] = {
         1048892,  1051425,   1056522,   1064244,
         1074689,  1087987,   1104313,   1123884,
         1146975,  1173922,   1205139,   1241133,
         1282529,  1330095,   1384791,   1447815,
        -1520688, -1605358,  -1704360,  -1821051,
        -1959964, -2127368,  -2332183,  -2587535,
        -2913561, -3342802,  -3931480,  -4785806,
        -6133390, -8566050, -14253820, -42727120
    };
    LOCAL_ALIGNED_32(int, buf_a, [32]);
    LOCAL_ALIGNED_32(int, buf_b, [32]);
    int i, mag, shift, round;

    mag = 0;
    for (i = 0; i < 32; i++)
        mag += abs(input[i]);

    shift = mag > 0x400000 ? 2 : 0;
    round = shift > 0 ? 1 << (shift - 1) : 0;

    if (shift) {
        for (i = 0; i < 32; i++)
            buf_a[i] = (input[i] + round) >> shift;
        sum_a_clip(buf_a, buf_b +  0, 16);
        sum_b_clip(buf_a, buf_b + 16, 16);
    } else {
        sum_a_clip(input, buf_b +  0, 16);
        sum_b_clip(input, buf_b + 16, 16);
    }

    sum_a_clip(buf_b +  0, buf_a +  0, 8);
    sum_b_clip(buf_b +  0, buf_a +  8, 8);
    sum_c_clip(buf_b + 16, buf_a + 16, 8);
    sum_d_clip(buf_b + 16, buf_a + 24, 8);

    dct_a_clip(buf_a +  0, buf_b +  0);
    dct_b_clip(buf_a +  8, buf_b +  8);
    dct_b_clip(buf_a + 16, buf_b + 16);
    dct_b_clip(buf_a + 24, buf_b + 24);

    mod_a_clip(buf_b +  0, buf_a +  0);
    mod_b_clip(buf_b + 16, buf_a + 16);

    for (i = 0; i < 16; i++) {
        int a = buf_a[i];
        int b = buf_a[16 + i];
        int v0 = clip23(mul23(cos_mod_c[     i], a + b) * (1 << shift));
        int v1 = clip23(mul23(cos_mod_c[31 - i], a - b) * (1 << shift));
        output[     i] = clip23(v0 - v1);
        output[16 + i] = clip23(v0 + v1);
    }
}

static av_always_inline void mod64_a_clip(const int *input, int *output)
{
    static const int cos_mod[32] = {
          4195568,   4205700,   4226086,    4256977,
          4298755,   4351949,   4417251,    4495537,
          4587901,   4695690,   4820557,    4964534,
          5130115,   5320382,   5539164,    5791261,
         -6082752,  -6421430,  -6817439,   -7284203,
         -7839855,  -8509474,  -9328732,  -10350140,
        -11654242, -13371208, -15725922,  -19143224,
        -24533560, -34264200, -57015280, -170908480
    };

    int i;
    for (i = 0; i < 16; i++) {
        int a = input[i];
        int b = input[16 + i];
        output[     i] = clip23(mul23(cos_mod[     i], a + b));
        output[31 - i] = clip23(mul23(cos_mod[31 - i], a - b));
    }
}

static av_always_inline void mod64_b_clip(const int *input, int *output)
{
    static const int cos_mod[16] = {
         4199362,  4240198,  4323885,  4454708,
         4639772,  4890013,  5221943,  5660703,
         6245623,  7040975,  8158494,  9809974,
        12450076, 17261920, 28585092, 85479984
    };

    int i;
    for (i = 0; i < 16; i++) {
        int a = input[i];
        int b = mul23(cos_mod[i], input[16 + i]);
        output[     i] = clip23(a + b);
        output[31 - i] = clip23(a - b);
    }
}

static void imdct_half_64(int32_t *output, const int32_t *input)
{
    static const int cos_mod_c[64] = {
          741511,    741958,    742853,    744199,
          746001,    748262,    750992,    754197,
          757888,    762077,    766777,    772003,
          777772,    784105,    791021,    798546,
          806707,    815532,    825054,    835311,
          846342,    858193,    870912,    884554,
          899181,    914860,    931667,    949686,
          969011,    989747,   1012012,   1035941,
        -1061684,  -1089412,  -1119320,  -1151629,
        -1186595,  -1224511,  -1265719,  -1310613,
        -1359657,  -1413400,  -1472490,  -1537703,
        -1609974,  -1690442,  -1780506,  -1881904,
        -1996824,  -2128058,  -2279225,  -2455101,
        -2662128,  -2909200,  -3208956,  -3579983,
        -4050785,  -4667404,  -5509372,  -6726913,
        -8641940, -12091426, -20144284, -60420720
    };
    LOCAL_ALIGNED_32(int, buf_a, [64]);
    LOCAL_ALIGNED_32(int, buf_b, [64]);
    int i, mag, shift, round;

    mag = 0;
    for (i = 0; i < 64; i++)
        mag += abs(input[i]);

    shift = mag > 0x400000 ? 2 : 0;
    round = shift > 0 ? 1 << (shift - 1) : 0;

    if (shift) {
        for (i = 0; i < 64; i++)
            buf_a[i] = (input[i] + round) >> shift;
        sum_a_clip(buf_a, buf_b +  0, 32);
        sum_b_clip(buf_a, buf_b + 32, 32);
    } else {
        sum_a_clip(input, buf_b +  0, 32);
        sum_b_clip(input, buf_b + 32, 32);
    }

    sum_a_clip(buf_b +  0, buf_a +  0, 16);
    sum_b_clip(buf_b +  0, buf_a + 16, 16);
    sum_c_clip(buf_b + 32, buf_a + 32, 16);
    sum_d_clip(buf_b + 32, buf_a + 48, 16);

    sum_a_clip(buf_a +  0, buf_b +  0, 8);
    sum_b_clip(buf_a +  0, buf_b +  8, 8);
    sum_c_clip(buf_a + 16, buf_b + 16, 8);
    sum_d_clip(buf_a + 16, buf_b + 24, 8);
    sum_c_clip(buf_a + 32, buf_b + 32, 8);
    sum_d_clip(buf_a + 32, buf_b + 40, 8);
    sum_c_clip(buf_a + 48, buf_b + 48, 8);
    sum_d_clip(buf_a + 48, buf_b + 56, 8);

    dct_a_clip(buf_b +  0, buf_a +  0);
    dct_b_clip(buf_b +  8, buf_a +  8);
    dct_b_clip(buf_b + 16, buf_a + 16);
    dct_b_clip(buf_b + 24, buf_a + 24);
    dct_b_clip(buf_b + 32, buf_a + 32);
    dct_b_clip(buf_b + 40, buf_a + 40);
    dct_b_clip(buf_b + 48, buf_a + 48);
    dct_b_clip(buf_b + 56, buf_a + 56);

    mod_a_clip(buf_a +  0, buf_b +  0);
    mod_b_clip(buf_a + 16, buf_b + 16);
    mod_b_clip(buf_a + 32, buf_b + 32);
    mod_b_clip(buf_a + 48, buf_b + 48);

    mod64_a_clip(buf_b +  0, buf_a +  0);
    mod64_b_clip(buf_b + 32, buf_a + 32);

    for (i = 0; i < 32; i++) {
        int a = buf_a[i];
        int b = buf_a[32 + i];
        int v0 = clip23(mul23(cos_mod_c[     i], a + b) * (1 << shift));
        int v1 = clip23(mul23(cos_mod_c[63 - i], a - b) * (1 << shift));
        output[     i] = clip23(v0 - v1);
        output[32 + i] = clip23(v0 + v1);
    }
}

av_cold void ff_dcadct_init(DCADCTContext *c)
{
    c->imdct_half[0] = imdct_half_32;
    c->imdct_half[1] = imdct_half_64;
}
