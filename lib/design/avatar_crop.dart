import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show GestureBinding, PointerScrollEvent;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart' hide Text;

import 'dialog.dart';
import 'form_factor.dart';
import 'i18n.dart';
import 'skin.dart';
import 'text_i18n.dart';
import 'tokens.dart';

/// 圆形只用于预览。存储仍是方形 PNG，头像控件按各自尺寸裁圆。
Future<Uint8List?> cropAvatar(BuildContext context, ui.Image source) async {
  final selection = await OndraDialog.show<Rect>(
    context,
    _AvatarCrop(image: source),
  );
  if (selection == null) return null;

  const side = 512;
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    source,
    selection,
    Rect.fromLTWH(0, 0, side.toDouble(), side.toDouble()),
    Paint()..filterQuality = FilterQuality.medium,
  );
  final picture = recorder.endRecording();
  try {
    final avatar = await picture.toImage(side, side);
    try {
      final data = await avatar.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw const FormatException('PNG encoding failed');
      return Uint8List.sublistView(data);
    } finally {
      avatar.dispose();
    }
  } finally {
    picture.dispose();
  }
}

class _AvatarCrop extends StatefulWidget {
  const _AvatarCrop({required this.image});
  final ui.Image image;

  @override
  State<_AvatarCrop> createState() => _AvatarCropState();
}

class _AvatarCropState extends State<_AvatarCrop> {
  static const _maxZoom = 4.0;
  // 手机路由退出动画可能晚于编码或取消，预览保留自己的图像句柄。
  late final ui.Image _preview = widget.image.clone();
  // 桌面弹层与背后的资料卡共用 Overlay。每次打开都接管键盘焦点。
  final _focus = FocusNode()..requestFocus();
  late final _size = Size(
    widget.image.width.toDouble(),
    widget.image.height.toDouble(),
  );
  late final _initial = Rect.fromCenter(
    center: _size.center(Offset.zero),
    width: _size.shortestSide,
    height: _size.shortestSide,
  );
  late Rect _crop = _initial;
  double get _zoom => (_initial.width / _crop.width).clamp(1.0, _maxZoom);

  @override
  void dispose() {
    _preview.dispose();
    _focus.dispose();
    super.dispose();
  }

  // 只记录原图坐标。改变窗口大小或缩放时，不会重置已经选好的位置。
  void _move(Offset center, double side) {
    final radius = side / 2;
    final next = Rect.fromLTWH(
      (center.dx - radius).clamp(0.0, _size.width - side),
      (center.dy - radius).clamp(0.0, _size.height - side),
      side,
      side,
    );
    if (next != _crop) setState(() => _crop = next);
  }

  void _zoomTo(double zoom, [Offset anchor = Offset.zero]) {
    final side = _initial.width / zoom.clamp(1.0, _maxZoom);
    _move(_crop.center + anchor * (_crop.width - side), side);
  }

  Widget _viewfinder(BuildContext context, BoxConstraints bounds) {
    final size = bounds.biggest;
    final diameter = size.shortestSide - 20;
    final center = size.center(Offset.zero);
    return MouseRegion(
      cursor: SystemMouseCursors.move,
      child: Listener(
        onPointerSignal: (event) {
          if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
          GestureBinding.instance.pointerSignalResolver.register(event, (_) {
            // 让光标指向的那一小块尽量停在原处。
            final anchor = (event.localPosition - center) / diameter;
            final delta = event.scrollDelta.dy.clamp(-240.0, 240.0);
            _zoomTo(_zoom * math.exp(-delta / 600), anchor);
          });
        },
        child: GestureDetector(
          key: const ValueKey('avatar-viewfinder'),
          behavior: HitTestBehavior.opaque,
          onPanUpdate: (details) => _move(
            _crop.center - details.delta * (_crop.width / diameter),
            _crop.width,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: ColoredBox(
              color: OndraSkin.of(context).rail,
              child: CustomPaint(
                painter: _CropPainter(_preview, _crop, diameter),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final extraTextHeight = MediaQuery.textScalerOf(context).scale(64) - 64;
    final height = ondraIsAndroid
        ? (MediaQuery.sizeOf(context).shortestSide - 72).clamp(160.0, 300.0)
        : (MediaQuery.sizeOf(context).height - 320 - extraTextHeight).clamp(
            180.0,
            340.0,
          );
    ButtonStyle actionStyle({required bool primary}) => TextButton.styleFrom(
      textStyle: ondraText(12.5, weight: 500, height: 1.44),
      backgroundColor: primary ? s.inverse : null,
      foregroundColor: primary ? s.surface : s.ink80,
      side: primary ? null : BorderSide(color: s.line),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      minimumSize: Size(60, ondraIsAndroid ? 48 : 32),
      visualDensity: VisualDensity.standard,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            OndraDialog.close(context),
      },
      child: FocusScope(
        child: OndraDialog(
          title: '调整头像',
          body: ondraIsAndroid
              ? '拖动图片调整位置，用滑杆缩放。'
              : '拖动图片调整位置，用滚轮或滑杆缩放。',
          width: 418,
          content: Column(
            children: [
              SizedBox(
                width: double.infinity,
                height: height,
                child: LayoutBuilder(builder: _viewfinder),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  IconButton(
                    tooltip: t('缩小'),
                    icon: const Icon(Icons.remove_rounded, size: 18),
                    onPressed: _zoom <= 1 ? null : () => _zoomTo(_zoom - .25),
                  ),
                  Expanded(
                    child: Slider(
                      value: _zoom,
                      min: 1,
                      max: _maxZoom,
                      activeColor: s.ink,
                      inactiveColor: s.line,
                      semanticFormatterCallback: (value) =>
                          '${(value * 100).round()}%',
                      onChanged: _zoomTo,
                    ),
                  ),
                  IconButton(
                    tooltip: t('放大'),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    onPressed: _zoom >= _maxZoom
                        ? null
                        : () => _zoomTo(_zoom + .25),
                  ),
                  TextButton(
                    onPressed: _crop == _initial
                        ? null
                        : () => setState(() => _crop = _initial),
                    style: TextButton.styleFrom(foregroundColor: s.ink80),
                    child: const Text('重置'),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            OutlinedButton(
              onPressed: () => OndraDialog.close(context),
              style: actionStyle(primary: false),
              child: const Text('取消'),
            ),
            FilledButton(
              focusNode: _focus,
              onPressed: () => OndraDialog.close(context, _crop),
              style: actionStyle(primary: true),
              child: const Text('确定'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CropPainter extends CustomPainter {
  const _CropPainter(this.image, this.crop, this.diameter);
  final ui.Image image;
  final Rect crop;
  final double diameter;

  @override
  void paint(Canvas canvas, Size size) {
    final aperture = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: diameter / 2,
    );
    final scale = diameter / crop.width;
    final full = Size(image.width.toDouble(), image.height.toDouble());
    canvas.drawImageRect(
      image,
      Offset.zero & full,
      (aperture.topLeft - crop.topLeft * scale) & (full * scale),
      Paint()..filterQuality = FilterQuality.medium,
    );
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addOval(aperture),
      Paint()..color = Colors.black.withValues(alpha: .52),
    );
    canvas.drawOval(
      aperture,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(_CropPainter old) =>
      old.crop != crop || old.image != image || old.diameter != diameter;
}
