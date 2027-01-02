import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart' hide Text;

import '../../../../../design/skin.dart';
import '../../../../../design/text_i18n.dart';
import '../../../../../design/tokens.dart';
import '../../ondra-chat/ui/relationship_reading.dart';
import 'status_types.dart';

/// 六个顶点按左上、左中、左下、右下、右中、右上排列。
/// 没有读数时只显示维度和刻度，不画代表某种情绪的面积。
///
/// 读的是 [EmotionReading] 里已有的六个轴，和下面那排 `_Axis` 是同一次读数——
/// 图只负责把它们收成一个形状，读数本身仍以 `_Axis` 的原值为准，
/// 轴名也沿用 `_Axis` 的那一套（支配、唤醒…），避免同一读数两种叫法。
class DesktopEmotionChart extends StatelessWidget {
  const DesktopEmotionChart({super.key, required this.reading});

  final EmotionReading? reading;

  @override
  Widget build(BuildContext context) {
    final s = OndraSkin.of(context);
    final e = reading;
    // 轴名直接沿用下面那排 `_Axis` 的原读数轴名（支配、唤醒…），不另起一套：
    // 同一份读数不该在同一屏上出现两种叫法。
    const labels = ['心情', '精力', '紧张', '支配', '唤醒', '愉悦'];
    final values = e == null
        ? null
        : [
            e.mood,
            e.energy / 100,
            e.tension,
            e.dominance,
            e.arousal,
            e.pleasure,
          ].map((v) => v.clamp(0.0, 1.0)).toList(growable: false);

    Widget label(int i) {
      return Expanded(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                labels[i],
                style: ondraText(11.5, color: s.ink60, height: 1.2),
              ),
              if (values != null)
                Text(
                  RelationshipReading.percent(values[i]),
                  style: ondraText(12.5, weight: 500, color: s.ink, height: 1.3)
                      .copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
            ],
          ),
        ),
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: LayoutBuilder(
          builder: (context, box) {
            final height = (box.maxWidth * .46).clamp(102.0, 144.0);
            return SizedBox(
              height: height,
              child: Row(
                children: [
                  Expanded(
                    child: Column(children: [label(0), label(1), label(2)]),
                  ),
                  SizedBox(
                    width: box.maxWidth * .49,
                    height: height,
                    child: CustomPaint(
                      painter: _EmotionPlot(values: values, skin: s),
                    ),
                  ),
                  Expanded(
                    child: Column(children: [label(5), label(4), label(3)]),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _EmotionPlot extends CustomPainter {
  const _EmotionPlot({required this.values, required this.skin});

  final List<double>? values;
  final OndraSkin skin;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    // 三行标签的中心分别在高度的 1/6、1/2、5/6。
    final dy = size.height / 3;
    final r = math.min(dy * 2 / math.sqrt(3), size.width / 2 - 4);
    final vertices = [
      Offset(-r / 2, -dy),
      Offset(-r, 0),
      Offset(-r / 2, dy),
      Offset(r / 2, dy),
      Offset(r, 0),
      Offset(r / 2, -dy),
    ];
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..strokeJoin = StrokeJoin.round
      ..color = skin.line;
    for (final v in vertices) {
      canvas.drawLine(center, center + v, stroke);
    }
    for (final scale in const [1 / 3, 2 / 3, 1.0]) {
      stroke.color = scale == 1 ? skin.ink20 : skin.line;
      canvas.drawPath(
        Path()
          ..addPolygon([for (final v in vertices) center + v * scale], true),
        stroke,
      );
    }
    final data = values;
    if (data == null) return;
    final points = [
      for (var i = 0; i < vertices.length; i++) center + vertices[i] * data[i],
    ];
    final shape = Path()..addPolygon(points, true);
    canvas.drawPath(shape, Paint()..color = skin.accentWashStrong);
    canvas.drawPath(
      shape,
      stroke
        ..color = skin.ink80
        ..strokeWidth = 1.3,
    );
    final dot = Paint()..color = skin.ink;
    for (final point in points) {
      canvas.drawCircle(point, 2.1, dot);
    }
  }

  @override
  bool shouldRepaint(_EmotionPlot old) =>
      skin != old.skin || !listEquals(values, old.values);
}
