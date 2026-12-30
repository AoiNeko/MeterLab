import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../studio.dart';
import 'common.dart';

class Trend extends StatelessWidget {
  const Trend(
    this.studio, {
    super.key,
    this.height = 178,
    this.showSlider = true,
  });
  final Studio studio;
  final double height;
  final bool showSlider;
  @override
  Widget build(BuildContext context) {
    final frame = studio.frame;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Heading(
          '电量增量',
          suffix: Wrap(
            spacing: 15,
            children: [
              legend('仿真值', primary),
              legend('连续供电', muted, dashed: true),
              if (frame.plan.incident != 'normal')
                legend(frame.plan.eventName, orange, block: true),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          height: height,
          child: Semantics(
            label:
                '场景电量增量，当前 ${Meter.electricity.value(frame.delta(Meter.electricity))} kWh',
            child: CustomPaint(painter: CurvePainter(frame)),
          ),
        ),
        if (showSlider) ...[
          const SizedBox(height: 5),
          Row(
            children: [
              label('07:00', size: 12, color: muted, tabular: true),
              Expanded(
                child: Slider(
                  key: const ValueKey('timeline'),
                  value: frame.second.toDouble(),
                  min: 0,
                  max: 900,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 12,
                  ),
                  semanticFormatterCallback: (value) =>
                      clockLabel(value.round()),
                  onChanged: studio.busy
                      ? null
                      : (value) => studio.seek(value.round()),
                ),
              ),
              label('07:15', size: 12, color: muted, tabular: true),
            ],
          ),
        ],
      ],
    );
  }

  Widget legend(
    String text,
    Color color, {
    bool dashed = false,
    bool block = false,
  }) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (dashed)
        for (int index = 0; index < 3; index++)
          Container(
            width: 4,
            height: 2,
            margin: const EdgeInsets.only(right: 2),
            color: color,
          )
      else
        Container(
          width: block ? 10 : 16,
          height: block ? 10 : 3,
          decoration: BoxDecoration(
            color: block ? color.withValues(alpha: .28) : color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      const SizedBox(width: 6),
      label(text, size: 12, color: muted),
    ],
  );
}

class CurvePainter extends CustomPainter {
  const CurvePainter(
    this.frame, {
    this.meter = Meter.electricity,
    this.mini = false,
  });
  final Frame frame;
  final Meter meter;
  final bool mini;

  void drawLabel(
    Canvas canvas,
    String content,
    Offset at, {
    double anchor = .5,
    Color color = muted,
  }) {
    final text = TextPainter(
      text: TextSpan(
        text: content,
        style: type(
          11.5,
          color: color,
          tabular: true,
        ).copyWith(fontFamily: 'SF Pro Text', fontFamilyFallback: fontFallback),
      ),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();
    text.paint(canvas, at - Offset(text.width * anchor, text.height / 2));
    text.dispose();
  }

  void dashedLine(Canvas canvas, Offset start, Offset end, Color color) {
    final distance = (end - start).distance;
    if (distance == 0) return;
    final step = (end - start) / distance;
    final stroke = Paint()
      ..color = color
      ..strokeWidth = 1.4;
    for (double cursor = 0; cursor < distance; cursor += 7) {
      canvas.drawLine(
        start + step * cursor,
        start + step * math.min(distance, cursor + 4),
        stroke,
      );
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final box = mini
        ? (Offset.zero & size).deflate(3)
        : Rect.fromLTRB(45, 20, size.width - 18, size.height - 25);
    if (box.width < 10 || box.height < 5) return;
    final rawStart = frame.series.first[meter.name] as int;
    final key = mini ? meter.name : 'reference';
    final maxRaw = (frame.series.last[key] as int) - rawStart;
    final limit = mini
        ? math.max(maxRaw, 1)
        : math.max(1, (maxRaw / 40000).ceil()) * 40000;
    double xAt(int second) => box.left + second / 900 * box.width;
    double yAt(int raw) => box.bottom - (raw - rawStart) / limit * box.height;
    final current = xAt(frame.second);
    final height = yAt(frame.raw(meter));
    final color = meter.color;

    if (!mini) {
      if (frame.plan.incident != 'normal') {
        canvas.drawRect(
          Rect.fromLTRB(
            xAt(frame.plan.start),
            box.top,
            xAt(frame.plan.end),
            box.bottom,
          ),
          Paint()..color = const Color(0xfffff6e8),
        );
      }
      for (int tick = 0; tick <= 4; tick++) {
        final across = box.bottom - box.height * tick / 4;
        canvas.drawLine(
          Offset(box.left, across),
          Offset(box.right, across),
          Paint()..color = line,
        );
        drawLabel(
          canvas,
          (limit / 4000000 * tick).toStringAsFixed(2),
          Offset(box.left - 9, across),
          anchor: 1,
        );
      }
      drawLabel(canvas, 'kWh', Offset(box.left - 9, 6), anchor: 1);
      for (int tick = 0; tick <= 900; tick += 180) {
        drawLabel(
          canvas,
          clockLabel(tick, short: true),
          Offset(xAt(tick), size.height - 8),
        );
      }
      dashedLine(
        canvas,
        box.bottomLeft,
        Offset(box.right, yAt(frame.series.last['reference'])),
        muted,
      );
    }

    final path = Path()..moveTo(box.left, box.bottom);
    for (final row in frame.series.skip(1)) {
      path.lineTo(xAt(row['at_s']), yAt(row[meter.name]));
    }
    final fill = Path.from(path)
      ..lineTo(box.right, box.bottom)
      ..close();
    final wash = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        color.withValues(alpha: mini ? .2 : .18),
        color.withValues(alpha: .012),
      ],
    );
    canvas.drawPath(fill, Paint()..shader = wash.createShader(box));
    final stroke = Paint()
      ..color = color
      ..strokeWidth = mini ? 1.9 : 2.8
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, stroke);
    if (!mini) {
      dashedLine(
        canvas,
        Offset(current, box.top),
        Offset(current, box.bottom),
        color.withValues(alpha: .7),
      );
      final labelX = current.clamp(box.left + 34, box.right - 34);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(labelX, 10), width: 66, height: 20),
          const Radius.circular(5),
        ),
        Paint()..color = primary,
      );
      drawLabel(
        canvas,
        clockLabel(frame.second),
        Offset(labelX, 10),
        color: Colors.white,
      );
    }
    canvas.drawCircle(
      Offset(current, height),
      mini ? 3.5 : 6.2,
      Paint()..color = Colors.white,
    );
    canvas.drawCircle(
      Offset(current, height),
      mini ? 2.6 : 4,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(CurvePainter oldDelegate) =>
      oldDelegate.frame != frame ||
      oldDelegate.meter != meter ||
      oldDelegate.mini != mini;
}
