# 글로벌 여행 백엔드 계약과 운영 절차

## 1. 범위와 상태

이 문서는 `.worktrees/global-trip-backend`에 구현된 여섯 개의 `20260911` 마이그레이션, GeoNames 카탈로그 가져오기, 기존 `google-places` Edge Function의 호환 확장에 대한 인수 계약이다. 애플리케이션은 기존 `trips`, `places`, `schedules`, `expenses`, `expense_participants`를 계속 읽을 수 있다. 새 기능은 관계형 테이블, 사이드카 원장, RPC로 추가된다.

여기서는 프로덕션 적용을 수행하지 않았고, 적용 권한도 부여하지 않는다. 프로덕션 연결 문자열, API 키, JWT, 서비스 역할 키, Google 키 같은 런타임 자격 증명은 문서, 로그, 증빙 파일에 넣지 않는다. 기존 Kakao와 모바일 변경은 `/Users/beomseok/Desktop/프로젝트/trip/.worktrees/kakao-login`, `kakao-talk-login`, `ios-in-app-login`, `mobile-only-invites`, `mobile-release-verify` 같은 별도 worktree의 작업이며 이 백엔드 산출물에 포함되지 않는다.

기준 소스 경로는 다음과 같다.

* 마이그레이션: `supabase/migrations/202609110001_global_reference_catalog.sql`부터 `supabase/migrations/202609110006_google_places_city_identity.sql`
* Google 계약: `supabase/functions/google-places/google_places_contract.ts`, `supabase/functions/google-places/google_places_handler.ts`, `supabase/functions/google-places/google_places_google_adapter.ts`, `supabase/functions/google-places/google_places_supabase_adapter.ts`, `supabase/functions/google-places/index.ts`
* 카탈로그: `supabase/data/geonames/manifest.json`, `supabase/data/geonames/README.md`, `supabase/data/geonames/LICENSE.txt`, `supabase/scripts/import_global_reference_catalog.ts`
* 검증기: `supabase/scripts/verify_catalog_http.ts`, `supabase/scripts/verify_global_trip_backend.ts`
* 상위 계약: `/Users/beomseok/Desktop/프로젝트/trip/.omo/backend/global-trip/implementation-plan.md`, `/Users/beomseok/Desktop/프로젝트/trip/.omo/backend/global-trip/currency-conversion-contract.md`, `/Users/beomseok/Desktop/프로젝트/trip/.omo/backend/global-trip/test-support-contract.md`

## 2. 저장 데이터 계약

### 2.1 전역 카탈로그와 목적지 식별자

`currency_catalog`는 ISO 형식의 3자 통화 코드, 소수 자릿수 `exponent` 0부터 4, 활성 여부를 보관한다. KRW와 JPY는 0, CHF, EUR, GBP, USD는 2, KWD는 3이다. `country_catalog`는 ISO 2자 국가 코드, 영문명, 선택용 기본 통화를 보관한다. 기본 통화는 제안 메타데이터일 뿐 정산 환율이 아니다.

`city_catalog`의 앱 식별자는 `city_id` UUID다. 공급자 식별자나 표시 이름을 앱 식별자로 쓰지 않는다. 행은 출처, 출처 도시 ID, 국가, 행정구역, 이름과 별칭, 좌표, IANA 시간대, 인구, 카탈로그 버전을 가진다. `(source, source_city_id)`가 유일하며 GeoNames UUID는 `geonames:<source_city_id>`에서 결정적으로 생성된다. `city_aliases` 검색은 국가 범위 안에서만 수행된다. `catalog_versions`는 출처와 버전, manifest SHA256, 건수, 현재 버전을 기록한다.

`destination_identities`는 사용자가 확인한 스냅샷이다.

* `scope=city`: 카탈로그 `city_id`와 국가, 도시명, 좌표, IANA 시간대를 복사한다. 이후 표시 이름이 같아도 이 UUID가 정체성이다.
* `scope=country`: 국가만 저장하며 도시, 행정구역, 좌표, 시간대, 공급자 ID, 원시 라벨은 모두 null이다.
* `scope=unresolved`: 국가와 비어 있지 않은 `raw_label`을 저장하고 도시 ID와 좌표를 만들지 않는다. Google 또는 수동 입력의 선택적 IANA 시간대는 허용된다.

Google 장소 ID의 비어 있지 않은 값은 전역에서 유일하다. 확인된 스냅샷만 저장하며 검색 응답 자체를 카탈로그 도시로 승격하지 않는다. 카탈로그는 인증 사용자에게 읽기 전용이고, 목적지 확인은 해당 여행의 accepted 멤버만 가능하다.

