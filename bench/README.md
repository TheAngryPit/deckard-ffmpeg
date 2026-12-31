# deckard-ffmpeg Standalone Benchmark & Parity Suite

Standalone Windows x64 C++ benchmark and correctness harnesses for verifying `deckard-ffmpeg` against stock upstream FFmpeg `release/9.1` builds.

- **`bench_ffmpeg.cpp`** — Measures real-world playback and scrubbing latency on any local media files:
  - Cold header open (`OPEN_HDR_MS`) and `avformat_open_input` + `avformat_find_stream_info` (`OPEN+FSI_MS`)
  - Keyframe seek latency (`KEYFRAME_SEEK`) with seek / flush / decode breakdown
  - Frame-accurate long-GOP seek latency (`EXACT_SEEK`), optionally exercising Deckard-style `AVDISCARD_NONREF` lead-in frame skipping (disable with `--no-refine-skip`)
  - Backward scrubbing burst latency (`BACKWARD_SCRUB`)
  - Sequential decode throughput (`SEQ_DECODE_FPS`)
  - Deterministic 24-frame software-decoded FNV-64 pixel hash (`BITEXACT_HASH`) for bit-exact parity verification
  - Optional D3D11VA hardware acceleration (`--hw auto|d3d11va|sw`) with target-frame display-ready GPU completion synchronization (disable with `--no-gpu-sync` for raw async CPU-submit profiling) and I/O call tracing (`--trace-io`)
- **`bench_swscale.cpp`** — Verifies and benchmarks `libswscale` 10-bit / 12-bit YUV-to-RGB, P010LE, and NV12/NV21 conversion paths:
  - 42-case parity matrix comparing active CPU SIMD against both pure C (`-cpuflags 0`) and non-AVX2 (`-avx-avx2`), including 4K 10-bit 4:2:2 -> 960x540 RGB24, full 4K -> 1080p NV12 (`3,110,400` bytes), `SWS_BITEXACT`, and `SWS_FULL_CHR_H_INT`
  - Heap/row-overrun canary checks (`0xA5` sentinel padding past every destination row width)
  - 10 single-threaded 4K / 1080p throughput benchmarks (median ms and FPS)
- **`run_public_bench.ps1`** — 1-command real-footage Windows verifier requiring zero private media and zero synthetic files (auto-downloads official BtbN FFmpeg 9.1 with `-DownloadBtbN` + SHA-256-verified 1080p/4K/8K real public clips from `repo.jellyfin.org/test-videos/`, `fate-suite.ffmpeg.org`, and Wikimedia Commons with `-Include8K`, runs `bench_swscale` 42-case parity/canary + 10 throughput benchmarks + real-footage open/seek/scrub/decode with bit-exact FNV-64 verification).
- **`run_public_bench.sh`** — 1-command real-footage Linux/macOS POSIX verifier requiring zero synthetic files (runs `checkasm --bench`, downloads real public 1080p/4K/8K footage, verifies real-frame 4K HDR10 `swscale` C vs SIMD parity, and times real 4K/8K ProRes & `swscale` pipelines vs system `ffmpeg`).

## Standalone CLI smoke test

Run this against the directory containing the standalone `ffmpeg` and `ffprobe` binaries.
The minimal runtime bundled with Deckard Player intentionally omits some of these outputs.

```sh
python3 bench/test_standalone_cli.py /path/to/bin
```

The test uses the Python standard library and creates a temporary four-frame RGB MOV.
It checks the reported dimensions, frame count and frame rate, hashes the video stream
against the original bytes, then compares the PNG extracted at 0.5 seconds with the
third frame pixel for pixel. It runs offline and removes the MOV on exit.

## Building on Windows x64 (MSVC)

Run from a **Visual Studio 2022 x64 Native Tools Command Prompt** (or after calling `vcvars64.bat`), pointing `FF_OUT` at a built SDK directory (for example, the output of `scripts\build_win64_msvc.ps1`):

```powershell
$FF_OUT = "path\to\deckard-ffmpeg-out"   # must contain include/, bin/, and imports/ (or lib/)

# Compile bench_ffmpeg.exe
cl /nologo /O2 /EHsc /MD /std:c++17 `
   /I"$FF_OUT\include" `
   bench\bench_ffmpeg.cpp `
   /Fe:"$FF_OUT\bin\bench_ffmpeg.exe" `
   /link /LIBPATH:"$FF_OUT\imports" `
   avcodec.lib avformat.lib avutil.lib swscale.lib d3d11.lib ole32.lib

# Compile bench_swscale.exe
cl /nologo /O2 /EHsc /MD /std:c++17 `
   /I"$FF_OUT\include" `
   bench\bench_swscale.cpp `
   /Fe:"$FF_OUT\bin\bench_swscale.exe" `
   /link /LIBPATH:"$FF_OUT\imports" `
   swscale.lib avutil.lib
```

