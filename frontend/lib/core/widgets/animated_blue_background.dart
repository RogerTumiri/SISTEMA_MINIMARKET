import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Layered Bézier waves painted independently of the login form.
/// No assets, network requests or gesture recognizers are involved.
class AnimatedBlueBackground extends StatefulWidget {
  const AnimatedBlueBackground({super.key, required this.child});

  final Widget child;

  @override
  State<AnimatedBlueBackground> createState() => _AnimatedBlueBackgroundState();
}

class _AnimatedBlueBackgroundState extends State<AnimatedBlueBackground>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;
  final _interaction = _WaveInteraction();
  final _clock = Stopwatch();
  late final _BlueWavePainter _painter;
  bool _reduceMotion = false;
  bool _visible = true;
  bool _tickerEnabled = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 28),
    );
    _painter = _BlueWavePainter(_controller, _interaction, _clock);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _syncAnimation();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _visible = state == AppLifecycleState.resumed;
    _syncAnimation();
  }

  void _syncAnimation() {
    _painter.reduceMotion = _reduceMotion;
    if (_visible && _tickerEnabled && !_reduceMotion) {
      _clock.start();
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop();
      _clock.stop();
      _interaction.clear();
    }
  }

  void _onPointer(PointerEvent event) {
    if (_reduceMotion || !_visible || !_tickerEnabled) return;
    _interaction.add(event.localPosition, _clock.elapsedMilliseconds);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    _interaction.dispose();
    _clock.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onHover: _onPointer,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _onPointer,
        onPointerMove: _onPointer,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: IgnorePointer(
                  child: ExcludeSemantics(
                    child: ClipRect(child: CustomPaint(painter: _painter)),
                  ),
                ),
              ),
            ),
            widget.child,
          ],
        ),
      ),
    );
  }
}

class _Ripple {
  const _Ripple(this.position, this.startedAt);
  final Offset position;
  final int startedAt;
}

class _WaveInteraction extends ChangeNotifier {
  final List<_Ripple> ripples = [];

  void add(Offset position, int time) {
    if (ripples.isNotEmpty &&
        (time - ripples.last.startedAt < 90 ||
            (position - ripples.last.position).distanceSquared < 400)) {
      return;
    }
    if (ripples.length == 6) ripples.removeAt(0);
    ripples.add(_Ripple(position, time));
    notifyListeners();
  }

  void clear() {
    ripples.clear();
    notifyListeners();
  }
}

class _BlueWavePainter extends CustomPainter {
  _BlueWavePainter(this.animation, this.interaction, this.clock)
      : super(repaint: Listenable.merge([animation, interaction]));

  final Animation<double> animation;
  final _WaveInteraction interaction;
  final Stopwatch clock;
  bool reduceMotion = false;
  final _path = Path();
  final _paint = Paint()..isAntiAlias = true;
  Size? _shaderSize;
  Shader? _navy, _fold, _blue, _cyan;
  final _ripplePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.2
    ..isAntiAlias = true;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final h = size.height;
    if (_shaderSize != size) {
      final rect = Offset.zero & size;
      _navy = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
        colors: [Color(0xFF061451), Color(0xFF102779), Color(0xFF102779)],
        stops: [0, .42, 1]).createShader(rect);
      _fold = const LinearGradient(begin: Alignment.centerLeft, end: Alignment.centerRight,
        colors: [Color(0xFF084F9E), Color(0xFF087BCC)]).createShader(rect);
      _blue = const LinearGradient(begin: Alignment.bottomLeft, end: Alignment.topRight,
        colors: [Color(0xFF0575BF), Color(0xFF078FD1), Color(0xFF079FDF)]).createShader(rect);
      _cyan = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
        colors: [Color(0xFF20BCEB), Color(0xFF0FBAEC)]).createShader(rect);
      _shaderSize = size;
    }
    // Sine waves match at the beginning/end of every cycle.
    final phase = reduceMotion ? 0.0 : animation.value * math.pi * 2;
    final dx = reduceMotion ? 0.0 : math.sin(phase) * w * .009;
    final dy = reduceMotion ? 0.0 : math.sin(phase + .8) * h * .011;

    _paint.shader = _navy;
    canvas.drawRect(Offset.zero & size, _paint);

    // Deep blue lower fold, visible between the two larger layers.
    _path
      ..reset()
      ..moveTo(0, 0)
      ..lineTo(w * .80, 0)
      ..cubicTo(w * .69, h * .34, w * .42 + dx, h * .29,
          w * .32, h * .48 + dy)
      ..cubicTo(w * .19, h * .65, w * .20, h * .85, w * .315, h)
      ..lineTo(0, h)
      ..close();
    _paint.shader = _fold;
    canvas.drawPath(_path, _paint);

    // Wide central curve, based on the supplied reference image.
    _path
      ..reset()
      ..moveTo(0, 0)
      ..lineTo(w * .82, 0)
      ..cubicTo(w * .75 + dx, h * .28, w * .61, h * .365 + dy,
          w * .47, h * .353)
      ..cubicTo(w * .30, h * .343 - dy, w * .16, h * .34,
          w * .112 + dx, h * .62)
      ..cubicTo(w * .083, h * .81, w * .098, h * .91, w * .162, h)
      ..lineTo(0, h)
      ..close();
    _paint.shader = _blue;
    canvas.drawPath(_path, _paint);

    // Cyan upper-left layer curls down along the left edge.
    _path
      ..reset()
      ..moveTo(0, 0)
      ..lineTo(w * .524, 0)
      ..cubicTo(w * .50, h * .245 + dy, w * .40 + dx, h * .231,
          w * .315, h * .236)
      ..cubicTo(w * .16, h * .226, w * .04 + dx, h * .40,
          w * .032, h * .66)
      ..cubicTo(w * .024, h * .84, w * .047, h * .94, w * .135, h)
      ..lineTo(0, h)
      ..close();
    _paint.shader = _cyan;
    canvas.drawPath(_path, _paint);

    if (reduceMotion) return;
    final now = clock.elapsedMilliseconds;
    for (final ripple in interaction.ripples) {
      final age = (now - ripple.startedAt) / 1800;
      if (age < 0 || age >= 1) continue;
      // Fade in as well as out, so new rings never appear abruptly.
      final opacity = math.sin(age * math.pi) * .12;
      _ripplePaint.color = Colors.white.withValues(alpha: opacity);
      canvas.drawCircle(ripple.position, 12 + age * 100, _ripplePaint);
      _ripplePaint.color = Colors.white.withValues(alpha: opacity * .45);
      canvas.drawCircle(ripple.position, 5 + age * 75, _ripplePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _BlueWavePainter oldDelegate) =>
      oldDelegate.animation != animation || oldDelegate.interaction != interaction;
}
