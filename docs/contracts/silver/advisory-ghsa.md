# `silver.silver_advisory_ghsa` 계약

GHSA 본문과 선택된 대표 CVSS를 보존하는 SCD2 취약점 마스터다.

| 컬럼 | 타입 | Null | 설명 |
| --- | --- | --- | --- |
| `ghsa_id` | string | no | GHSA 식별자 |
| `summary` / `description` | string | yes | Advisory 설명 |
| `severity` | string | yes | 원본 severity |
| `published_at` / `updated_at` / `withdrawn_at` | timestamp | yes | GHSA lifecycle 시각 |
| `html_url` | string | yes | 원문 URL |
| `cwe_ids` | array<string> | no | 정렬·중복 제거 CWE 목록 |
| `cvss_score` | double | yes | 선택된 대표 점수 |
| `cvss_vector` | string | yes | 선택된 대표 vector |
| `cvss_version` | string | yes | 선택된 대표 버전 |
| `cvss_selected_from` | string | yes | 대표 후보의 Raw source path |
| `dq_flags` | array<string> | no | Advisory 품질 flag |
| `valid_from` | timestamp | no | 버전 시작 시각 |
| `valid_to` | timestamp | yes | current이면 NULL |
| `record_hash` | string | no | 대표 CVSS를 포함한 business content hash |
| `source` | string | no | `ghsa` |
| `run_id` | string | yes | deprecated 호환 컬럼. 새 Source 행은 NULL |
| `batch_id` | string | no | DE 실행 lineage |
| `ingested_at` | timestamp | no | Silver 적재 시각 |

논리 키는 `(ghsa_id, valid_from)`이다. 유효한 CVSS v3.1을 우선하고, 없으면 지원 가능한 유효 후보로 fallback한다. 후보가 없으면 대표 필드는 NULL이며 0으로 대체하지 않는다.
