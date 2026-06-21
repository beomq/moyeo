import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../core/theme/app_theme.dart';
import '../../widgets/schedule_ui_helpers.dart';

class TripMapTab extends ConsumerStatefulWidget {
  final TripWorkspace workspace;

  const TripMapTab({super.key, required this.workspace});

  @override
  ConsumerState<TripMapTab> createState() => _TripMapTabState();
}

class _TripMapTabState extends ConsumerState<TripMapTab> {
  late final MapController _mapController;
  Place? _selectedPlace;
  String _selectedDay = 'all'; // 'all' or dateKey string (e.g. '2026-06-10')

  @override
  void initState() {
    super.initState();
    _mapController = MapController();
    if (widget.workspace.places.isNotEmpty) {
      _selectedPlace = widget.workspace.places.first;
    }
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  // 지도의 초기 중앙값 연산
  LatLng _getInitialCenter(List<Place> displayPlaces) {
    if (displayPlaces.isNotEmpty) {
      return LatLng(displayPlaces.first.lat, displayPlaces.first.lng);
    }
    if (widget.workspace.places.isNotEmpty) {
      return LatLng(
        widget.workspace.places.first.lat,
        widget.workspace.places.first.lng,
      );
    }
    // 기본값: 도쿄
    return const LatLng(35.6762, 139.6503);
  }

  // 장소 카테고리별 마커 색상 정의
  Color _getCategoryColor(String category) {
    final c = category.toLowerCase();
    if (c.contains('food') ||
        c.contains('restaurant') ||
        c.contains('식당') ||
        c.contains('맛집')) {
      return Colors.orangeAccent;
    } else if (c.contains('hotel') ||
        c.contains('숙소') ||
        c.contains('lodging')) {
      return Colors.purpleAccent;
    } else if (c.contains('cafe') || c.contains('카페')) {
      return Colors.brown;
    } else if (c.contains('shopping') || c.contains('쇼핑')) {
      return Colors.pinkAccent;
    } else {
      return AppColors.primary;
    }
  }

  // 장소 카테고리별 아이콘 정의
  IconData _getCategoryIcon(String category) {
    final c = category.toLowerCase();
    if (c.contains('food') ||
        c.contains('restaurant') ||
        c.contains('식당') ||
        c.contains('맛집')) {
      return Icons.restaurant;
    } else if (c.contains('hotel') ||
        c.contains('숙소') ||
        c.contains('lodging')) {
      return Icons.hotel;
    } else if (c.contains('cafe') || c.contains('카페')) {
      return Icons.local_cafe;
    } else if (c.contains('shopping') || c.contains('쇼핑')) {
      return Icons.shopping_bag;
    } else {
      return Icons.place;
    }
  }

  @override
  Widget build(BuildContext context) {
    final trip = widget.workspace.trip;
    final schedules = widget.workspace.schedules;
    final places = widget.workspace.places;
    final tripStartDate = trip.startDate;

    // 1) 전체 여행 일차 리스트 계산
    final List<DateTime> days = getTripDays(trip.startDate, trip.endDate);

    // 2) 선택된 일차의 확정 일정 필터링 및 정렬
    final daySchedules =
        _selectedDay == 'all'
            ? <ScheduleItem>[]
            : schedules
                .where(
                  (s) =>
                      s.status == 'confirmed' &&
                      scheduleDateKey(s, tripStartDate) == _selectedDay,
                )
                .toList();
    daySchedules.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    // 3) 방문 장소 순서대로 수집
    final dayPlaces = <Place>[];
    for (final s in daySchedules) {
      if (s.placeId != null) {
        final place = places.where((p) => p.id == s.placeId).firstOrNull;
        if (place != null) {
          dayPlaces.add(place);
        }
      }
    }

    // 4) 렌더링할 장소 목록 결정
    final displayPlaces = _selectedDay == 'all' ? places : dayPlaces;
    final initialCenter = _getInitialCenter(displayPlaces);

    // 5) 마커 생성
    final markers = <Marker>[];
    for (int i = 0; i < displayPlaces.length; i++) {
      final place = displayPlaces[i];
      final color = _getCategoryColor(place.category);
      final isSelected = _selectedPlace?.id == place.id;

      // 일차가 선택된 경우 카테고리 아이콘 대신 순서 번호(1, 2, 3...) 표시
      Widget markerChild;
      if (_selectedDay == 'all') {
        markerChild = Icon(
          _getCategoryIcon(place.category),
          color: isSelected ? Colors.white : color,
          size: isSelected ? 24 : 18,
        );
      } else {
        markerChild = Text(
          '${i + 1}',
          style: TextStyle(
            color: isSelected ? Colors.white : color,
            fontWeight: FontWeight.bold,
            fontSize: isSelected ? 18 : 14,
          ),
        );
      }

      markers.add(
        Marker(
          point: LatLng(place.lat, place.lng),
          width: isSelected ? 55 : 42,
          height: isSelected ? 55 : 42,
          child: GestureDetector(
            onTap: () {
              setState(() {
                _selectedPlace = place;
              });
              _mapController.move(LatLng(place.lat, place.lng), 15);
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              decoration: BoxDecoration(
                color: isSelected ? color : Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withAlpha(51),
                    blurRadius: 6,
                    offset: const Offset(0, 3),
                  ),
                ],
                border: Border.all(
                  color: isSelected ? Colors.white : color,
                  width: 2.5,
                ),
              ),
              child: Center(child: markerChild),
            ),
          ),
        ),
      );
    }

