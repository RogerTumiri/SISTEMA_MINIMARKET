import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/network/business_revision.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/soft_ui.dart';
import '../../../../core/widgets/product_card.dart';
import '../../domain/inventory_need.dart';
import '../widgets/demand_chart.dart';

class AiScreen extends ConsumerStatefulWidget {
  const AiScreen({super.key});
  @override
  ConsumerState<AiScreen> createState() => _AiScreenState();
}

class _AiScreenState extends ConsumerState<AiScreen> {
  List<Map<String, dynamic>> _predicciones = [], _sugerencias = [];
  bool _loading = false, _executing = false;
  String? _error, _saving;
  // Búsqueda y filtro de cada pestaña (null = Todos).
  String _search = '', _purchaseSearch = '';
  InventoryNeed? _demandFilter, _purchaseFilter;
  int _loadId = 0;
  Timer? _poll;
  int _failedPolls = 0;
  static const _maxFailedPolls = 5;
  @override
  void initState() {
    super.initState();
    ref.listenManual(businessRevisionProvider, (_, __) => _load(quiet: true));
    _load();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    if (!mounted) return;
    final request = ++_loadId;
    setState(() {
      _loading = !quiet;
      _error = null;
    });
    try {
      final dio = ref.read(dioProvider);
      if (quiet && _executing) {
        final status = await dio.get('/ia/predicciones/');
        if (!mounted || request != _loadId) return;
        final execution = status.data['ejecucion'] as Map?;
        _failedPolls = 0;
        _poll?.cancel();
        if (execution?['estado'] == 'calculando') {
          _poll = Timer(const Duration(seconds: 5), () => _load(quiet: true));
          return;
        }
        // Terminó: se continúa con la carga completa de predicciones y sugerencias.
      }
      final responses = await Future.wait([
        dio.get('/ia/predicciones/'),
        dio.get('/ia/sugerencias/'),
        dio.get('/ia/sugerencias/', queryParameters: {'estado': 'APROBADA'}),
      ]);
      if (!mounted || request != _loadId) return;
      setState(() {
        _predicciones = List<Map<String, dynamic>>.from(
            responses[0].data['data'] as List? ?? []);
        _sugerencias = [
          for (final response in responses.skip(1))
            ...List<Map<String, dynamic>>.from(
                response.data['data'] as List? ?? [])
        ];
        final execution = responses[0].data['ejecucion'] as Map?;
        _executing = execution?['estado'] == 'calculando';
        if (execution?['estado'] == 'error' ||
            (execution?['errores'] as num? ?? 0) > 0) {
          _error =
              'Algunos productos no se pudieron calcular. Intenta nuevamente.';
        }
        _loading = false;
      });
      _failedPolls = 0;
      _poll?.cancel();
      if (_executing) {
        _poll = Timer(const Duration(seconds: 5), () => _load(quiet: true));
      }
    } catch (_) {
      if (!mounted || request != _loadId) return;
      // Mientras calcula, el servicio puede tardar en responder: un sondeo
      // fallido no detiene el seguimiento ni oculta los datos ya mostrados.
      if (quiet && _executing && ++_failedPolls < _maxFailedPolls) {
        _poll?.cancel();
        _poll = Timer(const Duration(seconds: 5), () => _load(quiet: true));
        return;
      }
      _failedPolls = 0;
      if (mounted) {
        setState(() {
          _loading = false;
          _executing = false;
          _error =
              'No se pudieron cargar las predicciones. Comprueba la conexión y actualiza.';
        });
      }
    }
  }