*(Place the compiled `.exe` binaries next to the target build's `avcodec-63.dll`, `avformat-63.dll`, `avutil-61.dll`, and `swscale-10.dll`, or add `$FF_OUT\bin` to `PATH`.)*

## Running Benchmarks & Parity Checks

### 1. Media Open, Seek, Scrub & Sequential Decode

```powershell
# Default 5-run benchmark with D3D11VA auto-detection and 24-frame bit-exact hash
.\bench_ffmpeg.exe --runs 5 --seq-frames 120 "path\to\clip_4k_hevc.mkv" "path\to\clip_8k_prores.mov"

# Force pure software decoding (e.g., to compare libdav1d / ProRes / CPU decoders directly)
.\bench_ffmpeg.exe --runs 5 --hw sw "path\to\clip_4k_av1.mkv"

# Trace exact AVIO read/seek counts during cold open
.\bench_ffmpeg.exe --runs 5 --trace-io "path\to\large_container.mp4"
```

Compare two builds fairly by interleaving runs on an idle system and verifying that every clip's `BITEXACT_HASH` matches identically between stock FFmpeg 9.1 and `deckard-ffmpeg`.

### 2. `libswscale` Parity, Canary Overrun & 4K Throughput

```powershell
# Full 42-case parity + canary overrun check followed by 10 single-threaded 4K benchmarks
.\bench_swscale.exe

# Parity & canary check only (exit code 0 = all 42 cases pass their pixel and canary checks)
.\bench_swscale.exe --parity-only

# Benchmarks only
.\bench_swscale.exe --bench-only
```

### 3. Pre-AVX2 Fallback & End-to-End Bit-Exact Verification

Verify runtime CPUID dispatch produces byte-identical decoded pixels on both AVX2 and pre-AVX2 paths using the built `ffmpeg.exe`:

```powershell
.\ffmpeg.exe -v error -cpuflags all        -i "clip.mov" -frames:v 8 -f rawvideo - | certutil -hashfile - SHA256
.\ffmpeg.exe -v error -cpuflags -avx-avx2  -i "clip.mov" -frames:v 8 -f rawvideo - | certutil -hashfile - SHA256
```

## Exact seek pixel check

`test_exact_seek.c` checks the software decoder outside the timing loop. It decodes
96 frames in presentation order with a single-threaded decoder, then uses a
separate decoder to seek repeatedly across keyframes and back from EOF. For each
of 112 seeks it compares the timestamp and every visible Y, U and V byte with
the matching frame from the linear pass. The same decoder handles every seek,
including repeated and backwards seeks, with a flush between them.

Generate the short, silent fixture with a separate FFmpeg installation that
provides libx264. The Deckard build under test only needs to decode it.

```sh
ffmpeg -v error -f lavfi -i testsrc2=size=160x96:rate=24000/1001 \
    -frames:v 96 -c:v libx264 -pix_fmt yuv420p -g 24 -bf 3 -sc_threshold 0 \
    -video_track_timescale 24000 fixture.mov
```

With the Deckard headers and shared libraries in `$FF_OUT/include` and
`$FF_OUT/lib`, run from the repository root on macOS or Linux.

```sh
cc -std=c11 -O2 -Wall -Wextra -I"$FF_OUT/include" bench/test_exact_seek.c \
    -L"$FF_OUT/lib" -Wl,-rpath,"$FF_OUT/lib" -lavformat -lavcodec -lavutil \
    -o test_exact_seek
./test_exact_seek fixture.mov
```

The optional `thread_count` argument accepts 1 to 32 and defaults to 1.
For example, `./test_exact_seek fixture.mov 4` requests four threads for the
seek decoder. The reference decoder always uses one thread. For H.264, HEVC,
VP9 and ProRes, a request above one fails if FFmpeg frame threading is not active.
If the selected AV1 decoder is libdav1d, the program reports the configured
count separately from FFmpeg frame threading. This does not measure how many
libdav1d workers actually run.

The same command accepts 10-bit HEVC, VP9 or AV1 files. Generate the following
fixtures with a separate FFmpeg installation that has libx265, libvpx and
libsvtav1. The tested build needs the corresponding decoders. For the four-thread AV1 command below, use a build that selects libdav1d.

```sh
ffmpeg -v error -f lavfi -i testsrc2=size=160x96:rate=24000/1001 \
    -frames:v 96 -c:v libx265 -pix_fmt yuv420p10le \
    -x265-params 'pools=none:frame-threads=1:keyint=24:min-keyint=24:scenecut=0:bframes=3:open-gop=0:log-level=error' \
    -tag:v hvc1 -video_track_timescale 24000 hevc.mov
ffmpeg -v error -f lavfi -i testsrc2=size=160x96:rate=24000/1001 \
    -frames:v 96 -c:v libvpx-vp9 -row-mt 1 -cpu-used 5 -pix_fmt yuv420p10le \
    -g 24 -video_track_timescale 24000 -f mp4 vp9.mov
ffmpeg -v error -f lavfi -i testsrc2=size=160x96:rate=24000/1001 \
    -frames:v 96 -c:v libsvtav1 -flags:v +cgop -preset 10 -svtav1-params 'lp=2' \
    -pix_fmt yuv420p10le -g 24 -video_track_timescale 24000 -f mp4 av1.mov
./test_exact_seek hevc.mov 4
./test_exact_seek vp9.mov 4
./test_exact_seek av1.mov 4
```

To check ProRes 422 HQ, generate a 10-bit 4:2:2 fixture with `prores_ks`.
Each frame is a keyframe, so every seek can land directly on its target.

```sh
ffmpeg -v error -f lavfi -i testsrc2=size=160x96:rate=24000/1001 \
    -frames:v 96 -c:v prores_ks -profile:v 3 -pix_fmt yuv422p10le \
    -video_track_timescale 24000 prores.mov
./test_exact_seek prores.mov 4
```

A successful run prints `Matched 112 seeks against linear decode` and the
number of keyframes and B-frames. Each fixture must contain exactly 96 frames,
a 1/24000 time base, multiple keyframes and the shown dimensions. H.264 must
be 8-bit yuv420p, with four keyframes and at least one B-frame. HEVC, VP9 and
AV1 must be 10-bit yuv420p10le. ProRes must use the HQ profile and yuv422p10le,
with 96 keyframes and no B-frames. Other codecs and formats are rejected.
