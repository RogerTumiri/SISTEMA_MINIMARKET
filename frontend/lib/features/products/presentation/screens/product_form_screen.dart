import '../../../../core/widgets/barcode_input.dart';
import '../../../../core/utils/parsers.dart';
import 'package:flutter/material.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import '../../../../core/utils/product_image.dart';
import '../../../../core/widgets/product_card.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/network/business_revision.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/barcode_scanner_screen.dart';
import '../widgets/categories_dialog.dart';

class ProductFormScreen extends ConsumerStatefulWidget {
  final String? productId;
  const ProductFormScreen({super.key, this.productId});
  @override
  ConsumerState<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends ConsumerState<ProductFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nombreCtrl = TextEditingController();
  void _acceptBarcode(String code) {
    final value = normalizeProductBarcode(code);
    _barcodeCtrl.value = TextEditingValue(
        text: value,
        selection: TextSelection(baseOffset: 0, extentOffset: value.length));
  }

  final _barcodeCtrl = TextEditingController();
  final _descripCtrl = TextEditingController();
  final _precioVentaCtrl = TextEditingController();
  final _precioCompraCtrl = TextEditingController();
  final _presentacionCtrl = TextEditingController();
  final _stockActualCtrl = TextEditingController(text: '0');
  final _stockInicialCtrl = TextEditingController();
  final _motivoInicialCtrl = TextEditingController();
  // Calculados por las compras; solo se muestran.
  double? _ultimoCosto, _costoPromedio;
  bool _tieneCompras = false;
  String _unidadSimbolo = '';
  // Paquetes o cajas que se venden completos (equivalen a varias unidades base).
  final List<_PackRow> _packs = [];
  final _stockMinCtrl = TextEditingController(text: '5');

  List<Map<String, dynamic>> _categorias = [];
  List<Map<String, dynamic>> _unidades = [];
  int? _catId;
  int? _unidadId;
  bool _loading = false;
  bool _isEdit = false;
  String? _currentId;
  String? _photoUrl;
  bool _illustrative = false;
  Uint8List? _photo;
  bool _photoChanged = false;
  bool _preparingPhoto = false;

