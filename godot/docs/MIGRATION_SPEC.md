# 도트몬스터헌터 — Godot 4 이관 설계서 (MIGRATION_SPEC)

> 대상: `repos/dot-monster-hunter/godot/` (Godot 4.3)
> 원본: 루트 `index.html` (단일 HTML5 파일, 4,279줄), `sprites/` 25개 PNG, `README.md`
> 원본 3종(`index.html`·`sprites/`·`README.md`)은 참고용으로 손대지 않고 그대로 둔다.
> 이 문서의 모든 수치는 `index.html`에서 `godot/tools/extract_data.py`로 추출한 `godot/data/*.json`과 대조해 확인한 값이다.

---

## 1. 왜 HTML5 단일 파일(`4,200+`줄)에서 Godot 4로 옮기는가

| 항목 | HTML5 단일 파일 (`index.html`) | Godot 4.3 |
| --- | --- | --- |
| 구조 | HTML·CSS·JS 4,279줄이 한 파일. 데이터·전투·디펜스·UI·저장이 전역 변수(`state`, `battle`, `defense`, `mode`)와 함수로 얽혀 있음 | 데이터(`data/*.json`), 오토로드(`GameData`, `GameState`), 씬(`scenes/`), 스크립트(`scripts/`)가 분리됨 |
| 1차 목표 플랫폼 | 브라우저·오프라인 HTML | Android(가로 고정) 중심 + 데스크톱 미리보기. 터치 조이스틱·세로 화면 90° 회전 강제 같은 우회 코드가 불필요 |
| 렌더링 | 매 프레임 `canvas 2D` 직접 그리기. 해상도·DPR·회전 보정을 전부 수동 계산 | 640×360 뷰포트 + `canvas_items` 스트레치 + Nearest 텍스처 필터로 픽셀 아트를 한 번에 처리 |
| 장비(하네스) 아트 | `harnessAnchor` 좌표 위에 코드로 사각형을 찍어 그리는 방식(머리·몸·장갑·다리) | 레이어 PNG + `Marker2D` 앵커 + 셰이더 틴팅으로 교체 가능한 모듈형 아트(4장) |
| UI | 문자열 템플릿(`innerHTML`) + `getElementById` 이벤트 재바인딩 | `.tscn` 씬과 시그널. 3탭 가방·장비 선택 화면(2단 레이아웃)을 독립 씬으로 분리 |
| 협업 | 한 파일의 여러 구역을 나눠 편집(README의 "협업 워크플로") | 씬/오토로드 경계로 병렬 작업. `ProjectSettings`·`.tscn` 소유권 분리 |
| 배포 | 정적 웹사이트 | Android APK/AAB 내보내기(가로 전용), 추후 iOS/데스크톱 |

**이관 원칙**
1. 밸런스·데이터는 `index.html`의 실제 값을 그대로 가져온다(임의 창작 금지). `godot/tools/extract_data.py`로 재추출 가능.
2. 이번 단계(스타터 키트)는 **데이터 + 오토로드 + 검증 씬 + 설계서**까지. 게임 로직 이식은 다음 마일스톤.
3. 원본 `index.html`은 당분간 "레퍼런스 구현"으로 유지하고, 기능 단위로 Godot 씬에 옮긴다.

---

## 2. 추출된 데이터 자산 (`godot/data/`)

| 파일 | 원본 위치 (`index.html`) | 개수 | 내용 |
| --- | --- | --- | --- |
| `species.json` | `const SPECIES` | 12종 | 이름·속성(`el`)·기본 능력치(`hp/atk/def/spd`)·`ivRange`·`single` 3·`aoe` 2·`extraPouch`·팔레트(`pal`)·도트 `art`·종별 `harnessAnchor`(head/body/gloves/legs) |
| `skills.json` | `const SKILLS` + `skillCooldownFor()` | 27개 (단일 15 · 범위 12) | 이름·속성·`kind`·`power`·`pp`·`cd`(실시간 초)·`radius`(범위) + 파생 `turnCooldown`(0~3턴) |
| `elements.json` | `const ELEMENTS` · `const EL_STRONG` · `elMult()` | 9속성 | 무·풀·불·물·번개·땅·얼음·어둠·용. 이름·CSS 클래스·색 + 상성표 + 배율(강 1.5 / 약 0.75 / 중립 1.0) |
| `towns.json` | `const TOWNS` (+ `MAP_W/MAP_H/TILE`) | 3개 마을 | `gold`(금빛마을)·`harbor`(물결항구)·`highland`(별빛고원). 코어·치유소·상점·감정소·스폰 좌표, `waveLv`, `pool`, `rewardMon`, `rewardSlot`. 맵 72×48·타일 16px |
| `harness.json` | `HARNESS_SLOTS`·`SLOT_ORDER`·`HARNESS_GRADE_RANK`·`HARNESS_PAL`·`HARNESS_DEFAULT_ANCHOR`·`rollHarness()`·디펜스 보상 블록 | 슬롯 4 | 머리·몸·장갑·다리 메타, 등급 순위(C0·B1·A2·S3), 등급 팔레트, 기본 앵커, 드롭 확률(하네스/몬스터), 옵션 롤 범위, 한도(가방 30 등) |
| `fusion_ults.json` | `FUSION_ULT_MAP`·`MONO_ULT_MAP`·`resolveFusionUlt()`·`fireFusionUltimate()` | 융합 7 · 단일 속성 9 | 서로 다른 두 속성 융합 궁극기 7종, 같은 속성 전용 궁극기 9종(`MONO_ULT_MAP`), 속성 미매칭 폴백 `원소 공명 폭발`(×1.42), 궁극기 피해식·파티 게이지 상수 |

