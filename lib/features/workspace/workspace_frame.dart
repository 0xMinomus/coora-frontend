import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/models.dart';
import '../../core/page_cache.dart';
import '../../shared/ui.dart';
import 'workspace_header.dart';

typedef WorkspaceBuilder = Widget Function(
  BuildContext context,
  Workspace workspace,
  List<Member> members,
  VoidCallback reload,
);

/// Header dari data terakhir selagi isi halaman lain masih dimuat.
class WorkspaceLoading extends StatelessWidget {
  const WorkspaceLoading({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    final cached = pageCache['frame-$id'];
    if (cached is! (Workspace, List<Member>)) {
      return const DelayedReveal(child: SkeletonPage());
    }
    return Padding(
      padding: pagePadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WorkspaceHeader(w: cached.$1, members: cached.$2),
          const SizedBox(height: S.s5),
          const Expanded(child: DelayedSpinner()),
        ],
      ),
    );
  }
}

/// Kerangka halaman fitur: memuat workspace, anggota, dan header yang sama.
class WorkspaceFrame extends StatelessWidget {
  const WorkspaceFrame({
    super.key,
    required this.id,
    required this.builder,
    this.scroll = true,
    this.fullBleed = false,
    this.hideHeaderOnCompact = false,
  });
  final String id;
  final WorkspaceBuilder builder;

  /// false untuk halaman yang mengisi layar dan mengatur scroll sendiri.
  final bool scroll;

  /// true menyembunyikan header dan padding agar konten memenuhi area kerja.
  final bool fullBleed;

  /// true menyembunyikan header workspace pada layar sempit agar ruang konten lebih luas.
  final bool hideHeaderOnCompact;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final api = scope.session.api;
    return Loader<(Workspace, List<Member>)>(
      key: ValueKey('frame-$id'),
      cacheKey: 'frame-$id',
      load: () async {
        scope.onlinePresence.fetch(id).then((_) {}, onError: (_) {});
        final w = await api.workspace(id);
        return (w, await api.members(id));
      },
      builder: (context, d, reload) => ListenableBuilder(
        listenable: scope.session,
        builder: (context, _) {
          final members = syncMembersWithSessionUser(d.$2, scope.session.user);
          final compact = isCompact(context);
          final pad = pagePadding(context);
          // Header sengaja tidak dianimasikan agar terasa tetap saat pindah menu.
          final head = WorkspaceHeader(w: d.$1, members: members);
          final body = builder(context, d.$1, members, reload);
          if (scroll) {
            return SingleChildScrollView(
              padding: pad,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  head,
                  const SizedBox(height: S.s5),
                  PageEnter(child: body),
                ],
              ),
            );
          }
          final hideHead = fullBleed || (hideHeaderOnCompact && compact);
          final effectivePad = fullBleed
              ? EdgeInsets.zero
              : (hideHeaderOnCompact && compact
                    ? const EdgeInsets.all(S.s2)
                    : pad);
          return Padding(
            padding: effectivePad,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!hideHead) ...[
                  head,
                  SizedBox(height: compact ? S.s3 : S.s5),
                ],
                Expanded(key: const ValueKey('frame-body'), child: body),
              ],
            ),
          );
        },
      ),
    );
  }
}
