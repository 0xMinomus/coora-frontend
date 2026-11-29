import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';

/// Target scroll bersama untuk [SmoothWheelScroll] di beberapa sliver anak.
class SmoothWheelState {
  double? target;
}

/// Scroll roda mouse yang halus untuk Flutter web.
///
/// Bawaan Flutter melompat langsung sejauh satu tik roda, sehingga halaman
/// panjang terasa kaku. Widget ini harus berada DI DALAM scroll view
/// (sebagai anaknya) supaya mendaftar ke [PointerSignalResolver] lebih dulu
/// daripada Scrollable; tik roda lalu dianimasikan ke target yang
/// terakumulasi. Drag, sentuh, dan trackpad tetap memakai fisika bawaan.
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

  void _onSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent ||
        event.kind == PointerDeviceKind.trackpad) {
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(event, (e) {
      final scroll = e as PointerScrollEvent;
      final c = widget.controller;
      if (!c.hasClients) return;
      final pos = c.position;
      final from = _state.target ?? pos.pixels;
      final next = (from + scroll.scrollDelta.dy).clamp(
        pos.minScrollExtent,
        pos.maxScrollExtent,
      );
      if (next == pos.pixels && _state.target == null) return;
      _state.target = next;
      if (MediaQuery.disableAnimationsOf(context)) {
        c.jumpTo(next);
        _state.target = null;
        return;
      }
      c
          .animateTo(
            next,
            duration: const Duration(milliseconds: 520),
            curve: Curves.easeOutCubic,
          )
          .whenComplete(() {
            // Hanya kosongkan target bila animasi ini yang terakhir.
            if (_state.target == next) _state.target = null;
          });
    });
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerSignal: _onSignal,
    // Drag atau sentuhan membatalkan target roda yang tersisa.
    onPointerDown: (_) => _state.target = null,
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
