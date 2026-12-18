import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/session/shop_controller.dart';
import '../../../core/sync/sync_service.dart';
import '../../../core/util/format.dart';
import '../../../core/widgets/common.dart';
import '../../../l10n/app_localizations.dart';
import '../domain/order_sale.dart';
import '../order_sales_controller.dart';
import 'order_receipt_page.dart';
import 'order_sale_form.dart';

/// Choix de la période, partagé par l'onglet des ventes et le bilan.
class OrderPeriodBar extends StatelessWidget {
  const OrderPeriodBar({super.key, required this.controller});

  final OrderSalesController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context);
    return Obx(() {
      final current = controller.period.value;
      String label(OrderPeriodKind kind) => switch (kind) {
            OrderPeriodKind.today => l10n.osPeriodToday,
            OrderPeriodKind.month => l10n.osPeriodMonth,
            OrderPeriodKind.all => l10n.osPeriodAll,
            OrderPeriodKind.custom => current.kind == OrderPeriodKind.custom ? '${formatDate(current.start!, locale)} – ${formatDate(current.end!, locale)}' : l10n.osPeriodCustom,
          };
      Future<void> select(OrderPeriodKind kind) async {
        switch (kind) {
          case OrderPeriodKind.today:
            controller.period.value = OrderPeriod.today();
          case OrderPeriodKind.month:
            controller.period.value = OrderPeriod.month();
          case OrderPeriodKind.all:
            controller.period.value = OrderPeriod.all;
          case OrderPeriodKind.custom:
            final picked = await showDateRangePicker(context: context, firstDate: DateTime(2020), lastDate: DateTime.now().add(const Duration(days: 366)));
            if (picked != null) controller.period.value = OrderPeriod.custom(picked.start, picked.end);
        }
      }

      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(children: [
          for (final kind in OrderPeriodKind.values)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: ChoiceChip(label: Text(label(kind)), selected: current.kind == kind, onSelected: (_) => select(kind)),
            ),
        ]),
      );
    });
  }
}

/// Onglet « Ventes » d'une boutique sur commande : la feuille « المبيعات », en cartes ou en tableau.
class OrderSalesPage extends StatefulWidget {
  const OrderSalesPage({super.key, required this.controller});

  final OrderSalesController controller;

  @override
  State<OrderSalesPage> createState() => _OrderSalesPageState();
}

class _OrderSalesPageState extends State<OrderSalesPage> {
  final _shop = Get.find<ShopController>();
  bool _table = false;
  String _query = '';

  OrderSalesController get _controller => widget.controller;

  Future<void> _open([OrderSale? sale]) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => OrderSaleFormPage(controller: _controller, sale: sale)));

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    return Scaffold(
      floatingActionButton: Obx(() {
        _shop.active.value;
        _shop.permissions.length;
        return _controller.canSell
            ? FloatingActionButton.extended(heroTag: 'order-sale-add', onPressed: _open, icon: const Icon(Icons.add), label: Text(l10n.osNewOperation))
            : const SizedBox.shrink();
      }),
      body: Column(children: [
        OrderPeriodBar(controller: _controller),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 4, 4),
          child: Row(children: [
            Expanded(child: TextField(onChanged: (v) => setState(() => _query = v.trim().toLowerCase()), decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: l10n.osSearch, isDense: true))),
            IconButton(key: const Key('os-view-toggle'), icon: Icon(_table ? Icons.view_agenda_outlined : Icons.table_chart_outlined), tooltip: _table ? l10n.osListView : l10n.osTableView, onPressed: () => setState(() => _table = !_table)),
          ]),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              await Get.find<SyncService>().syncAll();
              await _controller.load();
            },
            child: Obx(() {
              if (!_controller.loaded.value) return const Center(child: CircularProgressIndicator());
              bool matches(OrderSale s) => '${s.clientNameAr ?? ''} ${s.clientNameFr ?? ''} ${s.clientPhone ?? ''} ${s.articleNameAr ?? ''} ${s.articleNameFr ?? ''}'.toLowerCase().contains(_query);
              // Une commande est affichée entière dès qu'une de ses lignes correspond à la recherche.
              final groups = [for (final g in groupSales(_controller.visibleSales)) if (_query.isEmpty || g.lines.any(matches)) g];
              final sales = [for (final g in groups) ...g.lines];
              final costTypes = {for (final t in _controller.costTypes) t['id'] as String: localName(t['nom_ar'] as String?, t['nom_fr'] as String?, arabic: arabic)};
              if (sales.isEmpty) {
                return ListView(children: [const SizedBox(height: 100), EmptyState(message: l10n.osNoOperations, icon: Icons.receipt_long_outlined)]);
              }
              final onTap = _controller.canSell ? _open : null;
              if (_table) return _SalesTable(sales: sales, costTypes: costTypes, onTap: onTap);
              return ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 88),
                itemCount: groups.length,
                itemBuilder: (_, i) => _OrderCard(group: groups[i], onTap: onTap),
              );
            }),
          ),
        ),
      ]),
    );
  }
}

