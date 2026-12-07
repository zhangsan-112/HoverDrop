import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

class HoverColors {
  static const Color primary = Color(0xFF5B7CFA);
  static const Color primaryPurple = Color(0xFF7C5CFA);

  // Light palette
  static const Color bgTop = Color(0xFFEEF2FF);
  static const Color bgBottom = Color(0xFFE5EBFF);
  static const Color cardBg = Color(0xEBFFFFFF);
  static const Color cardBorder = Color(0xFFDCE4FF);
  static const Color textDark = Color(0xFF1E2440);
  static const Color textMuted = Color(0xFF6B7394);
  static const Color greenBg = Color(0xFFE7F8EE);
  static const Color greenText = Color(0xFF159947);
  static const Color blueBg = Color(0xFFE9F0FF);

  // Dark palette
  static const Color darkBgTop = Color(0xFF0E122B);
  static const Color darkBgBottom = Color(0xFF1A1F46);
  static const Color darkCardBg = Color(0xD91B2145);
  static const Color darkCardBorder = Color(0xFF2E376B);
  static const Color darkText = Color(0xFFF2F5FF);
  static const Color darkMuted = Color(0xFF9AA5CC);
  static const Color darkGreenBg = Color(0xFF143829);
  static const Color darkGreenText = Color(0xFF4ADE80);
  static const Color darkBlueBg = Color(0xFF252E5E);

  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color titleOf(BuildContext context) =>
      isDark(context) ? darkText : textDark;

  static Color mutedOf(BuildContext context) =>
      isDark(context) ? darkMuted : textMuted;

  static Color pillGreenBg(BuildContext context) =>
      isDark(context) ? darkGreenBg : greenBg;

  static Color pillGreenFg(BuildContext context) =>
      isDark(context) ? darkGreenText : greenText;

  static Color pillBlueBg(BuildContext context) =>
      isDark(context) ? darkBlueBg : blueBg;
}

class HoverDropLogo extends StatelessWidget {
  final double size;

  const HoverDropLogo({super.key, this.size = 48});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.28),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF6294FF), Color(0xFF7B5CFA)],
        ),
        boxShadow: [
          BoxShadow(
            color: HoverColors.primary.withValues(alpha: 0.30),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: CustomPaint(painter: _LogoPainter()),
    );
  }
}

class _LogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final orbitPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.42)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.045;
    canvas.save();
    canvas.translate(w * 0.5, h * 0.55);
    canvas.rotate(-0.22);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: w * 0.88, height: h * 0.28),
      orbitPaint,
    );
    canvas.restore();

    final cloudPaint = Paint()..color = Colors.white;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.22, h * 0.42, w * 0.56, h * 0.28),
        Radius.circular(h * 0.14),
      ),
      cloudPaint,
    );
    canvas.drawCircle(Offset(w * 0.38, h * 0.43), w * 0.14, cloudPaint);
    canvas.drawCircle(Offset(w * 0.56, h * 0.39), w * 0.17, cloudPaint);

    final arrowPaint = Paint()
      ..color = const Color(0xFF5B7CFA)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.06
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final upX = w * 0.42;
    canvas.drawLine(Offset(upX, h * 0.62), Offset(upX, h * 0.43), arrowPaint);
    canvas.drawLine(
        Offset(upX - w * 0.06, h * 0.49), Offset(upX, h * 0.43), arrowPaint);
    canvas.drawLine(
        Offset(upX + w * 0.06, h * 0.49), Offset(upX, h * 0.43), arrowPaint);

    final dnX = w * 0.58;
    canvas.drawLine(Offset(dnX, h * 0.43), Offset(dnX, h * 0.62), arrowPaint);
    canvas.drawLine(
        Offset(dnX - w * 0.06, h * 0.56), Offset(dnX, h * 0.62), arrowPaint);
    canvas.drawLine(
        Offset(dnX + w * 0.06, h * 0.56), Offset(dnX, h * 0.62), arrowPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final dark = HoverColors.isDark(context);
    final content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: dark ? HoverColors.darkCardBg : HoverColors.cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: dark ? HoverColors.darkCardBorder : HoverColors.cardBorder,
          width: 1.1,
        ),
        boxShadow: [
          BoxShadow(
            color: (dark ? Colors.black : const Color(0xFF5B7CFA))
                .withValues(alpha: dark ? 0.25 : 0.07),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );

    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: content,
      ),
    );
  }
}

class StatusPill extends StatelessWidget {
  final String text;
  final Color? bgColor;
  final Color? fgColor;
  final IconData? icon;
  final bool showDot;

