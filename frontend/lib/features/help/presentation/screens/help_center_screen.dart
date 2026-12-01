import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/platform/external_link_stub.dart'
    if (dart.library.js_interop) '../../../../core/platform/external_link_web.dart'
    as link;
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/error_handler.dart';
import '../../../../core/widgets/install_app_button.dart';
import '../../../../core/widgets/soft_ui.dart';
import '../../../auth/models/auth_state.dart';
import '../../../auth/providers/auth_provider.dart';

const appVersion = '1.0.0';

class SupportContact {
  const SupportContact(
      {required this.responsable,
      required this.correo,
      required this.telefono,
      required this.whatsapp,
      required this.emailEnabled,
      required this.manualAvailable,
      this.manualBytes,
      this.manualUpdated});
  final String responsable, correo, telefono, whatsapp;
  final bool emailEnabled, manualAvailable;
  final int? manualBytes;
  final DateTime? manualUpdated;

  factory SupportContact.fromJson(Map<String, dynamic> json) {
    final manual = Map<String, dynamic>.from(json['manual'] as Map? ?? {});
    return SupportContact(
        responsable: '${json['responsable'] ?? ''}',
        correo: '${json['correo'] ?? ''}',
        telefono: '${json['telefono'] ?? ''}',
        whatsapp: '${json['whatsapp'] ?? ''}',
        emailEnabled: json['envio_correo_disponible'] == true,
        manualAvailable: manual['disponible'] == true,
        manualBytes: (manual['bytes'] as num?)?.toInt(),
        manualUpdated: DateTime.tryParse('${manual['actualizado'] ?? ''}'));
  }
}

final supportContactProvider =
    FutureProvider.autoDispose<SupportContact>((ref) async {
  final response = await ref.read(dioProvider).get('/soporte/contacto');
  return SupportContact.fromJson(
      Map<String, dynamic>.from(response.data['data'] as Map));
});

/// Puntos de integración con la plataforma; las pruebas los reemplazan.
final externalLinkProvider =
    Provider<bool Function(String)>((ref) => link.openExternal);
final browserDescriptionProvider =
    Provider<String Function()>((ref) => link.describeBrowser);
/// Dirección con la que se abrió el sistema (http/https); en apps nativas no aplica.
final systemAddressProvider = Provider<String>((ref) {
  final base = Uri.base;
  return base.scheme == 'http' || base.scheme == 'https'
      ? base.origin
      : 'Aplicación instalada';
});
final manualSaverProvider = Provider<Future<void> Function(Uint8List)>((ref) =>
    (bytes) => Printing.sharePdf(
        bytes: bytes, filename: 'Manual_de_Usuario_PredictStock.pdf'));

const _categories = {
  'PROBLEMA_TECNICO': 'Problema técnico',
  'CONSULTA_USO': 'Consulta de uso',
  'ERROR_DATOS': 'Error en datos o reportes',
  'ACCESO': 'Acceso o contraseña',
  'SUGERENCIA': 'Sugerencia de mejora',
};
const _priorities = {'BAJA': 'Baja', 'MEDIA': 'Media', 'ALTA': 'Alta'};

const _faq = [
  (
    '¿Cómo pongo PredictStock en mi celular o computadora?',
    'Abre el menú ☰ (o el menú de tu cuenta en la computadora) y pulsa «Instalar acceso directo». En Android y en la computadora, Chrome o Edge ofrecen «Instalar»; en iPhone, usa Safari → Compartir → «Agregar a inicio». Se crea un ícono que abre PredictStock en su propia ventana; necesita conexión con el servidor del negocio.'
  ),
  (
    'El botón Cobrar está desactivado.',
    'Verifica que la caja esté abierta, que el carrito tenga productos y, si el pago es en efectivo, que el monto entregado cubra el total.'
  ),
  (
    'Un producto no aparece al escanear.',
    'Revisa que el código de barras esté registrado en la ficha del producto. Si el producto es nuevo, créalo en Productos o desde la compra.'
  ),
  (
    'El stock no coincide con lo que hay en el estante.',
    'En Inventario registra un ajuste de tipo «Conteo físico» con su motivo y revisa los Movimientos del producto para ver qué lo cambió.'
  ),
  (
    'No me llega el código al correo.',
    'Revisa la carpeta de correo no deseado y que el correo esté bien escrito. El administrador debe tener configurada la cuenta que envía los códigos.'
  ),
  (
    'Perdí el celular con el autenticador.',
    'En el paso del código usa uno de los códigos de recuperación guardados en tu primer ingreso; cada uno sirve una sola vez. Si no los tienes, solicita soporte.'
  ),
  (
    'El celular no abre el sistema o tarda en cargar.',
    'Comprueba que estés en la red de la tienda o con Tailscale conectado, y que la computadora del sistema esté encendida. Si aparece un error de tiempo de espera, pulsa «Reintentar».'
  ),
  (
    'La predicción indica «Sin datos suficientes».',
    'Falta el stock mínimo, el conteo físico o ventas recientes del producto. Completa el dato y vuelve a pulsar «Calcular».'
  ),
];

