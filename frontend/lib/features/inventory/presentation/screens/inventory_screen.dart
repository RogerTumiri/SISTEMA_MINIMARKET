import 'package:go_router/go_router.dart';
import '../../../../core/widgets/expiry_notifications.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/network/business_revision.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/error_handler.dart';

final inventoryAjustesProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  ref.watch(businessRevisionProvider);
  final dio = ref.watch(dioProvider);
  final resp = await dio.get('${ApiConstants.inventario}/ajustes');
  return List<Map<String, dynamic>>.from(resp.data['data'] as List);
});

class InventoryScreen extends ConsumerWidget {
  const InventoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DefaultTabController(
        length: 2,
        child: Scaffold(
          backgroundColor: context.colors.background,
          body: Column(children: [
            Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              decoration: BoxDecoration(
                  color: context.colors.surface,
                  border:
                      Border(bottom: BorderSide(color: context.colors.border))),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Inventario',
                        style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: context.colors.textPrimary)),
                    const SizedBox(height: 2),
                    Text('Movimientos, conteos físicos y vencimientos',
                        style: TextStyle(
                            fontSize: 13, color: context.colors.textHint)),
                    const SizedBox(height: 12),
                    Wrap(spacing: 12, children: [
                      TextButton.icon(
                          onPressed: () => context.go('/purchases'),
                          icon: const Icon(Icons.local_shipping_outlined),
                          label: const Text('Registrar compra')),
                      TextButton.icon(
                          onPressed: () => _showAjusteDialog(context, ref),
                          icon: const Icon(Icons.inventory_outlined),
                          label: const Text('Nuevo ajuste'))
                    ]),
                    const TabBar(tabs: [
                      Tab(text: 'Movimientos'),
                      Tab(text: 'Vencimientos')
                    ]),
                  ]),
            ),
            Expanded(
                child: TabBarView(
                    children: [_AjustesTab(), const ExpiryAlertsList()])),
          ]),
        ));
  }

  static void _showAjusteDialog(BuildContext context, WidgetRef ref) {
    showDialog(context: context, builder: (_) => _AjusteDialog(ref: ref));
  }
}

class _AjustesTab extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncData = ref.watch(inventoryAjustesProvider);
    return asyncData.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => _EmptyState(
          icon: Icons.tune,
          title: 'Ajustes de Inventario',
          subtitle: 'Registra mermas, ajustes de stock y movimientos manuales.',
          error: e.toString()),
      data: (ajustes) => ajustes.isEmpty
          ? const _EmptyState(
              icon: Icons.tune,
              title: 'Sin movimientos registrados',
              subtitle:
                  'Presiona "Nuevo Ajuste" para registrar movimientos de stock.')
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: ajustes.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final a = ajustes[i];
                final tipo = a['tipo'] as String? ?? '';
                final isPositivo = tipo == 'ENTRADA';
                final tipoColor =
                    isPositivo ? AppColors.accentGreen : AppColors.error;
                return Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                      color: context.colors.surface,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: cardShadow),
                  child: Row(children: [
                    Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                            color: tipoColor.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10)),
                        child: Icon(
                            isPositivo
                                ? Icons.add_circle_outline
                                : Icons.remove_circle_outline,
                            color: tipoColor,
                            size: 20)),
                    const SizedBox(width: 14),
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          Text(
                              a['producto']?['nombre'] as String? ?? 'Producto',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600, fontSize: 14)),
                          Text(a['motivo'] as String? ?? tipo,
                              style: TextStyle(
                                  color: context.colors.textHint,
                                  fontSize: 12)),
                        ])),
                    Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text('${isPositivo ? '+' : ''}${a['cantidad']}',
                              style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 16,
                                  color: tipoColor)),
                          Text(_formatDate(a['created_at'] as String? ?? ''),
                              style: TextStyle(
                                  color: context.colors.textHint,
                                  fontSize: 11)),
                        ]),
                  ]),
                );
              }),
    );
  }

  String _formatDate(String iso) {
    try {
      final d = DateTime.parse(iso).toLocal();
      return '${d.day}/${d.month}/${d.year}';
    } catch (_) {
      return '';
    }
  }
}

