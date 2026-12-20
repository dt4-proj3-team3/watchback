# [DE] Silver v6 Fabric 개발 환경 적용 및 E2E 검증

| 항목 | 내용 |
| --- | --- |
| 우선순위 | P0 |
| 대상 | 승인된 Fabric 개발 Workspace와 새 schema-enabled Lakehouse |
| 상태 | 로컬 구현·정적 검증 후 원격 적용 승인 대기 |

## 목적

현재 저장소의 Migration과 Runtime Notebook을 새 Lakehouse에 배포하고, staging 격리, source snapshot 등록, Context resolve, 안전한 release, Gold/Publish 계약을 실제 데이터로 검증한다. 로컬 Git 파일이 코드 원본이고 Fabric은 실행·검증 환경이다.

## 범위

포함:

- 대상 Workspace/Lakehouse/Item ID와 최신 원격 definition 확인
- Migration 0001~0014 순차 적용
- Silver Runtime과 `00_run_start` 배포
- GHSA·EPSS·KEV Job과 Signal Release Job의 Base Parameter 연결
- 실제 Bronze 입력, replay, 실패 격리, release와 공개 View 검증
- Operation/Job 상태, `failureReason`, `exitValue`, 데이터 증거 기록

제외:

- 운영 Workspace·운영 schedule 변경
- 사용자 승인 없는 Item/Table 삭제
- Fabric 외부 Web 운영 배포
- `source_lane` 컬럼 개명

## 확정 계약

- Source Job은 `run_id`를 받지 않는다. Signal Release가 만든 `run_id`를 Release 이후 DS·Gold·Web이 공유한다.
- 각 Job은 Pipeline 시작 시 한 번 생성한 자기 `batch_id`와 source(`ghsa`, `epss`, `kev`, `signal`)를 받고 Job 안의 모든 Activity가 같은 batch_id를 사용한다.
- Runtime parameter cell은 `globals().get(...)`을 사용하고 실행 시작 즉시 Context를 검증한다.
- staging read/write는 항상 source별 `batch_id` 범위다.
- Runtime은 DDL, 자동 테이블 생성, `mergeSchema`를 수행하지 않는다.
- 저장 상태와 View 조건은 소문자다.
- `blocked`는 필요한 데이터 대기, `failed`는 코드·schema·정합성 오류다.
- Lookback은 선택적이며 30일 기본값이 없다.
- `ready`는 공개되지 않고 `released/is_current=true`만 공개된다.

## Phase 1. 원격 상태와 승인 Gate

1. 인증 계정과 Fabric 권한을 확인한다.
2. Workspace와 schema-enabled Lakehouse의 이름/ID를 확인한다.
3. Notebook/Pipeline Item의 이름/ID/최신 definition을 조회한다.
4. 로컬 revision과 원격 definition 차이를 기록한다.
5. 실행 중 Job, schedule, 동시 편집자가 없는지 확인한다.
6. 사용자에게 변경 대상과 신규 Item 목록을 제시하고 승인을 받는다.

원격 상태가 불명확하거나 같은 이름 Item이 여러 개면 중단한다.

## Phase 2. Definition 배포

- Migration 0001~0014와 필요한 Runtime/Orchestration Notebook을 생성 또는 갱신한다.
- 각 Create/Update Operation의 `Location`, operation ID, `Retry-After`, 최종 상태를 기록한다.
- 환경별 Item ID는 Notebook 코드에 하드코딩하지 않는다.
- `06_build_package`, `silver_package`, 구형 Gold/Publish 경로는 배포 대상과 Pipeline reference에 없어야 한다. 원격 삭제는 별도 승인 과제다.

## Phase 3. Migration 적용

```text
0001-baseline
→ 0002-create-meta-run
→ 0003-add-active-cve-set-state-columns
→ 0004-add-run-lineage-and-web-delivery
→ 0005-silver-v6-core-schema
→ 0006-create-silver-ghsa-cvss
→ 0007-create-signal-snapshot-metadata
→ 0008-create-silver-epss-kev-schema
→ 0009-create-ds-vulnerability-signal-view
→ 0010-add-active-cve-deactivation
→ 0011-create-ds-signal-snapshot-contract-view
→ 0012-add-error-code-to-meta-run
→ 0013-fix-publish-rereview-views
→ 0014-separate-source-batch-and-signal-run
```

각 Migration Job이 `Completed`이고 실제 schema/View/checksum이 검증된 뒤 다음 번호를 실행한다. Fabric API가 반환하는 원격 Job 상태 이름은 원문대로 기록하되, 테이블에 저장하는 상태값은 소문자를 사용한다. version별 history는 정확히 한 행이어야 하고 재실행도 schema/history 중복을 만들지 않아야 한다.

검증 대상:

