# Mouths for voice lines without lip sync

**Question.** Which voiced lines have no lip-sync clip, and what gives them a mouth that fits?

**Answer.** 543 of the 19,767 voiced lines of S1 and 79 of the 9,473 of S2 lack one. Many share a recording, and most of
the rest belong to PAMA, the narrator and jukeboxes, who have no face to move. 138 recordings are left with a speaker who
has a face and with words. Olivia's line in Ep102 is one of them (Q-ep102-olivia-repeater-line-no-lipsync).

The game's own clip has only the names of the mouth's shapes with their times. `make_mouths.py` makes such a list from the
words and the voice. It was measured on 200 lines of each season that have a clip of their own. "Opens and closes" is the
correlation of how far the mouth is open over time.

| Mouth | S1 opens and closes | S1 same shape | S2 opens and closes | S2 same shape |
|---|---|---|---|---|
| Made from words and voice | 0.59 | 54 % | 0.49 | 39 % |
| Borrowed from the line that fits best by loudness | 0.30 | 32 % | 0.29 | 23 % |

133 lines get a mouth. Five are left out: two crowds that chant, one whose voice lacks half of its text and two whose
sounds do not fit the voice.

**Docs.** `docs/modding.md` "Mouths", the quirk page and `mods/fixes/mouths.yml`, which the script writes.

**Run.** Python 3 with numpy, ffmpeg and zstd, about three minutes:

```sh
python3 research/2026-12-29/mouths/make_mouths.py $MCSM_DATA/converted/game mods/fixes/mouths.yml
```

`words.txt` has the sounds of the 533 words in these lines, written by hand in the letters of the ARPAbet. A line with
another word is skipped.
