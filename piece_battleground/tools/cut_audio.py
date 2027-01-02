#!/usr/bin/env python3
"""Makes assets/audio/fighter_sounds.ogg, the one sound file of the fighter, out of the two reference clips:
    python3 tools/cut_audio.py transformation_clip.mp4 gameplay_clip.mp4 [picture.png]
Every sound is a cut of the clips (levels, fades, filters, small changes of pitch); nothing is synthesised. The passages with a
voice are in KEEP_OUT: a cut that touches one stops the script. It then decodes what it wrote and measures it: place of every
part, peaks, joins, voices, and the sounds that play together in the game, added with the volumes of Config.Sound: too loud, it stops.
Times of the scene are those of Timeline.luau and of the keys in Poses.luau, those of the special attacks are in
Config.Attacks. New sounds go at the end: what was uploaded once keeps its place, to the sample.
Needs ffmpeg, numpy, scipy (Pillow for the picture)."""
import os, re, subprocess, sys
import numpy as np, scipy.signal as sg

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT, SR, PEAK = os.path.join(ROOT, "assets/audio"), 44100, 10 ** (-1.2 / 20)
ROOM = 0.6  # dB more under the peak for the sounds whose peaks are held down: the encoder lifts many of them
KEEP_OUT = {1: [(16.86, 19.0), (54.5, 58.95), (66.1, 68.6)], 2: [(284.60, 284.76), (285.33, 285.50), (286.43, 287.2), (317.4, 317.6), (318.22, 318.34), (318.79, 319.8), (443.1, 443.3), (443.85, 444.05), (325.7, 327.6), (298.88, 301.35), (302.6, 305.55), (307.05, 308.6)]}
RINGS = {1: [72.31, 70.81, 69.44], 2: [271.055, 223.8419, 224.6319, 283.81, 287.94, 316.395, 333.2807, 334.0507, 337.3307, 394.0182, 400.9082, 401.6882, 413.2757, 418.6957, 442.3096, 450.6896, 510.6017, 511.3817, 518.8717, 530.6559, 535.5559]}


