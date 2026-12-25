#!/usr/bin/env python3
"""Makes throwaway demo libraries for the guide pictures: prepare.py <lyrics|screens> <library folder>.

Everything here is made up on the spot: synthesized sound, drawn backgrounds, public-domain song titles.
For Screens, open the app on the empty folder once first, so it writes its starting show; this then adds media to it."""
import array, json, math, os, random, struct, sys, uuid, wave, zlib
from multiprocessing import Pool

RATE = 44100
NAMES = ["Intro", "Verse 1", "Chorus", "Verse 2", "Chorus", "Bridge", "Chorus", "Outro"]
LOUD = [0.35, 0.6, 1.0, 0.65, 1.0, 0.75, 1.0, 0.4]
SECTION = 12  # seconds
SONGS = [("Amazing Grace", "G", 72, 98.0), ("Holy, Holy, Holy", "D", 84, 73.4), ("Doxology", "Bb", 66, 116.5)]
STEMS = ["Click", "Guide", "Drums", "Bass", "Keys", "Acoustic", "Electric Guitar", "Vocals"]


def uid():
    return str(uuid.uuid4()).upper()


def stem(job):
    """One stem: a one-bar pattern per section, repeated, at the section's loudness."""
    path, name, bpm, root, seed = job
    rnd = random.Random(seed)
    beat = 60 / bpm
    out = array.array("h")
    for s, loud in enumerate(LOUD):
        if name == "Electric Guitar" and s in (0, 1, 7) or name == "Vocals" and s in (0, 7) or name == "Drums" and s == 0:
            out.extend([0] * int(SECTION * RATE)); continue
        n = int(beat * 4 * RATE)
        bar = array.array("h", bytes(2 * n))
        for i in range(n):
            t = i / RATE; b = t / beat; f = b % 1; e = math.exp(-f * beat * 9)
            if name == "Click": v = math.sin(6283 * t * (1.5 if b < 1 else 1)) * (0.5 if f < 0.05 else 0)
            elif name == "Guide": v = math.sin(1400 * t) * (0.3 if b > 2 and f < 0.3 else 0)
            elif name == "Drums":
                v = math.sin(6.283 * 55 * f * beat) * e if int(b) % 2 == 0 else rnd.uniform(-0.7, 0.7) * e
                v += rnd.uniform(-0.25, 0.25) * math.exp(-((b * 2) % 1) * 12)
            elif name == "Bass": v = math.sin(6.283 * root / 2 * t) * 0.6 * (1 - f * 0.5)
            else:
                k = {"Keys": 0.4, "Acoustic": 0.7, "Electric Guitar": 0.8, "Vocals": 1.0}[name]
                v = sum(math.sin(6.283 * root * m * t) for m in (2, 2.52, 3)) / 3 * k * math.exp(-((b * (1 if name == "Keys" else 2)) % 1) * k)
            bar[i] = int(max(-1, min(1, v * (0.5 if name in ("Click", "Guide") else loud * 0.7))) * 32000)
        need = int(SECTION * RATE)
        whole = array.array("h")
        while len(whole) < need: whole.extend(bar)
        out.extend(whole[:need])
    with wave.open(path, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE); w.writeframes(out.tobytes())


def lyrics(root):
    jobs, songs = [], []
    for n, (title, key, bpm, hz) in enumerate(SONGS):
        folder = os.path.join(root, "Songs", title); os.makedirs(folder, exist_ok=True)
        stems = []
        for i, s in enumerate(STEMS):
            jobs.append((os.path.join(folder, s + ".wav"), s, bpm, hz, n * 10 + i))
            stems.append({"id": uid(), "name": s, "file": s + ".wav", "role": {"Click": "click", "Guide": "guide"}.get(s, "track"),
                          "volume": 1.0, "muted": s == "Electric Guitar", "solo": False, "bus": "in-ears" if i < 2 else "main"})
        song = {"id": uid(), "title": title, "key": key, "bpm": bpm, "folder": title, "stems": stems,
                "sections": [{"id": uid(), "name": s, "start": i * SECTION} for i, s in enumerate(NAMES)],
                "length": float(SECTION * len(NAMES)), "sampleRate": float(RATE), "added": "2026-12-24T12:00:00Z"}
        if n == 0:
            song["triggers"] = [{"id": uid(), "time": i * SECTION / 2 + 0.5, "slide": i - 1} for i in range(2, 14)]
        songs.append(song)
    with Pool() as p: p.map(stem, jobs)
    sid = uid()
    json.dump({"version": 1, "songs": songs, "currentSetID": sid,
               "sets": [{"id": sid, "name": "Sunday", "songIDs": [s["id"] for s in songs], "autoNext": {songs[0]["id"]: True}}],
               "settings": {"screensEnabled": False, "remoteEnabled": False, "midiEnabled": True}},
              open(os.path.join(root, "library.json"), "w"), indent=1)


def png(path, a, b, glow):
    """A soft two-color background with a glow, 960 by 540."""
    w, h, rows = 960, 540, bytearray()
    for y in range(h):
        rows.append(0)
        for x in range(w):
            t = (x / w + y / h) / 2; g = math.exp(-(((x / w - glow[0]) * 1.8) ** 2 + (y / h - glow[1]) ** 2) * 7) * 90
            for i in range(3): rows.append(min(255, int(a[i] + (b[i] - a[i]) * t + g)))
    chunk = lambda k, d: struct.pack(">I", len(d)) + k + d + struct.pack(">I", zlib.crc32(k + d))
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(bytes(rows), 6)) + chunk(b"IEND", b""))


def screens(root):
    show = os.path.join(root, "show.json")
    s = json.load(open(show))
    media = os.path.join(root, "Media"); os.makedirs(media, exist_ok=True)
    looks = {"Blue Sunrise": ((10, 20, 60), (30, 90, 150), (0.5, 0.9)), "Warm Glow": ((60, 20, 20), (150, 80, 30), (0.7, 0.4)),
             "Evergreen": ((8, 40, 35), (30, 100, 70), (0.3, 0.3)), "Violet Dusk": ((35, 12, 60), (110, 50, 120), (0.6, 0.6))}
    refs = []
    for name, (a, b, g) in looks.items():
        p = os.path.join(media, name + ".png"); png(p, a, b, g)
        refs.append({"id": uid(), "path": p, "kind": "image", "loop": False, "muted": False})
    song = os.path.join(media, "Walk-in Music.wav"); stem((song, "Keys", 72, 98.0, 1))
    refs.append({"id": uid(), "path": song, "kind": "audio", "loop": False, "muted": False})
    s["media"] = s.get("media", []) + refs
    json.dump(s, open(show, "w"))
    print("show keys", sorted(s))


if __name__ == "__main__":
    os.makedirs(sys.argv[2], exist_ok=True)
    {"lyrics": lyrics, "screens": screens}[sys.argv[1]](sys.argv[2])
