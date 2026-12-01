import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../providers/auth_provider.dart';

/// Shared selection for login and the explicit branch-change dialog.
class BranchSelector extends StatelessWidget {
  const BranchSelector(
      {super.key,
      required this.items,
      required this.selected,
      required this.onChanged,
      this.active});
  final List<Map<String, dynamic>> items;
  final String? selected, active;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final columns = MediaQuery.sizeOf(context).width >= 400 ? 2 : 1;
    final cards = <Widget>[
      for (final item in items)
        Semantics(
          selected: selected == item['id'],
          button: true,
          child: Material(
            color: selected == item['id']
                ? context.colors.primary50
                : context.colors.background,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              key: ValueKey('branch-${item['id']}'),
              borderRadius: BorderRadius.circular(14),
              onTap: onChanged == null
                  ? null
                  : () => onChanged!(item['id'] as String),
              child: AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 140),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                        width: selected == item['id'] ? 1.5 : 1,
                        color: selected == item['id']
                            ? context.colors.primaryInk
                            : context.colors.border)),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Icon(Icons.storefront_rounded,
                            size: 22, color: context.colors.primaryInk),
                        const Spacer(),
                        Icon(
                            selected == item['id']
                                ? Icons.check_circle_rounded
                                : Icons.radio_button_unchecked,
                            size: 18,
                            color: selected == item['id']
                                ? context.colors.primaryInk
                                : context.colors.textSecondary)
                      ]),
                      const SizedBox(height: 10),
                      Text(item['nombre'] as String,
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 16)),
                      const SizedBox(height: 3),
                      Text(
                          active == item['id']
                              ? 'Sucursal actual'
                              : selected == item['id']
                                  ? 'Seleccionada'
                                  : 'Seleccionar',
                          style: Theme.of(context).textTheme.labelSmall),
                    ]),
              ),
            ),
          ),
        ),
    ];
    return Column(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < cards.length; i += columns)
        Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: cards[i]),
              if (columns == 2) ...[
                const SizedBox(width: 10),
                Expanded(
                    child: i + 1 < cards.length
                        ? cards[i + 1]
                        : const SizedBox.shrink())
              ],
            ])),
    ]);
  }
}

Future<void> showBranchSwitcher(BuildContext context, String currentId) =>
    showDialog<void>(
        context: context, builder: (_) => _BranchDialog(currentId: currentId));

class _BranchDialog extends ConsumerStatefulWidget {
  const _BranchDialog({required this.currentId});
  final String currentId;
  @override
  ConsumerState<_BranchDialog> createState() => _BranchDialogState();
}

class _BranchDialogState extends ConsumerState<_BranchDialog> {
  String? selected;
  bool busy = false;
  String? error;
  @override
  Widget build(BuildContext context) {
    final branches = ref.watch(branchesProvider);
    final id = selected ?? widget.currentId;
    final name = branches.asData?.value
            .where((b) => b['id'] == id)
            .firstOrNull?['nombre'] ??
        '';
    return PopScope(
        canPop: !busy,
        child: AlertDialog(
          scrollable: true,
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          title: const Text('Cambiar sucursal'),
          content: SizedBox(
              width: 440,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('Elige dónde continuar'),
                    const SizedBox(height: 16),
                    branches.when(
                        loading: () => const LinearProgressIndicator(),
                        error: (_, __) => TextButton.icon(
                            onPressed: () => ref.invalidate(branchesProvider),
                            icon: const Icon(Icons.refresh),
                            label: const Text(
                                'No se pudieron cargar. Reintentar')),
                        data: (items) => BranchSelector(
                            items: items,
                            selected: id,
                            active: widget.currentId,
                            onChanged: busy
                                ? null
                                : (value) => setState(() => selected = value))),
                    const SizedBox(height: 18),
                    const Text(
                        'Ingresarás con tus credenciales en la sucursal elegida. Cada sucursal tiene sus propios productos, ventas y caja.'),
                    const SizedBox(height: 10),
                    const Text(
                        'Al continuar se cierra esta sesión y se descartan el carrito y los formularios sin guardar. La caja abierta se mantiene en su sucursal.',
                        style: TextStyle(fontSize: 12)),
                    if (error != null)
                      Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(error!,
                              style: const TextStyle(color: AppColors.error))),
                  ])),
          actions: [
            TextButton(
                onPressed: busy ? null : () => Navigator.pop(context),
                child: const Text('Cancelar')),
            FilledButton(
                onPressed: busy || id == widget.currentId || !branches.hasValue
                    ? null
                    : () async {
                        setState(() => busy = true);
                        try {
                          await ref
                              .read(authProvider.notifier)
                              .prepareBranchLogin(id);
                          if (context.mounted) Navigator.pop(context);
                        } catch (_) {
                          if (mounted) {
                            setState(() {
                              busy = false;
                              error =
                                  'No se pudo cambiar la sesión. Intenta nuevamente.';
                            });
                          }
                        }
                      },
                child: busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(id == widget.currentId
                        ? 'Elige otra sucursal'
                        : 'Continuar en $name')),
          ],
        ));
  }
}
