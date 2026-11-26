import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';

/// Logo vektor sesuai jenis layanan Google Workspace (Docs, Sheets, Slides, Forms, Keep).
class GoogleFileLogo extends StatelessWidget {
  const GoogleFileLogo({
    super.key,
    required this.type,
    this.size = 28,
  });

  final String type;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(
      key: ValueKey('google-logo-$type'),
      painter: _GoogleLogoPainter(type),
    ),
  );
}

class _GoogleLogoPainter extends CustomPainter {
  _GoogleLogoPainter(this.type);
  final String type;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final left = w * .12;
    final right = w * .88;
    final top = h * .06;
    final bottom = h * .94;
    final fold = (right - left) * .28;
    final r = Radius.circular(w * .08);

    final (baseColor, foldColor) = switch (type) {
      'sheet' => (const Color(0xFF0F9D58), const Color(0xFF0B7A43)),
      'slide' => (const Color(0xFFF4B400), const Color(0xFFD68900)),
      'form' => (const Color(0xFF7248B9), const Color(0xFF512DA8)),
      'keep' || 'note' => (const Color(0xFFFBBC04), const Color(0xFFE09100)),
      _ => (const Color(0xFF4285F4), const Color(0xFF1967D2)),
    };

    if (type == 'keep' || type == 'note') {
      final cardRect = RRect.fromRectAndRadius(
        Rect.fromLTRB(left, top, right, bottom),
        Radius.circular(w * .14),
      );
      canvas.drawRRect(cardRect, Paint()..color = baseColor);

      // Aksentuasi lipatan kanan atas untuk ciri Google Keep.
      final corner = Path()
        ..moveTo(right - fold, top)
        ..lineTo(right, top + fold)
        ..lineTo(right - fold, top + fold)
        ..close();
      canvas.drawPath(corner, Paint()..color = foldColor);

      // Ikon bohlam putih di tengah.
      final cx = w * .5;
      final bulbR = w * .155;
      final bulbCy = h * .44;
      canvas.drawCircle(
        Offset(cx, bulbCy),
        bulbR,
        Paint()..color = Colors.white,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(cx, h * .60),
            width: w * .18,
            height: h * .11,
          ),
          Radius.circular(w * .03),
        ),
        Paint()..color = Colors.white,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(cx, h * .71),
            width: w * .14,
            height: h * .05,
          ),
          Radius.circular(w * .02),
        ),
        Paint()..color = Colors.white,
      );
      return;
    }

    // Bentuk lembar dokumen dengan sudut kanan atas terlipat.
    final sheetPath = Path()
      ..moveTo(left + r.x, top)
      ..lineTo(right - fold, top)
      ..lineTo(right, top + fold)
      ..lineTo(right, bottom - r.y)
      ..quadraticBezierTo(right, bottom, right - r.x, bottom)
      ..lineTo(left + r.x, bottom)
      ..quadraticBezierTo(left, bottom, left, bottom - r.y)
      ..lineTo(left, top + r.y)
      ..quadraticBezierTo(left, top, left + r.x, top)
      ..close();
    canvas.drawPath(sheetPath, Paint()..color = baseColor);

    final foldPath = Path()
      ..moveTo(right - fold, top)
      ..lineTo(right, top + fold)
      ..lineTo(right - fold, top + fold)
      ..close();
    canvas.drawPath(foldPath, Paint()..color = foldColor);

    final whitePaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = (w * .065).clamp(1.2, 3.0)
      ..strokeCap = StrokeCap.round;

    switch (type) {
      case 'sheet':
        final boxLeft = left + w * .14;
        final boxRight = right - w * .14;
        final boxTop = h * .42;
        final boxBottom = h * .76;
        final gridPaint = Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = (w * .055).clamp(1.0, 2.5);
        canvas.drawRect(
          Rect.fromLTRB(boxLeft, boxTop, boxRight, boxBottom),
          gridPaint,
        );
        final midX = (boxLeft + boxRight) * .45;
        final row1 = boxTop + (boxBottom - boxTop) / 3;
        final row2 = boxTop + (boxBottom - boxTop) * 2 / 3;
        canvas.drawLine(Offset(midX, boxTop), Offset(midX, boxBottom), gridPaint);
        canvas.drawLine(Offset(boxLeft, row1), Offset(boxRight, row1), gridPaint);
        canvas.drawLine(Offset(boxLeft, row2), Offset(boxRight, row2), gridPaint);
      case 'slide':
        final frameRect = RRect.fromRectAndRadius(
          Rect.fromLTRB(left + w * .14, h * .44, right - w * .14, h * .74),
          Radius.circular(w * .04),
        );
        canvas.drawRRect(
          frameRect,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = (w * .065).clamp(1.2, 2.8),
        );
        canvas.drawRect(
          Rect.fromLTRB(left + w * .22, h * .53, right - w * .22, h * .65),
          Paint()..color = Colors.white.withValues(alpha: .85),
        );
      case 'form':
        final dotPaint = Paint()..color = Colors.white;
        for (final y in [h * .46, h * .58, h * .70]) {
          canvas.drawCircle(
            Offset(left + w * .16, y),
            (w * .038).clamp(1.0, 2.2),
            dotPaint,
          );
          canvas.drawLine(
            Offset(left + w * .27, y),
            Offset(right - w * .14, y),
            whitePaint,
          );
        }
      default:
        // Google Docs: 3 baris teks putih.
        canvas.drawLine(
          Offset(left + w * .14, h * .46),
          Offset(right - w * .14, h * .46),
          whitePaint,
        );
        canvas.drawLine(
          Offset(left + w * .14, h * .58),
          Offset(right - w * .14, h * .58),
          whitePaint,
        );
        canvas.drawLine(
          Offset(left + w * .14, h * .70),
          Offset(right - w * .28, h * .70),
          whitePaint,
        );
    }
  }

  @override
  bool shouldRepaint(_GoogleLogoPainter old) => old.type != type;
}

