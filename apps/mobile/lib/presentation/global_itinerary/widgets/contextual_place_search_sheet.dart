import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_schedule.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';
import 'package:moyeo/presentation/common_widgets/app_chip.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/global_itinerary/contextual_place_search_controller.dart';

typedef PlaceSelectionCallback =
    Future<Result<void, Exception>> Function(
      GooglePlaceSearchResult place,
      String? stopId,
    );

typedef ManualPlaceCallback =
    Future<Result<void, Exception>> Function(String name, String? stopId);

/// Stop-aware Google search. Results outside the selected context require an
/// explicit review before they can be saved as unassigned.
class ContextualPlaceSearchSheet extends ConsumerStatefulWidget {
  const ContextualPlaceSearchSheet({
    super.key,
    required this.tripId,
    required this.stops,
    this.initialStopId,
    this.onPlaceSelected,
    this.onManualSave,
  });

  final String tripId;
  final List<TripStop> stops;
  final String? initialStopId;
  final PlaceSelectionCallback? onPlaceSelected;
  final ManualPlaceCallback? onManualSave;

  static Future<void> show({
    required BuildContext context,
    required String tripId,
    required List<TripStop> stops,
    String? initialStopId,
    PlaceSelectionCallback? onPlaceSelected,
    ManualPlaceCallback? onManualSave,
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder:
        (_) => ContextualPlaceSearchSheet(
          tripId: tripId,
          stops: stops,
          initialStopId: initialStopId,
          onPlaceSelected: onPlaceSelected,
          onManualSave: onManualSave,
        ),
  );

  @override
  ConsumerState<ContextualPlaceSearchSheet> createState() =>
      _ContextualPlaceSearchSheetState();
}

class _ContextualPlaceSearchSheetState
    extends ConsumerState<ContextualPlaceSearchSheet> {
  final _query = TextEditingController();
  late final ContextualPlaceSearchArgs _args;

  @override
  void initState() {
    super.initState();
    _args = ContextualPlaceSearchArgs(
      tripId: widget.tripId,
      stops: widget.stops,
      initialStopId: widget.initialStopId,
      onPlaceSelected: widget.onPlaceSelected,
      onManualSave: widget.onManualSave,
    );
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  String _label(TripStop stop) =>
      stop.destination?.cityName ??
      stop.destination?.rawLabel ??
      stop.destination?.countryIso2 ??
      '구간 ${stop.position + 1}';

  Future<void> _select(GooglePlaceSearchResult place) async {
    final close = await ref
        .read(contextualPlaceSearchControllerProvider(_args).notifier)
        .select(place);
    if (close && mounted) Navigator.pop(context);
  }

  Future<void> _confirmUnassigned() async {
    final close =
        await ref
            .read(contextualPlaceSearchControllerProvider(_args).notifier)
            .confirmUnassigned();
    if (close && mounted) Navigator.pop(context);
  }

  Future<void> _manualSave() async {
    final close = await ref
        .read(contextualPlaceSearchControllerProvider(_args).notifier)
        .saveManual(_query.text);
    if (close && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(contextualPlaceSearchControllerProvider(_args));
    final controller = ref.read(
      contextualPlaceSearchControllerProvider(_args).notifier,
    );
    final colors = context.colors;
    final stop = controller.selectedStop;
    return SafeArea(
      child: FractionallySizedBox(
        heightFactor: 0.9,
        child: Padding(
          padding: AppSpacing.all24,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '장소 검색',
                style: AppTextStyles.titleLarge.copyWith(
                  color: colors.textPrimary,
                ),
              ),
              Gaps.h8,
              Text(
                state.global
                    ? '검색 범위 · 전역 검색'
                    : '검색 구간 · ${stop == null ? '미배정' : _label(stop)}',
                key: const Key('place-search-scope'),
                style: AppTextStyles.bodySmall.copyWith(
                  color: colors.textSecondary,
                ),
              ),
              Gaps.h12,
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final item in widget.stops) ...[
                      AppChip(
                        label: _label(item),
                        selected: !state.global && state.stopId == item.id,
                        enabled: !state.saving,
                        onTap: () => controller.selectStop(item.id),
                      ),
                      Gaps.w4,
                    ],
                    AppChip(
                      label: '전역 검색',
                      icon: Icons.public,
                      selected: state.global,
                      enabled: !state.saving,
                      onTap: controller.selectGlobal,
                    ),
                  ],
                ),
              ),
              Gaps.h12,
              TextField(
                key: const Key('contextual-place-query'),
                controller: _query,
                readOnly: state.saving,
                textInputAction: TextInputAction.search,
                onSubmitted: state.saving ? null : controller.search,
                decoration: InputDecoration(
                  hintText: '장소 이름이나 주소',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: IconButton(
                    tooltip: '검색',
                    onPressed:
                        state.loading || state.saving
                            ? null
                            : () => controller.search(_query.text),
                    icon: const Icon(Icons.arrow_forward),
                  ),
                ),
              ),
              if (state.saving) ...[
                Gaps.h8,
                Semantics(
                  liveRegion: true,
                  child: const Text('장소를 저장하고 있어요.'),
                ),
              ],
              if (state.error != null) ...[
                Gaps.h12,
                AppCard(
                  color: colors.dangerLight,
                  padding: AppSpacing.all12,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          state.error == PlaceSearchFailure.save
                              ? '장소를 저장하지 못했어요. 다시 선택해 주세요.'
                              : '장소를 검색하지 못했어요. 검색어와 범위는 그대로 두었어요.',
                          style: AppTextStyles.caption.copyWith(
                            color: colors.danger,
                          ),
                        ),
                      ),
                      if (state.error == PlaceSearchFailure.search)
                        TextButton(
                          onPressed: () => controller.search(_query.text),
                          child: const Text('다시 시도'),
                        ),
                    ],
                  ),
                ),
              ],
              if (state.pendingUnassigned != null) ...[
                Gaps.h12,
                AppCard(
                  key: const Key('outside-scope-review'),
                  color: colors.warningLight,
                  padding: AppSpacing.all12,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '선택한 검색 범위 밖의 장소입니다.',
                        style: AppTextStyles.bodySmall.copyWith(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Gaps.h4,
                      Text(
                        '장소: ${state.pendingUnassigned!.name}\n특정 구간에 연결하지 않고 미배정으로 저장합니다.',
                        style: AppTextStyles.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                      Gaps.h8,
                      Row(
                        children: [
                          TextButton(
                            onPressed:
                                state.saving ? null : controller.cancelUnassignedReview,
                            child: const Text('취소'),
                          ),
                          const Spacer(),
                          FilledButton(
                            onPressed: state.saving ? null : _confirmUnassigned,
                            child: const Text('미배정으로 저장'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
              Gaps.h12,
              if (state.loading)
                const Expanded(
                  child: Center(child: CircularProgressIndicator()),
                )
              else
                Expanded(
                  child: ListView.separated(
                    itemCount: state.results.length,
                    separatorBuilder: (_, __) => Gaps.h8,
                    itemBuilder: (context, index) {
                      final place = state.results[index];
                      final inScope = controller.belongsToSelectedScope(place);
                      return AppCard(
                        padding: AppSpacing.all16,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              place.name,
                              style: AppTextStyles.bodyMedium.copyWith(
                                color: colors.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Gaps.h4,
                            Text(
                              place.address,
                              style: AppTextStyles.caption.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
                            if (widget.onPlaceSelected != null) ...[
                              Gaps.h8,
                              CustomButton.outlined(
                                text: inScope ? '이 구간에 선택' : '미배정 저장 검토',
                                size: ButtonSize.medium,
                                enabled: !state.saving,
                                onPressed: () => _select(place),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ),
              if (widget.onManualSave != null) ...[
                Gaps.h12,
                CustomButton.outlined(
                  text: '직접 입력한 이름으로 미배정 저장',
                  enabled: !state.saving,
                  onPressed: _manualSave,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