class _EmptyState extends StatelessWidget {
  final IconData icon;
  final String title, subtitle;
  final String? error;
  const _EmptyState(
      {required this.icon,
      required this.title,
      required this.subtitle,
      this.error});
  @override
  Widget build(BuildContext context) => Center(
      child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                    color: context.colors.primary50,
                    borderRadius: BorderRadius.circular(20)),
                child: Icon(icon, size: 36, color: AppColors.primary)),
            const SizedBox(height: 16),
            Text(title,
                style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: context.colors.textPrimary)),
            const SizedBox(height: 8),
            Text(subtitle,
                style: TextStyle(color: context.colors.textHint, fontSize: 13),
                textAlign: TextAlign.center),
            if (error != null) ...[
              const SizedBox(height: 8),
              Text('($error)',
                  style: const TextStyle(color: AppColors.error, fontSize: 12))
            ],
          ])));
}

class _AjusteDialog extends ConsumerStatefulWidget {
  final WidgetRef ref;
  const _AjusteDialog({required this.ref});
  @override
  ConsumerState<_AjusteDialog> createState() => _AjusteDialogState();
}

class _AjusteDialogState extends ConsumerState<_AjusteDialog> {
  final _formKey = GlobalKey<FormState>();
  final _cantidadCtrl = TextEditingController();
  final _motivoCtrl = TextEditingController();
  String _tipo = 'SALIDA';
  List<Map<String, dynamic>> _productos = [];
  String? _productoId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadProductos();
  }

  @override
  void dispose() {
    _cantidadCtrl.dispose();
    _motivoCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadProductos() async {
    try {
      final resp = await ref
          .read(dioProvider)
          .get(ApiConstants.productos, queryParameters: {'limit': 200});
      if (!mounted) return;
      setState(() => _productos =
          List<Map<String, dynamic>>.from(resp.data['data'] as List));
    } catch (_) {}
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(dioProvider)
          .post('${ApiConstants.inventario}/ajustes', data: {
        'producto_id': _productoId,
        'tipo': _tipo,
        'cantidad': double.parse(_cantidadCtrl.text.replaceAll(',', '.')),
        'motivo':
            _motivoCtrl.text.trim().isEmpty ? null : _motivoCtrl.text.trim(),
      });
      if (mounted) {
        ref.invalidate(inventoryAjustesProvider);
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Ajuste registrado correctamente')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(friendlyError(e)), backgroundColor: AppColors.error));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Text('Corregir inventario',
          style: TextStyle(fontWeight: FontWeight.w700)),
      content: SizedBox(
          width: 400,
          child: Form(
              key: _formKey,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text(
                    'Para mercadería del proveedor usa Compras. Aquí registra pérdidas, sobrantes o el conteo físico real.'),
                const SizedBox(height: 16),
                if (_productos.isNotEmpty)
                  DropdownButtonFormField<String>(
                      borderRadius: BorderRadius.circular(18),
                      isExpanded: true,
                      decoration:
                          const InputDecoration(labelText: 'Producto *'),
                      items: _productos
                          .map((p) => DropdownMenuItem(
                              value: p['id'] as String,
                              child: Text(p['nombre'] as String,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis)))
                          .toList(),
                      onChanged: (v) => setState(() => _productoId = v),
                      validator: (v) =>
                          v == null ? 'Seleccione un producto' : null),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                    borderRadius: BorderRadius.circular(18),
                    isExpanded: true,
                    initialValue: _tipo,
                    decoration: const InputDecoration(labelText: 'Tipo *'),
                    items: const [
                      DropdownMenuItem(
                          value: 'ENTRADA',
                          child: Text('Sobrante de inventario (+)')),
                      DropdownMenuItem(
                          value: 'SALIDA', child: Text('Pérdida o retiro (−)')),
                      DropdownMenuItem(
                          value: 'AJUSTE',
                          child: Text('Conteo físico (cantidad real)')),
                    ],
                    onChanged: (v) => setState(() => _tipo = v ?? 'SALIDA')),
                const SizedBox(height: 12),
                TextFormField(
                    controller: _cantidadCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                        labelText: _tipo == 'AJUSTE'
                            ? 'Cantidad real encontrada *'
                            : 'Cantidad de la diferencia *'),
                    validator: (v) =>
                        (double.tryParse((v ?? '').replaceAll(',', '.')) ==
                                    null ||
                                double.parse(v!.replaceAll(',', '.')) <
                                    (_tipo == 'AJUSTE' ? 0 : 0.001))
                            ? 'Ingrese una cantidad válida'
                            : null),
                const SizedBox(height: 12),
                TextFormField(
                    controller: _motivoCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Motivo obligatorio'),
                    maxLines: 2,
                    validator: (v) => (v ?? '').trim().length < 3
                        ? 'Explica la diferencia encontrada'
                        : null),
              ]))),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar')),
        ElevatedButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : const Text('Registrar')),
      ],
    );
  }
}
