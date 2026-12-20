# Initial History Bootstrap

이 폴더는 운영 Pipeline을 시작하기 전에 Bronze에 이미 쌓인 GHSA·EPSS·KEV 이력을 한 번 적재하기 위한 Fabric Notebook 모음이다. 권장 수동 진입점은 `90_bootstrap_all_silver.ipynb` 하나이며, 기존 Source별 Notebook은 진단·부분 실행용으로 보존한다.

## 실행 전 준비

- Migration 0001~0009가 새 Lakehouse에 모두 적용되어 있어야 한다.
- 이 폴더의 Notebook 6개가 Fabric에 파일명과 같은 Item 이름으로 존재해야 한다.
- 기존 Runtime Notebook과 00_run_start도 Fabric Workspace에 있어야 한다.
- `90_bootstrap_all_silver`의 `as_of`는 기본값이 없으므로 수동 실행 전에 UTC timezone을 포함해 명시해야 한다.
- `as_of`는 실행한 현재 시각이 아니라 이번 초기 적재가 사용할 공통 데이터 기준시점이다.

이 변경에는 Fabric 원격 실행, Notebook 배포, Pipeline 생성·수정이 포함되지 않는다.

## 실행 순서

수동으로 실행할 Notebook은 `90_bootstrap_all_silver` 하나다. 내부 실행 순서는 다음과 같다.

1. GHSA snapshot과 active CVE scope 생성
2. 실제 EPSS snapshot 날짜 오름차순 처리
3. KEV baseline 처리
4. KEV delta 파일을 event 시각과 결정적 보조키 순으로 처리
5. Source별 최종 검증 후 meta run 완료

GHSA를 먼저 처리해야 `silver.active_cve_set`이 만들어져 EPSS 이력에서 관리 대상 CVE를 선택할 수 있다.

Source 이력 적재가 끝난 뒤에는 기존 14_resolve_signal_snapshot_context와 15_validate_ds_signal_view를 같은 run_id, 별도의 signal batch로 직접 실행해 최초 공개 Context를 만들 수 있다. 이 단계는 bootstrap Notebook에 자동 포함하지 않았다.

## Notebook 역할

| Notebook | 역할 | 중요한 처리 규칙 |
| --- | --- | --- |
| 90_bootstrap_all_silver.ipynb | 전체 초기 적재의 유일한 권장 수동 진입점 | Bronze manifest를 먼저 확인하고 기존 Silver Runtime을 reference run한다. 하나라도 실패하면 완료 처리하지 않는다. |
| 00_bootstrap_common.ipynb | 기존 Notebook 순차 호출과 gold.meta_run·silver.meta_batch_run lifecycle 기록 | source_lane=watchback, 공통 run_id, Source별 batch를 사용한다. |
| 01_bootstrap_ghsa.ipynb | 기존 GHSA Runtime 체인 01 → 02 → 02a → 03 → 04 → 05 → 07 → 13 실행 | _watermark.json이 가리키는 실제 GHSA snapshot만 처리한다. 기본 snapshot date는 2026-08-20이다. |
| 02_backfill_epss_history.ipynb | 실제 Bronze EPSS 파일 날짜를 찾아 오름차순으로 08 → 09 → 10 → 13 실행 | 날짜를 생성하지 않는다. 같은 날짜 수집본이 여러 개면 기존 08·10·13 규칙대로 수집시각이 가장 최신인 파일을 쓴다. |
| 03_bootstrap_kev_history.ipynb | KEV 파일을 파일명 event 시각으로 정렬해 baseline부터 delta까지 한 파일씩 실행 | _heartbeat.json 같은 제어 파일은 패턴에서 제외한다. 각 파일을 검증한 뒤에만 12번 build와 13번 reconcile을 실행한다. |
| 03a_validate_kev_bootstrap_file.ipynb | driver가 지정한 KEV JSON 한 파일만 staging.kev_valid 계약으로 변환 | 첫 파일은 kev_added만 허용한다. 형식이 다르면 baseline을 추측하거나 변환하지 않고 실패한다. |

## 90번 수동 Parameter

| 구분 | 기본값 |
| --- | --- |
| run_id | bootstrap_20260824_001 |
| as_of | 필수 수동 입력, 기본값 없음 |
| source_lane | watchback |
| run_mode | backfill |
| is_backfill | true |
| schema_version | 1.0 |

