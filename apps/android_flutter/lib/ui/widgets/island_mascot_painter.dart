import 'package:flutter/material.dart';

/// 原创角色：圆形音箱小精灵（非任何第三方 IP）。表情必须同时有文字状态，不能只靠表情表达。
enum MascotMood { happy, sleepy, worried }

class MascotPainter extends CustomPainter {
  MascotPainter({required this.mood, required this.waves, this.ink = const Color(0xFF5B4A36)});
  final MascotMood mood; final bool waves; final Color ink;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(size.width / 2, size.height / 2);
    final k = size.width / 150; canvas.scale(k, k);
    final stroke = Paint()..style = PaintingStyle.stroke..strokeWidth = 4..strokeCap = StrokeCap.round..color = ink;
    canvas.drawOval(Rect.fromCenter(center: const Offset(0, 62), width: 88, height: 16), Paint()..color = const Color(0x805A9E68));
    final body = RRect.fromRectAndRadius(const Rect.fromLTWH(-46, -52, 92, 112), const Radius.circular(44));
    canvas.drawRRect(body, Paint()..color = const Color(0xFFFFD35A)); canvas.drawRRect(body, stroke);
    final cheek = Paint()..color = const Color(0xCCF5A3B5);
    canvas.drawCircle(const Offset(-30, 4), 8, cheek); canvas.drawCircle(const Offset(30, 4), 8, cheek);
    final dot = Paint()..color = ink;
    switch (mood) {
      case MascotMood.sleepy:
        canvas.drawLine(const Offset(-22, -12), const Offset(-10, -12), stroke); canvas.drawLine(const Offset(10, -12), const Offset(22, -12), stroke);
        canvas.drawCircle(const Offset(0, 14), 4, stroke);
      case MascotMood.worried:
        canvas.drawCircle(const Offset(-16, -12), 6, dot); canvas.drawCircle(const Offset(16, -12), 6, dot);
        canvas.drawLine(const Offset(-24, -26), const Offset(-10, -30), stroke); canvas.drawLine(const Offset(24, -26), const Offset(10, -30), stroke);
        canvas.drawPath(Path()..moveTo(-10, 14)..quadraticBezierTo(0, 6, 10, 14), stroke);
      case MascotMood.happy:
        canvas.drawCircle(const Offset(-16, -12), 6, dot); canvas.drawCircle(const Offset(16, -12), 6, dot);
        canvas.drawPath(Path()..moveTo(-12, 8)..quadraticBezierTo(0, 22, 12, 8), stroke);
    }
    if (waves) {
      for (final sx in [-1.0, 1.0]) {
        canvas.drawPath(Path()..moveTo(sx * 62, -8)..quadraticBezierTo(sx * 72, 6, sx * 62, 20), stroke);
        canvas.drawPath(Path()..moveTo(sx * 74, -16)..quadraticBezierTo(sx * 90, 6, sx * 74, 28), stroke);
      }
    }
  }
  @override bool shouldRepaint(MascotPainter o) => o.mood != mood || o.waves != waves || o.ink != ink;
}
