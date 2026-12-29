import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';
import 'package:moyeo/presentation/visit_map/visit_map_models.dart';

/// Connected components, not buckets: close points across a cell edge and
/// chains of neighbours belong together. Coordinates are logical screen dp.
List<List<VisitMapMarker>> groupPins(Map<VisitMapMarker, Offset> points) {
  final markers =
      points.keys.toList()..sort((a, b) => a.cityId.compareTo(b.cityId));
  final parents = List.generate(markers.length, (i) => i);
  int root(int i) {
    while (parents[i] != i) {
      parents[i] = parents[parents[i]];
      i = parents[i];
    }
    return i;
  }

  for (var i = 0; i < markers.length; i++) {
    for (var j = 0; j < i; j++) {
      if ((points[markers[i]]! - points[markers[j]]!).distanceSquared <
          44 * 44) {
        parents[root(i)] = root(j);
      }
    }
  }
  final groups = <int, List<VisitMapMarker>>{};
  for (var i = 0; i < markers.length; i++) {
    (groups[root(i)] ??= []).add(markers[i]);
  }
  return groups.values.toList();
}

class VisitPins extends StatelessWidget {
  const VisitPins({
    super.key,
    required this.size,
    required this.points,
    required this.pointsOnly,
    required this.selectedId,
    required this.canZoom,
    required this.onZoom,
    required this.onChoose,
  });
  final Size size;
  final bool pointsOnly;
  final Map<VisitMapMarker, Offset> points;
  final String? selectedId;
  final bool canZoom;
  final ValueChanged<Offset> onZoom;
  final ValueChanged<List<String>>? onChoose;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final visible = Map.fromEntries(
      points.entries.where((e) => (Offset.zero & size).contains(e.value)),
    );
    final children = <Widget>[];
    for (final group in groupPins(visible)) {
      // Anchor on an actual member, so distinct groups' centres cannot
      // collide even with an irregular chain or ring of cities.
      final selected = group.where((m) => m.cityId == selectedId).firstOrNull;
      final anchor = selected ?? group.first;
      final center = visible[anchor]!;
      final multi = group.length > 1;
      if (pointsOnly && !multi && (visible.length == 1 || selected != null)) {
        final width = (size.width - 112).clamp(44.0, 220.0);
        children.add(
          Positioned(
            left: (center.dx - width / 2).clamp(0.0, size.width - width),
            top: center.dy + 22,
            width: width,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: Text(
                  '${anchor.label} · ${anchor.visitCount}회',
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ),
        );
      }
      final zoom = canZoom && multi && group.any((m) => visible[m] != center);
      final title =
          multi
              ? '${group.length}개 도시, ${zoom ? '확대' : '목록 보기'}'
              : '${anchor.label} ${anchor.visitCount}회';
      void choose() {
        if (zoom) {
          onZoom(center);
        } else {
          onChoose?.call(group.map((m) => m.cityId).toList());
        }
      }

      children.add(
        Positioned(
          left: center.dx - 22,
          top: center.dy - 22,
          width: 44,
          height: 44,
          child: Semantics(
            button: true,
            selected: selected != null,
            label: selected == null ? title : '${anchor.label} 선택, $title',
            onTap: choose,
            excludeSemantics: true,
            child:
                pointsOnly && !multi
                    ? PressInk(
                      key: ValueKey('visit-pin-${anchor.cityId}'),
                      onTap: choose,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: colors.primary.withValues(alpha: .14),
                      ),
                      child: Icon(
                        selected == null
                            ? Icons.my_location_rounded
                            : Icons.check_circle_rounded,
                        color: colors.primary,
                        size: 28,
                      ),
                    )
                    : TouchArea(
                      key: ValueKey('visit-pin-${anchor.cityId}'),
                      child: Center(
                        child: TouchTarget(
                          child: SizedBox.square(
                            dimension:
                                selected != null
                                    ? 40
                                    : multi
                                    ? 32
                                    : 16,
                            child: PressInk(
                              onTap: choose,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: colors.surface,
                                  width: 2,
                                ),
                                color: colors.textPrimary,
                              ),
                              child: Center(
                                child:
                                    multi
                                        ? FittedBox(
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (selected != null)
                                                Icon(
                                                  Icons.check,
                                                  size: 14,
                                                  color: colors.surface,
                                                ),
                                              Text(
                                                '${group.length}',
                                                style: AppTextStyles.bodySmall
                                                    .copyWith(
                                                      color: colors.surface,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                    ),
                                              ),
                                            ],
                                          ),
                                        )
                                        : selected != null
                                        ? Icon(
                                          Icons.check,
                                          size: 22,
                                          color: colors.surface,
                                        )
                                        : null,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
          ),
        ),
      );
    }
    return Stack(children: children);
  }
}