def pcm(path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-map", "0:a:0", "-ac", "2", "-ar", str(SR), "-f", "f32le", "-"], capture_output=True, check=True).stdout
    return np.frombuffer(raw, "<f4").reshape(-1, 2).astype(float)


# ---------------------------------------------------------------- small tools
def at(seconds): return int(round(seconds * SR))
def gain(db): return 10 ** (db / 20)
def level(x): return 20 * np.log10(np.sqrt((x ** 2).mean()) + 1e-9)
def true_peak(x): return np.abs(sg.resample_poly(x, 4, 1, axis=0)).max()
def sos(x, *args): return sg.sosfiltfilt(sg.butter(*args, fs=SR, output="sos"), x, axis=0, padlen=min(len(x) - 1, 3000))
def high(x, f, order=4): return sos(x, order, f, "hp")
def low(x, f, order=4): return sos(x, order, f, "lp")
def speed(x, r): return sg.resample_poly(x, 1000, int(round(1000 * r)), axis=0)  # r > 1: higher and shorter


def notch(x, *lines):  # a steady note of the music, taken out
    for f in lines:
        b, a = sg.iirnotch(f, 18, fs=SR)
        x = sg.filtfilt(b, a, x, axis=0)
    return x


def curve(n, *points):  # (seconds, dB), straight lines in between
    return gain(np.interp(np.arange(n) / SR, [p[0] for p in points], [p[1] for p in points]))[:, None]


def faded(x, a, b):  # equal power
    x = x.copy()
    i, j = min(at(a), len(x)), min(at(b), len(x))
    x[:i] *= np.sin(np.linspace(0, np.pi / 2, i))[:, None]
    if j:
        x[-j:] *= np.cos(np.linspace(0, np.pi / 2, j))[:, None]
    return x


def onset(x, t, reach=0.03, band=800):  # the exact start of a sharp sound near t
    x = high(x[at(t - 0.2):at(t + 0.2)], band).mean(1)
    e = 10 * np.log10(np.convolve(x ** 2, np.ones(132) / 132, "same") + 1e-10)
    i, j, w = at(0.2 - reach), at(0.2 + reach), at(0.02)
    before, after = (np.array([e[k + a:k + b].mean() for k in range(i, j)]) for a, b in ((-w, 0), (0, w)))
    k = i + int(np.argmax(after - before))  # the steepest step, then the instant it leaves the ground
    ground, top = e[k - w:k - w // 4].mean(), e[k:k + w].max()
    a = k - w // 2
    return t - 0.2 + (a + int(np.argmax(e[a:k + w] > ground + 0.3 * (top - ground)))) / SR


class Clip:
    def __init__(self, number, path):
        self.number, self.x, self.used = number, pcm(path), []

    def use(self, a, b):  # every sound that goes into the file passes here
        for lo, hi in KEEP_OUT[self.number]:
            assert b <= lo or a >= hi, f"clip {self.number}: {a}-{b} s touches the voice at {lo}-{hi} s"
        self.used.append((a, b))

    def cut(self, a, b):
        self.use(a, b)
        return self.x[at(a):at(b)].copy()

    def attack(self, t, reach=0.03, band=800):
        return onset(self.x, t, reach, band)

    def same(self, times, before=0.05, after=1.05):
        """The same sound heard several times, aligned to the sample on the first one and brought to its level."""
        band = sg.butter(4, [300, 9000], "bp", fs=SR, output="sos")
        out, model, slack = [], None, 300
        for t in times:
            i = at(t) - at(before)
            self.use(t - before - slack / SR, t + before + after + slack / SR)
            y = self.x[i - slack:i + at(before + after) + slack]
            h = sg.sosfiltfilt(band, y, axis=0)
            if model is None:
                model = h[slack + at(before) - 400:slack + at(before + 0.3)]
            z = h[at(before) - 400:at(before + 0.3) + 2 * slack]
            c = sum(sg.correlate(z[:, k], model[:, k], "valid") for k in (0, 1))
            s = int(np.argmax(c))
            q = z[s:s + len(model)]
            fit = (q * model).sum() / np.sqrt((q ** 2).sum() * (model ** 2).sum())
            assert fit > 0.85, f"clip {self.number}: the sound at {t} s is not the same ({fit:.2f})"
            out.append(y[s:s + at(before + after)] * ((model ** 2).sum() / (q * model).sum()))
        return out


def pressed(x, db, over=0.03):
    """The highest peaks held down by `db`, the rest as it is: louder for the same peak. The level moves slowly, nothing is bent."""
    n = at(over) | 1
    peaks = np.abs(sg.resample_poly(x, 4, 1, axis=0)).max(1).reshape(len(x), 4).max(1)
    need = np.minimum(1, gain(-db) * peaks.max() / np.maximum(peaks, 1e-9))
    lowest = np.lib.stride_tricks.sliding_window_view(np.pad(need, n // 2, mode="edge"), n).min(1)
    return x * np.convolve(np.pad(lowest, n // 2, mode="edge"), np.hanning(n + 2)[1:-1] / np.hanning(n + 2).sum(), "valid")[:, None]


def under(x, top, *points):
    """No peak above a ceiling that moves with time, (seconds, dB under top); what is lower stays as it is."""
    n = at(0.01) | 1
    peaks = np.abs(sg.resample_poly(x, 4, 1, axis=0)).max(1).reshape(len(x), 4).max(1)
    need = np.minimum(1, top * curve(len(x), *points)[:, 0] / np.maximum(peaks, 1e-9))
    lowest = np.lib.stride_tricks.sliding_window_view(np.pad(need, n // 2, mode="edge"), n).min(1)
    return x * np.convolve(np.pad(lowest, n // 2, mode="edge"), np.hanning(n + 2)[1:-1] / np.hanning(n + 2).sum(), "valid")[:, None]


class Mix:
    def __init__(self, seconds):
        self.x, self.parts = np.zeros((at(seconds), 2)), []

    def add(self, name, piece, start, lead=0.0):
        """lead: seconds of the piece before the moment that must fall on `start`."""
        i = at(start - lead)
        piece = piece[max(-i, 0):]
        i = max(i, 0)
        assert len(piece) <= len(self.x) - i + 40, f"{name} is longer than its place by {(len(piece) - len(self.x) + i) / SR:.3f} s"
        piece = piece[:len(self.x) - i]
        self.x[i:i + len(piece)] += piece
        self.parts.append((name, i / SR, start, piece))


# ---------------------------------------------------------------- the steel ring of his toes on the ground
def rings(v1, v2):
    """Clip 1 has the brightest copies of it, over pulses near 200 Hz; clip 2 plays it bare, 21 times: their median has no
    background left. Below 450 Hz the second, above the first. The pieces start 0.05 s before the attack."""
    full, clean = v1.same(RINGS[1]), np.median(v2.same(RINGS[2], 0.05, 0.72), 0)
    band = lambda y: sos(y, 4, [500, 6000], "bp").mean(1)
    c = sg.correlate(band(full[0][:at(0.5)]), band(clean[at(0.06):at(0.36)]), "valid")
    lag = at(0.06) - int(np.argmax(np.abs(c)))  # the two clips do not start it at the same place of the piece
    clean = np.pad(clean, ((max(-lag, 0), 0), (0, 0)))[max(lag, 0):]
    clean = np.pad(clean, ((0, max(len(full[0]) - len(clean), 0)), (0, 0)))[:len(full[0])]
    clean = clean * curve(len(clean), (0, 0), (0.5, 0), (0.7, -40), (0.75, -90))
    low_part = low(clean, 450) * gain(5.5)
    return [low_part, [y - low(y, 450) for y in full + [np.mean(full, 0)]]]


def ring(parts, which, tone=1.0, steel=0.0, thump=0.0, long=0.8):
    """One touch: which copy, pitch, levels of the steel and of the low thump under it, length."""
    x = parts[1][which] * gain(steel) + parts[0] * gain(thump)
    x = x[at(0.0485):] if tone == 1 else speed(x[at(0.0485):], tone)
    x = x[:at(long)]
    return faded(x * curve(len(x), (0, 0), (0.3, 0), (0.8, -18)), 0.0015, 0.25)


# ---------------------------------------------------------------- the 9 seconds
LANDINGS, RELEASE = (5.42, 6.89, 8.62), 8.0  # Timeline.LANDINGS, Timeline.SHOCK
SCENE = 9.6


def scene(v1, v2, steel):
    m = Mix(SCENE)

    def put(name, clip, a, b, start, db, fade_in, fade_out, shape=None, treat=None, lead=0.0, tone=1.0):
        x = clip.cut(a, b)
        x = treat(x) if treat else x
        x = speed(x, tone) if tone != 1 else x
        x = faded(x, fade_in, fade_out) * gain(db)
        m.add(name, x * curve(len(x), *shape) if shape else x, start, lead)

    # 0 to 1 s: he breathes in, strains, bites
    put("breath", v1, 8.50, 9.16, 0.02, 4, 0.12, 0.14, treat=lambda x: notch(high(x, 1000), 837, 837, 1116), shape=[(0, -6), (0.3, 0), (0.66, 0)])
    put("strain", v1, 12.06, 13.0, 0.10, -1, 0.25, 0.06, treat=lambda x: low(x, 540), shape=[(0, -16), (0.5, -8), (0.62, -12), (0.72, -6), (0.9, 1)])
    bite = v1.attack(11.455)
    put("bite", v1, bite - 0.002, bite + 0.27, 0.72, 3, 0.002, 0.14)
    # the air goes from the arm to the chest, to the legs, then everywhere: four bursts of the clip, each one ends in the next
    blow = [v1.attack(15.145), v1.attack(22.585), v1.attack(26.04), v1.attack(28.005)]
    put("arm", v1, blow[0] - 0.02, blow[0] + 1.19, 1.0, 3, 0.012, 0.22, shape=[(0, 1), (0.35, -1.5), (1.2, -3)], lead=0.02)
    put("chest", v1, blow[1] - 0.06, blow[1] + 0.80, 2.05, 1, 0.06, 0.2, shape=[(0, 0), (0.1, 2), (0.5, -1)], lead=0.06)
    put("legs", v1, blow[2] - 0.06, blow[2] + 0.83, 2.7, 2, 0.06, 0.25, shape=[(0, 0), (0.1, 2), (0.5, -1)], lead=0.06)
    bed = [(0, 1), (0.1, 1), (0.5, -2), (1.6, -3), (2.05, -4), (2.13, -5), (2.3, -2), (2.6, 2), (3.5, 0), (3.6, -5), (3.85, -5), (4.2, 0), (4.5, -2)]
    put("limbs", v1, blow[3] - 0.06, blow[3] + 4.45, 3.35, 2.5, 0.06, 0.5, treat=lambda x: notch(x, 841, 1112), shape=bed, lead=0.06)
    # 3.2 to 4.9 s: the coating tightens, a steel ratchet faster and faster, then it locks
    ticks = (v1.attack(59.235), v1.attack(61.05))
    put("ratchet", v1, ticks[0] - 0.004, ticks[1] - 0.006, 4.93 - (ticks[1] - ticks[0]), 6, 0.003, 0.02, treat=lambda x: high(x, 1000), shape=[(0, -8), (0.9, -2), (1.8, 2)], lead=0.004)
    clang = v1.attack(63.147)
    put("lock", v1, clang - 0.002, clang + 0.75, 4.93, 1, 0.002, 0.5, treat=lambda x: high(x, 700), lead=0.002)
    # 5 s: the wind rises around him; 6.2 s: a second, sharper one; 7.1 s: the pressure climbs until the release
    put("wind", v2, 328.55, 331.66, 4.87, 2, 0.9, 0.02, treat=lambda x: high(x, 70), shape=[(0, -5), (0.5, -3), (0.56, -5), (0.75, -2), (0.95, 2), (1.3, 1), (1.95, 0), (2.05, -6), (2.3, -5), (2.6, 0), (3.07, 3), (3.11, -14)])
    gust = lambda x: sum(high(low(x[::-1], hi), lo) * curve(len(x), *steps) for lo, hi, steps in (  # played backwards: what whistles in it goes up
        (110, 900, [(0, -5), (1.9, -2)]), (900, 3000, [(0, -14), (1.9, 2)]), (3000, 15000, [(0, -26), (1.0, -14), (1.9, 2)])))
    put("gale", v2, 296.32, 298.27, 6.04, 3, 0.5, 0.02, treat=gust, shape=[(0, -5), (0.8, -3), (0.88, -8), (1.1, -7), (1.35, -1), (1.9, 3.5), (1.95, -14)])
    put("pressure", v1, 24.17, 25.80, 7.03, 5, 0.35, 0.02, treat=lambda x: notch(high(x, 120), 842), tone=1.66, shape=[(0, -8), (0.6, 0), (0.93, 4), (0.97, -12)])
    # the touches of the ground: the drop is heard just before, the steel rings on the instant
    for i, (when, which, tone) in enumerate(zip(LANDINGS, (3, 1, 0), (1.0, 1.02, 0.985))):
        fall = v2.attack(278.312) if i % 2 == 0 else v2.attack(278.679)
        put(f"drop {i + 1}", v2, fall, fall + 0.24, when - 0.14, (7, 7, 13)[i], 0.13, 0.11, treat=lambda x: sos(x, 2, [250, 5000], "bp"))
        m.add(f"steel {i + 1}", ring(steel, which, tone, 6, -2, 1.1 if i < 2 else 0.97) * gain((3.5, 4, 5)[i]), when)
    # 8 s: the release, in one instant: clang, explosion, and the weight under it
    put("clang", v1, clang - 0.002, clang + 0.75, RELEASE, 9, 0.002, 0.45, treat=lambda x: high(x, 500), lead=0.002)
    boom = v2.attack(310.035)
    put("boom", v2, boom, boom + 1.6, RELEASE, 7, 0.003, 0.75, shape=[(0, 2), (0.25, 1), (0.6, -4), (1.0, -9), (1.6, -16)])
    deep = v2.attack(201.69)
    put("weight", v2, deep, deep + 1.1, RELEASE, 6, 0.004, 0.7, treat=lambda x: low(x, 170), shape=[(0, 3), (0.3, 0), (1.1, -12)])
    flash = v2.attack(423.845)
    put("air", v2, flash, flash + 0.45, RELEASE, 2, 0.002, 0.3, treat=lambda x: high(x, 400), shape=[(0, 3), (0.1, 0), (0.45, -14)])
    return m


# ---------------------------------------------------------------- once transformed
def one_shots(v1, v2, steel):
    """Each one starts on its attack. Returns name -> Mix."""
    out = {}

    def new(name, seconds):
        out[name] = Mix(seconds)
        return out[name].add

    # the touch of the ground that comes back every 1.47 s, for ever: four copies, less thump than in the scene
    for i, (which, tone, thump) in enumerate(((3, 1.0, -7), (0, 1.03, -9), (1, 0.97, -6), (2, 1.015, -10))):
        new(f"Steel{i + 1}", 0.8)(f"Steel{i + 1}", ring(steel, which, tone, 5.5, thump), 0)

    # the swings of the gameplay clip: their wind, pressed into the time of a blow, over the push of air of his kicks in flight.
    # top: when the fist is the fastest, in seconds after the start
    def swing(name, a, seconds, top, tone, push, push_tone, deep):
        add = new(name, seconds)
        x = speed(v2.cut(a, a + seconds * tone + 0.03), tone)[:at(seconds)]
        t = np.arange(len(x)) / SR
        hill = lambda up, down: np.where(t < top, np.exp(-((t - top) / up) ** 2), np.exp(-(np.maximum(t - top, 0) / down) ** 1.3))[:, None]
        x = high(low(x, 500), 110) * hill(top * 0.75, seconds * 0.33) * gain(deep) + high(low(x, 2500), 500) * hill(top * 0.55, seconds * 0.24) * gain(6) + high(x, 2500) * hill(top * 0.45, seconds * 0.17) * gain(14)
        add(name + " wind", faded(x, 0.004, 0.1), 0)
        burst = v2.attack(push)
        y = low(high(speed(v2.cut(burst, burst + 0.33), push_tone), 90), 1800)
        y = y[:at(seconds - top * 0.45)]
        add(name + " push", faded(y * curve(len(y), (0, 0), (0.08, 0), (0.33, -18)), top * 0.5, 0.12) * gain(-3 + deep / 2), top * 0.45)

    swing("Swing1", 285.66, 0.44, 0.12, 1.0, 278.337, 1.0, 0)
    swing("Swing2", 286.075, 0.4, 0.12, 0.8, 278.694, 1.06, 0)
    swing("Swing3", 444.24, 0.44, 0.13, 0.96, 277.72, 0.94, 1)
    swing("Swing4", 444.60, 0.74, 0.25, 0.84, 278.337, 0.76, 4)

    # the blows: a punch of the gameplay clip, one of his kicks of air, and the steel of his arm
    hit = v2.attack(19.004)

    def blow(name, seconds, tone, push, which, push_tone):
        add = new(name, seconds)
        x = speed(v2.cut(hit, hit + 0.47), tone)
        add(name + " punch", faded(x, 0.001, 0.15), 0)
        burst = v2.attack(push)
        y = speed(v2.cut(burst, burst + 0.33), push_tone)
        add(name + " air", faded(y * curve(len(y), (0, 0), (0.1, -2), (0.33, -16)), 0.002, 0.12) * gain(1), 0)
        z = ring(steel, which, tone * 1.06, 0, -60, 0.45)
        add(name + " steel", z * gain(1), 0)

    blow("Blow1", 0.5, 1.0, 278.337, 0, 1.0)
    blow("Blow2", 0.55, 0.92, 278.694, 1, 0.95)
    # the last one of the series: the same, heavier, with an explosion and the clang of the clip
    add = new("Blow3", 1.1)
    add("Blow3 punch", faded(speed(v2.cut(hit, hit + 0.47), 0.8), 0.001, 0.2) * gain(0), 0)
    burst = v2.attack(323.735)
    x = high(v2.cut(burst, burst + 0.99), 35)
    add("Blow3 boom", faded(x * curve(len(x), (0, 1), (0.25, -2), (0.99, -18)), 0.002, 0.35) * gain(3), 0)
    clang = v1.attack(63.147)
    x = high(v1.cut(clang - 0.002, clang + 0.75), 800)
    add("Blow3 clang", faded(x * curve(len(x), (0, 0), (0.75, -10)), 0.002, 0.4) * gain(5), 0.002, 0.002)
    add("Blow3 steel", ring(steel, 3, 0.94, 2, -60, 0.95), 0)
    return out


# ---------------------------------------------------------------- Kong Gun
ACCENTS, LAUNCH, THROW = (0.10, 0.24, 0.36, 0.45), 0.5, 0.72  # Config.Attacks.KongGun: the arm sinks by steps, he springs, the arm shoots out

# No peak of KongGun higher than this: (seconds, dB under the loudest of the flight). The clicks leave room for the basic blow that may land
# at the same moment; from 0.02 s after THROW on the swing leaves it to the blow of the attack. Both are checked in together().
CEILING = ((0, -6.3), (LAUNCH - 0.006, -6.3), (LAUNCH - 0.001, 0), (THROW + 0.013, 0), (THROW + 0.02, -5), (THROW + 0.05, -6), (THROW + 0.1, -6.5), (THROW + 0.25, -10), (THROW + 0.5, -25), (THROW + 0.6, -35))


def kong_gun(v2):
    """Time 0 of KongGun = the start of the attack; of KongBlow and KongWall = the contact. Nearly all of it is the same scene of clip 2."""
    out = {}

    def new(name, seconds):
        m = out[name] = Mix(seconds)

        def put(part, a, b, start, db, fade_in, fade_out, treat=None, shape=None, lead=0.0):
            x = v2.cut(a, b)
            x = faded(treat(x) if treat else x, fade_in, fade_out) * gain(db)
            m.add(part, x * curve(len(x), *shape) if shape else x, start, lead)
        return put

    put = new("KongGun", 1.6)
    # 0 to 0.5 s: the steel ratchet. Single clicks of the clip at their own pitch, closer and closer; every second one is an accent
    strong, weak = (289.2207, 288.5982, 289.0048, 289.3075), (289.5541, 289.3893, 290.4855, 290.5813, 290.2943)
    between = [0.015] + [(a + b) / 2 + 0.004 for a, b in zip(ACCENTS, ACCENTS[1:])] + [0.480]
    for i, when in enumerate(between):
        tick = v2.attack(weak[i], 0.006, 1500)
        put(f"tick {i + 1}", tick - 0.001, tick + 0.045, when, (5, 6, 7, 8, 5)[i], 0.0008, 0.02, treat=lambda x: high(x, 700), lead=0.001)
    for i, when in enumerate(ACCENTS):
        tick = v2.attack(strong[i], 0.006, 1500)
        put(f"click {i + 1}", tick - 0.001, tick + 0.07, when, (11, 11.5, 12, 13)[i], 0.0008, 0.035, treat=lambda x: high(x, 300) + sos(x, 2, [400, 1400], "bp"), lead=0.001)
    # under it the tone of the clip, where it climbs by itself, and a dull pressure that swells
    put("tone", 294.11, 294.61, 0, 13, 0.06, 0.012, treat=lambda x: low(high(x, 50), 520), shape=[(0, -7), (0.25, -3), (0.485, 2), (0.5, -8)])
    put("pressure", 297.0, 297.5, 0, 4, 0.1, 0.01, treat=lambda x: low(x, 170), shape=[(0, -18), (0.3, -8), (0.485, 0), (0.5, -12)])
    # 0.5 s: the spring is let go, its tone falls; his feet push the ground away
    spring = v2.attack(295.285)
    put("spring", spring - 0.0005, spring + 0.43, LAUNCH, 6, 0.0005, 0.2, treat=lambda x: x + 2 * high(low(x, 1500), 220), shape=[(0, 3), (0.03, 1), (0.14, -2), (0.19, -5), (0.205, -14), (0.43, -20)], lead=0.0005)
    kick = v2.attack(278.337)
    put("push", kick, kick + 0.3, LAUNCH, 7, 0.0008, 0.15, treat=lambda x: low(x, 1800), shape=[(0, 0), (0.08, -3), (0.19, -10), (0.205, -18), (0.3, -24)])
    # then the jet: it catches, and climbs until the blow
    put("catch", 295.70, 295.90, LAUNCH + 0.085, 3, 0.07, 0.07, treat=lambda x: high(x, 900), lead=0.08)
    climb = lambda x: low(x, 900) * curve(len(x), (0, -7), (0.17, 0)) + high(x, 900) * curve(len(x), (0, -15), (0.17, 10))
    put("jet", 296.42, 296.98, LAUNCH + 0.02, 7, 0.05, 0.25, treat=climb, shape=[(0, -3), (0.17, 2), (0.185, -15), (0.56, -20)])
    # 0.72 s: the arm shoots out: a crack, then air that is torn. 0.02 s later the blow may already be there: the swing gives way to it,
    # as loud as it can be under a ceiling that leaves the blow its place (see together)
    crack = v2.attack(309.1247, 0.01, 6000)
    put("crack", crack - 0.0005, crack + 0.16, THROW, 27, 0.0005, 0.12, treat=lambda x: high(x, 3500), shape=[(0, 3), (0.02, 0), (0.16, -10)], lead=0.0005)
    put("throw", crack, crack + 0.6, THROW, 20, 0.002, 0.4, treat=lambda x: high(x, 200), shape=[(0, 0), (0.05, 0), (0.6, -10)])
    put("gust", 444.60, 445.1, THROW, 27, 0.006, 0.3, treat=lambda x: sos(x, 3, [300, 3500], "bp"), shape=[(0, 0), (0.1, 0), (0.5, -6)])
    x, n = out["KongGun"].x, at(THROW)
    x[:n] = pressed(x[:n], 2)
    out["KongGun"].x = under(x, true_peak(x[:n]), *CEILING)

    # the blow: the crack, a fist into a body, the explosion of the clip, its long thunder while the other one flies away
    put = new("KongBlow", 1.9)
    put("blow crack", crack, crack + 0.12, 0, 15, 0.0005, 0.1, treat=lambda x: high(x, 3000), shape=[(0, 4), (0.02, 0), (0.12, -10)])
    hit = v2.attack(19.004)
    put("blow fist", hit, hit + 0.47, 0, 9, 0.0008, 0.2, treat=lambda x: speed(x, 0.72), shape=[(0, 2), (0.1, 0), (0.6, -16)])
    boom = v2.attack(310.035)
    put("blow boom", boom, boom + 0.5, 0, 10, 0.0008, 0.2, treat=lambda x: x + 0.6 * high(x, 250), shape=[(0, 4), (0.06, 3), (0.14, 0), (0.25, -3), (0.5, -5)])
    deep = v2.attack(201.69)
    put("blow weight", deep, deep + 0.9, 0, 9, 0.002, 0.6, treat=lambda x: low(x, 150), shape=[(0, 3), (0.2, 0), (0.9, -14)])
    put("blow thunder", 312.95, 314.53, 0.3, 8, 0.25, 0.9, treat=lambda x: low(x, 5000, 2), shape=[(0, -1), (0.3, -2), (1.0, -9), (1.58, -18)])
    out["KongBlow"].x = pressed(out["KongBlow"].x, 6.5)

    # nobody was hit: the same fist on a wall, duller; the clip has it when the other one goes through the houses
    put = new("KongWall", 1.4)
    wall = v2.attack(312.80)
    put("wall hit", wall, wall + 1.1, 0, 8, 0.0008, 0.7, treat=lambda x: low(x, 2000, 2), shape=[(0, 4), (0.1, 1), (0.4, -5), (1.1, -18)])
    put("wall fist", hit, hit + 0.47, 0, 4, 0.0008, 0.2, treat=lambda x: low(speed(x, 0.66), 1200, 2), shape=[(0, 2), (0.1, 0), (0.6, -14)])
    put("wall weight", deep, deep + 0.9, 0, 5, 0.002, 0.6, treat=lambda x: low(x, 130), shape=[(0, 3), (0.2, 0), (0.9, -14)])
    put("wall stones", 313.92, 315.17, 0.02, 3, 0.2, 0.8, treat=lambda x: low(high(x, 250), 4000, 2), shape=[(0, 0), (0.4, -3), (0.8, -11), (1.25, -20)])
    out["KongWall"].x = pressed(out["KongWall"].x, 3)
    return out


# ---------------------------------------------------------------- what plays together in the game
LATE, ROOF, DISTANCE = (0.015, 0.3), -0.5, 15  # seconds between the moment of a blow and its sound, from a near server to a far one; dB; studs


def loudness(x, span):
    """The loudest `span` seconds, in LU: the ear hears the low less than the high (ITU-R BS.1770)."""
    for f, q, top, mid in ((1681.974, 0.70718, 10 ** 0.2, 10 ** 0.0999334), (38.13547, 0.5003270, None, None)):
        k = np.tan(np.pi * f / SR)
        a = np.array([1 + k / q + k * k, 2 * (k * k - 1), 1 - k / q + k * k])
        x = sg.lfilter([top + mid * k / q + k * k, 2 * (k * k - top), top - mid * k / q + k * k] if top else a[0] * np.array([1, -2, 1]), a, x, axis=0)
    n = at(span)
    total = np.concatenate([[0], np.cumsum((np.pad(x, ((n, n), (0, 0))) ** 2).sum(1))])
    return 10 * np.log10((total[n:] - total[:-n]).max() / n + 1e-12) - 0.691


def together(made, table, text):
    """The sounds of the Kong Gun as the game plays them: each one at the volume of Config.Sound, a little higher or lower, its blow sooner or
    later, 15 studs from the ears. Stops when a sum goes over ROOF, or when the blow is not clearly the loudest."""
    section = text[text.index("Config.Sound = {"):text.index("Config.Look = {")]
    attack = text[text.index("KongGun = {"):]
    number = lambda key, where: float(re.search(rf"\b{key} = ([\d.]+)", where)[1])
    names = lambda key: re.findall(r'"(\w+)"', re.search(rf"\b{key} = \{{([^}}]*)\}}", section)[1])
    volumes = section[section.index("Volumes = {"):]
    near, far = number("RollOffMin", section), number("RollOffMax", section)
    away = number("Volume", section) * min(near / max(DISTANCE, near), min((far - DISTANCE) / (far - near), 1) ** 2)
    sound = lambda name, volume: made[at(table[name][0]):at(table[name][1])] * number(volume, volumes) * away
    vary = number("Vary", section)
    tones = lambda x: [x, speed(x, 1 - vary), speed(x, 1 + vary)]

    def worst(under_it, blows, moment, step):
        """under_it: what plays anyway, [(sound, seconds)]; then the blow, from LATE[0] to LATE[1] after its moment: each place is tried."""
        most = (0, 0)
        for x in blows:
            z = np.zeros((at(moment + LATE[1]) + len(x) + 2, 2), np.float32)
            for y, t in under_it:
                y = y[:len(z) - at(t)]
                z[at(t):at(t) + len(y)] += y
            n = min(len(x), np.flatnonzero(np.abs(z).max(1) > 1e-4)[-1] + 1 - at(moment + LATE[0]))
            x = x[:n].astype(np.float32)
            for i in range(at(moment + LATE[0]), at(moment + LATE[1]), step):
                both = z[i:i + n] + x
                most = max(most, (max(both.max(), -both.min()), i / SR - moment))
        return 20 * np.log10(max(most[0], max(np.abs(x).max() for x in blows))), most[1]
    gun, steels = sound("KongGun", "Attack"), [sound(name, "Steel") for name in names("Steel")]
    print(f"played together, volumes of Config.Sound, {DISTANCE} studs away ({20 * np.log10(away):.1f} dB), a blow heard {1000 * LATE[0]:.0f} to {1000 * LATE[1]:.0f} ms after its moment:")
    found, land = {}, number("Land", attack)
    for name, volume in (("KongBlow", "AttackBlow"), ("KongWall", "AttackWall")):
        blows = tones(sound(name, volume))
        found[f"KongGun and {name}"] = worst([(gun, 0)], blows, THROW, 2)
        found[f"KongGun, {name}, the steel of his toes"] = max(worst([(gun, 0), (ring, land)], blows, THROW, 20) for ring in steels)
    hits = [float(s) for s in re.findall(r"\{ Length = [\d.]+, At = ([\d.]+)", text)]
    assert len(hits) == len(names("Blows")) == len(names("Swings")), "a swing and a blow for each hit"
    for i, (when, swing, blow) in enumerate(zip(hits, names("Swings"), names("Blows"))):  # the attack may start at the very moment of a basic blow
        found[f"basic hit {i + 1}, then KongGun"] = worst([(sound(swing, "Swing"), 0), (gun, when)], tones(sound(blow, "LastBlow" if i == len(hits) - 1 else "Blow")), when, 4)
    for what, (peak, late) in found.items():
        print(f"    {what:44s} {peak:+.2f} dB at most, the blow {1000 * late:.0f} ms late")
    assert max(peak for peak, _ in found.values()) < ROOF, f"over {ROOF} dB: lower Config.Sound.Volumes, or CEILING"
    parts = {"the arm sinks": gun[:at(LAUNCH)], "spring and flight": gun[at(LAUNCH):at(THROW)], "swing alone": gun[at(THROW):], "spring, flight, swing": gun[at(LAUNCH):], "blow": sound("KongBlow", "AttackBlow"), "on a wall": sound("KongWall", "AttackWall"), "last basic blow": sound(names("Blows")[-1], "LastBlow"), "loudest basic swing": max((sound(name, "Swing") for name in names("Swings")), key=lambda x: loudness(x, 0.1))}
    heard = {name: (loudness(x, 0.1), loudness(x, 0.4)) for name, x in parts.items()}
    print("loudest 0.1 s and 0.4 s: " + "; ".join("%s %.1f, %.1f LU" % (name, *two) for name, two in heard.items()))
    for other in ("spring, flight, swing", "on a wall", "last basic blow"):
        assert all(a > b + 1 for a, b in zip(heard["blow"], heard[other])), f"the blow is not clearly louder than: {other}"
    assert all(a > b for a, b in zip(heard["swing alone"], heard["loudest basic swing"])), "when nobody is hit, the swing is softer than a basic one"


# ---------------------------------------------------------------- the file
def layout(mixes):  # name -> start and stop, on tenths of a second, with silence between two
    out, t = {}, 0.0
    for name, m in mixes.items():
        out[name] = (round(t, 1), round(t + len(m.x) / SR, 2))
        t = np.ceil((out[name][1] + 0.199) * 10) / 10
    return out


def write(x, path, tries=4):
    """Vorbis; the encoder moves the peaks a little: measured on what was written."""
    for _ in range(tries):
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", "2", "-i", "-", "-c:a", "libvorbis", "-q:a", "8", "-map_metadata", "-1", "-fflags", "+bitexact", path], input=x.astype("<f4").tobytes(), check=True)
        made = pcm(path)
        peak = true_peak(made)
        if peak <= gain(-1):
            return made, peak
        x = x * (PEAK / peak)
    raise SystemExit(f"{path}: peak too high")


def match(made, piece, where, reach=0.06):
    """Where a piece really is in the file, by correlation: seconds off, likeness (1 = alone)."""
    band = sg.butter(3, [150, 9000], "bp", fs=SR, output="sos")
    piece = piece[:at(1.2)]
    y = np.pad(made, ((at(0.1), at(0.1)), (0, 0)))[where + at(0.1) - at(reach):where + at(0.1) + at(reach) + len(piece)]
    a, b = sg.sosfilt(band, y, axis=0), sg.sosfilt(band, piece, axis=0)
    c = sum(sg.correlate(a[:, k], b[:, k], "valid") for k in (0, 1))
    k = int(np.argmax(c))
    q = a[k:k + len(b)]
    return (k - at(reach)) / SR, c[k] / np.sqrt((q ** 2).sum() * (b ** 2).sum())


def voices(made, clips):
    """Looks for every piece of 0.12 s of the passages with a voice in the file. The clips play the same effects under the voice, so a
    likeness means something only when neither the passages that were used nor one steady note, like the 1 kHz of the steel, explain it.
    Returns the best likeness left, the number that was explained, and what chance gives: as many pieces from random other places."""
    band = sg.butter(4, [250, 5000], "bp", fs=SR, output="sos")
    n, rng = at(0.12), np.random.default_rng(1)

    def ready(x):
        y = sg.sosfilt(band, x.mean(1))
        total = np.concatenate([[0], np.cumsum(y ** 2)])
        power = total[n:] - total[:-n]
        return y, np.sqrt(np.maximum(power, 1e-12)), power > power.max() * 1e-6

    def like(q, where):
        y, root, live = where
        c = np.abs(sg.oaconvolve(y, q[::-1], "valid")) / (root * np.sqrt((q ** 2).sum() + 1e-12)) * live
        return float(c.max()), int(np.argmax(c)) / SR

    def pieces(clip, a, b):
        x = sg.sosfilt(band, clip.x[at(a) - 2000:at(b)].mean(1))[2000:]
        return [(a + i / SR, x[i:i + n]) for i in range(0, len(x) - n, n)]
    file, source = ready(made), ready(np.concatenate([c.x[at(a):at(b)] for c in clips.values() for a, b in sorted(set(c.used))]))
    chance, found = 0, []
    for clip in clips.values():
        for a, b in KEEP_OUT[clip.number]:
            found += [(*like(q, file), clip.number, when, q) for when, q in pieces(clip, a, b)]
            while True:
                i = rng.uniform(1, len(clip.x) / SR - b + a - 1)
                if all(i + b - a < lo - 0.3 or i > hi + 0.3 for lo, hi in KEEP_OUT[clip.number] + clip.used):
                    break
            chance = max([chance] + [like(q, file)[0] for _, q in pieces(clip, i, i + b - a)])
    found.sort(key=lambda one: -one[0])
    for k, (likeness, place, number, when, q) in enumerate(found):
        note = np.abs(np.fft.rfft(q, 2 ** 15)).max() * np.sqrt(2 / n) / np.sqrt((q ** 2).sum())
        if max(like(q, source)[0], note) < likeness - 0.01:
            return likeness, number, when, place, k, chance, len(found)


def harmonic(x, a, b):
    """How much a voice x is between a and b: 1 = one clear voice, about 0.2 = noise. For each 50 ms, the best pitch from 150 to 700 Hz
    that explains what is heard from 250 to 4000 Hz, whatever its colour; silence is left out. Returns the middle and the highest value."""
    fs, n = SR / 4, 551
    y = sg.resample_poly(sg.sosfilt(sg.butter(4, [250, 4000], "bp", fs=SR, output="sos"), x[at(a):at(b)].mean(1)), 1, 4)
    w, out = np.hanning(n), []
    own = sg.correlate(w, w)[n - 1:] / (w ** 2).sum()
    f = np.fft.rfftfreq(4 * n, 1 / fs)
    for i in range(0, len(y) - n, n // 4):
        q = y[i:i + n]
        if level(q) < level(y) - 30:
            continue
        p = np.abs(np.fft.rfft((q - q.mean()) * w, 4 * n)) ** 2
        r = np.fft.irfft(p / (np.convolve(p, np.ones(181) / 181, "same") + 1e-14) * ((f > 250) & (f < 4000)))[:n]
        out.append((r / r[0] / np.maximum(own, 0.05))[int(fs / 700):int(fs / 150)].max())
    return np.median(out), np.max(out)


def main():
    v1, v2 = Clip(1, sys.argv[1]), Clip(2, sys.argv[2])
    steel = rings(v1, v2)
    mixes = {"Scene": scene(v1, v2, steel), **one_shots(v1, v2, steel), **kong_gun(v2)}
    table = layout(mixes)
    whole = np.zeros((at(table[list(table)[-1]][1] + 0.2), 2))
    os.makedirs(os.path.join(OUT, "parts"), exist_ok=True)
    marks = []
    for name, m in mixes.items():
        scale = PEAK * gain(-ROOM * name.startswith("Kong")) / true_peak(m.x)
        start = at(table[name][0])
        whole[start:start + len(m.x)] = m.x * scale
        write(m.x * scale, os.path.join(OUT, "parts", name + ".ogg"))
        marks += [(name, part, start + at(i), table[name][0] + when, piece * scale) for part, i, when, piece in m.parts]
    made, peak = write(whole, os.path.join(OUT, "fighter_sounds.ogg"), 1)  # not made softer: the sounds that were there would change

    print(f"fighter_sounds.ogg: {len(made) / SR:.3f} s, true peak {20 * np.log10(peak):.2f} dB, {os.path.getsize(os.path.join(OUT, 'fighter_sounds.ogg')) // 1024} KB")
    print("Config.Sound.Clips:")
    for name, (a, b) in table.items():
        x = made[at(a):at(b)]
        first = int(np.argmax(np.abs(x).max(1) > 0.02 * np.abs(x).max()))
        loud = max(level(x[i:i + at(0.3)]) for i in range(0, max(len(x) - at(0.3), 1), at(0.05)))
        print(f"    {name} = {{ {a:g}, {b:g} }},   -- heard after {1000 * first / SR:.1f} ms, loudest 0.3 s {loud:.1f} dB, in mono {level(x.mean(1)) - level(x):+.1f} dB")
    text = open(os.path.join(ROOT, "src/ReplicatedStorage/Transformation/Config.luau")).read()
    written = {k: (float(a), float(b)) for k, a, b in re.findall(r"(\w+) = \{ ([\d.]+), ([\d.]+) \}", text[text.index("Clips = {"):text.index(":: { [string]: { number } }")])}
    assert written == table, f"Config.Sound.Clips is not the table above: {written}"
    times = [float(re.search(rf"KongGun = \{{.*?\b{key} = ([\d.]+)", text, re.S)[1]) for key in ("Launch", "At")]
    assert times == [LAUNCH, THROW], f"Config.Attacks.KongGun has other times: {times}"
    print("Config.Sound.Clips is the same")
    together(made, table, text)

    print("place of each part, found by correlation in the written file:")
    worst = 0
    for name, part, i, when, piece in marks:
        off, like = match(made, piece, i)
        worst = max(worst, abs(off)) if like > 0.35 else worst  # below, a louder part covers it
        print(f"    {when - table[name][0]:6.3f} s  {part:12s} off by {1000 * off:+6.2f} ms  likeness {like:.2f}")
    print(f"worst offset {1000 * worst:.2f} ms")

    step = np.abs(np.diff(made, axis=0)).max(1)
    edges = [(part, j) for _, part, i, _, piece in marks for j in (i, i + len(piece))]
    jump = max(max(np.abs(piece[0]).max(), np.abs(piece[-1]).max()) for *_, piece in marks)
    odd = []
    for part, j in edges:  # a click is a step far above what the sound does around it
        near, around = step[max(j - 20, 0):j + 20], step[max(j - at(0.03), 0):j + at(0.03)]
        if len(near) and near.max() > 0.01 and near.max() > 2 * np.percentile(around, 99):
            odd.append((part, round(j / SR, 3), round(float(near.max()), 4)))
    print(f"joins: {len(edges)} edges, highest sample at an edge {20 * np.log10(jump + 1e-9):.0f} dB, steps out of line: {odd or 'none'}")
    a = table["KongGun"][0]
    for wanted, band in [(when, 1500) for when in ACCENTS] + [(LAUNCH, 300), (THROW, 5000)]:
        print(f"Kong Gun, accent at {wanted:.2f} s: heard {1000 * (onset(made, a + wanted, 0.012, band) - a - wanted):+.1f} ms from it")
    for name, (x, a, b) in {"with a voice, clip 2, 299-301.2 s": (v2.x, 299, 301.2), **{name: (made, *table[name]) for name in table if name.startswith("Kong")}}.items():
        print("harmonics of %s: %.2f, %.2f at most" % (name, *harmonic(x, a, b)))
    best, number, when, place, explained, chance, count = voices(made, {1: v1, 2: v2})
    print(f"voices: {count} pieces looked for; likeness {best:.2f} at most ({when:.2f} s of clip {number}, {place:.2f} s of the file), {explained} higher ones are the same effect under the voice; by chance {chance:.2f}")
    if len(sys.argv) > 3:
        picture(made, table, marks, sys.argv[3])


def picture(made, table, marks, path):
    from PIL import Image, ImageDraw
    w, rows = 2000, [(0.0, 9.7), (9.7, 19.5), (19.5, len(made) / SR)]
    im = Image.new("RGB", (w, 630 * len(rows)), "white")
    d = ImageDraw.Draw(im)
    for r, (a, b) in enumerate(rows):
        y0 = 630 * r
        x = made[at(a):at(b)].mean(1)
        k = len(x) / w

        def across(t):
            return (t - a) / (b - a) * w
        for i in range(w):
            q = x[int(i * k):int((i + 1) * k) + 1]
            d.line((i, y0 + 110 - q.max() * 100, i, y0 + 110 - q.min() * 100), fill=(35, 65, 130))
        _, _, z = sg.stft(x, SR, nperseg=1024, noverlap=1024 - int(k), nfft=4096)
        p = 20 * np.log10(np.abs(z) + 1e-7)
        rows_of = np.searchsorted(np.fft.rfftfreq(4096, 1 / SR), np.geomspace(40, 18000, 380))
        v = np.clip((p[np.ix_(rows_of, np.linspace(0, p.shape[1] - 1, w).astype(int))][::-1] + 85) / 75, 0, 1)
        im.paste(Image.fromarray((np.stack([v ** .8, v ** 1.6, np.clip(v * 2 - 1, 0, 1)], -1) * 255).astype(np.uint8)), (0, y0 + 222))
        for q in (100, 300, 1000, 3000, 8000):
            d.text((2, y0 + 597 - 380 * np.log(q / 40) / np.log(450)), f"{q} Hz", fill=(0, 255, 0))
        for s in np.arange(np.ceil(a * 2) / 2, b, 0.5):
            d.text((across(s) + 2, y0 + 210), f"{s:g}", fill=(0, 0, 0))
            d.line((across(s), y0 + 212, across(s), y0 + 222), fill=(0, 0, 0))
        row = 0
        for name, part, _, when, _ in marks:
            if a <= when < b and (r != 1 or part == name or part.endswith(("wind", "punch"))):
                d.line((across(when), y0, across(when), y0 + 602), fill=(210, 40, 40))
                d.text((across(when) + 3, y0 + 2 + 11 * (row % 4)), part, fill=(150, 0, 0))
                row += 1
    im.save(path)


if __name__ == "__main__":
    main()
