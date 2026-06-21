import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/common_widgets/custom_dropdown.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';

class AddLinkBottomSheet extends ConsumerStatefulWidget {
  final ScheduleItem schedule;
  final String tripId;

  const AddLinkBottomSheet({
    super.key,
    required this.schedule,
    required this.tripId,
  });

  static Future<void> show({
    required BuildContext context,
    required ScheduleItem schedule,
    required String tripId,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withAlpha(100),
      builder: (context) => AddLinkBottomSheet(
        schedule: schedule,
        tripId: tripId,
      ),
    );
  }

  @override
  ConsumerState<AddLinkBottomSheet> createState() => _AddLinkBottomSheetState();
}

class _AddLinkBottomSheetState extends ConsumerState<AddLinkBottomSheet> {
  final _urlController = TextEditingController();
  final _commentController = TextEditingController();
  String _selectedType = 'youtube';

  @override
  void dispose() {
    _urlController.dispose();
    _commentController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(24),
        ),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF3E3E4A) : const Color(0xFFD1D5DB),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            '🔗 관련 공유 링크 추가',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w900,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _urlController,
            style: TextStyle(
              fontSize: 13,
              color: colors.textPrimary,
            ),
            decoration: InputDecoration(
              labelText: '링크 URL *',
              labelStyle: TextStyle(
                color: colors.textSecondary,
                fontSize: 13,
              ),
              filled: true,
              fillColor: isDark ? const Color(0xFF1E1E24) : Colors.grey.shade50,
              enabledBorder: OutlineInputBorder(
                borderSide: BorderSide(
                  color: isDark ? const Color(0xFF2E2E38) : Colors.grey.shade200,
                  width: 1.5,
                ),
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _commentController,
            style: TextStyle(
              fontSize: 13,
              color: colors.textPrimary,
            ),
            decoration: InputDecoration(
              labelText: '설명 또는 메모',
              labelStyle: TextStyle(
                color: colors.textSecondary,
                fontSize: 13,
              ),
              filled: true,
              fillColor: isDark ? const Color(0xFF1E1E24) : Colors.grey.shade50,
              enabledBorder: OutlineInputBorder(
                borderSide: BorderSide(
                  color: isDark ? const Color(0xFF2E2E38) : Colors.grey.shade200,
                  width: 1.5,
                ),
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
          const SizedBox(height: 14),
          CustomDropdownFormField<String>(
            value: _selectedType,
            decoration: InputDecoration(
              labelText: '링크 타입',
              labelStyle: TextStyle(
                color: colors.textSecondary,
                fontSize: 13,
              ),
              filled: true,
              fillColor: isDark ? const Color(0xFF1E1E24) : Colors.grey.shade50,
            ),
            items: const [
              DropdownMenuItem(value: 'youtube', child: Text('유튜브 영상')),
              DropdownMenuItem(value: 'blog', child: Text('블로그 / 리뷰')),
            ],
            onChanged: (val) {
              if (val != null) {
                setState(() => _selectedType = val);
              }
            },
          ),
          const SizedBox(height: 24),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 50),
              backgroundColor: AppColors.primary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () async {
              final url = _urlController.text.trim();
              if (url.isEmpty) return;
              Navigator.pop(context);

              final meta = parseScheduleMeta(widget.schedule.description);
              final newLinks = List<Map<String, dynamic>>.from(meta.links);
              newLinks.add({
                'type': _selectedType,
                'url': url,
                'comment': _commentController.text.trim(),
              });

              final newPacked = jsonEncode({
                'memo': meta.memo,
                'links': newLinks,
              });

              final tripRepo = sl<TripRepository>();
              final result = await tripRepo.updateSchedule(
                id: widget.schedule.id,
                description: newPacked,
              );

              result.when(
                success: (_) async {
                  await ref
                      .read(tripWorkspaceViewModelProvider(widget.tripId).notifier)
                      .loadWorkspace(widget.tripId);
                },
                failure: (error) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('링크 추가 실패: $error')),
                    );
                  }
                },
              );
            },
            child: const Text(
              '추가 완료',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}
