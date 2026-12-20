# silver.meta_source_snapshot 계약

Silver release gate를 통과한 source snapshot만 등록한다.

| 컬럼 | 타입 | Null | 설명 |
| --- | --- | --- | --- |
| source | string | no | ghsa, epss, kev |
| snapshot_id | string | no | source 내부의 안정 snapshot ID |
| snapshot_at | timestamp | no | source 기준 시각 |
| status | string | no | success |
| is_usable | boolean | no | Resolver 선택 가능 여부 |
| quality_flags | array<string> | no | 품질 근거와 경고 |
| run_id | string | yes | deprecated 호환 컬럼. 새 행은 NULL |
| batch_id | string | no | snapshot을 최초 등록한 Source Job batch lineage |
| released_at | timestamp | no | lane gate 통과 시각 |

논리 키는 (source, snapshot_id)다. Resolver는 status='success' AND is_usable=true이며 as_of 이하인 행만 선택한다. 13번은 자기 lane만 reconcile하고 성공 snapshot 한 행을 등록하며 다른 source 준비 여부를 검사하지 않는다.

같은 snapshot replay에서는 snapshot_at, status, is_usable, 최초 batch_id를 변경하지 않는다. 중복 또는 immutable 충돌은 실패한다.
