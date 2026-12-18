import 'package:flutter/material.dart';
import 'package:get/get.dart' hide Value;
import 'package:uuid/uuid.dart';

import '../../../core/db/app_database.dart';
import '../../../core/session/shop_controller.dart';
import '../../../core/util/format.dart';
import '../../../core/widgets/common.dart';
import '../../../l10n/app_localizations.dart';
import '../domain/order_sale.dart';
import '../order_sales_controller.dart';

/// Saisie d'une ligne de vente sur commande, pensée pour aller vite : clientes et produits connus en un toucher,
/// derniers prix du produit préremplis, « Enregistrer + autre » garde la cliente pour la ligne suivante.
class OrderSaleFormPage extends StatefulWidget {
  const OrderSaleFormPage({super.key, required this.controller, this.sale});

  final OrderSalesController controller;

  /// Ligne à modifier ; null pour une nouvelle vente.
  final OrderSale? sale;

  @override
  State<OrderSaleFormPage> createState() => _OrderSaleFormPageState();
}

class _OrderSaleFormPageState extends State<OrderSaleFormPage> {
  final _shop = Get.find<ShopController>();
  final _form = GlobalKey<FormState>();
  final _clientName = TextEditingController();
  final _clientPhone = TextEditingController();
  final _article = TextEditingController();
  final _quantity = TextEditingController();
  final _buy = TextEditingController();
  final _sell = TextEditingController();
  final _delivery = TextEditingController();
  final _cost = TextEditingController();
  final _articleFocus = FocusNode();
  final _quantityFocus = FocusNode();

  List<LocalCustomer> _customers = const [];
  String? _clientId;
  String? _articleId;
  String? _costTypeId;
  DateTime _date = DateTime.now();
  bool _saving = false;
  bool _initialized = false;

  OrderSalesController get _controller => widget.controller;
  bool get _arabic => Localizations.localeOf(context).languageCode == 'ar';

  @override
  void initState() {
    super.initState();
    _controller.loadCustomers().then((rows) {
      if (mounted) setState(() => _customers = rows);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final sale = widget.sale;
    if (_initialized || sale == null) return;
    _initialized = true;
    String amount(double v) => v == 0 ? '' : formatQuantity(v);
    if (sale.hasClient) _clientName.text = sale.clientName(arabic: _arabic);
    _clientPhone.text = sale.clientPhone ?? '';
    _clientId = sale.clientId;
    _article.text = sale.articleName(arabic: _arabic);
    _articleId = sale.articleId;
    _quantity.text = formatQuantity(sale.quantity);
    _buy.text = formatQuantity(sale.buyPrice);
    _sell.text = formatQuantity(sale.sellPrice);
    _delivery.text = amount(sale.delivery);
    _cost.text = amount(sale.cost);
    _costTypeId = sale.costTypeId;
    _date = sale.date;
  }

  @override
  void dispose() {
    for (final c in [_clientName, _clientPhone, _article, _quantity, _buy, _sell, _delivery, _cost]) {
      c.dispose();
    }
    _articleFocus.dispose();
    _quantityFocus.dispose();
    super.dispose();
  }

  double _value(TextEditingController c) => parseAmount(c.text) ?? 0;

  void _pickCustomer(LocalCustomer customer) {
    setState(() {
      _clientName.text = localName(customer.nomAr, customer.nomFr, arabic: _arabic);
      _clientPhone.text = customer.telephone ?? '';
      _clientId = customer.id;
    });
    _articleFocus.requestFocus();
  }

  void _pickArticle(Map<String, dynamic> article) {
    String price(Object? v) => v == null ? '' : formatQuantity(asDouble(v));
    setState(() {
      _article.text = localName(article['nom_ar'] as String?, article['nom_fr'] as String?, arabic: _arabic);
      _articleId = article['id'] as String?;
      if (article['prix_achat'] != null) _buy.text = price(article['prix_achat']);
      if (article['prix_vente'] != null) _sell.text = price(article['prix_vente']);
    });
    _quantityFocus.requestFocus();
  }

  List<LocalCustomer> get _customerSuggestions {
    if (_clientId != null) return const [];
    final name = _clientName.text.trim().toLowerCase();
    final phone = _clientPhone.text.replaceAll(RegExp(r'\s'), '');
    return _customers
        .where((c) {
          if (name.isNotEmpty && !'${c.nomAr ?? ''} ${c.nomFr ?? ''}'.toLowerCase().contains(name)) return false;
          if (phone.isNotEmpty && !(c.telephone ?? '').replaceAll(RegExp(r'\s'), '').contains(phone)) return false;
          return true;
        })
        .take(6)
        .toList();
  }

  List<Map<String, dynamic>> get _articleSuggestions {
    final text = _article.text.trim().toLowerCase();
    bool exact(Map<String, dynamic> a) => '${a['nom_ar'] ?? ''}'.toLowerCase() == text || '${a['nom_fr'] ?? ''}'.toLowerCase() == text;
    final all = _controller.articles;
    // Produit déjà choisi : toute la liste reste proposée pour en changer en un toucher.
    if (text.isEmpty || all.any(exact)) return all.take(12).toList();
    return all.where((a) => '${a['nom_ar'] ?? ''} ${a['nom_fr'] ?? ''}'.toLowerCase().contains(text)).take(12).toList();
  }

  Future<void> _save({required bool another}) async {
    if (_saving || !(_form.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await _controller.save(orderSalePayload(
        id: widget.sale?.id ?? const Uuid().v4(),
        shopId: _shop.shopId,
        date: _date,
        quantity: _value(_quantity),
        buyPrice: _value(_buy),
        sellPrice: _value(_sell),
        delivery: _value(_delivery),
        cost: _value(_cost),
        costTypeId: _costTypeId,
        clientId: _clientId,
        clientName: _clientName.text,
        clientPhone: _clientPhone.text,
        articleId: _articleId,
        articleName: _article.text,
      ));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.unknownError('$e'))));
      if (mounted) setState(() => _saving = false);
      return;
    }
    messenger.showSnackBar(SnackBar(content: Text(l10n.osSaved), duration: const Duration(seconds: 2)));
    if (!another) {
      navigator.pop();
      return;
    }
    if (!mounted) return;
    final customers = await _controller.loadCustomers();
    if (!mounted) return;
    setState(() {
      _customers = customers;
      for (final c in [_article, _quantity, _buy, _sell, _delivery, _cost]) {
        c.clear();
      }
      _articleId = null;
      _costTypeId = null;
      _saving = false;
    });
    _articleFocus.requestFocus();
  }

