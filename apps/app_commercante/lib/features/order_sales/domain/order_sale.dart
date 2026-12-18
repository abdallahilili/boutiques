import '../../../core/util/format.dart';
import '../../documents/domain/invoice_data.dart';

/// Une ligne de vente « sur commande » : une ligne de la feuille Excel « المبيعات ».
class OrderSale {
  const OrderSale({
    required this.id,
    required this.date,
    required this.quantity,
    required this.buyPrice,
    required this.sellPrice,
    this.orderId,
    this.deliveryPaidByClient = false,
    this.costPaidByClient = false,
    this.delivery = 0,
    this.cost = 0,
    this.costTypeId,
    this.clientId,
    this.clientNameAr,
    this.clientNameFr,
    this.clientPhone,
    this.articleId,
    this.articleNameAr,
    this.articleNameFr,
    this.unit,
    this.pending = false,
  });

  final String id;
  final DateTime date;
  final double quantity;
  final double buyPrice;
  final double sellPrice;

  /// Commande à laquelle appartient la ligne (plusieurs types de produit) ; null pour une vente isolée.
  final String? orderId;

  /// Qui paie la livraison, et qui paie les autres frais (deux choix indépendants). Payé par le client : figure sur
  /// le reçu mais ne compte pas dans le résultat. Les ventes d'avant ce choix, et celles d'une ancienne version
  /// de l'application, sont à la charge de la boutique.
  final bool deliveryPaidByClient;
  final bool costPaidByClient;
  final double delivery;
  final double cost;
  final String? costTypeId;
  final String? clientId;
  final String? clientNameAr;
  final String? clientNameFr;
  final String? clientPhone;
  final String? articleId;
  final String? articleNameAr;
  final String? articleNameFr;
  final String? unit;

  /// Saisie encore dans la file d'envoi de l'appareil.
  final bool pending;

  /// Clé de regroupement : les ventes d'avant les commandes à plusieurs lignes sont leur propre commande.
  String get orderKey => orderId ?? id;

  double get totalBuy => quantity * buyPrice;
  double get totalSell => quantity * sellPrice;
  /// Ce qui pèse sur la boutique, et ce que le client paie lui-même (hors résultat).
  double get ownDelivery => deliveryPaidByClient ? 0 : delivery;
  double get ownCost => costPaidByClient ? 0 : cost;
  double get ownFees => ownDelivery + ownCost;
  double get clientFees => delivery + cost - ownFees;
  double get profit => totalSell - totalBuy - ownFees;

  bool get hasClient => clientNameAr != null || clientNameFr != null || clientPhone != null;
  String clientName({required bool arabic}) => hasClient ? localName(clientNameAr, clientNameFr, arabic: arabic) : '';
  String articleName({required bool arabic}) => localName(articleNameAr, articleNameFr, arabic: arabic);

  /// Ligne renvoyée par `liste_operations_vente`.
  factory OrderSale.fromJson(Map<String, dynamic> json) => OrderSale(
        id: json['id'] as String,
        date: DateTime.parse(json['date_operation'] as String),
        quantity: asDouble(json['quantite']),
        buyPrice: asDouble(json['prix_achat']),
        sellPrice: asDouble(json['prix_vente']),
        orderId: json['commande_id'] as String?,
        deliveryPaidByClient: json['livraison_payee_par'] == 'client',
        costPaidByClient: json['frais_payes_par'] == 'client',
        delivery: asDouble(json['livraison']),
        cost: asDouble(json['cout']),
        costTypeId: json['type_cout_id'] as String?,
        clientId: json['client_id'] as String?,
        clientNameAr: json['client_nom_ar'] as String?,
        clientNameFr: json['client_nom_fr'] as String?,
        clientPhone: json['client_telephone'] as String?,
        articleId: json['article_id'] as String?,
        articleNameAr: json['article_nom_ar'] as String?,
        articleNameFr: json['article_nom_fr'] as String?,
        unit: json['unite'] as String?,
      );

