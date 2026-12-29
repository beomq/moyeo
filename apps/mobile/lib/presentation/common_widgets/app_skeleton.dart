import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// 공통 스켈레톤(셰이머) 위젯.
///
/// [shimmer]가 true면 좌우로 흐르는 하이라이트 효과를 적용하고,
/// false이거나 기기에서 움직임을 줄였으면 정적인 [colors.border] 색상의 placeholder를 보여준다.
///
/// 카드 난 곳곳의 로딩 스피너 대신 실제 콘텐츠와 동일한 형태의
/// placeholder를 노출할 때 사용한다.
class AppSkeleton extends StatefulWidget {
  final double? width;
  final double? height;
  final double borderRadius;
  final bool shimmer;

  const AppSkeleton({
    super.key,
    this.width,
    this.height,
    this.borderRadius = 8,
    this.shimmer = true,
  });

  @override
  State<AppSkeleton> createState() => _AppSkeletonState();
}

class _AppSkeletonState extends State<AppSkeleton>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;
  bool _moving = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    );
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAccessibilityFeatures() {
    // reduceMotion만 바뀌면 MediaQuery의 애니메이션 설정은 그대로다.
    setState(_shine);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shine();
  }

  @override
  void didUpdateWidget(covariant AppSkeleton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _shine();
  }

  /// 움직임을 줄인 기기에서는 빛을 멈춘다. 아이폰의 동작 줄이기는 reduceMotion으로,
  /// 안드로이드의 애니메이션 삭제는 disableAnimations로 온다.
  void _shine() {
    final still =
        MediaQuery.disableAnimationsOf(context) ||
        View.of(context).platformDispatcher.accessibilityFeatures.reduceMotion;
    final moving = widget.shimmer && !still;
    if (moving == _moving) return;
    _moving = moving;
    moving ? _controller.repeat() : _controller.stop();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseColor = colors.border;
    final highlightColor = isDark ? colors.borderDark : colors.surface;

    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: Container(
        width: widget.width,
        height: widget.height,
        color: baseColor,
        child:
            _moving
                ? LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth;
                    final gradientWidth = width * 2.5;
                    return AnimatedBuilder(
                      animation: _controller,
                      builder: (context, child) {
                        return Transform.translate(
                          offset: Offset(
                            -gradientWidth +
                                (gradientWidth + width) * _controller.value,
                            0,
                          ),
                          child: Container(
                            width: gradientWidth,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [baseColor, highlightColor, baseColor],
                                stops: const [0.0, 0.5, 1.0],
                              ),
                            ),
                          ),
                        );
                      },
                    );
                  },
                )
                : null,
      ),
    );
  }
}
