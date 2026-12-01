import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../network/business_events.dart';
import '../theme/app_theme.dart';
import '../widgets/brand_logo.dart';
import '../widgets/expiry_notifications.dart';
import '../widgets/theme_mode_button.dart';
import '../widgets/curved_module_navigation.dart';
import '../widgets/install_app_button.dart';
import '../navigation/app_modules.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../../features/auth/models/auth_state.dart';
import '../../features/auth/models/usuario_model.dart';

class MainLayout extends ConsumerWidget {
  const MainLayout({super.key, required this.child, this.onNavigate});
  final Widget child;
  final ValueChanged<String>? onNavigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(businessLiveUpdatesProvider);
    final auth = ref.watch(authProvider);
    final user = auth is AuthAuthenticated ? auth.user : null;
    final isAdmin = user?.isAdmin ?? false;
    final location = GoRouterState.of(context).matchedLocation;
    void navigate(String route) {
      if (route == location) return;
      FocusManager.instance.primaryFocus?.unfocus();
      if (onNavigate != null) {
        onNavigate!(route);
      } else {
        context.go(route);
      }
    }

    final modules = appModules.where((d) => !d.adminOnly || isAdmin).toList();
    final primary = (isAdmin ? mobileAdminModules : primaryModules)
        .where((d) => !d.adminOnly || isAdmin)
        .toList();
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final selected = primary.indexWhere((d) => d.matches(location));
    final current = modules.where((d) => d.matches(location)).firstOrNull;
    final title = location == '/products/new'
        ? 'Nuevo producto'
        : location.endsWith('/edit')
            ? 'Editar producto'
            : wide
                ? current?.label ?? 'PredictStock'
                : compactModuleTitle(current?.label ?? 'PredictStock');

    return Scaffold(
      backgroundColor: context.colors.background,
      drawer: wide
          ? null
          : _ModuleMenu(
              user: user,
              modules: modules
                  .where((module) => !primary
                      .any((destination) => destination.route == module.route))
                  .toList(),
              location: location,
              onNavigate: navigate,
              onLogout: () => ref.read(authProvider.notifier).logout()),
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(68),
        child: Material(
            color: context.colors.surface,
            child: SafeArea(
                bottom: false,
                child: Container(
                    height: 68,
                    decoration: BoxDecoration(
                        border: Border(
                            bottom: BorderSide(color: context.colors.border))),
                    // NavigationToolbar centra el título sobre todo el ancho,
                    // aunque los bloques laterales midan distinto (escritorio).
                    child: NavigationToolbar(
                      centerMiddle: true,
                      middleSpacing: wide ? 16 : 0,
                      leading: SizedBox(
                          width: wide ? 200 : 96,
                          child: Row(children: [
                            if (wide) const SizedBox(width: 20),
                            if (!wide)
                              Builder(
                                  builder: (headerContext) => IconButton(
                                      key: const Key('module-menu'),
                                      tooltip: 'Abrir menú',
                                      icon: const Icon(Icons.menu_rounded),
                                      onPressed: () =>
                                          Scaffold.of(headerContext)
                                              .openDrawer())),
                            const BrandSymbol(size: 32),
                            if (wide) ...[
                              const SizedBox(width: 8),
                              const Flexible(
                                  child: Text('PredictStock',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700))),
                            ],
                          ])),
                      middle: Semantics(
                              header: true,
                              child: Text(title,
                                  key: const Key('current-module-title'),
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: wide ? 20 : 16,
                                      fontWeight: FontWeight.w700,
                                      color: context.colors.textPrimary))),
                      trailing: wide
                          ? _DesktopActions(
                            user: user,
                            isAdmin: isAdmin,
                            onSell: () => navigate('/pos'),
                            onHelp: () => navigate(helpModule.route),
                            onInstall: () => ref
                                .read(appInstallBridgeProvider)
                                .showHelp(
                                    dark: Theme.of(context).brightness ==
                                        Brightness.dark),
                            onLogout: () =>
                                ref.read(authProvider.notifier).logout())
                          : SizedBox(
                            width: 96,
                            child: Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  if (isAdmin) const ExpiryNotifications(),
                                  IconButton(
                                      tooltip: 'Nueva venta',
                                      onPressed: () => navigate('/pos'),
                                      icon: const Icon(
                                          Icons.add_shopping_cart_outlined)),
                                ])),
                    )))),
      ),
      body: Row(children: [
        if (wide)
          _DesktopSidebar(
              user: user,
              modules: modules,
              location: location,
              onNavigate: navigate),
        Expanded(child: child),
      ]),
      bottomNavigationBar: wide
          ? null
          : CurvedModuleNavigation(
              destinations: primary,
              selected: selected,
              onSelected: (i) => navigate(primary[i].route)),
    );
  }
}

