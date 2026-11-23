import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import '../core/api.dart';
import '../core/models.dart';

bool isCompact(BuildContext c) => MediaQuery.sizeOf(c).width < 900;

enum BtnKind { primary, secondary, ghost, danger }

/// Satu keluarga tombol: hover menggelap, tekan mengecil 2%, ring fokus jelas.
class Btn extends StatefulWidget {
  const Btn(
    this.label, {
    super.key,
    this.onPressed,
    this.kind = BtnKind.secondary,
    this.icon,
    this.busy = false,
    this.expand = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final BtnKind kind;
  final IconData? icon;
  final bool busy, expand;

  @override
  State<Btn> createState() => _BtnState();
}

class _BtnState extends State<Btn> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final k = widget.kind;
    final enabled = widget.onPressed != null && !widget.busy;
    final style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(
        Size(0, isCompact(context) ? 44 : 40),
      ),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 16),
      ),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      animationDuration: const Duration(milliseconds: 120),
      elevation: const WidgetStatePropertyAll(0),
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      mouseCursor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.disabled)
            ? SystemMouseCursors.forbidden
            : SystemMouseCursors.click,
      ),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(S.rSm)),
      ),
      textStyle: WidgetStatePropertyAll(T.bodyStrong),
      foregroundColor: WidgetStateProperty.resolveWith((s) {
        if (s.contains(WidgetState.disabled)) {
          return k == BtnKind.primary ? Colors.white : C.textPlaceholder;
        }
        return switch (k) {
          BtnKind.primary => Colors.white,
          BtnKind.danger => C.danger,
          _ => C.text,
        };
      }),
      backgroundColor: WidgetStateProperty.resolveWith((s) {
        final off = s.contains(WidgetState.disabled);
        final press = s.contains(WidgetState.pressed);
        final hover = s.contains(WidgetState.hovered);
        return switch (k) {
          BtnKind.primary =>
            off
                ? C.borderStrong
                : press
                ? C.primaryPressed
                : hover
                ? C.primaryHover
                : C.primary,
          BtnKind.danger => hover || press ? C.dangerBg : C.surface,
          BtnKind.secondary =>
            off
                ? C.subtle
                : (press ? C.selected : (hover ? C.subtle : C.surface)),
          BtnKind.ghost =>
            press ? C.selected : (hover ? C.subtle : Colors.transparent),
        };
      }),
      side: WidgetStateProperty.resolveWith((s) {
        if (s.contains(WidgetState.focused)) {
          return const BorderSide(color: C.text, width: 2);
        }
        return switch (k) {
          BtnKind.secondary => const BorderSide(color: C.borderStrong),
          BtnKind.danger => const BorderSide(color: C.danger),
          _ => BorderSide.none,
        };
      }),
    );

    final fg = k == BtnKind.primary
        ? Colors.white
        : (k == BtnKind.danger ? C.danger : C.text);
    final child = Row(
      mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.busy) ...[
          SizedBox.square(
            dimension: 14,
            child: CircularProgressIndicator(strokeWidth: 2, color: fg),
          ),
          const SizedBox(width: S.s2),
        ] else if (widget.icon != null) ...[
          Icon(widget.icon, size: 18),
          const SizedBox(width: S.s2),
        ],
        Flexible(child: Text(widget.label, overflow: TextOverflow.ellipsis)),
      ],
    );

    final reduce = MediaQuery.disableAnimationsOf(context);
    return Listener(
      onPointerDown: enabled ? (_) => setState(() => _down = true) : null,
      onPointerUp: (_) => setState(() => _down = false),
      onPointerCancel: (_) => setState(() => _down = false),
      child: AnimatedScale(
        scale: _down && !reduce ? .98 : 1,
        duration: const Duration(milliseconds: 90),
        child: TextButton(
          style: style,
          onPressed: enabled ? widget.onPressed : null,
          child: child,
        ),
      ),
    );
  }
}

