> 현재 ID 생명주기 결정은 ADR-0003과 Migration 0014가 우선한다.

# Watchback Microsoft Fabric Medallion 아키텍처 v6

> 상태: 현재 로컬 Migration과 Runtime Notebook의 실행 계약
> 범위: Bronze 선택, Silver/Staging, Snapshot Context, Gold/Publish, 실행 lineage

## 1. 계층과 소유권

| 계층 | 소유자 | 책임 |
| --- | --- | --- |
| Bronze | DE 수집 | 원본 파일과 수집 메타를 불변 보존 |
| `staging` | DE Silver Runtime | 한 source `batch_id` 안에서 validate/build hand-off |
| Silver | DE | 원천 정제, SCD2, Snapshot registry, DS 입력 신호 |
| DS | DS | 고객 독립 후보·점수·Evidence 생성 |
| Gold | DE | 확정된 DS rereview 결과를 검증·보존 |
| Publish | DE | 완료된 결과만 View로 공개 |
| Web | Web | Publish View를 동기화하고 조직 Alert와 연결 |

Runtime Notebook은 DDL, 자동 테이블 생성, `mergeSchema`를 수행하지 않는다. Schema와 View는 `fabric/workspace/migrations/`가 소유한다.

## 2. 실행 식별자와 상태

- Source Pipeline은 `run_id`를 만들지 않는다. `run_id`는 Signal Release에서 시작해 DS, Gold, Web까지 전달한다.
- GHSA·EPSS·KEV와 Signal Release는 각각 Pipeline이 Job 시작 시 만든 `batch_id`를 Job 내부에서 유지한다. GHSA·EPSS·KEV에는 `run_id`가 없고, Signal Release만 Fabric 내장 `@pipeline().RunId`를 `run_id`로 직접 전달한다.
- Python 전역변수를 Notebook 사이에서 공유하지 않는다. 모든 값은 Base Parameter로 전달하고 parameter cell은 `globals().get(...)`으로 받는다.
- `gold.meta_run`의 grain은 `run_id` 한 행이다. `source_lane`은 항상 전체 orchestration을 뜻하는 `watchback`이다.
- `silver.meta_batch_run` grain은 `source + batch_id`이며 source는 `ghsa`, `epss`, `kev`, `signal`이다.
- `silver.meta_job_run` grain은 `source + batch_id + job_name`이다.
- Signal은 release 전 실패 재시도에서만 같은 `run_id`를 재사용한다. 실행 중인 다른 Fabric attempt와 completed/released 재평가는 거부한다.
- Source lifecycle은 `silver.meta_batch_run`만 변경한다. Signal Release는 자기 Job batch를 `silver.meta_batch_run`에, 논리 run을 `gold.meta_run`에 각각 기록한다.
- 저장 상태와 View 조건은 소문자다. Run/Batch는 `running`, `completed`, `failed`; source snapshot은 `success`; Context는 `ready`, `released`, `blocked`, `failed`를 사용한다.

`gold.meta_run`은 다음 11개 컬럼을 가진다.

`run_id`, `source_lane`, `run_mode`, `as_of`, `started_at`, `finished_at`, `status`, `schema_version`, `error_code`, `error_message`, `trigger_type`

개별 source와 `batch_id`는 `silver.meta_batch_run`이 소유한다.

## 3. Bronze 선택과 Staging 격리

Validate Notebook은 임의의 최신 파일이나 현재 날짜를 사용하지 않는다. Pipeline이 전달한 source별 입력 경로·Snapshot 기준을 사용하고 Bronze 파일의 경로/파일명/수집 메타가 그 기준과 일치하는지 검증한다.

- GHSA: 전달된 GHSA 입력 경계 안의 Advisory 객체를 읽는다.
- EPSS: 전달된 `snapshot_date`와 파일의 실제 기준일이 일치해야 한다.
- KEV: watermark 이후 Event Envelope를 읽되 성공한 상태 적용 뒤에만 watermark를 전진시킨다.

6개 hand-off 테이블은 `staging.ghsa_valid`, `staging.ghsa_normalized`, `staging.epss_valid`, `staging.kev_valid`, `staging.kev_watermark`, `staging.new_active_cve`다. 모든 staging 행은 `batch_id`를 가진다. `read_staging()`과 `write_staging()`은 이 값이 없으면 실패하고 해당 범위만 교체한다. 호환 `run_id`는 nullable이며 새 행은 NULL이다. 다른 실행의 행을 변경하지 않는다.

GHSA·KEV `raw_payload`는 Bronze 파일 전체가 아니라 해당 staging 행에 대응하는 Advisory 또는 Event Envelope 한 건의 전체 JSON 문자열이다. Reject는 `silver`에 유지하며 같은 lineage를 기록한다.

