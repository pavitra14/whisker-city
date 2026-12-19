"""Synthesises every sound in Neon Tails from scratch (numpy only), so there is no licence to track.

Writes Ogg Vorbis files to assets/audio/. Loops are made circular (filters and reverb in the frequency
domain wrap around), so they repeat without a click.

    python3 tools/make_audio.py
"""
import os
import subprocess
import tempfile
import wave

import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "audio")
rng = np.random.default_rng(2089)


# ---------------------------------------------------------------- helpers

def t_axis(sec):
    return np.arange(int(sec * SR)) / SR


def band(x, lo=None, hi=None, slope=2):
    """Circular band filter in the frequency domain (smooth roll-off). Keeps loops seamless."""
    n = len(x)
    f = np.fft.rfftfreq(n, 1 / SR)
    g = np.ones_like(f)
    if lo:
        g *= 1 / np.sqrt(1 + (lo / np.maximum(f, 1e-3)) ** (2 * slope))
    if hi:
        g *= 1 / np.sqrt(1 + (f / hi) ** (2 * slope))
    return np.fft.irfft(np.fft.rfft(x) * g, n)


def noise(sec, color="white"):
    n = int(sec * SR)
    w = rng.standard_normal(n)
    if color == "white":
        return w
    f = np.fft.rfftfreq(n, 1 / SR)
    spec = np.fft.rfft(w)
    p = {"pink": 0.5, "brown": 1.0}[color]
    spec /= np.maximum(f, 20.0) ** p
    y = np.fft.irfft(spec, n)
    return y / np.std(y)


def reverb(x, seconds=2.2, mix=0.25, bright=6000, circular=True):
    """Convolution with decaying noise. Circular by default (for loops)."""
    n = int(seconds * SR)
    ir = rng.standard_normal(n) * np.exp(-6.9 * np.arange(n) / n)
    ir = band(ir, 200, bright)
    ir /= np.sqrt(np.sum(ir ** 2))
    if circular:
        L = len(x)
        irp = np.zeros(L)
        irp[: min(n, L)] = ir[: min(n, L)]
        wet = np.fft.irfft(np.fft.rfft(x) * np.fft.rfft(irp), L)
    else:
        wet = np.convolve(x, ir)[: len(x)]
    return x * (1 - mix) + wet * mix * 1.6


def env_adsr(n, a=0.01, d=0.1, s=0.6, r=0.2, sec=None):
    sec = sec or n / SR
    t = np.arange(n) / SR
    e = np.where(t < a, t / max(a, 1e-4), 1.0)
    e = np.where((t >= a) & (t < a + d), 1 - (1 - s) * (t - a) / d, e)
    e = np.where(t >= a + d, s, e)
    rel = np.clip((sec - t) / max(r, 1e-4), 0, 1)
    return e * rel


def add(buf, x, at):
    """Mix x into buf at sample `at`, wrapping around the end (loops)."""
    i = int(at) % len(buf)
    n = len(x)
    end = i + n
    if end <= len(buf):
        buf[i:end] += x
    else:
        k = len(buf) - i
        buf[i:] += x[:k]
        rest = x[k:]
        while len(rest):
            m = min(len(rest), len(buf))
            buf[:m] += rest[:m]
            rest = rest[m:]


def saw(freq, t, harmonics=24, bright=1.0):
    y = np.zeros_like(t)
    for k in range(1, harmonics + 1):
        if freq * k > 16000:
            break
        y += np.sin(2 * np.pi * freq * k * t) / k * np.exp(-(k - 1) * (1 - bright) * 0.35)
    return y


def note_hz(midi):
    return 440.0 * 2 ** ((midi - 69) / 12)


def normalize(x, peak=0.89):
    m = np.max(np.abs(x))
    return x * (peak / m) if m > 0 else x