같은 공급자 ID와 동일한 스냅샷을 다른 여행에서 다시 확인하면 기존 목적지 UUID를 반환한다. 최초 확인자·확인 시각·스냅샷은 덮어쓰지 않는다. 국가, 라벨, 시간대, 출처 등 스냅샷이 서로 다르면 기존 값을 노출하거나 자동 병합하지 않고 `provider_identity_conflict`로 거절한다.

### 2.2 여행 경유지, 일정, 참석

`trip_stops`는 `trip_id`, 확인된 `destination_id`, 0부터 시작하는 `position`, 현지 시작일과 종료일, IANA 시간대, `visit|transit`를 가진다. `(trip_id, position)`은 유일하다. 같은 목적지를 여러 번 넣거나 날짜가 겹치는 것은 허용된다. 날짜는 둘 다 있거나 둘 다 null이어야 하고, 날짜가 있으면 종료일이 시작일보다 빠를 수 없다. 날짜가 없더라도 검증된 IANA 시간대를 보존할 수 있지만 임의의 자정이나 UTC instant를 만들지 않는다.

기존 `places`에는 nullable `destination_id`, `provider`, `provider_place_id`가 추가된다. 기존 장소 UUID와 여행 소유권은 바뀌지 않는다.

기존 `schedules.start_at`은 nullable이다. 한 장소 일정은 `stop_id`만 사용한다. 이동 일정은 서로 다른 `departure_stop_id`와 `arrival_stop_id`를 함께 사용하고 `stop_id`는 null이다. 날짜 미정 일정은 현지 날짜, 시간, instant를 만들지 않는다. 종일 일정은 현지 날짜와 IANA 시간대를 저장하되 시간을 만들지 않는다. 시간이 있는 일정은 현지 날짜, 현지 시간, IANA 시간대와 정확히 일치하는 `timestamptz`를 함께 저장한다. 도착 instant는 출발 instant보다 빠를 수 없다. 위시리스트 확정은 같은 `schedules.id`를 갱신하므로 기존 메모와 투표가 유지된다.

`stop_attendance`와 `schedule_attendance`의 상태는 `planned|attending|declined`다. 경유지 참석 경계는 날짜만 저장할 수 있고, 시간이 있으면 날짜와 IANA 시간대가 필요하다. 양쪽 시간이 있으면 UTC 순서도 유효해야 한다. 멤버십이나 `joined_at`으로 참석을 추론하지 않는다. 모든 accepted 멤버는 공유 참석 상태를 읽지만 각 사용자는 자기 행만 기록하거나 바꾼다. owner와 editor도 다른 사람의 참석을 대신 확정할 수 없다. 참석 변경과 탈퇴는 기존 비용 분할을 다시 계산하지 않는다.

### 2.3 통화와 비용

v2 정산의 권위 값은 정수 minor unit이다. `expense_currency_ledger`는 원금 `original_amount_minor`, 원통화, 기준통화 금액과 통화, 직접 환율 `fx_to_base`, 출처를 보관한다. `expense_participant_minor`의 합은 원장의 `base_amount_minor`와 같아야 한다. 기존 decimal 열은 호환 표시용이다.

`fx_kind` 계약은 다음과 같다.

* `same_currency`: 원통화와 기준통화가 같고 환율은 정확히 1이며 공급자와 시각 필드는 null이다.
* `reference`: 공급자, `quoted_at`, `rate_date`, `fetched_at`가 모두 필요하다.
* `manual_actual`: 공급자와 시각 필드는 null이며 인증 사용자가 명시적으로 확정한다. 자동 환율 갱신으로 바뀌지 않으며, 변경은 `update_expense_v2_amounts`를 통한 새 명시적 확정으로만 가능하다.
* `legacy_unknown`: 기존 데이터 표현에만 존재할 수 있다. 새 v2 쓰기에서는 금지된다.

환율이 없거나 0이면 비용으로 꾸미지 않는다. `expense_currency_drafts`에 원금 minor와 참여자 후보를 저장하고, `trip_currency_summary.is_complete`를 false로 만든다. owner 또는 editor가 유효한 환율과 정확한 분할을 넣어 확정할 때만 실제 비용과 원장이 한 트랜잭션에서 생성된다. `usage_type`은 `shared|individual`만 허용되며 v2 RPC로 private 비용을 만들지 않는다. 지급자와 참여자는 모두 현재 accepted 멤버여야 한다.

`confirmed_total_minor`는 여행에 공개된 v2 원장 금액의 합계이며 private 비용은 포함하지 않는다. 공개된 legacy 비용에 원장이 없거나, 참여자 minor가 누락되거나 합계가 원장과 다르거나, 원장 기준 통화가 여행과 다르면 `is_complete=false`다. 계정 삭제로 참여 배분이 제거돼도 원래 비용 총액을 줄이거나 다른 사람에게 자동 재배분하지 않는다. 불완전한 합계를 여행 전체의 확정 정산으로 표시해서는 안 되며, 기존 금액을 별도 조회하고 명시적인 금융 수정·검토를 거쳐야 한다.

