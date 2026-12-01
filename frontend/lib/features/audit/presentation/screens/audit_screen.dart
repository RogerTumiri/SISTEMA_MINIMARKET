import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import 'package:intl/intl.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/utils/error_handler.dart';
import '../../../../core/widgets/theme_mode_button.dart';
import '../../../auth/providers/auth_provider.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/soft_ui.dart';
import '../../../../core/widgets/brand_logo.dart';
import '../../../../core/widgets/compact_date_picker.dart';

String auditDate(dynamic value) {
  final date = DateTime.tryParse('$value');
  return date == null ? '—' : DateFormat('dd/MM/yyyy HH:mm:ss').format(date.toLocal());
}
String auditLabel(String value) => value.replaceAll('_', ' ').toLowerCase();
const auditActivities = {
  'LOGIN':'Inicio de sesión', 'LOGOUT':'Cierre de sesión', 'MFA':'Autenticador',
  'PASSWORD':'Contraseñas', 'ACCESO':'Permisos', 'VENTAS':'Ventas', 'COMPRAS':'Compras',
  'PRODUCTOS':'Productos', 'CAJAS':'Cajas', 'USUARIOS':'Usuarios',
  'MOVIMIENTOS':'Movimientos', 'AJUSTES':'Ajustes de inventario',
  'CATEGORIAS':'Categorías', 'PROVEEDORES':'Proveedores',
  'CONFIGURACION':'Configuración', 'METODOS_PAGO':'Métodos de pago',
  'PREDICCIONES':'Predicciones', 'SUGERENCIAS':'Sugerencias de compra', 'AUDITORIA':'Auditoría',
};

class AuditScreen extends ConsumerStatefulWidget {
  const AuditScreen({super.key});
  @override
  ConsumerState<AuditScreen> createState() => _AuditScreenState();
}
class _AuditScreenState extends ConsumerState<AuditScreen> {
  final _code = TextEditingController();
  bool _unlocked = false, _busy = false, _checkingAccess = true;
  String? _message, _cursor, _user, _action, _result;
  bool _hasNextPage = false;
  DateTimeRange? _dates;
  List<Map<String,dynamic>> _events = [], _users = [];
  Map<String,dynamic>? _selected, _detail;
  final List<String?> _pages = [null];
  @override
  void initState() {
    super.initState();
    _resumeAccess();
  }
  Future<void> _resumeAccess() async {
    try {
      final status = await ref.read(dioProvider).get('/auditoria/acceso');
      if (!mounted || status.data['data']['unlocked'] != true) return;
      final options = await ref.read(dioProvider).get('/auditoria/opciones');
      if (!mounted) return;
      _users = List<Map<String,dynamic>>.from(options.data['data']['usuarios']);
      _unlocked = true;
      await _load(reset:true);
    } catch (e) {
      _unlocked = false;
      _message = friendlyError(e);
    } finally {
      if (mounted) setState(() => _checkingAccess = false);
    }
  }
  @override
  void dispose() { _code.dispose(); super.dispose(); }
  Future<void> _run(Future<void> Function() operation) async {
    if (_busy) return;
    setState(() { _busy = true; _message = null; });
    try { await operation(); } catch (e) {
      if (!mounted) return;
      final body = e is DioException ? e.response?.data : null;
      final code = body is Map && body['error'] is Map ? body['error']['code'] : null;
      if (code == 'MFA_REQUERIDO') {
        _unlocked = false;
        _code.clear();
      }
      _message = friendlyError(e);
    } finally { if (mounted) setState(() => _busy = false); }
  }
  Future<void> _load({bool reset = false, bool changeCursor = false, String? cursor}) async {
    final requestedCursor = reset ? null : changeCursor ? cursor : _cursor;
    final response = await ref.read(dioProvider).get('/auditoria', queryParameters: {
      if(requestedCursor != null) 'before':requestedCursor,
      if(_user != null) 'usuario':_user,
      if(_result != null) 'resultado':_result,
      if(_action != null) 'accion':_action,
      if(_dates != null) 'desde':_dates!.start.toUtc().toIso8601String(),
      if(_dates != null) 'hasta':_dates!.end.add(const Duration(days:1)).toUtc().toIso8601String(),
    });
    if (!mounted) return;
    _cursor = requestedCursor;
    if(reset) { _pages..clear()..add(null); }
    _events = List<Map<String,dynamic>>.from(response.data['data'] as List);
    _hasNextPage = response.data['meta']?['hasNextPage'] == true;
    _selected = null; _detail = null;
  }
  Future<void> _select(Map<String,dynamic> row) async {
    _selected = row; _detail = null;
    final response = await ref.read(dioProvider).get('/auditoria/evento/${row['secuencia']}');
    if(!mounted) return;
    _detail = Map<String,dynamic>.from(response.data['data']);
  }
  Widget _filter(String label, String? value, List<DropdownMenuItem<String>> items, ValueChanged<String?> change) =>
    SizedBox(width:230,child:DropdownButtonFormField<String>(key:ValueKey('$label:$value'),initialValue:value,isExpanded:true,
      decoration:InputDecoration(labelText:label),items:[const DropdownMenuItem(value:null,child:Text('Todos')), ...items],
      onChanged:_busy?null:(v)=>_run(() async { change(v); await _load(reset:true); })));

