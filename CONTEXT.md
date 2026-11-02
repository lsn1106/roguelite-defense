# 용어집

게임 도메인 용어와, 그 용어를 맡는 모듈. 설계 배경은 `plan/`.

| 용어 | 뜻 | 모듈 |
|---|---|---|
| 스테이지 런 (StageRun) | 스테이지 한 번 도전. 구간 진행, 영웅 공격, 설치, 클리어/실패 판정. 씬과 무관한 규칙 전부 | `scripts/game/stage_run.gd` |
| 스테이지 | 구간 6개 묶음. 적 종류·구간별 적 수·엘리트·체력/보상 배율 (`config.stages`) | config |
| 구간 | 스테이지 안의 10초 단위. 구간마다 적이 스폰된다 | StageRun |
| 마지막 정리 (final sweep) | 마지막 구간 시간이 끝난 뒤 남은 적을 잡는 단계. 다 잡으면 클리어 | StageRun |
| 궤도 포화 | 궤도 위 적 수가 상한(`orbit_cap`)에 닿음 → 실패 | StageRun |
| 적 무리 (EnemySwarm) | 궤도 위 적 전체: 이동, 재생 회복 펄스, 범위·표적 질의, 죽은 적 제거. 공간 색인을 숨긴다. 구현은 C++ `SwarmCore`: 적은 구조체 배열, GDScript에는 `Enemy` 핸들로 보인다 | `scripts/game/enemy_swarm.gd`, `native/src/swarm_core.*` |
| 궤도 축소 | 체력이 줄수록 적의 궤도가 중심 쪽으로 줄어듦 (`orbit.min_scale`) | Enemy |
| 수확 (RunHarvest) | 런 중 얻는 보상 누계: 별가루·골드·처치 수. 처치·상자·클리어 보상 규칙 | `scripts/game/run_harvest.gd` |
| 별가루 | 메타 재화. 런이 끝나면 성도로 가져간다 | RunHarvest → MetaState |
| 골드 | 런 한정 재화. 타워·총구 설치에 쓴다 | RunHarvest |
| 설치 | 골드로 타워(첫 총구) → 다음 총구를 단다. 성도 해금 수까지 | StageRun.install_next |
| 총구 | 타워의 발사구. 총구마다 능력·타겟 모드·우선 종류 | TowerBuild |
| 카드 선택 흐름 (CardFlow) | 레벨업 카드 제시 → 선택 → (능력 카드면) 총구 선택. 이번 버전은 꺼짐 (`cards_enabled`) | `scripts/game/card_flow.gd` |
| 성도 | 메타 트리. 별가루로 노드 구매 → 다음 런 config에 덧씌움 | MetaTree, MetaState |
