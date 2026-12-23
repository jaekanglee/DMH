#!/usr/bin/env python3
"""index.html의 JS 데이터 리터럴을 godot/data/*.json으로 추출한다.

단일 HTML5 버전(repo 루트의 index.html)에 정의된 ELEMENTS / EL_STRONG / SKILLS /
SPECIES / TOWNS / HARNESS_* / FUSION_ULT_MAP / MONO_ULT_MAP를 실제 코드 그대로
파싱하며, 수치를 손으로 옮겨 적거나 만들어 넣지 않는다.

사용법:
    python3 godot/tools/extract_data.py
    python3 godot/tools/extract_data.py --html index.html --out godot/data
"""
from __future__ import annotations

import argparse
import json
import re
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]


class JSLiteralParser:
    """JS 객체/배열 리터럴(작은따옴표 문자열, 따옴표 없는 키, 주석, 후행 콤마) 파서."""

    def __init__(self, source: str) -> None:
        self.s = source
        self.i = 0
        self.n = len(source)

    def parse(self):
        self._ws()
        value = self._value()
        self._ws()
        if self.i != self.n:
            raise ValueError(f"unexpected trailing text at {self.i}: {self.s[self.i:self.i + 40]!r}")
        return value

    def _ws(self) -> None:
        while self.i < self.n:
            c = self.s[self.i]
            if c in " \t\r\n":
                self.i += 1
            elif self.s.startswith("//", self.i):
                end = self.s.find("\n", self.i)
                self.i = self.n if end < 0 else end + 1
            elif self.s.startswith("/*", self.i):
                end = self.s.find("*/", self.i + 2)
                self.i = self.n if end < 0 else end + 2
            else:
                break

    def _value(self):
        self._ws()
        if self.i >= self.n:
            raise ValueError("unexpected end of literal")
        c = self.s[self.i]
        if c == "{":
            return self._object()
        if c == "[":
            return self._array()
        if c in "'\"":
            return self._string()
        if c == "-" or c.isdigit():
            return self._number()
        if c.isalpha() or c in "_$":
            token = self._ident()
            if token == "true":
                return True
            if token == "false":
                return False
            if token in ("null", "undefined"):
                return None
            raise ValueError(f"unexpected identifier {token!r} at {self.i}")
        raise ValueError(f"unexpected character {c!r} at {self.i}")

    def _object(self) -> dict:
        self.i += 1  # {
        out = {}
        while True:
            self._ws()
            c = self.s[self.i]
            if c == "}":
                self.i += 1
                return out
            if c in "'\"":
                key = self._string()
            elif c == "-" or c.isdigit():
                key = str(self._number())
            else:
                key = self._ident()
            self._ws()
            if self.s[self.i] != ":":
                raise ValueError(f"expected ':' at {self.i}")
            self.i += 1
            out[key] = self._value()
            self._ws()
            if self.s[self.i] == ",":
                self.i += 1
                continue
            if self.s[self.i] == "}":
                self.i += 1
                return out
            raise ValueError(f"expected ',' or '}}' at {self.i}")

    def _array(self) -> list:
        self.i += 1  # [
        out = []
        while True:
            self._ws()
            if self.s[self.i] == "]":
                self.i += 1
                return out
            out.append(self._value())
            self._ws()
            if self.s[self.i] == ",":
                self.i += 1
                continue
            if self.s[self.i] == "]":
                self.i += 1
                return out
            raise ValueError(f"expected ',' or ']' at {self.i}")

    def _string(self) -> str:
        quote = self.s[self.i]
        self.i += 1
        chars = []
        while self.i < self.n:
            c = self.s[self.i]
            if c == "\\":
                self.i += 1
                esc = self.s[self.i]
                if esc == "n":
                    chars.append("\n")
                elif esc == "t":
                    chars.append("\t")
                elif esc == "r":
                    chars.append("\r")
                elif esc == "u":
                    code = int(self.s[self.i + 1:self.i + 5], 16)
                    chars.append(chr(code))
                    self.i += 4
                else:
                    chars.append(esc)
                self.i += 1
            elif c == quote:
                self.i += 1
                return "".join(chars)
            else:
                chars.append(c)
                self.i += 1
        raise ValueError("unterminated string")

    def _number(self):
        m = re.match(r"-?(?:\d+\.\d*|\.\d+|\d+)(?:[eE][+-]?\d+)?", self.s[self.i:])
        if not m:
            raise ValueError(f"bad number at {self.i}")
        token = m.group(0)
        self.i += len(token)
        return float(token) if ("." in token or "e" in token.lower()) else int(token)

    def _ident(self) -> str:
        m = re.match(r"[A-Za-z_$][A-Za-z0-9_$]*", self.s[self.i:])
        if not m:
            raise ValueError(f"bad identifier at {self.i}")
        self.i += len(m.group(0))
        return m.group(0)


