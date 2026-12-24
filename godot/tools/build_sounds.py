#!/usr/bin/env python3
"""효과음(WAV)과 배경음악(OGG)을 합성해 godot/assets/audio에 만든다.

모든 소리는 이 파일의 음표에서 나온다(외부 음원 없음). 표준 라이브러리와 ffmpeg만 쓴다.
효과음 음높이는 index.html의 sfx 정의를 따르고, 원본에 없던 소리는 같은 방식으로 추가했다.

실행: python3 godot/tools/build_sounds.py
"""
import array
import math
import os
import random
import subprocess
import wave

RATE = 22050
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "audio")

# 이름: [(주파수, 길이, 파형, 크기, 시작), ...]
SFX = {
    "select": [(660, .045, "square", .5, 0)],
    "hit": [(220, .06, "saw", .8, 0), (130, .08, "square", .7, .03)],
    "super": [(520, .05, "square", .7, 0), (780, .09, "square", .7, .04), (110, .12, "noise", .5, 0)],
    "hurt": [(160, .07, "saw", .7, 0), (95, .10, "square", .6, .03)],
    "heal": [(523, .09, "tri", .9, 0), (659, .09, "tri", .9, .08), (784, .16, "tri", .9, .16)],
    "catch": [(523, .08, "square", .6, 0), (659, .08, "square", .6, .09), (1046, .22, "square", .6, .18)],
    "resist": [(330, .07, "square", .5, 0), (220, .12, "square", .5, .08)],
    "encounter": [(440, .05, "square", .6, 0), (587, .05, "square", .6, .06), (740, .13, "square", .6, .12)],
    "alarm": [(880, .10, "saw", .6, 0), (520, .10, "saw", .6, .12), (880, .14, "saw", .6, .24)],
    "win": [(523, .08, "square", .6, 0), (659, .08, "square", .6, .09), (784, .08, "square", .6, .18), (1046, .26, "square", .6, .27)],
    "lose": [(392, .14, "square", .5, 0), (330, .14, "square", .5, .15), (262, .32, "square", .5, .30)],
    "levelup": [(523, .07, "square", .5, 0), (659, .07, "square", .5, .07), (784, .07, "square", .5, .14),
                (1046, .10, "square", .5, .21), (1318, .28, "tri", .8, .31)],
    "evolve": [(f, .10, "tri", .8, i * .08) for i, f in enumerate([392, 494, 587, 784, 988, 1175])]
              + [(1568, .45, "tri", .8, .48), (784, .45, "square", .3, .48)],
    "craft": [(1200, .04, "noise", .6, 0), (880, .06, "tri", .8, 0), (1200, .04, "noise", .6, .16),
              (880, .06, "tri", .8, .16), (1318, .25, "tri", .8, .32)],
    "coin": [(988, .05, "square", .5, 0), (1318, .18, "square", .5, .05)],
    "ult": [(110, .50, "saw", .6, 0), (165, .45, "saw", .5, .05), (60, .55, "noise", .8, .08), (880, .30, "square", .4, .10)],
}


def osc(kind, phase, rng, duty=.5):
    p = phase % 1.0
    if kind == "square":
        return 1.0 if p < duty else -1.0
    if kind == "saw":
        return 2.0 * p - 1.0
    if kind == "tri":
        return 4.0 * abs(p - .5) - 1.0
    return rng.uniform(-1, 1)


def add(buf, start, freq, dur, kind, vol, decay=5.0, duty=.5, wrap=False):
    """지수 감쇠 음 하나를 섞는다. wrap이면 끝을 넘은 여운을 앞으로 돌려 반복이 끊기지 않게 한다."""
    rng = random.Random(int(freq * 7 + start * 1000))
    n0, n = int(start * RATE), int(dur * RATE)
    for i in range(n):
        j = n0 + i
        if j >= len(buf):
            if not wrap:
                break
            j -= len(buf)
        t = i / n
        env = min(1.0, i / 60.0) * math.exp(-decay * t) * min(1.0, (n - i) / 60.0)
        buf[j] += osc(kind, freq * i / RATE, rng, duty) * vol * env


def write_wav(path, buf, peak):
    top = max(abs(v) for v in buf)
    data = array.array("h", (int(v / top * peak * 32767) for v in buf))
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(data.tobytes())


NAMES = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def hz(note):
    semi = NAMES[note[0]] + (1 if "#" in note else 0) + 12 * (int(note[-1]) + 1)
    return 440.0 * 2 ** ((semi - 69) / 12)


CHORDS = {"C": "C E G", "G": "G B D", "Am": "A C E", "F": "F A C", "Em": "E G B", "Dm": "D F A", "E": "E G# B"}

