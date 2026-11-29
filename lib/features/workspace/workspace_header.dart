import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/models.dart';
import '../../shared/ui.dart';
import 'dialogs.dart';

class WorkspaceHeader extends StatelessWidget {
  const WorkspaceHeader({super.key, required this.w, required this.members});
  final Workspace w;
  final List<Member> members;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.maybeOf(context);
    if (scope == null) {
      return _buildContent(context, null);
    }
    return ListenableBuilder(
      listenable: Listenable.merge([scope.onlinePresence, scope.session]),
      builder: (context, _) => _buildContent(context, scope),
    );
  }

  Widget _buildContent(BuildContext context, AppScope? scope) {
    final compact = isCompact(context);
    final me = scope?.session.user;
    final myAvatar = me?.avatarUrl ?? '';
    final onlinePresence = scope?.onlinePresence;
    final onlineCount = onlinePresence == null
        ? 0
        : onlinePresence.onlineCount(
            w.id,
            members.map((m) => m.userId),
          );
    final memberText = onlineCount > 0
        ? tr(
            '${members.length} anggota · $onlineCount online',
            '${enCount(members.length, 'member')} · $onlineCount online',
          )
        : tr('${members.length} anggota', enCount(members.length, 'member'));
    final sub = w.description.isEmpty
        ? memberText
        : '${w.description} ($memberText)';
    final shown = members.take(3).toList();
    return Row(
      children: [
        WorkspaceMark(w.name, size: compact ? 40 : 48, url: w.avatarUrl),
        const SizedBox(width: S.s3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  w.name,
                  style: compact ? T.heading.copyWith(fontSize: 22) : T.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                sub,
                style: T.body.copyWith(color: C.textSecondary, fontSize: 14),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        if (!compact) ...[
          const SizedBox(width: S.s3),
          Semantics(
            label: tr(
              'Anggota: ${members.map((m) => m.displayName).join(', ')}',
              'Members: ${members.map((m) => m.displayName).join(', ')}',
            ),
            child: SizedBox(
              width:
                  28.0 +
                  (shown.length - 1).clamp(0, 9) * 22 +
                  (members.length > 3 ? 22 : 0),
              height: 30,
              child: Stack(
                children: [
                  for (final (i, m) in shown.indexed)
                    Positioned(
                      left: i * 22,
                      child: _Ringed(
                        Avatar(
                          m.displayName,
                          url: me != null &&
                                  m.userId == me.id &&
                                  myAvatar.isNotEmpty
                              ? myAvatar
                              : m.avatarUrl,
                          online: onlinePresence?.isOnline(w.id, m.userId),
                          ringColor: C.surface,
                        ),
                      ),
                    ),
                  if (members.length > 3)
                    Positioned(
                      left: 3 * 22,
                      child: _Ringed(
                        Container(
                          width: 28,
                          height: 28,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: C.subtle,
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            '+${members.length - 3}',
                            style: T.small.copyWith(
                              fontSize: 11,
                              color: C.text,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
        if (w.isOwner) ...[
          const SizedBox(width: S.s3),
          Btn(tr('Undang', 'Invite'), onPressed: () => showInvite(context, w)),
        ],
      ],
    );
  }
}

class _Ringed extends StatelessWidget {
  const _Ringed(this.child);
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(1),
    decoration: BoxDecoration(color: C.surface, shape: BoxShape.circle),
    child: child,
  );
}
