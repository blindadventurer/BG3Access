"""Build the cursor's footstep bank, BG3Access/Public/BG3Access/Assets/Sound/BG3ACCESS_FOOTSTEPS.bnk.

The footsteps under the cursor are the game's own recordings, but not the game's footstep
event. Movement_Footstep (MOVEMENT.bnk) is a 3D sound: on a sound object with no place in the
world (the HUD one) it is too far from the listener to be heard, and on the steered character it
sounds where the character stands (both heard 2026-12-09). Under it is a chain of switches,
Steps_Type > Character_Weight > Steps_Speed > Material_Type, which the game sets on a character
before each step. This bank copies, for each material, what that chain plays for the default
footwear (Leather), a heavy character, running: a random container of eight recordings, or for
water, wood and forest a layer of two such containers. The copies are cut from their parents,
which is where the 3D, the distance curve and the mixer path come from, so they play in 2D, from
the centre, on any sound object; they are routed to the effects bus SFX_Surfaces. The bank holds no audio: the recordings are referred
to by their media ID, as the game's own bank does, and stay in the player's game.

One event per material and loudness: BG3A_Footstep_<Material>_<Level>, Level VeryQuiet, Quiet
or Medium (-6, 0 and +6 dB on the level the copied path had in the game). Heard 2026-12-09 at
+6, +12 and +18: +12 too loud, +6 still rather loud, so +6 became the highest. The material is the
MaterialType name the fork's SampleTile gives (Stone, Wood, Grass, ...); Book, Scroll, Snow,
FoodSolid and the bank's "nothing" have only an empty recording and get no event.

Wwise IDs are the FNV-1 32 hash of the lowercase name. Every structure read is checked; the
script refuses to build from a bank that does not match. Usage: py tools/build-footstep-bank.py
(needs tools/lslib for Divine, as the pak does).
"""
import os, struct, subprocess, sys, tempfile, uuid

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "BG3Access", "Public", "BG3Access", "Assets", "Sound")
RESOURCES = os.path.join(ROOT, "BG3Access", "Public", "BG3Access", "Content", "Assets", "Sounds", "BG3Access", "[PAK]_Footsteps")
NS = uuid.UUID("2f6c1b8e-4d3a-5e7f-9a0b-b3a000f00757")  # fixed: rebuilt IDs stay the same
DIVINE = os.path.join(ROOT, "tools", "lslib", "Tools", "Divine.exe")
BANK = "BG3ACCESS_FOOTSTEPS"
LEVELS = [("VeryQuiet", -6.0), ("Quiet", 0.0), ("Medium", 6.0)]
# The effects bus the hazard prototype's fire went to, which does not duck in loud scenes
# (FNV-1 of SFX_Surfaces, a name the community base project and the game's banks share). The
# footsteps' own bus is turned down by the game's footstep mix-down (FootstepMixdownTime,
# Mix_Footsteps_Timer_RTPC): there, at the game's level, the steps were barely heard (2026-12-09).
BUS_SFX_SURFACES = 2917420905
CHAIN = [("Steps_Type", "Leather"), ("Character_Weight", "Heavy"), ("Steps_Speed", "Steps_Run")]
# The fork's MaterialType names (BG3Extender/GameDefinitions/Enumerations/Engine.inl).
MATERIALS = ("Unassigned Sand Dirt Grass Metal Wood Stone Gravel WaterPuddle Ice Snow Ooze Fire Cloth "
             "Leaves Oil Blood Water Flesh Bone Shadow Ghost Leather Lava GroundRocks Air Rug Glass Forest "
             "HardWood StuddedLeather ChainMail PlateMail Marble ScaleMail Ash Clay Fiber FoodMeat FoodSolid "
             "WaterDeep Book Scroll Hide BreastPlate Chitin Roots").split()
SOUND, ACTION, EVENT, RANSEQ, SWITCH, LAYER, MIXER = 2, 3, 4, 5, 6, 9, 7


def fnv1(name):
    h = 2166136261
    for b in name.lower().encode("ascii"):
        h = (h * 16777619) & 0xFFFFFFFF
        h ^= b
    return h


def fail(why):
    raise SystemExit("footstep bank: " + why)


