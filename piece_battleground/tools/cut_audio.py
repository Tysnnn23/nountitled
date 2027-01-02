#!/usr/bin/env python3
"""Cuts the two candidate passages of the transformation sound out of the reference clip:  python3 tools/cut_audio.py clip.mp4 [waveform.png]
One continuous passage of exactly 9.0 s each, untouched timing, 10 ms fades at the ends, one constant gain (true peak -1.2 dB). The strong hit
falls at 8.0 s, when the shockwave leaves (Timeline.SHOCK). Needs ffmpeg, numpy, scipy (Pillow for the picture)."""
import os, subprocess, sys
import numpy as np, scipy.signal as sg
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets/audio"); SR, LENGTH, HIT, PEAK = 44100, 9.0, 8.0, 10 ** (-1.2 / 20)
PASSAGES = {"transformation_A": (16.86, 16.92), "transformation_B": (63.12, 63.18)}  # where the hit starts, in the clip

def pcm(path, *filters): return np.frombuffer(subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-map", "0:a:0", *filters, "-ac", "2", "-ar", str(SR), "-f", "f32le", "-"], capture_output=True, check=True).stdout, "<f4").reshape(-1, 2)
def true_peak(x): return np.abs(sg.resample_poly(x, 4, 1, axis=0)).max()
def onset(x, a, b):
    """First sample where the energy above 1.5 kHz passes half way (in dB) between before and after."""
    high = sg.sosfiltfilt(sg.butter(4, 1500, "hp", fs=SR, output="sos"), x.mean(1)); w = SR // 500; e = 20 * np.log10(np.sqrt(np.convolve(high ** 2, np.ones(w) / w, "same")) + 1e-9); i, j = int(a * SR), int(b * SR)
    limit = (np.median(e[i - SR // 10:i]) + np.percentile(e[j:j + SR // 10], 60)) / 2; return i + int(np.argmax(e[i:j] > limit))

clip = sys.argv[1]; full = pcm(clip); os.makedirs(OUT, exist_ok=True); rows = []
for name, (a, b) in PASSAGES.items():
    hit = onset(full, a, b); start = hit - round(HIT * SR); n = round(LENGTH * SR); path = os.path.join(OUT, name + ".ogg"); gain = PEAK / true_peak(full[start:start + n])
    for _ in range(3):  # the encoder moves the peaks a little: measure what was written
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", clip, "-map", "0:a:0", "-af", f"atrim=start_sample={start}:end_sample={start + n},asetpts=N/SR/TB,volume={gain:.6f}:precision=float,afade=t=in:st=0:d=0.01,afade=t=out:st={LENGTH - 0.01}:d=0.01",
            "-c:a", "libvorbis", "-q:a", "8", "-ar", str(SR), "-ac", "2", "-map_metadata", "-1", "-fflags", "+bitexact", path], check=True)
        made = pcm(path); peak = true_peak(made)
        if peak <= 10 ** (-1 / 20): break
        gain *= PEAK / peak
    source = full[start:start + n]; same = np.corrcoef(made[:n].mean(1), source.mean(1))[0, 1]
    print(f"{name}: clip {start / SR:.3f} s -> {(start + n) / SR:.3f} s, hit at {hit / SR:.3f} s = {(hit - start) / SR:.3f} s of the passage; {len(made)} samples ({len(made) / SR:.4f} s), gain {20 * np.log10(gain):+.1f} dB, true peak {20 * np.log10(peak):.1f} dB, match with the clip {same:.4f}")
    rows.append((name, made))
if len(sys.argv) > 2:
    from PIL import Image, ImageDraw
    im = Image.new("RGB", (1500, 520), "white"); d = ImageDraw.Draw(im)
    for r, (name, x) in enumerate(rows):
        m = x.mean(1); y = 140 + 250 * r; k = len(m) / 1480
        for s in range(10): X = 10 + s * 1480 / 9; d.line((X, y - 115, X, y + 115), fill=(205, 60, 60) if s == 8 else (225, 225, 225), width=3 if s == 8 else 1); d.text((X + 3, y + 100), f"{s} s", fill=(120, 120, 120))
        for i in range(1480): q = m[int(i * k):int((i + 1) * k) + 1]; d.line((10 + i, y - q.max() * 110, 10 + i, y - q.min() * 110), fill=(35, 65, 130))
        d.text((14, y - 128), name + "   (red = 8 s, shockwave)", fill=(0, 0, 0))
    im.save(sys.argv[2])