/// Une commande : ses produits (un ou plusieurs), le client, le total de vente et le bénéfice.
class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.group, this.onTap});

  final OrderGroup group;
  final void Function(OrderSale)? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final shop = Get.find<ShopController>();
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    String money(num v) => formatMoney(v, currency: shop.currency, decimals: shop.decimals);
    final first = group.first;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: onTap == null ? null : () => onTap!(first),
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final sale in group.lines)
            Text('${sale.articleName(arabic: arabic)} · ${formatQuantity(sale.quantity)}${sale.unit == null ? '' : ' ${sale.unit}'}', style: const TextStyle(fontWeight: FontWeight.w600)),
        ]),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (first.hasClient) Text([first.clientName(arabic: arabic), if (first.clientPhone != null && first.clientPhone != first.clientName(arabic: arabic)) ltrIsolate(first.clientPhone!)].join(' · ')),
          Text(formatDate(group.date, Localizations.localeOf(context)), style: theme.textTheme.bodySmall),
          if (group.pending)
            Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.cloud_upload_outlined, size: 14, color: Colors.orange),
              const SizedBox(width: 4),
              Flexible(child: Text(l10n.osPending, style: theme.textTheme.bodySmall)),
            ]),
        ]),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(money(group.totalSell), textDirection: TextDirection.ltr, style: theme.textTheme.titleSmall),
            Text('${group.profit > 0 ? '+' : ''}${money(group.profit)}', textDirection: TextDirection.ltr, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: group.profit < 0 ? theme.colorScheme.error : Colors.green.shade700)),
          ]),
          IconButton(
            key: const Key('os-card-receipt'),
            icon: const Icon(Icons.receipt_long_outlined),
            tooltip: l10n.osReceipt,
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => OrderReceiptPage(group: group))),
          ),
        ]),
      ),
    );
  }
}

/// Les douze colonnes de la feuille Excel, dans le même ordre.
class _SalesTable extends StatelessWidget {
  const _SalesTable({required this.sales, required this.costTypes, this.onTap});

  final List<OrderSale> sales;
  final Map<String, String> costTypes;
  final void Function(OrderSale)? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    final shop = Get.find<ShopController>();
    String number(num v) => formatMoney(v, currency: shop.currency, decimals: shop.decimals).replaceFirst(' ${shop.currency}', '');
    String optional(num v) => v == 0 ? '' : number(v);
    DataColumn text(String label) => DataColumn(label: Text(label));
    DataColumn amount(String label) => DataColumn(label: Text(label), numeric: true);
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 88),
      physics: const AlwaysScrollableScrollPhysics(),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          showCheckboxColumn: false,
          columnSpacing: 20,
          headingTextStyle: Theme.of(context).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.bold),
          columns: [
            text(l10n.osClientName), text(l10n.osClientPhone), text(l10n.osArticle), amount(l10n.osQuantity), amount(l10n.osBuyPrice), amount(l10n.osSellPrice),
            amount(l10n.osTotalBuy), amount(l10n.osTotalSell), amount(l10n.osDelivery), amount(l10n.osCosts), text(l10n.osCostType), amount(l10n.osProfit),
          ],
          rows: [
            for (final s in sales)
              DataRow(
                onSelectChanged: onTap == null ? null : (_) => onTap!(s),
                cells: [
                  DataCell(Text(s.clientName(arabic: arabic))),
                  DataCell(Text(s.clientPhone ?? '', textDirection: TextDirection.ltr)),
                  DataCell(Text(s.articleName(arabic: arabic))),
                  DataCell(Text(formatQuantity(s.quantity))),
                  DataCell(Text(number(s.buyPrice))),
                  DataCell(Text(number(s.sellPrice))),
                  DataCell(Text(number(s.totalBuy))),
                  DataCell(Text(number(s.totalSell))),
                  DataCell(Text(optional(s.delivery))),
                  DataCell(Text(optional(s.cost))),
                  DataCell(Text(costTypes[s.costTypeId] ?? '')),
                  DataCell(Text(number(s.profit), textDirection: TextDirection.ltr, style: TextStyle(fontWeight: FontWeight.bold, color: s.profit < 0 ? Theme.of(context).colorScheme.error : Colors.green.shade700))),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
