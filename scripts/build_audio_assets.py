#!/usr/bin/env python3
"""『スライムの王国』BGM（5曲）＆効果音（14種）決定論的シンセサイザー。

外部音楽ソフト不要で Python 標準ライブラリのみを使って、
レトロRPG風の 22050Hz / 16bit mono WAV を assets/audio/ 以下へ生成する。
"""

from __future__ import annotations

import math
from pathlib import Path
import random
import struct
import wave

SR = 22050
ROOT_DIR = Path(__file__).resolve().parent.parent
BGM_DIR = ROOT_DIR / "assets" / "audio" / "bgm"
SFX_DIR = ROOT_DIR / "assets" / "audio" / "sfx"

# 音名 → 周波数（Hz）
NOTE_OFFSETS = {
    "C": -9, "C#": -8, "Db": -8, "D": -7, "D#": -6, "Eb": -6,
    "E": -5, "F": -4, "F#": -3, "Gb": -3, "G": -2, "G#": -1,
    "Ab": -1, "A": 0, "A#": 1, "Bb": 1, "B": 2,
}


def note_freq(name: str) -> float:
    if name in ("R", "-", ""):
        return 0.0
    if len(name) >= 2 and name[1] in ("#", "b"):
        pitch, octave = name[:2], int(name[2:])
    else:
        pitch, octave = name[0], int(name[1:])
    semitones = NOTE_OFFSETS[pitch] + (octave - 4) * 12
    return 440.0 * (2.0 ** (semitones / 12.0))


def osc_wave(phase: float, kind: str, rng: random.Random) -> float:
    p = phase % 1.0
    if kind == "sine":
        return math.sin(p * math.tau)
    if kind == "square":
        return 1.0 if p < 0.5 else -1.0
    if kind == "pulse25":
        return 1.0 if p < 0.25 else -1.0
    if kind == "triangle":
        return 4.0 * p - 1.0 if p < 0.5 else 3.0 - 4.0 * p
    if kind == "saw":
        return 2.0 * p - 1.0
    if kind == "noise":
        return rng.uniform(-1.0, 1.0)
    return 0.0


def adsr(t: float, dur: float, a: float = 0.01, d: float = 0.05, s: float = 0.65, r: float = 0.05) -> float:
    if t < 0 or t > dur:
        return 0.0
    if t < a:
        return t / max(1e-5, a)
    if t < a + d:
        return 1.0 - (1.0 - s) * ((t - a) / max(1e-5, d))
    if t < dur - r:
        return s
    return s * max(0.0, (dur - t) / max(1e-5, r))


def mix_note(
    buf: list[float],
    start_s: float,
    dur_s: float,
    freq: float,
    amp: float,
    kind: str,
    rng: random.Random,
    a: float = 0.01,
    d: float = 0.06,
    s: float = 0.6,
    r: float = 0.04,
    vibrato: float = 0.0,
) -> None:
    if freq <= 0.0 and kind != "noise":
        return
    n_start = int(start_s * SR)
    n_len = int(dur_s * SR)
    buf_len = len(buf)
    phase = 0.0
    for i in range(n_len):
        idx = n_start + i
        if idx < 0 or idx >= buf_len:
            continue
        t = i / SR
        f = freq * (1.0 + vibrato * math.sin(t * 5.5 * math.tau)) if vibrato > 0 else freq
        phase += f / SR if kind != "noise" else 0.0
        env = adsr(t, dur_s, a=a, d=d, s=s, r=r)
        buf[idx] += osc_wave(phase, kind, rng) * amp * env


def mix_sweep(
    buf: list[float],
    start_s: float,
    dur_s: float,
    f0: float,
    f1: float,
    amp: float,
    kind: str,
    rng: random.Random,
) -> None:
    n_start = int(start_s * SR)
    n_len = int(dur_s * SR)
    buf_len = len(buf)
    phase = 0.0
    for i in range(n_len):
        idx = n_start + i
        if idx < 0 or idx >= buf_len:
            continue
        t = i / SR
        u = i / max(1, n_len - 1)
        f = f0 + (f1 - f0) * u
        phase += f / SR if kind != "noise" else 0.0
        env = math.sin(u * math.pi) if u < 0.15 else max(0.0, 1.0 - (u - 0.15) / 0.85)
        buf[idx] += osc_wave(phase, kind, rng) * amp * env