# 멜로디는 8분음표 8개가 한 마디. '-'는 앞 음 유지, '.'은 쉼표.
MUSIC = {
    "field": dict(bpm=108, lead="square", duty=.25, lead_vol=.20, drums=False,
        chords="C G Am F C G F G Am Em F C Dm G C G".split(),
        melody="""E5 - G5 - C6 - B5 G5 | D5 - G5 - B5 - A5 G5 | C5 - E5 - A5 - G5 E5 | F5 - A5 - G5 F5 E5 D5
                  E5 - G5 - C6 - D6 B5 | G5 - B5 - D6 - B5 G5 | A5 - G5 F5 A5 - C6 - | B5 - - - G5 - . .
                  A5 - C6 - E6 - D6 C6 | B5 - G5 - E5 - G5 - | A5 - F5 - C6 - A5 F5 | G5 - - - E5 - . .
                  D5 E5 F5 - A5 - F5 - | G5 - B5 - D6 - B5 - | C6 - - - G5 - E5 - | D5 - - - . . . ."""),
    "garden": dict(bpm=84, lead="tri", duty=.5, lead_vol=.34, drums=False,
        chords="F C Dm Am F C G C".split(),
        melody="""A5 - - C6 - - A5 - | G5 - - E5 - - - . | F5 - - A5 - - F5 - | E5 - - - C5 - . .
                  A5 - - C6 - D6 C6 - | G5 - - C6 - - E5 - | D5 - G5 - B5 - G5 - | C6 - - - - - . ."""),
    "battle": dict(bpm=150, lead="square", duty=.5, lead_vol=.17, drums=True,
        chords="Am Am F G Am Am F E Am C G Dm F G E E".split(),
        melody="""A5 . A5 C6 . A5 E5 G5 | A5 - . E5 G5 A5 . . | F5 . F5 A5 . C6 A5 F5 | G5 - . B5 D6 B5 G5 .
                  A5 . A5 C6 . A5 E5 G5 | A5 - . C6 E6 D6 C6 . | A5 . C6 A5 F5 . A5 C6 | B5 - - G#5 E5 - . .
                  E6 - C6 A5 - C6 E6 - | G5 - C6 - E6 - D6 C6 | D6 - B5 G5 - B5 D6 - | F5 A5 D6 - A5 F5 D5 -
                  A5 C6 F6 - C6 A5 F5 - | B5 D6 G6 - D6 B5 G5 - | E5 G#5 B5 E6 - B5 G#5 - | E5 - - - . . . ."""),
}


def render_music(m):
    step = 60.0 / m["bpm"] / 2.0
    chords = m["chords"]
    buf = array.array("d", bytes(8 * int(round(len(chords) * 8 * step * RATE))))
    notes = m["melody"].replace("|", " ").split()
    assert len(notes) == len(chords) * 8, (len(notes), len(chords) * 8)
    for i, note in enumerate(notes):
        if note in "-.":
            continue
        hold = 1
        while i + hold < len(notes) and notes[i + hold] == "-":
            hold += 1
        add(buf, i * step, hz(note), step * hold * 1.15, m["lead"], m["lead_vol"], 2.2, m["duty"], True)
    for bar, name in enumerate(chords):
        tones = CHORDS[name].split()
        at = bar * 8 * step
        for k in ([0, 3, 4, 6] if m["drums"] else [0, 4]):
            add(buf, at + k * step, hz(tones[0] + "2"), step * (1.4 if m["drums"] else 3.6), "tri", .42, 1.6, wrap=True)
        for k in range(8):
            add(buf, at + k * step, hz(tones[[0, 1, 2, 1][k % 4]] + "4"), step * 1.1, "tri", .13, 3.0, wrap=True)
            if m["drums"]:
                add(buf, at + k * step, 8000, .03, "noise", .06, 6.0)
        if m["drums"]:
            for k in (0, 4):
                add(buf, at + k * step, 62, .11, "tri", .55, 6.0)
            for k in (2, 6):
                add(buf, at + k * step, 900, .09, "noise", .20, 6.0)
    return buf


def main():
    os.makedirs(OUT, exist_ok=True)
    for name, notes in SFX.items():
        buf = array.array("d", bytes(8 * int((max(n[4] + n[1] for n in notes) + .02) * RATE)))
        for freq, dur, kind, vol, start in notes:
            add(buf, start, freq, dur, kind, vol)
        write_wav(os.path.join(OUT, name + ".wav"), buf, .5)
    for name, m in MUSIC.items():
        tmp = os.path.join(OUT, name + ".tmp.wav")
        write_wav(tmp, render_music(m), .6)
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", tmp, "-ac", "2", "-c:a", "vorbis", "-strict", "-2",
                        "-q:a", "4", os.path.join(OUT, "bgm_" + name + ".ogg")], check=True)
        os.remove(tmp)


if __name__ == "__main__":
    main()
