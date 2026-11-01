# Orbit Defense MVP

타원 궤도를 도는 적을 중앙 베이스의 겹쳐진 타워로 처리하는 로그라이트 디펜스 프로토타입.
설계: [plan/mvp-v2.md](plan/mvp-v2.md) (v1 기록: [plan/mvp.md](plan/mvp.md))

## 실행

Godot 4.7로 프로젝트 열고 F5, 또는:

```sh
/Applications/Godot.app/Contents/MacOS/Godot --path .
```

## 조작

| 키 | 동작 |
|---|---|
| 마우스 | 커서 주변 원 안의 적·보물상자 자동 공격 (처치 XP → 레벨업 → 카드, 상자 → 카드 1~5장) |
| P / Space / Esc | 일시정지 |
| 총구 줄의 타겟/우선 버튼 좌/우클릭 (HUD 왼쪽) | 총구별 타겟 모드 / 우선 적 종류 다음/이전 (일시정지 중에도 가능) |
| 1 / 2 / 3, 클릭 | 카드 선택, 능력 카드 후 총구 선택 |
| Q / W / E | 속도 ×1 / ×2 / ×4 |
| D | 사거리·커버 구간 표시 토글 |
| R | 재시작 |
| F5 | `data/config.json` 다시 읽고 재시작 |

## 튜닝

모든 수치는 `data/config.json`. `seed`가 0이면 매 런 랜덤.
레벨 흐름은 `tower_install_segment`(타워 설치 구간)와 `waves.counts`(구간별 적 수)로 조정한다.

## 테스트 / 시뮬레이션

```sh
G=/Applications/Godot.app/Contents/MacOS/Godot
$G --headless --path . --import                                  # 최초 1회 (클래스 캐시)
$G --headless --path . --script res://tests/run_tests.gd         # 단위 + 스모크
$G --headless --path . --script res://tools/balance_sim.gd       # 전략 × 커서 모드별 승률 + 구간별 궤도 적 수
SIM_QUICK=1 $G --headless --path . --script res://tools/balance_sim.gd  # 빠른 튜닝용 (chase, 시드 6개)
```

## 플레이 로그

런 종료 시 `user://logs/run_*.json` 저장 (macOS: `~/Library/Application Support/Godot/app_userdata/Orbit Defense MVP/logs/`).
카드 제시/선택/결정 시간, 구간별 궤도 적 수, 결과 포함.