final _formPublicPattern = RegExp(
  r'docs\.google\.com\/forms\/d\/e\/([a-zA-Z0-9_-]+)',
);
final _formEditPattern = RegExp(
  r'docs\.google\.com\/forms\/d\/([a-zA-Z0-9_-]+)',
);

/// Google Forms dan Google Keep/Notes disembunyikan sementara (permintaan Anggra, 26 Nov 2026).
/// Ubah ke `true` untuk menampilkannya lagi di menu buat, tautkan, dan daftar file.
const kShowFormsAndNotes = false;

/// `true` bila jenis file ini sedang disembunyikan dari UI Files.
bool isHiddenFileType(String type) =>
    !kShowFormsAndNotes && (type == 'form' || type == 'note' || type == 'keep');

/// `true` bila link menunjuk Google Forms atau Google Keep.
bool isFormOrKeepUrl(String rawUrl) {
  final uri = Uri.tryParse(rawUrl.trim());
  if (uri == null) return false;
  final host = uri.host.toLowerCase();
  return host == 'forms.gle' ||
      host == 'keep.google.com' ||
      (host == 'docs.google.com' &&
          (uri.path.startsWith('/forms/') || uri.path == '/forms'));
}

/// Mengenali link Google Forms dan Google Keep untuk disimpan sebagai file workspace lokal.
/// Mengembalikan `null` bila link adalah Docs/Sheets/Slides standar yang ditangani backend.
GoogleFile? parseExtraGoogleWorkspaceUrl(
  String rawUrl, {
  String? fallbackTitle,
  String? idSeed,
}) {
  final trimmed = rawUrl.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
    return null;
  }
  final host = uri.host.toLowerCase();
  final cleanTitle = fallbackTitle?.trim() ?? '';

  if (host == 'docs.google.com' &&
      (uri.path.startsWith('/forms/') || uri.path == '/forms')) {
    final pubMatch = _formPublicPattern.firstMatch(trimmed);
    if (pubMatch != null) {
      final formId = pubMatch.group(1)!;
      final preview =
          'https://docs.google.com/forms/d/e/$formId/viewform?embedded=true';
      return GoogleFile(
        id: idSeed ?? 'local-form-${formId.hashCode.abs()}',
        title: cleanTitle.isNotEmpty ? cleanTitle : 'Google Forms',
        type: 'form',
        webViewUrl: trimmed,
        embedUrl: '',
        previewUrl: preview,
        isLocal: true,
      );
    }
    final editMatch = _formEditPattern.firstMatch(trimmed);
    if (editMatch != null) {
      final formId = editMatch.group(1)!;
      final viewEmbedded =
          'https://docs.google.com/forms/d/$formId/viewform?embedded=true';
      final isViewPath = uri.path.contains('/viewform');
      return GoogleFile(
        id: idSeed ?? 'local-form-$formId',
        title: cleanTitle.isNotEmpty ? cleanTitle : 'Google Forms',
        type: 'form',
        webViewUrl: trimmed,
        embedUrl: isViewPath ? '' : 'https://docs.google.com/forms/d/$formId/edit',
        previewUrl: viewEmbedded,
        isLocal: true,
      );
    }
    return GoogleFile(
      id: idSeed ?? 'local-form-${trimmed.hashCode.abs()}',
      title: cleanTitle.isNotEmpty ? cleanTitle : 'Google Forms',
      type: 'form',
      webViewUrl: trimmed,
      embedUrl: '',
      previewUrl: trimmed.contains('viewform')
          ? trimmed.replaceAll(RegExp(r'\?.*$'), '?embedded=true')
          : '',
      isLocal: true,
    );
  }

  if (host == 'forms.gle') {
    final slug = uri.pathSegments.where((s) => s.isNotEmpty).join('-');
    return GoogleFile(
      id: idSeed ??
          'local-form-${slug.isNotEmpty ? slug : trimmed.hashCode.abs()}',
      title: cleanTitle.isNotEmpty ? cleanTitle : 'Google Forms',
      type: 'form',
      webViewUrl: trimmed,
      embedUrl: '',
      previewUrl: '',
      isLocal: true,
    );
  }

  if (host == 'keep.google.com') {
    final frag = uri.fragment.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    return GoogleFile(
      id: idSeed ??
          'local-keep-${frag.isNotEmpty ? frag : trimmed.hashCode.abs()}',
      title: cleanTitle.isNotEmpty ? cleanTitle : 'Google Keep',
      type: 'keep',
      webViewUrl: trimmed,
      embedUrl: '',
      previewUrl: '',
      isLocal: true,
    );
  }

  return null;
}

/// Mengurutkan file agar item yang disematkan selalu berada di atas.
List<GoogleFile> sortWorkspaceFiles(
  List<GoogleFile> files,
  Set<String> pinnedIds,
) {
  if (files.isEmpty || pinnedIds.isEmpty) return List<GoogleFile>.of(files);
  final pinned = <GoogleFile>[];
  final others = <GoogleFile>[];
  for (final f in files) {
    if (pinnedIds.contains(f.id)) {
      pinned.add(f);
    } else {
      others.add(f);
    }
  }
  return [...pinned, ...others];
}