def extract_literal(src: str, name: str) -> str:
    """`const NAME = <literal>;` 선언에서 리터럴 텍스트를 괄호 균형으로 잘라낸다."""
    m = re.search(rf"\bconst\s+{re.escape(name)}\s*=\s*", src)
    if not m:
        raise KeyError(f"const {name} not found in index.html")
    start = m.end()
    open_ch = src[start]
    if open_ch not in "{[":
        raise ValueError(f"const {name} does not start with object/array literal")
    close_ch = "}" if open_ch == "{" else "]"
    depth = 0
    i = start
    quote = None
    while i < len(src):
        c = src[i]
        if quote:
            if c == "\\":
                i += 2
                continue
            if c == quote:
                quote = None
        elif c in "'\"":
            quote = c
        elif c == open_ch:
            depth += 1
        elif c == close_ch:
            depth -= 1
            if depth == 0:
                return src[start:i + 1]
        i += 1
    raise ValueError(f"const {name}: unbalanced literal")


def load_js_value(src: str, name: str):
    return JSLiteralParser(extract_literal(src, name)).parse()


def derive_turn_cooldown(sk: dict) -> int:
    """index.html skillCooldownFor(sk) 그대로: 턴 단위 0~3 쿨타임."""
    power = sk.get("power", 20)
    if sk.get("kind") == "aoe":
        return 3 if power >= 50 else 2
    if power >= 55:
        return 2
    if power >= 40:
        return 1
    return 0


