# Fabric Transformations

이 폴더는 Bronze 원본을 Silver·Gold 계약 데이터로 변환하는 Runtime Notebook을 둔다.

운영 Runtime은 [`silver/`](silver/)에 있다. Silver의 전체 실행 순서, Notebook별 역할과 용어는 [`silver/README.md`](silver/README.md)를 참고한다.

운영 시작 전 기존 Bronze 이력을 사람이 한 번 적재하는 Notebook은 [`bootstrap/`](bootstrap/)에 모아 두었다. 별도 Pipeline 없이 GHSA, KEV, EPSS 순으로 수동 실행하며 자세한 파라미터와 재실행 규칙은 [`bootstrap/README.md`](bootstrap/README.md)를 따른다.

기존 `gold/` Notebook은 현재 작업 트리에서 삭제·재설계 중이다. 현재 Gold 물리 테이블과 공개 View의 DDL은 `migrations/0004-add-run-lineage-and-web-delivery.ipynb`가 소유하며, 계약은 [`docs/contracts/gold/web-delivery.md`](../../../docs/contracts/gold/web-delivery.md)를 따른다.
