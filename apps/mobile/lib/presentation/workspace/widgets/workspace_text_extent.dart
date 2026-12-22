import 'package:flutter/widgets.dart';

/// [Text]가 [context]에서 [style]로 [text]를 그릴 때 차지하는 크기.
///
/// 물려받는 글꼴과 화면 글자 배율을 [Text]와 같은 순서로 적용한다. 글자가
/// 커질 때 그 글자를 담는 칸의 폭과 높이를 미리 맞춰 잡는 데 쓴다.
/// [maxWidth]를 주면 그 폭에서 줄바꿈한 크기를 돌려준다.
Size textExtent(
  BuildContext context,
  String text,
  TextStyle style, {
  double maxWidth = double.infinity,
}) {
  final defaults = DefaultTextStyle.of(context);
  var effective = defaults.style.merge(style);
  if (MediaQuery.boldTextOf(context)) {
    effective = effective.merge(const TextStyle(fontWeight: FontWeight.bold));
  }
  final painter = TextPainter(
    text: TextSpan(text: text, style: effective),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    locale: Localizations.maybeLocaleOf(context),
    textWidthBasis: defaults.textWidthBasis,
    textHeightBehavior:
        defaults.textHeightBehavior ??
        DefaultTextHeightBehavior.maybeOf(context),
  )..layout(maxWidth: maxWidth);
  final size = painter.size;
  painter.dispose();
  return size;
}