def write_wav(path: Path, samples: list[float], peak: float = 0.82) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    max_abs = max((abs(x) for x in samples), default=1.0)
    gain = peak / max_abs if max_abs > 1e-6 else 1.0
    data = bytearray()
    for x in samples:
        v = max(-1.0, min(1.0, x * gain))
        data += struct.pack("<h", int(v * 32767.0))
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        wf.writeframes(data)


def seq_track(
    buf: list[float],
    notes: list[tuple[str, float]],
    bpm: float,
    amp: float,
    kind: str,
    rng: random.Random,
    a: float = 0.01,
    d: float = 0.05,
    s: float = 0.65,
    r: float = 0.04,
    vibrato: float = 0.0,
) -> None:
    beat = 60.0 / bpm
    t = 0.0
    for name, beats in notes:
        dur = beats * beat
        if name not in ("R", "-"):
            mix_note(buf, t, dur * 0.94, note_freq(name), amp, kind, rng, a=a, d=d, s=s, r=r, vibrato=vibrato)
        t += dur


def add_drums(buf: list[float], total_beats: int, bpm: float, pattern: str, rng: random.Random, amp: float = 0.22) -> None:
    beat = 60.0 / bpm
    for step in range(total_beats * 2):
        ch = pattern[step % len(pattern)]
        t = step * beat * 0.5
        if ch == "K":
            mix_sweep(buf, t, 0.11, 150.0, 42.0, amp * 1.15, "sine", rng)
        elif ch == "S":
            mix_sweep(buf, t, 0.08, 0.0, 0.0, amp * 0.55, "noise", rng)
            mix_sweep(buf, t, 0.06, 220.0, 140.0, amp * 0.4, "triangle", rng)
        elif ch == "H":
            mix_sweep(buf, t, 0.03, 0.0, 0.0, amp * 0.25, "noise", rng)


# ---------------------------------------------------------------------------
# BGM 5曲
# ---------------------------------------------------------------------------

def build_bgm_kingdom() -> list[float]:
    bpm = 112.0
    beats = 32
    buf = [0.0] * int(beats * (60.0 / bpm) * SR)
    rng = random.Random(101)
    melody = [
        ("C5", 1), ("E5", 0.5), ("G5", 0.5), ("A5", 1), ("G5", 1),
        ("F5", 1), ("E5", 0.5), ("D5", 0.5), ("C5", 2),
        ("D5", 1), ("F5", 0.5), ("A5", 0.5), ("G5", 1), ("F5", 1),
        ("E5", 1.5), ("D5", 0.5), ("C5", 2),
        ("E5", 1), ("G5", 0.5), ("C6", 0.5), ("B5", 1), ("A5", 1),
        ("G5", 1), ("F5", 0.5), ("E5", 0.5), ("D5", 2),
        ("F5", 1), ("A5", 0.5), ("G5", 0.5), ("F5", 1), ("E5", 1),
        ("D5", 1), ("G5", 1), ("C5", 2),
    ]
    bass = [
        ("C3", 2), ("G2", 2), ("A2", 2), ("E2", 2),
        ("F2", 2), ("C3", 2), ("G2", 2), ("C3", 2),
        ("C3", 2), ("G2", 2), ("A2", 2), ("E2", 2),
        ("F2", 2), ("G2", 2), ("G2", 2), ("C3", 2),
    ]
    chords = [
        ["C4", "E4", "G4"], ["G3", "B3", "D4"], ["A3", "C4", "E4"], ["E3", "G3", "B3"],
        ["F3", "A3", "C4"], ["C4", "E4", "G4"], ["G3", "B3", "D4"], ["C4", "E4", "G4"],
    ]
    arp = []
    for ch in chords * 2:
        for _ in range(1):
            arp.extend([(ch[0], 0.5), (ch[1], 0.5), (ch[2], 0.5), (ch[1], 0.5)])
    seq_track(buf, melody, bpm, 0.24, "pulse25", rng, vibrato=0.004)
    seq_track(buf, arp, bpm, 0.11, "triangle", rng, a=0.005, d=0.05, s=0.35, r=0.05)
    seq_track(buf, bass, bpm, 0.26, "triangle", rng, a=0.01, s=0.75)
    add_drums(buf, beats, bpm, "K..H..S.K..H..S.", rng, amp=0.14)
    return buf


