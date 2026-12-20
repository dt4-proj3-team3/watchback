# Fabric Schema Migrations

이 폴더는 Lakehouse의 스키마, 테이블, View를 만드는 순차 Migration Notebook의 로컬 원본이다. Runtime Notebook이 DDL을 만들지 않도록 하고, 스키마 변경 이력을 `gold._schema_migrations`에 남긴다.

## 실행 원칙

1. `0001`부터 번호 순서대로 한 번씩 실행한다.
2. 중간 번호를 건너뛰거나 나중 Migration부터 실행하지 않는다.
3. 실행 전에 대상 Lakehouse와 `_schema_migrations`의 현재 이력을 확인한다.
4. 각 Notebook의 checksum, 선행 Migration 이름, 실제 테이블의 컬럼 순서·타입·partition을 함께 확인한다.
5. 이미 적용된 Migration 파일을 바꾸면 기존 환경의 checksum과 달라진다. 현재 체인은 새 환경에 다시 적용한다는 전제를 가진다.
6. 재실행 시에도 duplicate migration version, checksum과 대상 스키마/View 불변식을 다시 검사한다. 이미 적용된 데이터 mutation은 반복하지 않는다.

## Notebook별 역할

| Notebook | 역할 | 생성·변경 대상 | 특별히 확인할 점 |
| --- | --- | --- | --- |
| `0001-baseline.ipynb` | Migration history와 공통 Runtime 보조 테이블 준비 | `gold._schema_migrations`, `silver.meta_job_run`, `silver.meta_dq_metric`, `silver.silver_epss_distribution` | 0014 이전 Notebook log는 `run_id + batch_id + job_name` grain이며 상태값은 소문자 계약이다. `meta_run`과 `meta_batch_run`은 만들지 않는다. |
| `0002-create-meta-run.ipynb` | 논리 실행 단위 메타 테이블 생성 | `gold.meta_run` | grain은 `run_id`당 1행이고 `source_lane='watchback'`을 사용한다. snapshot 조합, batch 상태, candidate 수를 넣지 않는다. |
| `0003-add-active-cve-set-state-columns.ipynb` | active CVE 집합의 전체 target 스키마 생성 | `silver.active_cve_set` | 최초·최근 발견, active/deactivation, 실행 lineage의 정확한 타입을 검증한다. |
| `0004-add-run-lineage-and-web-delivery.ipynb` | Source batch lineage, watermark, Gold 단일 경로의 3개 테이블과 공개 View 생성 | `silver.meta_batch_run`, `silver.meta_watermark`, batch/candidate/evidence Gold·Publish | 0014 이전 batch grain은 `run_id + batch_id`다. 세 Publish View는 `status='completed'` batch만 노출한다. |
| `0005-silver-v6-core-schema.ipynb` | GHSA 핵심 Silver 스키마와 실행 범위 staging/reject 준비 | staging 6개, `silver.reject_*`, GHSA Silver 테이블 | DDL 전체가 checksum에 포함된다. staging·reject·core의 정확한 컬럼 순서·타입·partition을 fresh와 replay 모두 검증한다. GHSA·KEV `raw_payload`는 파일 전체가 아니라 원본 행 한 건이다. |
| `0006-create-silver-ghsa-cvss.ipynb` | GHSA별 CVSS 버전 이력 테이블 생성 | `silver.silver_ghsa_cvss` | DDL·전체 타입·partition이 checksum과 replay 검증 대상이며 grain은 `ghsa_id + cvss_version + valid_from`이다. |
| `0007-create-signal-snapshot-metadata.ipynb` | lane snapshot registry와 DS 공개 후보 Context 생성 | `silver.meta_source_snapshot`, `silver.meta_signal_snapshot_context` | snapshot은 소문자 `status`, Context는 lookback 필드와 `ready/blocked/failed/released`, `is_current`, `released_at` 계약을 가진다. |
| `0008-create-silver-epss-kev-schema.ipynb` | EPSS와 KEV Runtime의 빈 target 준비 | `silver.silver_epss`, `silver.silver_kev` | `silver_kev`에 `kev_listed` 물리 컬럼을 만들지 않는다. EPSS는 `snapshot_date`로 partition한다. |
| `0009-create-ds-vulnerability-signal-view.ipynb` | 내부 검증 View와 DS 공개 View 생성 | 내부 signal View, 공개 signal View | 0014 이전 내부 View는 `ready/released`와 `context_run_id + context_batch_id`를 제공하고 CVE 없는 GHSA도 포함한다. 공개 signal View는 현재 `released` Context만 노출한다. |
| `0010-add-active-cve-deactivation.ipynb` | active CVE의 deactivation 의미와 기존 행 backfill 확정 | `silver.active_cve_set` | fresh에서만 mutation하고 fresh·replay 모두 전체 스키마·partition·`is_active IS NOT NULL`을 검증한다. |
| `0011-create-gold-rereview-staging-tables.ipynb` | Gold rereview용 staging/reject 테이블 생성 | `stg_rereview_batch_valid/reject_dev`, `stg_rereview_candidate_valid/reject_dev`, `stg_rereview_candidate_evidence_valid/reject_dev` | Lakehouse/스키마 이름을 템플릿 파라미터(`{TARGET_LAKEHOUSE}`, `{TARGET_SCHEMA}`)로 받는 파라미터화 노트북이며, 표준 checksum 가드(`MIGRATION_VERSION` 등)가 없다. |
| `0012-create-ds-signal-snapshot-contract-view.ipynb` | DS Signal View 계약 스키마 1차 도입 | 내부 View 확장 + 별도 `silver_ds_vulnerability_signal_snapshot_contract` View 신설 | `silver_ds_vulnerability_signal_snapshot`(0009)은 그대로 두고 DS 계약 컬럼을 담는 **별도 이름의 View**를 새로 만드는 접근이다. 이후 0017에서 이 접근 자체가 폐기된다. |
| `0013-fix-publish-rereview-views.ipynb` | 단일 rereview Publish View 수정 | Gold Publish View 2개 | 완료 batch만 공개하고 View projection을 검증한다. |
| `0014-create-ds-gold-rereview-tables.ipynb` | DS(Data Science) 쪽에서 쓰는 Gold rereview 결과 테이블 생성 | `gold.gold_rereview_batch`, `gold.gold_rereview_candidate`, `gold.gold_rereview_candidate_evidence` | Lakehouse/스키마를 템플릿 파라미터(`{TARGET_LAKEHOUSE}`, `{DS_SCHEMA}`)로 받으며, 0011과 마찬가지로 표준 checksum 가드가 없다. |
| `0015-create-sql-publish-rereview-views.ipynb` | Gold rereview Publish View(batch/candidate/evidence) SQL 생성 | `gold.publish_rereview_batch/candidate/candidate_evidence` | 0014에서 만든 DS 결과 테이블 위에 Web API가 읽는 공개 View 3개를 얹는다. `EXPECTED_PRIOR_VERSION=14, NAME="create-ds-gold-rereview-tables"`로 0014 바로 뒤를 명시적으로 참조한다. |
| `0016-separate-source-batch-and-signal-run.ipynb` | Job batch와 Signal run 생명주기 분리 | 실행 메타·Context 컬럼 확장, legacy backfill, DS/Gold View 재정의 | Source 물리 run_id는 nullable deprecated로 유지한다. DS 결과 3개 테이블은 run_id를 사용하고 candidate package/range는 positional array<string>으로 이관한다. EXPECTED_PRIOR_VERSION=15, NAME=create-sql-publish-rereview-views를 요구한다. |
| `0017-enforce-exact-silver-ds-analysis-input-contract.ipynb` | Silver→DS 입력 View exact 계약 강제 | 내부/공개 signal View를 동일한 42개 계약 컬럼으로 재정의 | helper·Source batch 컬럼을 View에서 제거하고 Release run_id와 batch_id를 직접 노출한다. 대표 CVE를 결정적으로 선택하고 patch current/previous를 array<string>으로 정리한다. 생성 후 컬럼 순서·타입·grain·값 계약을 검증한 뒤 history를 기록한다. |

