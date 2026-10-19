import 'dart:js_interop';

@JS('miniMarketShowInstall')
external void _showInstallHelp();

void showInstallHelp() => _showInstallHelp();
