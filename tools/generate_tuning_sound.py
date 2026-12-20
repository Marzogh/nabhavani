"""Create Nabhavani's original, reproducible interstation sound.

A periodic filtered random sequence supplies continuous radio-like noise.
The mechanical tick is a separate short impact. No recorded radio
broadcasts, third-party effects, or additional Python packages are used.
"""
import math
from pathlib import Path
import random
import struct
import wave


def main():
    sample_rate = 22050
    duration = 8.0
    samples = round(sample_rate * duration)
    rng = random.Random(520)
    high_cut = 1 - math.exp(-2 * math.pi * 3300 / sample_rate)
    low_cut = 1 - math.exp(-2 * math.pi * 430 / sample_rate)
    white = [rng.uniform(-1, 1) for _ in range(samples)]
    fast = slow = 0.0
    # Warm the filters with the same complete sequence. The join is then
    # equivalent to an ordinary adjacent sample, with no repeated envelope.
    for sample in white:
        fast += high_cut * (sample - fast)
        slow += low_cut * (sample - slow)
    waveform = []
    for i, sample in enumerate(white):
        time = i / sample_rate
        fast += high_cut * (sample - fast)
        slow += low_cut * (sample - slow)
        modulation = 0.78 + 0.15 * math.sin(2 * math.pi * 19 * time)
        value = (fast - slow) * modulation * 1.25
        waveform.append(value)
    # Remove an isolated boundary jump with a short, smooth correction.
    # The loop remains noisy throughout, with no repeated fade or silence.
    correction = waveform[0] - waveform[-1]
    width = round(sample_rate * .006)
    for i in range(width):
        blend = .5 - .5 * math.cos(math.pi * i / (width - 1))
        waveform[-width + i] += correction * blend
    # Preserve the waveform without clipping peaks at the PCM limits.
    gain = .88 / max(abs(value) for value in waveform)
    output = b''.join(struct.pack('<h', round(32767 * value * gain)) for value in waveform)
    destination = Path(__file__).resolve().parents[1] / 'assets/audio/tuning_static.wav'
    destination.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(destination), 'wb') as audio:
        audio.setnchannels(1)
        audio.setsampwidth(2)
        audio.setframerate(sample_rate)
        audio.writeframes(output)


def mechanical_tick():
    """A brief spring-and-ratchet impact with damped mechanical resonance."""
    rate = 22050
    rng = random.Random(1188)
    previous = 0.0
    output = bytearray()
    for i in range(round(rate * .085)):
        t = i / rate
        noise = rng.uniform(-1, 1)
        impact = (noise - previous) * .21 * math.exp(-t / .0038)
        previous = noise
        ring = .26 * math.sin(2 * math.pi * 810 * t) * math.exp(-t / .009)
        ring += .13 * math.sin(2 * math.pi * 1760 * t) * math.exp(-t / .005)
        envelope = min(1.0, t / .0008, (.085 - t) / .004)
        value = max(-1.0, min(1.0, (impact + ring) * envelope * 2.2))
        output.extend(struct.pack('<h', round(value * 32767)))
    destination = Path(__file__).resolve().parents[1] / 'assets/audio/tuning_tick.wav'
    with wave.open(str(destination), 'wb') as audio:
        audio.setnchannels(1)
        audio.setsampwidth(2)
        audio.setframerate(rate)
        audio.writeframes(output)


if __name__ == '__main__':
    main()
    mechanical_tick()
