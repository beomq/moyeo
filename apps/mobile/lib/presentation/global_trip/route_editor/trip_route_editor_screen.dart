import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/trip_range_calendar.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/presentation/common_widgets/app_icon_button.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/global_trip/city_picker/global_city_picker_screen.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';
import 'package:moyeo/presentation/global_trip/route_editor/trip_route_editor_controller.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

class TripRouteEditorScreen extends ConsumerWidget {
  const TripRouteEditorScreen({super.key, required this.tripId});
  final String tripId;

  void _exit(BuildContext context) {
    if (context.canPop()) {
      context.pop();
      return;
    }
    context.go('/trips/${Uri.encodeComponent(tripId)}');
  }

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final selected = await Navigator.of(
      context,
    ).push<List<GlobalDestinationSelection>>(
      MaterialPageRoute(
        builder: (_) => const GlobalCityPickerScreen(initialSelections: []),
      ),
    );
    if (selected != null && selected.isNotEmpty && context.mounted) {
      await ref
          .read(tripRouteEditorControllerProvider(tripId).notifier)
          .addAll(selected);
    }
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, TripStop stop) async {
    final workspaceState = ref.read(currentUserTripWorkspaceProvider(tripId));
    final trip = workspaceState.whenOrNull(
      success: (workspace) => workspace.trip,
    );
    final bounds =
        trip == null
            ? null
            : TripDateBounds.parse(trip.startDate, trip.endDate);
    if (bounds == null) {
      final message = workspaceState.when(
        initial: () => '여행 기간을 아직 불러오지 못했어요. 잠시 후 다시 시도해 주세요.',
        loading: () => '여행 기간을 불러오는 중이에요. 잠시 후 다시 시도해 주세요.',
        success: (_) => '여행 시작일과 종료일이 올바르지 않아 도시 기간을 선택할 수 없어요.',
        error: (_) => '여행 기간을 확인할 수 없어요. 잠시 후 다시 시도해 주세요.',
      );
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
      return;
    }
    final values = await showModalBottomSheet<_StopEditValues>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _StopEditSheet(stop: stop, tripBounds: bounds),
    );
    if (values != null && context.mounted) {
      await ref
          .read(tripRouteEditorControllerProvider(tripId).notifier)
          .edit(
            stop: stop,
            startDate: values.startDate,
            endDate: values.endDate,
            timezone: values.timezone,
            tripBounds: bounds,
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

    return PopScope<void>(
      canPop: !state.mutating,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !state.mutating && !context.canPop()) {
          _exit(context);
        }
      },
      child: Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          backgroundColor: colors.surface,
          leading: BackButton(
            key: const Key('route-editor-back'),
            onPressed: state.mutating ? null : () => _exit(context),
          ),
          title: Text(
            MediaQuery.sizeOf(context).width < 360 ? '여행 관리' : '방문 도시와 날짜',
          ),
          actions: [
            AppIconButton(
              icon: Icons.refresh,
              tooltip: '구간 새로고침',
              onPressed: state.mutating ? null : controller.load,
              isLoading: state.mutating,
            ),
            TextButton(
              key: const Key('route-editor-done'),
              onPressed: state.mutating ? null : () => _exit(context),
              child: const Text('완료'),
            ),
            Gaps.w8,
          ],
        ),
        body: SafeArea(
          top: false,
          bottom: false,
          child:
              state.loading
                  ? const Center(child: CircularProgressIndicator())
                  : state.error != null && state.stops.isEmpty
                  ? AppErrorState(
                    message: state.error!,
                    onRetry: controller.load,
                  )
                  : Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: metrics.contentMaxWidth,
                      ),
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.cloud_done_outlined,
                                  size: 16,
                                  color: colors.textSecondary,
                                ),
                                Gaps.w8,
                                Flexible(
                                  child: Text(
                                    '변경 사항은 자동 저장돼요.',
                                    style: AppTextStyles.bodySmall.copyWith(
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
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
                                      '같은 날짜에 두 도시가 함께 표시돼요. 이동일의 구간 중첩은 허용돼요.',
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
                                        style: AppTextStyles.bodyMedium
                                            .copyWith(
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
                                              !state.mutating &&
                                              state.canMutate,
                                          onEdit:
                                              () => _edit(context, ref, stop),
                                          onDelete:
                                              () => _delete(context, ref, stop),
                                        );
                                      },
                                    ),
                          ),
                          Padding(
                            padding: AppSpacing.all24,
                            child: LayoutBuilder(
                              builder:
                                  (context, constraints) =>
                                      CustomButton.outlined(
                                        key: const Key('add-trip-stop'),
                                        text:
                                            constraints.maxWidth < 300
                                                ? '도시 구간 추가'
                                                : '도시 검색해서 구간 추가',
                                        icon: Icons.add_location_alt_outlined,
                                        enabled:
                                            !state.mutating && state.canMutate,
                                        onPressed: () => _add(context, ref),
                                      ),
                            ),
                          ),
                        ],
                      ),
                    ),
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
  const _StopEditSheet({required this.stop, required this.tripBounds});
  final TripStop stop;
  final TripDateBounds tripBounds;

  @override
  State<_StopEditSheet> createState() => _StopEditSheetState();
}