def write(name, x, q=4):
    os.makedirs(OUT, exist_ok=True)
    x = np.asarray(x)
    stereo = x.ndim == 2
    data = (np.clip(x, -1, 1) * 32767).astype("<i2")
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tmp:
        path = tmp.name
    with wave.open(path, "wb") as w:
        w.setnchannels(2 if stereo else 1)
        w.setsampwidth(2)
        w.setframerate(SR)
        frames = np.column_stack([data[0], data[1]]).reshape(-1) if stereo else data
        w.writeframes(frames.tobytes())
    out = os.path.join(OUT, name + ".ogg")
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", path, "-c:a", "libvorbis", "-q:a", str(q), out], check=True)
    os.unlink(path)
    print(f"{name}.ogg {os.path.getsize(out) // 1024} KB")


def stereo_pair(make):
    return np.vstack([make(), make()])


# ---------------------------------------------------------------- ambience

def rain_loop(sec=24.0):
    def one():
        hiss = band(noise(sec, "white"), 2500, 12000) * 0.22
        body = band(noise(sec, "pink"), 300, 4000) * 0.35
        # Slow swells in intensity, periodic over the loop.
        t = t_axis(sec)
        swell = 0.8 + 0.2 * np.sin(2 * np.pi * t / sec * 2 + rng.uniform(0, 6))
        y = (hiss + body) * swell
        # Droplets on tin roofs, awnings and puddles.
        for _ in range(int(sec * 55)):
            n = int(rng.uniform(0.004, 0.03) * SR)
            f = rng.uniform(900, 5000)
            tt = np.arange(n) / SR
            d = np.sin(2 * np.pi * f * tt * (1 - tt * 8)) * np.exp(-tt * rng.uniform(120, 400)) * rng.uniform(0.05, 0.3)
            add(y, d, rng.uniform(0, len(y)))
        # Gutter trickle: a low gurgle.
        gur = band(noise(sec, "brown"), 80, 600) * 0.18 * (0.6 + 0.4 * np.sin(2 * np.pi * t * 3 / sec))
        return y + gur
    x = stereo_pair(one)
    return normalize(x, 0.8)


def horn_tone(f1, f2, sec, far=0.5):
    t = t_axis(sec)
    y = np.sign(np.sin(2 * np.pi * f1 * t)) * 0.5 + np.sign(np.sin(2 * np.pi * f2 * t)) * 0.5
    y = band(y, 250, 4500 - far * 3500)
    e = env_adsr(len(t), 0.01, 0.05, 0.9, 0.05, sec)
    return y * e


def city_loop(sec=48.0, busy=1.0, night=False):
    def one():
        t = t_axis(sec)
        rumble = band(noise(sec, "brown"), 25, 220) * 0.55
        mid = band(noise(sec, "pink"), 200, 2000) * (0.10 if night else 0.2)
        y = rumble * (0.85 + 0.15 * np.sin(2 * np.pi * t * 2 / sec)) + mid
        # Passing vehicles: band-noise swells, with a whine for e-rickshaws and scooters.
        for _ in range(int(sec * (0.25 if night else 0.9) * busy)):
            d = rng.uniform(2.0, 6.0)
            n = int(d * SR)
            tt = np.arange(n) / SR
            shape = np.exp(-((tt - d / 2) / (d / 4)) ** 2)
            v = band(rng.standard_normal(n), 120, rng.uniform(900, 2500)) * shape * rng.uniform(0.15, 0.45)
            if rng.random() < 0.5:
                f0 = rng.uniform(150, 400)
                bend = 1 + 0.06 * (0.5 - tt / d)  # pitch falls as it passes
                v += np.sin(2 * np.pi * np.cumsum(f0 * bend) / SR) * shape * 0.05
            add(y, v, rng.uniform(0, len(y)))
        # Horns, as on any Indian street: short, uneven, some in pairs.
        for _ in range(int(sec * (0.12 if night else 0.55) * busy)):
            f1 = rng.uniform(330, 520)
            far = rng.uniform(0.2, 1.0)
            for k in range(rng.integers(1, 4)):
                h = horn_tone(f1, f1 * rng.uniform(1.18, 1.3), rng.uniform(0.12, 0.45), far) * (0.35 * (1.1 - far))
                add(y, h, rng.uniform(0, len(y)) + k * 0.2 * SR)
        if night:
            # Transformer and neon hum (50 Hz mains) and crickets.
            hum = sum(np.sin(2 * np.pi * 50 * k * t) / k ** 1.5 for k in (1, 2, 3, 4, 6)) * 0.02
            y += hum
            for _ in range(int(sec * 0.6)):
                n = int(rng.uniform(0.3, 1.2) * SR)
                tt = np.arange(n) / SR
                ch = np.sin(2 * np.pi * rng.uniform(4200, 5200) * tt) * (np.sin(2 * np.pi * 28 * tt) > 0.3) * np.sin(np.pi * tt / tt[-1]) * 0.03
                add(y, ch, rng.uniform(0, len(y)))
        else:
            # Crows and kites over the bazaar.
            for _ in range(int(sec * 0.15)):
                for k in range(rng.integers(1, 4)):
                    n = int(0.22 * SR)
                    tt = np.arange(n) / SR
                    f = rng.uniform(700, 950) * (1 - 0.3 * tt / tt[-1])
                    caw = band(np.sign(np.sin(2 * np.pi * np.cumsum(f) / SR)) + rng.standard_normal(n) * 0.6, 500, 3000)
                    caw *= np.sin(np.pi * tt / tt[-1]) ** 0.5 * 0.08
                    add(y, caw, rng.uniform(0, len(y)) + k * 0.33 * SR)
        return reverb(y, 1.6, 0.3)
    x = stereo_pair(one)
    return normalize(x, 0.75)


