import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:neurokone/ui/theme.dart';
import 'package:neurokone/ui/voice.dart';

/// A voice's round avatar: its colour with its icon in white, as on
/// neurokone.ee. The System voice shows a phone.
class VoiceAvatar extends StatelessWidget {
  final Voice voice;
  final double size;

  const VoiceAvatar(this.voice, {super.key, this.size = 36});

  @override
  Widget build(BuildContext context) {
    final VoiceIcon? icon = voice.icon;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: voice.color, shape: BoxShape.circle),
        alignment: Alignment.center,
        child:
            icon == null
                ? Icon(
                  Icons.smartphone,
                  size: size * 0.55,
                  color: NkColors.onVoice,
                )
                : CustomPaint(
                  size: Size.square(size * 0.62),
                  painter: _VoiceIconPainter(icon),
                ),
      ),
    );
  }
}

/// Draws the website's icons in a 200 × 200 box with 15-unit round strokes.
class _VoiceIconPainter extends CustomPainter {
  final VoiceIcon icon;

  _VoiceIconPainter(this.icon);

  @override
  void paint(Canvas canvas, Size size) {
    final double k = size.width / 200;
    canvas.scale(k);
    final Paint stroke =
        Paint()
          ..color = NkColors.onVoice
          ..style = PaintingStyle.stroke
          ..strokeWidth = 15
          ..strokeCap = StrokeCap.round;
    const Offset c = Offset(100, 100);
    switch (icon) {
      case VoiceIcon.waves:
        canvas.translate(100, 100);
        for (final List<double> w in _waves) {
          final Path p =
              Path()
                ..moveTo(w[0], w[1])
                ..cubicTo(w[2], w[3], w[4], w[5], w[6], w[7])
                ..cubicTo(w[8], w[9], w[10], w[11], w[12], w[13]);
          canvas.drawPath(p, stroke);
        }
      case VoiceIcon.rings:
        for (final double r in const [72.7, 45.5, 18.1]) {
          canvas.drawCircle(c, r, stroke);
        }
      case VoiceIcon.dots:
        final Paint dot = Paint()..color = NkColors.onVoice;
        for (final (double r, int n) in const [(72.7, 20), (37.5, 13)]) {
          for (int i = 0; i < n; i++) {
            final double a = 2 * math.pi * i / n;
            canvas.drawCircle(
              c + Offset(math.cos(a) * r, math.sin(a) * r),
              8,
              dot,
            );
          }
        }
      case VoiceIcon.bars:
        for (final List<double> b in _bars) {
          canvas.drawLine(Offset(b[0], b[1]), Offset(b[0], b[2]), stroke);
        }
    }
  }

  // Taken from the neurokone.ee Lottie files: start point, then two cubics.
  static const List<List<double>> _waves = [
    [-77, 4, -77, 4, -75, -37.9, -27, -39, 16, -40, 23.5, -3, 71.5, 4],
    [-77, 3.5, -77, 3.5, -38, 29, -0.5, 28, 37, 27, 71, 4, 71, 4],
    [-77, 3.5, -77, 3.5, -47, -18, -12.5, -18.5, 18.8, -18.9, 71.5, 4, 71.5, 4],
    [
      -78,
      3.5,
      -78,
      3.5,
      -52.2,
      -17,
      15.9,
      27.5,
      57.7,
      54.9,
      71.5,
      3.5,
      71.5,
      3.5,
    ],
  ];

  // x, top, bottom.
  static const List<List<double>> _bars = [
    [30, 66, 135],
    [53, 50, 151],
    [77, 78, 123],
    [100, 31, 170],
    [123.5, 50, 151],
    [147, 70, 131],
    [170, 85, 115],
  ];

  @override
  bool shouldRepaint(_VoiceIconPainter old) => old.icon != icon;
}
