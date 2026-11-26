import 'package:material_ui/material_ui.dart';

import '../core/home_store.dart';
import '../core/mention_notifications.dart';
import '../core/online_presence.dart';
import '../core/realtime.dart';
import '../core/session.dart';
import '../features/files/files_keepalive.dart';
import '../features/voice/voice_controller.dart';
import '../features/voice/voice_presence.dart';

export '../core/home_store.dart';
export '../core/mention_notifications.dart';
export '../core/online_presence.dart';

class AppScope extends InheritedWidget {
  const AppScope({
    super.key,
    required this.session,
    required this.home,
    required this.realtime,
    required this.voice,
    required this.voicePresence,
    required this.onlinePresence,
    required this.mentions,
    required this.fileWorkspaces,
    required super.child,
  });
  final Session session;
  final HomeStore home;
  final Realtime realtime;
  final VoiceController voice;
  final VoicePresenceStore voicePresence;
  final OnlinePresenceStore onlinePresence;
  final MentionNotificationStore mentions;
  final KeepAliveWorkspaceStore fileWorkspaces;

  static AppScope of(BuildContext c) =>
      c.getInheritedWidgetOfExactType<AppScope>()!;

  static AppScope? maybeOf(BuildContext c) =>
      c.getInheritedWidgetOfExactType<AppScope>();

  @override
  bool updateShouldNotify(AppScope old) => false;
}
