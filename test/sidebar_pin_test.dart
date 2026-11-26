import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kSecondaryMouseButton;

import 'package:coora/core/i18n.dart';
import 'package:coora/core/models.dart';
import 'package:coora/shared/workspace_tile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void _setDesktopViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  testWidgets(
    'WorkspaceSidebarTile prevents accidental pin on click/hover and opens pin menu via more button',
    (tester) async {
      _setDesktopViewport(tester);
      L10n.lang = 'en';

      var toggleCount = 0;
      var pinCount = 0;
      final ws = WorkspaceSummary(
        id: 'ws-1',
        name: 'Kelompok A',
        openBlockers: 3,
        myRole: 'owner',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 260,
                child: WorkspaceSidebarTile(
                  w: ws,
                  open: false,
                  pinned: false,
                  onToggle: () => toggleCount++,
                  onTogglePin: () => pinCount++,
                  canAcceptDrop: (_) => false,
                  onReorderDrop: (_, _) {},
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.more_horiz), findsNothing);
      expect(find.byIcon(Icons.push_pin_outlined), findsNothing);
      final badgeRectBefore = tester.getRect(find.byType(SidebarBadge));
      final chevronRectBefore = tester.getRect(find.byType(SidebarChevron));

      // Clicking name, red badge, or chevron only toggles dropdown.
      await tester.tap(find.text('Kelompok A'));
      await tester.pump();
      await tester.tap(find.byType(SidebarBadge));
      await tester.pump();
      await tester.tap(find.byType(SidebarChevron));
      await tester.pump();
      expect(toggleCount, 3);
      expect(pinCount, 0);

      // Hovering reveals the more button at far right without shifting badge or chevron.
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await tester.pump();
      await gesture.moveTo(tester.getCenter(find.text('Kelompok A')));
      await tester.pumpAndSettle();

      expect(tester.getRect(find.byType(SidebarBadge)), badgeRectBefore);
      expect(tester.getRect(find.byType(SidebarChevron)), chevronRectBefore);
      expect(find.byIcon(Icons.push_pin_outlined), findsNothing);
      final moreFinder = find.byIcon(Icons.more_horiz);
      expect(moreFinder, findsOneWidget);

      // Opening the options menu must not pin yet.
      await tester.tap(moreFinder);
      await tester.pumpAndSettle();
      expect(pinCount, 0);
      expect(find.text('Pin workspace'), findsOneWidget);

      // Choosing Pin workspace triggers onTogglePin only.
      await tester.tap(find.text('Pin workspace'));
      await tester.pumpAndSettle();
      expect(pinCount, 1);
      expect(toggleCount, 3);
    },
  );

  testWidgets(
    'Pinned WorkspaceSidebarTile shows passive pin and unpins only from context menu',
    (tester) async {
      _setDesktopViewport(tester);
      L10n.lang = 'en';

      var toggleCount = 0;
      var pinCount = 0;
      final ws = WorkspaceSummary(
        id: 'ws-1',
        name: 'Kelompok A',
        myRole: 'owner',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 260,
                child: WorkspaceSidebarTile(
                  w: ws,
                  open: false,
                  pinned: true,
                  onToggle: () => toggleCount++,
                  onTogglePin: () => pinCount++,
                  canAcceptDrop: (_) => false,
                  onReorderDrop: (_, _) {},
                ),
              ),
            ),
          ),
        ),
      );

      // Passive pin indicator does not intercept row clicks.
      final passivePin = find.byIcon(Icons.push_pin);
      expect(passivePin, findsOneWidget);
      await tester.tapAt(tester.getCenter(passivePin));
      await tester.pump();
      expect(toggleCount, 1);
      expect(pinCount, 0);

      // Right-clicking opens context menu with Unpin workspace.
      await tester.tap(
        find.text('Kelompok A'),
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      expect(find.text('Unpin workspace'), findsOneWidget);

      await tester.tap(find.text('Unpin workspace'));
      await tester.pumpAndSettle();
      expect(pinCount, 1);
      expect(toggleCount, 1);
    },
  );

  testWidgets(
    'WorkspaceSidebarTile vertical drag triggers onReorderDrop cleanly',
    (tester) async {
      _setDesktopViewport(tester);

      var toggleCount = 0;
      var pinCount = 0;
      final drops = <(String, String)>[];
      final ws1 = WorkspaceSummary(
        id: 'ws-1',
        name: 'Kelompok A',
        myRole: 'owner',
      );
      final ws2 = WorkspaceSummary(
        id: 'ws-2',
        name: 'Kelompok B',
        myRole: 'owner',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 260,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    WorkspaceSidebarTile(
                      w: ws1,
                      open: false,
                      pinned: false,
                      onToggle: () => toggleCount++,
                      onTogglePin: () => pinCount++,
                      canAcceptDrop: (id) => id != ws1.id,
                      onReorderDrop: (draggedId, targetId) =>
                          drops.add((draggedId, targetId)),
                    ),
                    WorkspaceSidebarTile(
                      w: ws2,
                      open: false,
                      pinned: false,
                      onToggle: () => toggleCount++,
                      onTogglePin: () => pinCount++,
                      canAcceptDrop: (id) => id != ws2.id,
                      onReorderDrop: (draggedId, targetId) =>
                          drops.add((draggedId, targetId)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      final start = tester.getCenter(find.text('Kelompok A'));
      final end = tester.getCenter(find.text('Kelompok B'));
      await tester.timedDragFrom(
        start,
        end - start,
        const Duration(milliseconds: 300),
        pointer: 1,
      );
      await tester.pumpAndSettle();

      expect(drops, [('ws-1', 'ws-2')]);
      expect(toggleCount, 0);
      expect(pinCount, 0);
    },
  );
}
