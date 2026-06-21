# Mobile Refactor Roadmap

Generated: 2026-06-18

## Scope

This plan covers the remaining cleanup after the first architecture pass:

1. Move business/data state out of `setState`.
2. Split oversized trip presentation files into focused widgets and controllers.

## 3. Replace Business `setState`

Goal: screens keep only ephemeral UI state locally. Fetched data, mutations, optimistic updates, and error/loading state should live in Riverpod Notifiers.

### Phase 1: Current User and Role State

- Target files:
  - `lib/presentation/trips/screens/tabs/trip_dashboard_tab.dart`
  - `lib/presentation/trips/screens/tabs/trip_schedule_tab.dart`
  - `lib/presentation/trips/screens/tabs/trip_wishlist_tab.dart`
  - `lib/presentation/trips/screens/tabs/trip_expenses_tab.dart`
  - `lib/presentation/trips/screens/trip_schedule_detail_screen.dart`
- Move `_currentUserId`, `_currentUserRole`, `_isOwner`, `_isViewer` derivation into a small provider/helper fed by `TripWorkspace`.
- Validation:
  - Owner/viewer buttons remain hidden or shown correctly.
  - Logged-out route guard still redirects before protected screens render.

### Phase 2: Schedule and Wishlist Mutations

- Target files:
  - `trip_schedule_tab.dart`
  - `trip_wishlist_tab.dart`
  - `trip_schedule_detail_screen.dart`
- Move vote toggles, wishlist promotion, schedule create/update/delete, and linked place writes into `TripScheduleViewModel` or a new `WishlistViewModel`.
- Keep optimistic updates in Notifiers and rollback on `Result.failure`.
- Validation:
  - Vote chips update immediately and survive refresh.
  - Adding a Google-linked schedule still creates the place marker and cover memo.
  - Schedule detail edits refresh workspace state without full app navigation.

### Phase 3: Expense and Photo Mutations

- Target files:
  - `trip_expenses_tab.dart`
  - `add_expense_screen.dart`
  - `trip_photos_tab.dart`
- Move deposit/settlement updates and participant writes behind repository methods.
- Keep selected image/picker state local, but move uploaded photo list mutation into `PhotoListViewModel`.
- Validation:
  - Expense settlement status changes are reflected in the tab and schedule detail.
  - Photo upload adds the new photo to the grid and workspace cache.

## 4. Split Oversized Trip Files

Goal: keep each screen file focused on composition. Extract repeated card sections, dialogs, and operation-heavy logic.

### Phase 1: `trip_schedule_detail_screen.dart`

- Extract widgets:
  - `ScheduleDetailHeader`
  - `ScheduleLinkSection`
  - `ScheduleExpenseSection`
  - `SchedulePhotoSection`
  - `SchedulePlaceHero`
- Extract helpers:
  - place cover URL resolution
  - external search URL builders
  - schedule memo/link parsing reuse from `schedule_ui_helpers.dart`
- Stop condition:
  - screen file is mostly state wiring and section composition.

### Phase 2: `trip_schedule_tab.dart`

- Extract widgets:
  - day selector/header
  - confirmed schedule card
  - wishlist card
  - empty state
- Move Google search/add schedule side effects into a Notifier or dedicated add-schedule controller.
- Stop condition:
  - tab file contains no raw Supabase writes.

### Phase 3: `trip_wishlist_tab.dart`

- Extract widgets:
  - wishlist place card
  - shopping mode panel
  - vote chip row
  - Google search results list
- Reuse the same cover URL helper as schedule detail/tab.
- Stop condition:
  - tab file owns layout mode only; mutations live in Notifiers.

### Phase 4: `trip_dashboard_tab.dart`

- Extract widgets:
  - dashboard hero
  - weather/exchange summary
  - member/invite panel
  - place preview sections
- Move invite creation into `TripRepository` and a dashboard viewmodel method.
- Stop condition:
  - no direct Supabase access remains in the dashboard tab.

## Verification Gates

- `fvm flutter analyze`
- `fvm flutter test`
- Manual smoke on simulator:
  - login
  - trip list
  - workspace tab switching
  - invite link creation/acceptance
  - schedule add/edit
  - wishlist vote
  - expense edit
  - photo upload

## Risk Notes

- `setState` removal should be incremental. Do one tab at a time and keep rollback behavior explicit.
- Avoid broad visual redesign during decomposition; extract widgets without changing layout first.
- Keep Korean copy and mobile density unchanged unless the specific subtask asks for UX changes.