  /// Saisie en attente d'envoi, relue depuis la charge utile de l'outbox.
  factory OrderSale.fromPayload(Map<String, dynamic> payload) {
    final client = payload['client'] as Map?;
    final article = payload['article'] as Map;
    final clientName = client?['nom'] as String?;
    return OrderSale(
      id: payload['id'] as String,
      date: DateTime.parse(payload['date_operation'] as String),
      quantity: asDouble(payload['quantite']),
      buyPrice: asDouble(payload['prix_achat']),
      sellPrice: asDouble(payload['prix_vente']),
      orderId: payload['commande_id'] as String?,
      deliveryPaidByClient: payload['livraison_payee_par'] == 'client',
      costPaidByClient: payload['frais_payes_par'] == 'client',
      delivery: asDouble(payload['livraison']),
      cost: asDouble(payload['cout']),
      costTypeId: payload['type_cout_id'] as String?,
      clientId: client?['id'] as String?,
      clientNameAr: clientName,
      clientNameFr: clientName,
      clientPhone: client?['telephone'] as String?,
      articleId: article['id'] as String?,
      articleNameAr: article['nom'] as String?,
      articleNameFr: article['nom'] as String?,
      pending: true,
    );
  }
}

/// Date civile au format SQL (`2026-12-17`).
String sqlDate(DateTime value) => '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

String? _blankToNull(String? value) => (value == null || value.trim().isEmpty) ? null : value.trim();

/// Charge utile de `enregistrer_operation_vente`. Le client et le produit sont envoyés avec leur nom :
/// le serveur les retrouve (téléphone, nom) ou les crée.
Map<String, dynamic> orderSalePayload({
  required String id,
  required String shopId,
  required DateTime date,
  required double quantity,
  required double buyPrice,
  required double sellPrice,
  required String articleName,
  String? articleId,
  String? orderId,
  bool deliveryPaidByClient = false,
  bool costPaidByClient = false,
  double delivery = 0,
  double cost = 0,
  String? costTypeId,
  String? clientId,
  String? clientName,
  String? clientPhone,
}) {
  final name = _blankToNull(clientName);
  final phone = _blankToNull(clientPhone);
  return {
    'id': id,
    'boutique_id': shopId,
    'date_operation': sqlDate(date),
    'quantite': quantity,
    'prix_achat': buyPrice,
    'prix_vente': sellPrice,
    'commande_id': ?orderId,
    'livraison_payee_par': deliveryPaidByClient ? 'client' : 'boutique',
    'frais_payes_par': costPaidByClient ? 'client' : 'boutique',
    'livraison': delivery,
    'cout': cost,
    'type_cout_id': ?costTypeId,
    if (name != null || phone != null || clientId != null) 'client': {'id': ?clientId, 'nom': ?name, 'telephone': ?phone},
    'article': {'id': ?articleId, 'nom': articleName.trim()},
  };
}

/// Les lignes d'une même commande : un client, une date, plusieurs types de produit.
class OrderGroup {
  OrderGroup(List<OrderSale> lines) : lines = _feesFirst(lines);

  final List<OrderSale> lines;

  /// La livraison et les frais de la commande sont portés par sa première ligne.
  static List<OrderSale> _feesFirst(List<OrderSale> lines) {
    bool carriesFees(OrderSale s) => s.delivery > 0 || s.cost > 0 || s.costTypeId != null;
    return [...lines.where(carriesFees), ...lines.where((s) => !carriesFees(s))];
  }

  OrderSale get first => lines.first;
  String get key => first.orderKey;
  DateTime get date => first.date;
  bool get pending => lines.any((s) => s.pending);
  double get quantity => lines.fold(0.0, (sum, s) => sum + s.quantity);
  double get totalBuy => lines.fold(0.0, (sum, s) => sum + s.totalBuy);
  double get totalSell => lines.fold(0.0, (sum, s) => sum + s.totalSell);
  double get delivery => lines.fold(0.0, (sum, s) => sum + s.delivery);
  double get cost => lines.fold(0.0, (sum, s) => sum + s.cost);
  bool get deliveryPaidByClient => first.deliveryPaidByClient;
  bool get costPaidByClient => first.costPaidByClient;
  double get profit => lines.fold(0.0, (sum, s) => sum + s.profit);
  String? get costTypeId => lines.map((s) => s.costTypeId).nonNulls.firstOrNull;

