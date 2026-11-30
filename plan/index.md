# 기획 index

궤도를 도는 수만 마리의 적을 잡는 디펜스. 타워는 골드로 슬롯머신을 돌려 당첨된 것을 쓴다. 당첨률은 처음엔 낮고, 퍽과 전역 능력을 개방하며 점점 올라간다.

필요한 파일만 읽는다. 용어와 모듈 대응은 [`../CONTEXT.md`](../CONTEXT.md), 결정 이유는 [`../docs/adr/`](../docs/adr/). 튜닝 수치는 `data/config.json`에 있고 문서에는 쓰지 않는다.

## 용어

- **스테이지**: 한 번 출격해서 클리어하거나 실패할 때까지.
- **구간**: 스테이지 안에서 적을 스폰하는 단위.
- **성도**: 스테이지 밖 메타 화면. 별가루로 전역 능력을 개방한다.

## 루프

```
성도(전역 능력) ─ 출격 ─▶ 스테이지 (구간 1 … N)
                          ├ 적 처치 → 골드
                          ├ 골드로 스핀 → 당첨 → 타워 획득 / 융합
                          └ 클리어 or 실패 → 별가루 → 성도에서 전역 능력 개방
```

## 파일

| 파일 | 내용 |
|---|---|
| [stage.md](stage.md) | 궤도·스포너·구간 구성, 실패·클리어 |
| [stage-design.md](stage-design.md) | 스테이지 디자인 원칙: 누적 타워 수, 구간별 요구 DPS, 타워 수로 요구 DPS를 채우는 구성 |
| [enemy.md](enemy.md) | 적 종류, 궤도, 끌어당김 |
| [balancing.md](balancing.md) | 밸런싱 방법, 메타 시뮬레이터, DPS 측정, 목표 |
| [slot.md](slot.md) | 판, 8줄 판정, 조커, 보상, 넛지, 잠금, 일시정지 |
| [towers.md](towers.md) | 타워 7종, 사거리 역할, 특성, 희귀도 |
| [fusion.md](fusion.md) | 융합, 레벨, 3레벨 테크 |
| [economy.md](economy.md) | 골드, 별가루, 성도 전역 능력 |
| [perks.md](perks.md) | 퍽 후보 |
| [reports/](reports/) | DPS 측정 결과. 그룹별 csv(dps_gun, dps_missile, dps_combos, dps_stage<N>)가 원본, dps_<타워>.html(타워·조합)·dps_stage<N>.html(구간 요구 DPS)은 csv로 생성. `tools/dps_bench.gd` |
| [ideas/](ideas/) | 사용자 아이디어 메모 원본 |
| [archive/](archive/) | 폐기된 기획(mvp, mvp-v2, growth-td) |

## 문서 규칙

- 하위 파일 머리에 상태·코드·config 키를 둔다.
- 결정된 규칙만 쓴다. 변경 이력·이유는 쓰지 않는다(이유는 ADR).
