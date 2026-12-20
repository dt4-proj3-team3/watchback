# ADR-0002: Gold 단일 rereview 경로

- 상태: Accepted
- 날짜: 2026-08-24
- 관련 이슈/PR:
- 대체하는 ADR: ADR-0001의 Gold 5-table 및 GHSA-only 공개 결정
- 대체된 ADR:

## Context

기존 Gold 설계는 CVE가 있는 후보를 DS rereview 경로로 전달하고 CVE가 없는 GHSA를 별도 GHSA-only 경로로 전달했다. 그러나 DS가 CVE 없는 GHSA도 직접 평가하게 되었고, candidate가 이미 `ghsa_id`와 `cve_id`를 소유하므로 별도 candidate-GHSA mapping도 중복이다.

## Decision

- Gold는 `gold_rereview_batch`, `gold_rereview_candidate`, `gold_rereview_candidate_evidence` 3개 물리 테이블과 대응하는 Publish View만 사용한다.
- 세 Publish View는 모두 `gold_rereview_batch.status='completed'`인 Batch만 노출한다.
- `gold_rereview_candidate.cve_id`는 nullable이며 CVE가 없는 GHSA도 같은 candidate 경로로 전달한다. `package_name`과 `affected_range`는 같은 길이의 positional `array<string>`으로 저장한다.
- Silver DS 내부 View는 GHSA affected 행을 기준으로 CVE alias를 LEFT JOIN해 CVE 없는 GHSA를 누락하지 않는다.
- 별도 GHSA-only 테이블·View·Notebook·Job과 candidate-GHSA mapping 테이블·View·Notebook을 폐기한다.
- 현재 Migration 체인은 새 환경에 적용하므로 0004와 0009 원본 정의에서 폐기 대상을 제거한다.

## Alternatives

- GHSA-only 경로 유지: 동일한 평가·배포 규칙을 두 경로에서 관리해야 하고 DS/Web 계약이 중복된다.
- candidate-GHSA mapping 유지: candidate가 이미 같은 키를 소유하므로 중복 저장과 정합성 검증만 늘어난다.
- CVE 없는 GHSA 제외: DS가 모든 GHSA를 평가한다는 제품 결정과 맞지 않는다.

## Consequences

- DS는 `cve_id=NULL`인 GHSA 후보를 처리해야 하며 EPSS는 `NULL`, KEV 존재값은 `false`로 해석한다.
- Web은 candidate와 evidence의 단일 공개 경로만 동기화한다.
- 기존 환경에서 폐기 테이블·View·Item을 실제 삭제하는 작업은 별도 승인된 원격 정리 단계다.

## Verification

- 0004가 Gold 물리 테이블 3개와 Publish View 3개만 생성하는지 검사한다.
- 0009가 GHSA affected를 기준으로 CVE alias를 LEFT JOIN하고 CVE 없는 행을 공개 DS 입력에 포함하는지 검사한다.
- 15번이 `cve_id=NULL`을 필수키 오류로 처리하지 않는지 검사한다.
- 폐기된 테이블·View·Notebook·Job이 배포 및 Pipeline 정의에서 참조되지 않는지 검사한다.
