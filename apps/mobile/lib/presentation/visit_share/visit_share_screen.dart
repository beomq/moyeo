import 'package:flutter/material.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_content.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';
import 'package:moyeo/presentation/common_widgets/app_chip.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/visit_map/country_visit_map.dart';
import 'package:moyeo/presentation/visit_map/world_geometry_controller.dart';
import 'package:moyeo/presentation/visit_share/visit_share_controller.dart';
import 'package:moyeo/presentation/visit_share/visit_share_service.dart';
import 'package:moyeo/core/theme/press_mark.dart';

class VisitShareScreen extends ConsumerStatefulWidget {
  const VisitShareScreen({
    super.key,
    this.summary,
    this.destinations,
    this.nickname,
  });

  /// Production loads the summary and dedicated share RPC. Injected previews
  /// must provide that same eligible subset, never the editing ledger.
  final PersonalVisitSummary? summary;
  final List<PersonalVisitDestination>? destinations;
  final String? nickname;

  @override
  ConsumerState<VisitShareScreen> createState() => _VisitShareScreenState();
}

class _VisitShareScreenState extends ConsumerState<VisitShareScreen> {
  final _boundaryKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      if (!mounted) return;
      await ref
          .read(visitShareControllerProvider.notifier)
          .initialize(
            summary: widget.summary,
            destinations: widget.destinations,
            nickname: widget.nickname,
          );
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(visitShareControllerProvider);
    final colors = AppColors.of(context);
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(title: const Text('공유 미리보기')),
      body: WorkspaceContent(child: switch (state.loadStatus) {
        VisitShareLoadStatus.loading => const Center(
          child: CircularProgressIndicator(),
        ),
        VisitShareLoadStatus.error => _LoadMessage(
          icon: Icons.error_outline_rounded,
          title: state.errorMessage ?? '공유 정보를 불러오지 못했어요.',
          actionLabel: '다시 시도',
          onAction: ref.read(visitShareControllerProvider.notifier).load,
        ),
        VisitShareLoadStatus.empty => const _LoadMessage(
          icon: Icons.public_off_rounded,
          title: '공유할 방문 국가가 아직 없어요.',
        ),
        VisitShareLoadStatus.ready => _readyBody(state),
      }),
    );
  }

  Widget _readyBody(VisitShareState state) {
    final metrics = AdaptiveLayout.of(context);
    final geometry =
        state.includeMap ? ref.watch(worldGeometryControllerProvider) : null;
    final mapReady =
        geometry == null || geometry.status == WorldGeometryLoadStatus.data;
    final content = ListView(
      padding: EdgeInsets.fromLTRB(
        metrics.horizontalPadding,
        AppSpacing.s16,
        metrics.horizontalPadding,
        AppSpacing.s24,
      ),
      children: [
        _RatioControls(state: state),
        Gaps.h12,
        _ScopeControls(state: state),
        Gaps.h16,
        if (!mapReady)
          SizedBox(
            height: 230,
            child:
                geometry.status == WorldGeometryLoadStatus.error
                    ? _LoadMessage(
                      icon: Icons.map_outlined,
                      title: '지도 윤곽을 불러오지 못했어요.',
                      actionLabel: '다시 시도',
                      onAction:
                          ref
                              .read(worldGeometryControllerProvider.notifier)
                              .load,
                    )
                    : const Center(child: CircularProgressIndicator()),
          )
        else
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AdaptiveLayoutMetrics.compactContentMaxWidth,
              ),
              child: _KeptAlivePreview(boundaryKey: _boundaryKey, state: state),
            ),
          ),
        Gaps.h16,
        _InclusionControls(state: state),
        Gaps.h16,
        _IncludedNote(state: state),
        Gaps.h12,
        Builder(
          builder:
              (buttonContext) => CustomButton(
                text:
                    state.actionStatus == VisitShareActionStatus.rendering ||
                            state.actionStatus == VisitShareActionStatus.sharing
                        ? '공유 이미지 만드는 중...'
                        : '공유 이미지 만들기',
                icon: Icons.ios_share_rounded,
                enabled: state.canShare && mapReady,
                isLoading:
                    state.actionStatus == VisitShareActionStatus.rendering ||
                    state.actionStatus == VisitShareActionStatus.sharing,
                onPressed: () => _share(buttonContext),
              ),
        ),
      ],
    );
    if (!metrics.supportsTwoPane) return content;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: AdaptiveLayoutMetrics.mediumContentMaxWidth,
        ),
        child: content,
      ),
    );
  }

  Future<void> _share(BuildContext buttonContext) async {
    final buttonBox = buttonContext.findRenderObject() as RenderBox?;
    final origin =
        buttonBox == null || !buttonBox.hasSize
            ? null
            : buttonBox.localToGlobal(Offset.zero) & buttonBox.size;
    if (origin == null) return;
    final result = await ref
        .read(visitShareControllerProvider.notifier)
        .renderAndShare(() async {
          await WidgetsBinding.instance.endOfFrame;
          final boundary =
              _boundaryKey.currentContext?.findRenderObject()
                  as RenderRepaintBoundary?;
          if (boundary == null || !boundary.hasSize) {
            throw StateError('Share preview is not renderable');
          }
          return ref.read(visitShareImageRendererProvider).renderPng(boundary);
        }, origin);
    if (!mounted || result == null) return;
    final message = switch (result) {
      VisitShareActionStatus.success => '공유를 완료했어요.',
      VisitShareActionStatus.dismissed => '공유가 취소됐어요.',
      VisitShareActionStatus.unavailable => '공유 결과를 확인할 수 없어요.',
      VisitShareActionStatus.error => '이미지를 공유하지 못했어요.',
      _ => null,
    };
    if (message != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }
}

