"""Cut the combat cues, assets/world-navigation/audio/combat/<name>.wav: the eight spell schools,
and the sword, the bow and the safe tock.

A school's cue plays when the cursor rests on a spot from which the readied spell can reach an
enemy. Each is the first moment of the game's own cast sound for a typical spell of that school,
so the player hears the school as the game voices it: from the sound's onset, a fade-in of 3 ms,
the attack, a fade-out of 40 ms, 0.25 to 0.35 s in all. Mono, 16-bit, 44100 Hz, as loud (RMS) as
the interactable cues beside them, the peak held under -1 dBFS.

Sources: the CastSound event of each spell, in SPELLS.bnk (See Invisibility in SPELLS_Dev.bnk).
Every event is a Play action on a random container with one sound in it, so one media file each:

  school         event                                            media ID    source   cut
  abjuration     Spell_Cast_Buff_ShieldOfFaith_L1to3              312971690   2.44 s   0.010 s + 0.35 s
  conjuration    Spell_Cast_Utility_MistyStep_L1to3               115428695   3.56 s   0.003 s + 0.30 s
  divination     Spell_Cast_Utility_SeeInvisibility_L1to3         801014898   1.87 s   0.050 s + 0.35 s
  enchantment    Spell_Cast_Control_Sleep_L1to3                   566532099   2.64 s   0.000 s + 0.30 s
  evocation      Spell_Cast_Damage_Fire_FireBolt_L1to3            850477149   4.26 s   0.000 s + 0.30 s
  illusion       Spell_Cast_Utility_Invisibility_L1to3            920786390   1.53 s   0.050 s + 0.35 s
  necromancy     Spell_Cast_Damage_Necrotic_InflictWounds_L1to3   383831568   1.08 s   0.190 s + 0.30 s
  transmutation  Spell_Cast_Utility_Longstrider_L1to3             293059070   2.00 s   0.030 s + 0.25 s

The other three are the user's picks by ear (2026-12-06, the workspace's docs/sounds/position-sounds)
among the variants of three game events in COMBAT.bnk and ITEMS_OBJECTS.bnk. Played by name, the
events pick a variant at random, the bow's only behind a weapon switch the layer cannot set, so
the chosen variant is cut and shipped:

  melee   Weapon_Pullout, variant 52                       1012968279   0.76 s   0.020 s + 0.35 s
  ranged  Weapon_Ranged_Pull, variant 01                   432641123    0.92 s   0.040 s + 0.35 s
  safe    Items_Objects_Drop_Cutting_Board, variant 03     208981581    0.08 s   0.000 s + 0.08 s (whole)

Evocation takes Fire Bolt rather than Healing Word: evocation is the attack school. Necromancy
skips a faint 0.19 s lead-in to start on the swell; transmutation ends where its first swell dips.

The sources are Larian's and are not in the repository. To decode them (game data in <game>\\Data):

  1. Banks, to check the media IDs:
     Divine.exe -g bg3 -a extract-package -s "<game>\\Data\\SharedSoundBanks.pak" -d banks -x "**/SPELLS.bnk"
     and the same for SPELLS_Dev.bnk, COMBAT.bnk, ITEMS_OBJECTS.bnk and Init.bnk.
  2. Dump them with bnnm's wwiser, a wwnames.txt of the event names next to the banks:
     py -I wwiser.pyz -d xml -dn spells SPELLS.bnk SPELLS_Dev.bnk Init.bnk
     Follow each event: ulActionID -> CAkActionPlay idExt -> CAkRanSeqCntr ulChildID -> CAkSound sourceID.
  3. Media, one ID per call (a regex alternation in -x does not work):
     Divine.exe -g bg3 -a extract-package -s "<game>\\Data\\SharedSounds.pak" -d wem -x "**/<id>.wem"
  4. Decode each to <id>.wav, all into one folder:
     vgmstream-cli.exe -o <id>.wav <id>.wem
  5. py tools/cut-combat-cues.py <folder of decoded wavs>

Standard library only. The sources are 48 kHz stereo; they are mixed down and resampled here.
"""
import math, os, struct, sys, wave

SR = 44100
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
AUDIO = os.path.join(ROOT, "assets", "world-navigation", "audio")
OUT = os.path.join(AUDIO, "combat")

# cue: (media ID, start in seconds, length in seconds)
CUTS = {
    "abjuration": (312971690, 0.010, 0.35),
    "conjuration": (115428695, 0.003, 0.30),
    "divination": (801014898, 0.050, 0.35),
    "enchantment": (566532099, 0.000, 0.30),
    "evocation": (850477149, 0.000, 0.30),
    "illusion": (920786390, 0.050, 0.35),
    "necromancy": (383831568, 0.190, 0.30),
    "transmutation": (293059070, 0.030, 0.25),
    "melee": (1012968279, 0.020, 0.35),
    "ranged": (432641123, 0.040, 0.35),
    "safe": (208981581, 0.000, 0.08),
}
FADE_IN, FADE_OUT, PEAK = 0.003, 0.040, 10 ** (-1 / 20)


def read(path):
    """Mono samples in -1..1 and the file's rate; channels are averaged."""
    with wave.open(path) as w:
        ch, rate, n = w.getnchannels(), w.getframerate(), w.getnframes()
        if w.getsampwidth() != 2:
            raise SystemExit("%s: expected 16-bit PCM" % path)
        d = struct.unpack("<%dh" % (n * ch), w.readframes(n))
    return [sum(d[i * ch:(i + 1) * ch]) / ch / 32768 for i in range(n)], rate


def rms(x): return math.sqrt(sum(v * v for v in x) / len(x))


def cut(src, rate, start, length):
    """Resample the span to SR by linear interpolation, then fade both ends with a half cosine."""
    out = []
    for i in range(int(length * SR)):
        t = (start + i / SR) * rate
        j = int(t); f = t - j
        a = src[j] if j < len(src) else 0.0
        b = src[j + 1] if j + 1 < len(src) else 0.0
        out.append(a + (b - a) * f)
    fi, fo, n = int(FADE_IN * SR), int(FADE_OUT * SR), len(out)
    for i in range(fi):
        out[i] *= 0.5 - 0.5 * math.cos(math.pi * i / fi)
    for i in range(fo):
        out[n - 1 - i] *= 0.5 - 0.5 * math.cos(math.pi * i / fo)
    return out


def main():
    if len(sys.argv) != 2:
        raise SystemExit("usage: py tools/cut-combat-cues.py <folder of decoded <mediaID>.wav files>")
    folder = sys.argv[1]
    # As loud as the interactable cues: the median of their RMS.
    ref = os.path.join(AUDIO, "interactables")
    levels = sorted(rms(read(os.path.join(ref, f))[0]) for f in os.listdir(ref) if f.endswith(".wav"))
    target = levels[len(levels) // 2]
    os.makedirs(OUT, exist_ok=True)
    for name, (media, start, length) in CUTS.items():
        src, rate = read(os.path.join(folder, "%d.wav" % media))
        sound = cut(src, rate, start, length)
        k = min(target / rms(sound), PEAK / max(abs(v) for v in sound))
        with wave.open(os.path.join(OUT, name + ".wav"), "w") as w:
            w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
            w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, v * k)) * 32767)) for v in sound))
        print("%s.wav written, %.2f s, gain %+.1f dB" % (name, length, 20 * math.log10(k)))


if __name__ == "__main__":
    main()
