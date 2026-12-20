# ADR-0001: Silver v6 release와 snapshot context 경계

- 상태: Superseded
- 날짜: 2026-08-21
- 관련 이슈/PR:
- 대체하는 ADR:
- 대체된 ADR: ADR-0003의 Source/Signal ID 생명주기 결정

## Context

v5 Silver는 DE 실행 `batch_id`, package registry, advisory 단일 CVSS, current alias/affected와 소비자별 snapshot 선택을 함께 사용했다. 이 구조는 재시도 lineage와 Web `batch_id` 의미를 혼동시키고, CVSS 원천과 mapping 삭제 이력을 잃으며, DS 입력 기준 시점을 고정하지 못한다.

## Decision

- 하나의 Watchback 논리 실행은 모든 Job이 같은 `run_id`와 `gold.meta_run.source_lane='watchback'`을 사용한다. 각 Job은 자기 `batch_id`를 만들고 실제 source(`ghsa`, `epss`, `kev`, `signal`)를 `silver.meta_batch_run.source`에 기록한다. DS 결과의 `gold_rereview_batch.batch_id`는 소유 테이블과 의미가 다른 별도 계약이다.
- `silver_package`를 제거하고 affected가 package 정규화 필드를 직접 소유한다.
- 모든 GHSA CVSS 후보를 SCD2로 보존한다. advisory 대표값은 유효한 v3.1을 우선하고 지원 가능한 유효 후보로 fallback하며 선택 원천을 기록한다.
- alias와 affected를 SCD2로 관리해 mapping/range의 추가·변경·삭제를 복원한다.
- source snapshot은 Silver lane의 release gate 통과 후에만 등록한다.
- run별 signal snapshot context가 EPSS/GHSA/KEV 기준 시점을 고정하며 DS View는 Context만 참조한다. View가 `MAX()`나 날짜 계산으로 snapshot을 재선택하지 않는다. 기준시점은 `gold.meta_run.as_of`다.
- Lookback은 선택적 정책이며 30일을 기본값으로 두지 않는다. 정책 미설정 시 previous/lookback 값은 NULL이고, 정책이 설정됐지만 실제 `success/usable` Snapshot이 없으면 Context는 `blocked`다.
- 필요한 current가 아직 없으면 `blocked`, 코드·schema·중복 Snapshot 오류는 `failed`, 정상 후보는 `ready`다. 공개 View는 검증을 통과한 `released AND is_current=true` Context만 노출한다.
- release는 대상 `run_id + batch_id + ready` 후보와 current-count guard를 사용한 단일 Delta MERGE다. 후보 부재나 검증 실패 시 기존 current를 유지한다.
- Gold 공개 경로와 테이블 구성 결정은 ADR-0002의 단일 rereview 경로 결정으로 대체한다.
- 실행 가능한 DDL은 순서가 있는 Migration만 소유한다.

## Alternatives

- DE lineage에 별도 이름 `de_batch_id` 도입: Web 전달 `batch_id`와 이름이 갈라져 계약이 두 배로 늘고, Silver 내부·Web 두 계층 모두 결국 "batch_id"로 부르는 관행과 어긋난다. 대신 이름은 `batch_id`로 통일하고 계층별(Silver 내부 vs Gold Web/Publish) 값 의미 차이를 계약 문서에 명시하기로 했다.
- CVSS 대표값만 보존: 원천 변경과 selection을 재현할 수 없다.
- 소비자가 최신 snapshot 계산: 동일 run의 입력이 시간에 따라 달라진다.
- `silver_package` 유지: affected와 같은 값을 중복 소유하고 동기화 계약이 늘어난다.

## Consequences

- v6 Silver 소비자는 새 키와 lineage를 따라야 하며 새 Lakehouse에는 Migration 0001~0010을 순서대로 적용한다.
- SCD2와 후보 CVSS 보존으로 저장·검증 비용이 증가하지만 삭제·선택 이력을 재현할 수 있다.
- source 지연은 최신값이나 가상 날짜로 암묵 fallback하지 않고 `blocked` Context와 품질 flag로 처리한다. 실행·정합성 오류는 `failed`로 구분한다.
- Gold·Web 공개 `batch_id`와 DS `ds_batch_id`는 변경하지 않는다.

## Verification

- Silver/DE 메타에 `de_batch_id`, `silver_package`, package Notebook 참조가 없는지 검색한다.
- CVSS v3.1 우선, fallback, invalid/NULL과 candidate lineage를 검증한다.
- alias/affected 동일 입력, 변경, 삭제 재실행에서 current 행 전환을 검증한다.
- `ready`가 공개되지 않고 release 실패 시 기존 current가 유지되며, 성공 후 current가 대상 `run_id + batch_id` 한 행인지 검증한다.