  Future<void> _ejecutar() async {
    setState(() => _executing = true);
    try {
      await ref.read(dioProvider).post('/ia/predicciones/ejecutar');
      await _load(quiet: true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _executing = false;
          _error = 'No se pudo iniciar el cálculo. Intenta nuevamente.';
        });
      }
    }
  }

  int _whole(dynamic value) => value is num ? value.ceil() : 0;
  double _headingSize(BuildContext context) =>
      MediaQuery.sizeOf(context).width < 600 ? 20 : 26;
  Map<String, dynamic> _map(dynamic value) =>
      Map<String, dynamic>.from(value as Map? ?? {});
  String _coverage(Map<String, dynamic> plan) {
    if (plan['prioridad'] == 'requiere_revision') {
      return 'Cobertura no calculable';
    }
    final days = plan['dias_cobertura'] as num?;
    if (days == null) return 'Sin consumo estimado';
    if (days > 30) return 'Stock para más de 30 días';
    if (days < 1) return 'No alcanza para un día';
    return 'Stock para unos ${days.toInt()} días';
  }

  bool _matches(Map<String, dynamic> p, String search) =>
      '${p['nombre_producto']} ${p['codigo']}'
          .toLowerCase()
          .contains(search.trim().toLowerCase());

  @override
  Widget build(BuildContext context) => DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: context.colors.background,
        appBar: PreferredSize(
          preferredSize: Size.fromHeight(
              MediaQuery.sizeOf(context).width < 600 ? 96 : 64),
          child: Builder(builder: (context) {
            final compact = MediaQuery.sizeOf(context).width < 600;
            final tabs = TabBar(
                dividerColor: Colors.transparent,
                indicatorSize: TabBarIndicatorSize.label,
                indicator: UnderlineTabIndicator(
                    borderRadius: BorderRadius.circular(3),
                    borderSide:
                        BorderSide(width: 3, color: context.colors.primaryInk)),
                labelStyle:
                    const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                tabs: const [Tab(text: 'Demanda'), Tab(text: 'Recompra')]);
            final actions = Row(mainAxisSize: MainAxisSize.min, children: [
              ElevatedButton.icon(
                  key: const Key('ai-calculate'),
                  onPressed: _executing ? null : _ejecutar,
                  style: ElevatedButton.styleFrom(
                      minimumSize: Size(0, compact ? 36 : 44),
                      padding: EdgeInsets.symmetric(
                          horizontal: compact ? 14 : 20,
                          vertical: compact ? 8 : 12),
                      textStyle: Theme.of(context)
                          .textTheme
                          .labelLarge
                          ?.copyWith(
                              fontSize: compact ? 13 : 14,
                              fontWeight: FontWeight.w700),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(compact ? 12 : 14))),
                  icon: _executing
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.auto_awesome, size: 17),
                  label: Text(_executing ? 'Calculando' : 'Calcular')),
              IconButton(
                  onPressed: _load,
                  tooltip: 'Actualizar',
                  icon: const Icon(Icons.refresh)),
            ]);
            return Material(
                color: context.colors.surface,
                child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: compact
                        ? Column(children: [
                            SizedBox(
                                height: 48,
                                child: Align(
                                    alignment: Alignment.centerRight,
                                    child: actions)),
                            tabs,
                          ])
                        : Row(children: [
                            SizedBox(width: 280, child: tabs),
                            const Spacer(),
                            actions,
                          ])));
          }),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(
                    child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(_error!, textAlign: TextAlign.center)))
                : TabBarView(
                    children: [_predictionList(), _replenishmentList()]),
      ));

  // ── Lista común: encabezado, tarjetas a ancho completo o estado vacío ──
  Widget _productList(
          {required String tab,
          required Widget heading,
          required List<Map<String, dynamic>> products,
          required Widget empty,
          required Widget Function(Map<String, dynamic>, bool wide)
              cardBuilder}) =>
      LayoutBuilder(builder: (context, box) {
        final pad = box.maxWidth >= 600 ? 28.0 : 14.0;
        return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1480),
                child: ListView.builder(
                  padding: EdgeInsets.fromLTRB(pad, pad, pad, pad + 8),
                  itemCount: products.isEmpty ? 2 : products.length + 1,
                  itemBuilder: (context, i) {
                    if (i == 0) {
                      return Padding(
                          padding: const EdgeInsets.only(bottom: 22),
                          child: heading);
                    }
                    if (products.isEmpty) return empty;
                    final product = products[i - 1];
                    return _Appear(
                        key: ValueKey('$tab-${product['producto_id']}'),
                        delay: i <= 4 ? i * 45 : 0,
                        child: Padding(
                            padding: const EdgeInsets.only(bottom: 22),
                            child: LayoutBuilder(
                                builder: (context, card) => cardBuilder(
                                    product, card.maxWidth >= 940))));
                  },
                )));
      });

  /// Buscador y selector segmentado, uno junto al otro si hay espacio.
  Widget _filters(
      {required String tab,
      required List<Map<String, dynamic>> searched,
      required InventoryNeed? selected,
      required ValueChanged<InventoryNeed?> onFilter,
      required ValueChanged<String> onSearch,
      required String hint,
      required bool purchase}) {
    final counts = {for (final n in InventoryNeed.values) n: 0};
    for (final p in searched) {
      counts[inventoryNeed(p)] = counts[inventoryNeed(p)]! + 1;
    }
    final filter = SoftSegmentedFilter<InventoryNeed?>(
        keyPrefix: '$tab-filter',
        selected: selected,
        onChanged: onFilter,
        segments: [
          SoftSegment(null, 'Todos',
              count: searched.length, icon: Icons.apps_rounded),
          for (final need in InventoryNeed.values)
            SoftSegment(need, purchase ? need.purchaseLabel : need.label,
                count: counts[need], color: need.color),
        ]);
    final search = SoftSearchField(
        fieldKey: Key('$tab-search'), hint: hint, onChanged: onSearch);
    return SoftCard(
        padding: const EdgeInsets.all(14),
        radius: 22,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          LayoutBuilder(
              // Buscador al lado solo si caben los cinco filtros completos.
              builder: (context, box) => box.maxWidth >= 1280
                  ? Row(children: [
                      Expanded(
                          child: Align(
                              alignment: Alignment.centerLeft, child: filter)),
                      const SizedBox(width: 14),
                      SizedBox(width: 330, child: search),
                    ])
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [search, const SizedBox(height: 12), filter])),
          _ruleNote(tab, selected),
        ]));
  }

  /// Explica la regla del filtro elegido; aparece con una transición suave.
  Widget _ruleNote(String tab, InventoryNeed? selected) {
    final note = selected == null
        ? const SizedBox(width: double.infinity)
        : Padding(
            padding: const EdgeInsets.fromLTRB(6, 12, 6, 2),
            child: Row(children: [
              Icon(Icons.info_outline_rounded, size: 16, color: selected.color),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(selected.rule,
                      key: Key('$tab-rule'),
                      style: TextStyle(
                          fontSize: 12, color: context.colors.textSecondary))),
            ]));
    // AnimatedSize con duración cero falla en Flutter: sin animación, directo.
    if (reducedMotion(context)) return note;
    return AnimatedSize(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topLeft,
        child: note);
  }

  Widget _emptyFor(InventoryNeed? filter, String search, bool purchase,
          VoidCallback reset) =>
      SoftEmptyState(
          key: const Key('forecast-empty'),
          icon: Icons.search_off_rounded,
          title: filter == null
              ? 'Sin resultados'
              : 'No hay productos en «${purchase ? filter.purchaseLabel : filter.label}»',
          message: search.trim().isNotEmpty
              ? 'Ningún producto coincide con «${search.trim()}» en este filtro.'
              : _predicciones.isEmpty
                  ? 'Pulsa Calcular para preparar las predicciones.'
                  : 'Prueba con otro filtro.',
          action: filter == null
              ? null
              : OutlinedButton(
                  onPressed: reset, child: const Text('Ver todos')));

  // ── Demanda ──
  Widget _predictionList() {
    final searched = _predicciones.where((p) => _matches(p, _search)).toList();
    final shown = searched
        .where(
            (p) => _demandFilter == null || inventoryNeed(p) == _demandFilter)
        .toList()
      ..sort(_byPlanPriority);
    return _productList(
        tab: 'demand',
        heading:
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('¿Cuánto puedes vender?',
              style: TextStyle(
                  fontSize: _headingSize(context),
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.4)),
          const SizedBox(height: 4),
          Text('${_predicciones.length} productos con estimación de ventas.',
              style: TextStyle(color: context.colors.textSecondary)),
          if (_predicciones.isEmpty)
            const Text('Pulsa Calcular para preparar las predicciones.'),
          const SizedBox(height: 18),
          _filters(
              tab: 'demand',
              searched: searched,
              selected: _demandFilter,
              onFilter: (v) => setState(() => _demandFilter = v),
              onSearch: (v) => setState(() => _search = v),
              hint: 'Buscar pronóstico por nombre o código',
              purchase: false),
        ]),
        products: shown,
        empty: _emptyFor(_demandFilter, _search, false,
            () => setState(() => _demandFilter = null)),
        cardBuilder: _predictionCard);
  }

  Widget _predictionCard(Map<String, dynamic> product, bool wide) {
    final evaluation = _map(product['evaluacion']),
        predictions = _map(product['predicciones']),
        plan = _map(product['reposicion']);
    final need = inventoryNeed(product);
    final details =
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _productHeading(product, need),
      const SizedBox(height: 16),
      Wrap(spacing: 10, runSpacing: 10, children: [
        _infoChip(
            Icons.inventory_2_outlined,
            'Stock disponible',
            plan['stock_actual'] == null
                ? 'Pendiente de conteo'
                : '${_whole(product['stock_actual'])} unidades'),
        _infoChip(Icons.timelapse_rounded, 'Cobertura', _coverage(plan)),
        if (evaluation['ultimo_dia'] != null)
          _infoChip(Icons.event_available_outlined, 'Ventas registradas hasta',
              '${evaluation['ultimo_dia']}'),
      ]),
      const SizedBox(height: 18),
      Row(children: [
        for (final days in [7, 14, 30])
          Expanded(
              child: Padding(
                  padding: EdgeInsets.only(right: days == 30 ? 0 : 10),
                  child: _forecastTile(days, predictions, evaluation))),
      ]),
      const SizedBox(height: 6),
      _modelDetails(product, evaluation),
    ]);
    final chart = SoftInset(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
        radius: 20,
        child: DemandChart(evaluation: evaluation));
    final hasChart =
        (evaluation['historial_diario'] as List?)?.isNotEmpty == true ||
            (evaluation['pronostico_diario'] as List?)?.isNotEmpty == true;
    return SoftCard(
        key: ValueKey('forecast-${product['producto_id']}'),
        hover: true,
        padding: EdgeInsets.all(wide ? 26 : 18),
        child: wide && hasChart
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 10, child: details),
                const SizedBox(width: 26),
                Expanded(flex: 11, child: chart),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                details,
                if (hasChart) ...[const SizedBox(height: 8), chart],
              ]));
  }

  Widget _forecastTile(int days, Map<String, dynamic> predictions,
      Map<String, dynamic> evaluation) {
    final value = predictions['${days}_dias'];
    return SoftInset(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        child: Column(children: [
          Text('EN $days DÍAS',
              style: TextStyle(
                  fontSize: 11,
                  letterSpacing: .8,
                  fontWeight: FontWeight.w700,
                  color: context.colors.textSecondary)),
          const SizedBox(height: 6),
          FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                  value == null
                      ? '—'
                      : evaluation['version'] == 3
                          ? (value as num).toStringAsFixed(2)
                          : '${_whole(value)}',
                  style: TextStyle(
                      fontSize: 27,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -.5,
                      color: context.colors.primaryInk))),
          Text('unidades',
              style:
                  TextStyle(fontSize: 11, color: context.colors.textSecondary)),
        ]));
  }

  Widget _infoChip(IconData icon, String label, String value) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
          color: context.colors.primary50.withValues(alpha: .7),
          borderRadius: BorderRadius.circular(14)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 16, color: context.colors.primaryInk),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label,
              style: TextStyle(
                  fontSize: 10.5, color: context.colors.textSecondary)),
          Text(value,
              style:
                  const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
        ]),
      ]));

  Widget _productHeading(Map<String, dynamic> product, InventoryNeed need,
          {bool purchase = false}) =>
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _ProductAvatar(product: product, need: need),
        const SizedBox(width: 14),
        Expanded(
            child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 6,
                children: [
              Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${product['nombre_producto'] ?? ''}',
                        style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -.2)),
                    if (product['codigo'] != null)
                      Text('Código: ${product['codigo']}',
                          style: TextStyle(
                              fontSize: 12,
                              color: context.colors.textSecondary)),
                  ]),
              SoftPill(purchase ? need.purchaseLabel : need.label,
                  color: need.color, icon: need.icon),
            ])),
      ]);

  Widget _modelDetails(
      Map<String, dynamic> product, Map<String, dynamic> evaluation) {
    final origin = _map(evaluation['origen']),
        candidates = _map(evaluation['candidatos']);
    final mae = _map(product['metricas'])['mae'] as num?;
    return Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            leading: Icon(Icons.insights_rounded,
                size: 18, color: context.colors.primaryInk),
            title:
                const Text('Cómo se calculó', style: TextStyle(fontSize: 13)),
            childrenPadding: const EdgeInsets.only(bottom: 10),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Modelo elegido: ${_modelName(product['algoritmo'])}',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              if (evaluation['componentes'] is List)
                Text(
                    'Promedio de: ${(evaluation['componentes'] as List).map(_modelName).join(' y ')}.'),
              const SizedBox(height: 8),
              if (evaluation['version'] == 3) ...[
                Text(evaluation['calendario'] == 'dias_tienda'
                    ? 'Se vendió ${evaluation['dias_con_ventas']} de ${evaluation['dias_observados']} días con registro de la tienda, hasta ${evaluation['ultimo_dia'] ?? '—'}. Los días sin venta cuentan como 0.'
                    : '${evaluation['dias_observados']} días con ventas registradas hasta ${evaluation['ultimo_dia'] ?? '—'}.'),
              ],
              Text((evaluation['ventanas_validacion'] as num? ?? 0) > 1
                  ? 'Comprobado en ${evaluation['ventanas_validacion']} períodos de 30 días anteriores.'
                  : '${evaluation['dias_validacion'] ?? 0} días reservados para comprobar el modelo.'),
              Text(mae == null
                  ? 'Historial corto: el error aún no se puede medir.'
                  : 'Error medio (MAE): ${mae.toStringAsFixed(2)} unidades por día.'),
              if ((origin['ventas_simuladas'] as num? ?? 0) > 0)
                Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                        'Origen del historial: ${origin['ventas_simuladas']} registros de prueba y ${origin['ventas_reales'] ?? 0} ventas reales. La evaluación incluye esos registros de prueba.')),
              if ((origin['ventas_simuladas'] as num? ?? 0) == 0)
                Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                        'Historial usado: ${(origin['lineas_importadas'] as num? ?? 0) + (origin['lineas_pos'] as num? ?? origin['ventas_reales'] as num? ?? 0)} ventas registradas.')),
              if (candidates.values.any((c) => _map(c)['puntaje'] is num))
                const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text(
                        'Modelos probados, de mejor a peor (error y sesgo promedio de todos los períodos; las cifras son del último mes):',
                        style: TextStyle(fontSize: 12))),
              for (final entry in _byScore(candidates))
                Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(entry.value['mae'] == null
                        ? '${_modelName(entry.key)}: no disponible (${entry.value['error'] ?? 'sin validación'})'
                        : '${_modelName(entry.key)}: MAE ${(entry.value['mae'] as num).toStringAsFixed(2)}${entry.value['sesgo'] is num ? ' · sesgo ${(entry.value['sesgo'] as num) >= 0 ? '+' : ''}${(entry.value['sesgo'] as num).toStringAsFixed(2)}' : ''}${entry.key == product['algoritmo'] ? ' · Elegido' : ''}')),
            ]));
  }

  /// Candidatos en el orden en que el modelo los eligió (menor puntaje primero);
  /// los que no se pudieron evaluar quedan al final.
  List<MapEntry<String, dynamic>> _byScore(Map<String, dynamic> candidates) {
    num score(MapEntry<String, dynamic> e) =>
        _map(e.value)['puntaje'] as num? ?? double.infinity;
    return candidates.entries.toList()
      ..sort((a, b) => score(a).compareTo(score(b)));
  }

  /// Nombre comprensible de cada modelo; el código interno se conserva en la base.
  static String _modelName(Object? name) => switch (name) {
        'MediaMovil' => 'Media móvil',
        'Naive' => 'Último día',
        'EstacionalSemanal' => 'Patrón semanal',
        'CrostonSBA' => 'Croston (venta esporádica)',
        'TSB' => 'TSB (venta esporádica)',
        'HoltWinters' => 'Holt-Winters semanal',
        'Combinado' => 'Combinado',
        null => '—',
        _ => '$name',
      };

  // Primero lo urgente, luego planificar, suficiente y sin datos; dentro de
  // cada grupo, la mayor cantidad sugerida.
  int _byPlanPriority(Map<String, dynamic> a, Map<String, dynamic> b) {
    final byRank = inventoryNeed(a).rank.compareTo(inventoryNeed(b).rank);
    if (byRank != 0) return byRank;
    return _whole(_map(b['reposicion'])['cantidad_sugerida'])
        .compareTo(_whole(_map(a['reposicion'])['cantidad_sugerida']));
  }

  // ── Recompra ──
  Widget _replenishmentList() {
    final count = _predicciones
        .where((p) => _whole(_map(p['reposicion'])['cantidad_sugerida']) > 0)
        .length;
    final searched =
        _predicciones.where((p) => _matches(p, _purchaseSearch)).toList();
    final shown = searched
        .where((p) =>
            _purchaseFilter == null || inventoryNeed(p) == _purchaseFilter)
        .toList()
      ..sort(_byPlanPriority);
    return _productList(
        tab: 'purchase',
        heading:
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$count ${count == 1 ? 'producto' : 'productos'} por reponer',
              style: TextStyle(
                  fontSize: _headingSize(context),
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.4)),
          const SizedBox(height: 4),
          Text(
              'Plan para cubrir los próximos 30 días y mantener el stock mínimo. Aprueba la sugerencia y regístrala en Compras.',
              style: TextStyle(color: context.colors.textSecondary)),
          const SizedBox(height: 18),
          _filters(
              tab: 'purchase',
              searched: searched,
              selected: _purchaseFilter,
              onFilter: (v) => setState(() => _purchaseFilter = v),
              onSearch: (v) => setState(() => _purchaseSearch = v),
              hint: 'Buscar producto por nombre o código',
              purchase: true),
        ]),
        products: shown,
        empty: _emptyFor(_purchaseFilter, _purchaseSearch, true,
            () => setState(() => _purchaseFilter = null)),
        cardBuilder: _replenishmentCard);
  }

  Widget _replenishmentCard(Map<String, dynamic> product, bool wide) {
    final plan = _map(product['reposicion']),
        quantity = _whole(plan['cantidad_sugerida']);
    final need = inventoryNeed(product);
    final matches =
        _sugerencias.where((s) => s['producto_id'] == product['producto_id']);
    final suggestion = matches.isEmpty ? null : matches.first;
    final approved = suggestion?['estado'] == 'APROBADA';
    final summary =
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _productHeading(product, need, purchase: true),
      const SizedBox(height: 18),
      Text(
          quantity > 0
              ? 'Comprar $quantity unidades'
              : need == InventoryNeed.sinDatos
                  ? 'Completar datos antes de comprar'
                  : 'No necesitas comprar ahora',
          style: TextStyle(
              fontSize: MediaQuery.sizeOf(context).width < 600 ? 18 : 23,
              fontWeight: FontWeight.w800,
              color: need.color)),
      const SizedBox(height: 14),
      Row(children: [
        Expanded(
            child: _stockMetric(
                'Disponible',
                plan['stock_actual'] == null
                    ? 'Por contar'
                    : '${_whole(plan['stock_actual'])}')),
        const SizedBox(width: 10),
        Expanded(
            child: _stockMetric('Venta estimada · 30 días',
                '${_whole(plan['demanda_30_dias'])}')),
        const SizedBox(width: 10),
        Expanded(
            child: _stockMetric(
                'Reserva mínima',
                plan['stock_minimo'] == null
                    ? 'Por definir'
                    : '${_whole(plan['stock_minimo'])}')),
      ]),
    ]);
    final decision =
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Icon(Icons.timelapse_rounded, size: 18, color: need.color),
        const SizedBox(width: 8),
        Expanded(
            child: Text(_coverage(plan),
                style: const TextStyle(
                    fontWeight: FontWeight.w700, fontSize: 15))),
      ]),
      const SizedBox(height: 6),
      Text('${plan['motivo'] ?? ''}',
          style: TextStyle(color: context.colors.textSecondary)),
      if (quantity > 0 && suggestion != null) ...[
        const SizedBox(height: 14),
        Row(children: [
          Icon(Icons.local_shipping_outlined,
              size: 17, color: context.colors.textSecondary),
          const SizedBox(width: 8),
          Expanded(
              child: Text(
                  'Proveedor: ${suggestion['proveedor_nombre'] ?? 'Sin proveedor asignado'}')),
        ]),
        const SizedBox(height: 14),
        if (approved)
          const SoftPill('Sugerencia aprobada',
              color: Color(0xFF27AE85), icon: Icons.verified_outlined)
        else
          Wrap(spacing: 10, runSpacing: 8, children: [
            FilledButton.icon(
                onPressed: _saving == null
                    ? () => _decide(suggestion, quantity, true)
                    : null,
                style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14))),
                icon: const Icon(Icons.check, size: 18),
                label: const Text('Aprobar sugerencia')),
            TextButton(
                onPressed: _saving == null
                    ? () => _decide(suggestion, quantity, false)
                    : null,
                child: const Text('Descartar')),
          ]),
      ],
    ]);
    return SoftCard(
        key: ValueKey('replenishment-${product['producto_id']}'),
        hover: true,
        padding: EdgeInsets.all(wide ? 26 : 18),
        child: wide
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 11, child: summary),
                const SizedBox(width: 26),
                Expanded(
                    flex: 9,
                    child: SoftInset(
                        padding: const EdgeInsets.all(18),
                        radius: 20,
                        child: decision)),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                summary,
                const SizedBox(height: 16),
                SoftInset(
                    padding: const EdgeInsets.all(16),
                    radius: 18,
                    child: decision),
              ]));
  }

  Widget _stockMetric(String label, String value) => SoftInset(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      radius: 16,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label,
            maxLines: 2,
            style:
                TextStyle(fontSize: 11.5, color: context.colors.textSecondary)),
        const SizedBox(height: 4),
        FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text('$value unid.',
                style: const TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w800))),
      ]));

  Future<void> _decide(
      Map<String, dynamic> suggestion, int quantity, bool approve) async {
    setState(() => _saving = '${suggestion['id']}');
    try {
      await ref.read(dioProvider).patch(
          '/ia/sugerencias/${suggestion['id']}/${approve ? 'aprobar' : 'rechazar'}',
          data: approve ? {'cantidad_aprobada': quantity} : {});
      await _load(quiet: true);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'No se pudo guardar. Actualiza el stock y la sugerencia e intenta otra vez.')));
      }
    } finally {
      if (mounted) setState(() => _saving = null);
    }
  }
}

