#!/usr/bin/env python3
"""머리 장비 도트(등급 4종 × 크기 3종)를 그려 PNG로 저장한다. 표준 라이브러리만 쓴다.

캔버스 48×40, 기준점(24, 30) = 머리에 닿는 앞쪽 가운데. 몬스터가 왼쪽을 보므로 빛은 왼쪽 위에서 온다.
종별 위치와 크기는 data/head_gear.json에 있다.

실행: python3 godot/tools/build_head_gear.py
"""
import math
import os
import struct
import zlib

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "harness", "head")
W, H, CX, CY = 48, 40, 24, 30
WIDTHS = {"s": 20, "m": 24, "l": 29}


def rgb(h):
    return tuple(int(h[i:i + 2], 16) for i in (1, 3, 5))


def ramp(*cols):
    return [rgb(c) for c in cols]


CLOTH = ramp("#4a3524", "#6e5136", "#94714c", "#b8956a", "#d9bd91")
STEEL = ramp("#46515f", "#6b7889", "#93a1b3", "#c0ccd9", "#eef4fa")
GREEN = ramp("#14532d", "#1f7a44", "#2fa35f", "#5fcb87", "#a7efc0")
BLUE = ramp("#1e3a6e", "#2a5fa8", "#3b8ddb", "#7cc0f5", "#d3ecff")
GOLD = ramp("#8a4b0f", "#c27a13", "#eeb021", "#ffd95a", "#fff6c2")
RED = ramp("#7f1027", "#b91c3c", "#ef4468", "#ff8fa5", "#ffe1e7")
PURPLE = ramp("#3b1d72", "#5b31a8", "#8455dd", "#b594f7", "#ece2ff")


class Art:
    def __init__(self):
        self.px = {}

    def dot(self, x, y, c):
        self.px[(int(x), int(y))] = c

    def dome(self, cx, base, rx, ry, cols, seam=False):
        """아래가 살짝 휜 반구."""
        for x in range(math.floor(cx - rx), math.ceil(cx + rx) + 1):
            u = (x - cx) / rx
            if abs(u) > 1:
                continue
            bottom = base + round(2 * (1 - u * u))
            top = base - ry * math.sqrt(1 - u * u)
            for y in range(round(top), bottom + 1):
                v = (base - y) / ry
                lit = 1.9 - 1.5 * u + 1.7 * v
                self.dot(x, y, cols[max(0, min(4, int(lit)))])
                if seam and abs(u + .15 - .1 * v) < .5 / rx:
                    self.dot(x, y, cols[0])

    def band(self, cx, base, rx, h, cols):
        """머리를 두르는 띠(앞쪽 가운데가 아래로 휜다)."""
        for x in range(math.floor(cx - rx), math.ceil(cx + rx) + 1):
            u = (x - cx) / rx
            if abs(u) > 1:
                continue
            bottom = base + round(3 * (1 - u * u))
            for k in range(h):
                tone = 3 - int(1.6 * (u + 1)) + (1 if k == h - 1 else 0) - (1 if k == 0 else 0)
                self.dot(x, bottom - k, cols[max(0, min(4, tone + 1))])

    def gem(self, x, y, cols, big=True):
        r = 2 if big else 1
        for dx in range(-r, r + 1):
            for dy in range(-r, r + 1):
                if abs(dx) + abs(dy) <= r:
                    self.dot(x + dx, y + dy, cols[max(0, min(4, 2 - dx - dy))] if big else cols[3])

    def outline(self, col):
        add = [(x + dx, y + dy) for (x, y) in self.px for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))]
        for p in add:
            self.px.setdefault(p, col)

    def save(self, path):
        rows = b"".join(b"\0" + b"".join(bytes(self.px[(x, y)]) + b"\xff" if (x, y) in self.px else b"\0\0\0\0"
                                          for x in range(W)) for y in range(H))
        def chunk(t, d):
            return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
        with open(path, "wb") as f:
            f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", W, H, 8, 6, 0, 0, 0))
                    + chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b""))