def build_bgm_meadow() -> list[float]:
    bpm = 132.0
    beats = 32
    buf = [0.0] * int(beats * (60.0 / bpm) * SR)
    rng = random.Random(202)
    melody = [
        ("D5", 0.5), ("F5", 0.5), ("A5", 1), ("G5", 0.5), ("F5", 0.5), ("E5", 1),
        ("D5", 1), ("C5", 0.5), ("D5", 0.5), ("E5", 2),
        ("G5", 0.5), ("A5", 0.5), ("Bb5", 1), ("A5", 0.5), ("G5", 0.5), ("F5", 1),
        ("E5", 1), ("D5", 0.5), ("C5", 0.5), ("D5", 2),
        ("A5", 1), ("G5", 0.5), ("F5", 0.5), ("E5", 1), ("G5", 1),
        ("F5", 1), ("E5", 0.5), ("D5", 0.5), ("C5", 2),
        ("D5", 0.5), ("E5", 0.5), ("F5", 0.5), ("G5", 0.5), ("A5", 1), ("C5", 1),
        ("E5", 1), ("D5", 3),
    ]
    bass = [
        ("D3", 1), ("A2", 1), ("C3", 1), ("G2", 1),
        ("D3", 1), ("A2", 1), ("A2", 1), ("E2", 1),
        ("G2", 1), ("D3", 1), ("F2", 1), ("C3", 1),
        ("E2", 1), ("A2", 1), ("D3", 2),
    ] * 2
    seq_track(buf, melody, bpm, 0.24, "square", rng, a=0.008, d=0.05, s=0.55)
    seq_track(buf, bass, bpm, 0.26, "triangle", rng)
    add_drums(buf, beats, bpm, "K.H.S.H.K.K.S.H.", rng, amp=0.18)
    return buf


def build_bgm_deep() -> list[float]:
    bpm = 104.0
    beats = 32
    buf = [0.0] * int(beats * (60.0 / bpm) * SR)
    rng = random.Random(303)
    melody = [
        ("A4", 1.5), ("C5", 0.5), ("E5", 1), ("D5", 1),
        ("C5", 1.5), ("B4", 0.5), ("A4", 2),
        ("F4", 1), ("A4", 1), ("G4", 1), ("F4", 1),
        ("E4", 2), ("R", 1), ("E4", 1),
        ("A4", 1), ("B4", 0.5), ("C5", 0.5), ("D5", 1), ("F5", 1),
        ("E5", 1.5), ("D5", 0.5), ("C5", 2),
        ("D5", 1), ("F5", 1), ("E5", 1), ("B4", 1),
        ("C5", 1), ("B4", 1), ("A4", 2),
    ]
    arp = []
    for ch in [["A3", "C4", "E4"], ["F3", "A3", "C4"], ["D3", "F3", "A3"], ["E3", "G#3", "B3"]] * 2:
        for _ in range(2):
            arp.extend([(ch[0], 0.5), (ch[1], 0.5), (ch[2], 0.5), (ch[1], 0.5)])
    bass = [("A2", 4), ("F2", 4), ("D2", 4), ("E2", 4)] * 2
    seq_track(buf, melody, bpm, 0.22, "pulse25", rng, a=0.02, vibrato=0.006)
    seq_track(buf, arp, bpm, 0.12, "sine", rng, a=0.01, d=0.08, s=0.35)
    seq_track(buf, bass, bpm, 0.26, "saw", rng, a=0.03, s=0.55)
    add_drums(buf, beats, bpm, "K...H...S...H...", rng, amp=0.14)
    return buf