class _ModuleMenu extends StatelessWidget {
  const _ModuleMenu(
      {required this.user,
      required this.modules,
      required this.location,
      required this.onNavigate,
      required this.onLogout});
  final UsuarioModel? user;
  final List<AppModule> modules;
  final String location;
  final ValueChanged<String> onNavigate;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    final name = user?.nombreCompleto.trim() ?? '';
    final initials = name.isEmpty
        ? '?'
        : name
            .split(RegExp(r'\s+'))
            .take(2)
            .map((part) => part.characters.first.toUpperCase())
            .join();
    final secondary = TextStyle(fontSize: 12, color: context.colors.textSecondary);
    return Drawer(
        width: 300,
        child: SafeArea(
            child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 16),
                children: [
          Row(children: [
            const BrandSymbol(size: 30),
            const SizedBox(width: 10),
            const Expanded(
                child: Text('PredictStock',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
            IconButton(
                tooltip: 'Cerrar menú',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close, size: 20),
                onPressed: () => Navigator.pop(context)),
          ]),
          const SizedBox(height: 10),
          // Cuenta en una tarjeta compacta: nombre, rol y tienda en dos líneas.
          Container(
              key: const Key('drawer-account'),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                  color: context.colors.background,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: context.colors.border)),
              child: Row(children: [
                CircleAvatar(
                    radius: 17,
                    backgroundColor: context.colors.primary50,
                    child: Text(initials,
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: context.colors.primaryInk))),
                const SizedBox(width: 10),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(name.isEmpty ? 'Mi cuenta' : name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Row(children: [
                        Text(
                            user?.isAdmin == true
                                ? 'Administrador'
                                : 'Vendedor',
                            style: secondary),
                        if (user?.sucursalNombre != null) ...[
                          Text(' · ', style: secondary),
                          Flexible(
                              child: Text(user!.sucursalNombre!,
                                  key: const Key('active-branch'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: secondary)),
                        ],
                      ]),
                    ])),
              ])),
          const SizedBox(height: 10),
          for (final module in modules.where((m) => m.route == '/ai'))
            _item(context, module, featured: true),
          for (final module in modules.where(
              (m) => m.route != '/ai' && m.route != helpModule.route))
            _item(context, module),
          const Divider(height: 20),
          _item(context, helpModule),
          const SizedBox(height: 4),
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Row(children: [
                Icon(Icons.dark_mode_outlined,
                    size: 22, color: context.colors.textSecondary),
                const SizedBox(width: 16),
                const Expanded(
                    child: Text('Apariencia',
                        style: TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w500))),
                const ThemeModeButton(),
              ])),
          ListTile(
              dense: true,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              leading: const Icon(Icons.logout_rounded),
              title: const Text('Cerrar sesión',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
              onTap: () {
                Navigator.pop(context);
                onLogout();
              }),
          const _InstallAppTile(),
        ])));
  }

  Widget _item(BuildContext context, AppModule module,
      {bool featured = false}) {
    final active = module.matches(location);
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: ListTile(
            key: ValueKey('drawer-${module.route}'),
            dense: true,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            tileColor: featured ? context.colors.primary50 : null,
            selected: active,
            selectedTileColor: context.colors.primary50,
            selectedColor: context.colors.primaryInk,
            leading: Icon(module.icon,
                color: featured ? context.colors.primaryInk : null),
            title: Text(module.label,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: featured || active
                        ? FontWeight.w700
                        : FontWeight.w500)),
            onTap: () {
              Navigator.pop(context);
              onNavigate(module.route);
            }));
  }
}

/// «Instalar acceso directo» del menú: abre la ayuda de instalación del navegador (PWA,
/// APK publicado o pasos de Safari). Se oculta si ya se usa como app instalada.
class _InstallAppTile extends ConsumerStatefulWidget {
  const _InstallAppTile();
  @override
  ConsumerState<_InstallAppTile> createState() => _InstallAppTileState();
}

class _InstallAppTileState extends ConsumerState<_InstallAppTile> {
  bool _available = false;
  VoidCallback? _unsubscribe;

  @override
  void initState() {
    super.initState();
    _unsubscribe =
        ref.read(appInstallBridgeProvider).observeAvailability((value) {
      if (mounted && value != _available) setState(() => _available = value);
    });
  }

  @override
  void dispose() {
    _unsubscribe?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_available) return const SizedBox.shrink();
    return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: ListTile(
            key: const Key('drawer-install-app'),
            dense: true,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            tileColor: context.colors.primary50,
            iconColor: context.colors.primaryInk,
            textColor: context.colors.primaryInk,
            leading: const Icon(Icons.install_mobile_outlined),
            title: const Text(installShortcutLabel,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            subtitle: const Text('Ícono de PredictStock en tu celular o computadora',
                style: TextStyle(fontSize: 11)),
            onTap: () {
              final dark = Theme.of(context).brightness == Brightness.dark;
              Navigator.pop(context);
              ref.read(appInstallBridgeProvider).showHelp(dark: dark);
            }));
  }
}

class _DesktopSidebar extends StatelessWidget {
  const _DesktopSidebar(
      {required this.user,
      required this.modules,
      required this.location,
      required this.onNavigate});
  final UsuarioModel? user;
  final List<AppModule> modules;
  final String location;
  final ValueChanged<String> onNavigate;

