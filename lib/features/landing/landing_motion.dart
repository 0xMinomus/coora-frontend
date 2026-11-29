import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/ui.dart';

/// Target scroll bersama untuk [SmoothWheelScroll] di beberapa sliver anak.
class SmoothWheelState {
  double? target;
  Ticker? _ticker;
  Duration? _lastElapsed;
  ScrollController? _controller;

  void cancel() {
    _ticker?.stop();
    target = null;
    _lastElapsed = null;
    _controller = null;
  }

  void dispose() {
    cancel();
    _ticker?.dispose();
    _ticker = null;
  }

  void scrollBy(
    ScrollController c,
    double delta, {
    required bool disableAnimations,
  }) {
    if (!c.hasClients) return;
    final pos = c.position;
    final from = target ?? pos.pixels;
    final next = (from + delta).clamp(
      pos.minScrollExtent,
      pos.maxScrollExtent,
    );
    if (next == pos.pixels && target == null) return;
    if (disableAnimations) {
      cancel();
      c.jumpTo(next);
      return;
    }
    target = next;
    _controller = c;
    final ticker = _ticker ??= Ticker(_onTick);
    if (!ticker.isActive) {
      _lastElapsed = null;
      ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final c = _controller;
    final t = target;
    if (c == null || !c.hasClients || t == null) {
      cancel();
      return;
    }
    final dt = _lastElapsed == null
        ? (1 / 60)
        : ((elapsed - _lastElapsed!).inMicroseconds / 1e6).clamp(0.001, 0.05);
    _lastElapsed = elapsed;
    final pos = c.position;
    final clampedTarget = t.clamp(pos.minScrollExtent, pos.maxScrollExtent);
    final diff = clampedTarget - pos.pixels;
    if (diff.abs() < 0.5) {
      c.jumpTo(clampedTarget);
      cancel();
      return;
    }
    final factor = 1 - math.exp(-11.0 * dt);
    c.jumpTo(
      (pos.pixels + diff * factor).clamp(
        pos.minScrollExtent,
        pos.maxScrollExtent,
      ),
    );
  }
}

/// Scroll roda mouse yang halus untuk Flutter web.
///
/// Bawaan Flutter melompat langsung sejauh satu tik roda, sehingga halaman
/// panjang terasa kaku. Widget ini harus berada DI DALAM scroll view
/// (sebagai anaknya) supaya mendaftar ke [PointerSignalResolver] lebih dulu
/// daripada Scrollable; tik roda lalu diinterpolasikan secara mulus lewat satu
/// [Ticker] ke target yang terakumulasi. Drag, sentuh, dan trackpad tetap
/// memakai fisika bawaan.
class SmoothWheelScroll extends StatefulWidget {
  const SmoothWheelScroll({
    super.key,
    required this.controller,
    this.state,
    required this.child,
  });
  final ScrollController controller;
  final SmoothWheelState? state;
  final Widget child;

  @override
  State<SmoothWheelScroll> createState() => _SmoothWheelScrollState();
}

class _SmoothWheelScrollState extends State<SmoothWheelScroll> {
  final _fallbackState = SmoothWheelState();
  SmoothWheelState get _state => widget.state ?? _fallbackState;

  @override
  void dispose() {
    _fallbackState.dispose();
    super.dispose();
  }

  void _onSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent ||
        event.kind == PointerDeviceKind.trackpad) {
      return;
    }
    final dy = event.scrollDelta.dy;
    // Touchpad dan smooth-wheel di Chrome sering mengirim event mouse dengan
    // delta kecil/pecahan; biarkan Scrollable menanganinya 1:1 tanpa delay.
    if (dy == 0 || dy.abs() < 40 || (dy - dy.roundToDouble()).abs() > 0.01) {
      _state.cancel();
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(event, (e) {
      final scroll = e as PointerScrollEvent;
      _state.scrollBy(
        widget.controller,
        scroll.scrollDelta.dy,
        disableAnimations: MediaQuery.disableAnimationsOf(context),
      );
    });
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerSignal: _onSignal,
    // Drag atau sentuhan membatalkan target roda yang tersisa.
    onPointerDown: (_) => _state.cancel(),
    child: widget.child,
  );
}

/// Momen tipografi: kata-kata kalimat besar menyala satu per satu mengikuti
/// posisi section di layar. Hanya bergerak di dalam section-nya sendiri;
/// dengan reduced motion semua kata langsung menyala.
class ScrollLitWords extends StatefulWidget {
  const ScrollLitWords({
    super.key,
    required this.controller,
    required this.text,
    required this.style,
    required this.dim,
    required this.lit,
  });
  final ScrollController controller;
  final String text;
  final TextStyle style;
  final Color dim, lit;

