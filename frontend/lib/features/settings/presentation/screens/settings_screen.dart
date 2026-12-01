import '../widgets/business_settings_panel.dart';
import '../widgets/settings_section_card.dart';
import '../../../auth/providers/auth_provider.dart';
import '../../../auth/models/auth_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:dio/dio.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/error_handler.dart';
import '../../../../core/printing/receipt_printer.dart';
import '../../../../core/widgets/soft_ui.dart';

/// Entrada escalonada y discreta de las tarjetas.
class _Appear extends StatelessWidget {
  const _Appear({required this.index, required this.child});
  final int index;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    if (reducedMotion(context)) return child;
    final delay = index * 70;
    return TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 360 + delay),
        curve: Interval(delay / (360 + delay), 1, curve: Curves.easeOutCubic),
        builder: (context, t, child) => Opacity(
            opacity: t,
            child: Transform.translate(
                offset: Offset(0, (1 - t) * 12), child: child)),
        child: child);
  }
}

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});
  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  Map<String, String> _config = {};
  bool _loading = true;
  bool _uploading = false;

  // Printing preferences (local)
  ReceiptPaper _selectedPaper = ReceiptPaper.thermal80;
  bool _autoPrint = false;
  double _marginMm = 3;
  double _feedMm = 2;
  final _footerCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadConfig();
  }

  @override
  void dispose() {
    for (final controller in [_footerCtrl]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _loadConfig() async {
    try {
      final dio = ref.read(dioProvider);
      final resp = await dio.get(ApiConstants.configuracion);
      final data = resp.data['data'] as Map<String, dynamic>? ?? {};
      if (!mounted) return;
      setState(() {
        _config = data.map((k, v) => MapEntry(k, v?.toString() ?? ''));
        _footerCtrl.text =
            _config['mensaje_recibo'] ?? _config['recibo_mensaje_pie'] ?? '';
        _selectedPaper = ReceiptPaper.values.firstWhere(
            (p) => p.value == _config['recibo_papel'],
            orElse: () => ReceiptPaper.thermal80);
        _autoPrint = _config['recibo_dialogo_directo'] == 'true';
        _marginMm = double.tryParse(_config['recibo_margen_mm'] ?? '') ?? 3;
        _feedMm = double.tryParse(_config['recibo_avance_mm'] ?? '') ?? 2;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _uploadQR() async {
    final picker = ImagePicker();
    final picked =
        await picker.pickImage(source: ImageSource.gallery, maxWidth: 800);
    if (picked == null) return;

    // Pick expiration date
    if (!mounted) return;
    final fecha = await showDatePicker(
      context: context,
      initialDate: DateTime.now().add(const Duration(days: 90)),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365 * 3)),
      helpText: 'Fecha de vencimiento del QR',
      initialEntryMode: DatePickerEntryMode.calendarOnly,
    );
    if (fecha == null || !mounted) return;

    setState(() => _uploading = true);
    try {
      final dio = ref.read(dioProvider);
      final bytes = await picked.readAsBytes();
      final fileName = picked.name.isNotEmpty ? picked.name : 'qr.png';
      final formData = FormData.fromMap({
        'qr_image': MultipartFile.fromBytes(bytes, filename: fileName),
        'fecha_expiracion': fecha.toIso8601String().split('T')[0],
      });
      await dio.post('${ApiConstants.configuracion}/qr-upload', data: formData);
      await _loadConfig();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('QR subido exitosamente'),
            backgroundColor: AppColors.success));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(friendlyError(e)), backgroundColor: AppColors.error));
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  int _qrDaysRemaining() {
    final fechaStr = _config['qr_fecha_expiracion'];
    if (fechaStr == null || fechaStr.isEmpty) return -1;
    final fecha = DateTime.tryParse(fechaStr);
    if (fecha == null) return -1;
    return fecha.difference(DateTime.now()).inDays;
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    // Izquierda: tienda y recibos (lo que se imprime). Derecha: cuenta y QR.
    final left = <Widget>[
      BusinessSettingsPanel(onChanged: _loadConfig),
      _receiptCard(),
    ];
    final right = <Widget>[_userSecurityCard(), _qrCard()];

    return Scaffold(
      backgroundColor: context.colors.background,
      body: LayoutBuilder(builder: (context, box) {
        final width = box.maxWidth;
        final padding = width < 600 ? 14.0 : 28.0;
        Widget column(List<Widget> cards) =>
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var i = 0; i < cards.length; i++) ...[
                if (i > 0) const SizedBox(height: 22),
                _Appear(index: i, child: cards[i]),
              ]
            ]);
        // > 1024 px: dos columnas equilibradas. Debajo: una columna legible.
        final body = width > 1024
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 11, child: column(left)),
                const SizedBox(width: 22),
                Expanded(flex: 10, child: column(right)),
              ])
            : column([left.first, right.first, left.last, right.last]);
        return SingleChildScrollView(
          padding: EdgeInsets.all(padding),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: width > 1024 ? 1280 : 760),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('Configuración',
                        style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -.4)),
                    const SizedBox(height: 4),
                    Text('Datos de la tienda, recibos y cobro con QR.',
                        style: TextStyle(color: context.colors.textSecondary)),
                    const SizedBox(height: 22),
                    body,
                  ]),
            ),
          ),
        );
      }),
    );
  }

  Widget _receiptCard() => SettingsSectionCard(
        icon: Icons.receipt_long_outlined,
        color: const Color(0xFF7A6CF0),
        title: 'Perfil de recibo',
        description:
            'Papel y mensaje de los recibos de esta tienda. Guarda los cambios antes de imprimir la prueba.',
        actions: [
          OutlinedButton.icon(
            icon: const Icon(Icons.print_outlined, size: 18),
            label: const Text('Prueba'),
            onPressed: _testPrint,
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.save, size: 18),
            label: const Text('Guardar perfil'),
            onPressed: _savePrintConfigToServer,
          ),
        ],
        child: Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: settingsFormMaxWidth),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<ReceiptPaper>(
                    initialValue: _selectedPaper,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Tamaño de papel predeterminado',
                      prefixIcon: Icon(Icons.description_outlined, size: 20),
                    ),
                    items: ReceiptPaper.values
                        .map((p) =>
                            DropdownMenuItem(value: p, child: Text(p.label)))
                        .toList(),
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _selectedPaper = value);
                      }
                    },
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _footerCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Mensaje del recibo',
                      hintText: '¡Gracias por su compra!',
                      prefixIcon: Icon(Icons.message_outlined, size: 20),
                    ),
                    maxLength: 120,
                  ),
                  Text('El comprobante es un recibo de venta, no una factura.',
                      style: TextStyle(
                          fontSize: 12, color: context.colors.textSecondary)),
                  const SizedBox(height: 14),
                  SettingsAdvanced(
                    title: 'Ajustes avanzados de impresión',
                    subtitle:
                        'Márgenes ${_fmtMm(_marginMm)} · espacio final ${_fmtMm(_feedMm)} · selector ${_autoPrint ? 'directo' : 'normal'}',
                    children: [
                      const SizedBox(height: 4),
                      SettingsFieldPair(
                        first: DropdownButtonFormField<double>(
                          initialValue: _marginMm,
                          isExpanded: true,
                          decoration: const InputDecoration(
                              labelText: 'Margen lateral (mm)'),
                          items: [2.0, 3.0, 4.0, 5.0, 6.0]
                              .map((v) => DropdownMenuItem(
                                  value: v, child: Text('$v mm')))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _marginMm = v);
                          },
                        ),
                        second: DropdownButtonFormField<double>(
                          initialValue: _feedMm,
                          isExpanded: true,
                          decoration: const InputDecoration(
                              labelText: 'Espacio final adicional (mm)'),
                          items: List.generate(
                              11,
                              (i) => DropdownMenuItem(
                                  value: i.toDouble(), child: Text('$i mm'))),
                          onChanged: (v) {
                            if (v != null) setState(() => _feedMm = v);
                          },
                        ),
                      ),
                      const SizedBox(height: 4),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                            'Abrir directamente el selector de impresora',
                            style: TextStyle(fontSize: 14)),
                        subtitle: const Text(
                          'Al pulsar Imprimir se abre el diálogo del sistema con el papel de esta tienda. La impresora se elige allí.',
                          style: TextStyle(fontSize: 12),
                        ),
                        value: _autoPrint,
                        onChanged: (value) {
                          setState(() => _autoPrint = value);
                        },
                      ),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                            color: context.colors.primary50,
                            borderRadius: BorderRadius.circular(12)),
                        child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.tips_and_updates_outlined,
                                  size: 18, color: context.colors.primaryInk),
                              const SizedBox(width: 8),
                              const Expanded(
                                  child: Text(
                                      'En el controlador: rollo del mismo ancho, escala 100 %, márgenes ninguno y corte al final del documento si dispone de cuchilla. Desactiva encabezados y pies del navegador. Un formulario de altura fija en el controlador puede añadir papel vacío.',
                                      style: TextStyle(fontSize: 12))),
                            ]),
                      ),
                    ],
                  ),
                ]),
          ),
        ),
      );

  String _fmtMm(double v) => '${v == v.roundToDouble() ? v.toInt() : v} mm';

  Widget _qrCard() {
    final qrUrl = _config['qr_image_url'];
    final diasRestantes = _qrDaysRemaining();
    final hasQr = qrUrl != null && qrUrl.isNotEmpty;
    final (status, statusColor) = !hasQr
        ? ('Sin configurar', context.colors.textHint)
        : diasRestantes < 0 &&
                _config['qr_fecha_expiracion']?.isNotEmpty != true
            ? ('Sin vencimiento', context.colors.primaryInk)
            : diasRestantes <= 0
                ? ('Vencido', AppColors.error)
                : diasRestantes <= 7
                    ? ('Por vencer', AppColors.warning)
                    : ('Vigente', const Color(0xFF27AE85));
    return SettingsSectionCard(
      icon: Icons.qr_code_2,
      color: const Color(0xFF16A3B8),
      title: 'QR de pago',
      description:
          'Imagen del QR que se muestra al cobrar ventas nuevas y su fecha de vencimiento.',
      trailing: SoftPill(status,
          key: const Key('qr-status'), dense: true, color: statusColor),
      actions: [
        ElevatedButton.icon(
            icon: _uploading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.upload, size: 18),
            label: Text(qrUrl != null ? 'Cambiar QR' : 'Subir QR'),
            onPressed: _uploading ? null : _uploadQR),
      ],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (diasRestantes >= 0 && diasRestantes <= 7)
          _buildAlertBanner(
            diasRestantes <= 0
                ? '⛔ El QR ha expirado. ¡Actualice inmediatamente!'
                : '⚠️ El QR expira en $diasRestantes días. Renuévelo pronto.',
            diasRestantes <= 0 ? AppColors.error : AppColors.warning,
          ),
        if (hasQr) ...[
          Center(
              child: Container(
            width: 184,
            height: 184,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              boxShadow: softShadows(context),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.network(
                '${ApiConstants.baseUrl.replaceAll('/api/v1', '')}$qrUrl',
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.broken_image,
                        size: 48, color: context.colors.textHint),
                    Text('No se pudo cargar',
                        style: TextStyle(color: context.colors.textHint)),
                  ]),
                ),
              ),
            ),
          )),
          const SizedBox(height: 14),
          if (_config['qr_fecha_expiracion']?.isNotEmpty == true)
            Center(
                child: Text(
              'Vence: ${_config['qr_fecha_expiracion']}${diasRestantes >= 0 ? ' ($diasRestantes días)' : ' (EXPIRADO)'}',
              style: TextStyle(
                  color: diasRestantes <= 0
                      ? AppColors.error
                      : diasRestantes <= 7
                          ? AppColors.warning
                          : context.colors.textSecondary,
                  fontWeight: FontWeight.w600),
            )),
        ] else
          Container(
            height: 110,
            decoration: BoxDecoration(
                color: context.colors.primary50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.colors.border)),
            child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.qr_code_2, size: 44, color: context.colors.textHint),
              const SizedBox(height: 4),
              Text('No hay QR configurado',
                  style: TextStyle(color: context.colors.textHint)),
            ])),
          ),
        const SizedBox(height: 12),
        Text(
            'Se usa solo para cobros nuevos en el punto de venta; no cambia el método de pago de las ventas ya registradas.',
            textAlign: TextAlign.center,
            style:
                TextStyle(fontSize: 11.5, color: context.colors.textSecondary)),
      ]),
    );
  }

  Widget _userSecurityCard() {
    final auth = ref.watch(authProvider);
    final user = auth is AuthAuthenticated ? auth.user : null;
    const roles = {
      'ADMINISTRADOR': 'Administrador',
      'VENDEDOR': 'Vendedor',
      'AUDITOR_GENERAL': 'Auditor general',
    };
    return SettingsSectionCard(
      icon: Icons.verified_user_outlined,
      color: const Color(0xFF27AE85),
      title: 'Usuario y seguridad',
      description:
          'Cuenta con la que iniciaste sesión y protección del acceso.',
      trailing: const SoftPill('2FA obligatorio',
          dense: true, color: Color(0xFF27AE85), icon: Icons.shield_outlined),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (user != null) ...[
          SettingsInfoRow(Icons.person_outline, 'Nombre', user.nombreCompleto),
          SettingsInfoRow(Icons.alternate_email, 'Usuario', user.username),
          SettingsInfoRow(
              Icons.badge_outlined, 'Rol', roles[user.rol] ?? user.rol),
          if (user.email.isNotEmpty)
            SettingsInfoRow(Icons.mail_outline, 'Correo', user.email),
        ],
        const SettingsInfoRow(Icons.lock_outline, 'Acceso',
            'Contraseña y código de verificación (2FA) obligatorios'),
      ]),
    );
  }

  Widget _buildAlertBanner(String message, Color color) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Row(children: [
          Icon(Icons.warning_amber, color: color, size: 24),
          const SizedBox(width: 12),
          Expanded(
              child: Text(message,
                  style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.w600,
                      fontSize: 13))),
        ]),
      );

  Future<void> _savePrintConfigToServer() async {
    try {
      final dio = ref.read(dioProvider);
      final body = <String, String>{
        'recibo_papel': _selectedPaper.value,
        'recibo_dialogo_directo': _autoPrint.toString(),
        'recibo_margen_mm': _marginMm.toString(),
        'recibo_avance_mm': _feedMm.toString(),
      };
      body['mensaje_recibo'] = _footerCtrl.text.isNotEmpty
          ? _footerCtrl.text
          : '¡Gracias por su compra!';
      await dio.put(ApiConstants.configuracion, data: body);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Configuración de impresión guardada'),
            backgroundColor: AppColors.success));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(friendlyError(e)), backgroundColor: AppColors.error));
      }
    }
  }

  Future<void> _testPrint() async {
    try {
      await printReceipt(
          context, ref.read(dioProvider), {'numero_recibo': 'PRUEBA'},
          receiptPath: '${ApiConstants.configuracion}/recibo-prueba');
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(error))));
      }
    }
  }
}
