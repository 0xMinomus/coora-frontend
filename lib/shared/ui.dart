import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app/theme.dart';
import '../core/api.dart';
import '../core/models.dart';
import '../core/page_cache.dart';

bool isCompact(BuildContext c) => MediaQuery.sizeOf(c).width < 900;

/// Preferensi tampilan yang disimpan di browser dan berlaku seketika.
abstract final class Prefs {
  static const minSidebar = 224.0;
  static const maxSidebar = 380.0;
  static const _kReduce = 'coora.pref.reduce_motion';
  static const _kHidden = 'coora.pref.sidebar_hidden';
  static const _kWidth = 'coora.pref.sidebar_width';

  static final reduceMotion = ValueNotifier(false);
  static final sidebarHidden = ValueNotifier(false);
  static final sidebarWidth = ValueNotifier(272.0);
  static SharedPreferences? _store;

  static Future<void> load() async {
    final p = _store = await SharedPreferences.getInstance();
    reduceMotion.value = p.getBool(_kReduce) ?? false;
    sidebarHidden.value = p.getBool(_kHidden) ?? false;
    sidebarWidth.value = (p.getDouble(_kWidth) ?? 272).clamp(
      minSidebar,
      maxSidebar,
    );
  }

  static void setReduceMotion(bool v) {
    reduceMotion.value = v;
    _store?.setBool(_kReduce, v);
  }

  static void setSidebarHidden(bool v) {
    sidebarHidden.value = v;
    _store?.setBool(_kHidden, v);
  }

  static void saveSidebarWidth() =>
      _store?.setDouble(_kWidth, sidebarWidth.value);
}

/// Ruang yang dipakai navigasi kiri, supaya isi halaman tetap di tengah area kerja.
class SidebarSpace extends InheritedWidget {
  const SidebarSpace({super.key, required this.width, required super.child});
  final double width;

  static double of(BuildContext c) =>
      c.dependOnInheritedWidgetOfExactType<SidebarSpace>()?.width ?? 296;

  @override
  bool updateShouldNotify(SidebarSpace old) => old.width != width;
}

/// Padding halaman; di layar lebar isi berhenti di 1240px dan tetap di tengah.
EdgeInsets pagePadding(BuildContext c) {
  if (isCompact(c)) return const EdgeInsets.all(S.s4);
  final area = MediaQuery.sizeOf(c).width - SidebarSpace.of(c);
  final side = math.max(S.s6, (area - 1240) / 2);
  return EdgeInsets.fromLTRB(side, S.s6, side, S.s6);
}

SchedulePalette tintFor(String name) {
  final h = name.codeUnits.fold<int>(15, (h, c) => (h * 131 + c) & 0xFFFFFF);
  return ScheduleColors.list[(h ^ (h >> 7)) % 4];
}

/// Membedakan fokus dari keyboard dan dari klik, agar ring hanya muncul
/// untuk pengguna keyboard dan tidak tertinggal setelah tombol diklik.
abstract final class InputMode {
  static bool keyboard = false;

  static void install() {
    HardwareKeyboard.instance.addHandler((event) {
      if (event is KeyDownEvent) keyboard = true;
      return false;
    });
    GestureBinding.instance.pointerRouter.addGlobalRoute((event) {
      if (event is PointerDownEvent) keyboard = false;
    });
  }
}

bool showFocusRing(Set<WidgetState> states) =>
    InputMode.keyboard && states.contains(WidgetState.focused);

/// Lapisan hover dan tekan saja, tidak menempel setelah tombol difokuskan.
WidgetStateProperty<Color?> hoverOverlay(Color color) =>
    WidgetStateProperty.resolveWith(
      (s) => s.contains(WidgetState.hovered) || s.contains(WidgetState.pressed)
          ? color
          : C.clear,
    );

/// Naik 1px saat hover. Area hover tidak ikut bergeser agar tidak berkedip
/// ketika pointer berada di tepi elemen.
class HoverLift extends StatelessWidget {
  const HoverLift({super.key, required this.lifted, required this.child});
  final bool lifted;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: lifted && !reduce ? -1 : 0),
      duration: const Duration(milliseconds: 140),
      curve: kEaseOut,
      child: child,
      builder: (context, y, child) => Transform.translate(
        offset: Offset(0, y),
        transformHitTests: false,
        child: child,
      ),
    );
  }
}

