import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/session/shop_controller.dart';
import '../../../core/sync/sync_service.dart';
import '../../../core/util/errors.dart';
import '../../../core/util/format.dart';
import '../../../core/widgets/common.dart';
import '../../../l10n/app_localizations.dart';
import '../../referentials/referential_config.dart';
import '../../referentials/referential_pages.dart';
import '../domain/order_sale.dart';
import '../order_sales_controller.dart';
import 'order_sales_page.dart';

/// Onglet « Bilan » : la feuille « الملخص » (totaux, dépenses par poste, bénéfice net) sur la période choisie.
class OrderSummaryPage extends StatelessWidget {
  const OrderSummaryPage({super.key, required this.controller});

  final OrderSalesController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final shop = Get.find<ShopController>();
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    String money(num v) => formatMoney(v, currency: shop.currency, decimals: shop.decimals);

    Widget line(String label, String value, {Key? key, bool strong = false}) {
      final style = strong ? const TextStyle(fontWeight: FontWeight.bold) : null;
      return Padding(
        key: key,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(children: [Expanded(child: Text(label, style: style)), Text(value, textDirection: TextDirection.ltr, style: style)]),
      );
    }

    return Column(children: [
      OrderPeriodBar(controller: controller),
      Expanded(
        child: RefreshIndicator(
          onRefresh: () async {
            await Get.find<SyncService>().syncAll();
            await controller.load();
          },
          child: Obx(() {
            if (!controller.loaded.value) return const Center(child: CircularProgressIndicator());
            final summary = controller.summary;
            final categories = controller.expenseCategories.toList();
            final known = {for (final c in categories) c['id'] as String};
            // Dépenses sans poste, ou rattachées à un poste désactivé : regroupées pour que le total reste lisible.
            final others = [for (final e in controller.visibleExpenses) if (!known.contains(e.categoryId)) e];
            final net = summary.netProfit;
            return ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 24), children: [
              Card(
                child: Column(children: [
                  line(l10n.osTotalQuantity, formatQuantity(summary.quantity), key: const Key('os-sum-quantity')),
                  line(l10n.osTotalBuy, money(summary.totalBuy), key: const Key('os-sum-buy')),
                  line(l10n.osTotalSell, money(summary.totalSell), key: const Key('os-sum-sell')),
                  line(l10n.osTotalDelivery, money(summary.delivery), key: const Key('os-sum-delivery')),
                  line(l10n.osTotalCosts, money(summary.costs), key: const Key('os-sum-costs')),
                  if (summary.clientFees > 0) line(l10n.osClientFees, money(summary.clientFees), key: const Key('os-sum-client-fees')),
                  const Divider(height: 1),
                  line(l10n.osSalesProfit, money(summary.salesProfit), key: const Key('os-sum-profit'), strong: true),
                ]),
              ),
              const SizedBox(height: 8),
              Card(
                child: Column(children: [
                  ListTile(
                    title: Text(l10n.osIndirect, style: const TextStyle(fontWeight: FontWeight.bold)),
                    trailing: shop.can('depenses.gerer') && !shop.readOnly
                        ? IconButton(
                            icon: const Icon(Icons.edit_outlined),
                            tooltip: l10n.osEditCategories,
                            onPressed: () async {
                              await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ReferentialListPage(config: RefConfigs.expenseCategories)));
                              await controller.load();
                            },
                          )
                        : null,
                  ),
                  for (final c in categories)
                    _ExpenseLine(
                      controller: controller,
                      label: localName(c['nom_ar'] as String?, c['nom_fr'] as String?, arabic: arabic),
                      categoryId: c['id'] as String,
                      expenses: [for (final e in controller.visibleExpenses) if (e.categoryId == c['id']) e],
                    ),
                  if (others.isNotEmpty || categories.isEmpty) _ExpenseLine(controller: controller, label: l10n.osUncategorized, categoryId: null, expenses: others),
                  const Divider(height: 1),
                  line(l10n.osTotalIndirect, money(summary.totalExpenses), key: const Key('os-sum-expenses'), strong: true),
                ]),
              ),
              const SizedBox(height: 8),
              Card(
                color: net < 0 ? theme.colorScheme.errorContainer : theme.colorScheme.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(children: [
                    Text(l10n.osProfit, style: theme.textTheme.titleMedium),
                    const SizedBox(height: 6),
                    FittedBox(fit: BoxFit.scaleDown, child: Text(money(net), key: const Key('os-sum-net'), textDirection: TextDirection.ltr, style: theme.textTheme.headlineLarge?.copyWith(fontWeight: FontWeight.bold))),
                  ]),
                ),
              ),
            ]);
          }),
        ),
      ),
    ]);
  }
}

