"""Rebuild the Collection's sound palette using Python's standard library.

Run from any directory: python tools/audio/generate.py
Use --check to verify committed PCM, source loudness, headroom and click-free ends.
The CC0 recordings are bundled locally. See docs/audio-design.md.
"""

import argparse
import array
import math
from pathlib import Path
import random
import sys
import wave


RATE = 44100
TARGET_RMS_DB = -18.0
MAX_PEAK_DB = -1.0
OUTPUT = Path(__file__).resolve().parents[2] / "assets" / "audio"
DURATIONS = {
    "select": 0.065, "place": 0.135, "pencil": 0.075, "erase": 0.14,
    "error": 0.23, "unit_complete": 0.36, "hint": 0.44, "win": 1.05,
    "shot": 0.14, "impact": 0.18, "wall": 0.10, "reload": 0.24,
    "goal": 0.85, "loss": 0.68, "water": 0.18,
    "electric": 0.14, "wood": 0.15, "pop": 0.10, "stone": 0.12, "shatter": 0.64,
    "pour": 0.25, "drain": 0.24, "mirror_place": 0.18, "mirror_turn": 0.125,
}
VARIED = {
    "select", "place", "pencil", "erase", "shot", "impact", "wall", "water",
    "electric", "wood", "pop", "stone", "shatter", "pour", "drain", "mirror_place", "mirror_turn",
}
FOLEY = {"wood": "wood", "pour": "pour", "drain": "drain", "mirror_place": "glass", "mirror_turn": "glass"}

# Onset (seconds), frequency, decay rate, weight. Keep overlapping milestones
# on the same pentatonic scale.
PHRASES = {
    "hint": ((0, 293.66, 14, 0.8), (0.125, 440, 11, 1)),
    "unit_complete": ((0, 329.63, 17, 0.85), (0.078, 392, 14, 1)),
    "loss": ((0, 261.63, 10, 0.8), (0.155, 196, 8, 1), (0.17, 130.81, 7, 0.55)),
    "win": (
        (0, 196, 10, 0.85), (0.09, 261.63, 9, 0.85), (0.20, 329.63, 8, 0.8),
        (0.35, 130.81, 6, 0.75), (0.36, 392, 6, 0.6), (0.38, 523.25, 6, 0.68),
    ),
}


def mode(t, hz, decay, attack=0.002):
    if t < 0:
        return 0.0
    return (1 - math.exp(-t / attack)) * math.exp(-t * decay) * math.sin(math.tau * hz * t)


def detent(t, hz, gap, grain):
    # Spring tooth against the reel, then the softer knock as it seats.
    return (
        mode(t, hz, 85) + 0.44 * mode(t, hz * 2.43, 118)
        + 0.68 * mode(t - gap, hz * 0.72, 76)
        + 0.68 * grain * math.exp(-t * 64)
    )


def coin(t, hz):
    return mode(t, hz, 32) + 0.28 * mode(t, hz * 2.32, 52) + 0.09 * mode(t, hz * 3.71, 75)


def pluck(t, hz, decay):
    return (
        mode(t, hz, decay, 0.006)
        + 0.24 * mode(t, hz * 2, decay * 1.7, 0.004)
        + 0.08 * mode(t, hz * 3, decay * 2.4)
    )


def puzzle_sample(name, t, variant, grain):
    color = (0.985, 1.015)[variant]
    gap = (0.012, 0.017)[variant]
    if name == "select":
        return detent(t, 540 * color, gap, grain)
    if name == "place":
        return detent(t, 305 * color, gap, grain) + 0.65 * coin(t - gap, 523.25 * color)
    if name == "pencil":
        return 0.48 * detent(t, 670 * color, gap, grain) + grain * math.exp(-t * 37)
    if name == "erase":
        brush = grain * math.sin(math.pi * t / DURATIONS[name]) ** 2
        return brush + 0.52 * mode(t, (390 - 580 * t) * color, 22, 0.009)
    if name == "stone":
        return detent(t, 390 * color, gap, grain) + 0.85 * mode(t, 196 * color, 37)
    if name == "pop":
        return mode(t, (485 - 1900 * t) * color, 45) + 0.45 * detent(t, 320 * color, gap, grain)
    if name == "water":
        drop = mode(t, (305 + 720 * t) * color, 22, 0.005)
        return drop + 0.35 * mode(t - 3 * gap, 587.33 * color, 36) + 0.18 * grain * math.exp(-t * 24)
    if name == "electric":
        relay = detent(t, 435 * color, gap, grain)
        return 0.65 * relay + mode(t - gap, 329.63 * color, 31) + 0.26 * coin(t, 659.25 * color)
    if name == "error":
        knock = 0.55 * detent(t, 245, 0.022, grain)
        return knock + pluck(t, 196, 24) + 0.72 * pluck(t - 0.071, 164.81, 22)
    if name in PHRASES:
        value = sum(
            weight * pluck(t - start, hz, decay)
            for start, hz, decay, weight in PHRASES[name]
        )
        if name == "unit_complete":
            value += 0.36 * coin(t - 0.085, 783.99)
        elif name == "win":
            for start, hz in ((0, 392), (0.09, 523.25), (0.20, 659.25)):
                value += 0.32 * coin(t - start, hz)
        return value
    raise ValueError(name)


def bell(t, frequency, decay):
    if t < 0:
        return 0.0
    attack = 1.0 - math.exp(-t * 1500)
    return attack * sum(
        weight * math.sin(math.tau * frequency * ratio * t)
        * math.exp(-t * decay * damping)
        for ratio, weight, damping in (
            (1, 1, 1), (2.01, 0.28, 1.6), (3.97, 0.09, 2.8)
        )
    )