> 참고: 브리프의 "FUSION_ULTS / SAME_EL_ULTS"는 `index.html`에 그 이름의 상수는 없다. 실제 코드는 서로 다른 속성 조합이 `FUSION_ULT_MAP`(7), 같은 속성 전용 궁극기가 `MONO_ULT_MAP`(9)이며, 두 표를 그대로 옮겼다.

**하네스 등급별 드롭 확률** (`harness.json → dropRates`)

| 방어 평가 등급 | 하네스 드롭 | 수호 도트몬 합류 | 하네스 옵션 롤 하한(`rollFloor`) | 몬스터 개체값 하한(`ivGradeFloor`) |
| --- | --- | --- | --- | --- |
| S | 0.80 | 0.50 | 0.78 | 0.72 |
| A | 0.55 | 0.30 | 0.50 | 0.45 |
| B | 0.32 | 0.15 | 0.25 | 0.20 |
| C | 0.15 | 0.05 | 0.00 | 0.00 |

---

## 3. 확정된 핵심 게임 설계

### 3.1 월드 탐험과 마을 발견 — 72×48

- **맵**: 72×48 타일(16px), 3개 마을 **금빛마을(`gold`, 스폰 14,34) · 물결항구(`harbor`, 스폰 57,34) · 별빛고원(`highland`, 스폰 36,11)**.
- **시작 상태**: `discovered = { gold: true }`(금빛마을만 발견), `bases = {}`. 마을 코어 좌표에 닿으면 `discovered[town_id] = true`, 코어에서 거점을 삼으면 `bases[town_id] = true`(해당 마을 거점 확보 → 습격 대상).
- **구역**: 별빛고원(고원 지대), 별빛 산악로, 솔빛 숲길, 안개 숲길, 금빛마을, 물결항구, 바람 들판길.
- **지형(타일 문자 범례)**: 기본 풀 `.`(이동 가능, 야생 조우 없음), 벽·울타리 `#`(이동 불가, `tile_path`로 그려지지만 충돌 판정), 숲 경계 `T`(이동 불가), 물 `w`(이동 불가), 길 `p`, 풀 `g`(야생 조우), 숲 `f`(야생 조우), 고원 `s`(야생 조우), 건물 `H`/`+`(치유의 샘)/`$`(상점)/`A`(감정소)/`B`(거점 코어)/`!`(표지판).
- **UI**: 상단 HUD(골드·거점 수), 우상단 컴팩트 미니맵(발견 마을 파랑, 거점 노랑, 미발견 회색), 카메라 줌. 월드 HUD는 `scenes/ui/WorldHud.tscn`(Gear/UI)으로 분리한다(5.2 참고).
- **Godot 이관**: 타일맵은 `TileMapLayer`(Godot 4.3) + 카메라 2D. 대형 맵 데이터 `buildWorldMap()`은 결정적 시드이므로 GDScript로 포팅하거나 생성 결과 문자열을 리소스로 저장한다.

> **난이도 조정(원본 `index.html`과 다름)** — 현재 코드 기준이며, 아래 3.2·3.3의 원본 수치보다 우선한다.
> - 야생: 적도 해금된 스킬과 쿨타임을 사용한다(총 위력이 가장 큰 스킬 우선, 범위 스킬은 생존 아군 전원 타격). 무리 크기는 최대 `min(5, 생존 파티 + 1)`.
> - 디펜스: 웨이브 `12 + 보유 거점 수 × 2`, 적 `maxHp = round(90 + lv × 45)`, 지휘 스킬 쿨타임 8초, 기절한 도트몬은 배치 제외, 전원 기절이면 진입 불가.

### 3.2 야생 전투 — 5v5 사이드뷰 턴제