class HelpCenterScreen extends ConsumerWidget {
  const HelpCenterScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contact = ref.watch(supportContactProvider);
    return ColoredBox(
        color: context.colors.background,
        child: LayoutBuilder(builder: (context, box) {
          final wide = box.maxWidth >= 1000;
          final pad = box.maxWidth >= 600 ? 28.0 : 14.0;
          final data = contact.value;
          final left = [
            _ManualCard(contact: data, loading: contact.isLoading),
            const SizedBox(height: 18),
            const _FaqCard(),
            const SizedBox(height: 18),
            const _ShortcutCard(),
          ];
          final right = [
            _SupportCard(contact: data, loadError: contact.hasError),
            const SizedBox(height: 18),
            const _SystemInfoCard(),
          ];
          return ListView(
              key: const Key('help-center'),
              padding: EdgeInsets.fromLTRB(pad, pad, pad, pad + 16),
              children: [
                Center(
                    child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1280),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _Header(compact: !wide),
                              const SizedBox(height: 20),
                              if (wide)
                                Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                          flex: 5,
                                          child: Column(children: left)),
                                      const SizedBox(width: 20),
                                      Expanded(
                                          flex: 6,
                                          child: Column(children: right)),
                                    ])
                              else ...[
                                left.first,
                                const SizedBox(height: 18),
                                right.first,
                                const SizedBox(height: 18),
                                left[2],
                                const SizedBox(height: 18),
                                left.last,
                                const SizedBox(height: 18),
                                right.last,
                              ],
                            ]))),
              ]);
        }));
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.compact});
  final bool compact;
  @override
  Widget build(BuildContext context) => Row(children: [
        SoftIconBadge(Icons.support_agent_rounded,
            color: AppColors.primary, size: compact ? 40 : 48),
        const SizedBox(width: 14),
        Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              Text('¿En qué podemos ayudarte?',
                  style: TextStyle(
                      fontSize: compact ? 19 : 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -.3)),
              const SizedBox(height: 3),
              Text(
                  'Manual de usuario, respuestas rápidas y soporte técnico de PredictStock.',
                  style: TextStyle(
                      fontSize: compact ? 12.5 : 14,
                      color: context.colors.textSecondary)),
            ])),
      ]);
}

Widget _cardTitle(BuildContext context, IconData icon, String title,
        String subtitle,
        {Color color = AppColors.primary}) =>
    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SoftIconBadge(icon, color: color, size: 38),
      const SizedBox(width: 12),
      Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        Text(subtitle,
            style:
                TextStyle(fontSize: 12.5, color: context.colors.textSecondary)),
      ])),
    ]);

class _ManualCard extends ConsumerStatefulWidget {
  const _ManualCard({required this.contact, required this.loading});
  final SupportContact? contact;
  final bool loading;
  @override
  ConsumerState<_ManualCard> createState() => _ManualCardState();
}

class _ManualCardState extends ConsumerState<_ManualCard> {
  bool _downloading = false;

