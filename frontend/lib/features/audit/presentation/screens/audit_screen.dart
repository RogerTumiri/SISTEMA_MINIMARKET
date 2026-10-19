import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/widgets/theme_mode_button.dart';
import '../../../auth/providers/auth_provider.dart';

class AuditScreen extends ConsumerStatefulWidget {
  const AuditScreen({super.key});
  @override
  ConsumerState<AuditScreen> createState() => _AuditScreenState();
}
class _AuditScreenState extends ConsumerState<AuditScreen> {
  final _code = TextEditingController();
  bool _unlocked = false, _busy = false;
  String? _message;
  List<Map<String, dynamic>> _events = [];
  String _cursor = '0';
  @override
  void dispose() { _code.dispose(); super.dispose(); }
  Future<void> _run(Future<void> Function() operation) async {
    if (_busy) return;
    setState(() { _busy = true; _message = null; });
    try { await operation(); } catch (e) {
      if (!mounted) return;
      if (e is DioException && e.response?.statusCode == 403) _unlocked = false;
      _message = e is DioException ? e.response?.data?['error']?['message'] as String? : null;
      _message ??= 'No se pudo consultar la auditoría.';
    } finally { if (mounted) setState(() => _busy = false); }
  }
  Future<void> _load({bool reset = false}) async {
    final response = await ref.read(dioProvider).get('/auditoria', queryParameters: {'after': reset ? '0' : _cursor});
    if (!mounted) return;
    final data = List<Map<String, dynamic>>.from(response.data['data'] as List);
    if (reset) _events = [];
    _events.addAll(data);
    if (data.isNotEmpty) _cursor = data.last['secuencia'].toString();
    if (data.isEmpty) _message = 'No hay más eventos disponibles.';
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Auditoría general'), actions: [
      const ThemeModeButton(),
      TextButton(onPressed: () => ref.read(authProvider.notifier).logout(), child: const Text('Cerrar sesión')),
    ]),
    body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1100),
      child: ListView(padding: const EdgeInsets.all(24), children: [
        const Text('Consulta protegida de evidencias', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        if (!_unlocked) ...[
          const Text('Valida un nuevo código de tu autenticador. El acceso a la auditoría dura 5 minutos. Si acabas de iniciar sesión, espera al siguiente código.'),
          const SizedBox(height: 16),
          TextField(controller: _code, keyboardType: TextInputType.number,
            autofillHints: const [AutofillHints.oneTimeCode],
            decoration: const InputDecoration(labelText: 'Código TOTP de 6 dígitos')),
          const SizedBox(height: 12),
          FilledButton(onPressed: _busy ? null : () => _run(() async {
            await ref.read(dioProvider).post('/auditoria/desbloquear', data: {'code': _code.text.trim()});
            if (!mounted) return;
            _code.clear(); _unlocked = true;
            await _load(reset: true);
          }), child: const Text('Acceder a auditoría')),
        ] else ...[
          Wrap(spacing: 12, runSpacing: 8, children: [
            FilledButton(onPressed: _busy ? null : () => _run(() => _load(reset: true)), child: const Text('Actualizar')),
            OutlinedButton(onPressed: _busy ? null : () => _run(() async {
              final response = await ref.read(dioProvider).post('/auditoria/verificar');
              if (!mounted) return;
              final data = response.data['data'];
              _message = data['valida'] == true
                ? 'Cadena verificada: ${data['consultados']} eventos. La comprobación del final requiere contrastar un ancla externa.'
                : 'Se detectó una alteración en la secuencia ${data['primera_secuencia_invalida']}.';
            }), child: const Text('Verificar integridad')),
            OutlinedButton(onPressed: _busy ? null : () => _run(() async {
              final response = await ref.read(dioProvider).get('/auditoria/estado');
              if (!mounted) return;
              final data = response.data['data'];
              final queue = data['outbox'];
              final storage = data['auditoria'];
              _message = 'Eventos: ${storage['eventos']} · Tamaño: ${storage['bytes']} bytes. '
                'Pendientes de transferir: ${queue['pendientes']}. '
                'Pendiente más antiguo: ${queue['desde'] ?? 'ninguno'}.';
            }), child: const Text('Ver crecimiento y pendientes')),
          ]),
          const SizedBox(height: 16),
          ..._events.map((row) {
            final event = row['event'] as Map<String, dynamic>;
            final payload = event['payload'] as Map<String, dynamic>;
            return Card(child: ListTile(
              title: Text('#${row['secuencia']} · ${event['accion']}'),
              subtitle: SelectableText('${event['ocurrido_en']}\nUsuario: ${event['usuario_id'] ?? 'No identificado'}\n'
                'Empresa: ${event['empresa_id'] ?? '—'} · Sucursal: ${event['sucursal_id'] ?? '—'}\n'
                'Recurso: ${event['recurso']} · ${event['recurso_id'] ?? '—'}\n'
                'Resultado: ${payload['resultado'] ?? '—'}'
                '${payload['importe'] != null ? ' · Importe: ${payload['importe']} ${payload['moneda']}' : ''}'),
            ));
          }),
          TextButton(onPressed: _busy ? null : () => _run(() => _load()), child: const Text('Cargar siguientes 100')),
        ],
        if (_busy) const LinearProgressIndicator(),
        if (_message != null) Padding(padding: const EdgeInsets.symmetric(vertical: 16),
          child: Semantics(liveRegion: true, child: Text(_message!))),
      ]),
    )),
  );
}
