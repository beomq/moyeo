import 'package:flutter/widgets.dart';

/// Keep visited tabs mounted, but expose only the selected tab's vertical
/// scroll positions to the surrounding NestedScrollView.
class WorkspaceTabStack extends StatelessWidget {
  const WorkspaceTabStack({
    super.key,
    required this.index,
    required this.children,
    this.hiddenBottomPadding,
  });

  final int index;
  final List<Widget> children;
  final double? hiddenBottomPadding;

  @override
  Widget build(BuildContext context) {
    final parent = PrimaryScrollController.maybeOf(context);
    final media = MediaQuery.of(context);
    // IndexedStack still lays out detached lists. Losing the safe area in
    // both a nested list and its parent can shrink the scroll range faster
    // than the keyboard shrinks the viewport, clamping the saved position.
    final hidden = media.copyWith(
      padding: media.padding.copyWith(bottom: hiddenBottomPadding),
      viewPadding: media.viewPadding.copyWith(bottom: hiddenBottomPadding),
    );
    return IndexedStack(
      index: index,
      children: [
        for (final (slot, child) in children.indexed)
          if (parent == null || child is SizedBox)
            child
          else
            _TabScrollScope(
              key: PageStorageKey(slot),
              parent: parent,
              active: slot == index,
              child: MediaQuery(
                data: slot == index ? media : hidden,
                child: child,
              ),
            ),
      ],
    );
  }
}

class _TabScrollScope extends StatefulWidget {
  const _TabScrollScope({
    super.key,
    required this.parent,
    required this.active,
    required this.child,
  });

  final ScrollController parent;
  final bool active;
  final Widget child;

  @override
  State<_TabScrollScope> createState() => _TabScrollScopeState();
}

class _TabScrollScopeState extends State<_TabScrollScope> {
  late final _TabController _controller = _TabController(widget.parent, widget.active);

  @override
  void didUpdateWidget(_TabScrollScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    _controller.connect(widget.parent, widget.active);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PrimaryScrollController(
    controller: _controller,
    automaticallyInheritForPlatforms: TargetPlatform.values.toSet(),
    child: widget.child,
  );
}

// Scrollable owns the position. Always let the nested controller create it:
// switching to an ordinary ScrollPosition would lose the header coordinator.
class _TabController extends ScrollController {
  _TabController(this._parent, this._active);

  ScrollController _parent;
  bool _active;

  void connect(ScrollController parent, bool active) {
    if (_parent == parent && _active == active) return;
    if (_active) positions.forEach(_parent.detach);
    _parent = parent;
    _active = active;
    if (_active) positions.forEach(_parent.attach);
  }

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _parent.createScrollPosition(physics, context, oldPosition);

  @override
  void attach(ScrollPosition position) {
    super.attach(position);
    if (_active) _parent.attach(position);
  }

  @override
  void detach(ScrollPosition position) {
    if (_active) _parent.detach(position);
    super.detach(position);
  }
}