  Future<void> _delete() async {
    final l10n = AppLocalizations.of(context);
    final navigator = Navigator.of(context);
    if (!await confirmDialog(context, title: l10n.osDeleteConfirm)) return;
    await _controller.delete(widget.sale!.id);
    navigator.pop();
  }

  String? _required(String? v) {
    final value = parseAmount(v ?? '');
    return value == null || value < 0 ? AppLocalizations.of(context).requiredField : null;
  }

  String? _optional(String? v) => (v == null || v.trim().isEmpty) ? null : _required(v);

  Widget _number(TextEditingController controller, String label, {Key? key, FocusNode? focus, String? Function(String?)? validator}) => TextFormField(
        key: key,
        controller: controller,
        focusNode: focus,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textInputAction: TextInputAction.next,
        textDirection: TextDirection.ltr,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(labelText: label, isDense: true),
        validator: validator ?? _required,
      );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    String money(num v) => formatMoney(v, currency: _shop.currency, decimals: _shop.decimals);
    final quantity = _value(_quantity);
    final totalBuy = quantity * _value(_buy);
    final totalSell = quantity * _value(_sell);
    final profit = totalSell - totalBuy - _value(_delivery) - _value(_cost);
    const gap = SizedBox(height: 12);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.sale == null ? l10n.osNewOperation : l10n.osEditOperation),
        actions: [if (widget.sale != null) IconButton(icon: const Icon(Icons.delete_outline), tooltip: l10n.osDelete, onPressed: _delete)],
      ),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), children: [
          TextFormField(
            key: const Key('os-client-name'),
            controller: _clientName,
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() => _clientId = null),
            decoration: InputDecoration(labelText: l10n.osClientName, prefixIcon: const Icon(Icons.person_outline), isDense: true),
          ),
          gap,
          TextFormField(
            key: const Key('os-client-phone'),
            controller: _clientPhone,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.next,
            textDirection: TextDirection.ltr,
            onChanged: (_) => setState(() => _clientId = null),
            decoration: InputDecoration(labelText: l10n.osClientPhone, prefixIcon: const Icon(Icons.phone_outlined), isDense: true),
          ),
          if (_customerSuggestions.isNotEmpty)
            _Chips(children: [
              for (final c in _customerSuggestions)
                ActionChip(avatar: const Icon(Icons.person, size: 16), label: Text([localName(c.nomAr, c.nomFr, arabic: _arabic), if (c.telephone != null) ltrIsolate(c.telephone!)].join(' · ')), onPressed: () => _pickCustomer(c)),
            ]),
          gap,
          TextFormField(
            key: const Key('os-article'),
            controller: _article,
            focusNode: _articleFocus,
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() => _articleId = null),
            decoration: InputDecoration(labelText: l10n.osArticle, prefixIcon: const Icon(Icons.sell_outlined), isDense: true),
            validator: (v) => (v == null || v.trim().isEmpty) ? l10n.requiredField : null,
          ),
          Obx(() {
            final suggestions = _articleSuggestions;
            if (suggestions.isEmpty) return const SizedBox.shrink();
            return _Chips(children: [
              for (final a in suggestions)
                ChoiceChip(
                  label: Text(localName(a['nom_ar'] as String?, a['nom_fr'] as String?, arabic: _arabic)),
                  selected: localName(a['nom_ar'] as String?, a['nom_fr'] as String?, arabic: _arabic).toLowerCase() == _article.text.trim().toLowerCase(),
                  onSelected: (_) => _pickArticle(a),
                ),
            ]);
          }),
          gap,
          _number(_quantity, l10n.osQuantity, key: const Key('os-quantity'), focus: _quantityFocus, validator: (v) => (parseAmount(v ?? '') ?? 0) <= 0 ? l10n.requiredField : null),
          gap,
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: _number(_buy, l10n.osBuyPrice, key: const Key('os-buy'))),
            const SizedBox(width: 12),
            Expanded(child: _number(_sell, l10n.osSellPrice, key: const Key('os-sell'))),
          ]),
          gap,
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: _number(_delivery, l10n.osDelivery, key: const Key('os-delivery'), validator: _optional)),
            const SizedBox(width: 12),
            Expanded(child: _number(_cost, l10n.osCosts, key: const Key('os-cost'), validator: _optional)),
          ]),
          Obx(() {
            if (_controller.costTypes.isEmpty) return const SizedBox.shrink();
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              gap,
              Text(l10n.osCostType, style: theme.textTheme.labelLarge),
              _Chips(children: [
                for (final t in _controller.costTypes)
                  ChoiceChip(
                    label: Text(localName(t['nom_ar'] as String?, t['nom_fr'] as String?, arabic: _arabic)),
                    selected: _costTypeId == t['id'],
                    onSelected: (selected) => setState(() => _costTypeId = selected ? t['id'] as String : null),
                  ),
              ]),
            ]);
          }),
          gap,
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.event_outlined, size: 18),
              label: Text(formatDate(_date, Localizations.localeOf(context))),
              onPressed: () async {
                final picked = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2020), lastDate: DateTime.now().add(const Duration(days: 366)));
                if (picked != null) setState(() => _date = picked);
              },
            ),
          ),
        ]),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 8 + MediaQuery.of(context).viewInsets.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                _Total(label: l10n.osTotalBuy, value: money(totalBuy)),
                _Total(label: l10n.osTotalSell, value: money(totalSell)),
                _Total(key: const Key('os-profit'), label: l10n.osProfit, value: money(profit), color: profit < 0 ? theme.colorScheme.error : Colors.green.shade700),
              ]),
            ),
            const SizedBox(height: 8),
            Row(children: [
              if (widget.sale == null) ...[
                Expanded(child: OutlinedButton(style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)), onPressed: _saving ? null : () => _save(another: true), child: Text(l10n.osSaveAndNew, textAlign: TextAlign.center))),
                const SizedBox(width: 12),
              ],
              Expanded(child: FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(0, 48)), onPressed: _saving ? null : () => _save(another: false), child: Text(l10n.save))),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// Suggestions sur une ligne défilante : la hauteur du formulaire ne bouge pas avec leur nombre.
class _Chips extends StatelessWidget {
  const _Chips({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(top: 6),
        child: Row(children: [for (final c in children) Padding(padding: const EdgeInsetsDirectional.only(end: 8), child: c)]),
      );
}

class _Total extends StatelessWidget {
  const _Total({super.key, required this.label, required this.value, this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(children: [
          Text(label, textAlign: TextAlign.center, style: Theme.of(context).textTheme.labelSmall),
          const SizedBox(height: 2),
          FittedBox(fit: BoxFit.scaleDown, child: Text(value, textDirection: TextDirection.ltr, style: TextStyle(fontWeight: FontWeight.bold, color: color))),
        ]),
      );
}
