# Deckard `libdav1d 1.6.0` Patch Series (25 Patches, BSD-2-Clause)

Twenty-five self-contained, strictly **BSD-2-Clause** patches against official upstream VideoLAN **`libdav1d 1.6.0 ("Concorde")`** (tag `1.6.0`, commit `fea5342874`), verified **100% bit-exact** head-to-head against stock `dav1d 1.6.0`:

- **Windows x64 MSVC Release** (local Intel Core i7-7800X Skylake-X, **AVX2 + BMI2**, zero PGO): **`6,013 / 6,013` full `checkasm` PASS × 3 seeds** (`0` failures), **`47 / 47` NASM `.asm` cross-ABI PASS (`win64` + `elf64 -DPIC`)**, **`0` EVEX-in-AVX2 leaks** across `4,284` symbols, + bit-exact 4K 10-bit HDR10 & 4K 8-bit AV1 MD5 parity!
- **Bare-Metal Apple M4 macOS** (Apple Clang 21, **ARM64 NEON / DOTPROD / I8MM**, zero PGO): **`3,031 / 3,031` full `checkasm` PASS × 3 seeds** (`0` failures), **`75 / 75` high-water gated kernels PASS** (`0` hard regressions, `0` watchlist), + bit-exact 4K 10-bit HDR10 & 4K 8-bit AV1 MD5 parity!
- **Linux x86-64 GCC** (`ubuntu-24.04` CI, AMD EPYC 9V74 & Intel Xeon 6975P-C, **AVX-512 ICL + AVX2**): **`66 / 66` high-water gated kernels** + full `checkasm` (`-Dtrim_dsp=false`, zero PGO).

---

## Complete 25-Patch Inventory (`0001`–`0025`)