enum BtnKind { primary, secondary, ghost, danger, onAccent }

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
          BtnKind.onAccent => C.accentText,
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
          BtnKind.ghost => press ? C.selected : (hover ? C.subtle : C.clear),
          BtnKind.onAccent =>
            press ? C.accentDefault : (hover ? C.accentSubtle : C.surface),
        };
      }),
      side: WidgetStateProperty.resolveWith((s) {
        if (showFocusRing(s)) {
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
        : (k == BtnKind.danger
              ? C.danger
              : (k == BtnKind.onAccent ? C.accentText : C.text));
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
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: _down && enabled && !reduce ? .98 : 1),
        duration: const Duration(milliseconds: 100),
        curve: kEaseOut,
        child: TextButton(
          style: style,
          onPressed: enabled ? widget.onPressed : null,
          child: child,
        ),
        // Area klik tetap ukuran penuh saat tombol mengecil.
        builder: (context, scale, button) => Transform.scale(
          scale: scale,
          transformHitTests: false,
          child: button,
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
      overlayColor: hoverOverlay(C.subtle),
      shape: WidgetStateProperty.resolveWith(
        (s) => RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: showFocusRing(s)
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
      overlayColor: hoverOverlay(C.subtle),
      shape: WidgetStateProperty.resolveWith(
        (s) => RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(S.rSm),
          side: showFocusRing(s)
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
    padding: EdgeInsets.all(
      isCompact(context) ? math.min(padding, S.s4) : padding,
    ),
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
  Widget build(BuildContext context) {
    final tint = tintFor(name);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: tint.bg, shape: BoxShape.circle),
        child: Text(
          initials(name),
          style: T.smallStrong.copyWith(
            fontSize: size * .4,
            height: 1,
            color: tint.title,
          ),
        ),
      ),
    );
  }
}

class WorkspaceMark extends StatelessWidget {
  const WorkspaceMark(this.name, {super.key, this.size = 48});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tint = tintFor(name);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: tint.bg,
          borderRadius: BorderRadius.circular(size < 32 ? 6 : S.rMd),
        ),
        child: Text(
          name.isEmpty ? '?' : name.characters.first.toUpperCase(),
          style: T.bodyStrong.copyWith(
            fontSize: size * .45,
            height: 1,
            color: tint.title,
          ),
        ),
      ),
    );
  }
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
    child: SizedBox.square(
      dimension: size,
      child: AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
        switchInCurve: kEaseOut,
        transitionBuilder: (child, a) => FadeTransition(
          opacity: a,
          child: ScaleTransition(
            scale: Tween<double>(begin: .8, end: 1).animate(a),
            child: child,
          ),
        ),
        child: CustomPaint(
          key: ValueKey(status),
          size: Size.square(size),
          painter: _RingPainter(status),
        ),
      ),
    ),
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
    this.cacheKey,
    this.enter = false,
  });
  final Future<D> Function() load;
  final Widget Function(BuildContext, D, VoidCallback reload) builder;
  final Widget? skeleton;

  /// Tampilkan data terakhir seketika sambil memuat ulang di belakang.
  final String? cacheKey;

  /// Beri animasi masuk pada seluruh isi halaman.
  final bool enter;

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
    final key = widget.cacheKey;
    final cached = key == null ? null : pageCache[key];
    if (cached is D) _data = cached;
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
      if (widget.cacheKey != null) pageCache[widget.cacheKey!] = d;
      if (mounted) {
        setState(() {
          _data = d;
          _loading = false;
        });
      }
    } catch (e) {
      // Data lama tidak boleh menutupi akses dicabut atau data yang sudah hilang.
      final gone = e is ApiError && (e.isForbidden || e.isNotFound);
      if (gone && widget.cacheKey != null) pageCache.remove(widget.cacheKey);
      if (mounted) {
        setState(() {
          if (gone) _data = null;
          _error = e;
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return DelayedReveal(child: widget.skeleton ?? const SkeletonPage());
    }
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
    final content = widget.builder(context, _data as D, _run);
    return widget.enter ? PageEnter(child: content) : content;
  }
}

/// Kurva keluar kuat untuk UI: respons terasa cepat, berhenti halus.
const kEaseOut = Cubic(0.23, 1, 0.32, 1);

/// Isi halaman masuk dengan fade dan naik 6px. Reduced motion: fade saja.
class PageEnter extends StatefulWidget {
  const PageEnter({super.key, required this.child});
  final Widget child;

  @override
  State<PageEnter> createState() => _PageEnterState();
}

class _PageEnterState extends State<PageEnter>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  )..forward();
  late final _curve = CurvedAnimation(parent: _c, curve: kEaseOut);

  @override
  void dispose() {
    _curve.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: _curve,
      child: widget.child,
      builder: (context, child) => Opacity(
        opacity: _curve.value,
        child: Transform.translate(
          offset: Offset(0, reduce ? 0 : 6 * (1 - _curve.value)),
          child: child,
        ),
      ),
    );
  }
}

