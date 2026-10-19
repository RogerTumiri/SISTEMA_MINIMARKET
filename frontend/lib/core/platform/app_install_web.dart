import 'dart:js_interop';
import 'package:flutter/foundation.dart';

@JS('miniMarketShowInstall')
external void _showInstallHelp();

void showInstallHelp() => _showInstallHelp();

@JS('miniMarketSubscribeInstall')
external JSFunction _subscribe(JSFunction callback);

VoidCallback observeInstallAvailability(ValueChanged<bool> callback) {
  final unsubscribe=_subscribe(((JSBoolean value)=>callback(value.toDart)).toJS);
  return ()=>unsubscribe.callAsFunction();
}
