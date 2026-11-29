import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/models.dart';
import 'file_widgets.dart';

const _allowedGoogleEmbedHosts = <String>{
  'docs.google.com',
  'drive.google.com',
};

final _googleFileIdRe = RegExp(r'^[A-Za-z0-9_-]{25,128}$');
final _allSameCharRe = RegExp(r'^(.)\1+$');
final _digitsOnlyRe = RegExp(r'^\d+$');
final _lowerOnlyRe = RegExp(r'^[a-z]+$');
final _upperOnlyRe = RegExp(r'^[A-Z]+$');
final _urlSchemePrefixRe = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:');

String? _extractGoogleFileIdFromUri(Uri uri) {
  final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segs.length >= 3 &&
      segs[1] == 'd' &&
      (segs[0] == 'document' ||
          segs[0] == 'spreadsheets' ||
          segs[0] == 'presentation' ||
          segs[0] == 'file')) {
    return segs[2];
  }
  if (segs.length == 1 && segs[0] == 'open') {
    final qId = uri.queryParameters['id']?.trim() ?? '';
    return qId.isEmpty ? null : qId;
  }
  return null;
}

/// Memvalidasi input tautan atau ID file Google Drive/Docs sebelum dikirim ke API.
String? validateGoogleFileRefInput(
  String raw, {
  bool allowFormsAndKeep = false,
}) {
  final clean = raw.trim();
  if (clean.isEmpty) {
    return tr(
      'Masukkan tautan atau ID file Google.',
      'Enter a Google file link or ID.',
    );
  }

  final invalidMsg = tr(
    'ID atau tautan Google Drive tidak valid. Tempel tautan lengkap dari Google Docs, Sheets, Slides, atau Drive.',
    'Invalid Google Drive link or ID. Paste a full link from Google Docs, Sheets, Slides, or Drive.',
  );

  if (!allowFormsAndKeep &&
      (isFormOrKeepUrl(clean) ||
          (!_urlSchemePrefixRe.hasMatch(clean) &&
              isFormOrKeepUrl('https://$clean')))) {
    return tr(
      'Google Forms dan Keep belum didukung. Tautkan Docs, Sheets, atau Slides.',
      'Google Forms and Keep are not supported yet. Link Docs, Sheets, or Slides.',
    );
  }

  final looksLikeUrl =
      clean.contains('://') ||
      clean.contains('.') ||
      clean.contains('/') ||
      _urlSchemePrefixRe.hasMatch(clean);

  late final String fileId;
  if (looksLikeUrl) {
    final hasScheme = _urlSchemePrefixRe.hasMatch(clean);
    final uri = Uri.tryParse(hasScheme ? clean : 'https://$clean');
    if (uri == null ||
        uri.scheme.toLowerCase() != 'https' ||
        uri.userInfo.isNotEmpty) {
      return invalidMsg;
    }
    final host = uri.host.toLowerCase();
    if (allowFormsAndKeep && isFormOrKeepUrl(uri.toString())) {
      final hasNonEmptyPath =
          uri.pathSegments.any((s) => s.isNotEmpty) || uri.fragment.isNotEmpty;
      return hasNonEmptyPath ? null : invalidMsg;
    }
    if (!_allowedGoogleEmbedHosts.contains(host)) {
      return invalidMsg;
    }
    final extracted = _extractGoogleFileIdFromUri(uri);
    if (extracted == null) return invalidMsg;
    fileId = extracted;
  } else {
    fileId = clean;
  }

  if (!_googleFileIdRe.hasMatch(fileId) ||
      _allSameCharRe.hasMatch(fileId) ||
      _digitsOnlyRe.hasMatch(fileId) ||
      _lowerOnlyRe.hasMatch(fileId) ||
      _upperOnlyRe.hasMatch(fileId)) {
    return invalidMsg;
  }
  return null;
}

/// Memvalidasi URL embed iframe file agar hanya memuat domain Google tepercaya via HTTPS.
bool isAllowedGoogleEmbedUrl(String rawUrl) {
  final clean = rawUrl.trim();
  if (clean.isEmpty) return false;
  final uri = Uri.tryParse(clean);
  if (uri == null || !uri.hasScheme || !uri.hasAuthority) return false;
  if (uri.scheme.toLowerCase() != 'https') return false;
  return _allowedGoogleEmbedHosts.contains(uri.host.toLowerCase());
}

/// Mengembalikan id workspace bila [location] menunjuk ke tab `/w/:id/files`.
String? activeFilesWorkspaceId(String location) {
  final uri = Uri.tryParse(location);
  if (uri == null) return null;
  final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segs.length == 3 &&
      segs[0] == 'w' &&
      (segs[2] == 'files' || segs[2] == 'file')) {
    return segs[1];
  }
  return null;
}

/// Kunci unik slot embed per file dan mode (`edit` atau `preview`).
String fileEmbedSlotKey(GoogleFile file, {required bool preview}) {
  final usePreview = preview || file.embedUrl.isEmpty || file.type == 'form';
  return '${file.id}:${usePreview ? 'preview' : 'edit'}';
}

final _formPublicUrlRe = RegExp(
  r'docs\.google\.com/forms/d/e/([a-zA-Z0-9_-]+)',
);
final _formEditUrlRe = RegExp(
  r'docs\.google\.com/forms/d/([a-zA-Z0-9_-]+)',
);

