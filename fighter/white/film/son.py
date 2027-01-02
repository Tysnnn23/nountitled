"""Original soundtrack of the film, synthesised on its cuts:  python son.py <out.wav>"""
import sys, wave
import numpy as np
from scipy.signal import butter, sosfilt, fftconvolve
SR, DUR = 44100, 33.0
n = int(SR * DUR)
mixL, mixR = np.zeros(n), np.zeros(n)
wet = np.zeros(n)
rng = np.random.default_rng(5)
T = lambda d: np.arange(int(d * SR)) / SR
flt = lambda x, f, k="low", o=2: sosfilt(butter(o, np.array(f) / (SR / 2), k, output="sos"), x)


def put(x, t, g=1., pan=0., rv=.0):
    i = int(t * SR)
    x = x[:max(0, n - i)] * g
    mixL[i:i + len(x)] += x * min(1, 1 - pan)
    mixR[i:i + len(x)] += x * min(1, 1 + pan)
    wet[i:i + len(x)] += x * rv


def boom(f0=120, f1=42, d=.5, k=18, click=.3):
    t = T(d)
    f = f1 + (f0 - f1) * np.exp(-t * k)
    return np.tanh(1.8 * np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 5 / d)) + click * flt(rng.normal(size=len(t)), 2500) * np.exp(-t * 90)


def heart(t0, g=1.):
    put(boom(70, 38, .32, 30, .05), t0, .9 * g, rv=.25)
    put(boom(62, 34, .30, 30, .03), t0 + .21, .62 * g, rv=.25)


def thunder(d=1.6, crack=1.):
    t = T(d)
    x = rng.normal(size=len(t))
    c = flt(x, [700, 7000], "band") * np.exp(-t * 16) * (rng.random(len(t)) > .35) * 1.6 * crack
    r = flt(x, 140, o=3) * 7 * np.exp(-t * 3.2 / d) * (1 + .7 * np.sin(t * 29 + 3 * np.sin(t * 7)))
    return np.tanh(c + r)


def zap(d=.3):
    t = T(d)
    b = np.sign(np.sin(2 * np.pi * (95 + 40 * np.sin(t * 60)) * t)) * (rng.random(len(t)) ** 2)
    return flt(b + .8 * rng.normal(size=len(t)) * (np.sin(t * 410) > .2), [900, 9000], "band") * np.exp(-t * 7 / d * .6)


def whoosh(d=.6, a=300, b=3500, peak=.6):
    t = T(d)
    x, y = rng.normal(size=len(t)), np.zeros(len(t))
    for i, c in enumerate(np.geomspace(a, b, 8)):
        y += flt(x, [c * .8, c * 1.25], "band") * np.exp(-((t / d - (i + .5) / 8) / .14) ** 2)
    return y * 1.6 * np.minimum(1, t / (peak * d)) ** 1.5 * np.minimum(1, (d - t) / (d * (1 - peak)))


def drum(f=92, d=.42):
    t = T(d)
    return np.tanh(1.5 * np.sin(2 * np.pi * np.cumsum(f * (1 + .9 * np.exp(-t * 38))) / SR) * np.exp(-t * 9)) + .25 * flt(rng.normal(size=len(t)), [300, 3000], "band") * np.exp(-t * 55)


def clap(d=.22):
    t = T(d)
    return flt(rng.normal(size=len(t)), [900, 6000], "band") * (np.exp(-t * 26) + .5 * np.exp(-((t - .014) / .004) ** 2)) * 1.3


def tone(freqs, d, kind="saw", cut=1400, a=.02, r=.3):
    t = T(d)
    y = np.zeros(len(t))
    for f in freqs:
        for dt in (-.006, 0, .007):
            p = (f * (1 + dt) * t + rng.random()) % 1
            y += (2 * p - 1) if kind == "saw" else np.sin(2 * np.pi * p)
    return flt(y / (3 * len(freqs)), cut) * np.minimum(1, t / a) * np.minimum(1, (d - t) / r)


