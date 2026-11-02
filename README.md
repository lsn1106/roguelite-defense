# Orbit Defense MVP

타원 궤도를 도는 적을 중앙 베이스의 겹쳐진 타워로 처리하는 로그라이트 디펜스 프로토타입.
설계: [plan/mvp-v2.md](plan/mvp-v2.md) (v1 기록: [plan/mvp.md](plan/mvp.md))

## 흐름

실행하면 **성도**(메타 트리) 화면에서 시작한다. 스테이지 출격 → 궤도 포화로 실패하거나 모든 적 처치로 클리어 → 수확한 별가루로 성도 노드 구매 → 다시 출격.
처음엔 타워 없이 커서만으로 싸우고 금방 실패한다. 스테이지 중 처치로 모은 **골드**(런마다 초기화)로 타워와 총구를 설치하고(B),
타워 능력치·총구 해금·시작 골드는 **별가루**로 성도에서 강화한다. 스테이지 클리어 시 다음 스테이지 개방.
진행은 `user://save.json`에 저장된다
(macOS: `~/Library/Application Support/Godot/app_userdata/Orbit Defense MVP/save.json`, 지우면 초기화).
설계: [plan/growth-td.md](plan/growth-td.md)

## 구조

용어와 모듈 대응은 [CONTEXT.md](CONTEXT.md).

| 계층 | 파일 |
|---|---|
| 앱 흐름 (성도 ↔ 런, 저장) | `scripts/meta/app.gd`, `meta_screen.gd` |
| 씬 어댑터 (입력·HUD·이펙트·일시정지) | `scripts/game/game.gd` |
| 규칙 (씬 없이 테스트·시뮬레이션) | `stage_run.gd` → `enemy_swarm.gd`, `run_harvest.gd`, `card_flow.gd`, `tower_system.gd`, `chest_field.gd` |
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
| 마우스 | 커서 주변 원 안의 적·보물상자 자동 공격 (처치·상자 → 별가루, 커서 처치 보너스) |
| P / Space / Esc | 일시정지 |
| 총구 줄의 타겟/우선 버튼 좌/우클릭 (HUD 왼쪽) | 총구별 타겟 모드 / 우선 적 종류 다음/이전 (일시정지 중에도 가능) |
| B, 하단 버튼 | 골드로 타워 설치 → 다음 총구 설치 (성도에서 해금한 수까지) |
| Enter | 성도에서 최신 스테이지 출격 / 결과 화면에서 성도로 |
| Q / W / E | 속도 ×1 / ×2 / ×4 |
| D | 사거리·커버 구간 표시 토글 |
| R / F5 | 재시작 / config 다시 읽기 (단일 런 디버그 모드에서만) |

## 튜닝

모든 수치는 `data/config.json`. `seed`가 0이면 매 런 랜덤.
궤도: `orbit.min_scale`(체력 0일 때 궤도 축소 비율), `shrink_speed`, `lane`/`wobble`/`wobble_speed`(지터).
스테이지는 `stages` (적 종류, 구간별 적 수, 구간별 엘리트, 체력·보상 배율, 클리어 보너스). 구간 길이 `segment_seconds`.
성도 노드는 `data/meta_tree.json` (효과 = config 경로에 mult/add/set, `requires`로 선행 노드). 시작 총구 수는 `muzzle.count`(0 = 타워 없음), 설치 가능 수 `muzzle.unlocked`, 설치 가격 `muzzle.install_costs`, 총구별 능력 `muzzle.loadout`, 골드 `gold`.
`cards_enabled`를 켜면 런 안 카드 선택(레벨업)이 돌아온다(이번 버전은 꺼둠).

## 테스트 / 시뮬레이션

```sh
G=/Applications/Godot.app/Contents/MacOS/Godot
$G --headless --path . --import                                  # 최초 1회 (클래스 캐시)
$G --headless --path . --script res://tests/run_tests.gd         # 단위 + 스모크
$G --headless --path . --script res://tools/balance_sim.gd       # (카드 모드 전용) 전략 × 커서 모드별 승률
SIM_QUICK=1 $G --headless --path . --script res://tools/balance_sim.gd  # 빠른 튜닝용 (chase, 시드 6개)
$G --headless --path . --script res://tools/meta_sim.gd          # 메타 진행: 런별 스테이지·도달 구간·런 길이·누적 시간·노드 수
$G --path . res://scenes/main.tscn                               # 메타 없이 단일 런(디버그, R 재시작)
```

## 플레이 로그

런 종료 시 `user://logs/run_*.json` 저장 (macOS: `~/Library/Application Support/Godot/app_userdata/Orbit Defense MVP/logs/`).
카드 제시/선택/결정 시간, 구간별 궤도 적 수, 결과 포함.
