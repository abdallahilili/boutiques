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
import 'order_receipt_page.dart';

/// Saisie d'une commande « sur commande », pensée pour aller vite : clientes et produits connus en un toucher,
/// derniers prix du produit préremplis, « Enregistrer + autre » garde la cliente pour la commande suivante.
/// Une commande peut contenir plusieurs types de produit : chacun est une ligne avec sa quantité et ses prix.
/// La livraison et les frais valent pour toute la commande.
class OrderSaleFormPage extends StatefulWidget {
  const OrderSaleFormPage({super.key, required this.controller, this.sale});

  final OrderSalesController controller;

  /// Une ligne de la commande à modifier (toute la commande s'ouvre) ; null pour une nouvelle vente.
  final OrderSale? sale;

  @override
  State<OrderSaleFormPage> createState() => _OrderSaleFormPageState();
}

class _OrderSaleFormPageState extends State<OrderSaleFormPage> {
  final _shop = Get.find<ShopController>();
  final _form = GlobalKey<FormState>();
  final _clientName = TextEditingController();
  final _clientPhone = TextEditingController();
  final _delivery = TextEditingController();
  final _cost = TextEditingController();
  final _lines = <_Line>[_Line()];
  // Lignes retirées du formulaire : leurs champs sont encore à l'écran jusqu'à la prochaine image.
  final _removed = <_Line>[];
  List<OrderSale> _original = const [];

