import 'dart:math' as math;
import 'package:flutter/material.dart';

import 'types.dart';

/// Parses a Freefall color name or `#RRGGBB` / `#RRGGBBAA` hex string into a Flutter [Color].
Color parseOverlayColor(String? raw, {Color fallback = const Color(0xFF8B7CFF)}) {
  if (raw == null || raw.isEmpty) return fallback;
  final c = raw.trim().toLowerCase();
  const named = <String, Color>{
    'red': Color(0xFFFF4D4F),
    'orange': Color(0xFFFF9F1C),
    'yellow': Color(0xFFFFD60A),
    'green': Color(0xFF2EC4B6),
    'mint': Color(0xFF64DFDF),
    'teal': Color(0xFF20B2AA),
    'cyan': Color(0xFF00D4FF),
    'blue': Color(0xFF3A86FF),
    'indigo': Color(0xFF6366F1),
    'purple': Color(0xFFA855F7),
    'pink': Color(0xFFEC4899),
    'brown': Color(0xFFA47148),
    'gray': Color(0xFF9CA3AF),
    'white': Colors.white,
    'black': Colors.black,
  };
  if (named.containsKey(c)) return named[c]!;
  if (c.startsWith('#')) {
    final hex = c.substring(1);
    if (hex.length == 6) {
      final rgb = int.tryParse(hex, radix: 16);
      if (rgb != null) return Color(0xFF000000 | rgb);
    } else if (hex.length == 8) {
      final rgba = int.tryParse(hex, radix: 16);
      if (rgba != null) {
        final r = (rgba >> 24) & 0xff;
        final g = (rgba >> 16) & 0xff;
        final b = (rgba >> 8) & 0xff;
        final a = rgba & 0xff;
        return Color.fromARGB(a, r, g, b);
      }
    }
  }
  return fallback;
}

/// Renders Skydive Guide & Preview overlay drawings scaled onto the captured screenshot.
class SkydiveOverlayPainter extends CustomPainter {
  SkydiveOverlayPainter({
    required this.items,
    required this.frameWidth,
    required this.frameHeight,
  });

  final List<OverlayItem> items;
  final int frameWidth;
  final int frameHeight;

