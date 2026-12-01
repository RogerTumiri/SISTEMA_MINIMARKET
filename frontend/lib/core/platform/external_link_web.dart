import 'dart:js_interop';

@JS('window.open')
external JSAny? _open(JSString url, JSString target, JSString features);

@JS('navigator.userAgent')
external String get _userAgent;

/// Abre correo, teléfono o WhatsApp. mailto/tel usan la misma pestaña para que
/// el sistema operativo lance su aplicación sin dejar una pestaña vacía.
bool openExternal(String url) {
  final sameTab = url.startsWith('mailto:') || url.startsWith('tel:');
  _open(url.toJS, (sameTab ? '_self' : '_blank').toJS,
      (sameTab ? '' : 'noopener,noreferrer').toJS);
  return true;
}

/// Resumen del navegador para la solicitud de soporte (sin identificadores).
String describeBrowser() {
  final ua = _userAgent;
  final browser = ua.contains('Edg/')
      ? 'Edge'
      : ua.contains('OPR/')
          ? 'Opera'
          : ua.contains('Chrome/')
              ? 'Chrome'
              : ua.contains('Firefox/')
                  ? 'Firefox'
                  : ua.contains('Safari/')
                      ? 'Safari'
                      : 'Navegador';
  final system = ua.contains('Android')
      ? 'Android'
      : RegExp('iPhone|iPad|iPod').hasMatch(ua)
          ? 'iOS'
          : ua.contains('Windows')
              ? 'Windows'
              : ua.contains('Mac OS')
                  ? 'macOS'
                  : ua.contains('Linux')
                      ? 'Linux'
                      : 'Sistema desconocido';
  return '$browser · $system';
}