## 4. Silver 업무 테이블과 Notebook

현재 Runtime 순서는 다음과 같다.

```text
00_silver_common
01_validate_ghsa → 02_normalize_ghsa → 02a_build_ghsa_cvss
                 → 03_build_advisory_ghsa / 04_build_vuln_alias / 05_build_affected_range
                 → 07_build_active_cve_set
08_validate_epss → 09_build_silver_epss → 10_build_epss_distribution
11_validate_kev → 12_build_silver_kev
13_reconcile_silver_fabric_safe
14_resolve_signal_snapshot_context
15_validate_ds_signal_view
```

`silver_package`와 `06_build_package`는 현재 실행 계약에 존재하지 않는다. Package 정규화 값은 `silver.silver_advisory_ghsa_affected`가 직접 소유한다. CVSS 물리 테이블은 `silver.silver_ghsa_cvss`다.

Affected business key는 `ghsa_id + package_key + affected_range`이며 nullable range 비교에는 NULL-safe equality를 사용한다. Alias와 Affected는 변경/삭제를 재현하도록 SCD2로 관리한다. `active_cve_set`은 `is_active`, `deactivated_at`, `discovered_by_batch_id`로 scope 이력을 보존한다.

`silver.silver_kev`에는 `kev_listed` 물리 컬럼이 없다. added/changed는 유효행을 열고 removed는 기존 open 행만 닫으며 false 행을 만들지 않는다. 공개 boolean은 Context의 as-of 시점에 유효한 KEV 행 존재 여부로 계산한다. Watermark 컬럼은 `last_successful_timestamp`다.

## 5. Reconcile과 Source Snapshot

13번 Notebook은 각 source build의 성공 여부와 정합성을 확인한 뒤에만 `silver.meta_source_snapshot`을 등록한다. 단순 건수 일치만 성공 조건으로 쓰지 않고 grain 중복, 필수 키·타입, source 기준시점, 누락/reject, build 결과를 함께 검사한다.

`meta_source_snapshot` grain은 `(source, snapshot_id)`이며 유효 조건은 `status='success' AND is_usable=true`다. 컬럼은 `source`, `snapshot_id`, `snapshot_at`, `status`, `is_usable`, `quality_flags`, deprecated `run_id`, `batch_id`, `released_at`다. 이미 등록된 Snapshot의 기준시점·상태·사용 가능 여부를 다른 lineage로 덮어쓰지 않는다.

## 6. Snapshot Context

Resolver의 유일한 기준시점은 `gold.meta_run.as_of`다. Notebook에 `as_of`가 전달되면 동일 여부만 검사한다. 현재시간 fallback, 임의 Snapshot 날짜, 존재하지 않는 Snapshot 생성은 금지한다.

각 source current는 `as_of` 이하의 실제 `success/usable` Snapshot 중 최신 행이다.

- 필수 current가 없거나 아직 usable하지 않으면 `blocked`로 기록하고 `ready` 후보를 만들지 않는다.
- 코드 오류, schema 불일치, 중복 Snapshot 등 재료 대기가 아닌 오류는 `failed`다.
- 정상 후보만 `ready`, `is_current=false`, `released_at=NULL`로 기록한다.

EPSS Lookback 기간은 고정하지 않고 30일을 하드코딩하지 않는다. 정책 미설정 시 EPSS lookback 날짜·간격과 GHSA/KEV previous ID는 NULL이며 15번은 해당 비교 검사를 건너뛴다. `previous_successful_snapshot` 정책이 설정되면 실제 직전 `success/usable` Snapshot만 사용한다. 필요한 Snapshot이 없으면 `blocked`다. 없는 값을 0, false, 계산 날짜로 대체하지 않는다.

Context grain은 `run_id` 한 행이고 Signal Release Job의 `batch_id`와 선택된 `ghsa_batch_id`, `epss_batch_id`, `kev_batch_id`를 저장한다. Resolver는 Release batch가 running이고 세 Source batch가 completed인지 검사한다. scheduled trigger에서는 GHSA snapshot UTC 날짜와 EPSS snapshot 날짜가 같아야 한다.

## 7. 내부 View와 안전한 Release

Migration 0017이 현재 내부 View `silver.silver_ds_vulnerability_signal_snapshot_internal`과 공개 View `silver.silver_ds_vulnerability_signal_snapshot`을 소유한다. 두 View는 Silver→DS 계약의 동일한 42개 컬럼만 노출하며, Release에서 전달받아 Context에 저장된 `run_id`와 Release Job `batch_id`를 그대로 제공한다. 세 Source batch ID는 `silver.meta_signal_snapshot_context`에만 보존하고 View에는 노출하지 않는다. 공개 View는 `context_status='released' AND is_current=true`인 Context만 반환한다.