def build_bgm_dimentia() -> list[float]:
    bpm = 152.0
    beats = 32
    buf = [0.0] * int(beats * (60.0 / bpm) * SR)
    rng = random.Random(404)
    melody = [
        ("E5", 0.5), ("G5", 0.5), ("B5", 0.5), ("A5", 0.5), ("G5", 1), ("F#5", 1),
        ("E5", 0.5), ("D5", 0.5), ("C5", 1), ("B4", 2),
        ("C5", 0.5), ("E5", 0.5), ("G5", 0.5), ("B5", 0.5), ("A5", 1), ("G5", 1),
        ("F#5", 1), ("G5", 0.5), ("F#5", 0.5), ("E5", 2),
        ("B5", 0.5), ("A5", 0.5), ("G5", 0.5), ("F#5", 0.5), ("E5", 1), ("G5", 1),
        ("A5", 1), ("C6", 1), ("B5", 2),
        ("G5", 0.5), ("F#5", 0.5), ("E5", 0.5), ("D#5", 0.5), ("E5", 1), ("B4", 1),
        ("C5", 0.5), ("B4", 0.5), ("A4", 0.5), ("B4", 0.5), ("E5", 2),
    ]
    arp = []
    for ch in [["E3", "G3", "B3"], ["C3", "E3", "G3"], ["D3", "F#3", "A3"], ["B2", "D#3", "F#3"]] * 4:
        arp.extend([(ch[0], 0.25), (ch[1], 0.25), (ch[2], 0.25), (ch[1], 0.25)] * 2)
    bass = [("E2", 1), ("E2", 1), ("E2", 1), ("E2", 1), ("C2", 1), ("C2", 1), ("D2", 1), ("D2", 1)] * 4
    seq_track(buf, melody, bpm, 0.24, "square", rng, a=0.005, d=0.04, s=0.6)
    seq_track(buf, arp, bpm, 0.11, "saw", rng, a=0.003, d=0.04, s=0.35)
    seq_track(buf, bass, bpm, 0.28, "triangle", rng)
    add_drums(buf, beats, bpm, "K.HKS.H.K.HKS.HS", rng, amp=0.22)
    return buf


def build_bgm_game_over() -> list[float]:
    bpm = 96.0
    buf = [0.0] * int(6 * (60.0 / bpm) * SR)
    rng = random.Random(505)
    seq_track(
        buf,
        [("E4", 0.8), ("D#4", 0.8), ("D4", 0.8), ("C4", 2.0)],
        bpm, 0.28, "triangle", rng, a=0.02, s=0.6, r=0.25, vibrato=0.005,
    )
    seq_track(
        buf,
        [("C3", 0.8), ("B2", 0.8), ("Bb2", 0.8), ("A2", 2.0)],
        bpm, 0.20, "sine", rng, a=0.02, s=0.6, r=0.3,
    )
    return buf


# ---------------------------------------------------------------------------
# SFX 14種
# ---------------------------------------------------------------------------