  Future<void> _download() async {
    setState(() => _downloading = true);
    try {
      final response = await ref.read(dioProvider).get<List<int>>(
          '/soporte/manual',
          options: Options(
              responseType: ResponseType.bytes,
              receiveTimeout: const Duration(minutes: 2)));
      await ref.read(manualSaverProvider)(Uint8List.fromList(response.data!));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Manual descargado. Búscalo en tus Descargas.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            backgroundColor: AppColors.error,
            content: Text(friendlyError(e))));
      }
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.contact;
    final size = c?.manualBytes == null
        ? null
        : '${(c!.manualBytes! / 1048576).toStringAsFixed(1)} MB';
    final date = c?.manualUpdated == null
        ? null
        : '${c!.manualUpdated!.day.toString().padLeft(2, '0')}/${c.manualUpdated!.month.toString().padLeft(2, '0')}/${c.manualUpdated!.year}';
    final available = c?.manualAvailable ?? false;
    return SoftCard(
        key: const Key('help-manual'),
        padding: const EdgeInsets.all(18),
        radius: 20,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _cardTitle(context, Icons.menu_book_rounded, 'Manual de usuario',
              'Guía paso a paso de cada módulo, con capturas de pantalla.'),
          const SizedBox(height: 14),
          Text(
              'Incluye el ingreso con verificación en dos pasos, ventas y caja, productos, compras, inventario, reportes, predicción de demanda, usuarios y configuración.',
              style: TextStyle(
                  fontSize: 13, color: context.colors.textSecondary)),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            const SoftPill('PDF',
                color: AppColors.error,
                icon: Icons.picture_as_pdf_outlined,
                dense: true),
            if (size != null) SoftPill(size, color: AppColors.info, dense: true),
            if (date != null)
              SoftPill('Actualizado $date',
                  color: AppColors.success, dense: true),
          ]),
          const SizedBox(height: 16),
          SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                  key: const Key('help-download-manual'),
                  onPressed: _downloading || !available ? null : _download,
                  icon: _downloading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.download_rounded),
                  label: Text(_downloading
                      ? 'Descargando…'
                      : 'Descargar manual (PDF)'))),
          if (!widget.loading && c != null && !available)
            Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                    'El manual todavía no está publicado en este servidor.',
                    style: TextStyle(
                        fontSize: 12, color: context.colors.textSecondary))),
        ]));
  }
}

/// Acceso directo (app web instalable): ícono que abre el sistema en su ventana.
class _ShortcutCard extends ConsumerStatefulWidget {
  const _ShortcutCard();
  @override
  ConsumerState<_ShortcutCard> createState() => _ShortcutCardState();
}

class _ShortcutCardState extends ConsumerState<_ShortcutCard> {
  bool _available = false;
  VoidCallback? _unsubscribe;

  @override
  void initState() {
    super.initState();
    _unsubscribe =
        ref.read(appInstallBridgeProvider).observeAvailability((value) {
      if (mounted && value != _available) setState(() => _available = value);
    });
  }

  @override
  void dispose() {
    _unsubscribe?.call();
    super.dispose();
  }

  Widget _row(IconData icon, String title, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 20, color: context.colors.primaryInk),
        const SizedBox(width: 10),
        Expanded(
            child: Text.rich(TextSpan(children: [
          TextSpan(
              text: '$title: ',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          TextSpan(text: text),
        ]), style: const TextStyle(fontSize: 13, height: 1.35))),
      ]));

  @override
  Widget build(BuildContext context) => SoftCard(
      key: const Key('help-shortcut'),
      padding: const EdgeInsets.all(18),
      radius: 20,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _cardTitle(context, Icons.install_mobile_outlined,
            'Acceso directo en tu dispositivo',
            'Abre PredictStock desde un ícono, en su propia ventana.'),
        const SizedBox(height: 14),
        _row(Icons.phone_android_rounded, 'Celular',
            'en Android, Chrome ofrece «Instalar»; en iPhone, Safari → Compartir → «Agregar a inicio».'),
        _row(Icons.laptop_windows_rounded, 'Computadora',
            'en Chrome o Edge, «Instalar PredictStock» desde el menú del navegador.'),
        Text(
            'No es una app de tienda: usa tu misma cuenta y necesita conexión con el servidor del negocio. Para instalarlo desde el celular usa la dirección HTTPS (por ejemplo, la de Tailscale).',
            style: TextStyle(
                fontSize: 12.5, color: context.colors.textSecondary)),
        const SizedBox(height: 14),
        SizedBox(
            width: double.infinity,
            child: _available
                ? OutlinedButton.icon(
                    key: const Key('help-install'),
                    onPressed: () => ref.read(appInstallBridgeProvider).showHelp(
                        dark: Theme.of(context).brightness == Brightness.dark),
                    icon: const Icon(Icons.add_to_home_screen_rounded),
                    label: const Text(installShortcutLabel))
                : Text('Ya estás usando PredictStock como acceso directo, o este dispositivo no permite instalarlo desde el navegador.',
                    key: const Key('help-install-unavailable'),
                    style: TextStyle(
                        fontSize: 12.5, color: context.colors.textSecondary))),
      ]));
}

