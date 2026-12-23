#!/usr/bin/env python3
"""HarnessRig Stage 2 — 종별 개별 장비 오버라이드(96×96 RGBA) 생성기 / 검증기.

HarnessRig(harness_rig.gd)는 슬롯 렌더링 시
    res://assets/harness/{species_id}/{slot}.png  (Stage 2 오버라이드)
    → 없으면 res://assets/harness/common/{slot}.png (Stage 1 공통 레이어)
순으로 텍스처를 고른다. 이 스크립트는 Stage 1 공통 레이어로는 실루엣에
어긋나는 종만 골라 종별 전용 픽셀 아트를 96×96 RGBA PNG로 만든다.

- 색은 Stage 1과 동일한 무채색 4계조 그레이스케일(R==G==B, 알파 0/255만 사용)
    D = 56  (어두운 외곽)    -> 셰이더 dark_color
    M = 130 (본체)          -> 셰이더 main_color
    L = 212 (하이라이트)     -> 셰이더 light_color
    G = 255 (젬 마커)        -> 셰이더 gem_color
- 아트는 '월드 96×96 캔버스 좌표'(몬스터 스프라이트와 같은 좌표계)로 정의하고,
  harness_rig.gd의 앵커 배치식(pos - PIECE_REF, 좌우 한 쌍은 spread + flip_h)을
  역산해 텍스처 픽셀에 기록한다.
- 좌우 한 쌍 슬롯(gloves/legs)은 왼쪽 피스만 월드 좌표로 정의하면
  HarnessRig의 flip_h 미러가 반대쪽 피스를 자동으로 그린다.
- --check: 커밋된 오버라이드 PNG가 (1) 재생성 결과와 일치, (2) 96×96 RGBA,
  (3) R==G==B + {56,130,212,255}만 사용, (4) 앵커 배치 시 0..96 밖 클립 없음,
  (5) 몬스터 실루엣 위에 실제로 얹히는지 검사한다.
- 미리보기 접촉시트(기본: 저장소 밖 /workspace/downloads/harness-stage2-preview.png)는
  Stage 1(공통 레이어) vs Stage 2(오버라이드)를 등급 C/B/A/S로 나란히 합성한다.

사용:
    python3 godot/tools/build_harness_overrides.py
    python3 godot/tools/build_harness_overrides.py --check
    python3 godot/tools/build_harness_overrides.py --no-preview
    python3 godot/tools/build_harness_overrides.py --preview /path/to/preview.png
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

GODOT_DIR = Path(__file__).resolve().parent.parent
REPO_DIR = GODOT_DIR.parent
HARNESS_DIR = GODOT_DIR / "assets" / "harness"
COMMON_DIR = HARNESS_DIR / "common"
ANCHOR_DIR = HARNESS_DIR / "anchors"
SPRITE_DIR = GODOT_DIR / "assets" / "sprites"
SPECIES_PATH = GODOT_DIR / "data" / "species.json"
HARNESS_PATH = GODOT_DIR / "data" / "harness.json"
DEFAULT_PREVIEW = REPO_DIR.parent / "downloads" / "harness-stage2-preview.png"

SIZE = 96
GRAY = {"D": 56, "M": 130, "L": 212, "G": 255}
VALID_TONES = set(GRAY.values())
TRANSPARENT = (0, 0, 0, 0)

SLOT_ORDER = ["head", "body", "gloves", "legs"]
PAIR_SLOTS = {"gloves", "legs"}
# 그리기 순서(아래→위): 몸통 → 다리 → 장갑 → 머리 (index.html drawHarnessOverlay와 동일)
DRAW_ORDER = ["body", "legs", "gloves", "head"]

# harness_rig.gd의 PIECE_REF와 1:1 (피스 상단 중앙, 96×96 캔버스 픽셀)
PIECE_REF = {
    "head": (48.0, 12.0),
    "body": (48.0, 48.0),
    "gloves_left": (15.0, 48.0),
    "gloves_right": (81.0, 48.0),
    "legs_left": (15.0, 78.0),
    "legs_right": (81.0, 78.0),
}

# ---------------------------------------------------------------------------
# Stage 2 오버라이드 아트 정의 — 월드 96×96 좌표(몬스터 스프라이트와 동일).
#
# 각 항목은 (x0, x1, y0, y1, tone) 사각형(양끝 포함) 목록이며, 뒤에 오는
# 사각형이 앞의 것을 덮는다. tone은 D/M/L/G 중 하나.
#   - x0..x1, y0..y1 은 모두 0..95 안에 있어야 한다.
#   - 좌우 한 쌍(gloves/legs)은 왼쪽 피스만 정의한다(반대쪽은 flip_h 미러).
#   - 모든 픽셀은 오버라이드 배치 후 0..96 캔버스 안에 들어와야 클립이 없다.
# ---------------------------------------------------------------------------

# m4 먼지쥐 — legs: Stage 1 공통 레이어는 y=96.2까지 내려가 발끝 1.2px가 잘리고
# 폭도 발(왼발 x15..27, 오른발 x44..55)보다 넓다. 발 크기에 맞춘 13×9 부츠로 교체.
#   left origin = (34.8-14.4-15, 85.2-78) = (5.4, 7.2)   → 미러 축 x=34.3
ART_M4_LEGS: list[tuple[int, int, int, int, str]] = [
    # 부츠 외곽 1px(D) + 본체(M)
    (14, 26, 85, 93, "D"),
    (15, 25, 86, 92, "M"),
    # 커프 하이라이트(L)
    (15, 25, 86, 86, "L"),
    # 왼쪽 발끝(앞코) 하이라이트(L) — 미러되면 오른발 안쪽도 대칭으로 빛난다
    (15, 16, 90, 91, "L"),
    # 커프 아래 어두운 띠(D)로 부츠 목을 구분
    (15, 25, 88, 88, "D"),
    # 밑창
    (15, 25, 92, 92, "M"),
]

# m9 안개부엉이 — gloves: Stage 1 공통 레이어는 왼쪽 피스가 x=-0.6부터 시작해
# 0.6px 잘리고, 접힌 날개 바깥이 아니라 허공에 떠 있다. 날개 안쪽을 감싸는
# 14×12 윙 브레이서로 교체(왼쪽 x16..29, 미러 오른쪽 x54..67).
#   left origin = (42.0-33.6-15, 57.6-48) = (-6.6, 9.6)  → 미러 축 x=41.5
ART_M9_GLOVES: list[tuple[int, int, int, int, str]] = [
    # 커프(위쪽 밝은 띠)
    (19, 26, 58, 58, "D"),
    (18, 27, 59, 60, "D"),
    (19, 26, 59, 60, "L"),
    # 손목/본체
    (18, 27, 61, 61, "D"),
    (19, 26, 61, 61, "M"),
    (19, 26, 62, 66, "D"),
    (20, 25, 62, 66, "M"),
    # 젬(2×2)
    (22, 23, 63, 64, "G"),
    # 아래로 갈수록 날개 곡선을 따라 좁아지는 끝부분
    (20, 26, 67, 67, "D"),
    (21, 25, 67, 67, "M"),
    (20, 25, 68, 68, "D"),
    (21, 24, 68, 68, "M"),
    (21, 24, 69, 69, "D"),
]

# m12 금빛용 — gloves: Stage 1 공통 레이어는 y=38.4에 놓여 날개 위를 가로지른다.
# 앵커를 그대로 두고 텍스처 안에서만 아래로 내려, 좌우 앞발/손목(x24..34 ↔ 미러
# x51..61)에 감기는 11×13 손목 갑옷(건틀릿)으로 교체.
#   left origin = (43.2-34.8-15, 38.4-48) = (-6.6, -9.6) → 미러 축 x=42.7
#   (tex y 최대 95 → 월드 y 최대 85.4: 발끝보다 위 손목에만 그릴 수 있다)
ART_M12_GLOVES: list[tuple[int, int, int, int, str]] = [
    # 커프
    (25, 33, 72, 72, "D"),
    (24, 34, 73, 74, "D"),
    (25, 33, 73, 74, "L"),
    # 손목 밴드
    (24, 34, 75, 75, "D"),
    (25, 33, 75, 75, "M"),
    (25, 33, 76, 83, "D"),
    (26, 32, 76, 83, "M"),
    # 젬(3×2)
    (28, 30, 77, 78, "G"),
    # 손등 장식 띠(L)
    (26, 32, 80, 80, "L"),
    # 밑단
    (25, 33, 84, 84, "D"),
]

# m12 금빛용 — head: Stage 1 공통 머리띠(x5.4..53.4)는 왼쪽 날개 위까지 걸치고
# 이마(x23..53)보다 넓다. 이마에 맞춘 28×5 머리띠 + 중앙의 작은 왕관 장식으로 교체.
#   origin = (29.4-48, 21.6-12) = (-18.6, 9.6)
ART_M12_HEAD: list[tuple[int, int, int, int, str]] = [
    # 작은 왕관 장식(중앙 3단)
    (37, 39, 24, 24, "D"),
    (36, 40, 25, 25, "D"),
    (37, 39, 25, 25, "L"),
    (35, 41, 26, 26, "D"),
    (36, 40, 26, 26, "L"),
    (34, 42, 27, 27, "D"),
    (35, 41, 27, 27, "M"),
    # 머리띠 본체(이마 x24..51, y28..32)
    (25, 50, 28, 28, "D"),
    (24, 51, 29, 30, "D"),
    (25, 50, 29, 30, "L"),
    (24, 51, 31, 31, "D"),
    (25, 50, 31, 31, "M"),
    (36, 40, 31, 31, "G"),
    (25, 50, 32, 32, "D"),
]

OVERRIDES: list[dict] = [
    {
        "species_id": 4,
        "slot": "legs",
        "art": ART_M4_LEGS,
        "note": "m4 먼지쥐 legs — 하단 클립 제거·발에 맞춘 부츠",
    },
    {
        "species_id": 9,
        "slot": "gloves",
        "art": ART_M9_GLOVES,
        "note": "m9 안개부엉이 gloves — 좌측 클립 제거·접힌 날개 브레이서",
    },
    {
        "species_id": 12,
        "slot": "gloves",
        "art": ART_M12_GLOVES,
        "note": "m12 금빛용 gloves — 날개 → 앞발 손목 건틀릿",
    },
    {
        "species_id": 12,
        "slot": "head",
        "art": ART_M12_HEAD,
        "note": "m12 금빛용 head — 이마에 맞춘 머리띠 + 작은 왕관",
    },
]


# ---------------------------------------------------------------------------
# 앵커 · 배치 계산 (harness_rig.gd 와 동일 규칙)
# ---------------------------------------------------------------------------

def load_anchor(species_id: int) -> dict:
    path = ANCHOR_DIR / f"{species_id}.json"
    return json.loads(path.read_text(encoding="utf-8"))


def anchor_slots(species_id: int) -> dict[str, dict]:
    return load_anchor(species_id).get("slots", {})


def _validate_art(rects: list[tuple[int, int, int, int, str]]) -> None:
    """아트 정의가 0..95 범위와 허용 톤만 쓰는지 검사."""
    for x0, x1, y0, y1, tone in rects:
        if tone not in GRAY:
            raise ValueError(f"알 수 없는 톤 {tone!r}")
        if not (0 <= x0 <= x1 < SIZE and 0 <= y0 <= y1 < SIZE):
            raise ValueError(f"아트 좌표가 0..{SIZE - 1} 밖: {(x0, x1, y0, y1)}")


def layer_placement(species_id: int, slot: str) -> list[tuple[float, float, bool]]:
    """오버라이드 텍스처가 그려지는 (origin_x, origin_y, flipped) 목록.

    harness_rig.gd: pos는 앵커(부위 가로 중심, 위쪽 top), 레이어 Sprite2D는
    centered=false라 텍스처 좌상단이 origin. 좌우 한 쌍은 왼쪽(정방향)과
    오른쪽(flip_h 미러) 두 번 그려진다. flip_h는 96×96 텍스처를 제자리에서
    좌우 반전하므로 픽셀 tx는 캔버스 x = 95 - tx 로 매핑된다.
    """
    entry = anchor_slots(species_id)[slot]
    ax, ay = float(entry["pos"][0]), float(entry["pos"][1])
    if slot == "head":
        return [(ax - PIECE_REF["head"][0], ay - PIECE_REF["head"][1], False)]
    if slot == "body":
        return [(ax - PIECE_REF["body"][0], ay - PIECE_REF["body"][1], False)]
    spread = float(entry.get("spread", 0.0))
    ref_l = PIECE_REF[f"{slot}_left"]
    ref_r = PIECE_REF[f"{slot}_right"]
    return [
        (ax - spread - ref_l[0], ay - ref_l[1], False),
        (ax + spread - ref_r[0], ay - ref_r[1], True),
    ]


def build_override_image(species_id: int, slot: str,
                         art: list[tuple[int, int, int, int, str]]) -> Image.Image:
    """월드 좌표 아트 → HarnessRig 배치용 96×96 RGBA 오버라이드 텍스처."""
    _validate_art(art)
    placements = layer_placement(species_id, slot)
    # 첫 배치(왼쪽/단일)의 origin을 기준으로 텍스처 픽셀에 기록한다.
    ox, oy, _ = placements[0]
    img = Image.new("RGBA", (SIZE, SIZE), TRANSPARENT)
    px = img.load()
    for x0, x1, y0, y1, tone in art:
        v = GRAY[tone]
        for wy in range(y0, y1 + 1):
            ty = int(round(wy - oy))
            for wx in range(x0, x1 + 1):
                tx = int(round(wx - ox))
                if not (0 <= tx < SIZE and 0 <= ty < SIZE):
                    raise ValueError(f"m{species_id}/{slot}: 텍스처 좌표 밖 ({tx},{ty}) — 월드 ({wx},{wy})")
                px[tx, ty] = (v, v, v, 255)
    return img


def override_path(species_id: int, slot: str) -> Path:
    return HARNESS_DIR / str(species_id) / f"{slot}.png"


def build_all(out: bool = True) -> dict[tuple[int, str], Path]:
    written: dict[tuple[int, str], Path] = {}
    for spec in OVERRIDES:
        sid, slot = spec["species_id"], spec["slot"]
        img = build_override_image(sid, slot, spec["art"])
        path = override_path(sid, slot)
        if out:
            path.parent.mkdir(parents=True, exist_ok=True)
            img.save(path, format="PNG", optimize=True)
        written[(sid, slot)] = path
    return written


# ---------------------------------------------------------------------------
# 검증
# ---------------------------------------------------------------------------

def _opaque_pixels(img: Image.Image):
    px = img.load()
    for y in range(img.height):
        for x in range(img.width):
            r, g, b, a = px[x, y]
            if a > 0:
                yield x, y, r, g, b, a


def validate_image(species_id: int, slot: str, img: Image.Image) -> list[str]:
    errors: list[str] = []
    if img.size != (SIZE, SIZE):
        errors.append(f"m{species_id}/{slot}: 크기 {img.size} != {(SIZE, SIZE)}")
    if img.mode != "RGBA":
        errors.append(f"m{species_id}/{slot}: 모드 {img.mode} != RGBA")
    for x, y, r, g, b, a in _opaque_pixels(img):
        if a != 255:
            errors.append(f"m{species_id}/{slot}: 반투명 픽셀 ({x},{y}) alpha={a} (0/255만 허용)")
            break
        if not (r == g == b):
            errors.append(f"m{species_id}/{slot}: 무채색 아님 ({x},{y}) = ({r},{g},{b})")
            break
        if r not in VALID_TONES:
            errors.append(f"m{species_id}/{slot}: 허용 밖 톤 ({x},{y}) = {r} (허용 {sorted(VALID_TONES)})")
            break
    return errors


def simulate_placement(species_id: int, slot: str, img: Image.Image):
    """harness_rig.gd 배치를 그대로 재현해 (world_x, world_y) 목록과 클립을 반환."""
    px = img.load()
    placed: list[tuple[int, int]] = []
    clipped: list[tuple[int, int]] = []
    for ox, oy, flipped in layer_placement(species_id, slot):
        for y in range(SIZE):
            for x in range(SIZE):
                if px[x, y][3] == 0:
                    continue
                wx = ox + ((SIZE - 1 - x) if flipped else x)
                wy = oy + y
                ix, iy = int(round(wx)), int(round(wy))
                if 0 <= ix < SIZE and 0 <= iy < SIZE:
                    placed.append((ix, iy))
                else:
                    clipped.append((ix, iy))
    return placed, clipped


def check_overrides() -> int:
    problems: list[str] = []
    expected = {(s["species_id"], s["slot"]): s for s in OVERRIDES}

    # 1) 알 수 없는 오버라이드 파일(드리프트) 탐지
    if HARNESS_DIR.exists():
        for sid_dir in sorted(HARNESS_DIR.iterdir()):
            if not sid_dir.is_dir() or not sid_dir.name.isdigit():
                continue
            for png in sorted(sid_dir.glob("*.png")):
                key = (int(sid_dir.name), png.stem)
                if key not in expected:
                    problems.append(f"알 수 없는 오버라이드 파일: {png.relative_to(GODOT_DIR)}")

    stats: list[str] = []
    for (sid, slot), spec in sorted(expected.items()):
        path = override_path(sid, slot)
        rel = f"godot/assets/harness/{sid}/{slot}.png"
        if not path.exists():
            problems.append(f"누락: {rel}")
            continue
        disk = Image.open(path)
        disk_rgba = disk.convert("RGBA")
        generated = build_override_image(sid, slot, spec["art"])

        # 2) 재현성: 커밋본 == 생성 결과
        if disk_rgba.tobytes() != generated.tobytes():
            problems.append(f"드리프트: {rel} — 생성기 결과와 픽셀이 다릅니다")

        # 3) 96×96 RGBA · 무채색 4계조 검사
        problems.extend(validate_image(sid, slot, disk_rgba))

        # 4) 클립 검사 (배치 후 0..96 밖으로 나가는 픽셀 0개)
        placed, clipped = simulate_placement(sid, slot, disk_rgba)
        if clipped:
            sample = clipped[:3]
            problems.append(f"클립: m{sid}/{slot} — 캔버스 밖 {len(clipped)}픽셀 (예: {sample})")

        # 5) 몬스터 실루엣 위에 실제로 얹히는지(맞춤 품질) 확인
        sprite = Image.open(SPRITE_DIR / f"m{sid}.png").convert("RGBA")
        alpha = sprite.split()[3].load()
        on_sprite = sum(1 for (wx, wy) in placed if alpha[wx, wy] > 0)
        ratio = on_sprite / max(1, len(placed))
        if ratio < 0.60:
            problems.append(f"정렬 의심: m{sid}/{slot} — 오버라이드 픽셀의 {ratio * 100:.1f}%만 실루엣 위")
        stats.append(f"m{sid}/{slot}: {len(placed)}px 배치 · 실루엣 위 {ratio * 100:.1f}% · 클립 {len(clipped)}")

    if problems:
        print("[overrides] FAIL")
        for p in problems:
            print("  - " + p)
        return 1
    print(f"[overrides] OK — 오버라이드 {len(expected)}개가 재현성/96×96 RGBA/4계조/클립/정렬 검사를 통과했습니다.")
    for line in stats:
        print("  · " + line)
    return 0


# ---------------------------------------------------------------------------
# Stage 1 vs Stage 2 접촉시트
# ---------------------------------------------------------------------------

def _hex_to_rgb(hex_color: str) -> tuple[int, int, int]:
    s = hex_color.strip().lstrip("#")
    if len(s) == 3:
        s = "".join(ch * 2 for ch in s)
    return int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16)


def _tint_layer(img: Image.Image, palette: dict) -> Image.Image:
    """그레이스케일 레이어 → 등급 팔레트 (harness_tint.gdshader와 동일 밴드)."""
    out = Image.new("RGBA", img.size, TRANSPARENT)
    src = img.load()
    dst = out.load()
    main_rgb = _hex_to_rgb(palette["main"])
    dark_rgb = _hex_to_rgb(palette["dark"])
    light_rgb = _hex_to_rgb(palette["light"])
    gem_rgb = _hex_to_rgb(palette["gem"])
    for y in range(img.height):
        for x in range(img.width):
            r, g, b, a = src[x, y]
            if a == 0:
                continue
            lum = r / 255.0
            if lum > 0.94:
                rgb = gem_rgb
            elif lum > 0.66:
                rgb = light_rgb
            elif lum > 0.34:
                rgb = main_rgb
            else:
                rgb = dark_rgb
            dst[x, y] = (rgb[0], rgb[1], rgb[2], a)
    return out


def _paste_layer(canvas: Image.Image, piece: Image.Image, x: int, y: int) -> None:
    x0 = max(0, x)
    y0 = max(0, y)
    x1 = min(SIZE, x + piece.width)
    y1 = min(SIZE, y + piece.height)
    if x1 <= x0 or y1 <= y0:
        return
    crop = piece.crop((x0 - x, y0 - y, x1 - x, y1 - y))
    region = canvas.crop((x0, y0, x1, y1))
    canvas.paste(Image.alpha_composite(region, crop), (x0, y0))


def composite_species(species_id: int, layer_img: dict[str, Image.Image],
                      palette: dict, slots: dict[str, dict]) -> Image.Image:
    """스프라이트 위에 4슬롯을 harness_rig.gd와 동일한 배치/미러 규칙으로 합성."""
    sprite = Image.open(SPRITE_DIR / f"m{species_id}.png").convert("RGBA")
    canvas = Image.new("RGBA", (SIZE, SIZE), TRANSPARENT)
    canvas.alpha_composite(sprite)
    for slot in DRAW_ORDER:
        entry = slots.get(slot, {})
        if not entry.get("visible", True):
            continue
        tinted = _tint_layer(layer_img[slot], palette)
        ax, ay = float(entry["pos"][0]), float(entry["pos"][1])
        if slot in PAIR_SLOTS:
            spread = float(entry.get("spread", 0.0))
            ref_l = PIECE_REF[f"{slot}_left"]
            ref_r = PIECE_REF[f"{slot}_right"]
            _paste_layer(canvas, tinted,
                         int(round(ax - spread - ref_l[0])), int(round(ay - ref_l[1])))
            mirrored = tinted.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
            _paste_layer(canvas, mirrored,
                         int(round(ax + spread - ref_r[0])), int(round(ay - ref_r[1])))
        else:
            ref = PIECE_REF[slot]
            _paste_layer(canvas, tinted,
                         int(round(ax - ref[0])), int(round(ay - ref[1])))
    return canvas


def _load_font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    candidates = [
        "/usr/share/fonts/pickle-hwp/NotoSansCJKkr-Regular.ttf",
        "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
        "/usr/share/fonts/truetype/nanum/NanumGothic.ttf",
    ]
    for path in candidates:
        if Path(path).exists():
            try:
                return ImageFont.truetype(path, size=size)
            except OSError:
                continue
    return ImageFont.load_default()


def build_preview(preview_path: Path) -> Path:
    species_doc = json.loads(SPECIES_PATH.read_text(encoding="utf-8"))
    harness_doc = json.loads(HARNESS_PATH.read_text(encoding="utf-8"))
    species_table = species_doc["species"]
    grade_palette = harness_doc["gradePalette"]

    common_layers = {
        slot: Image.open(COMMON_DIR / f"{slot}.png").convert("RGBA")
        for slot in SLOT_ORDER
    }
    override_layers: dict[int, dict[str, Image.Image]] = {}
    for (sid, slot), path in build_all(out=False).items():
        override_layers.setdefault(sid, {})[slot] = Image.open(path).convert("RGBA")

    sample_ids = [4, 9, 12]
    grades = ["C", "B", "A", "S"]
    notes = {
        4: ("m4 먼지쥐", "legs: 하단 1.2px 클립 제거 · 발에 맞춘 부츠"),
        9: ("m9 안개부엉이", "gloves: 좌측 0.6px 클립 제거 · 날개 브레이서"),
        12: ("m12 금빛용", "gloves: 날개 → 앞발 손목 건틀릿 · head: 이마 머리띠"),
    }

    zoom = 3
    cell = SIZE * zoom  # 288
    pair_gap = 6
    col_gap = 16
    row_label_w = 236
    pad = 28
    title_h = 78
    header_h = 64
    footer_h = 74
    row_gap = 20
    row_h = cell + 24

    pair_w = cell * 2 + pair_gap
    width = pad * 2 + row_label_w + len(grades) * pair_w + (len(grades) - 1) * col_gap
    height = (title_h + header_h + len(sample_ids) * row_h
              + (len(sample_ids) - 1) * row_gap + footer_h)

    bg = (14, 23, 21, 255)
    panel = (23, 33, 31, 255)
    border = (44, 58, 54, 255)
    gold = (255, 212, 71, 255)
    text_main = (233, 244, 238, 255)
    text_dim = (150, 172, 164, 255)

    sheet = Image.new("RGBA", (width, height), bg)
    draw = ImageDraw.Draw(sheet)

    font_title = _load_font(34)
    font_sub = _load_font(17)
    font_head = _load_font(22)
    font_label = _load_font(22)
    font_small = _load_font(15)
    font_tiny = _load_font(12)

    draw.text((pad, 16), "HarnessRig Stage 2 — 개별 장비 오버라이드 Before / After (C/B/A/S)",
              font=font_title, fill=gold)
    draw.text((pad, 56),
              "96×96 RGBA 4계조 그레이스케일(D56/M130/L212/G255) · Stage 1 공통 레이어 vs Stage 2 종별 오버라이드 "
              "· 실제 앵커 배치 + 등급 팔레트 틴팅 + flip_h 미러 그대로 합성",
              font=font_sub, fill=text_dim)

    # 등급 열 헤더
    header_y = title_h
    for ci, grade in enumerate(grades):
        x = pad + row_label_w + ci * (pair_w + col_gap)
        pal = grade_palette[grade]
        main_rgb = _hex_to_rgb(pal["main"])
        draw.rounded_rectangle([x, header_y + 4, x + pair_w, header_y + 34],
                               radius=8, fill=(main_rgb[0] // 4, main_rgb[1] // 4, main_rgb[2] // 4, 255),
                               outline=main_rgb + (255,), width=2)
        label = f"GRADE {grade}"
        tw = draw.textlength(label, font=font_head)
        draw.text((x + (pair_w - tw) / 2, header_y + 7), label, font=font_head,
                  fill=tuple(min(255, c + 40) for c in main_rgb) + (255,))
        draw.text((x + 16, header_y + 36), "BEFORE · Stage 1", font=font_tiny, fill=text_dim)
        draw.text((x + cell + pair_gap + 16, header_y + 36), "AFTER · Stage 2", font=font_tiny,
                  fill=(255, 212, 71, 255))

    body_y = title_h + header_h
    tile = 24
    for ri, sid in enumerate(sample_ids):
        sp = species_table[str(sid)]
        y = body_y + ri * (row_h + row_gap)

        # 행 라벨 패널
        draw.rounded_rectangle([pad, y, pad + row_label_w - 12, y + cell],
                               radius=10, fill=panel, outline=border, width=1)
        draw.text((pad + 14, y + 16), f"m{sid} · {sp['name']}", font=font_label, fill=text_main)
        draw.text((pad + 14, y + 48), f"속성: {sp.get('el', '')}", font=font_small, fill=text_dim)
        note_title, note_body = notes[sid]
        draw.text((pad + 14, y + 86), "Stage 2 변경", font=font_small, fill=(255, 176, 120, 255))
        # 긴 설명은 두 줄로 접기
        words = note_body.split(" · ")
        line_y = y + 110
        for chunk in words:
            draw.text((pad + 14, line_y), chunk, font=font_small, fill=text_dim)
            line_y += 22

        stage1_slots = anchor_slots(sid)
        stage2_slots = {}
        for slot in SLOT_ORDER:
            entry = dict(stage1_slots[slot])
            if slot in override_layers.get(sid, {}):
                entry["visible"] = True
            stage2_slots[slot] = entry
        common_for_stage1 = {s: common_layers[s] for s in SLOT_ORDER}
        stage2_tex = {}
        for slot in SLOT_ORDER:
            stage2_tex[slot] = override_layers.get(sid, {}).get(slot, common_layers[slot])

        for ci, grade in enumerate(grades):
            x = pad + row_label_w + ci * (pair_w + col_gap)
            pal = grade_palette[grade]
            main_rgb = _hex_to_rgb(pal["main"])
            before = composite_species(sid, common_for_stage1, pal, stage1_slots)
            after = composite_species(sid, stage2_tex, pal, stage2_slots)
            for j, composed in enumerate((before, after)):
                cx = x + j * (cell + pair_gap)
                draw.rounded_rectangle([cx - 3, y - 3, cx + cell + 3, y + cell + 3],
                                       radius=10, fill=panel, outline=main_rgb + (180,), width=2)
                for cy in range(0, cell, tile):
                    for tx in range(0, cell, tile):
                        if ((tx // tile) + (cy // tile)) % 2 == 0:
                            draw.rectangle([cx + tx, y + cy,
                                            cx + tx + tile - 1, y + cy + tile - 1],
                                           fill=(28, 40, 38, 255))
                zoomed = composed.resize((cell, cell), Image.Resampling.NEAREST)
                sheet.alpha_composite(zoomed, (cx, y))
                tag = "Stage 1" if j == 0 else "Stage 2"
                tag_col = text_dim if j == 0 else gold
                draw.text((cx + 4, y + cell + 3), f"{grade} · {tag}", font=font_tiny, fill=tag_col)

    footer_y = height - footer_h + 8
    draw.text((pad, footer_y),
              "생성: godot/tools/build_harness_overrides.py — 오버라이드: "
              "4/legs.png · 9/gloves.png · 12/gloves.png · 12/head.png",
              font=font_small, fill=text_dim)
    draw.text((pad, footer_y + 24),
              "검증: 96×96 RGBA · R==G==B + {56,130,212,255}만 사용 · 앵커 배치 시 0..96 밖 클립 0px · "
              "실루엣 위 정렬 확인(--check)",
              font=font_small, fill=text_dim)
    draw.text((pad, footer_y + 48),
              "저장소 밖 미리보기 산출물(커밋 대상 아님) · downloads/harness-stage2-preview.png",
              font=font_small, fill=(110, 132, 125, 255))

    preview_path.parent.mkdir(parents=True, exist_ok=True)
    sheet.convert("RGB").save(preview_path, format="PNG", optimize=True)
    return preview_path


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--check", action="store_true",
                        help="파일을 쓰지 않고 커밋된 오버라이드 PNG를 검증")
    parser.add_argument("--preview", type=Path, default=DEFAULT_PREVIEW,
                        help="Before/After 접촉시트 PNG 출력 경로 (기본: 저장소 밖 downloads/)")
    parser.add_argument("--no-preview", action="store_true", help="접촉시트를 생성하지 않음")
    args = parser.parse_args()

    if args.check:
        return check_overrides()

    written = build_all(out=True)
    for (sid, slot), path in sorted(written.items()):
        img = Image.open(path)
        print(f"[override] m{sid}/{slot}.png  {img.size[0]}×{img.size[1]} {img.mode}  -> "
              f"{path.relative_to(GODOT_DIR)}")

    rc = check_overrides()
    if rc != 0:
        return rc

    if not args.no_preview:
        out = build_preview(args.preview)
        print(f"[preview] {out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
