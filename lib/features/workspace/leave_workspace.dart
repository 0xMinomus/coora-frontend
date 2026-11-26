import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/models.dart';
import '../../core/page_cache.dart';
import '../../shared/ui.dart';

/// Keluar dari workspace dari mana saja (mis. menu workspace di sidebar).
/// Aturannya sama dengan tombol di Pengaturan workspace: Owner yang keluar
/// memindahkan peran Owner ke anggota berikutnya; Owner yang sendirian
/// diarahkan ke Pengaturan untuk menghapus workspace.
Future<void> leaveWorkspaceFlow(
  BuildContext context, {
  required String workspaceId,
  required String workspaceName,
}) async {
  final scope = AppScope.of(context);
  final api = scope.session.api;
  final me = scope.session.user?.id;
  if (me == null) return;

  final Workspace w;
  final List<Member> members;
  try {
    final r = await Future.wait<Object>([
      api.workspace(workspaceId),
      api.members(workspaceId),
    ]);
    w = r[0] as Workspace;
    members = r[1] as List<Member>;
  } catch (e) {
    if (context.mounted) toast(context, errorText(e));
    return;
  }
  if (!context.mounted) return;

  final isOwner = resolveWorkspaceOwnerId(w, members) == me;
  Member? next;
  if (isOwner) {
    next = nextWorkspaceOwner(me, members);
    if (next == null) {
      final openSettings = await _ask(
        context,
        title: tr('Tidak bisa keluar dari workspace', 'Cannot leave workspace'),
        body: tr(
          'Kamu satu-satunya anggota $workspaceName. Undang anggota lain dulu untuk memindahkan peran Owner, atau hapus workspace ini di Pengaturan workspace.',
          'You are the only member of $workspaceName. Invite someone first to hand over the Owner role, or delete this workspace in Workspace settings.',
        ),
        action: tr('Buka Pengaturan workspace', 'Open workspace settings'),
        danger: false,
      );
      if (openSettings && context.mounted) {
        context.go('/w/$workspaceId/settings');
      }
      return;
    }
  }

  final ok = await _ask(
    context,
    title: tr('Keluar dari $workspaceName?', 'Leave $workspaceName?'),
    body: isOwner
        ? tr(
            'Kamu Owner workspace ini. Jika keluar, peran Owner pindah ke ${next!.displayName}. Kamu perlu undangan baru untuk bergabung lagi.',
            'You are the Owner. Leaving hands the Owner role to ${next.displayName}. You will need a new invite to rejoin.',
          )
        : tr(
            'Kamu perlu undangan baru untuk bergabung lagi.',
            'You will need a new invite to rejoin.',
          ),
    action: tr('Keluar', 'Leave'),
  );
  if (!ok || !context.mounted) return;

  try {
    if (isOwner && next!.role != 'owner') {
      await api.updateMemberRole(workspaceId, next.userId, 'owner');
    }
    await api.removeMember(workspaceId, me);
    invalidateWorkspaceCache(workspaceId, includeFrame: true);
    await scope.home.refresh();
    if (!context.mounted) return;
    final here = GoRouterState.of(context).uri.path;
    if (here.startsWith('/w/$workspaceId')) context.go('/');
    toast(
      context,
      tr('Kamu keluar dari $workspaceName.', 'You left $workspaceName.'),
    );
  } catch (e) {
    if (context.mounted) toast(context, errorText(e));
  }
}

Future<bool> _ask(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
  bool danger = true,
}) async =>
    await showCooraDialog<bool>(
      context,
      title: title,
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(body, style: T.body),
          const SizedBox(height: S.s5),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: S.s2,
            runSpacing: S.s2,
            children: [
              Btn(
                tr('Batal', 'Cancel'),
                onPressed: () => Navigator.of(ctx).pop(false),
              ),
              Btn(
                action,
                kind: danger ? BtnKind.danger : BtnKind.primary,
                onPressed: () => Navigator.of(ctx).pop(true),
              ),
            ],
          ),
        ],
      ),
    ) ==
    true;
