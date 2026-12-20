# `silver.silver_kev` 계약

KEV Event를 순서대로 적용해 CVE별 등재 구간을 복원하는 SCD2 테이블이다. 물리 테이블에는 `kev_listed` 컬럼을 저장하지 않는다.

- `kev_added`는 새로운 유효 구간을 연다.
- `kev_updated`는 핵심 필드가 달라졌을 때 열린 행을 닫고 새 구간을 연다.
- `kev_removed_confirmed`는 열린 행을 닫으며 false 상태 행을 생성하지 않는다.
- 동일 이벤트 replay는 중복 상태를 만들지 않는다.

특정 as-of 시점의 등재 여부는 `valid_from <= snapshot_at AND (valid_to IS NULL OR valid_to > snapshot_at)`인 행의 존재 여부로 계산한다. DS View는 실제 current KEV snapshot에 대해 이를 `kev_listed_current`로 계산하고, 실제 previous snapshot이 선택됐을 때만 `kev_listed_previous`를 계산한다. Previous selector가 없으면 previous boolean은 `NULL`이며 가상의 false 행이나 값을 만들지 않는다. 모든 물리 행과 Reject는 `batch_id` lineage를 가지며 deprecated `run_id`는 새 행에서 NULL이다.