snapshot_date는 Source 데이터의 날짜이고, as_of는 여러 Source snapshot을 조합할 때 넘지 않아야 하는 공통 기준시점이다. 따라서 두 값은 같은 뜻이 아니다.

## Batch가 날짜·파일별로 나뉘는 이유

논리 실행은 하나의 run_id를 공유한다. 90번의 batch ID는 다음 고정 계약을 사용한다.

- GHSA: `{run_id}-ghsa-20260820`
- EPSS: `{run_id}-epss-{YYYYMMDD}`
- KEV baseline: `{run_id}-kev-baseline`
- KEV delta: `{run_id}-kev-delta`

KEV delta는 하나의 batch를 공유하지만 staging watermark가 가리키는 현재 파일만 Reconcile한다. 파일별 Reconcile 성공 뒤에만 watermark를 확정하므로 동일 run ID 재실행 시 완료 파일을 건너뛰고 다음 파일부터 재개한다. Reject는 GHSA·EPSS는 run+batch, KEV는 run+batch+source event 범위로 교체한다.

## Source별 선택 기준

### GHSA

Bootstrap Notebook이 파일을 직접 고르지 않는다. 기존 01번이 Files/bronze/02_ghsa/_watermark.json의 last_successful_watermark를 읽고 대응하는 JSONL 한 개를 선택한다.

### EPSS

Files/bronze/01_epss에서 이름이 epss_YYYY-MM-DD_YYYYMMDDTHHMMSSZ.csv.gz인 실제 파일만 수집한다. 설정 범위 안의 고유 날짜를 정렬해 순회하며 누락 날짜를 가상으로 만들지 않는다. 각 날짜의 Silver EPSS는 당시 전체 CVE가 아니라 GHSA가 만든 active_cve_set 범위만 저장하고, distribution은 Bronze 전체 분포를 계산한다.

### KEV

Files/bronze/kev에서 timestamp와 source suffix를 가진 JSON 파일만 선택한다. 첫 파일은 과거 KEV 상태를 kev_added event 집합으로 표현한 baseline이어야 한다. 이후 파일의 kev_added, kev_updated, kev_removed_confirmed를 시간순으로 적용한다. removed는 기존 열린 SCD2 행만 닫고 false 행을 만들지 않는다.

파일명 시각은 2026-08-16T06-25-21.696207+00-00_...json처럼 파일 시스템에 안전하게 바뀐 UTC 표기다. Bootstrap validator가 이를 실제 UTC timestamp로 복원해 watermark 후보에 기록한다.

## 실패와 재실행

- 화면에 출력된 마지막 성공 날짜·파일과 실패한 batch_id를 먼저 확인한다.
- 90번은 자식 실패를 다시 발생시키고 meta run과 해당 batch를 `running`으로 유지한다.
- 동일한 `run_id`와 `as_of`로 90번을 다시 실행하면 completed batch와 검증된 KEV 파일은 skip하고 최초 미완료 지점부터 재개한다.
- 기존 metadata가 `failed` terminal이면 같은 ID를 자동 재개하지 않고 명시적으로 실패한다.
- 첫 KEV 파일이 kev_added baseline이 아니면 코드를 임의 수정하지 말고 생산 파일의 event envelope 계약부터 확인한다.
- EPSS 날짜가 비어 있으면 건너뛰는 것이 정상이다. 설정 범위의 시작·끝 날짜 파일 존재 자체를 보장한다는 뜻은 아니다.

## 완료 확인

- silver.meta_source_snapshot에 GHSA·EPSS·KEV가 status=success AND is_usable=true로 존재한다.
- EPSS snapshot date가 실제 Bronze 날짜와 일치하고 오름차순 처리 로그가 남았다.
- silver.silver_kev의 열린 행은 CVE당 최대 1개이고 첫 baseline 이후 delta 이벤트 순서가 보존됐다.
- staging·reject·Silver 행의 batch_id가 이번 bootstrap 값과 일치하고 deprecated run_id는 NULL이다. 실행 이력의 batch_id가 Pipeline에서 전달한 Bootstrap batch 범위와 일치한다.
- 14·15번을 별도로 실행하기 전에는 새 Context가 공개 DS View에 노출되지 않는 것이 정상이다.
