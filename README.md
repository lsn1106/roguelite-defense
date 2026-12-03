# Orbit Defense MVP

타원 궤도를 도는 적을 중앙 베이스의 겹쳐진 타워로 처리하는 로그라이트 디펜스 프로토타입.
기획: [plan/index.md](plan/index.md) · 의사결정: [docs/adr/](docs/adr/)

## 흐름

실행하면 **성도**(메타 트리) 화면에서 시작한다. 스테이지 출격 → 궤도 포화로 실패하거나 모든 적 처치로 클리어 → 수확한 별가루로 성도 노드 구매 → 다시 출격.
총 타워 1개로 시작한다. 스테이지 중 처치로 모은 **골드**(스테이지마다 초기화)로 왼쪽 **슬롯머신**을 돌려(S)
당첨된 줄마다 타워를 얻는다. 타워 능력치·시작 골드 등은 **별가루**로 성도에서 강화한다. 스테이지 클리어 시 다음 스테이지 개방.
진행은 `user://save.json`에 저장된다
(macOS: `~/Library/Application Support/Godot/app_userdata/Orbit Defense MVP/save.json`, 지우면 초기화).

## 구조

용어와 모듈 대응은 [CONTEXT.md](CONTEXT.md).

| 계층 | 파일 |
|---|---|
| 앱 흐름 (성도 ↔ 런, 저장) | `scripts/meta/app.gd`, `meta_screen.gd` |
| 씬 어댑터 (입력·HUD·이펙트·일시정지) | `scripts/game/game.gd` |
| 규칙 (씬 없이 테스트·시뮬레이션) | `stage_run.gd` → `enemy_swarm.gd`, `run_harvest.gd`, `card_flow.gd`, `tower_system.gd` |
| 화면 | `world_view.gd`(배경) → `enemy_layer.gd`(MultiMesh) → `overlay_view.gd`, `scripts/ui/` |
| 순수 로직 | `scripts/core/` (궤도, 웨이브, 타워 빌드, 카드 풀, 성도) |
| 네이티브 (C++ GDExtension) | `native/src/` — `SwarmCore`가 적을 POD 구조체 배열(`EnemyData`)로 보관하고 이동·공간 색인·질의·탄 충돌·렌더 버퍼를 처리. `Enemy`는 GDScript용 핸들(적마다 하나, 제거되면 데이터 사본을 들고 분리). `enemy_factory.gd`가 설정으로 생성, `enemy_swarm.gd`가 상속해 생성자·우선 타입 규칙만 더함 |

## 실행

먼저 네이티브 라이브러리를 빌드한다 (CMake 3.17+, C++17 컴파일러; 결과물은 `bin/`, git 제외):

```sh
git submodule update --init                                      # native/godot-cpp (godot-4.5-stable)
cmake -S native -B native/build -DCMAKE_BUILD_TYPE=Release -DGODOTCPP_TARGET=template_debug
cmake --build native/build -j8
```

`native/src/` 를 고치면 `cmake --build native/build -j8` 후 Godot을 다시 실행한다. 라이브러리가 없으면 `Enemy`를 쓰는 스크립트가 컴파일되지 않는다.

Godot 4.7로 프로젝트 열고 F5, 또는:

```sh
/Applications/Godot.app/Contents/MacOS/Godot --path .
```

## 조작

| 키 | 동작 |
|---|---|
| 마우스 | 커서 주변 원 안의 적 자동 공격 (커서 처치 보너스) |
| P / Space / Esc | 일시정지 |
| T, 타워 현황 버튼 | 타워별 준 피해·잡은 적·DPS 팝업. 팝업의 타겟/우선 버튼 좌/우클릭으로 타겟 모드 / 우선 적 종류 다음/이전 (일시정지 중에도 가능) |
| S, 스핀 버튼 | 골드로 슬롯머신 스핀. 최대 타워 수를 넘으면 잠김 |
| Enter | 성도에서 최신 스테이지 출격 / 결과 화면에서 성도로 |
| Q / W / E | 속도 ×1 / ×2 / ×4 |
| D | 사거리·커버 구간 표시 토글 |
| R / F5 | 재시작 / config 다시 읽기 (단일 런 디버그 모드에서만) |
| [ / ] · G · K | (디버그 빌드) 구간 이동 · 골드 +100 · 적 전부 제거 |
| +총 … +가 버튼 | (디버그 빌드) 그 타워 추가. 해금·스테이지와 무관 |
| Lv+ 버튼 | (디버그 빌드) 재료 없이 타워 레벨 +1. 3레벨 테크는 직접 고른다 |

## 튜닝

모든 수치는 `data/config.json`. `seed`가 0이면 매 런 랜덤.
궤도: `orbit.pull_floor`(끌어당김 하한 배율), `return_speed`(당겨진 적의 복귀 속도), `lane`/`wobble`/`wobble_speed`(지터).
스테이지는 `stages` (적 종류, 구간별 적 수, 체력·보상 배율, 클리어 보너스). 구간 시간은 구간마다 `spawn_seconds`(스폰)와 `clear_seconds`(정리, 마지막 구간은 제한시간).
성도 노드는 `data/meta_tree.json` (효과 = config 경로에 mult/add/set, `requires`로 선행 노드). 슬롯은 `slot`(스핀 비용 `cost`, 최대 타워 수 `max_towers`, 조커 비중 `joker_weight`, 타워 종류별 `towers.<kind>`: 등장 비중 `weight`, 능력 `abilities`, 공격 방식 `attack`, 배율·사거리 등), 골드 `gold`.
`cards_enabled`를 켜면 런 안 카드 선택(레벨업)이 돌아온다(이번 버전은 꺼둠).

## 테스트 / 시뮬레이션

```sh
G=/Applications/Godot.app/Contents/MacOS/Godot
$G --headless --path . --import                                  # 최초 1회 (클래스 캐시)
$G --headless --path . --script res://tests/run_tests.gd         # 단위 + 스모크
$G --headless --path . --script res://tools/balance_sim.gd       # (카드 모드 전용) 전략 × 커서 모드별 승률
SIM_QUICK=1 $G --headless --path . --script res://tools/balance_sim.gd  # 빠른 튜닝용 (chase, 시드 6개)
$G --headless --path . --script res://tools/meta_sim.gd          # 메타 진행: 단계별(기대 별가루로 성도 구매) 조합별 도달 구간·클리어율·노드 수
$G --headless --path . --script res://tools/dps_bench.gd         # 타워·레벨·테크·조합별 DPS 표와 구간 요구 DPS (plan/balancing.md), 성도 탭(meta.html)
DPS_ONLY=gun $G --headless --path . --script res://tools/dps_bench.gd  # 그 그룹만 다시 측정 (missile, combos, stages, 쉼표로 여러 개, report = 페이지만)
DPS_ONLY=stages DPS_ODDS=5 $G --headless --path . --script res://tools/dps_bench.gd  # 스테이지 확인 조합을 시드 5개로 재생해 클리어 확률도 기록 (선택)
$G --path . res://scenes/main.tscn                               # 메타 없이 단일 런(디버그, R 재시작)
```

## 플레이 로그

런 종료 시 `user://logs/run_*.json` 저장 (macOS: `~/Library/Application Support/Godot/app_userdata/Orbit Defense MVP/logs/`).
카드 제시/선택/결정 시간, 구간별 궤도 적 수, 결과 포함.