class TextLink extends StatelessWidget {
  const TextLink(this.label, {super.key, required this.onTap, this.color});
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onTap,
    style: ButtonStyle(
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      ),
      minimumSize: WidgetStatePropertyAll(
        Size(0, isCompact(context) ? 44 : 32),
      ),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      foregroundColor: WidgetStatePropertyAll(color ?? C.text),
      overlayColor: const WidgetStatePropertyAll(C.subtle),
      shape: WidgetStateProperty.resolveWith(
        (s) => RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: s.contains(WidgetState.focused)
              ? const BorderSide(color: C.text, width: 2)
              : BorderSide.none,
        ),
      ),
      textStyle: WidgetStatePropertyAll(
        T.smallStrong.copyWith(
          decoration: TextDecoration.underline,
          decorationColor: color ?? C.text,
        ),
      ),
    ),
    child: Text(label),
  );
}

class IconBtn extends StatelessWidget {
  const IconBtn(
    this.icon, {
    super.key,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    onPressed: onTap,
    icon: Icon(icon, size: 20, color: C.icon),
    constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
    style: ButtonStyle(
      overlayColor: const WidgetStatePropertyAll(C.subtle),
      shape: WidgetStateProperty.resolveWith(
        (s) => RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(S.rSm),
          side: s.contains(WidgetState.focused)
              ? const BorderSide(color: C.text, width: 2)
              : BorderSide.none,
        ),
      ),
    ),
  );
}

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = S.s5,
    this.color,
  });
  final Widget child;
  final double padding;
  final Color? color;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: EdgeInsets.all(padding),
    decoration: BoxDecoration(
      color: color ?? C.surface,
      borderRadius: BorderRadius.circular(S.rLg),
      border: color == null ? Border.all(color: C.border) : null,
    ),
    // ListTile dan efek hover butuh Material di atas warna panel.
    child: Material(type: MaterialType.transparency, child: child),
  );
}

class Avatar extends StatelessWidget {
  const Avatar(this.name, {super.key, this.size = 28});
  final String name;
  final double size;

  static String initials(String n) {
    final p = n
        .trim()
        .split(RegExp(r'\s+'))
        .where((e) => e.isNotEmpty)
        .toList();
    if (p.isEmpty) return '?';
    if (p.length == 1) {
      return p.first.substring(0, math.min(2, p.first.length)).toUpperCase();
    }
    return (p[0][0] + p[1][0]).toUpperCase();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: C.selected,
        shape: BoxShape.circle,
      ),
      child: Text(
        initials(name),
        style: T.smallStrong.copyWith(fontSize: size * .4, height: 1),
      ),
    ),
  );
}

class WorkspaceMark extends StatelessWidget {
  const WorkspaceMark(this.name, {super.key, this.size = 48});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: size < 32 ? C.selected : C.accentDefault,
        borderRadius: BorderRadius.circular(size < 32 ? 6 : S.rMd),
      ),
      child: Text(
        name.isEmpty ? '?' : name.characters.first.toUpperCase(),
        style: T.bodyStrong.copyWith(fontSize: size * .45, height: 1),
      ),
    ),
  );
}

enum Tone { neutral, warning, danger, success }

class Chip2 extends StatelessWidget {
  const Chip2(this.label, {super.key, this.tone = Tone.neutral});
  final String label;
  final Tone tone;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (tone) {
      Tone.neutral => (C.subtle, C.textSecondary),
      Tone.warning => (C.warningBg, C.warning),
      Tone.danger => (C.dangerBg, C.danger),
      Tone.success => (C.successBg, C.success),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (tone != Tone.neutral) ...[
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
          ],
          Text(label, style: T.smallStrong.copyWith(color: fg)),
        ],
      ),
    );
  }
}

