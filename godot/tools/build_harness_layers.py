#!/usr/bin/env python3
"""HarnessRig Stage 1 — 공통 그레이스케일 레이어(96×96 RGBA PNG) + 미리보기 접촉시트 생성기.

- 16×16 논리 그리드(셀 6px)를 ×6 확대한 96×96 픽셀 크리스프(NEAREST) PNG 4장을 만든다.
    godot/assets/harness/common/{head,body,gloves,legs}.png
- 색은 무채색 4계조 그레이스케일(R==G==B) + 알파 0/255만 사용한다.
    D = 56  (0.22, 어두운 외곽/그림자)   -> 셰이더 dark_color
    M = 130 (0.51, 본체)               -> 셰이더 main_color
    L = 212 (0.83, 하이라이트)          -> 셰이더 light_color
    G = 255 (1.00, 젬 마커)             -> 셰이더 gem_color
  색은 런타임에 godot/shaders/harness_tint.gdshader가 등급 팔레트로 입힌다.
- 좌우 한 쌍 슬롯(gloves/legs)은 '왼쪽 피스' 하나만 96×96 캔버스에 그리고,
  오른쪽은 HarnessRig(harness_rig.gd)가 flip_h로 좌우 미러해 배치한다.
  (아래 PIECE_REF 상수는 harness_rig.gd의 PIECE_REF와 1:1로 맞춰야 한다.)
- 미리보기 접촉시트는 저장소 밖(/workspace/downloads/harness-rig-stage1-preview.png)에
  m1·m3·m5·m7·m12 × 등급 C/B/A/S 매트릭스를 실제 harnessAnchor 배치 + 등급 팔레트
  틴팅 규칙 그대로 합성해 저장한다.

사용:
    python3 godot/tools/build_harness_layers.py
    python3 godot/tools/build_harness_layers.py --preview /path/to/preview.png
    python3 godot/tools/build_harness_layers.py --no-preview
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

GODOT_DIR = Path(__file__).resolve().parent.parent
REPO_DIR = GODOT_DIR.parent
COMMON_DIR = GODOT_DIR / "assets" / "harness" / "common"
SPECIES_PATH = GODOT_DIR / "data" / "species.json"
HARNESS_PATH = GODOT_DIR / "data" / "harness.json"
DEFAULT_PREVIEW = REPO_DIR.parent / "downloads" / "harness-rig-stage1-preview.png"

# 16×16 논리 그리드 → 96×96 픽셀
GRID_COLS = 16
GRID_ROWS = 16
CELL = 6
SIZE = GRID_COLS * CELL  # 96

# 엄격한 그레이스케일 4계조 (R==G==B). 셰이더 밴드 경계와 1:1.
GRAY = {
    "D": 56,   # lum 0.220 -> dark
    "M": 130,  # lum 0.510 -> main
    "L": 212,  # lum 0.831 -> light
    "G": 255,  # lum 1.000 -> gem
}
TRANSPARENT = (0, 0, 0, 0)

# ---------------------------------------------------------------------------
# 16×16 논리 그리드 아트 (열 0..15, 행 0..15). '.' = 투명.
#
# 로컬 기준점(피스 상단 중앙, 픽셀) — harness_rig.gd의 PIECE_REF와 동일:
#   head        (48, 12)  = 논리 (8.0, 2.0)   cols 4..11, rows 2..3
#   body        (48, 48)  = 논리 (8.0, 8.0)   cols 4..11, rows 8..11
#   gloves_left (15, 48)  = 논리 (2.5, 8.0)   cols 1..3,  rows 8..10  (오른쪽은 flip_h 미러)
#   legs_left   (15, 78)  = 논리 (2.5, 13.0)  cols 1..3,  rows 13..14 (오른쪽은 flip_h 미러)
# ---------------------------------------------------------------------------
LAYERS: dict[str, dict[int, str]] = {
    # 머리: 머리띠/투구 밴드 (8×2칸). 밝은 상단 밴드 + 중앙 젬.
    "head": {
        2: "....DDLLLLDD....",
        3: ".....DMGGMD.....",
    },
    # 몸통: 어깨끈 + 조끼/흉갑 (8×4칸). 상단 하이라이트, 가슴 중앙 젬, 어두운 밑단.
    "body": {
        8: "....DM....MD....",
        9: "....DMLMMLMD....",
        10: "....DMMGGMMD....",
        11: "....DDDDDDDD....",
    },
    # 장갑(왼쪽 피스만, 3×3칸): 밝은 커프 + 젬 + 본체.
    "gloves": {
        8: ".DLD............",
        9: ".DGD............",
        10: ".DMD............",
    },
    # 다리(왼쪽 피스만, 3×2칸): 밝은 커프 + 본체 발.
    "legs": {
        13: ".DLD............",
        14: ".DMD............",
    },
}

# 96×96 캔버스 안에서 각 피스의 기준점(상단 중앙) 픽셀.
# build_harness_anchors.py / harness_rig.gd 와 같은 값이어야 한다.
PIECE_REF = {
    "head": (48.0, 12.0),
    "body": (48.0, 48.0),
    "gloves_left": (15.0, 48.0),
    "gloves_right": (81.0, 48.0),
    "legs_left": (15.0, 78.0),
    "legs_right": (81.0, 78.0),
}

SLOT_ORDER = ["head", "body", "gloves", "legs"]
PAIR_SLOTS = {"gloves", "legs"}
# 그리기 순서(아래→위): 몸통 → 다리 → 장갑 → 머리 (index.html drawHarnessOverlay와 동일)
DRAW_ORDER = ["body", "legs", "gloves", "head"]
GRID_SCALE = 6.0  # 16×16 정규화 그리드 → 96×96 px


def _validate_grid(layer: str, rows: dict[int, str]) -> None:
    for r, row in rows.items():
        if not (0 <= r < GRID_ROWS):
            raise ValueError(f"{layer}: 행 {r} 범위 초과")
        if len(row) != GRID_COLS:
            raise ValueError(f"{layer}: 행 {r} 길이 {len(row)} != {GRID_COLS}: {row!r}")
        for c, ch in enumerate(row):
            if ch != "." and ch not in GRAY:
                raise ValueError(f"{layer}: ({c},{r}) 알 수 없는 문자 {ch!r}")


def build_layer_image(layer: str) -> Image.Image:
    """16×16 논리 그리드 → 96×96 RGBA 그레이스케일 PNG 이미지."""
    rows = LAYERS[layer]
    _validate_grid(layer, rows)
    small = Image.new("RGBA", (GRID_COLS, GRID_ROWS), TRANSPARENT)
    px = small.load()
    for r, row in rows.items():
        for c, ch in enumerate(row):
            if ch == ".":
                continue
            v = GRAY[ch]
            px[c, r] = (v, v, v, 255)
    big = small.resize((SIZE, SIZE), Image.Resampling.NEAREST)
    return big


def build_all_layers(out_dir: Path = COMMON_DIR) -> dict[str, Path]:
    out_dir.mkdir(parents=True, exist_ok=True)
    written: dict[str, Path] = {}
    for slot in SLOT_ORDER:
        img = build_layer_image(slot)
        path = out_dir / f"{slot}.png"
        img.save(path, format="PNG", optimize=True)
        written[slot] = path
    return written


# ---------------------------------------------------------------------------
# 미리보기 접촉시트 (실제 harnessAnchor + 틴팅 로직 그대로 합성)
# ---------------------------------------------------------------------------

def _hex_to_rgb(hex_color: str) -> tuple[int, int, int]:
    s = hex_color.strip().lstrip("#")
    if len(s) == 3:
        s = "".join(ch * 2 for ch in s)
    return int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16)


def _tint_layer(img: Image.Image, palette: dict) -> Image.Image:
    """그레이스케일 레이어 → 등급 팔레트. shader 밴드와 동일한 규칙."""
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
    """투명 배경 96×96 캔버스 위에 알파 합성(경계 밖은 잘라냄)."""
    x0 = max(0, x)
    y0 = max(0, y)
    x1 = min(SIZE, x + piece.width)
    y1 = min(SIZE, y + piece.height)
    if x1 <= x0 or y1 <= y0:
        return
    crop = piece.crop((x0 - x, y0 - y, x1 - x, y1 - y))
    region = canvas.crop((x0, y0, x1, y1))
    merged = Image.alpha_composite(region, crop)
    canvas.paste(merged, (x0, y0))


def _species_anchor_px(species: dict, defaults: dict, slot: str) -> dict:
    """index.html harnessAnchorFor()와 동일한 병합 + 16→96 px 변환."""
    own_all = species.get("harnessAnchor", {}) or {}
    own = own_all.get(slot, {}) or {}
    dflt = defaults.get(slot, {}) or {}
    hidden = own.get("show") is False
    merged = dict(dflt)
    if not hidden:
        merged.update(own)
    entry = {
        "pos": (round(float(merged.get("x", 8.0)) * GRID_SCALE, 2),
                round(float(merged.get("y", 0.0)) * GRID_SCALE, 2)),
        "visible": not hidden,
    }
    if slot in PAIR_SLOTS:
        entry["spread"] = round(float(merged.get("spread", 0.0)) * GRID_SCALE, 2)
    return entry


def composite_monster(sprite: Image.Image, layer_img: dict[str, Image.Image],
                      palette: dict, anchor_slots: dict) -> Image.Image:
    """기본 스프라이트(96×96) 위에 장비 레이어 4슬롯을 실제 배치 규칙으로 합성."""
    canvas = Image.new("RGBA", (SIZE, SIZE), TRANSPARENT)
    canvas.alpha_composite(sprite.convert("RGBA"))
    for slot in DRAW_ORDER:
        slot_anchor = anchor_slots.get(slot, {})
        if not slot_anchor.get("visible", True):
            # Stage 1 common 레이어만 있을 때 visible:false 슬롯은 숨김 (오버라이드 PNG 없음)
            continue
        tinted = _tint_layer(layer_img[slot], palette)
        ax, ay = slot_anchor["pos"]
        if slot in PAIR_SLOTS:
            spread = float(slot_anchor.get("spread", 0.0))
            ref_l = PIECE_REF[f"{slot}_left"]
            ref_r = PIECE_REF[f"{slot}_right"]
            # 왼쪽 피스
            _paste_layer(canvas, tinted,
                         int(round(ax - spread - ref_l[0])), int(round(ay - ref_l[1])))
            # 오른쪽 피스: flip_h 미러 (캔버스 중심 기준 좌우 반전)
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
    defaults = harness_doc.get("defaultAnchor", {})
    grade_palette = harness_doc["gradePalette"]

    layer_img = {slot: build_layer_image(slot) for slot in SLOT_ORDER}

    sample_ids = [1, 3, 5, 7, 12]
    grades = ["C", "B", "A", "S"]
    hidden_notes = {5: ("장갑 숨김 (show:false)", "→ 3/4 부위만 표시"),
                    7: ("다리 숨김 (show:false)", "→ 3/4 부위만 표시")}

    zoom = 3
    cell = SIZE * zoom  # 288
    cell_gap = 14
    row_label_w = 252
    pad = 28
    title_h = 74
    header_h = 40
    footer_h = 64
    row_gap = 18
    row_h = cell + 22  # 셀 아래 슬롯 메모 여백

    width = pad * 2 + row_label_w + len(grades) * cell + (len(grades) - 1) * cell_gap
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
    font_sub = _load_font(18)
    font_head = _load_font(24)
    font_label = _load_font(24)
    font_small = _load_font(16)

    draw.text((pad, 18), "HarnessRig Stage 1 — 공통 레이어 × 종별 앵커 × 등급 팔레트 미리보기",
              font=font_title, fill=gold)
    draw.text((pad, 56),
              "96×96 그레이스케일 common/{head,body,gloves,legs}.png · harnessAnchor(16×16→×6) 배치 · "
              "셰이더 밴드 틴팅(C/B/A/S) · 좌우 피스는 flip_h 미러",
              font=font_sub, fill=text_dim)

    # 열 헤더 (등급)
    header_y = title_h
    for ci, grade in enumerate(grades):
        x = pad + row_label_w + ci * (cell + cell_gap)
        pal = grade_palette[grade]
        main_rgb = _hex_to_rgb(pal["main"])
        draw.rounded_rectangle([x, header_y + 6, x + cell, header_y + 36],
                               radius=8, fill=(main_rgb[0] // 4, main_rgb[1] // 4, main_rgb[2] // 4, 255),
                               outline=main_rgb + (255,), width=2)
        label = f"GRADE {grade}"
        tw = draw.textlength(label, font=font_head)
        draw.text((x + (cell - tw) / 2, header_y + 8), label, font=font_head,
                  fill=tuple(min(255, c + 40) for c in main_rgb) + (255,))

    body_y = title_h + header_h
    for ri, sid in enumerate(sample_ids):
        sp = species_table[str(sid)]
        y = body_y + ri * (row_h + row_gap)

        # 행 라벨 패널
        draw.rounded_rectangle([pad, y, pad + row_label_w - 12, y + cell],
                               radius=10, fill=panel, outline=border, width=1)
        draw.text((pad + 14, y + 18), f"m{sid} · {sp['name']}", font=font_label, fill=text_main)
        el = sp.get("el", "")
        draw.text((pad + 14, y + 54), f"속성: {el}", font=font_small, fill=text_dim)
        note = hidden_notes.get(sid)
        if note:
            draw.text((pad + 14, y + 86), note[0], font=font_small, fill=(255, 176, 120, 255))
            draw.text((pad + 14, y + 112), note[1], font=font_small, fill=text_dim)

        sprite = Image.open(GODOT_DIR / "assets" / "sprites" / f"m{sid}.png").convert("RGBA")
        anchor_slots = {slot: _species_anchor_px(sp, defaults, slot) for slot in SLOT_ORDER}

        for ci, grade in enumerate(grades):
            x = pad + row_label_w + ci * (cell + cell_gap)
            # 셀 배경 + 테두리
            pal = grade_palette[grade]
            main_rgb = _hex_to_rgb(pal["main"])
            draw.rounded_rectangle([x - 3, y - 3, x + cell + 3, y + cell + 3],
                                   radius=10, fill=panel, outline=main_rgb + (180,), width=2)
            # 체크무늬(투명 영역 확인용)
            tile = 24
            for cy in range(0, cell, tile):
                for cx in range(0, cell, tile):
                    if ((cx // tile) + (cy // tile)) % 2 == 0:
                        draw.rectangle([x + cx, y + cy, x + cx + tile - 1, y + cy + tile - 1],
                                       fill=(28, 40, 38, 255))
            composed = composite_monster(sprite, layer_img, pal, anchor_slots)
            zoomed = composed.resize((cell, cell), Image.Resampling.NEAREST)
            sheet.alpha_composite(zoomed, (x, y))

            # 슬롯 표시 메모
            vis_slots = [s for s in SLOT_ORDER if anchor_slots[s]["visible"]]
            hidden = [s for s in SLOT_ORDER if not anchor_slots[s]["visible"]]
            memo = f"{grade}: 표시 {len(vis_slots)}/4"
            if hidden:
                memo += " (−" + ",".join(hidden) + ")"
            draw.text((x + 4, y + cell + 3), memo, font=font_small, fill=text_dim)

    footer_y = height - footer_h + 10
    draw.text((pad, footer_y),
              "검증 포인트: m3 머리 앵커가 얼굴 중앙에 정렬 · m5 장갑 없음 · m7 다리 없음 · "
              "네 등급 모두 동일한 그레이스케일 레이어에서 팔레트만 치환됨",
              font=font_small, fill=text_dim)
    draw.text((pad, footer_y + 24),
              "생성: godot/tools/build_harness_layers.py — 저장소 밖 미리보기 산출물(커밋 대상 아님)",
              font=font_small, fill=(110, 132, 125, 255))

    preview_path.parent.mkdir(parents=True, exist_ok=True)
    sheet.convert("RGB").save(preview_path, format="PNG", optimize=True)
    return preview_path


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--preview", type=Path, default=DEFAULT_PREVIEW,
                        help="미리보기 접촉시트 PNG 출력 경로 (기본: 저장소 밖 downloads/)")
    parser.add_argument("--no-preview", action="store_true", help="미리보기 접촉시트를 생성하지 않음")
    args = parser.parse_args()

    written = build_all_layers()
    for slot, path in written.items():
        img = Image.open(path)
        print(f"[layers] {slot}.png  {img.size[0]}×{img.size[1]} {img.mode}  -> {path}")

    if not args.no_preview:
        out = build_preview(args.preview)
        print(f"[preview] {out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
