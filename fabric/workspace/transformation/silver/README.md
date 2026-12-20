# Silver Transformation Notebooks

이 폴더는 Bronze 원본을 검증·정규화하고 시간축이 있는 Silver 데이터로 만들며, 검증된 source snapshot 조합만 DS에 공개한다.

## 공통 실행 규칙

- Source Notebook은 Pipeline이 생성해 전달한 `batch_id`, `source`, `run_mode`를 `require_source_context()`로 검증한다. Signal Notebook은 Release Job의 `batch_id`, Fabric `@pipeline().RunId`를 직접 받은 `run_id`, `trigger_type`, `as_of`를 `require_signal_context()`로 검증한다.
- 모든 Job의 `batch_id`는 Pipeline이 Job 시작 시 한 번 생성하고 그 Job의 Notebook Activity 전체에 그대로 전달한다. Notebook은 ID를 자체 생성하지 않는다. Release 이후의 DS → Gold → Web 상관관계에는 Release가 만든 같은 `run_id`를 사용한다.
- Source hand-off는 `staging` 스키마를 사용하고 source별 테이블의 `batch_id` 범위로만 읽고 쓴다.
- staging 재실행은 전체 테이블 overwrite가 아니라 해당 실행 범위만 `replaceWhere`로 교체한다.
- Reject는 `silver.reject_ghsa`, `silver.reject_epss`, `silver.reject_kev`에 원본과 사유, 실행 lineage를 보존한다. Replay 시 GHSA·EPSS는 `batch_id`, KEV는 여기에 `source_event_id`를 더한 범위를 교체한다. 기존 물리 `run_id`에는 새 행부터 NULL을 쓴다.
- Runtime Notebook은 DDL을 실행하지 않는다. 테이블과 View는 `migrations/`가 소유한다.

## 실행 흐름

```text
GHSA: 01 → 02 → 02a / 03 / 04 / 05 → 07 → 13
EPSS: 08 → 09 → 10 → 13
KEV : 11 → 12 → 13

각 lane reconcile 성공 및 snapshot 등록
  → 14 Context 후보 생성(ready)
  → 15 내부 View 검증
  → released + is_current=true 전환
  → DS 공개 View 노출
```

## 공통 Notebook

### `00_silver_common(1).ipynb`

모든 Silver Runtime Notebook이 `%run`으로 불러오는 설정·helper 모음이다.

- 테이블 경로, Bronze 경로, 공통 파라미터와 시간값을 정의한다.
- `require_source_context`, `require_signal_context`, `read_staging`, `write_staging`으로 lifecycle별 실행 범위를 강제한다.
- SCD2 merge, watermark, Notebook 실행 log, DQ metric, CVSS 선택 helper를 제공한다.
- 이 파일에서 임의의 ID나 수동 테스트값을 기본값으로 두면 안 된다.
- `snapshot_date`도 현재 날짜로 보충하지 않는다. 날짜가 필요한 Notebook에는 Pipeline이 명시적으로 전달해야 한다.

## Staging 계약

Migration이 만드는 staging 테이블은 정확히 `ghsa_valid`, `ghsa_normalized`, `epss_valid`, `kev_valid`, `kev_watermark`, `new_active_cve` 6개다. Runtime은 테이블을 생성하거나 스키마를 자동 병합하지 않으며, 대상 부재·컬럼 타입 불일치 시 즉시 실패한다.

- 모든 staging 행은 `batch_id`를 가지며 읽기와 교체는 이 값으로 제한된다. 호환 `run_id`는 nullable deprecated 컬럼이다.
- `ghsa_valid.raw_payload`는 GHSA Advisory 한 건, `kev_valid.raw_payload`는 KEV Event Envelope 한 건 전체의 JSON 문자열이다. Bronze 파일 전체를 한 staging 행에 넣는 의미가 아니다.
- Reject도 원본, 사유, `batch_id`를 보존하며 호환 `run_id`에는 새 행부터 NULL을 쓴다.


## Validate가 Bronze 파일을 선택하는 기준

세 source는 같은 방식으로 날짜별 파일을 고르지 않는다.

