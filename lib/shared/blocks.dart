import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import 'ui.dart';

/// Kartu berjudul: kepala tetap, isi menempel ke tepi agar baris terasa satu daftar.
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    required this.title,
    required this.child,
    this.count,
    this.action,
    this.alert = false,
  });
  final String title;
  final int? count;
  final Widget? action;
  final Widget child;

  /// Angka berwarna merah karena perlu ditindaklanjuti.
  final bool alert;

  @override
  Widget build(BuildContext context) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: C.surface,
      borderRadius: BorderRadius.circular(S.rLg),
    ),
    // Garis tepi di lapisan depan supaya tidak tertutup baris terakhir.
    foregroundDecoration: BoxDecoration(
      borderRadius: BorderRadius.circular(S.rLg),
      border: Border.all(color: C.border),
    ),
    child: Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(S.s4 + 4, 6, S.s3, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Semantics(
                            header: true,
                            child: Text(
                              title,
                              style: T.section,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        if (count != null) ...[
                          const SizedBox(width: S.s2),
                          CountPill(count!, alert: alert),
                        ],
                      ],
                    ),
                  ),
                  ?action,
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          child,
        ],
      ),
    ),
  );
}

/// Baris daftar yang bisa diklik, dengan hover dan fokus keyboard.
class ListRow extends StatefulWidget {
  const ListRow({
    super.key,
    required this.label,
    required this.onTap,
    required this.child,
  });
  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  State<ListRow> createState() => _ListRowState();
}

class _ListRowState extends State<ListRow> {
  bool _hover = false, _focus = false;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: widget.label,
    excludeSemantics: true,
    onTap: widget.onTap,
    child: FocusableActionDetector(
      mouseCursor: SystemMouseCursors.click,
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      onShowFocusHighlight: (v) => setState(() => _focus = v),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap();
            return null;
          },
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(
            horizontal: S.s4 + 4,
            vertical: 10,
          ),
          color: _hover ? C.canvas : C.surface,
          foregroundDecoration: _focus
              ? BoxDecoration(border: Border.all(color: C.text, width: 2))
              : null,
          child: widget.child,
        ),
      ),
    ),
  );
}

/// Menyisipkan garis tipis di antara baris.
List<Widget> withDividers(Iterable<Widget> rows) => [
  for (final (i, row) in rows.indexed) ...[
    if (i > 0) const Divider(height: 1, indent: S.s4 + 4),
    row,
  ],
];

/// Keadaan kosong di dalam kartu.
class EmptyNote extends StatelessWidget {
  const EmptyNote({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.action,
    this.tone = Tone.neutral,
  });
  final IconData icon;
  final String title, body;
  final Widget? action;
  final Tone tone;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = tone == Tone.success
        ? (C.successBg, C.success)
        : (C.subtle, C.icon);
    return Padding(
      padding: const EdgeInsets.all(S.s4 + 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(S.rSm),
            ),
            child: Icon(icon, size: 18, color: fg),
          ),
          const SizedBox(width: S.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: T.bodyStrong),
                const SizedBox(height: 2),
                Text(body, style: T.small),
                if (action != null) ...[const SizedBox(height: S.s3), action!],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
