"""Rebuild the Collection's original sound palette using Python's standard library.

Run from any directory: python tools/audio/generate.py
Use --check to verify committed PCM, source loudness, headroom and click-free ends.
No recordings, external samples, packages or third-party licenses are required.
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
    "select": 0.075, "place": 0.16, "pencil": 0.095, "erase": 0.18,
    "error": 0.32, "unit_complete": 0.48, "hint": 0.55, "win": 1.65,
    "shot": 0.14, "impact": 0.18, "wall": 0.10, "reload": 0.24,
    "goal": 0.85, "loss": 0.95, "water": 0.28,
    "electric": 0.15, "wood": 0.15, "pop": 0.11, "stone": 0.14, "shatter": 0.56,
}
VARIED = {
    "select", "place", "pencil", "erase", "shot", "impact", "wall", "water",
    "electric", "wood", "pop", "stone", "shatter",
}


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


def glass_fragments(rng, count):
    samples = [0.0] * count
    for _ in range(72):
        # Most fragments hit together; a few scatter farther and land later.
        start = 0.004 + 0.35 * rng.random() ** 2.2
        strength = rng.uniform(0.09, 0.27) * math.exp(-start * 5)
        gap = rng.uniform(0.018, 0.085)
        # The pane cracks lower than the small chips that bounce away.
        scale = 0.55 if start < 0.025 else 1.0
        modes = (rng.uniform(1100, 3400), rng.uniform(3400, 6100), rng.uniform(6100, 9800))
        decay = rng.uniform(0.002, 0.006)
        click = []
        for i in range(round(5 * decay * RATE)):
            t = i / RATE
            phase = math.tau * t * scale
            value = math.sin(modes[0] * phase) + 0.85 * math.sin(modes[1] * phase)
            value += 0.5 * math.sin(modes[2] * phase) + 0.25 * rng.uniform(-1, 1)
            click.append(value * math.exp(-t / decay))
        for _ in range(3):
            offset = round(start * RATE)
            for i, value in zip(range(offset, count), click):
                samples[i] += value * strength
            start += gap
            gap *= 0.55
            strength *= 0.42
    return samples


def render(name, variant):
    rng = random.Random(4200 + variant)
    count = round(DURATIONS[name] * RATE)
    if name == "shatter":
        fragments = glass_fragments(rng, count)
    samples = []
    low_noise = 0.0
    color = (0.97, 1.035)[variant]
    for i in range(count):
        t = i / RATE
        noise = rng.uniform(-1, 1)
        low_noise += 0.16 * (noise - low_noise)
        brush = noise - low_noise
        if name == "select":
            value = bell(t, 920 * color, 75) + 0.22 * low_noise * math.exp(-t * 110)
        elif name == "place":
            value = bell(t, 540 * color, 32) + 0.28 * bell(t, 270 * color, 65)
            value += 0.18 * low_noise * math.exp(-t * 95)
        elif name == "pencil":
            value = brush * math.exp(-t * 48) * (0.7 + 0.3 * math.sin(t * 570))
            value += 0.14 * bell(t, 1350 * color, 80)
        elif name == "erase":
            value = low_noise * math.sin(math.pi * i / count) ** 2 * math.exp(-t * 12)
            value += 0.10 * bell(t, 380 * color, 30)
        elif name == "error":
            value = bell(t, 220, 14) + 0.32 * bell(t - 0.055, 207.65, 16)
        elif name in ("unit_complete", "hint", "win", "goal", "loss"):
            notes, spacing, decay = {
                "unit_complete": ([783.99, 1046.50], 0.075, 12),
                "hint": ([659.25, 987.77, 1318.51], 0.065, 11),
                "win": ([523.25, 659.25, 783.99, 1046.50, 1318.51], 0.105, 4.5),
                "goal": ([392, 587.33, 783.99, 1174.66], 0.065, 7),
                "loss": ([523.25, 440, 349.23], 0.13, 6),
            }[name]
            value = sum(bell(t - n * spacing, f, decay) * 0.7 for n, f in enumerate(notes))
            if name in ("win", "goal"):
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
        elif name == "water":
            value = math.sin(math.tau * (380 * t + 1250 * t * t) * color) * math.exp(-t * 19)
            value += 0.4 * bell(t - 0.055, 880 * color, 30)
            value += low_noise * math.exp(-t * 24) * 0.3
        elif name == "electric":
            value = 0.65 * bell(t, 760 * color, 42)
            value += 0.35 * math.sin(
                math.tau * (1180 * t + 320 * t * t) * color + 0.6 * math.sin(math.tau * 185 * t)
            ) * math.exp(-t * 36)
            value += 0.24 * brush * math.exp(-t * 75) + 0.16 * low_noise * math.exp(-t * 110)
        elif name == "wood":
            attack = 1.0 - math.exp(-t * 1800)
            f = 340 * color
            value = attack * (
                math.sin(math.tau * f * t) * math.exp(-t * 34)
                + 0.42 * math.sin(math.tau * f * 2.76 * t) * math.exp(-t * 58)
                + 0.14 * math.sin(math.tau * f * 5.12 * t) * math.exp(-t * 95)
            )
            value += 0.30 * low_noise * math.exp(-t * 90)
        elif name == "pop":
            attack = 1.0 - math.exp(-t * 1600)
            value = attack * math.sin(math.tau * (290 * t + 1650 * t * t) * color) * math.exp(-t * 48)
            value += 0.30 * bell(t, 780 * color, 62)
            value += 0.16 * brush * math.exp(-t * 130)
        elif name == "stone":
            attack = 1.0 - math.exp(-t * 2200)
            value = 0.72 * bell(t, 410 * color, 42)
            value += attack * (
                0.36 * math.sin(math.tau * 1680 * color * t) * math.exp(-t * 82)
                + 0.22 * math.sin(math.tau * 2740 * color * t) * math.exp(-t * 105)
            )
            value += 0.26 * low_noise * math.exp(-t * 95) + 0.18 * brush * math.exp(-t * 125)
        elif name == "shatter":
            crack = math.exp(-t * 70) + 0.7 * math.exp(-abs(t - 0.011) * 350)
            value = crack * (1.5 * low_noise + 0.14 * brush) + fragments[i]
        else:
            raise ValueError(name)
        # Smooth both boundaries, including noisy transients and delayed chime tails.
        fade = min(1.0, t / 0.003) * min(1.0, (count - 1 - i) / (RATE * 0.025))
        samples.append(math.tanh(value * 3.0) * fade)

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
