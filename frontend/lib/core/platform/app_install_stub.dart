import 'package:flutter/foundation.dart';

void showInstallHelp({bool dark = false}) {}
VoidCallback observeInstallAvailability(ValueChanged<bool> callback) {
  callback(false);
  return () {};
}
