import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/press_mark.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';
import 'package:moyeo/presentation/global_trip/city_picker/global_city_picker_screen.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';
import 'package:moyeo/presentation/global_trip/trip_create/global_trip_create_controller.dart';

/// Creates the legacy trip first, then its ordered nullable-date stops.
///
/// With [onCreated], completion is delivered to the callback. Without it, the
/// screen pops the created trip ID. Cancellation always pops null.
class GlobalTripCreateScreen extends ConsumerStatefulWidget {
  const GlobalTripCreateScreen({super.key, this.onCreated});

  final ValueChanged<String>? onCreated;

  @override
  ConsumerState<GlobalTripCreateScreen> createState() =>
      _GlobalTripCreateScreenState();
}

class _GlobalTripCreateScreenState
    extends ConsumerState<GlobalTripCreateScreen> {
  final _title = TextEditingController();
  bool _showCityDates = false;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pickDates() async {
    final state = ref.read(globalTripCreateControllerProvider);
    final now = DateTime.now();
    final initial =
        state.startDate == null
            ? DateTimeRange(start: now, end: now)
            : DateTimeRange(
              start: DateTime.parse(state.startDate!),
              end: DateTime.parse(state.endDate!),
            );
    final range = await showDateRangePicker(
      context: context,
      initialDateRange: initial,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 10),
    );
    if (range != null && mounted) {
      ref
          .read(globalTripCreateControllerProvider.notifier)
          .setDates(DateTimeRangeValue(range.start, range.end));
    }
  }

  Future<void> _pickDestinations() async {
    final current = ref.read(globalTripCreateControllerProvider).destinations;
    final selected = await Navigator.of(
      context,
    ).push<List<GlobalDestinationSelection>>(
      MaterialPageRoute(
        builder: (_) => GlobalCityPickerScreen(initialSelections: current),
      ),
    );
    if (selected != null && mounted) {
      ref
          .read(globalTripCreateControllerProvider.notifier)
          .setDestinations(selected);
    }
  }

  Future<void> _pickDestinationDates(
    GlobalDestinationSelection selection,
  ) async {
    final state = ref.read(globalTripCreateControllerProvider);
    if (state.startDate == null || state.endDate == null) return;

    final firstDate = DateTime.parse(state.startDate!);
    final lastDate = DateTime.parse(state.endDate!);
    final current = state.destinationDates[selection.key];
    final currentIsValid =
        current != null &&
        current.startDate.compareTo(state.startDate!) >= 0 &&
        current.endDate.compareTo(state.endDate!) <= 0;
    final initial =
        currentIsValid
            ? DateTimeRange(
              start: DateTime.parse(current.startDate),
              end: DateTime.parse(current.endDate),
            )
            : DateTimeRange(start: firstDate, end: lastDate);
    final range = await showDateRangePicker(
      context: context,
      initialDateRange: initial,
      firstDate: firstDate,
      lastDate: lastDate,
      initialEntryMode: DatePickerEntryMode.calendarOnly,
    );
    if (range != null && mounted) {
      ref
          .read(globalTripCreateControllerProvider.notifier)
          .setDestinationDates(
            selection.key,
            DateTimeRangeValue(range.start, range.end),
          );
    }
  }

  Future<void> _submit() async {
    final result =
        await ref.read(globalTripCreateControllerProvider.notifier).submit();
    if (!mounted) return;
    result.when(
      success: (tripId) {
        final callback = widget.onCreated;
        if (callback != null) {
          callback(tripId);
        } else {
          Navigator.pop(context, tripId);
        }
      },
      failure: (_) {},
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(globalTripCreateControllerProvider);
    final controller = ref.read(globalTripCreateControllerProvider.notifier);
    final colors = context.colors;
    final metrics = AdaptiveLayout.of(context);
    final creationStarted = state.createdTripId != null;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final partialSave = creationStarted && state.failure != null;
    final requiresLogin = state.requiresLogin;
    final hasDates = state.startDate != null;
    final cities = state.destinations;
    final invalidKeys = state.invalidDestinationDateKeys;
    final secondary = AppTextStyles.bodySmall.copyWith(
      color: colors.textSecondary,
    );
    final open =
        creationStarted || _showCityDates || state.destinationDates.isNotEmpty;

    Widget city(int index) {
      final selection = cities[index];
      return _CityRow(
        key: ValueKey('destination-date-card-${selection.key}'),
        index: index,
        selection: selection,
        dates: state.destinationDates[selection.key],
        saved: creationStarted && index < state.completedStopCount,
        invalid: invalidKeys.contains(selection.key),
        onPick:
            hasDates && !creationStarted
                ? () => _pickDestinationDates(selection)
                : null,
        onClear: () => controller.setDestinationDates(selection.key, null),
      );
    }

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.surface,
        title: const Text('새 여행 만들기'),
        leading: IconButton(
          tooltip: '닫기',
          onPressed: state.saving ? null : () => Navigator.pop(context),
          icon: const Icon(Icons.close),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: AppSpacing.all20,
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: metrics.contentMaxWidth,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _Group(
                          title: '여행 전체',
                          children: [
                            Gaps.h8,
                            TextField(
                              key: const Key('trip-title'),
                              controller: _title,
                              enabled: !creationStarted,
                              onChanged: controller.setTitle,
                              decoration: const InputDecoration(
                                labelText: '여행 이름',
                                hintText: '예: 유럽 여름 여행',
                                border: OutlineInputBorder(),
                              ),
                            ),
                            Gaps.h12,
                            _TripDates(
                              start: state.startDate,
                              end: state.endDate,
                              onTap: creationStarted ? null : _pickDates,
                            ),
                          ],
                        ),
                        Gaps.h16,
                        _Group(
                          title: '들르는 도시',
                          action:
                              cities.isEmpty || creationStarted
                                  ? null
                                  : TextButton(
                                    key: const Key('open-city-picker'),
                                    onPressed: _pickDestinations,
                                    child: const Text('도시 바꾸기'),
                                  ),
                          children: [
                            if (cities.isEmpty) ...[
                              Text(
                                '도시는 여러 곳을 순서대로 추가할 수 있어요.',
                                style: secondary,
                              ),
                              Gaps.h12,
                              OutlinedButton.icon(
                                key: const Key('open-city-picker'),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size.fromHeight(48),
                                ),
                                onPressed: _pickDestinations,
                                icon: const Icon(
                                  Icons.add_location_alt_outlined,
                                ),
                                label: const Text('도시 고르기'),
                              ),
                            ] else ...[
                              if (open) ...[
                                if (!creationStarted)
                                  Text(
                                    hasDates
                                        ? '도시별 날짜는 나중에 정해도 돼요.'
                                        : '여행 날짜를 먼저 정하면 도시별 날짜를 고를 수 있어요.',
                                    style: secondary,
                                  ),
                                Gaps.h8,
                                for (var i = 0; i < cities.length; i++) ...[
                                  if (i > 0)
                                    Divider(height: 1, color: colors.border),
                                  city(i),
                                ],
                              ] else ...[
                                Text(
                                  [
                                    for (final (i, item) in cities.indexed)
                                      '${i + 1} ${item.displayName}',
                                  ].join('  ·  '),
                                  style: AppTextStyles.bodyMedium.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Gaps.h12,
                                Divider(height: 1, color: colors.border),
                                _ShowCityDates(
                                  onTap:
                                      hasDates
                                          ? () => setState(
                                            () => _showCityDates = true,
                                          )
                                          : null,
                                ),
                              ],
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: AppSpacing.s20,
                vertical:
                    keyboardOpen
                        ? AppSpacing.s4
                        : partialSave
                        ? AppSpacing.s8
                        : AppSpacing.s16,
              ),
              decoration: BoxDecoration(
                color: colors.surface,
                border: Border(top: BorderSide(color: colors.border)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (state.failure != null) ...[
                    Container(
                      key: const Key('trip-create-error'),
                      padding: AppSpacing.all12,
                      decoration: BoxDecoration(
                        color: colors.dangerLight,
                        borderRadius: AppDecorations.borderMedium,
                      ),
                      child: Text(
                        _failureMessage(state),
                        style: AppTextStyles.bodySmall.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    Gaps.h12,
                  ],
                  CustomButton(
                    key: const Key('create-trip-submit'),
                    text:
                        requiresLogin
                            ? '닫기'
                            : creationStarted
                            ? '남은 도시 저장하기'
                            : '여행 만들기',
                    isLoading: state.saving,
                    enabled:
                        requiresLogin ||
                        state.canSubmit ||
                        (creationStarted && !state.saving),
                    onPressed:
                        requiresLogin ? () => Navigator.pop(context) : _submit,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _failureMessage(GlobalTripCreateState state) {
    if (state.createdTripId == null) {
      return state.requiresLogin
          ? '로그인이 풀렸어요. 다시 로그인한 뒤 만들어 주세요.'
          : '여행을 만들지 못했어요. 잠시 뒤 다시 눌러 주세요.';
    }
    final total = state.destinations.length;
    final saved = state.completedStopCount;
    final progress =
        saved == 0 ? '도시는 아직 저장하지 못했어요.' : '도시 $total곳 가운데 $saved곳을 저장했어요.';
    final next =
        state.requiresLogin
            ? '로그인이 풀렸어요. 다시 로그인한 뒤 여행 관리에서 남은 ${total - saved}곳을 넣어 주세요.'
            : '아래 버튼을 누르면 남은 ${total - saved}곳을 이어서 저장해요. '
                '지금 닫으면 남은 도시는 여행 관리에서 다시 넣어야 해요.';
    return '여행은 만들어졌고, $progress\n$next';
  }
}

DateTime _day(String value) {
  return DateTime.parse('${value}T00:00:00Z');
}

/// 같은 해와 달은 한 번만 적어요: 2026년 12월 27~31일.
String _period(String from, String to, {bool year = false}) {
  final a = _day(from), b = _day(to);
  String full(DateTime d, bool withYear) =>
      '${withYear ? '${d.year}년 ' : ''}${d.month}월 ${d.day}일';
  if (a == b) return full(a, year);
  if (a.year == b.year && a.month == b.month) {
    return '${year ? '${a.year}년 ' : ''}${a.month}월 ${a.day}~${b.day}일';
  }
  return '${full(a, year)}~${full(b, year && a.year != b.year)}';
}

int _length(String from, String to) =>
    _day(to).difference(_day(from)).inDays + 1;

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.children, this.action});

  final String title;
  final Widget? action;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: AppDecorations.borderLarge,
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              children: [
                Expanded(child: Text(title, style: AppTextStyles.titleMedium)),
                if (action != null) action!,
              ],
            ),
          ),
          ...children,
        ],
      ),
    );
  }
}

