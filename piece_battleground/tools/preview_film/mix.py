"""Plays what Sounds.luau asked for in the film (written by dump.luau), from the real file, for film.sh.

    python mix.py <dump.json> <fighter_sounds.ogg> <out.wav>

Each sound: its region of the file, its pitch, its volume at every step, and the roll-off "InverseTapered" of Roblox between the ears
(the camera) and the place where it lies. A sound that lies on a part is heard as one point, so the two channels of the file become one,
which then leans to the side of that point. At the end, one single gain brings the loudest instant to PEAK (-1.5 dB).
"""
import json
import os
import subprocess
import sys

import numpy as np
from scipy.io import wavfile
from scipy.ndimage import map_coordinates

RATE = 44100
PEAK = float(os.environ.get("PEAK", -1.5))
LEAN = 0.6  # of a sound right at the side: 0 = always in the middle, 1 = in one ear only


def main():
    with open(sys.argv[1]) as file:
        data = json.load(file)
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", sys.argv[2], "-f", "f32le", "-ac", "2", "-ar", str(RATE), "-"], stdout=subprocess.PIPE, check=True).stdout
    source = np.frombuffer(raw, np.float32).reshape(-1, 2).mean(1).astype(float)
    sound = data["sound"]
    first, step, ears = sound["first"], sound["step"], np.array(sound["ears"])
    mixed = np.zeros((round((data["to"] - first) * RATE) + RATE, 2))
    for one in sound["list"]:
        index, volumes = round((one["start"] - first) / step), np.array(one["volumes"])
        if not len(volumes):
            continue
        ear = ears[index:index + len(volumes)]
        way = np.array(one["places"])[:len(ear)] - ear[:, :3]
        volumes = volumes[:len(ear)]
        away = np.maximum(np.linalg.norm(way, axis=1), 1e-6)
        near, far = one["near"], one["far"]
        # like 1 / distance close to the source, then down to nothing at the far end
        loud = np.minimum(near / np.maximum(away, near), np.clip((far - away) / (far - near), 0, 1) ** 2)
        side = (way * ear[:, [3, 6, 9]]).sum(1) / away * LEAN * np.minimum(away / 5, 1)
        lasts = min((one["region"][1] - one["region"][0]) / one["speed"], len(volumes) * step)
        t = np.arange(int(lasts * RATE)) / RATE
        at = (one["region"][0] + t * one["speed"]) * RATE
        piece = map_coordinates(source, [at], order=3, mode="constant")
        piece *= np.interp(t, np.arange(len(volumes)) * step, volumes * loud)
        piece[-220:] *= np.linspace(1, 0, min(220, len(piece)))  # 5 ms: cut without a click
        lean = np.interp(t, np.arange(len(volumes)) * step, side)
        start = round((one["start"] - first) * RATE)
        place = mixed[start:start + len(piece)]
        place[:, 0] += (piece * np.sqrt(1 - lean))[:len(place)]
        place[:, 1] += (piece * np.sqrt(1 + lean))[:len(place)]
    begin = round((data["from"] - first) * RATE)
    mixed = mixed[begin:begin + round((data["to"] - data["from"]) * RATE)]
    top = np.abs(mixed).max()
    gain = 10 ** (PEAK / 20) / top if top > 0 else 1
    wavfile.write(sys.argv[3], RATE, (mixed * gain * 32767).astype(np.int16))
    print(f"{len(sound['list'])} sounds mixed, {20 * np.log10(gain):+.1f} dB, loudest instant at {data['from'] + np.abs(mixed).max(1).argmax() / RATE:.2f} s")


main()
