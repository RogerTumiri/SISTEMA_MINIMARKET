import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/auth_state.dart';
import '../../providers/auth_provider.dart';
import 'branch_selector.dart';

class LoginBranchPanel extends ConsumerStatefulWidget {
  const LoginBranchPanel({super.key, required this.state});
  final AuthBranchRequired state;
  @override
  ConsumerState<LoginBranchPanel> createState() => _LoginBranchPanelState();
}

class _LoginBranchPanelState extends ConsumerState<LoginBranchPanel> {
  String? selected;
  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final choice = selected ?? state.user.sucursalId;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Elige dónde trabajar',
          style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 8),
      Text(
          'Hola, ${state.user.nombreCompleto}. Estas son las sucursales autorizadas para tu cuenta.'),
      const SizedBox(height: 20),
      BranchSelector(
          items: state.branches,
          selected: choice,
          onChanged: state.busy ? null : (id) => setState(() => selected = id)),
      if (state.error != null)
        Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(state.error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error))),
      const SizedBox(height: 20),
      FilledButton(
          onPressed: state.busy || choice == null
              ? null
              : () => ref.read(authProvider.notifier).selectLoginBranch(choice),
          child: Text(state.busy ? 'Abriendo sucursal…' : 'Abrir sucursal')),
      TextButton(
          onPressed: state.busy
              ? null
              : () => ref.read(authProvider.notifier).logout(),
          child: const Text('Cerrar sesión')),
    ]);
  }
}
