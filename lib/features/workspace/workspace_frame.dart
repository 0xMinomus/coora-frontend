import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/models.dart';
import '../../shared/ui.dart';
import 'workspace_header.dart';

typedef WorkspaceBuilder = Widget Function(
  BuildContext context,
  Workspace workspace,
  List<Member> members,
  VoidCallback reload,
);

/// Kerangka halaman fitur: memuat workspace, anggota, dan header yang sama.
class WorkspaceFrame extends StatelessWidget {
  const WorkspaceFrame({
    super.key,
    required this.id,
    required this.builder,
    this.scroll = true,
  });
  final String id;
  final WorkspaceBuilder builder;

  /// false untuk halaman yang mengisi layar dan mengatur scroll sendiri.
  final bool scroll;

  @override
  Widget build(BuildContext context) {
    final api = AppScope.of(context).session.api;
    return Loader<(Workspace, List<Member>)>(
      key: ValueKey('frame-$id'),
      load: () async {
        final w = await api.workspace(id);
        return (w, await api.members(id));
      },
      builder: (context, d, reload) {
        final compact = isCompact(context);
        final pad = compact ? S.s4 : S.s7;
        final head = WorkspaceHeader(w: d.$1, members: d.$2);
        final body = builder(context, d.$1, d.$2, reload);
        if (scroll) {
          return SingleChildScrollView(
            padding: EdgeInsets.all(pad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                head,
                const SizedBox(height: S.s5),
                body,
              ],
            ),
          );
        }
        return Padding(
          padding: EdgeInsets.all(pad),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              head,
              SizedBox(height: compact ? S.s3 : S.s5),
              Expanded(child: body),
            ],
          ),
        );
      },
    );
  }
}
