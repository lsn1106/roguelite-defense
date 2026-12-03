# 용어집

게임 도메인 용어와, 그 용어를 맡는 모듈. 기획은 `plan/index.md`, 결정 이유는 `docs/adr/`.

| 용어 | 뜻 | 모듈 |
|---|---|---|
| 스테이지 런 (StageRun) | 스테이지 한 번 도전. 구간 진행, 영웅 공격, 슬롯 스핀, 클리어/실패 판정. 씬과 무관한 규칙 전부 | `scripts/game/stage_run.gd` |
| 스테이지 | 구간 6개 묶음. 적 종류·구간별 적 수·체력/보상 배율 (`config.stages`) | config |
| 구간 | 스테이지 안의 10초 단위. 구간마다 적이 스폰된다 | StageRun |
| 마지막 정리 (final sweep) | 마지막 구간 시간이 끝난 뒤 남은 적을 잡는 단계. 다 잡으면 클리어 | StageRun |
| 궤도 포화 | 궤도 위 적 수가 상한(`orbit_cap`)에 닿음 → 실패 | StageRun |
| 적 무리 (EnemySwarm) | 궤도 위 적 전체: 이동, 재생 회복 펄스, 범위·표적 질의, 죽은 적 제거. 공간 색인을 숨긴다. 구현은 C++ `SwarmCore`: 적은 구조체 배열, GDScript에는 `Enemy` 핸들로 보인다 | `scripts/game/enemy_swarm.gd`, `native/src/swarm_core.*` |
| 끌어당김 | 타워가 적의 궤도를 중심 쪽으로 당김(`orbit_scale`). 하한 `orbit.pull_floor`. 복귀 속도 `orbit.return_speed`(0 = 당겨진 궤도에 머묾) | Enemy, TowerSystem |
| 수확 (RunHarvest) | 런 중 얻는 보상 누계: 별가루·골드·처치 수. 골드는 처치·구간 정리, 별가루는 최초 보상(구간 첫 통과·첫 처치·첫 클리어) | `scripts/game/run_harvest.gd` |
| 별가루 | 메타 재화. 런이 끝나면 성도로 가져간다 | RunHarvest → MetaState |
| 골드 | 스테이지 한정 재화. 처치와 광산에서 얻고 슬롯 스핀에 쓴다 | RunHarvest |
| 슬롯머신 | 3×3. 가로·세로·대각선 8줄 중 3칸이 같은 심볼인 줄마다 그 타워 1개. 조커는 아무 심볼 (`config.slot`) | `scripts/core/slot_machine.gd`, StageRun.spin |
| 슬롯 타워 | 슬롯에서 얻는 타워 7종(총·미사일·슬로워·레이저·분쇄기·가우스·광산). 구현상 기지의 총구 하나 + 종류 정의(`kind`, `attack`) | TowerBuild.with_tower, TowerSystem |
| 냉기 | 얼음분사에 맞은 적에게 잠시 붙는 상태. 테슬라 전이가 감쇠 없이 더 멀리 튄다. 감속과 별개 | TowerSystem.chilled |
| 화상 | 화염 방사가 거는 지속 피해. 독 상태를 쓴다(재생 차단). 테슬라 전이가 옮긴다 | Combat, TowerSpecials.chain |
| 잠금 | 보유 타워가 최대 타워 수(`slot.max_towers`)를 넘으면 스핀 불가. 타워는 계속 싸운다 | StageRun.is_slot_locked |
| 총구 | 타워의 발사구. 총구마다 능력·타겟 모드·우선 종류 | TowerBuild |
| 카드 선택 흐름 (CardFlow) | 레벨업 카드 제시 → 선택 → (능력 카드면) 총구 선택. 이번 버전은 꺼짐 (`cards_enabled`) | `scripts/game/card_flow.gd` |
| 성도 | 메타 트리. 별가루로 노드 구매 → 다음 런 config에 덧씌움 | MetaTree, MetaState |