N = lambda s: 440 * 2 ** ((s - 69) / 12)
# wind and a low drone under the night
t = T(DUR)
wind = flt(rng.normal(size=n), [180, 900], "band") * (.55 + .45 * np.sin(t * .9 + np.sin(t * .37) * 2)) * np.interp(t, [0, 1, 17.3, 17.6, 19, 30, 33], [0, .20, .24, 0, .12, .10, 0])
put(wind, 0, 1, rv=.3)
put(tone([N(33), N(40)], 8.8, "saw", 260, 1.2, .8), 0, .34, rv=.3)
# heartbeat, faster and faster
for h, g in [(.5, .55), (1.6, .7), (2.72, 1), (3.55, 1), (4.10, 1), (4.45, .9), (4.85, .8), (5.45, .85), (6.05, .95), (6.5, 1)]:
    heart(h, g)
for h in (2.95, 3.65, 4.15, 4.45):
    put(tone([N(81)], .12, "sin", 6000, .004, .08), h, .10, rv=.5)
put(whoosh(.5, 400, 5000, .9), 4.25, .5)
# lightning on the chest
for h in (7.1, 7.75, 8.25):
    put(thunder(1.1, .9), h, .62, rng.uniform(-.3, .3), .25)
    put(zap(.38), h, .34, rng.uniform(-.5, .5), .2)
put(whoosh(.9, 200, 2500, .85), 7.95, .45)
# the dance: drums at 114 bpm (one step of the film = one beat)
B = .5263
beat = 9.75
i = 0
while beat + i * B / 2 < 15.35:
    h = beat + i * B / 2
    if i % 2 == 0:
        put(drum(88 if i % 4 == 0 else 118), h, .85, rv=.15)
    if i % 4 == 2:
        put(clap(), h, .34, rv=.25)
    if i % 8 in (3, 6, 7):
        put(drum(165, .25), h, .42, .3 * (-1) ** i, .15)
    put(flt(rng.normal(size=2200), 6500, "high") * np.exp(-np.arange(2200) / 420), h, .10 if i % 2 else .16, .2)
    i += 1
BL = [45, 45, 48, 45, 50, 48, 45, 43, 45, 45, 48]
for k, m in enumerate(BL):
    put(tone([N(m - 12), N(m)], B * .8, "saw", 520, .008, .12), beat + k * B, .55)
MEL = [(0, 69), (.5, 72), (1, 74), (1.5, 72), (2, 76), (3, 74), (3.5, 72), (4, 69), (5, 67), (5.5, 69), (6, 72), (6.5, 74), (7, 76), (8, 79), (8.5, 76), (9, 74), (9.5, 76)]
for b, m in MEL:
    put(tone([N(m)], .30, "sin", 5000, .004, .22) + .4 * tone([N(m + 12)], .30, "sin", 6000, .002, .29), beat + b * B, .30, .2 * np.sin(b), .45)
put(whoosh(.45), 11.9, .55)
put(whoosh(.5, 500, 5000, .7), 14.65, .6)
# on the ground: gold, then black and red
for h, g in [(15.45, .8), (16.05, .7), (16.55, 1.), (17.05, .9)]:
    put(thunder(1.5), h, .8 * g, rng.uniform(-.3, .3), .3)
    put(boom(150, 36, .7, 14), h, .8 * g, rv=.2)
    put(zap(.45), h + .03, .36, rng.uniform(-.5, .5), .2)
put(tone([N(33), N(34), N(45)], 2.2, "saw", 900, 1.6, .05), 15.4, .5)
put(whoosh(1.0, 200, 7000, .97), 16.6, .9)
# silence, then the white burst
put(boom(190, 30, 1.1, 9, .5), 17.72, 1.0, rv=.5)
put(whoosh(.75, 300, 8000, .95), 18.0, .8)
put(thunder(2.4), 18.78, 1.0, rv=.5)
put(boom(170, 28, 1.6, 8, .5), 18.78, 1.1, rv=.5)
for k, m in enumerate([57, 60, 64, 67, 69, 72, 76, 79, 81, 84, 88, 91]):
    put(tone([N(m)], .5, "sin", 7000, .005, .4), 19.72 + k * .075, .17, .4 * np.sin(k), .7)