| Source | 무엇을 보고 선택하는가 | 실제 선택 방식 |
| --- | --- | --- |
| GHSA | `Files/bronze/02_ghsa/_watermark.json`의 `last_successful_watermark` | watermark의 UTC 날짜와 같은 `(ghsa_)?YYYYMMDDTHHMMSSZ.jsonl` 파일을 모두 읽는다. `snapshot_date`도 watermark의 UTC 날짜로 결정하며, 01 검증과 13 reconcile은 반드시 동일한 파일 목록을 사용한다. |
| EPSS | Pipeline이 전달한 `snapshot_date`와 Bronze 파일명 | `epss_{snapshot_date}_{수집시각}.csv.gz` 중 날짜가 같은 파일을 찾고, 여러 개면 수집시각이 가장 최신인 파일 1개를 읽는다. 이후 CSV 주석 header의 `score_date`가 파일명 날짜와 일치하는지 다시 확인한다. |
| KEV | `silver.meta_watermark`의 마지막 성공 처리 시각과 Bronze 파일명의 `_run_at` | `Files/bronze/kev/*`를 읽은 뒤 일반 실행에서는 마지막 성공 시각 이후 이벤트만 남긴다. BACKFILL에서는 watermark 대신 `target_cve_ids`로 전체 이력에서 대상 CVE만 고른다. |

즉, GHSA는 **수집기가 성공했다고 지정한 snapshot**, EPSS는 **요청한 점수 날짜의 최신 수집본**, KEV는 **마지막 성공 처리 이후의 증분 이벤트**를 읽는다.

### 파일 선택 시 주의사항

- GHSA는 디렉터리에서 가장 최신 파일을 임의로 고르지 않는다. `_watermark.json`의 UTC 날짜와 같은 JSONL이 하나도 없으면 실패한다.
- EPSS의 `snapshot_date`는 필수 Base Parameter다. 누락 시 오늘 날짜를 추측하지 않고 실패한다.
- EPSS 파일명 날짜와 header `score_date`가 다르면 데이터 기준일을 추측하지 않고 실패한다.
- KEV Validate는 watermark를 직접 확정하지 않는다. 이번 실행의 후보만 `staging.kev_watermark`에 저장하고, 12번 build까지 성공한 뒤 실제 watermark를 전진시킨다.
- KEV Validate·Build·공통 helper는 마지막 성공 처리 시각을 모두 `last_successful_timestamp`로 읽고 쓴다.
- KEV 파일명의 파일시스템 안전 UTC 표기(예: `T06-25-21+00-00`)는 실제 timestamp(`T06:25:21+00:00`)로 복원한 뒤 watermark와 비교한다.

기존 Bronze 이력을 운영 시작 전에 한 번 적재하는 절차와 수동 Parameter는 [`../bootstrap/README.md`](../bootstrap/README.md)를 따른다. 별도 Pipeline 없이 `90_bootstrap_all_silver` 하나를 수동 실행하며 내부 순서는 GHSA → EPSS → KEV다.

## GHSA lane

| Notebook | 입력 → 출력 | 역할 | 특별히 확인할 점 |
| --- | --- | --- | --- |
| `01_validate_ghsa(1).ipynb` | Bronze GHSA → `staging.ghsa_valid`, `silver.reject_ghsa` | 키와 기본 형식을 검증해 Valid/Reject로 분리 | ID가 없을 때만 Fatal Reject로 보내고 CVSS·설명 결측은 경고 flag로 보존한다. Reject에 raw payload를 남긴다. |
| `02_normalize_ghsa(1).ipynb` | `staging.ghsa_valid` → `staging.ghsa_normalized` | API 버전별 필드 이름, 날짜, severity, identifier, CVSS 후보를 표준화 | snake_case/camelCase 후보 중 실제 존재하는 값을 안전하게 선택한다. 원본 의미가 없는 값을 추정하지 않는다. |
| `02a_build_ghsa_cvss.ipynb` | normalized CVSS 후보 → `silver.silver_ghsa_cvss` | `ghsa_id + cvss_version`별 SCD2 이력 생성 | 같은 버전 후보를 결정적으로 선택하고 내용 hash가 바뀔 때만 기존 행을 닫는다. |
| `03_build_advisory_ghsa(1).ipynb` | normalized advisory → `silver.silver_advisory_ghsa` | GHSA advisory 본문 SCD2 생성 | `record_hash`에는 내용 컬럼만 넣고 lineage·적재시각 때문에 불필요한 새 버전을 만들지 않는다. |
| `04_build_vuln_alias(1).ipynb` | normalized identifiers → `silver.silver_vuln_alias` | GHSA↔CVE crosswalk 이력 생성 | GHSA 자기 alias와 CVE alias를 만들며 사라진 관계는 열린 행을 닫는다. |
| `05_build_affected_range(1).ipynb` | normalized affected → `silver.silver_advisory_ghsa_affected` | 패키지·affected range SCD2 생성 | grain은 `ghsa_id + package_key + affected_range`다. nullable range 비교는 NULL-safe로 처리하고 임시 index를 출력하지 않는다. |
| `07_build_active_cve_set(1).ipynb` | 현재 CVE alias → `silver.active_cve_set`, `staging.new_active_cve` | EPSS를 관리할 현재 CVE scope와 신규 CVE를 계산 | 기존 CVE의 최초 발견 시각을 덮어쓰지 않는다. 사라진 CVE는 삭제하지 않고 `is_active=false`로 전환한다. |

