#!/usr/bin/env python3
"""Makes mods/fixes/mouths.yml: the mouth's shapes for voice lines without any.

  make_mouths.py <game folder> [<mouths.yml>]

Needs numpy, ffmpeg and zstd. <game folder> is converted/game. The words of a
line come from its language file and their sounds from words.txt beside this
script. A hidden Markov model puts the sounds on the voice. It learns how each
sound looks in six bands of loudness from the lines that have a mouth, and
from the same lines which shape goes with a sound. Without <mouths.yml> it
only prints how well made mouths match the shipped ones, beside the mouths of
other lines that fit best by loudness.
"""

import glob
import json
import os
import random
import re
import struct
import subprocess
import sys
import textwrap
import zipfile
import zlib
from concurrent.futures import ThreadPoolExecutor

import numpy as np

HZ = 60
SHAPE = "adabdb16901a7989"  # Speaker - Mouth Shape
# How far each shape opens the mouth, for the comparison.
OPEN = {
    "Default": 0, "MM": 0, "FV": 0.1, "SS": 0.25, "NN": 0.25, "SH": 0.3, "TH": 0.3,
    "U": 0.3, "EE": 0.35, "LL": 0.4, "I": 0.5, "AH": 0.6, "O": 0.7, "AA": 1.0,
}
# The sounds whose shape is given, the first and second half where they differ.
GIVEN = {
    "s1": "F:FV V:FV AO:O TH:EE DH:EE B:MM P:MM M:MM CH:SH ZH:SH D:EE N:EE L:LL NG:EE Y:EE",
    "s2": "F:FV V:FV AO:O TH:TH DH:TH B:MM P:MM M:MM CH:SH ZH:SH N:NN D:NN T:NN L:LL NG:NN "
    "Y:EE ER:AH R:AH AW:AA/O AY:AA/I OY:O/I HH:AH UH:U",
}
# The shipped mouths are ahead of the voice by these frames.
AHEAD = {"s1": 2, "s2": 1}
# No face or no words of its own: a computer, the narrator, crowds that chant
# and a line whose voice lacks the half of its text.
NO_SPEAKER = {"PAMA", "NARRATOR"}
NO_LINE = {367428303, 367428304, 367452598}

HERE = os.path.dirname(os.path.abspath(__file__))
WORDS = {}
for row in open(os.path.join(HERE, "words.txt")):
    word, *sounds = row.split()
    WORDS[word] = sounds
SOUNDS = ["-"] + sorted({s for w in WORDS.values() for s in w})
INDEX = {s: i for i, s in enumerate(SOUNDS)}


def unpack(file, info):
    file.seek(info.header_offset)
    head = file.read(30)
    name, extra = struct.unpack("<HH", head[26:30])
    file.seek(info.header_offset + 30 + name + extra)
    data = file.read(info.compress_size)
    if info.compress_type == 93:
        return subprocess.run(["zstd", "-dcq"], input=data, capture_output=True, check=True).stdout
    return zlib.decompress(data, -15) if info.compress_type == 8 else data