/// Entrada discreta de cada tarjeta (opacidad y leve desplazamiento).
class _Appear extends StatelessWidget {
  const _Appear({super.key, required this.child, this.delay = 0});
  final Widget child;
  final int delay;
  @override
  Widget build(BuildContext context) {
    if (reducedMotion(context)) return child;
    return TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 320 + delay),
        curve: Interval(delay / (320 + delay), 1, curve: Curves.easeOutCubic),
        builder: (context, t, child) => Opacity(
            opacity: t,
            child: Transform.translate(
                offset: Offset(0, (1 - t) * 14), child: child)),
        child: child);
  }
}

/// Foto del producto con borde y marca del color de su estado; sin foto se
/// muestra el ícono de siempre.
class _ProductAvatar extends StatelessWidget {
  const _ProductAvatar({required this.product, required this.need});
  final Map<String, dynamic> product;
  final InventoryNeed need;
  static const _size = 56.0;
  @override
  Widget build(BuildContext context) {
    final url = product['imagen_url'] as String?;
    if (url == null || url.isEmpty) {
      return SoftIconBadge(Icons.shopping_basket_outlined, color: need.color);
    }
    return Semantics(
        image: true,
        label: 'Foto de ${product['nombre_producto'] ?? 'producto'}',
        child: SizedBox(
            width: _size + 6,
            height: _size + 6,
            child: Stack(clipBehavior: Clip.none, children: [
              Container(
                  key: const Key('forecast-product-photo'),
                  padding: const EdgeInsets.all(2.5),
                  decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color.lerp(need.color, Colors.white, .25)!, need.color]),
                      boxShadow: [
                        BoxShadow(color: need.color.withValues(alpha: .28), blurRadius: 12, offset: const Offset(0, 5))
                      ]),
                  child: ProductPhoto(url: url, size: _size)),
              Positioned(
                  right: -4,
                  bottom: -4,
                  child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                          color: need.color,
                          shape: BoxShape.circle,
                          border: Border.all(color: context.colors.surface, width: 2)),
                      child: Icon(need.icon, size: 12, color: Colors.white))),
            ])));
  }
}