def cap(w):
    """C — 가죽 모자."""
    a = Art()
    a.dome(CX, CY - 3, w / 2 - 1, w * .40, CLOTH, seam=True)
    a.band(CX, CY - 2, w / 2, 3, ramp("#33404f", "#4b5d70", "#64798f", "#8ba0b5", "#b9c9d8"))
    a.outline(rgb("#2a1c12"))
    return a


def ranger(w):
    """B — 깃털 달린 탐험가 모자."""
    a = Art()
    rx = w / 2
    for i in range(int(w * .55)):  # 깃털
        x, y = CX + rx * .45 + i * .55, CY - 6 - i
        for k in range(3 if 1 < i < w * .5 else 1):
            a.dot(x + k, y, [rgb("#ffffff"), rgb("#ffe08a"), rgb("#f59e0b")][k])
    a.dome(CX + 1, CY - 4, rx * .72, w * .36, GREEN)
    a.band(CX + 1, CY - 5, rx * .74, 2, ramp("#5b3410", "#7c4a18", "#a4682a", "#c98d48", "#e5b87c"))
    for x in range(math.floor(CX - rx - 2), math.ceil(CX + rx) + 1):  # 챙
        u = (x - CX + 1) / (rx + 1.5)
        if abs(u) <= 1:
            t = math.sqrt(1 - u * u)
            for y in range(round(CY - 2 - t), round(CY - 1 + 2.4 * t) + 1):
                a.dot(x, y, GREEN[max(0, min(4, 3 - int(1.4 * (u + 1)) - (1 if y > CY else 0)))])
    a.outline(rgb("#0b2e1a"))
    return a


def helm(w):
    """A — 푸른 기사 투구."""
    a = Art()
    rx = w / 2
    for i in range(int(w * .62)):  # 장식 술
        t = i / (w * .62)
        x = CX - rx * .1 + i * .95
        y = CY - 3 - w * .47 - 3.5 * math.sin(t * math.pi) + 7 * t * t
        for k in range(4 if t < .8 else 2):
            a.dot(x, y + k, PURPLE[max(0, 4 - k - (1 if t > .5 else 0))])
    a.dome(CX, CY - 3, rx - .5, w * .44, BLUE)
    for y in range(round(CY - 3 - w * .42), CY - 1):  # 가운데 능선
        a.dot(CX - 3, y, STEEL[4])
        a.dot(CX - 2, y, STEEL[2])
    a.band(CX, CY - 2, rx + .5, 4, STEEL)
    a.gem(CX - 3, CY - 1, PURPLE)
    a.outline(rgb("#101f3d"))
    return a


def crown(w):
    """S — 보석 왕관."""
    a = Art()
    rx = w / 2
    peaks = 5
    for x in range(math.floor(CX - rx), math.ceil(CX + rx) + 1):
        u = (x - CX) / rx
        if abs(u) > 1:
            continue
        saw = abs(((u + 1) / 2 * peaks) % 1 - .5) * 2      # 뾰족한 끝은 0, 골은 1
        height = w * .40 * (1 - .75 * saw) + 2
        bottom = CY - 2 + round(3 * (1 - u * u))
        for k in range(round(height)):
            a.dot(x, bottom - 3 - k, GOLD[max(0, min(4, 3 - int(1.5 * (u + 1)) + (1 if k > height * .5 else 0)))])
    for i in range(peaks):
        u = (i + .5) / peaks * 2 - 1
        a.gem(CX + u * rx, CY - 2 + 3 * (1 - u * u) - 5 - w * .40, RED if i % 2 == 0 else BLUE, False)
    a.band(CX, CY - 2, rx + .5, 4, GOLD)
    a.gem(CX - 1, CY - 1, RED)
    a.gem(CX - rx * .62, CY - 2, BLUE, False)
    a.gem(CX + rx * .58, CY - 2, BLUE, False)
    a.outline(rgb("#5a2c06"))
    return a


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    for grade, draw in {"C": cap, "B": ranger, "A": helm, "S": crown}.items():
        for size, w in WIDTHS.items():
            draw(w).save(os.path.join(OUT, f"{grade}_{size}.png"))
