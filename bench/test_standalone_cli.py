#!/usr/bin/env python3
# SPDX-License-Identifier: LGPL-2.1-or-later
"""Check MOV metadata, stream hashing and PNG extraction in a standalone build."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bin_dir", type=Path, help="directory containing ffmpeg and ffprobe")
    bin_dir = parser.parse_args().bin_dir.resolve()
    suffix = ".exe" if os.name == "nt" else ""
    ffmpeg = bin_dir / ("ffmpeg" + suffix)
    ffprobe = bin_dir / ("ffprobe" + suffix)

    frames = [
        bytes(c for y in range(16) for x in range(16) for c in (x * 17, y * 17, i * 64))
        for i in range(4)
    ]
    raw = b"".join(frames)
    with tempfile.TemporaryDirectory() as tmp:
        mov = Path(tmp) / "rgb.mov"
        subprocess.run([
            ffmpeg, "-v", "error", "-f", "rawvideo", "-pixel_format", "rgb24",
            "-video_size", "16x16", "-framerate", "4", "-i", "pipe:0",
            "-c:v", "rawvideo", mov,
        ], input=raw, check=True)

        probe = subprocess.check_output([
            ffprobe, "-v", "error", "-select_streams", "v:0", "-show_entries",
            "stream=width,height,nb_frames,avg_frame_rate", "-of", "json", mov,
        ])
        streams = json.loads(probe)["streams"]
        if streams != [{"width": 16, "height": 16, "nb_frames": "4", "avg_frame_rate": "4/1"}]:
            raise SystemExit(f"Unexpected MOV metadata: {streams}")

        digest = subprocess.check_output([
            ffmpeg, "-v", "error", "-i", mov, "-map", "0:v:0", "-c", "copy",
            "-f", "hash", "-hash", "sha256", "pipe:1",
        ]).decode("ascii").strip()
        expected = "SHA256=" + hashlib.sha256(raw).hexdigest()
        if digest != expected:
            raise SystemExit(f"Video stream hash: expected {expected}, got {digest}")

        png = subprocess.check_output([
            ffmpeg, "-v", "error", "-ss", "0.5", "-i", mov, "-frames:v", "1",
            "-c:v", "png", "-f", "image2pipe", "pipe:1",
        ])
        if not png.startswith(b"\x89PNG\r\n\x1a\n"):
            raise SystemExit("Missing PNG signature on image2pipe output")
        pixels = subprocess.check_output([
            ffmpeg, "-v", "error", "-f", "image2pipe", "-c:v", "png", "-i", "pipe:0",
            "-pix_fmt", "rgb24", "-f", "rawvideo", "pipe:1",
        ], input=png)
        if pixels != frames[2]:
            raise SystemExit("PNG at 0.5 s does not match RGB frame 2")
    print("PASS: MOV metadata, video stream SHA-256 and frame 2 PNG")


if __name__ == "__main__":
    main()
