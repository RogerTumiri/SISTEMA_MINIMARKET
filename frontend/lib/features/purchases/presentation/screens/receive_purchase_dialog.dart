import 'package:flutter/material.dart';
import '../../../../core/widgets/compact_date_picker.dart';

class ReceivePurchaseDialog extends StatefulWidget {
  const ReceivePurchaseDialog(
      {super.key, required this.items, this.editLot = false});
  final List<Map<String, dynamic>> items;
  final bool editLot;
  @override
  State<ReceivePurchaseDialog> createState() => _ReceivePurchaseDialogState();
}

class _ReceivePurchaseDialogState extends State<ReceivePurchaseDialog> {
  final _form = GlobalKey<FormState>();
  late final List<TextEditingController> _codes;
  late final List<String?> _dates;
  @override
  void initState() {
    super.initState();
    _codes = widget.items
        .map((i) => TextEditingController(
            text:
                '${i['codigo'] ?? i['lote_codigo'] ?? 'LOTE-${i['id'].toString().split('-').first}'}'))
        .toList();
    _dates = widget.items
        .map((i) => i['fecha_vencimiento']?.toString().split('T').first)
        .toList();
  }

  @override
  void dispose() {
    for (final c in _codes) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          scrollable: true,
          title: Text(widget.editLot ? 'Datos del lote' : 'Recibir mercadería'),
          content: SizedBox(
              width: 500,
              child: Form(
                  key: _form,
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.editLot
                            ? 'Comprueba la fecha impresa en el envase.'
                            : 'Confirma los lotes y sus fechas antes de ingresar el stock. Si un producto tiene varios vencimientos, registra una línea por lote.'),
                        const SizedBox(height: 16),
                        for (var i = 0; i < widget.items.length; i++)
                          Padding(
                              padding: const EdgeInsets.only(bottom: 20),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                        '${widget.items[i]['producto']?['nombre'] ?? widget.items[i]['producto_nombre'] ?? 'Producto'} · ${widget.items[i]['cantidad'] ?? widget.items[i]['cantidad_disponible']} unidades',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w700)),
                                    const SizedBox(height: 12),
                                    TextFormField(
                                        controller: _codes[i],
                                        decoration: const InputDecoration(
                                            labelText: 'Código de lote *'),
                                        maxLength: 80,
                                        validator: (v) =>
                                            (v ?? '').trim().isEmpty
                                                ? 'Escribe el lote'
                                                : null),
                                    ExpiryDateField(
                                        value: _dates[i],
                                        onChanged: (v) =>
                                            setState(() => _dates[i] = v)),
                                    if (_dates[i] != null &&
                                        DateTime.parse(_dates[i]!).isBefore(
                                            DateUtils.dateOnly(DateTime.now())))
                                      Text(
                                          'Este lote ya está vencido. Revisa la mercadería.',
                                          style: TextStyle(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .error)),
                                  ])),
                        const Text(
                            'Sin fecha registrada no se generarán avisos de vencimiento para ese lote.'),
                      ]))),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar')),
            FilledButton(
                onPressed: () {
                  if (!_form.currentState!.validate()) return;
                  Navigator.pop(context, [
                    for (var i = 0; i < widget.items.length; i++)
                      {
                        'compra_item_id': widget.items[i]['id'],
                        'codigo': _codes[i].text.trim(),
                        'fecha_vencimiento': _dates[i]
                      }
                  ]);
                },
                child: Text(
                    widget.editLot ? 'Guardar lote' : 'Confirmar recepción'))
          ]);
}
