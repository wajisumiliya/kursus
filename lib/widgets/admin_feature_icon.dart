import 'package:flutter/material.dart';

/// An extruded icon tile that scales from navigation to page headings.
class AdminFeatureIcon extends StatelessWidget {
  const AdminFeatureIcon(this.icon, {
    super.key,
    this.size = 44,
    this.tone = AdminIconTone.indigo,
  });

  final IconData icon;
  final double size;
  final AdminIconTone tone;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(size * .29);
    final depth = size * .09;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: tone.base,
                  borderRadius: radius,
                  boxShadow: [
                    BoxShadow(
                      color: tone.base.withAlpha(66),
                      offset: Offset(0, depth),
                      blurRadius: depth * 1.5,
                    ),
                  ],
                ),
              ),
            ),
            Positioned.fill(
              bottom: depth,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(color: const Color(0x44FFFFFF)),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [tone.highlight, tone.face],
                  ),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Transform.translate(
                      offset: Offset(0, size * .035),
                      child: Icon(icon, size: size * .51, color: tone.base),
                    ),
                    Icon(icon, size: size * .51, color: Colors.white),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AdminIconTone {
  const AdminIconTone._(this.highlight, this.face, this.base);

  static const indigo = AdminIconTone._(Color(0xFF6677F3), Color(0xFF3B4AC3), Color(0xFF283377));
  static const teal = AdminIconTone._(Color(0xFF239D91), Color(0xFF087268), Color(0xFF06463F));
  static const blue = AdminIconTone._(Color(0xFF438BE2), Color(0xFF205DB1), Color(0xFF193971));
  static const violet = AdminIconTone._(Color(0xFF9865DB), Color(0xFF6C3DB3), Color(0xFF452571));
  static const slate = AdminIconTone._(Color(0xFF667B9C), Color(0xFF435675), Color(0xFF293749));
  static const copper = AdminIconTone._(Color(0xFFD68249), Color(0xFFA65321), Color(0xFF673414));

  final Color highlight;
  final Color face;
  final Color base;
}
