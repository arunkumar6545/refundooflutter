import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Refundoo app logo - a coin returning into a wallet - drawn with CustomPainter.
///
/// Pass [animation] (0..1) for the intro: the wallet fades in, the return arrow
/// draws itself, the coin glides along it into the wallet, and the wallet gives
/// a small bounce. At 1.0 (or when [animation] is null) it is exactly the static
/// launcher icon. Geometry mirrors tools/branding/make_icon.py (1024 grid).
class AppLogo extends StatelessWidget {
  const AppLogo({
    super.key,
    this.size = 88,
    this.showGlow = true,
    this.borderRadius = 22,
    this.animation,
  });

  final double size;
  final bool showGlow;
  final double borderRadius;
  final Animation<double>? animation;

  @override
  Widget build(BuildContext context) {
    final logo = SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _LogoPainter(cornerFraction: borderRadius / size, animation: animation),
      ),
    );

    if (!showGlow) return logo;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.40),
            blurRadius: size * 0.36,
            spreadRadius: size * 0.01,
            offset: Offset(0, size * 0.07),
          ),
        ],
      ),
      child: logo,
    );
  }
}

class _LogoPainter extends CustomPainter {
  _LogoPainter({required this.cornerFraction, this.animation})
      : super(repaint: animation);

  final double cornerFraction;
  final Animation<double>? animation;

  static const _bgTop = Color(0xFF0E1E3D);
  static const _bgBot = Color(0xFF0A707C);
  static const _goldA = Color(0xFFFFD666);
  static const _goldB = Color(0xFFF59E0B);
  static const _goldRim = Color(0xFFE08A00);
  static const _wallet = Color(0xFFF5FAFC);
  static const _flap = Color(0xFFCDE1E8);
  static const _clasp = Color(0xFF14788A);
  static const _cyan = Color(0xFF4CE6E6);
  static const _cyanLight = Color(0xFFA0F5F0);

  // 1024-grid geometry (see tools/branding/make_icon.py)
  static const _coinC = Offset(512, 440);
  static const _coinR = 150.0;
  static const _walletBox = Rect.fromLTRB(190, 520, 834, 840);
  static const _walletRadius = 70.0;
  static const _flapH = 64.0;
  static const _claspBox = Rect.fromLTRB(650, 622, 834, 742);
  static const _arcC = Offset(512, 470);
  static const _arcR = 300.0;
  static const _arcW = 56.0;
  static const _arcStart = 195.0, _arcEnd = 345.0;
  static const _headLen = 104.0, _headW = 84.0;

  /// Progress of the sub-animation that runs between [a] and [b] of the whole.
  static double _seg(double t, double a, double b, Curve c) =>
      c.transform(((t - a) / (b - a)).clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation?.value ?? 1.0;
    final k = math.min(size.width, size.height) / 1024.0;
    Offset p(Offset o) => o * k;

    // Background
    final bgRect = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(bgRect, Radius.circular(size.shortestSide * cornerFraction)),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_bgTop, _bgBot],
        ).createShader(bgRect),
    );

    // ── Coin: glides along a curve from the arrow's start into the wallet ───
    final cp = _seg(t, 0.25, 0.85, Curves.easeInOutCubic);
    if (cp > 0) {
      const p0 = Offset(222, 392), p1 = Offset(300, 120), p2 = _coinC;
      final u = 1 - cp;
      final pos = p0 * (u * u) + p1 * (2 * u * cp) + p2 * (cp * cp);
      final scale = 0.55 + 0.45 * cp;
      final fade = (cp * 4).clamp(0.0, 1.0);
      final c = p(pos);
      final r = _coinR * k * scale;
      canvas.drawCircle(
        c.translate(0, 20 * k * scale),
        r,
        Paint()
          ..color = Colors.black.withValues(alpha: 0.35 * fade * fade)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 16 * k),
      );
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_goldA.withValues(alpha: fade), _goldB.withValues(alpha: fade)],
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
      canvas.drawCircle(
        c,
        r - 24 * k * scale,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 8 * k * scale
          ..color = _goldRim.withValues(alpha: fade),
      );
    }

    // ── Wallet: fades/rises in, bounces when the coin lands ────────────────
    final wp = _seg(t, 0.0, 0.3, Curves.easeOutCubic);
    final bounce = math.sin(math.pi * _seg(t, 0.82, 1.0, Curves.easeOut));
    canvas.save();
    canvas.translate(0, (1 - wp) * 40 * k);
    // squash about the wallet's bottom edge
    canvas.translate(0, _walletBox.bottom * k);
    canvas.scale(1 + 0.02 * bounce, 1 - 0.045 * bounce);
    canvas.translate(0, -_walletBox.bottom * k);
    final wr = RRect.fromRectAndRadius(
      Rect.fromLTRB(_walletBox.left * k, _walletBox.top * k, _walletBox.right * k, _walletBox.bottom * k),
      const Radius.circular(_walletRadius) * k,
    );
    canvas.drawRRect(
      wr.shift(Offset(0, 14 * k)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.31 * wp)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 14 * k),
    );
    canvas.drawRRect(wr, Paint()..color = _wallet.withValues(alpha: wp));
    canvas.save();
    canvas.clipRRect(wr);
    canvas.drawRect(
      Rect.fromLTWH(wr.left, wr.top, wr.width, _flapH * k),
      Paint()..color = _flap.withValues(alpha: wp),
    );
    canvas.restore();
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(_claspBox.left * k, _claspBox.top * k, _claspBox.right * k, _claspBox.bottom * k),
        Radius.circular(36 * k),
      ),
      Paint()..color = _clasp.withValues(alpha: wp),
    );
    canvas.drawCircle(p(const Offset(712, 682)), 24 * k, Paint()..color = _wallet.withValues(alpha: wp));
    canvas.restore();

    // ── Return arrow: draws itself; the arrowhead leads the stroke ──────────
    final ap = _seg(t, 0.1, 0.75, Curves.easeInOutCubic);
    if (ap > 0) {
      final sweep = (_arcEnd - _arcStart) * ap;
      final centre = p(_arcC);
      canvas.drawArc(
        Rect.fromCircle(center: centre, radius: _arcR * k),
        _arcStart * math.pi / 180,
        sweep * math.pi / 180,
        false,
        Paint()
          ..color = _cyan
          ..style = PaintingStyle.stroke
          ..strokeWidth = _arcW * k
          ..strokeCap = StrokeCap.round,
      );
      final a = (_arcStart + sweep) * math.pi / 180;
      final ex = centre.dx + _arcR * k * math.cos(a);
      final ey = centre.dy + _arcR * k * math.sin(a);
      final tx = -math.sin(a), ty = math.cos(a); // clockwise travel direction
      final nx = math.cos(a), ny = math.sin(a);
      final pop = _seg(t, 0.1, 0.22, Curves.easeOutBack);
      final hl = _headLen * k * pop, hw = _headW * k * pop;
      canvas.drawPath(
        Path()
          ..moveTo(ex + tx * hl, ey + ty * hl)
          ..lineTo(ex + nx * hw, ey + ny * hw)
          ..lineTo(ex - nx * hw, ey - ny * hw)
          ..close(),
        Paint()..color = _cyanLight,
      );
    }
  }

  @override
  bool shouldRepaint(_LogoPainter old) =>
      old.cornerFraction != cornerFraction || old.animation != animation;
}