- **조우**: 풀밭/숲/고원 타일을 걸으면 1~5마리 야생 무리와 조우. 타일별 출현 풀과 레벨:
  - 기본(`g`) `[4,5,6,7]` Lv 2~4 · 숲(`f`) `[7,8,9,10]` Lv 4~6 · 고원(`s`) `[8,9,10,11,12]` Lv 5~8.
- **출전 선택**: 살아 있는 파티에서 최대 5마리를 골라 출전.
- **턴 구조**: 아군 턴에 살아 있는 아군이 순서대로 1회 행동 → 적군 턴에 살아 있는 적이 약 0.45초 간격으로 한 마리씩 무작위 아군 공격 → 적군 턴 종료 시 아군 스킬 쿨타임 1턴 감소 → 다시 아군 턴.
- **스킬 구성**: 몬스터마다 단일 3개 + 범위 2개. 단일은 첫 번째 생존 적, 범위는 모든 생존 적 타격.
  - **턴 쿨타임 0~3턴** (`skills.json → turnCooldown`, `skillCooldownFor()` 그대로):
    - 단일: 위력 40 미만 **0턴** · 40 이상 **1턴** · 55 이상 2턴
    - 범위: 위력 50 미만 **2턴** · 50 이상 **3턴**
- **피해식** (`doSideDmg`): `base = (lv × 1.15 + power × 0.42) × (atk / max(5, def)) × elMult × STAB × (0.9~1.1)`
  - 일반 스킬 ×0.42, 궁극기 ×1.35, 최소 2. 같은 속성 사용 시 STAB ×1.18.
  - 상성: 유리 1.5배 / 불리 0.75배 / 중립 1.0배. 상성표는 `elements.json → strong`.
- **파티 게이지 & 융합 궁극기**:
  - 게이지 최대 100. 아군 단일 스킬 +13, 범위 스킬 +18, 적의 공격 +8.
  - 100%에서 참여 아군을 골라 합동 궁극기 발동. 게이지 0으로 초기화.
  - 같은 속성만 모으면 `MONO_ULT_MAP`(9종) 궁극기, 배율 `1.25 + 참여 수 × 0.14`.
  - 서로 다른 속성이 섞이면 `FUSION_ULT_MAP`(7종: `electric+water` 감전 과부하 ×1.55, `fire+grass` 업화 연소 ×1.50, `fire+ice` 융해 증기 ×1.52, `ice+water` 절대 빙결 ×1.48, `dark+dragon` 심연 붕괴 ×1.62, `fire+ground` 용암 분출 ×1.52, `electric+ice` 초전도 폭발 ×1.54). 매칭 되는 쌍이 없으면 `원소 공명 폭발`(×1.42).
  - 피해: `power = (45 + 참여 수 × 18) × ult.mult`, `dmg = max(12, round((avgAtk × 0.9 + power × 0.55) × ult.mult × (0.92~1.08)))`.
- **포획**: 별빛볼(`bag.ball`, 기본 8개) 사용. 체력이 가장 낮은 적(비율 기준)을 대상으로 `성공률 = min(0.95, 0.36 + (1 - hp/maxHp) × 0.56)`. 성공 시 도감 `caught` 등록 후 파티(덱)에 합류. **파티 상한 없음**(덱에 N마리 보관).
- **보상**: 경험치 `Σ(적 레벨 × 14)`, 골드 `Σ(적 레벨 × 24)`. 생존 출전 아군 전원 경험치·`gainTrust +1`. 레벨업 시 `nextExp = level × 26`으로 증가, 능력치 재계산.
- **전투 보조**: 1x/2x 배속, 도망. 전멸 시 `TOWNS.gold.spawn`으로 복귀해 파티 회복.

### 3.3 실시간 탑다운 타운 디펜스

야생 전투와 달리 **디펜스만 실시간**이다.

- **발동**: 거점을 확보한 마을에 비주기적 간격(약 24~52초, `raidCountdown`은 시작/성공/실패 시 `randInt`로 재설정)으로 습격. 습격 경보 배너 표시.
- **배치**: 파티 앞 최대 6마리가 코어(중앙 80,68) 주위 링 6자리에 자동 배치.
- **코어**: HP 120.
- **웨이브**: `기본 7마리 + 보유 거점 수 × 2`. 시작 즉시 2마리 선스폰, 이후 1.05~1.75초 간격. 적 `maxHp = round(55 + lv × 16)`, 이동 속도 12~16, 코어 10m 이내 도달 시 코어 피해 `8 + lv × 2` 후 소멸. 출현 풀·레벨은 마을 `pool`·`waveLv`.
- **4방향 습격 경고**: 적은 외곽 경고 링 바깥 **상·하·좌·우 4방향**에서 무작위로 등장. 화면 네 모서리에 붉게 점멸하는 4방향 화살표(쉐브론)로 진입 방향을 알린다.
- **전술 링** (코어 중심, 점선):
  - 내부 위험 링 r=28 (빨강, `rgba(248,113,113,0.65)`)
  - 중간 요격 링 r=56 (노랑, `rgba(250,204,21,0.45)`)
  - 외곽 경고 링 r=92 (초록, `rgba(74,222,128,0.35)`)