/// Penanda memuat baru muncul bila data lambat, supaya tidak berkedip.
class DelayedReveal extends StatefulWidget {
  const DelayedReveal({super.key, required this.child});
  final Widget child;

  @override
  State<DelayedReveal> createState() => _DelayedRevealState();
}

class _DelayedRevealState extends State<DelayedReveal> {
  bool _show = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 220), () {
      if (mounted) setState(() => _show = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    opacity: _show ? 1 : 0,
    duration: const Duration(milliseconds: 150),
    child: widget.child,
  );
}

class DelayedSpinner extends StatelessWidget {
  const DelayedSpinner({super.key});

  @override
  Widget build(BuildContext context) => const DelayedReveal(
    child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
  );
}

/// Bar progres tugas. Isinya digeser dengan transform agar ringan.
class ProgressLine extends StatelessWidget {
  const ProgressLine({
    super.key,
    required this.value,
    this.color = C.primary,
    this.height = 6,
  });
  final int value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: Container(
        height: height,
        color: C.selected,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: value.clamp(0, 100) / 100),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 240),
          curve: kEaseOut,
          builder: (context, v, child) => FractionalTranslation(
            translation: Offset(v - 1, 0),
            child: child,
          ),
          child: ColoredBox(color: color, child: const SizedBox.expand()),
        ),
      ),
    ),
  );
}

/// Masuk berurutan sekali saat halaman dibuka. Reduced motion: langsung tampil.
class Reveal extends StatefulWidget {
  const Reveal({super.key, this.order = 0, required this.child});
  final int order;
  final Widget child;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  late final _curve = CurvedAnimation(parent: _c, curve: kEaseOut);
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c.isAnimating || _c.isCompleted || _timer != null) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
      return;
    }
    _timer = Timer(Duration(milliseconds: math.min(widget.order, 6) * 40), () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _curve.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _curve,
    child: widget.child,
    builder: (context, child) => Opacity(
      opacity: _curve.value,
      child: Transform.translate(
        offset: Offset(0, 6 * (1 - _curve.value)),
        child: child,
      ),
    ),
  );
}

/// Judul panel dengan aksi opsional di kanan.
class PanelHead extends StatelessWidget {
  const PanelHead(this.title, {super.key, this.count, this.action});
  final String title;
  final int? count;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Semantics(header: true, child: Text(title, style: T.heading)),
      if (count != null) ...[const SizedBox(width: S.s2), CountPill(count!)],
      const Spacer(),
      ?action,
    ],
  );
}

class CountPill extends StatelessWidget {
  const CountPill(this.count, {super.key, this.alert = false});
  final int count;

  /// Merah untuk angka yang perlu ditindaklanjuti.
  final bool alert;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 22),
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: alert ? C.danger : C.selected,
      borderRadius: BorderRadius.circular(6),
    ),
    // Center dengan faktor 1 agar pil tidak melar mengikuti tinggi baris.
    child: Center(
      widthFactor: 1,
      heightFactor: 1,
      child: Text(
        '$count',
        style: T.smallStrong.copyWith(
          fontSize: 12,
          color: alert ? Colors.white : C.textSecondary,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ),
  );
}