## EPSS lane

| Notebook | 입력 → 출력 | 역할 | 특별히 확인할 점 |
| --- | --- | --- | --- |
| `08_validate_epss(1).ipynb` | Bronze EPSS CSV.gz → `staging.epss_valid`, `silver.reject_epss` | CVE, score, percentile, snapshot date 검증 | 숫자 변환 실패는 Reject다. 0~1 범위 밖 값은 버리지 않고 DQ flag로 넘긴다. 동일 `(cve_id, snapshot_date)` 중복은 Fatal이다. |
| `09_build_silver_epss(1).ipynb` | valid EPSS × active CVE → `silver.silver_epss` | DAILY 적재 또는 신규 CVE의 과거 BACKFILL | DAILY는 해당 snapshot partition만 교체한다. BACKFILL은 명시된 `target_cve_ids`만 복원한다. |
| `10_build_epss_distribution(1).ipynb` | Bronze EPSS 전체 → `silver.silver_epss_distribution` | 하루 1행 모델 전체 분포와 systemic change 계산 | 관심 CVE로 필터링하면 안 된다. 비교 기준이 없으면 `is_systemic=false`가 아니라 NULL이다. |

## KEV lane

| Notebook | 입력 → 출력 | 역할 | 특별히 확인할 점 |
| --- | --- | --- | --- |
| `11_validate_kev_fabric_safe.ipynb` | Bronze KEV event → `staging.kev_valid`, `staging.kev_watermark`, `silver.reject_kev` | Function이 만든 KEV 이벤트 파일을 검증 | 운영에서는 watermark 이후를 읽고, bootstrap은 선택적 `source_file`로 정확히 한 파일을 같은 검증 로직에 전달한다. Validate는 watermark 후보만 만든다. |
| `12_build_silver_kev_fabric_safe.ipynb` | valid KEV event → `silver.silver_kev` | 이벤트 순서를 보존한 KEV SCD2 구간 생성 | `detected_at + source_event_id + cve_id + event_type + source_commit_sha`로 결정적으로 정렬한다. 운영 기본값은 watermark를 확정하고 bootstrap은 Reconcile 뒤 확정하기 위해 `commit_watermark=false`를 사용한다. |

## 검증과 DS 공개

| Notebook | 역할 | 특별히 확인할 점 |
| --- | --- | --- |
| `13_reconcile_silver_fabric_safe.ipynb` | 실행 lane의 Bronze·Silver·Reject 건수 항등식과 품질을 검증하고 `success/usable` source snapshot을 등록 | 운영 KEV는 batch 전체를 유지하고, bootstrap이 `source_file`을 전달한 경우에만 staged watermark가 가리키는 단일 파일의 Valid/Reject를 검증한다. 불일치하면 실패한다. |
| `14_resolve_signal_snapshot_context.ipynb` | usable GHSA·EPSS·KEV snapshot을 조합해 Context 후보 생성 | Release batch가 running이고 선택한 세 Source batch가 completed인지 검증한다. 기준시점은 `gold.meta_run.as_of`다. scheduled 실행은 GHSA와 EPSS의 선택 snapshot UTC 날짜가 같아야 한다. 필요한 실제 snapshot이 아직 없으면 `blocked`, batch·날짜·코드·스키마·중복 오류는 `failed`다. 정상 후보만 `ready`, `is_current=false`, `released_at=NULL`이 된다. |
| `15_validate_ds_signal_view.ipynb` | 내부 View의 이번 `run_id`와 exact DS 계약을 검증하고 공개본 전환 | Release batch_id와 Context 일치, 42개 컬럼의 순서·타입, 계약 grain·필수값·범위·snapshot·EPSS D-30·patch 배열/파생값을 통과한 뒤 guarded MERGE로 current를 바꾼다. 실패 전에는 기존 공개본을 건드리지 않는다. |

