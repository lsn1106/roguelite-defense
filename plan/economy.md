# 재화와 성도

- **상태**: 구현
- **코드**: `scripts/game/run_harvest.gd`(골드·별가루), `scripts/game/stage_run.gd`(`_pay_segment_clear`), `scripts/core/meta_tree.gd`, `scripts/meta/meta_screen.gd`
- **config**(수치 원본): `gold`, `shards`, `slot.cost`, `enemies.<종류>.bounty`, `stages[].reward_mult`, `stages[].clear_bonus`, `data/meta_tree.json`

## 재화

| 재화 | 범위 | 얻는 곳 | 쓰는 곳 |
|---|---|---|---|
| 골드 | 스테이지 | 적 처치(확률), 엘리트 처치, 구간 정리 보너스 | 스핀 |
| 별가루 | 영구 | 적 처치(확률), 엘리트 처치, 구간 정리 보너스, 스테이지 클리어 | 성도 |

## 처치 보상

- 구간마다 처치 보상 예산이 있다(`gold.kill_budget`, `shards.kill_budget`). 적 하나를 처치하면 `예산 / 그 구간 적 수` 확률로 1개를 준다.
- 그래서 적이 60마리든 6000마리든 구간 하나를 다 잡으면 예산만큼 받는다.
- 확률은 지금 진행 중인 구간 기준이다. 이전 구간에서 남은 적도 현재 구간 확률을 따른다.
- **엘리트**: 위 확률 보상과 별개로 처치할 때마다 정해진 골드와 별가루(`enemies.elite.bounty`, 별가루는 스테이지 보상 배율 적용)를 준다.

## 보너스

- **구간 정리**: 구간 스폰이 끝나고 궤도의 적을 모두 처치하면 골드와 별가루(`gold.segment_bonus`, `shards.segment_bonus`). 구간당 한 번.
- **스테이지 클리어**: 별가루(`stages[].clear_bonus`).
- 목표: 구간당 스핀 약 6회. (처치 예산 + 정리 보너스) ÷ 스핀 비용(`slot.cost`)으로 맞춘다.

## 성도

| 노드 | 효과 |
|---|---|
| 시작 골드 | 스테이지 시작 골드 증가 |
| 궤도 여유 | 포화 상한 증가 |
| 타워 슬롯 | 최대 타워 수 증가 |
| 미사일 해금 | 슬롯에 미사일 등장 (해금 전엔 X) |

- 레벨 수·가격·효과 값은 `data/meta_tree.json`이 원본이다. 성도 화면은 노드마다 다음 레벨 효과를 그 값으로 계산해 보여준다.
