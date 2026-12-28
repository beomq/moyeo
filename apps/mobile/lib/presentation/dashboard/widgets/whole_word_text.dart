import 'package:flutter/widgets.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_text_extent.dart';

/// 띄어쓰기에서만 줄을 바꾸는 글. 한글은 글자 사이 어디서나 줄이 바뀌어서
/// `남았어요`의 마지막 글자만 다음 줄로 넘어갈 수 있다. 한 줄보다 긴 낱말만
/// 중간에서 끊는다.
class WholeWordText extends StatelessWidget {
  const WholeWordText(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final lines = <String>[];
      for (final word in text.split(' ')) {
        final joined = lines.isEmpty ? word : '${lines.last} $word';
        if (lines.isNotEmpty &&
            textExtent(context, joined, style).width <= constraints.maxWidth) {
          lines.last = joined;
        } else {
          lines.add(word);
        }
      }
      return Text(lines.join('\n'), style: style, semanticsLabel: text);
    },
  );
}