### 실행 메타데이터 grain

- `gold.meta_run`: 전체 논리 실행의 `run_id`당 1행이며 `source_lane='watchback'`을 사용한다.
- `silver.meta_batch_run`: Job batch 실행의 `source + batch_id`당 1행이다. Source는 `ghsa`, `epss`, `kev`, `signal`이다.
- `silver.meta_job_run`: Runtime Notebook의 `source + batch_id + job_name`당 1행이다. 같은 Notebook replay는 append가 아니라 같은 grain을 MERGE한다.
- 실행·batch·Notebook 상태값은 `running`, `completed`, `failed`, `success`처럼 소문자로 저장하고 비교한다.

### Resolver의 Previous/Lookback 규칙

- Resolver가 선택하는 current·previous·lookback은 모두 기준시점 이하에 실제 존재하는 `status='success' AND is_usable=true` snapshot이어야 한다.
- EPSS lookback은 기본 30일을 사용하지 않는다. 현재 허용 정책은 명시적으로 전달한 `previous_successful_snapshot`이며, 정책 미설정 시 lookback 날짜·일수·파생값을 `NULL`로 두고 15번이 그 비교를 건너뛴다.
- 정책이 설정됐지만 필요한 snapshot이 없으면 `blocked`다. 없는 snapshot을 0, `false`, 계산한 가상 날짜로 대체하지 않는다.
- 전달된 `as_of`가 있으면 `gold.meta_run.as_of`와 같은지 검증할 뿐, 현재시각 fallback으로 사용하지 않는다.


## 13 Reconcile의 판정 기준

Reconcile은 “Silver 최종 테이블 행 수가 Bronze 행 수와 같은가?”만 보는 작업이 아니다. Validate 단계에서 Bronze의 모든 입력 행이 **Valid 또는 Reject 중 정확히 한쪽으로 분류되었는지** 확인하고, source별 상태 무결성도 검사한다. 모든 staging·reject 카운트는 현재 `batch_id` 범위로 제한한다.

### GHSA

```text
_watermark.json의 UTC 날짜와 같은 GHSA Bronze 파일 전체의 advisory 수
= staging.ghsa_valid 수
+ silver.reject_ghsa 수
```

- Validate와 동일하게 watermark의 UTC 날짜와 같은 JSONL 파일 목록 전체를 다시 읽는다.
- 식이 다르면 중간 단계에서 행이 사라졌거나 중복되었다고 보고 실패한다.
- 통과하면 GHSA watermark를 `snapshot_id`, `snapshot_at`으로 사용한다.

### EPSS

```text
이번 staging.epss_valid의 snapshot_date에 해당하는 Bronze 파일 전체 행 수
= staging.epss_valid 수
+ silver.reject_epss 수
```

- 먼저 이번 실행 staging에 snapshot date가 정확히 하나인지 확인한다. 0개이거나 여러 날짜가 섞이면 실패한다.
- 같은 날짜 Bronze 파일이 여러 개면 파일명 수집시각이 가장 최신인 파일을 다시 읽는다.
- `active_cve_set` 밖이라 `silver.silver_epss`에 들어가지 않은 수는 `excluded_by_active_set`으로 계산하지만 정보성 지표일 뿐 위 항등식의 실패 조건은 아니다.
- 최종 Silver EPSS 행 수와 Bronze 전체 행 수를 직접 비교하지 않는 이유는 active CVE 필터가 있기 때문이다.

### KEV

```text
이번 실행의 source_event_id에 해당하는 Bronze 이벤트 수
= staging.kev_valid 수
+ silver.reject_kev 수

그리고

valid_to IS NULL인 열린 silver_kev 행은 CVE당 최대 1개
```

