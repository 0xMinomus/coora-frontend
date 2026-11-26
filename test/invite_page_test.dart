import 'package:coora/core/i18n.dart';
import 'package:coora/core/models.dart';
import 'package:coora/features/auth/invite_view.dart';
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
  final sampleInvite = InvitePreview(
    status: 'pending',
    valid: true,
    workspaceName: 'COORA',
    description: 'Cross-team product engineering workspace.',
    inviterName: 'Andika Putra',
    memberCount: 4,
    expiresAt: DateTime(2026, 11, 27, 16, 54),
  );

  testWidgets(
    'InviteView renders split desktop card on wide viewports and handles join click',
    (tester) async {
      _setViewport(tester, const Size(1280, 800));
      L10n.lang = 'en';

      var joined = 0;
      var wentLogin = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InviteView(
              preview: sampleInvite,
              signedIn: false,
              busy: false,
              onJoin: () => joined++,
              onGoLogin: () => wentLogin++,
              onGoHome: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('invite-desktop-card')), findsOneWidget);
      expect(find.byKey(const ValueKey('invite-mobile-layout')), findsNothing);
      expect(find.text('COORA'), findsOneWidget);
      expect(find.text('Andika Putra invited you to'), findsOneWidget);
      expect(find.text('Inside this workspace'), findsOneWidget);
      expect(find.text('Join workspace'), findsOneWidget);

      await tester.tap(find.text('Join workspace'));
      await tester.pump();
      expect(joined, 1);

      await tester.tap(find.text('Sign in'));
      await tester.pump();
      expect(wentLogin, 1);
    },
  );

  testWidgets(
    'InviteView renders compact mobile layout on narrow viewports',
    (tester) async {
      _setViewport(tester, const Size(390, 844));
      L10n.lang = 'en';

      var joined = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InviteView(
              preview: sampleInvite,
              signedIn: true,
              busy: false,
              onJoin: () => joined++,
              onGoLogin: () {},
              onGoHome: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('invite-mobile-layout')), findsOneWidget);
      expect(find.byKey(const ValueKey('invite-desktop-card')), findsNothing);
      expect(find.text('COORA'), findsOneWidget);
      expect(find.text('Join workspace'), findsOneWidget);

      await tester.tap(find.text('Join workspace'));
      await tester.pump();
      expect(joined, 1);
    },
  );

  testWidgets(
    'InviteView shows invalid state card on desktop when invite is missing',
    (tester) async {
      _setViewport(tester, const Size(1280, 800));
      L10n.lang = 'en';

      var wentLogin = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InviteView(
              preview: null,
              signedIn: false,
              busy: false,
              onJoin: () {},
              onGoLogin: () => wentLogin++,
              onGoHome: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Invitation invalid'), findsOneWidget);
      expect(find.text('Go to sign in'), findsOneWidget);

      await tester.tap(find.text('Go to sign in'));
      await tester.pump();
      expect(wentLogin, 1);
    },
  );
}