class _FaqCard extends StatelessWidget {
  const _FaqCard();
  @override
  Widget build(BuildContext context) => SoftCard(
      key: const Key('help-faq'),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
      radius: 20,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _cardTitle(context, Icons.quiz_outlined, 'Preguntas frecuentes',
            'Soluciones rápidas a los casos más comunes.',
            color: AppColors.accentPurple),
        const SizedBox(height: 6),
        Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: Column(children: [
              for (final (question, answer) in _faq)
                ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 12),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    title: Text(question,
                        style: const TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w600)),
                    children: [
                      Text(answer,
                          style: TextStyle(
                              fontSize: 13,
                              height: 1.4,
                              color: context.colors.textSecondary)),
                    ]),
            ])),
      ]));
}

class _SupportCard extends ConsumerStatefulWidget {
  const _SupportCard({required this.contact, required this.loadError});
  final SupportContact? contact;
  final bool loadError;
  @override
  ConsumerState<_SupportCard> createState() => _SupportCardState();
}

class _SupportCardState extends ConsumerState<_SupportCard> {
  final _form = GlobalKey<FormState>();
  final _subject = TextEditingController();
  final _description = TextEditingController();
  final _phone = TextEditingController();
  String _category = 'PROBLEMA_TECNICO';
  String _priority = 'MEDIA';
  bool _technical = true;
  bool _sending = false;

