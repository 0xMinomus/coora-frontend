import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import '../core/models.dart';
import 'ui.dart';

class SidebarChevron extends StatelessWidget {
  const SidebarChevron({super.key, required this.open});
  final bool open;

  @override
  Widget build(BuildContext context) => AnimatedRotation(
    turns: open ? .25 : 0,
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180),
    curve: kEaseOut,
    child: Icon(Icons.chevron_right, size: 16, color: C.icon),
  );
}

class SidebarBadge extends StatelessWidget {
  const SidebarBadge(this.count, {super.key});
  final int count;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 20),
    height: 20,
    alignment: Alignment.center,
    padding: const EdgeInsets.symmetric(horizontal: 6),
    decoration: BoxDecoration(
      color: C.danger,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      count > 99 ? '99+' : '$count',
      style: T.smallStrong.copyWith(
        color: Colors.white,
        fontSize: 12,
        height: 1,
      ),
    ),
  );
}

class _VerticalDraggable<V extends Object> extends Draggable<V> {
  const _VerticalDraggable({
    required super.data,
    required super.feedback,
    required super.child,
    super.childWhenDragging,
    super.dragAnchorStrategy,
  });

  @override
  MultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) => VerticalMultiDragGestureRecognizer()..onStart = onStart;
}

class WorkspaceSidebarTile extends StatefulWidget {
  const WorkspaceSidebarTile({
    super.key,
    required this.w,
    required this.open,
    required this.pinned,
    required this.onToggle,
    required this.onTogglePin,
    this.onLeave,
    required this.canAcceptDrop,
    required this.onReorderDrop,
  });
  final WorkspaceSummary w;
  final bool open, pinned;
  final VoidCallback onToggle, onTogglePin;

  /// Keluar dari workspace; item menu disembunyikan bila null.
  final VoidCallback? onLeave;
  final bool Function(String draggedId) canAcceptDrop;
  final void Function(String draggedId, String targetId) onReorderDrop;

  @override
  State<WorkspaceSidebarTile> createState() => _WorkspaceSidebarTileState();
}

class _WorkspaceSidebarTileState extends State<WorkspaceSidebarTile> {
  bool _hover = false;
  bool _menuOpen = false;
  bool _dragOver = false;

  PopupMenuItem<String> _pinMenuItem() => PopupMenuItem<String>(
    value: 'pin',
    height: 36,
    child: Row(
      children: [
        Icon(
          widget.pinned ? Icons.push_pin_outlined : Icons.push_pin,
          size: 16,
          color: widget.pinned ? C.icon : C.primary,
        ),
        const SizedBox(width: 10),
        Text(
          widget.pinned
              ? tr('Lepas sematan', 'Unpin workspace')
              : tr('Sematkan workspace', 'Pin workspace'),
          style: T.body,
        ),
      ],
    ),
  );

  List<PopupMenuEntry<String>> _menuItems() => [
    _pinMenuItem(),
    if (widget.onLeave != null) ...[
      const PopupMenuDivider(height: 9),
      PopupMenuItem<String>(
        value: 'leave',
        height: 36,
        child: Row(
          children: [
            Icon(Icons.logout, size: 16, color: C.danger),
            const SizedBox(width: 10),
            Text(
              tr('Keluar dari workspace', 'Leave workspace'),
              style: T.body.copyWith(color: C.danger),
            ),
          ],
        ),
      ),
    ],
  ];

  void _onMenuSelected(String? v) {
    if (v == 'pin') widget.onTogglePin();
    if (v == 'leave') widget.onLeave?.call();
  }