  /// Reçu à remettre au client : produits, quantités et prix de vente, livraison et frais.
  /// Les prix d'achat et le bénéfice restent internes.
  ///
  /// La livraison et les frais y figurent toujours, chacun selon son payeur. Payé par le client, le montant s'ajoute
  /// à son total ; payé par la boutique, il est affiché comme offert (remise égale au montant) et ne change pas le total.
  InvoiceData receipt({required Map<String, dynamic> shop, required String currency, int? decimals}) {
    InvoiceLine fee(double amount, bool byClient, String ar, String fr) => byClient
        ? InvoiceLine(labelAr: ar, labelFr: fr, quantity: 1, unitPrice: amount, discount: 0, total: amount)
        : InvoiceLine(labelAr: '$ar (مجاني)', labelFr: '$fr (offert)', quantity: 1, unitPrice: amount, discount: amount, total: 0);
    final feeLines = [
      if (delivery > 0) fee(delivery, deliveryPaidByClient, 'التوصيل', 'Livraison'),
      if (cost > 0) fee(cost, costPaidByClient, 'التكاليف', 'Frais'),
    ];
    final total = totalSell + feeLines.fold(0.0, (sum, l) => sum + l.total);
    return InvoiceData(
        type: 'recu',
        number: null,
        date: date,
        shopNameAr: shop['nom_ar'] as String?,
        shopNameFr: shop['nom_fr'] as String?,
        shopAddress: shop['adresse'] as String?,
        shopPhone: shop['telephone'] as String?,
        footerAr: shop['pied_page_ar'] as String?,
        footerFr: shop['pied_page_fr'] as String?,
        currency: currency,
        decimals: decimals,
        customerName: first.hasClient ? first.clientName(arabic: true) : null,
        customerPhone: first.clientPhone,
        lines: [
          for (final s in lines)
            InvoiceLine(labelAr: s.articleName(arabic: true), labelFr: s.articleName(arabic: false), quantity: s.quantity, unitPrice: s.sellPrice, discount: 0, total: s.totalSell),
          ...feeLines,
        ],
        payments: const [],
        subtotal: total,
        discount: 0,
        total: total,
      );
  }
}

/// Regroupe les lignes par commande en gardant l'ordre de la première ligne de chaque commande.
List<OrderGroup> groupSales(Iterable<OrderSale> sales) {
  final byKey = <String, List<OrderSale>>{};
  for (final s in sales) {
    byKey.putIfAbsent(s.orderKey, () => []).add(s);
  }
  return [for (final lines in byKey.values) OrderGroup(lines.reversed.toList())];
}

/// Dépense (frais indirect) : « التكاليف غير المباشرة » de la feuille « الملخص ».
class OrderExpense {
  const OrderExpense({required this.id, required this.amount, required this.date, this.categoryId, this.note, this.pending = false});

  final String id;
  final double amount;
  final DateTime date;
  final String? categoryId;
  final String? note;
  final bool pending;

  factory OrderExpense.fromJson(Map<String, dynamic> json, {bool pending = false}) => OrderExpense(
        id: json['id'] as String,
        amount: asDouble(json['montant']),
        date: json['date_depense'] == null ? DateTime.now() : DateTime.parse(json['date_depense'] as String),
        categoryId: json['categorie_id'] as String?,
        note: json['motif'] as String?,
        pending: pending,
      );
}

/// Totaux de la feuille « الملخص ».
class OrderSummary {
  const OrderSummary({
    required this.quantity,
    required this.totalBuy,
    required this.totalSell,
    required this.delivery,
    required this.costs,
    required this.clientFees,
    required this.salesProfit,
    required this.expensesByCategory,
    required this.totalExpenses,
  });