def bands(mp3):
    """The voice's length and its loudness in six bands, HZ times a second."""
    raw = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", "pipe:0", "-ac", "1", "-ar", "16000", "-f", "s16le", "pipe:1"],
        input=mp3, capture_output=True, check=True,
    ).stdout
    x = np.frombuffer(raw, "<i2").astype(np.float32) / 32768
    hop, w = 16000 // HZ, 512
    n = len(x) // hop + 1
    x = np.concatenate([np.zeros(w // 2), x, np.zeros(w)])
    freq, window = np.fft.rfftfreq(w, 1 / 16000), np.hanning(w)
    edges = [(0, 9e9), (80, 400), (400, 1000), (1000, 2500), (2500, 4000), (4000, 9e9)]
    out = np.zeros((n, 6), np.float32)
    for i in range(n):
        p = np.abs(np.fft.rfft(x[i * hop : i * hop + w] * window)) ** 2 / w
        out[i] = [p[(freq >= a) & (freq < b)].sum() for a, b in edges]
    return len(raw) / 2 / 16000, np.log10(out + 1e-9)


def plain(text):
    return re.sub(r"\[.*?\]|\{.*?\}|\(.*?\)|<.*?>", "", text or "").replace("\u2019", "'")


def spoken(text):
    """The sounds of a text with a pause that may be there around each word."""
    out = [(0, True)]
    for w in re.findall(r"[a-z']+", plain(text).lower()):
        w = w.strip("'")
        if not w:
            continue
        if w not in WORDS:
            return None
        out += [(INDEX[s], False) for s in WORDS[w]] + [(0, True)]
    return out if len(out) > 1 else None


def features(line):
    f = line["bands"]
    x = np.clip(f - np.percentile(f[:, 0], 98), -5, 1)
    d = np.zeros_like(x)
    d[1:-1] = x[2:] - x[:-2]
    return np.concatenate([x, d], 1)


def align(x, sounds, model):
    """The place in [sounds] of each frame, and the fit a frame."""
    mean, inverse, logdet = model
    n, m = len(x), len(sounds)
    ids = np.array([i for i, _ in sounds])
    may = np.array([o for _, o in sounds])
    d = x[:, None, :] - mean[ids][None]
    fit = -0.5 * (d * d * inverse[ids][None]).sum(2) - 0.5 * logdet[ids][None]
    best, back = np.full((n, m), -1e18), np.zeros((n, m), np.int32)
    best[0, :2] = fit[0, :2]
    stay = np.where(may, -0.02, -0.25)
    for t in range(1, n):
        ways = np.full((3, m), -1e18)
        ways[0] = best[t - 1] + stay
        ways[1, 1:] = best[t - 1, :-1] - 1.2
        ways[2, 2:] = np.where(may[1:-1], best[t - 1, :-2] - 1.4, -1e18)
        back[t] = ways.argmax(0)
        best[t] = ways.max(0) + fit[t]
    j = m - 1 if best[-1, -1] >= best[-1, -2] else m - 2
    score, path = best[-1, j], np.zeros(n, np.int32)
    for t in range(n - 1, -1, -1):
        path[t] = j
        j -= back[t, j]
    return path, score / n


def learn(lines, rounds=8):
    xs, ss = [features(l) for l in lines], [spoken(l["text"]) for l in lines]
    mean, var, model = np.zeros((len(SOUNDS), 12)), np.ones((len(SOUNDS), 12)), None
    for _ in range(rounds):
        seen = [[] for _ in SOUNDS]
        for x, s in zip(xs, ss):
            if model is None:  # evenly over the voiced part
                loud = np.where(x[:, 0] > -2.2)[0]
                if len(loud) < 3:
                    continue
                a, b = loud[0], loud[-1]
                real = [k for k, (_, may) in enumerate(s) if not may]
                path = np.full(len(x), len(s) - 1)
                path[:a] = 0
                for t in range(a, b + 1):
                    path[t] = real[min(len(real) - 1, int((t - a) / (b - a + 1) * len(real)))]
            else:
                path, _ = align(x, s, model)
            for t, k in enumerate(path):
                seen[s[k][0]].append(x[t])
        for i, v in enumerate(seen):
            if len(v) > 8:
                mean[i], var[i] = np.mean(v, 0), np.var(v, 0) + 0.05
        model = mean, 1 / var, np.log(var).sum(1)
    return model


def runs(values):
    i = 0
    while i < len(values):
        j = i
        while j < len(values) and values[j] == values[i]:
            j += 1
        yield i, j
        i = j


def sounded(line, model):
    """The sound of each frame and its half of that sound, and the fit."""
    s = spoken(line["text"])
    path, score = align(features(line), s, model)
    half = [0] * len(path)
    for a, b in runs(list(path)):
        for t in range(a, b):
            half[t] = int((t - a) >= (b - a) / 2)
    return [(s[k][0], h) for k, h in zip(path, half)], score


def shapes_at(keys, n, scale=1.0):
    times = np.array([a for a, _ in keys]) * scale
    at = np.searchsorted(times, np.arange(n) / HZ + 1e-6, side="right") - 1
    return [keys[i][1] if i >= 0 else "Default" for i in at]


def shapes_of_sounds(lines, model, season):
    names = list(OPEN)
    count = np.zeros((len(SOUNDS), 2, len(names)))
    for l in lines:
        frames, _ = sounded(l, model)
        for (i, h), shape in zip(frames, shapes_at(l["keys"], len(frames))):
            count[i, h, names.index(shape)] += 1
    out = [[names[count[i, h].argmax()] for h in (0, 1)] for i in range(len(SOUNDS))]
    out[0] = ["Default"] * 2
    for rule in GIVEN[season].split():
        sound, shape = rule.split(":")
        first, _, second = shape.partition("/")
        out[INDEX[sound]] = [first, second or first]
    return out


def mouth(line, model, shapes, season):
    frames, score = sounded(line, model)
    out = [shapes[i][h] for i, h in frames]
    # A shape stays for 50 ms. The lips of an M or an F may be shorter.
    for a, b in list(runs(out)):
        if b - a < 3 and a > 0 and out[a] not in ("MM", "FV"):
            out[a:b] = [out[a - 1]] * (b - a)
    return out[AHEAD[season] :] + ["Default"] * AHEAD[season], score


def alike(made, real):
    a, b = [np.convolve([OPEN[s] for s in x], np.ones(3) / 3, "same") for x in (made, real)]
    a, b = a - a.mean(), b - b.mean()
    size = np.sqrt((a * a).sum() * (b * b).sum())
    return (a * b).sum() / size if size else 0, np.mean([x == y for x, y in zip(made, real)])


def loudness(line, n):
    e = line["bands"][:, 0]
    e = np.clip((e - e.max() + 4) / 4, 0, 1)
    e = np.interp(np.linspace(0, len(e) - 1, n), np.arange(len(e)), e)
    return e - e.mean()


def borrowed(line, others):
    """The mouth of the other line whose loudness fits best."""
    n = len(line["bands"])
    e = loudness(line, n)
    near = [o for o in others if o is not line and abs(o["length"] / line["length"] - 1) < 0.08]
    if not near:
        return None

    def fit(o):
        f = loudness(o, n)
        return (e * f).sum() / (np.sqrt((e * e).sum() * (f * f).sum()) or 1)

    best = max(near, key=fit)
    return shapes_at(best["keys"], n, line["length"] / best["length"])


def read_season(game, season):
    """The lines with a voice of their own, those without a mouth with no keys."""
    texts, voices, clips = {}, {}, {}
    for path in [f"{game}/{season}/{season}.zip", *sorted(glob.glob(f"{game}/ep{season[1]}*/ep*.zip"))]:
        file = open(path, "rb")
        for info in zipfile.ZipFile(path).infolist():
            stem = os.path.basename(info.filename).rsplit(".", 1)[0]
            if info.filename.startswith("audio/voice/"):
                voices.setdefault(stem, (file, info))
            elif info.filename.startswith("animations/") and info.filename.endswith(".json") and stem.isdigit():
                clips.setdefault(stem, (file, info))
            elif "landb" in info.filename:
                for number, r in json.loads(unpack(file, info))["root"]["mLanguageResources"]["$map"]:
                    said = r.get("mResolvedLocalData") or {}
                    if not r["mhAnimation"].get("file") and not r["mhVoiceData"].get("file"):
                        texts.setdefault(number, (said.get("mPrefix"), said.get("mText")))
    lines = {}
    for number, (speaker, text) in texts.items():
        if str(number) in voices and speaker not in NO_SPEAKER and "jukebox" not in (text or "") and spoken(text):
            lines[number] = {"speaker": speaker, "text": text, "keys": None}
    known = [n for n in lines if str(n) in clips]
    random.Random(1).shuffle(known)
    chosen = sorted(set(known[:1700]) | {n for n in lines if str(n) not in clips})
    data = [unpack(*voices[str(n)]) for n in chosen]
    with ThreadPoolExecutor(4) as pool:
        for n, (length, b) in zip(chosen, pool.map(bands, data)):
            lines[n].update(length=length, bands=b)
    for n in chosen:
        if str(n) in clips:
            for v in json.loads(unpack(*clips[str(n)]))["values"]:
                if v["name"] == SHAPE:
                    samples = [(k["mTime"], k["mValue"]) for k in v["value"]["mSamples"]]
                    # A few lines have a smile or a scared mouth in between.
                    lines[n]["keys"] = [(t, x if x in OPEN else "Default") for t, x in samples]
    return {n: lines[n] for n in chosen}


def main():
    game, out = sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else None
    rows, left = [], []
    for season in ("s1", "s2"):
        lines = read_season(game, season)
        good = [
            l for l in lines.values()
            if l["keys"] and len(l["keys"]) > 5 and 0.8 < l["length"] < 7
            and 5 < len(spoken(l["text"])) < len(l["bands"]) * 0.6
        ]
        test, teach = good[:200], good[200:1400]
        model = learn(teach)
        shapes = shapes_of_sounds(teach, model, season)
        for name, make in (
            ("made", lambda l: mouth(l, model, shapes, season)[0]),
            ("of another line", lambda l: borrowed(l, teach)),
        ):
            pairs = [(make(l), shapes_at(l["keys"], len(l["bands"]))) for l in test]
            r = np.mean([alike(a, b) for a, b in pairs if a], 0)
            print(f"{season} mouth {name}: opens and closes with the shipped one {r[0]:.2f}, same shape {r[1]:.2f}")
        for number, l in lines.items():
            if l["keys"]:
                continue
            if len(spoken(l["text"])) > len(l["bands"]) * 0.9 or number in NO_LINE:
                left.append(number)
                continue
            track, score = mouth(l, model, shapes, season)
            if score < -6.2:
                left.append(number)
                continue
            keys = [(a / HZ, track[a]) for a, _ in runs(track)]
            if keys[-1][1] != "Default":
                keys.append((max(keys[-1][0] + 0.05, l["length"] - 0.05), "Default"))
            rows.append((number, l["speaker"], l["length"], keys))
    print(len(rows), "lines get a mouth, left out:", left)
    if not out:
        return
    with open(out, "w") as f:
        f.write(
            '# Mouths for voice lines that the game has none for, in the form of docs/modding.md, "Mouths".\n'
            "# research/2026-12-29/mouths makes them. Q-ep102-olivia-repeater-line-no-lipsync has the check.\n\n"
        )
        for number, speaker, length, keys in sorted(rows):
            text = ", ".join(f"{0 if a == 0 else format(a, '.2f')} {s}" for a, s in keys)
            f.write(f"- line: {number} # {speaker.title()}\n  length: {length:.3f}\n")
            if len(text) <= 100:
                f.write(f"  mouth: {text}\n")
            else:
                f.write("  mouth: >-\n" + "".join(f"    {t}\n" for t in textwrap.wrap(text, 112)))


main()
