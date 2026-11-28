import 'package:flutter/material.dart';
import '../theme.dart';

class Pill extends StatelessWidget {
  final String text;
  final Color bg;
  final Color fg;
  final double size;
  final double radius;

  const Pill({
    super.key,
    required this.text,
    required this.bg,
    required this.fg,
    this.size = 10.5,
    this.radius = 999,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Text(text, style: inter(size, w: FontWeight.w700, color: fg)),
    );
  }
}

class Caption extends StatelessWidget {
  final String text;
  const Caption(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: inter(9.5,
          w: FontWeight.w600, color: AppColors.muted, letterSpacing: 0.4),
    );
  }
}