class _StopEditSheetState extends State<_StopEditSheet> {
  late final TextEditingController _timezone;
  late final DateTimeRange _pickerInitialRange;
  DateTimeRange? _selectedRange;
  String? _dateError;

  @override
  void initState() {
    super.initState();
    _timezone = TextEditingController(
      text: widget.stop.timezone ?? widget.stop.destination?.timezone,
    );
    final savedStart = _parseDate(widget.stop.localStartDate);
    final savedEnd = _parseDate(widget.stop.localEndDate);
    final hasNoSavedDates =
        widget.stop.localStartDate == null && widget.stop.localEndDate == null;
    final savedRangeIsValid =
        savedStart != null &&
        savedEnd != null &&
        !savedEnd.isBefore(savedStart) &&
        widget.tripBounds.contains(savedStart) &&
        widget.tripBounds.contains(savedEnd);
    if (savedRangeIsValid) {
      _selectedRange = DateTimeRange(start: savedStart, end: savedEnd);
    } else if (!hasNoSavedDates) {
      _dateError = '저장된 도시 기간이 현재 여행 기간 밖이에요. 기간을 다시 선택해 주세요.';
    }
    final clippedStart = _clip(savedStart ?? widget.tripBounds.start);
    final clippedEnd = _clip(savedEnd ?? clippedStart);
    _pickerInitialRange = DateTimeRange(
      start: clippedEnd.isBefore(clippedStart) ? clippedEnd : clippedStart,
      end: clippedEnd.isBefore(clippedStart) ? clippedStart : clippedEnd,
    );
  }

  @override
  void dispose() {
    _timezone.dispose();
    super.dispose();
  }

  DateTime? _parseDate(String? value) {
    if (value == null) return null;
    final parsed = DateTime.tryParse(value);
    if (parsed == null || _date(parsed) != value) return null;
    return DateTime(parsed.year, parsed.month, parsed.day);
  }

  DateTime _clip(DateTime value) {
    if (value.isBefore(widget.tripBounds.start)) return widget.tripBounds.start;
    if (value.isAfter(widget.tripBounds.end)) return widget.tripBounds.end;
    return value;
  }

  String? _value(TextEditingController controller) {
    final value = controller.text.trim();
    return value.isEmpty ? null : value;
  }

  Future<void> _pickDates() async {
    final range = await showDateRangePicker(
      context: context,
      calendarDelegate: const TripRangeCalendar(),
      initialDateRange: _selectedRange ?? _pickerInitialRange,
      firstDate: widget.tripBounds.start,
      lastDate: widget.tripBounds.end,
      initialEntryMode: DatePickerEntryMode.calendarOnly,
    );
    if (range != null && mounted) {
      setState(() {
        _selectedRange = range;
        _dateError = null;
      });
    }
  }

  void _save() {
    if (_dateError != null) return;
    final startDate =
        _selectedRange == null ? null : _date(_selectedRange!.start);
    final endDate = _selectedRange == null ? null : _date(_selectedRange!.end);
    final validation = validateStopDates(
      startDate,
      endDate,
      tripBounds: widget.tripBounds,
    );
    if (!validation.isValid) {
      setState(() => _dateError = validation.message);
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
    final selectedLabel =
        _selectedRange == null
            ? '날짜 미정'
            : '${_date(_selectedRange!.start)} - ${_date(_selectedRange!.end)}';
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
            '도시별 기간은 여행 기간 안에서 선택해 주세요.',
            style: AppTextStyles.bodySmall.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
          Gaps.h16,
          OutlinedButton.icon(
            key: const Key('stop-date-range'),
            onPressed: _pickDates,
            icon: const Icon(Icons.date_range_outlined),
            label: Text(selectedLabel),
          ),
          if (_dateError case final error?) ...[
            Gaps.h8,
            Text(
              error,
              key: const Key('stop-date-error'),
              style: AppTextStyles.bodySmall.copyWith(
                color: context.colors.danger,
              ),
            ),
          ],
          Gaps.h12,
          TextField(
            key: const Key('stop-timezone'),
            controller: _timezone,
            decoration: const InputDecoration(
              labelText: '현지 시간대 (선택)',
              hintText: '예: Asia/Tokyo',
              helperText: '예: 도쿄는 Asia/Tokyo',
              helperMaxLines: 2,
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
                      _selectedRange = null;
                      _dateError = null;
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

String _date(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';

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
          Gaps.w8,
          AppIconButton(
            icon: Icons.edit_calendar_outlined,
            tooltip: '구간 수정',
            enabled: enabled,
            onPressed: enabled ? onEdit : null,
          ),
          AppIconButton(
            icon: Icons.delete_outline,
            tooltip: '구간 삭제',
            variant: AppIconButtonVariant.destructive,
            enabled: enabled,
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