  List<LocalCustomer> _customers = const [];
  String? _clientId;
  String? _costTypeId;
  // Par défaut, le client paie la livraison et les frais : ils figurent sur son reçu et ne comptent pas dans le résultat.
  // Chacun a son payeur : le client peut payer la livraison pendant que nous payons les frais, ou l'inverse.
  bool _deliveryByClient = true;
  bool _costByClient = true;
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
    // Toute la commande s'ouvre ; une vente d'avant les commandes à plusieurs lignes est sa propre commande.
    final siblings = [for (final s in _controller.sales) if (s.orderKey == sale.orderKey) s];
    final group = OrderGroup(siblings.isEmpty ? [sale] : siblings);
    _original = group.lines;
    final first = group.first;
    if (first.hasClient) _clientName.text = first.clientName(arabic: _arabic);
    _clientPhone.text = first.clientPhone ?? '';
    _clientId = first.clientId;
    _delivery.text = amount(group.delivery);
    _cost.text = amount(group.cost);
    _costTypeId = group.costTypeId;
    _deliveryByClient = group.deliveryPaidByClient;
    _costByClient = group.costPaidByClient;
    _date = first.date;
    _lines
      ..clear()
      ..addAll([for (final s in group.lines) _Line.of(s, arabic: _arabic)]);
  }

  @override
  void dispose() {
    for (final c in [_clientName, _clientPhone, _delivery, _cost]) {
      c.dispose();
    }
    for (final line in [..._lines, ..._removed]) {
      line.dispose();
    }
    super.dispose();
  }

  double _value(TextEditingController c) => parseAmount(c.text) ?? 0;

  void _pickCustomer(LocalCustomer customer) {
    setState(() {
      _clientName.text = localName(customer.nomAr, customer.nomFr, arabic: _arabic);
      _clientPhone.text = customer.telephone ?? '';
      _clientId = customer.id;
    });
    _lines.first.articleFocus.requestFocus();
  }

  void _pickArticle(_Line line, Map<String, dynamic> article) {
    String price(Object? v) => v == null ? '' : formatQuantity(asDouble(v));
    setState(() {
      line.article.text = localName(article['nom_ar'] as String?, article['nom_fr'] as String?, arabic: _arabic);
      line.articleId = article['id'] as String?;
      if (article['prix_achat'] != null) line.buy.text = price(article['prix_achat']);
      if (article['prix_vente'] != null) line.sell.text = price(article['prix_vente']);
    });
    line.quantityFocus.requestFocus();
  }

  void _addLine() {
    final line = _Line();
    setState(() => _lines.add(line));
    WidgetsBinding.instance.addPostFrameCallback((_) => line.articleFocus.requestFocus());
  }

  void _removeLine(_Line line) => setState(() {
        _lines.remove(line);
        _removed.add(line);
      });

  /// Une ligne ajoutée puis laissée vide est ignorée à l'enregistrement.
  bool _ignored(_Line line) => _lines.length > 1 && line.isBlank;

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

  List<Map<String, dynamic>> _articleSuggestions(_Line line) {
    final text = line.article.text.trim().toLowerCase();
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
    final kept = [for (final line in _lines) if (!_ignored(line)) line];
    final orderId = widget.sale?.orderKey ?? const Uuid().v4();
    final payloads = [
      for (final (i, line) in kept.indexed)
        orderSalePayload(
          id: line.id ?? const Uuid().v4(),
          shopId: _shop.shopId,
          orderId: orderId,
          deliveryPaidByClient: _deliveryByClient,
          costPaidByClient: _costByClient,
          date: _date,
          quantity: _value(line.quantity),
          buyPrice: _value(line.buy),
          sellPrice: _value(line.sell),
          // Livraison et frais de la commande : portés par la première ligne.
          delivery: i == 0 ? _value(_delivery) : 0,
          cost: i == 0 ? _value(_cost) : 0,
          costTypeId: i == 0 ? _costTypeId : null,
          clientId: _clientId,
          clientName: _clientName.text,
          clientPhone: _clientPhone.text,
          articleId: line.articleId,
          articleName: line.article.text,
        ),
    ];
    try {
      for (final payload in payloads) {
        await _controller.save(payload);
      }
      // Lignes retirées d'une commande déjà enregistrée.
      final keptIds = {for (final line in kept) line.id};
      for (final old in _original) {
        if (!keptIds.contains(old.id)) await _controller.delete(old.id);
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.unknownError('$e'))));
      if (mounted) setState(() => _saving = false);
      return;
    }
    // Le reçu est facultatif : proposé après l'enregistrement, jamais imposé.
    final receipt = OrderGroup([for (final payload in payloads) OrderSale.fromPayload(payload)]);
    messenger.showSnackBar(SnackBar(
      content: Text(l10n.osSaved),
      duration: const Duration(seconds: 6),
      action: SnackBarAction(label: l10n.osReceipt, onPressed: () => navigator.push(MaterialPageRoute<void>(builder: (_) => OrderReceiptPage(group: receipt)))),
    ));
    if (!another) {
      navigator.pop();
      return;
    }
    if (!mounted) return;
    final customers = await _controller.loadCustomers();
    if (!mounted) return;
    setState(() {
      _customers = customers;
      for (final c in [_delivery, _cost]) {
        c.clear();
      }
      // La cliente reste ; la commande suivante repart d'une seule ligne vide.
      _removed.addAll(_lines.skip(1));
      _lines.removeRange(1, _lines.length);
      _lines.first.clear();
      _costTypeId = null;
      _deliveryByClient = true;
      _costByClient = true;
      _saving = false;
    });
    _lines.first.articleFocus.requestFocus();
  }

  Future<void> _delete() async {
    final l10n = AppLocalizations.of(context);
    final navigator = Navigator.of(context);
    if (!await confirmDialog(context, title: l10n.osDeleteConfirm)) return;
    for (final old in _original.isEmpty ? [widget.sale!] : _original) {
      await _controller.delete(old.id);
    }
    navigator.pop();
  }

  String? _required(String? v) {
    final value = parseAmount(v ?? '');
    return value == null || value < 0 ? AppLocalizations.of(context).requiredField : null;
  }

  /// Les champs d'une ligne ajoutée puis laissée vide ne bloquent pas l'enregistrement.
  String? Function(String?) _forLine(_Line line, String? Function(String?) validator) => (v) => _ignored(line) ? null : validator(v);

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

  /// Un montant (livraison ou frais) et son payeur : le client, ou nous.
  Widget _feeField(TextEditingController controller, String label, {required String name, required bool byClient, required ValueChanged<bool> onChanged, required AppLocalizations l10n, required ThemeData theme}) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _number(controller, label, key: Key('os-$name'), validator: _optional),
        const SizedBox(height: 8),
        Text(l10n.osFeesPaidBy, style: theme.textTheme.labelMedium),
        const SizedBox(height: 4),
        SegmentedButton<bool>(
          key: Key('os-paid-by-$name'),
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact, padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 4))),
          segments: [
            ButtonSegment(value: true, label: Text(l10n.osPaidByClient)),
            ButtonSegment(value: false, label: Text(l10n.osPaidByUs)),
          ],
          selected: {byClient},
          onSelectionChanged: (value) => onChanged(value.first),
        ),
      ]);

  /// Une ligne de la commande : produit, quantité, prix d'achat et de vente. Les totaux suivent la quantité.
  Widget _lineEditor(int i, _Line line, AppLocalizations l10n, ThemeData theme) {
    Key key(String name) => Key(i == 0 ? 'os-$name' : 'os-$name-$i');
    final many = _lines.length > 1;
    String money(num v) => formatMoney(v, currency: _shop.currency, decimals: _shop.decimals);
    final body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (many)
        Row(children: [
          Expanded(child: Text(l10n.osArticleN(i + 1), style: theme.textTheme.titleSmall)),
          IconButton(key: key('remove-line'), icon: const Icon(Icons.close), tooltip: l10n.osRemoveArticle, visualDensity: VisualDensity.compact, onPressed: () => _removeLine(line)),
        ]),
      TextFormField(
        key: key('article'),
        controller: line.article,
        focusNode: line.articleFocus,
        textInputAction: TextInputAction.next,
        onChanged: (_) => setState(() => line.articleId = null),
        decoration: InputDecoration(labelText: l10n.osArticle, prefixIcon: const Icon(Icons.sell_outlined), isDense: true),
        validator: _forLine(line, (v) => (v == null || v.trim().isEmpty) ? l10n.requiredField : null),
      ),
      Obx(() {
        final suggestions = _articleSuggestions(line);
        if (suggestions.isEmpty) return const SizedBox.shrink();
        return _Chips(children: [
          for (final a in suggestions)
            ChoiceChip(
              label: Text(localName(a['nom_ar'] as String?, a['nom_fr'] as String?, arabic: _arabic)),
              selected: localName(a['nom_ar'] as String?, a['nom_fr'] as String?, arabic: _arabic).toLowerCase() == line.article.text.trim().toLowerCase(),
              onSelected: (_) => _pickArticle(line, a),
            ),
        ]);
      }),
      const SizedBox(height: 12),
      _number(line.quantity, l10n.osQuantity, key: key('quantity'), focus: line.quantityFocus, validator: _forLine(line, (v) => (parseAmount(v ?? '') ?? 0) <= 0 ? l10n.requiredField : null)),
      const SizedBox(height: 12),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: _number(line.buy, l10n.osBuyPrice, key: key('buy'), validator: _forLine(line, _required))),
        const SizedBox(width: 12),
        Expanded(child: _number(line.sell, l10n.osSellPrice, key: key('sell'), validator: _forLine(line, _required))),
      ]),
      if (many)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(children: [
            _Total(label: l10n.osTotalBuy, value: money(line.totalBuy)),
            _Total(key: key('line-total-sell'), label: l10n.osTotalSell, value: money(line.totalSell)),
          ]),
        ),
    ]);
    if (!many) return body;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      decoration: BoxDecoration(border: Border.all(color: theme.colorScheme.outlineVariant), borderRadius: BorderRadius.circular(12)),
      child: body,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    String money(num v) => formatMoney(v, currency: _shop.currency, decimals: _shop.decimals);
    final totalBuy = _lines.fold(0.0, (sum, l) => sum + l.totalBuy);
    final totalSell = _lines.fold(0.0, (sum, l) => sum + l.totalSell);
    final profit = totalSell - totalBuy - ((_deliveryByClient ? 0 : _value(_delivery)) + (_costByClient ? 0 : _value(_cost)));
    const gap = SizedBox(height: 12);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.sale == null ? l10n.osNewOperation : l10n.osEditOperation),
        actions: [
          if (widget.sale != null) ...[
            IconButton(key: const Key('os-receipt'), icon: const Icon(Icons.receipt_long_outlined), tooltip: l10n.osReceipt, onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => OrderReceiptPage(group: OrderGroup(_original.isEmpty ? [widget.sale!] : _original))))),
            IconButton(icon: const Icon(Icons.delete_outline), tooltip: l10n.osDelete, onPressed: _delete),
          ],
        ],
      ),
      body: Form(
        key: _form,
        // Colonne et non ListView : toutes les lignes doivent exister pour être validées, même hors écran.
        child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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
          for (final (i, line) in _lines.indexed) ...[
            _lineEditor(i, line, l10n, theme),
            gap,
          ],
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(key: const Key('os-add-line'), onPressed: _addLine, icon: const Icon(Icons.add), label: Text(l10n.osAddArticle)),
          ),
          gap,
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: _feeField(_delivery, l10n.osDelivery, name: 'delivery', byClient: _deliveryByClient, onChanged: (v) => setState(() => _deliveryByClient = v), l10n: l10n, theme: theme)),
            const SizedBox(width: 12),
            Expanded(child: _feeField(_cost, l10n.osCosts, name: 'cost', byClient: _costByClient, onChanged: (v) => setState(() => _costByClient = v), l10n: l10n, theme: theme)),
          ]),
          Padding(padding: const EdgeInsets.only(top: 6), child: Text(l10n.osFeesHint, key: const Key('os-paid-by-hint'), style: theme.textTheme.bodySmall)),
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
        ])),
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