/// Un poste de dépense : total de la période, ajout en un toucher, détail (et suppression) en ouvrant la ligne.
class _ExpenseLine extends StatelessWidget {
  const _ExpenseLine({required this.controller, required this.label, required this.categoryId, required this.expenses});

  final OrderSalesController controller;
  final String label;
  final String? categoryId;
  final List<OrderExpense> expenses;

  Future<void> _add(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final result = await showModalBottomSheet<({double amount, String note, DateTime date})>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ExpenseSheet(title: l10n.osAddExpenseTo(label)),
    );
    if (result == null) return;
    await controller.addExpense(amount: result.amount, categoryId: categoryId, note: result.note, date: result.date);
  }

  Future<void> _delete(BuildContext context, OrderExpense expense) async {
    final l10n = AppLocalizations.of(context);
    if (!await confirmDialog(context, title: l10n.osDeleteExpenseConfirm)) return;
    try {
      await controller.deleteExpense(expense);
    } catch (e) {
      showMessage(friendlyError(l10n, e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final shop = Get.find<ShopController>();
    String money(num v) => formatMoney(v, currency: shop.currency, decimals: shop.decimals);
    final total = expenses.fold<double>(0, (sum, e) => sum + e.amount);
    final title = Row(children: [
      Expanded(child: Text(label)),
      Text(money(total), textDirection: TextDirection.ltr),
      if (controller.canManageExpenses) IconButton(icon: const Icon(Icons.add_circle_outline), tooltip: l10n.osAddExpenseTo(label), onPressed: () => _add(context)),
    ]);
    if (expenses.isEmpty) return Padding(padding: const EdgeInsetsDirectional.only(start: 16, end: 12), child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48), child: title));
    return ExpansionTile(
      shape: const Border(),
      collapsedShape: const Border(),
      tilePadding: const EdgeInsetsDirectional.only(start: 16, end: 12),
      showTrailingIcon: false,
      title: title,
      children: [
        for (final e in expenses)
          ListTile(
            dense: true,
            contentPadding: const EdgeInsetsDirectional.only(start: 32, end: 12),
            leading: e.pending ? const Icon(Icons.cloud_upload_outlined, size: 18, color: Colors.orange) : null,
            title: Text(money(e.amount)),
            subtitle: Text([formatDate(e.date, Localizations.localeOf(context)), ?e.note].join(' · ')),
            trailing: controller.canManageExpenses ? IconButton(icon: const Icon(Icons.delete_outline, size: 20), tooltip: l10n.osDelete, onPressed: () => _delete(context, e)) : null,
          ),
      ],
    );
  }
}

class _ExpenseSheet extends StatefulWidget {
  const _ExpenseSheet({required this.title});

  final String title;

  @override
  State<_ExpenseSheet> createState() => _ExpenseSheetState();
}

class _ExpenseSheetState extends State<_ExpenseSheet> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final amount = parseAmount(_amount.text);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          TextField(
            key: const Key('os-expense-amount'),
            controller: _amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textDirection: TextDirection.ltr,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: l10n.amount),
          ),
          const SizedBox(height: 12),
          TextField(controller: _note, decoration: InputDecoration(labelText: l10n.expenseReason)),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.event_outlined),
            label: Text(formatDate(_date, Localizations.localeOf(context))),
            onPressed: () async {
              final picked = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2020), lastDate: DateTime.now());
              if (picked != null) setState(() => _date = picked);
            },
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: amount == null || amount <= 0 ? null : () => Navigator.pop(context, (amount: amount, note: _note.text, date: _date)),
            child: Text(l10n.save),
          ),
        ]),
      ),
    );
  }
}