- **수비 몬스터 자동 시전**: 초 단위 쿨타임 `스킬 cd × 0.72`초. 가장 가까운 적을 노리고, 적이 2마리 이상이면 42% 확률로 범위 스킬. 단일 피해 `max(5, round((atk × 1.15 + power × 0.5) × elMult))`, 범위 피해 `max(4, round((atk × 0.9 + power × 0.42) × elMult))`(반경 내 전원).
- **플레이어 조작**: `지휘 스킬`(코어 주변 반경 78 안의 **모든 습격 적** 체력 -24, 적이 1마리 이상일 때만 발동, 사용 횟수는 평가에 반영), `1x/2x` 배속.
- **평가(0~100)**: HP 35 + 최소 침범 거리 25 + 시간 20 + 스킬 절제 20.
  - `hpScore = round(coreHp/coreMax × 35)`, `distScore = round(clamp((minDist-8)/48, 0, 1) × 25)`, `timeScore = round(clamp((48-elapsed)/34, 0, 1) × 20)`, `skillScore = max(0, 20 - skillUses × 5)`.
  - 등급: **S ≥ 85 · A ≥ 70 · B ≥ 52 · C 그 외**.
- **보상**:
  - 골드 `round((150 + 총 처리 수 × 18) × (1 + score/150))`, 파티 전원 경험치 +24 · `gainTrust +2`.
  - **확률적 하네스 드롭**: 등급별 S 80% · A 55% · B 32% · C 15%. 슬롯 4종 중 무작위 1개, 등급·수치·이름(`{마을명} 수호의 {부위} 하네스`) 무작위. 미드롭 시 위로금 +40G. 가방 상한 30개(초과 시 오래된 것 제거).
  - **확률적 수호 도트몬 합류**: S 50% · A 30% · B 15% · C 5%. 대상은 마을 `rewardMon`, 레벨 `max(2, waveLv[0])`, 개체값은 등급 하한 보정. 파티 상한이 없음에도 원본은 6마리 이상일 때 +80G로 대체한다.
  - 하네스 옵션 롤: `roll(최소, 최대)`에서 `f = rollFloor[grade]`만큼 하한을 올림.
    - HP: 몸 12~42, 그 외 4~18 / ATK: 장갑 4~14, 그 외 1~6 / DEF: 머리·다리 4~14, 그 외 1~6.

### 3.4 신뢰도 배율과 숨은 개체값

- **신뢰도**: 0~100. `trustMult = 1 + min(100, trust) × 0.012` → 최대 **×2.20**. 속도만 `1 + trust × 0.005` 별도 배율. 레벨 5 이하 몬스터는 신뢰도 상승 시 보너스 +1. `gainTrust`는 야생 승리 +1, 디펜스 성공 +2, **월드 이동 18걸음(`walkSteps % 18 === 0`)마다 선두 몬스터(`party[0]`) +1**.
- **능력치 계산** (`calcStats`):
  - `maxHp = round((sp.hp + (lv-1)×6 + iv.hp×1.1) × tm) + 하네스 hp`
  - `atk   = round((sp.atk + (lv-1)×2.1 + iv.atk×0.45) × tm) + 하네스 atk`
  - `def   = round((sp.def + (lv-1)×1.7 + iv.def×0.4) × tm) + 하네스 def`
  - `spd   = round((sp.spd + (lv-1)×1.4) × (1 + trust×0.005))`
- **숨은 개체값(IV)**: 종별 `ivRange` 안에서 생명력·공격력·방어력이 무작위 결정. 처음엔 `???`로 보이고, **감정소에서 50G**로 수치와 등급 공개.
  - 등급(평균): **S ≥ 25 · A ≥ 19 · B ≥ 12 · C 그 외**.
  - 디펜스 수호 도트몬은 `ivGradeFloor[등급]`만큼 범위 하한을 올려 롤.

### 3.5 3탭 RPG 가방과 장비 선택 화면