/// Motif Coora: status tugas dibaca dari bentuk cincin, bukan warna saja.
class StatusRing extends StatelessWidget {
  const StatusRing(this.status, {super.key, this.size = 16});
  final TaskStatus status;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: status.label,
    child: CustomPaint(size: Size.square(size), painter: _RingPainter(status)),
  );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.status);
  final TaskStatus status;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 1;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    switch (status) {
      case TaskStatus.notStarted:
        line.color = C.textPlaceholder;
        const n = 8;
        for (var i = 0; i < n; i++) {
          canvas.drawArc(
            Rect.fromCircle(center: c, radius: r),
            i * 2 * math.pi / n,
            math.pi / n * .9,
            false,
            line,
          );
        }
      case TaskStatus.inProgress:
        line.color = C.text;
        canvas.drawCircle(c, r, line);
        canvas.drawArc(
          Rect.fromCircle(center: c, radius: r - 2.5),
          -math.pi / 2,
          math.pi,
          true,
          Paint()..color = C.text,
        );
      case TaskStatus.completed:
        canvas.drawCircle(c, r + .5, Paint()..color = C.success);
        final w = size.width;
        canvas.drawPath(
          Path()
            ..moveTo(w * .3, w * .52)
            ..lineTo(w * .45, w * .66)
            ..lineTo(w * .71, w * .36),
          line
            ..color = Colors.white
            ..strokeJoin = StrokeJoin.round,
        );
    }
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.status != status;
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'Mei',
  'Jun',
  'Jul',
  'Agu',
  'Sep',
  'Okt',
  'Nov',
  'Des',
];
const _days = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'];

String dayMonth(DateTime d) => '${d.day} ${_months[d.month - 1]}';
String monthShort(DateTime d) => _months[d.month - 1];
String longDate(DateTime d) =>
    '${_days[d.weekday - 1]}, ${d.day} ${_months[d.month - 1]} ${d.year}';
String hhmm(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}.${d.minute.toString().padLeft(2, '0')}';

int daysFromToday(DateTime d) {
  final n = DateTime.now();
  return DateTime(
    d.year,
    d.month,
    d.day,
  ).difference(DateTime(n.year, n.month, n.day)).inDays;
}

String relativeTime(DateTime d) {
  final m = DateTime.now().difference(d).inMinutes;
  if (m < 1) return 'baru saja';
  if (m < 60) return '$m menit lalu';
  if (m < 60 * 24) return '${m ~/ 60} jam lalu';
  return dayMonth(d);
}

(String, Tone) dueChip(DateTime? due, {bool done = false}) {
  if (due == null) return ('Tanpa deadline', Tone.neutral);
  if (done) return (dayMonth(due), Tone.neutral);
  final n = daysFromToday(due);
  if (n < 0) return ('Terlambat ${-n} hari', Tone.danger);
  if (n == 0) return ('Hari ini', Tone.warning);
  if (n == 1) return ('Besok', Tone.warning);
  return (dayMonth(due), Tone.neutral);
}

String errorText(Object e) => switch (e) {
  ApiError(isOffline: true) =>
    'Koneksi terputus. Periksa internetmu, lalu coba lagi.',
  ApiError(isForbidden: true) => 'Kamu tidak punya akses untuk tindakan ini.',
  ApiError(isNotFound: true) => 'Data ini sudah tidak ada.',
  ApiError(status: >= 500) => 'Server sedang bermasalah. Coba lagi sebentar.',
  ApiError(:final message) => message,
  _ => 'Terjadi kesalahan. Coba lagi.',
};

void toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Layar status penuh (kosong, gagal, akses ditolak).
class StateView extends StatelessWidget {
  const StateView({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.action,
  });
  final IconData icon;
  final String title, body;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 400),
      child: Padding(
        padding: const EdgeInsets.all(S.s5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: C.subtle,
                borderRadius: BorderRadius.circular(S.rMd),
              ),
              child: Icon(icon, color: C.icon),
            ),
            const SizedBox(height: S.s4),
            Semantics(
              header: true,
              child: Text(title, style: T.heading, textAlign: TextAlign.center),
            ),
            const SizedBox(height: S.s2),
            Text(
              body,
              style: T.body.copyWith(color: C.textSecondary),
              textAlign: TextAlign.center,
            ),
            if (action != null) ...[const SizedBox(height: S.s5), action!],
          ],
        ),
      ),
    ),
  );
}