기존 생성 열 보존은 마이그레이션 004의 선행 조건이다. 먼저 `expenses.amount_base DROP EXPRESSION`으로 이미 계산된 값을 일반 값으로 물질화한 뒤 `total_amount`, `amount_base`, 참여자 금액을 `numeric(24,4)`, `fx_rate`를 `numeric(30,12)`로 넓힌다. 기존 행을 UPDATE하거나 재계산하거나 출처를 발명하지 않는다. 원장이 없는 legacy 행은 기존 호환 계산을 계속 쓰며, 원장이 있는 v2 행의 금액과 분할을 직접 수정하면 `expense_v2_rpc_required`로 거절된다.

004는 제한된 쓰기 함수의 소유자로 `NOLOGIN`, `NOINHERIT` 역할을 만든다. 적용 계정에는 역할 생성, `BYPASSRLS` 부여, 역할 멤버십 부여 권한이 필요하다. 이 역할을 `authenticated`, `anon`, `authenticator`에 부여하지 않는다. 앱 사용자는 권한 검사를 거치는 공개 RPC로만 v2 금융 값을 바꾼다.

HTTP 검증의 기준 예시는 다음과 같다. 각 원금은 CHF 100.00, EUR 100.00, GBP 100.00, 즉 각각 minor 10,000이다. 환율은 각각 1,600 KRW/CHF, 1,500 KRW/EUR, 1,800 KRW/GBP이고, 기준 금액은 160,000 KRW, 150,000 KRW, 180,000 KRW다. 합계는 정확히 490,000 KRW minor다. 세 비용의 분할을 사용자 UUID 오름차순으로 합산한 값은 `163334/163333/163333`이다. 개별 비용의 minor 분할은 각각 CHF `53334/53333/53333`, EUR `50000/50000/50000`, GBP `60000/60000/60000`이며 각 합은 해당 기준 금액과 일치한다. 값이 가장 작은 KWD 0.001도 original/base minor `1/1`, 호환 decimal `0.001/0.001`로 보존된다.

여행 기준통화는 비용 또는 draft가 있으면 직접 바꿀 수 없다. owner가 preview를 만들어 모든 비용, 원장, 분할, draft 존재 여부를 스냅샷으로 검토한 뒤 apply한다. 새 환율은 기존 기준통화가 아니라 각 불변 원통화에서 새 기준통화로 직접 환산한다. 원금 minor와 원통화는 바뀌지 않는다. 같은 금액 분할은 UUID 순으로 나머지를 배정하고, 불균등 분할은 기존 minor 비율과 소수 나머지, UUID 순서로 배정한다. legacy 비용이 섞이면 `needs_manual_review`이고 자동 apply할 수 없다. preview 이후 데이터가 바뀌거나 draft가 생기면 `base_currency_review_stale`로 전체 적용을 거절한다. 성공한 review를 다시 apply하면 재환산하지 않고 true를 반환한다. 다른 멤버의 private legacy 비용이 있으면 owner에게 그 내용을 노출하지 않고 preview 자체를 거절한다.

같은 사용자의 동일 초안 확정 요청이 겹쳐도 비용은 하나만 생성되고 같은 비용 UUID를 반환한다. 대기 중 다른 요청이 초안을 확정·삭제했다면 확정 매핑을 다시 확인한다. 매핑 없이 삭제된 초안은 `expense_draft_not_found`로 거절하며, 재시도로 기존 환율 스냅샷을 바꾸지 않는다.

### 2.4 개인 방문 기록과 개인정보

`personal_visit_journeys`는 `owner_id`, 선택적 원본 여행, 제목, `day|month|year|unknown` 날짜 정밀도, 전체 기간, 멱등 키를 가진다. `unknown`이면 시작일과 종료일은 모두 null이다. month는 월 첫날부터 말일까지, year는 1월 1일부터 12월 31일까지 저장한다.

`personal_visit_destinations`는 여행별 국가, 행정구역, 도시 UUID와 이름, 좌표, 시간대, 원본 경유지, 현지 날짜를 스냅샷으로 저장한다. 국가만 아는 목적지는 도시 UUID와 좌표가 null이며 국가 집계에만 포함된다. 한 journey에 같은 Lima가 반복돼도 도시와 국가 방문 횟수는 각각 한 번만 증가한다.