15번 Notebook은 대상 `run_id + Release batch_id + ready` 후보가 정확히 한 행인지 먼저 확인한다. 기존 current가 두 행 이상이면 아무것도 변경하지 않고 실패한다. 내부 View에서 grain, 키, 기준시점, 설정된 Lookback, KEV, patch 조건을 모두 검증한다.

성공 시 대상 후보와 current-count guard를 source로 만든 하나의 Delta MERGE에서 기존 current를 해제하고 후보를 `released/is_current=true`로 전환한다. 후보 부재나 검증 실패 시 기존 current는 유지된다. MERGE 후 current가 정확히 한 행이고 대상 `run_id`와 일치하는지 재검증한다.

## 8. Gold와 Publish

Gold는 경로 A/B를 나누지 않고 DS rereview 단일 경로만 사용한다. 확정된 업무 물리 테이블은 다음 3개뿐이다.

1. `gold.gold_rereview_batch`
2. `gold.gold_rereview_candidate`
3. `gold.gold_rereview_candidate_evidence`

공개 View도 이 3개 테이블만 투영한다.

- `publish_rereview_batch`
- `publish_rereview_candidate`
- `publish_rereview_candidate_evidence`

세 View는 모두 `run_id`를 노출하고 `gold_rereview_batch.status='completed'`인 Batch만 노출한다. DS 결과 3개 테이블도 Release에서 받은 같은 `run_id`를 필수로 저장하며 `ds_run_id`는 사용하지 않는다. Candidate의 `package_name`과 `affected_range`는 같은 길이의 `array<string>`이고 같은 인덱스가 한 패키지 문맥을 나타낸다.

`gold_rereview_candidate`가 `ghsa_id`와 nullable `cve_id`를 직접 소유한다. 내부 DS View는 GHSA affected를 기준으로 CVE alias를 선택적으로 연결하므로 CVE가 없는 GHSA도 동일한 Signal Release와 candidate 경로에서 평가된다. 별도 GHSA-only 경로와 candidate-GHSA mapping은 사용하지 않는다.

구형 `gold_vuln_*`, `publish_risk_*`, `publish_vulnerability_package`, `publish_epss_trend_30d`, `publish_risk_events`는 현재 v6 실행·공개 계약이 아니며 새 코드나 Pipeline이 참조해서는 안 된다.

## 9. Migration 체인과 검증

새 Lakehouse에는 0001부터 0014까지 순서대로 적용한다.

- 0001: baseline과 필수 운영 테이블
- 0002: 10컬럼 `gold.meta_run`
- 0003: `active_cve_set`
- 0004: run lineage, 3 Gold 테이블과 Publish View
- 0005: staging 6개와 Silver core schema
- 0006: `silver.silver_ghsa_cvss`
- 0007: source snapshot과 signal Context
- 0008: EPSS/KEV schema
- 0009: CVE 없는 GHSA를 포함하는 내부/공개 DS View
- 0010~0013: DS Signal/Gold 공개 계약 보강
- 0014: Job batch와 Signal run 분리, DS/Gold run_id 계약 이관

Migration checksum에는 실제 table/view DDL과 검증 spec이 포함된다. 재실행에서도 migration history version 유일성, exact schema/type/order, partition, 필수 View를 검사한다.

로컬 검증 후 Fabric 배포·Pipeline Base Parameter 연결·원격 E2E는 별도 승인 단계에서 수행한다. 원격에서는 Operation/Job 상태, `failureReason`, `exitValue`, 기준시점, 건수, 키·필드 매핑, 누락·중복·타입과 재실행 결과를 확인한다.

## 10. 핵심 불변조건

1. Runtime은 DDL이나 자동 schema 변경을 하지 않는다.
2. Staging 읽기·교체는 항상 source별 `batch_id` 범위다.
3. source별 성공 Snapshot만 registry에 등록한다.
4. Context 밖에서 최신 Snapshot을 다시 선택하지 않는다.
5. `blocked`는 재료 대기, `failed`는 실행·정합성 오류다.
6. `ready`는 공개되지 않고 `released/is_current=true`만 공개된다.
7. Release 실패는 기존 current를 변경하지 않는다.
8. KEV removed는 false 행을 만들지 않는다.
9. Gold는 DS 판단을 재계산하지 않는다.
10. 완료되지 않은 Gold Batch는 Publish에서 보이지 않는다.
