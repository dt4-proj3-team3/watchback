# silver.meta_signal_snapshot_context 계약

한 Signal run이 사용하는 GHSA, EPSS, KEV snapshot 조합을 고정한다. 논리 키는 run_id 한 행이다.

기존 selector 컬럼과 context_status, is_current, released_at, quality_flags, resolved_at에 다음 컬럼을 추가한다.

| 컬럼 | 타입 | Null | 설명 |
| --- | --- | --- | --- |
| run_id | string | no | Signal Release Pipeline의 `@pipeline().RunId`를 직접 받은 ID. gold.meta_run과 DS/Gold/Web이 공유한다 |
| ghsa_batch_id | string | status dependent | 선택된 GHSA snapshot의 Source batch |
| epss_batch_id | string | status dependent | 선택된 EPSS snapshot의 Source batch |
| kev_batch_id | string | status dependent | 선택된 KEV snapshot의 Source batch |
| trigger_type | string | status dependent | scheduled, kev_invoke, manual, replay |
| batch_id | string | no | Signal Release Job의 batch ID. 같은 Release Job의 14/15와 재시도 Activity가 공유 |

Resolver는 `gold.meta_run.as_of` 이하의 success/usable source snapshot을 선택하고 세 Source batch ID를 같은 Context에 복사한다. Release batch가 `silver.meta_batch_run`에서 정확히 한 건의 `running` 실행인지, 선택한 세 Source batch가 각각 정확히 한 건의 `completed` 실행인지 먼저 확인한다. 필수 source 부재는 `blocked`, batch lifecycle·schema·중복·불변값 오류는 `failed`다. `trigger_type='scheduled'`이면 선택한 GHSA `snapshot_at`의 UTC 날짜와 EPSS `snapshot_date`가 반드시 같아야 하며 불일치는 `failed`다. ready/released Context의 Release batch, selector와 세 Source batch ID는 immutable이다.

15번은 `run_id`와 Release `batch_id`가 일치하는 ready 후보 한 행만 선택해 검증하고 단일 guarded MERGE로 released/current를 전환한다. 실패 시 기존 current를 유지한다. released Context 재평가는 새 `run_id`를 사용하며 release 전 기술 재시도만 같은 `run_id`를 재사용할 수 있다.
