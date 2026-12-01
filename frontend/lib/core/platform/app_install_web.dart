import 'dart:js_interop';
import 'package:flutter/foundation.dart';

@JS('miniMarketShowInstall')
external void _showInstallHelp(JSString theme);

void showInstallHelp({bool dark = false}) =>
    _showInstallHelp((dark ? 'dark' : 'light').toJS);

@JS('miniMarketSubscribeInstall')
external JSFunction _subscribe(JSFunction callback);

VoidCallback observeInstallAvailability(ValueChanged<bool> callback) {
  final unsubscribe =
      _subscribe(((JSBoolean value) => callback(value.toDart)).toJS);
  return () => unsubscribe.callAsFunction();
}
