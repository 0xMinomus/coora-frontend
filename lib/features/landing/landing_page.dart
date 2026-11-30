import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

import '../../app/theme.dart';
import '../../shared/google_logo.dart';
import '../../shared/ui.dart';
import '../files/file_widgets.dart';
import 'landing_motion.dart';

/// Landing page untuk pengunjung yang belum masuk (permintaan Anggra 27 Nov
/// 2026). Semua gambar adalah tangkapan layar Coora asli dari build demo;
/// tidak ada testimoni, angka, atau klaim yang tidak bisa dibuktikan.
class LandingPage extends StatefulWidget {
  const LandingPage({super.key});

  @override
  State<LandingPage> createState() => _LandingPageState();
}

Color get _heroBlue => C.brandBand;

const _maxWidth = 1200.0;

String _shot(String name) {
  final lang = L10n.lang == 'id' ? 'id' : 'en';
  return 'assets/landing/$name-$lang-${C.dark ? 'dark' : 'light'}.webp';
}

class _LandingPageState extends State<LandingPage> {
  final _scroll = ScrollController();
  final _wheelState = SmoothWheelState();
  final _revealed = <Object>{};
  final _features = GlobalKey();
  final _steps = GlobalKey();
  final _faq = GlobalKey();

  // Section di bawah hero baru dibangun saat pengunjung mulai berinteraksi
  // (pointer, roda, sentuh, keyboard) atau pembaca layar aktif. Frame
  // pertama cukup hero; teks dan tiga screenshot di bawahnya tidak ikut
  // dibangun, di-layout, dan di-decode saat engine baru siap. Sebelum
  // interaksi pengunjung belum bisa menggulir, jadi placeholder setinggi
  // perkiraan tidak pernah terlihat.
  bool _full = false;
  bool _eagerJump = false;

  @override
  void initState() {
    super.initState();
    if (SemanticsBinding.instance.semanticsEnabled) {
      _full = true;
      return;
    }
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    HardwareKeyboard.instance.addHandler(_onKey);
    SemanticsBinding.instance.addSemanticsEnabledListener(_onSemantics);
  }

  void _onPointer(PointerEvent _) => _reveal();

  bool _onKey(KeyEvent _) {
    _reveal();
    return false;
  }

  void _onSemantics() {
    if (SemanticsBinding.instance.semanticsEnabled) _reveal();
  }

  void _stopListening() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    HardwareKeyboard.instance.removeHandler(_onKey);
    SemanticsBinding.instance.removeSemanticsEnabledListener(_onSemantics);
  }

  void _reveal() {
    if (_full) return;
    _stopListening();
    if (mounted) setState(() => _full = true);
  }

  @override
  void dispose() {
    if (!_full) _stopListening();
    _wheelState.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _jump(GlobalKey key) async {
    _wheelState.cancel();
    // Pointer-down dari klik ini sudah membuka section, tapi frame yang
    // membangunnya belum jalan: tunggu sampai target ada.
    if (!_full || !_eagerJump) {
      _eagerJump = true;
      if (_full) {
        if (mounted) setState(() {});
      } else {
        _reveal();
      }
    }
    if (key.currentContext == null) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
    final ctx = key.currentContext;
    if (ctx == null || !ctx.mounted) return;
    Scrollable.ensureVisible(
      ctx,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 420),
      curve: kEaseOut,
    );
  }

  void _start() {
    // Landing tamu berjalan terisolasi (COOP/COEP, lihat web/vercel.json)
    // demi performa. App tidak boleh ikut terisolasi karena embed Google
    // Docs akan diblokir, jadi pindah ke login dengan muat ulang penuh.
    if (web.window.crossOriginIsolated) {
      web.window.location.assign('/login');
      return;
    }
    context.go('/login');
  }

  Widget _sliverItem(Widget child) => RepaintBoundary(
    child: SmoothWheelScroll(
      controller: _scroll,
      state: _wheelState,
      child: child,
    ),
  );

  Widget _section(int index, double screenH) => switch (index) {
    0 => _StatementSection(controller: _scroll, minHeight: screenH),
    1 => _FeatureSection(
      key: _features,
      controller: _scroll,
      revealed: _revealed,
      minHeight: screenH,
      question: tr(
        'Bagian query jadi siapa yang pegang?',
        'Who is handling the query part?',
      ),
      asker: 'Dewi',
      title: tr(
        'Semua tahu siapa mengerjakan apa.',
        'Everyone knows who is doing what.',
      ),
      body: tr(
        'Setiap tugas punya satu pemilik, tenggat, dan progres. Kalau ada yang macet, anggota menandai masalah dan koordinator langsung melihatnya.',
        'Every task has one owner, a deadline, and progress. When someone is stuck, they flag a problem and the coordinator sees it right away.',
      ),
      points: [
        tr(
          'Papan Belum mulai, Dikerjakan, dan Selesai',
          'A board for Not started, In progress, and Done',
        ),
        tr(
          'Check-in progres dengan catatan singkat',
          'Progress check-ins with a short note',
        ),
        tr(
          'Notifikasi sehari sebelum tenggat',
          'A notification the day before a deadline',
        ),
      ],
      shot: _shot('board'),
      shotLabel: tr(
        'Papan tugas Coora dengan tugas per anggota',
        'Coora task board with tasks per member',
      ),
      imageFirst: false,
    ),
    2 => _FeatureSection(
      controller: _scroll,
      revealed: _revealed,
      minHeight: screenH,
      question: tr(
        'Rapat progresnya jadi jam berapa?',
        'What time is the progress meeting?',
      ),
      asker: 'Sinta',
      title: tr(
        'Satu kalender yang dilihat semua anggota.',
        'One calendar the whole group sees.',
      ),
      body: tr(
        'Jadwal rapat dan tenggat tugas ada di kalender workspace. Anggota bisa menandai jam sibuk, jadi rapat tidak bentrok dengan kelas.',
        'Meetings and task deadlines live on the workspace calendar. Members can mark busy hours, so meetings stop clashing with classes.',
      ),
      points: [
        tr('Tampilan minggu dan bulan', 'Week and month views'),
        tr(
          'Ketersediaan anggota sebelum memilih jam',
          'Member availability before you pick a time',
        ),
        tr(
          'Kalender saya: jadwal dari semua workspace',
          'My calendar: schedules from every workspace',
        ),
      ],
      shot: _shot('calendar'),
      shotLabel: tr(
        'Kalender minggu Coora dengan jadwal rapat kelompok',
        'Coora week calendar with a group meeting',
      ),
      imageFirst: true,
    ),
    3 => _TogetherSection(
      controller: _scroll,
      revealed: _revealed,
      minHeight: screenH,
    ),
    4 => _StepsSection(
      key: _steps,
      controller: _scroll,
      revealed: _revealed,
      onStart: _start,
    ),
    5 => _FaqSection(
      key: _faq,
      controller: _scroll,
      revealed: _revealed,
    ),
    _ => _CloseSection(
      controller: _scroll,
      revealed: _revealed,
      onStart: _start,
    ),
  };

  @override
  Widget build(BuildContext context) {
    final screenH = MediaQuery.sizeOf(context).height;
    return Scaffold(
      backgroundColor: C.canvas,
      body: Scrollbar(
        controller: _scroll,
        child: CustomScrollView(
          controller: _scroll,
          scrollCacheExtent: ScrollCacheExtent.pixels(
            _eagerJump ? 12000 : (isCompact(context) ? 450 : 950),
          ),
          slivers: [
            SliverToBoxAdapter(
              child: _sliverItem(
                _Hero(
                  minHeight: screenH,
                  onStart: _start,
                  onFeatures: () => _jump(_features),
                  onSteps: () => _jump(_steps),
                  onFaq: () => _jump(_faq),
                ),
              ),
            ),
            if (!_full)
              SliverToBoxAdapter(child: SizedBox(height: screenH * 6))
            else
              SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, i) => _sliverItem(_section(i, screenH)),
                  childCount: 7,
                  addRepaintBoundaries: false,
                  addAutomaticKeepAlives: false,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Lebar konten terpusat dengan tepi kiri dan kanan yang sama.
class _Wrap extends StatelessWidget {
  const _Wrap({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final pad = isCompact(context) ? S.s5 : S.s7;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: pad),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _maxWidth),
          child: SizedBox(width: double.infinity, child: child),
        ),
      ),
    );
  }
}