def build_sfx() -> dict[str, list[float]]:
    rng = random.Random(900)
    out: dict[str, list[float]] = {}

    b = [0.0] * int(0.08 * SR)
    mix_sweep(b, 0.0, 0.075, 220, 360, 0.35, "sine", rng)
    out["move"] = b

    b = [0.0] * int(0.14 * SR)
    mix_sweep(b, 0.0, 0.09, 320, 75, 0.45, "square", rng)
    mix_sweep(b, 0.0, 0.11, 0, 0, 0.35, "noise", rng)
    out["attack"] = b

    b = [0.0] * int(0.55 * SR)
    for idx, n in enumerate(["C4", "E4", "G4", "C5"]):
        mix_note(b, idx * 0.06, 0.35, note_freq(n), 0.24, "saw", rng, a=0.01, s=0.7, r=0.12)
    out["skill_royal_order"] = b

    b = [0.0] * int(0.50 * SR)
    mix_sweep(b, 0.0, 0.45, 360, 1480, 0.32, "square", rng)
    mix_sweep(b, 0.05, 0.38, 0, 0, 0.22, "noise", rng)
    out["skill_crown_flare"] = b

    b = [0.0] * int(0.42 * SR)
    for idx, n in enumerate(["C5", "E5", "G5", "B5", "C6"]):
        mix_note(b, idx * 0.055, 0.18, note_freq(n), 0.26, "sine", rng, a=0.01, s=0.45, r=0.08)
    out["skill_heal"] = b

    b = [0.0] * int(0.15 * SR)
    mix_sweep(b, 0.0, 0.13, 180, 62, 0.45, "saw", rng)
    mix_sweep(b, 0.0, 0.09, 0, 0, 0.28, "noise", rng)
    out["damage"] = b

    b = [0.0] * int(0.18 * SR)
    mix_note(b, 0.0, 0.07, note_freq("E5"), 0.32, "square", rng)
    mix_note(b, 0.065, 0.10, note_freq("B5"), 0.32, "square", rng)
    out["pickup"] = b

    b = [0.0] * int(0.18 * SR)
    mix_sweep(b, 0.0, 0.16, 800, 260, 0.26, "triangle", rng)
    mix_sweep(b, 0.0, 0.14, 0, 0, 0.18, "noise", rng)
    out["throw"] = b

    b = [0.0] * int(0.32 * SR)
    for idx, n in enumerate(["G3", "B3", "D4", "G4"]):
        mix_note(b, idx * 0.065, 0.08, note_freq(n), 0.28, "triangle", rng)
    out["stairs"] = b

    b = [0.0] * int(0.55 * SR)
    for idx, (n, d) in enumerate([("C5", 0.09), ("E5", 0.09), ("G5", 0.09), ("C6", 0.26)]):
        mix_note(b, idx * 0.09, d, note_freq(n), 0.30, "square", rng, a=0.005, s=0.7)
    out["recruit"] = b

    b = [0.0] * int(0.60 * SR)
    for idx, n in enumerate(["G4", "C5", "E5", "G5"]):
        mix_note(b, idx * 0.08, 0.28, note_freq(n), 0.24, "pulse25", rng)
    out["quest_complete"] = b

    b = [0.0] * int(0.50 * SR)
    for idx, n in enumerate(["F4", "A4", "C5", "F5"]):
        mix_note(b, idx * 0.075, 0.22, note_freq(n), 0.26, "triangle", rng)
    out["level_up"] = b

    b = [0.0] * int(0.45 * SR)
    mix_sweep(b, 0.0, 0.42, 240, 72, 0.38, "saw", rng)
    out["ally_dead"] = b

    b = [0.0] * int(0.05 * SR)
    mix_note(b, 0.0, 0.04, note_freq("A5"), 0.25, "square", rng)
    out["ui_click"] = b

    return out


def main() -> int:
    bgms = {
        "kingdom": build_bgm_kingdom(),
        "dungeon_meadow": build_bgm_meadow(),
        "dungeon_deep": build_bgm_deep(),
        "dungeon_dimentia": build_bgm_dimentia(),
        "game_over": build_bgm_game_over(),
    }
    for name, samples in bgms.items():
        write_wav(BGM_DIR / f"{name}.wav", samples)
    sfx_map = build_sfx()
    for name, samples in sfx_map.items():
        write_wav(SFX_DIR / f"{name}.wav", samples)
    print(f"DONE: Generated {len(bgms)} BGM WAVs and {len(sfx_map)} SFX WAVs in assets/audio/")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
