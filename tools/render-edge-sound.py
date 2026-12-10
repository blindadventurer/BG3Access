"""Render the radar's edge sound, assets/world-navigation/audio/radar/edge.wav.

An edge is a drop the character would fall down (a11y-world-radar, dropEdge). Its sound is a
short low gust falling away: a band of noise and a low tone under it, both sliding down in one
swell, 0.2 s, at the level of the opening whistle beside it. Synthesised here, so it can be
rebuilt and changed: py tools/render-edge-sound.py
"""
import math, os, struct, wave

SR = 44100
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RADAR = os.path.join(ROOT, "assets", "world-navigation", "audio", "radar")


def gust(seconds=0.2, q=2.0, seed=5):
    out, low, band, phase = [], 0.0, 0.0, 0.0
    for i in range(int(seconds * SR)):
        seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF
        t = i / SR; x = t / seconds
        f = 2 * math.sin(math.pi * 420 * (70 / 420) ** x / SR)
        high = seed / 1073741824.0 - 1 - low - band / q
        band += f * high; low += f * band
        phase += 130 * (55 / 130) ** x / SR
        out.append(math.sin(math.pi * x) ** 1.5 * (band + 0.35 * math.sin(2 * math.pi * phase)))
    return out


def rms(x): return math.sqrt(sum(v * v for v in x) / len(x))


def read(path):
    with wave.open(path) as w:
        d = w.readframes(w.getnframes())
    return [v / 32767 for v in struct.unpack("<%dh" % (len(d) // 2), d)]


def main():
    sound = gust()
    # As loud as the opening whistle: the layer sets each cue's gain, the files stay alike.
    k = rms(read(os.path.join(RADAR, "open-behind.wav"))) / rms(sound)
    k = min(k, 0.8 / max(abs(v) for v in sound))
    with wave.open(os.path.join(RADAR, "edge.wav"), "w") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, v * k)) * 32767)) for v in sound))
    print("edge.wav written")


if __name__ == "__main__":
    main()