- **가방 3탭**: `소모품`(별빛볼·물약·열매·두루마리 — 기본 `ball 8, potion 4, berry 1, scroll 1`) · `장비`(보관 중인 하네스 개수 표시) · `기타`.
- **장비(하네스) 4슬롯**: `head`(머리) · `body`(몸) · `gloves`(장갑) · `legs`(다리). 슬롯마다 `HARNESS_SLOTS`의 라벨·아이콘·기본 이름을 쓴다.
- **등급과 세트**: C < B < A < S. 4슬롯을 모두 채우면 세트 셔머, 4슬롯 등급이 모두 같으면 등급 색 세트 셔머.
- **장비 선택 화면(2단 레이아웃)**: 몬스터 상세에서 부위별 장비 선택 화면을 열면 **좌측 120px 라이브 미리보기(후보를 착용한 모습) + 우측 1열 후보 리스트**로 보여준다. 착용 중 항목 하이라이트, 후보 선택 시 옵션 비교(생·공·방 증감), 장착/교체/해제(해제 시 가방 장비 탭으로 복귀, 확인 대화상자) 지원. 몬스터 상세의 **2×2 그리드는 착용 중인 4슬롯** 표시다.
- **스킬 주머니 스왑**: 몬스터가 습득한 `pouch` 전체에서, 같은 종류(단일↔단일, 범위↔범위)끼리 장착 스킬을 맞바꿀 수 있다.
- **Godot 이관**: 가방·장비 화면은 `scenes/ui/`의 독립 씬으로 분리하고, `GameState`의 `bag`·`harness_bag` 시그널만 구독한다.

### 3.6 저장 데이터

- 기준 상태: `gold = 400`, `discovered = {gold:true}`, `bag = {ball:8, potion:4, berry:1, scroll:1}`, `party = []`, `bases = {}`, `harnessBag = []`.
- HTML5는 `localStorage`의 `sg_v1_meta / sg_v1_player / sg_v1_party / sg_v1_bag / sg_v1_dex / sg_v2_bases / sg_v3_discovered / sg_v3_harness` 8개 키를 사용.
- Godot에서는 `GameState.save_game()`이 **`user://save.json` 한 파일**로 합쳐 저장한다(`version`, `started`, `gold`, `player{tx,ty,dir}`, `party`, `bag`, `dex{seen,caught}`, `bases`, `discovered`, `harness_bag`).
- 파티·하네스 딕셔너리는 `index.html` 구조를 그대로 유지해 이관 대조가 쉽다.

---

## 4. 모듈형 장비 아트 파이프라인

### 4.1 기존 방식의 한계 (HTML5 버전)

- `drawHarnessOverlay()`가 `SPECIES[speciesId].harnessAnchor`(16×16 정규화 그리드의 `x, y, w, h, spread`)를 읽어 **코드로 사각형을 찍어** 머리·몸·장갑·다리를 그린다.
- 장점: 에셋 없이 12종 전부에 장비가 붙는다. 단점:
  1. 부위가 전부 "네모 박스"라 룩딸(장비 외형 차이)이 거의 없다. 등급은 색과 오라로만 구분.
  2. 종별로 어색한 종(팔이 없는 이슬벌레 `gloves.show=false`, 다리 없는 반딧불이 `legs.show=false`, 날개 위치가 다른 금빛용 등)을 코드 분기로 따로 처리해야 한다.
  3. 새 장비 외형을 추가하려면 그리기 코드를 수정해야 한다.
- 기존 앵커의 의미(**그대로 이관 기준으로 사용**): `x`는 부위의 **가로 중심**, `y`는 **세로 위쪽(top)**, `w`/`h`는 크기, `gloves`·`legs`의 `spread`는 좌우 한 쌍의 중심 간 개별 오프셋. `show:false`면 그리기만 생략하고 능력치·세트 판정에는 포함.

### 4.2 2단계 하이브리드 모듈형 장비 아트 파이프라인

> **확정 (합의 완료)** — `@leppijil7` 님(Pickle) 제안으로 양측이 합의·확정한 안.

**Stage 1 — 공통 그레이스케일 레이어 + 종별 앵커 메타데이터 + 틴팅**

- **에셋**: 4슬롯 공통 **그레이스케일 투명 PNG 레이어** 1세트(`head`, `body`, `gloves`, `legs`). 각 레이어는 **96×96 캔버스**에 기본 스프라이트 `m{n}.png`와 같은 구도로 정렬한다. 색은 무채색(흰/밝은 회색) + 알파로만 칠해 등급·세트 색을 셰이더/`modulate`로 입힌다.
- **앵커 메타데이터**: 종별로 `Marker2D` 앵커를 둔다. 각 슬롯은 `pos`(위치), `scale`(배율), `visible`(표시 여부 — 원본 `harnessAnchor`의 `show: false`면 `false`)를 가진다. 기존 `harnessAnchor`(16×16 정규화)를 96×96 픽셀 좌표로 변환해 초기값으로 쓴다(예: `x*6, y*6`; `gloves`/`legs`는 좌우 `spread*6`에 두 개 `Marker2D` 또는 `Marker2D` 1개 + 오프셋).
- **틴팅**: 등급 팔레트(`harness.json → gradePalette`의 C/B/A/S `main`·`dark`·`light`·`gem`)는 Godot `modulate` 또는 **팔레트 스왑 셰이더**로 레이어에 적용한다. 등급 오라(C 테두리 / B 모서리 글린트 / A 사파이어 헤일로 + 스파클 / S 골든 이중 글로우 + 왕관 스파클)는 `GPUParticles2D`·셰이더 오버레이 노드로 분리한다.
- **반전**: 좌우 반전은 최상위 `MonsterSprite` 노드의 `scale.x = -1`로 처리하고, 앵커는 반전된 부모 기준으로 따라간다.