/// Muat data sekali, tampilkan kerangka lalu isi atau error dengan coba lagi.
class Loader<D> extends StatefulWidget {
  const Loader({
    super.key,
    required this.load,
    required this.builder,
    this.skeleton,
  });
  final Future<D> Function() load;
  final Widget Function(BuildContext, D, VoidCallback reload) builder;
  final Widget? skeleton;

  @override
  State<Loader<D>> createState() => _LoaderState<D>();
}

class _LoaderState<D> extends State<Loader<D>> {
  D? _data;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void didUpdateWidget(Loader<D> old) {
    super.didUpdateWidget(old);
    if (old.key != widget.key) _run();
  }

  Future<void> _run() async {
    setState(() {
      _loading = _data == null;
      _error = null;
    });
    try {
      final d = await widget.load();
      if (mounted) {
        setState(() {
          _data = d;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return widget.skeleton ?? const SkeletonPage();
    final e = _error;
    if (e != null && _data == null) {
      if (e is ApiError && e.isForbidden) {
        return const StateView(
          icon: Icons.lock_outline,
          title: 'Kamu bukan anggota workspace ini',
          body: 'Minta link undangan baru ke koordinator kelompokmu.',
        );
      }
      if (e is ApiError && e.isNotFound) {
        return const StateView(
          icon: Icons.search_off,
          title: 'Halaman tidak ditemukan',
          body: 'Workspace atau tugas ini mungkin sudah dihapus.',
        );
      }
      return StateView(
        icon: Icons.cloud_off_outlined,
        title: 'Gagal memuat',
        body: errorText(e),
        action: Btn('Coba lagi', onPressed: _run),
      );
    }
    return widget.builder(context, _data as D, _run);
  }
}

class SkeletonBar extends StatelessWidget {
  const SkeletonBar({super.key, this.width, this.height = 14});
  final double? width;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: C.subtle,
      borderRadius: BorderRadius.circular(6),
    ),
  );
}

class SkeletonPage extends StatelessWidget {
  const SkeletonPage({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Memuat',
    child: const SingleChildScrollView(
      physics: NeverScrollableScrollPhysics(),
      padding: EdgeInsets.all(S.s6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SkeletonBar(width: 240, height: 36),
          SizedBox(height: S.s3),
          SkeletonBar(width: 360),
          SizedBox(height: S.s6),
          SkeletonBar(height: 88),
          SizedBox(height: S.s3),
          SkeletonBar(height: 88),
          SizedBox(height: S.s3),
          SkeletonBar(height: 88),
        ],
      ),
    ),
  );
}

class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(text, style: T.smallStrong),
  );
}

class CooraLogo extends StatelessWidget {
  const CooraLogo({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Coora',
    child: ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: C.inverse,
              borderRadius: BorderRadius.circular(S.rSm),
            ),
            child: Text(
              'c',
              style: T.bodyStrong.copyWith(color: Colors.white, height: 1),
            ),
          ),
          const SizedBox(width: 10),
          Text('Coora', style: T.heading),
        ],
      ),
    ),
  );
}

/// Dialog dengan judul, isi, dan tombol tutup; Esc menutup bawaan showDialog.
Future<R?> showCooraDialog<R>(
  BuildContext context, {
  required String title,
  required Widget Function(BuildContext) builder,
  double width = 480,
}) => showDialog<R>(
  context: context,
  barrierColor: C.inverse.withValues(alpha: .4),
  builder: (ctx) => Dialog(
    insetPadding: const EdgeInsets.all(S.s4),
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(S.s5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(title, style: T.heading),
                  ),
                ),
                IconBtn(
                  Icons.close,
                  label: 'Tutup',
                  onTap: () => Navigator.of(ctx).pop(),
                ),
              ],
            ),
            const SizedBox(height: S.s3),
            builder(ctx),
          ],
        ),
      ),
    ),
  ),
);
