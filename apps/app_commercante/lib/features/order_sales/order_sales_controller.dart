import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:get/get.dart' hide Value;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../core/db/app_database.dart';
import '../../core/session/shop_controller.dart';
import '../../core/sync/sync_service.dart';
import '../../core/types/database_types.dart';
import '../expenses/expenses_page.dart' show expensePayload;
import 'domain/order_sale.dart';

/// Ventes « sur commande » d'une boutique : lignes, référentiels de saisie et dépenses.
/// Lecture : serveur, avec copie sur l'appareil pour le hors ligne. Écriture : outbox idempotente.
class OrderSalesController extends GetxController {
  OrderSalesController(this._client, this._db, this._shop, this._sync);

  final SupabaseClient _client;
  final AppDatabase _db;
  final ShopController _shop;
  final SyncService _sync;

  final sales = <OrderSale>[].obs;
  final expenses = <OrderExpense>[].obs;

  /// Produits vendus (`articles_vente`), du plus récemment utilisé au plus ancien.
  final articles = <Map<String, dynamic>>[].obs;
  final costTypes = <Map<String, dynamic>>[].obs;
  final expenseCategories = <Map<String, dynamic>>[].obs;
  final period = OrderPeriod.month().obs;
  final loaded = false.obs;

  Map<String, dynamic> _server = {};
  int _request = 0;
  StreamSubscription<int>? _outboxSubscription;
  Worker? _syncWorker;

  bool get canSell => _shop.can('pos.vendre') && !_shop.readOnly;
  bool get canManageExpenses => _shop.can('depenses.gerer') && !_shop.readOnly;

  List<OrderSale> get visibleSales => [for (final s in sales) if (period.value.contains(s.date)) s];
  List<OrderExpense> get visibleExpenses => [for (final e in expenses) if (period.value.contains(e.date)) e];
  OrderSummary get summary => OrderSummary.of(visibleSales, visibleExpenses);

  String get _cacheKey => 'order_sales:${_shop.shopId}';

  @override
  void onInit() {
    super.onInit();
    load();
    // Une saisie ajoutée ou envoyée, ou une synchronisation terminée : on relit.
    _outboxSubscription = _db.watchPendingCount(_shop.shopId).skip(1).listen((_) => load());
    _syncWorker = ever(_sync.lastSync, (_) => load());
  }

  @override
  void onClose() {
    _outboxSubscription?.cancel();
    _syncWorker?.dispose();
    super.onClose();
  }

  Future<void> load() async {
    final request = ++_request;
    if (_server.isEmpty) {
      final cached = await _db.meta(_cacheKey);
      if (cached != null && _server.isEmpty) _server = jsonDecode(cached) as Map<String, dynamic>;
    }
    await _publish();
    try {
      final fresh = await fetchRemote();
      if (request != _request || isClosed) return;
      _server = fresh;
      await _db.setMeta(_cacheKey, jsonEncode(fresh));
    } catch (e) {
      if (!isTransientError(e)) rethrow;
      return;
    }
    await _publish();
  }

  Future<Map<String, dynamic>> fetchRemote() async {
    final shopId = _shop.shopId;
    final operations = await _client.rpc(Rpc.listeOperationsVente, params: {'p_boutique': shopId}) as List;
    final articleRows = await _client.from(Tables.articlesVente).select('id,nom_ar,nom_fr,unite,prix_achat,prix_vente').eq('boutique_id', shopId).eq('actif', true).order('modifie_le', ascending: false).limit(500);
    final typeRows = await _client.from(Tables.typesCouts).select('id,nom_ar,nom_fr').eq('boutique_id', shopId).eq('actif', true).order('ordre', ascending: true);
    final categoryRows = <Map<String, dynamic>>[];
    final expenseRows = <Map<String, dynamic>>[];
    if (_shop.can('depenses.gerer')) {
      categoryRows.addAll(await _client.from(Tables.categoriesDepenses).select('id,nom_ar,nom_fr').eq('boutique_id', shopId).eq('actif', true).order('cree_le', ascending: true));
      for (var from = 0;; from += 1000) {
        final page = await _client.from(Tables.depenses).select('id,montant,date_depense,motif,categorie_id').eq('boutique_id', shopId).order('id').range(from, from + 999);
        expenseRows.addAll(page);
        if (page.length < 1000) break;
      }
    }
    return {'operations': operations, 'articles': articleRows, 'types': typeRows, 'categories': categoryRows, 'depenses': expenseRows};
  }

