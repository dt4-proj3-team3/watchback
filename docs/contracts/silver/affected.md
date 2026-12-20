# `silver.silver_advisory_ghsa_affected` 계약

GHSA가 선언한 패키지 영향 범위를 직접 소유하는 SCD2 테이블이다. 별도 `silver_package`는 사용하지 않는다.

| 컬럼 | 타입 | Null | 설명 |
| --- | --- | --- | --- |
| `ghsa_id` | string | no | GHSA 식별자 |
| `ecosystem` | string | no | 정규화한 ecosystem |
| `package_name` | string | no | 원본 의미를 보존한 package 이름 |
| `package_key` | string | no | `lower(ecosystem):lower(package_name)` |
| `affected_range` | string | yes | 취약 버전 범위. 원본에 없으면 NULL과 DQ flag를 보존 |
| `first_patched_version` | string | yes | 최초 패치 버전 |
| `patched_versions` | array<string> | no | 원본이 제공한 패치 버전 목록. 없으면 빈 배열 |
| `dq_flags` | array<string> | no | `MISSING_PACKAGE_INFO`, `MISSING_VERSION_RANGE` |
| `valid_from` | timestamp | no | source effective 변경 시각 |
| `valid_to` | timestamp | yes | current이면 NULL |
| `record_hash` | string | no | patch 상태를 포함한 business content hash |
| `source` | string | no | `ghsa` |
| `run_id` | string | yes | deprecated 호환 컬럼. 새 Source 행은 NULL |
| `batch_id` | string | no | DE 실행 lineage |
| `ingested_at` | timestamp | no | 적재 시각 |

Business Key는 `(ghsa_id, package_key, affected_range)`이고 SCD2 physical grain은 여기에 `valid_from`을 더한다. `affected_range`는 nullable이므로 DataFrame join은 `eqNullSafe`, Delta MERGE는 `<=>`를 사용한다. Range 결측만으로 행을 버리지 않는다. `range_idx`, `vulnerable_functions`, `NO_PATCH_AVAILABLE`은 계약 필드/flag가 아니다.