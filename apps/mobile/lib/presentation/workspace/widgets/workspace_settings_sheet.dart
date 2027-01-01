import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as path;
import 'package:moyeo/core/theme/press_mark.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/domain/services/image_picker_service.dart';
import 'package:moyeo/presentation/common_widgets/image_decode.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/repositories/trip_metadata_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart' show TripRemovalFailure;
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_cover_cache.dart';
import 'package:moyeo/core/util/country_name.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/core/util/open_shares.dart';
import 'package:moyeo/core/util/settlement_projection.dart';
import 'package:moyeo/data/providers/settlement_provider.dart';
import 'package:moyeo/presentation/expenses/widgets/expenses_settlement_card.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/common_widgets/place_photo_image.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';

void showWorkspaceSettingsDialog(
  BuildContext context,
  WidgetRef ref,
  TripWorkspace workspace,
  bool canManage,
) {
  if (!canManage) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('여행 관리는 여행장 또는 편집자만 할 수 있습니다.')),
    );
    return;
  }

  final titleController = TextEditingController(text: workspace.trip.title);
  final hostContext = context;
  final openedBy = ref.read(currentWorkspaceViewerProvider);
  // 관리 창은 원래 화면보다 오래 남을 수 있다. 다른 창에서 돌아올 때도
  // 원래 여행이 닫혔으면 관리 창만 닫고 그 뒤의 안내를 보여 준다.
  bool keepSettings(BuildContext dialog) {
    if (!dialog.mounted || ModalRoute.of(dialog)?.isCurrent != true) {
      return false;
    }
    if (hostContext.mounted &&
        ref.read(currentWorkspaceViewerProvider) == openedBy &&
        !ref.read(workspaceReadStatusProvider(workspace.trip.id)).unavailable) {
      return true;
    }
    Navigator.pop(dialog);
    return false;
  }

  final stopsFuture = ref
      .read(globalTripGatewayProvider)
      .listStops(workspace.trip.id);
  DateTime startDate =
      DateTime.tryParse(workspace.trip.startDate) ?? DateTime.now();
  DateTime endDate =
      DateTime.tryParse(workspace.trip.endDate) ?? DateTime.now();
  var (openedStart, openedEnd) = (startDate, endDate);

  // Parse description JSON
  Map<String, dynamic> descMap = {};
  try {
    if (workspace.trip.description.startsWith('{')) {
      descMap = jsonDecode(workspace.trip.description);
    }
  } catch (_) {}

  String? existingCoverPath = descMap['coverImageUrl'];

  File? pickedImageFile;
  String? selectedImageName;
  bool isImageDeleted = false;

  final colors = AppColors.of(context);

  showDialog(
    context: context,
    barrierDismissible: true,
    builder:
        (context) => StatefulBuilder(
          builder: (context, setModalState) {
            final hasCover =
                existingCoverPath != null && existingCoverPath.isNotEmpty;

            InputDecoration inputDeco(String label) {
              return InputDecoration(
                filled: true,
                fillColor: colors.surface,
                labelText: label,
                labelStyle: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: AppDecorations.borderLarge,
                  borderSide: BorderSide(color: colors.border),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: AppDecorations.borderLarge,
                  borderSide: BorderSide(
                    color: colors.primary,
                    width: AppBorders.widthRegular,
                  ),
                ),
                contentPadding: AppSpacing.all16,
              );
            }

            Widget buildDateSelector(
              String label,
              DateTime date,
              VoidCallback onTap,
            ) {
              return Expanded(
                child: PressInk(
                  key: ValueKey(
                    label == '시작일'
                        ? 'workspace-start-date'
                        : 'workspace-end-date',
                  ),
                  onTap: onTap,
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: AppDecorations.borderLarge,
                    border: Border.all(color: colors.border),
                  ),
                  canRequestFocus: true,
                  enableFeedback: true,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s16,
                      vertical: AppSpacing.s14,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.calendar_today_outlined,
                          size: 16,
                          color: colors.textSecondary,
                        ),
                        Gaps.w8,
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                label,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: colors.textSecondary,
                                ),
                              ),
                              Gaps.h2,
                              Text(
                                date.toIso8601String().substring(0, 10),
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: colors.textPrimary,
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

            return Dialog(
              backgroundColor: colors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: AppDecorations.borderXLarge,
              ),
              insetPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s20,
                vertical: AppSpacing.s24,
              ),
              child: SingleChildScrollView(
                child: TouchArea(
                  padding: AppSpacing.all24,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '여행 관리',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: colors.textPrimary,
                            ),
                          ),
                          TouchTarget(
                            child: PressInk(
                              onTap: () => Navigator.pop(context),
                              decoration: BoxDecoration(
                                color: colors.catBackground,
                                shape: BoxShape.circle,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(AppSpacing.s6),
                                child: Icon(
                                  Icons.close,
                                  size: 18,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      Gaps.h20,
                      TextField(
                        controller: titleController,
                        decoration: inputDeco('여행 제목 *'),
                      ),
                      Gaps.h12,
                      Row(
                        children: [
                          buildDateSelector('시작일', startDate, () async {
                            if (!keepSettings(context)) return;
                            final picked = await showDatePicker(
                              context: context,
                              helpText: '여행 시작일 선택',
                              initialDate: startDate,
                              firstDate: DateTime(2020),
                              lastDate: DateTime(2030),
                              locale: const Locale('ko', 'KR'),
                            );
                            if (!context.mounted || !keepSettings(context)) return;
                            if (picked != null) {
                              setModalState(() {
                                startDate = picked;
                                if (endDate.isBefore(startDate)) {
                                  endDate = startDate;
                                }
                              });
                            }
                          }),
                          Gaps.w12,
                          buildDateSelector('종료일', endDate, () async {
                            if (!keepSettings(context)) return;
                            final picked = await showDatePicker(
                              context: context,
                              helpText: '여행 종료일 선택',
                              initialDate:
                                  endDate.isBefore(startDate)
                                      ? startDate
                                      : endDate,
                              firstDate: startDate,
                              lastDate: DateTime(2030),
                              locale: const Locale('ko', 'KR'),
                            );
                            if (!context.mounted || !keepSettings(context)) return;
                            if (picked != null) {
                              setModalState(() {
                                endDate = picked;
                              });
                            }
                          }),
                        ],
                      ),
                      Gaps.h12,
                      Container(
                        padding: AppSpacing.all16,
                        decoration: BoxDecoration(
                          color: colors.catBackground,
                          borderRadius: AppDecorations.borderLarge,
                          border: Border.all(color: colors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              '방문 도시와 날짜',
                              style: AppTextStyles.bodyMedium.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Gaps.h4,
                            Text(
                              '현재 방문 순서와 도시별 체류 날짜예요.',
                              style: AppTextStyles.bodySmall.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
                            Gaps.h8,
                            FutureBuilder<Result<List<TripStop>, Exception>>(
                              future: stopsFuture,
                              builder: (context, snapshot) {
                                final result = snapshot.data;
                                if (result == null) {
                                  return const LinearProgressIndicator();
                                }
                                return result.when(
                                  success: (stops) {
                                    if (stops.isEmpty) {
                                      return Text(
                                        '등록된 방문 도시가 없어요.',
                                        style: AppTextStyles.bodySmall,
                                      );
                                    }
                                    final ordered = List<TripStop>.of(
                                      stops,
                                    )..sort(
                                      (left, right) =>
                                          left.position.compareTo(right.position),
                                    );
                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        for (
                                          var index = 0;
                                          index < ordered.length;
                                          index++
                                        )
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              bottom: AppSpacing.s4,
                                            ),
                                            child: Text(
                                              _stopSummary(index, ordered[index]),
                                              style: AppTextStyles.bodySmall,
                                            ),
                                          ),
                                      ],
                                    );
                                  },
                                  failure:
                                      (_) => Text(
                                        '방문 도시를 불러오지 못했어요.',
                                        style: AppTextStyles.bodySmall.copyWith(
                                          color: colors.danger,
                                        ),
                                      ),
                                );
                              },
                            ),
                            Gaps.h8,
                            OutlinedButton.icon(
                              key: const Key('workspace-route-editor'),
                              onPressed: () async {
                                if (!keepSettings(context)) return;
                                Navigator.of(context).pop();
                                if (!hostContext.mounted) return;
                                await hostContext.push(
                                  '/trips/${Uri.encodeComponent(workspace.trip.id)}/route',
                                );
                              },
                              icon: const Icon(Icons.route_outlined),
                              label: const Text('방문 도시와 날짜 관리'),
                            ),
                            Gaps.h12,
                            Divider(color: colors.border, height: 1),
                            Gaps.h12,
                            Text(
                              '내 참여 날짜',
                              style: AppTextStyles.bodyMedium.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Gaps.h4,
                            Text(
                              '공유 여행 일정은 그대로 두고 내 출발일과 귀국일만 설정해요.',
                              style: AppTextStyles.bodySmall.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
                            Gaps.h8,
                            OutlinedButton.icon(
                              key: const Key('workspace-personal-dates'),
                              onPressed: () async {
                                if (!keepSettings(context)) return;
                                Navigator.of(context).pop();
                                if (!hostContext.mounted) return;
                                await hostContext.push(
                                  '/trips/${Uri.encodeComponent(workspace.trip.id)}/attendance',
                                );
                              },
                              icon: const Icon(Icons.person_outline),
                              label: const Text('내 참여 날짜 관리'),
                            ),
                          ],
                        ),
                      ),
                      Gaps.h16,
                      Text(
                        '커버 이미지 업로드',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: colors.textSecondary,
                        ),
                      ),
                      Gaps.h6,
                      PressInk(
                        onTap: () async {
                          if (!keepSettings(context)) return;
                          try {
                            final img =
                                await sl<ImagePickerService>()
                                    .pickFromGallery();
                            if (!context.mounted || !keepSettings(context)) return;
                            if (img != null) {
                              setModalState(() {
                                pickedImageFile = img;
                                selectedImageName = path.basename(img.path);
                                isImageDeleted = false;
                              });
                            }
                          } catch (e) {
                            if (context.mounted && keepSettings(context)) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('이미지 선택 실패: $e')),
                              );
                            }
                          }
                        },
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: AppDecorations.borderLarge,
                          border: Border.all(color: colors.border),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.s16,
                            vertical: AppSpacing.s14,
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.s10,
                                  vertical: AppSpacing.s6,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.surface,
                                  borderRadius: AppDecorations.borderSmall,
                                  border: Border.all(color: colors.border),
                                ),
                                child: Text(
                                  '파일 선택',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: colors.textPrimary,
                                  ),
                                ),
                              ),
                              Gaps.w12,
                              Expanded(
                                child: Text(
                                  selectedImageName ??
                                      ((hasCover && !isImageDeleted)
                                          ? '기존 이미지 사용 중'
                                          : '선택한 파일 없음'),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.textSecondary,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (pickedImageFile != null ||
                          (hasCover && !isImageDeleted)) ...[
                        Gaps.h12,
                        Stack(
                          children: [
                            ClipRRect(
                              borderRadius: AppDecorations.borderMedium,
                              child: Container(
                                width: double.infinity,
                                height: 120,
                                color: colors.catBackground,
                                child:
                                    pickedImageFile != null
                                        ? PickedPhoto(
                                          pickedImageFile!,
                                          errorBuilder:
                                              (_, __, ___) => Container(
                                                decoration: BoxDecoration(
                                                  color: colors.catBackground,
                                                ),
                                                child: Center(
                                                  child: Icon(
                                                    Icons.broken_image,
                                                    color: colors.textSecondary,
                                                  ),
                                                ),
                                              ),
                                        )
                                        : LayoutBuilder(
                                          builder:
                                              (context, constraints) =>
                                                  (existingCoverPath ?? '')
                                                          .startsWith(
                                                            '/api/places/photo',
                                                          )
                                                      ? PlacePhotoImage(
                                                        coverImage:
                                                            existingCoverPath,
                                                        width:
                                                            constraints.maxWidth,
                                                        height: 120,
                                                        fit: BoxFit.cover,
                                                        fallback: Container(
                                                          decoration: BoxDecoration(
                                                            color:
                                                                colors
                                                                    .catBackground,
                                                          ),
                                                        ),
                                                      )
                                                      : TripCoverImage(
                                                        tripId: workspace.trip.id,
                                                        imageUrl: existingCoverPath ?? '',
                                                        width:
                                                            constraints.maxWidth,
                                                        height: 120,
                                                        fit: BoxFit.cover,
                                                        errorWidget: Container(
                                                          decoration: BoxDecoration(
                                                            color:
                                                                colors
                                                                    .catBackground,
                                                          ),
                                                          child: Center(
                                                            child: Icon(
                                                              Icons.broken_image,
                                                              color:
                                                                  colors
                                                                      .textSecondary,
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                        ),
                              ),
                            ),
                            Positioned(
                              top: 0,
                              right: 0,
                              child: TouchArea(
                                padding: const EdgeInsets.all(AppSpacing.s10),
                                child: TouchTarget(
                                  child: PressInk(
                                    onTap: () {
                                      setModalState(() {
                                        pickedImageFile = null;
                                        selectedImageName = null;
                                        if (hasCover) {
                                          isImageDeleted = true;
                                        }
                                      });
                                    },
                                    decoration: BoxDecoration(
                                      color: Colors.black54,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.all(
                                        AppSpacing.s4,
                                      ),
                                      child: const Icon(
                                        Icons.close,
                                        size: 16,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      Gaps.h24,
                      if (endDate.isBefore(startDate)) ...[
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            '종료일은 시작일보다 빠를 수 없습니다.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              color: colors.danger,
                              height: 1.5,
                            ),
                          ),
                        ),
                        Gaps.h12,
                      ],
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(context),
                              style: OutlinedButton.styleFrom(
                                padding: AppSpacing.v14,

                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                side: BorderSide(color: colors.border),
                              ),
                              child: Text(
                                '취소',
                                style: TextStyle(
                                  color: colors.textSecondary,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                          Gaps.w12,
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () async {
                                if (!keepSettings(context)) return;
                                final title = titleController.text.trim();
                                if (title.isEmpty) return;
                                // 저장본으로 연 창일 수 있다. 바꾸지 않은 제목과 날짜는
                                // 그새 서버에서 읽은 값을 보낸다.
                                final latest =
                                    ref
                                        .read(
                                          currentUserTripWorkspaceProvider(
                                            workspace.trip.id,
                                          ),
                                        )
                                        .whenOrNull(success: (w) => w.trip) ??
                                    workspace.trip;
                                final start =
                                    startDate == openedStart
                                        ? latest.startDate
                                        : startDate
                                            .toIso8601String()
                                            .substring(0, 10);
                                final end =
                                    endDate == openedEnd
                                        ? latest.endDate
                                        : endDate
                                            .toIso8601String()
                                            .substring(0, 10);
                                if (end.compareTo(start) < 0) {
                                  // 그새 온 날짜 때문이니, 그 날짜를 보여 주고
                                  // 다시 고르게 한다. 안내는 버튼 위에 나온다.
                                  setModalState(() {
                                    if (startDate == openedStart) {
                                      startDate =
                                          openedStart =
                                              DateTime.tryParse(start) ??
                                              startDate;
                                    }
                                    if (endDate == openedEnd) {
                                      endDate =
                                          openedEnd =
                                              DateTime.tryParse(end) ?? endDate;
                                    }
                                  });
                                  return;
                                }
                                final viewer = ref.read(currentWorkspaceViewerProvider);
                                Navigator.pop(context);

                                final result = await ref
                                    .read(
                                      currentUserTripWorkspaceProvider(
                                        workspace.trip.id,
                                      ).notifier,
                                    )
                                    .patchTripMetadata(
                                      TripDetailsPatch(
                                        title:
                                            title == workspace.trip.title
                                                ? latest.title
                                                : title,
                                        startDate: start,
                                        endDate: end,
                                        cover: switch (pickedImageFile) {
                                          final File file => ReplaceTripCover(
                                            file,
                                          ),
                                          null when isImageDeleted =>
                                            const RemoveTripCover(),
                                          null => const KeepTripCover(),
                                        },
                                      ),
                                    );

                                if (!hostContext.mounted ||
                                    viewer != ref.read(currentWorkspaceViewerProvider)) {
                                  return;
                                }
                                result.when(
                                  success: (_) {
                                    if (!ref.read(workspaceReadStatusProvider(
                                      workspace.trip.id,
                                    )).savedButRefreshFailed) {
                                      ScaffoldMessenger.of(hostContext).showSnackBar(
                                        const SnackBar(
                                          content: Text('여행 정보가 성공적으로 수정되었습니다.'),
                                        ),
                                      );
                                    }
                                  },
                                  failure: (e) {
                                    if (hostContext.mounted) {
                                      ScaffoldMessenger.of(hostContext).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            '여행 정보 수정 실패: ${e.toString().replaceAll('Exception: ', '')}',
                                          ),
                                        ),
                                      );
                                    }
                                  },
                                );
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: colors.buttonBackground,
                                padding: AppSpacing.v14,

                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                elevation: 0,
                              ),
                              child: const Text(
                                '관리 완료',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                        ],
                      ),
                      Gaps.h20,
                      Divider(color: colors.border, height: 1),
                      Gaps.h20,
                      Text(
                        '여행을 삭제하면 사진, 일정, 장소, 경비 기록이 모두 함께 삭제됩니다. 삭제 후에는 되돌릴 수 없습니다.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11,
                          color: colors.textSecondary,
                          height: 1.5,
                        ),
                      ),
                      Gaps.h12,
                      ElevatedButton(
                        onPressed: () async {
                          if (!keepSettings(context)) return;
                          await deleteTripWorkspace(
                            context,
                            ref,
                            workspace.trip.id,
                            keepSettings,
                          );
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: colors.dangerLight,
                          foregroundColor: colors.danger,
                          side: BorderSide(color: colors.danger),
                          padding: AppSpacing.v14,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          elevation: 0,
                        ).withPressMark(context),
                        child: const Text(
                          '여행 삭제하기',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
  );
}

String _stopSummary(int index, TripStop stop) {
  final destination = stop.destination;
  final country = koreanCountryName(destination?.countryIso2 ?? '');
  final place =
      destination?.cityName?.trim().isNotEmpty == true
          ? destination!.cityName!.trim()
          : destination?.rawLabel?.trim().isNotEmpty == true
          ? destination!.rawLabel!.trim()
          : country;
  final dates =
      stop.localStartDate == null || stop.localEndDate == null
          ? '날짜 미정'
          : '${stop.localStartDate} - ${stop.localEndDate}';
  return '${index + 1}. $country · $place · $dates';
}

/// What leaving would leave open, from what the app has already read.
String? _openSettlementWarning(WidgetRef ref, String tripId, String userId) {
  final workspace = ref
      .read(currentUserTripWorkspaceProvider(tripId))
      .whenOrNull(success: (workspace) => workspace);
  final mine = [
    for (final share in openShares(workspace?.expenses ?? const []))
      if (share.expense.paidBy == userId || share.debtors.contains(userId))
        share,
  ];
  if (mine.isEmpty) return null;
  // The sum only when the settlement is on screen: asking for it here would
  // be a new request.
  final book =
      ref.exists(settlementProvider(tripId))
          ? ref.read(settlementProvider(tripId)).asData?.value.projection
          : null;
  final net =
      book == null || book.status == SettlementProjectionStatus.review
          ? null
          : book.balances[userId]?.netMinor;
  final sum =
      net == null || net == BigInt.zero
          ? ''
          : '\n${net.isNegative ? '보낼 금액' : '받을 금액'} '
              '${formatSettlementAmount(book!, net.abs())}';
  return '${openShareNames(mine)} 정산이 아직 안 끝났어요.$sum\n'
      '지금 나가면 다시 들어올 때까지\n정산이 멈춰요.';
}

Future<void> leaveTripWorkspace(
  BuildContext context,
  WidgetRef ref,
  String tripId,
) async {
  final currentUserId = ref.read(currentUserProvider)?.id;
  if (currentUserId == null) return;
  final viewer = ref.read(currentWorkspaceViewerProvider);
  // 저장본만으로는 끝나지 않은 정산을 알 수 없다. 서버가 답한 뒤에만 나간다.
  final status = ref.read(workspaceReadStatusProvider(tripId));
  if (status.loaded.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          status.failed.isEmpty
              ? '여행 정보를 불러오는 중...'
              : '여행 정보를 다시 조회해 주세요.',
        ),
      ),
    );
    return;
  }

  final warning = _openSettlementWarning(ref, tripId, currentUserId);
  final confirm = await showDialog<bool>(
    context: context,
    builder:
        (context) => AlertDialog(
          title: const Text('여행 나가기 🚪'),
          content: Text(
            ['이 여행에서 나갈까요?', if (warning != null) warning].join('\n\n'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소'),
            ),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: AppColors.danger,
              ).withPressMark(context),

              onPressed: () => Navigator.pop(context, true),
              child: const Text('나가기'),
            ),
          ],
        ),
  );

  if (confirm == true &&
      context.mounted &&
      viewer == ref.read(currentWorkspaceViewerProvider) &&
      !ref.read(workspaceReadStatusProvider(tripId)).unavailable) {
    await _removeTrip(context, ref, tripId, leavingUser: currentUserId);
  }
}

Future<void> deleteTripWorkspace(
  BuildContext context,
  WidgetRef ref,
  String tripId,
  bool Function(BuildContext) keepSettings,
) async {
  final confirm = await showDialog<bool>(
    context: context,
    builder:
        (context) => AlertDialog(
          title: const Text('여행 삭제'),
          content: const Text(
            '정말로 이 여행을 삭제하시겠습니까?\n해당 여행의 모든 일정, 지출 및 사진 데이터가 함께 영구 삭제되며 복구할 수 없습니다.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소'),
            ),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: AppColors.danger,
              ).withPressMark(context),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('삭제'),
            ),
          ],
        ),
  );

  if (!context.mounted || !keepSettings(context)) return;
  if (confirm == true) {
    await _removeTrip(context, ref, tripId);
  }
}

