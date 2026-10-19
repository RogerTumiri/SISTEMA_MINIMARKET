import 'package:flutter/material.dart';

class AppModule {
  const AppModule(this.route, this.label, this.icon, {this.adminOnly = false});
  final String route;
  final String label;
  final IconData icon;
  final bool adminOnly;
  bool matches(String location) =>
      location == route || location.startsWith('$route/');
}

const primaryModules = [
  AppModule('/dashboard', 'Inicio', Icons.space_dashboard_outlined),
  AppModule('/pos', 'Vender', Icons.point_of_sale_rounded),
  AppModule('/products', 'Productos', Icons.category_outlined),
  AppModule('/sales', 'Ventas', Icons.receipt_long_outlined),
  AppModule('/inventory', 'Inventario', Icons.inventory_2_outlined,
      adminOnly: true),
];
const managementModules = [
  AppModule('/reports', 'Reportes', Icons.bar_chart_rounded, adminOnly: true),
  AppModule('/purchases', 'Compras', Icons.shopping_bag_outlined,
      adminOnly: true),
  AppModule('/ai', 'Predicción de demanda', Icons.auto_awesome_outlined,
      adminOnly: true),
  AppModule('/users', 'Usuarios', Icons.people_outline_rounded,
      adminOnly: true),
  AppModule('/settings', 'Configuración', Icons.settings_outlined,
      adminOnly: true),
];
const appModules = [...primaryModules, ...managementModules];

bool canOpenRoute(String role, String path) {
  if (role == 'AUDITOR_GENERAL') return path == '/auditoria';
  if (path == '/auditoria') return false;
  if (role == 'ADMINISTRADOR') return true;
  if (path == '/products/new' ||
      RegExp(r'^/products/[^/]+/edit$').hasMatch(path)) {
    return false;
  }
  return !appModules.any((module) => module.adminOnly && module.matches(path));
}