- Valid와 Reject에 기록된 파일 stem(`source_event_id`)을 합쳐 이번 실행이 실제 읽은 Bronze 파일 범위를 복원한다.
- KEV는 이벤트 하나가 기존 행 close와 신규 행 open을 함께 만들 수 있으므로 `silver_kev 행 수 = Bronze 이벤트 수`로 비교하지 않는다.
- `silver_rows_touched`는 참고용이고 판정식에 쓰지 않는다.
- 입력 항등식과 CVE별 open 행 중복 검사를 모두 통과해야 성공한다.

### 성공 후 처리

lane 검증에 성공하면 `silver.meta_source_snapshot`에 다음 의미의 행을 멱등 MERGE한다.

- `source`: 이번에 검증한 `ghsa`, `epss`, `kev` lane
- `snapshot_id`, `snapshot_at`: 해당 lane이 실제 검증한 기준점
- `status='success'`: reconcile 검증을 정상 통과했다는 뜻
- `is_usable=true`: 이후 14번 Context resolver가 선택할 수 있다는 뜻
- `batch_id`: 최초 등록 Source batch lineage. 호환 `run_id`는 NULL

13번 Notebook은 자기 lane의 성공 snapshot만 등록한다. GHSA·EPSS·KEV 세 source가 모두 준비됐는지와 선택된 batch lifecycle이 정상인지는 14번 Resolver가 검사한다.

Reconcile이 실패하면 해당 Job은 `JOB_RETRY_REPLAY` 대상으로 처리한다. Reconcile 통과는 source snapshot 사용 가능 판정일 뿐 DS 공개 완료를 뜻하지 않는다. DS 공개는 14번 Context 생성과 15번 검증까지 통과해야 한다.

## 주요 용어

- **Bronze**: 외부에서 받은 원본을 가능한 그대로 보존하는 계층이다.
- **Silver**: 원본 의미를 표준화하고 이력·품질·lineage를 관리하는 계층이다.
- **Staging**: 같은 Job의 다음 Notebook으로 넘기는 임시 Delta 데이터다. 영구 소비 계약이 아니다.
- **Reject**: 처리할 수 없는 행의 원본과 실패 사유를 보존한 데이터다.
- **DQ flag**: 행을 버릴 정도는 아니지만 소비자가 알아야 하는 품질 경고다.
- **Watermark**: 성공적으로 처리한 마지막 파일·시점을 나타내는 checkpoint다.
- **Snapshot**: 특정 source가 한 기준시점에 사용할 수 있다고 등록한 데이터 상태다.
- **Context**: GHSA·EPSS·KEV의 current/previous/lookback snapshot 조합과 세 Source batch를 Signal `run_id` 한 행에 고정한 Context다.
- **`ready`**: Context 후보가 만들어졌지만 공개 검증 전인 상태다.
- **`blocked`**: 필수 current 또는 설정된 lookback 데이터가 아직 없어 정상적으로 대기하는 상태다.
- **`failed`**: 코드 오류, 스키마 불일치, 중복 snapshot처럼 정상적인 데이터 대기로 볼 수 없는 실패 상태다.
- **`released`**: 검증을 통과해 공개된 적이 있는 Context다. 공개 View가 노출하는 현재본은 추가로 `is_current=true`다.
- **SCD2**: 변경 전후를 `valid_from`, `valid_to` 구간으로 보존하는 이력 모델이다.
- **Replay**: 같은 입력과 실행 범위를 다시 처리해 복구하는 실행이다. 중복 결과를 만들면 안 된다.
- **Partial Build / Partial Release**: lane별 중간 산출물 생성은 허용하지만 모든 검증 전 일부 결과 공개는 금지한다는 원칙이다.

## 장애 확인 순서

1. Source는 `batch_id/source/run_mode`, Signal은 `batch_id/run_id/trigger_type/as_of`가 전달됐는지 확인한다.
2. 현재 실행 범위의 staging·reject 건수와 샘플을 확인한다.
3. `13_reconcile`의 항등식과 source snapshot 등록 여부를 확인한다.
4. `14`의 Context selector와 `quality_flags`를 확인한다.
5. `15` 실패 항목을 확인하고 성공 전에는 공개 View 결과를 새 후보로 해석하지 않는다.