| # | Patch | Arch / Class | Target Kernels & Verified Speedup vs Stock `dav1d 1.6.0` (Zero PGO, Bit-Exact) |
|---|---|---|---|
| `0001` | `0001-packed-2d-scan-descriptors.patch` | Portable C | Pre-packed 16-bit `dav1d_scan_ctx[tx]` tables eliminating per-coeff 2D coordinate extraction in `decode_coefs()` |
| `0002` | `0002-inline-msac-bool-equi.patch` | Portable C / x86 | Inlined 10-op scalar `dav1d_msac_decode_bool_equi_inline` + register-cached `dav1d_msac_decode_bools` |
| `0003` | `0003-x86-resize-avx2.patch` | **Same-ISA AVX2** | `resize_8bpc_avx2` **`3.96x`** Skylake-X (**`4.83x`** Xeon / **`4.48x`** EPYC 9V74); `resize_16bpc_avx2` **`2.59x`** Skylake-X (**`2.84x`** Xeon / **`2.24x`** EPYC 9V74) |
| `0004` | `0004-x86-lf-mask-avx2.patch` | **Same-ISA AVX2** | `mask_edges_inter_outer_w{1..32}_avx2` **6/6 wins**: **`1.15x–2.09x`** Skylake-X (`w32` **`4.17x`** Xeon / **`1.92x`** EPYC 9V74) |
| `0005` | `0005-x86-filmgrain-avx2.patch` | **Same-ISA AVX2** | `gen_grain_{y,uv}_ar{0..3}_{8,16}bpc_avx2` **32/32 wins**: **`1.19x–1.87x`** Skylake-X (up to **`2.21x`** Xeon / **`2.16x`** EPYC 9V74) |
| `0006` | `0006-x86-cdef16-avx2.patch` | **Same-ISA AVX2** | `cdef_filter_8x8_{01,10,11}_16bpc_avx2` **3/3 wins**: **`1.11x–1.21x`** Skylake-X (**`1.19x–1.30x`** EPYC 9V74, **`1.09x–1.12x`** Xeon) |
| `0007` | `0007-x86-refmvs-load-tmvs-avx2.patch` | *ISA Upgrade (AVX2 vs SSE4.1)* | `load_tmvs_avx2`: **`2.11x–3.34x`** vs SSE4.1 (**`3.36x–3.72x`** vs C) Skylake-X (**`1.21x–1.35x`** vs SSE4.1 EPYC 9V74) |
| `0008` | `0008-arm64-ipred-paeth-neon.patch` | **Same-ISA NEON** | `intra_pred_paeth_w*_{8,16}bpc_neon`: **`1.05x–1.34x`** (8bpc) & **`1.04x–1.37x`** (16bpc) on bare-metal Apple M4 |
| `0009` | `0009-arm64-wiener16-neon.patch` | **Same-ISA NEON** | `wiener_{5,7}tap_{10,12}bpc_neon` **4/4 wins**: **`1.12x–1.15x`** on Apple M4 |
| `0010` | `0010-x86-wiener-avx2.patch` | **Same-ISA AVX2** | `wiener_{5,7}tap_{8,10,12}bpc_avx2` **6/6 wins**: **`1.10x`** (8bpc) & **`1.05x–1.10x`** (10/12bpc) on Skylake-X |
| `0011` | `0011-x86-cdef8-avx2.patch` | **Same-ISA AVX2** | `cdef_filter_{4x4,4x8,8x8}_{01,10,11}_8bpc_avx2` **9/9 wins**: **`1.30x–1.97x`** Skylake-X (`4x8_01` **`1.97x`**, `4x8_11` **`1.94x`**, `8x8_01` **`1.64x`**) |
| `0012` | `0012-arm64-lf-mask-neon.patch` | *ARM64 NEON vs C* | `mask_edges_inter_outer_w{1..32}_neon` **6/6 wins**: **`6.83x`** (`w32`), **`4.96x`** (`w16`), **`2.97x`** (`w8`) on Apple M4 |
| `0013` | `0013-arm64-filmgrain-neon.patch` | **Same-ISA NEON** | `gen_grain_{y,uv}_ar{1..3}_{8,16}bpc_neon`: **`1.21x–1.34x`** (8bpc) & **`1.23x–1.42x`** (16bpc) on Apple M4 |
| `0014` | `0014-arm64-cdef-neon.patch` | **Same-ISA NEON** | `cdef_filter_*_{8,16}bpc_neon` **18/18 wins**: **`1.08x–1.49x`** (8bpc) & **`1.04x–1.17x`** (16bpc) on Apple M4 |
| `0015` | `0015-arm64-sgr-neon.patch` | **Same-ISA NEON** | `sgr_{3x3,5x5,mix}_{8,10}bpc_neon` **6/6 wins**: **`1.23x–1.29x`** (8bpc) & **`1.12x–1.15x`** (10bpc) on Apple M4 |
| `0016` | `0016-arm64-refmvs-neon.patch` | **Same-ISA NEON** | `load_tmvs_neon`: **`1.91x–1.93x`** (`12,349.6 -> 6,449.8 ns`) on Apple M4 |
| `0017` | `0017-x86-filmgrain-apply-nogather-avx2.patch` | **Same-ISA AVX2** | Pure-SIMD `vpshufb` 256-entry LUT + 2-row fused 8bpc `fgy`/`fguv` beating stock `1.6.0` (`e97b5d05` scalar `VPGATHERBW`) **7/7 wins**: **`1.27x`** (`fgy`) & **`1.34x–1.61x`** (`fguv`) on Skylake-X |
| `0018` | `0018-x86-msac-nostlf-bmi2.patch` | **Same-ISA SSE2 + AVX2/BMI2** | STLF-free + BMI2 MSAC: `hi_tok` **`1.82x`** Same-ISA SSE2, `adapt16` **`1.16x`** Same-ISA AVX2 on Skylake-X |
| `0019` | `0019-x86-filmgrain16-nogather-avx2-avx512.patch` | **Same-ISA AVX2 + AVX-512** | 16bpc HDR10 film-grain apply: 4-chain direct-memory 64-bit LUT + `psllw` replacing `pmaddubsw+paddw` (**`1.13x–1.16x`** `fgy_16bpc`, **`1.10x–1.12x`** `fguv_444_csfl1` vs `1.6.0` `e97b5d05`, zero regressions on `420/422/444_csfl0`) + gather-free 512-bit `nogather_avx512icl` for Zen 4 |
| `0020` | `0020-arm64-wiener8-neon-dotprod-i8mm.patch` | **Same-ISA NEON + DOTPROD/I8MM** | 8bpc Wiener loop restoration on Apple M4: **`1.06x–1.08x`** Same-ISA NEON, **`1.09x–1.23x`** DOTPROD, **`1.11x–1.25x`** I8MM |
| `0021` | `0021-arm64-warp-mc16-neon-dotprod-i8mm.patch` | **Same-ISA NEON + DOTPROD/I8MM** | Rebased onto `1.6.0` (`61a127cd..39626fd8`) preserving all `1.6.0` `put`/`prep`/`H`/`V` prefetches & scheduling: fused HV `mc_8tap_*_hv_16bpc_neon` **`1.04x–1.10x`**, `warp_8x8{,t}_16bpc_neon` **`1.03x–1.04x`**, 8bpc `warp_8x8{,t}` **`1.09x–1.15x`** DOTPROD / **`1.15x–1.22x`** I8MM on Apple M4 |
| `0022` | `0022-arm64-resize-neon.patch` | *ARM64 NEON/DOTPROD/I8MM vs C* | First ARM64 `resize` SIMD in `dav1d`: **`18.92x`** Baseline NEON / **`22.98x`** DOTPROD / **`24.50x`** I8MM (8bpc) & **`11.70x`** (16bpc) on Apple M4 |
| `0023` | `0023-arm64-msac-adapt16-stlf-free-tbl.patch` | **Same-ISA NEON** | STLF-free `tbl` `msac_decode_symbol_adapt16_neon`: **`1.15x`** (`4.5 -> 3.9 ns`) on Apple M4 |
| `0024` | `0024-x86-avx2-mc-8tap-evenodd-sliding-v.patch` | **Same-ISA AVX2** | Even/odd sliding-window vertical 8-tap MC (`mc_8tap_regular_w{32,64,128}_v_8bpc_avx2`): **`1.32x–1.38x`** on Skylake-X |
| `0025` | `0025-x86-avx2-sgr-hoisted-direct-fused-n01.patch` | **Same-ISA AVX2** | Hoisted direct-fused SGR loop restoration: **`1.12x`** (`sgr_5x5_8bpc`), **`1.05x–1.07x`** (`sgr_{3x3,5x5,mix}_10bpc`) on Skylake-X |

