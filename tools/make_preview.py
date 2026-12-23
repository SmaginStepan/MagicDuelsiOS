#!/usr/bin/env python3
"""Puts the App Store preview video together from a capture of the app (MagicDuel/App/Capture.swift):
the frames and sounds.txt in the capture folder become an H.264 + stereo AAC file. Needs ffmpeg.

    python3 tools/make_preview.py <capture folder> <out.mp4>
"""
import array
import subprocess
import sys
from pathlib import Path

RATE = 44100
FPS = 30
ROOT = Path(__file__).resolve().parent.parent


def decode(name):
    path = next(ROOT.glob(f"MagicDuel/**/{name}.caf"))
    raw = subprocess.run(
        ["ffmpeg", "-loglevel", "error", "-i", str(path), "-f", "s16le", "-ac", "2", "-ar", str(RATE), "-"],
        check=True, capture_output=True).stdout
    return array.array("h", raw)


def main(folder, out):
    folder = Path(folder)
    frames = len(list(folder.glob("f*.jpg")))
    mix = [0.0] * (frames * RATE // FPS * 2)
    cache = {}
    for line in (folder / "sounds.txt").read_text().split("\n"):
        if not line:
            continue
        time, name, volume, pitch = line.split()
        data = cache.setdefault(name, decode(name))
        start = int(float(time) * RATE) * 2
        step, gain = float(pitch), float(volume)
        length = len(data) // 2
        for i in range(int((length - 1) / step)):
            at = start + 2 * i
            if at + 1 >= len(mix):
                break
            j = int(i * step)
            f = i * step - j
            for c in (0, 1):
                mix[at + c] += gain * (data[2 * j + c] * (1 - f) + data[2 * j + 2 + c] * f)
    peak = max(1.0, max(map(abs, mix)))
    scale = min(1.0, 32000 / peak)
    audio = folder / "audio.raw"
    audio.write_bytes(array.array("h", (int(v * scale) for v in mix)).tobytes())
    subprocess.run(
        ["ffmpeg", "-loglevel", "error", "-y",
         "-framerate", str(FPS), "-i", str(folder / "f%05d.jpg"),
         "-f", "s16le", "-ar", str(RATE), "-ac", "2", "-i", str(audio),
         "-c:v", "libx264", "-profile:v", "high", "-level", "4.0", "-pix_fmt", "yuv420p",
         "-b:v", "11M", "-maxrate", "12M", "-bufsize", "22M", "-r", str(FPS),
         "-c:a", "aac", "-b:a", "256k", "-shortest", "-movflags", "+faststart", out],
        check=True)


if __name__ == "__main__":
    main(*sys.argv[1:3])