  @override
  State<ScrollLitWords> createState() => _ScrollLitWordsState();
}

class _ScrollLitWordsState extends State<ScrollLitWords> {
  final _progress = ValueNotifier<double>(0);
  late List<String> _words;

  @override
  void initState() {
    super.initState();
    _words = widget.text.split(' ');
    widget.controller.addListener(_update);
    WidgetsBinding.instance.addPostFrameCallback((_) => _update());
  }

  @override
  void didUpdateWidget(covariant ScrollLitWords oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _words = widget.text.split(' ');
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_update);
    _progress.dispose();
    super.dispose();
  }

  void _update() {
    if (!mounted || MediaQuery.disableAnimationsOf(context)) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return;
    final viewH = MediaQuery.sizeOf(context).height;
    final top = box.localToGlobal(Offset.zero).dy;
    // 0 saat bagian atas teks di 85% layar, 1 saat sudah naik ke 35%.
    final p = ((viewH * .85 - top) / (viewH * .5)).clamp(0.0, 1.0);
    if ((p - _progress.value).abs() > .005 ||
        ((p == 0 || p == 1) && p != _progress.value)) {
      _progress.value = p;
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: widget.text,
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: ValueListenableBuilder<double>(
            valueListenable: _progress,
            builder: (context, progress, _) {
              final litCount = reduce
                  ? _words.length.toDouble()
                  : progress * _words.length;
              return Text.rich(
                TextSpan(
                  children: [
                    for (var i = 0; i < _words.length; i++)
                      TextSpan(
                        text: i == _words.length - 1
                            ? _words[i]
                            : '${_words[i]} ',
                        style: widget.style.copyWith(
                          color: Color.lerp(
                            widget.dim,
                            widget.lit,
                            (litCount - i).clamp(0.0, 1.0),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Kartu UI kecil yang mengambang di sekitar foto produk hero.
class FloatCard extends StatelessWidget {
  const FloatCard({super.key, required this.child, this.width});
  final Widget child;
  final double? width;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: Container(
      width: width,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: C.surface,
        borderRadius: BorderRadius.circular(S.rMd),
        border: Border.all(color: C.border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x2E0A1A4A),
            blurRadius: 28,
            offset: Offset(0, 14),
          ),
        ],
      ),
      child: child,
    ),
  );
}

/// Animasi masuk ringan (fade + geser vertikal) saat section/kartu memasuki
/// viewport, sekali saja per elemen. Mengikuti preferensi reduced motion.
class ScrollReveal extends StatefulWidget {
  const ScrollReveal({
    super.key,
    required this.controller,
    required this.child,
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 420),
    this.rise = 18,
    this.revealed,
    this.revealId,
  });

  final ScrollController controller;
  final Widget child;
  final Duration delay;
  final Duration duration;
  final double rise;
  final Set<Object>? revealed;
  final Object? revealId;

  @override
  State<ScrollReveal> createState() => _ScrollRevealState();
}

class _ScrollRevealState extends State<ScrollReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  late final CurvedAnimation _curve = CurvedAnimation(
    parent: _c,
    curve: kEaseOut,
  );
  Timer? _timer;
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    final id = widget.revealId;
    if (id != null && (widget.revealed?.contains(id) ?? false)) {
      _shown = true;
      _c.value = 1;
      return;
    }
    widget.controller.addListener(_check);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  void _check() {
    if (_shown || !mounted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _markShown(instant: true);
      return;
    }
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return;
    final viewH = MediaQuery.sizeOf(context).height;
    final top = box.localToGlobal(Offset.zero).dy;
    if (top < 0) {
      _markShown(instant: true);
    } else if (top <= viewH * 0.92) {
      _markShown(instant: false);
    }
  }

  void _markShown({required bool instant}) {
    _shown = true;
    widget.controller.removeListener(_check);
    final id = widget.revealId;
    if (id != null) widget.revealed?.add(id);
    if (instant) {
      _c.value = 1;
      return;
    }
    if (widget.delay == Duration.zero) {
      _c.forward();
    } else {
      _timer = Timer(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.controller.removeListener(_check);
    _curve.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return FadeTransition(
      opacity: _curve,
      child: AnimatedBuilder(
        animation: _curve,
        child: RepaintBoundary(child: widget.child),
        builder: (context, child) => Transform.translate(
          offset: Offset(0, widget.rise * (1 - _curve.value)),
          child: child,
        ),
      ),
    );
  }
}