  @override
  void dispose() {
    _subject.dispose();
    _description.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _open(String url, String fallback) {
    if (ref.read(externalLinkProvider)(url)) return;
    Clipboard.setData(ClipboardData(text: fallback));
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Copiado: $fallback')));
  }

  Map<String, String> _technicalData() {
    final size = MediaQuery.sizeOf(context);
    return {
      'modulo': 'Centro de ayuda',
      'navegador': ref.read(browserDescriptionProvider)(),
      'pantalla': '${size.width.round()} × ${size.height.round()}',
      'direccion': ref.read(systemAddressProvider),
      'version': appVersion,
    };
  }

  Future<void> _send() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _sending = true);
    try {
      final response =
          await ref.read(dioProvider).post('/soporte/solicitudes', data: {
        'categoria': _category,
        'prioridad': _priority,
        'asunto': _subject.text.trim(),
        'descripcion': _description.text.trim(),
        'telefono': _phone.text.trim(),
        if (_technical) 'tecnico': _technicalData(),
      });
      final data = Map<String, dynamic>.from(response.data['data'] as Map);
      if (!mounted) return;
      _subject.clear();
      _description.clear();
      setState(() => _sending = false);
      await showDialog<void>(
          context: context,
          builder: (dialog) => AlertDialog(
                  key: const Key('help-ticket-dialog'),
                  icon: const Icon(Icons.check_circle_outline_rounded,
                      color: AppColors.success, size: 40),
                  title: const Text('Solicitud enviada'),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text('Tu número de solicitud es'),
                    const SizedBox(height: 6),
                    SelectableText('${data['ticket']}',
                        style: const TextStyle(
                            fontSize: 20, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 10),
                    Text(
                        data['acuse'] == true
                            ? 'Enviamos una copia a ${data['correo_respuesta']}. El soporte técnico te responderá a ese correo.'
                            : 'El soporte técnico te responderá a la brevedad. Guarda el número de solicitud.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 13,
                            color: context.colors.textSecondary)),
                  ]),
                  actions: [
                    FilledButton(
                        onPressed: () => Navigator.pop(dialog),
                        child: const Text('Entendido')),
                  ]));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            backgroundColor: AppColors.error,
            duration: const Duration(seconds: 6),
            content: Text(friendlyError(e))));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.contact;
    final narrow = MediaQuery.sizeOf(context).width < 600;
    final emailEnabled = c?.emailEnabled ?? false;
    final waText = Uri.encodeComponent(
        'Hola, necesito ayuda con PredictStock (${_categories[_category]}).');
    final contactActions = c == null
        ? <Widget>[]
        : [
            _ContactButton(
                key: const Key('help-whatsapp'),
                icon: Icons.chat_rounded,
                label: 'WhatsApp',
                color: const Color(0xFF1FA855),
                onTap: () => _open(
                    'https://wa.me/${c.whatsapp}?text=$waText', c.telefono)),
            _ContactButton(
                key: const Key('help-call'),
                icon: Icons.call_rounded,
                label: 'Llamar',
                color: AppColors.primary,
                onTap: () => _open('tel:+${c.whatsapp}', c.telefono)),
            _ContactButton(
                key: const Key('help-email'),
                icon: Icons.mail_outline_rounded,
                label: 'Correo',
                color: AppColors.accentOrange,
                onTap: () => _open(
                    'mailto:${c.correo}?subject=${Uri.encodeComponent('Soporte PredictStock')}',
                    c.correo)),
          ];
    return SoftCard(
        key: const Key('help-support'),
        padding: const EdgeInsets.all(18),
        radius: 20,
        child: Form(
            key: _form,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _cardTitle(context, Icons.headset_mic_outlined,
                      'Soporte técnico',
                      '¿Tienes un problema con el sistema? Escríbenos o contáctanos directamente.',
                      color: AppColors.success),
                  const SizedBox(height: 14),
                  if (widget.loadError)
                    Text(
                        'No pudimos cargar los datos de contacto. Comprueba la conexión y vuelve a abrir esta sección.',
                        style: TextStyle(
                            fontSize: 12.5, color: context.colors.textSecondary))
                  else if (c == null)
                    const Center(
                        child: Padding(
                            padding: EdgeInsets.all(8),
                            child: CircularProgressIndicator()))
                  else ...[
                    Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                            color: context.colors.background,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: context.colors.border)),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Responsable técnico: ${c.responsable}',
                                  style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700)),
                              const SizedBox(height: 4),
                              SelectableText(
                                  'Correo: ${c.correo}   ·   Celular: ${c.telefono}',
                                  style: TextStyle(
                                      fontSize: 12.5,
                                      color: context.colors.textSecondary)),
                            ])),
                    const SizedBox(height: 12),
                    Row(children: [
                      for (final (i, action) in contactActions.indexed) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(child: action),
                      ]
                    ]),
                  ],
                  const SizedBox(height: 18),
                  const Divider(height: 1),
                  const SizedBox(height: 16),
                  const Text('Enviar una solicitud',
                      style:
                          TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(
                      'Recibirás un número de solicitud y la respuesta llegará a tu correo registrado.',
                      style: TextStyle(
                          fontSize: 12.5, color: context.colors.textSecondary)),
                  if (c != null && !emailEnabled)
                    Container(
                        key: const Key('help-email-disabled'),
                        margin: const EdgeInsets.only(top: 12),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                            color: AppColors.warning.withValues(alpha: .10),
                            borderRadius: BorderRadius.circular(12)),
                        child: const Row(children: [
                          Icon(Icons.info_outline_rounded,
                              size: 18, color: AppColors.warning),
                          SizedBox(width: 8),
                          Expanded(
                              child: Text(
                                  'El envío por correo no está configurado en este servidor. Usa WhatsApp, llamada o correo.',
                                  style: TextStyle(fontSize: 12.5))),
                        ])),
                  const SizedBox(height: 14),
                  if (narrow) ...[
                    _categoryField(),
                    const SizedBox(height: 12),
                    _priorityField(),
                  ] else
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: _categoryField()),
                      const SizedBox(width: 12),
                      Expanded(child: _priorityField()),
                    ]),
                  const SizedBox(height: 12),
                  TextFormField(
                      key: const Key('help-subject'),
                      controller: _subject,
                      maxLength: 120,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                          labelText: 'Asunto *',
                          hintText: 'Ej.: No carga la lista de productos'),
                      validator: (v) => (v ?? '').trim().length < 5
                          ? 'Escribe un asunto de al menos 5 caracteres'
                          : null),
                  const SizedBox(height: 4),
                  TextFormField(
                      key: const Key('help-description'),
                      controller: _description,
                      minLines: 4,
                      maxLines: 8,
                      maxLength: 3000,
                      decoration: const InputDecoration(
                          labelText: 'Describe el problema *',
                          alignLabelWithHint: true,
                          hintText:
                              'Qué estabas haciendo, qué esperabas y qué ocurrió. No incluyas contraseñas ni códigos.'),
                      validator: (v) => (v ?? '').trim().length < 20
                          ? 'Describe el problema con al menos 20 caracteres'
                          : null),
                  const SizedBox(height: 4),
                  TextFormField(
                      key: const Key('help-phone'),
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                          labelText: 'Celular de contacto (opcional)',
                          prefixIcon: Icon(Icons.phone_outlined)),
                      validator: (v) {
                        final value = (v ?? '').trim();
                        return value.isEmpty ||
                                RegExp(r'^[0-9 +()-]{6,20}$').hasMatch(value)
                            ? null
                            : 'Escribe solo números (6 a 20 dígitos)';
                      }),
                  CheckboxListTile(
                      key: const Key('help-technical'),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _technical,
                      onChanged: (v) => setState(() => _technical = v ?? true),
                      title: const Text(
                          'Adjuntar datos técnicos (navegador, pantalla y versión)',
                          style: TextStyle(fontSize: 13))),
                  const SizedBox(height: 6),
                  FilledButton.icon(
                      key: const Key('help-send'),
                      onPressed:
                          _sending || c == null || !emailEnabled ? null : _send,
                      icon: _sending
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.send_rounded),
                      label: Text(_sending ? 'Enviando…' : 'Enviar solicitud')),
                ])));
  }

  Widget _categoryField() => DropdownButtonFormField<String>(
      key: const Key('help-category'),
      initialValue: _category,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Categoría'),
      items: [
        for (final e in _categories.entries)
          DropdownMenuItem(value: e.key, child: Text(e.value)),
      ],
      onChanged: (v) => setState(() => _category = v ?? _category));

  Widget _priorityField() => DropdownButtonFormField<String>(
      key: const Key('help-priority'),
      initialValue: _priority,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Prioridad'),
      items: [
        for (final e in _priorities.entries)
          DropdownMenuItem(
              value: e.key,
              child: Text(e.key == 'ALTA'
                  ? 'Alta (no puedo trabajar)'
                  : e.value)),
      ],
      onChanged: (v) => setState(() => _priority = v ?? _priority));
}