def recording(name, variant, count):
    path = Path(__file__).parent / "recordings" / f"{name}_{variant + 1}.wav"
    with wave.open(str(path), "rb") as wav:
        if (wav.getnchannels(), wav.getsampwidth(), wav.getframerate()) != (1, 2, RATE):
            raise ValueError(f"{path}: expected mono 16-bit PCM at {RATE} Hz")
        samples = array.array("h", wav.readframes(count))
    if len(samples) != count:
        raise ValueError(f"{path}: expected at least {count} samples")
    if sys.byteorder != "little":
        samples.byteswap()
    return samples


def render(name, variant):
    rng = random.Random(4200 + variant)
    count = round(DURATIONS[name] * RATE)
    if name == "shatter":
        ice = recording("ice", variant, count)
        window = recording("window", variant, count)
    elif name in FOLEY:
        take = recording(FOLEY[name], variant, count)
    samples = []
    low_noise = 0.0
    felt = rumble = 0.0
    color = (0.97, 1.035)[variant]
    for i in range(count):
        t = i / RATE
        noise = rng.uniform(-1, 1)
        low_noise += 0.16 * (noise - low_noise)
        drive = 3.0
        if name == "goal":
            notes = (392, 587.33, 783.99, 1174.66)
            value = sum(bell(t - n * 0.065, f, 7) * 0.7 for n, f in enumerate(notes))
            value += 0.12 * low_noise * math.exp(-t * 14)
            value += 0.25 * bell(t, 130.81, 9)
        elif name == "shot":
            value = math.sin(math.tau * (460 * t - 1200 * t * t) * color) * math.exp(-t * 46)
            value += low_noise * math.exp(-t * 65) * 0.65
        elif name == "impact":
            value = bell(t, 340 * color, 32) + 0.35 * bell(t, 1320 * color, 55)
            value += low_noise * math.exp(-t * 70) * 0.6
        elif name == "wall":
            value = bell(t, 710 * color, 65) + low_noise * math.exp(-t * 95) * 0.3
        elif name == "reload":
            value = bell(t, 460, 45) + 0.65 * bell(t - 0.065, 690, 45)
            value += low_noise * math.exp(-t * 55) * 0.35
        elif name == "shatter":
            # The ice cracks first; taper the longer cascade of falling glass.
            value = (0.65 * ice[i] + window[i] * (1.0 - i / count) ** 1.4) / 32768
        elif name in FOLEY:
            value = take[i] / 32768
            if name == "pour":
                value *= 0.9 - 0.55 * i / count
                value += 0.09 * mode(t, (350 + 900 * t) * color, 8, 0.016)
            elif name == "drain":
                value += 0.11 * mode(t, (315 - 360 * t) * color, 10, 0.012)
            elif name == "mirror_turn":
                # Two damped detents rather than the long ring of setting down glass.
                gap = round(0.043 * RATE)
                value *= 0.58 * math.exp(-t * 60)
                if i >= gap:
                    value += take[i - gap] / 32768 * math.exp(-(i - gap) * 32 / RATE)
                value += 0.08 * mode(t, 312 * color, 34)
            elif name == "wood":
                value += 0.08 * mode(t, 219 * color, 42)
        else:
            # Filter the contact noise twice, then subtract the low rumble.
            felt += 0.16 * (low_noise - felt)
            rumble += 0.04 * (felt - rumble)
            value = puzzle_sample(name, t, variant, 5 * (felt - rumble))
            drive = 0.75
        # Smooth both boundaries, including noisy transients and delayed chime tails.
        fade = min(1.0, t / 0.003) * min(1.0, (count - 1 - i) / (RATE * 0.025))
        samples.append(math.tanh(value * drive) * fade)

    rms = math.sqrt(sum(s * s for s in samples) / count)
    gain = 10 ** (TARGET_RMS_DB / 20) / rms
    peak = max(abs(s * gain) for s in samples)
    if peak > 10 ** (MAX_PEAK_DB / 20):
        raise ValueError(f"{name}: insufficient headroom after normalization")
    pcm = array.array("h", (round(s * gain * 32767) for s in samples))
    if sys.byteorder != "little":
        pcm.byteswap()
    return pcm.tobytes()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    if not args.check:
        OUTPUT.mkdir(parents=True, exist_ok=True)
    total = 0
    for name in DURATIONS:
        for variant in range(2 if name in VARIED else 1):
            filename = f"{name}_{variant + 1}.wav"
            path = OUTPUT / filename
            data = render(name, variant)
            if args.check:
                with wave.open(str(path), "rb") as wav:
                    assert (wav.getnchannels(), wav.getsampwidth(), wav.getframerate()) == (1, 2, RATE), filename
                    assert wav.readframes(wav.getnframes()) == data, filename
                pcm = array.array("h", data)
                if sys.byteorder != "little":
                    pcm.byteswap()
                rms_db = 20 * math.log10(math.sqrt(sum(s * s for s in pcm) / len(pcm)) / 32767)
                peak_db = 20 * math.log10(max(abs(s) for s in pcm) / 32767)
                assert abs(rms_db - TARGET_RMS_DB) < 0.01, filename
                assert peak_db <= MAX_PEAK_DB, filename
                assert pcm[0] == pcm[-1] == 0, filename
            else:
                with wave.open(str(path), "wb") as wav:
                    wav.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
                    wav.writeframes(data)
            total += 1
    print(f"{'Verified' if args.check else 'Generated'} {total} normalized 44.1 kHz / 16-bit effects.")


if __name__ == "__main__":
    main()