수동 방문은 Trip 없이 만들 수 있고 수정과 삭제가 가능하다. 가져온 방문은 사용자가 해당 여행의 accepted 멤버이고, 선택한 모든 경유지가 `visit`이며 본인 참석 상태가 명시적으로 `attending`일 때만 생성된다. planned, declined, transit, 다른 사람의 참석, 멤버십, 일정, 장소, 비용, 시각만으로 방문을 추론하지 않는다. 가져온 스냅샷은 수정할 수 없지만 소유자는 방문 자체를 삭제할 수 있다. 원본 여행 삭제 시 `source_trip_id`만 null이 되고 방문 스냅샷은 남는다. auth 사용자 삭제와 기존 계정 삭제 큐 처리는 소유자의 개인 방문을 제거한다. 테이블 직접 쓰기는 막혀 있고 읽기와 RPC는 owner에게만 보인다.

## 3. 공개 RPC 계약

아래 이름, 인자명, 반환형은 실제 SQL과 일치한다. 별도 표기가 없으면 익명 호출과 `service_role`의 공개 RPC 실행 권한은 없고 `authenticated`만 호출한다.

### 3.1 목적지와 일정

```text
browse_destination_cities(
  p_country_iso2 text,
  p_query text = null,
  p_after_population bigint = null,
  p_after_city_id uuid = null,
  p_limit integer = 30
) -> rows(city_id, country_iso2, admin1_code, admin1_name, name,
          name_ascii, latitude, longitude, timezone, population,
          personal_visit_count, next_after_population, next_after_city_id)

confirm_destination_identity(
  p_trip_id uuid, p_city_id uuid, p_country_iso2 text,
  p_provider_place_id text, p_raw_label text, p_manual_timezone text,
  p_resolution_source text
) -> uuid

upsert_trip_stop(
  p_stop_id uuid, p_trip_id uuid, p_destination_id uuid, p_position integer,
  p_local_start_date date, p_local_end_date date, p_timezone text,
  p_visit_kind text
) -> trip_stops row

reorder_trip_stops(p_trip_id uuid, p_ordered_stop_ids uuid[])
  -> trip_stops rows ordered by position

upsert_schedule_context(
  p_schedule_id uuid, p_trip_id uuid, p_stop_id uuid,
  p_departure_stop_id uuid, p_arrival_stop_id uuid,
  p_local_start_date date, p_local_start_time time, p_timezone text,
  p_start_at timestamptz, p_local_end_date date, p_local_end_time time,
  p_end_timezone text, p_end_at timestamptz, p_status text
) -> schedules row

resolve_google_places_search_context(
  p_trip_id uuid, p_stop_id uuid = null, p_city_id uuid = null
) -> jsonb {"latitude": number|null, "longitude": number|null} 또는 null
```

도시 browse는 인증이 필요하고 국가 코드를 필수로 받는다. query는 trim 후 1자부터 100자, limit은 1부터 50이다. 커서는 population과 city UUID를 함께 주며 정렬은 population 내림차순, city UUID 오름차순이다. `personal_visit_count`는 호출자 본인의 서로 다른 journey 수다. 경유지와 일정 쓰기 및 재정렬은 accepted owner 또는 editor만 가능하다. Google 검색 context 해석은 accepted 멤버만 성공하며 권한이나 ID가 맞지 않으면 null을 반환한다.

### 3.2 참석

```text
set_my_stop_attendance(
  p_stop_id uuid, p_status text,
  p_join_local_date date, p_join_local_time time,
  p_leave_local_date date, p_leave_local_time time, p_timezone text
) -> stop_attendance row

set_my_schedule_attendance(p_schedule_id uuid, p_status text)
  -> schedule_attendance row
```

두 RPC 모두 accepted 멤버가 본인 행만 upsert한다.

### 3.3 비용과 기준통화

```text
create_expense_v2(
  p_trip_id uuid, p_schedule_id uuid, p_place_id uuid, p_title text,
  p_original_amount_minor bigint, p_original_currency text,
  p_base_amount_minor bigint, p_fx_to_base numeric, p_fx_kind text,
  p_provider text, p_quoted_at timestamptz, p_rate_date date,
  p_fetched_at timestamptz, p_paid_by uuid, p_expense_date date,
  p_memo text, p_usage_type text, p_participant_ids uuid[],
  p_participant_amounts_minor bigint[], p_idempotency_key text
) -> expense uuid

save_expense_currency_draft(
  p_trip_id uuid, p_schedule_id uuid, p_place_id uuid, p_title text,
  p_original_amount_minor bigint, p_original_currency text, p_paid_by uuid,
  p_expense_date date, p_memo text, p_usage_type text,
  p_participant_ids uuid[], p_idempotency_key text
) -> draft uuid

finalize_expense_currency_draft(
  p_draft_id uuid, p_base_amount_minor bigint, p_fx_to_base numeric,
  p_fx_kind text, p_provider text, p_quoted_at timestamptz,
  p_rate_date date, p_fetched_at timestamptz,
  p_participant_amounts_minor bigint[]
) -> expense uuid

trip_currency_summary(p_trip_id uuid)
  -> row(base_currency text, confirmed_total_minor bigint,
         draft_count bigint, is_complete boolean)

update_expense_v2_amounts(
  p_expense_id uuid, p_original_amount_minor bigint,
  p_original_currency text, p_base_amount_minor bigint,
  p_fx_to_base numeric, p_fx_kind text, p_provider text,
  p_quoted_at timestamptz, p_rate_date date, p_fetched_at timestamptz,
  p_participant_ids uuid[], p_participant_amounts_minor bigint[]
) -> expense uuid

preview_trip_base_currency_change(
  p_trip_id uuid, p_new_base_currency text, p_rates jsonb
) -> review uuid

apply_trip_base_currency_change(p_review_id uuid) -> boolean
```