  const StatusPill({
    super.key,
    required this.text,
    this.bgColor,
    this.fgColor,
    this.icon,
    this.showDot = false,
  });

  @override
  Widget build(BuildContext context) {
    final bg = bgColor ?? HoverColors.pillGreenBg(context);
    final fg = fgColor ?? HoverColors.pillGreenFg(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showDot) ...[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
          ] else if (icon != null) ...[
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: TextStyle(
              color: fg,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class GradientActionButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final double height;

  const GradientActionButton({
    super.key,
    required this.label,
    required this.icon,
    this.onPressed,
    this.height = 48,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Opacity(
      opacity: enabled ? 1.0 : 0.55,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: const LinearGradient(
            colors: [HoverColors.primary, HoverColors.primaryPurple],
          ),
          boxShadow: [
            BoxShadow(
              color: HoverColors.primary.withValues(alpha: 0.28),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: Colors.white, size: 19),
                  const SizedBox(width: 8),
                  Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SpeedGaugeWidget extends StatelessWidget {
  final double speedMBps;
  final double maxScaleMBps;
  final double size;

  const SpeedGaugeWidget({
    super.key,
    required this.speedMBps,
    this.maxScaleMBps = 120.0,
    this.size = 136,
  });

  @override
  Widget build(BuildContext context) {
    final ratio = (speedMBps / maxScaleMBps).clamp(0.0, 1.0);
    final dark = HoverColors.isDark(context);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _SpeedGaugePainter(
          ratio: ratio,
          trackColor: dark ? const Color(0xFF283061) : const Color(0xFFE6ECFF),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                speedMBps.toStringAsFixed(1),
                style: TextStyle(
                  fontSize: size * 0.22,
                  fontWeight: FontWeight.w800,
                  color: HoverColors.titleOf(context),
                  height: 1.05,
                ),
              ),
              Text(
                'MB/s',
                style: TextStyle(
                  fontSize: size * 0.11,
                  fontWeight: FontWeight.w600,
                  color: HoverColors.mutedOf(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SpeedGaugePainter extends CustomPainter {
  final double ratio;
  final Color trackColor;

  _SpeedGaugePainter({required this.ratio, required this.trackColor});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 8;
    const startAngle = 0.75 * math.pi;
    const sweepTotal = 1.5 * math.pi;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 11
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      sweepTotal,
      false,
      trackPaint,
    );

    final activeSweep = sweepTotal * math.max(ratio, 0.04);
    final activePaint = Paint()
      ..shader = const SweepGradient(
        startAngle: startAngle,
        endAngle: startAngle + sweepTotal,
        colors: [
          Color(0xFF4CC9F0),
          Color(0xFF5B7CFA),
          Color(0xFF7C5CFA),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 11
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      activeSweep,
      false,
      activePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _SpeedGaugePainter oldDelegate) =>
      oldDelegate.ratio != ratio || oldDelegate.trackColor != trackColor;
}

/// 参考图右下角样式的深色星空启动引导页
class WelcomeSplashView extends StatelessWidget {
  final VoidCallback onStart;

  const WelcomeSplashView({super.key, required this.onStart});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF0E122B), Color(0xFF1F2353), Color(0xFF2D2A68)],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Spacer(flex: 2),
                  const HoverDropLogo(size: 86),
                  const SizedBox(height: 22),
                  const Text(
                    'HoverDrop',
                    style: TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '跨设备 · 极速传输 · 轻松分享',
                    style: TextStyle(
                      fontSize: 14.5,
                      color: Colors.white.withValues(alpha: 0.78),
                    ),
                  ),
                  const SizedBox(height: 36),
                  SizedBox(
                    width: 220,
                    child: GradientActionButton(
                      label: '开始使用',
                      icon: Icons.rocket_launch_rounded,
                      height: 50,
                      onPressed: onStart,
                    ),
                  ),
                  const Spacer(flex: 2),
                  const Wrap(
                    spacing: 16,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      _FeatureChip(icon: Icons.bolt_rounded, text: '极速传输'),
                      _FeatureChip(icon: Icons.wifi_tethering, text: '自动发现'),
                      _FeatureChip(
                          icon: Icons.verified_user_outlined, text: '安全可靠'),
                    ],
                  ),
                  const SizedBox(height: 28),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FeatureChip extends StatelessWidget {
  final IconData icon;
  final String text;

  const _FeatureChip({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: const Color(0xFF8CA8FF)),
        const SizedBox(width: 4),
        Text(
          text,
          style: TextStyle(
            fontSize: 12.5,
            color: Colors.white.withValues(alpha: 0.78),
          ),
        ),
      ],
    );
  }
}