TextStyle get _h1 => T.display.copyWith(
  fontWeight: FontWeight.w600,
  color: Colors.white,
  height: 1.08,
  letterSpacing: -1.6,
);

TextStyle _h2(BuildContext context) => T.display.copyWith(
  fontSize: isCompact(context) ? 30 : 46,
  fontWeight: FontWeight.w600,
  height: 1.12,
  letterSpacing: -1.1,
);

TextStyle get _lead =>
    T.body.copyWith(fontSize: 18, height: 1.55, color: C.textSecondary);

// ---------------------------------------------------------------------------
// Hero

class _Hero extends StatefulWidget {
  const _Hero({
    required this.minHeight,
    required this.onStart,
    required this.onFeatures,
    required this.onSteps,
    required this.onFaq,
  });
  final double minHeight;
  final VoidCallback onStart, onFeatures, onSteps, onFaq;

  @override
  State<_Hero> createState() => _HeroState();
}

class _HeroState extends State<_Hero> with SingleTickerProviderStateMixin {
  // Satu kali masuk saat dimuat: teks, foto produk, lalu kartu UI satu per
  // satu. Reduced motion: semuanya langsung tampil.
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..forward();
  final Map<(double, double), CurvedAnimation> _curves = {};

  @override
  void dispose() {
    for (final curve in _curves.values) {
      curve.dispose();
    }
    _curves.clear();
    _c.dispose();
    super.dispose();
  }

