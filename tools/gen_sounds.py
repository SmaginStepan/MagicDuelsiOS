#!/usr/bin/env python3
"""Converts the Android sounds (res/raw, Ogg and WAV) into MagicDuel/Resources/sounds/*.caf.

iOS can't play Ogg. Every file becomes 44.1 kHz stereo Apple Lossless, so the app plays them all
through one audio format (a mono source goes to both sides at its own level). Run from the
repository root after the android submodule changes. Needs ffmpeg.
"""
import json
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "android/app/src/main/res/raw"
OUT = ROOT / "MagicDuel/Resources/sounds"


def channels(path):
    probe = ["ffprobe", "-v", "error", "-select_streams", "a:0", "-show_entries", "stream=channels", "-of", "json", str(path)]
    return json.loads(subprocess.check_output(probe))["streams"][0]["channels"]


def main():
    sources = sorted(p for p in SOURCE.iterdir() if p.suffix in (".ogg", ".wav"))
    if not sources:
        raise SystemExit(f"no sounds in {SOURCE}")
    shutil.rmtree(OUT, ignore_errors=True)
    OUT.mkdir(parents=True)
    for source in sources:
        mono = ["-af", "pan=stereo|c0=c0|c1=c0"] if channels(source) == 1 else ["-ac", "2"]
        subprocess.run(
            ["ffmpeg", "-v", "error", "-y", "-i", str(source), *mono, "-ar", "44100", "-c:a", "alac",
             "-sample_fmt", "s16p", "-map_metadata", "-1", "-fflags", "+bitexact", "-flags:a", "+bitexact",
             str(OUT / f"{source.stem}.caf")],
            check=True,
        )
    print(OUT.relative_to(ROOT), len(sources), "sounds")


if __name__ == "__main__":
    main()
