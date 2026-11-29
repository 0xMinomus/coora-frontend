@TestOn('browser')
library;

import 'package:coora/app/scope.dart';
import 'package:coora/app/theme.dart';
import 'package:coora/core/api.dart';
import 'package:coora/core/models.dart';
import 'package:coora/core/realtime.dart';
import 'package:coora/core/session.dart';
import 'package:coora/features/auth/profile_setup_page.dart';
import 'package:coora/features/files/files_keepalive.dart';
import 'package:coora/features/voice/voice_controller.dart';
import 'package:coora/features/voice/voice_presence.dart';
import 'package:coora/main.dart';
import 'package:coora/shared/ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('shouldScheduleDeferredSemantics skips mobile and Apple platforms', () {
    expect(shouldScheduleDeferredSemantics(TargetPlatform.android), isFalse);
    expect(shouldScheduleDeferredSemantics(TargetPlatform.iOS), isFalse);
    expect(shouldScheduleDeferredSemantics(TargetPlatform.macOS), isFalse);
    expect(shouldScheduleDeferredSemantics(TargetPlatform.linux), isTrue);
    expect(shouldScheduleDeferredSemantics(TargetPlatform.windows), isTrue);
  });

  test('shouldActivateSemanticsOnKey only activates on desktop Tab KeyDownEvent', () {
    const tabDown = KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.tab,
      logicalKey: LogicalKeyboardKey.tab,
      timeStamp: Duration.zero,
    );
    const keyADown = KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.keyA,
      logicalKey: LogicalKeyboardKey.keyA,
      timeStamp: Duration.zero,
    );
    const backspaceDown = KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.backspace,
      logicalKey: LogicalKeyboardKey.backspace,
      timeStamp: Duration.zero,
    );
    const tabUp = KeyUpEvent(
      physicalKey: PhysicalKeyboardKey.tab,
      logicalKey: LogicalKeyboardKey.tab,
      timeStamp: Duration.zero,
    );

    expect(shouldActivateSemanticsOnKey(keyADown, TargetPlatform.linux), isFalse);
    expect(
      shouldActivateSemanticsOnKey(backspaceDown, TargetPlatform.linux),
      isFalse,
    );
    expect(shouldActivateSemanticsOnKey(tabUp, TargetPlatform.linux), isFalse);
    expect(shouldActivateSemanticsOnKey(tabDown, TargetPlatform.android), isFalse);
    expect(shouldActivateSemanticsOnKey(tabDown, TargetPlatform.linux), isTrue);
    expect(shouldActivateSemanticsOnKey(tabDown, TargetPlatform.windows), isTrue);
  });

  test('isGuestLandingPath matches root and welcome paths', () {
    expect(isGuestLandingPath('/'), isTrue);
    expect(isGuestLandingPath('/welcome'), isTrue);
    expect(isGuestLandingPath('/welcome/'), isTrue);
    expect(isGuestLandingPath('/login'), isFalse);
    expect(isGuestLandingPath('/w/ws-1'), isFalse);
  });

  test('enCount formats singular and plural English counts', () {
    expect(enCount(1, 'member'), '1 member');
    expect(enCount(1, 'day'), '1 day');
    expect(enCount(1, 'workspace'), '1 workspace');
    expect(enCount(0, 'member'), '0 members');
    expect(enCount(2, 'member'), '2 members');
    expect(enCount(2, 'person', 'people'), '2 people');
  });

  testWidgets(
    'ProfileSetupPage updates preview on typing without wrapping TextFormField in duplicate textField Semantics',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final client = MockClient(
        (_) async => http.Response('{}', 200),
      );
      final api = HttpApi(
        token: () => 'tok-1',
        onRefresh: () async => null,
        client: client,
      );
      final session = Session(prefs, api: api)
        ..user = User(
          id: 'u-1',
          email: 'andika@coora.tech',
          displayName: '',
          username: '',
        );
      final home = HomeStore(session);
      final realtime = Realtime(session);
      final voice = VoiceController(session);
      final voicePresence = VoicePresenceStore(session);
      final onlinePresence = OnlinePresenceStore(session);
      final mentions = MentionNotificationStore(session);
      final fileWorkspaces = KeepAliveWorkspaceStore();
      addTearDown(() {
        fileWorkspaces.dispose();
        mentions.dispose();
        onlinePresence.dispose();
        voicePresence.dispose();
        voice.dispose();
        realtime.closeAll();
        home.dispose();
        session.dispose();
      });

      L10n.lang = 'en';

      await tester.pumpWidget(
        AppScope(
          session: session,
          home: home,
          realtime: realtime,
          voice: voice,
          voicePresence: voicePresence,
          onlinePresence: onlinePresence,
          mentions: mentions,
          fileWorkspaces: fileWorkspaces,
          child: MaterialApp(
            theme: buildTheme(),
            home: const ProfileSetupPage(),
          ),
        ),
      );
      await tester.pump();

      final fields = find.byType(TextFormField);
      expect(fields, findsNWidgets(2));
      expect(
        find.ancestor(
          of: fields,
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.textField == true,
          ),
        ),
        findsNothing,
      );

      await tester.enterText(fields.at(0), 'Andika Putra');
      await tester.enterText(fields.at(1), 'andika.p');
      await tester.pump();

      expect(find.text('Andika Putra'), findsWidgets);
      expect(find.text('@andika.p'), findsOneWidget);
    },
  );
}
