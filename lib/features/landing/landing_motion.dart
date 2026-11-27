import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';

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
    required this.child,
  });
  final ScrollController controller;
  final Widget child;

  @override
  State<SmoothWheelScroll> createState() => _SmoothWheelScrollState();
}

class _SmoothWheelScrollState extends State<SmoothWheelScroll> {
  double? _target;

  void _onSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (e) {
      final scroll = e as PointerScrollEvent;
      final c = widget.controller;
      if (!c.hasClients) return;
      final pos = c.position;
      final from = _target ?? pos.pixels;
      final next = (from + scroll.scrollDelta.dy).clamp(
        pos.minScrollExtent,
        pos.maxScrollExtent,
      );
      if (next == pos.pixels && _target == null) return;
      _target = next;
      if (MediaQuery.disableAnimationsOf(context)) {
        c.jumpTo(next);
        _target = null;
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
            if (_target == next) _target = null;
          });
    });
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerSignal: _onSignal,
    // Drag atau sentuhan membatalkan target roda yang tersisa.
    onPointerDown: (_) => _target = null,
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
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_update);
    WidgetsBinding.instance.addPostFrameCallback((_) => _update());
  }

  @override
  void dispose() {
    widget.controller.removeListener(_update);
    super.dispose();
  }

  void _update() {
    if (!mounted) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) return;
    final viewH = MediaQuery.sizeOf(context).height;
    final top = box.localToGlobal(Offset.zero).dy;
    // 0 saat bagian atas teks di 85% layar, 1 saat sudah naik ke 35%.
    final p = ((viewH * .85 - top) / (viewH * .5)).clamp(0.0, 1.0);
    if ((p - _progress).abs() > .005) setState(() => _progress = p);
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final words = widget.text.split(' ');
    final litCount = reduce
        ? words.length.toDouble()
        : _progress * words.length;
    return Semantics(
      label: widget.text,
      child: ExcludeSemantics(
        child: Text.rich(
          TextSpan(
            children: [
              for (var i = 0; i < words.length; i++)
                TextSpan(
                  text: i == words.length - 1 ? words[i] : '${words[i]} ',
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
  Widget build(BuildContext context) => Container(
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
  );
}
