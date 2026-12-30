import 'package:flutter/material.dart';

import 'common.dart';

class SpecArt extends StatelessWidget {
  const SpecArt(this.kind, this.color, {super.key});
  final String kind;
  final Color color;
  @override
  Widget build(BuildContext context) => Semantics(
    label: '设备外观示意',
    child: ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: CustomPaint(
        size: const Size(190, 171),
        painter: _Equipment(kind, color),
      ),
    ),
  );
}

class _Equipment extends CustomPainter {
  const _Equipment(this.kind, this.color);
  final String kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const edge = Color(0xff6c8191);
    const front = Color(0xfff7fafb);
    const side = Color(0xffdce7ed);
    const screen = Color(0xffc1d7d3);
    void box(
      double left,
      double top,
      double width,
      double height,
      Color fill, {
      double radius = 3,
      Color? border,
    }) {
      final path = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, top, width, height),
        Radius.circular(radius),
      );
      canvas.drawRRect(path, Paint()..color = fill);
      if (border != null)
        canvas.drawRRect(
          path,
          Paint()
            ..color = border
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4,
        );
    }

    void dot(double left, double top, double radius, Color fill) =>
        canvas.drawCircle(Offset(left, top), radius, Paint()..color = fill);
    void segment(Offset start, Offset end, Color hue, double weight) =>
        canvas.drawLine(
          start,
          end,
          Paint()
            ..color = hue
            ..strokeWidth = weight
            ..strokeCap = StrokeCap.round,
        );
    void display(double left, double top) {
      box(left, top, 64, 24, screen, border: edge);
      for (int index = 0; index < 6; index++) {
        box(
          left + 6 + index * 9,
          top + 6,
          6,
          12,
          screen,
          radius: 1,
          border: const Color(0xff46635f),
        );
      }
    }

    canvas.scale(size.width / 190, size.height / 171);
    box(0, 0, 190, 171, const Color(0xffeff5f8));
    for (double left = 6; left < 190; left += 12) {
      for (double top = 7; top < 171; top += 12) {
        dot(left, top, .8, const Color(0xffd3dfe6));
      }
    }
    canvas.drawOval(
      const Rect.fromLTWH(35, 143, 120, 11),
      Paint()..color = navy.withValues(alpha: .09),
    );
    switch (kind) {
      case 'water':
      case 'heat':
        box(19, 83, 152, 25, side, border: edge);
        for (final left in [22.0, 147.0]) {
          box(left, 78, 21, 35, front, border: edge);
          box(left + 7, 78, 3, 35, side);
        }
        dot(95, 89, 55, edge);
        dot(95, 89, 53, side);
        dot(95, 87, 48, color);
        dot(95, 87, 43, front);
        for (int index = -6; index <= 6; index++) {
          canvas.save();
          canvas.translate(95, 87);
          canvas.rotate(index * .22);
          segment(const Offset(0, -38), const Offset(0, -34), edge, 1.3);
          canvas.restore();
        }
        display(63, 70);
        dot(95, 109, 10, side);
        dot(95, 109, 3, color);
        segment(const Offset(95, 109), const Offset(100, 103), color, 2);
      case 'dcu':
      case 'gateway':
        for (final left in [37.0, 153.0]) {
          box(left - 2, 26, 6, 80, edge, border: ink);
        }
        box(22, 69, 146, 65, side, radius: 8, border: edge);
        box(22, 63, 146, 60, front, radius: 8, border: edge);
        for (int index = 0; index < 6; index++) {
          dot(39 + index * 14, 81, 3, index < 3 ? color : side);
          box(38 + index * 20, 96, 14, 12, ink, radius: 1);
          box(41 + index * 20, 101, 8, 6, edge, radius: 1);
        }
      case 'changeover':
        box(34, 33, 122, 110, side, radius: 7, border: edge);
        for (int terminal = 0; terminal < 4; terminal++) {
          for (final top in [42.0, 133.0]) {
            dot(53 + terminal * 28, top, 6, edge);
            segment(
              Offset(50 + terminal * 28, top),
              Offset(56 + terminal * 28, top),
              front,
              1.4,
            );
          }
        }
        box(34, 53, 122, 69, front, radius: 5, border: edge);
        dot(95, 87, 26, ink);
        dot(95, 87, 21, edge);
        segment(const Offset(82, 99), const Offset(109, 73), color, 15);
        segment(const Offset(97, 85), const Offset(108, 74), front, 2);
      default:
        if (kind == 'gas') {
          for (final left in [56.0, 117.0]) {
            box(left, 16, 17, 34, side, border: edge);
            box(left - 3, 17, 23, 9, front, border: edge);
          }
        }
        final top = kind == 'gas' ? 39.0 : 20.0;
        box(43, top + 4, 108, 145 - top, side, radius: 10, border: edge);
        box(39, top, 108, 145 - top, front, radius: 10, border: edge);
        box(54, top + 12, 30, 4, color, radius: 2);
        box(54, top + 20, 17, 2, edge);
        display(61, top + 29);
        dot(61, top + 66, 3, color);
        dot(74, top + 66, 3, side);
        dot(118, top + 66, 7, side);
        dot(118, top + 66, 4, color);
        if (kind == 'electricity') {
          for (int index = 0; index < 3; index++) {
            box(56, 96 + index * 4, 35, 1.5, edge);
          }
          box(39, 115, 108, 30, side, radius: 6, border: edge);
          for (int index = 0; index < 4; index++) {
            dot(59 + index * 22, 130, 6, edge);
            segment(
              Offset(56 + index * 22, 130),
              Offset(62 + index * 22, 130),
              front,
              1.4,
            );
          }
        } else {
          box(54, 122, 78, 7, side);
        }
    }
  }

  @override
  bool shouldRepaint(_Equipment oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.color != color;
}
