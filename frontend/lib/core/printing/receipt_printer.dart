import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import '../constants/api_constants.dart';

enum ReceiptPaper {
  thermal80('80mm', 'Térmico · 80 mm'),
  thermal58('58mm', 'Térmico · 58 mm'),
  a4('a4', 'Hoja A4'),
  letter('letter', 'Hoja Carta');

  const ReceiptPaper(this.value, this.label);
  final String value;
  final String label;

  bool get isThermal => this == thermal58 || this == thermal80;
}

typedef ReceiptPrintOutput = Future<bool> Function(
    Uint8List bytes, PdfPageFormat format, String name);

Future<bool> _systemPrint(Uint8List bytes, PdfPageFormat format, String name) =>
    Printing.layoutPdf(
        onLayout: (_) async => bytes,
        format: format,
        name: name,
        dynamicLayout: false,
        usePrinterSettings: false);

enum _PrintAction { print, download }

/// Both sale completion and history use the system printer chooser.
/// A successful dialog is not proof that a physical printer finished the job.
Future<void> printReceipt(
    BuildContext context, Dio dio, Map<String, dynamic> sale,
    {ReceiptPrintOutput? output, String? receiptPath}) async {
  // Read the active branch on every invocation; never reuse another branch's profile.
  final configResponse = await dio.get(ApiConstants.configuracion);
  final config = Map<String, dynamic>.from(configResponse.data['data'] as Map);
  final saved = config['recibo_papel'];
  var paper = ReceiptPaper.values.firstWhere((p) => p.value == saved,
      orElse: () => ReceiptPaper.thermal80);
  final autoPrint = config['recibo_dialogo_directo'] == 'true';
  final path = receiptPath ?? '${ApiConstants.ventas}/${sale['id']}/recibo';
  if (!context.mounted) return;

  // ── Auto-print: skip the dialog and go straight to printing ──
  if (autoPrint) {
    await _executePrint(
      context: context,
      dio: dio,
      sale: sale,
      paper: paper,
      action: _PrintAction.print,
      output: output,
      receiptPath: path,
    );
    return;
  }

  final result = await showDialog<({ReceiptPaper paper, _PrintAction action})>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        title: const Row(
          children: [
            Icon(Icons.receipt_long, size: 22),
            SizedBox(width: 10),
            Expanded(child: Text('Imprimir recibo')),
          ],
        ),
        content: SizedBox(
          width: 380,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<ReceiptPaper>(
              initialValue: paper,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Papel de la impresora',
                prefixIcon: Icon(Icons.description_outlined, size: 20),
              ),
              items: ReceiptPaper.values
                  .map((p) => DropdownMenuItem(value: p, child: Text(p.label)))
                  .toList(),
              onChanged: (value) {
                if (value != null) setState(() => paper = value);
              },
            ),
            const SizedBox(height: 16),
            if (paper.isThermal)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(10),
                  border:
                      Border.all(color: Colors.amber.withValues(alpha: 0.35)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Icon(Icons.lightbulb_outline,
                          size: 17, color: Colors.amber.shade700),
                      const SizedBox(width: 8),
                      Expanded(
                          child: Text('Consejo para impresora térmica',
                              style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12.5,
                                  color: Colors.amber.shade700))),
                    ]),
                    const SizedBox(height: 8),
                    const Text(
                      '• Configura el ancho de papel en el driver de tu impresora '
                      '(80 mm o 58 mm)\n'
                      '• En el diálogo de impresión establece escala al 100 %\n'
                      '• Selecciona rollo continuo / longitud variable y corte al fin del documento, si el controlador lo permite. Un formulario fijo (p. ej. 80 × 297 mm) añade papel vacío.',
                      style: TextStyle(fontSize: 11.5, height: 1.5),
                    ),
                  ],
                ),
              )
            else
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  'Selecciona el tamaño real (100 %) para mejor resultado.',
                  style: TextStyle(fontSize: 12.5, color: Colors.grey),
                ),
              ),
          ]),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar')),
          OutlinedButton.icon(
              onPressed: () => Navigator.pop(
                  dialogContext, (paper: paper, action: _PrintAction.download)),
              icon: const Icon(Icons.download_outlined, size: 18),
              label: const Text('Descargar PDF')),
          FilledButton.icon(
              onPressed: () => Navigator.pop(
                  dialogContext, (paper: paper, action: _PrintAction.print)),
              icon: const Icon(Icons.print_outlined),
              label: const Text('Imprimir')),
        ],
      ),
    ),
  );
  if (result == null) return;

  if (!context.mounted) return;

  await _executePrint(
    context: context,
    dio: dio,
    sale: sale,
    paper: result.paper,
    action: result.action,
    output: output,
    receiptPath: path,
  );
}

/// Internal helper: executes the print/download for a given paper & action.
Future<void> _executePrint({
  required BuildContext context,
  required Dio dio,
  required Map<String, dynamic> sale,
  required ReceiptPaper paper,
  required _PrintAction action,
  ReceiptPrintOutput? output,
  required String receiptPath,
}) async {
  // One PDF layout for preview, download and direct printing avoids Chrome
  // inferring landscape orientation from a short HTML @page size.
  // ── PDF path: download or system print dialog ──
  final response = await dio.get<List<int>>(
    receiptPath,
    queryParameters: {'format': 'pdf', 'paper': paper.value},
    options: Options(responseType: ResponseType.bytes),
  );
  final width =
      double.tryParse(response.headers.value('x-receipt-width') ?? '');
  final height =
      double.tryParse(response.headers.value('x-receipt-height') ?? '');
  if (width == null ||
      height == null ||
      !width.isFinite ||
      !height.isFinite ||
      width <= 0 ||
      height <= 0) {
    throw StateError('No se pudo obtener el tamaño del recibo. '
        'Actualiza el servidor e intenta nuevamente.');
  }
  if (!context.mounted) return;

  final pdfBytes = Uint8List.fromList(response.data!);
  final pageFormat = PdfPageFormat(width, height, marginAll: 0);
  final docName = 'recibo-${sale['numero_recibo'] ?? 'venta'}';

  if (action == _PrintAction.download) {
    await Printing.sharePdf(bytes: pdfBytes, filename: '$docName.pdf');
  } else {
    await (output ?? _systemPrint)(pdfBytes, pageFormat, docName);
  }
}
