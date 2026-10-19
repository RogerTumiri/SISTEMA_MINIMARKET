import '../../../../core/widgets/product_card.dart';
import 'package:flutter/material.dart';
import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/network/business_revision.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/theme/app_theme.dart';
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
  const _ProductsState(
      {this.loading = true,
      this.items = const [],
      this.total = 0,
      this.page = 1,
      this.error});
}

class _ProductsNotifier extends Notifier<_ProductsState> {
  String _search = '';
  bool _stockBajo = false;
  Timer? _debounce;
  int _request = 0;

  @override
  _ProductsState build() {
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
        loading: true, items: state.items, total: state.total, page: page);
    try {
      final resp = await ref
          .read(dioProvider)
          .get(ApiConstants.productos, queryParameters: {
        'page': page,
        'limit': 25,
        if (_search.isNotEmpty) 'search': _search,
        if (_stockBajo) 'stockBajo': 'true',
      });
      if (!ref.mounted || request != _request) return;
      state = _ProductsState(
          loading: false,
          items: List<Map<String, dynamic>>.from(resp.data['data'] as List),
          total: (resp.data['meta']['total'] as num).toInt(),
          page: page);
    } catch (e) {
      if (ref.mounted && request == _request) {
        state = _ProductsState(loading: false, error: e.toString());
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
    final auth = ref.watch(authProvider);
    final isAdmin = auth is AuthAuthenticated && auth.user.isAdmin;

    return Scaffold(
      backgroundColor: context.colors.background,
      body: Column(children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(
              color: context.colors.surface,
              border: Border(bottom: BorderSide(color: context.colors.border))),
          child: LayoutBuilder(
              builder: (_, box) => Wrap(spacing: 12, runSpacing: 12, children: [
                    SizedBox(
                        width: compact
                            ? box.maxWidth
                            : box.maxWidth - (isAdmin ? 330 : 150),
                        child: Container(
                            decoration: BoxDecoration(
                                color: context.colors.background,
                                borderRadius: BorderRadius.circular(12),
                                border:
                                    Border.all(color: context.colors.border)),
                            child: TextField(
                                controller: _searchCtrl,
                                decoration: const InputDecoration(
                                    hintText: 'Buscar productos...',
                                    prefixIcon: Icon(Icons.search, size: 20),
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    contentPadding: EdgeInsets.symmetric(
                                        horizontal: 16, vertical: 12),
                                    isDense: true,
                                    filled: false),
                                onChanged: notifier.setSearch))),
                    _FilterChip(
                        label: 'Stock Bajo',
                        selected: false,
                        onTap: () => notifier.toggleStockBajo()),
                    if (isAdmin)
                      ElevatedButton.icon(
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Nuevo Producto'),
                          onPressed: () => context.go('/products/new')),
                  ])),
        ),
        if (state.loading && state.items.isNotEmpty)
          const LinearProgressIndicator(minHeight: 2),
        Expanded(
            child: state.loading && state.items.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : state.error != null
                    ? Center(
                        child: Text('Error: ${state.error}',
                            style: const TextStyle(color: AppColors.error)))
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
                                          return;
                                        }
                                        final confirmed = await showDialog<
                                                bool>(
                                            context: context,
                                            builder: (dialog) => AlertDialog(
                                                    title: const Text(
                                                        'Confirmar eliminación'),
                                                    content: Text(
                                                        '¿Eliminar "${p['nombre']}"?'),
                                                    actions: [
                                                      TextButton(
                                                          onPressed: () =>
                                                              Navigator.pop(
                                                                  dialog,
                                                                  false),
                                                          child: const Text(
                                                              'Cancelar')),
                                                      FilledButton(
                                                          onPressed: () =>
                                                              Navigator.pop(
                                                                  dialog, true),
                                                          child: const Text(
                                                              'Eliminar'))
                                                    ]));
                                        if (confirmed == true) {
                                          try {
                                            await ref.read(dioProvider).delete(
                                                '${ApiConstants.productos}/${p['id']}');
                                            notifier.load(page: state.page);
                                          } catch (_) {
                                            if (context.mounted) {
                                              ScaffoldMessenger.of(context)
                                                  .showSnackBar(const SnackBar(
                                                      content: Text(
                                                          'No se pudo eliminar el producto.')));
                                            }
                                          }
                                        }
                                      }
                                    : null))),
        if (state.total > 25)
          Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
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
                Text('${state.total} productos · Página ${state.page}',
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

class _FilterChip extends StatefulWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _FilterChip(
      {required this.label, required this.selected, required this.onTap});
  @override
  State<_FilterChip> createState() => _FilterChipState();
}

class _FilterChipState extends State<_FilterChip> {
  late bool _selected;
  @override
  void initState() {
    super.initState();
    _selected = widget.selected;
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
        onTap: () {
          setState(() => _selected = !_selected);
          widget.onTap();
        },
        child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
                color: _selected
                    ? context.colors.primary50
                    : context.colors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color:
                        _selected ? AppColors.primary : context.colors.border)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.filter_list,
                  size: 16,
                  color:
                      _selected ? AppColors.primary : context.colors.textHint),
              const SizedBox(width: 6),
              Text(widget.label,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: _selected
                          ? AppColors.primary
                          : context.colors.textSecondary)),
            ])));
  }
}