/// Mengubah URL Google Forms menjadi `/viewform?embedded=true` agar aman disematkan di iframe.
String normalizeGoogleFormPreviewUrl(String raw) {
  final clean = raw.trim();
  if (clean.isEmpty) return '';
  final uri = Uri.tryParse(clean);
  if (uri == null || uri.host.toLowerCase() != 'docs.google.com') return '';
  if (!uri.path.startsWith('/forms/')) return '';
  final pubMatch = _formPublicUrlRe.firstMatch(clean);
  if (pubMatch != null) {
    return 'https://docs.google.com/forms/d/e/${pubMatch.group(1)}/viewform?embedded=true';
  }
  final editMatch = _formEditUrlRe.firstMatch(clean);
  if (editMatch != null) {
    return 'https://docs.google.com/forms/d/${editMatch.group(1)}/viewform?embedded=true';
  }
  if (uri.path.contains('/viewform')) {
    final params = Map<String, String>.from(uri.queryParameters);
    params['embedded'] = 'true';
    return uri.replace(scheme: 'https', queryParameters: params).toString();
  }
  return '';
}

/// URL iframe yang dipakai untuk [file] sesuai mode [preview].
String fileEmbedUrl(GoogleFile file, {required bool preview}) {
  if (file.type == 'form') {
    if (file.previewUrl.isNotEmpty) {
      final norm = normalizeGoogleFormPreviewUrl(file.previewUrl);
      return norm.isNotEmpty ? norm : file.previewUrl;
    }
    final fromEmbed = normalizeGoogleFormPreviewUrl(file.embedUrl);
    if (fromEmbed.isNotEmpty) return fromEmbed;
    final fromWeb = normalizeGoogleFormPreviewUrl(file.webViewUrl);
    if (fromWeb.isNotEmpty) return fromWeb;
    return file.embedUrl;
  }
  return (preview || file.embedUrl.isEmpty) ? file.previewUrl : file.embedUrl;
}

/// Metadata satu slot `<iframe>` yang dipertahankan tetap hidup.
class FileEmbedSlot {
  const FileEmbedSlot({
    required this.key,
    required this.file,
    required this.url,
  });

  final String key;
  final GoogleFile file;
  final String url;
}

/// Menyimpan slot embed dalam urutan penyisipan stabil agar DOM `<iframe>`
/// tidak dihancurkan atau berpindah indeks saat berganti file atau mode.
class FileEmbedStore {
  final Map<String, FileEmbedSlot> _slots = <String, FileEmbedSlot>{};

  Iterable<FileEmbedSlot> get slots => _slots.values;

  bool get isEmpty => _slots.isEmpty;

  String open(GoogleFile file, {required bool preview}) {
    final key = fileEmbedSlotKey(file, preview: preview);
    final url = fileEmbedUrl(file, preview: preview);
    _slots[key] = FileEmbedSlot(key: key, file: file, url: url);
    return key;
  }

  void removeFile(String fileId) {
    _slots.removeWhere((_, s) => s.file.id == fileId);
  }

  void syncFiles(List<GoogleFile> files) {
    final byId = {for (final f in files) f.id: f};
    _slots.removeWhere((_, s) => !byId.containsKey(s.file.id));
    for (final k in _slots.keys.toList()) {
      final updated = byId[_slots[k]!.file.id]!;
      final isPreview = k.endsWith(':preview');
      _slots[k] = FileEmbedSlot(
        key: k,
        file: updated,
        url: fileEmbedUrl(updated, preview: isPreview),
      );
    }
  }
}

/// Menjaga daftar workspace tab File yang tetap hidup dengan urutan stabil dan batas LRU.
class KeepAliveWorkspaceStore extends ChangeNotifier {
  KeepAliveWorkspaceStore({this.maxWorkspaces = 6});

  final int maxWorkspaces;
  final List<String> _ids = <String>[];
  final List<String> _recency = <String>[];

  List<String> get ids => List.unmodifiable(_ids);

  void touch(String workspaceId) {
    final prevLen = _ids.length;
    final existed = _ids.contains(workspaceId);
    _recency.remove(workspaceId);
    _recency.add(workspaceId);
    if (!existed) {
      _ids.add(workspaceId);
    }
    var evicted = false;
    while (_ids.length > maxWorkspaces && _recency.isNotEmpty) {
      _ids.remove(_recency.removeAt(0));
      evicted = true;
    }
    if (!existed || evicted || _ids.length != prevLen) {
      notifyListeners();
    }
  }

  void clear() {
    if (_ids.isEmpty && _recency.isEmpty) return;
    _ids.clear();
    _recency.clear();
    notifyListeners();
  }
}

/// Merender seluruh slot embed dalam [Stack] + [Offstage] agar slot nonaktif tidak di-dispose.
class FileEmbedKeepAliveStack extends StatelessWidget {
  const FileEmbedKeepAliveStack({
    super.key,
    required this.slots,
    required this.activeKey,
    required this.itemBuilder,
  });

  final List<FileEmbedSlot> slots;
  final String? activeKey;
  final Widget Function(BuildContext context, FileEmbedSlot slot) itemBuilder;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      for (final slot in slots)
        Offstage(
          key: ValueKey('embed-slot-${slot.key}'),
          offstage: slot.key != activeKey,
          child: TickerMode(
            enabled: slot.key == activeKey,
            child: itemBuilder(context, slot),
          ),
        ),
    ],
  );
}
