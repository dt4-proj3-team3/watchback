# `silver.silver_ghsa_cvss` 계약

GHSA 원본에서 발견한 CVSS 후보를 버전별 SCD2 이력으로 보존한다.

| 컬럼 | 타입 | Null | 설명 |
| --- | --- | --- | --- |
| `ghsa_id` | string | no | GHSA 식별자 |
| `cvss_version` | string | no | 정규화된 CVSS 버전 |
| `cvss_score` | double | yes | 파싱한 점수. 유효하지 않으면 NULL |
| `cvss_vector` | string | yes | 원본 vector 문자열 |
| `source_path` | string | no | 후보가 발견된 Raw 경로 |
| `is_valid` | boolean | no | 지원 버전·score·vector 유효성 결과 |
| `dq_flags` | array<string> | no | 후보 단위 품질 flag |
| `valid_from` | timestamp | no | 이 버전이 유효해진 시각 |
| `valid_to` | timestamp | yes | current이면 NULL |
| `record_hash` | string | no | business content hash |
| `source` | string | no | `ghsa` |
| `run_id` | string | yes | deprecated 호환 컬럼. 새 Source 행은 NULL |
| `batch_id` | string | no | DE 실행 lineage |
| `ingested_at` | timestamp | no | Silver 적재 시각 |

논리 키는 `(ghsa_id, cvss_version, valid_from)`이며 current 유일성은 `(ghsa_id, cvss_version) WHERE valid_to IS NULL`로 검증한다. 모든 후보를 보존하며 대표값 선택은 advisory 계약을 따른다.