class _ContactButton extends StatelessWidget {
  const _ContactButton(
      {super.key,
      required this.icon,
      required this.label,
      required this.color,
      required this.onTap});
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
          foregroundColor: color,
          side: BorderSide(color: color.withValues(alpha: .35)),
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 20),
        const SizedBox(height: 4),
        Text(label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
      ]));
}

class _SystemInfoCard extends ConsumerWidget {
  const _SystemInfoCard();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final user = auth is AuthAuthenticated ? auth.user : null;
    final rows = [
      ('Versión de la aplicación', appVersion),
      ('Dirección del sistema', ref.watch(systemAddressProvider)),
      if (user != null)
        ('Usuario', '${user.nombreCompleto} (${user.isAdmin ? 'Administrador' : 'Vendedor'})'),
      if (user?.sucursalNombre != null) ('Tienda', user!.sucursalNombre!),
    ];
    return SoftCard(
        key: const Key('help-system'),
        padding: const EdgeInsets.all(18),
        radius: 20,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _cardTitle(context, Icons.info_outline_rounded,
              'Información para el soporte',
              'Compártela si el soporte técnico te la solicita.',
              color: AppColors.accentOrange),
          const SizedBox(height: 12),
          for (final (label, value) in rows)
            Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                          width: 150,
                          child: Text(label,
                              style: TextStyle(
                                  fontSize: 12.5,
                                  color: context.colors.textSecondary))),
                      Expanded(
                          child: SelectableText(value,
                              style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600))),
                    ])),
          const SizedBox(height: 8),
          Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                  key: const Key('help-copy-info'),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(
                        text: rows.map((r) => '${r.$1}: ${r.$2}').join('\n')));
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text('Datos copiados al portapapeles')));
                  },
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: const Text('Copiar datos'))),
        ]));
  }
}