  @override
  void paint(Canvas canvas, Size size) {
    if (frameWidth <= 0 || frameHeight <= 0 || items.isEmpty) return;
    final sx = size.width / frameWidth;
    final sy = size.height / frameHeight;
    final scaleAvg = (sx + sy) / 2.0;

    for (final item in items) {
      final a = item.args;
      final color = parseOverlayColor(a['color'] as String?);
      final strokeWidth = ((a['width'] as num?)?.toDouble() ?? 3.0) * scaleAvg.clamp(0.5, 2.0);

      switch (item.verb) {
        case 'box':
        case 'highlight':
          final x = ((a['x'] as num?) ?? 0) * sx;
          final y = ((a['y'] as num?) ?? 0) * sy;
          final w = ((a['w'] as num?) ?? 40) * sx;
          final h = ((a['h'] as num?) ?? 40) * sy;
          final rrect = RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), const Radius.circular(8));
          canvas.drawRRect(rrect, Paint()..color = color.withValues(alpha: 0.16)..style = PaintingStyle.fill);
          canvas.drawRRect(rrect, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = strokeWidth);
          _drawLabelBadge(canvas, a['label'] as String?, Offset(x, (y - 24).clamp(4, size.height - 24)), color);
        case 'ellipse':
          final x = ((a['x'] as num?) ?? 0) * sx;
          final y = ((a['y'] as num?) ?? 0) * sy;
          final w = ((a['w'] as num?) ?? 40) * sx;
          final h = ((a['h'] as num?) ?? 40) * sy;
          final rect = Rect.fromLTWH(x, y, w, h);
          canvas.drawOval(rect, Paint()..color = color.withValues(alpha: 0.14)..style = PaintingStyle.fill);
          canvas.drawOval(rect, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = strokeWidth);
          _drawLabelBadge(canvas, a['label'] as String?, Offset(x, (y - 24).clamp(4, size.height - 24)), color);
        case 'circle':
          final x = ((a['x'] as num?) ?? 0) * sx;
          final y = ((a['y'] as num?) ?? 0) * sy;
          final r = ((a['r'] as num?) ?? 18) * scaleAvg;
          canvas.drawCircle(Offset(x, y), r, Paint()..color = color.withValues(alpha: 0.16)..style = PaintingStyle.fill);
          canvas.drawCircle(Offset(x, y), r, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = strokeWidth);
          canvas.drawCircle(Offset(x, y), 3.5, Paint()..color = color);
          _drawLabelBadge(canvas, a['label'] as String?, Offset(x + r + 6, y - 12), color);
        case 'line':
          final p1 = Offset(((a['x1'] as num?) ?? 0) * sx, ((a['y1'] as num?) ?? 0) * sy);
          final p2 = Offset(((a['x2'] as num?) ?? 0) * sx, ((a['y2'] as num?) ?? 0) * sy);
          canvas.drawLine(p1, p2, Paint()..color = color..strokeWidth = strokeWidth..strokeCap = StrokeCap.round);
        case 'arrow':
          final p1 = Offset(((a['x1'] as num?) ?? 0) * sx, ((a['y1'] as num?) ?? 0) * sy);
          final p2 = Offset(((a['x2'] as num?) ?? 0) * sx, ((a['y2'] as num?) ?? 0) * sy);
          final straight = a['straight'] == true;
          final paint = Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = strokeWidth
            ..strokeCap = StrokeCap.round;
          if (straight) {
            canvas.drawLine(p1, p2, paint);
          } else {
            final mid = Offset((p1.dx + p2.dx) / 2, (p1.dy + p2.dy) / 2 - 22);
            final path = Path()
              ..moveTo(p1.dx, p1.dy)
              ..quadraticBezierTo(mid.dx, mid.dy, p2.dx, p2.dy);
            canvas.drawPath(path, paint);
          }
          _drawArrowHead(canvas, p1, p2, color, strokeWidth);
          _drawLabelBadge(canvas, a['label'] as String?, Offset((p1.dx + p2.dx) / 2, (p1.dy + p2.dy) / 2 - 24), color);
        case 'stroke':
          final pts = (a['pts'] as List<dynamic>? ?? const [])
              .map((pt) => Offset(((pt as List)[0] as num) * sx, (pt[1] as num) * sy))
              .toList();
          if (pts.length >= 2) {
            final path = Path()..moveTo(pts.first.dx, pts.first.dy);
            for (var i = 1; i < pts.length; i++) {
              path.lineTo(pts[i].dx, pts[i].dy);
            }
            canvas.drawPath(
              path,
              Paint()
                ..color = color
                ..style = PaintingStyle.stroke
                ..strokeWidth = strokeWidth
                ..strokeCap = StrokeCap.round
                ..strokeJoin = StrokeJoin.round,
            );
          }
        case 'pen':
        case 'marker':
          var cx = ((a['x'] as num?) ?? 0) * sx;
          var cy = ((a['y'] as num?) ?? 0) * sy;
          final path = Path()..moveTo(cx, cy);
          for (final m in (a['moves'] as List<dynamic>? ?? const [])) {
            cx += ((m as List)[0] as num) * sx;
            cy += (m[1] as num) * sy;
            path.lineTo(cx, cy);
          }
          final isMarker = item.verb == 'marker';
          canvas.drawPath(
            path,
            Paint()
              ..color = color.withValues(alpha: isMarker ? 0.42 : 0.95)
              ..style = PaintingStyle.stroke
              ..strokeWidth = isMarker ? math.max(12.0, strokeWidth * 3) : strokeWidth
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round,
          );
        case 'step':
          final x = ((a['x'] as num?) ?? 0) * sx;
          final y = ((a['y'] as num?) ?? 0) * sy;
          final n = a['n'] ?? 1;
          canvas.drawCircle(Offset(x, y), 14, Paint()..color = color);
          canvas.drawCircle(Offset(x, y), 14, Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 2);
          _drawCenteredText(canvas, '$n', Offset(x, y), Colors.white, fontSize: 13, bold: true);
          _drawLabelBadge(canvas, a['label'] as String?, Offset(x + 18, y - 12), color);
        case 'point_at':
          final x = ((a['x'] as num?) ?? 0) * sx;
          final y = ((a['y'] as num?) ?? 0) * sy;
          canvas.drawCircle(Offset(x, y), 12, Paint()..color = color.withValues(alpha: 0.28));
          canvas.drawCircle(Offset(x, y), 5, Paint()..color = color);
          _drawLabelBadge(canvas, a['label'] as String?, Offset(x + 12, y - 12), color);
        case 'label':
        case 'text':
        case 'card':
          final x = ((a['x'] as num?) ?? 0) * sx;
          final y = ((a['y'] as num?) ?? 0) * sy;
          final text = (a['text'] as String?) ?? (a['label'] as String?) ?? '';
          _drawLabelBadge(canvas, text, Offset(x, y), color, isCard: item.verb == 'card');
      }
    }
  }

  void _drawArrowHead(Canvas canvas, Offset p1, Offset p2, Color color, double strokeWidth) {
    final angle = math.atan2(p2.dy - p1.dy, p2.dx - p1.dx);
    const len = 13.0;
    const spread = 0.45;
    final a1 = Offset(p2.dx - len * math.cos(angle - spread), p2.dy - len * math.sin(angle - spread));
    final a2 = Offset(p2.dx - len * math.cos(angle + spread), p2.dy - len * math.sin(angle + spread));
    final path = Path()
      ..moveTo(p2.dx, p2.dy)
      ..lineTo(a1.dx, a1.dy)
      ..moveTo(p2.dx, p2.dy)
      ..lineTo(a2.dx, a2.dy);
    canvas.drawPath(path, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = strokeWidth..strokeCap = StrokeCap.round);
  }

  void _drawLabelBadge(Canvas canvas, String? text, Offset pos, Color color, {bool isCard = false}) {
    if (text == null || text.trim().isEmpty) return;
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: Colors.white, fontSize: isCard ? 12.5 : 11.5, fontWeight: FontWeight.w600),
      ),
      textDirection: TextDirection.ltr,
      maxLines: isCard ? 6 : 2,
    )..layout(maxWidth: isCard ? 260 : 200);

    final pad = EdgeInsets.symmetric(horizontal: isCard ? 10 : 8, vertical: isCard ? 7 : 4);
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(pos.dx, pos.dy, tp.width + pad.horizontal, tp.height + pad.vertical),
      const Radius.circular(8),
    );
    canvas.drawRRect(rect, Paint()..color = const Color(0xDD151722));
    canvas.drawRRect(rect, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 1.3);
    tp.paint(canvas, Offset(pos.dx + pad.left, pos.dy + pad.top));
  }

  void _drawCenteredText(Canvas canvas, String text, Offset center, Color color, {double fontSize = 12, bool bold = false}) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: bold ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(center.dx - tp.width / 2, center.dy - tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant SkydiveOverlayPainter oldDelegate) =>
      oldDelegate.items != items ||
      oldDelegate.frameWidth != frameWidth ||
      oldDelegate.frameHeight != frameHeight;
}