# ---------------------------------------------------------------- vehicles and police

def ev_loop(sec=2.0):
    """Electric motor whine at a base pitch; the game raises pitch_scale with speed."""
    t = t_axis(sec)
    y = np.sin(2 * np.pi * 220 * t) * 0.4 + np.sin(2 * np.pi * 660 * t) * 0.18 + np.sin(2 * np.pi * 1320 * t) * 0.06
    y += np.sin(2 * np.pi * 2100 * t) * 0.025  # inverter
    y += band(noise(sec, "pink"), 100, 900) * 0.05
    return normalize(y, 0.7)


def tyre_loop(sec=3.0):
    y = band(noise(sec, "pink"), 60, 1400) * 1.0 + band(noise(sec, "white"), 3000, 8000) * 0.08
    return normalize(y, 0.7)


def siren_loop(sec=4.0):
    """The rising and falling wail of an Indian police jeep."""
    t = t_axis(sec)
    f = 750 + 450 * (0.5 - 0.5 * np.cos(2 * np.pi * t / sec))
    ph = 2 * np.pi * np.cumsum(f) / SR
    # Make the loop close exactly: scale phase so it ends on a whole number of cycles.
    ph *= np.round(ph[-1] / (2 * np.pi)) * 2 * np.pi / ph[-1]
    y = np.sin(ph) * 0.6 + np.sin(2 * ph) * 0.2 + np.sin(3 * ph) * 0.1
    return normalize(y, 0.7)


def drone_loop(sec=2.0):
    t = t_axis(sec)
    y = np.zeros_like(t)
    for f in (180.0, 184.5, 187.0, 191.5):
        ph = 2 * np.pi * f * t
        y += saw(f, t, 12, 0.6) * (0.75 + 0.25 * np.sin(ph / 2))
    y += band(noise(sec, "white"), 1500, 7000) * 0.15
    return normalize(y, 0.6)


# ---------------------------------------------------------------- one-shots

def one_shot_horn():
    x = horn_tone(415, 523, 0.55, 0.1)
    return normalize(np.concatenate([x, np.zeros(int(0.05 * SR))]), 0.8)