  /// Rangos rápidos: se eligen con un toque, sin escribir fechas.
  String? _preset;
  Future<void> _setDates(DateTimeRange? dates, String? preset) =>
      _run(() async { _dates = dates; _preset = preset; await _load(reset: true); });
  DateTimeRange _presetRange(String preset) {
    final now = DateTime.now(), today = DateTime(now.year, now.month, now.day);
    return switch (preset) {
      'hoy' => DateTimeRange(start: today, end: today),
      '7' => DateTimeRange(start: today.subtract(const Duration(days: 6)), end: today),
      '30' => DateTimeRange(start: today.subtract(const Duration(days: 29)), end: today),
      _ => DateTimeRange(start: DateTime(now.year, now.month), end: today),
    };
  }
  Widget _dateFilter() {
    final fmt = DateFormat('dd/MM/yyyy');
    Widget chip(String key, String label) => ChoiceChip(
        key: Key('audit-date-$key'),
        label: Text(label),
        selected: _preset == key,
        onSelected: _busy ? null : (_) => _setDates(_presetRange(key), key));
    return Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Icon(Icons.event_rounded, size: 18, color: context.colors.textSecondary),
      ChoiceChip(key: const Key('audit-date-todas'), label: const Text('Todas las fechas'), selected: _dates == null,
          onSelected: _busy ? null : (_) => _setDates(null, null)),
      chip('hoy', 'Hoy'), chip('7', 'Últimos 7 días'), chip('30', 'Últimos 30 días'), chip('mes', 'Este mes'),
      OutlinedButton.icon(
          key: const Key('audit-date-calendar'),
          icon: const Icon(Icons.calendar_month_rounded, size: 18),
          label: Text(_dates != null && _preset == null
              ? '${fmt.format(_dates!.start)} – ${fmt.format(_dates!.end)}'
              : 'Elegir en el calendario'),
          onPressed: _busy ? null : () async {
            final dates = await showCompactDateRangePicker(context,
                _dates ?? _presetRange('7'));
            if (dates != null && mounted) await _setDates(dates, null);
          }),
    ]);
  }

  Widget _section(String title, IconData icon) => Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 8),
      child: Row(children: [
        Icon(icon, size: 18, color: context.colors.primaryInk),
        const SizedBox(width: 8),
        Flexible(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5))),
      ]));

  Widget _details() {
    final row=_selected;
    if(row==null) {
      return const SoftEmptyState(icon: Icons.fact_check_outlined, title: 'Selecciona un evento',
          message: 'Consulta sus cambios, la operación y los registros relacionados.');
    }
    final e=Map<String,dynamic>.from(row['event']);
    final accepted = '${(e['payload'] as Map?)?['resultado'] ?? ''}' != 'RECHAZADO';
    final actor = row['actor'];
    Widget info(IconData icon, String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 16, color: context.colors.textSecondary),
          const SizedBox(width: 8),
          SizedBox(width: 74, child: Text(label, style: TextStyle(fontSize: 12.5, color: context.colors.textSecondary))),
          Expanded(child: SelectableText(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
        ]));
    return SoftCard(padding: const EdgeInsets.all(22), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        SoftIconBadge(auditIcon('${e['accion']}'), color: accepted ? AppColors.primary : AppColors.error, size: 44),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(auditLabel('${e['accion']}'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          Text('Evento #${row['secuencia']}', style: TextStyle(fontSize: 12, color: context.colors.textSecondary)),
        ])),
      ]),
      const SizedBox(height: 14),
      SoftInset(child: Column(children: [
        info(Icons.schedule_rounded, 'Fecha', auditDate(e['ocurrido_en'])),
        info(Icons.person_outline_rounded, 'Usuario', '${actor?['nombre_completo'] ?? 'Autor no registrado'}${actor?['username'] != null ? ' (@${actor['username']})' : ''}'),
        info(Icons.folder_open_rounded, 'Recurso', '${e['recurso']}'),
        info(Icons.tag_rounded, 'ID', '${e['recurso_id'] ?? '—'}'),
      ])),
      const SizedBox(height: 8),
      Text('El nombre y rol del usuario corresponden a su perfil actual. El identificador queda guardado en el evento.',
          style: TextStyle(fontSize: 11.5, color: context.colors.textSecondary)),
      _section('Datos registrados en el evento', Icons.edit_note_rounded),
      _fields(Map<String,dynamic>.from(e['payload'] ?? {})),
      if(_detail?['detalle'] != null) ...[
        _section('Detalle actual del registro', Icons.receipt_long_rounded),
        Text('Consulta del documento original; los cambios históricos figuran arriba.',
            style: TextStyle(fontSize: 11.5, color: context.colors.textSecondary)),
        _fields(Map<String,dynamic>.from(_detail!['detalle'])),
      ],
      if((_detail?['relacionados'] as List?)?.isNotEmpty == true) ...[
        _section('Eventos de la misma operación', Icons.account_tree_outlined),
        for(final related in _detail!['relacionados']) Padding(padding:const EdgeInsets.symmetric(vertical:3),
            child: SoftPill('#${related['secuencia']} · ${auditLabel('${related['event']['accion']}')}', dense: true, color: context.colors.primaryInk)),
      ],
      const SizedBox(height: 8),
      Theme(data: Theme.of(context).copyWith(dividerColor: Colors.transparent), child: ExpansionTile(tilePadding:EdgeInsets.zero,
        leading: Icon(Icons.verified_outlined, color: context.colors.primaryInk),
        title:const Text('Identificadores e integridad', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),children:[
        SelectableText('Solicitud: ${e['solicitud_id']}\nUsuario ID: ${e['usuario_id'] ?? 'No registrado'}\nHash: ${row['hash']}\nHash anterior: ${row['hash_anterior']}',
            style: const TextStyle(fontSize: 12, fontFamily: 'monospace')),
      ])),
    ]));
  }
  Widget _fields(Map<String,dynamic> values) => Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    for(final entry in values.entries)
      if(entry.value is List) ...[
        const SizedBox(height:10),Text(auditLabel(entry.key),style:const TextStyle(fontWeight:FontWeight.w700)),
        for(final item in entry.value as List) Padding(padding:const EdgeInsets.only(top:6),
          child:SoftInset(padding: const EdgeInsets.all(10), radius: 12, child:item is Map ? _fields(Map<String,dynamic>.from(item)) : Text('$item'))),
      ] else Padding(padding:const EdgeInsets.symmetric(vertical:3),child:Row(crossAxisAlignment: CrossAxisAlignment.start, children:[
        SizedBox(width: 110, child: Text(auditLabel(entry.key),style:TextStyle(fontSize: 12.5, color: context.colors.textSecondary))),
        Expanded(child: SelectableText('${entry.value ?? '—'}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
      ])),
  ]);

  Widget _unlockCard() => Card(child: Padding(padding: const EdgeInsets.all(26), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    const Center(child: SoftIconBadge(Icons.shield_outlined, size: 56)),
    const SizedBox(height: 16),
    const Text('Acceso protegido', textAlign: TextAlign.center, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
    const SizedBox(height: 8),
    Text('Valida un código nuevo de tu autenticador. El acceso continúa mientras uses la auditoría y vence tras 5 minutos sin actividad. Si acabas de iniciar sesión, espera al siguiente código.',
        textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: context.colors.textSecondary)),
    const SizedBox(height: 20),
    TextField(controller:_code,keyboardType:TextInputType.number,textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 22, letterSpacing: 8, fontWeight: FontWeight.w700),
        inputFormatters:[FilteringTextInputFormatter.digitsOnly,LengthLimitingTextInputFormatter(6)],autofillHints:const[AutofillHints.oneTimeCode],
        decoration:const InputDecoration(labelText:'Código TOTP de 6 dígitos', prefixIcon: Icon(Icons.pin_outlined))),
    const SizedBox(height:16),
    SizedBox(height: 50, child: FilledButton.icon(icon: const Icon(Icons.lock_open_rounded), onPressed:_busy?null:()=>_run(()async{
      await ref.read(dioProvider).post('/auditoria/desbloquear',data:{'code':_code.text.trim()});
      if(!mounted)return;
      _code.clear();_unlocked=true;
      final options=await ref.read(dioProvider).get('/auditoria/opciones');
      if(!mounted)return;
      _users=List<Map<String,dynamic>>.from(options.data['data']['usuarios']);
      await _load(reset:true);
    }),label:const Text('Acceder a auditoría'))),
  ])));

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.colors.background,
    appBar:AppBar(
      titleSpacing: 16,
      title: const Row(children: [BrandSymbol(size: 28), SizedBox(width: 10), Flexible(child: Text('Auditoría general', overflow: TextOverflow.ellipsis))]),
      actions:[const ThemeModeButton(),
        MediaQuery.sizeOf(context).width < 480
          ? IconButton(tooltip: 'Cerrar sesión', icon: const Icon(Icons.logout_rounded), onPressed: ()=>ref.read(authProvider.notifier).logout())
          : Padding(padding: const EdgeInsets.only(right: 12), child: TextButton.icon(icon: const Icon(Icons.logout_rounded, size: 18),
          onPressed:()=>ref.read(authProvider.notifier).logout(),label:const Text('Cerrar sesión')))]),
    body:LayoutBuilder(builder:(context,box){
      final wide=box.maxWidth>=1050;
      return SingleChildScrollView(padding:EdgeInsets.all(box.maxWidth<600?16:26),child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:1320),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children: [
          if (box.maxWidth >= 600) ...[const SoftIconBadge(Icons.manage_search_rounded, size: 50), const SizedBox(width: 14)],
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Actividad y trazabilidad', style: TextStyle(fontSize: box.maxWidth < 600 ? 22 : 28, fontWeight: FontWeight.w900, letterSpacing: -.5)),
            const SizedBox(height: 4),
            Text('Accesos, ventas, compras y cambios de la tienda. Más recientes primero.', style: TextStyle(fontSize: 13, color: context.colors.textSecondary)),
          ])),
        ]),
        const SizedBox(height:20),
        if(_checkingAccess) const Center(child:Padding(padding:EdgeInsets.all(32),child:CircularProgressIndicator()))
        else if(!_unlocked) Align(alignment:Alignment.topCenter,child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:480),child:_unlockCard()))
        else ...[
          SoftCard(padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing:12,runSpacing:12,crossAxisAlignment: WrapCrossAlignment.center,children:[
              _filter('Usuario',_user,_users.map((u)=>DropdownMenuItem(value:u['id'] as String,child:Text('${u['nombre_completo']} (@${u['username']})',overflow:TextOverflow.ellipsis))).toList(),(v)=>_user=v),
              _filter('Resultado',_result,const[DropdownMenuItem(value:'ACEPTADO',child:Text('Aceptado')),DropdownMenuItem(value:'RECHAZADO',child:Text('Rechazado'))],(v)=>_result=v),
              _filter('Actividad',_action,auditActivities.entries.map((a)=>DropdownMenuItem(value:a.key,child:Text(a.value))).toList(),(v)=>_action=v),
            ]),
            const SizedBox(height: 14),
            _dateFilter(),
            const Divider(height: 28),
            Wrap(spacing:10,runSpacing:8,children:[
              FilledButton.icon(icon:const Icon(Icons.refresh_rounded),onPressed:_busy?null:()=>_run(()=>_load(reset:true)),label:const Text('Actualizar')),
              OutlinedButton.icon(icon: const Icon(Icons.verified_outlined, size: 18), onPressed:_busy?null:()=>_run(()async{
                final r=await ref.read(dioProvider).post('/auditoria/verificar');
                _message=r.data['data']['valida']==true?'Cadena verificada: ${r.data['data']['consultados']} eventos.':'Se detectó una alteración en la cadena.';
              }),label:const Text('Verificar integridad')),
              OutlinedButton.icon(icon: const Icon(Icons.storage_rounded, size: 18), onPressed:_busy?null:()=>_run(()async{
                final r=await ref.read(dioProvider).get('/auditoria/estado');final d=r.data['data'];
                _message='${d['auditoria']['eventos']} eventos · ${(double.parse('${d['auditoria']['bytes']}')/1048576).toStringAsFixed(2)} MB · ${d['outbox']['pendientes']} pendientes.';
              }),label:const Text('Almacenamiento')),
            ]),
          ])),
          if(_busy) const Padding(padding: EdgeInsets.only(top: 10), child: LinearProgressIndicator()),
          if(_message!=null) Padding(padding:const EdgeInsets.only(top:12),child:Semantics(liveRegion:true,child:SoftInset(child: Row(children: [
            Icon(Icons.info_outline_rounded, size: 18, color: context.colors.primaryInk), const SizedBox(width: 10),
            Expanded(child: Text(_message!))])))),
          const SizedBox(height:18),
          if(_events.isEmpty) const SoftEmptyState(icon: Icons.search_off_rounded, title: 'Sin eventos', message: 'No hay eventos para estos filtros.'),
          if(wide && _events.isNotEmpty) SizedBox(height:(box.maxHeight-260).clamp(420.0,1000.0),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Expanded(flex:3,child:ListView.builder(itemCount:_events.length,itemBuilder:(_,index)=>_eventCard(_events[index]))),const SizedBox(width:18),Expanded(flex:2,child:SingleChildScrollView(child:_details())),
          ])) else _eventList(),
          const SizedBox(height: 8),
          Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 8, children:[
            IconButton.filledTonal(tooltip: 'Anteriores', onPressed:_busy||_pages.length<=1?null:()=>_run(()async{await _load(changeCursor:true,cursor:_pages[_pages.length-2]);_pages.removeLast();}),icon:const Icon(Icons.chevron_left_rounded)),
            Padding(padding:const EdgeInsets.symmetric(horizontal: 14),child:SoftPill('Página ${_pages.length} · ${_events.length} eventos', color: context.colors.primaryInk)),
            IconButton.filledTonal(tooltip: 'Siguientes', onPressed:_busy||!_hasNextPage?null:()=>_run(()async{final next='${_events.last['secuencia']}';await _load(changeCursor:true,cursor:next);_pages.add(next);}),icon:const Icon(Icons.chevron_right_rounded)),
          ]),
        ],
        if(!_unlocked && _busy) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
        if(!_unlocked && _message!=null) Padding(padding:const EdgeInsets.symmetric(vertical:16),child:Semantics(liveRegion:true,child:Text(_message!, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.error)))),
      ]))));
    }),
  );
  Widget _eventList()=>Column(children:_events.map(_eventCard).toList());
  Widget _eventCard(Map<String,dynamic> row)=>AuditEventCard(key:ValueKey(row['secuencia']),row:row,selected:_selected?['secuencia']==row['secuencia'],onTap:_busy?null:()async{
    await _run(()=>_select(row));
    if(!mounted || !_unlocked || _detail==null)return;
    if(MediaQuery.sizeOf(context).width<1050) {
      await showModalBottomSheet<void>(context:context,isScrollControlled:true,useSafeArea:true,builder:(context)=>FractionallySizedBox(heightFactor:.9,child:SingleChildScrollView(padding:const EdgeInsets.all(12),child:_details())));
    }
  });
}

