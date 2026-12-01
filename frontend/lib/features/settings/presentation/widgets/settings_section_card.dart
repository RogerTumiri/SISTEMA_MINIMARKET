import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/soft_ui.dart';

/// Max width for forms inside settings cards: keeps labels and fields aligned
/// instead of stretching across wide monitors.
const double settingsFormMaxWidth = 560;

/// Tarjeta de Configuración (estilo Soft UI): ícono, título, descripción breve,
/// contenido y acciones alineadas al final.
class SettingsSectionCard extends StatelessWidget {
  const SettingsSectionCard({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    required this.child,
    this.trailing,
    this.actions = const [],
    this.color = AppColors.primary,
  });

  final IconData icon;
  final String title, description;
  final Widget child;
  final Widget? trailing;
  final List<Widget> actions;
  final Color color;

  @override
  Widget build(BuildContext context) => SoftCard(
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // En tarjetas angostas el elemento final pasa debajo del texto.
          LayoutBuilder(builder: (context, box) {
            final narrow = box.maxWidth < 420;
            return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SoftIconBadge(icon, color: color, size: 42),
                  const SizedBox(width: 14),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(title,
                            style: const TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -.2)),
                        const SizedBox(height: 2),
                        Text(description,
                            style: TextStyle(
                                fontSize: 12.5,
                                color: context.colors.textSecondary)),
                        if (trailing != null && narrow) ...[
                          const SizedBox(height: 8),
                          trailing!,
                        ],
                      ])),
                  if (trailing != null && !narrow) ...[
                    const SizedBox(width: 8),
                    trailing!,
                  ],
                ]);
          }),
          const SizedBox(height: 18),
          child,
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 18),
            Wrap(
                alignment: WrapAlignment.end,
                spacing: 10,
                runSpacing: 8,
                children: actions),
          ],
        ]),
      );
}

/// Two-column row on wide cards, stacked on narrow ones.
class SettingsFieldPair extends StatelessWidget {
  const SettingsFieldPair(
      {super.key, required this.first, required this.second});
  final Widget first, second;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
      builder: (_, box) => box.maxWidth >= 440
          ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: first),
              const SizedBox(width: 12),
              Expanded(child: second),
            ])
          : Column(children: [first, const SizedBox(height: 12), second]));
}

/// Label / value line for read-only information.
class SettingsInfoRow extends StatelessWidget {
  const SettingsInfoRow(this.icon, this.label, this.value, {super.key});
  final IconData icon;
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                  color: context.colors.primary50,
                  borderRadius: BorderRadius.circular(10)),
              child: Icon(icon, size: 16, color: context.colors.primaryInk)),
          const SizedBox(width: 12),
          SizedBox(
              width: 92,
              child: Text(label,
                  style: TextStyle(
                      fontSize: 13, color: context.colors.textSecondary))),
          Expanded(
              child: Text(value,
                  style: const TextStyle(
                      fontSize: 13.5, fontWeight: FontWeight.w700))),
        ]),
      );
}

/// Grupo desplegable para opciones avanzadas dentro de una tarjeta.
class SettingsAdvanced extends StatelessWidget {
  const SettingsAdvanced(
      {super.key, required this.title, required this.children, this.subtitle});
  final String title;
  final String? subtitle;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => SoftInset(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      radius: 16,
      child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
              key: PageStorageKey(title),
              tilePadding: EdgeInsets.zero,
              leading: Icon(Icons.tune_rounded,
                  size: 19, color: context.colors.primaryInk),
              title: Text(title,
                  style: const TextStyle(
                      fontSize: 13.5, fontWeight: FontWeight.w700)),
              subtitle: subtitle == null
                  ? null
                  : Text(subtitle!,
                      style: TextStyle(
                          fontSize: 12, color: context.colors.textSecondary)),
              childrenPadding: const EdgeInsets.only(bottom: 14),
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              children: children)));
}
