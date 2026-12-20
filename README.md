# Watchback

> 코드는 그대로여도 위험은 달라질 수 있다. Watchback은 다시 볼 가치가 생긴 Alert를 놓치지 않게 한다.

Watchback은 해결되지 않고 누적된 **Dependabot Alert**를 지속적으로 관찰하고, EPSS·KEV·CVSS·패치 정보의 변화로 **위험이나 조치 가능성이 달라져 다시 볼 가치가 생긴 항목과 그 이유**를 알려주는 서비스입니다.

- 전체 backlog를 반복 확인하지 않아도 되도록, 변화가 생긴 Alert만 선별하고 근거(evidence)를 함께 제시합니다.
- 저장소 중요도와 조치 가능성을 반영해 재검토 순서를 정하고, 검토·위험 수용 이력을 보존합니다.
- 패키지 단위로 묶은 업데이트 후보를 GitHub PR 생성부터 해결 확인까지 연결합니다.

자세한 문제 정의와 가설은 [PRD](docs/product/prd.md)를 참고하세요.

## 시스템 구성

![Architecture Overview](docs/architecture/arch-overview.png)

```text
[GHSA] [FIRST EPSS] [CISA KEV]
          │  일일 배치 / 단주기 수집
          ▼
Microsoft Fabric ── Bronze(원본) → Silver(정규화·이력화·Snapshot) → DS 분석 → Gold(재검토 후보·근거)
          │  Gold Publish View (SQL Analytics Endpoint)
          ▼
Gold Sync Worker ─▶ PostgreSQL ◀─ Dependabot Sync Worker ◀─ GitHub Dependabot API
                        ▲
                        │
               FastAPI Backend ◀──▶ Next.js Frontend
               (재검토 API · AI 검토 도우미 · GitHub 조치 PR)
```

| 구분 | 기술 |
| --- | --- |
| 데이터 플랫폼 | Microsoft Fabric (Lakehouse, Notebook, Pipeline), PySpark, Delta |
| 운영 DB | Azure Database for PostgreSQL 16, Alembic |
| Backend | Python 3.13, FastAPI, SQLAlchemy |
| Frontend | Next.js 16, React 19 |
| Worker | Azure Container Apps Job (Dependabot Sync, Gold Sync) |
| AI | Azure OpenAI (Responses API, `store: false`) |
| 인프라·CD | Bicep, Azure Container Registry, Key Vault, Managed Identity, GitHub Actions(OIDC) |

외부 데이터 소스와 책임 경계는 [Technical Architecture](docs/architecture/technical-architecture.md)에, Fabric Medallion 상세 설계는 [Medallion 설계서 v6](docs/architecture/medallion-design-document.md)·[확장 설계](docs/architecture/medallion-expand.md)에 정리되어 있습니다.

## 데이터 파이프라인 (Microsoft Fabric)

| 계층 | 내용 | 원본 위치 |
| --- | --- | --- |
| Migration | Lakehouse 스키마·테이블·View를 번호 순서대로 생성 (`gold._schema_migrations`에 checksum 기록) | [`fabric/workspace/migrations/`](fabric/workspace/migrations/) |
| Orchestration | 논리 실행(`run_id`)과 Source Job(`batch_id`)의 lifecycle 관리 | [`fabric/workspace/orchestration/`](fabric/workspace/orchestration/) |
| Bootstrap | 운영 시작 전 Bronze에 쌓인 GHSA·EPSS·KEV 이력 1회 적재 | [`fabric/workspace/transformation/bootstrap/`](fabric/workspace/transformation/bootstrap/) |
| Silver | GHSA·EPSS·KEV 검증 → 정규화 → SCD2 이력화 → Snapshot Context → DS 공개 View | [`fabric/workspace/transformation/silver/`](fabric/workspace/transformation/silver/) |
| Gold | DS rereview 결과(batch / candidate / evidence)와 Web용 Publish View | Migration 0014 이후 |
| Validation | Silver 테이블 점검용 Notebook | [`fabric/workspace/validation/`](fabric/workspace/validation/) |

Silver 실행 흐름:

```text
GHSA: 01 → 02 → 02a / 03 / 04 / 05 → 07 → 13
EPSS: 08 → 09 → 10 → 13
KEV : 11 → 12 → 13

각 lane reconcile 성공 및 snapshot 등록
  → 14 Signal Context 후보 생성(ready)
  → 15 내부 View 검증
  → released + is_current=true 전환
  → DS 공개 View 노출
```

Notebook은 `tools/fabric/deploy_medallion.ps1`로 Fabric Workspace에 API 배포하며, 절차는 [Fabric API 개발 워크플로](docs/engineering/fabric-api-workflow.md)를 따릅니다. 컬럼·소비자 계약은 [`docs/contracts/`](docs/contracts/)가 최종 기준입니다.

## 저장소 구조

