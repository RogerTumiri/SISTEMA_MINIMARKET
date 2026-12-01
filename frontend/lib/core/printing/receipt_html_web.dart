// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'receipt_html_document.dart';

bool get isWebPlatform => true;

Future<void> printHtmlThermalReceipt({
  required Map<String, dynamic> venta,
  required String paperSize,
  required String businessName,
  String? businessAddress,
  String? businessPhone,
  String? vendorName,
  String? footerMessage,
  double marginMm = 3,
  double feedMm = 2,
}) async {
  final document = buildThermalReceiptHtml(
    marginMm: marginMm,
    feedMm: feedMm,
    venta: venta,
    paperSize: paperSize,
    businessName: businessName,
    businessAddress: businessAddress,
    businessPhone: businessPhone,
    vendorName: vendorName,
    footerMessage: footerMessage,
  );
  // ── Create hidden iframe, write HTML, trigger print ──
  final iframe = html.IFrameElement()
    ..style.position = 'fixed'
    ..style.right = '0'
    ..style.bottom = '0'
    ..style.width = '0'
    ..style.height = '0'
    ..style.border = 'none'
    ..style.opacity = '0';

  // Print exactly once. Retain the document until the print dialog closes.
  iframe.srcdoc = document;
  html.document.body!.append(iframe);
}
