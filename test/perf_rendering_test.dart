import 'package:coora/app/theme.dart';
import 'package:coora/features/landing/landing_motion.dart';
import 'package:coora/shared/ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void _setViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  testWidgets(
    'SmoothWheelScroll with shared SmoothWheelState scrolls CustomScrollView slivers cleanly',
    (tester) async {
      _setViewport(tester, const Size(1280, 800));
      final controller = ScrollController();
      final wheelState = SmoothWheelState();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: CustomScrollView(
              controller: controller,
              slivers: [
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => RepaintBoundary(
                      child: SmoothWheelScroll(
                        controller: controller,
                        state: wheelState,
                        child: FloatCard(
                          child: SizedBox(
                            height: 300,
                            child: Text('Section $index'),
                          ),
                        ),
                      ),
                    ),
                    childCount: 6,
                    addRepaintBoundaries: false,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(const Offset(400, 200)));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 240)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(controller.offset, greaterThan(0));
      expect(find.byType(RepaintBoundary), findsWidgets);
    },
  );

  testWidgets(
    'ScrollLitWords updates via ValueNotifier on scroll without throwing',
    (tester) async {
      _setViewport(tester, const Size(1280, 800));
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: SingleChildScrollView(
              controller: controller,
              child: Column(
                children: [
                  const SizedBox(height: 900),
                  ScrollLitWords(
                    controller: controller,
                    text: 'Keep the group chat for talking.',
                    style: T.display,
                    dim: const Color(0x33FFFFFF),
                    lit: Colors.white,
                  ),
                  const SizedBox(height: 900),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      controller.jumpTo(500);
      await tester.pump();
      controller.jumpTo(950);
      await tester.pump();

      expect(
        find.bySemanticsLabel('Keep the group chat for talking.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'PageEnter and Reveal use FadeTransition instead of Opacity saveLayer',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: const Scaffold(
            body: PageEnter(
              child: Reveal(
                order: 1,
                child: Avatar('Dewi', size: 32),
              ),
            ),
          ),
        ),
      );

      expect(
        find.descendant(
          of: find.byType(PageEnter),
          matching: find.byType(FadeTransition),
        ),
        findsNWidgets(2),
      );
      expect(
        find.descendant(
          of: find.byType(PageEnter),
          matching: find.byType(Opacity),
        ),
        findsNothing,
      );

      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.byType(Avatar), findsOneWidget);
    },
  );
}