/// Pilihan tunggal berbentuk pil. Keadaan terpilih memakai warna utama.
class ChoicePill extends StatelessWidget {
  const ChoicePill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.leading,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget? leading;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    child: TextButton(
      onPressed: onTap,
      style: ButtonStyle(
        minimumSize: WidgetStatePropertyAll(
          Size(0, isCompact(context) ? 44 : 36),
        ),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 14),
        ),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        animationDuration: const Duration(milliseconds: 120),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => selected
              ? (s.contains(WidgetState.hovered) ? C.primaryHover : C.primary)
              : (s.contains(WidgetState.hovered) ? C.subtle : C.surface),
        ),
        foregroundColor: WidgetStatePropertyAll(
          selected ? Colors.white : C.text,
        ),
        overlayColor: const WidgetStatePropertyAll(C.clear),
        textStyle: WidgetStatePropertyAll(T.smallStrong.copyWith(fontSize: 14)),
        shape: WidgetStateProperty.resolveWith(
          (s) => RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(S.rSm),
            side: showFocusRing(s)
                ? const BorderSide(color: C.text, width: 2)
                : BorderSide(color: selected ? C.primary : C.border),
          ),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 6)],
          Text(label),
        ],
      ),
    ),
  );
}

/// Tab dengan penanda yang bergeser ke pilihan aktif.
class SegmentedTabs extends StatefulWidget {
  const SegmentedTabs({
    super.key,
    required this.labels,
    this.counts,
    required this.selected,
    required this.onSelect,
  });
  final List<String> labels;

  /// Angka di samping label. Kosongkan atau isi null untuk menyembunyikan.
  final List<int?>? counts;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  State<SegmentedTabs> createState() => _SegmentedTabsState();
}

