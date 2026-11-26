import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import '../core/web_media.dart';
import 'ui.dart';

/// Dialog pemotongan foto interaktif (geser dan zoom) sebelum diunggah ke profil / grup.
Future<String?> showImageCropDialog(
  BuildContext context, {
  required PickedRawImage image,
  bool circular = true,
  int outputSize = 256,
  double quality = 0.84,
}) => showCooraDialog<String>(
  context,
  title: tr('Sesuaikan foto', 'Crop photo'),
  width: 420,
  builder: (_) => _ImageCropBody(
    image: image,
    circular: circular,
    outputSize: outputSize,
    quality: quality,
  ),
);

class _ImageCropBody extends StatefulWidget {
  const _ImageCropBody({
    required this.image,
    required this.circular,
    required this.outputSize,
    required this.quality,
  });

  final PickedRawImage image;
  final bool circular;
  final int outputSize;
  final double quality;

  @override
  State<_ImageCropBody> createState() => _ImageCropBodyState();
}

class _ImageCropBodyState extends State<_ImageCropBody> {
  static const _viewport = 280.0;
  double _scale = 1.0;
  double _startScale = 1.0;
  double _offsetX = 0.0;
  double _offsetY = 0.0;
  bool _saving = false;

  void _clampOffsets() {
    final minSide = math.min(widget.image.width, widget.image.height).toDouble();
    if (minSide <= 0) return;
    final effScale = (_viewport / minSide) * _scale;
    final dispW = widget.image.width * effScale;
    final dispH = widget.image.height * effScale;
    final maxX = math.max(0.0, (dispW - _viewport) / 2);
    final maxY = math.max(0.0, (dispH - _viewport) / 2);
    _offsetX = _offsetX.clamp(-maxX, maxX);
    _offsetY = _offsetY.clamp(-maxY, maxY);
  }

  Future<void> _confirm() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final rect = computeSquareCropRect(
        imageWidth: widget.image.width,
        imageHeight: widget.image.height,
        viewportSize: _viewport,
        scale: _scale,
        offsetX: _offsetX,
        offsetY: _offsetY,
      );
      final out = await cropImageDataUrl(
        widget.image.dataUrl,
        cropX: rect.x,
        cropY: rect.y,
        cropSize: rect.size,
        outputSize: widget.outputSize,
        quality: widget.quality,
      );
      if (mounted) Navigator.of(context).pop(out);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        toast(context, errorText(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final minSide = math.min(widget.image.width, widget.image.height).toDouble();
    final effScale = minSide <= 0 ? 1.0 : (_viewport / minSide) * _scale;
    final dispW = widget.image.width * effScale;
    final dispH = widget.image.height * effScale;
    final imgLeft = (_viewport - dispW) / 2 + _offsetX;
    final imgTop = (_viewport - dispH) / 2 + _offsetY;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr(
            'Geser untuk memposisikan foto dan atur zoom sebelum disimpan.',
            'Drag to reposition and adjust zoom before saving.',
          ),
          style: T.small,
        ),
        const SizedBox(height: S.s3),
        Center(
          child: SizedBox(
            width: _viewport,
            height: _viewport,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(S.rMd),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onScaleStart: (_) => _startScale = _scale,
                onScaleUpdate: (d) {
                  setState(() {
                    if (d.scale != 1.0) {
                      _scale = (_startScale * d.scale).clamp(1.0, 3.0);
                    }
                    _offsetX += d.focalPointDelta.dx;
                    _offsetY += d.focalPointDelta.dy;
                    _clampOffsets();
                  });
                },
                child: MouseRegion(
                  cursor: SystemMouseCursors.grab,
                  child: ColoredBox(
                    color: Colors.black,
                    child: Stack(
                      clipBehavior: Clip.hardEdge,
                      children: [
                        Positioned(
                          left: imgLeft,
                          top: imgTop,
                          width: dispW,
                          height: dispH,
                          child: Image.memory(
                            widget.image.bytes,
                            fit: BoxFit.fill,
                            gaplessPlayback: true,
                          ),
                        ),
                        IgnorePointer(
                          child: CustomPaint(
                            size: const Size(_viewport, _viewport),
                            painter: _CropGuidePainter(circular: widget.circular),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: S.s3),
        Row(
          children: [
            IconBtn(
              Icons.zoom_out_rounded,
              label: tr('Perkecil', 'Zoom out'),
              onTap: () => setState(() {
                _scale = (_scale - 0.2).clamp(1.0, 3.0);
                _clampOffsets();
              }),
            ),
            Expanded(
              child: Slider(
                value: _scale,
                min: 1.0,
                max: 3.0,
                onChanged: (v) => setState(() {
                  _scale = v;
                  _clampOffsets();
                }),
              ),
            ),
            IconBtn(
              Icons.zoom_in_rounded,
              label: tr('Perbesar', 'Zoom in'),
              onTap: () => setState(() {
                _scale = (_scale + 0.2).clamp(1.0, 3.0);
                _clampOffsets();
              }),
            ),
            TextLink(
              tr('Reset', 'Reset'),
              onTap: () => setState(() {
                _scale = 1.0;
                _offsetX = 0;
                _offsetY = 0;
              }),
            ),
          ],
        ),
        const SizedBox(height: S.s4),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Btn(
              tr('Batal', 'Cancel'),
              onPressed: _saving ? null : () => Navigator.of(context).pop(),
            ),
            const SizedBox(width: S.s2),
            Btn(
              tr('Pakai foto', 'Save photo'),
              kind: BtnKind.primary,
              icon: Icons.check_rounded,
              busy: _saving,
              onPressed: _confirm,
            ),
          ],
        ),
      ],
    );
  }
}

class _CropGuidePainter extends CustomPainter {
  const _CropGuidePainter({required this.circular});
  final bool circular;

  @override
  void paint(Canvas canvas, Size size) {
    final full = Offset.zero & size;
    final hole = Path();
    if (circular) {
      hole.addOval(Rect.fromCircle(
        center: Offset(size.width / 2, size.height / 2),
        radius: size.width / 2 - 2,
      ));
    } else {
      hole.addRRect(
        RRect.fromRectAndRadius(full.deflate(2), const Radius.circular(S.rMd)),
      );
    }
    final mask = Path.combine(
      PathOperation.difference,
      Path()..addRect(full),
      hole,
    );
    canvas.drawPath(
      mask,
      Paint()..color = const Color(0x88000000),
    );
    canvas.drawPath(
      hole,
      Paint()
        ..color = const Color(0xCCFFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant _CropGuidePainter oldDelegate) =>
      oldDelegate.circular != circular;
}