비용 생성, draft 저장과 확정, 금액 갱신은 accepted owner 또는 editor가 수행한다. 기준통화 preview와 apply는 accepted owner만 수행한다. 생성과 draft 저장의 멱등 키는 호출자 범위에서 같으며, 같은 키에 다른 payload를 쓰면 `idempotency_conflict`다.

`p_rates`는 여행 원장에 있는 모든 서로 다른 원통화를 정확히 한 번씩 키로 갖고 추가 키가 없어야 한다. 값은 정확히 `fx_to_new_base`, `fx_kind`, `provider`, `quoted_at`, `rate_date`, `fetched_at` 여섯 필드다.

### 3.4 개인 방문과 lifecycle 확장

```text
create_manual_visit(
  p_title text, p_date_precision text, p_start_date date, p_end_date date,
  p_destinations jsonb, p_idempotency_key text
) -> journey uuid

update_my_visit(
  p_journey_id uuid, p_title text, p_date_precision text,
  p_start_date date, p_end_date date, p_destinations jsonb,
  p_idempotency_key text
) -> journey uuid

delete_my_visit(p_journey_id uuid) -> boolean

import_confirmed_trip_visit(
  p_trip_id uuid, p_stop_ids uuid[], p_idempotency_key text
) -> journey uuid

get_my_visit_summary()
  -> jsonb {journeyCount, countries:[{countryIso2,visitCount}],
            cities:[{cityId,countryIso2,visitCount}]}
```

수동 목적지 배열은 비어 있지 않아야 한다. 각 객체의 허용 키는 정확히 `country_iso2`, `city_id`, `raw_label`, `timezone`이다. `country_iso2`는 필수이고 나머지는 선택이다. 카탈로그 도시를 쓰면 국가가 일치해야 하며 카탈로그 좌표와 시간대가 스냅샷된다. `city_id`가 없으면 국가만 저장하거나 `raw_label`과 선택적 IANA 시간대를 저장한다.

마이그레이션 005는 기존 lifecycle 서비스 포트를 같은 시그니처로 확장한다. `drain_account_erasure_queues(p_subject_id uuid, p_owned_trip_ids uuid[]) -> boolean`은 개인 방문을 함께 삭제하고, `account_erasure_queue_residue(p_subject_id uuid, p_owned_trip_ids uuid[]) -> boolean`은 방문 잔여도 검사한다. 이는 앱용 새 API가 아니라 기존 서비스 역할 lifecycle 호출의 연속성이다.

## 4. Google Places 호환 확장

HTTP 표면은 기존 `google-places` Edge Function 하나다. 먼저 Bearer 인증을 확인하고, 입력과 context를 검증한 뒤 quota를 사용한다.

`POST ?action=search` body는 다음과 같다.

```json
{
  "query": "Seoul",
  "maxResultCount": 5,
  "searchKind": "city",
  "context": {
    "tripId": "<uuid>",
    "stopId": "<uuid>",
    "cityId": "<uuid>"
  }
}
```

`query`만 보낸 기존 요청은 그대로 동작하며 `maxResultCount` 기본값은 5다. 허용 범위는 1부터 10이다. `searchKind`는 `place|city`, context에는 `tripId`가 필수이고 stop과 city는 선택이다. 알 수 없는 키, 클라이언트 좌표, 잘못된 UUID는 400이며 quota를 쓰지 않는다. city 검색은 Google 요청에 `includedType: locality`를 더한다. place 검색에 권한이 확인된 stop 또는 city 좌표가 있으면 서버가 반경 50,000m의 원형 `locationBias`를 만든다. 이는 hard boundary가 아니다.

기존 결과 필드 `name,address,lat,lng,category,coverImage,photoName,photoUrl`는 유지된다. 각 결과에 다음 필드만 더한다.

