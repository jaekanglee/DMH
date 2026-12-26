#!/usr/bin/env python3
"""HarnessRig Stage 1 — 종별 앵커 캐시(anchors/{1..50}.json) 생성기 / 검증기.

단일 진실 원천(single source of truth):
    godot/data/species.json  → species.{id}.harnessAnchor (16×16 정규화 그리드)
    godot/data/harness.json  → defaultAnchor (슬롯 누락 시 기본값)
출력(파생 캐시, 직접 편집 금지):
    godot/assets/harness/anchors/{1..50}.json

변환 규칙(index.html harnessAnchorFor()와 동일):
    own = species.harnessAnchor[slot]
    - own.show === false  → visible: false, 좌표는 defaultAnchor 값 사용(그리지 않음)
      (m5 이슬벌레 gloves, m7 반딧불이 legs)
    - 그 외             → defaultAnchor[slot] 위에 own 키를 덮어씀
    - px = 16×16 정규화 좌표 × 6  (96×96 캔버스)
      pos = [x*6, y*6]  (x = 부위 가로 중심, y = 부위 위쪽 top)
      spread = spread*6 (gloves/legs 좌우 한 쌍의 개별 중심 오프셋)

사용:
    python3 godot/tools/build_harness_anchors.py            # 12개 JSON 생성/갱신
    python3 godot/tools/build_harness_anchors.py --check    # species.json과 드리프트 검사
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

GODOT_DIR = Path(__file__).resolve().parent.parent
SPECIES_PATH = GODOT_DIR / "data" / "species.json"
HARNESS_PATH = GODOT_DIR / "data" / "harness.json"
OUT_DIR = GODOT_DIR / "assets" / "harness" / "anchors"

GRID_SCALE = 6.0  # 16×16 정규화 그리드 → 96×96 px
CANVAS = [96, 96]
SLOT_ORDER = ["head", "body", "gloves", "legs"]
PAIR_SLOTS = {"gloves", "legs"}

GENERATED_FROM_NOTE = (
    "godot/tools/build_harness_anchors.py가 godot/data/species.json(harnessAnchor)와 "
    "godot/data/harness.json(defaultAnchor)에서 생성한 파생 캐시 파일입니다. "
    "직접 편집하지 말고 원본 JSON을 수정한 뒤 재생성하세요(--check로 드리프트 검사)."
)
UNITS_NOTE = (
    "96×96 캔버스 픽셀 좌표(16×16 정규화 그리드 × 6). pos[0]=부위 가로 중심, "
    "pos[1]=부위 위쪽(top). spread=좌우 한 쌍 각각의 중심 오프셋(px). "
    "visible=false면 Stage 1 공통 레이어를 그리지 않으며(예: m5 gloves, m7 legs), "
    "Stage 2 오버라이드 PNG(res://assets/harness/{species_id}/{slot}.png)가 있으면 "
    "override=true로 판정되어 표시됩니다. override 값은 캐시 시점 힌트이며 런타임은 "
    "HarnessRig가 파일 존재 여부로 다시 판정합니다."
)


def _load_json(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def _num(value: float) -> float:
    """-0.0 제거 + 소수 2자리 반올림."""
    v = round(float(value), 2)
    return 0.0 if v == 0 else v


def _px(value: float) -> float:
    return _num(float(value) * GRID_SCALE)


def build_anchor_doc(species_id: int, species_table: dict, default_anchor: dict) -> dict:
    sp = species_table[str(species_id)]
    own_all = sp.get("harnessAnchor", {}) or {}
    slots: dict[str, dict] = {}

    for slot in SLOT_ORDER:
        own = own_all.get(slot, {}) or {}
        dflt = default_anchor.get(slot, {}) or {}
        hidden = own.get("show") is False

        merged = dict(dflt)
        if not hidden:
            merged.update(own)

        entry: dict = {}
        entry["pos"] = [
            _px(merged.get("x", dflt.get("x", 8.0))),
            _px(merged.get("y", dflt.get("y", 0.0))),
        ]
        if slot in PAIR_SLOTS:
            entry["spread"] = _px(merged.get("spread", dflt.get("spread", 0.0)))
        entry["scale"] = [1.0, 1.0]
        entry["visible"] = not hidden
        entry["tintable"] = True
        entry["override"] = False
        slots[slot] = entry

    return {
        "_generated_from": GENERATED_FROM_NOTE,
        "_units": UNITS_NOTE,
        "species_id": species_id,
        "name": sp.get("name", ""),
        "sprite": f"res://assets/sprites/m{species_id}.png",
        "canvas": list(CANVAS),
        "slots": slots,
    }


def build_all(species_doc: dict | None = None, harness_doc: dict | None = None) -> dict[int, dict]:
    species_doc = species_doc or _load_json(SPECIES_PATH)
    harness_doc = harness_doc or _load_json(HARNESS_PATH)
    species_table = species_doc["species"]
    default_anchor = harness_doc.get("defaultAnchor", {})

    ids = sorted(int(k) for k in species_table.keys())
    return {sid: build_anchor_doc(sid, species_table, default_anchor) for sid in ids}


def anchor_path(species_id: int) -> Path:
    return OUT_DIR / f"{species_id}.json"


def write_all(docs: dict[int, dict]) -> list[Path]:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    written: list[Path] = []
    for sid, doc in docs.items():
        path = anchor_path(sid)
        path.write_text(json.dumps(doc, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        written.append(path)
    return written


def validate_docs(docs: dict[int, dict]) -> list[str]:
    """구조/범위/숨김 슬롯 불변식 검사. 문제 목록을 반환(비어 있으면 통과)."""
    errors: list[str] = []

    if sorted(docs.keys()) != list(range(1, 51)):
        errors.append(f"종 번호가 1..50이 아닙니다: {sorted(docs.keys())}")

    for sid, doc in sorted(docs.items()):
        if doc.get("canvas") != CANVAS:
            errors.append(f"m{sid}: canvas가 {CANVAS}가 아닙니다: {doc.get('canvas')}")
        if doc.get("sprite") != f"res://assets/sprites/m{sid}.png":
            errors.append(f"m{sid}: sprite 경로가 다릅니다: {doc.get('sprite')}")
        if "_generated_from" not in doc:
            errors.append(f"m{sid}: _generated_from 메모가 없습니다")
        slots = doc.get("slots", {})
        if list(slots.keys()) != SLOT_ORDER:
            errors.append(f"m{sid}: 슬롯 키가 {SLOT_ORDER}와 다릅니다: {list(slots.keys())}")
        for slot in SLOT_ORDER:
            entry = slots.get(slot, {})
            pos = entry.get("pos", [None, None])
            if len(pos) != 2 or not all(isinstance(v, (int, float)) for v in pos):
                errors.append(f"m{sid}/{slot}: pos 형식 오류 {pos!r}")
                continue
            for axis, v in enumerate(pos):
                if not (0.0 <= float(v) <= 96.0):
                    errors.append(f"m{sid}/{slot}: pos[{axis}]={v} 가 0..96 범위 밖")
            if slot in PAIR_SLOTS:
                sp = entry.get("spread")
                if sp is None:
                    errors.append(f"m{sid}/{slot}: spread 누락")
                else:
                    lo = pos[0] - float(sp)
                    hi = pos[0] + float(sp)
                    if lo < -6.0 or hi > 102.0:
                        errors.append(f"m{sid}/{slot}: 좌우 중심({lo:.1f}..{hi:.1f})이 캔버스에서 너무 벗어남")
                if "scale" not in entry:
                    errors.append(f"m{sid}/{slot}: scale 누락")
            else:
                if "spread" in entry:
                    errors.append(f"m{sid}/{slot}: 단일 슬롯에 spread가 있습니다")
            scale = entry.get("scale", [])
            if len(scale) != 2 or any(float(v) <= 0.0 for v in scale):
                errors.append(f"m{sid}/{slot}: scale 형식 오류 {scale!r}")
            for key in ("visible", "tintable", "override"):
                if not isinstance(entry.get(key), bool):
                    errors.append(f"m{sid}/{slot}: {key}가 bool이 아닙니다")

    # 알려진 숨김 슬롯 불변식: m5 gloves(show:false), m7 legs(show:false)
    expects_hidden = {5: "gloves", 7: "legs"}
    for sid, slot in expects_hidden.items():
        if docs.get(sid, {}).get("slots", {}).get(slot, {}).get("visible", None) is not False:
            errors.append(f"m{sid}/{slot}: visible가 false여야 합니다(show:false)")
    for sid, doc in sorted(docs.items()):
        for slot in SLOT_ORDER:
            expect_hidden = expects_hidden.get(sid) == slot
            vis = doc.get("slots", {}).get(slot, {}).get("visible")
            if not expect_hidden and vis is False:
                errors.append(f"m{sid}/{slot}: 예상치 않게 visible=false")

    # m3 솔잎토끼 머리 앵커는 얼굴 중앙(가로)에 놓여야 한다.
    m3_head = docs.get(3, {}).get("slots", {}).get("head", {}).get("pos", [None, None])
    if m3_head and (m3_head[0] is None or not (30.0 <= float(m3_head[0]) <= 54.0)):
        errors.append(f"m3/head: 가로 중심 {m3_head}이 얼굴 중앙 범위(30..54px) 밖입니다")

    return errors


def check(docs: dict[int, dict]) -> int:
    """디스크의 anchors/*.json과 재생성 결과를 비교. 드리프트/누락 시 1 반환."""
    problems: list[str] = []
    for sid, doc in sorted(docs.items()):
        path = anchor_path(sid)
        if not path.exists():
            problems.append(f"누락: {path.relative_to(GODOT_DIR)}")
            continue
        try:
            disk = json.loads(path.read_text(encoding="utf-8"))
        except json.JSONDecodeError as exc:
            problems.append(f"파싱 실패: {path.relative_to(GODOT_DIR)} ({exc})")
            continue
        if disk != doc:
            problems.append(f"드리프트: {path.relative_to(GODOT_DIR)} — species.json/harness.json에서 "
                            f"재생성한 값과 다릅니다")

    extra = sorted(p.name for p in OUT_DIR.glob("*.json")
                   if p.stem not in {str(sid) for sid in docs}) if OUT_DIR.exists() else []
    for name in extra:
        problems.append(f"알 수 없는 앵커 파일: godot/assets/harness/anchors/{name}")

    problems.extend(validate_docs(docs))

    if problems:
        print("[check] FAIL")
        for p in problems:
            print("  - " + p)
        return 1
    print(f"[check] OK — anchors 1..{max(docs)} ({len(docs)}개)가 species.json과 일치하고 "
          f"범위/숨김/불변식 검사를 통과했습니다.")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--check", action="store_true",
                        help="파일을 쓰지 않고 앵커 JSON이 species.json과 드리프트 없는지 검사")
    args = parser.parse_args()

    docs = build_all()

    if args.check:
        return check(docs)

    errs = validate_docs(docs)
    if errs:
        print("[anchors] 생성 중 불변식 위반:")
        for e in errs:
            print("  - " + e)
        return 1

    written = write_all(docs)
    for path in written:
        print(f"[anchors] {path.relative_to(GODOT_DIR)}")
    print(f"[anchors] {len(written)}개 앵커 JSON을 {OUT_DIR.relative_to(GODOT_DIR)}에 저장했습니다.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
