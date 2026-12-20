# Fabric Orchestration

00_run_start.ipynb는 Source와 Signal lifecycle을 분리한다. Pipeline 정의는 저장소에 없으며 배포 전 Fabric 원격 Item 정의와 Base Parameter 배선을 먼저 확인한다.

## Source lifecycle

source가 ghsa, epss, kev이면 run_id를 요구하지 않고 gold.meta_run을 만들지 않는다.

필수 Parameter는 batch_id, job_name, source, run_mode다. Pipeline은 Job 시작 시 `batch_id=<source>_<UTC yyyyMMddTHHmmssfffZ>_<guid>`를 한 번 생성해 해당 Job의 모든 Notebook Base Parameter에 전달한다. Activity 재시도에도 같은 값을 사용하고 별도 replay Job은 새 batch_id를 만든다. `start`, `complete_batch`, `fail_batch` action은 silver.meta_batch_run의 source + batch_id grain만 전환한다. 같은 source + batch_id의 중복 행은 시작 단계에서 차단한다.

## Signal lifecycle

source=signal도 Release Job 전용 `batch_id`를 사용한다. 필수 Parameter는 batch_id, run_id, job_name, trigger_type, as_of, run_mode, schema_version이며 source_lane은 watchback이다.

Pipeline은 Release Job 시작 시 `batch_id=signal_<UTC yyyyMMddTHHmmssfffZ>_<guid>`를 한 번 생성하고, Fabric 내장 `@pipeline().RunId`를 Notebook Base Parameter `run_id`에 직접 전달한다. `start`는 Release batch와 `gold.meta_run`을 함께 시작하고, `complete_batch`/`fail_batch`는 Release batch를, `complete_run`/`fail_run`은 논리 실행을 전환한다. Activity 재시도는 같은 run_id와 batch_id를 유지하며 새 Pipeline Job은 새 ID와 새 batch_id를 사용한다.

Source batch 식은 `@concat('<source>_', formatDateTime(utcNow(),'yyyyMMddTHHmmssfffZ'), '_', guid())`를 기준으로 한다. Signal `run_id`는 `@pipeline().RunId`를 직접 사용하며, batch 식은 Set Variable 단계에서 한 번만 평가해야 한다.

14/15는 Release batch가 running인지와 선택한 GHSA/EPSS/KEV batch가 completed인지 검증한다. scheduled trigger에서는 GHSA와 EPSS의 선택 snapshot UTC 날짜가 같아야 한다. 각 Notebook Activity는 Python 전역 공유에 의존하지 않고 Pipeline Base Parameter를 명시적으로 받는다. Scheduler와 KEV Invoke의 `trigger_type`, Job별 `batch_id`, Signal `run_id=@pipeline().RunId` 배선은 원격 정의 확인 후 검증한다.
