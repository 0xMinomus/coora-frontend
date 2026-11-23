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

/// Halaman di dalam shell berganti tanpa transisi Navigator. Transisi bawaan
/// menumpuk halaman lama dan baru; animasi masuk ada di [PageEnter].
Page<void> _page(GoRouterState state, Widget child) =>
    NoTransitionPage<void>(key: state.pageKey, child: child);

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
        GoRoute(path: '/', pageBuilder: (_, s) => _page(s, const HomePage())),
        GoRoute(
          path: '/kalender',
          pageBuilder: (_, s) => _page(s, const MyCalendarPage()),
        ),
        GoRoute(
          path: '/notifikasi',
          pageBuilder: (_, s) => _page(s, const NotificationsPage()),
        ),
        GoRoute(
          path: '/akun',
          pageBuilder: (_, s) =>
              _page(s, const PageEnter(child: AccountPage())),
        ),
        GoRoute(
          path: '/w/:id',
          pageBuilder: (_, s) => _page(
            s,
            OverviewPage(
              key: ValueKey('o-${s.pathParameters['id']}'),
              id: s.pathParameters['id']!,
            ),
          ),
          routes: [
            GoRoute(
              path: 'tugas',
              pageBuilder: (_, s) => _page(
                s,
                BoardPage(
                  key: ValueKey('b-${s.pathParameters['id']}'),
                  id: s.pathParameters['id']!,
                  openTaskId: s.uri.queryParameters['t'],
                ),
              ),
            ),
            GoRoute(
              path: 'chat',
              pageBuilder: (_, s) => _page(
                s,
                ChatPage(
                  key: ValueKey('c-${s.pathParameters['id']}'),
                  id: s.pathParameters['id']!,
                ),
              ),
            ),
            GoRoute(
              path: 'kalender',
              pageBuilder: (_, s) => _page(
                s,
                CalendarPage(
                  key: ValueKey('k-${s.pathParameters['id']}'),
                  id: s.pathParameters['id']!,
                ),
              ),
            ),
            GoRoute(
              path: 'file',
              pageBuilder: (_, s) => _page(
                s,
                FilesPage(
                  key: ValueKey('f-${s.pathParameters['id']}'),
                  id: s.pathParameters['id']!,
                ),
              ),
            ),
            GoRoute(
              path: 'voice',
              pageBuilder: (_, s) => _page(
                s,
                VoicePage(
                  key: ValueKey('v-${s.pathParameters['id']}'),
                  id: s.pathParameters['id']!,
                ),
              ),
            ),
            GoRoute(
              path: 'atur',
              pageBuilder: (_, s) => _page(
                s,
                WorkspaceSettingsPage(
                  key: ValueKey('a-${s.pathParameters['id']}'),
                  id: s.pathParameters['id']!,
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  ],
);