  Future<void> _openContextMenu(BuildContext context, Offset globalPos) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    setState(() => _menuOpen = true);
    final selected = await showMenu<String>(
      context: context,
      color: C.surface,
      elevation: 4,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(S.rMd),
        side: BorderSide(color: C.border),
      ),
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPos.dx, globalPos.dy, 0, 0),
        Offset.zero & overlay.size,
      ),
      items: _menuItems(),
    );
    if (!mounted) return;
    setState(() => _menuOpen = false);
    _onMenuSelected(selected);
  }

  @override
  Widget build(BuildContext context) {
    final compact = isCompact(context);
    final height = compact ? 44.0 : 36.0;
    final blockerNote = widget.w.openBlockers > 0
        ? tr(
            ', ${widget.w.openBlockers} masalah terbuka',
            ', ${enCount(widget.w.openBlockers, 'open problem')}',
          )
        : '';
    final label = widget.open
        ? tr(
            'Tutup menu ${widget.w.name}$blockerNote',
            'Collapse ${widget.w.name} menu$blockerNote',
          )
        : tr(
            'Buka menu ${widget.w.name}$blockerNote',
            'Expand ${widget.w.name} menu$blockerNote',
          );
    final showMore = compact || _hover || _menuOpen;

    final feedback = Material(
      color: Colors.transparent,
      child: Container(
        width: 236,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: C.surface,
          borderRadius: BorderRadius.circular(S.rSm),
          border: Border.all(color: C.primary),
          boxShadow: E.raised,
        ),
        child: Row(
          children: [
            WorkspaceMark(widget.w.name, size: 22, url: widget.w.avatarUrl),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                widget.w.name,
                overflow: TextOverflow.ellipsis,
                style: T.bodyStrong.copyWith(fontSize: 14),
              ),
            ),
          ],
        ),
      ),
    );

    final mainButton = MouseRegion(
      cursor: SystemMouseCursors.click,
      child: Semantics(
        button: true,
        expanded: widget.open,
        label: label,
        excludeSemantics: true,
        onTap: widget.onToggle,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onToggle,
          child: SizedBox(
            height: height,
            child: Row(
              children: [
                const SizedBox(width: 8),
                WorkspaceMark(widget.w.name, size: 22, url: widget.w.avatarUrl),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.w.name,
                    overflow: TextOverflow.ellipsis,
                    style: T.body.copyWith(fontSize: 14),
                  ),
                ),
                if (widget.pinned) ...[
                  const SizedBox(width: 4),
                  IgnorePointer(
                    child: Icon(
                      Icons.push_pin,
                      size: 12,
                      color: C.primary,
                    ),
                  ),
                ],
                if (widget.w.openBlockers > 0) ...[
                  const SizedBox(width: 6),
                  SidebarBadge(widget.w.openBlockers),
                  const SizedBox(width: 4),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    final draggableMain = compact
        ? LongPressDraggable<String>(
            data: widget.w.id,
            dragAnchorStrategy: childDragAnchorStrategy,
            feedback: feedback,
            childWhenDragging: Opacity(opacity: .4, child: mainButton),
            child: mainButton,
          )
        : _VerticalDraggable<String>(
            data: widget.w.id,
            dragAnchorStrategy: childDragAnchorStrategy,
            feedback: feedback,
            childWhenDragging: Opacity(opacity: .4, child: mainButton),
            child: mainButton,
          );

    final row = MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onSecondaryTapDown: (d) => _openContextMenu(context, d.globalPosition),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 100),
            decoration: BoxDecoration(
              color: (_hover || _menuOpen) ? C.subtle : C.clear,
              borderRadius: BorderRadius.circular(S.rSm),
            ),
            foregroundDecoration: _dragOver
                ? BoxDecoration(
                    border: Border(
                      top: BorderSide(color: C.primary, width: 2),
                    ),
                  )
                : null,
            child: SizedBox(
              height: height,
              child: Row(
                children: [
                  Expanded(child: draggableMain),
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.onToggle,
                      child: SizedBox(
                        width: 24,
                        height: height,
                        child: Center(child: SidebarChevron(open: widget.open)),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 26,
                    height: height,
                    child: showMore
                        ? PopupMenuButton<String>(
                            tooltip: tr('Opsi workspace', 'Workspace options'),
                            padding: EdgeInsets.zero,
                            color: C.surface,
                            elevation: 4,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(S.rMd),
                              side: BorderSide(color: C.border),
                            ),
                            onOpened: () => setState(() => _menuOpen = true),
                            onCanceled: () {
                              if (mounted) setState(() => _menuOpen = false);
                            },
                            onSelected: (v) {
                              if (mounted) setState(() => _menuOpen = false);
                              _onMenuSelected(v);
                            },
                            itemBuilder: (_) => _menuItems(),
                            child: SizedBox(
                              width: 26,
                              height: height,
                              child: Center(
                                child: Icon(
                                  Icons.more_horiz,
                                  size: 16,
                                  color: _menuOpen ? C.primary : C.icon,
                                ),
                              ),
                            ),
                          )
                        : MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: widget.onToggle,
                              child: const SizedBox.expand(),
                            ),
                          ),
                  ),
                  const SizedBox(width: 2),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return DragTarget<String>(
      onWillAcceptWithDetails: (d) {
        final ok = widget.canAcceptDrop(d.data);
        if (ok != _dragOver) setState(() => _dragOver = ok);
        return ok;
      },
      onLeave: (_) {
        if (_dragOver) setState(() => _dragOver = false);
      },
      onAcceptWithDetails: (d) {
        if (_dragOver) setState(() => _dragOver = false);
        widget.onReorderDrop(d.data, widget.w.id);
      },
      builder: (context, _, _) => row,
    );
  }
}
