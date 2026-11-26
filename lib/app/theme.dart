import 'package:material_ui/material_ui.dart';

/// Token dari file desain (koleksi "Coora · Token · Terang").
/// Mode gelap memakai navy (26 Nov 2026, permintaan Anggra): hitam murni
/// terlalu kontras untuk dipakai lama, navy menahan kobalt tetap terasa.
/// Ganti palet cukup di sini.
abstract final class C {
  static bool dark = false;

  /// Transparan untuk warna yang dianimasikan. `Colors.transparent` adalah
  /// hitam tanpa alpha, sehingga transisi ke sana menggelap di tengah jalan.
  static Color get clear =>
      dark ? const Color(0x000C1424) : const Color(0x00FFFFFF);

  static Color get canvas =>
      dark ? const Color(0xFF0C1424) : const Color(0xFFF4F6FB);

  /// Latar area kerja; kartu putih terangkat di atasnya.
  static Color get page =>
      dark ? const Color(0xFF101A2E) : const Color(0xFFEFF2FA);
  static Color get surface =>
      dark ? const Color(0xFF152238) : const Color(0xFFFFFFFF);
  static Color get subtle =>
      dark ? const Color(0xFF1B2A44) : const Color(0xFFEDF0F7);
  static Color get selected =>
      dark ? const Color(0xFF233657) : const Color(0xFFE3E7F1);
  static Color get inverse =>
      dark ? const Color(0xFF2A3C5E) : const Color(0xFF1B2233);
  static Color get border =>
      dark ? const Color(0xFF24375A) : const Color(0xFFDEE2EC);
  static Color get borderStrong =>
      dark ? const Color(0xFF4A5F88) : const Color(0xFF8A93A6);
  static Color get text =>
      dark ? const Color(0xFFE7EDF8) : const Color(0xFF151B2B);
  static Color get textSecondary =>
      dark ? const Color(0xFFA5B3CC) : const Color(0xFF535D70);

  /// Netral terang memakai slate dingin (26 Nov 2026) supaya serasi dengan
  /// latar kebiruan dan kobalt; abu hangat lama terlihat kusam. Lolos AA,
  /// termasuk di atas [subtle].
  static Color get textPlaceholder =>
      dark ? const Color(0xFF8A99B6) : const Color(0xFF636D80);
  static Color get icon =>
      dark ? const Color(0xFFA5B3CC) : const Color(0xFF535D70);
  static Color get primary =>
      dark ? const Color(0xFF4A6BE0) : const Color(0xFF3D63DD);
  static Color get primaryHover =>
      dark ? const Color(0xFF5878E8) : const Color(0xFF3253C2);
  static Color get primaryPressed =>
      dark ? const Color(0xFF3F5ECF) : const Color(0xFF2A47A8);
  static Color get danger =>
      dark ? const Color(0xFFFF8A80) : const Color(0xFFB42318);
  static Color get dangerBg =>
      dark ? const Color(0xFF3A1E2A) : const Color(0xFFFEF3F2);
  static Color get warning =>
      dark ? const Color(0xFFF5B64A) : const Color(0xFFB54708);
  static Color get warningBg =>
      dark ? const Color(0xFF33291C) : const Color(0xFFFFF8EB);
  static Color get success =>
      dark ? const Color(0xFF5CC7AE) : const Color(0xFF317063);
  static Color get successBg =>
      dark ? const Color(0xFF13302F) : const Color(0xFFEEFAF7);
  static Color get accentSubtle =>
      dark ? const Color(0xFF1E2F55) : const Color(0xFFEEF2FD);
  static Color get accentDefault =>
      dark ? const Color(0xFF34508F) : const Color(0xFFBACAF7);
  /// Biru untuk teks dan tautan. Di mode gelap [primary] sengaja lebih
  /// dalam agar label putih di tombol lolos AA, jadi teks biru memakai ini.
  static Color get primaryText =>
      dark ? const Color(0xFF8CA6FF) : const Color(0xFF3D63DD);

  /// Blok biru merek untuk hero landing dan panel login. Teks putih di
  /// atasnya lolos AA di kedua mode (5,2:1 dan 9,6:1).
  static Color get brandBand =>
      dark ? const Color(0xFF1F3482) : const Color(0xFF3D63DD);