  Future<void> _pickPhoto(ImageSource source) async {
    setState(() => _preparingPhoto = true);
    try {
      final picked = await ImagePicker().pickImage(
          source: source,
          maxWidth: 800,
          maxHeight: 800,
          imageQuality: 75,
          requestFullMetadata: false);
      if (picked == null) return;
      final bytes =
          await compute(compressProductPhoto, await picked.readAsBytes());
      if (mounted) {
        setState(() {
          _photo = bytes;
          _photoChanged = true;
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'No se pudo preparar la foto. Usa JPG, PNG o WebP y permite el acceso a la cámara o galería.')));
      }
    } finally {
      if (mounted) setState(() => _preparingPhoto = false);
    }
  }

  Timer? _nameDebounce;
  int _nameRequest = 0;
  bool _checkingName = false;
  String? _nameError;
  String _originalName = '';
  String _originalSize = '';
  Map<String, dynamic>? _duplicate;

  void _nameChanged(String value) {
    _nameDebounce?.cancel();
    _nameRequest++;
    setState(() {
      _duplicate = null;
      _nameError = null;
      _checkingName = _nombreCtrl.text.trim().isNotEmpty &&
          (_nombreCtrl.text.trim() != _originalName ||
              _presentacionCtrl.text.trim() != _originalSize);
    });
    if (_checkingName) {
      _nameDebounce =
          Timer(const Duration(milliseconds: 400), () => _checkName(value));
    }
  }

  Future<void> _checkName(String value) async {
    final request = ++_nameRequest;
    try {
      final response = await ref.read(dioProvider).get('/productos/duplicado',
          queryParameters: {
            'nombre': _nombreCtrl.text.trim(),
            if (_presentacionCtrl.text.trim().isNotEmpty)
              'presentacion': _presentacionCtrl.text.trim(),
            if (_currentId != null) 'excludeId': _currentId
          });
      if (!mounted || request != _nameRequest) return;
      setState(() {
        _duplicate = response.data['data'] == null
            ? null
            : Map<String, dynamic>.from(response.data['data'] as Map);
        _checkingName = false;
        _nameError = null;
      });
    } catch (_) {
      if (mounted && request == _nameRequest) {
        setState(() {
          _checkingName = false;
          _nameError = 'No se pudo verificar el nombre. Intenta nuevamente.';
        });
      }
    }
  }

  @override
  void dispose() {
    _nameDebounce?.cancel();
    for (final c in [
      _nombreCtrl,
      _barcodeCtrl,
      _descripCtrl,
      _precioVentaCtrl,
      _precioCompraCtrl,
      _stockActualCtrl,
      _stockMinCtrl,
      _presentacionCtrl,
      _stockInicialCtrl,
      _motivoInicialCtrl,
    ]) {
      c.dispose();
    }
    for (final pack in _packs) {
      pack.dispose();
    }
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _isEdit = widget.productId != null;
    _currentId = widget.productId;
    _loadCatalogs();
    if (_isEdit) {
      _loadProduct();
    }
  }

  Future<void> _loadCatalogs() async {
    final dio = ref.read(dioProvider);
    final res = await Future.wait(
        [dio.get(ApiConstants.categorias), dio.get(ApiConstants.unidades)]);
    if (!mounted) return;
    setState(() {
      _categorias =
          List<Map<String, dynamic>>.from(res[0].data['data'] as List);
      _unidades = List<Map<String, dynamic>>.from(res[1].data['data'] as List);
      if (_unidades.isNotEmpty && _unidadId == null) {
        _unidadId = (_unidades[0]['id'] as num).toInt();
      }
    });
  }

  Future<void> _loadProduct() async {
    final dio = ref.read(dioProvider);
    final resp = await dio.get('${ApiConstants.productos}/${widget.productId}');
    final p = resp.data['data'] as Map<String, dynamic>;
    if (!mounted) return;
    _nombreCtrl.text = p['nombre'] as String? ?? '';
    _originalName = _nombreCtrl.text;
    _photoUrl = p['imagen_url'] as String?;
    _illustrative = p['imagen_ilustrativa'] == true;
    _barcodeCtrl.text = p['codigo_barras'] as String? ?? '';
    _descripCtrl.text = p['descripcion'] as String? ?? '';
    _presentacionCtrl.text = p['presentacion'] as String? ?? '';
    _originalSize = _presentacionCtrl.text;
    _precioVentaCtrl.text = p['precio_venta'].toString();
    _ultimoCosto = (p['ultimo_costo'] as num?)?.toDouble();
    _costoPromedio = (p['costo_promedio'] as num?)?.toDouble();
    _tieneCompras = p['tiene_compras'] == true;
    _precioCompraCtrl.text =
        toDouble(p['precio_compra']) > 0 ? p['precio_compra'].toString() : '';
    _unidadSimbolo = p['unidad_medida']?['simbolo'] as String? ?? '';
    for (final pack in _packs) {
      pack.dispose();
    }
    _packs
      ..clear()
      ..addAll((p['presentaciones'] as List? ?? [])
          .map((e) => _PackRow.from(Map<String, dynamic>.from(e as Map))));
    _stockActualCtrl.text = fmtQuantity(p['stock_actual']);
    _stockMinCtrl.text = fmtQuantity(p['stock_minimo']);
    _catId = (p['categoria']?['id'] as num?)?.toInt();
    _unidadId = (p['unidad_medida']?['id'] as num?)?.toInt();
    setState(() {});
  }

  Future<void> _save() async {
    if (_checkingName || _duplicate != null || _nameError != null) return;
    if (!_formKey.currentState!.validate()) return;
    setState(() => _loading = true);
    final wasEditing = _isEdit;
    try {
      final dio = ref.read(dioProvider);
      final body = {
        'nombre': _nombreCtrl.text.trim(),
        'codigo_barras': normalizeProductBarcode(_barcodeCtrl.text).isEmpty
            ? null
            : normalizeProductBarcode(_barcodeCtrl.text),
        'descripcion':
            _descripCtrl.text.trim().isEmpty ? null : _descripCtrl.text.trim(),
        'presentacion': _presentacionCtrl.text.trim().isEmpty
            ? null
            : _presentacionCtrl.text.trim(),
        'precio_venta': _number(_precioVentaCtrl.text)!,
        // El costo es opcional y solo de referencia: el real lo fija cada compra.
        if (!_tieneCompras && _number(_precioCompraCtrl.text) != null)
          'precio_compra': _number(_precioCompraCtrl.text),
        if (!_isEdit && (_number(_stockInicialCtrl.text) ?? 0) > 0) ...{
          'stock_inicial': _number(_stockInicialCtrl.text),
          'motivo_stock_inicial': _motivoInicialCtrl.text.trim(),
        },
        'stock_minimo': _number(_stockMinCtrl.text) ?? 0,
        'unidad_medida_id': _unidadId,
        'categoria_id': _catId,
        'presentaciones': _packs.map((pack) => pack.toJson()).toList(),
        'aplica_impuesto': false,
        'porcentaje_impuesto': 0,
      };
      if (_isEdit) {
        await dio.put('${ApiConstants.productos}/$_currentId', data: body);
      } else {
        final created = await dio.post(ApiConstants.productos, data: body);
        _currentId = created.data['data']['id'] as String;
        _isEdit = true;
        _originalName = _nombreCtrl.text.trim();
        _originalSize = _presentacionCtrl.text.trim();
      }
      if (_photoChanged) {
        if (_photo == null) {
          await dio.delete('${ApiConstants.productos}/$_currentId/imagen');
        } else {
          await dio.post('${ApiConstants.productos}/$_currentId/imagen',
              data: FormData.fromMap({
                'imagen':
                    MultipartFile.fromBytes(_photo!, filename: 'producto.jpg')
              }));
        }
        _photoChanged = false;
      }
      // Invalidate only after the complete operation, including the photo.
      // Other consumers (catalog and seller POS) must read the persisted DTO.
      ref.read(businessRevisionProvider.notifier).changed();
      if (mounted) {
        context.go('/products');
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content:
                Text(wasEditing ? 'Producto actualizado' : 'Producto creado')));
      }
    } on DioException catch (e) {
      final msg = e.response?.data?['error']?['message'] as String? ??
          'Error desconocido';
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(msg), backgroundColor: AppColors.error));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Acepta coma o punto decimal.
  double? _number(String? text) =>
      double.tryParse((text ?? '').trim().replaceAll(',', '.'));

  Widget _minimumField() => TextFormField(
      controller: _stockMinCtrl,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
          labelText: 'Stock mínimo', suffixText: _unidadSimbolo),
      validator: (v) =>
          (_number(v) ?? -1) < 0 ? 'Cantidad inválida' : null);

  Widget _packEditor(int index) {
    final pack = _packs[index];
    final units = _number(pack.units.text), price = _number(pack.price.text);
    return Card(
        key: ValueKey(pack),
        margin: const EdgeInsets.only(top: 12),
        child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                    flex: 3,
                    child: TextFormField(
                        key: Key('pack-name-$index'),
                        controller: pack.name,
                        decoration: const InputDecoration(
                            labelText: 'Presentación *',
                            hintText: 'Paquete x6'),
                        validator: (v) =>
                            (v ?? '').trim().isEmpty ? 'Requerido' : null)),
                const SizedBox(width: 8),
                Expanded(
                    flex: 2,
                    child: TextFormField(
                        key: Key('pack-units-$index'),
                        controller: pack.units,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                            labelText: 'Unidades *',
                            suffixText: _unidadSimbolo),
                        validator: (v) =>
                            (_number(v) ?? 0) > 0 ? null : 'Mayor que 0')),
                const SizedBox(width: 8),
                Expanded(
                    flex: 2,
                    child: TextFormField(
                        key: Key('pack-price-$index'),
                        controller: pack.price,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                            labelText: 'Precio *', prefixText: 'Bs. '),
                        validator: (v) =>
                            (_number(v) ?? -1) >= 0 ? null : 'Inválido')),
                IconButton(
                    tooltip: 'Quitar presentación',
                    onPressed: () => setState(() {
                          _packs.removeAt(index).dispose();
                        }),
                    icon: const Icon(Icons.delete_outline,
                        color: AppColors.error)),
              ]),
              const SizedBox(height: 8),
              TextFormField(
                  key: Key('pack-code-$index'),
                  controller: pack.code,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                      labelText: 'Código de barras del paquete (opcional)',
                      prefixIcon: Icon(Icons.barcode_reader))),
              if (units != null && units > 0 && price != null)
                Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                            'Equivale a ${fmtQuantity(units)} $_unidadSimbolo · Bs. ${fmtMoney(price / units)} por unidad',
                            style: TextStyle(
                                fontSize: 12,
                                color: context.colors.textSecondary)))),
            ])));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? 'Editar Producto' : 'Nuevo Producto'),
        leading: BackButton(onPressed: () => context.go('/products')),
        actions: [
          ElevatedButton(
              onPressed: _loading ||
                      _preparingPhoto ||
                      _checkingName ||
                      _duplicate != null ||
                      _nameError != null
                  ? null
                  : _save,
              style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: AppColors.primary),
              child: _loading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(_isEdit ? 'Guardar' : 'Crear')),
          const SizedBox(width: 16),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Center(
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Form(
                    key: _formKey,
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Center(
                              child: SizedBox(
                                  width: 160,
                                  height: 160,
                                  child: ClipRRect(
                                      borderRadius: BorderRadius.circular(18),
                                      child: _photo != null
                                          ? Image.memory(_photo!,
                                              fit: BoxFit.contain)
                                          : ProductPhoto(
                                              url: _photoChanged
                                                  ? null
                                                  : _photoUrl,
                                              thumbnail: false)))),
                          const SizedBox(height: 12),
                          Wrap(spacing: 8, runSpacing: 8, children: [
                            OutlinedButton.icon(
                                onPressed: _preparingPhoto || _loading
                                    ? null
                                    : () => _pickPhoto(ImageSource.gallery),
                                icon: const Icon(Icons.photo_library_outlined),
                                label: const Text('Elegir foto')),
                            if (!kIsWeb ||
                                defaultTargetPlatform ==
                                    TargetPlatform.android ||
                                defaultTargetPlatform == TargetPlatform.iOS)
                              OutlinedButton.icon(
                                  onPressed: _preparingPhoto || _loading
                                      ? null
                                      : () => _pickPhoto(ImageSource.camera),
                                  icon: const Icon(Icons.camera_alt_outlined),
                                  label: const Text('Tomar foto')),
                            if (_photo != null ||
                                (_photoUrl != null && !_photoChanged))
                              TextButton(
                                  onPressed: _loading
                                      ? null
                                      : () => setState(() {
                                            _photo = null;
                                            _photoChanged = true;
                                          }),
                                  child: const Text('Quitar foto')),
                          ]),
                          if (_illustrative && !_photoChanged)
                            Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(
                                    'La imagen actual es ilustrativa. Toma o elige la foto real del producto y guarda.',
                                    key: const Key('photo-pending-note'),
                                    style: TextStyle(
                                        color: AppColors.warning,
                                        fontWeight: FontWeight.w600))),
                          if (_preparingPhoto) const LinearProgressIndicator(),
                          const SizedBox(height: 20),
                          Text('Información General',
                              style: Theme.of(context).textTheme.titleLarge),
                          const SizedBox(height: 16),
                          TextFormField(
                              controller: _nombreCtrl,
                              onChanged: _nameChanged,
                              decoration: InputDecoration(
                                  labelText: 'Nombre *',
                                  errorText: _duplicate != null
                                      ? (_presentacionCtrl.text.trim().isEmpty
                                          ? 'Este producto ya existe. Si es otro tamaño, indícalo abajo.'
                                          : 'Este producto ya existe con ese tamaño')
                                      : _nameError,
                                  errorMaxLines: 2,
                                  helperText: _checkingName
                                      ? 'Verificando nombre…'
                                      : null),
                              validator: (v) =>
                                  v!.isEmpty ? 'Requerido' : null),
                          const SizedBox(height: 12),
                          TextFormField(
                              key: const Key('product-size'),
                              controller: _presentacionCtrl,
                              onChanged: _nameChanged,
                              maxLength: 60,
                              decoration: const InputDecoration(
                                  labelText: 'Tamaño o contenido',
                                  hintText: 'Ej.: 2 L, 500 ml, 1 kg',
                                  counterText: '',
                                  helperText:
                                      'Cada tamaño es un producto distinto, con su propio código de barras, precio y stock.',
                                  helperMaxLines: 2)),
                          if (_duplicate != null) ...[
                            Text(
                                '${_duplicate!['nombre']}${_duplicate!['presentacion'] == null ? '' : ' ${_duplicate!['presentacion']}'} · Código: ${_duplicate!['codigo_barras'] ?? 'Sin código'}'),
                            TextButton(
                                onPressed: () async {
                                  final p = _duplicate!;
                                  if (p['activo'] != true ||
                                      p['deleted_at'] != null) {
                                    try {
                                      await ref.read(dioProvider).post(
                                          '/productos/${p['id']}/reactivar');
                                    } catch (_) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(const SnackBar(
                                                content: Text(
                                                    'No se pudo reactivar el producto.')));
                                      }
                                      return;
                                    }
                                  }
                                  if (context.mounted) {
                                    context.go('/products/${p['id']}/edit');
                                  }
                                },
                                child: Text(_duplicate!['activo'] == true &&
                                        _duplicate!['deleted_at'] == null
                                    ? 'Abrir producto existente'
                                    : 'Reactivar producto existente')),
                          ],
                          if (_nameError != null)
                            TextButton(
                                onPressed: () => _nameChanged(_nombreCtrl.text),
                                child: const Text('Verificar nuevamente')),
                          const SizedBox(height: 12),
                          BarcodeInputBoundary(
                              controller: _barcodeCtrl,
                              onScan: _acceptBarcode,
                              child: TextFormField(
                                  controller: _barcodeCtrl,
                                  validator: validateProductBarcode,
                                  autocorrect: false,
                                  enableSuggestions: false,
                                  textInputAction: TextInputAction.done,
                                  onEditingComplete: () {},
                                  onFieldSubmitted: _acceptBarcode,
                                  decoration: InputDecoration(
                                      labelText: 'Código de barras',
                                      helperText:
                                          'Haz clic y escanea con lector USB/Bluetooth (Enter o Tab). Conserva los ceros iniciales.',
                                      helperMaxLines: 3,
                                      prefixIcon:
                                          const Icon(Icons.barcode_reader),
                                      suffixIcon: IconButton(
                                          tooltip: 'Escanear con cámara',
                                          icon: const Icon(
                                              Icons.camera_alt_outlined),
                                          onPressed: () async {
                                            final code =
                                                await scanProductBarcode(
                                                    context, ref);
                                            if (mounted && code != null) {
                                              _acceptBarcode(code);
                                            }
                                          })))),
                          const SizedBox(height: 12),
                          TextFormField(
                              controller: _descripCtrl,
                              maxLines: 2,
                              decoration: const InputDecoration(
                                  labelText: 'Descripción')),
                          const SizedBox(height: 24),
                          Text('Precios',
                              style: Theme.of(context).textTheme.titleLarge),
                          const SizedBox(height: 16),
                          TextFormField(
                              key: const Key('product-price'),
                              controller: _precioVentaCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              decoration: InputDecoration(
                                  labelText: 'Precio de venta *',
                                  prefixText: 'Bs. ',
                                  helperText: _unidadSimbolo.isEmpty
                                      ? 'Precio vigente por unidad base.'
                                      : 'Precio vigente por $_unidadSimbolo.'),
                              validator: (v) => (_number(v) ?? -1) < 0
                                  ? 'Escribe un precio válido'
                                  : null),
                          const SizedBox(height: 12),
                          if (_tieneCompras)
                            _CostSummary(
                                ultimo: _ultimoCosto, promedio: _costoPromedio)
                          else
                            TextFormField(
                                key: const Key('product-cost'),
                                controller: _precioCompraCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                decoration: const InputDecoration(
                                    labelText: 'Costo de referencia (opcional)',
                                    prefixText: 'Bs. ',
                                    helperText:
                                        'Puedes dejarlo vacío: el costo real se registra en cada compra y desde ahí se calculan el último costo y el costo promedio.',
                                    helperMaxLines: 3),
                                validator: (v) => (v ?? '').trim().isEmpty ||
                                        (_number(v) ?? -1) >= 0
                                    ? null
                                    : 'Escribe un costo válido'),
                          const SizedBox(height: 24),
                          Text('Stock',
                              style: Theme.of(context).textTheme.titleLarge),
                          const SizedBox(height: 16),
                          if (_isEdit) ...[
                            Row(children: [
                              Expanded(
                                  child: TextFormField(
                                      key: const Key('product-stock'),
                                      controller: _stockActualCtrl,
                                      readOnly: true,
                                      enableInteractiveSelection: false,
                                      decoration: InputDecoration(
                                          labelText: 'Stock actual (solo lectura)',
                                          suffixText: _unidadSimbolo,
                                          prefixIcon: const Icon(
                                              Icons.lock_outline,
                                              size: 18)))),
                              const SizedBox(width: 16),
                              Expanded(child: _minimumField()),
                            ]),
                            const SizedBox(height: 8),
                            Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton.icon(
                                    onPressed: () => context.go('/inventory'),
                                    icon: const Icon(Icons.tune, size: 18),
                                    label: const Text(
                                        'Corregir existencias en Inventario'))),
                          ] else ...[
                            Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                      child: TextFormField(
                                          key: const Key('product-initial-stock'),
                                          controller: _stockInicialCtrl,
                                          keyboardType: const TextInputType
                                              .numberWithOptions(decimal: true),
                                          onChanged: (_) => setState(() {}),
                                          decoration: const InputDecoration(
                                              labelText:
                                                  'Existencia inicial (opcional)',
                                              hintText: '0'),
                                          validator: (v) =>
                                              (v ?? '').trim().isEmpty ||
                                                      (_number(v) ?? -1) >= 0
                                                  ? null
                                                  : 'Cantidad inválida')),
                                  const SizedBox(width: 16),
                                  Expanded(child: _minimumField()),
                                ]),
                            if ((_number(_stockInicialCtrl.text) ?? 0) > 0) ...[
                              const SizedBox(height: 12),
                              TextFormField(
                                  key: const Key('product-initial-reason'),
                                  controller: _motivoInicialCtrl,
                                  maxLength: 200,
                                  decoration: const InputDecoration(
                                      labelText: 'Motivo de la existencia inicial *',
                                      hintText:
                                          'Ej.: conteo al abrir el sistema',
                                      counterText: ''),
                                  validator: (v) => (v ?? '').trim().length < 3
                                      ? 'Indica el motivo'
                                      : null),
                            ],
                          ],
                          const SizedBox(height: 12),
                          const Text(
                              'El stock cambia solo con movimientos: compras recibidas, ventas y ajustes de Inventario con su motivo.'),
                          const SizedBox(height: 24),
                          Row(children: [
                            Expanded(
                                child: Text('Paquetes o cajas de venta',
                                    style:
                                        Theme.of(context).textTheme.titleLarge)),
                            TextButton.icon(
                                key: const Key('product-add-pack'),
                                onPressed: () =>
                                    setState(() => _packs.add(_PackRow())),
                                icon: const Icon(Icons.add, size: 18),
                                label: const Text('Agregar')),
                          ]),
                          const Text(
                              'Opcional. Si también vendes el paquete completo, indica cuántas unidades base contiene: al venderlo se descuentan esas unidades del stock.'),
                          for (var i = 0; i < _packs.length; i++)
                            _packEditor(i),
                          const SizedBox(height: 24),
                          Text('Clasificación',
                              style: Theme.of(context).textTheme.titleLarge),
                          const SizedBox(height: 16),
                          if (_unidades.isNotEmpty)
                            DropdownButtonFormField<int>(
                                borderRadius: BorderRadius.circular(18),
                                initialValue: _unidadId,
                                decoration: const InputDecoration(
                                    labelText:
                                        'Unidad base de inventario y venta *',
                                    helperText:
                                        'Si se vende por botella, el stock se cuenta en botellas aunque llegue en paquetes.',
                                    helperMaxLines: 2),
                                items: _unidades
                                    .map((u) => DropdownMenuItem(
                                        value: (u['id'] as num).toInt(),
                                        child: Text(
                                            '${u['nombre']} (${u['simbolo']})')))
                                    .toList(),
                                onChanged: (v) => setState(() {
                                      _unidadId = v;
                                      _unidadSimbolo = _unidades.firstWhere(
                                              (u) => (u['id'] as num).toInt() == v,
                                              orElse: () => const {})['simbolo']
                                          as String? ??
                                          '';
                                    }),
                                validator: (v) =>
                                    v == null ? 'Requerido' : null),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<int>(
                                key: ValueKey('category-${_categorias.length}-$_catId'),
                                borderRadius: BorderRadius.circular(18),
                                initialValue: _categorias.any((c) =>
                                        (c['id'] as num).toInt() == _catId)
                                    ? _catId
                                    : null,
                                decoration: const InputDecoration(
                                    labelText: 'Categoría'),
                                isExpanded: true,
                                items: [
                                  const DropdownMenuItem(
                                      value: null,
                                      child: Text('Sin categoría')),
                                  ..._categorias.map((c) => DropdownMenuItem(
                                      value: (c['id'] as num).toInt(),
                                      child: Text(c['nombre'] as String)))
                                ],
                                onChanged: (v) => setState(() => _catId = v)),
                          Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                  key: const Key('manage-categories'),
                                  onPressed: () async {
                                    await showCategoriesDialog(context);
                                    if (mounted) await _loadCatalogs();
                                  },
                                  icon: const Icon(Icons.category_outlined,
                                      size: 18),
                                  label:
                                      const Text('Administrar categorías'))),
                          const SizedBox(height: 32),
                        ])))),
      ),
    );
  }
}