put(tone([N(57), N(61), N(64), N(69)], 2.3, "saw", 2600, .9, .5), 18.95, .55, rv=.4)
put(boom(160, 36, .8, 12, .5), 20.62, 1., rv=.3)
# the theme, major, full drums
beat = 21.2
i = 0
while beat + i * B / 2 < 29.9:
    h = beat + i * B / 2
    if not 24.95 < h < 25.5:
        if i % 2 == 0:
            put(drum(86 if i % 4 == 0 else 112), h, .95, rv=.15)
        if i % 4 == 2:
            put(clap(), h, .5, rv=.3)
        if i % 8 in (1, 3, 6, 7):
            put(drum(160, .25), h, .46, .35 * (-1) ** i, .15)
        put(flt(rng.normal(size=2200), 6500, "high") * np.exp(-np.arange(2200) / 380), h, .2, -.2)
    i += 1
for k, c in enumerate([(45, 61, 64, 69), (50, 62, 66, 69), (52, 64, 68, 71), (54, 61, 66, 69)]):
    h = beat + k * 4 * B
    put(tone([N(m) for m in c[1:]], 4 * B, "saw", 2300, .03, .2), h, .42, rv=.35)
    for j in range(8):
        put(tone([N(c[0] - 12), N(c[0])], B * .42, "saw", 620, .006, .08), h + j * B / 2, .5)
TH = [(0, 81), (1, 85), (1.5, 88), (2, 85), (3, 81), (3.5, 83), (4, 86), (5, 90), (5.5, 88), (6, 86), (7, 85), (8, 83), (9, 88), (9.5, 92), (10, 90), (11, 88), (12, 90), (13, 93), (13.5, 97), (14, 93), (15, 100), (16, 102)]
for b, m in TH:
    put(tone([N(m - 12)], .46, "saw", 3400, .01, .25) * .6 + tone([N(m)], .46, "sin", 6000, .005, .3), beat + b * B, .34, .15 * np.sin(b * 2), .45)
put(whoosh(.5), 22.45, .55)
put(whoosh(.5, 250, 3000, .8), 24.6, .6)
put(boom(180, 32, 1.0, 9, .6), 25.55, 1., rv=.5)
put(tone([N(93), N(94)], .8, "sin", 8000, .01, .7), 25.55, .16, rv=.7)
put(whoosh(.55, 400, 6000, .8), 26.35, .7)
for k in range(7):
    put(drum(200, .14), 26.85 + k * .238, .4, .25 * (-1) ** k, .1)
put(whoosh(1.0, 300, 6000, .35), 28.35, .9)
put(whoosh(.7, 400, 9000, .96), 29.3, .9)
# final hit, held chord
put(boom(200, 30, 2.2, 7, .7), 30.0, 1.25, rv=.5)
put(thunder(2.0), 30.0, .7, rv=.5)
put(tone([N(45), N(57), N(61), N(64), N(69), N(73)], 2.9, "saw", 3000, .01, 1.9), 30.0, .75, rv=.5)
for k, m in enumerate([81, 85, 88, 93]):
    put(tone([N(m)], 1.4, "sin", 7000, .004, 1.2), 30.05 + k * .13, .22, .3 * np.sin(k * 2), .6)
# room
ir = rng.normal(size=int(1.7 * SR)) * np.exp(-T(1.7) * 3.6)
ir2 = rng.normal(size=len(ir)) * np.exp(-T(1.7) * 3.6)
ir, ir2 = (flt(x, 4200) for x in (ir, ir2))
L = mixL + .035 * fftconvolve(wet, ir)[:n]
Rr = mixR + .035 * fftconvolve(wet, ir2)[:n]
x = np.stack([L, Rr], 1)
quiet = np.interp(t, [17.58, 17.6, 17.70, 17.72], [1, .0, .0, 1])[:, None]
x = np.tanh(x * quiet * .85)
x *= .93 / np.abs(x).max() * np.interp(t, [0, .02, 32.5, 32.98], [0, 1, 1, 0])[:, None]
w = wave.open(sys.argv[1], "wb")
w.setnchannels(2), w.setsampwidth(2), w.setframerate(SR)
w.writeframes((x * 32767).astype(np.int16).tobytes())
w.close()
s = [round(float(np.sqrt((x[i:i + SR] ** 2).mean())), 2) for i in range(0, n, SR)]
print("rms per second", s)