`0018-add-error-code-to-meta-run.ipynb`는 삭제했다. `gold.meta_run.error_code`는 `0002-create-meta-run.ipynb`의 `CREATE TABLE` DDL에 이미 포함돼 있어서, 나중에 같은 컬럼을 다시 추가하려던 이 마이그레이션은 실행해도 아무 효과가 없는 죽은 파일이었다.

> **참고**: `0011`, `0014`는 표준 checksum 가드가 없는 파라미터화 노트북이다. `0016`은 0015의 version/name/checksum을, `0017`은 0016의 version/name/checksum을 선행조건으로 검증한다.

## 주요 용어

- **Migration**: 데이터가 아니라 Lakehouse 구조를 변경하는 한 번성 작업이다.
- **Baseline**: Migration 도입 전 기존 상태를 기준점으로 기록한 버전이다.
- **Checksum**: 저장소의 Migration 정의와 적용된 정의가 같은지 확인하는 해시다.
- **DDL**: `CREATE`, `ALTER`, `CREATE VIEW`처럼 스키마를 변경하는 SQL이다.
- **Grain**: 테이블 한 행이 의미하는 고유 단위다.
- **Lineage**: Source 데이터와 Job 실행은 `source + batch_id`, Signal Release 이후는 `run_id`로 추적한다.
- **SCD2**: 값 변경 시 기존 행의 `valid_to`를 닫고 새 행을 열어 이력을 보존하는 방식이다.
- **Bootstrap table**: Runtime이 데이터를 쓰기 전에 스키마 결합이 가능하도록 미리 만든 빈 테이블이다.

## 변경 시 체크리스트

- Migration과 `docs/contracts/`의 해당 계약을 같은 변경에서 수정한다.
- `CREATE TABLE IF NOT EXISTS`만 믿지 말고 대상의 정확한 컬럼 순서·타입·partition을 검증한다.
- 여러 DDL이 하나의 트랜잭션이라고 가정하지 않는다.
- 성공 시에만 Migration version과 checksum을 기록한다.
- Runtime Notebook에 DDL을 추가하지 않는다.
