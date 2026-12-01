import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Piezas visuales "Soft UI" compartidas por Predicción de demanda y
/// Configuración: superficies redondeadas con sombras suaves, insignias de
/// ícono y un selector segmentado con contadores.

bool reducedMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

Duration softDuration(BuildContext context, [int ms = 220]) =>
    reducedMotion(context) ? Duration.zero : Duration(milliseconds: ms);

/// Sombras de profundidad: luz arriba a la izquierda y sombra azulada abajo.
List<BoxShadow> softShadows(BuildContext context, {bool raised = false}) {
  final dark = context.colors.dark;
  if (dark) {
    return [
      BoxShadow(
          color: Colors.black.withValues(alpha: raised ? .42 : .30),
          blurRadius: raised ? 26 : 18,
          offset: Offset(0, raised ? 12 : 8)),
    ];
  }
  return [
    BoxShadow(
        color: const Color(0xFF8FA3C8).withValues(alpha: raised ? .34 : .22),
        blurRadius: raised ? 30 : 22,
        offset: Offset(0, raised ? 14 : 9)),
    const BoxShadow(
        color: Color(0xE6FFFFFF), blurRadius: 18, offset: Offset(-6, -6)),
  ];
}

/// Superficie principal. Con [hover] se eleva levemente bajo el puntero.
class SoftCard extends StatefulWidget {
  const SoftCard(
      {super.key,
      required this.child,
      this.padding = const EdgeInsets.all(22),
      this.radius = 24,
      this.hover = false,
      this.color});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool hover;
  final Color? color;
  @override
  State<SoftCard> createState() => _SoftCardState();
}

class _SoftCardState extends State<SoftCard> {
  bool _over = false;
  @override
  Widget build(BuildContext context) {
    final raised = widget.hover && _over;
    final card = AnimatedContainer(
        duration: softDuration(context, 200),
        curve: Curves.easeOutCubic,
        transform: Matrix4.translationValues(0, raised ? -2 : 0, 0),
        padding: widget.padding,
        decoration: BoxDecoration(
            color: widget.color ?? context.colors.surface,
            borderRadius: BorderRadius.circular(widget.radius),
            border: Border.all(
                color: context.colors.dark
                    ? context.colors.border.withValues(alpha: .7)
                    : Colors.white.withValues(alpha: .9)),
            boxShadow: softShadows(context, raised: raised)),
        // Material propio: los ListTile/ExpansionTile pintan su tinta encima.
        child: Material(type: MaterialType.transparency, child: widget.child));
    if (!widget.hover) return card;
    return MouseRegion(
        onEnter: (_) => setState(() => _over = true),
        onExit: (_) => setState(() => _over = false),
        child: card);
  }
}

/// Bloque interior hundido (fondo un tono más oscuro que la tarjeta).
class SoftInset extends StatelessWidget {
  const SoftInset(
      {super.key,
      required this.child,
      this.padding = const EdgeInsets.all(14),
      this.radius = 18});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  @override
  Widget build(BuildContext context) => Container(
      padding: padding,
      decoration: BoxDecoration(
          color: context.colors.dark
              ? context.colors.background.withValues(alpha: .55)
              : const Color(0xFFF1F4FA),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
              color: context.colors.dark
                  ? context.colors.border.withValues(alpha: .5)
                  : const Color(0xFFE6EBF4))),
      child: Material(type: MaterialType.transparency, child: child));
}

/// Cuadrado con degradado y un ícono blanco, como en los KPI de referencia.
class SoftIconBadge extends StatelessWidget {
  const SoftIconBadge(this.icon,
      {super.key, this.color = AppColors.primary, this.size = 44});
  final IconData icon;
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.lerp(color, Colors.white, .22)!,
                color,
              ]),
          borderRadius: BorderRadius.circular(size * .32),
          boxShadow: [
            BoxShadow(
                color: color.withValues(alpha: .32),
                blurRadius: 14,
                offset: const Offset(0, 6))
          ]),
      child: Icon(icon, color: Colors.white, size: size * .5));
}

/// Etiqueta redondeada de estado.
class SoftPill extends StatelessWidget {
  const SoftPill(this.text,
      {super.key, required this.color, this.icon, this.dense = false});
  final String text;
  final Color color;
  final IconData? icon;
  final bool dense;
  @override
  Widget build(BuildContext context) => Container(
      padding: EdgeInsets.symmetric(
          horizontal: dense ? 9 : 12, vertical: dense ? 4 : 6),
      decoration: BoxDecoration(
          color: color.withValues(alpha: context.colors.dark ? .20 : .12),
          borderRadius: BorderRadius.circular(30)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[
          Icon(icon, size: dense ? 13 : 15, color: color),
          const SizedBox(width: 5),
        ],
        Flexible(
            child: Text(text,
                style: TextStyle(
                    color: color,
                    fontSize: dense ? 11 : 12,
                    fontWeight: FontWeight.w700))),
      ]));
}

class SoftSegment<T> {
  const SoftSegment(this.value, this.label,
      {this.count, this.color, this.icon});
  final T value;
  final String label;
  final int? count;
  final Color? color;
  final IconData? icon;
}