```json
{
  "provider": "google_places",
  "providerPlaceId": "<Google places.id 또는 null>",
  "countryIso2": "KR",
  "admin1Name": "Seoul",
  "cityName": "Seoul",
  "searchContext": null
}
```

주소 구성요소가 없으면 국가, 행정구역, 도시는 null이다. 응답은 IANA 시간대를 주장하지 않는다. Google 결과는 명시적으로 카탈로그 도시를 고르기 전까지 unresolved 목적지다.

`POST ?action=sign`은 `{names:["places/.../photos/..."],width?:64..1600}`을 받고 최대 20개 이름의 중복을 제거해 `{photoUrls,expiry}`를 반환한다. 서명 URL은 사용자에 묶이며 300초 동안 유효하다. `GET ?action=photo&name=...&width=...&expiry=...&nonce=...&signature=...`는 인증, 서명, 만료, photo quota를 확인한 뒤 Google media URL로 302 응답한다.

오류 계약은 JSON이다. 주요 상태는 400 `invalid_request|invalid_action`, 401 `unauthorized`, 403 `invalid_photo_token`, 404 `context_not_found`, 405 `method_not_allowed`, 429 `quota_exceeded`, 502 `upstream_unavailable`, 503 `service_unavailable`이다. 공급자 키, Authorization 헤더, access token은 응답이나 증빙에 기록하지 않는다.

## 5. 로컬 적용과 검증

### 5.1 격리 원칙과 마이그레이션 순서

저장소 루트는 `/Users/beomseok/Desktop/프로젝트/trip/.worktrees/global-trip-backend`다. 공유 개발 DB나 연결된 프로젝트에서 `db reset`을 실행하지 않는다. 운영자가 `/tmp` 아래에 별도 Supabase CLI 프로젝트 디렉터리를 준비하고, 그 디렉터리의 `supabase/config.toml`에는 다른 로컬 스택과 겹치지 않는 project ID와 포트를 배정해야 한다. 소스의 `supabase` 디렉터리를 그 격리 디렉터리로 복제한 뒤 아래처럼 명시적으로 지정한다. 예시 ID는 계약 테스트가 기록한 격리 경로이며 자격 증명이 아니다.

```sh
cd /Users/beomseok/Desktop/프로젝트/trip/.worktrees/global-trip-backend
export MOYEO_LOCAL_SUPABASE_WORKDIR=/tmp/trip-supabase-st_01a08f6f

supabase start --workdir "$MOYEO_LOCAL_SUPABASE_WORKDIR"
supabase db reset --workdir "$MOYEO_LOCAL_SUPABASE_WORKDIR" --local
supabase status --workdir "$MOYEO_LOCAL_SUPABASE_WORKDIR" -o json
```

`db reset`은 오직 새 격리 스택에서만 허용한다. 적용 순서는 파일명 순서 그대로다.

1. `202609110001_global_reference_catalog.sql`
2. `202609110002_global_trip_itinerary.sql`
3. `202609110003_global_trip_participation.sql`
4. `202609110004_global_trip_currency.sql`
5. `202609110005_personal_visit_history.sql`
6. `202609110006_google_places_city_identity.sql`

001이 카탈로그와 목적지, 002가 경유지와 일정, 003이 참석, 004가 통화, 005가 개인 방문과 개인화 browse, 006이 Google context를 추가한다. 005는 `browse_destination_cities(text,text,bigint,uuid,integer)`의 인자와 반환 시그니처를 바꾸지 않고 body만 개인화한다.

### 5.2 고정 GeoNames 입력

`supabase/data/geonames/manifest.json`은 2026-09-11 `cities500` 스냅샷의 다음 HTTPS 원본과 SHA256을 고정한다.

* `countryInfo.txt`, `https://download.geonames.org/export/dump/countryInfo.txt`, `93bafc525813f22e4711ff9ed6d626343094ce48c26388dc7c49189b3d7d5512`
* `admin1CodesASCII.txt`, `https://download.geonames.org/export/dump/admin1CodesASCII.txt`, `590651498043f674accda2b7f46d21286cda0e290b02f8561c5005eee9a5448c`
* `cities500.zip`, `https://download.geonames.org/export/dump/cities500.zip`, `060245a4f6914e253d87a09a1344ed274c659ba736f5d445ab0c7ca4effeee1e`
* `alternateNamesV2.zip`, `https://download.geonames.org/export/dump/alternateNamesV2.zip`, `cd875d6a58e7efc32b9e26154af0c7f88f6e8ec31cd11ce0144d0edcf79d635a`

PostgreSQL tzdb가 `America/Coyhaique`를 모르는 환경에서는 manifest에 적힌 다음 여덟 source city만 제외한다. 다른 시간대로 치환하지 않는다.

