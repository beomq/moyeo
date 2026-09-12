import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/presentation/common_widgets/app_icon_button.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/global_trip/city_picker/global_city_picker_screen.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';
import 'package:moyeo/presentation/global_trip/route_editor/trip_route_editor_controller.dart';

class TripRouteEditorScreen extends ConsumerWidget {
  const TripRouteEditorScreen({super.key, required this.tripId});
  final String tripId;

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final selected = await Navigator.of(
      context,
    ).push<List<GlobalDestinationSelection>>(
      MaterialPageRoute(
        builder:
            (_) => const GlobalCityPickerScreen(
              allowMultiple: false,
              initialSelections: [],
            ),
      ),
    );
    if (selected != null && selected.isNotEmpty && context.mounted) {
      await ref
          .read(tripRouteEditorControllerProvider(tripId).notifier)
          .add(selected.first);
    }
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, TripStop stop) async {
    final values = await showModalBottomSheet<_StopEditValues>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _StopEditSheet(stop: stop),
    );
    if (values != null && context.mounted) {
      await ref
          .read(tripRouteEditorControllerProvider(tripId).notifier)
          .edit(
            stop: stop,
            startDate: values.startDate,
            endDate: values.endDate,
            timezone: values.timezone,
          );
    }
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    TripStop stop,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: const Text('구간 삭제'),
            content: Text('${_name(stop)} 구간을 삭제할까요?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('취소'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(
                  '삭제',
                  style: TextStyle(color: dialogContext.colors.danger),
                ),
              ),
            ],
          ),
    );
    if (confirmed == true && context.mounted) {
      await ref
          .read(tripRouteEditorControllerProvider(tripId).notifier)
          .remove(stop);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(tripRouteEditorControllerProvider(tripId));
    final controller = ref.read(
      tripRouteEditorControllerProvider(tripId).notifier,
    );
    final colors = context.colors;
    final metrics = AdaptiveLayout.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.surface,
        title: const Text('여행 구간'),
        actions: [
          AppIconButton(
            icon: Icons.refresh,
            tooltip: '구간 새로고침',
            onPressed: state.mutating ? null : controller.load,
            isLoading: state.mutating,
          ),
          Gaps.w8,
        ],
      ),
      body:
          state.loading
              ? const Center(child: CircularProgressIndicator())
              : state.error != null && state.stops.isEmpty
              ? AppErrorState(message: state.error!, onRetry: controller.load)
              : Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: metrics.contentMaxWidth,
                  ),
                  child: Column(
                    children: [
                      if (state.error != null)
                        Container(
                          width: double.infinity,
                          padding: AppSpacing.all12,
                          color: colors.dangerLight,
                          child: Text(
                            state.error!,
                            style: TextStyle(color: colors.danger),
                          ),
                        ),
                      if (state.hasOverlap)
                        Container(
                          key: const Key('stop-overlap-warning'),
                          margin: AppSpacing.all24,
                          padding: AppSpacing.all16,
                          decoration: BoxDecoration(
                            color: colors.warningLight,
                            borderRadius: AppDecorations.borderLarge,
                            border: Border.all(color: colors.warning),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.warning_amber_outlined,
                                color: colors.warning,
                              ),
                              Gaps.w12,
                              const Expanded(
                                child: Text(
                                  '같은 날짜에 두 도시가 함께 표시돼요. 이동일의 구간 중첩은 허용됩니다.',
                                ),
                              ),
                            ],
                          ),
                        ),
                      Expanded(
                        child:
                            state.stops.isEmpty
                                ? Center(
                                  child: Text(
                                    '아직 여행 구간이 없어요.',
                                    style: AppTextStyles.bodyMedium.copyWith(
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                )
                                : ReorderableListView.builder(
                                  padding: AppSpacing.all24,
                                  buildDefaultDragHandles: false,
                                  itemCount: state.stops.length,
                                  onReorder:
                                      state.mutating || !state.canMutate
                                          ? (_, __) {}
                                          : controller.reorder,
                                  itemBuilder: (context, index) {
                                    final stop = state.stops[index];
                                    return _StopCard(
                                      key: ValueKey(stop.id),
                                      index: index,
                                      stop: stop,
                                      enabled:
                                          !state.mutating && state.canMutate,
                                      onEdit: () => _edit(context, ref, stop),
                                      onDelete:
                                          () => _delete(context, ref, stop),
                                    );
                                  },
                                ),
                      ),
                      Padding(
                        padding: AppSpacing.all24,
                        child: CustomButton.outlined(
                          key: const Key('add-trip-stop'),
                          text: '도시 검색해서 구간 추가',
                          icon: Icons.add_location_alt_outlined,
                          enabled: !state.mutating && state.canMutate,
                          onPressed: () => _add(context, ref),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
    );
  }
}

class _StopEditValues {
  const _StopEditValues({this.startDate, this.endDate, this.timezone});
  final String? startDate;
  final String? endDate;
  final String? timezone;
}

class _StopEditSheet extends StatefulWidget {
  const _StopEditSheet({required this.stop});
  final TripStop stop;

  @override
  State<_StopEditSheet> createState() => _StopEditSheetState();
}

class _StopEditSheetState extends State<_StopEditSheet> {
  late final TextEditingController _start;
  late final TextEditingController _end;
  late final TextEditingController _timezone;
  String? _startDateError;
  String? _endDateError;

  @override
  void initState() {
    super.initState();
    _start = TextEditingController(text: widget.stop.localStartDate);
    _end = TextEditingController(text: widget.stop.localEndDate);
    _timezone = TextEditingController(
      text: widget.stop.timezone ?? widget.stop.destination?.timezone,
    );
  }

  @override
  void dispose() {
    _start.dispose();
    _end.dispose();
    _timezone.dispose();
    super.dispose();
  }

  String? _value(TextEditingController controller) {
    final value = controller.text.trim();
    return value.isEmpty ? null : value;
  }

  void _save() {
    final startDate = _value(_start);
    final endDate = _value(_end);
    final validation = validateStopDates(startDate, endDate);
    if (!validation.isValid) {
      setState(() {
        _startDateError = validation.startDateError;
        _endDateError = validation.endDateError;
      });
      return;
    }
    Navigator.pop(
      context,
      _StopEditValues(
        startDate: startDate,
        endDate: endDate,
        timezone: _value(_timezone),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.s24,
        AppSpacing.s24,
        AppSpacing.s24,
        MediaQuery.viewInsetsOf(context).bottom + AppSpacing.s24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('구간 수정', style: AppTextStyles.titleMedium),
          Gaps.h8,
          Text(
            '도시별 날짜는 선택 사항이에요. 모르면 비워 두세요.',
            style: AppTextStyles.bodySmall.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
          Gaps.h16,
          TextField(
            key: const Key('stop-start-date'),
            controller: _start,
            decoration: InputDecoration(
              labelText: '시작일 (선택)',
              hintText: 'YYYY-MM-DD',
              errorText: _startDateError,
              border: const OutlineInputBorder(),
            ),
          ),
          Gaps.h12,
          TextField(
            key: const Key('stop-end-date'),
            controller: _end,
            decoration: InputDecoration(
              labelText: '종료일 (선택)',
              hintText: 'YYYY-MM-DD',
              errorText: _endDateError,
              border: const OutlineInputBorder(),
            ),
          ),
          Gaps.h12,
          TextField(
            key: const Key('stop-timezone'),
            controller: _timezone,
            decoration: const InputDecoration(
              labelText: 'IANA 시간대 (선택)',
              hintText: '예: Europe/Rome',
              border: OutlineInputBorder(),
            ),
          ),
          Gaps.h16,
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    setState(() {
                      _start.clear();
                      _end.clear();
                      _startDateError = null;
                      _endDateError = null;
                    });
                  },
                  child: const Text('날짜 미정'),
                ),
              ),
              Gaps.w12,
              Expanded(
                child: FilledButton(
                  key: const Key('save-stop-edit'),
                  onPressed: _save,
                  child: const Text('저장'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StopCard extends StatelessWidget {
  const _StopCard({
    super.key,
    required this.index,
    required this.stop,
    required this.enabled,
    required this.onEdit,
    required this.onDelete,
  });
  final int index;
  final TripStop stop;
  final bool enabled;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final dates =
        stop.localStartDate == null && stop.localEndDate == null
            ? '날짜 미정'
            : '${stop.localStartDate ?? '?'} - ${stop.localEndDate ?? '?'}';
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.s12),
      padding: AppSpacing.all16,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: AppDecorations.borderLarge,
        border: Border.all(color: colors.border),
      ),
      child: Row(
        children: [
          ReorderableDragStartListener(
            index: index,
            enabled: enabled,
            child: const SizedBox.square(
              dimension: AppIconButton.minTouchTarget,
              child: Icon(Icons.drag_handle),
            ),
          ),
          Gaps.w8,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${index + 1}  ${_name(stop)}',
                  style: AppTextStyles.titleMedium,
                ),
                Gaps.h4,
                Text(
                  dates,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                Text(
                  stop.timezone ?? stop.destination?.timezone ?? '시간대 미정',
                  style: AppTextStyles.caption.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          AppIconButton(
            icon: Icons.edit_calendar_outlined,
            tooltip: '구간 수정',
            onPressed: enabled ? onEdit : null,
          ),
          AppIconButton(
            icon: Icons.delete_outline,
            tooltip: '구간 삭제',
            variant: AppIconButtonVariant.destructive,
            onPressed: enabled ? onDelete : null,
          ),
        ],
      ),
    );
  }
}

String _name(TripStop stop) =>
    stop.destination?.cityName ??
    stop.destination?.rawLabel ??
    stop.destination?.countryIso2 ??
    '목적지';
