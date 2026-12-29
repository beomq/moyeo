import 'package:moyeo/core/theme/press_mark.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/common_widgets/app_chip.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';
import 'package:moyeo/presentation/global_trip/city_picker/global_city_picker_controller.dart';
import 'package:moyeo/presentation/global_trip/global_trip_design.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';

part 'picker_results.dart';
part 'picker_actions.dart';

/// Back returns null; confirmation returns the complete ordered selection.
class GlobalCityPickerScreen extends ConsumerStatefulWidget {
  const GlobalCityPickerScreen({
    super.key,
    this.initialSelections = const [],
    this.allowMultiple = true,
    this.allowCountryOnly = true,
    this.allowUnresolved = true,
    this.maxSelections,
  });

  final List<GlobalDestinationSelection> initialSelections;
  final bool allowMultiple;
  final bool allowCountryOnly;
  final bool allowUnresolved;
  final int? maxSelections;

  @override
  ConsumerState<GlobalCityPickerScreen> createState() =>
      _GlobalCityPickerScreenState();
}

class _GlobalCityPickerScreenState
    extends ConsumerState<GlobalCityPickerScreen> {
  final _input = TextEditingController();
  Timer? _debounce;
  var _previous = TextEditingValue.empty;
  var _expired = false;
  GlobalCityPickerController get controller =>
      ref.read(globalCityPickerControllerProvider.notifier);
  GlobalCityPickerState get state =>
      ref.read(globalCityPickerControllerProvider);
  bool get _composing =>
      _input.value.isComposingRangeValid && !_input.value.composing.isCollapsed;

  @override
  void initState() {
    super.initState();
    _input.addListener(_edit);
    Future.microtask(() {
      if (!mounted || _expired) return;
      final initial = widget.initialSelections.where(
        (s) =>
            s.isCatalogCity ||
            (s.isCountryOnly
                ? widget.allowCountryOnly
                : widget.allowUnresolved),
      );
      controller.initialize(
        widget.allowMultiple ? initial.toList() : initial.take(1).toList(),
      );
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _input.dispose();
    super.dispose();
  }

  void _edit() {
    final value = _input.value;
    if (_previous.text == value.text &&
        _previous.composing == value.composing) {
      return;
    }
    _previous = value;
    _debounce?.cancel();
    controller.editing(value.text);
    if (_composing) return;
    if (value.text.trim().isEmpty) {
      _submit();
    } else {
      _debounce = Timer(const Duration(milliseconds: 250), _submit);
    }
  }

  void _submit() {
    _debounce?.cancel();
    if (!_composing && !_expired) controller.search();
  }

  void _clear() {
    _input.clear();
    FocusScope.of(context).unfocus();
  }

  void _setFilter(String? iso, {bool countryOnly = false}) {
    final term = countryOnly ? iso! : state.submittedQuery;
    _input.removeListener(_edit);
    _input.value =
        _previous = TextEditingValue(
          text: term,
          selection: TextSelection.collapsed(offset: term.length),
        );
    _input.addListener(_edit);
    _debounce?.cancel();
    controller.setQuery(term);
    controller.search(force: true, filter: countryOnly ? null : iso);
  }

  Future<void> _chooseFilter() async {
    FocusScope.of(context).unfocus();
    final countries = state.countries;
    final iso = await showModalBottomSheet<String>(
      context: context,
      builder:
          (context) => _PickerSheet(
            title: '검색할 국가 선택',
            items: [
              for (final c in countries)
                ListTile(
                  title: Text(c.displayName),
                  trailing: Text(c.iso2),
                  onTap: () => Navigator.pop(context, c.iso2),
                ),
            ],
          ),
    );
    if (iso != null && mounted && !_expired) _setFilter(iso);
  }

  Future<void> _alternate() async {
    FocusScope.of(context).unfocus();
    if (state.target == null) {
      await _chooseFilter();
      return;
    }
    final country = state.target!;
    final mode = await showModalBottomSheet<String>(
      context: context,
      builder:
          (context) => _PickerSheet(
            title: country.displayName,
            items: [
              if (widget.allowCountryOnly)
                ListTile(
                  title: const Text('국가만 추가'),
                  onTap: () => Navigator.pop(context, 'country'),
                ),
              if (widget.allowUnresolved)
                ListTile(
                  title: const Text('도시 직접 입력'),
                  onTap: () => Navigator.pop(context, 'manual'),
                ),
            ],
          ),
    );
    if (!mounted || _expired || mode == null || country != state.target) return;
    if (mode == 'country') {
      controller.addCountryOnly(allowMultiple: widget.allowMultiple);
    } else {
      final entry = await showDialog<(String, String)>(
        context: context,
        builder: (_) => _ManualDialog(country.displayName),
      );
      if (mounted && !_expired && entry != null && state.target == country) {
        controller.addUnresolved(
          entry.$1,
          entry.$2,
          allowMultiple: widget.allowMultiple,
        );
      }
    }
  }

  void _toggle(CatalogCity city) {
    final limit = widget.maxSelections;
    if (limit != null &&
        state.selections.length >= limit &&
        !state.selections.any((s) => s.matchesCity(city))) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('최대 $limit곳까지 선택할 수 있어요.')));
      return;
    }
    controller.toggleCity(city, allowMultiple: widget.allowMultiple);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(currentWorkspaceViewerProvider, (previous, next) {
      if (previous == next) return;
      _debounce?.cancel();
      setState(() => _expired = true);
      final route = ModalRoute.of(context);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || route == null || !route.isActive) return;
        Navigator.of(context).popUntil((r) => r == route);
        if (Navigator.canPop(context)) Navigator.pop(context);
      });
    });
    final value = ref.watch(globalCityPickerControllerProvider);
    final colors = context.colors;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final compact =
        keyboard &&
        MediaQuery.sizeOf(context).height -
                MediaQuery.viewInsetsOf(context).bottom <
            420;
    final back = IconButton(
      tooltip: '취소',
      onPressed: () => Navigator.pop(context),
      icon: const Icon(Icons.arrow_back),
    );
    final menu = IconButton(
      tooltip: '다른 방식으로 목적지 추가',
      style: const ButtonStyle().withPressMark(context),
      icon: const Icon(Icons.more_horiz),
      onPressed:
          value.countries.isEmpty ||
                  (value.searching && value.committed == null)
              ? null
              : _alternate,
    );
    final alternatives = widget.allowCountryOnly || widget.allowUnresolved;
    if (_expired) {
      return Scaffold(
        appBar: AppBar(leading: back),
        body: const Center(child: Text('계정이 변경됐어요. 다시 열어 주세요.')),
      );
    }
    final outline = OutlineInputBorder(
      borderRadius: AppDecorations.borderLarge,
      borderSide: BorderSide(color: colors.borderDark),
    );
    return Scaffold(
      backgroundColor: colors.background,
      appBar:
          compact
              ? null
              : AppBar(
                title: const Text('도시 선택'),
                leading: back,
                actions: [if (alternatives) menu],
              ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 0 : 24,
                vertical: keyboard ? 4 : 12,
              ),
              child: Row(
                children: [
                  if (compact) back,
                  Expanded(
                    key: const ValueKey('picker-field'),
                    child: SizedBox(
                      height: 52,
                      child: TextField(
                        controller: _input,
                        enabled: value.countries.isNotEmpty,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => _submit(),
                        textAlignVertical: TextAlignVertical.center,
                        decoration: InputDecoration(
                          prefixIconConstraints: const BoxConstraints(
                            minHeight: 52,
                            minWidth: 48,
                          ),
                          hintText: '국가 또는 도시 검색',
                          hintStyle: AppTextStyles.bodySmall.copyWith(
                            color: colors.textSecondary,
                          ),
                          prefixIcon: IconButton(
                            tooltip: '검색',
                            onPressed: _submit,
                            icon: const Icon(Icons.search),
                          ),
                          suffixIcon:
                              _input.text.isEmpty
                                  ? null
                                  : IconButton(
                                    tooltip: '검색어 지우기',
                                    onPressed: _clear,
                                    icon: const Icon(Icons.close),
                                  ),
                          filled: true,
                          fillColor: colors.surface,
                          contentPadding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(
                            height: 52,
                          ),
                          border: outline,
                          enabledBorder: outline,
                        ),
                      ),
                    ),
                  ),
                  if (compact && alternatives) menu,
                ],
              ),
            ),
            if (!keyboard && !value.searching)
              Padding(
                padding: const EdgeInsets.only(left: 28, bottom: 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '도쿄 · 일본 도쿄 · Tokyo',
                    style: AppTextStyles.bodySmall.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ),
            Expanded(
              child:
                  value.loadingCountries
                      ? const Center(child: CircularProgressIndicator())
                      : value.countries.isEmpty
                      ? _Retry(
                        value.error!,
                        () => controller.initialize(value.selections),
                      )
                      : _Results(
                        state: value,
                        controller: controller,
                        onToggle: _toggle,
                        onFilter: _setFilter,
                        chooseFilter: _chooseFilter,
                      ),
            ),
            _SelectionBar(
              selections: value.selections,
              compact: keyboard,
              remove: controller.removeAt,
              limit: widget.maxSelections,
            ),
          ],
        ),
      ),
    );
  }
}