  final double quantity;
  final double totalBuy;
  final double totalSell;
  final double delivery;
  final double costs;

  /// Livraison et frais payés par les clients : hors résultat (`delivery` et `costs` : à la charge de la boutique).
  final double clientFees;
  final double salesProfit;

  /// Clé nulle : dépenses sans catégorie.
  final Map<String?, double> expensesByCategory;
  final double totalExpenses;

  double get netProfit => salesProfit - totalExpenses;

  factory OrderSummary.of(Iterable<OrderSale> sales, Iterable<OrderExpense> expenses) {
    var quantity = 0.0, totalBuy = 0.0, totalSell = 0.0, delivery = 0.0, costs = 0.0, clientFees = 0.0, profit = 0.0;
    for (final s in sales) {
      quantity += s.quantity;
      totalBuy += s.totalBuy;
      totalSell += s.totalSell;
      clientFees += s.clientFees;
      delivery += s.ownDelivery;
      costs += s.ownCost;
      profit += s.profit;
    }
    final byCategory = <String?, double>{};
    var totalExpenses = 0.0;
    for (final e in expenses) {
      byCategory[e.categoryId] = (byCategory[e.categoryId] ?? 0) + e.amount;
      totalExpenses += e.amount;
    }
    return OrderSummary(quantity: quantity, totalBuy: totalBuy, totalSell: totalSell, delivery: delivery, costs: costs, clientFees: clientFees, salesProfit: profit, expensesByCategory: byCategory, totalExpenses: totalExpenses);
  }
}

enum OrderPeriodKind { today, month, all, custom }

/// Période d'affichage des ventes et du bilan (bornes incluses, en dates civiles).
class OrderPeriod {
  const OrderPeriod._(this.kind, this.start, this.end);

  static const all = OrderPeriod._(OrderPeriodKind.all, null, null);

  factory OrderPeriod.today() => const OrderPeriod._(OrderPeriodKind.today, null, null);
  factory OrderPeriod.month() => const OrderPeriod._(OrderPeriodKind.month, null, null);
  factory OrderPeriod.custom(DateTime start, DateTime end) => OrderPeriod._(OrderPeriodKind.custom, start, end);

  final OrderPeriodKind kind;
  final DateTime? start;
  final DateTime? end;

  /// « Aujourd'hui » et « Ce mois » sont évalués à chaque appel : l'application peut rester ouverte plusieurs jours.
  bool contains(DateTime date, {DateTime? now}) {
    final current = now ?? DateTime.now();
    final day = DateTime(date.year, date.month, date.day);
    switch (kind) {
      case OrderPeriodKind.all:
        return true;
      case OrderPeriodKind.today:
        return day == DateTime(current.year, current.month, current.day);
      case OrderPeriodKind.month:
        return day.year == current.year && day.month == current.month;
      case OrderPeriodKind.custom:
        return !day.isBefore(DateTime(start!.year, start!.month, start!.day)) && !day.isAfter(DateTime(end!.year, end!.month, end!.day));
    }
  }
}

/// Lignes du serveur, corrigées des saisies, modifications et suppressions encore en attente d'envoi.
/// `pending` : opérations de l'outbox dans leur ordre de création.
List<OrderSale> mergePendingSales(Iterable<OrderSale> server, Iterable<({bool delete, Map<String, dynamic> payload})> pending) {
  final byId = {for (final s in server) s.id: s};
  for (final item in pending) {
    final id = item.payload['id'] as String;
    if (item.delete) {
      byId.remove(id);
    } else {
      byId[id] = OrderSale.fromPayload(item.payload);
    }
  }
  // Tri stable du plus récent au plus ancien ; à date égale, l'ordre du serveur est conservé.
  final indexed = byId.values.indexed.toList()
    ..sort((a, b) {
      final byDate = b.$2.date.compareTo(a.$2.date);
      if (byDate != 0) return byDate;
      if (a.$2.pending != b.$2.pending) return a.$2.pending ? -1 : 1;
      return a.$1.compareTo(b.$1);
    });
  return [for (final e in indexed) e.$2];
}
