import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/presentation/global_trip/global_trip.dart';
import 'package:moyeo/presentation/global_itinerary/screens/global_itinerary_screen.dart';
import 'package:moyeo/presentation/global_itinerary/screens/partial_attendance_screen.dart';
import 'package:moyeo/presentation/personal_history/personal_history.dart';
import 'package:moyeo/presentation/personal_history/personal_history_controllers.dart';
import 'package:moyeo/presentation/personal_history/personal_history_state.dart'
    show PersonalHistoryLoadStatus;
import 'package:moyeo/presentation/personal_history/quick_visit_controller.dart';
import 'package:moyeo/presentation/profile/viewmodels/profile_viewmodel.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';
import 'package:moyeo/presentation/visit_map/visit_map.dart';
import 'package:moyeo/presentation/visit_map/visit_map_controller.dart';
import 'package:moyeo/presentation/visit_share/visit_share_screen.dart';

List<RouteBase> globalTripRoutes() => [
  GoRoute(
    path: '/global-trips/new',
    name: 'global-trip-create',
    builder:
        (context, _) => GlobalTripCreateScreen(
          onCreated: (tripId) {
            ProviderScope.containerOf(
              context,
              listen: false,
            ).invalidate(tripListViewModelProvider);
            context.go('/trips/${Uri.encodeComponent(tripId)}');
          },
        ),
  ),
  GoRoute(
    path: '/visits',
    name: 'personal-history',
    builder:
        (context, _) => Consumer(
          builder: (context, ref, _) {
            // Inline deletes do not pop an editor. Only the confirmed removal
            // from a reloaded history can invalidate the underlying map.
            ref.listen(personalHistoryControllerProvider, (previous, next) {
              final id = previous?.deletingJourneyId;
              if (id != null &&
                  previous?.status == PersonalHistoryLoadStatus.loading &&
                  next.status == PersonalHistoryLoadStatus.data &&
                  !next.items.any((item) => item.journey.id == id) &&
                  !next.quickVisits.any((item) => item.cityId == id)) {
                ref.invalidate(visitMapControllerProvider);
              }
            });
            return PersonalHistoryScreen(
              onAddManual: () => _openVisitPage(context, '/visits/new'),
              onOpenJourney:
                  (journey) => _openVisitPage(
                    context,
                    '/visits/edit/${Uri.encodeComponent(journey.id)}',
                  ),
              onOpenQuickVisit:
                  (visit) => context.push(
                    '/visits/quick/${Uri.encodeComponent(visit.cityId)}',
                    extra: visit,
                  ),
              onOrganizeLegacyQuickVisits:
                  () => _openVisitPage(context, '/visits/quick/organize'),
            );
          },
        ),
  ),
  GoRoute(
    path: '/visits/new',
    name: 'past-travel-mode',
    builder:
        (context, _) => PastTravelModeScreen(
          onQuick: () => _openNewVisitChild(context, '/visits/new/quick'),
          onDetailed: () => _openNewVisitChild(context, '/visits/new/detailed'),
        ),
  ),
  GoRoute(
    path: '/visits/new/quick',
    name: 'quick-visit-create',
    builder:
        (context, _) => QuickVisitScreen(
          onPickDestinations:
              (context, current) =>
                  _pickDestinations(context, current, quick: true),
          onSaved: () => _finishVisit(context),
        ),
  ),
  GoRoute(
    path: '/visits/new/detailed',
    name: 'detailed-visit-bulk-create',
    builder:
        (context, _) => DetailedVisitBulkScreen(
          onPickDestinations: _pickDestinations,
          onSaved: () => _finishVisit(context),
        ),
  ),
  GoRoute(
    path: '/visits/quick/organize',
    name: 'legacy-quick-visit-organize',
    builder:
        (context, _) => LegacyQuickVisitOrganizerScreen(
          onSaved: () => _finishVisit(context),
        ),
  ),
  GoRoute(
    path: '/visits/quick/:cityId',
    name: 'quick-visit-edit',
    builder: (context, state) {
      final visit = state.extra! as PersonalQuickCityVisit;
      return QuickVisitScreen(
        visit: visit,
        onSaved: () => _finishVisit(context),
        onAddDateInformation:
            (value) => _openQuickVisitConversion(context, value),
      );
    },
  ),
  GoRoute(
    path: '/visits/quick/:cityId/date',
    name: 'quick-visit-convert',
    builder:
        (context, state) => ManualVisitScreen(
          quickVisit: state.extra! as PersonalQuickCityVisit,
          onSaved: () => _finishVisit(context),
        ),
  ),
  GoRoute(
    path: '/visits/edit/:journeyId',
    name: 'manual-visit-edit',
    builder:
        (context, state) => ManualVisitScreen(
          journeyId: state.pathParameters['journeyId']!,
          onPickDestinations: _pickDestinations,
          onSaved: () => _finishVisit(context),
          onDeleted: () => _finishVisit(context),
        ),
  ),
  GoRoute(
    path: '/visits/map',
    name: 'personal-visit-map',
    builder:
        (context, _) => PersonalVisitMapScreen(
          onOpenCountry:
              (iso2) => _openVisitPage(
                context,
                '/visits/country/${Uri.encodeComponent(iso2)}',
              ),
          onOpenHistory: () => _openVisitPage(context, '/visits'),
          onAddVisit: () => _openVisitPage(context, '/visits/new'),
          onShare: () => context.push('/visits/share'),
        ),
  ),
  GoRoute(
    path: '/visits/country/:countryIso2',
    name: 'personal-visit-country',
    builder:
        (context, state) => CountryVisitDetailScreen(
          countryIso2: state.pathParameters['countryIso2']!,
          onReturnToMap: () => context.go('/visits/map'),
          onOpenJourney:
              (id) => _openVisitPage(
                context,
                '/visits/edit/${Uri.encodeComponent(id)}',
              ),
          onOpenHistory: () => _openVisitPage(context, '/visits'),
        ),
  ),
  GoRoute(
    path: '/visits/share',
    name: 'personal-visit-share',
    builder:
        (_, _) => Consumer(
          builder:
              (_, ref, _) => VisitShareScreen(
                nickname: ref
                    .watch(profileViewModelProvider)
                    .maybeWhen(
                      success: (profile) => profile.name,
                      orElse: () => null,
                    ),
              ),
        ),
  ),
];

