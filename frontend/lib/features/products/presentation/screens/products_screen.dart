import '../../../../core/widgets/product_card.dart';
import 'package:flutter/material.dart';
import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/network/business_revision.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/error_handler.dart';
import '../../../auth/providers/auth_provider.dart';
import '../../../auth/models/auth_state.dart';

final productsListProvider =
    NotifierProvider.autoDispose<_ProductsNotifier, _ProductsState>(
        _ProductsNotifier.new);

class _ProductsState {
  final bool loading;
  final List<Map<String, dynamic>> items;
  final int total;
  final int page;
  final String? error;
  // Filtros activos y cuántos productos esperan su foto real.
  final bool stockBajo, fotoPendiente;
  final int fotosPendientes;
  const _ProductsState(
      {this.loading = true,
      this.stockBajo = false,
      this.fotoPendiente = false,
      this.fotosPendientes = 0,
      this.items = const [],
      this.total = 0,
      this.page = 1,
      this.error});
}

class _ProductsNotifier extends Notifier<_ProductsState> {
  String _search = '';
  bool _stockBajo = false;
  bool _fotoPendiente = false;
  Timer? _debounce;
  int _request = 0;

  @override
  _ProductsState build() {
    ref.watch(sessionScopeProvider);
    _search = '';
    _stockBajo = false;
    _fotoPendiente = false;
    ++_request;
    ref.onDispose(() => _debounce?.cancel());
    ref.listen(businessRevisionProvider, (_, __) => load(page: state.page));
    Future.microtask(() {
      if (ref.mounted) load();
    });
    return const _ProductsState();
  }

  @override
  _ProductsState get state => super.state;

  Future<void> load({int page = 1}) async {
    final request = ++_request;
    state = _ProductsState(
        loading: true,
        items: state.items,
        total: state.total,
        page: page,
        stockBajo: _stockBajo,
        fotoPendiente: _fotoPendiente,
        fotosPendientes: state.fotosPendientes);
    try {
      final resp = await ref
          .read(dioProvider)
          .get(ApiConstants.productos, queryParameters: {
        'page': page,
        'limit': 25,
        if (_search.isNotEmpty) 'search': _search,
        if (_stockBajo) 'stockBajo': 'true',
        if (_fotoPendiente) 'fotoPendiente': 'true',
      });
      if (!ref.mounted || request != _request) return;
      state = _ProductsState(
          loading: false,
          items: List<Map<String, dynamic>>.from(resp.data['data'] as List),
          total: (resp.data['meta']['total'] as num).toInt(),
          page: page,
          stockBajo: _stockBajo,
          fotoPendiente: _fotoPendiente,
          fotosPendientes:
              (resp.data['meta']['fotosPendientes'] as num?)?.toInt() ?? 0);
    } catch (e) {
      if (ref.mounted && request == _request) {
        state = _ProductsState(
            loading: false,
            error: friendlyError(e),
            stockBajo: _stockBajo,
            fotoPendiente: _fotoPendiente);
      }
    }
  }

  void setSearch(String q) {
    _search = q;
    _request++;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () => load());
  }

  void toggleStockBajo() {
    _stockBajo = !_stockBajo;
    load();
  }

  /// Productos sin foto o con imagen ilustrativa: para fotografiarlos.
  void toggleFotoPendiente() {
    _fotoPendiente = !_fotoPendiente;
    load();
  }
}

class ProductsScreen extends ConsumerStatefulWidget {
  const ProductsScreen({super.key});
  @override
  ConsumerState<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends ConsumerState<ProductsScreen> {
  final _searchCtrl = TextEditingController();
  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(productsListProvider);
    final notifier = ref.read(productsListProvider.notifier);
    final compact = MediaQuery.sizeOf(context).width < 700;
    final phone = MediaQuery.sizeOf(context).width < 600;
    final searchField = Container(
        decoration: BoxDecoration(
            color: context.colors.background,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: context.colors.border)),
        child: TextField(
            controller: _searchCtrl,
            style: TextStyle(fontSize: phone ? 13.5 : 14),
            decoration: InputDecoration(
                hintText: 'Buscar productos...',
                hintStyle: TextStyle(fontSize: phone ? 13 : 14),
                prefixIcon: Icon(Icons.search, size: phone ? 18 : 20),
                prefixIconConstraints: phone
                    ? const BoxConstraints(minWidth: 36, minHeight: 36)
                    : null,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(
                    horizontal: phone ? 10 : 16, vertical: phone ? 10 : 12),
                isDense: true,
                filled: false),
            onChanged: notifier.setSearch));
    final filters = [
      _FilterChip(
          label: 'Stock Bajo',
          dense: phone,
          selected: state.stockBajo,
          onTap: () => notifier.toggleStockBajo()),
      if (state.fotosPendientes > 0 || state.fotoPendiente)
        _FilterChip(
            key: const Key('filter-photo-pending'),
            label: 'Fotos pendientes (${state.fotosPendientes})',
            icon: Icons.add_a_photo_outlined,
            dense: phone,
            selected: state.fotoPendiente,
            onTap: () => notifier.toggleFotoPendiente()),
    ];
    final auth = ref.watch(authProvider);
    final isAdmin = auth is AuthAuthenticated && auth.user.isAdmin;

