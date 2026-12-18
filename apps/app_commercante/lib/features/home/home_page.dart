import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/routing/app_pages.dart';
import '../../core/session/shop_controller.dart';
import '../../core/sync/sync_service.dart';
import '../../core/util/format.dart';
import '../../core/widgets/common.dart';
import '../../l10n/app_localizations.dart';
import '../auth/presentation/auth_controller.dart';
import '../catalog/presentation/products_page.dart';
import '../customers/presentation/customers_page.dart';
import '../order_sales/order_sales_controller.dart';
import '../order_sales/presentation/order_sales_page.dart';
import '../order_sales/presentation/order_summary_page.dart';
import '../reports/domain/report_models.dart';
import 'dashboard_cards.dart';
import '../notifications/notification_bell.dart';
import '../pos/presentation/pos_page.dart';
import '../stock/presentation/stock_page.dart';
import 'home_controller.dart';
import 'shop_menu.dart';

/// Coque de navigation, selon le type de boutique : caisse et stock, ou vente sur commande.
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) => Get.find<ShopController>().orderMode ? const OrderHomePage() : const PosHomePage();
}

/// Boutique sur commande : Ventes, Bilan (propriétaire / manager), Clientes, Plus.
class OrderHomePage extends StatefulWidget {
  const OrderHomePage({super.key});

  @override
  State<OrderHomePage> createState() => _OrderHomePageState();
}

class _OrderHomePageState extends State<OrderHomePage> {
  int _index = 0;
  late final OrderSalesController _orders;

  @override
  void initState() {
    super.initState();
    _orders = Get.isRegistered<OrderSalesController>() ? Get.find() : Get.put(OrderSalesController(Get.find(), Get.find(), Get.find(), Get.find()));
  }

  @override
  void dispose() {
    Get.delete<OrderSalesController>();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final shop = Get.find<ShopController>();
    return Obx(() {
      final active = shop.active.value;
      final tabs = [
        (label: l10n.osTabSales, icon: Icons.receipt_long_outlined, selected: Icons.receipt_long, page: OrderSalesPage(controller: _orders) as Widget),
        // Le bénéfice net suppose de voir tous les achats et toutes les dépenses.
        if (shop.can('couts.voir') && shop.can('depenses.gerer')) (label: l10n.osTabSummary, icon: Icons.insights_outlined, selected: Icons.insights, page: OrderSummaryPage(controller: _orders)),
        if (shop.can('clients.lire')) (label: l10n.menuCustomers, icon: Icons.people_outline, selected: Icons.people, page: const CustomersPage(embedded: true)),
        (label: l10n.tabMore, icon: Icons.menu, selected: Icons.menu, page: const MoreTab()),
      ];
      final index = _index.clamp(0, tabs.length - 1);
      return Scaffold(
        appBar: AppBar(
          leading: const ShopMenu(),
          title: Text(index == 0 ? localName(active?.nomAr, active?.nomFr, arabic: Localizations.localeOf(context).languageCode == 'ar') : tabs[index].label),
          actions: [const NotificationBell(), const _SyncIndicator(), if (shop.shops.length > 1) const _ShopSwitcher()],
        ),
        body: Column(children: [
          const StatusBanners(),
          Expanded(child: IndexedStack(index: index, children: [for (final t in tabs) t.page])),
        ]),
        bottomNavigationBar: NavigationBar(
          selectedIndex: index,
          onDestinationSelected: (i) => setState(() => _index = i),
          destinations: [for (final t in tabs) NavigationDestination(icon: Icon(t.icon), selectedIcon: Icon(t.selected), label: t.label)],
        ),
      );
    });
  }
}

/// Boutique à caisse : Accueil, Vente (POS), Produits, Stock, Plus.
class PosHomePage extends StatefulWidget {
  const PosHomePage({super.key});

  @override
  State<PosHomePage> createState() => _PosHomePageState();
}

