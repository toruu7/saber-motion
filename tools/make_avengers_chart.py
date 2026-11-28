"""Builds Info.dat and OneSaber.dat for Alan Silvestri - The Avengers (127.25s, 116 BPM)."""
import json
import os

UP, DOWN, LEFT, RIGHT, UP_LEFT, UP_RIGHT, DOWN_LEFT, DOWN_RIGHT, ANY = range(9)

BPM = 116.0
SEC_PER_BEAT = 60.0 / BPM  # ~0.51724s
TOTAL_BEATS = int(124.0 / SEC_PER_BEAT)  # stop 3s before end (~239 beats)

notes = []


def add(beat, col, row, cut):
    if 4.0 <= beat <= TOTAL_BEATS:
        notes.append({
            "_time": round(beat, 3),
            "_lineIndex": col,
            "_lineLayer": row,
            "_type": 1,
            "_cutDirection": cut,
        })


# Section 1 (beats 4..44, ~2s..23s): Quiet atmospheric build — slow, readable 2-beat sweeps & dots
intro_seq = [
    (1, 1, DOWN), (2, 1, UP), (1, 1, LEFT), (2, 1, RIGHT),
    (1, 1, ANY), (2, 1, ANY), (1, 0, DOWN), (2, 2, UP),
]
b = 6.0
idx = 0
while b < 44.0:
    c, r, d = intro_seq[idx % len(intro_seq)]
    add(b, c, r, d)
    b += 2.0
    idx += 1

# Section 2 (beats 44..96, ~23s..50s): Driving strings & percussion — 1-beat alternating flow
ostinato_phrases = [
    [(0, 1, 0, DOWN), (1, 2, 2, UP), (2, 1, 1, LEFT), (3, 2, 1, RIGHT),
     (4, 2, 0, DOWN), (5, 1, 2, UP), (6, 2, 1, ANY), (7, 1, 1, ANY)],
    [(0, 1, 1, DOWN_LEFT), (1, 2, 2, UP_RIGHT), (2, 2, 0, DOWN_RIGHT), (3, 1, 2, UP_LEFT),
     (4, 1, 0, DOWN), (5, 2, 2, UP), (6, 0, 1, LEFT), (7, 3, 1, RIGHT)],
]
b = 44.0
p = 0
while b < 96.0:
    for off, c, r, d in ostinato_phrases[p % len(ostinato_phrases)]:
        if b + off < 96.0:
            add(b + off, c, r, d)
    b += 8.0
    p += 1

# Section 3 (beats 96..160, ~50s..83s): Heroic Avengers brass theme — big sweeping arcs & accents
theme_phrases = [
    [(0, 1, 0, DOWN), (1.5, 2, 2, UP), (2.5, 2, 1, RIGHT), (3.5, 1, 1, LEFT),
     (4, 2, 0, DOWN_RIGHT), (5, 1, 2, UP_LEFT), (6, 2, 1, ANY), (7, 1, 1, UP)],
    [(0, 2, 0, DOWN), (1, 1, 2, UP), (2, 0, 1, LEFT), (3, 3, 1, RIGHT),
     (4, 1, 0, DOWN_LEFT), (5, 2, 2, UP_RIGHT), (6, 1, 1, DOWN), (7, 2, 2, UP)],
    [(0, 1, 1, LEFT), (1, 2, 1, RIGHT), (2, 1, 0, DOWN), (2.5, 2, 2, UP),
     (4, 2, 0, DOWN_RIGHT), (5, 1, 2, UP_LEFT), (6, 2, 1, ANY), (7, 1, 1, ANY)],
]
b = 96.0
p = 0
while b < 160.0:
    for off, c, r, d in theme_phrases[p % len(theme_phrases)]:
        if b + off < 160.0:
            add(b + off, c, r, d)
    b += 8.0
    p += 1

# Section 4 (beats 160..192, ~83s..99s): Bridge & buildup
b = 160.0
idx = 0
while b < 192.0:
    step = 2.0 if b < 176.0 else 1.0
    c, r, d = intro_seq[idx % len(intro_seq)]
    add(b, c, r, d)
    b += step
    idx += 1

# Section 5 (beats 192..236, ~99s..122s): Final heroic climax
climax_phrases = [
    [(0, 1, 0, DOWN), (1, 2, 2, UP), (2, 1, 0, DOWN), (2.5, 2, 2, UP),
     (3.5, 0, 1, LEFT), (4.5, 3, 1, RIGHT), (5.5, 1, 2, UP_LEFT), (6.5, 2, 0, DOWN_RIGHT), (7.5, 2, 1, ANY)],
    [(0, 2, 1, RIGHT), (1, 1, 1, LEFT), (2, 2, 2, UP_RIGHT), (3, 1, 0, DOWN_LEFT),
     (4, 1, 2, UP_LEFT), (5, 2, 0, DOWN_RIGHT), (6, 1, 1, DOWN), (7, 2, 2, UP)],
]
b = 192.0
p = 0
while b < 236.0:
    for off, c, r, d in climax_phrases[p % len(climax_phrases)]:
        if b + off < 236.0:
            add(b + off, c, r, d)
    b += 8.0
    p += 1

# Final dramatic finisher dot
add(237.0, 1, 1, ANY)

folder = r"C:\Users\taron\.gemini\antigravity\scratch\saber-motion\songs\The Avengers"
os.makedirs(folder, exist_ok=True)

info = {
    "_version": "2.0.0",
    "_songName": "The Avengers",
    "_songSubName": "From The Avengers",
    "_songAuthorName": "Alan Silvestri",
    "_levelAuthorName": "Saber Motion",
    "_beatsPerMinute": BPM,
    "_songTimeOffset": 0,
    "_songFilename": "song.mp3",
    "_difficultyBeatmapSets": [
        {
            "_beatmapCharacteristicName": "OneSaber",
            "_difficultyBeatmaps": [
                {
                    "_difficulty": "Normal",
                    "_difficultyRank": 3,
                    "_beatmapFilename": "OneSaber.dat",
                    "_noteJumpMovementSpeed": 10.5,
                    "_noteJumpStartBeatOffset": 0,
                }
            ],
        }
    ],
}

with open(os.path.join(folder, "Info.dat"), "w", encoding="utf-8") as f:
    json.dump(info, f, indent=2)

chart = {"_version": "2.2.0", "_events": [], "_notes": notes, "_obstacles": []}
with open(os.path.join(folder, "OneSaber.dat"), "w", encoding="utf-8") as f:
    json.dump(chart, f)

print(f"Wrote The Avengers chart: {len(notes)} notes, {BPM} BPM")