class Bank:
    def __init__(self, data):
        if data[:4] != b"BKHD":
            fail("not a Wwise bank")
        self.data, self.objs, p = data, {}, 0
        while p + 8 <= len(data):
            tag, size = data[p:p + 4], struct.unpack_from("<I", data, p + 4)[0]
            if tag == b"BKHD":
                self.header = data[p:p + 8 + size]
                self.version, self.id = struct.unpack_from("<II", data, p + 8)
            if tag == b"HIRC":
                q, end = p + 12, p + 8 + size
                while q < end:
                    kind, osz = data[q], struct.unpack_from("<I", data, q + 1)[0]
                    self.objs[struct.unpack_from("<I", data, q + 5)[0]] = (kind, data[q + 5:q + 5 + osz])
                    q += 5 + osz
            p += 8 + size
        if self.version != 145:
            fail(f"bank version {self.version}; this builder reads 145 (Patch 8)")

    def get(self, oid, kind=None):
        if oid not in self.objs:
            fail(f"object {oid} not in the bank")
        k, b = self.objs[oid]
        if kind is not None and k != kind:
            fail(f"object {oid} is type {k}, expected {kind}")
        return k, b


def base_offset(kind, b):
    """Offset of OverrideBusId in a node: id, the sound's source data, then the effect,
    metadata and attachment fields of NodeBaseParams (bank version 145). An effect entry is
    7 bytes (index, effect ID, share set, rendered), a metadata one 6 (as wwiser reads them;
    Marble's container, the one with an effect, was misread at 6)."""
    q = 4 + (14 if kind == SOUND else 0)
    q += 1; n = b[q]; q += 1
    if n:
        q += 1 + 7 * n
    q += 1; n = b[q]; q += 1 + 6 * n
    return q + 1


def node_fields(kind, b):
    q = base_offset(kind, b)
    bus, parent = struct.unpack_from("<II", b, q)
    props = q + 9  # after bus, parent and the bit vector: the property bundle
    count = b[props]
    pids = list(b[props + 1:props + 1 + count])
    values = [struct.unpack_from("<f", b, props + 1 + count + 4 * i)[0] for i in range(count)]
    return {"bus_at": q, "bus": bus, "parent": parent, "props_at": props, "props": dict(zip(pids, values))}


def switch_states(b, group):
    """A switch container's states: {state hash: [child ids]}, after checking its group."""
    gb = struct.pack("<I", fnv1(group))
    o = b.find(gb)
    if o < 0 or b[o - 1] != 0:
        fail(f"no switch on {group}")
    q = o + 9
    n = struct.unpack_from("<I", b, q)[0]; q += 4 + 4 * n
    groups = struct.unpack_from("<I", b, q)[0]; q += 4
    out = {}
    for _ in range(groups):
        state, k = struct.unpack_from("<II", b, q)
        out[state] = list(struct.unpack_from(f"<{k}I", b, q + 8)); q += 8 + 4 * k
    return out


def children(b, bank, kinds):
    """The child id list of a container: a u32 count and that many ids of these kinds."""
    for o in range(4, len(b) - 8):
        n = struct.unpack_from("<I", b, o)[0]
        if 1 <= n <= 64 and o + 4 + 4 * n <= len(b):
            ids = struct.unpack_from(f"<{n}I", b, o + 4)
            if all(i in bank.objs and bank.objs[i][0] in kinds for i in ids):
                return list(ids)
    fail("no child list")


def subtree(bank, head):
    """A random container and everything under it, children before their parent: the order
    Wwise writes a bank in, and the one the game's sound engine needs to load it. Written
    parent first, every bank of ours was refused, loose test copies included, while the hazard
    prototype's bank, children first, loaded (2026-12-09)."""
    out = []
    if bank.objs[head][0] == RANSEQ:
        for child in children(bank.objs[head][1], bank, (RANSEQ, SOUND)):
            out += subtree(bank, child)
    return out + [head]


def path_volume(bank, oid):
    """The volume the game's mixer path adds above a node (parents' Volume props, dB)."""
    total, seen = 0.0, 0
    while oid and oid in bank.objs and seen < 16:
        kind, b = bank.objs[oid]
        f = node_fields(kind, b)
        total += f["props"].get(0, 0.0)
        oid, seen = f["parent"], seen + 1
    return total


VORBIS = 0x00040001


def streamed(b):
    """A recording read from the game's sound package when it plays (stream type 2), as the
    prototype's fire was. The game keeps the footstep recordings in memory (type 0) and loads
    them for its own footstep event only: our copies, in memory too, were posted and nothing was
    heard, at +12 dB as at the game's level (2026-12-09). Each is its own <media id>.wem in
    SharedSounds.pak. The game's silence fillers (a source plugin, no file) stay as they are."""
    if struct.unpack_from("<I", b, 4)[0] != VORBIS:
        return b
    b = bytearray(b)
    b[8] = 2
    return b


def obj(kind, body):
    return bytes([kind]) + struct.pack("<I", len(body)) + bytes(body)