```text
3874982 America/Coyhaique
3874997 America/Coyhaique
3885847 America/Coyhaique
3894426 America/Coyhaique
3894483 America/Coyhaique
3895113 America/Coyhaique
3950166 America/Coyhaique
3969755 America/Coyhaique
```

원본 252개 국가와 235,735개 도시 중 이 환경의 가져오기 결과는 235,727개 도시다. 최소 gate는 국가 240개, 도시 100,000개다. 파일 바이트를 변환하지 말고 한 디렉터리에 내려받은 뒤 실행한다.

```sh
cd /Users/beomseok/Desktop/프로젝트/trip/.worktrees/global-trip-backend
MOYEO_LOCAL_SUPABASE_WORKDIR=/tmp/trip-supabase-st_01a08f6f \
  bun supabase/scripts/import_global_reference_catalog.ts \
  --input-dir /tmp/trip-geonames-2026-09-11 \
  --manifest supabase/data/geonames/manifest.json \
  --local-only
```

가져오기는 digest, TSV, 국가, 행정구역, 통화, IANA 시간대, 중복, 고아 별칭을 검사하고 한 DB 트랜잭션으로 반영한다. 재실행은 멱등이다. 이전 GeoNames 버전 행은 참조되지 않을 때만 정리하며 Google 또는 수동 행은 건드리지 않는다. GeoNames CC BY 4.0 표시는 제품과 법적 고지에 유지한다.

프로덕션 모드는 `--project-ref REF`, 동일 값의 `--confirm-project-ref REF`, 런타임 `SUPABASE_DB_URL` 세 조건을 모두 요구한다. 이 문서는 실행을 승인하지 않으며 REF나 연결 문자열 값을 제공하지 않는다.

### 5.3 필수 명령

가져오기 파서와 고정 manifest를 먼저 검사한다.

```sh
cd /Users/beomseok/Desktop/프로젝트/trip/.worktrees/global-trip-backend
bun test --max-concurrency 1 \
  supabase/tests/importer/global_reference_catalog_importer.test.ts
```

격리 DB와 가져온 실제 카탈로그를 대상으로 도메인, 무결성, Google 호환 테스트를 직렬 실행한다.

```sh
MOYEO_LOCAL_SUPABASE_WORKDIR=/tmp/trip-supabase-st_01a08f6f \
  bun test --max-concurrency 1 \
  supabase/tests/integration/global_reference_catalog_schema.test.ts \
  supabase/tests/integration/global_trip_itinerary.test.ts \
  supabase/tests/integration/global_trip_itinerary_integrity.test.ts \
  supabase/tests/integration/global_trip_itinerary_undated_timezone.test.ts \
  supabase/tests/integration/global_trip_participation.test.ts \
  supabase/tests/integration/global_trip_currency.test.ts \
  supabase/tests/integration/global_trip_currency_integrity.test.ts \
  supabase/tests/integration/personal_visit_history.test.ts \
  supabase/tests/google_places_handler_test.ts \
  supabase/tests/google_places_upstream_error_test.ts \
  supabase/tests/integration/google_places_real_http.test.ts
```

Google Edge 파일의 타입 검사를 실행한다.

```sh
deno check \
  supabase/functions/google-places/google_places_contract.ts \
  supabase/functions/google-places/google_places_handler.ts \
  supabase/functions/google-places/google_places_google_adapter.ts \
  supabase/functions/google-places/google_places_supabase_adapter.ts \
  supabase/functions/google-places/index.ts
```

전체 백엔드 테스트는 한 번에 실행한다.

```sh
MOYEO_LOCAL_SUPABASE_WORKDIR=/tmp/trip-supabase-st_01a08f6f \
  bun run test:backend
```

실제 로컬 Auth와 REST, RPC를 쓰는 검증기를 실행한다. evidence 디렉터리에는 비밀 값이 아닌 삭제 가능한 검증 결과만 둔다.

```sh
MOYEO_LOCAL_SUPABASE_WORKDIR=/tmp/trip-supabase-st_01a08f6f \
  bun supabase/scripts/verify_catalog_http.ts \
  --local-only \
  --evidence-dir /tmp/global-trip-backend-evidence

MOYEO_LOCAL_SUPABASE_WORKDIR=/tmp/trip-supabase-st_01a08f6f \
  bun run supabase/scripts/verify_global_trip_backend.ts \
  --local-only \
  --evidence-dir /tmp/global-trip-backend-evidence

git diff --check
```

