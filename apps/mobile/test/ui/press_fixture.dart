import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/press_mark.dart';

/// 지금 화면에서 손가락 하나를 받는 곳.
class Pressable {
  Pressable._(this.element, this.box, this.point, this.shown);

  final Element element;
  final RenderBox box;

  /// 이웃이나 안쪽 버튼이 아니라 이곳이 손을 받는 점.
  final Offset point;

  /// 화면 밖이나 고정된 줄 밑을 뺀, 눌리는 넓이.
  final double shown;

  Rect get area => _area(box);

  /// 안에 든 글자나 아이콘. 둘 다 없으면 위젯 이름.
  String get name {
    final words = <String>[];
    void visit(Element child) {
      switch (child.widget) {
        case RichText(:final text):
          final word = text.toPlainText(includePlaceholders: false).trim();
          final code = word.isEmpty ? 0 : word.runes.first;
          words.add(
            code >= 0xe000 && code < 0xf900
                ? '아이콘 ${code.toRadixString(16)}'
                : word.replaceAll('\n', ' '),
          );
        default:
      }
      child.visitChildren(visit);
    }

    element.visitChildren(visit);
    final said = words.where((word) => word.isNotEmpty).join(' ');
    if (said.isNotEmpty) return said;
    String? owner;
    element.visitAncestorElements((parent) {
      final type = '${parent.widget.runtimeType}';
      if (type.startsWith('_') || _plumbing.contains(type)) return true;
      owner = type;
      return false;
    });
    return owner ?? '이름 없음';
  }

  static const _plumbing = {
    'GestureDetector',
    'Semantics',
    'MouseRegion',
    'Focus',
    'Actions',
    'InkWell',
  };
}

/// 글 입력칸인지. 입력칸은 누름 대신 커서로 답한다.
bool _types(Element element) {
  var typed = element.widget is EditableText;
  void visit(Element child) {
    typed = typed || child.widget is EditableText;
    if (!typed) child.visitChildren(visit);
  }

  element.visitChildren(visit);
  return typed;
}

Rect _area(RenderBox box) => Rect.fromPoints(
  box.localToGlobal(Offset.zero),
  box.localToGlobal(box.size.bottomRight(Offset.zero)),
);

/// 화면에 보이고 지금 눌리는 곳을 모두 찾는다. 글 입력칸과 창 바깥은 뺀다.
List<Pressable> pressables(WidgetTester tester) {
  final view = Offset.zero & tester.binding.renderViews.single.size;
  final found = <RenderPointerListener, Element>{};
  void visit(Element element) {
    if (element.widget case RawGestureDetector(:final gestures)
        when gestures.containsKey(TapGestureRecognizer) ||
            gestures.containsKey(LongPressGestureRecognizer)) {
      RenderObject? object = element.renderObject;
      while (object != null && object is! RenderPointerListener) {
        object = object is RenderProxyBox ? object.child : null;
      }
      if (object is RenderPointerListener &&
          object.attached &&
          !_types(element)) {
        found[object] = element;
      }
    }
    element.visitChildren(visit);
  }

  visit(tester.binding.rootElement!);

  Pressable? place(RenderPointerListener box, Element element) {
    if (!box.hasSize || box.size.isEmpty) return null;
    final area = _area(box).intersect(view);
    if (area.isEmpty || !area.isFinite) return null;
    Offset? point;
    var takes = 0;
    const steps = [.5, .05, .2, .35, .65, .8, .95];
    for (final y in steps) {
      for (final x in steps) {
        final at = area.topLeft + Offset(area.width * x, area.height * y);
        final takers = tester
            .hitTestOnBinding(at)
            .path
            .map((entry) => entry.target)
            .where(found.containsKey);
        if (takers.contains(box)) takes++;
        if (takers.isNotEmpty && identical(takers.first, box)) point ??= at;
      }
    }
    if (point == null) return null;
    final shown =
        area.width * area.height * takes / steps.length / steps.length;
    return Pressable._(element, box, point, shown);
  }

  return [
    for (final MapEntry(key: box, value: element) in found.entries)
      place(box, element),
  ].nonNulls.toList();
}

/// 화면의 원본 픽셀. 논리 픽셀 하나에 한 점.
class Frame {
  Frame(this.width, this.pixels);

  final int width;
  final Uint32List pixels;

  static Future<Frame> of(WidgetTester tester) async {
    final view = tester.binding.renderViews.single;
    final ratio = view.flutterView.devicePixelRatio;
    final layer = view.debugLayer! as OffsetLayer;
    return (await tester.runAsync(() async {
      final image = await layer.toImage(
        Offset.zero & view.size * ratio,
        pixelRatio: 1 / ratio,
      );
      final bytes = await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      final width = image.width;
      image.dispose();
      return Frame(width, bytes!.buffer.asUint32List());
    }))!;
  }

  /// [point]의 색.
  Color at(Offset point) {
    final bytes = pixels.buffer.asUint8List(
      (point.dy.floor() * width + point.dx.floor()) * 4,
      4,
    );
    return Color.fromARGB(bytes[3], bytes[0], bytes[1], bytes[2]);
  }

  /// [other]와 색이 다른 점의 한가운데들.
  List<Offset> changed(Frame other) => [
    for (var i = 0; i < pixels.length; i++)
      if (pixels[i] != other.pixels[i])
        Offset(i % width + .5, (i ~/ width) + .5),
  ];
}

/// 파일에서 읽는 사진이 다 그려질 때까지 기다린다.
Future<void> showPictures(WidgetTester tester) async {
  bool waiting() => tester
      .widgetList<RawImage>(find.byType(RawImage))
      .any((picture) => picture.image == null);
  for (var turn = 0; turn < 400 && waiting(); turn++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
  }
  expect(waiting(), isFalse);
  await tester.pumpAndSettle();
}

/// [point]에 손을 대고 150ms를 기다린다. 100ms부터 누른 것으로 친다.
Future<TestGesture> holdAt(WidgetTester tester, Offset point) async {
  final finger = await tester.startGesture(point);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 50));
  return finger;
}

/// 화면 어디든 남아 있는 눌림 표시.
List<InkFeature> inks(WidgetTester tester) {
  final found = <InkFeature>[];
  void visit(RenderObject object) {
    if (object is MaterialInkController) {
      final features = (object as dynamic).debugInkFeatures;
      for (final ink in features as List<InkFeature>? ?? const <InkFeature>[]) {
        if (ink is! InkDecoration) found.add(ink);
      }
    }
    object.visitChildren(visit);
  }

  visit(tester.binding.renderViews.single);
  return found;
}

/// 앱이 정한 네 색이 아니거나 원처럼 퍼지는 표시. 줄이 대신 반응하는 네모와
/// 동그라미의 투명한 표시는 뺀다.
List<InkFeature> strangeMarks(WidgetTester tester) {
  final own = {
    PressMark.onLight,
    PressMark.onDark,
    PressMark.onStrong,
    PressMark.onPhoto,
  };
  return [
    for (final ink in inks(tester))
      if (ink is! InkHighlight || (ink.color.a > 0 && !own.contains(ink.color)))
        ink,
  ];
}
