# Watchback Fabric Workspace

이 디렉터리는 Microsoft Fabric에 API로 배포하는 Notebook과 Pipeline 정의의 로컬 원본이다.

## 현재 구성

| 폴더 | 역할 | 먼저 읽을 문서 |
| --- | --- | --- |
| [`migrations/`](migrations/) | Lakehouse 스키마·테이블·View 생성과 변경 | [`migrations/README.md`](migrations/README.md) |
| [`orchestration/`](orchestration/) | 논리 실행과 Source Job의 시작·성공·실패 lifecycle 관리 | [`orchestration/README.md`](orchestration/README.md) |
| [`transformation/silver/`](transformation/silver/) | GHSA·EPSS·KEV 변환, 검증과 DS 공개 | [`transformation/silver/README.md`](transformation/silver/README.md) |
| [`transformation/bootstrap/`](transformation/bootstrap/) | 운영 시작 전 Bronze 이력 1회 적재 | [`transformation/bootstrap/README.md`](transformation/bootstrap/README.md) |
| [`validation/`](validation/) | Silver 테이블 점검 Notebook | - |

현재 저장소에는 `analysis`, `ingestion` 폴더의 Fabric 원본이 없다. 존재하지 않는 실행 경로를 완료된 것으로 가정하지 않는다.

## 처음 확인할 순서

1. `migrations/README.md`에서 필요한 스키마와 적용 순서를 확인한다.
2. `orchestration/README.md`에서 `run_id`, `batch_id` 전달 구조를 확인한다.
3. `transformation/silver/README.md`에서 lane별 Notebook 순서와 공개 조건을 확인한다.
4. 실제 배포·실행은 [`docs/engineering/fabric-api-workflow.md`](../../docs/engineering/fabric-api-workflow.md)를 따른다.
5. 컬럼과 소비자 계약은 [`docs/contracts/`](../../docs/contracts/)를 최종 기준으로 삼는다.

## 공통 원칙

- GitHub 로컬 파일이 코드 원본이고 Fabric 워크스페이스는 실행·검증 환경이다.
- Notebook과 Migration에 환경별 Workspace/Lakehouse ID나 자격 증명을 하드코딩하지 않는다.
- Runtime 데이터 변경과 스키마 변경을 분리한다.
- API 배포 성공과 데이터 검증 성공을 같은 의미로 보지 않는다.
