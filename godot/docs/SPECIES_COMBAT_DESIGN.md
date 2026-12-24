# 도트몬스터헌터 — 12종 고유 특성 · 전투 연출 설계서 (`SPECIES_COMBAT_DESIGN`)

> 대상: `godot/` (Godot 4.3) · 기준 `main @ 8074a1c` (PR #9 1단계 문서, PR #10 AV 개별 턴제, PR #11 전투 무대·대상 지정, PR #12 포지션·진형 머지 후)
> 근거 데이터: `godot/data/species.json`(12종) · `skills.json`(27개) · `elements.json`(9속성) · `towns.json`(3마을) · `fusion_ults.json`
> 근거 코드: `godot/scripts/battle/battle_rules.gd` · `battle/battle.gd` · `battle/unit_view.gd` · `defense/defense.gd` · `defense/defense_field.gd`
> 협업 경계: **1단계(PR #9)** = 문서 뼈대 + 1층(12종 고유 특성 `trait` 초안·역할군 밸런스) / **2단계(이 PR, 레삐질 님 측)** = §3 2층 VFX 프리셋 + §4 3층 트윈 모션 4패턴·타격감 (문서 전용, 코드·JSON 무변경)
>
> **기준 main 갱신 메모 (2단계 PR)** — PR #10~#12로 `main`이 `bbfba15` 이후 전진했다. 현재 코드 사실: ① 턴 순서는 `battle_rules.gd`의 AV 개별 턴제(`AV_BASE = 10000`, `av = 10000 / spd`)라 `spd`가 턴 순서에 쓰인다. ② 출전은 앞열 2 + 후열 3의 5슬롯 진형(`FORMATION_SLOTS`)이고 앞열 탱커 피해 ×0.88이다. ③ `species.json`의 `role` 값은 `tank` / `ranged` / `support` 3종이다. ④ 단일 스킬은 생존 적이 2마리 이상이면 대상을 직접 고른다. §2(1층) 본문은 상대 측 1층 데이터 PR에서 이 차이와 비차단 메모 1~4번을 함께 반영하기로 되어 있어 이번 2단계 PR에서는 건드리지 않는다.

---

## 1. 개요와 3층 설계 원칙

### 1.1 목표

12종 도트몹이 같은 스프라이트의 팔레트만 바꿔 끼운 것처럼 보이지 않게, **"어떻게 싸우는가(1층) · 무엇이 보이는가(2층) · 어떻게 움직이는가(3층)"** 세 층으로 구별한다. 종·스킬마다 새 아트 시트를 그리지 않고, 이미 있는 96×96 스프라이트 1장(`m1~m12.png`, `art` 10×10 도트 데이터)과 데이터(`species.json`)에 규칙·연출 파라미터를 쌓는 구조다.

### 1.2 3층 구조

| 층 | 구별하는 것 | 데이터·구현 위치 | 이번 단계 | 담당 |
| --- | --- | --- | --- | --- |
| **1층 — 고유 특성** | 종마다 "어떻게 싸우는가": 역할군·발동 조건·수치 | `species.json` `role`·`trait` → `battle_rules.gd`·`battle.gd`·`defense.gd` | **초안 작성 (PR #9)** | 이재강 님 측 (Core) |
| **2층 — 스킬 이펙트** | "무엇이 보이는가": 속성 색 9종 × 모양 태그 5종 VFX 프리셋 | `skills.json` `shape`·`elements.json` 색 9종·`vfx_presets.json`(신규 제안) → `battle.gd`·`defense.gd`·`defense_field.gd` | **확정 — §3 (2단계 PR)** | 레삐질 님 측 (설계) · 이재강 님 측 (Core 구현) |
| **3층 — 트윈 모션·타격감** | "어떻게 움직이는가": 1장 도트 트윈 4패턴 + 히트스톱·흔들림 | `unit_view.gd` 트윈·`motion_presets.json`(신규 제안) → `battle.gd` 흔들림·히트스톱 | **확정 — §4 (2단계 PR)** | 레삐질 님 측 (설계) · 이재강 님 측 (Core 구현) |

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

> **작성: 레삐질 님 측 (2단계 PR).** 이번 PR은 문서 전용으로 `skills.json`·`battle.gd`·`defense.gd`·`unit_view.gd`를 수정하지 않는다. 구현 PR의 소유 경계는 `MIGRATION_SPEC.md` §5.2(Core = `scripts/battle`·`scripts/defense`, 데이터 JSON = 별도 소형 PR)를 따르며 코드 훅은 상대 측과 별도 조율한다.

### 3.1 원칙

1. **1장 도트 + 코드 드로잉** — 새 스프라이트·아틀라스는 만들지 않는다. 기존 `m{n}.png` 1장 위에 `Line2D`·`Polygon2D`·`GPUParticles2D`와 기존 `_popup`(Label)만으로 만든다.
2. **색은 속성 9종에서만** — `elements.json → elements.<id>.color`가 main 색이다. 밝은 톤 `light`(흰색 55% 혼합)와 어두운 톤 `dark`(검정 35% 혼합)는 main에서 계산한다(§3.2 표). 새 속성 색을 정의하지 않는다.
3. **모양은 `shape` 태그 5종에서만** — 스킬의 `shape`(`bolt` / `strike` / `burst` / `wave` / `field`) 하나로 레이어 구성·수명·형태가 정해진다. 스크립트에 종 ID·스킬 ID 분기를 두지 않는다(1층 설계 원칙 2와 동일).
4. **9 × 5 = 45조합 전부를 같은 규칙으로** — 프리셋은 `shape` 5개 × `element` 9개 조합으로 만들고, 속성은 색·입자 형태만 바꾼다. 실제 27개 스킬은 그중 27조합을 쓴다(§3.5).
5. **양쪽 모드 지원** — 5v5 턴제와 실시간 디펜스는 같은 `shape`·`element` 프리셋을 쓰고, 수명만 모드별로 따로 둔다(§3.4 `defense_life`). 야생 적·습격 적 공격에는 2층 프리셋을 적용하지 않는다(1층의 "아군만 특성"과 같은 기준).
6. **시각 전용·비동기** — 피해 계산·HP 차감은 지금처럼 호출 안에서 즉시 끝내고, 이펙트는 결과에 관여하지 않는다.
7. **배속** — 모든 수명·트윈 시간은 `speed`(1x/2x)로 나눈다(`/ speed`). 최소 수명 0.05초.
8. **궁극기는 별도** — 융합·단일 속성 궁극기(`battle.gd _fire_ult`)는 `fusion_ults.json`의 `col1`·`col2`를 그대로 쓰는 기존 연출을 유지하고 2층 프리셋 대상이 아니다.

### 3.2 속성 팔레트 9종 (근거: `elements.json`)

| 속성 id | 이름 | main | light | dark | 입자 형태 `particle` | 유리 상성 대상 |
| --- | --- | --- | --- | --- | --- | --- |
| `neutral` | 무 | `#7d8590` | `#c4c8cd` | `#51565e` | `dot` | — |
| `grass` | 풀 | `#3c9445` | `#a7cfab` | `#27602d` | `leaf` | 땅 |
| `fire` | 불 | `#d94a2b` | `#eeaea0` | `#8d301c` | `ember` | 풀·얼음 |
| `water` | 물 | `#2c74c7` | `#a0c0e6` | `#1d4b81` | `drop` | 불 |
| `electric` | 번개 | `#c49300` | `#e4ce8c` | `#7f6000` | `spark` | 물 |
| `ground` | 땅 | `#8f6338` | `#cdb9a5` | `#5d4024` | `shard` | 번개 |
| `ice` | 얼음 | `#3ba3c4` | `#a7d6e4` | `#266a7f` | `crystal` | 용 |
| `dark` | 어둠 | `#5a3478` | `#b5a4c2` | `#3b224e` | `wisp` | 무 |
| `dragon` | 용 | `#a82868` | `#d89ebb` | `#6d1a44` | `star` | 어둠 |

- `light = main.lerp(#ffffff, 0.55)`, `dark = main.lerp(#000000, 0.35)` (8비트 반올림). 예: 불 `#d94a2b` → `#eeaea0` / `#8d301c`.
- 색 분담은 모든 모양에서 같다: 레이어 1 = main, 레이어 2 = light, 바깥선·잔상 = dark(alpha 0.6). 피해 팝업 글자색은 지금처럼 main(§4.5).

### 3.3 모양 태그 5종 정의

| 태그 | 한글 | 한 줄 정의 | 레이어 실루엣 | 턴제 대상 | 디펜스 처리 |
| --- | --- | --- | --- | --- | --- |
| `bolt` | 탄 | 단일 원거리 발사체 | 발사체 1개 + 명중 스파크·소형 링 | 단일 스킬 1체 | 최근접 1체, 기존 `line` 대체 |
| `strike` | 타격 | 단일 접촉 타격 | 대상 위 45° 베기 호 + 충격별 | 단일 스킬 1체 | 최근접 1체, 기존 `line` 대체 |
| `burst` | 폭발 | 광역 순간 폭발 | 대상마다 방사형 스파이크 + 코어 + 확산 링 | 생존 적 전원 | 최근접 대상 중심, 반경 `skills.json radius` |
| `wave` | 파동 | 광역 확산 파동 | 무리 중심 이중 링 + 대상 잔상 링 | 생존 적 전원 | 최근접 대상 중심, 반경 `skills.json radius` |
| `field` | 장판 | 광역 장악(회오리·장판·눈보라·숨결) | 반투명 영역 + 입자 + 펄스 링 | 생존 적 전원 | 최근접 대상 중심, 반경 `skills.json radius` |

- 5종은 기존 `battle.gd` 연출 코드에서 이미 쓰던 두 축(단일/범위 × 투사체/접촉/링/폭발)을 그대로 확장한 것이다. 새 물리 엔진·셰이더는 필요 없다.

### 3.4 모양별 프리셋 파라미터 (1x 기준, 무대 로컬 px)

| 항목 | `bolt` | `strike` | `burst` | `wave` | `field` |
| --- | --- | --- | --- | --- | --- |
| 수명 `life`(턴제) | 0.20 | 0.14 | 0.30 | 0.36 | 0.55 |
| 수명 `defense_life`(디펜스) | 0.18 | 0.12 | 0.26 | 0.32 | 0.45 |
| 대상 `target` | `single` | `single` | `all` | `all` | `all` |
| 레이어 1 | 발사체: 폭 2.6 · 길이 14 · 꼬리 16 | 베기 호: 길이 22 · 폭 3.0 · 각도 45° · 0.12s | 방사 스파이크: 8갈래 · 길이 16 · 0.14s | 이중 링: 바깥 main 폭 3.0 / 안쪽 light 폭 1.6 · r 0.50→1.00(최대 70) | 반투명 영역: 96×46 · alpha 0.16 · 0.55s |
| 레이어 2 | 명중 스파크: 4갈래 · r 12 · 0.14s | 충격별: 6갈래 · r 14 · 0.10s | 코어 원: r 6→20 · 0.20s | 대상 잔상 링: r 62 · 0.42s (기존 `_ring_fx` 62 유지) | 입자 10개(속성 `particle`) · 0.50s |
| 레이어 3 | 명중 링: r 10→22 · 0.18s | — | 확산 링: r 14→34 · 0.30s | — | 펄스 링: r 20→48 · 0.40s |
| 모션(§4) | `cast` | `lunge` | `jump` | `cast` | `roar` |
| 화면 흔들림 `shake` | 1.4 | 2.0 | 3.4 | 2.6 | 2.2 |
| 히트스톱 `hitstop` | 0.03 | 0.04 | 0.05 | 0.05 | 0.04 |
| 넉백 `knockback` | 3px | 3px | 2px | 2px | 2px |
| 디펜스 `effects` 타입 | `line` 대체(`bolt`) | `line` 대체(`strike`) | `aoe`(반경 `radius`, 0.26s) | `aoe`(반경 `radius`, 0.32s) | `field`(신규 type, 96×46 + 반경 `radius`, 0.45s) |

- **현재 코드 기준값과의 관계**: 지금 `battle.gd`는 단일 스킬에 `_proj_fx`(Line2D 폭 3.0 · 수명 `0.26/speed`)를, 범위 스킬에 `_ring_fx(…, 62.0, …, 0.42/speed)`를 속성 색 하나로 그린다. 위 프리셋은 그 두 함수를 5종 모양으로 나눈 것이다. 기존 값(62px 링·3px 선)을 `wave`·`bolt`에 그대로 이어받아 회귀 체감을 줄였다.
- **무대 좌표**: 턴제는 640×360 뷰포트에서 유닛 원점 = 발밑 중앙(`unit_view.gd`), `UNIT_SCALE = 0.55`(96×96 → 52.8px), `STAGE_X_SCALE = 4.2`·`STAGE_Y_SCALE = 1.32`. 디펜스는 160×144 논리 좌표에 `FIELD_SCALE = 1.9`. 표의 px는 유닛 로컬(부모 스케일 전) 기준이다.
- **타격 시점**: `bolt`는 발사체가 대상에 닿는 순간(수명 0.20초 중 약 0.14초), 나머지는 레이어 1이 피크에 닿는 순간(0.04~0.06초)에 피해 팝업·플래시를 낸다. 피해 수치는 계산 즉시 확정되므로 표시 순서만 연출용이다.

### 3.5 27개 스킬 `shape` 매핑 (근거: `skills.json`)

`skills.json`의 각 스킬 객체에 `shape` 키(문자열, `bolt|strike|burst|wave|field`)를 추가한다. **이번 PR에서는 문서만 쓰고 `skills.json`은 수정하지 않는다.**

| 속성 | `bolt` (탄) | `strike` (타격) | `burst` (폭발) | `wave` (파동) | `field` (장판) | 합 |
| --- | --- | --- | --- | --- | --- | --- |
| 무 `neutral` | — | 몸통박치기 `tackle` · 질풍송곳니 `quickFang` | — | — | — | 2 |
| 풀 `grass` | 잎사귀표창 `leafDart` | 덩굴채찍 `vineSnap` | — | — | 잎사귀회오리 `leafStorm` · 가시덤불진 `thornField` | 4 |
| 불 `fire` | 불씨탄 `emberShot` · 화염창 `flameSpear` | — | 용암분출 `lavaBurst` | 화염고리 `fireRing` | — | 4 |
| 물 `water` | 물방울화살 `waterArrow` · 수압관통 `aquaPierce` | — | — | 물보라파동 `splashWave` · 해일충격 `tidalCrash` | — | 4 |
| 번개 `electric` | 전격침 `sparkShot` | 번개엄니 `voltFang` | 천둥폭발 `thunderNova` | 방전파동 `shockWave` | — | 4 |
| 땅 `ground` | 돌멩이탄 `pebbleShot` | — | 지진파 `quake` | — | — | 2 |
| 얼음 `ice` | 얼음송곳 `iceShard` | — | — | — | 서리폭풍 `blizzard` | 2 |
| 어둠 `dark` | — | 깨물기 `bite` · 어둠발톱 `shadowClaw` | 암흑파동 `darkPulse` | — | — | 3 |
| 용 `dragon` | — | 용의일격 `dragonClaw` | — | — | 용의숨결 `starBreath` | 2 |
| **합** | **8** | **7** | **4** | **4** | **4** | **27** |

- 단일 15개 = `bolt` 8 + `strike` 7, 범위 12개 = `burst` 4 + `wave` 4 + `field` 4. `skills.json`의 `kind`(single/aoe)와 `shape`의 `target`이 100% 일치한다.
- 매핑 근거: 이름·위력이 아니라 **스킬이 일어나는 방식**이다. 원거리 단일(화살·탄·송곳)은 `bolt`, 접촉 단일(박치기·물기·발톱·엄니·채찍)은 `strike`, 순간 폭발(폭발·지진·파동)은 `burst`, 고리·파도처럼 퍼지는 광역은 `wave`, 회오리·장판·눈보라·숨결처럼 범위를 채우는 광역은 `field`.

### 3.6 데이터 스키마 제안 (`godot/data/vfx_presets.json`, 신규 — 별도 소형 데이터 PR)

```json
{
  "meta": {
    "version": 1,
    "source": "SPECIES_COMBAT_DESIGN §3",
    "note": "모양 5종 × 속성 9종. main 색은 elements.json color에서 파생하고, skills.json의 shape 태그로 조합을 고른다."
  },
  "fallback_shape": "bolt",
  "tint_recipe": {
    "light": {"lerp_to": "#ffffff", "amount": 0.55},
    "dark": {"lerp_to": "#000000", "amount": 0.35}
  },
  "shapes": {
    "bolt": {
      "label": "탄",
      "desc": "단일 원거리 발사체 + 명중 스파크",
      "target": "single",
      "life": 0.20,
      "defense_life": 0.18,
      "layers": [
        {"type": "projectile", "width": 2.6, "length": 14.0, "tail": 16.0},
        {"type": "impact_spark", "spokes": 4, "radius": 12.0, "life": 0.14},
        {"type": "impact_ring", "from": 10.0, "to": 22.0, "life": 0.18}
      ]
    },
    "strike": {
      "label": "타격",
      "desc": "단일 접촉 타격",
      "target": "single",
      "life": 0.14,
      "defense_life": 0.12,
      "layers": [
        {"type": "arc_slash", "length": 22.0, "width": 3.0, "angle": 45.0, "life": 0.12},
        {"type": "impact_star", "spokes": 6, "radius": 14.0, "life": 0.10}
      ]
    },
    "burst": {
      "label": "폭발",
      "desc": "광역 순간 폭발",
      "target": "all",
      "life": 0.30,
      "defense_life": 0.26,
      "layers": [
        {"type": "burst_spikes", "spokes": 8, "length": 16.0, "life": 0.14},
        {"type": "burst_core", "from": 6.0, "to": 20.0, "life": 0.20},
        {"type": "spread_ring", "from": 14.0, "to": 34.0, "life": 0.30}
      ]
    },
    "wave": {
      "label": "파동",
      "desc": "광역 확산 파동",
      "target": "all",
      "life": 0.36,
      "defense_life": 0.32,
      "layers": [
        {"type": "outer_ring", "width": 3.0, "from": 0.50, "to": 1.00, "max_radius": 70.0, "life": 0.36},
        {"type": "inner_ring", "width": 1.6, "from": 0.40, "to": 0.85, "max_radius": 52.0, "life": 0.30},
        {"type": "target_ring", "radius": 62.0, "life": 0.42}
      ]
    },
    "field": {
      "label": "장판",
      "desc": "광역 장악(회오리·장판·눈보라·숨결)",
      "target": "all",
      "life": 0.55,
      "defense_life": 0.45,
      "layers": [
        {"type": "zone", "width": 96.0, "height": 46.0, "alpha": 0.16, "life": 0.55},
        {"type": "particles", "count": 10, "life": 0.50},
        {"type": "pulse_ring", "from": 20.0, "to": 48.0, "life": 0.40}
      ]
    }
  },
  "elements": {
    "neutral": {"main": "#7d8590", "light": "#c4c8cd", "dark": "#51565e", "particle": "dot"},
    "grass": {"main": "#3c9445", "light": "#a7cfab", "dark": "#27602d", "particle": "leaf"},
    "fire": {"main": "#d94a2b", "light": "#eeaea0", "dark": "#8d301c", "particle": "ember"},
    "water": {"main": "#2c74c7", "light": "#a0c0e6", "dark": "#1d4b81", "particle": "drop"},
    "electric": {"main": "#c49300", "light": "#e4ce8c", "dark": "#7f6000", "particle": "spark"},
    "ground": {"main": "#8f6338", "light": "#cdb9a5", "dark": "#5d4024", "particle": "shard"},
    "ice": {"main": "#3ba3c4", "light": "#a7d6e4", "dark": "#266a7f", "particle": "crystal"},
    "dark": {"main": "#5a3478", "light": "#b5a4c2", "dark": "#3b224e", "particle": "wisp"},
    "dragon": {"main": "#a82868", "light": "#d89ebb", "dark": "#6d1a44", "particle": "star"}
  }
}
```

`skills.json`에 추가할 키 예시(기존 키는 그대로):

```json
"tackle": {
  "name": "몸통박치기",
  "el": "neutral",
  "kind": "single",
  "shape": "strike",
  "power": 26,
  "pp": 25,
  "cd": 1.0,
  "turnCooldown": 0
}
```

- `vfx_presets.json`은 `shapes` 5개 · `elements` 9개 고정. `elements` 키는 `elements.json → elements`와 1:1이어야 하며 `main` 값도 같아야 한다(검증 항목).
- 모양별 `shake`·`hitstop`·`knockback`·`motion`은 §4 `motion_presets.json`에 둔다(2층 파일은 그림·수명만).

### 3.7 코드 훅 제안 (구현 PR용, 이번 PR 무변경)

- **공통 진입점(제안)**: `godot/scripts/battle/vfx_player.gd` — `static func play_skill(fx_parent, skill: Dictionary, from_pos: Vector2, targets: Array, mode: String, speed: float) -> void`. `mode`는 `"turn"` | `"defense"`. 색·모양은 `GameData.get_skill()`·`elements.json`·`vfx_presets.json`에서만 읽는다.
- **`battle.gd` `_apply_ally_skill()`**: 단일 `_proj_fx(...)`와 범위 `_ring_fx(…, 62.0, …)` 호출을 위 진입점으로 교체. 피해 팝업 `_popup`(`!` = 유리), `_shake`, `flash`는 유지하고 §4 값으로 정리한다. 적 공격(`_process`)의 `_proj_fx` `#ff7b7b`는 그대로 둔다.
- **`defense.gd` `_defender_cast()` + `defense_field.gd`**: `effects` 배열 `type`을 `line` / `aoe`에서 `bolt` / `strike` / `burst` / `wave` / `field`로 확장하되 `line` / `aoe`는 하위 호환으로 남긴다. `field` 타입은 영역 사각형 + 펄스 링을 그린다.
- **`GameData`**: `vfx_presets` 접근자 추가(선택). 오토로드·데이터 변경은 `MIGRATION_SPEC §5.3`에 따라 별도 소형 PR로 먼저 머지한다.
- 구현은 Core 소유 폴더(`scripts/battle`, `scripts/defense`)와 `data/`이므로 상대 측과 별도 조율 후 진행한다.

### 3.8 검증 기준 (구현 PR)

- `skills.json` 27/27 스킬에 `shape` 존재, 허용 값 5종 밖 0건, `kind`·`target` 불일치 0건.
- `vfx_presets.json` 파싱 성공, `shapes` 5개 · `elements` 9개 키가 `elements.json`과 1:1, `main` 색 일치.
- 알 수 없는 `shape`·누락은 `fallback_shape`(`bolt`)로 처리(크래시 0).
- 같은 `shape` 다른 속성 9색이 서로 다른 main 색을 쓰고, 같은 속성 다른 `shape`가 같은 main 색을 쓰는지 확인.
- `speed = 2`에서 수명·트윈 시간이 1/2인지 확인.

---

## 4. 3층 — 1장 도트 트윈 모션 4패턴 (`lunge`/`cast`/`jump`/`roar`) & 타격감

> **작성: 레삐질 님 측 (2단계 PR).** 이번 PR은 문서 전용으로 `unit_view.gd`·`battle.gd`·`defense.gd`를 수정하지 않는다. 코드 훅은 상대 측과 별도 조율한다.

### 4.1 원칙

1. **1장 도트 그대로** — 새 프레임·셀은 없다. `unit_view.gd`의 `Visual`(Node2D) 아래 `Body`(Sprite2D, 96×96)와 `HarnessRig`를 통째로 움직인다.
2. **동작은 4패턴뿐** — `lunge` · `cast` · `jump` · `roar`. 종류별 새 모션이나 프레임 애니메이션을 만들지 않는다. 모양 `shape`(§3)와 행동 종류로 패턴을 고른다(§4.3).
3. **기존 API와 호환** — `unit_view.gd`의 `flash(duration = 0.2)`, `lunge(offset, duration = 0.12)`, `hop(height = -4.0, duration = 0.1)`은 그대로 유지하고, 그 위에 4패턴 진입점을 하나 더한다.
4. **뿌리는 안 움직인다** — `Visual.scale`은 `_apply_visual_scale()`가 현재 턴 강조(×1.08) · 비활성(×0.95) · `facing` 반전을 관리한다. 따라서 이동·스케일 트윈은 `Visual`이 아니라 그 아래 새 `Motion`(Node2D) 노드에 건다. 유닛 루트의 `position` · `z_index` · 발밑 링 · HP바 · 턴 화살표는 루트/`Visual` 위에 있어 흔들리지 않는다.
5. **방향** — 아군은 화면 왼쪽(`facing = -1`), 적은 오른쪽(`facing = +1`)에 서고 전진 방향은 화면 기준 **아군 +x, 적 -x**다(현재 `battle.gd`의 `lunge(Vector2(20, 0))` / `lunge(Vector2(-20, 0))`과 동일). `Motion.position`은 부모 좌표라 `facing`과 무관하게 같은 방향으로 준다.
6. **배속** — 모든 트윈 시간은 `speed`(1x/2x)로 나눈다. 단계 최소 0.03초.
7. **중복 호출** — 진행 중인 이동 트윈은 죽이고 새로 시작한다(`_move_tween` 1개 관리, 현재 `lunge`/`hop`과 동일).

### 4.2 4패턴 스펙 (1x 기준, 전투 `UNIT_SCALE = 0.55` 기준)

| 패턴 | 실루엣 | 트윈 단계 (초) | 총 시간 | 거리·배율 | 주 용도 |
| --- | --- | --- | --- | --- | --- |
| `lunge` | 웅크렸다 돌진 후 복귀 | ① 뒤로 3px (0.02) → ② 앞으로 D (0.07, QUAD OUT) → ③ 복귀 (0.05~0.11, QUAD OUT) | 0.14 (D = 22) / 0.12 (적 20) / 0.20 (궁극 28) | D = `strike` 22px · 적 단일 공격 20px · 궁극기 28px (기존 값 유지) | `strike` 단일, 적 단일 공격, 궁극기 참여 |
| `cast` | 제자리에서 밀어내며 발사 | ① 뒤로 2px + 위로 2px (0.05) → ② 앞으로 4px 반동 (0.06) → ③ 복귀 (0.05) | 0.16 | 이동 합 6px 이내, 배율 없음 | `bolt` 단일, `wave` 광역, 디펜스 단일 |
| `jump` | 제자리 도약 후 착지 | ① 상승 −H (0.07, QUAD OUT) → ② 하강 0 (0.07, QUAD IN) → ③ 착지 스쿼시 `scale(1.06, 0.92)` (0.04) → 복귀 | 0.18 | H = 8px(전투) / 4px(디펜스, 현행 `hop(-4.0, 0.1)`의 높이 값만 이어받음) | `burst` 광역, 디펜스 광역 |
| `roar` | 젖혔다가 앞으로 밀며 울부짖음 | ① 뒤로 3px (0.06) → ② 앞으로 5px + `scale 1.08` (0.08, QUAD OUT) → ③ ±1.5px 진동 2회 (0.08×2) → 복귀 | 0.30 | scale ×1.08 (현재 턴 강조 1.08과 같은 배율) | `field` 광역, 지휘 스킬, (선택) 궁극기 시전자 |

- **기존 `lunge(offset, duration)`와의 차이**: 현행 `lunge`는 `duration` 0.12초를 가나갔다 오는 왕복 2회(총 0.24초)에 같은 `QUAD OUT` 이징을 쓴다. 위 표의 `lunge`는 ①웅크림 ②돌진 ③복귀의 3단계로 총 0.14초다. 구현 시 새 `play_motion("lunge", …)`이 이 3단계를 쓰고, 기존 시그니처 `lunge(offset, duration)`은 호환용으로 남겨 현행 동작(왕복 2×duration)을 유지한다.
- `jump`의 스쿼시는 `Motion.scale`(기준 1,1)에만 건다. `Visual.scale`의 턴 강조 1.08 · `facing` 반전과 곱해져도 깨지지 않는다.

### 4.3 패턴 선택 규칙 (데이터 주도)

| 상황 | 패턴 | 근거 |
| --- | --- | --- |
| 아군 스킬 `strike` | `lunge` (D = 22px) | §3.4 · §4.4 `shape_motion` |
| 아군 스킬 `bolt` | `cast` | 동일 |
| 아군 스킬 `burst` | `jump` (H = 8px) | 동일 |
| 아군 스킬 `wave` | `cast` | 동일 |
| 아군 스킬 `field` | `roar` | 동일 |
| 아군 융합 궁극기 참여 전원 | `lunge` (D = 28px, 0.20s) — 현행 유지 | `battle.gd _fire_ult()` |
| 적 단일 공격 | `lunge` (dir -x, D = 20px, 0.12s) — 기존 거리·방향 유지 | `battle.gd _process()` |
| 디펜스 수비 단일 시전 | `cast` | `defense.gd _defender_cast()` |
| 디펜스 수비 광역 시전 | `jump` (H = 4px) — 현행 `hop(-4.0, 0.1)`의 높이 값만 이어받음 | 동일 |
| 디펜스 지휘 스킬 | `roar` (코어의 기존 원형 확장 유지) | `defense.gd _use_command_skill()` |

- 아군 스킬은 `shape → pattern` 표 한 개로 결정(스킬 ID·종 ID 분기 없음). 적 공격·궁극기·디펜스는 행동 종류 기본값(`action_motion`).

### 4.4 데이터 스키마 제안 (`godot/data/motion_presets.json`, 신규 — 별도 소형 데이터 PR)

```json
{
  "meta": {
    "version": 1,
    "source": "SPECIES_COMBAT_DESIGN §4",
    "note": "1장 도트 트윈 모션 4패턴과 타격감 파라미터. 시간 단위는 초(1x 기준), 거리 단위는 무대 로컬 px."
  },
  "motions": {
    "lunge": {"anticipation": 3.0, "anticipation_time": 0.02, "forward_time": 0.07, "return_time": 0.05},
    "cast": {"back": 2.0, "lift": 2.0, "back_time": 0.05, "recoil": 4.0, "recoil_time": 0.06, "return_time": 0.05},
    "jump": {"height": 8.0, "rise_time": 0.07, "fall_time": 0.07, "squash_x": 1.06, "squash_y": 0.92, "squash_time": 0.04},
    "roar": {"back": 3.0, "back_time": 0.06, "forward": 5.0, "scale": 1.08, "forward_time": 0.08, "vibrate": 1.5, "vibrate_count": 2, "vibrate_time": 0.08}
  },
  "shape_motion": {
    "bolt": "cast",
    "strike": "lunge",
    "burst": "jump",
    "wave": "cast",
    "field": "roar"
  },
  "action_motion": {
    "ally_skill": "shape_motion",
    "enemy_attack": {"pattern": "lunge", "distance": 20.0, "total_time": 0.12, "dir": -1.0},
    "ult_participant": {"pattern": "lunge", "distance": 28.0, "total_time": 0.20},
    "defense_single": "cast",
    "defense_aoe": {"pattern": "jump", "height": 4.0, "total_time": 0.18},
    "defense_command": "roar"
  },
  "hit_feel": {
    "bolt": {"shake": 1.4, "hitstop": 0.03, "flash": 0.16, "knockback": 3.0},
    "strike": {"shake": 2.0, "hitstop": 0.04, "flash": 0.16, "knockback": 3.0},
    "burst": {"shake": 3.4, "hitstop": 0.05, "flash": 0.18, "knockback": 2.0},
    "wave": {"shake": 2.6, "hitstop": 0.05, "flash": 0.18, "knockback": 2.0},
    "field": {"shake": 2.2, "hitstop": 0.04, "flash": 0.18, "knockback": 2.0}
  },
  "modifiers": {
    "super_effective_shake": 1.4,
    "super_effective_hitstop": 0.02,
    "ult_shake": 6.5,
    "ult_hitstop": 0.12,
    "enemy_attack_shake": 1.6,
    "defense_hit_shake": 1.2,
    "command_shake": 2.5,
    "max_hitstop": 0.12,
    "hitstop_turn_only": true
  }
}
```

- `action_motion.*.total_time`은 `motions.lunge`의 기본 총 시간(0.14초)을 덮어쓴다. `dir = -1.0`은 적이 왼쪽(−x)으로 전진한다는 뜻이다.
- `hit_feel` 키는 §3 `vfx_presets.json`의 `shapes` 키와 1:1이다. `hitstop`은 `hitstop_turn_only: true`라 턴제에만 적용한다.

### 4.5 타격감 (히트스톱·흔들림·플래시·팝업·넉백)

| 연출 요소 | 규격 | 현재 코드 기준값 (변경점) |
| --- | --- | --- |
| **화면 흔들림** `shake` | `hit_feel.<shape>.shake` 값을 `_shake = maxf(_shake, 값)`으로 올린다. 감쇠 `16/s`, 무대 오프셋 `(randf() - 0.5) × _shake × 3.0` (현행 유지). 유리 상성(`mult > 1.1`)이면 ×1.4 | 현행 최대: 단일 1.5 · 유리 2.6 · 범위 3.2 · 적 공격 1.6 · 궁극 6.5 → 모양별 값(1.4~3.4) + 궁극 6.5 · 적 1.6 · 디펜스 피격 1.2 · 지휘 2.5 |
| **히트스톱** `hitstop` | `hit_feel.<shape>.hitstop`(0.03~0.05) · 유리 +0.02 · 궁극 0.12 · 최대 0.12. 1회 피해 처리당 1회(광역은 대상 수와 무관하게 1회). **턴제 전용** — 디펜스 실시간 루프에는 적용하지 않는다 | 현행 없음(신규). `battle.gd`에 `_hitstop_t` 추가, 피해 적용 후 `_finish_unit_turn` 호출을 `_hitstop_t / speed`만큼 지연. `0`이면 현행과 같은 즉시 흐름(회귀 0). AV 계산·쿨타임 감소는 지연 전에 그대로 수행 |
| **피격 플래시** | `flash(duration, tint)`의 `duration`을 `hit_feel.flash`(0.16~0.18), 유리 0.20, 궁극 0.42로. `tint`는 기본 흰색(현행 `Color(2.4, 2.4, 2.4)`), 2층을 붙이면 속성 `light`의 2배 색 | 현행: 흰색 2.4배 고정, 0.2~0.22/speed · 궁극 0.42 |
| **피해 팝업** | 현행 `_popup` 유지 — 속성 main 글자색, `!` = 유리(`mult > 1.1`), 궁극 `!!`, 위로 24px 상승, life 0.65~1.15초, 글자 13/17. 변경 없음 | 현행 그대로 |
| **넉백** | 피격 대상 `Motion.position`을 공격자 반대 방향으로 `knockback`px(0.06초 이동 → 0.10초 복귀). 아군 피격 −x, 적 피격 +x. 궁극기 5px | 현행 없음(신규, 시각 전용) |
| **사망** | (제안) HP 0이면 0.16초 `modulate.a` 1→0 + `Motion.scale` 0.85 후 `visible = false`. HP 0 판정·승패 확정은 현행처럼 즉시 | 현행 즉시 `visible = false` |
| **피격음** | 범위 밖 (사운드는 `MIGRATION_SPEC.md` §8 후속 마일스톤) | — |

- **히트스톱 구현 주의**: 현재 `_apply_ally_skill()`과 적 공격 처리는 피해 적용 → 연출 → `_finish_unit_turn()` 호출까지 한 번에 끝난다. 히트스톱은 이 호출을 지연시켜야 하므로(예: `phase`를 잠시 막는 `hitstop` 상태 1개, 또는 `await get_tree().create_timer(…).timeout`), 입력 차단·`speed = 2` 배속 처리까지 함께 정의해야 한다. 지연 값을 0으로 두면 지금과 완전히 같은 동기 흐름이어야 한다(1층 "곱연산 항등" 원칙과 동일).
- **2x 배속**: 플래시·히트스톱·넉백 시간은 `/ speed`로 나눈다. 흔들림 감쇠(`_shake - delta * 16.0`)는 현재 `speed`를 안 곱하므로(`battle.gd _process`), 배속에서도 같은 체감을 원하면 `delta * 16.0 * speed`로 맞춘다. 현재 궁극기 `lunge(Vector2(28, 0), 0.2)`와 `flash(0.42)`는 `/ speed`를 안 거치므로 구현 시 함께 맞춘다.
- **턴 강조와의 공존**: `set_turn_indicator` / `set_dimmed` / `facing`은 `Visual.scale`만 바꾼다. `Motion` 노드가 그 아래에 있으므로 4패턴·넉백·스쿼시가 턴 강조(×1.08)·비활성(×0.95)·반전과 독립한다.

### 4.6 코드 훅 제안 (`unit_view.gd`, 구현 PR용 — 이번 PR 무변경)

```gdscript
# unit_view.gd — 2단계 제안 (구현 PR에서 상대 측과 별도 조율)
var _motion: Node2D = null  # Visual 아래, Body·HarnessRig의 부모

# pattern: "lunge" | "cast" | "jump" | "roar". 모르면 무동작(경고 1회)
func play_motion(pattern: String, dir_x: float = 1.0, speed_mult: float = 1.0) -> void

func flash(duration: float = 0.2, tint: Color = Color.WHITE) -> void  # 기존 시그니처 호환
func lunge(offset: Vector2, duration: float = 0.12) -> void           # 기존 유지
func hop(height: float = -4.0, duration: float = 0.1) -> void         # 기존 유지(= jump H)
```

- **노드 구조 변경**: `Visual(Node2D) → Body(Sprite2D) · HarnessRig · …` 에 `Motion(Node2D)` 한 겹을 넣는다. 기존 `_visual.position` 트윈(`lunge`/`hop`)은 `Motion`으로 옮기되 밖에서 보이는 동작은 같다.
- **`play_motion`**: `_move_tween` 1개로 관리하고 종료 시 `Motion.position = Vector2.ZERO`, `Motion.scale = Vector2.ONE` 복원. `speed_mult`는 `speed`(1x/2x).
- **`_apply_visual_scale()`**는 `Visual.scale`만 만지므로 `Motion`과 충돌하지 않는다.
- **호출 측**: `battle.gd`(아군 스킬 → `shape_motion`, 적 공격·궁극기 → `action_motion`)와 `defense.gd`(`_defender_cast`, `_use_command_skill`)가 §4.3 표대로 호출. 흔들림·히트스톱·넉백은 `battle.gd`의 `_shake`·`_hitstop_t`와 `unit_view.play_motion("lunge", …)`/`Motion.position`으로 처리한다.

### 4.7 검증 기준 (구현 PR)

- 헤드리스: 4패턴 각각 실행 후 `Motion.position == Vector2.ZERO`, `Motion.scale == Vector2.ONE` 복원, 진행 중 트윈 1개만 활성.
- `speed_mult = 2`에서 각 단계 시간이 1/2.
- 기존 호출 `flash()`, `lunge(Vector2(20, 0))`, `hop(-4.0, 0.1)`의 동작·결과가 현행과 동일(회귀 0).
- `set_turn_indicator("ally")` · `set_dimmed(true)` · `facing = -1` 상태에서 `play_motion` 후에도 `Visual.scale` 보존.
- `hitstop = 0`일 때 턴 전환 순서·AV 결과·쿨타임이 현행과 0 차이.

---

## 5. 단계별 구현 로드맵

| 단계 | 범위(파일) | 내용 | 완료 기준 | 담당 |
| --- | --- | --- | --- | --- |
| **0. 1단계 문서 (PR #9)** | `godot/docs/SPECIES_COMBAT_DESIGN.md` | 문서 뼈대 + 1층 초안 | 문서 머지, `species.json` 무변경 | 이재강 님 측 |
| **0-2. 2단계 문서 (이 PR)** | `godot/docs/SPECIES_COMBAT_DESIGN.md` | §3 2층 VFX 프리셋 + §4 3층 트윈 4패턴·타격감 | 문서 머지, 코드·JSON 무변경 | 레삐질 님 측 |
| **1. 데이터** | `godot/data/species.json` · (검증 테스트) | 12종에 `role`·`trait` 추가. `GameData` 로드 검증 규칙(필수 키·허용 enum·`value` 범위) | 12종 필수 키 100%, 허용 enum 외 값 0, JSON 파싱 오류 0 | 이재강 님 측 (별도 소형 PR — MIGRATION_SPEC §5.3) |
| **2. 코어(턴제)** | `godot/scripts/battle/battle_rules.gd` · `battle.gd` | `trait_of()`·`trait_desc()`, `do_side_dmg(..., mods)` 선택 인자, `battle.gd` 유닛 래퍼 플래그(`first_done`·`weakened`)와 조건 평가 | `mods={}`일 때 기존 피해 결과와 100% 동일(회귀 0). 12종 특성 단위 테스트 통과 | 이재강 님 측 (Core) |
| **3. 코어(디펜스)** | `godot/scripts/defense/defense.gd` | 치환 규칙(§2.7) 적용: `core_damage_mult`(최댓값), `first_cast_double`, `aoe_chance_flat`, `enemy_slow`, `defense_first_cast` | 헤드리스 시뮬레이션: 12종 각각 특성 발동·미발동 차이 확인 | 이재강 님 측 (Core) |
| **4. 연출(2층)** | `godot/data/skills.json`(`shape`) · `godot/data/vfx_presets.json`(신규 제안) · `godot/scripts/battle/battle.gd` · `scripts/defense/defense.gd` · `defense/defense_field.gd` (Core) | §3 속성 색 9 × 모양 태그 5 VFX 프리셋 | 27개 스킬 `shape` 27/27 매핑, 5종 모양 각 1회 시연 | 설계·프리셋: 레삐질 님 측 / Core 구현: 이재강 님 측 (훅 별도 조율) |
| **5. 모션·타격감(3층)** | `godot/scripts/battle/unit_view.gd` · `godot/data/motion_presets.json`(신규 제안) · `battle.gd` 흔들림·히트스톱 (Core) | §4 트윈 4패턴 + 히트스톱·흔들림 | 4패턴 동작 확인, 기존 `flash`/`lunge`/`hop` 회귀 0 | 설계: 레삐질 님 측 / Core 구현: 이재강 님 측 (훅 별도 조율) |
| **6. UI 표시** | `godot/scripts/ui/` · `scenes/ui/` | `MonsterDetailPanel`에 특성 1줄(`trait_desc`) 표시, 전투 중 발동 팝업·아이콘 | 상세창 12종 특성 표시, 발동 시 1줄 안내 | 레삐질 님 측(Gear/UI)과 협의 |
| **7. 밸런스 검증** | 헤드리스 테스트(임시) | 종별 1v1·5v5·디펜스 시뮬레이션으로 승률·딜 비중 확인 → 수치는 `species.json`만 수정 | 밸런스 조정이 데이터 수정만으로 끝남 | 이재강 님 측 |

> **의존 관계** — 1(데이터) → 2·3(코어)이 먼저다. 4·5(연출·모션)는 특성·스킬 ID와 무관하게 병렬로 진행할 수 있고, 6(UI 표시)은 1의 `trait` 키가 머지된 뒤에 붙는다. 4·5의 스펙은 2단계 문서(이 PR)에서 확정됐고, 코드 반영(`skills.json` `shape`·`vfx_presets.json`·`motion_presets.json`·`vfx_player.gd`·`unit_view.gd`)은 `MIGRATION_SPEC.md` §5.2·§5.3상 데이터 소형 PR과 Core 소유 폴더라 상대 측과 별도 조율 후 별도 PR로 진행한다.

---

## 6. 확인한 코드·데이터 사실 (근거)

- `species.json`: 12종(ID 1~12). 속성 분포 불 2(1·8) · 물 1(2) · 풀 2(3·5) · 무 1(4) · 땅 1(6) · 번개 2(7·11) · 얼음 1(10) · 어둠 1(9) · 용 1(12).
- `elements.json`: 9속성, 유리 1.5배 / 불리 0.75배 / 중립 1.0배. 약점 관계(역방향): 불←물, 물←번개, 풀←불, 번개←땅, 땅←풀, 얼음←불, 어둠←용, 용←얼음, 무←어둠.
- `skills.json`: 27개(단일 15 · 범위 12). `turnCooldown` 0~3, 최대 `turnCooldown 3`은 `starBreath`(용의숨결) 1개뿐.
- `battle_rules.gd`: `MAX_LEVEL = 50`, `SKILL_UNLOCK_TABLE` = Lv.1/3/5/8/10/14/18/22, `NORMAL_SKILL_MULT = 0.42`, `ULT_EXTRA_MULT = 1.35`, `STAB_MULT = 1.18`. STAB는 `do_side_dmg()`에만 있고 `defense.gd`의 `_defender_cast()`에는 없다.
- `battle.gd`: 적 공격 위력 `ENEMY_ATTACK_POWER = 18.0`. 전투 시작 시 모든 아군 스킬 쿨타임 0. 쿨타임 감소는 그 유닛의 아군 턴 시작 시 1씩 1회(PR #10 AV 개별 턴제). `spd`는 `AV_BASE = 10000` · `initial_av = 10000 / spd`로 턴 순서에 쓰인다.
- `defense.gd`: `CORE_HP = 120`, `DEFENDER_CD_SCALE = 0.72`, `AOE_CHANCE = 0.42`, 코어 피해 `8 + lv×2`, 적 `maxHp = round(55 + lv×16)`, 지휘 스킬 `-24`(반경 78), 수비 최대 6.
- `towns.json`: 마을별 습격 레벨 `gold [2,4]` · `harbor [4,6]` · `highland [5,8]`, 웨이브 `7 + 보유 거점 수×2`.
- **2단계 PR 추가 확인 (PR #10~#12 머지 후 `main @ 8074a1c`)**:
  - `battle_rules.gd`: `AV_BASE = 10000`, `initial_av(mon) = AV_BASE / max(1, spd)`, 행동 종료 시 `reset_unit_av`. `FORMATION_SLOTS` 5슬롯(앞열 0·1은 x 57·70, 후열 2~4는 x 15·28·41, `FORMATION_Y_MID = 54`), `TANK_FRONT_DAMAGE_MULT = 0.88`, 적 표적 가중치 `2.0 / 1.5 / 1.0`, `ROLE_LABELS` = 탱커·원딜·서포터. `species.json`의 `role` 값은 `tank` / `ranged` / `support`.
  - `unit_view.gd`: `Visual`(Node2D) 아래 `Body`(Sprite2D) · `HarnessRig`, 공개 훅 `flash(duration = 0.2)`(흰 2.4배 → 톤), `lunge(offset, duration = 0.12)`(QUAD OUT 왕복), `hop(height = -4.0, duration = 0.1)`; `_apply_visual_scale()`가 현재 턴 ×1.08 · 비활성 ×0.95 · `facing` 반전을 `_visual.scale`에 적용.
  - `battle.gd` 연출: `_proj_fx` Line2D 폭 3.0 · 수명 `0.26 / speed`, `_ring_fx` 반경 62(범위) · 84+48(궁극), `_popup` 속성 main 색 · `!` = 유리 · `!!` = 궁극, `_shake` 최대 1.5(단일) · 2.6(유리) · 3.2(범위) · 1.6(적) · 6.5(궁극), 감쇠 16/s · 무대 오프셋 `×3.0`; `UNIT_SCALE = 0.55`, `STAGE_X_SCALE = 4.2`, `STAGE_Y_SCALE = 1.32`.
  - `defense.gd` 연출: `_defender_cast`의 `dv.hop(-4.0, 0.1)` · `effects` `line`/`aoe`(반경 `skills.json radius`), `_use_command_skill` `#ffd447` 반경 78 · 0.35s, `FIELD_SCALE = 1.9`, `DEFENDER_SCALE = 0.27`, `RAIDER_SCALE = 0.3125`; `defense_field.gd` aoe 원 `r × (1.1 − t)` · line 2.5px.
  - `skills.json` 27개(단일 15 · 범위 12) `shape` 매핑: §3.5 표대로 27/27(bolt 8 · strike 7 · burst 4 · wave 4 · field 4).