검증기는 loopback 주소만 허용하고 임시 사용자와 자신이 만든 행만 정리한다. `verify_global_trip_backend.ts`는 `MOYEO_LOCAL_SUPABASE_WORKDIR`가 비어 있거나 `/tmp` 밖이거나 현재 저장소이면 거절한다. 로컬 Google 공급자 fixture를 쓰므로 유료 Google 호출을 증명하거나 프로덕션 배포를 주장하지 않는다.

## 6. 배포 중단, 롤백, 권한 회수

파괴적 down migration은 제공하지 않는다. 적용 전에는 DB 백업, 현재 카탈로그 manifest, 앱과 Edge 버전을 별도로 보존한다. 적용 후 문제가 나면 다음 순서로 roll forward한다.

1. 새 모바일 또는 웹 호출자를 이전 버전으로 되돌려 기존 nullable 추가 열과 기존 비용 읽기를 사용한다.
2. `google-places` Edge Function을 직전 호환 버전으로 재배포한다. 새 검색 필드는 additive이므로 저장 데이터 삭제가 필요 없다.
3. 문제 RPC의 `authenticated` 실행 권한을 시그니처 단위로 회수하는 새 마이그레이션을 적용한다. 조회가 필요하면 SELECT와 읽기 RPC는 유지하고 mutation만 닫는다.
4. 데이터 수정은 원인을 고친 후 새 마이그레이션과 검증된 RPC로 수행한다. 테이블, 원장, review, 개인 방문 스냅샷을 DROP하거나 TRUNCATE하지 않는다.
5. 카탈로그만 되돌릴 때는 이전에 승인한 pinned manifest를 같은 importer로 다시 가져온다. 카탈로그 테이블을 삭제하지 않는다.
6. `schedules.start_at NOT NULL`을 즉시 복원하지 않는다. 날짜 미정 행을 먼저 내보내거나 해소하고 호출자 전환을 확인해야 한다.

긴급 권한 회수는 `BEGIN`, 정확한 `REVOKE EXECUTE ON FUNCTION ... FROM authenticated`, `COMMIT` 형태의 새 마이그레이션으로 남긴다. 대상은 변경 성격에 따라 아래 공개 mutation RPC 중 필요한 시그니처만 선택한다.

```text
confirm_destination_identity(uuid,uuid,text,text,text,text,text)
upsert_trip_stop(uuid,uuid,uuid,integer,date,date,text,text)
reorder_trip_stops(uuid,uuid[])
upsert_schedule_context(uuid,uuid,uuid,uuid,uuid,date,time,text,timestamptz,date,time,text,timestamptz,text)
set_my_stop_attendance(uuid,text,date,time,date,time,text)
set_my_schedule_attendance(uuid,text)
create_expense_v2(uuid,uuid,uuid,text,bigint,text,bigint,numeric,text,text,timestamptz,date,timestamptz,uuid,date,text,text,uuid[],bigint[],text)
save_expense_currency_draft(uuid,uuid,uuid,text,bigint,text,uuid,date,text,text,uuid[],text)
finalize_expense_currency_draft(uuid,bigint,numeric,text,text,timestamptz,date,timestamptz,bigint[])
update_expense_v2_amounts(uuid,bigint,text,bigint,numeric,text,text,timestamptz,date,timestamptz,uuid[],bigint[])
preview_trip_base_currency_change(uuid,text,jsonb)
apply_trip_base_currency_change(uuid)
create_manual_visit(text,text,date,date,jsonb,text)
update_my_visit(uuid,text,text,date,date,jsonb,text)
delete_my_visit(uuid)
import_confirmed_trip_visit(uuid,uuid[],text)
```

읽기 RPC `browse_destination_cities`, `trip_currency_summary`, `get_my_visit_summary`, Google context 해석은 개인정보 노출이나 무결성 문제가 확인된 경우에만 별도로 회수한다. 복구는 결함을 고친 새 순방향 마이그레이션에서 동일한 정확한 시그니처에 권한을 다시 부여한 뒤 전체 검증 명령을 통과시키는 방식으로 한다.

구간·참석 기능의 직접 REST 쓰기까지 중단해야 하면 `trip_stops`, `stop_attendance`, `schedule_attendance`의 해당 DML 권한도 별도로 회수한다. 기존 클라이언트가 사용하는 테이블 권한을 일괄 회수하지 않는다.

## 7. 날짜 미정과 출처 보존

날짜 미정 `trip_stops`는 이미 알려진 유효한 IANA 시간대를 보존할 수 있다. 이는 날짜나 자정 instant를 추론한다는 뜻이 아니다. `global_trip_itinerary_undated_timezone.test.ts`가 이 경계를 검증한다. 가져온 개인 방문은 원본 여행이 삭제된 뒤에도 수동 방문으로 바뀌지 않으며 스냅샷 불변성을 유지한다. 프로덕션 적용은 이 로컬 검증과 별도 절차다.