  Widget _enter(double from, double to, Widget child, {double rise = 14}) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (reduce) return child;
    final a = _curves.putIfAbsent(
      (from, to),
      () => CurvedAnimation(
        parent: _c,
        curve: Interval(from, to, curve: kEaseOut),
      ),
    );
    return FadeTransition(
      opacity: a,
      child: AnimatedBuilder(
        animation: a,
        child: RepaintBoundary(child: child),
        builder: (context, child) => Transform.translate(
          offset: Offset(0, rise * (1 - a.value)),
          child: child,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final compact = isCompact(context);
    final copy = Column(
      crossAxisAlignment: compact
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Semantics(
            header: true,
            child: Text(
              tr(
                'Workspace untuk kerja kelompok mahasiswa.',
                'The workspace for student group projects.',
              ),
              textAlign: compact ? TextAlign.start : TextAlign.center,
              style: _h1.copyWith(fontSize: compact ? 38 : 64),
            ),
          ),
        ),
        const SizedBox(height: S.s4),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Text(
            tr(
              'Tugas, jadwal, file, chat, dan voice di satu tempat, jadi nggak ada yang perlu tanya ulang di grup chat.',
              'Tasks, schedules, files, chat, and voice in one place, so nobody has to ask twice in the group chat.',
            ),
            textAlign: compact ? TextAlign.start : TextAlign.center,
            style: T.body.copyWith(
              fontSize: compact ? 17 : 20,
              height: 1.5,
              color: Colors.white,
            ),
          ),
        ),
        const SizedBox(height: S.s5),
        Wrap(
          spacing: S.s3,
          runSpacing: S.s3,
          alignment: compact ? WrapAlignment.start : WrapAlignment.center,
          children: [
            Btn(
              tr('Coba Coora gratis', 'Try Coora free'),
              kind: BtnKind.onAccent,
              expand: compact,
              onPressed: widget.onStart,
            ),
            if (!compact)
              _HeroLink(
                tr('Lihat fiturnya', 'See the features'),
                onTap: widget.onFeatures,
              ),
          ],
        ),
        const SizedBox(height: S.s4),
        Text(
          tr(
            'Gratis  ·  Masuk pakai akun Google  ·  File tetap di Google Drive-mu',
            'Free  ·  Sign in with Google  ·  Files stay in your Google Drive',
          ),
          textAlign: compact ? TextAlign.start : TextAlign.center,
          style: T.small.copyWith(color: Colors.white, fontSize: 14),
        ),
      ],
    );

    return ColoredBox(
      color: _heroBlue,
      child: Column(
        children: [
          _Nav(
            onStart: widget.onStart,
            onFeatures: widget.onFeatures,
            onSteps: widget.onSteps,
            onFaq: widget.onFaq,
          ),
          _Wrap(
            child: Padding(
              padding: EdgeInsets.only(
                top: compact ? S.s6 : S.s7 + S.s4,
                bottom: compact ? S.s7 : S.s7 + S.s5,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _enter(0, .35, copy),
                  SizedBox(height: compact ? S.s6 : S.s7 + S.s3),
                  _HeroStage(enter: _enter),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Foto produk besar di tengah dengan kartu UI asli yang mengambang di
/// sisinya: pertanyaan grup chat, notifikasi tenggat, dan progres anggota.
class _HeroStage extends StatelessWidget {
  const _HeroStage({required this.enter});
  final Widget Function(double, double, Widget, {double rise}) enter;

  @override
  Widget build(BuildContext context) {
    final compact = isCompact(context);
    final shot = enter(
      .18,
      .62,
      _ProductShot(
        asset: _shot('overview'),
        label: tr(
          'Ringkasan workspace Coora: tugas berjalan, linimasa minggu, dan progres kelompok',
          'Coora workspace overview: active tasks, this week\'s timeline, and group progress',
        ),
        onDarkGround: true,
      ),
      rise: 32,
    );
    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          shot,
          const SizedBox(height: S.s4),
          enter(.55, .8, const FloatCard(child: _QuestionBody())),
        ],
      );
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Satu cahaya lembut di belakang foto: memisahkan produk dari biru
        // hero tanpa garis atau bayangan tambahan.
        Positioned(
          left: 80,
          right: 80,
          top: -60,
          bottom: 40,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  colors: [
                    Colors.white.withValues(alpha: C.dark ? .10 : .22),
                    Colors.white.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 56),
          child: shot,
        ),
        Positioned(
          left: 0,
          top: 96,
          child: enter(
            .55,
            .78,
            const FloatCard(width: 300, child: _QuestionBody()),
          ),
        ),
        Positioned(
          right: 0,
          top: 230,
          child: enter(
            .65,
            .88,
            const FloatCard(width: 290, child: _DeadlineBody()),
          ),
        ),
        Positioned(
          left: 24,
          bottom: 60,
          child: enter(
            .75,
            1,
            const FloatCard(width: 270, child: _ProgressBody()),
          ),
        ),
      ],
    );
  }
}

class _QuestionBody extends StatelessWidget {
  const _QuestionBody();

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Row(
        children: [
          const Avatar('Dewi', size: 26),
          const SizedBox(width: S.s2),
          Expanded(
            child: Text(
              tr(
                'Bagian query jadi siapa yang pegang?',
                'Who is handling the query part?',
              ),
              style: T.small.copyWith(color: C.text, fontSize: 13.5),
            ),
          ),
        ],
      ),
      const SizedBox(height: S.s2),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: C.accentSubtle,
          borderRadius: BorderRadius.circular(S.rSm),
        ),
        child: Row(
          children: [
            Icon(Icons.check_circle_outline, size: 16, color: C.primaryText),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                tr(
                  'Papan tugas: Raka, tenggat besok',
                  'Task board: Raka, due tomorrow',
                ),
                style: T.smallStrong.copyWith(color: C.accentText),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

class _DeadlineBody extends StatelessWidget {
  const _DeadlineBody();

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: C.warningBg,
          borderRadius: BorderRadius.circular(S.rSm),
        ),
        alignment: Alignment.center,
        child: Icon(Icons.event_outlined, size: 18, color: C.warning),
      ),
      const SizedBox(width: S.s3),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(
                'Tenggat besok: Daftar aktor dan use case',
                'Due tomorrow: Actor list and use cases',
              ),
              style: T.smallStrong.copyWith(color: C.text),
            ),
            const SizedBox(height: 2),
            Text(
              tr(
                'Tugas atas namamu, jatuh tempo pukul 23.59.',
                'Assigned to you, due at 23:59.',
              ),
              style: T.small.copyWith(fontSize: 12.5),
            ),
          ],
        ),
      ),
    ],
  );
}

