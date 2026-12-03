# 적

- **상태**: 구현 (일반·대형·엘리트 사용)
- **코드**: `scripts/game/enemy_factory.gd`, `scripts/game/enemy_motion.gd`, `scripts/game/enemy_swarm.gd`, `native/src/enemy_data.cpp`, `native/src/swarm_core.cpp`
- **config**: `enemies`, `orbit`, `regen`

## 종류

| 적 | 체력 | 속도 | 역할 |
|---|---|---|---|
| 일반 | 10 | 80 | 기준. 여러 마리를 한 번에 맞히는 타워(산탄)가 유리 |
| 대형 | 180 | 45 | 큰 한 방(저격)과 피해 성장이 의미를 갖게 함 |
| 엘리트 | 600 | 55 | 드물게 나오는 매우 튼튼한 적. 처치하면 골드를, 처음 잡으면 별가루를 따로 준다([economy.md](economy.md)). 단일 대상 화력(저격)이 유리 |

- 스테이지는 `enemies`로 쓸 적을, `enemy_mix`로 스테이지별 등장 구간(`unlock`)·비중(`weight`)을 정한다.
- config에는 고속·재생도 정의돼 있지만 아직 어느 스테이지에도 나오지 않는다.

## 궤도

- 적은 중앙 기지를 도는 타원 궤도를 돈다.
- 스테이지에는 크기가 다른 궤도가 여러 개 있을 수 있다. 적은 자기를 내보낸 스포너의 궤도를 돈다([stage.md](stage.md)).
- **끌어당김**: 끌어당기는 타워(가우스)에 맞으면 궤도 안쪽으로 들어온다(최대 반경의 25%까지). 원래 궤도로 돌아가지 않고 줄어든 궤도를 계속 돈다.

## 구현

적은 C++ 배열로 처리한다([ADR-0001](../docs/adr/0001-native-enemy-array.md)).