def with_volume(kind, b, volume, bus):
    """A container cut from its parent, on the bus, with its Volume property set."""
    f = node_fields(kind, b)
    b = bytearray(b)
    struct.pack_into("<II", b, f["bus_at"], bus, 0)
    at, count = f["props_at"], b[f["props_at"]]
    pids = list(b[at + 1:at + 1 + count])
    if 0 in pids:
        struct.pack_into("<f", b, at + 1 + count + 4 * pids.index(0), volume)
        return b
    values = b[at + 1 + count:at + 1 + 5 * count]
    return b[:at] + bytes([count + 1, 0]) + bytes(pids) + struct.pack("<f", volume) + values + b[at + 1 + 5 * count:]


def remap(b, mapping):
    b = bytearray(b)
    for old, new in mapping.items():
        o, n = struct.pack("<I", old), struct.pack("<I", new)
        i = b.find(o)
        while i >= 0:
            b[i:i + 4] = n
            i = b.find(o, i + 4)
    return b


def build(src):
    bank = Bank(src)
    event = fnv1("Movement_Footstep")
    _, ev = bank.get(event, EVENT)
    play = None
    for k in range(ev[4]):
        aid = struct.unpack_from("<I", ev, 5 + 4 * k)[0]
        _, act = bank.get(aid, ACTION)
        if struct.unpack_from("<H", act, 4)[0] == 0x0403:
            target = struct.unpack_from("<I", act, 6)[0]
            if bank.objs.get(target, (0,))[0] == SWITCH and struct.pack("<I", fnv1("Steps_Type")) in bank.objs[target][1]:
                play, node = (aid, act), target
    if not play:
        fail("Movement_Footstep plays no Steps_Type switch")
    for group, state in CHAIN:
        _, b = bank.get(node, SWITCH)
        node = switch_states(b, group).get(fnv1(state), [None])[0]
        if node is None:
            fail(f"{group} has no {state}")
    _, b = bank.get(node, SWITCH)
    states = switch_states(b, "Material_Type")
    bus = BUS_SFX_SURFACES

    objects, made, skipped = [], [], []
    for material in MATERIALS:
        ids = states.get(fnv1(material))
        if not ids:
            continue
        kind, nb = bank.get(ids[0])
        if kind == RANSEQ:
            heads = [ids[0]]
        elif kind == LAYER:
            heads = children(nb, bank, (RANSEQ,))
        else:
            skipped.append(material)
            continue
        for level, offset in LEVELS:
            name = f"BG3A_Footstep_{material}_{level}"
            targets = []
            for li, head in enumerate(heads):
                tree = subtree(bank, head)
                leaves = [o for o in tree if bank.objs[o][0] == SOUND]
                if all(struct.unpack_from("<I", bank.objs[o][1], 13)[0] == 0 for o in leaves):
                    continue
                tag = f"{name}_{li}"
                mapping = {o: fnv1(f"{tag}_{i}") for i, o in enumerate(tree)}
                volume = path_volume(bank, head) + offset
                for o in tree:
                    kind, ob = bank.objs[o]
                    if o == head:
                        ob = with_volume(kind, ob, volume, bus)
                    if kind == SOUND:
                        ob = streamed(ob)
                    objects.append(obj(kind, remap(ob, mapping)))
                targets.append(mapping[head])
            if not targets:
                skipped.append(material)
                break
            actions = []
            for ti, target in enumerate(targets):
                aid = fnv1(f"{name}_play_{ti}")
                objects.append(obj(ACTION, remap(play[1], {play[0]: aid, struct.unpack_from("<I", play[1], 6)[0]: target, bank.id: fnv1(BANK)})))
                actions.append(aid)
            objects.append(obj(EVENT, struct.pack("<I", fnv1(name)) + bytes([len(actions)]) + b"".join(struct.pack("<I", a) for a in actions)))
            made.append(name)
    header = bytearray(bank.header)
    struct.pack_into("<I", header, 12, fnv1(BANK))
    hirc = struct.pack("<I", len(objects)) + b"".join(objects)
    return bytes(header) + b"HIRC" + struct.pack("<I", len(hirc)) + hirc, made, sorted(set(skipped)), bus


def divine(*args):
    out = subprocess.run([DIVINE, "-g", "bg3", "-l", "warn", *args], capture_output=True, text=True)
    return out.returncode, (out.stdout + out.stderr).strip()


def to_lsf(lsx):
    lsf = lsx[:-4] + ".lsf"
    divine("-a", "convert-resource", "-s", lsx, "-d", lsf, "-i", "lsx", "-o", "lsf")
    if not os.path.exists(lsf):
        fail(f"Divine could not convert {lsx}")
    os.remove(lsx)


