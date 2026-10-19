import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:dio/dio.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/error_handler.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});
  @override ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  Map<String, String> _config = {};
  bool _loading = true;
  bool _uploading = false;
  final _nombreCtrl = TextEditingController();
  final _direccionCtrl = TextEditingController();
  final _telefonoCtrl = TextEditingController();

  @override
  void initState() { super.initState(); _loadConfig(); }

  Future<void> _loadConfig() async {
    try {
      final dio = ref.read(dioProvider);
      final resp = await dio.get(ApiConstants.configuracion);
      final data = resp.data['data'] as Map<String, dynamic>? ?? {};
      setState(() {
        _config = data.map((k, v) => MapEntry(k, v?.toString() ?? ''));
        _nombreCtrl.text = _config['nombre_negocio'] ?? '';
        _direccionCtrl.text = _config['direccion'] ?? '';
        _telefonoCtrl.text = _config['telefono'] ?? '';
        _loading = false;
      });
    } catch (_) { setState(() => _loading = false); }
  }

  Future<void> _saveGeneralConfig() async {
    try {
      final dio = ref.read(dioProvider);
      await dio.put(ApiConstants.configuracion, data: {
        'nombre_negocio': _nombreCtrl.text,
        'direccion': _direccionCtrl.text,
        'telefono': _telefonoCtrl.text,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Configuración guardada'), backgroundColor: AppColors.success));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyError(e)), backgroundColor: AppColors.error));
      }
    }
  }

  Future<void> _uploadQR() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery, maxWidth: 800);
    if (picked == null) return;

    // Pick expiration date
    if (!mounted) return;
    final fecha = await showDatePicker(
      context: context,
      initialDate: DateTime.now().add(const Duration(days: 90)),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365 * 3)),
      helpText: 'Fecha de vencimiento del QR',
    );
    if (fecha == null) return;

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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('QR subido exitosamente'), backgroundColor: AppColors.success));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyError(e)), backgroundColor: AppColors.error));
      }
    } finally { setState(() => _uploading = false); }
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
    final qrUrl = _config['qr_image_url'];
    final diasRestantes = _qrDaysRemaining();

    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text('Configuración'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // ── Datos del Negocio ──
          _sectionTitle('Datos del Negocio', Icons.store_outlined),
          Card(child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              TextField(controller: _nombreCtrl, decoration: const InputDecoration(labelText: 'Nombre del negocio', prefixIcon: Icon(Icons.storefront))),
              const SizedBox(height: 12),
              TextField(controller: _direccionCtrl, decoration: const InputDecoration(labelText: 'Dirección', prefixIcon: Icon(Icons.location_on_outlined))),
              const SizedBox(height: 12),
              TextField(controller: _telefonoCtrl, decoration: const InputDecoration(labelText: 'Teléfono', prefixIcon: Icon(Icons.phone_outlined))),
              const SizedBox(height: 16),
              SizedBox(width: double.infinity,
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.save, size: 18),
                  label: const Text('Guardar'),
                  onPressed: _saveGeneralConfig)),
            ]),
          )),

          const SizedBox(height: 24),

          // ── QR de Pago ──
          _sectionTitle('QR de Pago', Icons.qr_code_2),

          // Alerta de expiración
          if (diasRestantes >= 0 && diasRestantes <= 7)
            _buildAlertBanner(
              diasRestantes <= 0
                ? '⛔ El QR ha expirado. ¡Actualice inmediatamente!'
                : '⚠️ El QR expira en $diasRestantes días. Renuévelo pronto.',
              diasRestantes <= 0 ? AppColors.error : AppColors.warning,
            ),

          Card(child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              // QR image preview
              if (qrUrl != null && qrUrl.isNotEmpty) ...[
                Center(child: Container(
                  width: 200, height: 200,
                  decoration: BoxDecoration(
                    border: Border.all(color: context.colors.border, width: 2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.network(
                      '${ApiConstants.baseUrl.replaceAll('/api/v1', '')}$qrUrl',
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) =>  Center(
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.broken_image, size: 48, color: context.colors.textHint),
                          Text('No se pudo cargar', style: TextStyle(color: context.colors.textHint)),
                        ]),
                      ),
                    ),
                  ),
                )),
                const SizedBox(height: 8),
                if (_config['qr_fecha_expiracion']?.isNotEmpty == true)
                  Center(child: Text(
                    'Vence: ${_config['qr_fecha_expiracion']}${diasRestantes >= 0 ? ' ($diasRestantes días)' : ' (EXPIRADO)'}',
                    style: TextStyle(
                      color: diasRestantes <= 0 ? AppColors.error : diasRestantes <= 7 ? AppColors.warning : context.colors.textSecondary,
                      fontWeight: FontWeight.w600),
                  )),
                const SizedBox(height: 12),
              ] else
                Container(
                  width: double.infinity, height: 120,
                  decoration: BoxDecoration(
                    color: context.colors.primary50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: context.colors.border, style: BorderStyle.solid)),
                  child:  Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.qr_code_2, size: 48, color: context.colors.textHint),
                    SizedBox(height: 4),
                    Text('No hay QR configurado', style: TextStyle(color: context.colors.textHint)),
                  ])),
                ),

              const SizedBox(height: 12),
              SizedBox(width: double.infinity,
                child: ElevatedButton.icon(
                  icon: _uploading
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.upload, size: 18),
                  label: Text(qrUrl != null ? 'Cambiar QR' : 'Subir QR'),
                  onPressed: _uploading ? null : _uploadQR)),
            ]),
          )),

          const SizedBox(height: 24),

          // ── Info del Sistema ──
          _sectionTitle('Sistema', Icons.info_outline),
          Card(child: Column(children: [
            _SettingTile(Icons.app_registration, 'Versión', '1.0.0'),
            _SettingTile(Icons.code, 'Backend API', ApiConstants.baseUrl),
          ])),
        ]),
      ),
    );
  }

  Widget _sectionTitle(String title, IconData icon) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(children: [
      Icon(icon, size: 20, color: AppColors.primary),
      const SizedBox(width: 8),
      Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
    ]),
  );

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
      Expanded(child: Text(message, style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 13))),
    ]),
  );
}

class _SettingTile extends StatelessWidget {
  final IconData icon; final String title, value;
  const _SettingTile(this.icon, this.title, this.value);
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, box) {
    final text = Text(value, style:  TextStyle(color: context.colors.textSecondary, fontSize: 13));
    return ListTile(
      leading: Icon(icon, color: AppColors.primary, size: 22),
      title: Text(title, style: const TextStyle(fontSize: 14)),
      subtitle: box.maxWidth < 520 ? text : null,
      trailing: box.maxWidth >= 520 ? text : null,
    );
  });
}
