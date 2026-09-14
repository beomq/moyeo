# 로컬 여행 삭제 복구

## 원인

도시가 0개라서 삭제가 막히는 앱 조건은 없었다. 로컬 Supabase Edge Runtime이 비활성 상태여서 삭제 함수 요청이 503으로 실패했다. 런타임 활성화 후에는 구버전 런타임의 ES256 사전 JWT 검사 문제로 핸들러 진입이 막혔다.

## 로컬 변경

`/tmp/moyeo-mobile-global-94c524ca/supabase/config.toml`의 Edge Runtime을 활성화하고 `delete-trip-private`만 `verify_jwt=false`로 설정했다. 함수 자체의 `service.authenticate(accessToken)`와 소유자 권한 검증은 유지된다. 인증되지 않은 요청은 404로 거절됨을 확인했다. 운영 설정은 변경하지 않았다.

## 검증

- 실제 앱 저장소 → 로컬 Edge 함수 경로로 전용 여행 생성, 도시 3개 → 0개 → 여행 삭제 성공.
- 직접 재실행 결과: repositoryError null, remainingTripRows 0.
- 삭제 완료 안내와 `/trips` 이동 위젯 회귀를 포함한 직접 검증 4개 통과.
- 전체 Flutter analyze 이슈 없음.
- 테스트 여행 잔여 0개. 기존 사용자 여행은 삭제하지 않았다.
- 사용자의 기존 여행을 실제 시뮬레이터에서 삭제하는 조작은 수행하지 않았다. API 통합과 UI 회귀를 각각 확인했다.

재현 명령:

```sh
MOYEO_LOCAL_SUPABASE_WORKDIR=/tmp/moyeo-mobile-global-94c524ca fvm flutter test --no-pub tool/trip_empty_stop_delete_live_test.dart test/presentation/workspace/global_trip_actions_test.dart
```

앱 제품 코드 변경 없이 로컬 런타임을 복구했으므로 동일 앱에서 삭제를 다시 시도할 수 있다. 로컬 환경을 새로 만들면 위 함수 설정을 다시 준비해야 한다. 커밋·푸시·운영 배포는 하지 않았다.
