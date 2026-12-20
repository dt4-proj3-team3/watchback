# ADR-0003: Job batch와 Signal run 생명주기 분리

- 상태: Accepted
- 날짜: 2026-08-26
- 관련 이슈/PR:
- 대체하는 ADR: ADR-0001의 전체 Job 공유 run_id 결정
- 대체된 ADR:

## Context

Source 처리 범위, Fabric 기술 실행, Release 이후 DS·Gold·Web 논리 실행을 한 ID로 표현하면 replay와 결과 검증의 수명주기가 섞인다. 동시에 모든 Job은 자체 실행 범위를 식별할 batch가 필요하고, DS 결과는 Release가 만든 논리 run을 보존해야 한다.

## Decision

- GHSA, EPSS, KEV, Signal Release를 포함한 모든 Job은 Pipeline 시작 시 자기 `batch_id`를 한 번 생성한다. 형식은 `<source>_<UTC yyyyMMddTHHmmssfffZ>_<guid>`다. 같은 Job의 모든 Notebook Activity와 Activity retry는 같은 값을 받고, 별도 replay Job은 새 값을 생성한다. Notebook은 ID를 생성하지 않는다.
- GHSA, EPSS, KEV Source lifecycle은 Pipeline이 Job 시작 시 생성한 `source + batch_id`로 데이터를 식별한다. Source Job은 `gold.meta_run`을 만들지 않는다.
- Signal Release Pipeline은 Fabric이 발급한 내장 `@pipeline().RunId`를 `run_id`로 사용한다. Pipeline은 이 내장 값을 Notebook의 `run_id` Base Parameter에 직접 매핑한다. Activity 재시도는 같은 값을 유지하고 새 Pipeline 실행은 새 값을 사용한다.
- Release가 만든 run_id는 공개 DS View, DS 결과 3개 테이블, Gold와 Web까지 변경 없이 유지한다. `ds_run_id`는 0014에서 검증·backfill 후 제거한다.
- staging, reject, 업무 Silver의 기존 run_id 컬럼은 nullable deprecated 호환 컬럼으로 남기고 새 행에는 NULL을 쓴다. 필터, grain, hash, MERGE 조건에 사용하지 않는다.
- `meta_batch_run`과 `meta_job_run` grain은 각각 `source + batch_id`, 여기에 `job_name`을 더한 값이다. Signal Release도 `source='signal'` batch를 기록한다.
- `meta_source_snapshot` grain은 `source + snapshot_id`다. 최초 batch_id는 immutable lineage다.
- `meta_signal_snapshot_context`는 run_id당 한 행이며 Release batch_id와 선택한 ghsa_batch_id, epss_batch_id, kev_batch_id를 고정한다.
- Release는 자기 batch가 running인지, 선택한 세 Source batch가 completed인지 검사한다. scheduled 실행은 선택한 GHSA snapshot UTC 날짜와 EPSS snapshot 날짜가 같아야 한다. 불일치와 batch lifecycle 오류는 failed로 기록하고 기존 current를 유지한다.
- 공개 DS View는 run_id와 세 Source batch ID를 노출한다. DS는 입력 run_id를 결과 3개 테이블에 그대로 반환하고 Gold Sync는 released Context와 불일치하면 적재와 Publish를 거부한다.
- 호환 스키마 변경은 Migration 0014가 소유한다. 과거 run_id를 Fabric 실행 ID로 추정 backfill하지 않는다.

## Alternatives

- 모든 Job이 하나의 run_id 공유: Source replay와 Signal 재평가 수명이 결합된다.
- batch_id를 Notebook마다 생성: 같은 Job 안에서도 staging과 실행 로그 범위가 갈라진다.
- DS가 별도 ds_run_id 생성: Release Context와 결과를 직접 검증할 수 없다.
- Source에 Pipeline Run ID를 별도 저장: Source lineage는 Pipeline이 생성해 전달한 batch_id만 사용하므로 불필요하다.

## Consequences

Source lane은 독립적으로 snapshot을 등록하고 Signal Resolver가 세 usable snapshot을 조합한다. Pipeline은 Job별 `batch_id`를 만들고, Signal Release에서만 `@pipeline().RunId`를 `run_id` Base Parameter에 직접 배선해야 한다. 저장소에는 Pipeline 정의가 없으므로 원격 Fabric Item을 조회한 뒤 배선한다. DS, Gold, Web Runtime 구현은 갱신된 계약을 따르는 후속 팀 작업이다.

## Verification

Source Notebook의 run_id 요구·필터·MERGE가 없는지, 모든 Job의 batch_id가 Activity 간 유지되는지, 14/15가 Release batch와 Source batch lifecycle을 검사하는지 확인한다. scheduled 실행은 GHSA/EPSS 날짜 일치·불일치 케이스를 검증한다. 0014 최초·재실행, legacy ds_run_id backfill/제거, Source replay, Signal release, DS 결과 3개 테이블의 run_id와 Gold 거부 조건을 검증한다.
