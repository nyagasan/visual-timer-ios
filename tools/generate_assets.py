#!/usr/bin/env python3
"""Generates App/Resources/beep.wav and the placeholder 1024px app icon.

Standard library only. Usage (from the repo root):  python3 tools/generate_assets.py

beep.wav reproduces the HTML `beep()`: 3 sine tones at 820 Hz starting at
0 / 0.25 / 0.5 s, each with an exponential gain ramp (0.08 -> 0.001 over 0.18 s) and
stopped at 0.2 s. Peak level is raised (0.6) so it works as an alarm/notification sound.
"""
import math
import os
import struct
import sys
import wave
import zlib

ROOT = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else os.getcwd()
RES = os.path.join(ROOT, "App", "Resources")


def make_beep(path: str) -> None:
    sr = 44100
    n = int(sr * 0.75)
    peak = 0.6
    samples = [0.0] * n
    for k in range(3):
        start = k * 0.25
        for i in range(int(0.2 * sr)):
            t = i / sr
            if t <= 0.18:
                g = peak * (0.001 / 0.08) ** (t / 0.18)
            else:  # short linear tail to 0 before the 0.2 s stop (avoids a click)
                g = peak * (0.001 / 0.08) * (1 - (t - 0.18) / 0.02)
            attack = min(1.0, t / 0.002)
            idx = int((start + t) * sr)
            if idx < n:
                samples[idx] += g * attack * math.sin(2 * math.pi * 820 * t)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1.0, min(1.0, s)) * 32767)) for s in samples))


def make_icon(path: str) -> None:
    size = 1024
    lcd = (0xD1, 0xD9, 0xC3)
    dark = (0x35, 0x43, 0x30)
    track = (0xBD, 0xC6, 0xB0)
    x0, x1 = 112, 912
    count, gap = 20, 12
    bw = (x1 - x0 - gap * (count - 1)) / count
    filled = 13
    rows = []
    for y in range(size):
        row = bytearray()
        for x in range(size):
            c = lcd
            if 560 <= y < 760 and x0 <= x < x1:
                rel = x - x0
                i = int(rel // (bw + gap))
                if rel - i * (bw + gap) < bw:
                    c = dark if i < filled else track
            if 300 <= y < 360 and x0 <= x < x1:
                c = dark if x < x0 + (x1 - x0) * 0.65 else track
            row += bytes(c)
        rows.append(b"\x00" + bytes(row))

    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    png = (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(b"".join(rows), 9))
        + chunk(b"IEND", b"")
    )
    with open(path, "wb") as f:
        f.write(png)


if __name__ == "__main__":
    icon_dir = os.path.join(RES, "Assets.xcassets", "AppIcon.appiconset")
    os.makedirs(icon_dir, exist_ok=True)
    make_beep(os.path.join(RES, "beep.wav"))
    make_icon(os.path.join(icon_dir, "AppIcon-1024.png"))
    print("wrote", os.path.join(RES, "beep.wav"), "and", os.path.join(icon_dir, "AppIcon-1024.png"))
