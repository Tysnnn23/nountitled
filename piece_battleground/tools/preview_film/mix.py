"""Plays what Sounds.luau asked for in the film (written by dump.luau), from the real file, for film.sh.

    python mix.py <dump.json> <fighter_sounds.ogg> <out.wav>

Each sound: its region of the file, its pitch, its volume at every step, and the roll-off "InverseTapered" of Roblox between the ears
(the camera) and the place where it lies. A sound that lies on a part is heard as one point, so the two channels of the file become one,
which then leans to the side of that point. At the end, one single gain brings the loudest instant to PEAK (-1.5 dB).
The whole game is mixed first; then the film takes its pieces from it, each at its pace. A piece that is slowed down is played like a tape that
turns slower: lower, and softer by SLOW dB. After a cut, what still rings goes away in TAIL seconds.
"""
import json
import os
import subprocess
import sys
from fractions import Fraction

import numpy as np
from scipy.io import wavfile
from scipy.ndimage import map_coordinates
from scipy.signal import resample_poly

RATE = 44100
PEAK = float(os.environ.get("PEAK", -1.5))
SLOW = float(os.environ.get("SLOW", -6))
TAIL = 0.3
LEAN = 0.6  # of a sound right at the side: 0 = always in the middle, 1 = in one ear only


def cut(mixed, first, last, cuts, begin, end):
    """The sound of the film from `begin` to `end`, out of the one of the game."""
    film = np.zeros((round((end - begin) * RATE), 2))
    for i, one in enumerate(cuts):
        follows = i + 1 < len(cuts)
        tail = TAIL if follows and one["pace"] == 1 else 0
        to = min(one["to"] + tail, last)
        if to <= one["from"]:
            break
        piece = mixed[round((one["from"] - first) * RATE):round((to - first) * RATE)]
        if one["pace"] != 1:
            slower = 1 / Fraction(one["pace"]).limit_denominator(64)
            piece = resample_poly(piece, slower.numerator, slower.denominator, axis=0) * 10 ** (SLOW / 20)
        else:
            piece = piece.copy()
        if i:
            piece[:220] *= np.linspace(0, 1, 220)[:len(piece), None]
        if follows:
            fade = round((tail or 0.04) * RATE)
            piece[-fade:] *= (np.linspace(1, 0, fade) ** 2)[-len(piece):, None]
        start = round((one["film"] - begin) * RATE)
        if start < 0:
            piece, start = piece[-start:], 0
        place = film[start:start + len(piece)]
        place += piece[:len(place)]
    return film


def main():
    with open(sys.argv[1]) as file:
        data = json.load(file)
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", sys.argv[2], "-f", "f32le", "-ac", "2", "-ar", str(RATE), "-"], stdout=subprocess.PIPE, check=True).stdout
    source = np.frombuffer(raw, np.float32).reshape(-1, 2).mean(1).astype(float)
    sound = data["sound"]
    times, ears = np.array(sound["times"]), np.array(sound["ears"])  # one more time than ears: the end
    first = times[0]
    mixed = np.zeros((round((times[-1] - first) * RATE) + RATE, 2))
    for one in sound["list"]:
        index, volumes = one["index"], np.array(one["volumes"])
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
        moments = times[index:index + len(volumes) + 1] - one["start"]
        lasts = min((one["region"][1] - one["region"][0]) / one["speed"], moments[-1])
        t = np.arange(int(lasts * RATE)) / RATE
        at = (one["region"][0] + t * one["speed"]) * RATE
        piece = map_coordinates(source, [at], order=3, mode="constant")
        piece *= np.interp(t, moments[:-1], volumes * loud)
        piece[-220:] *= np.linspace(1, 0, min(220, len(piece)))  # 5 ms: cut without a click
        lean = np.interp(t, moments[:-1], side)
        start = round((one["start"] - first) * RATE)
        place = mixed[start:start + len(piece)]
        place[:, 0] += (piece * np.sqrt(1 - lean))[:len(place)]
        place[:, 1] += (piece * np.sqrt(1 + lean))[:len(place)]
    mixed = cut(mixed, first, times[-1], sound["cuts"], data["from"], data["to"])
    top = np.abs(mixed).max()
    gain = 10 ** (PEAK / 20) / top if top > 0 else 1
    wavfile.write(sys.argv[3], RATE, (mixed * gain * 32767).astype(np.int16))
    print(f"{len(sound['list'])} sounds mixed, {20 * np.log10(gain):+.1f} dB, loudest instant at {data['from'] + np.abs(mixed).max(1).argmax() / RATE:.2f} s")


main()