**Stage 2 — 종별/시그니처 장비 오버라이드**

- 어색한 종(팔·다리가 없는 종, 날개 위치가 특수한 종)이나 **시그니처 장비**는 슬롯별 전용 PNG로 덮어쓴다:
  - 경로 규격: `res://assets/harness/{species_id}/{slot}.png` (예: `res://assets/harness/5/gloves.png`, `res://assets/harness/12/head.png`).
  - 로딩 우선순위: **Stage 2 오버라이드 → Stage 1 공통 레이어 + 종별 앵커**. 오버라이드 PNG가 없으면 **Stage 1 공통 레이어를 종별 앵커에 배치해 그대로 사용**하고, 앵커의 `visible: false`(예: `m5` 이슬벌레 장갑, `m7` 반딧불이 다리 — 원본 `harnessAnchor`의 `show: false`)일 때만 그 슬롯을 숨긴다.
  - 오버라이드 PNG도 Stage 1과 같은 96×96 캔버스·RGBA 규격을 따르고, 색은 동일하게 그레이스케일로 받아 틴팅한다(시그니처 장비가 고유 색이 필요하면 예외로 `tintable=false` 메타를 둔다).

**Aseprite 내보내기 규격**

| 항목 | 규격 |
| --- | --- |
| 캔버스 | 96×96 px (기본 몬스터 스프라이트 `m1~m12.png`와 동일) |
| 배경 | 투명(RGBA 8-bit, 알파 포함) |
| 레이어 이름 | `head`, `body`, `gloves`, `legs` (슬롯명과 정확히 일치) |
| 원점 | 좌상단(0,0) 고정, 기본 스프라이트와 픽셀 정렬. 확대/축소 금지 |
| 색 | Stage 1 공통 레이어는 그레이스케일 램프(흰~회색) + 알파. 틴팅은 엔진에서 |
| 필터 | Godot 임포트 시 Nearest(`default_texture_filter=0`, 노드 `texture_filter = NEAREST`) |
| 파일명(공통) | `res://assets/harness/common/{slot}.png` |
| 파일명(오버라이드) | `res://assets/harness/{species_id}/{slot}.png` |
| 메타 | `res://assets/harness/anchors/{species_id}.json` — 슬롯별 `{pos, scale, visible, tintable, override}` |
| 시트 옵션 | Aseprite "Export Sprite Sheet": 레이어별 분리, 패딩 0, 트림(Trim) 끄기 |

**앵커 메타데이터 예시** (`res://assets/harness/anchors/1.json`)

```json
{
  "species_id": 1,
  "sprite": "res://assets/sprites/m1.png",
  "canvas": [96, 96],
  "slots": {
    "head":   { "pos": [31.8, 24.0], "scale": [1.0, 1.0], "visible": true,  "override": false },
    "body":   { "pos": [37.8, 58.2], "scale": [1.0, 1.0], "visible": true,  "override": false },
    "gloves": { "pos": [37.2, 67.8], "spread": 17.4, "scale": [1.0, 1.0], "visible": true,  "override": false },
    "legs":   { "pos": [37.2, 82.2], "spread": 12.6, "scale": [1.0, 1.0], "visible": true,  "override": false }
  }
}
```

**Godot 노드 구조 예시**

```
MonsterRig (Node2D)
├─ Body (Sprite2D, res://assets/sprites/m1.png, texture_filter=NEAREST)
├─ HarnessRig (Node2D) — harness_rig.gd
│  ├─ HeadAnchor (Marker2D)
│  │  └─ HeadLayer (Sprite2D)
│  ├─ BodyAnchor (Marker2D)
│  │  └─ BodyLayer (Sprite2D)
│  ├─ GlovesAnchor (Marker2D)   # left/right 오프셋은 spread로 계산
│  │  ├─ GlovesLeft (Sprite2D)
│  │  └─ GlovesRight (Sprite2D)
│  └─ LegsAnchor (Marker2D)
│     ├─ LegsLeft (Sprite2D)
│     └─ LegsRight (Sprite2D)
└─ Aura (Node2D / GPUParticles2D) — 등급·세트 오라
```

- `HarnessRig`는 `set_harness(species_id: int, harness: Dictionary)` 하나의 진입점만 노출하고, 틴팅·가시성·오버라이드 로딩을 내부에서 처리한다. 호출 측(전투·월드·UI 미리보기)은 슬롯별 장비 딕셔너리만 넘긴다.
- 기존 16×16 `harnessAnchor`는 앵커 초기값을 만들 때만 쓰고, 런타임 코드에서 사각형을 그리지 않는다.

