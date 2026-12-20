# Silver DS signal View 계약

Migration 0017이 아래 두 View의 현재 정의를 소유한다.

- `silver.silver_ds_vulnerability_signal_snapshot_internal`
- `silver.silver_ds_vulnerability_signal_snapshot`

두 View는 아래 42개 컬럼만 같은 순서와 타입으로 노출한다. `run_id`와 `batch_id`는 Signal Release Job에서 전달받아 Context에 저장된 값을 그대로 노출한다. helper, selector와 GHSA·EPSS·KEV Source batch 컬럼은 노출하지 않으며 Source batch lineage는 `silver.meta_signal_snapshot_context`에만 보존한다.

내부 View는 `ready`와 `released` Context를 포함하며 15번 release 검증에 사용한다.
공개 View는 `released AND is_current=true` Context만 포함한다.

## Grain

공개 계약 Grain은 다음 조합당 한 행이다.

`signal_snapshot_date + ghsa_id + package_ecosystem + package_name + affected_range`

내부 View는 여러 ready Release 실행을 동시에 보유할 수 있으므로 위 Grain에 `run_id + batch_id`를 추가한다.
하나의 GHSA에 유효한 CVE alias가 여러 개이면 같은 계약 Grain에서 사전순으로 가장 앞선
`cve_id`를 대표 CVE로 선택한다. CVE alias가 없으면 `cve_id`는 NULL이다.

## 정확한 스키마

| 컬럼 | Spark 타입 |
| --- | --- |
| `run_id` | `string` |
| `batch_id` | `string` |
| `ghsa_id` | `string` |
| `cve_id` | `string` |
| `package_ecosystem` | `string` |
| `package_name` | `string` |
| `affected_range` | `string` |
| `signal_snapshot_date` | `date` |
| `epss_lookback_days` | `int` |
| `epss_lookback_snapshot_date` | `date` |
| `withdrawn_current` | `boolean` |
| `withdrawn_at` | `timestamp` |
| `severity_current` | `string` |
| `cvss_score_current` | `double` |
| `cvss_version_current` | `string` |
| `cvss_vector_current` | `string` |
| `epss_current` | `double` |
| `epss_percentile_current` | `double` |
| `kev_listed_current` | `boolean` |
| `kev_date_added` | `date` |
| `patched_versions_current` | `array<string>` |
| `has_patch_current` | `boolean` |
| `has_epss_lookback_baseline` | `boolean` |
| `epss_probability_lookback` | `double` |
| `epss_percentile_lookback` | `double` |
| `epss_lookback_missing_reason` | `string` |
| `kev_previous_snapshot_at` | `timestamp` |
| `kev_listed_previous` | `boolean` |
| `patched_versions_previous` | `array<string>` |
| `has_patch_previous` | `boolean` |
| `ghsa_previous_snapshot_at` | `timestamp` |
| `ghsa_snapshot_at` | `timestamp` |
| `epss_snapshot_date` | `date` |
| `kev_snapshot_at` | `timestamp` |
| `silver_built_at` | `timestamp` |
| `source_quality_flags` | `array<string>` |
| `epss_delta_d30` | `double` |
| `epss_ratio_d30` | `double` |
| `epss_percentile_delta_d30` | `double` |
| `kev_new_in_window` | `boolean` |
| `patch_new_in_window` | `boolean` |
| `patch_changed_in_window` | `boolean` |

`patched_versions_current`와 `patched_versions_previous`는 `array<string>`이다.
빈 문자열과 NULL 원소를 제거하고 중복을 제거하며, `first_patched_version`도 배열에 포함한다.
비교 가능한 이전 GHSA snapshot이 없으면 previous patch 배열과 파생값은 NULL이다.

`package_name`과 `affected_range`는 이 Silver 입력 View에서는 각각 단일 package/range
Grain의 `string`이다. 이 둘을 positional `array<string>`으로 제공하는 계약은
`gold.gold_rereview_candidate` DS 결과 테이블에만 적용한다.

15번은 release 전 내부 View의 정확한 컬럼 순서·타입, Grain, 필수값, 허용 범위,
EPSS D-30, snapshot 시각, patch 배열과 변화 파생값을 검증한다. 검증 실패 시 기존 공개
current Context를 유지한다.