    // 6) 경로 Polyline 생성
    final polylines = <Polyline>[];
    if (_selectedDay != 'all' && dayPlaces.length >= 2) {
      polylines.add(
        Polyline(
          points: dayPlaces.map((p) => LatLng(p.lat, p.lng)).toList(),
          color: AppColors.primary,
          strokeWidth: 4.0,
          borderColor: Colors.white,
          borderStrokeWidth: 1.5,
        ),
      );
    }

    return Scaffold(
      body: Stack(
        children: [
          // OpenStreetMap 타일 레이어
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: initialCenter,
              initialZoom: 13,
              minZoom: 3,
              maxZoom: 18,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.moyeo.trip',
              ),
              if (polylines.isNotEmpty) PolylineLayer(polylines: polylines),
              MarkerLayer(markers: markers),
            ],
          ),

          // 상단 플로팅 필터바 & 정보바
          Positioned(
            top: 16,
            left: 16,
            right: 16,
            child: SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 날짜 필터 가로 스크롤 리스트
                  Container(
                    height: 38,
                    margin: const EdgeInsets.only(bottom: 10),
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      itemCount: days.length + 1,
                      itemBuilder: (context, index) {
                        final isAll = index == 0;
                        final String dayKey =
                            isAll ? 'all' : dateKey(days[index - 1]);
                        final String label =
                            isAll
                                ? '전체보기'
                                : '$index일차 (${days[index - 1].month}/${days[index - 1].day})';
                        final isSelected = _selectedDay == dayKey;

                        return GestureDetector(
                          onTap: () {
                            setState(() {
                              _selectedDay = dayKey;
                              _selectedPlace = null;

                              final targetPlaces = isAll ? places : dayPlaces;
                              if (targetPlaces.isNotEmpty) {
                                final target = targetPlaces.first;
                                _mapController.move(
                                  LatLng(target.lat, target.lng),
                                  13,
                                );
                              }
                            });
                          },
                          child: Container(
                            margin: const EdgeInsets.only(right: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            decoration: BoxDecoration(
                              color:
                                  isSelected ? AppColors.primary : Colors.white,
                              borderRadius: BorderRadius.circular(20),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.08),
                                  blurRadius: 4,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                              border: Border.all(
                                color:
                                    isSelected
                                        ? AppColors.primary
                                        : Colors.grey.shade200,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              label,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color:
                                    isSelected
                                        ? Colors.white
                                        : AppColors.textSecondary,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),

                  // 요약 안내 카드
                  Card(
                    elevation: 4,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.info_outline,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _selectedDay == 'all'
                                  ? (places.isEmpty
                                      ? '등록된 방문 장소가 없습니다.'
                                      : '등록된 전체 장소 ${places.length}곳을 탐색해 보세요.')
                                  : (dayPlaces.isEmpty
                                      ? '이 날짜에 확정된 방문 장소가 없습니다.'
                                      : '이날 방문할 ${dayPlaces.length}곳의 동선 경로입니다.'),
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // 하단 디테일 정보 오버레이 카드 (선택된 장소가 있을 시 렌더링)
          if (_selectedPlace != null)
            Positioned(
              bottom: 24,
              left: 16,
              right: 16,
              child: Card(
                elevation: 8,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: _getCategoryColor(
                                _selectedPlace!.category,
                              ).withAlpha(26),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              _selectedPlace!.category,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: _getCategoryColor(
                                  _selectedPlace!.category,
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(
                              Icons.close,
                              size: 18,
                              color: AppColors.textSecondary,
                            ),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            onPressed: () {
                              setState(() {
                                _selectedPlace = null;
                              });
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _selectedPlace!.name,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _selectedPlace!.address,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      if (_selectedPlace!.memo.isNotEmpty) ...[
                        const Divider(height: 20),
                        Row(
                          children: [
                            const Icon(
                              Icons.note_alt_outlined,
                              size: 14,
                              color: AppColors.textSecondary,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                _selectedPlace!.memo.startsWith('[coverImage')
                                    ? '장소 상세 이미지가 첨부되어 있습니다.'
                                    : _selectedPlace!.memo,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textSecondary,
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
