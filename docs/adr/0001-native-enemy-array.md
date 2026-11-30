# ADR-0001: 적은 C++ 구조체 배열로 두고 GDScript에는 핸들로만 노출

## Status

Accepted (2026-11-27)

## Context

목표는 궤도의 적 수만~수십만 마리. GDScript 객체(적 1마리 = 1 RefCounted)로는 이동·타게팅이 수천 마리에서 프레임 한도를 넘었다.

## Decision

- 적 데이터는 `SwarmCore`(GDExtension) 안의 `std::vector<EnemyData>`(POD)에 둔다. 이동·피격·타게팅·렌더 버퍼 생성은 C++에서 한다.
- GDScript는 `Enemy` 핸들로만 적에 접근한다. 핸들은 슬롯을 가리키고, 처치(`take_dead`) 시 데이터 사본을 들고 분리된다.
- 생성은 `EnemyFactory.create(...)`. 수치 타입(스칼라 double, 벡터 float)은 GDScript와 맞춘다.

## Consequences

- 10만 마리 로직 약 8.8ms. 병목은 렌더 필레이트로 옮겨 갔다(픽셀아트 저해상도 렌더로 해결 예정).
- C++ 변경은 cmake 재빌드가 필요하다. GDScript만 바꾸면 재빌드 불필요.
- 적 단위 로직을 추가할 때 GDScript에서 직접 루프를 돌지 말고 `SwarmCore`에 메서드를 추가한다.
