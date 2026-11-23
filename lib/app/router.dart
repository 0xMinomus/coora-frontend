import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/session.dart';
import '../features/auth/invite_page.dart';
import '../features/auth/join_pending_page.dart';
import '../features/auth/login_page.dart';
import '../features/calendar/calendar_page.dart';
import '../features/chat/chat_page.dart';
import '../features/files/files_page.dart';
import '../features/home/home_page.dart';
import '../features/notifications/notifications_page.dart';
import '../features/settings/account_page.dart';
import '../features/settings/workspace_settings_page.dart';
import '../features/voice/voice_page.dart';
import '../features/workspace/board_page.dart';
import '../features/workspace/overview_page.dart';
import '../shared/shell.dart';
import '../shared/ui.dart';

const _public = {'/masuk', '/undangan'};

GoRouter buildRouter(Session session) => GoRouter(
  refreshListenable: session,
  redirect: (context, state) {
    final path = state.matchedLocation;
    final isPublic = _public.contains(path);
    if (!session.isSignedIn && !isPublic) return '/masuk';
    if (session.isSignedIn && path == '/masuk') {
      return session.pendingInvite != null ? '/gabung' : '/';
    }
    return null;
  },
  errorBuilder: (context, state) => Scaffold(
    body: StateView(
      icon: Icons.search_off,
      title: 'Halaman tidak ditemukan',
      body: 'Alamat ini tidak ada di Coora.',
      action: Btn('Kembali ke Beranda', onPressed: () => context.go('/')),
    ),
  ),
  routes: [
    GoRoute(path: '/masuk', builder: (_, _) => const LoginPage()),
    GoRoute(path: '/gabung', builder: (_, _) => const JoinPendingPage()),
    GoRoute(
      path: '/undangan',
      builder: (_, s) =>
          InvitePage(token: s.uri.queryParameters['token'] ?? ''),
    ),
    ShellRoute(
      builder: (_, s, child) => AppShell(location: s.uri.path, child: child),
      routes: [
        GoRoute(path: '/', builder: (_, _) => const HomePage()),
        GoRoute(path: '/kalender', builder: (_, _) => const MyCalendarPage()),
        GoRoute(
          path: '/notifikasi',
          builder: (_, _) => const NotificationsPage(),
        ),
        GoRoute(path: '/akun', builder: (_, _) => const AccountPage()),
        GoRoute(
          path: '/w/:id',
          builder: (_, s) => OverviewPage(
            key: ValueKey('o-${s.pathParameters['id']}'),
            id: s.pathParameters['id']!,
          ),
          routes: [
            GoRoute(
              path: 'tugas',
              builder: (_, s) => BoardPage(
                key: ValueKey('b-${s.pathParameters['id']}'),
                id: s.pathParameters['id']!,
                openTaskId: s.uri.queryParameters['t'],
              ),
            ),
            GoRoute(
              path: 'chat',
              builder: (_, s) => ChatPage(
                key: ValueKey('c-${s.pathParameters['id']}'),
                id: s.pathParameters['id']!,
              ),
            ),
            GoRoute(
              path: 'kalender',
              builder: (_, s) => CalendarPage(
                key: ValueKey('k-${s.pathParameters['id']}'),
                id: s.pathParameters['id']!,
              ),
            ),
            GoRoute(
              path: 'file',
              builder: (_, s) => FilesPage(
                key: ValueKey('f-${s.pathParameters['id']}'),
                id: s.pathParameters['id']!,
              ),
            ),
            GoRoute(
              path: 'voice',
              builder: (_, s) => VoicePage(
                key: ValueKey('v-${s.pathParameters['id']}'),
                id: s.pathParameters['id']!,
              ),
            ),
            GoRoute(
              path: 'atur',
              builder: (_, s) => WorkspaceSettingsPage(
                key: ValueKey('a-${s.pathParameters['id']}'),
                id: s.pathParameters['id']!,
              ),
            ),
          ],
        ),
      ],
    ),
  ],
);
