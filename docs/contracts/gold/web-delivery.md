# Gold Web Delivery 계약

Gold의 DS rereview 전달 경로는 다음 3개 물리 테이블과 같은 이름 계열의 공개 View로 구성한다.

| 물리 테이블 | 필수 lineage | 역할 |
| --- | --- | --- |
| `gold.gold_rereview_batch` | `batch_id`, `run_id` | DS 결과 batch 상태, 기준시점, 정책·스키마 버전과 candidate 수 |
| `gold.gold_rereview_candidate` | `batch_id`, `run_id` | 재검토 후보. `package_name`, `affected_range`는 `array<string>` |
| `gold.gold_rereview_candidate_evidence` | `batch_id`, `run_id` | 후보 판단 근거 |

`run_id`는 Signal Release가 만든 값을 DS가 입력 View에서 받아 결과 3개 테이블 모두에 그대로 반환한 값이다. `ds_run_id`는 사용하지 않는다. 각 candidate/evidence의 `run_id`는 같은 `batch_id`의 `gold_rereview_batch.run_id`와 반드시 같아야 한다. Gold Sync는 이 값이 현재 released Context의 `run_id`와 다르거나 NULL이면 적재와 Publish를 거부한다.

공개 View `gold.publish_rereview_batch`, `gold.publish_rereview_candidate`, `gold.publish_rereview_candidate_evidence`도 모두 `run_id`를 노출한다. 세 View는 `gold_rereview_batch.status='completed'`인 batch만 노출하며 candidate/evidence는 `batch_id + run_id`로 완료 batch와 결합한다. DS batch 상태와 candidate 수는 `gold.gold_rereview_batch`가 소유하고 논리 실행 상태는 `gold.meta_run`이 소유한다.

`gold_rereview_candidate.package_name`과 `affected_range`는 모두 `array<string>`이며 길이가 같아야 한다. 같은 인덱스의 `package_name[i]`와 `affected_range[i]`가 하나의 패키지 문맥을 이룬다. package 이름은 NULL·빈 문자열일 수 없고, range가 없는 패키지는 해당 위치에 NULL 원소를 둔다. 기존 scalar 행은 Migration 0014에서 1원소 배열로 보존 이관한다.

`gold_rereview_candidate`가 `ghsa_id`와 nullable `cve_id`를 직접 소유한다. CVE가 없는 GHSA도 DS가 같은 Signal Snapshot과 candidate 경로에서 평가하므로 별도 GHSA-only 테이블·View·Job을 만들지 않는다. candidate와 GHSA 사이의 별도 mapping 테이블도 만들지 않는다.

폐기된 `gold.gold_rereview_candidate_ghsa_map`, `gold.gold_ghsa_only_advisory`, `gold.publish_rereview_candidate_ghsa_map`, `gold.publish_ghsa_only_advisory` 및 구형 `gold.publish_run_status`, `gold.publish_candidate_evidence`, `gold.publish_candidate_ghsa_map`, `gold.gold_vuln_package`, `gold.gold_vuln_daily`, `gold.publish_risk_current`, `gold.publish_risk_events`는 Migration에서 생성하지 않는다.