class _ProgressBody extends StatelessWidget {
  const _ProgressBody();

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Row(
        children: [
          const Avatar('Sinta', size: 24),
          const SizedBox(width: S.s2),
          Expanded(
            child: Text(
              tr(
                'Sinta memperbarui Slide presentasi',
                'Sinta updated the presentation slides',
              ),
              style: T.small.copyWith(color: C.text, fontSize: 13),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      const SizedBox(height: S.s2),
      Row(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: .6,
                minHeight: 6,
                color: C.primary,
                backgroundColor: C.subtle,
              ),
            ),
          ),
          const SizedBox(width: S.s2),
          Text('60%', style: T.smallStrong.copyWith(color: C.text)),
        ],
      ),
    ],
  );
}

class _Nav extends StatelessWidget {
  const _Nav({
    required this.onStart,
    required this.onFeatures,
    required this.onSteps,
    required this.onFaq,
  });
  final VoidCallback onStart, onFeatures, onSteps, onFaq;

  @override
  Widget build(BuildContext context) {
    final compact = isCompact(context);
    return _Wrap(
      child: SizedBox(
        height: 72,
        child: Row(
          children: [
            const _WhiteLogo(),
            const Spacer(),
            if (!compact) ...[
              _HeroLink(tr('Fitur', 'Features'), onTap: onFeatures),
              _HeroLink(tr('Cara mulai', 'Get started'), onTap: onSteps),
              _HeroLink('FAQ', onTap: onFaq),
              const SizedBox(width: S.s4),
            ],
            _HeroLink(tr('Masuk', 'Sign in'), onTap: onStart),
            if (!compact) ...[
              const SizedBox(width: S.s2),
              Btn(
                tr('Coba gratis', 'Try free'),
                kind: BtnKind.onAccent,
                onPressed: onStart,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _WhiteLogo extends StatelessWidget {
  const _WhiteLogo();

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Coora',
    child: ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CooraMark(height: 30, color: Colors.white),
          const SizedBox(width: 8),
          Text(
            'coora',
            style: T.heading.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Tautan teks putih di atas biru hero: garis bawah muncul saat hover.
class _HeroLink extends StatefulWidget {
  const _HeroLink(this.label, {required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  State<_HeroLink> createState() => _HeroLinkState();
}

class _HeroLinkState extends State<_HeroLink> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: FocusableActionDetector(
      mouseCursor: SystemMouseCursors.click,
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      onShowFocusHighlight: (v) => setState(() => _hover = v),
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
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Center(
              widthFactor: 1,
              child: Text(
                widget.label,
                style: T.bodyStrong.copyWith(
                  color: Colors.white,
                  decoration: _hover
                      ? TextDecoration.underline
                      : TextDecoration.none,
                  decorationColor: Colors.white,
                  decorationThickness: 1.5,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Tangkapan layar produk dalam bingkai jendela app.
class _ProductShot extends StatelessWidget {
  const _ProductShot({
    required this.asset,
    required this.label,
    this.onDarkGround = false,
    this.cropSidebar = false,
  });
  final String asset, label;
  final bool onDarkGround;

  /// Potong sidebar app (20% kiri) agar fiturnya tampil lebih besar.
  final bool cropSidebar;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(S.rLg),
        border: Border.all(
          color: onDarkGround ? Colors.white.withValues(alpha: .28) : C.border,
        ),
        boxShadow: onDarkGround
            ? const [
                BoxShadow(
                  color: Color(0x40081638),
                  blurRadius: 40,
                  offset: Offset(0, 24),
                ),
              ]
            : E.raised,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(S.rLg - 1),
        child: AspectRatio(
          aspectRatio: cropSidebar ? 1.28 : 1.6,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final dpr = MediaQuery.devicePixelRatioOf(context);
              final cacheW =
                  (constraints.maxWidth.isFinite
                          ? (constraints.maxWidth *
                                    dpr *
                                    (cropSidebar ? 1.25 : 1.0))
                                .ceil()
                          : 2000)
                      .clamp(640, 2000);
              return Image.asset(
                asset,
                fit: BoxFit.cover,
                alignment: cropSidebar
                    ? Alignment.topRight
                    : Alignment.topLeft,
                semanticLabel: label,
                cacheWidth: cacheW,
                filterQuality: FilterQuality.medium,
                errorBuilder: (context, _, _) => ColoredBox(color: C.subtle),
              );
            },
          ),
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Momen tipografi

/// Kalimat besar di pita gelap; kata-katanya menyala saat section ini naik
/// di layar (satu-satunya gerak yang mengikuti scroll, di section sendiri).
class _StatementSection extends StatelessWidget {
  const _StatementSection({required this.controller, required this.minHeight});
  final ScrollController controller;
  final double minHeight;

  static const _ink = Color(0xFF0C1424);

  @override
  Widget build(BuildContext context) {
    final compact = isCompact(context);
    return Container(
      color: _ink,
      alignment: Alignment.center,
      padding: EdgeInsets.symmetric(vertical: compact ? 64 : 112),
      child: _Wrap(
        child: ScrollLitWords(
          controller: controller,
          text: tr(
            'Grup chat tetap buat ngobrol. Siapa mengerjakan apa, kapan rapat, dan link file yang terbaru pindah ke Coora.',
            'Keep the group chat for talking. Who does what, when you meet, and which file is the latest move to Coora.',
          ),
          style: T.display.copyWith(
            fontSize: compact ? 32 : 56,
            fontWeight: FontWeight.w600,
            height: 1.18,
            letterSpacing: compact ? -.8 : -1.6,
          ),
          dim: const Color(0x33FFFFFF),
          lit: Colors.white,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Fitur

class _FeatureSection extends StatelessWidget {
  const _FeatureSection({
    super.key,
    required this.controller,
    required this.revealed,
    required this.minHeight,
    required this.question,
    required this.asker,
    required this.title,
    required this.body,
    required this.points,
    required this.shot,
    required this.shotLabel,
    required this.imageFirst,
  });
  final ScrollController controller;
  final Set<Object> revealed;
  final double minHeight;
  final String question, asker, title, body, shot, shotLabel;
  final List<String> points;
  final bool imageFirst;

  @override
  Widget build(BuildContext context) {
    final compact = isCompact(context);
    final text = ScrollReveal(
      controller: controller,
      revealed: revealed,
      revealId: '$shot-text',
      rise: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _ChatAsk(name: asker, text: question),
          const SizedBox(height: S.s5),
          Semantics(header: true, child: Text(title, style: _h2(context))),
          const SizedBox(height: S.s4),
          Text(body, style: _lead),
          const SizedBox(height: S.s5),
          for (final p in points)
            Padding(
              padding: const EdgeInsets.only(bottom: S.s3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Icon(Icons.check, size: 18, color: C.primaryText),
                  ),
                  const SizedBox(width: S.s3),
                  Expanded(child: Text(p, style: T.body.copyWith(fontSize: 16))),
                ],
              ),
            ),
        ],
      ),
    );
    final image = ScrollReveal(
      controller: controller,
      revealed: revealed,
      revealId: '$shot-img',
      delay: const Duration(milliseconds: 90),
      duration: const Duration(milliseconds: 460),
      rise: 24,
      child: _ProductShot(
        asset: shot,
        label: shotLabel,
        cropSidebar: true,
      ),
    );
    return Container(
      color: imageFirst ? C.page : C.canvas,
      padding: EdgeInsets.symmetric(vertical: compact ? 56 : 88),
      alignment: Alignment.center,
      child: _Wrap(
        child: compact
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  text,
                  const SizedBox(height: S.s6),
                  image,
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: imageFirst
                    ? [
                        Expanded(flex: 7, child: image),
                        const SizedBox(width: S.s7),
                        Expanded(flex: 5, child: text),
                      ]
                    : [
                        Expanded(flex: 5, child: text),
                        const SizedBox(width: S.s7),
                        Expanded(flex: 7, child: image),
                      ],
              ),
      ),
    );
  }
}

/// Gelembung pertanyaan grup chat di atas judul fitur.
class _ChatAsk extends StatelessWidget {
  const _ChatAsk({required this.name, required this.text});
  final String name, text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Avatar(name, size: 30),
      const SizedBox(width: S.s2),
      Flexible(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: C.surface,
            border: Border.all(color: C.border),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(4),
              topRight: Radius.circular(16),
              bottomLeft: Radius.circular(16),
              bottomRight: Radius.circular(16),
            ),
          ),
          child: Text(
            '$name: $text',
            style: T.body.copyWith(fontSize: 14.5, color: C.textSecondary),
          ),
        ),
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
// Chat, voice, file

class _TogetherSection extends StatelessWidget {
  const _TogetherSection({
    required this.controller,
    required this.revealed,
    required this.minHeight,
  });
  final ScrollController controller;
  final Set<Object> revealed;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 1000;
    final chat = ScrollReveal(
      controller: controller,
      revealed: revealed,
      revealId: 'together-chat',
      delay: const Duration(milliseconds: 60),
      rise: 20,
      child: _Card(
        title: tr('Chat kelompok', 'Group chat'),
        body: tr(
          'Mention @username, voice note, dan tanda sedang mengetik. Dua centang jadi biru saat semua anggota sudah membaca.',
          'Mention @username, voice notes, and typing indicators. Two ticks turn blue once every member has read.',
        ),
        child: const _ChatFragment(),
      ),
    );
    final voice = ScrollReveal(
      controller: controller,
      revealed: revealed,
      revealId: 'together-voice',
      delay: const Duration(milliseconds: 130),
      rise: 20,
      child: _Card(
        title: tr('Voice room', 'Voice room'),
        body: tr(
          'Diskusi cepat tanpa pindah aplikasi, dan putar musik YouTube bareng. Audio tidak direkam.',
          'Quick calls without switching apps, plus YouTube music together. Audio is not recorded.',
        ),
        child: const _VoiceFragment(),
      ),
    );
    final files = ScrollReveal(
      controller: controller,
      revealed: revealed,
      revealId: 'together-files',
      delay: const Duration(milliseconds: 190),
      rise: 20,
      child: _Card(
        title: tr('File Google', 'Google files'),
        body: tr(
          'Buat atau tautkan Docs, Sheets, dan Slides. File tetap di Drive pemiliknya.',
          'Create or link Docs, Sheets, and Slides. Files stay in their owner\'s Drive.',
        ),
        child: const _FilesFragment(),
      ),
    );
    return Container(
      color: C.canvas,
      padding: EdgeInsets.symmetric(vertical: isCompact(context) ? 56 : 88),
      alignment: Alignment.center,
      child: _Wrap(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ScrollReveal(
              controller: controller,
              revealed: revealed,
              revealId: 'together-head',
              rise: 18,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      tr(
                        'Ngobrol, rapat, dan berbagi file di workspace yang sama.',
                        'Talk, meet, and share files in the same workspace.',
                      ),
                      style: _h2(context),
                    ),
                  ),
                  const SizedBox(height: S.s4),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: Text(
                      tr(
                        'Keputusan dari chat langsung terhubung ke tugas, jadwal, dan file kelompok.',
                        'What the group decides in chat sits right next to its tasks, schedule, and files.',
                      ),
                      style: _lead,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: S.s6),
            if (compact)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  chat,
                  const SizedBox(height: S.s4),
                  voice,
                  const SizedBox(height: S.s4),
                  files,
                ],
              )
            else
              // Chat paling sering dipakai, jadi kartunya paling besar.
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 6, child: chat),
                    const SizedBox(width: S.s4),
                    Expanded(
                      flex: 5,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: voice),
                          const SizedBox(height: S.s4),
                          Expanded(child: files),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.body, required this.child});
  final String title, body;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(S.s5),
    decoration: BoxDecoration(
      color: C.surface,
      borderRadius: BorderRadius.circular(S.rLg),
      border: Border.all(color: C.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        child,
        const SizedBox(height: S.s5),
        Text(title, style: T.section),
        const SizedBox(height: S.s2),
        Text(body, style: T.body.copyWith(color: C.textSecondary)),
      ],
    ),
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.text, {this.mine = false, this.name});
  final String text;
  final bool mine;
  final String? name;

  @override
  Widget build(BuildContext context) {
    final bubble = Container(
      constraints: const BoxConstraints(maxWidth: 300),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: mine ? C.primary : C.subtle,
        borderRadius: BorderRadius.circular(S.rMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (name != null)
            Text(name!, style: T.smallStrong.copyWith(fontSize: 12)),
          Text(
            text,
            style: T.body.copyWith(
              fontSize: 14,
              color: mine ? Colors.white : C.text,
            ),
          ),
          if (mine)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '19.02',
                  style: T.small.copyWith(
                    fontSize: 11,
                    color: Colors.white.withValues(alpha: .78),
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(
                  Icons.done_all_rounded,
                  size: 15,
                  color: Color(0xFF9EE7FF),
                ),
              ],
            ),
        ],
      ),
    );
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: bubble,
    );
  }
}

class _ChatFragment extends StatelessWidget {
  const _ChatFragment();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      padding: const EdgeInsets.all(S.s4),
      decoration: BoxDecoration(
        color: C.page,
        borderRadius: BorderRadius.circular(S.rMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Bubble(
            tr(
              'Rapat progresnya jadi jam berapa?',
              'What time is the progress meeting?',
            ),
            name: 'Sinta',
          ),
          const SizedBox(height: S.s2),
          _Bubble(
            tr(
              'Sabtu 19.00, sudah aku taruh di kalender. @raka bisa?',
              'Saturday 7 pm, it\'s on the calendar. @raka can you make it?',
            ),
            mine: true,
          ),
          const SizedBox(height: S.s2),
          _Bubble(
            tr(
              'Oke, aku siapin slide bagian 2 sebelum Sabtu.',
              'Okay, I will have slide part 2 ready before Saturday.',
            ),
            name: 'Bayu',
          ),
          const SizedBox(height: S.s3),
          Row(
            children: [
              for (var i = 0; i < 3; i++)
                Container(
                  width: 5,
                  height: 5,
                  margin: const EdgeInsets.only(right: 3),
                  decoration: BoxDecoration(
                    color: C.textSecondary,
                    shape: BoxShape.circle,
                  ),
                ),
              const SizedBox(width: 6),
              Text(
                tr('Raka sedang mengetik', 'Raka is typing'),
                style: T.small,
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _VoiceFragment extends StatelessWidget {
  const _VoiceFragment();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      padding: const EdgeInsets.all(S.s4),
      decoration: BoxDecoration(
        color: C.page,
        borderRadius: BorderRadius.circular(S.rMd),
      ),
      child: Row(
        children: [
          for (final n in ['Dewi', 'Raka', 'Sinta'])
            Padding(
              padding: const EdgeInsets.only(right: S.s2),
              child: Avatar(n, size: 34),
            ),
          const Spacer(),
          Icon(Icons.graphic_eq, size: 20, color: C.primaryText),
          const SizedBox(width: 6),
          Text(
            tr('3 di voice', '3 in voice'),
            style: T.smallStrong.copyWith(color: C.text),
          ),
        ],
      ),
    ),
  );
}

class _FilesFragment extends StatelessWidget {
  const _FilesFragment();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: S.s4, vertical: S.s3),
      decoration: BoxDecoration(
        color: C.page,
        borderRadius: BorderRadius.circular(S.rMd),
      ),
      child: Row(
        children: [
          for (final (type, name) in [
            ('doc', 'Docs'),
            ('sheet', 'Sheets'),
            ('slide', 'Slides'),
          ]) ...[
            GoogleFileLogo(type: type, size: 22),
            const SizedBox(width: 6),
            Text(name, style: T.smallStrong.copyWith(color: C.text)),
            const SizedBox(width: S.s4),
          ],
        ],
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Cara mulai

class _StepsSection extends StatelessWidget {
  const _StepsSection({
    super.key,
    required this.controller,
    required this.revealed,
    required this.onStart,
  });
  final ScrollController controller;
  final Set<Object> revealed;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 1000;
    final steps = [
      _Step(
        n: 1,
        title: tr('Masuk dengan Google', 'Sign in with Google'),
        body: tr(
          'Akun Coora dibuat otomatis. Isi nama tampilan dan username, lalu selesai.',
          'Your Coora account is created for you. Pick a display name and username, and you are in.',
        ),
        fragment: _StepFragment(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const _GoogleG(),
              const SizedBox(width: S.s2),
              Text(
                tr('Lanjutkan dengan Google', 'Continue with Google'),
                style: T.smallStrong.copyWith(color: C.text),
              ),
            ],
          ),
        ),
      ),
      _Step(
        n: 2,
        title: tr('Buat workspace kelompok', 'Create a group workspace'),
        body: tr(
          'Satu workspace untuk satu kelompok atau satu mata kuliah.',
          'One workspace per group or per course.',
        ),
        fragment: _StepFragment(
          child: Text(
            'RPL · Kelompok 3',
            style: T.body.copyWith(color: C.text),
          ),
        ),
      ),
      _Step(
        n: 3,
        title: tr('Bagikan link undangan', 'Share the invite link'),
        body: tr(
          'Kirim link ke grup chat. Anggota masuk dan langsung melihat tugasnya.',
          'Drop the link in the group chat. Members join and see their tasks right away.',
        ),
        fragment: _StepFragment(
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'coora.tech/invite?…',
                  style: T.small.copyWith(color: C.textSecondary),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                tr('Salin', 'Copy'),
                style: T.smallStrong.copyWith(color: C.primaryText),
              ),
            ],
          ),
        ),
      ),
    ];
    return Container(
      color: C.page,
      alignment: Alignment.center,
      padding: EdgeInsets.symmetric(vertical: isCompact(context) ? 56 : 88),
      child: _Wrap(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ScrollReveal(
              controller: controller,
              revealed: revealed,
              revealId: 'steps-head',
              rise: 18,
              child: Semantics(
                header: true,
                child: Text(
                  tr(
                    'Mulai dalam tiga langkah.',
                    'Get started in three steps.',
                  ),
                  style: _h2(context),
                ),
              ),
            ),
            const SizedBox(height: S.s6),
            if (compact)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < steps.length; i++) ...[
                    ScrollReveal(
                      controller: controller,
                      revealed: revealed,
                      revealId: 'step-$i',
                      delay: Duration(milliseconds: 60 + i * 70),
                      rise: 20,
                      child: steps[i],
                    ),
                    const SizedBox(height: S.s4),
                  ],
                ],
              )
            else
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < steps.length; i++) ...[
                      if (i > 0)
                        SizedBox(
                          width: 56,
                          child: Center(
                            child: Icon(
                              Icons.arrow_forward_rounded,
                              size: 24,
                              color: C.primaryText,
                            ),
                          ),
                        ),
                      Expanded(
                        child: ScrollReveal(
                          controller: controller,
                          revealed: revealed,
                          revealId: 'step-$i',
                          delay: Duration(milliseconds: 60 + i * 70),
                          rise: 20,
                          child: steps[i],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: S.s6),
            ScrollReveal(
              controller: controller,
              revealed: revealed,
              revealId: 'steps-cta',
              delay: const Duration(milliseconds: 240),
              rise: 14,
              child: Btn(
                tr('Buat workspace pertamamu', 'Create your first workspace'),
                kind: BtnKind.primary,
                expand: isCompact(context),
                onPressed: onStart,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({
    required this.n,
    required this.title,
    required this.body,
    required this.fragment,
  });
  final int n;
  final String title, body;
  final Widget fragment;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(S.s5),
    decoration: BoxDecoration(
      color: C.surface,
      borderRadius: BorderRadius.circular(S.rLg),
      border: Border.all(color: C.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        fragment,
        const SizedBox(height: S.s5),
        Text('$n', style: T.heading.copyWith(color: C.primaryText)),
        const SizedBox(height: S.s1),
        Text(title, style: T.section),
        const SizedBox(height: S.s2),
        Text(body, style: T.body.copyWith(color: C.textSecondary)),
      ],
    ),
  );
}

class _StepFragment extends StatelessWidget {
  const _StepFragment({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: S.s4, vertical: 14),
      decoration: BoxDecoration(
        color: C.page,
        borderRadius: BorderRadius.circular(S.rSm),
        border: Border.all(color: C.border),
      ),
      child: child,
    ),
  );
}

class _GoogleG extends StatelessWidget {
  const _GoogleG();

  @override
  Widget build(BuildContext context) => const GoogleGLogo(size: 18);
}

// ---------------------------------------------------------------------------
// FAQ

class _FaqSection extends StatelessWidget {
  const _FaqSection({
    super.key,
    required this.controller,
    required this.revealed,
  });
  final ScrollController controller;
  final Set<Object> revealed;

  @override
  Widget build(BuildContext context) {
    final compact = isCompact(context);
    final items = [
      (
        tr('Apakah Coora gratis?', 'Is Coora free?'),
        tr(
          'Ya. Coora gratis untuk kelompok mahasiswa.',
          'Yes. Coora is free for student groups.',
        ),
      ),
      (
        tr('Perlu akun apa untuk masuk?', 'What account do I need?'),
        tr(
          'Akun Google. Izin Google Drive diminta terpisah, hanya saat kamu mau membuat atau menautkan file.',
          'A Google account. Google Drive access is asked for separately, only when you create or link a file.',
        ),
      ),
      (
        tr('File kelompok disimpan di mana?', 'Where are group files stored?'),
        tr(
          'Di Google Drive pemilik file. Coora menautkan file itu dan membagikannya ke anggota workspace.',
          'In the file owner\'s Google Drive. Coora links the file and shares it with workspace members.',
        ),
      ),
      (
        tr('Apakah voice room direkam?', 'Is the voice room recorded?'),
        tr(
          'Tidak. Audio voice room tidak direkam atau disimpan.',
          'No. Voice room audio is not recorded or stored.',
        ),
      ),
      (
        tr('Bisa dipakai di HP?', 'Does it work on a phone?'),
        tr(
          'Bisa, lewat browser HP. Tampilannya menyesuaikan layar.',
          'Yes, in your phone\'s browser. The layout adapts to the screen.',
        ),
      ),
    ];
    final heading = ScrollReveal(
      controller: controller,
      revealed: revealed,
      revealId: 'faq-head',
      rise: 18,
      child: Semantics(
        header: true,
        child: Text(
          tr('Pertanyaan yang sering muncul.', 'Questions people ask.'),
          style: _h2(context),
        ),
      ),
    );
    final list = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < items.length; i++)
          ScrollReveal(
            controller: controller,
            revealed: revealed,
            revealId: 'faq-$i',
            delay: Duration(milliseconds: 45 * i),
            rise: 14,
            child: _FaqItem(q: items[i].$1, a: items[i].$2),
          ),
      ],
    );
    return Container(
      color: C.canvas,
      alignment: Alignment.center,
      padding: EdgeInsets.symmetric(vertical: compact ? 56 : 88),
      child: _Wrap(
        child: compact
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  heading,
                  const SizedBox(height: S.s5),
                  list,
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 4, child: heading),
                  const SizedBox(width: S.s7),
                  Expanded(flex: 7, child: list),
                ],
              ),
      ),
    );
  }
}

class _FaqItem extends StatefulWidget {
  const _FaqItem({required this.q, required this.a});
  final String q, a;