class _PackRow {
  _PackRow({this.id});
  factory _PackRow.from(Map<String, dynamic> json) => _PackRow(id: json['id'] as String?)
    ..name.text = json['nombre'] as String? ?? ''
    ..units.text = fmtQuantity(json['unidades'])
    ..price.text = fmtMoney(json['precio_venta'])
    ..code.text = json['codigo_barras'] as String? ?? '';
  final String? id;
  final name = TextEditingController(),
      units = TextEditingController(),
      price = TextEditingController(),
      code = TextEditingController();
  double _n(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '.')) ?? 0;
  Map<String, dynamic> toJson() => {
        if (id != null) 'id': id,
        'nombre': name.text.trim(),
        'unidades': _n(units),
        'precio_venta': _n(price),
        'codigo_barras': code.text.trim().isEmpty ? null : code.text.trim(),
      };
  void dispose() {
    for (final c in [name, units, price, code]) {
      c.dispose();
    }
  }
}

/// Costos calculados por las compras recibidas (solo lectura).
class _CostSummary extends StatelessWidget {
  const _CostSummary({required this.ultimo, required this.promedio});
  final double? ultimo, promedio;
  @override
  Widget build(BuildContext context) {
    Widget cell(String label, double? value) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label,
              style:
                  TextStyle(fontSize: 12, color: context.colors.textSecondary)),
          const SizedBox(height: 2),
          Text(value == null ? 'Sin datos' : 'Bs. ${value.toStringAsFixed(4)}',
              style: const TextStyle(fontWeight: FontWeight.w700)),
        ]));
    return Container(
        key: const Key('product-cost-summary'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: context.colors.primary50,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: context.colors.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            cell('Último costo', ultimo),
            cell('Costo promedio', promedio)
          ]),
          const SizedBox(height: 6),
          Text('Calculados a partir de las compras recibidas. No se editan aquí.',
              style:
                  TextStyle(fontSize: 12, color: context.colors.textSecondary)),
        ]));
  }
}
