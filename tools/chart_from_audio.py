"""Analyzes an audio file's MAIN MELODY (horns/sax/vocals/lead in 200-2000 Hz)
and generates a Beat Saber v2 OneSaber chart whose timing AND Up/Down/Left/Right
motion follow the actual tune contour instead of just background drum beats.

Usage:
    python tools/chart_from_audio.py <audio_path> <out_folder> --title "..." --artist "..." [--mode melody|beats]
"""
import argparse
import json
import math
import os
import shutil
import struct
import subprocess
import tempfile
import wave

FFMPEG = r"C:\Users\taron\AppData\Local\CapCut\Apps\7.0.0.2864\ffmpeg.exe"
UP, DOWN, LEFT, RIGHT, ANY = 0, 1, 2, 3, 8


def decode_to_pcm(audio_path, sr=4410):
    tmp = tempfile.NamedTemporaryFile(suffix=".wav", delete=False)
    tmp.close()
    try:
        # Band-friendly mono decode at 4410 Hz (Nyquist 2205 Hz covers full melody/brass/sax/vocal range)
        subprocess.run(
            [FFMPEG, "-y", "-i", audio_path, "-ac", "1", "-ar", str(sr), "-f", "wav", tmp.name],
            check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
        with wave.open(tmp.name, "rb") as wf:
            n = wf.getnframes()
            samples = struct.unpack(f"<{n}h", wf.readframes(n))
        return sr, [s / 32768.0 for s in samples]
    finally:
        if os.path.exists(tmp.name):
            os.remove(tmp.name)


def analyze_melody(sr, samples):
    """Short-time pitch-bank analysis across 20 musical bins (220 Hz .. 1760 Hz).
    Returns frame_dt, melody_flux, dom_pitch_bin, melody_energy.
    """
    win = 128        # ~29 ms window at 4410 Hz
    hop = 88         # ~20 ms hop (50 frames/sec)
    n_frames = (len(samples) - win) // hop
    # 20 log-spaced musical pitch bins from A3 (220 Hz) to A6 (1760 Hz)
    n_bins = 20
    freqs = [220.0 * (2.0 ** (i * 3.0 / (n_bins - 1))) for i in range(n_bins)]
    # Precompute Hann-windowed cos/sin basis
    hann = [0.5 * (1.0 - math.cos(math.tau * k / (win - 1))) for k in range(win)]
    cos_t = [[math.cos(math.tau * f * k / sr) * hann[k] for k in range(win)] for f in freqs]
    sin_t = [[math.sin(math.tau * f * k / sr) * hann[k] for k in range(win)] for f in freqs]

    prev_mag = [0.0] * n_bins
    prev_dom = -1
    raw_mags = []
    energy = [0.0] * n_frames

    for fi in range(n_frames):
        base = fi * hop
        seg = samples[base:base + win]
        mags = [0.0] * n_bins
        tot_e = 0.0
        for b in range(n_bins):
            ct = cos_t[b]
            st = sin_t[b]
            re = 0.0
            im = 0.0
            for k in range(win):
                v = seg[k]
                re += v * ct[k]
                im += v * st[k]
            m = math.hypot(re, im) / win
            mags[b] = m
            tot_e += m
        raw_mags.append(mags)
        energy[fi] = tot_e / n_bins

    # Lightweight Harmonic-Percussive Separation (HPSS):
    # A 5-frame temporal median per pitch bin keeps sustained harmonic tones (sax/brass/vocals)
    # while rejecting 1-frame broadband drum transients!
    flux = [0.0] * n_frames
    dom_bin = [0] * n_frames
    for fi in range(n_frames):
        lo = max(0, fi - 2)
        hi = min(n_frames, fi + 3)
        harm = [0.0] * n_bins
        best_b = 0
        best_m = -1.0
        f_sum = 0.0
        for b in range(n_bins):
            vals = sorted(raw_mags[k][b] for k in range(lo, hi))
            hm = vals[len(vals) // 2]
            harm[b] = hm
            if hm > best_m:
                best_m = hm
                best_b = b
            diff = hm - prev_mag[b]
            if diff > 0.0:
                f_sum += diff

        pitch_jump = 0.0
        if prev_dom >= 0 and abs(best_b - prev_dom) >= 2 and best_m > 0.008:
            pitch_jump = best_m * 0.95

        flux[fi] = f_sum + pitch_jump
        dom_bin[fi] = best_b
        prev_mag = harm
        prev_dom = best_b

    return hop / sr, flux, dom_bin, energy


def estimate_bpm(flux, frame_dt):
    n = len(flux)
    min_lag = max(1, int(round((60.0 / 160.0) / frame_dt)))
    max_lag = int(round((60.0 / 80.0) / frame_dt))
    best_lag = min_lag
    best_s = -1.0
    for lag in range(min_lag, min(max_lag + 1, n // 2)):
        s = 0.0
        for i in range(n - lag):
            s += flux[i] * flux[i + lag]
        if s > best_s:
            best_s = s
            best_lag = lag
    return round(60.0 / (best_lag * frame_dt), 1)


def pick_melody_notes(frame_dt, flux, dom_bin, energy, dur_s):
    n = len(flux)
    avg_e = sum(energy) / max(1, n)
    win = int(round(0.45 / frame_dt))  # 450 ms local context
    peaks = []
    for i in range(2, n - 2):
        t = i * frame_dt
        if t < 1.2 or t > dur_s - 2.0:
            continue
        if energy[i] < avg_e * 0.25:
            continue
        v = flux[i]
        if v < flux[i - 1] or v < flux[i + 1]:
            continue
        lo = max(0, i - win)
        hi = min(n, i + win)
        local_mean = sum(flux[lo:hi]) / (hi - lo)
        local_max = max(flux[lo:hi])
        thresh = max(local_mean * 1.65, local_max * 0.36, 0.012)
        if v >= thresh:
            peaks.append((t, v, dom_bin[i], energy[i]))

    # Musical spacing: allow crisp melodic phrases (0.26s min during active phrases, 0.38s in quieter parts)
    selected = []
    for t, v, pbin, en in peaks:
        min_gap = 0.28 if en > avg_e * 1.1 else 0.40
        if not selected:
            selected.append((t, v, pbin, en))
        else:
            pt, pv, _, _ = selected[-1]
            if t - pt >= min_gap:
                selected.append((t, v, pbin, en))
            elif v > pv * 1.3 and (len(selected) < 2 or t - selected[-2][0] >= min_gap):
                selected[-1] = (t, v, pbin, en)
    return selected, avg_e


def build_contour_chart(onsets, bpm, avg_e):
    """Maps real melody pitch contour -> block height + cardinal Up/Down/Left/Right slashes."""
    notes = []
    prev_bin = 8
    prev_dir = DOWN
    side_col = 1

    for idx, (t_sec, strength, pbin, en) in enumerate(onsets):
        beat = round(t_sec * (bpm / 60.0), 4)
        dp = pbin - prev_bin

        # Map pitch height to row (0=low, 1=mid, 2=high)
        if pbin <= 5:
            row = 0
        elif pbin <= 12:
            row = 1
        else:
            row = 2

        # Big melodic climax peak -> expressive Dot block
        if idx > 0 and idx % 11 == 0 and en > avg_e * 1.15:
            cut = ANY
            col = 2 if side_col == 1 else 1
            row = 1
        elif dp >= 2 and prev_dir != UP:
            # Melody rises -> slash UP!
            cut = UP
            row = max(1, row)
            col = 2 if side_col == 1 else 1
        elif dp <= -2 and prev_dir != DOWN:
            # Melody drops -> slash DOWN!
            cut = DOWN
            row = min(1, row)
            col = 1 if side_col == 2 else 2
        else:
            # Repeated/stepwise melody note -> alternate Left/Right sweeps so phrases feel varied
            if prev_dir == LEFT:
                cut = RIGHT
                col = 2 if en < avg_e * 1.1 else 3
            elif prev_dir == RIGHT:
                cut = LEFT
                col = 1 if en < avg_e * 1.1 else 0
            elif side_col == 1:
                cut = RIGHT
                col = 2
            else:
                cut = LEFT
                col = 1

        side_col = 2 if col >= 2 else 1
        prev_bin = pbin
        prev_dir = cut
        notes.append({
            "_time": beat,
            "_lineIndex": col,
            "_lineLayer": row,
            "_type": 1,
            "_cutDirection": cut,
        })
    return notes


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("audio_path")
    ap.add_argument("out_folder")
    ap.add_argument("--title", required=True)
    ap.add_argument("--artist", default="Unknown")
    ap.add_argument("--njs", type=float, default=10.5)
    args = ap.parse_args()

    sr, samples = decode_to_pcm(args.audio_path, sr=4410)
    dur_s = len(samples) / sr
    frame_dt, flux, dom_bin, energy = analyze_melody(sr, samples)
    bpm = estimate_bpm(flux, frame_dt)
    onsets, avg_e = pick_melody_notes(frame_dt, flux, dom_bin, energy, dur_s)
    notes = build_contour_chart(onsets, bpm, avg_e)

    os.makedirs(args.out_folder, exist_ok=True)
    ext = os.path.splitext(args.audio_path)[1].lower() or ".mp3"
    audio_name = "song" + ext
    dst_audio = os.path.join(args.out_folder, audio_name)
    if os.path.abspath(args.audio_path) != os.path.abspath(dst_audio):
        shutil.copy2(args.audio_path, dst_audio)

    info = {
        "_version": "2.0.0",
        "_songName": args.title,
        "_songSubName": "Melody Synced One Saber",
        "_songAuthorName": args.artist,
        "_levelAuthorName": "Saber Motion Melody Analyzer",
        "_beatsPerMinute": bpm,
        "_songTimeOffset": 0,
        "_songFilename": audio_name,
        "_difficultyBeatmapSets": [
            {
                "_beatmapCharacteristicName": "OneSaber",
                "_difficultyBeatmaps": [
                    {
                        "_difficulty": "Normal",
                        "_difficultyRank": 3,
                        "_beatmapFilename": "OneSaber.dat",
                        "_noteJumpMovementSpeed": args.njs,
                        "_noteJumpStartBeatOffset": 0,
                    }
                ],
            }
        ],
    }
    with open(os.path.join(args.out_folder, "Info.dat"), "w", encoding="utf-8") as f:
        json.dump(info, f, indent=2)
    with open(os.path.join(args.out_folder, "OneSaber.dat"), "w", encoding="utf-8") as f:
        json.dump({"_version": "2.2.0", "_events": [], "_notes": notes, "_obstacles": []}, f)

    dirs = sorted(set(n["_cutDirection"] for n in notes))
    print(f"Melody-charted '{args.title}': {dur_s:.1f}s, est BPM={bpm}, {len(notes)} melody notes, dirs={dirs} "
          f"(first={onsets[0][0]:.2f}s, last={onsets[-1][0]:.2f}s)")


if __name__ == "__main__":
    main()