  @override
  Widget build(BuildContext context) => Container(
        key: const Key('desktop-sidebar'),
        width: 244,
        decoration: BoxDecoration(
            color: context.colors.surface,
            border: Border(right: BorderSide(color: context.colors.border))),
        child: Column(children: [
          Expanded(
              child: ListView(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
                  children: [
                _label(context, 'OPERACIÓN DIARIA'),
                for (final module in modules.where((m) =>
                    primaryModules.any((p) => p.route == m.route) ||
                    m.route == '/reports'))
                  _item(context, module),
                if (modules.any((m) => managementModules.any(
                    (p) => p.route == m.route && p.route != '/reports'))) ...[
                  const SizedBox(height: 24),
                  _label(context, 'GESTIÓN DEL NEGOCIO'),
                  for (final module in modules.where((m) => managementModules
                      .any((p) => p.route == m.route && p.route != '/reports')))
                    _item(context, module),
                ],
                const SizedBox(height: 24),
                _label(context, 'AYUDA'),
                _item(context, helpModule),
              ])),
          if (user?.sucursalNombre != null) ...[
            const Divider(height: 1),
            Padding(
                padding: const EdgeInsets.all(20),
                child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(user!.sucursalNombre!,
                        key: const Key('active-branch'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: context.colors.textSecondary,
                            fontSize: 12)))),
          ],
        ]),
      );

  Widget _label(BuildContext context, String label) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 8, 12),
      child: Text(label,
          style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: .6,
              color: context.colors.textSecondary)));

  // Solo estilo: el módulo activo es una píldora con sombra suave.
  Widget _item(BuildContext context, AppModule module) => Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: DecoratedBox(
        decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            boxShadow: module.matches(location)
                ? [
                    BoxShadow(
                        color: context.colors.shadow,
                        blurRadius: 14,
                        offset: const Offset(0, 5))
                  ]
                : const []),
        child: Material(
          color: Colors.transparent,
          child: ListTile(
              key: ValueKey('sidebar-${module.route}'),
              minTileHeight: 48,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              selected: module.matches(location),
              selectedColor: context.colors.primaryInk,
              selectedTileColor: context.colors.primary50,
              leading: Icon(module.icon, size: 22),
              title: Text(module.label,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: module.matches(location)
                          ? FontWeight.w700
                          : FontWeight.w500)),
              onTap: () => onNavigate(module.route)))));
}

class _DesktopActions extends StatelessWidget {
  const _DesktopActions(
      {required this.user,
      required this.isAdmin,
      required this.onSell,
      required this.onHelp,
      required this.onInstall,
      required this.onLogout});
  final UsuarioModel? user;
  final bool isAdmin;
  final VoidCallback onSell, onHelp, onInstall, onLogout;

  @override
  Widget build(BuildContext context) {
    final expanded = MediaQuery.sizeOf(context).width >= 1100 &&
        MediaQuery.textScalerOf(context).scale(14) <= 19;
    return Row(
        key: const Key('desktop-header-actions'),
        mainAxisSize: MainAxisSize.min,
        children: [
          Tooltip(
              message: 'Nueva venta',
              child: FilledButton.icon(
                  onPressed: onSell,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Nueva venta'))),
          const SizedBox(width: 16),
          Container(width: 1, height: 28, color: context.colors.border),
          const SizedBox(width: 12),
          if (isAdmin) const ExpiryNotifications(),
          const ThemeModeButton(),
          PopupMenuButton<String>(
            key: const Key('account-menu'),
            tooltip: 'Mi cuenta',
            onSelected: (value) {
              if (value == 'logout') onLogout();
              if (value == 'help') onHelp();
              if (value == 'install') onInstall();
            },
            itemBuilder: (_) => [
              PopupMenuItem<String>(
                  enabled: false,
                  child: Text(user?.nombreCompleto ?? 'Mi cuenta')),
              const PopupMenuDivider(),
              const PopupMenuItem(
                  value: 'help',
                  child: Row(children: [
                    Icon(Icons.support_agent_rounded, size: 20),
                    SizedBox(width: 12),
                    Text('Centro de ayuda'),
                  ])),
              const PopupMenuItem(
                  value: 'install',
                  child: Row(children: [
                    Icon(Icons.install_mobile_outlined, size: 20),
                    SizedBox(width: 12),
                    Text(installShortcutLabel),
                  ])),
              const PopupMenuDivider(),
              const PopupMenuItem(
                  value: 'logout',
                  child: Row(children: [
                    Icon(Icons.logout_rounded, size: 20),
                    SizedBox(width: 12),
                    Text('Cerrar sesión'),
                  ])),
            ],
            child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  CircleAvatar(
                      radius: 18,
                      backgroundColor: context.colors.primary50,
                      child: Icon(Icons.person_outline_rounded,
                          color: context.colors.primaryInk, size: 22)),
                  if (expanded) ...[
                    const SizedBox(width: 10),
                    ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 150),
                        child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                  user?.nombreCompleto.split(' ').first ??
                                      'Usuario',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700)),
                              Text(isAdmin ? 'Administrador' : 'Vendedor',
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: context.colors.textSecondary)),
                            ])),
                    const SizedBox(width: 10),
                    const Icon(Icons.expand_more_rounded, size: 18),
                  ],
                ])),
          ),
          const SizedBox(width: 12),
        ]);
  }
}