---

## 5. 병렬 씬/협업 경계

> **확정 (합의 완료)** — `@leppijil7` 님(Pickle) 제안으로 양측이 합의·확정한 작업 경계.

### 5.1 먼저 고정할 인터페이스 (`GameData` / `GameState` 시그널 · `.tscn` 경계)

씬을 만들기 전에 아래 인터페이스를 잠근다. 다른 사람이 만드는 씬은 이 시그널/메서드만 구독·호출한다.

- **`GameData` (오토로드)** — 읽기 전용 JSON 접근
  - 시그널: `data_loaded()`
  - 메서드: `get_species(id)`, `get_skill(id)`, `get_element(id)`, `get_town(id)`, `element_multiplier(atk_el, def_el)`, `get_harness_drop_rate(kind, grade)`, `species_count()` 등
- **`GameState` (오토로드)** — 진행 상태 변경의 유일한 창구
  - 시그널: `gold_changed(amount)`, `party_changed()`, `town_discovered(town_id)`, `base_claimed(town_id)`, `harness_bag_changed()`, `bag_changed()`
  - 메서드: `add_gold`, `spend_gold`, `add_mon`, `discover_town`, `claim_base`, `add_harness`, `use_bag_item`, `claimed_base_count`, `save_game`, `load_game`
- **`.tscn` 경계**: 씬끼리 서로의 내부 노드를 직접 참조하지 않는다. 씬 전환·결과 전달은 씬-로컬 시그널 또는 `GameState` 시그널로만 한다. `scenes/Main.tscn`은 씬 라우팅(전환)만 담당.
- 인터페이스 변경이 필요하면 먼저 이 문서와 오토로드 스크립트를 수정하고, 두 담당 범위가 함께 머지한다.

### 5.2 팀 분담 (확정)

| 담당 | 폴더·씬 | 내용 |
| --- | --- | --- |
| **Gear / UI (레삐질 님 측)** | `scenes/ui`, `scenes/gear`, `scripts/gear`, `scripts/ui` | 3탭 가방, 장비 선택 화면(2단 레이아웃), 몬스터 상세, 파티 카드, **모듈형 하네스 `Marker2D`/레이어 컴포넌트**(`HarnessRig`, `scenes/gear/HarnessLayer.tscn`), 등급 틴팅 셰이더·오라, **`scenes/ui/WorldHud.tscn`**(골드·거점 수·42×28 미니맵·구역명 토스트) |
| **Core (이재강 님 측)** | `scenes/world`, `scenes/battle`, `scenes/defense`, `scripts/world`, `scripts/battle`, `scripts/defense` | **월드 코어 `scenes/world`**(`TileMapLayer` 72×48, 4방향 이동, 카메라, 조우·거점 트리거), 5v5 턴제 야생 전투, 실시간 탑다운 타운 디펜스, AI·데미지 공식·보상 롤 |

- **`scenes/world` 경계**: 월드 코어(`TileMapLayer` 72×48, 이동·카메라·조우/거점 트리거)는 이재강 님 측(Core), `scenes/ui/WorldHud.tscn`(골드·거점 수·42×28 미니맵·구역명 토스트)은 레삐질 님 측(Gear/UI)이 맡는다. WorldHud는 `GameState` 시그널·`GameData`만 구독하고 월드 씬 내부 노드를 직접 참조하지 않는다.

- 공통으로 쓰는 것은 **오토로드(`GameData`/`GameState`)와 데이터 JSON뿐**이며, 이 파일들은 인터페이스 고정 후 각 담당자 PR에서 수정하지 않는 것을 원칙으로 한다.
- Gear/UI는 `HarnessRig` 컴포넌트를 **씬 하나(`scenes/gear/HarnessLayer.tscn`)** 로 캡슐화해 Core가 미리보기·전투·디펜스에서 인스턴스화만 하게 제공한다.

### 5.3 충돌 방지 규칙

- 브랜치: `feat/<scope>-...` (예: `feat/battle-turn-loop`, `feat/ui-bag-tabs`). `main` 직접 푸시 금지, PR로 병합(원본 README의 워크플로 유지).
- PR은 위 표의 담당 폴더만 건드린다. 오토로드·`project.godot`·`data/*.json` 변경은 별도 소형 PR로 분리해 먼저 머지한다.
- 각 씬은 자기 폴더에 `.tscn` + 스크립트를 두고, 리소스 경로(`res://assets/...`)는 상수로만 참조한다.

---

## 6. 추천 폴더 구조 (`godot/`)

