import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:moyeo/core/theme/press_mark.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/models/trip_models.dart';

/// Origin, nine waypoints and a destination is what Google Maps takes in its
/// app. A phone's browser takes five places and drops the rest without a word.
const _appLimit = 11;
const _browserLimit = 5;

typedef RouteStop = ({String title, Place? place});

/// Opens the places of one day in Google Maps, in the order of the list.
class ScheduleRouteButton extends StatelessWidget {
  const ScheduleRouteButton({super.key, required this.stops});

  final List<RouteStop> stops;

  static bool onMap(Place? place) =>
      place != null && (place.lat != 0 || place.lng != 0);

  /// False when the places would not all arrive, or nothing took the link.
  static Future<bool> _launch(Uri url, int places) async {
    final inBrowser = places <= _browserLimit;
    if (defaultTargetPlatform == TargetPlatform.android) {
      // Android treats both external modes alike, so the Maps app is asked for
      // by an address only it takes.
      if (!inBrowser &&
          !await canLaunchUrl(Uri.parse('google.navigation:q=0,0'))) {
        return false;
      }
      return launchUrl(url, mode: LaunchMode.externalApplication);
    }
    if (await launchUrl(url, mode: LaunchMode.externalNonBrowserApplication)) {
      return true;
    }
    return inBrowser &&
        await launchUrl(url, mode: LaunchMode.externalApplication);
  }

  /// 한 곳이면 지금 있는 자리에서 그곳까지의 길이다.
  static Future<void> open(BuildContext context, List<Place> places) async {
    final points = [for (final p in places) '${p.lat},${p.lng}'];
    final url = Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      if (points.length > 1) 'origin': points.first,
      'destination': points.last,
      if (points.length > 2)
        'waypoints': points.sublist(1, points.length - 1).join('|'),
    });
    var opened = false;
    try {
      opened = await _launch(url, places.length);
    } on PlatformException {
      // Android throws where nothing can take an address.
    }
    if (opened) return;
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          places.length > _browserLimit
              ? '구글 지도 앱이 없으면 $_browserLimit곳까지만 열 수 있어요. 앱을 설치해 주세요.'
              : '지도를 열지 못했어요.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final places = [
      for (final stop in stops)
        if (onMap(stop.place)) stop.place!,
    ];
    if (places.isEmpty) return const SizedBox.shrink();
    final unplaced = [
      for (final stop in stops)
        if (!onMap(stop.place)) stop.title,
    ];
    final tooMany = places.length > _appLimit;
    final note = AppTextStyles.caption.copyWith(
      color: AppColors.of(context).textSecondary,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          onPressed: tooMany ? null : () => open(context, places),
          icon: const Icon(Icons.map_outlined, size: 18),
          label: const Text('지도에서 경로 보기'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            foregroundColor: AppColors.of(context).primary,
            side: BorderSide(
              color:
                  tooMany
                      ? AppColors.of(context).border
                      : AppColors.of(context).primary,
            ),
          ).withPressMark(context),
        ),
        if (tooMany) ...[
          Gaps.h6,
          Text('구글 지도는 한 번에 $_appLimit곳까지 열 수 있어요.', style: note),
        ],
        if (unplaced.isNotEmpty) ...[
          Gaps.h6,
          Text('지도에 위치가 없어 빠지는 일정: ${unplaced.join(', ')}', style: note),
        ],
      ],
    );
  }
}