    return Scaffold(
      backgroundColor: context.colors.background,
      body: Column(children: [
        Container(
          padding: EdgeInsets.symmetric(
              horizontal: phone ? 12 : 20, vertical: phone ? 10 : 14),
          decoration: BoxDecoration(
              color: context.colors.surface,
              border: Border(bottom: BorderSide(color: context.colors.border))),
          // Celular: buscador y botón en una fila; filtros debajo, desplazables.
          child: phone
              ? Column(children: [
                  Row(children: [
                    Expanded(child: searchField),
                    if (isAdmin) ...[
                      const SizedBox(width: 8),
                      FilledButton.icon(
                          key: const Key('products-new'),
                          onPressed: () => context.go('/products/new'),
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Nuevo')),
                    ],
                  ]),
                  const SizedBox(height: 8),
                  SizedBox(
                      height: 32,
                      child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: filters.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (_, i) => filters[i])),
                ])
              : LayoutBuilder(
                  builder: (_, box) =>
                      Wrap(spacing: 12, runSpacing: 12, children: [
                        SizedBox(
                            width: compact
                                ? box.maxWidth
                                : box.maxWidth - (isAdmin ? 330 : 150),
                            child: searchField),
                        ...filters,
                        if (isAdmin)
                          ElevatedButton.icon(
                              icon: const Icon(Icons.add, size: 18),
                              label: const Text('Nuevo Producto'),
                              onPressed: () => context.go('/products/new')),
                      ])),
        ),
        if (state.loading && state.items.isNotEmpty)
          const LinearProgressIndicator(minHeight: 2),
        Padding(
            padding: EdgeInsets.symmetric(
                horizontal: phone ? 12 : 20, vertical: phone ? 4 : 6),
            child: Wrap(
                spacing: 16,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('${state.total} productos',
                      style: TextStyle(fontSize: phone ? 12 : 14)),
                ])),
        Expanded(
            child: state.loading && state.items.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : state.error != null
                    ? Center(
                        child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                                key: const Key('products-error'),
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.cloud_off_rounded,
                                      size: 40, color: context.colors.textHint),
                                  const SizedBox(height: 12),
                                  const Text('No pudimos cargar los productos',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700)),
                                  const SizedBox(height: 6),
                                  Text(state.error!,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                          fontSize: 13,
                                          color: context.colors.textSecondary)),
                                  const SizedBox(height: 14),
                                  FilledButton.icon(
                                      onPressed: () => notifier.load(),
                                      icon: const Icon(Icons.refresh_rounded),
                                      label: const Text('Reintentar')),
                                ])))
                    : state.items.isEmpty
                        ? Center(
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                Container(
                                    width: 72,
                                    height: 72,
                                    decoration: BoxDecoration(
                                        color: context.colors.primary50,
                                        borderRadius:
                                            BorderRadius.circular(20)),
                                    child: const Icon(
                                        Icons.inventory_2_outlined,
                                        color: AppColors.primary,
                                        size: 36)),
                                const SizedBox(height: 16),
                                const Text('No se encontraron productos',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 16)),
                                const SizedBox(height: 6),
                                Text(
                                    'Agrega tu primer producto con el botón "Nuevo Producto"',
                                    style: TextStyle(
                                        color: context.colors.textHint,
                                        fontSize: 13),
                                    textAlign: TextAlign.center),
                              ]))
                        : ProductGrid(
                            items: state.items,
                            builder: (p) => ProductCard(
                                product: p,
                                onTap: isAdmin
                                    ? () =>
                                        context.go('/products/${p['id']}/edit')
                                    : null,
                                onAction: isAdmin
                                    ? (action) async {
                                        if (action == 'edit') {
                                          context
                                              .go('/products/${p['id']}/edit');
                                        }
                                      }
                                    : null))),
        if (state.total > 25)
          Container(
              padding: EdgeInsets.symmetric(
                  horizontal: 20, vertical: phone ? 2 : 12),
              decoration: BoxDecoration(
                  color: context.colors.surface,
                  border:
                      Border(top: BorderSide(color: context.colors.border))),
              child:
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton(
                    tooltip: 'Página anterior',
                    onPressed: state.page > 1 && !state.loading
                        ? () => notifier.load(page: state.page - 1)
                        : null,
                    icon: const Icon(Icons.chevron_left)),
                Text('Página ${state.page} de ${(state.total / 25).ceil()}',
                    style: TextStyle(
                        color: context.colors.textSecondary, fontSize: 13)),
                IconButton(
                    tooltip: 'Página siguiente',
                    onPressed: state.page * 25 < state.total && !state.loading
                        ? () => notifier.load(page: state.page + 1)
                        : null,
                    icon: const Icon(Icons.chevron_right)),
              ])),
      ]),
    );
  }
}

class _FilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final IconData icon;
  final VoidCallback onTap;
  final bool dense;
  const _FilterChip(
      {super.key,
      required this.label,
      required this.selected,
      required this.onTap,
      this.dense = false,
      this.icon = Icons.filter_list});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: EdgeInsets.symmetric(
                horizontal: dense ? 10 : 14, vertical: dense ? 6 : 10),
            decoration: BoxDecoration(
                color: selected
                    ? context.colors.primary50
                    : context.colors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color:
                        selected ? AppColors.primary : context.colors.border)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon,
                  size: dense ? 14 : 16,
                  color:
                      selected ? AppColors.primary : context.colors.textHint),
              const SizedBox(width: 6),
              Text(label,
                  style: TextStyle(
                      fontSize: dense ? 12 : 13,
                      fontWeight: FontWeight.w500,
                      color: selected
                          ? AppColors.primary
                          : context.colors.textSecondary)),
            ])));
  }
}