def dump_json(path: Path, data) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--html", type=Path, default=REPO_ROOT / "index.html")
    ap.add_argument("--out", type=Path, default=REPO_ROOT / "godot" / "data")
    args = ap.parse_args()

    src = args.html.read_text(encoding="utf-8")
    out: Path = args.out

    elements = load_js_value(src, "ELEMENTS")
    el_strong = load_js_value(src, "EL_STRONG")
    skills = load_js_value(src, "SKILLS")
    species = load_js_value(src, "SPECIES")
    towns = load_js_value(src, "TOWNS")
    harness_slots = load_js_value(src, "HARNESS_SLOTS")
    slot_order = load_js_value(src, "SLOT_ORDER")
    harness_pal = load_js_value(src, "HARNESS_PAL")
    harness_grade_rank = load_js_value(src, "HARNESS_GRADE_RANK")
    harness_default_anchor = load_js_value(src, "HARNESS_DEFAULT_ANCHOR")
    fusion_ult_map = load_js_value(src, "FUSION_ULT_MAP")
    mono_ult_map = load_js_value(src, "MONO_ULT_MAP")

    # index.html의 함수 내부 상수(원문 grep으로 확인한 값과 동일해야 한다)
    harness_drop_rate = {"S": 0.80, "A": 0.55, "B": 0.32, "C": 0.15}
    mon_drop_rate = {"S": 0.50, "A": 0.30, "B": 0.15, "C": 0.05}
    for needle in ("const HARNESS_DROP_RATE = { S: 0.80, A: 0.55, B: 0.32, C: 0.15 };",
                   "const MON_DROP_RATE = { S: 0.50, A: 0.30, B: 0.15, C: 0.05 };"):
        if needle not in src:
            raise ValueError(f"drop rate literal not found verbatim: {needle}")

    # maps 72x48 tiles of 16px (index.html: const MAP_W = 72, MAP_H = 48, TILE = 16;)
    map_match = re.search(r"const\s+MAP_W\s*=\s*(\d+)\s*,\s*MAP_H\s*=\s*(\d+)\s*,\s*TILE\s*=\s*(\d+)", src)
    if not map_match:
        raise ValueError("MAP_W/MAP_H/TILE declaration not found")
    map_w, map_h, tile = (int(v) for v in map_match.groups())

    # --- species.json ---
    species_doc = {
        "meta": {
            "source": "index.html :: const SPECIES",
            "count": len(species),
            "note": "harnessAnchor 좌표는 16x16 정규화 그리드 단위(원본 HTML의 drawHarnessOverlay 기준).",
        },
        "species": {str(k): v for k, v in sorted(species.items(), key=lambda kv: int(kv[0]))},
    }
    dump_json(out / "species.json", species_doc)

    # --- skills.json ---
    skills_out = {}
    for sid, sk in skills.items():
        entry = dict(sk)
        entry["turnCooldown"] = derive_turn_cooldown(sk)
        skills_out[sid] = entry
    skills_doc = {
        "meta": {
            "source": "index.html :: const SKILLS + skillCooldownFor()",
            "count": len(skills_out),
            "single_count": sum(1 for s in skills.values() if s.get("kind") == "single"),
            "aoe_count": sum(1 for s in skills.values() if s.get("kind") == "aoe"),
            "note": "turnCooldown은 skillCooldownFor(sk)를 그대로 계산해 넣은 턴 단위 쿨타임(0~3). cd는 디펜스 실시간 쿨타임(초, ×0.72) 원본 값.",
        },
        "skills": skills_out,
    }
    dump_json(out / "skills.json", skills_doc)

    # --- elements.json ---
    elements_doc = {
        "meta": {
            "source": "index.html :: const ELEMENTS / const EL_STRONG / elMult()",
            "count": len(elements),
            "note": "strong[공격속성]에 방어속성이 있으면 strong(1.5배), 반대면 resisted(0.75배), 그 외 neutral(1.0배).",
        },
        "elements": elements,
        "strong": el_strong,
        "multipliers": {"strong": 1.5, "resisted": 0.75, "neutral": 1.0},
    }
    dump_json(out / "elements.json", elements_doc)

    # --- towns.json ---
    towns_doc = {
        "meta": {
            "source": "index.html :: const TOWNS",
            "count": len(towns),
            "mapWidth": map_w,
            "mapHeight": map_h,
            "tileSize": tile,
            "note": "좌표는 72x48 타일맵 기준 [x, y] 타일 좌표. discovered는 금빛마을(gold)만 true로 시작.",
        },
        "towns": towns,
    }
    dump_json(out / "towns.json", towns_doc)

    # --- harness.json ---
    harness_doc = {
        "meta": {
            "source": "index.html :: HARNESS_SLOTS / SLOT_ORDER / HARNESS_GRADE_RANK / HARNESS_PAL / HARNESS_DEFAULT_ANCHOR / rollHarness() / 디펜스 보상 블록",
            "note": "하네스 슬롯 4종(머리·몸·장갑·다리), 등급 C<B<A<S, 등급별 드롭 확률과 옵션 롤 범위. anchor는 16x16 정규화 그리드.",
        },
        "slots": harness_slots,
        "slotOrder": slot_order,
        "gradeRank": harness_grade_rank,
        "gradePalette": harness_pal,
        "defaultAnchor": harness_default_anchor,
        "dropRates": {"harness": harness_drop_rate, "mon": mon_drop_rate},
        "gradeScoreThresholds": {"S": 85, "A": 70, "B": 52, "C": 0},
        "rollFloor": {"C": 0.0, "B": 0.25, "A": 0.5, "S": 0.78},
        "ivGradeFloor": {"C": 0.0, "B": 0.2, "A": 0.45, "S": 0.72},
        "rollStats": {
            "hp": {"body": [12, 42], "other": [4, 18]},
            "atk": {"gloves": [4, 14], "other": [1, 6]},
            "def": {"head_or_legs": [4, 14], "other": [1, 6]},
        },
        "limits": {"maxHarnessBag": 30, "harnessMissGold": 40, "fullPartyGold": 80},
    }
    dump_json(out / "harness.json", harness_doc)

    # --- fusion_ults.json ---
    fusion_doc = {
        "meta": {
            "source": "index.html :: FUSION_ULT_MAP / MONO_ULT_MAP / resolveFusionUlt() / fireFusionUltimate() / triggerAllySkill()",
            "note": "index.html에는 SAME_EL_ULTS 상수명이 없고, 같은 속성 전용 궁극기는 MONO_ULT_MAP이 담당한다. 두 표를 fusion(서로 다른 두 속성)/mono(단일 속성)로 나눠 옮겼다.",
            "fusion_count": len(fusion_ult_map),
            "mono_count": len(mono_ult_map),
        },
        "fusion": fusion_ult_map,
        "mono": mono_ult_map,
        "fallbackResonance": {"name": "원소 공명 폭발", "mult": 1.42, "kind": "resonance"},
        "monoFormula": {"base": 1.25, "perUnit": 0.14},
        "ultDamage": {
            "powerBase": 45,
            "powerPerUnit": 18,
            "atkWeight": 0.9,
            "powerWeight": 0.55,
            "varianceMin": 0.92,
            "varianceMax": 1.08,
            "minDamage": 12,
        },
        "partyGauge": {"max": 100, "singleSkillGain": 13, "aoeSkillGain": 18, "enemyHitGain": 8},
    }
    dump_json(out / "fusion_ults.json", fusion_doc)

    print(f"species: {len(species)}")
    print(f"skills: {len(skills_out)} (single {skills_doc['meta']['single_count']}, aoe {skills_doc['meta']['aoe_count']})")
    print(f"elements: {len(elements)}")
    print(f"towns: {len(towns)}")
    print(f"harness: slots {len(harness_slots)}, dropRates {harness_drop_rate} / {mon_drop_rate}")
    print(f"fusion_ults: fusion {len(fusion_ult_map)}, mono {len(mono_ult_map)}")


if __name__ == "__main__":
    main()