/// Ícono según el tipo de actividad del evento.
IconData auditIcon(String action) {
  final a = action.toUpperCase();
  if (a.startsWith('LOGIN') || a.startsWith('LOGOUT')) return Icons.login_rounded;
  if (a.startsWith('MFA') || a.startsWith('PASSWORD') || a.startsWith('ACCESO')) return Icons.key_rounded;
  if (a.startsWith('VENTAS')) return Icons.point_of_sale_rounded;
  if (a.startsWith('COMPRAS') || a.startsWith('SUGERENCIAS')) return Icons.shopping_bag_outlined;
  if (a.startsWith('PRODUCTOS') || a.startsWith('CATEGORIAS')) return Icons.inventory_2_outlined;
  if (a.startsWith('CAJAS') || a.startsWith('METODOS_PAGO')) return Icons.payments_outlined;
  if (a.startsWith('USUARIOS')) return Icons.people_outline_rounded;
  if (a.startsWith('MOVIMIENTOS') || a.startsWith('AJUSTES')) return Icons.swap_vert_rounded;
  if (a.startsWith('PREDICCIONES')) return Icons.auto_graph_rounded;
  return Icons.history_rounded;
}

class AuditEventCard extends StatelessWidget {
  const AuditEventCard({super.key,required this.row,this.selected=false,this.onTap});
  final Map<String,dynamic> row;
  final bool selected;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context){
    final e=row['event'] as Map<String,dynamic>,p=e['payload'] as Map<String,dynamic>;
    final rejected = '${p['resultado']}' == 'RECHAZADO';
    final accent = rejected ? AppColors.error : AppColors.primary;
    return Padding(padding: const EdgeInsets.only(bottom: 10), child: AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      decoration: BoxDecoration(
        color: selected ? context.colors.primary50 : context.colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: selected ? AppColors.primary.withValues(alpha: .55) : Colors.transparent, width: 1.4),
        boxShadow: softShadows(context)),
      child: Material(type: MaterialType.transparency, child: InkWell(onTap:onTap,borderRadius:BorderRadius.circular(18),child:Padding(padding:const EdgeInsets.all(14),child:Row(crossAxisAlignment: CrossAxisAlignment.start, children:[
        Container(width: 42, height: 42, decoration: BoxDecoration(color: accent.withValues(alpha: .12), shape: BoxShape.circle),
            child: Icon(auditIcon('${e['accion']}'), size: 20, color: accent)),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Expanded(child:Text(auditLabel('${e['accion']}'),style:const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800))),
            Text('#${row['secuencia']}',style:TextStyle(fontSize: 11.5, color: context.colors.textHint))]),
          const SizedBox(height:3),
          Text(row['actor']==null?'Autor no registrado':'${row['actor']['nombre_completo']} · @${row['actor']['username']}',style:const TextStyle(fontSize: 13, fontWeight:FontWeight.w600)),
          const SizedBox(height:2),
          Text(auditDate(e['ocurrido_en']), style: TextStyle(fontSize: 12, color: context.colors.textSecondary)),
          const SizedBox(height:8),
          Wrap(spacing:6,runSpacing:6,children:[
            SoftPill('${p['resultado'] ?? '—'}', dense: true, color: rejected ? AppColors.error : const Color(0xFF14804A),
                icon: rejected ? Icons.block_rounded : Icons.check_circle_rounded),
            if(p['importe']!=null) SoftPill('${p['moneda'] ?? 'BOB'} ${p['importe']}', dense: true, color: context.colors.primaryInk),
            if(row['actor']?['rol']!=null) SoftPill(auditLabel('${row['actor']['rol']}'), dense: true, color: const Color(0xFF6C7BF2)),
          ]),
        ])),
      ]))))));
  }
}
