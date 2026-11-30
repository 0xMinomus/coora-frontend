import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/session.dart';
import '../core/web_media.dart';
import '../core/web_push_types.dart';
import '../features/auth/auth_callback_page.dart';
import '../features/auth/invite_page.dart';
import '../features/auth/join_pending_page.dart';
import '../features/auth/login_page.dart';
import '../features/auth/profile_setup_page.dart';
import '../features/calendar/calendar_page.dart';
import '../features/chat/chat_page.dart';
import '../features/home/home_page.dart';
import '../features/landing/landing_page.dart';
import '../features/legal/legal_pages.dart';
import '../features/notifications/notifications_page.dart';
import '../features/settings/account_page.dart';
import '../features/settings/workspace_settings_page.dart';
import '../features/voice/voice_page.dart';
import '../features/workspace/board_page.dart';
import '../features/workspace/overview_page.dart';
import '../shared/shell.dart';
import '../shared/ui.dart';

const _public = {
  '/welcome',
  '/login',
  '/masuk',
  '/invite',
  '/undangan',
  '/auth/callback',
  '/privacy',
  '/privasi',
  '/terms',
  '/ketentuan',
};

String _withQuery(String target, Uri uri) =>
    uri.query.isEmpty ? target : '$target?${uri.query}';

/// Halaman di dalam shell berganti tanpa transisi Navigator. Transisi bawaan
/// menumpuk halaman lama dan baru; animasi masuk ada di [PageEnter].
Page<void> _page(GoRouterState state, Widget child) =>
    NoTransitionPage<void>(key: state.pageKey, child: child);

