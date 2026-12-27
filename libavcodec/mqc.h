/*
 * MQ-coder: structures, common and decoder functions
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

#ifndef AVCODEC_MQC_H
#define AVCODEC_MQC_H

/**
 * MQ-coder
 * @file
 * @author Kamil Nowosad
 */

#include <stdint.h>
#include "libavutil/attributes.h"
#include "libavutil/intmath.h"

#define MQC_CX_UNI 17
#define MQC_CX_RL  18

extern const uint16_t ff_mqc_qe[2 * 47];
extern const uint8_t  ff_mqc_nlps[2 * 47];
extern const uint8_t  ff_mqc_nmps[2 * 47];
/* Compact 4-byte packed MQ decoder LUT: qe | (nmps << 16) | (nlps << 24) */
extern const uint32_t ff_mqc_dec_lut[2 * 47];

typedef struct MqcState {
    uint8_t *bp, *bpstart;
    unsigned int a;
    unsigned int c;
    unsigned int ct;
    uint8_t cx_states[19];
    int raw;
} MqcState;

/* encoder */

/** initialize the encoder */
void ff_mqc_initenc(MqcState *mqc, uint8_t *bp);

/** code bit d with context cx */
void ff_mqc_encode(MqcState *mqc, uint8_t *cxstate, int d);

/** flush the encoder [returns number of bytes encoded] */
int ff_mqc_flush_to(MqcState *mqc, uint8_t *dst, int *dst_len);

/* decoder */

/**
 * Initialize MQ-decoder.
 * @param mqc   MQ decoder state
 * @param bp    byte pointer
 * @param raw   raw mode
 * @param reset reset states
 */
void ff_mqc_initdec(MqcState *mqc, uint8_t *bp, int raw, int reset);

/**
 * MQ decoder.
 * @param mqc       MQ decoder state
 * @param cxstate   Context
 * @return          Decision (0 to 1)
 */
int ff_mqc_decode(MqcState *mqc, uint8_t *cxstate);

static av_always_inline void ff_mqc_bytein_inline(uint8_t **bpp,
                                                  unsigned int *cp,
                                                  unsigned int *ctp)
{
    uint8_t *bp = *bpp;
    if (*bp == 0xff) {
        if (*(bp + 1) > 0x8f) {
            *ctp = 8;
        } else {
            bp++;
            *cp += 0xfe00U - ((unsigned int)*bp << 9);
            *ctp = 7;
        }
    } else {
        bp++;
        *cp += 0xff00U - ((unsigned int)*bp << 8);
        *ctp = 8;
    }
    *bpp = bp;
}

static av_always_inline void ff_mqc_renormd_inline(uint8_t **bpp,
                                                   unsigned int *ap,
                                                   unsigned int *cp,
                                                   unsigned int *ctp)
{
    unsigned int a = *ap;
    unsigned int c = *cp;
    unsigned int ct = *ctp;
    unsigned int shift = (unsigned int)(ff_clz(a) - 16);

    a <<= shift;
    if (shift <= ct) {
        c  <<= shift;
        ct  -= shift;
    } else {
        c     <<= ct;
        shift  -= ct;
        for (;;) {
            ff_mqc_bytein_inline(bpp, &c, &ct);
            if (shift <= ct) {
                c  <<= shift;
                ct  -= shift;
                break;
            }
            c     <<= ct;
            shift  -= ct;
        }
    }
    *ap  = a;
    *cp  = c;
    *ctp = ct;
}

static av_always_inline int ff_mqc_decode_mq_inline(uint8_t **bpp,
                                                    unsigned int *ap,
                                                    unsigned int *cp,
                                                    unsigned int *ctp,
                                                    uint8_t *cxstate)
{
    unsigned int st = *cxstate;
    uint32_t entry  = ff_mqc_dec_lut[st];
    unsigned int qe = entry & 0xFFFFU;
    unsigned int a  = *ap - qe;
    unsigned int c  = *cp;

    if ((c >> 16) < a) {
        if (a & 0x8000U) {
            *ap = a;
            return (int)(st & 1U);
        }
        /* MPS exchange */
        int d;
        if (a < qe) {
            d        = (int)((st & 1U) ^ 1U);
            *cxstate = (uint8_t)(entry >> 24);
        } else {
            d        = (int)(st & 1U);
            *cxstate = (uint8_t)((entry >> 16) & 0xFFU);
        }
        *ap = a;
        ff_mqc_renormd_inline(bpp, ap, cp, ctp);
        return d;
    } else {
        /* LPS exchange */
        int d;
        c -= a << 16;
        if (a < qe) {
            d        = (int)(st & 1U);
            *cxstate = (uint8_t)((entry >> 16) & 0xFFU);
        } else {
            d        = (int)((st & 1U) ^ 1U);
            *cxstate = (uint8_t)(entry >> 24);
        }
        *ap = qe;
        *cp = c;
        ff_mqc_renormd_inline(bpp, ap, cp, ctp);
        return d;
    }
}

static av_always_inline int ff_mqc_decode_bypass_inline(uint8_t **bpp,
                                                        unsigned int *cp,
                                                        unsigned int *ctp)
{
    unsigned int c  = *cp;
    unsigned int ct = *ctp;
    int bit = !(c & 0x40000000U);
    if (!ct)
        ff_mqc_bytein_inline(bpp, &c, &ct);
    c <<= 1;
    ct--;
    *cp  = c;
    *ctp = ct;
    return bit;
}

/* common */

/**
 * MQ-coder context initialisations.
 * @param mqc       MQ-coder context
 */
void ff_mqc_init_contexts(MqcState *mqc);

#endif /* AVCODEC_MQC_H */
