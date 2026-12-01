import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../navigation/app_modules.dart';
import '../theme/app_theme.dart';

/// La bolita se sumerge detrás de la curva y emerge con el nuevo icono, como
/// en Navigaion-flutter-main. La navegación no espera a que termine el movimiento.
class CurvedModuleNavigation extends StatefulWidget {
  const CurvedModuleNavigation(
      {super.key,
      required this.destinations,
      required this.selected,
      required this.onSelected})
      : assert(destinations.length > 0),
        assert(selected >= -1 && selected < destinations.length);

  final List<AppModule> destinations;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  State<CurvedModuleNavigation> createState() => _CurvedModuleNavigationState();
}

class _CurvedModuleNavigationState extends State<CurvedModuleNavigation>
    with SingleTickerProviderStateMixin {
  static const _duration = Duration(milliseconds: 420);
  static const _height = 92.0;
  static const _diameter = 54.0;
  late final AnimationController _motion;
  late double _fromPosition, _toPosition;
  double _fromDepth = 0;
  late int _fromIcon, _toIcon;

  double _position(int index) =>
      (index.clamp(0, widget.destinations.length - 1) + .5) /
      widget.destinations.length;

  @override
  void initState() {
    super.initState();
    _fromPosition = _toPosition = _position(widget.selected);
    _fromIcon =
        _toIcon = widget.selected.clamp(0, widget.destinations.length - 1);
    _motion = AnimationController(vsync: this, duration: _duration, value: 1);
  }

  ({double position, double depth, int icon}) get _frame {
    final progress = Curves.easeInOutCubic.transform(_motion.value);
    // Capturar también la profundidad permite redirigir un toque en pleno
    // movimiento sin devolver la bolita bruscamente a su posición elevada.
    final depth = progress < .5
        ? _fromDepth + (1 - _fromDepth) * progress * 2
        : (1 - progress) * 2;
    return (
      position: _fromPosition + (_toPosition - _fromPosition) * progress,
      depth: depth,
      icon: progress < .5 ? _fromIcon : _toIcon,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _motion.value = 1;
  }

  @override
  void didUpdateWidget(CurvedModuleNavigation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected == widget.selected &&
        oldWidget.destinations.length == widget.destinations.length) {
      return;
    }
    final frame = _frame;
    _toPosition = _position(widget.selected);
    _toIcon = widget.selected.clamp(0, widget.destinations.length - 1);
    _fromPosition = oldWidget.selected < 0 ? _toPosition : frame.position;
    _fromDepth = oldWidget.selected < 0 ? 1 : frame.depth;
    _fromIcon = frame.icon.clamp(0, widget.destinations.length - 1);
    if (widget.selected < 0 ||
        oldWidget.destinations.length != widget.destinations.length ||
        MediaQuery.disableAnimationsOf(context)) {
      _motion.value = 1;
    } else {
      _motion.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final active = widget.selected >= 0;
    return Material(
      key: const Key('mobile-navigation'),
      color: context.colors.surface,
      child: SafeArea(
        top: false,
        child: RepaintBoundary(
          child: SizedBox(
            height: _height,
            child: LayoutBuilder(builder: (_, box) {
              return ClipRect(
                child: ColoredBox(
                  color: context.colors.background,
                  child: AnimatedBuilder(
                    animation: _motion,
                    builder: (_, child) {
                      final frame = _frame;
                      final fraction =
                          rtl ? 1 - frame.position : frame.position;
                      return Stack(children: [
                        // Se pinta ANTES que la superficie: al bajar queda
                        // realmente oculta, y el cambio de icono no se ve.
                        if (active)
                          Positioned(
                            left: 0,
                            top: 0,
                            child: Transform.translate(
                              offset: Offset(
                                  fraction * box.maxWidth - _diameter / 2,
                                  frame.depth * 78),
                              child: ExcludeSemantics(
                                child: SizedBox(
                                  key: const Key('navigation-bubble'),
                                  width: _diameter,
                                  height: _diameter,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: AppColors.primary,
                                      shape: BoxShape.circle,
                                      boxShadow: [
                                        BoxShadow(
                                          color: AppColors.primary
                                              .withValues(alpha: .12),
                                          blurRadius: 10,
                                          offset: const Offset(0, 3),
                                        ),
                                      ],
                                    ),
                                    child: Icon(
                                      widget.destinations[frame.icon].icon,
                                      key: const Key('navigation-bubble-icon'),
                                      color: Colors.white,
                                      size: 27,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        Positioned.fill(
                          child: CustomPaint(
                              painter: _CurvePainter(
                                  fraction, active, context.colors.surface)),
                        ),
                        // Los iconos acompañan la curva; las etiquetas y áreas
                        // táctiles permanecen fijas para no perder ningún toque.
                        Positioned.fill(
                          child: ExcludeSemantics(
                            child: Row(
                              children: List.generate(
                                  widget.destinations.length, (i) {
                                final proximity = active
                                    ? (1 -
                                            (frame.position - _position(i))
                                                    .abs() *
                                                widget.destinations.length)
                                        .clamp(0.0, 1.0)
                                    : 0.0;
                                return Expanded(
                                  child: Align(
                                    alignment: Alignment.topCenter,
                                    child: Transform.translate(
                                      offset: Offset(0, 32 + proximity * 18),
                                      child: Opacity(
                                        opacity: (1 - proximity) *
                                            (active && i == frame.icon
                                                ? ((frame.depth - .6) / .4)
                                                    .clamp(0.0, 1.0)
                                                : 1),
                                        child: Icon(widget.destinations[i].icon,
                                            color: context.colors.textSecondary,
                                            size: 23),
                                      ),
                                    ),
                                  ),
                                );
                              }),
                            ),
                          ),
                        ),
                        child!,
                      ]);
                    },
                    // Solo se reconstruye al cambiar la selección, no en cada
                    // fotograma. El contenido del módulo no se anima ni recarga.
                    child: Row(
                      children: List.generate(widget.destinations.length, (i) {
                        final selected = i == widget.selected;
                        final module = widget.destinations[i];
                        return Expanded(
                          child: Semantics(
                            button: true,
                            selected: selected,
                            label: module.label,
                            excludeSemantics: true,
                            child: Tooltip(
                              message: module.label,
                              child: InkWell(
                                key: ValueKey('module-${module.route}'),
                                onTap: () => widget.onSelected(i),
                                borderRadius: BorderRadius.circular(16),
                                child: SizedBox(
                                  height: _height,
                                  child: Align(
                                    alignment: Alignment.bottomCenter,
                                    child: Padding(
                                      padding:
                                          const EdgeInsets.fromLTRB(2, 0, 2, 9),
                                      child: Text(
                                          module.route == '/ai'
                                              ? 'Demanda'
                                              : module.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: selected
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                            color: selected
                                                ? context.colors.primaryInk
                                                : context.colors.textSecondary,
                                          )),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}

class _CurvePainter extends CustomPainter {
  const _CurvePainter(this.position, this.active, this.color);
  final Color color;
  final double position;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    const top = 24.0;
    final center = size.width * position;
    final halfWidth = math.min(78.0, size.width * .2);
    final path = Path()..moveTo(0, top);
    if (active) {
      path.lineTo(center - halfWidth, top);
      path.cubicTo(center - halfWidth * .3, top + 4, center - halfWidth * .5,
          top + 46, center, top + 46);
      path.cubicTo(center + halfWidth * .5, top + 46, center + halfWidth * .3,
          top + 4, center + halfWidth, top);
    }
    path.lineTo(size.width, top);
    path.lineTo(size.width, size.height);
    path.lineTo(0, size.height);
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_CurvePainter old) =>
      old.position != position || old.active != active || old.color != color;
}
