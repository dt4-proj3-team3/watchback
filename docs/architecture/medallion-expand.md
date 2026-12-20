> **ID lifecycle update (ADR-0003 / Migration 0014)**
>
> 이 문서의 기존 `run_id + batch_id` 공유 설명보다 다음 결정이 우선한다. GHSA·EPSS·KEV·Signal Release를 포함한 모든 Job은 Pipeline이 시작 시 만든 자기 `batch_id`를 Job 내부에서 유지한다. GHSA·EPSS·KEV에는 `run_id`가 없으며, Signal Release는 Fabric 내장 `@pipeline().RunId`를 `run_id`로 받아 DS → Gold → Web까지 유지한다. 기존 Source 물리 `run_id`는 nullable deprecated이며 새 행에는 NULL을 쓴다. Resolver Context는 Release `batch_id`와 `ghsa_batch_id`, `epss_batch_id`, `kev_batch_id`를 `run_id` 한 행에 고정한다.

# Watchback Microsoft Fabric 아키텍처 설계서 v6.2

> 작성 기준: 2026-08-21
기준 문서: v6.0 → v6.1 상세화 → **v6.2 설계 리뷰 반영본**
상세화 기준: Bronze/Silver/Gold 레이어 정리 문서(v5.3 기반) 수준의 구체성 — 파일명 규칙, 컬럼별 Raw 출처·처리 방식, 한 행의 의미, Notebook별 설계 포인트
범위: Bronze, Silver, DS 연계, Gold, Web Publish, Notebook·Pipeline 실행 구조, Schema Migration
> 

> [!IMPORTANT]
**v6.2는 설계 리뷰 지적사항 20건을 전부 반영한 판이다.** 핵심 변경 4가지는 다음과 같다.
1. **View DDL 소유권 이전** — `CREATE VIEW`는 Runtime Notebook이 아니라 Schema Migration이 소유한다. Runtime은 검증·release만 한다.
2. **Signal Release Job 분리** — 각 Source Job은 자기 lane release까지만 책임지고, DS 공개는 `JOB_SIGNAL_RELEASE`가 전담한다.
3. **실패 범위 4단계 정의** — Row Reject / Notebook Fatal / Lane Fatal / Release Fatal. **Partial Build는 허용, Partial Release는 금지.**
4. **affected 계약 정리** — `range_idx`·`vulnerable_functions` 제거, Business Key를 `ghsa_id + package_key + affected_range`로 통일하고 NULL-safe equality를 명시.
> 
> 
> 이 문서는 **Codex 등 구현 에이전트에게 그대로 넘길 수 있는 수준**을 목표로 한다. 판정이 필요한 잔여 항목은 §0.4에 모아두었다.
> 

---

## 0. 문서 정보

### 0.1 이 문서를 읽는 순서

| 목적 | 볼 절 |
| --- | --- |
| v6.0에서 무엇이 달라졌는지 | §0.2, §0.3 |
| 전체 그림만 빠르게 | §1, §2 |
| 테이블 하나의 컬럼·의미·규칙 | §4(Silver), §6(Gold) |
| Notebook을 실제로 짤 때 | §5(Silver), §7(Gold) |
| 스키마를 실제로 바꿀 때 | **별도 문서 `watchback_schema_migration_plan_v6.2.md`** |
| 아직 못 정한 것 | §13 |

### 0.2 변경 이력

원칙: 외부(DS/Web/타 팀) 요청에서 비롯된 내용은 `[요청사항 반영]`, DE가 스스로 판단해 넣은 내용은 `[DE 자체 판단]`으로 구분한다. 후자는 되돌려도 계약 위반이 아니다.

| # | 내용 | 구분 | 근거 |
| --- | --- | --- | --- |
| 1 | `silver_package` 제거, `06_build_package` 폐기 | `[요청사항 반영]` | v6.0 기준 합의 |
| 2 | DS 출력 3종 고정, Gold는 재계산하지 않음 | `[요청사항 반영]` | v6.0 기준 합의 |
| 3 | CVE Candidate 중심 + CVE↔︎GHSA 행 단위 Mapping | `[요청사항 반영]` | Web 배열 파싱 회피 요구 |
| 4 | CVE 없는 GHSA를 별도 경로로 제공 | `[요청사항 반영]` | Web GHSA-only 표시 요구 |
| 5 | CVSS 다중 버전 보존 테이블 신설 | `[요청사항 반영]` | v6.0 §3.3 추가사항 |
| 6 | Snapshot Context 운영 메타 2종 신설 | `[요청사항 반영]` | v6.0 §3.9/§5 추가사항 |
| 7 | CVSS 테이블 물리명을 `silver_ghsa_cvss`로 통일 | `[DE 자체 판단]` | §0.3-A |
| 8 | Silver 물리 테이블 수를 7개 → **8개**로 정정 | `[DE 자체 판단]` | §0.3-B |
| 9 | `~~affected_range` NULL 대응 키 컬럼 도입~~ → v6.2에서 **철회**, NULL-safe equality로 대체 | `[DE 자체 판단]` | §0.3-E |
| 10 | `active_cve_set`에 `is_active`/`deactivated_at` 추가 | `[DE 자체 판단]` | §0.3-H |
| 11 | Notebook 번호 재정렬(20 → 14, 기존 14 → 15) | `[DE 자체 판단]` | §0.3-C |
| 12 | Migration 분할 계획 | `[DE 자체 판단]` | 별도 문서 |

**v6.2 (설계 리뷰 반영)**

| # | 내용 | 구분 | 리뷰 항목 |
| --- | --- | --- | --- |
| 13 | `range_idx`·`vulnerable_functions`를 affected 계약에서 제거 | `[요청사항 반영]` | 리뷰 §2 |
| 14 | affected Business Key를 `ghsa_id + package_key + affected_range`로 통일, NULL-safe equality(`<=>`) 명시 | `[요청사항 반영]` | 리뷰 §3 |
| 15 | `silver_vuln_alias` SCD2를 “권장” → **필수**로 확정 | `[요청사항 반영]` | 리뷰 §4 |
| 16 | `active_cve_set` deactivation 정책 확정 (`is_active` + `deactivated_at`) | `[요청사항 반영]` | 리뷰 §5 |
| 17 | EPSS `(cve_id, snapshot_date)` 중복을 **Fatal**로 승격 | `[요청사항 반영]` | 리뷰 §6 |
| 18 | `kev_listed` 해석 규칙 명문화 (false row 생성 안 함) | `[요청사항 반영]` | 리뷰 §7 |
| 19 | 실패 범위 4단계 + “Partial Build 허용 / Partial Release 금지” 명문화 | `[요청사항 반영]` | 리뷰 §12·§13 |
| 20 | Watermark Reject 2종 분류 (`TERMINAL_REJECT` / `RETRYABLE_FAILURE`) | `[요청사항 반영]` | 리뷰 §16 |
| 21 | `JOB_SIGNAL_RELEASE` 신설, Source Job에서 DS release 분리 | `[요청사항 반영]` | 리뷰 §14 |
| 22 | `JOB_GHSA_ONLY_PUBLISH` 신설, Silver Job에서 Gold 작업 분리 | `[요청사항 반영]` | 리뷰 §15 |
| 23 | 모든 View DDL을 Migration 소유로 이전, Runtime Notebook은 검증만 | `[요청사항 반영]` | 리뷰 §10·§11 |
| 24 | Migration 번호 재구성 (`silver_package` DROP을 최후로 이동) | `[요청사항 반영]` | 리뷰 §17 |
| 25 | Migration 실행 규칙 4종 명문화 | `[요청사항 반영]` | 리뷰 §18 |
| 26 | Notebook 번호를 `02a_build_ghsa_cvss` / `15_validate_ds_signal_view`로 조정 | `[요청사항 반영]` | 리뷰 §9 |
| 27 | `meta_signal_snapshot_context`에 `is_current`/`released_at` 추가 | `[DE 자체 판단]` | §0.4-2 |
| 28 | `affected_range_key` 도입안 **철회** (NULL-safe equality로 대체) | `[요청사항 반영]` | 리뷰 §3 |

### 0.3 v6.0 내부 불일치와 이번 판정

> 여기에 적힌 것은 “v6.0이 틀렸다”가 아니라, **본문과 추가사항 블록이 서로 다른 이름/구조를 말하고 있어 구현 시 반드시 하나로 골라야 하는 지점**이다. 판정 근거를 남겨두어 나중에 되돌릴 수 있게 한다.
> 