Future<void> _removeTrip(
  BuildContext context,
  WidgetRef ref,
  String tripId, {
  String? leavingUser,
}) async {
  // 성공하면 저장 파일을 지우는 동안 헤더부터 사라진다. 헤더의 ref 대신
  // 같은 계정의 목록에 반영하고, 다른 화면으로 옮겼다면 따라가지 않는다.
  final scope = ProviderScope.containerOf(context, listen: false);
  final viewer = ref.read(currentWorkspaceViewerProvider);
  final route = ModalRoute.of(context);
  final tripRoute = ModalRoute.of(ref.context);
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  final workspace = ref.read(currentUserTripWorkspaceProvider(tripId).notifier);
  final result =
      leavingUser == null
          ? await workspace.deleteTrip()
          : await workspace.leaveTrip(leavingUser);
  if (!navigator.mounted || scope.read(currentWorkspaceViewerProvider) != viewer) {
    return;
  }
  result.when(
    success: (_) {
      scope.read(tripListViewModelProvider.notifier)
        ..removeTrip(tripId)
        ..loadTrips();
      if (route?.isCurrent != true) {
        // 같은 여행 아래에서만 열린 상세·정렬·사진·편집 창을 함께 닫는다.
        // 다른 여행이나 목록으로 이미 옮겼다면 그 화면은 건드리지 않는다.
        if (tripRoute != null &&
            tripRoute.isActive &&
            router.routerDelegate.state.pathParameters['tripId'] == tripId) {
          navigator.popUntil((page) => page == tripRoute || page.isFirst);
          return;
        }
        // 지금 보는 화면은 그대로 두고, 지운 여행의 관리 창만 치운다.
        if (leavingUser == null && route is DialogRoute && route.isActive) {
          navigator.removeRoute(route);
        }
        return;
      }
      final removal = leavingUser == null
          ? WorkspaceRemoval.deleted
          : WorkspaceRemoval.left;
      messenger.showSnackBar(SnackBar(content: Text(removal.message)));
      router.go('/trips');
    },
    failure: (error) {
      final action = leavingUser == null ? '삭제' : '나가기';
      final reason = error is TripRemovalFailure ? error : TripRemovalFailure.unknown;
      // 관리 창이나 새로 연 화면 뒤에 실패 안내가 가려지지 않게 한다.
      showDialog<void>(
        context: navigator.overlay!.context,
        builder: (context) => AlertDialog(
          title: Text('여행 $action 실패'),
          content: Text(reason.message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('확인'),
            ),
          ],
        ),
      );
    },
  );
}
