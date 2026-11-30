@TestOn('browser')
library;

import 'package:coora/app/theme.dart';
import 'package:coora/core/demo_api.dart';
import 'package:coora/core/page_cache.dart';
import 'package:coora/core/session.dart';
import 'package:coora/features/auth/login_page.dart';
import 'package:coora/features/landing/landing_page.dart';
import 'package:coora/features/legal/legal_pages.dart';
import 'package:coora/main.dart';
import 'package:coora/shared/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<Session> freshSession() async {
    SharedPreferences.setMockInitialValues({'coora.lang': 'en'});
    await Prefs.load();
    C.dark = false;
    L10n.lang = 'en';
    pageCache.clear();
    return Session.load();
  }

  testWidgets(
    'LoginPage gates Google and Demo sign-in on PP/ToS checkbox and runs Demo cleanly',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final session = await freshSession();
      final app = CooraApp(session: session);
      await tester.pumpWidget(app);
      await tester.pumpAndSettle();

      // Navigate to /login from landing
      final ctx = tester.element(find.byType(LandingPage));
      ctx.go('/login');
      await tester.pumpAndSettle();

      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.text('Privacy Policy'), findsWidgets);
      expect(find.text('Terms of Service'), findsWidgets);

      final googleBtnFinder = find.widgetWithText(Btn, 'Continue with Google');
      final demoBtnFinder = find.widgetWithText(Btn, 'Continue as Demo');
      expect(tester.widget<Btn>(googleBtnFinder).onPressed, isNull);
      expect(tester.widget<Btn>(demoBtnFinder).onPressed, isNull);

      // Tapping disabled Demo button must not sign in
      await tester.tap(demoBtnFinder);
      await tester.pumpAndSettle();
      expect(session.isSignedIn, isFalse);

      // Tick the mandatory checkbox
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      expect(tester.widget<Btn>(googleBtnFinder).onPressed, isNotNull);
      expect(tester.widget<Btn>(demoBtnFinder).onPressed, isNotNull);

      // Enter Demo mode and verify full seeded workspace + local Exit demo
      await tester.tap(demoBtnFinder);
      await tester.pumpAndSettle();

      expect(session.isSignedIn, isTrue);
      expect(session.isDemo, isTrue);
      expect(session.api, isA<DemoApi>());
      expect(find.text('SE Group 3'), findsWidgets);
      expect(find.text('Draft the initial ERD'), findsWidgets);
      expect(find.text('RPL Kelompok 3'), findsNothing);
      expect(find.textContaining('Demo mode'), findsOneWidget);
      expect(find.text('Exit demo'), findsOneWidget);

      await tester.tap(find.text('Exit demo'));
      await tester.pumpAndSettle();

      expect(session.isSignedIn, isFalse);
      expect(session.isDemo, isFalse);
      expect(find.byType(LoginPage), findsOneWidget);
    },
  );

  testWidgets(
    'PrivacyPolicyPage and TermsOfServicePage render cleanly on desktop and mobile viewports',
    (tester) async {
      final session = await freshSession();
      for (final size in [const Size(1280, 800), const Size(390, 844)]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpWidget(
          KeyedSubtree(
            key: ValueKey('legal-${size.width}'),
            child: CooraApp(session: session),
          ),
        );
        await tester.pumpAndSettle();

        final ctx = tester.element(find.byType(Scaffold).first);
        GoRouter.of(ctx).go('/privacy');
        await tester.pumpAndSettle();
        expect(find.byType(PrivacyPolicyPage), findsOneWidget);
        expect(find.textContaining('drive.file scope'), findsOneWidget);
        expect(tester.takeException(), isNull);

        tester.element(find.byType(PrivacyPolicyPage)).go('/terms');
        await tester.pumpAndSettle();
        expect(find.byType(TermsOfServicePage), findsOneWidget);
        expect(
          find.textContaining('Apache License, Version 2.0'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
      await tester.binding.setSurfaceSize(null);
    },
  );

  testWidgets(
    'LandingPage footer displays Privacy Policy and Terms of Service links on desktop and 390px mobile',
    (tester) async {
      for (final size in [const Size(1280, 800), const Size(390, 844)]) {
        final session = await freshSession();
        await tester.binding.setSurfaceSize(size);
        await tester.pumpWidget(
          KeyedSubtree(
            key: ValueKey('landing-${size.width}'),
            child: MaterialApp(
              theme: buildTheme(),
              home: LandingPage(key: ValueKey('lp-${size.width}')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final privacyLink = find.text('Privacy Policy');
        await tester.scrollUntilVisible(
          privacyLink,
          700,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(privacyLink, findsOneWidget);
        expect(find.text('Terms of Service'), findsOneWidget);
        expect(tester.takeException(), isNull);
        expect(session.isSignedIn, isFalse);
      }
      await tester.binding.setSurfaceSize(null);
    },
  );
}