/// Control segmentado con contador; se desplaza en horizontal si no cabe.
class SoftSegmentedFilter<T> extends StatelessWidget {
  const SoftSegmentedFilter(
      {super.key,
      required this.segments,
      required this.selected,
      required this.onChanged,
      this.keyPrefix = 'filter'});
  final List<SoftSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;
  final String keyPrefix;
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
        container: true,
        label: 'Filtro',
        child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                    color: colors.dark
                        ? colors.background.withValues(alpha: .6)
                        : const Color(0xFFEDF1F8),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                        color: colors.dark
                            ? colors.border.withValues(alpha: .6)
                            : const Color(0xFFE2E8F2))),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  for (final s in segments)
                    _Segment<T>(
                        key: Key('$keyPrefix-${s.value}'),
                        segment: s,
                        active: s.value == selected,
                        onTap: () => onChanged(s.value)),
                ]))));
  }
}

class _Segment<T> extends StatefulWidget {
  const _Segment(
      {super.key,
      required this.segment,
      required this.active,
      required this.onTap});
  final SoftSegment<T> segment;
  final bool active;
  final VoidCallback onTap;
  @override
  State<_Segment<T>> createState() => _SegmentState<T>();
}

class _SegmentState<T> extends State<_Segment<T>> {
  bool _over = false;
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final s = widget.segment;
    final accent = s.color ?? colors.primaryInk;
    final active = widget.active;
    return Semantics(
        button: true,
        selected: active,
        label: '${s.label}${s.count == null ? '' : ', ${s.count}'}',
        excludeSemantics: true,
        child: Material(
            type: MaterialType.transparency,
            child: InkWell(
                onTap: widget.onTap,
                onHover: (v) => setState(() => _over = v),
                onFocusChange: (v) => setState(() => _over = v),
                borderRadius: BorderRadius.circular(14),
                splashColor: accent.withValues(alpha: .08),
                highlightColor: Colors.transparent,
                hoverColor: Colors.transparent,
                focusColor: Colors.transparent,
                child: AnimatedContainer(
                    duration: softDuration(context, 220),
                    curve: Curves.easeOutCubic,
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    padding: MediaQuery.sizeOf(context).width < 600
                        ? const EdgeInsets.symmetric(horizontal: 10, vertical: 6)
                        : const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    decoration: BoxDecoration(
                        color: active
                            ? colors.surface
                            : _over
                                ? colors.surface.withValues(alpha: .55)
                                : Colors.transparent,
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: active
                            ? [
                                BoxShadow(
                                    color: (colors.dark
                                            ? Colors.black
                                            : const Color(0xFF8FA3C8))
                                        .withValues(alpha: .28),
                                    blurRadius: 12,
                                    offset: const Offset(0, 4))
                              ]
                            : const []),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (s.color != null) ...[
                        Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                                color: s.color, shape: BoxShape.circle)),
                        const SizedBox(width: 7),
                      ] else if (s.icon != null) ...[
                        Icon(s.icon,
                            size: 15,
                            color: active ? accent : colors.textSecondary),
                        const SizedBox(width: 6),
                      ],
                      Text(s.label,
                          style: TextStyle(
                              fontSize:
                                  MediaQuery.sizeOf(context).width < 600 ? 12 : 13,
                              fontWeight:
                                  active ? FontWeight.w700 : FontWeight.w500,
                              color: active
                                  ? colors.textPrimary
                                  : colors.textSecondary)),
                      if (s.count != null) ...[
                        const SizedBox(width: 7),
                        AnimatedContainer(
                            duration: softDuration(context, 220),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                                color: active
                                    ? accent.withValues(alpha: .15)
                                    : colors.border.withValues(alpha: .6),
                                borderRadius: BorderRadius.circular(10)),
                            child: Text('${s.count}',
                                style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: active
                                        ? accent
                                        : colors.textSecondary))),
                      ],
                    ])))));
  }
}

/// Campo de búsqueda redondeado.
class SoftSearchField extends StatelessWidget {
  const SoftSearchField(
      {super.key, required this.hint, required this.onChanged, this.fieldKey});
  final String hint;
  final ValueChanged<String> onChanged;
  final Key? fieldKey;
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final phone = MediaQuery.sizeOf(context).width < 600;
    return TextField(
        key: fieldKey,
        onChanged: onChanged,
        style: TextStyle(fontSize: phone ? 13.5 : 14),
        decoration: InputDecoration(
            hintText: hint,
            hintStyle: phone ? const TextStyle(fontSize: 13) : null,
            isDense: phone,
            prefixIcon: Icon(Icons.search_rounded,
                color: colors.textSecondary, size: phone ? 19 : 24),
            filled: true,
            fillColor: colors.dark
                ? colors.background.withValues(alpha: .6)
                : const Color(0xFFF1F4FA),
            contentPadding: EdgeInsets.symmetric(
                horizontal: phone ? 12 : 16, vertical: phone ? 11 : 14),
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(
                    color: colors.dark
                        ? colors.border.withValues(alpha: .6)
                        : const Color(0xFFE2E8F2))),
            enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(
                    color: colors.dark
                        ? colors.border.withValues(alpha: .6)
                        : const Color(0xFFE2E8F2))),
            focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(color: colors.primaryInk, width: 1.6))));
  }
}

/// Estado vacío para listas filtradas.
class SoftEmptyState extends StatelessWidget {
  const SoftEmptyState(
      {super.key,
      required this.icon,
      required this.title,
      required this.message,
      this.action});
  final IconData icon;
  final String title, message;
  final Widget? action;
  @override
  Widget build(BuildContext context) => SoftCard(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      child: Column(children: [
        SoftIconBadge(icon, size: 54, color: AppColors.secondary),
        const SizedBox(height: 16),
        Text(title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text(message,
            textAlign: TextAlign.center,
            style: TextStyle(color: context.colors.textSecondary)),
        if (action != null) ...[const SizedBox(height: 16), action!],
      ]));
}