List<RouteBase> tripGlobalFeatureRoutes() => [
  GoRoute(
    path: 'route',
    name: 'trip-route-editor',
    builder:
        (_, state) =>
            TripRouteEditorScreen(tripId: state.pathParameters['tripId']!),
  ),
  GoRoute(
    path: 'itinerary',
    name: 'global-itinerary',
    builder:
        (_, state) =>
            GlobalItineraryScreen(tripId: state.pathParameters['tripId']!),
  ),
  GoRoute(
    path: 'attendance',
    name: 'partial-attendance',
    builder:
        (_, state) =>
            PartialAttendanceScreen(tripId: state.pathParameters['tripId']!),
  ),
  GoRoute(
    path: 'visits/import',
    name: 'confirmed-visit-import',
    builder:
        (context, state) => ConfirmTripVisitScreen(
          tripId: state.pathParameters['tripId']!,
          onImported: () => _finishVisit(context),
        ),
  ),
];

Future<List<GlobalDestinationSelection>?> _pickDestinations(
  BuildContext context,
  List<GlobalDestinationSelection> current, {
  bool quick = false,
}) => Navigator.of(context).push<List<GlobalDestinationSelection>>(
  MaterialPageRoute(
    builder:
        (_) => GlobalCityPickerScreen(
          initialSelections: current,
          allowCountryOnly: !quick,
          allowUnresolved: !quick,
          maxSelections: quick ? QuickVisitController.maxCities : null,
        ),
  ),
);

void _openVisitPage(BuildContext context, String path) => context.push(path);

Future<void> _openNewVisitChild(BuildContext context, String path) async {
  final saved = await context.push<bool>(path);
  if (saved == true && context.mounted) {
    context.pop(true);
  }
}

Future<void> _openQuickVisitConversion(
  BuildContext context,
  PersonalQuickCityVisit visit,
) async {
  final converted = await context.push<bool>(
    '/visits/quick/${Uri.encodeComponent(visit.cityId)}/date',
    extra: visit,
  );
  if (converted == true && context.mounted) {
    _returnAfterSave(context);
  }
}

void _finishVisit(BuildContext context) {
  // The writing controller already invalidates history. Refresh the map
  // once here, not on each intermediate pop through the navigation stack.
  ProviderScope.containerOf(
    context,
    listen: false,
  ).invalidate(visitMapControllerProvider);
  _returnAfterSave(context);
}

void _returnAfterSave(BuildContext context) {
  if (context.canPop()) {
    context.pop(true);
  } else {
    context.go('/visits');
  }
}
