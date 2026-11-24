import 'package:material_ui/material_ui.dart';

/// Token dari file desain (koleksi "Coora · Token · Terang").
/// Ganti palet cukup di sini.
abstract final class C {
  /// Transparan untuk warna yang dianimasikan. `Colors.transparent` adalah
  /// hitam tanpa alpha, sehingga transisi ke sana menggelap di tengah jalan.
  static const clear = Color(0x00FFFFFF);

  static const canvas = Color(0xFFF4F6FB);

  /// Latar area kerja; kartu putih terangkat di atasnya.
  static const page = Color(0xFFEFF2FA);
  static const surface = Color(0xFFFFFFFF);
  static const subtle = Color(0xFFEDF0F7);
  static const selected = Color(0xFFE3E7F1);
  static const inverse = Color(0xFF1B1B1A);
  static const border = Color(0xFFDEE2EC);
  static const borderStrong = Color(0xFF92928C);
  static const text = Color(0xFF1B1B1A);
  static const textSecondary = Color(0xFF5E5E59);

  /// Desain memakai #7A7A74 (4,3:1 di atas putih). Digelapkan agar lolos AA,
  /// termasuk di atas [subtle].
  static const textPlaceholder = Color(0xFF6B6B65);
  static const icon = Color(0xFF5E5E59);
  static const primary = Color(0xFF3D63DD);
  static const primaryHover = Color(0xFF3253C2);
  static const primaryPressed = Color(0xFF2A47A8);
  static const danger = Color(0xFFB42318);
  static const dangerBg = Color(0xFFFEF3F2);
  static const warning = Color(0xFFB54708);
  static const warningBg = Color(0xFFFFF8EB);
  static const success = Color(0xFF317063);
  static const successBg = Color(0xFFEEFAF7);
  static const accentSubtle = Color(0xFFEEF2FD);
  static const accentDefault = Color(0xFFBACAF7);
  static const accentText = Color(0xFF2A47A8);
}

/// Warna blok jadwal dari token `jadwal/*` di file desain.
class SchedulePalette {
  const SchedulePalette({
    required this.key,
    required this.label,
    required this.bg,
    required this.border,
    required this.title,
    required this.meta,
  });
  final String key, label;
  final Color bg, border, title, meta;
}

abstract final class ScheduleColors {
  static const list = [
    SchedulePalette(
      key: 'biru',
      label: 'Biru',
      bg: Color(0xFFDCE4FB),
      border: Color(0xFF3D63DD),
      title: Color(0xFF182A63),
      meta: Color(0xFF2A47A8),
    ),
    SchedulePalette(
      key: 'hijau',
      label: 'Hijau',
      bg: Color(0xFFDCF6EF),
      border: Color(0xFF469080),
      title: Color(0xFF12352E),
      meta: Color(0xFF317063),
    ),
    SchedulePalette(
      key: 'ungu',
      label: 'Ungu',
      bg: Color(0xFFEAE3FA),
      border: Color(0xFF7650D8),
      title: Color(0xFF321A6E),
      meta: Color(0xFF5733B0),
    ),
    SchedulePalette(
      key: 'merah-muda',
      label: 'Merah muda',
      bg: Color(0xFFFBE2EC),
      border: Color(0xFFD23F7C),
      title: Color(0xFF5E1233),
      meta: Color(0xFFA8285E),
    ),
    SchedulePalette(
      key: 'abu',
      label: 'Abu',
      bg: Color(0xFFF0F0ED),
      border: Color(0xFF7A7A74),
      title: Color(0xFF1B1B1A),
      meta: Color(0xFF5E5E59),
    ),
  ];

  static SchedulePalette of(String? key) =>
      list.firstWhere((p) => p.key == key, orElse: () => list.first);
}

abstract final class S {
  static const s1 = 4.0;
  static const s2 = 8.0;
  static const s3 = 12.0;
  static const s4 = 16.0;
  static const s5 = 24.0;
  static const s6 = 32.0;
  static const s7 = 48.0;
  static const rSm = 8.0;
  static const rMd = 12.0;
  static const rLg = 16.0;
}

/// Kedalaman: permukaan diam memakai garis, yang terangkat memakai bayangan.
abstract final class E {
  static const raised = [
    BoxShadow(color: Color(0x0F1B1B1A), blurRadius: 2, offset: Offset(0, 1)),
    BoxShadow(color: Color(0x141B1B1A), blurRadius: 14, offset: Offset(0, 6)),
  ];
  static const thumb = [
    BoxShadow(color: Color(0x1F1B1B1A), blurRadius: 3, offset: Offset(0, 1)),
  ];
}

abstract final class T {
  static TextStyle _b(double size, FontWeight w, double h, [double ls = 0]) =>
      TextStyle(
        fontFamily: 'InstrumentSans',
        fontSize: size,
        fontWeight: w,
        height: h,
        letterSpacing: ls,
        color: C.text,
      );

  static final display = _b(40, FontWeight.w500, 1.1, -1.2);
  static final title = _b(30, FontWeight.w500, 1.15, -.75);
  static final heading = _b(20, FontWeight.w500, 1.25, -.3);
  static final section = _b(16, FontWeight.w500, 1.3, -.16);
  static final body = _b(15, FontWeight.w400, 1.45);
  static final bodyStrong = _b(15, FontWeight.w500, 1.4);
  static final small = _b(
    13,
    FontWeight.w400,
    1.4,
  ).copyWith(color: C.textSecondary);
  static final smallStrong = _b(13, FontWeight.w500, 1.4);
  static final stat = _b(
    26,
    FontWeight.w500,
    1.15,
    -.6,
  ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
}

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    fontFamily: 'InstrumentSans',
    colorScheme: ColorScheme.fromSeed(
      seedColor: C.primary,
      primary: C.primary,
      onPrimary: Colors.white,
      surface: C.surface,
      onSurface: C.text,
      error: C.danger,
    ),
    scaffoldBackgroundColor: C.canvas,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    hoverColor: C.subtle,
    focusColor: C.accentSubtle,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(
      fontFamily: 'InstrumentSans',
      bodyColor: C.text,
      displayColor: C.text,
    ),
    dividerColor: C.border,
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll(6),
      radius: const Radius.circular(3),
      thumbColor: WidgetStateProperty.resolveWith(
        (s) =>
            s.contains(WidgetState.hovered) || s.contains(WidgetState.dragged)
            ? C.borderStrong
            : C.border,
      ),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: C.text,
      selectionColor: C.accentDefault.withValues(alpha: .6),
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: C.surface,
      hintStyle: T.body.copyWith(color: C.textPlaceholder),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: _field(C.borderStrong),
      enabledBorder: _field(C.borderStrong),
      focusedBorder: _field(C.text, 2),
      errorBorder: _field(C.danger),
      focusedErrorBorder: _field(C.danger, 2),
      errorStyle: T.small.copyWith(color: C.danger),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: C.inverse,
      contentTextStyle: T.body.copyWith(color: Colors.white),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(S.rSm)),
      width: 420,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: C.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(S.rLg)),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: C.inverse,
        borderRadius: BorderRadius.circular(6),
      ),
      textStyle: T.small.copyWith(color: Colors.white),
    ),
  );
}

OutlineInputBorder _field(Color c, [double w = 1]) => OutlineInputBorder(
  borderRadius: BorderRadius.circular(S.rSm),
  borderSide: BorderSide(color: c, width: w),
);