  @override
  State<_FaqItem> createState() => _FaqItemState();
}

class _FaqItemState extends State<_FaqItem> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: C.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: _open,
            child: InkWell(
              onTap: () => setState(() => _open = !_open),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: S.s4),
                child: Row(
                  children: [
                    Expanded(child: Text(widget.q, style: T.section)),
                    AnimatedRotation(
                      turns: _open ? .125 : 0,
                      duration: reduce
                          ? Duration.zero
                          : const Duration(milliseconds: 160),
                      child: Icon(Icons.add, size: 20, color: C.icon),
                    ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: reduce
                ? Duration.zero
                : const Duration(milliseconds: 180),
            curve: kEaseOut,
            alignment: Alignment.topLeft,
            child: _open
                ? Padding(
                    padding: const EdgeInsets.only(bottom: S.s4, right: S.s6),
                    child: Text(widget.a, style: _lead.copyWith(fontSize: 16)),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Penutup

class _CloseSection extends StatelessWidget {
  const _CloseSection({
    required this.controller,
    required this.revealed,
    required this.onStart,
  });
  final ScrollController controller;
  final Set<Object> revealed;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final compact = isCompact(context);
    return Container(
      color: _heroBlue,
      padding: EdgeInsets.only(top: compact ? 56 : 88),
      child: Column(
        children: [
          _Wrap(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ScrollReveal(
                  controller: controller,
                  revealed: revealed,
                  revealId: 'close-title',
                  rise: 18,
                  child: Semantics(
                    header: true,
                    child: Text(
                      tr(
                        'Ajak kelompokmu keluar dari tumpukan grup chat.',
                        'Bring your group out of the group-chat pile.',
                      ),
                      style: _h2(context).copyWith(color: Colors.white),
                    ),
                  ),
                ),
                const SizedBox(height: S.s4),
                ScrollReveal(
                  controller: controller,
                  revealed: revealed,
                  revealId: 'close-body',
                  delay: const Duration(milliseconds: 60),
                  rise: 18,
                  child: Text(
                    tr(
                      'Buat workspace, bagikan link, dan semua langsung tahu tugasnya.',
                      'Create a workspace, share the link, and everyone knows their task.',
                    ),
                    style: T.body.copyWith(fontSize: 18, color: Colors.white),
                  ),
                ),
                const SizedBox(height: S.s5),
                ScrollReveal(
                  controller: controller,
                  revealed: revealed,
                  revealId: 'close-cta',
                  delay: const Duration(milliseconds: 120),
                  rise: 18,
                  child: Btn(
                    tr('Coba Coora gratis', 'Try Coora free'),
                    kind: BtnKind.onAccent,
                    expand: compact,
                    onPressed: onStart,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: compact ? 56 : 88),
          Container(
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: Colors.white.withValues(alpha: .2)),
              ),
            ),
            child: _Wrap(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: S.s5),
                child: SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    spacing: S.s5,
                    runSpacing: S.s3,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const _WhiteLogo(),
                      Wrap(
                        spacing: S.s4,
                        runSpacing: S.s2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _FooterLink(
                            label: 'Privacy Policy',
                            onTap: () => context.push('/privacy'),
                          ),
                          _FooterLink(
                            label: 'Terms of Service',
                            onTap: () => context.push('/terms'),
                          ),
                          Text(
                            '© 2026 Coora',
                            style: T.small.copyWith(color: Colors.white),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FooterLink extends StatelessWidget {
  const _FooterLink({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    mouseCursor: SystemMouseCursors.click,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(
        label,
        style: T.small.copyWith(
          color: Colors.white,
          decoration: TextDecoration.underline,
          decorationColor: Colors.white.withValues(alpha: .6),
        ),
      ),
    ),
  );
}
