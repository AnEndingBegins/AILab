import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class StartupPage extends StatefulWidget {
  const StartupPage({super.key});
  @override
  State<StartupPage> createState() => _StartupPageState();
}

class _StartupPageState extends State<StartupPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  )..forward();
  late final Animation<double> _reveal = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );
  bool _navigationScheduled = false;

  void _goHome() {
    if (!mounted || _navigationScheduled) return;
    _navigationScheduled = true;
    context.go('/home');
  }

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(const Duration(milliseconds: 1850), _goHome);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) && !_navigationScheduled) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _goHome());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF071522),
    body: AnimatedBuilder(
      animation: _reveal,
      builder: (context, _) => Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0, -.12),
                radius: 1.08,
                colors: [
                  const Color(0xFF164C55).withValues(alpha: .6 * _reveal.value),
                  const Color(0xFF071522),
                  const Color(0xFF050D17),
                ],
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                const Spacer(),
                Center(
                  child: SizedBox(
                    width: 264,
                    height: 264,
                    child: CustomPaint(
                      painter: _OrbitPainter(_reveal.value),
                      child: Center(
                        child: Transform.scale(
                          scale: .76 + .24 * _reveal.value,
                          child: Container(
                            width: 112,
                            height: 112,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: const LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  Color(0xFF7BF0D1),
                                  Color(0xFF1A8A88),
                                  Color(0xFF14384C),
                                ],
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(
                                    0xFF58E6CF,
                                  ).withValues(alpha: .38 * _reveal.value),
                                  blurRadius: 54,
                                  spreadRadius: 8,
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.auto_awesome_rounded,
                              size: 47,
                              color: Color(0xFF071522),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 42),
                Opacity(
                  opacity: _reveal.value,
                  child: const Column(
                    children: [
                      Text(
                        'LOCAL INTELLIGENCE',
                        style: TextStyle(
                          color: Color(0xFF82E9D5),
                          fontSize: 11,
                          letterSpacing: 4,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      SizedBox(height: 14),
                      Text(
                        '本地 AI 实验室',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 30,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1,
                        ),
                      ),
                      SizedBox(height: 10),
                      Text(
                        '让智能，留在你的设备里',
                        style: TextStyle(
                          color: Color(0xFF9CB0BD),
                          fontSize: 14,
                          letterSpacing: 1,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.only(bottom: 36),
                  child: Column(
                    children: [
                      SizedBox(
                        width: 38,
                        height: 2,
                        child: LinearProgressIndicator(
                          value: _reveal.value,
                          backgroundColor: const Color(0xFF25404E),
                          color: const Color(0xFF74E5CF),
                        ),
                      ),
                      const SizedBox(height: 13),
                      const Text(
                        'PRIVATE · OFFLINE · YOURS',
                        style: TextStyle(
                          color: Color(0xFF66808F),
                          fontSize: 9,
                          letterSpacing: 2,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _OrbitPainter extends CustomPainter {
  const _OrbitPainter(this.progress);
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var i = 0; i < 3; i++) {
      paint.color = const Color(
        0xFF8CEEDB,
      ).withValues(alpha: (.12 + i * .045) * progress);
      canvas.drawCircle(center, 74 + i * 23, paint);
    }
    final angle = progress * math.pi * 1.65;
    canvas.drawCircle(
      Offset(
        center.dx + 120 * math.cos(angle),
        center.dy + 120 * math.sin(angle),
      ),
      3.5,
      Paint()..color = const Color(0xFFA8FFE9).withValues(alpha: progress),
    );
  }

  @override
  bool shouldRepaint(covariant _OrbitPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