  List<Map<String, dynamic>> _rows(String key) => [for (final r in (_server[key] as List? ?? const [])) Map<String, dynamic>.from(r as Map)];

  Future<void> _publish() async {
    final outbox = await _db.pendingItems(_shop.shopId);
    if (isClosed) return;
    final pendingSales = [
      for (final item in outbox)
        if (item.kind == OutboxKind.orderSale || item.kind == OutboxKind.orderSaleDelete)
          (delete: item.kind == OutboxKind.orderSaleDelete, payload: jsonDecode(item.payload) as Map<String, dynamic>),
    ];
    final merged = mergePendingSales(_rows('operations').map(OrderSale.fromJson), pendingSales);

    final articleList = _rows('articles');
    // Un produit saisi hors ligne doit être proposé tout de suite pour la ligne suivante.
    for (final s in merged.where((s) => s.pending)) {
      final name = s.articleNameFr!;
      if (articleList.every((a) => !_sameName(a, name))) articleList.insert(0, {'nom_fr': name, 'prix_achat': s.buyPrice, 'prix_vente': s.sellPrice});
    }

    final expenseById = {for (final r in _rows('depenses')) r['id'] as String: OrderExpense.fromJson(r)};
    for (final item in outbox.where((i) => i.kind == OutboxKind.expense)) {
      final expense = OrderExpense.fromJson(jsonDecode(item.payload) as Map<String, dynamic>, pending: true);
      expenseById[expense.id] = expense;
    }

    sales.assignAll(merged);
    articles.assignAll(articleList);
    costTypes.assignAll(_rows('types'));
    expenseCategories.assignAll(_rows('categories'));
    expenses.assignAll(expenseById.values.toList()..sort((a, b) => b.date.compareTo(a.date)));
    loaded.value = true;
  }

  static bool _sameName(Map<String, dynamic> row, String name) {
    final wanted = name.trim().toLowerCase();
    return '${row['nom_ar'] ?? ''}'.trim().toLowerCase() == wanted || '${row['nom_fr'] ?? ''}'.trim().toLowerCase() == wanted;
  }

  Future<List<LocalCustomer>> loadCustomers() => (_db.select(_db.localCustomers)..where((c) => c.boutiqueId.equals(_shop.shopId))).get();

  /// Enregistre une ligne (création ou modification) : visible tout de suite, envoyée dès que possible.
  Future<void> save(Map<String, dynamic> payload) async {
    await _rememberCustomer(payload['client'] as Map?);
    await _sync.enqueue(OutboxKind.orderSale, const Uuid().v4(), payload);
    await _publish();
  }

  Future<void> delete(String id) async {
    await _sync.enqueue(OutboxKind.orderSaleDelete, const Uuid().v4(), {'id': id, 'boutique_id': _shop.shopId});
    await _publish();
  }

  /// Nouvelle cliente : ajoutée au cache local pour être proposée sans attendre la synchronisation.
  /// Le serveur reste seul juge des doublons ; le prochain rafraîchissement remplace cette fiche.
  Future<void> _rememberCustomer(Map? client) async {
    if (client == null || client['id'] != null) return;
    final name = client['nom'] as String?;
    final phone = client['telephone'] as String?;
    if (name == null && phone == null) return;
    String digits(String? v) => (v ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    final known = (await loadCustomers()).any((c) => phone != null
        ? digits(c.telephone) == digits(phone)
        : (c.nomAr?.trim().toLowerCase() == name!.toLowerCase() || c.nomFr?.trim().toLowerCase() == name.toLowerCase()));
    if (known) return;
    await _db.into(_db.localCustomers).insert(LocalCustomersCompanion.insert(
          id: const Uuid().v4(),
          boutiqueId: _shop.shopId,
          nomFr: Value(name ?? phone),
          telephone: Value(phone),
        ));
  }

  Future<void> addExpense({required double amount, String? categoryId, String? note, required DateTime date}) async {
    final id = const Uuid().v4();
    await _sync.enqueue(OutboxKind.expense, id, expensePayload(id: id, shopId: _shop.shopId, amount: amount, categoryId: categoryId, reason: note, date: date));
    await _publish();
  }

  /// Supprime une dépense : retirée de la file si elle n'est pas encore partie, sinon sur le serveur (connexion requise).
  Future<void> deleteExpense(OrderExpense expense) async {
    if (expense.pending) {
      await _db.removeOutbox(expense.id);
    } else {
      await _client.from(Tables.depenses).delete().eq('id', expense.id);
      _server['depenses'] = [for (final r in _rows('depenses')) if (r['id'] != expense.id) r];
    }
    await _publish();
  }
}
