import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import '../../features/auth/models/auth_state.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../constants/api_constants.dart';
import '../storage/session_storage.dart';
import 'business_revision.dart';

/// Cada conexión pertenece a la cuenta autenticada; el servidor decide su sala.
final businessEventsProvider = StreamProvider.autoDispose<String>((ref) {
  final auth = ref.watch(authProvider);
  if (auth is! AuthAuthenticated || auth.user.rol == 'AUDITOR_GENERAL') {
    return const Stream.empty();
  }
  final events = StreamController<String>();
  final socket = io.io(Uri.parse(ApiConstants.baseUrl).origin,
      io.OptionBuilder().setTransports(['websocket']).disableAutoConnect()
          .enableForceNew().setAuth({'token': auth.token}).build());
  var disposed = false;
  var token = auth.token;
  Timer? timer;
  for (final event in ['venta.nueva', 'venta.anulada', 'caja.apertura', 'caja.cierre', 'producto.actualizado']) {
    socket.on(event, (_) { if (!disposed) events.add(event); });
  }
  socket.onConnect((_) { if (!disposed) events.add('reconexion'); });
  Future<void> connectWithCurrentToken() async {
    String? current;
    try { current = await sessionStorage.read(key: 'access_token'); } catch (_) { return; }
    if (disposed || current == null) return;
    timer ??= Timer.periodic(const Duration(seconds: 10), (_) => unawaited(connectWithCurrentToken()));
    if (current != token) {
      token = current;
      socket.auth = {'token': token};
      socket.disconnect();
    }
    if (!socket.connected) socket.connect();
  }
  unawaited(connectWithCurrentToken());
  // También reconecta después de un cierre del servidor o de rotar el token.
  ref.onDispose(() { disposed = true; timer?.cancel(); socket.dispose(); unawaited(events.close()); });
  return events.stream;
});

final businessLiveUpdatesProvider = Provider.autoDispose<void>((ref) {
  ref.listen(businessEventsProvider, (_, next) {
    if (next.hasValue) ref.read(businessRevisionProvider.notifier).changed();
  });
});
