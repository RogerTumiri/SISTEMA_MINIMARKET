import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/network/business_revision.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/error_handler.dart';

/// Administración de categorías. Son la única fuente de los filtros de Vender:
/// no existe ninguna lista de categorías escrita en el código de la app.
Future<void> showCategoriesDialog(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const _CategoriesDialog());

class _CategoriesDialog extends ConsumerStatefulWidget {
  const _CategoriesDialog();
  @override
  ConsumerState<_CategoriesDialog> createState() => _CategoriesDialogState();
}

class _CategoriesDialogState extends ConsumerState<_CategoriesDialog> {
  final _newCtrl = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  bool _loading = true, _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _newCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await ref
          .read(dioProvider)
          .get(ApiConstants.categorias, queryParameters: {'todas': 'true'});
      if (!mounted) return;
      setState(() {
        _items = List<Map<String, dynamic>>.from(r.data['data'] as List);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = friendlyError(e);
        });
      }
    }
  }

  Future<void> _run(Future<void> Function(Dio dio) action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action(ref.read(dioProvider));
      ref.read(businessRevisionProvider.notifier).changed();
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add() async {
    final name = _newCtrl.text.trim();
    if (name.isEmpty) return;
    await _run((dio) => dio.post(ApiConstants.categorias, data: {'nombre': name}));
    if (_error == null) _newCtrl.clear();
  }

  Future<void> _rename(Map<String, dynamic> item) async {
    final ctrl = TextEditingController(text: item['nombre'] as String);
    final name = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: const Text('Renombrar categoría'),
              content: TextField(
                  key: const Key('category-rename'),
                  controller: ctrl,
                  autofocus: true,
                  maxLength: 100,
                  decoration: const InputDecoration(labelText: 'Nombre'),
                  onSubmitted: (v) => Navigator.pop(ctx, v.trim())),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Cancelar')),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
                    child: const Text('Guardar')),
              ],
            ));
    if (name == null || name.isEmpty || name == item['nombre']) return;
    await _run((dio) =>
        dio.put('${ApiConstants.categorias}/${item['id']}', data: {'nombre': name}));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Categorías'),
      content: SizedBox(
        width: 440,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text(
              'Estas categorías se usan en Productos y como filtros de Vender. Los productos sin categoría siguen apareciendo en "Todos" y en la búsqueda.'),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
                child: TextField(
                    key: const Key('category-new'),
                    controller: _newCtrl,
                    enabled: !_busy,
                    maxLength: 100,
                    decoration: const InputDecoration(
                        labelText: 'Nueva categoría', counterText: ''),
                    onSubmitted: (_) => _add())),
            const SizedBox(width: 8),
            FilledButton.icon(
                key: const Key('category-add'),
                onPressed: _busy ? null : _add,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Agregar')),
          ]),
          if (_error != null)
            Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!,
                    key: const Key('category-error'),
                    style: const TextStyle(color: AppColors.error))),
          const SizedBox(height: 8),
          if (_loading)
            const Padding(
                padding: EdgeInsets.all(24), child: CircularProgressIndicator())
          else
            Flexible(
                child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _items.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final item = _items[i];
                      final active = item['activo'] == true;
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(item['nombre'] as String,
                            style: TextStyle(
                                color:
                                    active ? null : context.colors.textHint)),
                        subtitle: Text(
                            '${item['productos'] ?? 0} producto(s)${active ? '' : ' · Inactiva'}'),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                              tooltip: 'Renombrar',
                              onPressed: _busy ? null : () => _rename(item),
                              icon: const Icon(Icons.edit_outlined, size: 20)),
                          Switch(
                              value: active,
                              onChanged: _busy
                                  ? null
                                  : (v) => _run((dio) => dio.put(
                                      '${ApiConstants.categorias}/${item['id']}',
                                      data: {'activo': v}))),
                        ]),
                      );
                    })),
        ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('Cerrar'))
      ],
    );
  }
}