```text
watchback/
├── apps/
│   ├── backend/           # FastAPI 재검토 API, AI 검토 도우미, GitHub 조치 (Alembic Migration 포함)
│   ├── frontend/          # Next.js 대시보드·재검토 목록/상세·조치 화면
│   ├── dependabot-sync/   # GitHub Dependabot Alert → PostgreSQL 동기화 Worker
│   ├── gold-sync/         # Fabric Gold Publish View → PostgreSQL 동기화 Worker
│   └── kev-ingestor/      # CISA KEV 수집기 (Azure Functions, 예정)
├── fabric/workspace/      # Fabric에 배포하는 Notebook 원본 (migrations, orchestration, transformation, validation)
├── infra/azure/           # Bicep 인프라 정의와 배포 스크립트
├── docs/
│   ├── product/           # PRD, 백로그, Sprint 작업
│   ├── architecture/      # 기술 아키텍처, Medallion 설계서
│   ├── contracts/         # Bronze/Silver/Gold/App 데이터 계약
│   ├── adr/               # 아키텍처 결정 기록
│   └── engineering/       # 저장소 배치 기준, Fabric 작업 절차
├── tools/
│   ├── fabric/            # Fabric Notebook 배포 스크립트
│   └── project/           # Sprint 이슈 생성 도구
└── .github/               # Issue/PR 템플릿, CODEOWNERS, CD 워크플로
```

코드 배치 기준은 [Repository Layout](docs/engineering/repository-layout.md)을 참고하세요.

## 시작하기

### Backend

```bash
cd apps/backend
python3 -m venv .venv && source .venv/bin/activate
python -m pip install -r requirements-dev.txt
python -m uvicorn watchback_backend.main:app --reload --app-dir src
# Swagger UI: http://localhost:8000/docs
```

Azure 개발 DB에 연결해 실행하려면 `az login` 후 `bash scripts/run-azure-dev-db.sh --reload`를 사용합니다. 접속 문자열과 토큰은 Key Vault에서 실행 시 주입되며 파일에 저장하지 않습니다. 자세한 내용은 [Backend README](apps/backend/README.md)를 참고하세요.

### Frontend

```bash
cd apps/frontend
npm install
npm run dev
```

### Worker

| Worker | 필수 환경변수 | 문서 |
| --- | --- | --- |
| Dependabot Sync | `GITHUB_TOKEN`, `DATABASE_URL` | [README](apps/dependabot-sync/README.md) |
| Gold Sync | `FABRIC_SQL_SERVER`, `FABRIC_SQL_DATABASE`, `DATABASE_URL` | [README](apps/gold-sync/README.md) |

### 테스트

각 Python 앱 디렉터리에서 `python -m pytest`를 실행합니다. PostgreSQL 통합 테스트에는 Docker가 필요합니다.

### 인프라 배포

Azure 개발 환경(`koreacentral`, `dev`)은 [`infra/azure/README.md`](infra/azure/README.md)의 Bicep 절차로 배포합니다. `main`에 Backend·Frontend 변경이 병합되면 GitHub Actions가 ACR 이미지 게시와 Container Apps 갱신을 자동으로 수행합니다.

## 문서

| 문서 | 내용 |
| --- | --- |
| [PRD](docs/product/prd.md) | 제품 문제, 사용자, 목표와 경계 |
| [Product Backlog](docs/product/product-backlog.md) · [SP1 Backlog](docs/product/sp1-backlog.md) | 기능 백로그와 Sprint 1 작업 |
| [Technical Architecture](docs/architecture/technical-architecture.md) | 데이터 소스, 구성요소, 시스템 흐름 |
| [Medallion 설계서 v6](docs/architecture/medallion-design-document.md) | Fabric Bronze/Silver/Gold 실행 계약 |
| [데이터 계약](docs/contracts/README.md) | Silver·Gold·App 계약 문서 목록 |
| [ADR](docs/adr/README.md) | 아키텍처 결정 기록 |
| [Fabric API 워크플로](docs/engineering/fabric-api-workflow.md) | Fabric Notebook 배포·검증 절차 |

## 팀과 협업

| 팀 | 역할 | Issue 접두어 |
| --- | --- | --- |
| Product | 제품 요구사항과 백로그 | `[PRODUCT]` |
| DE | Fabric 수집·Silver/Gold 파이프라인 | `[DE]` |
| DS | 위험 변화 분석과 재검토 후보 선정 | `[DS]` |
| Web | Backend·Frontend·Worker·인프라 | `[WEB]` |

- 작업은 GitHub Issue 템플릿(`.github/ISSUE_TEMPLATE/`)으로 등록하고, 브랜치에서 작업한 뒤 PR로 `main`에 병합합니다.
- 비밀값(토큰, 접속 문자열)은 Git이나 파라미터 파일에 저장하지 않고 Key Vault·Managed Identity를 사용합니다.
- 스키마를 변경할 때는 Migration Notebook과 관련 계약 문서를 같은 변경에서 갱신합니다.
