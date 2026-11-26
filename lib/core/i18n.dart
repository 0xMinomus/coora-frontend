/// Bahasa antarmuka aktif (`id` untuk Bahasa Indonesia, `en` untuk English).
abstract final class L10n {
  static String lang = 'en';
  static bool get isEn => lang == 'en';
}

/// Pilih teks sesuai bahasa aktif.
String tr(String id, String en) => L10n.isEn ? en : id;