/// Une ligne de la commande en cours de saisie.
class _Line {
  _Line({this.id});

  /// Ligne d'une commande déjà enregistrée.
  factory _Line.of(OrderSale sale, {required bool arabic}) => _Line(id: sale.id)
    ..article.text = sale.articleName(arabic: arabic)
    ..articleId = sale.articleId
    ..quantity.text = formatQuantity(sale.quantity)
    ..buy.text = formatQuantity(sale.buyPrice)
    ..sell.text = formatQuantity(sale.sellPrice);

  final String? id;
  String? articleId;
  final article = TextEditingController();
  final quantity = TextEditingController();
  final buy = TextEditingController();
  final sell = TextEditingController();
  final articleFocus = FocusNode();
  final quantityFocus = FocusNode();

  double _value(TextEditingController c) => parseAmount(c.text) ?? 0;
  double get totalBuy => _value(quantity) * _value(buy);
  double get totalSell => _value(quantity) * _value(sell);
  bool get isBlank => [article, quantity, buy, sell].every((c) => c.text.trim().isEmpty);

  void clear() {
    for (final c in [article, quantity, buy, sell]) {
      c.clear();
    }
    articleId = null;
  }

  void dispose() {
    for (final c in [article, quantity, buy, sell]) {
      c.dispose();
    }
    articleFocus.dispose();
    quantityFocus.dispose();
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