  /// Warna teks/ikon di atas isi [primary].
  static Color get onPrimary => const Color(0xFFFFFFFF);
  static Color get onPrimaryMuted =>
      dark ? const Color(0xFFDCE4FF) : const Color(0xFFE3E9FC);
  static Color get accentText =>
      dark ? const Color(0xFFA8BEFF) : const Color(0xFF2A47A8);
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
  static const _lightList = [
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
      bg: Color(0xFFEEF1F6),
      border: Color(0xFF7C8699),
      title: Color(0xFF151B2B),
      meta: Color(0xFF535D70),
    ),
  ];

  static const _darkList = [
    SchedulePalette(
      key: 'biru',
      label: 'Biru',
      bg: Color(0xFF1D2C55),
      border: Color(0xFF5B7FFF),
      title: Color(0xFFD8E3FF),
      meta: Color(0xFF3D5CC7),
    ),
    SchedulePalette(
      key: 'hijau',
      label: 'Hijau',
      bg: Color(0xFF17302B),
      border: Color(0xFF47B89F),
      title: Color(0xFFCFF5EC),
      meta: Color(0xFF2E7A69),
    ),
    SchedulePalette(
      key: 'ungu',
      label: 'Ungu',
      bg: Color(0xFF282046),
      border: Color(0xFF9C7CF2),
      title: Color(0xFFE5DCFF),
      meta: Color(0xFF5C42A8),
    ),
    SchedulePalette(
      key: 'merah-muda',
      label: 'Merah muda',
      bg: Color(0xFF381E2C),
      border: Color(0xFFE86B9C),
      title: Color(0xFFFCD9E7),
      meta: Color(0xFFA83364),
    ),
    SchedulePalette(
      key: 'abu',
      label: 'Abu',
      bg: Color(0xFF22324D),
      border: Color(0xFF8C95A8),
      title: Color(0xFFE3E7F0),
      meta: Color(0xFF525B6E),
    ),
  ];

  static List<SchedulePalette> get list => C.dark ? _darkList : _lightList;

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
  static const _raisedLight = [
    BoxShadow(color: Color(0x0F151B2B), blurRadius: 2, offset: Offset(0, 1)),
    BoxShadow(color: Color(0x14151B2B), blurRadius: 14, offset: Offset(0, 6)),
  ];

  /// Di navy, bayangan hitam tipis hilang; dibuat lebih pekat agar elevasi
  /// tetap terbaca.
  static const _raisedDark = [
    BoxShadow(color: Color(0x33050A14), blurRadius: 2, offset: Offset(0, 1)),
    BoxShadow(color: Color(0x52050A14), blurRadius: 18, offset: Offset(0, 8)),
  ];

  static List<BoxShadow> get raised => C.dark ? _raisedDark : _raisedLight;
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

  /// Judul besar memakai SemiBold di mode terang agar hierarki terbaca;
  /// di mode gelap tetap Medium karena teks terang di atas navy sudah
  /// tampak lebih tebal (kompensasi optik).
  static FontWeight get _strong => C.dark ? FontWeight.w500 : FontWeight.w600;

  static TextStyle get display => _b(40, _strong, 1.1, -1.2);
  static TextStyle get title => _b(30, _strong, 1.15, -.8);
  static TextStyle get heading => _b(20, _strong, 1.25, -.3);
  static TextStyle get section => _b(16, _strong, 1.3, -.16);
  static TextStyle get body => _b(15, FontWeight.w400, 1.45);
  static TextStyle get bodyStrong => _b(15, FontWeight.w500, 1.4);
  static TextStyle get small => _b(
    13,
    FontWeight.w400,
    1.4,
  ).copyWith(color: C.textSecondary);
  static TextStyle get smallStrong => _b(13, FontWeight.w500, 1.4);
}

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    brightness: C.dark ? Brightness.dark : Brightness.light,
    fontFamily: 'InstrumentSans',
    colorScheme: ColorScheme.fromSeed(
      seedColor: C.primary,
      brightness: C.dark ? Brightness.dark : Brightness.light,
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
