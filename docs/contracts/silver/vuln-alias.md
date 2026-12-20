# `silver.silver_vuln_alias` 계약

GHSA와 외부 식별자의 연결 추가·삭제를 복원하는 SCD2 crosswalk다.

| 컬럼 | 타입 | Null | 설명 |
| --- | --- | --- | --- |
| `canonical_key` | string | no | 정규화한 GHSA ID |
| `id_type` | string | no | `GHSA` 또는 `CVE` |
| `id_value` | string | no | 정규화한 외부 식별자 |
| `valid_from` | timestamp | no | mapping 유효 시작 |
| `valid_to` | timestamp | yes | current이면 NULL |
| `record_hash` | string | no | mapping business content hash |
| `source` | string | no | `ghsa` |
| `run_id` | string | yes | deprecated 호환 컬럼. 새 Source 행은 NULL |
| `batch_id` | string | no | DE 실행 lineage |
| `ingested_at` | timestamp | no | 적재 시각 |

논리 키는 `(canonical_key, id_type, id_value, valid_from)`이다. current 조회는 `valid_to IS NULL`을 강제한다. 동일 snapshot 재실행은 중복을 만들지 않고, 사라진 mapping은 current 행을 닫는다.
