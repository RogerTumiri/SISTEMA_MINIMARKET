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
import '../../../../core/constants/api_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/barcode_scanner_screen.dart';

class ProductFormScreen extends ConsumerStatefulWidget {
  final String? productId;
  const ProductFormScreen({super.key, this.productId});
  @override
  ConsumerState<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends ConsumerState<ProductFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nombreCtrl = TextEditingController();
  final _barcodeCtrl = TextEditingController();
  final _descripCtrl = TextEditingController();
  final _precioVentaCtrl = TextEditingController();
  final _precioCompraCtrl = TextEditingController();
  final _stockActualCtrl = TextEditingController(text: '0');
  final _stockMinCtrl = TextEditingController(text: '5');

  List<Map<String, dynamic>> _categorias = [];
  List<Map<String, dynamic>> _unidades = [];
  int? _catId;
  int? _unidadId;
  bool _loading = false;
  bool _isEdit = false;
  String? _currentId;
  String? _photoUrl;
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
  Map<String, dynamic>? _duplicate;

  void _nameChanged(String value) {
    _nameDebounce?.cancel();
    _nameRequest++;
    setState(() {
      _duplicate = null;
      _nameError = null;
      _checkingName = value.trim().isNotEmpty && value.trim() != _originalName;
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
            'nombre': value.trim(),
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
      _stockMinCtrl
    ]) {
      c.dispose();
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
    _barcodeCtrl.text = p['codigo_barras'] as String? ?? '';
    _descripCtrl.text = p['descripcion'] as String? ?? '';
    _precioVentaCtrl.text = p['precio_venta'].toString();
    _precioCompraCtrl.text = p['precio_compra'].toString();
    _stockActualCtrl.text = p['stock_actual'].toString();
    _stockMinCtrl.text = p['stock_minimo'].toString();
    _catId = (p['categoria']?['id'] as num?)?.toInt();
    _unidadId = (p['unidad_medida']?['id'] as num?)?.toInt();
    setState(() {});
  }

  Future<void> _save() async {
    if (_checkingName || _duplicate != null || _nameError != null) return;
    if (!_formKey.currentState!.validate()) return;
    setState(() => _loading = true);
    try {
      final dio = ref.read(dioProvider);
      final body = {
        'nombre': _nombreCtrl.text.trim(),
        'codigo_barras':
            _barcodeCtrl.text.trim().isEmpty ? null : _barcodeCtrl.text.trim(),
        'descripcion':
            _descripCtrl.text.trim().isEmpty ? null : _descripCtrl.text.trim(),
        'precio_venta': double.parse(_precioVentaCtrl.text),
        'precio_compra': double.parse(_precioCompraCtrl.text),
        if (!_isEdit) 'stock_actual': 0,
        'stock_minimo': double.parse(_stockMinCtrl.text),
        'unidad_medida_id': _unidadId,
        if (_catId != null) 'categoria_id': _catId,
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
      if (mounted) {
        context.go('/products');
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content:
                Text(_isEdit ? 'Producto actualizado' : 'Producto creado')));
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
                                      ? 'Este producto ya existe'
                                      : _nameError,
                                  helperText: _checkingName
                                      ? 'Verificando nombre…'
                                      : null),
                              validator: (v) =>
                                  v!.isEmpty ? 'Requerido' : null),
                          if (_duplicate != null) ...[
                            Text(
                                '${_duplicate!['nombre']} · Código: ${_duplicate!['codigo_barras'] ?? 'Sin código'}'),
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
                          TextFormField(
                              controller: _barcodeCtrl,
                              decoration: InputDecoration(
                                  labelText: 'Código de barras',
                                  prefixIcon: const Icon(Icons.barcode_reader),
                                  suffixIcon: IconButton(
                                      tooltip: 'Escanear con cámara',
                                      icon:
                                          const Icon(Icons.camera_alt_outlined),
                                      onPressed: () async {
                                        final code = await scanProductBarcode(
                                            context, ref);
                                        if (mounted && code != null) {
                                          _barcodeCtrl.text = code;
                                        }
                                      }))),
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
                          Row(children: [
                            Expanded(
                                child: TextFormField(
                                    controller: _precioCompraCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    decoration: const InputDecoration(
                                        labelText: 'Precio Compra *',
                                        prefixText: 'Bs. '),
                                    validator: (v) => (v!.isEmpty ||
                                            double.tryParse(v) == null)
                                        ? 'Inválido'
                                        : null)),
                            const SizedBox(width: 16),
                            Expanded(
                                child: TextFormField(
                                    controller: _precioVentaCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    decoration: const InputDecoration(
                                        labelText: 'Precio Venta *',
                                        prefixText: 'Bs. '),
                                    validator: (v) => (v!.isEmpty ||
                                            double.tryParse(v) == null)
                                        ? 'Inválido'
                                        : null)),
                          ]),
                          const SizedBox(height: 24),
                          Text('Stock',
                              style: Theme.of(context).textTheme.titleLarge),
                          const SizedBox(height: 16),
                          Row(children: [
                            Expanded(
                                child: TextFormField(
                                    controller: _stockActualCtrl,
                                    readOnly: true,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    decoration: const InputDecoration(
                                        labelText: 'Stock Actual'))),
                            const SizedBox(width: 16),
                            Expanded(
                                child: TextFormField(
                                    controller: _stockMinCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    decoration: const InputDecoration(
                                        labelText: 'Stock Mínimo'))),
                          ]),
                          const SizedBox(height: 24),
                          const Text(
                              'El producto es la ficha del catálogo. Registra sus existencias y fechas de vencimiento por lote en Compras. Para diferencias del conteo físico usa Inventario.'),
                          const SizedBox(height: 16),
                          Text('Clasificación',
                              style: Theme.of(context).textTheme.titleLarge),
                          const SizedBox(height: 16),
                          if (_unidades.isNotEmpty)
                            DropdownButtonFormField<int>(
                                borderRadius: BorderRadius.circular(18),
                                initialValue: _unidadId,
                                decoration: const InputDecoration(
                                    labelText: 'Unidad de Medida *'),
                                items: _unidades
                                    .map((u) => DropdownMenuItem(
                                        value: (u['id'] as num).toInt(),
                                        child: Text(
                                            '${u['nombre']} (${u['simbolo']})')))
                                    .toList(),
                                onChanged: (v) => setState(() => _unidadId = v),
                                validator: (v) =>
                                    v == null ? 'Requerido' : null),
                          const SizedBox(height: 12),
                          if (_categorias.isNotEmpty)
                            DropdownButtonFormField<int>(
                                borderRadius: BorderRadius.circular(18),
                                initialValue: _catId,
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
                          const SizedBox(height: 12),
                          const SizedBox(height: 32),
                        ])))),
      ),
    );
  }
}