def main():
    game = sys.argv[1] if len(sys.argv) > 1 else r"C:\Program Files (x86)\Steam\steamapps\common\Baldurs Gate 3\Data"
    if not os.path.exists(DIVINE):
        fail(f"no Divine at {DIVINE}")
    os.makedirs(OUT, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        src = os.path.join(tmp, "MOVEMENT.bnk")
        divine("-a", "extract-single-file", "-s", os.path.join(game, "SharedSoundBanks.pak"),
               "-f", "Public/Shared/Assets/Sound/MOVEMENT.bnk", "-d", src)
        if not os.path.exists(src):
            fail("could not extract MOVEMENT.bnk from SharedSoundBanks.pak")
        data, made, skipped, bus = build(open(src, "rb").read())
    with open(os.path.join(OUT, BANK + ".bnk"), "wb") as f:
        f.write(data)
    # The bank's registration: the game finds it by this MapKey, and Ext.Audio.LoadBank loads it
    # (the hazard prototype's, 2026-11-30: registered alone, the game does not load it itself).
    banks = os.path.join(OUT, "SoundBanks.lsx")
    with open(banks, "w", encoding="utf-8") as f:
        f.write(f'''<?xml version="1.0" encoding="utf-8"?>
<save>
	<version major="1" minor="0" revision="0" build="1" lslib_meta="v1,bswap_guids" />
	<region id="SoundBanks">
		<node id="SoundBanks">
			<children>
				<node id="Bank">
					<attribute id="Localized" type="bool" value="False" />
					<attribute id="MapKey" type="FixedString" value="{BANK}" />
				</node>
			</children>
		</node>
	</region>
</save>
''')
    to_lsf(banks)
    # Registered alone, LoadBank refused it (2026-12-09: loaded false, every post false). The
    # hazard prototype's bank, which loads, also has these two, as Larian's own banks do: the
    # bank as a gameplay bank, and a Sound resource per event naming the bank's file.
    gameplay = os.path.join(OUT, "GameplaySoundBanks.lsx")
    with open(gameplay, "w", encoding="utf-8") as f:
        f.write(f'''<?xml version="1.0" encoding="utf-8"?>
<save>
	<version major="1" minor="0" revision="0" build="1" lslib_meta="v1,bswap_guids" />
	<region id="Sound">
		<node id="Sound">
			<children>
				<node id="SoundBanks">
					<children>
						<node id="SoundBank">
							<attribute id="Bank" type="LSString" value="{BANK}" />
							<attribute id="Preload" type="int8" value="1" />
						</node>
					</children>
				</node>
			</children>
		</node>
	</region>
</save>
''')
    to_lsf(gameplay)
    resources = os.path.join(RESOURCES, "_merged.lsx")
    os.makedirs(RESOURCES, exist_ok=True)
    nodes = []
    for name in made:
        nodes.append(f'''				<node id="Resource">
					<attribute id="DisplayName" type="LSString" value="" />
					<attribute id="Duration" type="float" value="-1" />
					<attribute id="GMSoundCategory" type="int8" value="0" />
					<attribute id="GMSubSection" type="LSString" value="" />
					<attribute id="ID" type="FixedString" value="{uuid.uuid5(NS, "resource:" + name)}" />
					<attribute id="Internal" type="bool" value="True" />
					<attribute id="Localized" type="bool" value="False" />
					<attribute id="MaxDistance" type="float" value="30" />
					<attribute id="Name" type="LSString" value="{name}" />
					<attribute id="Preload" type="bool" value="False" />
					<attribute id="SoundBank" type="FixedString" value="{BANK}" />
					<attribute id="SoundCategory" type="int8" value="0" />
					<attribute id="SoundCodec" type="int8" value="7" />
					<attribute id="SoundEvent" type="FixedString" value="{name}" />
					<attribute id="SoundEventID" type="uint32" value="{fnv1(name)}" />
					<attribute id="SoundEventUUID" type="guid" value="{uuid.uuid5(NS, "event:" + name)}" />
					<attribute id="SourceFile" type="LSString" value="Public/BG3Access/Assets/Sound/{BANK}.bnk" />
				</node>''')
    with open(resources, "w", encoding="utf-8") as f:
        f.write('''<?xml version="1.0" encoding="utf-8"?>
<save>
	<version major="4" minor="0" revision="9" build="0" lslib_meta="v1,bswap_guids,lsf_adjacency" />
	<region id="SoundBank">
		<node id="SoundBank">
			<children>
''' + "\n".join(nodes) + '''
			</children>
		</node>
	</region>
</save>
''')
    to_lsf(resources)
    print(f"wrote {BANK}.bnk: {len(data)} bytes, {len(made)} events, bus {bus}")
    print("no event (only an empty recording, or not a step container):", ", ".join(skipped))


if __name__ == "__main__":
    main()
