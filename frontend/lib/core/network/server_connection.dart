import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/api_constants.dart';
import '../storage/session_storage.dart';

final connectionRevision = ValueNotifier<int>(0);

String normalizeServer(String input) {
  final uri = Uri.tryParse(input.trim());
  if (uri == null || !uri.hasAuthority || uri.host.isEmpty ||
      !['https', 'http'].contains(uri.scheme) || uri.userInfo.isNotEmpty ||
      uri.hasQuery || uri.hasFragment || !['', '/', '/api/v1', '/api/v1/'].contains(uri.path)) {
    throw const FormatException('Introduce una dirección http:// o https:// sin usuario ni rutas adicionales.');
  }
  if (['localhost','127.0.0.1','0.0.0.0','::1'].contains(uri.host)) {
    throw const FormatException('Usa la dirección de la computadora del negocio, no localhost.');
  }
  if (uri.scheme == 'http') {
    final octets = uri.host.split('.').map(int.tryParse).toList();
    final valid = octets.length == 4 && octets.every((n)=>n != null && n >= 0 && n <= 255);
    final private = valid && (octets[0] == 10 || (octets[0] == 192 && octets[1] == 168) ||
      (octets[0] == 172 && octets[1]! >= 16 && octets[1]! <= 31) ||
      (octets[0] == 100 && octets[1]! >= 64 && octets[1]! <= 127));
    if (!private) throw const FormatException('Para esta dirección utiliza HTTPS. HTTP solo se admite en redes privadas.');
  }
  return '${uri.origin}/api/v1';
}

Future<void> loadServerConnection() async {
  if (!kIsWeb) {
    final stored = (await SharedPreferences.getInstance()).getString('server_url');
    if (stored != null) {
      try { ApiConstants.runtimeUrl = normalizeServer(stored); } on FormatException { /* Request configuration again. */ }
    }
  }
}

Future<void> configureServer(BuildContext context) async {
  final controller = TextEditingController(text: ApiConstants.baseUrl.replaceFirst(RegExp(r'/api/v1/?$'), ''));
  String? error;
  bool saving = false;
  final saved = await showDialog<bool>(context: context, builder: (dialogContext) => StatefulBuilder(builder:(context,setState) => AlertDialog(
    title: const Text('Servidor del negocio'),
    content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Text('Introduce la IP local o la dirección HTTPS privada de Tailscale. El cambio cierra la sesión y requiere volver a ingresar.'),
      const SizedBox(height: 16),
      TextField(controller: controller, enabled: !saving, keyboardType: TextInputType.url,
        decoration: InputDecoration(labelText:'Dirección del servidor', hintText:'http://192.168.1.50:8080',errorText:error)),
    ])),
    actions: [TextButton(onPressed:saving?null:()=>Navigator.pop(dialogContext,false),child:const Text('Cancelar')),
      FilledButton(onPressed:saving?null:() async {
        try {
          final url=normalizeServer(controller.text);
          if (defaultTargetPlatform == TargetPlatform.iOS && url.startsWith('http:')) {
            throw const FormatException('En iPhone configura la dirección HTTPS del negocio.');
          }
          setState(()=>saving=true);
          await sessionStorage.deleteAll();
          final prefs=await SharedPreferences.getInstance();
          if (!await prefs.setString('server_url',url)) throw Exception('No se pudo guardar');
          ApiConstants.runtimeUrl=url;
          if(dialogContext.mounted)Navigator.pop(dialogContext,true);
        } catch(e) { if(context.mounted)setState(() {saving=false;error=e is FormatException?e.message:'No se pudo guardar la conexión.';}); }
      },child:Text(saving?'Guardando…':'Guardar'))],
  )));
  // Dispose after the dialog exit animation has released its text field.
  await Future<void>.delayed(const Duration(milliseconds:300));
  controller.dispose();
  if(saved==true)connectionRevision.value++;
}