```
godot/
├─ project.godot                     # Godot 4.3, 640x360 뷰포트 / 1280x720 창, 가로 고정, Nearest 필터
├─ .gitignore                        # .godot/ 무시, export_presets.cfg는 주석 처리(팀 정책)
├─ assets/
│  ├─ sprites/                       # sprites/의 25개 PNG 복사본 (m1~m12, 타일·건물·영웅·배틀 배경)
│  └─ harness/                       # (예정) common/{slot}.png, {species_id}/{slot}.png, anchors/{species_id}.json
├─ data/
│  ├─ species.json                   # 12종 (harnessAnchor·ivRange·skills·el·pal·art 포함)
│  ├─ skills.json                    # 27개 (turnCooldown 파생 포함)
│  ├─ elements.json                  # 9속성 + 상성표 + 배율
│  ├─ towns.json                     # 3마을 + 맵 72x48·16px 메타
│  ├─ harness.json                   # 4슬롯·등급·드롭 확률·롤 범위·앵커
│  └─ fusion_ults.json               # 융합 7 + 단일 속성 9 + 궁극기 공식·게이지
├─ scripts/
│  ├─ main.gd                        # Main.tscn 스크립트 (데이터 로드 검증·가로 미리보기)
│  ├─ core/
│  │  ├─ game_data.gd                # GameData 오토로드
│  │  └─ game_state.gd               # GameState 오토로드 (state·save/load user://save.json)
│  ├─ world/  battle/  defense/      # (예정) Core
│  ├─ gear/   ui/                    # (예정) Gear/UI
├─ scenes/
│  ├─ Main.tscn                      # 시작 씬 (res://scenes/Main.tscn)
│  ├─ world/  battle/  defense/      # (예정) Core — scenes/world는 월드 코어
│  └─ ui/     gear/                  # (예정) Gear/UI — scenes/ui/WorldHud.tscn 포함
├─ tools/
│  └─ extract_data.py                # index.html → data/*.json 재추출 스크립트
└─ docs/
   └─ MIGRATION_SPEC.md              # 이 문서
```

**현재 `Main.tscn` 동작**: `GameData`의 개수(SPECIES 12 · SKILLS 27 · ELEMENTS 9 · TOWNS 3 · FUSION ULT 7 · MONO ULT 9)와 `load_errors` 유무, `GameState` 기본값(골드 400G, 시작 마을 금빛마을, 저장 경로 `user://save.json`), 종족 스프라이트 12종을 640×360 가로 화면에 표시한다.

---

## 7. 다음 마일스톤

| 단계 | 내용 | 완료 기준 |
| --- | --- | --- |
| **M0 (이번 PR)** | 스타터 키트 — 데이터 JSON 6종 추출, `project.godot`, `GameData`/`GameState` 오토로드, `Main.tscn` 검증 씬, 모듈형 아트·협업 경계 설계서 | JSON 파싱 오류 0, Godot 4.3에서 `Main.tscn` 실행 시 개수·스프라이트 12종 표시 |
| M1 | 월드 코어(Core) — 72×48 타일맵·플레이어 4방향 이동·카메라·마을 발견/거점 확보 + `scenes/ui/WorldHud.tscn`(Gear/UI: 골드·거점 수·42×28 미니맵·구역명 토스트) | 금빛마을 스폰에서 3개 마을 코어 발견·거점 확보 가능 |
| M2 | 야생 전투 — 조우·출전 선택·5v5 턴제·턴 쿨타임 0~3·파티 게이지·융합 궁극기·포획 | `index.html`과 같은 피해식·보상·포획률 |
| M3 | 타운 디펜스 — 실시간 6수비·4방향 경고·전술 링·지휘 스킬·S~C 평가·확률 드롭 | 드롭 확률·보상식이 `harness.json`·`fusion_ults.json`과 일치 |
| M4 | Gear/UI — 3탭 가방·장비 선택 화면(2단 레이아웃)·`HarnessRig` 2단계 파이프라인(공통 레이어 + 오버라이드 + 틴팅) | 12종 전부 장비 표시, 오버라이드 1종 이상 검증 |
| M5 | 저장 마이그레이션·Android 가로 내보내기·성능 점검(60fps, 터치 조이스틱) | APK 실행 확인, `user://save.json` 저장/불러오기 왕복 |

---

## 8. 참고 — 원본(`index.html`)에서 옮기지 않은 것

- 루트 `assets/`(소스 시트 PNG 5장)는 이번 이관 범위 밖이며 커밋하지 않는다.
- `index.html`의 CSS·글래스모피즘 DOM UI·`localStorage` 저장 코드는 Godot 씬/테마/`user://save.json`으로 대체한다.
- 사운드(`sfx` WebAudio 비프)는 후속 마일스톤에서 `AudioStreamGenerator` 또는 샘플 에셋으로 이식한다.