def hack():
    sec = 0.9
    t = t_axis(sec)
    f = 2200 * np.exp(-t * 5) + 120
    car = np.sin(2 * np.pi * np.cumsum(f) / SR + 3 * np.sin(2 * np.pi * 37 * t))
    bits = np.sign(np.sin(2 * np.pi * 90 * t)) * (rng.random(len(t)) > 0.97)
    glitch = np.repeat(rng.uniform(-1, 1, len(t) // 300 + 1), 300)[: len(t)] * (np.sin(2 * np.pi * 9 * t) > 0.6)
    y = (car * 0.6 + bits * 0.3 + glitch * 0.25) * np.exp(-t * 3.5)
    return normalize(reverb(y, 1.2, 0.3, circular=False), 0.75)


def blip():
    sec = 0.14
    t = t_axis(sec)
    y = np.sin(2 * np.pi * 1320 * t) * np.exp(-t * 35) + np.sin(2 * np.pi * 1980 * t) * np.exp(-t * 50) * 0.4
    return normalize(y, 0.5)


def bell(freq, sec=2.0):
    t = t_axis(sec)
    mod = np.sin(2 * np.pi * freq * 1.4 * t) * 2.2 * np.exp(-t * 2.5)
    return np.sin(2 * np.pi * freq * t + mod) * np.exp(-t * 2.2)


def chime():
    y = np.zeros(int(1.8 * SR))
    add(y, bell(note_hz(76), 1.5) * 0.5, 0)
    add(y, bell(note_hz(83), 1.4) * 0.5, 0.14 * SR)
    y[-int(0.1 * SR):] *= np.linspace(1, 0, int(0.1 * SR))
    return normalize(reverb(y, 1.6, 0.3, circular=False), 0.6)


def thunder():
    sec = 7.0
    t = t_axis(sec)
    y = band(noise(sec, "brown"), 20, 400) * np.exp(-t * 0.7) * (1 + 2 * np.exp(-((t - 0.4) / 0.15) ** 2))
    crack = band(noise(sec, "white"), 800, 5000) * np.exp(-t * 9) * 0.4
    y = y + crack
    y[-int(0.3 * SR):] *= np.linspace(1, 0, int(0.3 * SR))
    return normalize(y, 0.85)


# ---------------------------------------------------------------- music

BPM = 96
BEAT = 60 / BPM
BARS = 32
# Raga Bhairav on C: C Db E F G Ab B. Night streets, morning temples.
SCALE = [0, 1, 4, 5, 7, 8, 11]


def music():
    sec = BARS * 4 * BEAT
    n = int(sec * SR)
    L = np.zeros(n)
    R = np.zeros(n)

    def put(x, at_beat, pan=0.0, gain=1.0):
        a = at_beat * BEAT * SR
        add(L, x * gain * (1 - max(pan, 0)), a)
        add(R, x * gain * (1 + min(pan, 0)), a)

    def section(bar):
        # 0: intro (drone + pad), 1: bass and hats, 2: full, 3: breakdown back to intro
        return bar // 8

    # Tanpura: Pa Sa Sa Sa, plucked, buzzing (jawari = rich, slowly decaying harmonics).
    def tanpura(midi, dur):
        t = t_axis(dur)
        f = note_hz(midi)
        y = np.zeros_like(t)
        for k in range(1, 30):
            if f * k > 12000:
                break
            y += np.sin(2 * np.pi * f * k * t * (1 + 0.0004 * k)) / k ** 0.8 * np.exp(-t * (0.6 + 0.15 * k))
        return y * np.minimum(t / 0.01, 1)

    for bar in range(BARS):
        for i, m in enumerate([43, 48, 48, 36]):
            put(tanpura(m, 4 * BEAT), bar * 4 + i, pan=(-0.4 if i % 2 else 0.4), gain=0.08)

    # Pad chords: C, Db, Fm, G (two bars each), detuned saws, slow attack.
    chords = [[48, 52, 55], [49, 53, 56], [53, 56, 60], [55, 59, 62]]
    for bar in range(0, BARS, 2):
        ch = chords[(bar // 2) % 4]
        dur = 8 * BEAT
        t = t_axis(dur)
        pad = np.zeros_like(t)
        for m in ch:
            for det in (-0.12, 0.0, 0.11):
                pad += saw(note_hz(m + det), t, 10, 0.35)
        pad *= env_adsr(len(t), 1.2, 0.5, 0.8, 1.5, dur)
        put(pad, bar * 4, pan=-0.2, gain=0.035)
        put(np.roll(pad, 400), bar * 4, pan=0.2, gain=0.03)

    # Bass: eighths on the chord root, filter "opens" on accents (more harmonics).
    for bar in range(BARS):
        if section(bar) in (0,) or bar >= 30:
            continue
        root = chords[(bar // 2) % 4][0] - 12
        for e in range(8):
            if e in (3, 7) and rng.random() < 0.5:
                continue
            m = root + (12 if e == 6 else 0)
            dur = BEAT / 2 * 0.95
            t = t_axis(dur)
            bright = 0.9 if e % 4 == 0 else 0.5
            y = saw(note_hz(m), t, 18, bright) * env_adsr(len(t), 0.005, 0.12, 0.5, 0.05, dur)
            put(y, bar * 4 + e * 0.5, gain=0.16)

    # Arp: plucks up and down the raga, with an echo, in the full section.
    for bar in range(BARS):
        if section(bar) != 2:
            continue
        root = chords[(bar // 2) % 4][0] + 12
        pattern = [0, 2, 4, 6, 4, 2, 5, 3]
        for s in range(16):
            deg = pattern[s % 8] + (s // 8)
            m = 60 + SCALE[deg % 7] + 12 * (deg // 7) + (root - 60) % 12 * 0
            dur = 0.35
            t = t_axis(dur)
            y = (np.sign(np.sin(2 * np.pi * note_hz(m) * t)) * 0.5 + np.sin(2 * np.pi * note_hz(m) * t)) * np.exp(-t * 14)
            y = band(y, 200, 5000)
            put(y, bar * 4 + s * 0.25, pan=0.35, gain=0.05)
            put(y, bar * 4 + s * 0.25 + 0.75, pan=-0.35, gain=0.025)  # dotted-eighth echo

    # Drums.
    def kick():
        t = t_axis(0.35)
        f = 45 + 110 * np.exp(-t * 30)
        return np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 9)

    def snare():
        t = t_axis(0.25)
        return band(rng.standard_normal(len(t)), 900, 9000) * np.exp(-t * 18) * 0.7 + np.sin(2 * np.pi * 190 * t) * np.exp(-t * 25) * 0.5

    def hat():
        t = t_axis(0.06)
        return band(rng.standard_normal(len(t)), 7000, 16000) * np.exp(-t * 70)

    def tabla(pitch, ring=True):
        t = t_axis(0.5)
        f = pitch * (1 + 0.08 * np.exp(-t * 20))
        y = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * (6 if ring else 22))
        y += band(rng.standard_normal(len(t)), 2000, 8000) * np.exp(-t * 80) * 0.3
        return y

    k, s, h = kick(), snare(), hat()
    for bar in range(BARS):
        sec_ = section(bar)
        if sec_ == 0 and bar < 6:
            continue
        for b in range(4):
            beat = bar * 4 + b
            if sec_ in (1, 2) or bar in (6, 7):
                if b in (0, 2) or (b == 3 and bar % 2 and sec_ == 2):
                    put(k, beat + (0.5 if b == 3 else 0), gain=0.5)
                if b in (1, 3) and sec_ in (1, 2):
                    put(s, beat, gain=0.28)
            if sec_ in (1, 2):
                for q in range(2 if sec_ == 1 else 4):
                    put(h, beat + q / (2 if sec_ == 1 else 4), pan=0.3, gain=0.07 if q % 2 else 0.1)
            if sec_ == 2 or (sec_ == 3 and bar < 28):
                # A tabla theka over the beat: dha ... na tin na.
                for off, p, ring in ((0, 130, True), (0.5, 380, False), (0.75, 420, False), (1.0 if b % 2 else 0.25, 300, True)):
                    if off < 1.0:
                        put(tabla(p, ring), beat + off, pan=-0.3, gain=0.12)

    mix = np.vstack([L, R])
    mix = np.vstack([reverb(mix[0], 2.4, 0.22), reverb(mix[1], 2.4, 0.22)])
    return normalize(mix, 0.85)


def main():
    write("rain_loop", rain_loop())
    write("city_day_loop", city_loop(night=False))
    write("city_night_loop", city_loop(night=True))
    write("ev_loop", ev_loop())
    write("tyre_loop", tyre_loop())
    write("siren_loop", siren_loop())
    write("drone_loop", drone_loop())
    write("horn", one_shot_horn())
    write("hack", hack())
    write("blip", blip())
    write("chime", chime())
    write("thunder", thunder())
    write("music_bazaar", music(), q=5)


if __name__ == "__main__":
    main()