class _PosHomePageState extends State<PosHomePage> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final shop = Get.find<ShopController>();
    final titles = [l10n.tabHome, l10n.tabSell, l10n.tabProducts, l10n.tabStock, l10n.tabMore];

    return Scaffold(
      appBar: AppBar(
        leading: const ShopMenu(),
        title: Obx(() => Text(_index == 0 ? localName(shop.active.value?.nomAr, shop.active.value?.nomFr, arabic: Localizations.localeOf(context).languageCode == 'ar') : titles[_index])),
        actions: [const NotificationBell(), const _SyncIndicator(), if (shop.shops.length > 1) const _ShopSwitcher()],
      ),
      body: Column(children: [
        const StatusBanners(),
        Expanded(
          child: IndexedStack(index: _index, children: const [DashboardTab(), PosPage(), ProductsPage(), StockPage(), MoreTab()]),
        ),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          NavigationDestination(icon: const Icon(Icons.home_outlined), selectedIcon: const Icon(Icons.home), label: l10n.tabHome),
          NavigationDestination(icon: const Icon(Icons.point_of_sale_outlined), selectedIcon: const Icon(Icons.point_of_sale), label: l10n.tabSell),
          NavigationDestination(icon: const Icon(Icons.inventory_2_outlined), selectedIcon: const Icon(Icons.inventory_2), label: l10n.tabProducts),
          NavigationDestination(icon: const Icon(Icons.warehouse_outlined), selectedIcon: const Icon(Icons.warehouse), label: l10n.tabStock),
          NavigationDestination(icon: const Icon(Icons.menu), label: l10n.tabMore),
        ],
      ),
    );
  }
}

/// Indicateur de synchronisation : état réseau, opérations en attente, synchronisation manuelle.
class _SyncIndicator extends StatelessWidget {
  const _SyncIndicator();

  @override
  Widget build(BuildContext context) {
    final sync = Get.find<SyncService>();
    return Obx(() => IconButton(
          tooltip: AppLocalizations.of(context).syncNow,
          onPressed: sync.syncing.value ? null : sync.syncAll,
          icon: sync.syncing.value
              ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(sync.online.value ? Icons.cloud_done_outlined : Icons.cloud_off_outlined),
        ));
  }
}

class _ShopSwitcher extends StatelessWidget {
  const _ShopSwitcher();

  @override
  Widget build(BuildContext context) {
    final shop = Get.find<ShopController>();
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    return PopupMenuButton<String>(
      icon: const Icon(Icons.store_outlined),
      tooltip: AppLocalizations.of(context).switchShop,
      onSelected: (id) async {
        await shop.select(id);
        await Get.find<SyncService>().syncAll();
        Get.offAllNamed(Routes.home);
      },
      itemBuilder: (_) => [for (final s in shop.shops) PopupMenuItem(value: s.id, child: Text(localName(s.nomAr, s.nomFr, arabic: arabic)))],
    );
  }
}

class DashboardTab extends StatefulWidget {
  const DashboardTab({super.key});

  @override
  State<DashboardTab> createState() => _DashboardTabState();
}

class _DashboardTabState extends State<DashboardTab> {
  final _controller = Get.put(HomeController(Get.find(), Get.find()));

  @override
  void initState() {
    super.initState();
    _controller.load();
  }

