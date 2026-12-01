/// Stub for non-web platforms. See [receipt_html_web.dart] for the real impl.
bool get isWebPlatform => false;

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
}) {
  throw UnsupportedError('HTML receipt printing is only supported on web');
}