class _SegmentedTabsState extends State<SegmentedTabs> {
  final _stack = GlobalKey();
  late var _keys = [for (final _ in widget.labels) GlobalKey()];
  Rect? _thumb;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void didUpdateWidget(SegmentedTabs old) {
    super.didUpdateWidget(old);
    if (old.labels.length != widget.labels.length) {
      _keys = [for (final _ in widget.labels) GlobalKey()];
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  void _measure() {
    if (!mounted || widget.selected >= _keys.length) return;
    final host = _stack.currentContext?.findRenderObject() as RenderBox?;
    final tab =
        _keys[widget.selected].currentContext?.findRenderObject() as RenderBox?;
    if (host == null || tab == null) return;
    final next = tab.localToGlobal(Offset.zero, ancestor: host) & tab.size;
    if (next != _thumb) setState(() => _thumb = next);
  }

  @override
  Widget build(BuildContext context) {
    final thumb = _thumb;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: C.surface,
        borderRadius: BorderRadius.circular(S.rSm + 2),
        border: Border.all(color: C.border),
      ),
      child: Stack(
        key: _stack,
        children: [
          if (thumb != null)
            AnimatedPositioned(
              left: thumb.left,
              top: 0,
              bottom: 0,
              width: thumb.width,
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              curve: kEaseOut,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: C.primary,
                  borderRadius: BorderRadius.circular(S.rSm),
                ),
              ),
            ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, label) in widget.labels.indexed)
                Semantics(
                  selected: i == widget.selected,
                  child: TextButton(
                    key: _keys[i],
                    onPressed: () => widget.onSelect(i),
                    style: ButtonStyle(
                      minimumSize: WidgetStatePropertyAll(
                        Size(0, isCompact(context) ? 44 : 34),
                      ),
                      padding: const WidgetStatePropertyAll(
                        EdgeInsets.symmetric(horizontal: 12),
                      ),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      // Tab terpilih memakai biru penuh, juga saat disorot, supaya tidak tertutup lapisan terang.
                      backgroundColor: WidgetStateProperty.resolveWith(
                        (s) => i == widget.selected && _thumb == null
                            ? C.primary
                            : C.clear,
                      ),
                      overlayColor: WidgetStateProperty.resolveWith(
                        (s) => !s.contains(WidgetState.hovered)
                            ? C.clear
                            : (i == widget.selected
                                  ? C.primaryHover
                                  : C.subtle),
                      ),
                      foregroundColor: WidgetStatePropertyAll(
                        i == widget.selected ? Colors.white : C.text,
                      ),
                      textStyle: WidgetStatePropertyAll(
                        T.smallStrong.copyWith(fontSize: 14),
                      ),
                      shape: WidgetStateProperty.resolveWith(
                        (s) => RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(S.rSm),
                          side: showFocusRing(s)
                              ? const BorderSide(color: C.text, width: 2)
                              : BorderSide.none,
                        ),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(label),
                        if (widget.counts?.elementAtOrNull(i)
                            case final n?) ...[
                          const SizedBox(width: 6),
                          Text(
                            '$n',
                            style: T.small.copyWith(
                              color: i == widget.selected
                                  ? Colors.white
                                  : C.textSecondary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Komposisi status tugas dalam satu bar, dengan legenda angka.
class StatusSplit extends StatelessWidget {
  const StatusSplit({
    super.key,
    required this.done,
    required this.doing,
    required this.todo,
  });
  final int done, doing, todo;

  @override
  Widget build(BuildContext context) {
    final total = done + doing + todo;
    final parts = [
      (TaskStatus.completed.label, done, C.success),
      (TaskStatus.inProgress.label, doing, C.primary),
      (TaskStatus.notStarted.label, todo, C.borderStrong),
    ];
    return Semantics(
      label: parts.map((p) => '${p.$1} ${p.$2}').join(', '),
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 8,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 280),
                curve: kEaseOut,
                builder: (context, v, child) => Transform(
                  alignment: Alignment.centerLeft,
                  transform: Matrix4.diagonal3Values(v, 1, 1),
                  child: child,
                ),
                child: total == 0
                    ? const ColoredBox(
                        color: C.selected,
                        child: SizedBox.expand(),
                      )
                    : Row(
                        children: [
                          for (final (i, p)
                              in parts.where((p) => p.$2 > 0).indexed) ...[
                            if (i > 0) const SizedBox(width: 2),
                            Expanded(
                              flex: p.$2,
                              child: ColoredBox(
                                color: p.$3,
                                child: const SizedBox.expand(),
                              ),
                            ),
                          ],
                        ],
                      ),
              ),
            ),
          ),
          const SizedBox(height: S.s3),
          Wrap(
            spacing: S.s4,
            runSpacing: S.s1,
            children: [
              for (final p in parts)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: p.$3,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(p.$1, style: T.small),
                    const SizedBox(width: S.s1),
                    Text('${p.$2}', style: T.smallStrong),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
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
  const CooraLogo({super.key, this.onTap});

  /// Bila diisi, logo menjadi tombol ke Beranda.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final mark = ExcludeSemantics(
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
    );
    if (onTap == null) return Semantics(label: 'Coora', child: mark);
    return Semantics(
      button: true,
      label: 'Coora, ke Beranda',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(S.rSm),
          hoverColor: C.subtle,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: mark,
          ),
        ),
      ),
    );
  }
}

/// Dialog dengan judul, isi, dan tombol tutup; Esc menutup bawaan showDialog.
Future<R?> showCooraDialog<R>(
  BuildContext context, {
  required String title,
  required Widget Function(BuildContext) builder,
  double width = 480,
}) => showGeneralDialog<R>(
  context: context,
  barrierDismissible: true,
  barrierLabel: 'Tutup dialog',
  barrierColor: C.inverse.withValues(alpha: .4),
  transitionDuration: MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 180),
  transitionBuilder: (ctx, a, _, child) {
    final curved = CurvedAnimation(parent: a, curve: kEaseOut);
    return FadeTransition(
      opacity: curved,
      child: ScaleTransition(
        scale: Tween<double>(begin: .97, end: 1).animate(curved),
        child: child,
      ),
    );
  },
  pageBuilder: (ctx, _, _) => Dialog(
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