  Future<void> _selectPeriod(ReportPeriodKind kind) async {
    if (kind != ReportPeriodKind.custom) return _controller.selectPeriod(kind);
    final current = _controller.period.value;
    final picked = await showDateRangePicker(context: context, firstDate: DateTime(2020), lastDate: DateTime.now().add(const Duration(days: 1)), initialDateRange: DateTimeRange(start: current.start, end: current.end));
    if (picked != null) await _controller.selectPeriod(kind, start: picked.start, end: picked.end);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final shop = Get.find<ShopController>();

    return RefreshIndicator(
      onRefresh: () async {
        await Get.find<SyncService>().syncAll();
        await _controller.load();
      },
      child: Obx(() {
        final stats = _controller.stats.value;
        if (stats == null) {
          return ListView(children: [
            if (_controller.error.value != null) ErrorView(message: l10n.networkError, onRetry: _controller.load) else const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator())),
          ]);
        }
        String money(double? v) => formatMoney(v ?? 0, currency: shop.currency, decimals: shop.decimals);
        return ListView(padding: const EdgeInsets.all(12), children: [
          if (stats.hasFinancials) ...[
            Obx(() {
              final summary = _controller.revenue.value;
              return RevenueCard(
                period: _controller.period.value,
                amount: summary == null ? null : money(summary.revenue),
                salesCount: summary?.salesCount,
                loading: _controller.revenueLoading.value,
                failed: _controller.revenueError.value != null,
                onSelect: _selectPeriod,
                onRetry: _controller.loadRevenue,
                hidden: _controller.amountHidden.value,
                onToggleHidden: _controller.toggleAmount,
              );
            }),
            const SizedBox(height: 8),
          ],
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: StatCard(centered: true, label: l10n.salesCount, value: '${stats.salesToday}', icon: Icons.receipt_long_outlined)),
              const SizedBox(width: 8),
              Expanded(child: StatCard(centered: true, label: l10n.outOfStock, value: '${stats.outOfStock}', icon: Icons.production_quantity_limits, color: Colors.red)),
              const SizedBox(width: 8),
              Expanded(child: StatCard(centered: true, label: l10n.lowStock, value: '${stats.lowStock}', icon: Icons.trending_down, color: Colors.orange)),
            ]),
          ),
          const SizedBox(height: 8),
          TwoColumnGrid(children: [
            StatCard(label: l10n.ordersToProcess, value: '${stats.ordersToProcess}', icon: Icons.shopping_bag_outlined, onTap: () => Get.toNamed(Routes.orders)),
            if (stats.hasFinancials) StatCard(label: l10n.unpaidCustomers, value: money(stats.unpaid), icon: Icons.account_balance_wallet_outlined, onTap: () => Get.toNamed(Routes.customers)),
          ]),
          const SizedBox(height: 16),
          Text(l10n.shortcuts, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (shop.can('pos.vendre')) ActionChip(avatar: const Icon(Icons.point_of_sale), label: Text(l10n.newSale), onPressed: () => Get.toNamed(Routes.sale)),
            if (shop.can('produits.ecrire')) ActionChip(avatar: const Icon(Icons.add_box_outlined), label: Text(l10n.newProduct), onPressed: () => Get.toNamed(Routes.productForm)),
            if (shop.can('stock.ecrire')) ActionChip(avatar: const Icon(Icons.move_to_inbox_outlined), label: Text(l10n.stockEntry), onPressed: () => Get.toNamed(Routes.stockEntry)),
          ]),
        ]);
      }),
    );
  }
}

class MoreTab extends StatelessWidget {
  const MoreTab({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final shop = Get.find<ShopController>();
    final auth = Get.find<AuthController>();

    Widget item(IconData icon, String label, String route, {bool visible = true, Widget? trailing}) => visible
        ? ListTile(leading: Icon(icon), title: Text(label), trailing: trailing ?? const Icon(Icons.chevron_right), onTap: () => Get.toNamed(route))
        : const SizedBox.shrink();

    return Obx(() => ListView(children: [
          item(Icons.shopping_bag_outlined, l10n.menuOrders, Routes.orders, visible: !shop.orderMode && shop.can('commandes.lire')),
          item(Icons.receipt_long_outlined, l10n.menuDocuments, Routes.documents, visible: !shop.orderMode && shop.can('documents.creer')),
          item(Icons.storefront_outlined, l10n.menuSite, Routes.site, visible: !shop.orderMode && shop.can('parametres.lire')),
          item(Icons.bar_chart, l10n.menuReports, Routes.reports, visible: !shop.orderMode && shop.can('rapports.financiers')),
          item(Icons.payments_outlined, l10n.menuExpenses, Routes.expenses, visible: shop.can('depenses.gerer')),
          item(Icons.swap_horiz, l10n.menuTransfers, Routes.transfers, visible: !shop.orderMode && shop.can('stock.lire')),
          item(Icons.people_outline, l10n.menuCustomers, Routes.customers, visible: !shop.orderMode && shop.can('clients.lire')),
          item(Icons.palette_outlined, l10n.menuReferentials, Routes.referentials, visible: shop.can('referentiels.lire')),
          item(Icons.notifications_outlined, l10n.menuNotifications, Routes.notifications),
          item(Icons.sync, l10n.menuSync, Routes.sync),
          item(Icons.print_outlined, l10n.printerSettings, Routes.printer, visible: !shop.orderMode),
          item(Icons.download_outlined, l10n.exportData, Routes.exportData, visible: shop.can('parametres.gerer')),
          item(Icons.brightness_6_outlined, l10n.appearance, Routes.appearance),
          item(Icons.settings_outlined, l10n.menuSettings, Routes.settings, visible: shop.can('parametres.lire')),
          const Divider(),
          ListTile(leading: const Icon(Icons.logout), title: Text(l10n.logout), onTap: auth.signOut),
        ]));
  }
}
