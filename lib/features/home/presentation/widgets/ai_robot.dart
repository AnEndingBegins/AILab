import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A friendly custom-painted robot for the home hero. Tap to wave and greet.
class AiRobot extends StatefulWidget {
  const AiRobot({
    super.key,
    this.width = 156,
    this.height = 200,
    this.runStartOffset = const Offset(-150, -35),
  });

  final double width;
  final double height;
  final Offset runStartOffset;

  @override
  State<AiRobot> createState() => _AiRobotState();
}

class _AiRobotState extends State<AiRobot> with TickerProviderStateMixin {
  late final AnimationController _blink = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  Timer? _blinkTimer;
  late final AnimationController _run = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1450),
    value: 1,
  );
  Timer? _runTimer;
  late final AnimationController _jump = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  Timer? _jumpTimer;
  late final AnimationController _wave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
  );
  Timer? _greetingTimer;
  bool _showGreeting = false;

  @override
  void initState() {
    super.initState();
    _run.forward(from: 0);
    _runTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted && TickerMode.valuesOf(context).enabled) {
        _run.forward(from: 0);
      }
    });
    _scheduleJump();
    _blinkTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted && TickerMode.valuesOf(context).enabled) {
        _blink.forward(from: 0);
      }
    });
  }

  void _scheduleJump() {
    _jumpTimer = Timer(const Duration(seconds: 15), _tryJump);
  }

  void _tryJump() {
    if (!mounted) return;
    if (!TickerMode.valuesOf(context).enabled || _run.isAnimating) {
      // Keep the jump visible and distinct from running; retry shortly.
      _jumpTimer = Timer(const Duration(milliseconds: 200), _tryJump);
      return;
    }
    _jump.forward(from: 0);
    _scheduleJump();
  }

  void _greet() {
    _greetingTimer?.cancel();
    _wave.forward(from: 0);
    setState(() => _showGreeting = true);
    _greetingTimer = Timer(const Duration(milliseconds: 2600), () {
      if (mounted) setState(() => _showGreeting = false);
    });
  }

  @override
  void dispose() {
    _greetingTimer?.cancel();
    _runTimer?.cancel();
    _blinkTimer?.cancel();
    _jumpTimer?.cancel();
    _blink.dispose();
    _jump.dispose();
    _run.dispose();
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '可点击的智能机器人',
    hint: '点击后机器人会挥手打招呼',
    child: GestureDetector(
      onTap: _greet,
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: Listenable.merge([_blink, _wave, _run, _jump]),
            builder: (context, _) {
              final progress = Curves.easeInOutCubic.transform(_run.value);
              final offset = widget.runStartOffset * (1 - progress);
              final jumpHeight = Curves.easeInOutCubic.transform(_jump.value);
              return Transform.translate(
                key: const ValueKey('ai-guide-jump-translation'),
                offset: Offset(0, -math.sin(jumpHeight * math.pi) * 48),
                child: Transform.translate(
                  key: const ValueKey('ai-guide-run-translation'),
                  offset: offset,
                  child: Transform.rotate(
                    angle: _run.isAnimating
                        ? math.sin(_run.value * math.pi * 12) * .035
                        : 0,
                    child: Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.center,
                      children: [
                        CustomPaint(
                          size: Size(widget.width, widget.height),
                          painter: _RobotPainter(
                            blinkT: _blink.value,
                            waveT: _wave.value,
                            runT: _run.value,
                            isRunning: _run.isAnimating,
                          ),
                        ),
                        Positioned(
                          top: 10,
                          right: 98,
                          child: AnimatedOpacity(
                            opacity: _showGreeting ? 1 : 0,
                            duration: const Duration(milliseconds: 180),
                            child: AnimatedScale(
                              scale: _showGreeting ? 1 : .82,
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutBack,
                              alignment: Alignment.bottomLeft,
                              child: IgnorePointer(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(15),
                                    boxShadow: const [
                                      BoxShadow(
                                        color: Color(0x30102135),
                                        blurRadius: 14,
                                        offset: Offset(0, 5),
                                      ),
                                    ],
                                  ),
                                  child: const Text(
                                    '嗨！今天想体验什么？',
                                    style: TextStyle(
                                      color: Color(0xFF183548),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ),
  );
}

class _RobotPainter extends CustomPainter {
  const _RobotPainter({
    required this.blinkT,
    required this.waveT,
    required this.runT,
    required this.isRunning,
  });

  final double blinkT;
  final double waveT;
  final double runT;
  final bool isRunning;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 180, size.height / 220);
    final stride = isRunning ? math.sin(runT * math.pi * 12) : 0.0;
    final bob = isRunning ? stride.abs() * -3.5 : 0.0;

    // Soft grounding shadow keeps the character visually anchored.
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(91, 210), width: 94, height: 13),
      Paint()..color = const Color(0x55061529),
    );
    canvas.save();
    canvas.translate(0, bob);

    // Legs and boots, with a small running stride.
    final legPaint = Paint()
      ..color = const Color(0xFFB8D9E3)
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round;
    final leftFoot = Offset(72 + stride * 12, 194 - stride.abs() * 5);
    final rightFoot = Offset(109 - stride * 12, 194 - stride.abs() * 5);
    canvas.drawLine(const Offset(77, 164), leftFoot, legPaint);
    canvas.drawLine(const Offset(105, 164), rightFoot, legPaint);
    final bootPaint = Paint()..color = const Color(0xFFECFFF9);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(leftFoot.dx - 14, leftFoot.dy - 1, 27, 12),
        const Radius.circular(6),
      ),
      bootPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(rightFoot.dx - 12, rightFoot.dy - 1, 27, 12),
        const Radius.circular(6),
      ),
      bootPaint,
    );
    canvas.drawLine(
      Offset(leftFoot.dx - 8, leftFoot.dy + 2),
      Offset(leftFoot.dx + 6, leftFoot.dy + 2),
      Paint()
        ..color = const Color(0xFF38BFAE)
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      Offset(rightFoot.dx - 5, rightFoot.dy + 2),
      Offset(rightFoot.dx + 9, rightFoot.dy + 2),
      Paint()
        ..color = const Color(0xFF38BFAE)
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );

    // Arms behind the body. Shoulder caps and hands add depth.
    final armPaint = Paint()
      ..color = const Color(0xFFE8F7F5)
      ..strokeWidth = 15
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      const Offset(56, 119),
      Offset(43 - stride * 5, 145 + stride * 4),
      armPaint,
    );
    canvas.drawCircle(
      Offset(43 - stride * 5, 148 + stride * 4),
      7,
      Paint()..color = const Color(0xFF42CBB5),
    );
    final wave = math.sin(waveT * math.pi * 5) * .33 * (1 - waveT);
    canvas.save();
    canvas.translate(126, 116);
    canvas.rotate(waveT > 0 && waveT < 1 ? -.85 + wave : .10);
    canvas.drawLine(Offset.zero, const Offset(10, 29), armPaint);
    canvas.drawCircle(
      const Offset(11, 34),
      7,
      Paint()..color = const Color(0xFF42CBB5),
    );
    canvas.restore();
    canvas.drawCircle(
      const Offset(55, 119),
      10,
      Paint()..color = const Color(0xFF94EBDD),
    );
    canvas.drawCircle(
      const Offset(125, 116),
      10,
      Paint()..color = const Color(0xFF94EBDD),
    );

    // Rounded torso armor with inset panel, seam and illuminated emblem.
    final bodyRect = const Rect.fromLTWH(53, 105, 77, 69);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        bodyRect.shift(const Offset(0, 3)),
        const Radius.circular(25),
      ),
      Paint()..color = const Color(0xFF092B3B).withValues(alpha: .38),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(bodyRect, const Radius.circular(25)),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFBFFFE), Color(0xFFCBEDE8)],
        ).createShader(bodyRect),
    );
    final chestPanel = RRect.fromRectAndRadius(
      const Rect.fromLTWH(70, 116, 44, 43),
      const Radius.circular(15),
    );
    canvas.drawRRect(chestPanel, Paint()..color = const Color(0xFF1B5362));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(73, 119, 38, 37),
        const Radius.circular(12),
      ),
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF286779), Color(0xFF123B52)],
        ).createShader(const Rect.fromLTWH(73, 119, 38, 37)),
    );
    canvas.drawCircle(
      const Offset(92, 137),
      8,
      Paint()..color = const Color(0xFF37D9C1).withValues(alpha: .2),
    );
    canvas.drawCircle(
      const Offset(92, 137),
      4,
      Paint()..color = const Color(0xFF78FFE2),
    );
    canvas.drawLine(
      const Offset(62, 162),
      const Offset(121, 162),
      Paint()
        ..color = const Color(0xFF63CBB9)
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(78, 99, 28, 14),
        const Radius.circular(6),
      ),
      Paint()..color = const Color(0xFFBCEBE2),
    );

    // Side ear modules and a short, luminous antenna.
    final ear = Paint()..color = const Color(0xFF68DCC8);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(28, 54, 19, 39),
        const Radius.circular(9),
      ),
      ear,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(133, 54, 19, 39),
        const Radius.circular(9),
      ),
      ear,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(33, 61, 9, 25),
        const Radius.circular(5),
      ),
      Paint()..color = const Color(0xFF208C91),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(138, 61, 9, 25),
        const Radius.circular(5),
      ),
      Paint()..color = const Color(0xFF208C91),
    );
    canvas.drawLine(
      const Offset(90, 39),
      const Offset(90, 27),
      Paint()
        ..color = const Color(0xFFB5F9EA)
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      const Offset(90, 23),
      8,
      Paint()..color = const Color(0xFF35D8BF),
    );
    canvas.drawCircle(
      const Offset(87, 20),
      2.5,
      Paint()..color = Colors.white.withValues(alpha: .9),
    );

    // Big rounded glass face, subtle reflections and friendly animated eyes.
    final head = RRect.fromRectAndRadius(
      const Rect.fromLTWH(39, 37, 102, 79),
      const Radius.circular(32),
    );
    canvas.drawRRect(head, Paint()..color = const Color(0xFFBDF8EA));
    final visorRect = const Rect.fromLTWH(45, 43, 90, 67);
    canvas.drawRRect(
      RRect.fromRectAndRadius(visorRect, const Radius.circular(27)),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF28677A), Color(0xFF102E49)],
        ).createShader(visorRect),
    );
    canvas.drawArc(
      const Rect.fromLTWH(53, 47, 52, 23),
      math.pi * 1.05,
      math.pi * .55,
      false,
      Paint()
        ..color = Colors.white.withValues(alpha: .12)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
    final eyeHeight = 15 * (1 - math.sin(blinkT * math.pi) * .9);
    for (final x in const [70.0, 110.0]) {
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, 75), width: 13, height: eyeHeight),
        Paint()..color = const Color(0xFF70FFE5),
      );
      canvas.drawCircle(
        Offset(x - 2, 72),
        2.2,
        Paint()..color = Colors.white.withValues(alpha: .88),
      );
    }
    canvas.drawArc(
      const Rect.fromLTWH(79, 82, 22, 14),
      .18,
      math.pi - .36,
      false,
      Paint()
        ..color = const Color(0xFF68E6D0)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      const Offset(52, 92),
      3.5,
      Paint()..color = const Color(0xFF53DCC8),
    );
    canvas.drawCircle(
      const Offset(128, 92),
      3.5,
      Paint()..color = const Color(0xFF53DCC8),
    );

    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _RobotPainter oldDelegate) =>
      oldDelegate.blinkT != blinkT ||
      oldDelegate.waveT != waveT ||
      oldDelegate.runT != runT ||
      oldDelegate.isRunning != isRunning;
}