class _RatioControls extends ConsumerWidget {
  const _RatioControls({required this.state});
  final VisitShareState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Semantics(
    label: '공유 이미지 비율',
    child: Wrap(
      spacing: AppSpacing.s8,
      children: [
        AppChip(
          key: const ValueKey('share-ratio-4-5'),
          label: '세로형 4:5',
          variant: AppChipVariant.primary,
          selected: state.ratio == VisitShareRatio.portrait,
          onTap:
              () => ref
                  .read(visitShareControllerProvider.notifier)
                  .selectRatio(VisitShareRatio.portrait),
        ),
        AppChip(
          key: const ValueKey('share-ratio-1-1'),
          label: '정사각형 1:1',
          variant: AppChipVariant.primary,
          selected: state.ratio == VisitShareRatio.square,
          onTap:
              () => ref
                  .read(visitShareControllerProvider.notifier)
                  .selectRatio(VisitShareRatio.square),
        ),
      ],
    ),
  );
}

class _ScopeControls extends ConsumerWidget {
  const _ScopeControls({required this.state});
  final VisitShareState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(visitShareControllerProvider.notifier);
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.s8),
      child: RadioGroup<VisitShareScope>(
        groupValue: state.scope,
        onChanged: (value) {
          if (value != null) notifier.selectScope(value);
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.s20,
                AppSpacing.s8,
                AppSpacing.s20,
                AppSpacing.s4,
              ),
              child: Text('공유 범위', style: AppTextStyles.titleMedium),
            ),
            const RadioListTile<VisitShareScope>(
              overlayColor: PressMark.none,
              key: ValueKey('share-countries-only'),
              value: VisitShareScope.countriesOnly,
              title: Text('국가만 공유 (기본)'),
              subtitle: Text('도시 핀과 도시 이름을 포함하지 않아요.'),
            ),
            const RadioListTile<VisitShareScope>(
              overlayColor: PressMark.none,
              key: ValueKey('share-countries-cities'),
              value: VisitShareScope.countriesAndCities,
              title: Text('국가와 도시 공유'),
              subtitle: Text('상세 기록에 위치가 있는 도시만 공유해요. 날짜 없는 빠른 기록은 제외돼요.'),
            ),
          ],
        ),
      ),
    );
  }
}

class _InclusionControls extends ConsumerWidget {
  const _InclusionControls({required this.state});
  final VisitShareState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(visitShareControllerProvider.notifier);
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.s8),
      child: Column(
        children: [
          _switch(context, '지도', state.includeMap, notifier.setIncludeMap),
          _switch(
            context,
            '국가 수',
            state.includeCountryCount,
            notifier.setIncludeCountryCount,
          ),
          _switch(
            context,
            '여행 수',
            state.includeJourneyCount,
            notifier.setIncludeJourneyCount,
          ),
          _switch(
            context,
            '서비스 이름',
            state.includeServiceName,
            notifier.setIncludeServiceName,
          ),
          _switch(
            context,
            state.nickname == null ? '닉네임 (설정된 닉네임 없음)' : '닉네임 포함',
            state.includeNickname,
            state.nickname == null ? null : notifier.setIncludeNickname,
            key: const ValueKey('share-nickname-control'),
          ),
        ],
      ),
    );
  }

  Widget _switch(
    BuildContext context,
    String title,
    bool value,
    ValueChanged<bool>? onChanged, {
    Key? key,
  }) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 44),
    child: SwitchListTile(
      overlayColor: PressMark.none,
      inactiveThumbColor:
          onChanged == null ? null : context.colors.textSecondary,
      key: key,
      title: Text(title),
      value: value,
      onChanged: onChanged,
    ),
  );
}

