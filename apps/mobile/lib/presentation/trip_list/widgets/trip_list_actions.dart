import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';

/// 새 여행 만들기와 초대 코드로 참여를 나란히 둔다. 좁으면 위아래로 놓는다.
class TripListActions extends StatelessWidget {
  final VoidCallback onCreate;
  final VoidCallback onJoin;

  const TripListActions({
    super.key,
    required this.onCreate,
    required this.onJoin,
  });

  @override
  Widget build(BuildContext context) {
    final create = CustomButton(
      text: '새 여행 만들기',
      size: ButtonSize.medium,
      onPressed: onCreate,
    );
    final join = CustomButton.outlined(
      text: '초대 코드로 참여',
      size: ButtonSize.medium,
      onPressed: onJoin,
    );
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < MediaQuery.textScalerOf(context).scale(276)) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [create, Gaps.h8, join],
          );
        }
        return Row(
          children: [Expanded(child: create), Gaps.w8, Expanded(child: join)],
        );
      },
    );
  }
}