- staging 6개와 Pipeline이 전달한 `batch_id`, deprecated `run_id=NULL`
- `silver.silver_ghsa_cvss`, EPSS/KEV와 `kev_listed` 물리 컬럼 부재
- `meta_source_snapshot.status`, `is_usable`, lineage
- Context의 current/previous, 상태, `is_current`, `released_at`, Signal Release `batch_id`
- 내부/공개 DS View와 `run_id`, 세 Source batch ID
- Gold 단일 경로의 물리 테이블 3개와 Publish View 3개의 `run_id`, `ds_run_id` 부재, Candidate package/range positional array 계약
- 12컬럼 `gold.meta_run`

## Phase 4. Pipeline Base Parameter

```text
JOB_GHSA_DAILY(source=ghsa)
  01 → 02 → (02a / 03 / 04 / 05) → 07 → 13

JOB_EPSS_DAILY(source=epss)
  08 → 09 → 10 → 13

JOB_KEV_EVENT(source=kev)
  11 → 12 → 13

JOB_SIGNAL_RELEASE(source=signal)
  14 → 15
```

각 Source Job은 Pipeline이 만든 `batch_id`로 `00_run_start(action=start)`를 호출한다. Signal Release는 Pipeline이 만든 `batch_id`와 `run_id=@pipeline().RunId`로 같은 `action=start`를 호출해 Release batch와 논리 Run을 함께 시작한다. Job 종료는 `complete_batch` 또는 `fail_batch`, 논리 Signal 종료는 `complete_run` 또는 `fail_run`으로 기록한다. Batch 완료가 논리 Run을 자동 완료시키지 않는다.

## Phase 5. 데이터 E2E

### Staging과 Bronze

- Pipeline이 전달한 입력 경로/Snapshot 기준과 Bronze 파일 메타가 일치한다.
- 두 실행의 staging 행이 공존하고 한 실행의 재실행이 다른 실행을 변경하지 않는다.
- GHSA/KEV `raw_payload`는 행별 원본 객체 한 건이다.

### Reconcile

- GHSA·EPSS·KEV 성공 결과만 `(source, snapshot_id)` 한 행으로 등록한다.
- 등록 행은 `status='success' AND is_usable=true`다.
- 동일 Snapshot의 기준시점·상태·사용 가능 여부가 다른 lineage로 덮어써지지 않는다.
- 실패 lane은 snapshot을 등록하지 않고 다른 source의 usable snapshot을 변경하지 않는다.

### Context

- Resolver는 `gold.meta_run.as_of` 이하의 실제 success/usable current만 고른다.
- 필수 current가 없으면 `blocked`, batch lifecycle·scheduled GHSA/EPSS 날짜 불일치·코드·schema·중복 오류는 `failed`다.
- Lookback 정책이 없으면 previous/lookback과 파생값은 NULL이다.
- 정책이 설정됐는데 실제 previous가 없으면 `blocked`다.
- 없는 Snapshot을 0, false, 계산 날짜로 대체하지 않는다.

### Release

- `ready` 후보는 공개 View에서 0행이다.
- 대상 `run_id + Release batch_id + ready` 후보가 없거나 current가 중복이면 아무 행도 바뀌지 않는다.
- 검증 실패 시 기존 released current가 유지된다.
- 성공 시 단일 guarded MERGE 후 current가 정확히 한 행이고 대상 Context와 일치한다.

### KEV와 Gold

- KEV added/changed는 유효행을 열고 removed는 open 행만 닫으며 false 행을 만들지 않는다.
- 세 `publish_rereview_*` View는 `gold_rereview_batch.status='completed'`만 노출한다.
- CVE 없는 GHSA가 내부 DS View와 `gold_rereview_candidate`의 동일 경로에 포함되고 `cve_id`는 `NULL`이다.
- 폐기된 GHSA-only 및 candidate-GHSA mapping 테이블·View·Notebook·Job이 배포나 Pipeline에 없어야 한다.

## Phase 6. 증거와 완료 기준

각 Operation/Job에 대해 Item ID, Operation/Job ID, 시작·종료 UTC, 최종 상태, `failureReason`, `exitValue`를 기록한다. 데이터는 건수뿐 아니라 기준시점, 샘플 키·필드 매핑, 누락·중복·타입, replay 결과를 확인한다.

완료 조건:

- Migration 0001~0014와 재실행 검증 성공
- Source와 Signal Job의 분리된 Base Parameter 및 run/batch/Fabric 실행 관계 확인
- staging 격리와 source snapshot 불변성 확인
- `blocked`/`failed` 구분과 optional Lookback 확인
- release 실패 무변경 및 성공 current 1행 확인
- Gold/Publish 공개 조건 확인
- 확인하지 못한 외부 상태와 destructive 후속 작업 별도 기록