| # | 불일치 지점 | v6.0의 두 진술 | v6.2 판정 | 구분 |
| --- | --- | --- | --- | --- |
| A | Advisory 테이블 물리명 | 본문 `silver_advisory_ghsa` / CVSS 추가사항 `silver_ghsa_advisory` | **`silver_advisory_ghsa`로 통일**. 이미 구현·배포된 이름이고, 형제 테이블(`silver_advisory_ghsa_affected`)과 접두 규칙이 같다. CVSS 테이블은 실제 코드(migration 0006)가 `silver_ghsa_cvss`로 이미 배포돼 있어 접두 규칙 예외로 그대로 확정한다(§0.3-A' 참고) | `[DE 자체 판단]` |
| B | Silver 물리 테이블 수 | §0.2 “7개” / §3.3 추가사항에서 CVSS 테이블 1개 신설 | **8개**. CVSS 테이블은 Advisory의 부속이지만 물리 테이블이 맞다 | `[DE 자체 판단]` |
| C | Snapshot Context Notebook 번호 | `20_resolve_signal_snapshot_context` / DS View 빌더는 `14_build_ds_signal_views` | 실행 순서는 resolve → validate인데 번호가 역전. **`14_resolve_signal_snapshot_context`, `15_validate_ds_signal_view`로 재정렬**. CVSS는 `02a_build_ghsa_cvss`. 폐기된 06 번호는 재사용하지 않는다 | `[요청사항 반영]` |
| D | Context 테이블 Grain 키 | 첫 추가사항 `signal_run_id` / 두 번째 추가사항 “→ `run_id`로 변경” | **두 번째(나중) 판단 채택 — `run_id` 1행**. `signal_snapshot_date`/`policy_version`/`schema_version`/`silver_built_at` 제거, `status`→`context_status`, `created_at`→`resolved_at` | v6.0 명시 |
| E | affected SCD2 business key | 한쪽은 `ghsa_id + ecosystem + package_name + affected_range` / 다른 쪽은 `ghsa_id + package_key + affected_range` | **`ghsa_id + package_key + affected_range`로 통일.** `affected_range`가 nullable이므로 MERGE 조건에 **NULL-safe equality `<=>`를 반드시 사용**한다. Range 없는 GHSA를 Reject하지 않는다(데이터 손실) | `[요청사항 반영]` |
| F | 실행 계보 컬럼명 | 본문 `de_batch_id` / EPSS 추가사항 `batch_id`로 v6.0~v6.2 초안까지는 갈렸었고, DS 쪽 `batch_id`(rereview 결과 묶음 식별자)와 이름이 겹치지 않게 `de_batch_id`로 분리하자는 판정이 v6.2 초안의 결론이었다 | **실제 구현·배포 코드 기준으로 재확정 — `batch_id`로 통일한다.** `de_batch_id`는 물리 코드 어디에도 없고, DE Job 내부 lineage(`silver.meta_batch_run.batch_id` 등)와 Gold `gold_rereview_batch.batch_id`(DS 쪽 개념)가 이름은 같지만 서로 다른 테이블의 서로 다른 컬럼이라 실제로는 충돌하지 않는다. 이름 분리가 필요하다고 판단했던 전제 자체가 구현 단계에서 기각됐다 | `[코드 기준 재판정]` |
| G | `active_cve_set` 최초 발견 컬럼 | `discovered_by_batch_id`(v6.0) vs `discovered_by_de_batch_id`(v6.2 초안, DE 값임을 이름에서 드러내자는 제안) | **`discovered_by_batch_id`로 확정**(migration 0003 실제 컬럼명과 일치). F항목이 기각됐으므로 `de_` 접두사도 함께 기각한다 | `[코드 기준 재판정]` |
| H | scope에서 빠진 CVE | MERGE로 first/last seen 보존 = 행이 영원히 남음 / Grain은 “현재 상태” | 삭제하면 `first_seen_in_scope`가 사라진다. **`is_active` boolean + `deactivated_at` 추가**, downstream 필터는 `is_active = true`. 안 고치면 Silver EPSS scope가 단조 증가한다 | `[요청사항 반영]` |
| I | Advisory CVSS 컬럼 | 본문에 `cvss_version`까지만 / 추가사항은 `cvss_selected_from` 권장 | **`cvss_selected_from` 포함**. 대표값 변경 원인 추적에 필요 | v6.0 추가사항 채택 |
| J | KEV CORE_FIELD | 이전 정의(`cve_id`,`date_added`,`due_date`,`known_ransomware_use`,`kev_listed`) / v6.0 “due_date, known_ransomware_use” | **v6.0 정의 채택(2개)**. 단 `date_added` 변경 시 처리는 §13 미결로 남긴다 | v6.0 명시 |
| K | `kev_listed` 컬럼 | v6.0 §3.8 컬럼 목록에 없음 / DS View에는 `kev_listed_current` 존재 | 물리 컬럼은 **두지 않는다**(항상 True인 상수). DS View에서 **as-of 유효행 존재 여부로 파생** | v6.0 명시 |
| L | `signal_snapshot_date`의 출처 | View 필드에는 있음 / Context 테이블에서는 제거 | **`meta_run.as_of`의 date 캐스팅**이 Source of Truth. View는 이를 투영만 한다 | v6.0 명시 |

### 0.4 남은 판정

**(1) CVSS 테이블 물리명 — 코드 기준으로 확정 완료**

이 문서의 초안은 `silver_advisory_ghsa_cvss`(형제 테이블과 접두 규칙 일치)와 `silver_ghsa_cvss`(더 짧음) 중 미확정이었다. 실제 migration 0006이 이미 **`silver_ghsa_cvss`로 물리 생성돼 배포까지 끝난 상태**라 더 이상 선택지가 아니다 — 이 문서 전체를 `silver_ghsa_cvss` 기준으로 통일한다.

**(2) DS View의 release 메커니즘** `[DE 자체 판단]`

View DDL을 Migration이 소유하게 되면(리뷰 §10), Runtime은 “새 Context를 어떻게 DS에 공개하는가”라는 문제가 생긴다. View 정의를 매번 다시 쓸 수 없기 때문이다. 해결책으로 `meta_signal_snapshot_context`에 **`is_current` / `released_at`을 추가**하고, View는 `is_current = true`인 Context 1행과 조인하도록 고정한다. Runtime은 검증 후 **flag를 뒤집는 것만으로 원자적으로 release**한다.

```
CREATE VIEW (Migration, 1회)  →  ... JOIN meta_signal_snapshot_context c ON c.is_current = true
Runtime release (매 실행)      →  UPDATE ... SET is_current = false;  UPDATE 이번 run SET is_current = true
```

`is_current = true`인 행이 **동시에 2개 이상이면 Fatal**이다(§8.4 검사 대상). 이 방식이 마음에 들지 않으면 대안은 “View가 released Context 전체를 노출하고 DS가 `run_id`로 필터”인데, 행이 Run 수만큼 누적되는 단점이 있다.

---

# 1. 최종 결론

## 1.1 계층별 역할

| 계층 | 책임 주체 | 핵심 책임 | 하지 않는 일 |
| --- | --- | --- | --- |
| Bronze | 수집 담당·DE | GHSA·EPSS·KEV 원본과 수집 메타데이터를 불변 보존 | 정규화, 필터링, 위험 판정 |
| Silver | DE | 원천 정제, 식별자 통합, 이력·Snapshot, DS 입력 신호 제공 | Candidate·점수·설명 생성 |
| DS | DS | Trigger, 점수, 우선순위, Candidate, Evidence 생성 | Fabric 적재·Web 동기화 |
| Gold | DE | DS 결과 원형 저장, 계약 검증, CVE↔GHSA 관계(0/1) 명시 | DS 판정 재계산 |
| Publish | DE | 완료 결과만 안정적인 View로 공개 | 화면 요청마다 업무 로직 계산 |
| Web | Web | View를 Backend DB로 동기화하고 Alert와 연결 | Silver 직접 조인, DS 규칙 재실행 |

**이 표가 실제로 의미하는 것**: Gold는 “계산 계층”이 아니라 **수신·검증·공개 계층**이다. Gold Notebook에서 `epss_score`를 다시 읽어 점수를 매기는 코드가 등장한다면 그것은 설계 위반이다. 
Gold가 Silver를 읽는 유일한 경우는 **Candidate의 GHSA에 연결된 CVE 유무(0개/1개)를 매핑 테이블로 고정하는 것**이다. 이는 관계를 고정하는 작업이지 판정이 아니다.

## 1.2 최종 개체 수

| 구분 | 최종 개체 | 수 |
| --- | --- | --- |
| Bronze 데이터 계열 | GHSA Raw, EPSS Raw, KEV Event | 3 |
| Silver **업무** 물리 테이블 | §4.1 참조 (v6.0 7개 + CVSS 1개) | **8** |
| DS 입력 View | `silver_ds_vulnerability_signal_snapshot` | 1 |
| Gold 업무 물리 테이블 | `gold_rereview_*` 3종 + 매핑 1  | 4 |
| Web Publish View | `publish_*` 4종 | 4 |
| 운영·제어 테이블 | `meta_run`, `meta_batch_run`, `meta_job_run`, `meta_watermark`, `meta_dq_metric`, `meta_source_snapshot`, `meta_signal_snapshot_context`, `_schema_migrations` | 8 |

## 1.3 제거·폐기 판단

| 기존 개체 | 최종 판단 | 이유 | 실행 시점 |
| --- | --- | --- | --- |
| `silver_package` | 제거 | `ecosystem`/`package_name`/`package_key`가 affected에 이미 존재, 독립 패키지 차원 요구 없음 | **Migration 0013 (legacy cleanup; 0014가 ID 분리를 후속 적용)** — 코드 참조 제거 → Pipeline 제거 → 1 운영주기 관찰 → DROP |
| `06_build_package.ipynb` | 폐기 | 출력이 사라짐 | 즉시 (Pipeline 액티비티부터 제거) |
| `gold_vuln_package` | 조건부 폐기 | DS·Web 현재 계약에 없음 | Phase 4 |
| `gold_vuln_daily` | 조건부 폐기 | DS가 Silver 신호를 직접 사용 | Phase 4 |
| `publish_vulnerability_package` | 조건부 폐기 | 현재 재검토 계약에 없음 | Phase 4 |
| `publish_risk_current` | 폐기 권장 | DS Candidate가 최종 위험 결과 제공 | Phase 4 |
| `publish_epss_trend_30d` | 조건부 폐기 | Web 추이 화면 없으면 불필요 | Phase 4 |
| `publish_risk_events` | 폐기 | Trigger·Evidence 생성 주체가 DS로 확정 | Phase 4 |
| 기존 `gold_circuit_breaker_check` | 그대로는 폐기 | `silver_epss` ↔︎ `gold_vuln_daily` 건수 대조가 성립하지 않음 | Phase 4, 두 Gate로 대체 |

> [!NOTE]
조건부 폐기는 **스케줄 중단 → 한 운영 주기 관찰 → Migration으로 물리 삭제** 순서를 지킨다. 코드를 먼저 지우면 다른 소비자가 있었는지 확인할 방법이 사라진다.
> 

## 1.4 현재 구현 상태와 v6 목표

| 영역 | 현재 확인 상태 | v6 목표 |
| --- | --- | --- |
| Lakehouse | schema-enabled 개발 Lakehouse, bronze/silver/gold schema, Migration 0001~0003 적용 | 동일 기반에 0004~0012 적용 (0013은 Phase 4) |
| Bronze | GHSA·EPSS 파일, KEV Event landing 구조 존재 | 형식 유지 + 완료 manifest·Source Gate 명확화 |
| Silver 코드 | 14개 Notebook 코드·배포 이력 존재 | 06 폐기, affected/alias/KEV 이력 보강, CVSS·DS View·Context 추가 |
| Silver 실행 | 신규 Lakehouse 기준 일부 실행 검증 미완 | 8개 테이블 + release gate E2E 검증 |
| 구형 Gold | `gold_vuln_*`, Publish 계산 Notebook 존재/초안 | 소비자 확인 후 필수 경로 제외·단계 폐기 |
| 신규 Gold | 설계 확정, 구현 전 | 5 테이블 + 5 View + contract gate |
| Pipeline | Notebook 코드만 존재, 오케스트레이션 미완 | §9 순서·실패 정책으로 Fabric Pipeline 구성 |

**“현재”는 문서 기준 상태다.** 실제 Repository/Workspace 전환 전에 파일명·배포 대상·참조 View를 다시 inventory한다.

---

# 2. 전체 아키텍처

```mermaid
flowchart TD
    B["Bronze: GHSA·EPSS·KEV 원본"] --> S["Silver: 정제·통합·이력"]
    S --> C["meta_signal_snapshot_context: 비교 기준 고정"]
    C --> I["DS 입력 View"]
    I --> D["DS: Trigger·점수·설명"]
    D --> G["Gold: Batch·Candidate·Evidence"]
    S --> X["Gold: GHSA 매핑"]
    G --> P["Web Publish Views"]
    G --> X
    X --> P
    P --> W["Web Backend DB"]
```

## 2.1 단일 소비 경로

CVE 유무와 무관하게 모든 GHSA는 동일한 경로를 거친다. CVE가 없는 GHSA도 DS 입력 View에 포함되어 DS가 직접 평가한다 — Gold가 별도로 처리하지 않는다.

```
silver_advisory_ghsa (전체, CVE 유무 무관)
→ silver_ds_vulnerability_signal_snapshot
→ DS 평가 (CVE 없어도 평가 대상)
→ gold_rereview_batch / candidate / evidence  (cve_id는 nullable)
→ gold_rereview_candidate_ghsa_map  (CVE 있으면 1행, 없으면 0행)
→ publish_rereview_*  → Web 재검토 후보
```

## 2.2 식별자 구분

| 식별자 | 발급 주체 | 의미 | 재처리 원칙 |
| --- | --- | --- | --- |
| `run_id` | DE Signal Release | Release 이후 DS·Gold·Web이 공유하는 논리 실행 | Release 전 기술 재시도는 유지, released 재평가는 신규 발급 |
| `batch_id` | DE/DS 각 Job | 하나의 Job 실행 범위 또는 DS 후보 결과 묶음 | 같은 Job Activity retry는 유지, 새 Job/replay는 신규 발급 |
| `candidate_id` | DS | 후보 선정 사건 | 내용 비교로 동일성을 추론하지 않음 |
| `evidence_id` | DS | Candidate를 뒷받침하는 개별 근거 | Batch 안에서 안정적으로 유지 |

물리 구현에서 DE 컬럼은 **항상 `batch_id`**를 쓴다. Silver 기존 테이블의 `batch_id`는 **Migration 0007**에서 개명한다(§14 Phase 1). 0004~0006이 추가하는 신규 컬럼은 처음부터 `batch_id`로 만들고, 0007에서 기존 컬럼만 맞춘다.

---

# 3. Bronze 설계

Bronze는 세 소스 모두 **증분(incremental)** 이다. 매 실행마다 전량을 다시 받지 않는다 — GHSA는 최초 `full_snapshot` 이후 watermark 증분, EPSS는 스냅샷 날짜 단위 신규 파일, KEV는 변경 감지 시에만 이벤트 파일.

## 3.1 공통 원칙

- 원본 payload를 가능한 한 그대로 저장한다.
- 파일명·수집시각·원천 URL·checksum·레코드 수·schema version을 함께 보존한다.
- Bronze에서는 CVE 필터, 타입 강제 변환, 배열 전개, 중복 제거, 위험 판정을 **하지 않는다**.
- 동일 파일 재수집은 checksum으로 탐지하되 기존 원본을 파괴하지 않는다.
- 원본 파일과 메타파일을 **함께** 성공시킨 뒤에만 watermark를 갱신한다.

## 3.2 GHSA Bronze

### 저장 개체

| 개체 | 형식 | Grain | 파일명 규칙 |
| --- | --- | --- | --- |
| `_watermark.json` | JSON | source당 1개(덮어쓰기) | 고정명 |
| `ghsa_{batch_ts}_meta.json` | JSON | 수집 batch당 1개 | `{batch_ts}` = 배치 실행 UTC `YYYYMMDDTHHMMSSZ` |
| `ghsa_{batch_ts}.jsonl` | JSONL | Advisory 1건당 1행 | 동일 `{batch_ts}` |

`{batch_ts}`는 이 배치가 커버하는 `watermark_end`와 연결된다. 즉 파일명만 봐도 “언제까지의 변경분인가”를 알 수 있다.

### `_watermark.json`

```json
{
  "source": "ghsa",
  "last_successful_watermark": "2026-08-20T03:08:14Z", // 다음 회차 시작점
  "updated_at": "2026-08-20T03:13:57Z"
}
```

배치마다 새로 생기지 않고 **이 파일 하나가 계속 갱신**된다. 따라서 이 파일은 “이력”이 아니라 “현재 상태”이며, 과거 재현이 필요하면 각 batch의 `_meta.json`의 `watermark_start/end`를 본다.

### `ghsa_{batch_ts}_meta.json`

| 필드 | 의미 |
| --- | --- |
| `source` | `"ghsa"` |
| `batch_id` | `ghsa_{batch_ts}` |
| `fetched_at` | 수집 완료 시각(ISO8601, UTC) |
| `file_name` / `format` | 대응 jsonl 파일명 / `"jsonl"` |
| `record_count` | advisory 행 수 |
| `checksum` | `sha256:...` |
| `schema_version` | `"bronze-v1"` |
| `source_url` | `https://api.github.com/advisories` |
| `page_count` | 페이지네이션 수 |
| `collection_mode` | `full_snapshot`(최초) 또는 증분 모드 |
| `watermark_start` / `watermark_end` | 이번 배치가 커버하는 구간 |

### Raw 한 행의 주요 필드

- 식별: `ghsa_id`, `cve_id`, `url`, `html_url`, `identifiers`
- 설명: `summary`, `description`, `type`, `severity`
- 출처: `repository_advisory_url`, `source_code_location`, `references`
- 시간: `published_at`, `updated_at`, `github_reviewed_at`, `nvd_published_at`, `withdrawn_at`
- 상세: `vulnerabilities`(패키지·버전범위·패치), `cvss_severities`(v3/v4), `cvss`, `cwes`
- 기여자: `credits`

> `vulnerabilities`, `identifiers`, `cvss_severities` 같은 구조체·배열은 Bronze에서 **문자열화하거나 전개하지 않는다.** 전개는 Silver `04`/`05`의 책임이고, CVSS 버전 분해는 `03`의 책임이다.
> 

## 3.3 EPSS Bronze

### 저장 개체

| 개체 | 형식 | Grain | 파일명 규칙 |
| --- | --- | --- | --- |
| `epss_{snapshot_date}_{fetched_at}_meta.json` | JSON | 스냅샷 수집당 1개 | — |
| `epss_{snapshot_date}_{fetched_at}.csv.gz` | CSV.gz | CVE×score_date당 1행 | `{snapshot_date}`=`YYYY-MM-DD`, `{fetched_at}`=`YYYYMMDDTHHMMSSZ` |

파일명 자체가 **“어떤 날짜의 점수를 언제 가져왔는지”**를 동시에 담는다. 같은 `snapshot_date`를 두 번 수집하면 `fetched_at`이 달라 파일이 덮이지 않는다.

### csv.gz 내부 구조

1. 1행: 메타 주석 — `#model_version:v2025.03.14`, `score_date:2025-03-21T12:55:00Z`
2. 2행: 헤더 — `cve, epss, percentile`
3. 3행~: 데이터

`model_version`과 `score_date`는 **헤더 주석에서만** 얻을 수 있다. `08_validate_epss`가 이 두 값을 반드시 파싱해야 하며, 요청한 `snapshot_date`와 실제 `score_date`가 다르면 Fatal이다.

### meta.json

`source`, `source_url`, `batch_id`(`epss_{fetched_at}`), `fetched_at`, `snapshot_date`, `file_name`, `format`, `record_count`, `checksum`, `schema_version`.

> EPSS는 **전량(약 27만~28만 CVE)** 을 저장한다. 현재 `active_cve_set`에 없는 CVE도 미래에 GHSA가 붙으면 Historical Backfill 대상이 되므로 Bronze에서 걸러내면 안 된다.
> 

## 3.4 KEV Bronze

### 저장 개체

| 개체 | 형식 | 생성 시점 |
| --- | --- | --- |
| `_heartbeat.json` | JSON | **매 실행마다** 덮어쓰기 |
| `{detected_at}_{commit_sha_7}.json` | JSON(배열) | **원본에 실제 변경이 감지된 때만** |

파일명의 `{detected_at}`은 콜론 등 특수문자를 하이픈으로 치환한 형태다(예: `2026-08-19T17-30-00.021744+00-00_190d479.json`).

### `_heartbeat.json`

```json
{
  "last_run_at": "2026-08-20T02:20:00+00:00",
  "had_new_commit": false,
  "status": "ok"
}
```

이 파일이 중요한 이유: **이벤트 파일이 없는 것과 수집이 죽은 것을 구분하는 유일한 신호**다. KEV freshness 판정은 이벤트 파일이 아니라 heartbeat를 본다.

### 이벤트 파일

이벤트 객체의 배열. 각 객체:

| 필드 | 의미 |
| --- | --- |
| `event_type` | `kev_added` / `kev_updated` / `kev_removed_confirmed` |
| `cve_id`, `catalog_version`, `detected_at`, `source_commit_sha` | 이벤트 식별·계보 |
| `data` | CISA KEV 원문 레코드(`cveID`, `vendorProject`, `product`, `vulnerabilityName`, `dateAdded`, `dueDate`, `shortDescription`, `requiredAction`, `knownRansomwareCampaignUse`, `notes`, `cwes`) |

> **diff는 외부 Function이 만든다.** Fabric은 이벤트를 멱등 소비할 뿐 전체 카탈로그를 다시 diff하지 않는다. `detected_at`(Watchback 관찰시각)과 `dateAdded`(CISA 업무 날짜)는 서로 대체할 수 없다.
> 

## 3.5 Bronze 완료 조건 (Source Gate)

| 검사 | 차단 조건 |
| --- | --- |
| 파일 존재·읽기 | 원본 또는 메타파일 누락 |
| checksum | 실제 checksum과 메타 불일치 |
| record count | 파싱한 최상위 행 수와 메타 count 불일치 |
| 필수 envelope | source·수집시각·파일 식별정보 누락 |
| 중복 | 같은 `source+checksum`을 새 정상 batch로 중복 처리 |

**Bronze 완료 전에는 Silver Notebook을 시작하지 않는다.**

---

# 4. Silver 설계

silver
├── silver_advisory_ghsa
├── silver_ghsa_cvss
├── silver_advisory_ghsa_affected
├── silver_vuln_alias
├── active_cve_set
├── silver_epss
├── silver_epss_distribution
├── silver_kev
└── silver_ds_vulnerability_signal_snapshot  [View]

staging
├── ghsa_normalized
├── epss_valid
└── kev_valid

quarantine
└── rejected_record

ops
├── run_history
├── dq_check
├── watermark
├── source_snapshot
├── signal_snapshot_context
└── _schema_migrations

## 4.0 Silver가 하는 일

Bronze는 소스마다 형식이 다른 원본을 그대로 보존한 상태다. Silver는 이를 (1) 하나의 규칙으로 정규화하고, (2) 소스 간에 연결(GHSA↔︎CVE)하고, (3) **시간에 따른 변화를 이력으로 보존**한다.

(3)이 v6의 핵심이다. DS는 “지금 위험한가”가 아니라 **“D-30 대비 무엇이 달라졌는가”**를 판정하므로, 과거 상태를 조회할 수 없는 테이블은 DS 입력을 만들 수 없다. v5.3에서 `silver_advisory_ghsa_affected`에 `valid_from/valid_to`가 없었던 것이 `PATCH_NEW`를 재현하지 못한 직접 원인이었다.

```
GHSA Raw ─ validate → normalize ─┬→ silver_advisory_ghsa        (SCD2)
                                 ├→ silver_ghsa_cvss   (SCD2, 버전별)
                                 ├→ silver_advisory_ghsa_affected (SCD2)
                                 └→ silver_vuln_alias           (SCD2)
                                              │
                                              ▼
                                      active_cve_set (현재 상태)
                                              │
                          ┌───────────────────┴───────────────────┐
EPSS Raw ─ validate ──────┴→ silver_epss (일별)      silver_epss_distribution (일별 전량)
KEV Event ─ validate ─────→ silver_kev (Event→SCD2)
                                              │
                          meta_source_snapshot / meta_signal_snapshot_context
                                              │
                                              ▼
                          silver_ds_vulnerability_signal_snapshot (View)
```

## 4.1 최종 물리 테이블 8개

| # | 테이블 | Grain (한 행의 의미) | 저장 모델 | 목적 |
| --- | --- | --- | --- | --- |
| 1 | `silver_advisory_ghsa` | 이 GHSA가 이 기간 동안 가졌던 내용 | SCD2 | Advisory 마스터 |
| 2 | `silver_ghsa_cvss` | 이 GHSA에 대해 관측된 이 CVSS 버전의 값 | SCD2 | CVSS 버전별 무손실 보존 |
| 3 | `silver_advisory_ghsa_affected` | 이 GHSA×패키지×범위가 이 기간 동안 가졌던 패치 상태 | SCD2 | 영향범위·패치 이력 |
| 4 | `silver_vuln_alias` | 이 GHSA↔︎식별자 매핑이 이 기간 동안 유효했음 | SCD2 | GHSA↔︎CVE Crosswalk |
| 5 | `active_cve_set` | 이 CVE가 현재 추적 대상인지와 편입 이력 | Current state | EPSS/DS 대상 필터 |
| 6 | `silver_epss` | 이 CVE의 이 날짜 EPSS 값 | Daily snapshot | 위험 시계열 |
| 7 | `silver_epss_distribution` | 이 날짜 전체 EPSS 분포 | Daily aggregate | Systemic 변동·수집 이상 탐지 |
| 8 | `silver_kev` | 이 CVE의 KEV 상태가 이 기간 동안 유지됐음 | Event→SCD2 | KEV 등재·해제 이력 |

`silver_package`는 존재하지 않는다. 패키지 식별·표준화 값은 `silver_advisory_ghsa_affected`가 소유한다.

### SCD2 공통 규약 (4개 테이블 전부 동일)

| 항목 | 규칙 |
| --- | --- |
| 현재 행 | `valid_to IS NULL` |
| 변경 판정 | `record_hash` 비교. 같으면 no-op, 다르면 close + insert |
| close | 기존 현재 행의 `valid_to = 새 행의 valid_from` (틈·겹침 없음) |
| `valid_from` 우선순위 | `updated_at` → `published_at` → `ingested_at`(=실행시각) |
| 동일 business key 현재 행 | **최대 1개** (위반 시 Fatal) |
| hash 범위 | 업무 컬럼만. `run_id`/`batch_id`/`ingested_at`은 제외 |

> **hash에 실행 메타를 넣으면 매 실행마다 새 버전이 생긴다.** 이건 SCD2에서 가장 흔한 사고이므로 `00_silver_common`의 `build_record_hash(cols)` 헬퍼로만 생성하고 Notebook에서 직접 조립하지 않는다.
> 

---

## 4.2 `silver_advisory_ghsa` — Advisory 마스터

**한 행 = “이 GHSA가 `valid_from`~`valid_to` 동안 가졌던 내용”.**

| 컬럼 | 타입 | 필수 | Raw 후보 / 생성 원천 | 처리 방식 |
| --- | --- | --- | --- | --- |
| `ghsa_id` | string | yes | `ghsa_id` 또는 `id` | 존재하는 값 선택 + `strip().upper()` |
| `summary` | string | no | `summary` | Raw 그대로 |
| `description` | string | no | `description` | Raw 그대로(Markdown 유지) |
| `severity` | string | no | `severity` | `lower()` 정규화, enum 검증(`low/medium/high/critical`) |
| `published_at` | timestamp | no | `published_at` | UTC 변환 |
| `updated_at` | timestamp | no | `updated_at` | UTC 변환 |
| `withdrawn_at` | timestamp | no | `withdrawn_at` | UTC 변환. NULL이면 미철회 |
| `html_url` | string | no | `html_url` → `url` | fallback |
| `cwe_ids` | array<string> | yes | `cwes[].cwe_id` | 배열에서 ID만 추출, 없으면 `[]` |
| `cvss_score` | double | no | `silver_ghsa_cvss` 대표값 선택 결과 | §4.3 정책 |
| `cvss_version` | string | no | 동일 | 대표값으로 선택된 버전 |
| `cvss_vector` | string | no | 동일 | 대표값 vector |
| `cvss_selected_from` | string | no | 동일 | 대표값을 읽은 Raw 경로 |
| `dq_flags` | array<string> | yes | 결측 검사 | `MISSING_CVSS`, `MISSING_DESCRIPTION`, `MISSING_CWE` |
| `valid_from` / `valid_to` | timestamp | yes / no | §4.1 규약 | 이력 경계 |
| `source` | string | yes | — | `"ghsa"` 고정 |
| `run_id`, `batch_id`, `ingested_at` | mixed | yes | 실행 정보 | 계보 |
| `record_hash` | string | yes | 업무 컬럼 | 변경 감지 |

**hash 대상**: `summary`, `description`, `severity`, `published_at`, `updated_at`, `withdrawn_at`, `html_url`, `cwe_ids`, `cvss_score`, `cvss_version`, `cvss_vector`.

> Gold/DS가 “이전 CVSS → 현재 CVSS”를 근거로 쓰려면 `valid_from <= 기준시각 < coalesce(valid_to, '9999-12-31')` 조건의 as-of join이 필요하다. 이 조건식은 `00_silver_common.as_of(df, ts)` 헬퍼로 통일한다.
> 

---

## 4.3 `silver_ghsa_cvss` — CVSS 버전별 보존 `[요청사항 반영]`

### 왜 필요한가

GitHub Raw는 한 GHSA에 CVSS가 하나라고 보장하지 않는다. `cvss_severities` 아래에 `cvss_v3`와 `cvss_v4`가 동시에 존재할 수 있다.

```json
"cvss_severities": {
  "cvss_v3": { "vector_string": "CVSS:3.1/...", "score": 6.5 },
  "cvss_v4": { "vector_string": null, "score": 0.0 }
}
```

`cvss_score` 하나에 순차 fallback으로 밀어넣으면 (1) 한 버전 정보가 소실되고, (2) 어느 경로 값인지 추적 불가하고, (3) 새 버전이 추가될 때마다 스키마를 바꿔야 하고, (4) **대표값 변화가 실제 점수 변화인지 새 버전 추가 때문인지 구분 불가**하며, (5) `score=0.0 / vector=null` 같은 미평가 값을 정상값으로 오인한다.

→ **“전체 버전 보존”과 “대표값 선택”을 분리한다.**

### Grain

```
GHSA × CVSS Version × Version History
(현재 활성 행 기준으로는 GHSA × CVSS Version)
```

한 GHSA에 v3.1과 v4.0이 모두 있으면 **두 행**이 생긴다.

| 컬럼 | 타입 | 필수 | 의미 / 처리 방식 |
| --- | --- | --- | --- |
| `ghsa_id` | string | yes | 대상 Advisory |
| `cvss_version` | string | yes | **vector prefix에서 파싱**한 정규화 버전(`3.0`/`3.1`/`4.0`) |
| `score` | double | no | 해당 버전 점수 |
| `vector_string` | string | no | 해당 버전 vector |
| `source_path` | string | yes | Raw에서 실제로 읽은 경로 |
| `is_valid` | boolean | yes | 대표값 후보 자격 — `score IS NOT NULL AND vector_string IS NOT NULL` |
| `valid_from` / `valid_to` | timestamp | yes / no | SCD2 이력 |
| `source`, `run_id`, `batch_id`, `ingested_at`, `record_hash` | mixed | yes | 계보·변경 감지 |

예시:

| ghsa_id | cvss_version | score | vector_string | source_path | is_valid |
| --- | --- | --- | --- | --- | --- |
| GHSA-xxx | 3.1 | 6.5 | `CVSS:3.1/...` | `cvss_severities.cvss_v3` | true |
| GHSA-xxx | 4.0 | 0.0 | NULL | `cvss_severities.cvss_v4` | false |

### 대표값 선택 정책

```
1순위: is_valid = true 인 CVSS v3.1
  ↓ 없으면
2순위: 사전 정의된 fallback 버전 (현재: 3.0 → 4.0)
  ↓ 없으면
3순위: legacy CVSS field (`cvss.score` / `cvss_score` / `cvssScore`)
  ↓ 없으면
NULL
```

**핵심**: v3.1이 존재하면 v4.0 점수가 더 높아도 v3.1을 쓴다. `MAX(score)`가 아니라 **버전 우선순위 정책**이다.

| CVSS Version | Score | → `silver_advisory_ghsa` |
| --- | --- | --- |
| v3.1 | 6.5 | `cvss_score=6.5`, `cvss_version=3.1`, `cvss_vector=CVSS:3.1/...`, `cvss_selected_from=cvss_severities.cvss_v3` |
| v4.0 | 8.2 | (보존만, 대표값 아님) |

### 구현 시 반드시 지킬 6가지

1. **`score IS NOT NULL`만으로 유효 판정하지 않는다.** `score=0.0, vector=null`이 실제로 들어온다. 단, `score=0.0` 자체를 일괄 결측 처리해서도 안 된다(규격상 0.0이 존재 가능). vector 존재 여부와 함께 판단한다.
2. **Raw 경로를 하나로 고정하지 않는다.** 후보 경로: `cvss_severities.cvss_v3`, `cvss_severities.cvss_v4`, `cvss`, `cvss_v3`, `cvss_score`, `cvssScore`. 이 경로 목록은 Silver 계약이 아니라 **Raw Extractor의 책임**이다.
3. **key 이름으로 버전을 하드코딩하지 않는다.** `cvss_v3` 안에 v3.0이 올 수 있다. `CVSS:3.0/` → `3.0`처럼 vector prefix에서 파싱한다.
4. **추출과 대표값 결정을 같은 로직에 섞지 않는다.** Step1 후보 추출 → Step2 Normalize → Step3 cvss 테이블 저장 → Step4 유효성 판정 → Step5 우선순위 적용 → Step6 Advisory 대표값 생성.
5. **대표값이 바뀌었다고 위험도가 변했다고 판정하지 않는다.** 최소 네 가지를 구분해야 한다 — 기존 버전 점수 변경 / 새 버전 추가 / 기존 버전 삭제 / 대표 버전 변경.
6. **최종 Silver에 배열 컬럼으로 저장하지 않는다.** Notebook 내부 중간 표현으로만 배열/Struct를 쓰고, 저장은 행으로 펼친다. DS/Web이 `explode` 없이 버전별 조회·비교·집계할 수 있어야 한다.

---

## 4.4 `silver_advisory_ghsa_affected` — 영향범위·패치 이력

**행 생성 규칙: 1 GHSA × N개 영향 패키지·범위 = N행.**

| 컬럼 | 타입 | 필수 | Raw 후보 / 생성 원천 | 처리 방식 |
| --- | --- | --- | --- | --- |
| `ghsa_id` | string | yes | `ghsa_id` 또는 `id` | 상위 Advisory |
| `ecosystem` | string | yes | `vulnerabilities[].package.ecosystem` | `lower()` |
| `package_name` | string | yes | `vulnerabilities[].package.name` | Raw 보존(대소문자 유지) |
| `package_key` | string | yes | 생성 | `lower(ecosystem) + ':' + lower(package_name)` |
| `affected_range` | string | no | `vulnerable_version_range` | Raw 그대로. **nullable이지만 Business Key에 포함** → §아래 NULL 처리 |
| `first_patched_version` | string | no | `first_patched_version` | 객체면 `identifier`만 추출 |
| `patched_versions` | array<string> | yes | 동일 | 표준화 목록, 없으면 `[]` |
| `dq_flags` | array<string> | yes | 존재 검사 | `MISSING_PACKAGE_INFO`, `MISSING_VERSION_RANGE`, `NO_PATCH_AVAILABLE` |
| `valid_from` / `valid_to` | timestamp | yes / no | §4.1 규약 | 이력 경계 |
| `source`, `run_id`, `batch_id`, `ingested_at`, `record_hash` | mixed | yes | — | 계보·변경 감지 |

**Business Key**: `ghsa_id + package_key + affected_range`**SCD2 Physical Grain**: `ghsa_id + package_key + affected_range + valid_from`**hash 대상**: `first_patched_version`, `patched_versions`, `dq_flags`

### 계약에서 제거한 두 컬럼 `[요청사항 반영]`

| 컬럼 | 제거 이유 |
| --- | --- |
| `range_idx` | `vulnerabilities[]` 배열 위치일 뿐이다. Raw 배열 순서가 바뀌면 내용이 같아도 값이 바뀌어 lineage로서도 신뢰할 수 없다. **flatten 과정의 내부 임시값**으로만 쓰고 최종 `select()`에서 뺀다 |
| `vulnerable_functions` | 실측상 값이 존재하는 행 **0건**. 항상 `[]`인 컬럼을 계약에 남기면 downstream이 있다고 착각한다 |

```python
# range_idx는 Notebook 내부에서만 사용
df = df.select("*", F.posexplode_outer("vulnerabilities").alias("_vulnerability_idx", "vuln"))
# ... 처리 ...
# 최종 select에서 _vulnerability_idx 제외
```

나중에 `vulnerable_functions`에 실제 값이 들어오기 시작하면 그때 Migration으로 다시 넣는다. **없는 값을 미리 자리만 잡아두지 않는다.**

### `affected_range` NULL 처리 — 반드시 지킬 것

`affected_range`는 nullable인데 Business Key의 일부다. **SQL/Delta MERGE에서 `=`는 NULL을 매칭하지 못하므로**, range가 없는 조합은 매번 “기존 행 없음”으로 판정되어 중복 INSERT가 무한 발생한다.

두 선택지 중 **B를 채택**한다.

| 안 | 내용 | 판정 |
| --- | --- | --- |
| A | `affected_range` 없으면 Reject | ❌ Range 없는 GHSA 자체를 버리는 건 데이터 손실 |
| B | **NULL-safe equality `<=>` 사용** | ✅ 채택 |

```sql
MERGE INTO silver_advisory_ghsa_affected AS t
USING staged AS s
ON  t.ghsa_id        =   s.ghsa_id
AND t.package_key    =   s.package_key
AND t.affected_range <=> s.affected_range    -- ← NULL-safe. '=' 쓰면 안 됨
AND t.valid_to IS NULL
```

`GROUP BY`는 NULL을 하나의 그룹으로 묶으므로 중복 검사 쿼리는 그대로 써도 된다. **위험한 건 MERGE/JOIN 조건뿐이다.** `05_build_affected_range`와 `13_reconcile_silver`의 모든 조인 조건을 검토한다.

### 왜 SCD2가 필수인가

`PATCH_NEW`(“D-30에는 패치 없음 → 지금은 생김”)를 재현하려면 **패치 상태의 과거·현재 두 버전**이 있어야 한다. 현재값만 갱신하는 구조로는 DS가 이 Trigger를 만들 수 없다. `05_build_affected_range`에 변경 감지 → 기존 행 종료 → 신규 행 생성 로직이 반드시 들어간다.

### 사라진 조합의 처리

증분 수집이므로 **“이번 배치에 안 보였다 = 삭제됐다”가 아니다.** 같은 `ghsa_id`가 이번 배치에 재관측된 경우에 한해, 그 GHSA의 현재 행 중 이번 payload에 없는 조합을 close한다. GHSA 자체가 안 왔으면 아무것도 닫지 않는다.

---

## 4.5 `silver_vuln_alias` — GHSA ↔︎ CVE Crosswalk

| 컬럼 | 타입 | 필수 | 생성 방식 |
| --- | --- | --- | --- |
| `canonical_key` | string | yes | `ghsa_id`를 `strip().upper()` |
| `id_type` | string | yes | `"GHSA"`(자기 자신 1행) 또는 `"CVE"`(identifier마다 1행) |
| `id_value` | string | yes | GHSA 행: `ghsa_id` / CVE 행: `identifiers[].value` where `type=="CVE"` |
| `source` | string | yes | `"ghsa"` |
| `valid_from` / `valid_to` | timestamp | yes / no | SCD2 |
| `run_id`, `batch_id`, `ingested_at`, `record_hash` | mixed | yes | 계보 |

**Business key**: `canonical_key + id_type + id_value`**SCD2 Physical Grain**: `canonical_key + id_type + id_value + valid_from`

### SCD2는 “권장”이 아니라 필수다 `[요청사항 반영]`

v6.0은 이 테이블을 “SCD2 권장”으로 적었지만, **v6.2에서 필수로 확정한다.** 이유는 세 곳에서 alias의 과거 상태를 조회하기 때문이다.

| 소비처 | 필요한 것 |
| --- | --- |
| DS 입력 View | 현재 GHSA↔︎CVE **와** 이전 GHSA↔︎CVE |
| `gold_rereview_candidate_ghsa_map` | Candidate의 `signal_snapshot_date` 시점 GHSA↔︎CVE |
| `gold_ghsa_only_advisory` | 특정 시점에 CVE alias가 없었는지 |

`valid_to`가 없으면 이 셋 중 어느 것도 재현할 수 없고, 과거 Batch의 매핑이 Silver 변경에 따라 조용히 달라진다.

### 이 테이블을 유지하는 이유

CVE가 있으면 1:1이라는 도메인 규칙이 확인됐으므로 `cve_id`를 Advisory의 nullable 컬럼 하나로 접는 것도 표현은 가능하다. 그럼에도 별도 테이블을 유지하는 결정적 이유는 **구조적 의존성**이다.

1. `07_build_active_cve_set`이 이 테이블에서 `id_type=='CVE'` 행을 DISTINCT로 뽑는다.
2. `source_ghsa_ids` 역참조 집계가 행 단위 분리 구조에 의존한다.
3. no-CVE 표현이 자연스럽다 — CVE 행이 없으면 no-CVE.
4. `identifiers` 배열은 GHSA/CVE 외 식별자(OSV 등)도 담을 수 있어, 컬럼을 늘리기보다 `id_type` 값만 추가하는 쪽이 유연하다.
5. `gold_ghsa_only_advisory`가 **배열 문자열이 아니라 alias 행 존재 여부**로 anti-join한다.

### 1:1 규칙과 구조의 관계 — 중요

- **도메인 규칙**: 각 GHSA는 CVE를 0개 또는 1개 갖는다(다대다 아님).
- **구조 선택**: `gold_rereview_candidate_ghsa_map`을 별도 테이블로 유지하는 이유는 다대다 대비가 아니라, **Web팀이 CVE 존재 여부(0개/1개)를 nullable 컬럼이 아니라 명시적인 행 존재로 받기를 요청**했기 때문이다. 도메인상 GHSA↔CVE는 항상 1:1 또는 1:0이며, 반대 방향(한 CVE에 여러 GHSA)은 발생하지 않는다.
- **DQ**: “하나의 CVE는 최대 1개 GHSA”를 정책으로 강제하려면 `13_reconcile_silver`에 uniqueness 검사를 **WARN**으로 넣는다. Fatal로 걸면 규칙 위반 데이터가 전체 릴리스를 막는다.

### close 규칙 (증분 주의)

alias도 affected와 동일하다. **이번 배치에 재관측된 GHSA에 한해서만** 사라진 identifier를 close한다. 이 규칙을 어기면 GHSA-only 목록이 폭증한다(§11 경계 시나리오).

---

## 4.6 `active_cve_set` — 추적 대상 CVE 집합

| 컬럼 | 타입 | 필수 | 생성 방식 |
| --- | --- | --- | --- |
| `cve_id` | string | yes | 현재 유효 alias의 `id_type='CVE'` DISTINCT |
| `source_ghsa_ids` | array<string> | yes | 역참조 집계, 정렬 리스트 |
| `is_active` | boolean | yes | 현재 alias에 존재하면 true, 사라졌으면 false |
| `first_seen_in_scope` | timestamp | yes | 최초 편입시각 — **MERGE 시 보존, 갱신 금지** |
| `last_seen_in_scope` | timestamp | yes | 마지막 확인시각 — 매 실행 갱신 |
| `deactivated_at` | timestamp | no | `is_active`가 false로 바뀐 시각 |
| `discovered_by_batch_id` | string | yes | 최초 발견 DE batch — 보존 |
| `run_id`, `batch_id`, `computed_at` | mixed | yes | 계산 계보 |

### 처리 흐름

```
현재 유효 alias(id_type='CVE')
  → CVE DISTINCT + GHSA 역집계
  → 기존 active_cve_set과 MERGE
      · matched      : last_seen_in_scope 갱신, is_active=true, deactivated_at=NULL, source_ghsa_ids 갱신
      · not matched by source (기존에만 있음) : is_active=false, deactivated_at 기록
      · not matched by target (신규)          : insert + first_seen_in_scope/discovered_by 설정
  → 신규 CVE만 new_cve_set staging에 기록
  → JOB_CVE_BACKFILL 트리거
```

### deactivation이 없으면 생기는 일 `[요청사항 반영]`

기존 구현처럼 INSERT/UPDATE만 하고 삭제도 비활성화도 하지 않으면, **“어제는 GHSA↔︎CVE 연결됨 / 오늘 연결 사라짐”인 CVE가 영원히 남는다.** 그 시점부터 이 테이블은 더 이상 Active Set이 아니라 “한 번이라도 본 CVE 전체 목록”이 된다. `silver_epss`의 DAILY scope가 단조 증가하고, 되돌릴 방법이 없다.

따라서 **매 GHSA run마다 `is_active`를 갱신**하고, downstream은 예외 없이 다음을 건다.

```sql
WHERE is_active = true
```

> **행을 물리 삭제하지 않는 이유**: 삭제하면 `first_seen_in_scope`와 `discovered_by_batch_id`가 사라져, CVE가 나갔다 돌아왔을 때 “처음 본 시점”을 잃는다. 비활성화는 이력 보존과 scope 관리를 동시에 만족한다.
> 

> **`new_cve_set`은 별도 Notebook으로 분리하지 않는다.** 같은 테이블을 두 번 읽게 되고, 두 Notebook 사이에 alias가 갱신되면 diff 기준이 어긋난다. `07` 안에서 같은 DataFrame으로 처리한다.
> 

> **재활성화(false → true)는 신규 CVE가 아니다.** `first_seen_in_scope`가 이미 있으므로 `new_cve_set`에 넣지 않는다. 단, 비활성 기간 동안의 EPSS가 비어 있을 수 있으므로 **재활성화 CVE는 별도 BACKFILL 대상**으로 표시한다.
> 

---

## 4.7 `silver_epss` — CVE별 일별 EPSS

### 목적과 저장 정책

EPSS는 매일 전체 스냅샷이 제공되고 값이 날짜에 따라 변한다. **최신값만 유지하지 않고 날짜별로 누적**한다.

```
CVE-2026-1234 | 2026-08-19 | 0.021
CVE-2026-1234 | 2026-08-20 | 0.028
CVE-2026-1234 | 2026-08-21 | 0.031
```

| 컬럼 | 타입 | 필수 | 생성/출처 |
| --- | --- | --- | --- |
| `cve_id` | string | yes | EPSS Bronze `cve` |
| `snapshot_date` | date | yes | CSV 헤더 `#score_date` 또는 경로 |
| `epss_score` | double | yes | `epss` (0~1) |
| `epss_percentile` | double | yes | `percentile` (0~1) |
| `model_version` | string | no | CSV 헤더 `#model_version` |
| `source` | string | yes | `"epss_official"` |
| `dq_flags` | array<string> | yes | `08`에서 생성된 값을 **그대로 전달** |
| `run_id`, `batch_id`, `ingested_at` | mixed | yes | 계보 |

**MERGE KEY = `(cve_id, snapshot_date)`**, partition = `snapshot_date`.

### `epss_current`를 만들지 않는 이유

`current`를 `MAX(snapshot_date)`로 암묵 결정하면, 당일 EPSS 적재 완료 여부에 따라 실제 참조 시점이 달라진다. 같은 DS Run을 나중에 재현했을 때 다른 값이 나온다는 뜻이다. 따라서 **Downstream이 `signal_snapshot_date` / `lookback_snapshot_date`를 명시적으로 지정**한다.

### 결측과 DQ Warning의 구분

| 상황 | 처리 |
| --- | --- |
| `cve_id`/`epss_score`/`epss_percentile` 결측 | `08`에서 **Reject**. `silver_epss`에 적재하지 않음 |
| 값은 있으나 0~1 범위 이탈 | 행을 보존하고 `dq_flags`에 Warning |

```
필수값 결측 → Reject → 적재 X
필수값 존재 → 0~1 범위 검사 ─┬─ 정상 → dq_flags = []
                            └─ 이탈 → dq_flags = [OUT_OF_RANGE] → 적재
```

| Flag | 조건 |
| --- | --- |
| `EPSS_OUT_OF_RANGE` | `epss_score < 0` 또는 `> 1` |
| `PERCENTILE_OUT_OF_RANGE` | `epss_percentile < 0` 또는 `> 1` |

> `EPSS_SPIKE`, `EPSS_RISE_D30` 같은 변화는 **품질 문제가 아니라 위험 신호**다. `dq_flags`에 넣지 않는다. 판정은 DS의 몫이다.
> 

### `08_validate_epss`의 판정 규칙 (전부 명시) `[요청사항 반영]`

| 검사 | 조건 | 처리 등급 |
| --- | --- | --- |
| 헤더 파싱 | `#model_version` / `score_date` 추출 실패 | **Notebook Fatal** |
| Snapshot 일치 | 요청 `snapshot_date` ≠ 실제 `score_date` | **Notebook Fatal** |
| 필수값 NULL | `cve_id` / `epss_score` / `epss_percentile` 중 하나라도 NULL | **Row Reject** |
| CVE 형식 | `CVE-\d{4}-\d{4,}` 불일치 | **Row Reject** |
| EPSS 범위 | `< 0` 또는 `> 1` | Warn — `dq_flags = [EPSS_OUT_OF_RANGE]`, 행은 적재 |
| Percentile 범위 | `< 0` 또는 `> 1` | Warn — `dq_flags = [PERCENTILE_OUT_OF_RANGE]`, 행은 적재 |
| **중복** | `(cve_id, snapshot_date)` 2건 이상 | **Notebook Fatal → EPSS lane release 금지** |

> **중복이 Warning이 아니라 Fatal인 이유**: 같은 CVE·같은 날짜에 값이 두 개면 **그 Snapshot 자체의 의미가 정해지지 않는다.** 어느 쪽을 쓸지 임의로 고르면 D-30 비교 결과가 실행마다 달라진다. 원천 파일이 잘못됐거나 Bronze에서 같은 스냅샷이 두 번 들어온 것이므로, 몇 행을 버리는 게 아니라 **Snapshot 전체 build를 막는 것**이 맞다.
> 

### DQ 책임 분리

```
08_validate_epss  ← DQ 판정의 주 책임
   ├ 필수값 검사 → Reject 분리
   ├ 범위 검사 → dq_flags 생성
   └ (cve_id, snapshot_date) 중복 검사
         ↓ stg_epss_valid (dq_flags 포함)
09_build_silver_epss
   ├ active_cve_set INNER JOIN (is_active=true)
   ├ business key 검사
   └ Delta MERGE
```

`08`이 `validation_flags`를 만들고 `09`가 이를 버린 뒤 같은 조건을 다시 계산하는 구조는 쓰지 않는다. **`08`의 결과를 최종 명칭 `dq_flags`로 전달하고 `09` DAILY 경로는 그대로 사용한다.**

### 공통 DQ 함수 (`00_silver_common`)

```python
def build_epss_dq_flags(score_col, percentile_col):
    return flags_array(
        F.when(score_col.isNotNull() & ((score_col < 0) | (score_col > 1)),
               F.lit("EPSS_OUT_OF_RANGE")),
        F.when(percentile_col.isNotNull() & ((percentile_col < 0) | (percentile_col > 1)),
               F.lit("PERCENTILE_OUT_OF_RANGE")),
    )
```

DAILY와 BACKFILL의 DQ 규칙이 갈라지면 안 되므로 조건을 `08`/`09`에 각각 하드코딩하지 않는다.

### BACKFILL 경로

신규 CVE의 과거 이력을 복원할 때는 Bronze Historical File을 직접 읽으므로 `08`의 staging을 거치지 않는다.

```
Bronze Historical EPSS → target_cve_ids 필터 → 필수값 검증
  → build_epss_dq_flags() → (cve_id, snapshot_date) 검사 → Delta MERGE
```

**D-30 파일이 없을 때 0으로 대체하지 않는다.** 값을 만들어내는 순간 DS의 판정 근거가 오염된다.

---

## 4.8 `silver_epss_distribution` — 하루 1행 전량 분포

| 컬럼 | 타입 | 필수 | 의미 |
| --- | --- | --- | --- |
| `snapshot_date` | date | yes | 분포 기준일 |
| `model_version` | string | no | EPSS 모델 버전 |
| `total_cve_count` | long | yes | 원천 전체 유효 CVE 수 |
| `mean_score`, `median_score` | double | yes | 중심 통계 |
| `p50`, `p90`, `p95`, `p99`, `max_score` | double | yes | 분포 통계 |
| `score_gt_01_count` | long | yes | 임계 초과 건수 |
| `distribution_hash` | string | yes | 분포 변경 감지 |
| `is_systemic` | boolean | no | 전역 변화 여부 (TRUE/FALSE/**NULL=판정불가**) |
| `systemic_reason` | string | no | 판정 근거 |

### `is_systemic` 판정 기준 (전일 대비)

| 기준 | 임계값 |
| --- | --- |
| `model_version` 변경 | 값이 다르면 즉시 트리거 |
| `mean_score` 변화 | 20% 이상 |
| `p95` 변화 | 20% 이상 |
| `score_gt_01_count` 변화 | 30% 이상 |

> **전일 행이 없으면 `is_systemic = NULL`**이다. FALSE로 접으면 “변화 없음”과 “판정 불가”가 구분되지 않는다.
> 

**active CVE 필터를 적용하지 않는다.** 전량(약 28만)을 읽어야 전체 분포가 나온다. `silver_epss`(약 3만 active)와 대상이 다르므로 두 Notebook을 하나로 합치지 않는다.

이 테이블은 **DS Candidate 필드가 아니라 DQ·운영 보호 정보**다. 개별 Candidate/Evidence로 내보내지 않고, DS View에서는 `source_quality_flags`의 `SYSTEMIC_DAY` 한 값으로만 전달한다.

2026-06-15 실제 EPSS 모델 버전 변경(v2025.03.14 → v2026.06.15)이 검증된 테스트 케이스다.

---

## 4.9 `silver_kev` — CVE별 KEV 상태 이력

KEV 이벤트 payload 구조상 실제 값은 `event.data.*` 안에 있다.

| 컬럼 | 타입 | 필수 | 처리 방식 |
| --- | --- | --- | --- |
| `cve_id` | string | yes | `cveID`/`cve_id`/`cveId` 중 첫 존재값 |
| `vendor_project`, `product`, `vulnerability_name` | string | no | `data.*` Raw |
| `date_added`, `due_date` | date | no | CISA 업무 날짜 |
| `short_description`, `required_action`, `notes` | string | no | 설명·조치 |
| `known_ransomware_use` | string | no | `knownRansomwareCampaignUse` |
| `cwes` | array<string> | yes | 없으면 `[]` |
| `event_type` | string | yes | `kev_added`/`kev_updated`/`kev_removed_confirmed` |
| `event_detected_at` | timestamp | yes | **Watchback 관찰시각** (`detected_at`) |
| `catalog_version` | string | no | 원천 카탈로그 버전 |
| `source_commit_sha` | string | no | 원천 변경 commit |
| `valid_from` / `valid_to` | timestamp | yes / no | 상태 유효 구간 |
| `dq_flags` | array<string> | yes | `MISSING_DATE_ADDED`, `MISSING_DUE_DATE` |
| `record_hash`, `run_id`, `batch_id`, `ingested_at` | mixed | yes | 변경·실행 계보 |

### `kev_listed`의 해석 규칙 — 구현 혼선 방지 `[요청사항 반영]`

> **`silver_kev`에 저장된 유효 상태 행은 전부 “등재됨(true)”을 의미한다. 특정 as-of 시점에 유효 행이 존재하지 않으면 DS View에서 `kev_listed = false`로 해석한다.**
> 
> 
> 즉 **`kev_removed_confirmed`는 기존 열린 행을 close할 뿐, `false` 행을 새로 만들지 않는다.**
> 

```
kev_added              → 새 행 open  (valid_to = NULL)
kev_removed_confirmed  → 기존 행 close (valid_to = 관찰시각).  false row 생성 X
as-of 조회 결과 0행    → kev_listed = false 로 해석
```

이 규칙을 문서에 박아두지 않으면 구현 중에 반드시 **“`kev_listed=false` 행은 왜 안 만들지?”**라는 질문이 나오고, 누군가 선의로 false 행을 만들면 “CVE당 현재 행 최대 1개” 검사와 충돌한다.

따라서 물리 컬럼 `kev_listed`는 두지 않는다 — 저장되는 모든 유효 행에서 항상 true인 상수이므로 아무 정보를 담지 않는다. 등재 여부는 **as-of 시점에 유효 행이 존재하는가**로만 판정한다.

### CORE_FIELD

```
CORE_FIELD = { due_date, known_ransomware_use }
```

`record_hash`는 **CORE_FIELD만** 대상으로 만든다. Function이 내보내는 `kev_updated`는 notes 수정 같은 비의미적 변경에도 발생하므로, Silver hash가 Function의 넓은 hash를 따라가면 새 버전이 무의미하게 쌓인다.

```
kev_added
  valid_from = date_added (신규 행)
  valid_to   = NULL

kev_updated, CORE_FIELD(due_date, known_ransomware_use) 변경
  기존 행: valid_to = event_detected_at (종료)
  신규 행: valid_from = event_detected_at, valid_to = NULL

kev_updated, 서술형 필드만 변경
  valid_from / valid_to 변경 없음 (기존 행 값 그대로, 필드만 덮어쓰기)

kev_removed_confirmed
  기존 행: valid_to = event_detected_at (종료, 신규 행 생성 안 함, 행 삭제 금지)
```

### **배치 내 다중 이벤트 처리 순서**

같은 처리 구간(watermark 이후 배치) 안에 동일 cve_id의 이벤트가 여러 개 있을 수 있다.
이 경우 "최신 이벤트만 비교"하지 않고 다음 순서로 처리한다.

1. 이번 배치 이벤트를 cve_id로 그룹핑한다.
2. 그룹 내에서 event_detected_at 오름차순으로 정렬한다.
3. 시작 상태는 현재 silver_kev의 열린 행(있으면)이다.
4. 정렬된 이벤트를 하나씩 순서대로 적용해 상태를 이어간다(위 valid_from/valid_to 규칙 그대로 반복 적용).
5. 그룹당 이벤트 수가 작으므로(실측 커밋당 평균 2건) cve_id 단위로 묶어 순서를 보존하며
처리하는 방식(예: groupBy(cve_id) 후 그룹 내 순차 처리)을 사용하고, 배치 전체를
"각 CVE의 최신 이벤트만" 남기는 방식으로 축소하지 않는다.

### Watermark 증분

`meta_watermark`(source=`cisa_kev`)에 마지막 처리 지점을 기록하고 다음 실행은 그 이후 파일만 읽는다. `get_watermark()` / `update_watermark()`는 `00_silver_common`에 있으며, **MERGE와 검증이 모두 성공한 뒤에만** 갱신한다.

### Reject 2종 분류 — Watermark 전진 가능 여부 `[요청사항 반영]`

이벤트 A(성공) / B(malformed) / C(성공)를 처리할 때 watermark를 C까지 올려버리면 **B를 영원히 재처리하지 않는다.** 그렇다고 B 때문에 watermark를 멈추면 malformed 파일 하나가 lane을 영구 정지시킨다.

따라서 Reject를 두 종류로 나눈다.

| 분류 | 예 | reject 보존 | watermark 전진 |
| --- | --- | --- | --- |
| `TERMINAL_REJECT` | 원본 payload 자체가 잘못됨 — `event_type` 누락, `cve_id` 형식 오류, JSON 파싱 실패 | 예 (raw payload 포함) | **가능** — 재처리해도 결과가 같으므로 processed로 간주 |
| `RETRYABLE_FAILURE` | 읽기 실패, Delta 쓰기 실패, 인프라 오류, 타임아웃 | 예 (사유 코드) | **금지** — 다음 실행에서 반드시 다시 읽어야 함 |

```
이번 배치에 RETRYABLE_FAILURE가 1건이라도 있으면
→ watermark는 "그 실패 이벤트 직전"까지만 전진
```

`TERMINAL_REJECT`는 사람이 보고 판단할 대상이지 자동 재시도 대상이 아니다. 무한 재시도로 lane을 막지 않는다.

같은 원칙이 GHSA·EPSS의 watermark에도 적용된다.

### 왜 `catalog_version`으로 변경 감지를 하지 않는가

두 KEV 이벤트가 같은 catalog version 문자열을 공유할 수 있다. **per-item hash 비교가 유일하게 올바른 메커니즘**이다.

### active set과 무관

KEV는 CISA가 관리하는 작은 카탈로그(약 1,662행)이므로 `active_cve_set`으로 거르지 않는다. 지금 active가 아닌 CVE의 KEV도 보존해 두면, 나중에 그 CVE에 GHSA가 붙었을 때 과거 KEV 이력을 그대로 연결할 수 있다.

---

## 4.10 Snapshot Context 운영 메타 `[요청사항 반영]`

### 어떤 문제를 푸는가

DS 입력 View는 EPSS·GHSA·KEV의 **현재/이전 기준 시점 7개**를 동시에 쓴다. 이 값을 View 생성 시마다 `MAX(snapshot_date)`나 `현재시각 - 30일`로 즉석 계산하면, 같은 DS Run을 나중에 재현했을 때 **다른 Snapshot이 선택된다.**

게다가 세 소스의 “이전 시점” 개념이 서로 다르다 — GHSA는 일별 수집 + SCD2, EPSS는 일별 스냅샷, KEV는 10분 단위 이벤트.

→ **View를 만들기 전에 이번 Run의 비교 기준을 한 번 확정하고 보존한다.**

```
Silver GHSA / EPSS / KEV release 완료
        ↓
meta_source_snapshot        "사용 가능한 Snapshot은 무엇인가"
        ↓
14_resolve_signal_snapshot_context
        ↓
meta_signal_snapshot_context "이번 Run은 그중 무엇을 골랐는가"
        ↓
silver_ds_vulnerability_signal_snapshot "확정 기준으로 각 취약점은 어떻게 보이는가"
        ↓
       DS
```

### 4.10.1 `meta_source_snapshot`

**Grain**: `source × snapshot_id`**한 행의 의미**: “이 Source의 이 Snapshot/처리 경계가 정상적으로 Silver에 반영되어 downstream이 쓸 수 있다.”

| 컬럼 | 의미 |
| --- | --- |
| `source` | `GHSA` / `EPSS` / `KEV` |
| `snapshot_id` | Snapshot·처리 batch 식별자 |
| `snapshot_date` | 날짜 기반 기준일 (주로 EPSS) |
| `snapshot_at` | 시각 기반 처리 경계 (GHSA/KEV) |
| `status` | 사용 가능 여부. 정상은 `SUCCESS` |
| deprecated `run_id`, `batch_id` | Source batch와 최초 기술 실행 |
| `record_count` | 처리 건수 (`row_count` 아님 — 기존 운영 메타 명명과 통일) |
| `registered_at` | Registry 등록시각 |
| `detail_json` | Source별 추가 메타 |

| source | snapshot_id | snapshot_date | snapshot_at | status |
| --- | --- | --- | --- | --- |
| EPSS | `EPSS-20260821` | 2026-08-21 | 2026-08-21 00:00 | SUCCESS |
| GHSA | `GHSA-BATCH-001` | 2026-08-21 | 2026-08-21 02:10 | SUCCESS |
| KEV | `KEV-BATCH-227` | 2026-08-21 | 2026-08-21 02:20 | SUCCESS |

> EPSS는 `snapshot_date`가 명확하지만 GHSA/KEV는 날짜만으로 경계를 표현할 수 없다. 두 소스는 `batch_id + ingested_at`으로 실제 Silver 처리 경계를 기록한다.
> 

### 4.10.2 `meta_signal_snapshot_context`

**Grain**: `run_id` 1행 (§0.3-D 판정)
**한 행의 의미**: “이 Run은 EPSS/GHSA/KEV의 이 Current/Previous 조합을 기준으로 계산됐다.”

| 컬럼 | 의미 |
| --- | --- |
| `run_id` | `meta_run.run_id`와 연결 |
| `epss_snapshot_date` | 실제 Current EPSS 날짜 |
| `epss_lookback_snapshot_date` | 실제 선택된 과거 EPSS 날짜 |
| `epss_lookback_days` | 목표 lookback (현재 30) |
| `epss_lookback_policy` | `STRICT_D30` / `NEAREST_PREVIOUS` |
| `epss_lookback_missing_reason` | baseline 선택 실패 사유 |
| `ghsa_snapshot_at` / `ghsa_previous_snapshot_at` | GHSA 현재/이전 기준시각 |
| `kev_snapshot_at` / `kev_previous_snapshot_at` | KEV 현재/이전 cutoff |
| `context_status` | Context resolve 성공 여부 (`RESOLVED` / `FAILED` / `RELEASED`) |
| `context_quality_flags` | 기준 Snapshot 결측 등 |
| `resolved_at` | Context 확정 시각 |
| `is_current` | `[DE 자체 판단]` DS View가 노출하는 Context 1행 표시. **true는 전체에서 최대 1행** |
| `released_at` | `[DE 자체 판단]` `is_current = true`로 전환된 시각 |

**제거된 컬럼과 이유** (v6.0 명시):

| 초안 | 변경 | 이유 |
| --- | --- | --- |
| `signal_run_id` | → `run_id` | 기존 Meta 명명과 통일 |
| `signal_snapshot_date` | 제거 | `meta_run.as_of`와 중복 |
| `policy_version` | 제거 | Run 수준 정책 정보와 중복 |
| `schema_version` | 제거 | `meta_run.schema_version`과 중복 |
| `status` | → `context_status` | Run 상태와 Context 상태 분리 |
| `silver_built_at` | 제거 | Context 책임과 불일치 |
| `created_at` | → `resolved_at` | 의미 명확화 |

> **`meta_run.status = SUCCESS`가 Context resolve 성공을 뜻하지 않는다.** 전체 Pipeline 상태와 Context 상태는 다른 상태다.
> 

### 4.10.3 Source별 Previous 결정 규칙

**EPSS** — 실제 존재하는 날짜만 쓴다.

```
Current  → signal_snapshot_date 이하에서 실제 존재하는 최신 Snapshot
Lookback → signal_snapshot_date - epss_lookback_days
             STRICT_D30       : 정확한 D-30 없으면 baseline 없음
             NEAREST_PREVIOUS : D-30 이전의 가장 가까운 실제 Snapshot
```

D-30이 없다고 0으로 대체하지 않는다. `epss_lookback_missing_reason`을 채우고 DS가 판단한다.

**GHSA** — `current - 1 day`로 만들지 않는다. **실제로 정상 처리된 직전 GHSA Silver Snapshot**을 쓴다.

**KEV** — 10분 단위 이벤트이므로 날짜 차감이 특히 위험하다.

```
1순위: 이전 성공 Signal Context의 kev_snapshot_at
2순위: (최초 실행) 직전 성공 KEV Source Snapshot
3순위: NULL
```

따라서 `kev_new_in_window`는 **이전 Context 상태에서 미등재 AND 현재 Context 상태에서 등재**인 경우에만 판정 가능하다.

### 4.10.4 지켜야 할 조건

> [!WARNING]
**View Builder에서 기준시점을 다시 계산하지 않는다.** `14_resolve...` 완료 후에는 `epss_snapshot_date`, `epss_lookback_snapshot_date`, `ghsa_snapshot_at`, `ghsa_previous_snapshot_at`, `kev_snapshot_at`, `kev_previous_snapshot_at`을 `15`에서 `MAX()`나 날짜 연산으로 결정하지 않는다. Source of Truth는 `meta_signal_snapshot_context`다.
> 

> [!WARNING]
**존재하지 않는 Previous를 만들지 않는다.** GHSA 8/20 수집이 실패했다면 `Current=8/21, Previous=8/19`가 되어야 한다. 임의로 8/20을 만들지 않는다.
> 

> [!IMPORTANT]
**Context 행은 재현을 위해 보존한다.** 새 Signal Run은 새 `run_id`를 발급하며 과거 Context를 overwrite하지 않는다. 동일 `run_id`의 기술적 replay에 대해서만 멱등 MERGE한다.
> 

> [!IMPORTANT]
**`14_resolve...`는 `CREATE TABLE IF NOT EXISTS`로 Meta 테이블을 만들지 않는다.** 테이블 생성·변경은 Migration의 책임이고, 이 Notebook은 이미 생성된 테이블에 운영 데이터를 기록만 한다.
> 

---

## 4.11 DS 입력 View — `silver_ds_vulnerability_signal_snapshot`

### 소유권: DDL은 Migration, 실행은 Notebook `[요청사항 반영]`

이 View의 정의는 **Schema Migration이 소유**한다. Runtime Notebook은 `CREATE VIEW`를 실행하지 않는다.

| 주체 | 하는 일 | 언제 |
| --- | --- | --- |
| Migration `0017` | 내부/공개 DS View를 `run_id + batch_id` 포함 exact 계약으로 `CREATE OR REPLACE` | 정의가 바뀔 때만 |
| `14_resolve_signal_snapshot_context` | Context 1행 확정 (`context_status = RESOLVED`) | 매 Signal Run |
| `15_validate_ds_signal_view` | View 출력 검증 → 통과하면 `is_current` flip으로 release | 매 Signal Run |

**왜 이렇게 나누는가**: v6.0에는 “View 정의 변경은 Migration과 `schema_version`으로 관리한다”(§6)와 “`14_build_ds_signal_views`가 SQL View를 생성한다”(§7.3)가 **동시에 적혀 있어 서로 충돌**했다. Runtime이 매번 `CREATE VIEW`를 하면 스키마 변경 이력이 `_schema_migrations` 밖에서 발생하고, 어느 시점에 계약이 바뀌었는지 추적할 수 없다. **Schema 변경과 데이터 실행을 완전히 분리한다.**

### release 방식

View는 정의 안에서 `is_current = true`인 Context 1행과 조인한다. 따라서 release는 DDL이 아니라 **flag 전환 1회**다.

```sql
-- 15_validate_ds_signal_view 마지막 단계 (검증 전부 통과한 뒤에만)
UPDATE meta_signal_snapshot_context SET is_current = false WHERE is_current = true;
UPDATE meta_signal_snapshot_context
   SET is_current = true, released_at = current_timestamp(), context_status = 'RELEASED'
 WHERE run_id = '{run_id}';
```

검증에 실패하면 flip하지 않는다. **DS는 이전에 release된 Context를 계속 보게 되며, 이것이 정상 동작이다** — 새 데이터가 안 보이는 것이 잘못된 데이터가 보이는 것보다 낫다.

### Grain

```
signal_snapshot_date + ghsa_id + cve_id + package_ecosystem + package_name + affected_range
당 1행
```

현재 DS는 CVE가 연결된 GHSA만 가져가므로 **`cve_id IS NOT NULL`을 강제**한다.

> Grain 중복이 발생하는 경로는 둘뿐이다 — (a) 하나의 GHSA에 CVE alias 현재 행이 2개 이상(1:1 규칙 위반), (b) 같은 패키지·범위 조합의 affected 현재 행이 2개 이상(SCD2 close 누락). 둘 다 `13_reconcile_silver`가 먼저 잡아야 한다. View에서 `DISTINCT`로 덮지 않는다.
> 

### 전체 필드 정의

| 필드군 | 필드 | 산출 방식 |
| --- | --- | --- |
| **식별·패키지** | `ghsa_id` | alias 현재 행의 `canonical_key` |
|  | `cve_id` | alias 현재 행(`id_type='CVE'`)의 `id_value` |
|  | `package_ecosystem` | affected as-of `ghsa_snapshot_at`의 `ecosystem` |
|  | `package_name` | 동일 |
|  | `affected_range` | 동일 (Business Key 일부. 조인 시 `<=>` 사용) |
| **Snapshot** | `run_id` | Context의 `run_id` — DS가 어느 Release Run 결과를 봤는지 기록·역추적용 |
|  | `batch_id` | Context의 `batch_id` — 해당 Signal Release Job Pipeline batch |
|  | `signal_snapshot_date` | `date(meta_run.as_of)` — §0.3-L |
|  | `epss_lookback_days` | Context |
|  | `epss_snapshot_date` | Context |
|  | `epss_lookback_snapshot_date` | Context |
|  | `ghsa_snapshot_at`, `ghsa_previous_snapshot_at` | Context |
|  | `kev_snapshot_at`, `kev_previous_snapshot_at` | Context |
| **GHSA 현재** | `severity_current` | advisory as-of `ghsa_snapshot_at` |
|  | `cvss_score_current`, `cvss_version_current`, `cvss_vector_current` | 동일(대표값) |
|  | `withdrawn_at` | 동일 |
|  | `withdrawn_current` | `withdrawn_at IS NOT NULL` |
| **EPSS 현재** | `epss_current` | `silver_epss` where `snapshot_date = epss_snapshot_date` |
|  | `epss_percentile_current` | 동일 |
| **D-30** | `has_epss_lookback_baseline` | lookback 행 존재 여부 |
|  | `epss_probability_lookback` | `silver_epss` where `snapshot_date = epss_lookback_snapshot_date` |
|  | `epss_percentile_lookback` | 동일 |
|  | `epss_lookback_missing_reason` | Context 값 또는 행 부재 사유 |
| **KEV** | `kev_listed_current` | KEV as-of `kev_snapshot_at` 유효행 존재 여부 (§0.3-K) |
|  | `kev_date_added` | 해당 행의 `date_added` |
|  | `kev_listed_previous` | KEV as-of `kev_previous_snapshot_at` 유효행 존재 여부 |
| **Patch** | `patched_versions_current` | affected as-of `ghsa_snapshot_at` |
|  | `has_patch_current` | `size(patched_versions_current) > 0` |
|  | `patched_versions_previous` | affected as-of `ghsa_previous_snapshot_at` |
|  | `has_patch_previous` | `size(patched_versions_previous) > 0` |
| **변화량** | `epss_delta_d30` | `epss_current - epss_probability_lookback`, baseline 없으면 NULL |
|  | `epss_ratio_d30` | `epss_current / lookback`. **lookback = 0이면 NULL** + `LOOKBACK_ZERO_BASELINE` flag |
|  | `epss_percentile_delta_d30` | percentile 차 |
|  | `kev_new_in_window` | `NOT kev_listed_previous AND kev_listed_current`. previous context 없으면 NULL |
|  | `patch_new_in_window` | `NOT has_patch_previous AND has_patch_current` |
|  | `patch_changed_in_window` | `patched_versions_previous != patched_versions_current` |
| **계보·DQ** | `silver_built_at` | View 물리화 시각 |
|  | `source_quality_flags` | 아래 표 |

### `source_quality_flags` 값 목록

| Flag | 조건 |
| --- | --- |
| `EPSS_CURRENT_MISSING` | 현재 EPSS 행 없음 |
| `EPSS_LOOKBACK_MISSING` | D-30 baseline 없음 |
| `LOOKBACK_ZERO_BASELINE` | lookback score = 0 → ratio 계산 불가 |
| `EPSS_RANGE_WARNING` | 원본 `dq_flags`에 OUT_OF_RANGE 포함 |
| `KEV_PREVIOUS_CONTEXT_MISSING` | KEV previous cutoff 없음 → `kev_new_in_window` 판정 불가 |
| `GHSA_PREVIOUS_MISSING` | GHSA previous snapshot 없음 → patch 비교 불가 |
| `ADVISORY_WITHDRAWN` | 현재 Advisory가 철회 상태 |
| `SYSTEMIC_DAY` | 해당 `epss_snapshot_date`의 `is_systemic = true` |

### View 생성 규칙

1. `is_current = true`인 `meta_signal_snapshot_context` 1행과 조인해 기준시점을 얻는다.
2. `silver_vuln_alias`의 해당 시점 유효 CVE 매핑에서 GHSA↔︎CVE 행을 만든다.
3. 같은 시점에 유효한 Advisory·affected 행을 as-of join한다.
4. Context가 확정한 current/lookback EPSS Snapshot을 쓴다(**`MAX()` 재계산 금지**).
5. KEV·Patch의 현재·이전 상태를 각각 as-of join한다.
6. **비교행이 없으면 값을 만들지 말고 missing reason을 채운다.**
7. **View는 Trigger·점수·priority·reason 문장을 만들지 않는다.** 결정론적 비교값까지가 DE의 한계선이다.
8. **Runtime에서 이 View를 `CREATE`하지 않는다.** 정의 변경은 Migration + `schema_version`.

---

# 5. Silver Notebook 상세

## 5.1 최종 Notebook 목록 (16개)

```
00_silver_common

01_validate_ghsa
02_normalize_ghsa
02a_build_ghsa_cvss              ← 신규 (CVSS 다중 버전)
03_build_advisory_ghsa
04_build_vuln_alias
05_build_affected_range

06_build_package                 ← 폐기. 번호 재사용 금지

07_build_active_cve_set

08_validate_epss
09_build_silver_epss
10_build_epss_distribution

11_validate_kev
12_build_silver_kev

13_reconcile_silver
14_resolve_signal_snapshot_context   ← 신규 (Snapshot Context 확정)
15_validate_ds_signal_view           ← 신규 (View 검증 + release. CREATE 아님)
```

### v6.0 대비 변경

| v6.0 | v6.2 | 이유 |
| --- | --- | --- |
| `06_build_package` | 폐기 | `silver_package` 제거 |
| (없음) | `02a_build_ghsa_cvss` | CVSS 버전별 보존. `03`보다 먼저 실행되어 대표값 후보를 만든다 |
| `20_resolve_signal_snapshot_context` | `14_resolve_signal_snapshot_context` | 실행 순서와 번호 일치 |
| `14_build_ds_signal_views` | `15_validate_ds_signal_view` | **View를 만들지 않고 검증·release만 한다** (§4.11) |

## 5.2 실행 순서

```mermaid
flowchart TD
    subgraph GHSA["JOB_GHSA_DAILY"]
        G1["01·02 validate·normalize"] --> G1a["02a CVSS"]
        G1a --> G2["03 Advisory"]
        G1 --> G3["04 Alias"]
        G1 --> G4["05 Affected"]
        G2 --> A["07 Active CVE Set"]
        G3 --> A
        A --> RG["13 reconcile (GHSA lane)"]
        G4 --> RG
    end
    subgraph EPSS["JOB_EPSS_DAILY"]
        E1["08 validate"] --> E2["09 EPSS Active || 10 Distribution"]
        E2 --> RE["13 reconcile (EPSS lane)"]
    end
    subgraph KEV["JOB_KEV_EVENT"]
        K1["11 validate"] --> K2["12 KEV History"]
        K2 --> RK["13 reconcile (KEV lane)"]
    end
    RG --> MS["meta_source_snapshot 등록"]
    RE --> MS
    RK --> MS
    MS --> SR["JOB_SIGNAL_RELEASE"]
    SR --> C["14 Resolve Snapshot Context"]
    C --> V["15 Validate DS Signal View → release"]
```

**세 lane은 완전히 독립 실행된다.** 각 Job은 자기 lane의 reconcile 통과와 `meta_source_snapshot` 등록까지만 책임진다. **DS 공개는 어느 Source Job도 하지 않고 `JOB_SIGNAL_RELEASE`가 전담한다**(§10.5). 이렇게 해야 KEV 이벤트 하나의 실패가 EPSS Job을 실패시키지 않으면서, 불완전한 조합이 DS로 나가는 것도 막을 수 있다.

`02a` → `03` 사이에만 순차 의존이 있다(대표 CVSS 주입). `04`/`05`는 `02` 출력만 있으면 되므로 병렬 가능하다.

## 5.3 Notebook별 정의

| Notebook | 입력 | 핵심 논리 | 출력 | 선행·완료 조건 |
| --- | --- | --- | --- | --- |
| `00_silver_common` | — | Delta load/save, SCD2 merge, as-of, hash, watermark, DQ helper | 공통 함수 | 업무행을 직접 쓰지 않음 |
| `01_validate_ghsa` | GHSA Raw+meta | 필수키·JSON 구조·timestamp·enum·배열 타입 검증, Valid/Reject 분리 | valid staging, reject, DQ | Bronze count = valid + reject |
| `02_normalize_ghsa` | valid staging | snake/camel fallback, ID uppercase, 날짜 UTC, Severity 표준화, **CVSS 후보 추출·Normalize** | normalized staging | `ghsa_id` 중복 원인 확인, 배열 원형 유지 |
| `02a_build_ghsa_cvss` | normalized CVSS 후보 | vector prefix로 버전 파싱, `is_valid` 판정, 버전별 SCD2 MERGE, 대표값 후보 산출 | `silver_ghsa_cvss` | `03`보다 먼저 완료 |
| `03_build_advisory_ghsa` | normalized + CVSS 대표 후보 | 업무 hash 비교 후 SCD2 close+insert, 대표 CVSS 주입 | `silver_advisory_ghsa` | 동일 GHSA 현재행 ≤ 1 |
| `04_build_vuln_alias` | normalized identifiers | GHSA 자기행 + CVE별 행 전개, 정규화, **SCD2 MERGE(필수)** | `silver_vuln_alias` | orphan GHSA 0, business key 중복 0 |
| `05_build_affected_range` | normalized vulnerabilities | package/range 전개, `package_key` 생성, patch 배열 표준화, **NULL-safe SCD2 MERGE** | `silver_advisory_ghsa_affected` | `range_idx`·`vulnerable_functions` 최종 select 제외, current 중복 0 |
| `~~06_build_package~~` | — | **폐기** | — | 배포·스케줄에서 제거 |
| `07_build_active_cve_set` | 현재 alias, 기존 set | CVE DISTINCT, GHSA 역집계, first/last seen MERGE, **`is_active` 갱신·`deactivated_at` 기록**, 신규 diff | `active_cve_set`, `new_cve_set` staging | alias 완료 후 |
| `08_validate_epss` | EPSS Raw+meta | 헤더·score_date·CVE 형식·0~1 범위 검증, `dq_flags` 생성, **중복 Fatal 판정** | valid staging, reject, DQ | raw = valid + reject |
| `09_build_silver_epss` | valid EPSS, active set | DAILY active filter / BACKFILL target filter, key MERGE | `silver_epss` | snapshot date 고정, 과거행 overwrite 금지 |
| `10_build_epss_distribution` | valid EPSS 전량 | count/mean/percentile/threshold, model-change 계산 | `silver_epss_distribution` | **active filter 금지**, 날짜당 1행 |
| `11_validate_kev` | KEV Event, watermark | envelope·event_type·CVE·detected_at·payload 검증 | valid staging, reject, DQ | watermark 이후 이벤트만 |
| `12_build_silver_kev` | valid KEV, 현재 KEV | event 순서 적용, SCD2 상태 변경, no-op 분리 | `silver_kev`, 처리 메타, watermark | MERGE·검증 뒤 watermark 갱신 |
| `13_reconcile_silver` | Bronze meta, valid/reject, Silver 8종 | source별 공식·PK·orphan·coverage·freshness, **lane별 실행** | `meta_dq_metric`, lane release pass/fail, `meta_source_snapshot` 등록 | Fatal 0건이어야 해당 lane release |
| `14_resolve_signal_snapshot_context` | 각 lane의 usable snapshot | Current/Previous 확정, 품질 flag 산출 | `meta_signal_snapshot_context` 1행(`RESOLVED`) | **업무행·테이블 생성 안 함** |
| `15_validate_ds_signal_view` | 이미 존재하는 View + Context | Grain 중복·`cve_id` NOT NULL·기준일 일치 검증 후 **`is_current` flip으로 release** | release 결과, `meta_dq_metric` | **`CREATE VIEW` 금지**. 검증 실패 시 flip 안 함 |

## 5.4 Notebook별 설계 포인트

### Validation 3종 공통 (`01`, `08`, `11`)

- **Fatal / Warn / Info 등급을 구분한다.** Fatal만 release를 차단한다.
- 불완전한 데이터를 무조건 버리지 않는다. 등급에 따라 통과시키거나 flag만 남긴다.
- **Reject 레코드도 `raw_payload`(또는 원본 위치)를 보관**해 재처리 가능하게 한다.
- Reject에는 원본 식별자 + 사유 코드를 반드시 남긴다.

### `02_normalize_ghsa`

camel/snake 양쪽 fallback이 필요한 이유는 GitHub API 응답과 과거 적재 형식이 섞여 있기 때문이다. **CVSS 후보 경로 목록은 이 Notebook(Raw Extractor)의 책임**이며, Raw 구조가 바뀌어도 여기만 고치면 `silver_ghsa_cvss`/`silver_advisory_ghsa` 계약은 유지된다.

### `02a` / `03`

`02a`가 먼저 버전별 정규화 결과를 만들고, `03`이 그 결과에 대표값 정책을 적용한다. **같은 로직에 섞지 않는다**(§4.3 구현 조건 4). 대표값 변경 시에는 네 가지 원인(점수 변경 / 버전 추가 / 버전 삭제 / 대표 버전 변경)을 구분할 수 있어야 하므로, `02a`의 이력이 `03`의 이력보다 상세해야 한다.

### `04_build_vuln_alias`

- “CVE 있으면 1:1, 없으면 0:1”을 전제로 동작한다.
- 이 규칙 위반(동일 CVE ↔︎ 2개 이상 GHSA)은 **현재 어디에서도 걸러지지 않는다.** `13`에 WARN DQ로 추가한다.
- 증분 수집이므로 anti-join으로 alias를 닫지 않는다(§4.5).

### `05_build_affected_range`

v5.3에서는 현재값만 갱신했다. v6에서는 **변경 감지 → 기존 행 종료 → 신규 행 생성**이 반드시 들어간다. 이것이 `PATCH_NEW` 근거의 유일한 원천이다.

구현 시 3가지를 확인한다.
1. MERGE 조건에 `affected_range <=> s.affected_range` (NULL-safe) 사용
2. `_vulnerability_idx`(구 `range_idx`)를 최종 `select()`에서 제외
3. `vulnerable_functions` 컬럼을 만들지 않음

### `07_build_active_cve_set`

`new_active`(신규 진입 CVE)를 뽑아야 `JOB_CVE_BACKFILL`이 트리거된다. 이 diff 로직이 v5.3 최우선 보강 대상이었고, 상태 컬럼은 Migration 0003으로 추가됐지만 **실행 검증은 아직이다.**

### `09_build_silver_epss`

DAILY와 BACKFILL 두 모드를 구분한다. **과거 행을 덮어쓰지 않고 `cve_id + snapshot_date` grain을 유지**하는 것이 D-30 비교의 전제다.

### `10_build_epss_distribution`

Systemic 판정은 이 Notebook에서 하루 1행 통계를 만드는 데까지다. 후보 억제/생성 여부는 DS 정책이다.

### `12_build_silver_kev`

Bronze에서 이미 diff가 끝난 이벤트로 들어오므로, 이 Notebook은 watermark로 “어디까지 처리했는지”만 추적하면 된다. **이벤트를 도착 순서가 아니라 `detected_at` 순서로 적용**해야 상태 전이가 정확하다.

### `13_reconcile_silver`

자체 업무 테이블을 만들지 않고 정합성 검산만 한다. Silver Release Gate의 실체가 이 Notebook이다(§8.2).

---

# 6. Gold 설계

## 6.1 업무 테이블 3개와 생성 주체

| 테이블 | Grain | 값 생성 주체 | 적재 주체 | 목적 |
| --- | --- | --- | --- | --- |
| `gold_rereview_batch` | `batch_id` | DS (`run_id`만 DE) | DE | DS 결과 묶음과 공개 상태 |
| `gold_rereview_candidate` | `batch_id + candidate_id` | DS | DE | CVE 재검토 후보 원형 보존 |
| `gold_rereview_candidate_evidence` | `batch_id + evidence_id` | DS | DE | 후보별 근거 원형 보존 |

## 6.2 `gold_rereview_batch`

| 필드 | 타입 | 필수 | 주체 | 의미 |
| --- | --- | --- | --- | --- |
| `batch_id` | string | yes | DS | 후보 결과 묶음 ID |
| `run_id` | string | yes | DE Signal Release | DS가 입력에서 받아 결과에 그대로 반환한 논리 실행 ID |
| `status` | string | yes | DE 공개 제어 | `loading` / `completed` / `failed`. Web은 `completed`만 |
| `as_of` | timestamp | yes | DS | 후보 선정 데이터 기준시점 |
| `generated_at` | timestamp | yes | DS | 결과 생성시각 |
| `policy_version` | string | yes | DS | DS 정책·루브릭 버전 |
| `schema_version` | string | yes | DS 계약 | 결과 스키마 버전 |
| `candidate_count` | int | yes | DS | 고유 Candidate 수 |

`candidate_count = 0`인 completed Batch도 **정상**이다. “변화가 없었다”와 “실패했다”는 다르다. 로딩 중에는 Publish에서 보이지 않아야 하며, 모든 자식 행과 검증이 끝난 뒤 마지막에 `completed`로 전환한다.

## 6.3 `gold_rereview_candidate`

| 필드 | 타입 | 필수 | 의미 |
| --- | --- | --- | --- |
| `batch_id` | string | yes | Gold Batch |
| `run_id` | string | yes | Signal Release부터 유지한 논리 실행 ID |
| `candidate_id` | string | yes | 후보 선정 사건 ID |
| `signal_snapshot_date` | date | yes | 사용한 Silver 현재 기준일 |
| `lookback_snapshot_date` | date | yes | 실제 D-30 비교 기준일 |
| `ghsa_id` | string | yes | 대표 GHSA |
| `cve_id` | string | no | 대표 CVE. **nullable** |
| `package_ecosystem` | string | yes | DS가 선택한 패키지 문맥 |
| `package_name` | array<string> | yes | 후보에 포함된 패키지명 목록 |
| `affected_range` | array<string> | yes | package_name과 위치가 대응하는 취약 영향 범위. 범위가 없으면 해당 원소는 NULL |
| `priority` | string | yes | `P0`~`P3` |
| `score_total` | int | yes | 최종 점수 |
| `risk_change_score` | int | yes | A축 |
| `current_severity_score` | int | yes | B축 |
| `actionability_change_score` | int | yes | C축 |
| `trigger_types` | array<string> | yes | 전체 Trigger 목록 |
| `primary_trigger_type` | string | yes | 대표 Trigger |
| `reason_summary` | string | yes | 대표 선정 설명 |
| `observed_at` | timestamp | yes | 대표 변화 관찰시각 |
| `selected_at` | timestamp | yes | 후보 선정시각 |

`package_name`과 `affected_range`는 길이가 같은 positional array다. `package_name[i]`와 `affected_range[i]`가 하나의 패키지 문맥이며 package 이름은 NULL·빈 문자열일 수 없다.

**`ghsa_id`와 패키지 필드가 있어도 Grain은 `batch_id + candidate_id`다.** 이 필드들은 키가 아니라 문맥이다. DS는 CVE 유무와 무관하게 GHSA를 평가하므로 `cve_id`는 정상적으로 비어있을 수 있다. Gate에서 non-null을 강제하지 않는다.

## 6.4 `gold_rereview_candidate_evidence`

| 필드 | 타입 | 필수 | 의미 |
| --- | --- | --- | --- |
| `batch_id` | string | yes | Gold Batch |
| `run_id` | string | yes | Signal Release부터 유지한 논리 실행 ID |
| `candidate_id` | string | yes | 부모 Candidate |
| `evidence_id` | string | yes | 근거 ID |
| `rule_id` | string | yes | DS 룰 ID (예: `R-EPSS-RISE-D30`) |
| `signal` | string | yes | `kev` / `epss_score` / `epss_percentile` / `cvss` / `patch` 등 |
| `previous_value` | string | no | 이전 값. 배열·객체는 JSON string |
| `current_value` | string | no | 현재 값. 동일 |
| `value_type` | string | yes | `boolean`/`decimal`/`string`/`date`/`array`/`object` |
| `evidence_observed_at` | timestamp | yes | 근거 관찰시각 |
| `source` | string | yes | `GitHub Advisory` / `FIRST EPSS` / `CISA KEV` 등 사람이 읽는 라벨 |
| `source_snapshot_at` | timestamp | no | 시각 기반 원천 기준시각 |
| `source_snapshot_date` | date | no | 날짜 기반 원천 기준일 |
| `evidence_summary` | string | yes | 사람이 읽는 근거 설명 |

**`source` 값 체계 주의**: Gold Evidence의 `source`는 사람이 읽는 라벨이고, Silver의 `source`는 시스템 값(`epss_official`/`ghsa`/`cisa_kev`)이다. **둘은 다른 값 체계이며 매핑 테이블이 필요하다**(§13 미결).

`signal` 값에 따라 원천이 갈리므로 하나의 컬럼으로 통일 매핑할 수 없다. 검증 시 `signal` 기준 분기한다.

| `signal` | 대응 Silver 원천 |
| --- | --- |
| `epss_score` / `epss_percentile` | `silver_epss` (View의 `epss_current` / `epss_probability_lookback`) |
| `kev` | `silver_kev` (`kev_listed_current` / `kev_listed_previous`) |
| `cvss` | `silver_advisory_ghsa` (+ `silver_ghsa_cvss`) |
| `patch` | `silver_advisory_ghsa_affected` (`has_patch_current` / `has_patch_previous`) |

### 행 수 보장 규칙

- `gold_rereview_batch`: `batch_id`당 정확히 1행
- `gold_rereview_candidate`: `batch_id + candidate_id`당 정확히 1행 (**Evidence 수만큼 복제 금지**)
- `gold_rereview_candidate_evidence`: `batch_id + evidence_id`당 정확히 1행
- Evidence의 Candidate FK는 `candidate_id` 단독이 아니라 **`batch_id + candidate_id`**로 검증

## 6.5 `gold_rereview_candidate_ghsa_map` 폐기

## 6.6 `gold_ghsa_only_advisory` 폐기

## 6.7 Web Publish View 5종

| View | Grain | Gold → Web 변환 |
| --- | --- | --- |
| `publish_rereview_batch` | `batch_id` | 그대로 투영 |
| `publish_rereview_candidate` | `batch_id + candidate_id` | `primary_trigger_type` → **`change_type`으로 alias**, 점수 4종·`trigger_types`·`ghsa_id`·패키지 필드 제외 |
| `publish_rereview_candidate_evidence` | `batch_id + evidence_id` | `evidence_observed_at` → **`observed_at`으로 alias**, `rule_id` 제외 |

**모든 `publish_rereview_*`는 `gold_rereview_batch.status='completed'`와 INNER JOIN한다. View는 행을 집계하지 않고 `DISTINCT`로 오류를 숨기지 않는다.**

### 6.7.1 `publish_rereview_batch`

`batch_id`, `run_id`, `status`, `as_of`, `generated_at`, `policy_version`, `schema_version`, `candidate_count`

### 6.7.2 `publish_rereview_candidate`

| 필드 | 필수 | 의미 |
| --- | --- | --- |
| `batch_id` | yes | Candidate가 속한 Batch |
| `run_id` | yes | Signal Release부터 유지한 논리 실행 ID |
| `candidate_id` | yes | 후보 선정 사건 ID |
| `cve_id` | yes | **Web Dependabot Alert 연결키** |
| `priority` | yes | P0~P3 |
| `change_type` | yes | Gold `primary_trigger_type`의 Web 계약명 |
| `reason_summary` | yes | 목록용 대표 사유 |
| `selected_at` | yes | 후보 선정시각 |

### 6.7.3 `publish_rereview_candidate_evidence`

`batch_id`, `run_id`, `evidence_id`, `candidate_id`, `signal`, `value_type`, `previous_value`, `current_value`, `observed_at`, `source`, `evidence_summary`

> Web이 향후 DS 상세 필드(점수 3축, `trigger_types`, `rule_id` 등)를 그대로 쓰기로 합의하면, **Grain이 같으므로 추가 테이블 없이 View에 컬럼을 추가 projection**하고 `schema_version`만 올리면 된다.
> 

## 6.8 Web 연결 규칙

| Web Alert 상태 | 연결 방식 | 결과 |
| --- | --- | --- |
| GHSA에 CVE 존재 | Candidate의 `cve_id` 값 사용 | 재검토 후보·근거 표시 (CVE 있음) |
| GHSA에 CVE 없음 | Candidate의 `cve_id = NULL` | 재검토 후보·근거 표시 (CVE 없음으로 명시) |

---

# 7. Gold Notebook 상세

## 7.1 Notebook 목록

| Notebook | 입력 | 핵심 논리 | 출력 | 공개 조건 |
| --- | --- | --- | --- | --- |
| `00_gold_common` | 계약 상수 | schema·enum·hash·merge·audit helper | 공통 함수 | 업무행 없음 |
| `01_validate_rereview_contract` | DS 3종 | 타입·필수·PK/FK·count·점수·Trigger·시간·JSON 검증 | valid staging 3종, reject, DQ | Fatal 0 |
| `02_load_rereview_contract` | valid staging | 멱등성 확인, Batch 비공개 생성, Candidate·Evidence MERGE | Gold 3종 | **아직 completed 금지** |
| `05_validate_rereview_publish_gate` | Gold 4종 + Batch | 적재 후 PK/FK/count/hash/예상 건수 재검증 | **gate 결과** | 모두 pass |
| `06_validate_publish_views` | 이미 존재하는 Publish View 5종 | **View를 만들지 않고** 컬럼 계약·행 수·orphan 검증 | 검증 결과 | manifest 일치 |
| `07_finalize_rereview_batch` | **gate 결과**, Batch | pass → completed / fail → failed | Batch·meta status | 가장 마지막 실행 |
| `08_reconcile_web_contract` | completed Batch, Views | View count·orphan·schema version 최종 확인 | DQ·운영 알림 | Web sync 전 사후 확인 |

`03_gold_rereview_candidate_ghsa_map`, `04_build_ghsa_only_advisory`는 폐기. 
DS Sync Job은 **01→02→05→06→07→08** 순서로 항상 실행된다.

## 7.2 적재 순서 (원자적 공개)

```
DS 3종 전체 도착
→ staging 3종 생성
→ 계약 검증
→ batch 비공개(loading) 상태 생성
→ candidate 행
→ evidence 행
→ candidate-ghsa-map 행
→ 적재 후 reconciliation
→ batch completed 전환
→ Web View 가시성 확보
```

Delta Lake의 여러 테이블을 **하나의 물리 트랜잭션으로 묶는다고 가정하지 않는다.** 대신 `status`로 가시성을 제어한다. Evidence가 물리적으로 먼저 존재해도 completed Batch와 join되지 않으므로 Web에는 보이지 않는다.

중간 실패 Batch는 `failed`/`loading`으로 남겨 진단하되 Web에는 노출하지 않는다. **이미 completed인 같은 `batch_id`에 다른 hash가 오면 자동 덮어쓰지 않고 충돌로 격리한다.**

## 7.3 Notebook별 필수 세부 로직

### `01_validate_rereview_contract`

- DS Batch가 정확히 1행인지 확인
- 세 입력의 `batch_id`가 동일한지 확인
- `candidate_count = 0`이면 Candidate/Evidence가 0행인지 확인
- Candidate의 CVE 정책, `score_total = A+B+C`, enum, Trigger 포함관계 검증
- Evidence의 `value_type`에 따라 string 값을 **실제로 parse해본다**
- Reject는 필드 단위 오류 코드와 raw row를 보존

### `02_load_rereview_contract`

- 동일 `batch_id`가 completed로 이미 존재하면 **전체 content hash 비교**
    - 같으면 no-op 성공 / 다르면 `BATCH_CONTENT_CONFLICT`로 실패
- 신규 Batch는 비공개 상태로 만들고 Candidate·Evidence를 각각 key MERGE
- **DS 값을 정규화하거나 설명을 다시 쓰지 않는다**

### `05_validate_rereview_publish_gate`

- staging 검증을 믿고 생략하지 않고 **실제 Gold를 다시 읽어 검산**
- Candidate/Evidence/Mapping의 orphan·duplicate 검사
- `candidate_count`, 후보당 Evidence·Mapping 최소 행 검사
- 실패하면 completed 전환 금지

### `06_validate_publish_views` `[요청사항 반영]`

**이 Notebook은 View를 생성하지 않는다.** Publish View는 Batch마다 구조가 달라지지 않으므로 정의는 Migration `0012__create_publish_contract_v1`이 소유한다. Runtime이 매 Batch마다 `CREATE OR REPLACE VIEW`를 실행하면 계약 변경이 `_schema_migrations` 밖에서 일어난다.

Runtime이 하는 일은 검증뿐이다.

- View 컬럼명·순서·타입을 `schema_version` manifest와 비교 (불일치 = Fatal)
- 이번 Batch의 Candidate/Evidence/Mapping이 View에 예상 건수만큼 노출되는지
- Evidence·Mapping의 orphan 0건
- `status <> 'completed'` 행이 View에 0건

Migration 쪽 View 정의가 지켜야 할 규칙(참고):
- 집계 없는 **명시적 column projection**
- **`SELECT *` 금지** — schema drift가 자동으로 Web에 노출되지 않게
- `publish_rereview_*` 4종은 `status='completed'` INNER JOIN 필수

### `07_finalize_rereview_batch`

- 모든 선행 성공 + gate pass 확인
- **가장 마지막 단일 update**로 completed 처리
- 실패 시 오류 코드·종료시각을 meta에 기록
- **Candidate 수를 임의로 보정하지 않는다**

### `08_reconcile_web_contract`

- completed Batch View가 정확히 1행인지
- Candidate View 고유 ID 수 = `candidate_count`
- Evidence/Mapping View의 모든 행이 Candidate View에 연결되는지
- 실패는 이미 공개된 행을 파괴하지 않고 **운영 경보 + Web sync hold**를 발생

---

# 8. Reconciliation과 Gate

## 8.1 결론

**Reconciliation은 계속 필요하다. 기존 Gold circuit breaker는 형태를 바꾼다.**

이전 circuit breaker는 DE가 직접 만들던 `gold_vuln_daily`와 Silver 행 수를 대조했다. 새 구조에서 그 계산 테이블이 필수 경로에서 사라지므로 같은 검사는 성립하지 않는다.

| Gate | 위치 | 목적 | 실패 시 |
| --- | --- | --- | --- |
| **Source Gate** | Bronze→Silver 전 | 원본 완결성·schema·checksum | 해당 source lane 중단 |
| **Silver Reconciliation Gate** (`validate_silver_release`) | Silver 완료 후 | 행 소실·중복·coverage | DS 입력 View 새 Snapshot 공개 금지 |
| **Gold Contract Publish Gate** (`validate_rereview_publish_gate`) | DS 결과 수신 후 | Batch/Candidate/Evidence/Mapping 완결성 | 해당 DS Batch 공개 금지 |

이름을 `circuit_breaker`로 계속 써도 되지만, 구현 의미는 “Gold 계산 이상 탐지”가 아니라 **“Publish 원자성 보장”**이다. 혼동을 줄이려면 위 괄호 안 이름을 권장한다.

## 8.2 Silver Reconciliation 공식

### GHSA

```
bronze_advisory_count = valid_advisory_count + rejected_advisory_count
```

affected·alias·cvss는 배열 전개 테이블이므로 Bronze Advisory 건수와 같을 필요가 없다. 대신:

- 현재 affected의 모든 `ghsa_id`가 현재 Advisory에 존재
- 현재 alias의 모든 `canonical_key`가 현재 Advisory에 존재
- 현재 cvss의 모든 `ghsa_id`가 현재 Advisory에 존재
- `(business key + valid_from)` 중복 0건
- 동일 business key의 현재 행이 2개 이상 존재하지 않음
- No-CVE rate 급변을 DQ로 기록 (기준선 12.55%, 임계 15%)
- **[WARN]** 동일 CVE가 2개 이상 GHSA에 연결 (§4.5)

### EPSS

```
bronze_valid_count = silver_active_count + valid_but_out_of_scope_count
```

- `silver_epss (cve_id, snapshot_date)` 중복 0건
- `silver_epss`의 모든 CVE가 해당 실행 기준 active set에 속함
- `silver_epss_distribution.total_cve_count = bronze_valid_count`
- active CVE match rate ≥ 정책 임계값 (실측 97.82%, 임계 90%)
- score·percentile 0~1 범위

### KEV

```
event identity = source_commit_sha + cve_id + event_type

new_event_count = applied_event_count + duplicate_or_noop_count + rejected_event_count
```

- watermark 이후 이벤트만 처리
- 같은 event identity 재처리 시 상태 중복 생성 금지
- 현재 상태는 CVE당 최대 1행
- **성공한 MERGE 후에만 watermark 갱신**

#### KEV 카운트 산출 방법

- `new_event_count`, `rejected_event_count`, `applied_event_count`는
각각 Bronze valid staging, reject staging, silver_kev(run_id 태그 기준)에서
13이 직접 카운트한다. 12가 로그로 남긴 값을 신뢰하지 않는다.
- `duplicate_or_noop_count`는 위 세 값을 직접 세지 않고,
검산식을 역산해서 구한다:
duplicate_or_noop_count = new_event_count - applied_event_count - rejected_event_count
- `applied_event_count`는 이벤트가 들어왔다는 사실이 아니라
실제로 silver_kev 상태 변경(open/desc-only update/close)이 일어난
이벤트만 포함한다. 상태 변경 없이 끝난 이벤트(이미 닫힌 CVE에 대한
kev_removed_confirmed 재수신 등)는 duplicate_or_noop_count에 포함된다.

### DS View (release 직전)

- Grain 중복 0건
- `cve_id IS NULL` 0건
- current / lookback 실제 기준일이 Context와 일치

## 8.3 Gold Contract Publish Gate

| 검사 | 통과 조건 |
| --- | --- |
| Batch | `batch_id` 1행, 필수 필드·버전 정상 |
| Candidate PK | `batch_id + candidate_id` 중복 0 |
| Evidence PK | `batch_id + evidence_id` 중복 0 |
| Candidate FK | 모든 Candidate가 해당 Batch에 속함 |
| Evidence FK | 모든 Evidence가 같은 Batch의 Candidate 참조 |
| Candidate Count | 선언값 = 고유 Candidate 수 |
| CVE 정책 | completed Candidate의 `cve_id` non-null·형식 정상 |
| Score | `score_total = A + B + C` |
| Trigger | 비어 있지 않음, 중복 없음, primary가 목록에 포함 |
| Enum·직렬화 | `priority`·`signal`·`value_type`, JSON string 파싱 정상 |
| 시간 | `lookback ≤ signal date`, `observed ≤ selected`, 원천 시각 정상 |
| Evidence | 후보당 최소 1건; 양쪽 값이 모두 NULL인 근거 금지(권장) |
| Mapping | Candidate마다 1개 이상, 동일 key 중복 0, CVE 일치 |
| Publish | View 고유 Candidate 수 = `candidate_count` |

`candidate_count = 0`이면 Candidate·Evidence·Mapping 모두 0행이어야 한다.

## 8.4 실패 범위 4단계 `[요청사항 반영]`

지금까지 “Fatal이면 release 차단”이라고만 적혀 있었는데, **무엇이 어디까지 실패하는지**를 등급으로 못 박지 않으면 구현자가 매번 다르게 판단한다.

| 수준 | 예 | 처리 | 영향 범위 |
| --- | --- | --- | --- |
| **Row Reject** | GHSA 1행의 필수 ID 누락 | 해당 행만 reject 테이블로. lane 계속 진행 | 행 1개 |
| **Notebook Fatal** | EPSS `(cve_id, snapshot_date)` 중복 | 해당 Notebook 실패 | Notebook 1개 |
| **Lane Fatal** | GHSA reconcile 실패 | 해당 source의 **새 Snapshot release 금지** | Source lane 1개 |
| **Release Fatal** | 필요한 source context 불완전 | **DS 새 Snapshot 공개 금지** | DS 공개 |

### 예시로 보는 차이

```
GHSA 10,000건 중 2건 Reject
→ 2건 reject 테이블에 보존
→ 9,998건 Silver 정상 처리
→ 13_reconcile에서 10,000 = 9,998 + 2 확인
→ reject 비율이 정책 임계 이내면 GHSA lane release 가능        ✅
```

```
EPSS snapshot 안에서 (cve_id, snapshot_date) 중복 발생
→ Snapshot 자체의 의미가 정해지지 않음
→ Notebook Fatal
→ EPSS lane release 금지
→ DS는 이전 EPSS Snapshot 기준 Context를 계속 사용            ✅
```

**Row Reject를 Lane Fatal로 승격시키지 않는다.** 몇 건의 malformed advisory 때문에 하루치 전체를 막으면 운영이 불가능해진다. 반대로 Snapshot 정합성이 깨지는 오류를 Row Reject로 처리하면 조용히 잘못된 값이 DS로 흘러간다.

## 8.5 Partial Build 허용 / Partial Release 금지 `[요청사항 반영]`

`02_normalize` 이후 `03`(Advisory) / `04`(Alias) / `05`(Affected)는 병렬 실행된다. Delta는 **테이블 단위로 atomic**일 뿐 이 셋을 하나의 트랜잭션으로 묶지 않는다. 따라서 다음 상황이 실제로 발생한다.

```
03 성공
04 실패      ← alias만 어제 상태
05 성공
```

이때의 원칙을 명문화한다.

> **Partial Silver Build는 허용하되, Partial Release는 금지한다.**
> 

| 항목 | 규칙 |
| --- | --- |
| 이미 성공한 `03`/`05` | **rollback 하지 않는다.** 되돌리는 비용이 크고, 멱등 MERGE이므로 남아 있어도 해롭지 않다 |
| 실패한 `04` | **단독 replay 가능해야 한다.** 새 replay Job `batch_id`를 사용하되 같은 입력 경계를 명시적으로 다시 선택 |
| `13_reconcile_silver` | alias orphan 검사에서 **GHSA lane release를 차단한다** |
| `meta_source_snapshot` | GHSA의 usable snapshot을 **등록하지 않는다** |
| DS 입력 | 이전 GHSA Snapshot 기준 Context가 유지된다 |

이 규칙이 없으면 장애 복구 때 “성공한 것까지 다 지우고 처음부터”를 반복하게 되고, 그 과정에서 SCD2 이력이 오염된다.

## 8.6 Release Gate 추가 검사 항목

Context·release 메커니즘(§4.11)이 생기면서 추가되는 검사다.

| 검사 | 조건 | 등급 |
| --- | --- | --- |
| Context 유일성 | `meta_signal_snapshot_context`에서 `is_current = true`인 행이 **2개 이상** | **Release Fatal** |
| Context 완결성 | `epss_snapshot_date` / `ghsa_snapshot_at` / `kev_snapshot_at`이 모두 NULL | **Release Fatal** |
| Lane freshness | 어느 lane의 마지막 usable snapshot이 정책 임계보다 오래됨 | Warn (또는 정책에 따라 Release Fatal) |
| View grain | DS View Grain 중복 > 0 | **Release Fatal** |
| View CVE 정책 | DS View에 `cve_id IS NULL` 행 존재 | **Release Fatal** |

---

# 9. Notebook 공통 규칙

## 9.1 공통 Parameter Cell

모든 실행 Notebook 최상단에 Fabric Parameter Cell을 둔다.

```
run_id
batch_id
run_mode          INITIAL / DAILY / EVENT / BACKFILL / REPLAY
source            ghsa / epss / kev / ds
snapshot_date
target_cve_ids
is_backfill
```

DS 수신 Notebook에는 추가로 `ds_batch_id`, `input_location`, `expected_schema_version`.

> **`target_cve_ids` 배선 누락은 배포 전 blocker다.** BACKFILL/EVENT 모드 동작이 이 파라미터에 직접 걸려 있다. 7개 중 6개만 연결된 상태를 그대로 배포하면 BACKFILL이 조용히 전량 스캔으로 동작한다.
> 

## 9.2 공통 구현 조건

- 입력 Snapshot과 `as_of`를 **실행 시작 시 고정**하고 처리 중 최신값을 다시 조회하지 않는다.
- 모든 쓰기는 business key 기반 MERGE 또는 명시적 Snapshot 교체로 멱등성을 보장한다.
- `run_id`, `batch_id`, 입력 파일·Snapshot, checksum을 출력 행 또는 메타 테이블에 남긴다.
- Fatal/Warn/Info를 구분한다. **Fatal만 release를 차단한다.**
- Reject에는 원본 식별자·사유 코드·raw payload(또는 위치)를 남긴다.
- **빈 정상 결과와 실패를 구분한다.** Candidate 0건은 정상일 수 있다.
- `DISTINCT`로 원천 중복을 숨기지 않고 먼저 DQ로 검출한다.
- watermark는 결과 MERGE와 검증 성공 뒤에만 갱신한다.
- **Runtime Notebook에서 DDL을 실행하지 않는다.** `CREATE TABLE` / `ALTER TABLE` / `CREATE VIEW` / `DROP TABLE`은 **Migration 전용**이다. `CREATE TABLE IF NOT EXISTS`도 포함이다 — 편의상 넣어두면 스키마 정의가 두 곳에 존재하게 되고, 어느 쪽이 진짜인지 알 수 없게 된다.
- View 정의 변경은 Migration과 `schema_version`으로 관리한다.
- **Notebook UI에서 운영 스키마를 수동 수정하지 않는다.**

---

# 10. Job·Pipeline 오케스트레이션

## 10.0 전체 Job 구조 `[요청사항 반영]`

```
                    ┌─ JOB_GHSA_DAILY ──── GHSA lane release까지만
Bronze ─────────────┼─ JOB_EPSS_DAILY ──── EPSS lane release까지만
                    └─ JOB_KEV_EVENT  ──── KEV  lane release까지만
                              │
                    각 lane이 meta_source_snapshot에 usable snapshot 등록
                              │
                              ▼
                      JOB_SIGNAL_RELEASE
                    14 resolve context → 15 validate → is_current flip
                              │
                              ▼
                             DS
                              │
                              ▼
                    JOB_DS_REREVIEW_SYNC
                    Gold loading → gate → completed
                              │
                              ▼
                             Web

  별도 트리거:  JOB_GHSA_ONLY_PUBLISH  (GHSA lane release 후)
                JOB_CVE_BACKFILL       (new_cve_set 발생 시)
                JOB_REPLAY             (실패 복구 시)
```

**핵심 원칙 2가지**

1. **Source Job은 DS release를 책임지지 않는다.** v6.0에서는 EPSS Job과 KEV Job이 각각 끝에 DS View 갱신을 붙이고 있었는데, 이러면 각 Source Job이 “다른 두 lane의 상태”까지 알아야 하고, KEV 이벤트 하나가 DS release를 실패시키면 KEV Job 자체가 실패로 기록된다.
2. **Silver Job 안에 Gold 작업을 넣지 않는다.** GHSA-only Gold 빌드가 실패해도 GHSA Silver는 성공으로 남아야 한다.

## 10.1 `JOB_GHSA_DAILY`

```
Bronze GHSA 수집 완료 (Source Gate)
→ 01_validate_ghsa
→ 02_normalize_ghsa
→ 02a_build_ghsa_cvss
→ (03_advisory || 04_alias || 05_affected)
→ 07_active_cve_set
→ 13_reconcile_silver (GHSA lane)
→ meta_source_snapshot 등록 (GHSA)
→ [신규 CVE 있으면] JOB_CVE_BACKFILL enqueue
```

`02a` → `03`은 대표 CVSS 주입 의존이 있어 순차. `04`/`05`는 `02` 출력만 필요하므로 `03`과 병렬 가능. `07`은 alias 완료 후.

**여기서 끝난다.** DS release는 이 Job의 책임이 아니다.

## 10.2 `JOB_GHSA_ONLY_PUBLISH` 폐기

## 10.3 `JOB_EPSS_DAILY`

```
Bronze EPSS 수집 완료
→ 08_validate_epss
→ (09_build_silver_epss || 10_build_epss_distribution)
→ 13_reconcile_silver (EPSS lane)
→ meta_source_snapshot 등록 (EPSS)
```

## 10.4 `JOB_KEV_EVENT`

```
새 KEV Event 감지
→ 11_validate_kev
→ 12_build_silver_kev
→ 13_reconcile_silver (KEV lane)
→ watermark 갱신 (RETRYABLE_FAILURE 없을 때만)
→ meta_source_snapshot 등록 (KEV)
```

**KEV 1건 때문에 전체 EPSS를 재처리하지 않는다.** KEV 변경이 시급하면 `JOB_SIGNAL_RELEASE`를 별도로 트리거하면 된다.

## 10.5 `JOB_SIGNAL_RELEASE` (신규) `[요청사항 반영]`

```
각 lane의 release 결과 확인 (meta_source_snapshot)
→ 필수 lane이 전부 usable한가?
     아니면 → Release Fatal, 이전 Context 유지, 종료
→ 14_resolve_signal_snapshot_context
→ 15_validate_ds_signal_view
→ [전부 통과] is_current flip → DS에 새 Context 공개
→ DS 알림 또는 Polling 감지
```

트리거는 **스케줄(예: 각 lane Daily가 끝나는 시간대) 또는 lane 완료 이벤트**로 둔다. 어느 쪽이든 Source Job과 성패가 분리된다.

**이 구조가 주는 것**: 한 Source 장애가 다른 Source Job을 실패시키지 않으면서, **불완전한 조합이 DS로 공개되는 것도 막는다.** 예를 들어 EPSS가 실패한 날에도 GHSA·KEV lane은 정상 release되고, `JOB_SIGNAL_RELEASE`만 “EPSS usable snapshot 없음”으로 멈춘다. DS는 어제 Context를 계속 쓴다.

## 10.6 `JOB_CVE_BACKFILL`

```
new_cve_set (+ 재활성화 CVE)
→ Bronze EPSS 과거 파일 scan (target_cve_ids만)
→ 09_build_silver_epss (BACKFILL)
→ 기존 silver_kev 과거 이력 연결 가능성 확인
→ 13_reconcile_silver (EPSS lane)
→ meta_source_snapshot 등록
```

Backfill도 DS release를 직접 하지 않는다. 다음 `JOB_SIGNAL_RELEASE`가 반영한다.

## 10.7 `JOB_DS_REREVIEW_SYNC`

```
DS completed Batch 3종 도착
→ 01_validate_rereview_contract
→ 02_load_rereview_contract
→ 03_build_candidate_ghsa_map
→ 05_validate_rereview_publish_gate
→ 06_validate_publish_views
→ 07_finalize_rereview_batch
→ 08_reconcile_web_contract
→ Web Sync Worker 알림 또는 Polling 감지
```

**3종 중 하나라도 도착하지 않았으면 시작하지 않는다.** 파일 기반이면 completion manifest를 요구하고, 테이블 기반이면 DS Batch status와 세 개의 expected count를 확인한다.

## 10.8 `JOB_REPLAY`

- 같은 Job의 Activity retry는 Pipeline에서 한 번 생성한 `batch_id`를 유지하고, 새 Source replay Job은 새 `batch_id`를 사용한다. Signal Activity retry는 같은 Pipeline Run ID를 유지하고, 새 Signal Pipeline 실행은 Fabric이 새 `run_id`를 발급한다.
- Silver MERGE와 Gold batch load는 같은 입력에 대해 no-op이어야 한다.
- completed DS Batch의 content가 달라지면 replay가 아니라 **정정 계약**으로 처리한다.
- 영구 오류(`NO_CVE_ID`인 DS Candidate 등)는 무한 재시도하지 않는다.

### Partial replay 규칙 `[요청사항 반영]`

§8.5의 “Partial Build 허용”을 실행 레벨로 옮기면 다음과 같다.

| 상황 | 재실행 범위 |
| --- | --- |
| `04_build_vuln_alias`만 실패 | **`04`만 단독 replay.** `03`/`05` 재실행 불필요 |
| `09_build_silver_epss`만 실패 | `09`만. `10`은 이미 성공했으면 그대로 |
| `13_reconcile_silver` 실패 | 원인 Notebook 수정 후 해당 Notebook + `13` |
| `15_validate_ds_signal_view` 실패 | `14`부터 다시 (Context가 바뀔 수 있음) |
| Gold `02_load` 이후 실패 | Batch가 `loading` 상태로 남아 있으므로 **같은 `batch_id`로 재시도**. `03`부터 |

**단독 replay가 가능하려면 모든 Notebook이 자기 입력을 staging에서 다시 읽을 수 있어야 한다.** `02_normalize_ghsa`의 출력 staging을 실행 후 즉시 삭제하면 `04`만 replay할 수 없다 — staging은 최소 다음 성공 실행까지 보존한다.

---

# 11. 운영 메타데이터

## 11.1 역할 분리 원칙

> **실행 이력과 데이터 시점을 하나의 Meta 테이블에 섞지 않는다.**
> 

| 구성 | Grain | 담당하는 질문 |
| --- | --- | --- |
| `meta_run` | 1 run = 1행 | 이번 실행은 무엇이었고 성공했는가? |
| `meta_batch_run` | batch 단위 | 개별 배치는 어떻게 수행됐는가? |
| `meta_job_run` | job/notebook 단위 | 각 Notebook은 어떻게 끝났는가? |
| `meta_watermark` | source/process 단위 | 어디까지 처리했는가? |
| `meta_source_snapshot` | source × snapshot | 사용 가능한 Source Snapshot은 무엇인가? |
| `meta_signal_snapshot_context` | run 1행 | 이번 DS Run은 무엇과 무엇을 비교했는가? |
| `meta_dq_metric` | 검사 1건 | 무엇이 어떤 등급으로 실패했는가? |
| `_schema_migrations` | migration 1행 | DB 구조가 어떻게 변경됐는가? |

Snapshot 정보를 `meta_run`에 계속 추가하지 않고, 반대로 실행 정보·계약 버전을 `meta_signal_snapshot_context`에 중복 저장하지 않는다.

## 11.2 컬럼

| 테이블 | 컬럼 |
| --- | --- |
| `meta_run` | `run_id`, `source_lane`, `run_mode`, `as_of`, `started_at`, `finished_at`, `status`, `schema_version`, `error_code`, `error_message` |
| `meta_batch_run` | `batch_id`, deprecated `run_id`, `job_name`, `source`, `run_mode`, 실행 시각·상태·건수·오류 |
| `meta_job_run` | `source + batch_id + job_name` grain과 실행 결과 |
| `meta_watermark` | `source`, `last_successful_timestamp`, `last_successful_snapshot`, `last_processed_file`, `updated_by_run_id`, `last_reject_class`(`TERMINAL_REJECT`/`RETRYABLE_FAILURE`) |
| `meta_source_snapshot` | §4.10.1 참조 — `source`, `snapshot_id`, 기준시점·상태, `batch_id`, deprecated `run_id` |
| `meta_signal_snapshot_context` | §4.10.2 참조 — `run_id`, Release `batch_id`, 세 Source batch ID, trigger/Fabric 실행, selector, 상태·공개 필드 |
| `meta_dq_metric` | Source `batch_id`, deprecated `run_id`, 검사 결과와 시각 |
| `_schema_migrations` | `version`, `name`, `applied_at`, `applied_by_run_id`, `checksum` |

## 11.3 `schema_version` ≠ `_schema_migrations.version`

```
meta_run.schema_version      = 이 Run이 사용하는 데이터/계약 스키마 버전
_schema_migrations.version   = Lakehouse에 실제 적용된 물리 변경 번호
```

**두 값을 혼용하지 않는다.** Snapshot Metadata 테이블 추가도 일반 Notebook에서 즉석 생성하지 않고 반드시 Migration으로 적용한다. 상세는 `watchback_schema_migration_plan_v6.2.md`.

---

# 12. 실패·경계 시나리오

| 상황 | 처리 |
| --- | --- |
| EPSS 일일 파일 누락 | EPSS lane 실패. **이전 정상 DS 입력 Snapshot 유지** |
| D-30 Snapshot 없음 | 0 대체 금지. missing reason 전달, DS가 Trigger 여부 결정 |
| lookback score = 0 | ratio NULL + `LOOKBACK_ZERO_BASELINE` |
| KEV가 GHSA보다 먼저 도착 | Silver KEV에 보존. active CVE 편입 후 연결 |
| GHSA에 CVE가 뒤늦게 생김 | GHSA-only 최신 목록에서 제거 → active set 편입 → EPSS Backfill → DS 대상 |
| GHSA 배치에 특정 advisory가 안 옴 | **삭제로 해석하지 않는다.** alias·affected를 close하지 않음 |
| DS Batch 3종 일부만 도착 | staging 대기. Gold·View 공개 금지 |
| Candidate 0건 | Batch completed + count 0, 자식 0행으로 정상 공개 |
| Evidence orphan | Batch 전체 Publish 차단 |
| Mapping 0건 | Batch 전체 Publish 차단. Silver alias 또는 DS 계약 확인 |
| 동일 Batch 동일 내용 재전달 | no-op 성공 |
| 동일 Batch 다른 내용 재전달 | conflict 격리. 자동 overwrite 금지 |
| Web sync 실패 | 같은 completed `batch_id` 재조회로 재처리 |
| EPSS 전체 분포 급변 | Silver DQ 경보. 자동 억제 여부는 DS 정책 |
| GHSA-only 행 급증 | **alias close 오작동 의심.** reconciliation 확인 전 Snapshot 교체 보류 |
| KEV heartbeat만 있고 이벤트 없음 | 정상. freshness는 heartbeat로 판정 |
| KEV heartbeat 자체가 끊김 | KEV lane freshness Fatal |

---

# 13. 미결 협의 항목

| # | 항목 | 내용 | 상대 |
| --- | --- | --- | --- |
| 1 | `signal`/`source` 값 매핑 | Gold Evidence(`kev`, `CISA KEV`) ↔︎ Silver(`cisa_kev`, `epss_official`) ↔︎ Web 초안 표기가 3곳 모두 다름. **매핑 테이블 확정 필요** | DS·Web |
| 2 | `priority` 값 체계 | DE/DS 계약 `P0~P3` vs Web 초안 등급 문자열(`"high"`). 현재 문서는 P0~P3 그대로 전달로 설계 — Web 확인 필요 | Web |
| 3 | `trigger_types` 정보 손실 | Web은 `change_type` 단수만 받음. 여러 Trigger 중 대표 하나만 남는 것에 대한 합의 | Web |
| 4 | GHSA-only 처리 정책 | CVE 없는 GHSA(약 12.55%)를 DS가 언젠가 평가할 것인지 | DS |
| 5 | KEV CORE_FIELD에 `date_added` 미포함 | `date_added` 변경 시 새 버전을 만들지 않는데, 이것이 의도인지 | DS·Function |
| 6 | KEV heartbeat 신호 | 무변화 실행 시 freshness 신호를 어떻게 받을지 — **아직 한 번도 요청한 적 없음** | Function 개발자 |
| 7 | `cwes` 항상 존재 보장 | KEV `data.cwes` 필드의 always-present 여부 | Function 개발자 |
| 8 | `kev_removed_confirmed` 실샘플 | 실제 delisting 이벤트 샘플 미확보 → SCD2 close 경로 미검증 | Function 개발자 |
| 9 | DS Snapshot 고정 방식 | DS가 View를 읽는 시점 고정 방법과 완료 신호 프로토콜 | DS |
| 10 | Publish View 물리 형태 | Fabric Lakehouse Spark View가 SQL analytics endpoint에 노출되는지. 미노출이면 T-SQL View 또는 물리 테이블로 전환 필요. **결과에 따라 Migration 0012의 DDL이 달라진다** | **DE 내부 검증 필요 (Phase 3 착수 전)** |
| 12 | CVSS 테이블 물리명 | ~~`silver_advisory_ghsa_cvss` vs `silver_ghsa_cvss`~~ — §0.4-(1)에서 `silver_ghsa_cvss`로 확정 완료(migration 0006 실배포 기준) | **해결됨** |
| 13 | DS View release 방식 | `is_current` flip 방식 vs run_id 누적 노출 방식 — §0.4-(2) | **DS 확인** |
| 11 | 레거시 Gold 소비자 | `gold_vuln_*`, `publish_risk_*`의 실제 소비자 존재 여부 | Web·내부 |

---

# 14. 구현 순서

## Phase 0 — 배포 전 blocker 해소

1. `target_cve_ids` 파라미터 배선 완료 (§9.1)
2. Azure CLI `CERTIFICATE_VERIFY_FAILED` 해결
3. `deploy_medallion.ps1` 복원
4. Web 전달 컬럼 명명(`run_id` vs `batch_id`) 확정 (§2.2 기준으로 정리)

## Phase 1 — Silver 기준선 확정

1. CVSS 버전별 테이블 + Advisory 대표값 컬럼 (**Migration 0004**) → `02a` 구현, `03` 수정
2. affected SCD2 전환 + `range_idx`/`vulnerable_functions` 제거 (**0005**) → `05` 수정
3. alias SCD2 전환 (**0006**) → `04` 수정
4. `active_cve_set` 상태 컬럼 + KEV 이벤트 계보 + `batch_id` 통일 (**0007**) → `07`, `12` 수정
5. `13_reconcile_silver` source별 공식·lane 분리 구현
6. `silver_package` / `06_build_package` **참조 제거 + Pipeline 제거** (DROP은 아직 안 함)

## Phase 2 — DS 입력

1. Snapshot Meta 2종 (**0008**)
2. DS Signal View 계약 생성 (**0009**) — **View DDL은 여기서만**
3. `14_resolve_signal_snapshot_context` 구현
4. `15_validate_ds_signal_view` 구현 (release flip 포함)
5. `JOB_SIGNAL_RELEASE` Pipeline 구성
6. 실제 current/lookback 샘플로 Grain 중복 검사
7. D-30 결측 / CVE 다중 GHSA / GHSA 다중 package 케이스를 DS와 함께 검증
8. DS가 읽는 Snapshot 고정 방식·완료 신호 합의

## Phase 3 — Gold 수신·Publish

1. Gold 계약 테이블 (0010)
2. contract validation + 멱등 load 구현
3. Publish View 3종 + schema manifest (0011) — View DDL은 여기서만
4. 06_validate_publish_views 구현 (생성 아님)
5. Web Backend의 한 Batch 트랜잭션 동기화 검증

## Phase 4 — 레거시 정리

1. `silver_package`, 구형 Gold 테이블·Publish View의 실제 소비자 조회
2. 소비자 없으면 **스케줄부터 중단**
3. 한 운영 주기 관찰
4. Migration 0013 정리 후 **Migration 0014**로 Source batch/Signal run 호환 분리
5. `gold_circuit_breaker_check` 삭제 → 두 validation gate로 교체

---

# 15. 테스트 승인 기준

## Silver

- GHSA Raw = valid + reject
- EPSS Raw valid = active stored + out-of-scope
- KEV new events = applied + no-op + reject
- 모든 SCD2 business key의 현재행 최대 1개
- `silver_package` 참조 0건
- `silver_ghsa_cvss`에 v3.1/v4.0 동시 존재 케이스가 2행으로 저장됨
- 대표 CVSS가 v3.1 우선 정책대로 선택됨 (v4.0 점수가 더 높아도)
- DS View Grain 중복 0건
- current / lookback 실제 기준일이 Context와 일치하고 추적 가능
- 2026-06-15 EPSS 모델 버전 변경일이 `is_systemic = true`로 판정됨
- **`affected_range`가 NULL인 조합을 두 번 실행해도 행이 늘어나지 않음** (NULL-safe MERGE 검증)
- **`range_idx` / `vulnerable_functions` 컬럼이 물리 테이블에 존재하지 않음**
- **alias에서 CVE가 사라진 GHSA를 재관측하면 해당 alias 행이 close됨**
- **CVE가 alias에서 빠지면 `active_cve_set.is_active = false`가 되고, 다음 EPSS DAILY scope에서 제외됨**
- **EPSS 스냅샷에 인위적 중복을 넣으면 Notebook Fatal로 lane release가 차단됨**
- **`kev_removed_confirmed` 처리 후 `false` 행이 생기지 않고, as-of 조회 결과가 0행이 됨**
- **`is_current = true`인 Context가 항상 정확히 1행**
- **`15` 검증 실패 시 `is_current`가 flip되지 않고 DS가 이전 Context를 계속 봄**
- **`04`만 실패시켰을 때 `03`/`05` 결과가 보존되고 `04` 단독 replay로 복구됨**

## Gold

- Candidate 1건에 Evidence 여러 행 연결 가능
- Candidate View에서 Evidence 수로 인한 중복 0건
- Candidate 1건에 GHSA는 정확히 1개 (`ghsa_id`가 Grain 문맥)
- `candidate_count`와 Candidate View 고유 수 일치
- CVE 없는 GHSA도 Candidate View에 들어감 (`cve_id`는 NULL)
- incomplete/failed Batch가 모든 Publish View에서 0행
- 동일 completed Batch 재조회 결과 동일

## 운영

- 실패 후 replay가 중복 행을 만들지 않음
- watermark가 실패 처리 뒤 전진하지 않음
- View schema와 `schema_version` manifest 일치
- 신규 Migration이 멱등 실행됨
- Web이 Candidate·Evidence·Mapping을 한 트랜잭션으로 동기화함

---

# 16. 최종 원칙

1. Bronze는 원본을 잃지 않는다.
2. Silver는 소스 의미를 정제하고 **시간축을 책임진다.**
3. DS는 후보 판단과 설명을 책임진다.
4. Gold는 DS 결과를 바꾸지 않고 **검증·보존·공개**한다.
5. CVE Candidate와 GHSA-only Advisory를 서로 다른 경로로 관리한다.
6. 배열 관계는 Web 계약에서 **행 단위 Bridge**로 푼다.
7. 완료되지 않은 여러 테이블을 Web에 부분 공개하지 않는다.
8. Reconciliation은 제거하지 않고 **계층별 Gate로 분리**한다.
9. 없는 값을 만들지 않는다. **결측은 결측으로 전달한다.**
10. 스키마·Notebook·Pipeline 변경은 코드와 Migration 이력으로 재현 가능해야 한다.
11. **Partial Build는 허용하고 Partial Release는 금지한다.**
12. **DDL은 Migration만 소유한다.** Runtime Notebook은 데이터만 다룬다.
13. **Source Job은 자기 lane까지만 책임진다.** 조합의 공개는 별도 Job이 한다.
14. 실측으로 값이 없는 컬럼은 계약에 넣지 않는다. 필요해지면 그때 Migration으로 추가한다.