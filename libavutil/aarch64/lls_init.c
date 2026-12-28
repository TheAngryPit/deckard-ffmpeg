/*
 * AArch64 NEON optimised linear least squares model
 * Copyright (c) 2026 Tim Soret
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

#include <stddef.h>

#include "libavutil/attributes.h"
#include "libavutil/lls.h"
#include "libavutil/aarch64/cpu.h"

_Static_assert(offsetof(LLSModel, covariance)  == 0,     "LLSModel.covariance offset mismatch");
_Static_assert(offsetof(LLSModel, coeff)       == 10368, "LLSModel.coeff offset mismatch");
_Static_assert(offsetof(LLSModel, indep_count) == 18816, "LLSModel.indep_count offset mismatch");

void ff_update_lls_neon(LLSModel *m, const double *var);
double ff_evaluate_lls_neon(LLSModel *m, const double *var, int order);

av_cold void ff_init_lls_aarch64(LLSModel *m)
{
    int cpu_flags = av_get_cpu_flags();

    if (have_neon(cpu_flags)) {
        m->update_lls   = ff_update_lls_neon;
        m->evaluate_lls = ff_evaluate_lls_neon;
    }
}
