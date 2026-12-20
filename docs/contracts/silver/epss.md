# Silver EPSS 계약

## `silver.silver_epss`

| 컬럼 | 타입 | Null | 설명 |
| --- | --- | --- | --- |
| `cve_id` | string | no | CVE 식별자 |
| `snapshot_date` | date | no | EPSS 공식 snapshot 날짜 |
| `epss_score` | double | no | 0~1 점수 |
| `epss_percentile` | double | no | 0~1 percentile |
| `model_version` | string | yes | 원본 모델 버전 |
| `dq_flags` | array<string> | no | staging에서 승계하거나 BACKFILL helper가 계산한 flag |
| `source` | string | no | `epss_official` |
| `run_id` | string | yes | deprecated 호환 컬럼. 새 Source 행은 NULL |
| `batch_id` | string | no | DE 실행 lineage |
| `ingested_at` | timestamp | no | 적재 시각 |

논리 키는 `(cve_id, snapshot_date)`이며 Delta partition은 `snapshot_date`다. DAILY는 validation staging의 DQ를 그대로 승계하고 BACKFILL만 공용 helper로 계산한다.

## `silver.silver_epss_distribution`

Bronze 전체 모집단의 날짜별 분포이며 논리 키는 `snapshot_date`다. `total_cve_count`, 분위수·평균·최댓값, `model_version`, systemic 근거, deprecated `run_id=NULL`, `batch_id`, `ingested_at`을 보존한다. active CVE 필터를 적용하지 않는다.

Validation은 필수 컬럼 결측, 헤더/경로/행의 날짜 불일치, `(cve_id, snapshot_date)` 중복을 fatal로 처리하고 범위 등 비차단 문제는 `dq_flags`로 남긴다.
