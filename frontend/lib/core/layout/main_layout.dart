import '../widgets/expiry_notifications.dart';
import '../network/business_events.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../theme/app_theme.dart';
import '../widgets/install_app_button.dart';
import '../widgets/theme_mode_button.dart';
import '../widgets/curved_module_navigation.dart';
import '../navigation/app_modules.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../../features/auth/models/auth_state.dart';
import '../../features/auth/models/usuario_model.dart';

typedef _Destination = AppModule;
const _primary = primaryModules;
const _secondary = managementModules;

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

    final primary = _primary.where((d) => !d.adminOnly || isAdmin).toList();
    final secondary = _secondary.where((d) => !d.adminOnly || isAdmin).toList();
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final selected = primary.indexWhere((d) => d.matches(location));
    final current = [...primary, ...secondary]
        .where((d) => d.matches(location))
        .firstOrNull;

    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        toolbarHeight: 68,
        titleSpacing: wide ? 24 : 16,
        title: wide
            ? const _Brand()
            : Text(current?.label ?? 'MiniMarket',
                maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (wide) ...[
            const InstallAppButton(),
            const SizedBox(width: 16),
            Container(width: 1, height: 28, color: context.colors.border),
            const SizedBox(width: 12),
          ],
          if (!wide && secondary.isNotEmpty)
            PopupMenuButton<String>(
              key: const Key('more-modules'),
              tooltip: 'Más módulos',
              icon: Icon(Icons.apps_rounded,
                  color: selected < 0
                      ? context.colors.primaryInk
                      : context.colors.textSecondary),
              onSelected: navigate,
              itemBuilder: (_) => secondary
                  .map((d) => PopupMenuItem(
                        value: d.route,
                        child: Row(children: [
                          Icon(d.icon,
                              size: 22,
                              color: d.matches(location)
                                  ? context.colors.primaryInk
                                  : context.colors.textSecondary),
                          const SizedBox(width: 12),
                          Text(d.label),
                          if (d.matches(location)) ...[
                            const SizedBox(width: 12),
                            Icon(Icons.check,
                                size: 18, color: context.colors.primaryInk),
                          ],
                        ]),
                      ))
                  .toList(),
            ),
          if (!wide) const InstallAppButton(compact: true),
          if (isAdmin) const ExpiryNotifications(),
          const ThemeModeButton(),
          _AccountMenu(
              user: user,
              expanded: wide,
              onLogout: () => ref.read(authProvider.notifier).logout()),
          SizedBox(width: wide ? 20 : 4),
        ],
        bottom: const PreferredSize(
            preferredSize: Size.fromHeight(1), child: Divider(height: 1)),
      ),
      body: Row(children: [
        if (wide)
          _Sidebar(
              location: location,
              primary: [...primary, ...secondary.where((d) => d.route == '/reports')],
              secondary: secondary.where((d) => d.route != '/reports').toList(),
              onNavigate: navigate),
        Expanded(child: child),
      ]),
      // También se aplica al navegador móvil y a la app instalada.
      bottomNavigationBar: !wide
          ? CurvedModuleNavigation(
              destinations: primary,
              selected: selected,
              onSelected: (i) => navigate(primary[i].route),
            )
          : null,
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand();
  @override
  Widget build(BuildContext context) => Row(children: [
        Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(12)),
            child: const Icon(Icons.storefront_rounded,
                color: Colors.white, size: 25)),
        const SizedBox(width: 12),
        Text.rich(TextSpan(children: [
          TextSpan(
              text: 'MiniMarket',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          TextSpan(
              text: ' Pro',
              style:
                  TextStyle(fontSize: 15, color: context.colors.textSecondary)),
        ])),
      ]);
}

class _AccountMenu extends StatelessWidget {
  const _AccountMenu(
      {required this.user, required this.expanded, required this.onLogout});
  final UsuarioModel? user;
  final bool expanded;
  final VoidCallback onLogout;
  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
        tooltip: 'Mi cuenta',
        onSelected: (_) => onLogout(),
        itemBuilder: (_) => [
          PopupMenuItem<String>(
              enabled: false, child: Text(user?.nombreCompleto ?? 'Mi cuenta')),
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
            child: Row(children: [
              CircleAvatar(
                  radius: 18,
                  backgroundColor: context.colors.primary50,
                  child: Icon(Icons.person_outline_rounded,
                      color: context.colors.primaryInk, size: 22)),
              if (expanded) ...[
                const SizedBox(width: 10),
                ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 180),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(user?.nombreCompleto.split(' ').first ?? 'Usuario',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w600)),
                        Text(
                            user?.isAdmin == true
                                ? 'Administrador'
                                : 'Vendedor',
                            style: TextStyle(
                                fontSize: 11,
                                color: context.colors.textSecondary)),
                      ],
                    )),
                const SizedBox(width: 10),
                const Icon(Icons.expand_more_rounded, size: 18),
              ],
            ])),
      );
}

class _Sidebar extends StatelessWidget {
  const _Sidebar(
      {required this.location,
      required this.primary,
      required this.secondary,
      required this.onNavigate});
  final String location;
  final ValueChanged<String> onNavigate;
  final List<_Destination> primary, secondary;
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
                      const EdgeInsets.symmetric(vertical: 24, horizontal: 12),
                  children: [
                const _MenuLabel('OPERACIÓN DIARIA'),
                ...primary.map((d) => _SidebarItem(
                    destination: d,
                    active: d.matches(location),
                    onTap: () => onNavigate(d.route))),
                if (secondary.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  const _MenuLabel('GESTIÓN DEL NEGOCIO'),
                  ...secondary.map((d) => _SidebarItem(
                      destination: d,
                      active: d.matches(location),
                      onTap: () => onNavigate(d.route))),
                ],
              ])),
          const Divider(),
          Padding(
              padding: EdgeInsets.all(20),
              child: Row(children: [
                Icon(Icons.store_outlined,
                    size: 18, color: context.colors.textSecondary),
                SizedBox(width: 10),
                Text('Tu negocio, al día',
                    style: TextStyle(
                        fontSize: 12, color: context.colors.textSecondary)),
              ])),
        ]),
      );
}

class _MenuLabel extends StatelessWidget {
  const _MenuLabel(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 12, 12),
      child: Text(text,
          style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: context.colors.textSecondary,
              letterSpacing: 1)));
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem(
      {required this.destination, required this.active, required this.onTap});
  final _Destination destination;
  final bool active;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: Material(
            color: Colors.transparent,
            child: Semantics(
                selected: active,
                child: ListTile(
                  minTileHeight: 48,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                  selected: active,
                  selectedTileColor: context.colors.primary50,
                  selectedColor: context.colors.primaryInk,
                  leading: Icon(destination.icon, size: 22),
                  title: Text(destination.label,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight:
                              active ? FontWeight.w700 : FontWeight.w500)),
                  onTap: onTap,
                ))),
      );
}