class _TripDates extends StatelessWidget {
  const _TripDates({
    required this.start,
    required this.end,
    required this.onTap,
  });

  final String? start;
  final String? end;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: PressInk(
        canRequestFocus: true,
        enableFeedback: true,
        decoration: BoxDecoration(borderRadius: AppDecorations.borderMedium),
        key: const Key('overall-date-picker'),
        onTap: onTap,
        child: Container(
          foregroundDecoration: BoxDecoration(
            borderRadius: AppDecorations.borderMedium,
            border: Border.all(
              color: colors.border,
              width: AppBorders.widthRegular,
            ),
          ),
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.s12,
            vertical: AppSpacing.s8,
          ),
          child: Row(
            children: [
              Icon(Icons.calendar_month_outlined, color: colors.textSecondary),
              Gaps.w12,
              Expanded(
                child:
                    start == null
                        ? Text(
                          '여행 날짜 고르기',
                          style: AppTextStyles.bodyMedium.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        )
                        : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '여행 날짜 · ${_length(start!, end!)}일',
                              style: AppTextStyles.caption.copyWith(
                                fontSize: 13,
                                color: colors.textSecondary,
                              ),
                            ),
                            Text(
                              _period(start!, end!, year: true),
                              style: AppTextStyles.bodyMedium.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CityRow extends StatelessWidget {
  const _CityRow({
    super.key,
    required this.index,
    required this.selection,
    required this.dates,
    required this.saved,
    required this.invalid,
    required this.onPick,
    required this.onClear,
  });

  final int index;
  final GlobalDestinationSelection selection;
  final DestinationDateRange? dates;
  final bool saved;
  final bool invalid;
  final VoidCallback? onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final range = dates;
    return Semantics(
      button: onPick != null,
      child: PressInk(
        canRequestFocus: true,
        enableFeedback: true,
        key: ValueKey('destination-date-${selection.key}'),
        decoration: BoxDecoration(borderRadius: AppDecorations.borderMedium),
        onTap: onPick,
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.s6),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.catBackground,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '${index + 1}',
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Gaps.w12,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          selection.displayName,
                          style: AppTextStyles.bodyMedium.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          range == null
                              ? '날짜 미정'
                              : _period(range.startDate, range.endDate),
                          style: AppTextStyles.bodySmall.copyWith(
                            color:
                                invalid
                                    ? colors.danger
                                    : range == null
                                    ? colors.textSecondary
                                    : colors.textPrimary,
                          ),
                        ),
                        if (invalid)
                          Text(
                            '여행 날짜를 벗어났어요. 다시 골라 주세요.',
                            key: ValueKey(
                              'destination-date-error-${selection.key}',
                            ),
                            style: AppTextStyles.bodySmall.copyWith(
                              color: colors.danger,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Gaps.w8,
                  if (saved) ...[
                    Icon(Icons.check, size: 18, color: colors.success),
                    Gaps.w4,
                    Text(
                      '저장했어요',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ] else if (onPick != null && range != null)
                    TextButton(
                      key: ValueKey('destination-date-clear-${selection.key}'),
                      onPressed: onClear,
                      style: TextButton.styleFrom(
                        foregroundColor: colors.textSecondary,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.s8,
                        ),
                        minimumSize: const Size(44, 44),
                      ).withPressMark(context),
                      child: const Text('날짜 지우기'),
                    )
                  else if (onPick != null)
                    Padding(
                      padding: const EdgeInsets.only(right: AppSpacing.s8),
                      child: Text(
                        '정하기',
                        style: AppTextStyles.bodySmall.copyWith(
                          fontWeight: FontWeight.w700,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShowCityDates extends StatelessWidget {
  const _ShowCityDates({required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final secondary = context.colors.textSecondary;
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: PressInk(
        key: const Key('show-city-dates'),
        decoration: BoxDecoration(borderRadius: AppDecorations.borderMedium),
        onTap: onTap,
        canRequestFocus: true,
        enableFeedback: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Row(
            children: [
              Icon(Icons.date_range_outlined, color: secondary),
              Gaps.w12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '도시별 날짜도 정하기',
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      onTap == null
                          ? '여행 날짜를 먼저 정하면 도시별 날짜를 고를 수 있어요.'
                          : '나중에 정해도 돼요.',
                      style: AppTextStyles.bodySmall.copyWith(color: secondary),
                    ),
                  ],
                ),
              ),
              Icon(Icons.expand_more, color: secondary),
              Gaps.w8,
            ],
          ),
        ),
      ),
    );
  }
}
