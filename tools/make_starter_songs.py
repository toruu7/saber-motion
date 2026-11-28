"""Generates 3 synthwave starter songs in standard Beat Saber v2 OneSaber format.

Outputs folders under godot/songs/<slug>/ containing:
  - Info.dat      (Beat Saber v2 metadata)
  - OneSaber.dat  (Beat Saber v2 _notes chart)
  - song.wav      (synthesized 22050 Hz 16-bit mono synthwave track)
"""
import array
import json
import math
import os
import random
import wave

RATE = 22050
TAU = math.tau

# Beat Saber cut directions:
# 0=Up, 1=Down, 2=Left, 3=Right, 4=UpLeft, 5=UpRight, 6=DownLeft, 7=DownRight, 8=Any(Dot)
UP, DOWN, LEFT, RIGHT, UP_LEFT, UP_RIGHT, DOWN_LEFT, DOWN_RIGHT, ANY = range(9)


def midi_hz(note):
    return 440.0 * (2.0 ** ((note - 69) / 12.0))


def synth_track(bpm, total_beats, bass_seq, arp_seq, chord_roots, style="pulse"):
    sec_per_beat = 60.0 / bpm
    total_sec = total_beats * sec_per_beat + 1.5
    n_samples = int(total_sec * RATE)
    buf = [0.0] * n_samples
    rng = random.Random(int(bpm * 100))

    # Precompute white noise table for fast percussion
    noise_len = 4096
    noise = [rng.uniform(-1.0, 1.0) for _ in range(noise_len)]

    # 1. Kick + Snare + Hi-hat per 16th/8th step
    for beat in range(total_beats):
        t0 = beat * sec_per_beat
        i0 = int(t0 * RATE)
        # Four-on-the-floor kick
        kick_len = int(0.18 * RATE)
        for k in range(min(kick_len, n_samples - i0)):
            t = k / RATE
            freq = 48.0 + 115.0 * math.exp(-t * 28.0)
            env = math.exp(-t * 14.0)
            buf[i0 + k] += math.sin(TAU * freq * t) * env * 0.52

        # Snare on beats 1 and 3 (0-indexed: odd beats)
        if beat % 2 == 1:
            sn_len = int(0.14 * RATE)
            for k in range(min(sn_len, n_samples - i0)):
                t = k / RATE
                env = math.exp(-t * 22.0)
                body = math.sin(TAU * 195.0 * t) * math.exp(-t * 30.0) * 0.22
                buf[i0 + k] += (noise[k % noise_len] * 0.28 * env + body)

        # Off-beat hi-hat
        ih = int((t0 + 0.5 * sec_per_beat) * RATE)
        hh_len = int(0.055 * RATE)
        for k in range(min(hh_len, n_samples - ih)):
            t = k / RATE
            buf[ih + k] += noise[(k * 3) % noise_len] * math.exp(-t * 65.0) * 0.14

    # 2. Driving 8th-note synth bassline
    step_sec = sec_per_beat * 0.5
    for step in range(total_beats * 2):
        note = bass_seq[step % len(bass_seq)]
        if note <= 0:
            continue
        hz = midi_hz(note)
        i0 = int(step * step_sec * RATE)
        dur = int(step_sec * 0.92 * RATE)
        phase = 0.0
        inc = hz / RATE
        for k in range(min(dur, n_samples - i0)):
            t = k / RATE
            phase = (phase + inc) % 1.0
            saw = 2.0 * phase - 1.0
            sub = math.sin(TAU * hz * 0.5 * t)
            env = min(1.0, t / 0.008) * math.exp(-t * 4.5)
            buf[i0 + k] += (saw * 0.18 + sub * 0.22) * env

    # 3. Pad chords (1 chord every 4 beats)
    for bar in range(total_beats // 4):
        root = chord_roots[bar % len(chord_roots)]
        freqs = [midi_hz(root), midi_hz(root + 3), midi_hz(root + 7)]
        i0 = int(bar * 4 * sec_per_beat * RATE)
        dur = int(4 * sec_per_beat * RATE)
        for k in range(min(dur, n_samples - i0)):
            t = k / RATE
            env = min(1.0, t / 0.12) * min(1.0, (dur - k) / (0.15 * RATE))
            val = 0.0
            for f in freqs:
                val += math.sin(TAU * f * t)
            buf[i0 + k] += val * 0.055 * env

    # 4. Lead arpeggio (16th or 8th notes depending on style)
    subdiv = 4 if style == "runner" else 2
    arp_sec = sec_per_beat / subdiv
    for step in range(total_beats * subdiv):
        if step < 8 * subdiv:
            continue  # 8-beat intro before lead enters
        note = arp_seq[step % len(arp_seq)]
        if note <= 0:
            continue
        hz = midi_hz(note)
        i0 = int(step * arp_sec * RATE)
        dur = int(arp_sec * 0.85 * RATE)
        for k in range(min(dur, n_samples - i0)):
            t = k / RATE
            env = min(1.0, t / 0.006) * math.exp(-t * (9.0 if subdiv == 4 else 6.0))
            sq = 1.0 if math.sin(TAU * hz * t) >= 0.0 else -1.0
            tri = math.sin(TAU * hz * t)
            buf[i0 + k] += (sq * 0.07 + tri * 0.11) * env

    # Soft clip + convert to int16
    pcm = array.array("h", (int(max(-1.0, min(1.0, math.tanh(s * 0.95))) * 32000) for s in buf))
    return pcm


def make_chart_neon_pulse(total_beats):
    # 118 BPM warmup: clean alternating down/up and left/right arcs + dot accents
    notes = []
    # Pattern phrases (beat_offset, col 0..3, row 0..2, cut_dir)
    phrases = [
        [(0, 1, 1, DOWN), (2, 2, 1, UP), (4, 1, 1, LEFT), (6, 2, 1, RIGHT)],
        [(0, 2, 0, DOWN), (1.5, 2, 2, UP), (3, 1, 1, LEFT), (4.5, 2, 1, RIGHT), (6, 1, 1, ANY)],
        [(0, 1, 2, UP), (1, 1, 0, DOWN), (2, 2, 2, UP), (3, 2, 0, DOWN), (4, 0, 1, LEFT), (5.5, 3, 1, RIGHT), (7, 1, 1, ANY)],
        [(0, 2, 1, RIGHT), (1, 1, 1, LEFT), (2, 2, 2, UP), (3, 1, 0, DOWN), (4, 2, 1, DOWN), (5, 1, 2, UP), (6, 2, 1, ANY)],
    ]
    b = 4.0
    p_idx = 0
    while b < total_beats - 4:
        phrase = phrases[p_idx % len(phrases)]
        for off, col, row, d in phrase:
            if b + off < total_beats - 2:
                notes.append({"_time": round(b + off, 3), "_lineIndex": col, "_lineLayer": row, "_type": 1, "_cutDirection": d})
        b += 8.0
        p_idx += 1
    return notes


def make_chart_hyperdrive(total_beats):
    # 134 BPM synthwave: introduces diagonals and flowing figure-8 swings
    notes = []
    phrases = [
        [(0, 1, 1, DOWN_LEFT), (1, 2, 2, UP_RIGHT), (2, 2, 0, DOWN_RIGHT), (3, 1, 2, UP_LEFT),
         (4, 1, 0, DOWN), (5, 2, 2, UP), (6, 3, 1, RIGHT), (7, 0, 1, LEFT)],
        [(0, 2, 1, DOWN), (1, 1, 2, UP), (2, 2, 1, RIGHT), (2.5, 1, 1, LEFT),
         (4, 1, 0, DOWN_LEFT), (5, 2, 2, UP_RIGHT), (6, 2, 1, ANY), (7, 1, 1, ANY)],
        [(0, 0, 0, DOWN_LEFT), (1, 3, 2, UP_RIGHT), (2, 3, 0, DOWN_RIGHT), (3, 0, 2, UP_LEFT),
         (4, 2, 1, DOWN), (4.5, 2, 2, UP), (5.5, 1, 0, DOWN), (6.5, 1, 2, UP)],
    ]
    b = 4.0
    p_idx = 0
    while b < total_beats - 4:
        phrase = phrases[p_idx % len(phrases)]
        for off, col, row, d in phrase:
            if b + off < total_beats - 2:
                notes.append({"_time": round(b + off, 3), "_lineIndex": col, "_lineLayer": row, "_type": 1, "_cutDirection": d})
        b += 8.0
        p_idx += 1
    return notes


def make_chart_void_runner(total_beats):
    # 150 BPM high-energy: fast alternating streams and full 8-direction patterns
    notes = []
    phrases = [
        [(0, 1, 0, DOWN), (0.5, 2, 2, UP), (1, 1, 0, DOWN), (1.5, 2, 2, UP),
         (2, 0, 1, LEFT), (3, 3, 1, RIGHT), (4, 1, 2, UP_LEFT), (5, 2, 0, DOWN_RIGHT),
         (6, 2, 2, UP_RIGHT), (6.5, 1, 0, DOWN_LEFT), (7, 2, 1, ANY)],
        [(0, 2, 1, RIGHT), (0.5, 1, 1, LEFT), (1, 2, 1, RIGHT), (1.5, 1, 1, LEFT),
         (2, 2, 0, DOWN), (3, 1, 2, UP), (4, 3, 2, UP_RIGHT), (4.5, 0, 0, DOWN_LEFT),
         (5.5, 0, 2, UP_LEFT), (6, 3, 0, DOWN_RIGHT), (7, 1, 1, UP)],
    ]
    b = 4.0
    p_idx = 0
    while b < total_beats - 4:
        phrase = phrases[p_idx % len(phrases)]
        for off, col, row, d in phrase:
            if b + off < total_beats - 2:
                notes.append({"_time": round(b + off, 3), "_lineIndex": col, "_lineLayer": row, "_type": 1, "_cutDirection": d})
        b += 8.0
        p_idx += 1
    return notes


def write_song(base_dir, slug, title, artist, bpm, njs, total_beats, pcm, notes):
    folder = os.path.join(base_dir, slug)
    os.makedirs(folder, exist_ok=True)
    wav_path = os.path.join(folder, "song.wav")
    with wave.open(wav_path, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(RATE)
        wf.writeframes(pcm.tobytes())

    info = {
        "_version": "2.0.0",
        "_songName": title,
        "_songSubName": "One Saber",
        "_songAuthorName": artist,
        "_levelAuthorName": "Saber Motion",
        "_beatsPerMinute": bpm,
        "_songTimeOffset": 0,
        "_songFilename": "song.wav",
        "_difficultyBeatmapSets": [
            {
                "_beatmapCharacteristicName": "OneSaber",
                "_difficultyBeatmaps": [
                    {
                        "_difficulty": "Normal",
                        "_difficultyRank": 3,
                        "_beatmapFilename": "OneSaber.dat",
                        "_noteJumpMovementSpeed": njs,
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
    print(f"Generated {slug}: {title} ({bpm} BPM, {len(notes)} notes, {len(pcm)/RATE:.1f}s)")


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    out_dir = os.path.join(root, "godot", "songs")

    write_song(
        out_dir, "01_neon_pulse", "Neon Pulse", "Synth Deck", 118.0, 10.5, 88,
        synth_track(118.0, 88,
                    [33, 33, 45, 33, 36, 36, 48, 36, 41, 41, 53, 41, 38, 38, 50, 40],
                    [57, 60, 64, 67, 64, 60, 69, 64],
                    [57, 60, 53, 55], "pulse"),
        make_chart_neon_pulse(88),
    )
    write_song(
        out_dir, "02_hyperdrive", "Hyperdrive", "Vector Nine", 134.0, 12.5, 116,
        synth_track(134.0, 116,
                    [36, 36, 48, 36, 39, 39, 51, 39, 41, 41, 53, 41, 43, 43, 55, 43],
                    [60, 63, 67, 72, 70, 67, 63, 65],
                    [60, 56, 58, 55], "hyper"),
        make_chart_hyperdrive(116),
    )
    write_song(
        out_dir, "03_void_runner", "Void Runner", "Null Sector", 150.0, 14.5, 140,
        synth_track(150.0, 140,
                    [38, 38, 50, 38, 41, 41, 53, 41, 43, 43, 55, 43, 45, 45, 57, 45],
                    [62, 65, 69, 74, 72, 69, 65, 69, 62, 69, 74, 77, 74, 72, 69, 65],
                    [62, 58, 60, 57], "runner"),
        make_chart_void_runner(140),
    )


if __name__ == "__main__":
    main()
