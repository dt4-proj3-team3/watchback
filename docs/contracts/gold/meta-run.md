# gold.meta_run 계약

gold.meta_run은 Signal lifecycle에서만 생성하며 run_id당 한 행이다. Source Job은 이 테이블을 만들거나 변경하지 않는다.

| 컬럼 | 타입 | Null | 설명 |
| --- | --- | --- | --- |
| run_id | string | no | Signal Release Pipeline의 `@pipeline().RunId`를 직접 받아 DS, Gold, Web까지 유지하는 실행 ID |
| source_lane | string | no | watchback |
| run_mode | string | no | 실행 모드 |
| as_of | timestamp | no | Resolver 기준시점 |
| started_at | timestamp | no | 시작 시각 |
| finished_at | timestamp | yes | 종료 시각 |
| status | string | no | running, completed, failed |
| schema_version | string | no | 결과 계약 버전 |
| error_code | string | yes | 실패 코드 |
| error_message | string | yes | 실패 요약 |
| trigger_type | string | no | scheduled, kev_invoke, manual, replay. legacy 행은 legacy |

source_lane, run_mode, as_of, schema_version, trigger_type는 immutable이다. 같은 Pipeline 실행의 Activity retry는 같은 run_id를 유지한다. 새 Pipeline 실행이나 completed/released 실행 재평가는 Fabric이 새 run_id를 발급한다.

`run_id`는 Signal Release Pipeline의 내장 `@pipeline().RunId` 값을 사용한다. Pipeline Activity 재시도에는 같은 값을 다시 전달하고, 새 Pipeline 실행은 새 `run_id`를 가진다. Notebook은 `run_id`를 자체 생성하거나 변경하지 않는다.

Snapshot 선택은 silver.meta_signal_snapshot_context가 소유한다. Source와 Signal Release의 Job batch 실행은 silver.meta_batch_run이 소유하며 gold.meta_run과 수명주기를 공유하지 않는다.