GoRouter buildRouter(Session session) => GoRouter(
  refreshListenable: session,
  redirect: (context, state) {
    final path = state.matchedLocation;
    final isPublic = _public.contains(path);
    // Pengunjung yang belum masuk dan membuka halaman utama melihat landing
    // page; halaman lain yang butuh login tetap ke /login.
    if (!session.isSignedIn && path == '/') return '/welcome';
    if (!session.isSignedIn && !isPublic) return '/login';
    if (session.isSignedIn && path == '/welcome') return '/';
    // Halaman publik (undangan, callback login) dibiarkan dulu supaya token
    // di URL tidak hilang; langkah profil menyusul setelahnya.
    if (session.isSignedIn &&
        session.needsProfileSetup &&
        !isPublic &&
        path != '/complete-profile') {
      return '/complete-profile';
    }
    if (session.isSignedIn &&
        !session.needsProfileSetup &&
        (path == '/complete-profile' || path == '/lengkapi-profil')) {
      return session.pendingInvite != null ? '/join' : '/';
    }
    if (session.isSignedIn && (path == '/login' || path == '/masuk')) {
      return session.pendingInvite != null ? '/join' : '/';
    }
    return null;
  },
  errorBuilder: (context, state) => Scaffold(
    body: StateView(
      icon: Icons.search_off,
      title: tr('Halaman tidak ditemukan', 'Page not found'),
      body: tr(
        'Alamat ini tidak ada di Coora.',
        'This address does not exist in Coora.',
      ),
      action: Btn(
        tr('Kembali ke Beranda', 'Back to Home'),
        onPressed: () => context.go('/'),
      ),
    ),
  ),
  routes: [
    GoRoute(path: '/welcome', builder: (_, _) => const LandingPage()),
    GoRoute(path: '/login', builder: (_, _) => const LoginPage()),
    GoRoute(
      path: '/masuk',
      redirect: (_, s) => _withQuery('/login', s.uri),
    ),
    GoRoute(
      path: '/auth/callback',
      builder: (_, s) => AuthCallbackPage(
        code: s.uri.queryParameters['code'] ?? '',
        error: s.uri.queryParameters['error'] ?? '',
      ),
    ),
    GoRoute(
      path: '/complete-profile',
      builder: (_, _) => const ProfileSetupPage(),
    ),
    GoRoute(
      path: '/lengkapi-profil',
      redirect: (_, s) => _withQuery('/complete-profile', s.uri),
    ),
    GoRoute(path: '/join', builder: (_, _) => const JoinPendingPage()),
    GoRoute(
      path: '/gabung',
      redirect: (_, s) => _withQuery('/join', s.uri),
    ),
    GoRoute(
      path: '/invite',
      builder: (_, s) {
        final token = s.uri.queryParameters['token'] ?? '';
        return InvitePage(key: ValueKey(token), token: token);
      },
    ),
    GoRoute(
      path: '/undangan',
      redirect: (_, s) => _withQuery('/invite', s.uri),
    ),
    GoRoute(path: '/privacy', builder: (_, _) => const PrivacyPolicyPage()),
    GoRoute(
      path: '/privasi',
      redirect: (_, s) => _withQuery('/privacy', s.uri),
    ),
    GoRoute(path: '/terms', builder: (_, _) => const TermsOfServicePage()),
    GoRoute(
      path: '/ketentuan',
      redirect: (_, s) => _withQuery('/terms', s.uri),
    ),
    GoRoute(
      path: '/kalender',
      redirect: (_, s) => _withQuery('/calendar', s.uri),
    ),
    GoRoute(
      path: '/notifikasi',
      redirect: (_, s) => _withQuery('/notifications', s.uri),
    ),
    GoRoute(
      path: '/akun',
      redirect: (_, s) => _withQuery('/settings', s.uri),
    ),
    GoRoute(
      path: '/workspaces/:id',
      redirect: (_, s) => normalizeWorkspaceRouteTarget(
        s.pathParameters['id']!,
        query: s.uri.query,
      ),
    ),
    GoRoute(
      path: '/workspaces/:id/:section',
      redirect: (_, s) => normalizeWorkspaceRouteTarget(
        s.pathParameters['id']!,
        section: s.pathParameters['section'],
        query: s.uri.query,
      ),
    ),
    GoRoute(
      path: '/workspace',
      redirect: (_, _) {
        final raw = takeSessionStorage('coora.drive_return')?.trim() ?? '';
        if (raw.startsWith('/') &&
            !raw.startsWith('//') &&
            raw != '/workspace' &&
            !raw.startsWith('/workspace?')) {
          return raw;
        }
        return '/';
      },
    ),
    ShellRoute(
      builder: (_, s, child) => AppShell(location: s.uri.path, child: child),
      routes: [
        GoRoute(path: '/', pageBuilder: (_, s) => _page(s, const HomePage())),
        GoRoute(
          path: '/calendar',
          pageBuilder: (_, s) => _page(s, const MyCalendarPage()),
        ),
        GoRoute(
          path: '/notifications',
          pageBuilder: (_, s) => _page(s, const NotificationsPage()),
        ),
        GoRoute(
          path: '/settings',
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
              path: 'tasks',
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
              path: 'tugas',
              redirect: (_, s) =>
                  _withQuery('/w/${s.pathParameters['id']}/tasks', s.uri),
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
              path: 'calendar',
              pageBuilder: (_, s) => _page(
                s,
                CalendarPage(
                  key: ValueKey('k-${s.pathParameters['id']}'),
                  id: s.pathParameters['id']!,
                ),
              ),
            ),
            GoRoute(
              path: 'kalender',
              redirect: (_, s) =>
                  _withQuery('/w/${s.pathParameters['id']}/calendar', s.uri),
            ),
            GoRoute(
              path: 'files',
              pageBuilder: (_, s) => _page(s, const SizedBox.shrink()),
            ),
            GoRoute(
              path: 'file',
              redirect: (_, s) =>
                  _withQuery('/w/${s.pathParameters['id']}/files', s.uri),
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
              path: 'settings',
              pageBuilder: (_, s) => _page(
                s,
                WorkspaceSettingsPage(
                  key: ValueKey('a-${s.pathParameters['id']}'),
                  id: s.pathParameters['id']!,
                ),
              ),
            ),
            GoRoute(
              path: 'atur',
              redirect: (_, s) =>
                  _withQuery('/w/${s.pathParameters['id']}/settings', s.uri),
            ),
          ],
        ),
      ],
    ),
  ],
);
