/*
 * MQ-coder decoder
 * Copyright (c) 2007 Kamil Nowosad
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

/**
 * MQ-coder decoder
 * @file
 * @author Kamil Nowosad
 */

#include "mqc.h"

#define MQC_E(qe, nmps, nlps) \
    ((uint32_t)(qe) | ((uint32_t)(nmps) << 16) | ((uint32_t)(nlps) << 24))

const uint32_t ff_mqc_dec_lut[2 * 47] = {
    MQC_E(0x5601,  2,  3), MQC_E(0x5601,  3,  2),
    MQC_E(0x3401,  4, 12), MQC_E(0x3401,  5, 13),
    MQC_E(0x1801,  6, 18), MQC_E(0x1801,  7, 19),
    MQC_E(0x0ac1,  8, 24), MQC_E(0x0ac1,  9, 25),
    MQC_E(0x0521, 10, 58), MQC_E(0x0521, 11, 59),
    MQC_E(0x0221, 76, 66), MQC_E(0x0221, 77, 67),
    MQC_E(0x5601, 14, 13), MQC_E(0x5601, 15, 12),
    MQC_E(0x5401, 16, 28), MQC_E(0x5401, 17, 29),
    MQC_E(0x4801, 18, 28), MQC_E(0x4801, 19, 29),
    MQC_E(0x3801, 20, 28), MQC_E(0x3801, 21, 29),
    MQC_E(0x3001, 22, 34), MQC_E(0x3001, 23, 35),
    MQC_E(0x2401, 24, 36), MQC_E(0x2401, 25, 37),
    MQC_E(0x1c01, 26, 40), MQC_E(0x1c01, 27, 41),
    MQC_E(0x1601, 58, 42), MQC_E(0x1601, 59, 43),
    MQC_E(0x5601, 30, 29), MQC_E(0x5601, 31, 28),
    MQC_E(0x5401, 32, 28), MQC_E(0x5401, 33, 29),
    MQC_E(0x5101, 34, 30), MQC_E(0x5101, 35, 31),
    MQC_E(0x4801, 36, 32), MQC_E(0x4801, 37, 33),
    MQC_E(0x3801, 38, 34), MQC_E(0x3801, 39, 35),
    MQC_E(0x3401, 40, 36), MQC_E(0x3401, 41, 37),
    MQC_E(0x3001, 42, 38), MQC_E(0x3001, 43, 39),
    MQC_E(0x2801, 44, 38), MQC_E(0x2801, 45, 39),
    MQC_E(0x2401, 46, 40), MQC_E(0x2401, 47, 41),
    MQC_E(0x2201, 48, 42), MQC_E(0x2201, 49, 43),
    MQC_E(0x1c01, 50, 44), MQC_E(0x1c01, 51, 45),
    MQC_E(0x1801, 52, 46), MQC_E(0x1801, 53, 47),
    MQC_E(0x1601, 54, 48), MQC_E(0x1601, 55, 49),
    MQC_E(0x1401, 56, 50), MQC_E(0x1401, 57, 51),
    MQC_E(0x1201, 58, 52), MQC_E(0x1201, 59, 53),
    MQC_E(0x1101, 60, 54), MQC_E(0x1101, 61, 55),
    MQC_E(0x0ac1, 62, 56), MQC_E(0x0ac1, 63, 57),
    MQC_E(0x09c1, 64, 58), MQC_E(0x09c1, 65, 59),
    MQC_E(0x08a1, 66, 60), MQC_E(0x08a1, 67, 61),
    MQC_E(0x0521, 68, 62), MQC_E(0x0521, 69, 63),
    MQC_E(0x0441, 70, 64), MQC_E(0x0441, 71, 65),
    MQC_E(0x02a1, 72, 66), MQC_E(0x02a1, 73, 67),
    MQC_E(0x0221, 74, 68), MQC_E(0x0221, 75, 69),
    MQC_E(0x0141, 76, 70), MQC_E(0x0141, 77, 71),
    MQC_E(0x0111, 78, 72), MQC_E(0x0111, 79, 73),
    MQC_E(0x0085, 80, 74), MQC_E(0x0085, 81, 75),
    MQC_E(0x0049, 82, 76), MQC_E(0x0049, 83, 77),
    MQC_E(0x0025, 84, 78), MQC_E(0x0025, 85, 79),
    MQC_E(0x0015, 86, 80), MQC_E(0x0015, 87, 81),
    MQC_E(0x0009, 88, 82), MQC_E(0x0009, 89, 83),
    MQC_E(0x0005, 90, 84), MQC_E(0x0005, 91, 85),
    MQC_E(0x0001, 90, 86), MQC_E(0x0001, 91, 87),
    MQC_E(0x5601, 92, 92), MQC_E(0x5601, 93, 93),
};

#undef MQC_E

void ff_mqc_initdec(MqcState *mqc, uint8_t *bp, int raw, int reset)
{
    mqc->raw = raw;
    if (reset)
        ff_mqc_init_contexts(mqc);
    mqc->bp = bp;
    mqc->c  = (unsigned int)(*bp ^ 0xff) << 16;
    mqc->ct = 0;
    ff_mqc_bytein_inline(&mqc->bp, &mqc->c, &mqc->ct);
    mqc->c  <<= 7;
    mqc->ct -= 7;
    mqc->a   = 0x8000;
}

int ff_mqc_decode(MqcState *mqc, uint8_t *cxstate)
{
    if (mqc->raw)
        return ff_mqc_decode_bypass_inline(&mqc->bp, &mqc->c, &mqc->ct);
    return ff_mqc_decode_mq_inline(&mqc->bp, &mqc->a, &mqc->c, &mqc->ct, cxstate);
}
