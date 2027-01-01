part of 'global_city_picker_screen.dart';

class _SelectionBar extends StatelessWidget {
  const _SelectionBar({
    required this.selections,
    required this.compact,
    required this.remove,
    required this.limit,
  });
  final List<GlobalDestinationSelection> selections;
  final bool compact;
  final ValueChanged<int> remove;
  final int? limit;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final count = selections.length;
    return Container(
      padding: EdgeInsets.fromLTRB(24, compact ? 0 : 8, 24, compact ? 4 : 16),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (count > 0)
            Row(
              children: [
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    padding: const EdgeInsets.only(right: 8),
                  ),
                  onPressed:
                      () => showModalBottomSheet<void>(
                        context: context,
                        builder:
                            (_) => _PickerSheet(
                              title: '선택한 도시 $count곳',
                              items: [
                                for (final (i, s) in selections.indexed)
                                  ListTile(
                                    leading: Text('${i + 1}'),
                                    title: Text(s.displayName),
                                    subtitle: Text(s.countryName),
                                  ),
                              ],
                            ),
                      ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$count곳',
                        semanticsLabel: '선택한 도시 $count곳 순서 보기',
                        style: AppTextStyles.bodySmall.copyWith(
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                      Icon(
                        Icons.expand_more,
                        size: 18,
                        color: colors.textPrimary,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final (i, s) in selections.indexed)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: Semantics(
                              onTap: () => remove(i),
                              child: TouchArea(
                                child: SizedBox(
                                  height: 44,
                                  child: Center(
                                    child: TouchTarget(
                                      child: SizedBox(
                                        height: 32,
                                        child: PressInk(
                                          onTap: () => remove(i),
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(
                                              32,
                                            ),
                                            border: Border.all(
                                              color: colors.borderDark,
                                            ),
                                            color: colors.catBackground,
                                          ),
                                          canRequestFocus: true,
                                          enableFeedback: true,
                                          excludeFromSemantics: true,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10.5,
                                            ),
                                            alignment: Alignment.center,
                                            child: Text(
                                              '${s.displayName} · ${s.countryIso2} ×',
                                              semanticsLabel:
                                                  '${s.displayName} ${s.countryName} 제거',
                                              style: AppTextStyles.caption
                                                  .copyWith(
                                                    fontSize: 13,
                                                    color: colors.textPrimary,
                                                  ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          CustomButton(
            key: const Key('city-picker-submit'),
            text:
                count == 0
                    ? '도시를 선택해 주세요'
                    : count >= 100
                    ? '$count곳 추가'
                    : '선택한 도시 $count곳 추가',
            enabled: count > 0 && (limit == null || count <= limit!),
            onPressed: () => Navigator.pop(context, selections),
          ),
        ],
      ),
    );
  }
}

class _PickerSheet extends StatelessWidget {
  const _PickerSheet({required this.title, required this.items});
  final String title;
  final List<Widget> items;
  @override
  Widget build(BuildContext context) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          title: Text(title, style: AppTextStyles.titleMedium),
          trailing: IconButton(
            tooltip: '닫기',
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close),
          ),
        ),
        Flexible(child: ListView(shrinkWrap: true, children: items)),
      ],
    ),
  );
}

class _ManualDialog extends StatefulWidget {
  const _ManualDialog(this.country);
  final String country;
  @override
  State<_ManualDialog> createState() => _ManualDialogState();
}

class _ManualDialogState extends State<_ManualDialog> {
  String label = '';
  String zone = '';
  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text('${widget.country} · 도시 직접 입력'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          key: const Key('manual-city-label'),
          autofocus: true,
          onChanged: (v) => setState(() => label = v.trim()),
          decoration: const InputDecoration(
            labelText: '도시 또는 지역 원문',
            hintText: '예: 도쿄',
          ),
        ),
        Gaps.h12,
        TextField(
          key: const Key('manual-city-timezone'),
          onChanged: (v) => zone = v.trim(),
          decoration: const InputDecoration(
            labelText: '현지 시간대 (선택)',
            hintText: '예: Asia/Tokyo',
            helperText: '예: 도쿄는 Asia/Tokyo',
            helperMaxLines: 2,
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('취소'),
      ),
      FilledButton(
        onPressed:
            label.isEmpty ? null : () => Navigator.pop(context, (label, zone)),
        child: const Text('추가'),
      ),
    ],
  );
}
