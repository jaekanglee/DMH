# 도트몬스터헌터 — 12종 고유 특성 · 전투 연출 설계서 (`SPECIES_COMBAT_DESIGN`)

> 대상: `godot/` (Godot 4.3) · 기준 `main @ adbaa1e` (PR #7 레벨별 스킬 해금·만렙 50, PR #8 상세창 해금 표시 머지 후)
> 근거 데이터: `godot/data/species.json`(12종) · `skills.json`(27개) · `elements.json`(9속성) · `towns.json`(3마을)
> 근거 코드: `godot/scripts/battle/battle_rules.gd` · `battle/battle.gd` · `defense/defense.gd`
> 협업 경계: **1단계(이 PR)** = 문서 뼈대 + 1층(12종 고유 특성 `trait` 초안·역할군 밸런스) / **2단계(후속 PR, `@leppijil7` 님 측)** = 2층·3층 섹션

---

## 1. 개요와 3층 설계 원칙

### 1.1 목표

12종 도트몹이 같은 스프라이트의 팔레트만 바꿔 끼운 것처럼 보이지 않게, **"어떻게 싸우는가(1층) · 무엇이 보이는가(2층) · 어떻게 움직이는가(3층)"** 세 층으로 구별한다. 종·스킬마다 새 아트 시트를 그리지 않고, 이미 있는 96×96 스프라이트 1장(`m1~m12.png`, `art` 10×10 도트 데이터)과 데이터(`species.json`)에 규칙·연출 파라미터를 쌓는 구조다.

### 1.2 3층 구조

| 층 | 구별하는 것 | 데이터·구현 위치 | 이번 단계 | 담당 |
| --- | --- | --- | --- | --- |
| **1층 — 고유 특성** | 종마다 "어떻게 싸우는가": 역할군·발동 조건·수치 | `species.json` `role`·`trait` → `battle_rules.gd`·`battle.gd`·`defense.gd` | **초안 작성(이 PR)** | 이재강 님 측 (Core) |
| **2층 — 스킬 이펙트** | "무엇이 보이는가": 속성 색 9종 × 모양 태그 5종 VFX 프리셋 | 2단계 PR에서 확정 | `TBD` — 2단계 PR | 레삐질(`@leppijil7`) 님 측 |
| **3층 — 트윈 모션·타격감** | "어떻게 움직이는가": 1장 도트 트윈 4패턴 + 히트스톱·흔들림 | 2단계 PR에서 확정 | `TBD` — 2단계 PR | 레삐질(`@leppijil7`) 님 측 |

### 1.3 설계 원칙

1. **1장 도트 유지** — 종별 아트는 항상 `m{n}.png` 1장(+ `art` 10×10 도트 데이터)이다. 2·3층의 차이는 새 스프라이트가 아니라 코드 트윈·셰이더·파티클·팝업으로만 만든다.
2. **데이터 주도** — 종의 차이는 `species.json`의 `role`·`trait` 값으로만 정의한다. 스크립트에 종 ID 분기(`if species_id == 7` 등)를 두지 않는다.
3. **기존 수식 불변(곱연산 항등)** — `trait`가 없거나 적용 조건이 아니면 지금 수식과 100% 같은 결과가 나와야 한다. 배율 인자의 기본값을 항등값(`1.0`)으로 두고, 기존 상성(`1.5 / 0.75 / 1.0`)·STAB(`×1.18`)·쿨타임(0~3턴)·디펜스 식은 건드리지 않는다.
4. **양쪽 모드 지원** — 1층의 모든 특성은 5v5 턴제와 실시간 타운 디펜스 양쪽에 적용 규칙을 갖는다(§2.7 치환 규칙). 디펜스에서 성립하지 않는 조건(수비 몬스터 피격 등)은 같은 뜻의 디펜스 변수로 치환한다.
5. **확인된 데이터만 기준** — 모든 수치는 `species.json`·`skills.json`·`elements.json`과 `battle_rules.gd`·`defense.gd`의 실제 상수에서 나온 값이다(§6).

---

## 2. 1층 — 12종 역할군 매트릭스 & 고유 특성(`trait`) 초안

### 2.1 역할군 정의 (4종)

| 역할군 | id | 정의 | 특성 방향 | 해당 종 |
| --- | --- | --- | --- | --- |
| 사냥꾼 | `hunter` | 높은 `atk`로 단일기를 몰아 넣는 주력 딜러 | 조건부 화력 증폭(저체력·약화 대상·상성) | 1 불여우 · 8 호박여우 · 10 서리늑대 · 12 금빛용 |
| 수호 | `guardian` | 높은 `hp`·`def`로 버티며 아군·코어를 지킨다 | 피해 감소·약점 완화·파티 보호 | 2 이슬개구리 · 3 솔잎토끼 · 6 조약돌이 |
| 술사 | `caster` | 광역·상성·약화로 여러 적을 흔든다 | 상성 보정·광역 강화·적 약화 | 5 이슬벌레 · 9 안개부엉이 |
| 선봉 | `vanguard` | 높은 `spd`와 개전 기선으로 먼저 판을 연다 | 첫 행동·첫 스킬·추가타 | 4 먼지쥐 · 7 반딧불이 · 11 번개고양이 |

> **코드 확인 메모** — `spd`는 `calc_stats()`에서 계산·저장되지만, 현재 `battle.gd`의 행동 순서(출전 순서대로 1회씩)와 `defense.gd`의 수비 배치·자동 시전 어디에도 쓰이지 않는다. 따라서 `vanguard`의 정체성은 `spd` 수치가 아니라 특성(`first_action`, `battle_start`, `extra_hit`)으로 만든다. `spd`를 턴 순서에 반영하는 것은 별도 결정 사항이며 이 문서 범위 밖이다.

### 2.2 12종 역할군 매트릭스

기본 스탯은 `species.json` 원본(`hp/atk/def/spd`), 합은 네 수치의 단순 합.

| ID | 이름 | 속성 | HP | ATK | DEF | SPD | 합 | 역할군 | 특성명 | 1줄 효과 (턴제 5v5 / 디펜스) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 불여우 | 불 `fire` | 38 | 12 | 8 | 11 | 69 | 사냥꾼 | **불씨** | 내 HP 50% 이하일 때 주는 피해 +15% / 코어 HP 50% 이하일 때 동일 |
| 2 | 이슬개구리 | 물 `water` | 42 | 10 | 11 | 9 | 72 | 수호 | **이슬막** | 약점(번개)에게 받는 피해 -20%(1.5→1.2배) / 코어 피해 -10% |
| 3 | 솔잎토끼 | 풀 `grass` | 44 | 10 | 11 | 9 | 74 | 수호 | **솔잎가호** | 아군 전원 받는 피해 -8% / 코어 피해 -8% |
| 4 | 먼지쥐 | 무 `neutral` | 30 | 9 | 7 | 12 | 58 | 선봉 | **첫발** | 개전 첫 행동 피해 +25% / 방어 첫 시전 피해 +25% |
| 5 | 이슬벌레 | 풀 `grass` | 32 | 8 | 9 | 8 | 57 | 술사 | **끈적이슬** | 맞은 적의 다음 1회 공격 피해 -25% / 맞은 적 이동속도 -25%(1.5초) |
| 6 | 조약돌이 | 땅 `ground` | 42 | 10 | 14 | 6 | 72 | 수호 | **돌껍질** | 받는 피해 -15% / 코어 피해 -15% |
| 7 | 반딧불이 | 번개 `electric` | 33 | 11 | 8 | 14 | 66 | 선봉 | **선제** | 그 전투 첫 스킬 쿨타임 0 / 방어 첫 시전 직후 쿨타임 0으로 1회 더 |
| 8 | 호박여우 | 불 `fire` | 40 | 13 | 9 | 12 | 74 | 사냥꾼 | **불길확산** | 범위 스킬이 적 2마리 이상 적중 시 피해 +20% / 범위 스킬 확률 42%→62% |
| 9 | 안개부엉이 | 어둠 `dark` | 40 | 12 | 10 | 11 | 73 | 술사 | **통찰** | 유리 상성 공격 배율 +0.2(1.5→1.7배) / 동일 |
| 10 | 서리늑대 | 얼음 `ice` | 43 | 13 | 10 | 13 | 79 | 사냥꾼 | **사냥본능** | HP 50% 이하 적에게 주는 피해 +20% / 동일 |
| 11 | 번개고양이 | 번개 `electric` | 41 | 14 | 9 | 15 | 79 | 선봉 | **연쇄번개** | 단일 스킬 사용 시 30% 확률로 가한 피해의 50% 추가 타격 / 동일 |
| 12 | 금빛용 | 용 `dragon` | 54 | 16 | 13 | 13 | 96 | 사냥꾼 | **용린** | 받는 유리 상성 1.5→1.30, 주는 불리 상성 0.75→0.85 / 코어 피해 -15% |

### 2.3 `trait` JSON 스키마 설계안

`species.json`의 각 종 객체에 `role`(문자열)과 `trait`(객체)를 추가한다. **이번 PR에서는 문서만 작성하고 `species.json`은 수정하지 않는다.**

| 키 | 타입 | 필수 | 의미 |
| --- | --- | --- | --- |
| `id` | String | ✓ | 특성 고유 ID(snake_case, 12종에서 유일) |
| `name` | String | ✓ | 특성 표시명(한글 2~4자) |
| `desc` | String | ✓ | UI 1줄 설명. 수치 포함, 디펜스 치환이 다르면 괄호에 병기 |
| `trigger` | String | ✓ | 발동 조건 enum(§2.6-A) |
| `threshold` | float | 조건부 | `hp_below`·`core_hp_below`·`target_hp_below`의 HP 비율 기준(0~1) |
| `effect` | String | ✓ | 효과 enum(§2.6-B) |
| `value` | float \| Dictionary | ✓ | 효과 수치. 비율은 소수(`0.15` = +15%). 확률·배율 복합은 Dictionary |
| `stack` | String | ✓ | 중첩 규칙: `self`(개체별) · `party`(파티 1회) · `max`(최댓값 1개) |
| `modes` | Array[String] | ✓ | 지원 모드. `["turn","defense"]` / `["turn"]` / `["defense"]` |
| `defense` | Dictionary | 조건부 | 디펜스에서 `trigger`·`effect`·`value`가 다를 때만 그 키를 덮어쓴다 |

### 2.4 12종 특성 스펙 (`species.json` 추가안)

아래는 `species.json`의 각 종 객체에 추가할 내용이다(기존 키는 그대로).

**1 불여우 — 불씨**
```json
"role": "hunter",
"trait": {
  "id": "ember", "name": "불씨",
  "desc": "내 HP가 50% 이하일 때 주는 피해 +15% (디펜스: 코어 HP 50% 이하)",
  "trigger": "hp_below", "threshold": 0.5,
  "effect": "damage_dealt_mult", "value": 0.15,
  "stack": "self", "modes": ["turn", "defense"],
  "defense": {"trigger": "core_hp_below"}
}
```

**2 이슬개구리 — 이슬막**
```json
"role": "guardian",
"trait": {
  "id": "dew_veil", "name": "이슬막",
  "desc": "약점 속성에게 받는 피해 -20% (1.5→1.2배) (디펜스: 코어 피해 -10%)",
  "trigger": "take_super_effective",
  "effect": "damage_taken_mult", "value": 0.20,
  "stack": "self", "modes": ["turn", "defense"],
  "defense": {"effect": "core_damage_mult", "value": 0.10}
}
```

**3 솔잎토끼 — 솔잎가호**
```json
"role": "guardian",
"trait": {
  "id": "pine_aegis", "name": "솔잎가호",
  "desc": "아군 전원이 받는 피해 -8% (중첩 불가) (디펜스: 코어 피해 -8%)",
  "trigger": "passive",
  "effect": "party_damage_taken_mult", "value": 0.08,
  "stack": "party", "modes": ["turn", "defense"],
  "defense": {"effect": "core_damage_mult", "value": 0.08}
}
```

**4 먼지쥐 — 첫발**
```json
"role": "vanguard",
"trait": {
  "id": "first_step", "name": "첫발",
  "desc": "개전 첫 행동에 주는 피해 +25% (디펜스: 방어 첫 시전 +25%)",
  "trigger": "first_action",
  "effect": "damage_dealt_mult", "value": 0.25,
  "stack": "self", "modes": ["turn", "defense"],
  "defense": {"trigger": "defense_first_cast"}
}
```

**5 이슬벌레 — 끈적이슬**
```json
"role": "caster",
"trait": {
  "id": "sticky_dew", "name": "끈적이슬",
  "desc": "맞은 적의 다음 1회 공격 피해 -25% (디펜스: 이동속도 -25%, 1.5초)",
  "trigger": "on_hit",
  "effect": "enemy_next_attack_mult", "value": 0.25,
  "stack": "self", "modes": ["turn", "defense"],
  "defense": {"effect": "enemy_slow", "value": 0.25, "duration": 1.5}
}
```

**6 조약돌이 — 돌껍질**
```json
"role": "guardian",
"trait": {
  "id": "stone_shell", "name": "돌껍질",
  "desc": "받는 피해 -15% (디펜스: 코어 피해 -15%)",
  "trigger": "passive",
  "effect": "damage_taken_mult", "value": 0.15,
  "stack": "self", "modes": ["turn", "defense"],
  "defense": {"effect": "core_damage_mult", "value": 0.15}
}
```

**7 반딧불이 — 선제**
```json
"role": "vanguard",
"trait": {
  "id": "initiative", "name": "선제",
  "desc": "그 전투에서 처음 쓰는 스킬의 턴 쿨타임 0 (디펜스: 첫 시전 직후 쿨타임 0으로 1회 더)",
  "trigger": "battle_start",
  "effect": "first_skill_cd_zero", "value": 0,
  "stack": "self", "modes": ["turn", "defense"],
  "defense": {"effect": "first_cast_double"}
}
```

**8 호박여우 — 불길확산**
```json
"role": "hunter",
"trait": {
  "id": "wildfire", "name": "불길확산",
  "desc": "범위 스킬이 적 2마리 이상에게 적중하면 피해 +20% (디펜스: 범위 스킬 확률 42%→62%)",
  "trigger": "aoe_hit_2plus",
  "effect": "damage_dealt_mult", "value": 0.20,
  "stack": "self", "modes": ["turn", "defense"],
  "defense": {"effect": "aoe_chance_flat", "value": 0.20}
}
```

**9 안개부엉이 — 통찰**
```json
"role": "caster",
"trait": {
  "id": "insight", "name": "통찰",
  "desc": "유리 상성으로 공격할 때 상성 배율 +0.2 (1.5→1.7배)",
  "trigger": "deal_super_effective",
  "effect": "element_mult_bonus", "value": 0.20,
  "stack": "self", "modes": ["turn", "defense"]
}
```

**10 서리늑대 — 사냥본능**
```json
"role": "hunter",
"trait": {
  "id": "hunt_instinct", "name": "사냥본능",
  "desc": "HP가 50% 이하인 적에게 주는 피해 +20%",
  "trigger": "target_hp_below", "threshold": 0.5,
  "effect": "damage_dealt_mult", "value": 0.20,
  "stack": "self", "modes": ["turn", "defense"]
}
```

**11 번개고양이 — 연쇄번개**
```json
"role": "vanguard",
"trait": {
  "id": "chain_bolt", "name": "연쇄번개",
  "desc": "단일 스킬 사용 시 30% 확률로 가한 피해의 50%를 한 번 더 입힌다",
  "trigger": "single_skill_hit",
  "effect": "extra_hit", "value": {"chance": 0.30, "mult": 0.50},
  "stack": "self", "modes": ["turn", "defense"]
}
```

**12 금빛용 — 용린**
```json
"role": "hunter",
"trait": {
  "id": "dragon_scale", "name": "용린",
  "desc": "받는 유리 상성 1.5→1.30, 주는 불리 상성 0.75→0.85 (디펜스: 코어 피해 -15%)",
  "trigger": "passive",
  "effect": "element_mult_scale", "value": {"strong": 1.30, "resisted": 0.85},
  "stack": "self", "modes": ["turn", "defense"],
  "defense": {"effect": "core_damage_mult", "value": 0.15}
}
```

### 2.5 종별 특성 · 스킬 해금 곡선 시너지 메모

각 종의 해금표는 `battle_rules.gd → SKILL_UNLOCK_TABLE`(Lv.1/3/5/8/10/14/18/22) + `species.json`의 `single`·`aoe`·`extraPouch`에서 그대로 뽑았다. `extraPouch` 유래 스킬(Lv.8·18·22)은 자동 장착되지 않고 주머니에만 들어가므로 수동 장착(`swap_skill`)해야 쓴다.

| 종 | 특성이 커지는 해금 지점 | 메모 |
| --- | --- | --- |
| 1 불여우 | Lv.5 화염고리(cd2) · Lv.10 화염창(cd1) · Lv.14 용암분출(cd2) | Lv.1~4엔 cd0 기본기(몸통박치기 → Lv.3 불씨탄)라 HP 50% 이하에서도 조건이 끊기지 않는다. 저체력에서 Lv.14 용암분출(불 속성 STAB ×1.18)과 곱연산. |
| 2 이슬개구리 | Lv.3 물방울화살 · Lv.10 수압관통 · Lv.14 해일충격(cd2) | 번개 상대(번개고양이·반딧불이, 상성 1.5배)를 1.2배로 낮춘다. 스타터 3종 중 번개 상대에게 가장 단단하다. |
| 3 솔잎토끼 | 전 구간 공통 아군 오라 | Lv.1부터 발동. 5인 파티 전원의 피격 피해를 8% 낮춘다. 같은 특성 2마리여도 1회만. 조약돌이 돌껍질(-15%)과는 곱연산(0.85 × 0.92 = 0.782). |
| 4 먼지쥐 | Lv.5 지진파(광역) · Lv.8 어둠발톱 | Lv.3 질풍송곳니(위력 36, cd0)로 첫 턴부터 +25%를 붙이기 좋다. 1전투 1회·첫 행동 한정이라 매 턴 재발동하지 않는다. |
| 5 이슬벌레 | Lv.5 잎사귀회오리 · Lv.14 물보라파동 · Lv.18 가시덤불진(광역) | 광역기로 여러 적에게 동시에 약화를 깐다. 턴제에선 적이 그 약화를 다음 공격 1회에 소모하고 해제, 디펜스에선 실시간 둔화(1.5초). |
| 6 조약돌이 | 전 구간 공통 | DEF 14(전체 1위)·SPD 6(전체 최하)과 곱연산. 디펜스 코어 피해 감소 계열 중 최댓값(15%). |
| 7 반딧불이 | Lv.5 방전파동(cd2) · Lv.14 천둥폭발(cd2) | Lv.1~4엔 cd0 스킬뿐이라 특성이 할 일이 없다(전투 시작 시 모든 쿨타임 0). Lv.5부터 cd2 광역기를 첫 턴에 쓰고 다음 턴에도 다시 쓰는 식으로 체감. |
| 8 호박여우 | Lv.5 화염고리 · Lv.14 암흑파동 · Lv.18 용암분출(extraPouch) | Lv.1 불씨탄(위력 35, cd0)이라 중반 단일 화력이 이미 높다. 범위기는 적 2마리 이상일 때만 +20%. |
| 9 안개부엉이 | Lv.1 깨물기(어둠→무 유리) · Lv.10 얼음송곳(얼음→용 유리) | 디펜스도 `GameData.element_multiplier()`를 거치므로 같은 배율 보정이 그대로 적용된다. Lv.3 어둠발톱(위력 44)은 초반부터 강하다. |
| 10 서리늑대 | Lv.1 얼음송곳(위력 38)부터 전 구간 | 마무리형. Lv.5 서리폭풍으로 여러 적을 50% 이하로 깎은 뒤 단일기로 받는다. |
| 11 번개고양이 | Lv.1 전격침(위력 37)부터 전 구간 | Lv.3 번개엄니(위력 50)·Lv.10 질풍송곳니(cd0)까지 단일기 화력이 높아, 기대값 +15%(0.30 × 0.50)가 매 턴 단일기마다 붙는다. |
| 12 금빛용 | Lv.1 용의일격(위력 52)부터 전 구간 | Lv.1~4엔 cd1 스킬뿐이라 실질 제한이 없고, Lv.5 용의숨결(cd3, 실질 2턴 휴식)이 첫 제약. 약점은 얼음(1.5→1.3으로 완화). |

> **현행 턴 쿨타임 동작 메모** — `battle.gd`는 적군 턴이 끝날 때 모든 아군 스킬 쿨타임을 1씩만 깎는다(원본 `index.html`과 동일). 그래서 `turnCooldown 1` 스킬은 다음 아군 턴에 바로 0이 되어 **실질 제한이 없고**, 2 이상부터 한 턴을 쉰다(`cd2` = 1턴 휴식, `cd3` = 2턴 휴식). 이 문서의 특성 수치는 이 동작을 전제로 잡았다(예: 반딧불이 선제가 의미를 갖는 것은 cd2 스킬부터).

### 2.6 트리거·효과 열거형 (구현 계약)

**A. `trigger` — 발동 조건**

| trigger | 조건 | 판정 시점 |
| --- | --- | --- |
| `passive` | 상시 | 피해 계산 시 |
| `hp_below` | 공격자 자신의 HP 비율 ≤ `threshold` | 공격 피해 계산 시 |
| `core_hp_below` | (디펜스) 코어 HP 비율 ≤ `threshold` | 수비 피해 계산 시 |
| `target_hp_below` | 대상(방어자)의 HP 비율 ≤ `threshold` | 공격 피해 계산 시 |
| `first_action` | 자신의 그 전투 첫 행동 | 아군 턴 첫 스킬 사용 시 |
| `defense_first_cast` | (디펜스) 그 방어의 첫 자동 시전 | `_defender_cast()` 첫 호출 |
| `battle_start` | 전투 시작 1회 | 그 전투 첫 스킬 사용 시 |
| `on_hit` | 자신의 스킬이 적을 맞혔을 때 | 피해 적용 직후 |
| `aoe_hit_2plus` | 범위 스킬이 적 2마리 이상 적중 | 범위 스킬 피해 계산 시 |
| `deal_super_effective` | 유리 상성(`mult = 1.5`)으로 공격할 때 | 상성 배율 계산 시 |
| `take_super_effective` | 유리 상성(`mult = 1.5`) 공격을 받을 때 | 상성 배율 계산 시 |
| `single_skill_hit` | 단일 스킬 피해를 입혔을 때 | 단일 피해 적용 직후 |

**B. `effect` — 효과와 수식**

| effect | 수식 | 적용 지점 |
| --- | --- | --- |
| `damage_dealt_mult` | `dmg × (1 + value)` | `do_side_dmg()` · `_defender_cast()` |
| `damage_taken_mult` | `dmg × (1 − value)` | `do_side_dmg()` |
| `party_damage_taken_mult` | 아군 전원 피해 `× (1 − value)` | `do_side_dmg()` (방어자가 아군일 때) |
| `element_mult_bonus` | 유리 상성 배율 `+= value` (1.5 → 1.7) | 상성 배율 계산 |
| `element_mult_scale` | 유리 `min(mult, value.strong)`, 불리 `max(mult, value.resisted)` | 상성 배율 계산 |
| `first_skill_cd_zero` | 그 전투 첫 스킬의 쿨타임을 0으로 | `battle.gd` `_trigger_ally_skill()` 쿨타임 설정 |
| `extra_hit` | 확률 `value.chance`로 가한 피해 `× value.mult` 추가 | 단일 피해 적용 직후 |
| `enemy_next_attack_mult` | 맞은 적의 다음 1회 공격 피해 `× (1 − value)` | 적군 턴 공격 계산 |
| `core_damage_mult` | 코어 피해 `× (1 − value)` · 수비 전원 중 **최댓값 1개만**(`stack: max`) | `defense.gd` 코어 피해 라인 |
| `enemy_slow` | 적 이동속도 `× (1 − value)`, `duration`초 | `defense.gd` 적 이동 라인 |
| `aoe_chance_flat` | 범위 스킬 선택 확률 `+ value` (0.42 → 0.62) | `_defender_cast()` |
| `first_cast_double` | 첫 시전 직후 쿨타임 0으로 1회 더 시전 | `_defender_cast()` |

### 2.7 양쪽 모드 적용 방식

**치환 규칙 (턴제 → 디펜스)**

| 턴제 개념 | 디펜스에서 | 이유 |
| --- | --- | --- |
| 자신의 HP | **코어 HP** | 디펜스 수비 몬스터는 피격당하지 않는다(`defense.gd`에 수비 HP 차감 코드 없음). |
| 받는 피해 | **코어가 받는 피해** | 같은 이유. `core_damage_mult`로 치환하고 `stack: max`로 최댓값 1개만 적용. |
| 턴 쿨타임 | **초 쿨타임**(`스킬 cd × 0.72`) | 디펜스는 실시간. `DEFENDER_CD_SCALE = 0.72`. |
| 적 2마리 이상 적중 | **범위 스킬 선택 확률**(`AOE_CHANCE = 0.42`) | 디펜스 범위 스킬은 이미 반경 내 전원 타격이라 대상을 고르지 않는다. |
| 첫 행동 | **그 방어의 첫 시전** | 디펜스는 웨이브가 하나의 연속 흐름. |

**모드별 적용 한계 (1차 구현)**

- **적용 대상은 아군(출전 몬스터·수비 몬스터)만.** 야생 적·습격 적은 특성을 쓰지 않는다. 난이도 변화를 분리하고, `defense.gd`의 습격 적이 축소 딕셔너리(`speciesId`, `el`, `level`, `hp`, `speed` 등)라 통일이 필요하기 때문이다.
- **융합 궁극기·지휘 스킬에는 적용하지 않는다.** 융합 궁극기는 `resolve_fusion_ult()`의 파티 합산 식, 지휘 스킬은 고정 `-24`라 종별 배율을 곱하지 않는다.
- **디펜스 피해식에는 STAB(×1.18)가 없다.** STAB는 `do_side_dmg()`에만 있고 `_defender_cast()` 식에는 없다. 1층 특성은 이 차이를 건드리지 않는다(디펜스 배율은 특성 자체 효과로만).
- **아군 오라(`stack: party`)는 그 특성을 가진 아군이 전장에 살아 있을 때만 유효하다.** 같은 특성 2마리가 출전해도 1회만 적용.
- **런타임 상태는 저장 대상 `mon`이 아니라 전투 유닛 래퍼에 둔다.** `battle.allies[i]`·`battle.enemies[i]`·`defense.enemies[i]`에 `first_done`, `weakened`, `slow_t` 같은 1전투 한정 플래그를 둔다. `GameState.party`의 `mon` 딕셔너리를 오염시키지 않는다(세이브 오염 방지).
- **임계값 판정은 비율로 한다.** `hp / maxHp <= threshold` — 레벨·IV·신뢰도·하네스로 최대 HP가 달라져도 같은 기준이 되게 한다.

**코드 훅 (제안 시그니처)**

```gdscript
# battle_rules.gd — 신규 정적 헬퍼 (종 ID 분기 없음, species.json 데이터만 읽는다)
static func trait_of(species_id: int) -> Dictionary      # species.json → trait 블록. 없으면 {}
static func trait_desc(species_id: int) -> String        # UI 1줄 (trait.desc)

# do_side_dmg에 선택 인자 1개 추가 — 비어 있으면 지금과 100% 동일 결과
static func do_side_dmg(att: Dictionary, def: Dictionary, power: float, el: String,
        is_ult: bool = false, mods: Dictionary = {}) -> Dictionary
#   mods = {
#     "att_mult": 1.0,      # damage_dealt_mult 계열 합성값
#     "def_mult": 1.0,      # damage_taken_mult · party_damage_taken_mult 합성값
#     "el_bonus": 0.0,      # 유리 상성일 때 더할 값 (insight)
#     "el_strong": 0.0,     # 유리 상성 상한 (dragon_scale, 0이면 미적용)
#     "el_resisted": 0.0,   # 불리 상성 하한 (dragon_scale, 0이면 미적용)
#   }
```

- 배율 합성은 호출 측(`battle.gd`)이 유닛 목록을 보고 계산해 `mods`로 넘긴다. `do_side_dmg()`는 지금처럼 `att`·`def` 딕셔너리만 아는 순수 함수로 둔다.
- 디펜스는 `_defender_cast()`의 두 피해 줄(단일 `maxf(5.0, round((atk*1.15 + power*0.5) * mult))`, 범위 `maxf(4.0, round((atk*0.9 + power*0.42) * mult))`)과 코어 피해 줄(`core_hp -= 8.0 + level*2.0`)·이동 줄(`e.speed * dt`)·`AOE_CHANCE`·`DEFENDER_CD_SCALE`만 건드린다.

### 2.8 초반(1~7) vs 중후반(8~12) 밸런스 의도

| 구분 | 기본 스탯 합 | Lv.1 첫 스킬 | 특성 방향 | 설계 의도 |
| --- | --- | --- | --- | --- |
| 초반 1~7 | 57~74 (평균 66.9) | 전원 `몸통박치기`(위력 26, 무속성, cd0) | 생존·기선·약점 대응 — 수호 3 · 선봉 2 · 사냥꾼 1 · 술사 1 | 낮은 위력을 특성·상성·파티 보호로 메운다. 스타터 3종(불여우·이슬개구리·솔잎토끼)이 사냥꾼·수호(개인)·수호(파티)로 갈려 같은 스탯대(69~74)에서도 특성으로 차별화된다. |
| 중후반 8~12 | 73~96 (평균 80.2) | 전원 속성 단일기(위력 32~52, STAB 적용) | 화력 증폭 — 사냥꾼 3 · 술사 1 · 선봉 1, **수호 없음** | Lv.1부터 `몸통박치기`가 없고 속성 주력기로 시작해 초반보다 한 발 앞선 화력을 낸다. 대신 수호 역할이 비어 있어 파티에 초반 수호(2·3·6)를 섞어야 한다. |

**Lv.50 만렙에서의 의미** — 실제 `calc_stats()` 식(`maxHp = round((hp + (lv−1)×6 + iv×1.1)×tm) + 하네스`, `atk +2.1/lv`, `def +1.7/lv`, `spd +1.4/lv`)으로 Lv.50·IV 15·신뢰도 0 기준을 계산하면 12종이 HP 340~364(최대 차 7%) · ATK 118~126(7%) · DEF 96~103(7%) · SPD 75~84(12%) 안으로 모인다. 기본 스탯 편차가 레벨 성장에 눌리므로 **고레벨에서는 종을 갈라 놓는 것이 기본 스탯이 아니라 특성과 스킬·속성**이다. 그래서 초반 종에도 후반까지 쓰이는 범용 특성(수호·상성)을 배치했다.

**Lv.1~22 스킬 해금 곡선과의 시너지**

- 해금 레벨은 `1(기본기) → 3(1차 단일) → 5(1차 광역) → 8(보조1) → 10(2차 단일) → 14(2차 광역) → 18(보조2) → 22(보조3)`, 만렙 `Lv.50`.
- Lv.22에 8종(종 1·2·3·12)의 스킬 구성이 완성되고, **Lv.22~50 구간에는 새 스킬 해금이 없다.** 이 구간의 성장 체감은 스탯(레벨 보정)·하네스·신뢰도와 특성으로 나온다.
- **미확정 아이디어 — 특성 각성 (이번 PR 범위 아님, 구현 약속 아님)**: Lv.30·Lv.50에 각성 단계를 두어 `trait.value`를 1.5배(1각성)·2.0배(2각성)로 올리거나 문장을 하나 더 붙인다(예: 불여우 불씨 Lv.30 → HP 65% 이하 +20%, Lv.50 → 피해 +25%). 데이터 키(`traitAwaken` 등)와 수치는 **미확정**이므로 확정 전까지 아무 키도 넣지 않는다. Lv.22 이후의 빈 구간을 채울 후보로만 기록한다.

---

## 3. 2층 — 스킬 이펙트 (속성 색 9종 × 모양 태그 5종)

> **TBD — 레삐질(`@leppijil7`) 님 측 2단계 PR에서 작성.**
>
> 2단계 PR에서 채울 범위: `elements.json`의 속성 색 9종과 모양 태그 5종 조합의 VFX 프리셋 스펙. 이번 1단계 PR에서는 이 섹션의 내용을 채우지 않는다(충돌 방지).

---

## 4. 3층 — 1장 도트 트윈 모션 4패턴 (`lunge`/`cast`/`jump`/`roar`) & 타격감

> **TBD — 레삐질(`@leppijil7`) 님 측 2단계 PR에서 작성.**
>
> 2단계 PR에서 채울 범위: 1장 도트 트윈 모션 4패턴 `lunge` / `cast` / `jump` / `roar`와 히트스톱·흔들림 파라미터 스펙. 이번 1단계 PR에서는 이 섹션의 내용을 채우지 않는다(충돌 방지).

---

## 5. 단계별 구현 로드맵

| 단계 | 범위(파일) | 내용 | 완료 기준 | 담당 |
| --- | --- | --- | --- | --- |
| **0. 이 PR** | `godot/docs/SPECIES_COMBAT_DESIGN.md` | 문서 뼈대 + 1층 초안 | 문서 머지, `species.json` 무변경 | 이재강 님 측 |
| **1. 데이터** | `godot/data/species.json` · (검증 테스트) | 12종에 `role`·`trait` 추가. `GameData` 로드 검증 규칙(필수 키·허용 enum·`value` 범위) | 12종 필수 키 100%, 허용 enum 외 값 0, JSON 파싱 오류 0 | 이재강 님 측 (별도 소형 PR — MIGRATION_SPEC §5.3) |
| **2. 코어(턴제)** | `godot/scripts/battle/battle_rules.gd` · `battle.gd` | `trait_of()`·`trait_desc()`, `do_side_dmg(..., mods)` 선택 인자, `battle.gd` 유닛 래퍼 플래그(`first_done`·`weakened`)와 조건 평가 | `mods={}`일 때 기존 피해 결과와 100% 동일(회귀 0). 12종 특성 단위 테스트 통과 | 이재강 님 측 (Core) |
| **3. 코어(디펜스)** | `godot/scripts/defense/defense.gd` | 치환 규칙(§2.7) 적용: `core_damage_mult`(최댓값), `first_cast_double`, `aoe_chance_flat`, `enemy_slow`, `defense_first_cast` | 헤드리스 시뮬레이션: 12종 각각 특성 발동·미발동 차이 확인 | 이재강 님 측 (Core) |
| **4. 연출(2층)** | (2단계 PR에서 확정) | 속성 색 9 × 모양 태그 5 VFX 프리셋 | 2층 스펙 확정·프리셋 1개 이상 시연 | 레삐질 님 측 |
| **5. 모션·타격감(3층)** | `godot/scripts/battle/unit_view.gd` 등 (2단계 PR에서 확정) | 트윈 4패턴 + 히트스톱·흔들림 | 4패턴 동작 확인 | 레삐질 님 측 |
| **6. UI 표시** | `godot/scripts/ui/` · `scenes/ui/` | `MonsterDetailPanel`에 특성 1줄(`trait_desc`) 표시, 전투 중 발동 팝업·아이콘 | 상세창 12종 특성 표시, 발동 시 1줄 안내 | 레삐질 님 측(Gear/UI)과 협의 |
| **7. 밸런스 검증** | 헤드리스 테스트(임시) | 종별 1v1·5v5·디펜스 시뮬레이션으로 승률·딜 비중 확인 → 수치는 `species.json`만 수정 | 밸런스 조정이 데이터 수정만으로 끝남 | 이재강 님 측 |

> **의존 관계** — 1(데이터) → 2·3(코어)이 먼저다. 4·5(연출·모션)는 특성·스킬 ID와 무관하게 병렬로 진행할 수 있고, 6(UI 표시)은 1의 `trait` 키가 머지된 뒤에 붙는다.

---

## 6. 이번 PR에서 확인한 코드·데이터 사실 (근거)

- `species.json`: 12종(ID 1~12). 속성 분포 불 2(1·8) · 물 1(2) · 풀 2(3·5) · 무 1(4) · 땅 1(6) · 번개 2(7·11) · 얼음 1(10) · 어둠 1(9) · 용 1(12).
- `elements.json`: 9속성, 유리 1.5배 / 불리 0.75배 / 중립 1.0배. 약점 관계(역방향): 불←물, 물←번개, 풀←불, 번개←땅, 땅←풀, 얼음←불, 어둠←용, 용←얼음, 무←어둠.
- `skills.json`: 27개(단일 15 · 범위 12). `turnCooldown` 0~3, 최대 `turnCooldown 3`은 `starBreath`(용의숨결) 1개뿐.
- `battle_rules.gd`: `MAX_LEVEL = 50`, `SKILL_UNLOCK_TABLE` = Lv.1/3/5/8/10/14/18/22, `NORMAL_SKILL_MULT = 0.42`, `ULT_EXTRA_MULT = 1.35`, `STAB_MULT = 1.18`. STAB는 `do_side_dmg()`에만 있고 `defense.gd`의 `_defender_cast()`에는 없다.
- `battle.gd`: 적 공격 위력 `ENEMY_ATTACK_POWER = 18.0`. 전투 시작 시 모든 아군 스킬 쿨타임 0. 쿨타임 감소는 적군 턴 종료 시 모든 아군 스킬에 대해 1씩 1회. `spd` 미사용.
- `defense.gd`: `CORE_HP = 120`, `DEFENDER_CD_SCALE = 0.72`, `AOE_CHANCE = 0.42`, 코어 피해 `8 + lv×2`, 적 `maxHp = round(55 + lv×16)`, 지휘 스킬 `-24`(반경 78), 수비 최대 6.
- `towns.json`: 마을별 습격 레벨 `gold [2,4]` · `harbor [4,6]` · `highland [5,8]`, 웨이브 `7 + 보유 거점 수×2`.