---

## Real-Footage End-to-End 4K AV1 Decode Proof vs Stock `dav1d 1.6.0`

Measured with identical Release builds of **stock `dav1d 1.6.0` (`fea5342874`)** vs **patched `dav1d 1.6.0` (`25` patches)**, **ZERO PGO**, 5-run interleaved median:

### Windows x64 MSVC — Intel Core i7-7800X (Skylake-X, 6C/12T, AVX2)
- **4K 10-bit HDR10 AV1 (Jellyfin 40M, 300 frames)** — MD5 `4fe5e9e92c7d9f821e02038b69463a19 == 4fe5e9e92c7d9f821e02038b69463a19` (**0 byte differences**):
  - **1-Thread:** `8.769 s (34.21 fps)` -> **`8.452 s (35.49 fps)` = `+3.75%`**
  - **6-Thread:** `2.491 s (120.45 fps)` -> **`2.407 s (124.62 fps)` = `+3.46%`**
- **4K 8-bit 60fps AV1 (67 frames)** — MD5 `2e053dfe4339f92a018710dfdaa9b570 == 2e053dfe4339f92a018710dfdaa9b570` (**0 byte differences**):
  - **6-Thread:** `0.476 s (140.61 fps)` -> **`0.466 s (143.79 fps)` = `+2.26%`**

### Bare-Metal macOS ARM64 — Apple M4 (Apple Clang 21, NEON/DOTPROD/I8MM)
- **4K 10-bit HDR10 AV1 (Jellyfin 40M, 300 frames)** — MD5 `4fe5e9e92c7d9f821e02038b69463a19 == 4fe5e9e92c7d9f821e02038b69463a19` (**0 byte differences**):
  - **1-Thread:** `3.647 s (82.27 fps)` -> **`3.580 s (83.79 fps)` = `+1.85%`**
  - **8-Thread:** `1.162 s (258.24 fps)` -> **`1.155 s (259.77 fps)` = `+0.59%`**
- **4K 8-bit 60fps AV1 (67 frames)** — MD5 `2e053dfe4339f92a018710dfdaa9b570 == 2e053dfe4339f92a018710dfdaa9b570` (**0 byte differences**):
  - **1-Thread:** `0.503 s (133.17 fps)` -> **`0.484 s (138.40 fps)` = `+3.92%`**
  - **8-Thread:** `0.136 s (494.21 fps)` -> **`0.132 s (507.60 fps)` = `+2.71%`**

## Applying & Verifying Standalone

```bash
git clone https://code.videolan.org/videolan/dav1d.git && cd dav1d
git checkout fea5342874
for p in /path/to/deckard-ffmpeg/patches/dav1d/*.patch; do git apply "$p"; done
meson setup build --buildtype=release -Dtrim_dsp=false -Denable_tests=true
ninja -C build tests/checkasm
./build/tests/checkasm 1
./build/tests/checkasm --bench --csv --test=mc_8bpc --function="resize*"
```