/// 지금 고른 값으로 그림에 무엇이 들어가는지 공유 버튼 바로 위에서 알려요.
class _IncludedNote extends StatelessWidget {
  const _IncludedNote({required this.state});
  final VisitShareState state;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final included = [
      if (state.includeMap) '지도',
      if (state.showCityNames) '도시 이름과 방문 횟수',
      if (state.includeCountryCount) '국가 수',
      if (state.showCityCount) '도시 수',
      if (state.includeJourneyCount) '여행 수',
      if (state.includeNickname) '닉네임',
      if (state.includeServiceName) '서비스 이름',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '공유할 그림에 들어가는 것',
          style: AppTextStyles.caption.copyWith(color: colors.textSecondary),
        ),
        Gaps.h4,
        Text(
          included.isEmpty ? '제목' : included.join(' · '),
          style: AppTextStyles.bodySmall.copyWith(
            fontWeight: FontWeight.w600,
            color: colors.textPrimary,
          ),
        ),
        if (state.showCityNames && !state.includeMap) ...[
          Gaps.h4,
          Text(
            '지도를 빼도 도시 이름은 남아요.\n빼려면 위에서 ‘국가만 공유’를 골라 주세요.',
            style: AppTextStyles.bodySmall.copyWith(color: colors.textPrimary),
          ),
        ],
      ],
    );
  }
}

class _KeptAlivePreview extends StatefulWidget {
  const _KeptAlivePreview({required this.boundaryKey, required this.state});

  final GlobalKey boundaryKey;
  final VisitShareState state;

  @override
  State<_KeptAlivePreview> createState() => _KeptAlivePreviewState();
}

class _KeptAlivePreviewState extends State<_KeptAlivePreview>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return RepaintBoundary(
      key: widget.boundaryKey,
      child: AspectRatio(
        key: const ValueKey('visit-share-export-aspect-ratio'),
        aspectRatio: widget.state.ratio.value,
        child: _VisitShareExport(state: widget.state),
      ),
    );
  }
}

class _VisitShareExport extends StatelessWidget {
  const _VisitShareExport({required this.state});
  final VisitShareState state;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final compact =
        state.ratio == VisitShareRatio.square &&
        MediaQuery.sizeOf(context).width < 360;
    return AppCard(
      key: const ValueKey('visit-share-export'),
      margin: EdgeInsets.zero,
      padding: compact ? AppSpacing.all12 : AppSpacing.all20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            state.includeNickname ? '${state.nickname}의 여행 지도' : '나의 여행 지도',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style:
                compact ? AppTextStyles.titleMedium : AppTextStyles.titleLarge,
          ),
          if (compact) Gaps.h4 else Gaps.h12,
          if (state.includeMap)
            Expanded(
              child: ClipRRect(
                borderRadius: AppDecorations.borderMedium,
                child: CountryVisitMap(
                  countryVisitCounts: state.countryVisitCounts,
                  cityMarkers: state.showCities ? state.cityMarkers : const [],
                  showCityMarkers: state.showCities,
                ),
              ),
            )
          else
            const Spacer(),
          if (state.showCityNames) ...[
            Gaps.h8,
            Text(
              state.cityMarkers
                  .map((marker) => '${marker.label} ${marker.visitCount}회')
                  .join(' · '),
              key: const ValueKey('visit-share-city-names'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ],
          if (state.showCounts) ...[
            if (compact) Gaps.h4 else Gaps.h12,
            Text(
              [
                if (state.includeCountryCount)
                  compact
                      ? '${state.countryCount}개국'
                      : '${state.countryCount}개 국가',
                if (state.showCityCount) '${state.cityCount}개 도시',
                if (state.includeJourneyCount)
                  compact
                      ? '여행 ${state.journeyCount}회'
                      : '${state.journeyCount}번의 여행',
              ].join(' · '),
              style: AppTextStyles.bodySmall.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          if (state.includeServiceName) ...[
            Gaps.h8,
            Text(
              'Moyeo · Natural Earth',
              style: AppTextStyles.caption.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _LoadMessage extends StatelessWidget {
  const _LoadMessage({
    required this.icon,
    required this.title,
    this.actionLabel,
    this.onAction,
  });
  final IconData icon;
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: AppSpacing.all24,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: AppColors.of(context).textSecondary),
          Gaps.h12,
          Text(title, textAlign: TextAlign.center),
          if (onAction != null) ...[
            Gaps.h12,
            OutlinedButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    ),
  );
}
