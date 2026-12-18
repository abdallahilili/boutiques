import 'dart:io';

import 'package:app_commercante/core/db/app_database.dart';
import 'package:app_commercante/core/session/shop_controller.dart';
import 'package:app_commercante/core/sync/sync_service.dart';
import 'package:app_commercante/core/types/database_types.dart';
import 'package:app_commercante/core/util/contact.dart';
import 'package:app_commercante/features/order_sales/domain/order_sale.dart';
import 'package:app_commercante/features/order_sales/order_sales_controller.dart';
import 'package:app_commercante/features/order_sales/presentation/order_sale_form.dart';
import 'package:app_commercante/features/order_sales/presentation/order_sales_page.dart';
import 'package:app_commercante/features/order_sales/presentation/order_summary_page.dart';
import 'package:app_commercante/features/printing/thermal_printer_service.dart';
import 'package:app_commercante/l10n/app_localizations.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Les quatre lignes de docs/مبيعات السمك.xlsx, feuille « المبيعات ».
final excelRows = [
  OrderSale(id: '1', date: DateTime(2026, 12, 14), quantity: 5, buyPrice: 2000, sellPrice: 3000, clientNameAr: 'أم خالد', clientPhone: '22 45 10 03', articleNameAr: 'سق صغير'),
  OrderSale(id: '2', date: DateTime(2026, 12, 14), quantity: 4, buyPrice: 2000, sellPrice: 2500, clientNameAr: 'أم خالد', clientPhone: '22 45 10 03', articleNameAr: 'كبارو'),
  OrderSale(id: '3', date: DateTime(2026, 12, 15), quantity: 2, buyPrice: 1700, sellPrice: 2500, clientNameAr: 'أم خالد', clientPhone: '22 45 10 03', articleNameAr: 'زول'),
  OrderSale(id: '4', date: DateTime(2026, 12, 16), quantity: 1, buyPrice: 2000, sellPrice: 4000, delivery: 1500, clientNameAr: 'يعلي', clientPhone: '36 30 52 89', articleNameAr: 'فيلة'),
];

class _Shop extends ShopController {
  _Shop(super.client, super.db) {
    active.value = BoutiquesRow(
      id: 'shop-1', commercanteId: 'c1', slug: 's', codeBoutique: 'X', devise: 'MRU', langueParDefaut: 'ar', fuseauHoraire: 'Africa/Nouakchott',
      statut: StatutBoutique.actif, modeGestion: ModeGestionBoutique.commande, parametres: const {}, creeLe: DateTime(2026), modifieLe: DateTime(2026),
    );
  }

  @override
  String get shopId => 'shop-1';

  @override
  bool can(String permission) => active.value != null;
}

class _Connectivity implements Connectivity {
  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged => const Stream.empty();

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => [ConnectivityResult.none];
}

/// File d'attente réelle, sans tentative d'envoi.
class _OfflineSync extends SyncService {
  _OfflineSync(super.client, super.db, super.shop) : super(connectivity: _Connectivity());

  @override
  Future<void> syncAll() async {}
}

class _Controller extends OrderSalesController {
  _Controller(super.client, super.db, super.shop, super.sync);

  Map<String, dynamic>? remote;

  @override
  Future<Map<String, dynamic>> fetchRemote() async => remote ?? (throw const SocketException('hors ligne'));
}

/// Contrôleur d'écran : données en mémoire, saisies enregistrées dans une liste.
class _ScreenController extends OrderSalesController {
  _ScreenController(super.client, super.db, super.shop, super.sync) {
    loaded.value = true;
    period.value = OrderPeriod.all;
  }

  final saved = <Map<String, dynamic>>[];
  List<LocalCustomer> customers = const [];

  @override
  Future<List<LocalCustomer>> loadCustomers() async => customers;

  final deleted = <String>[];

  @override
  Future<void> save(Map<String, dynamic> payload) async => saved.add(payload);

  @override
  Future<void> delete(String id) async => deleted.add(id);

  @override
  Future<void> load() async {}
}

void main() {
  final client = SupabaseClient('http://localhost:54321', 'cle-publique-de-test', authOptions: const AuthClientOptions(autoRefreshToken: false));

  group('calculs de la feuille Excel', () {
    test('bénéfice de chaque ligne (colonne L)', () {
      expect(excelRows.map((s) => s.profit), [5000, 2000, 1600, 500]);
    });

    test('totaux de la feuille « الملخص »', () {
      final summary = OrderSummary.of(excelRows, const []);
      expect(summary.quantity, 12);
      expect(summary.totalBuy, 23400);
      expect(summary.totalSell, 34000);
      expect(summary.delivery, 1500);
      expect(summary.costs, 0);
      expect(summary.salesProfit, 9100);
      expect(summary.netProfit, 9100);
    });

    test('les dépenses sont retirées du bénéfice net, poste par poste', () {
      final summary = OrderSummary.of(excelRows, [
        OrderExpense(id: 'a', amount: 800, date: DateTime(2026, 12, 14), categoryId: 'glace'),
        OrderExpense(id: 'b', amount: 200, date: DateTime(2026, 12, 15), categoryId: 'glace'),
        OrderExpense(id: 'c', amount: 600, date: DateTime(2026, 12, 15)),
      ]);
      expect(summary.expensesByCategory, {'glace': 1000.0, null: 600.0});
      expect(summary.netProfit, 7500);
    });
  });

  group('commande à plusieurs lignes', () {
    // Trois types de poisson pour la même cliente ; la livraison est portée par la première ligne.
    final order = [
      OrderSale(id: 'l1', orderId: 'cmd', date: DateTime(2026, 12, 18), quantity: 5, buyPrice: 2000, sellPrice: 3000, delivery: 1500, clientNameAr: 'أم خالد', clientPhone: '22 45 10 03', articleNameAr: 'سق صغير'),
      OrderSale(id: 'l2', orderId: 'cmd', date: DateTime(2026, 12, 18), quantity: 4, buyPrice: 2000, sellPrice: 2500, clientNameAr: 'أم خالد', clientPhone: '22 45 10 03', articleNameAr: 'كبارو'),
      OrderSale(id: 'l3', orderId: 'cmd', date: DateTime(2026, 12, 18), quantity: 2, buyPrice: 1700, sellPrice: 2500, clientNameAr: 'أم خالد', clientPhone: '22 45 10 03', articleNameAr: 'زول'),
    ];

    test('les lignes d\'une commande se regroupent, une vente isolée reste seule', () {
      final groups = groupSales([...order, excelRows[3]]);
      expect(groups.map((g) => g.lines.length), [3, 1]);
      expect(groups.first.totalSell, 30000);
      expect(groups.first.totalBuy, 21400);
      expect(groups.first.profit, 7100);
      expect(groups.first.quantity, 11);
      expect(groups.last.first.orderKey, '4');
    });

    test('le bilan reste la somme des lignes, commandes groupées ou non', () {
      expect(OrderSummary.of(order, const []).salesProfit, groupSales(order).single.profit);
    });

    test('la livraison reste portée par la première ligne, quel que soit l\'ordre reçu', () {
      expect(OrderGroup([order[1], order[0], order[2]]).first.id, 'l1');
    });

    test('reçu, livraison payée par la boutique : affichée comme offerte, total inchangé', () {
      final receipt = groupSales(order).single.receipt(shop: {'nom_ar': 'سمك', 'telephone': '22000000'}, currency: 'MRU');
      expect(receipt.type, 'recu');
      expect(receipt.total, 30000);
      expect(receipt.lines.map((l) => l.total), unorderedEquals([15000, 10000, 5000, 0]));
      expect(receipt.lines.last.labelFr, 'Livraison (offert)');
      expect(receipt.lines.last.discount, 1500);
      expect(receipt.customerName, 'أم خالد');
      expect(receipt.customerPhone, '22 45 10 03');
      final text = receipt.summaryText(arabic: true);
      expect(text, contains('وصل'));
      expect(text, contains('مجاني'));
      expect(text, isNot(contains('المتبقي')), reason: 'un reçu n\'affiche pas de reste dû');
      expect(text, isNot(contains('2,000')), reason: 'pas de prix d\'achat');
    });

    test('reçu, livraison et frais payés par la cliente : ajoutés à son total, hors résultat', () {
      final paid = [for (final s in order) OrderSale(id: s.id, orderId: 'cmd', date: s.date, quantity: s.quantity, buyPrice: s.buyPrice, sellPrice: s.sellPrice, deliveryPaidByClient: true, costPaidByClient: true, delivery: s.delivery, cost: s.id == 'l1' ? 300 : 0, clientNameAr: 'أم خالد', articleNameAr: s.articleNameAr)];
      final group = groupSales(paid).single;
      final receipt = group.receipt(shop: const {}, currency: 'MRU');
      expect(receipt.total, 31800, reason: '30 000 + livraison 1 500 + frais 300');
      expect(receipt.lines.map((l) => l.labelFr), containsAll([for (final s in paid) s.articleNameAr, 'Livraison', 'Frais']));
      expect(receipt.lines.map((l) => l.labelFr).toList().sublist(3), ['Livraison', 'Frais'], reason: 'livraison et frais après les produits');
      expect(group.totalSell, 30000, reason: 'le chiffre d\'affaires ne contient pas ce que la cliente paie pour la livraison');
      expect(group.profit, 8600, reason: '30 000 − 21 400, sans livraison ni frais');
      expect(OrderSummary.of(paid, const []).clientFees, 1800);
      expect(OrderSummary.of(paid, const []).delivery, 0);
      expect(OrderSummary.of(paid, const []).salesProfit, 8600);
    });

    test('livraison payée par le client mais frais par nous (et le contraire) : chacun suit son payeur', () {
      OrderSale line({required bool deliveryByClient, required bool costByClient}) => OrderSale(
          id: 'l', orderId: 'c', date: DateTime(2026, 12, 18), quantity: 2, buyPrice: 1000, sellPrice: 2000, delivery: 400, cost: 100,
          deliveryPaidByClient: deliveryByClient, costPaidByClient: costByClient, articleNameAr: 'زول');
      final clientDelivery = OrderGroup([line(deliveryByClient: true, costByClient: false)]);
      expect(clientDelivery.profit, 1900, reason: '4 000 − 2 000 − frais 100 ; la livraison payée par le client ne compte pas');
      final receipt = clientDelivery.receipt(shop: const {}, currency: 'MRU');
      expect(receipt.total, 4400, reason: '4 000 + livraison 400 ; les frais payés par nous sont offerts');
      expect(receipt.lines.map((l) => (l.labelFr, l.total)).toList().sublist(1), [('Livraison', 400.0), ('Frais (offert)', 0.0)]);
      final summary = OrderSummary.of([line(deliveryByClient: true, costByClient: false)], const []);
      expect([summary.delivery, summary.costs, summary.clientFees], [0, 100, 400]);

      final ownDelivery = OrderGroup([line(deliveryByClient: false, costByClient: true)]);
      expect(ownDelivery.profit, 1600, reason: '4 000 − 2 000 − livraison 400 ; les frais payés par le client ne comptent pas');
      expect(ownDelivery.receipt(shop: const {}, currency: 'MRU').total, 4100, reason: '4 000 + frais 100 ; la livraison est offerte');
      expect(ownDelivery.receipt(shop: const {}, currency: 'MRU').lines.map((l) => l.labelFr), containsAll(['Livraison (offert)', 'Frais']));
    });

    test('à la charge de la boutique : déduits du bénéfice (comme dans la feuille Excel)', () {
      expect(groupSales(order).single.profit, 7100);
      final summary = OrderSummary.of(order, const []);
      expect(summary.delivery, 1500);
      expect(summary.clientFees, 0);
    });

    test('la charge utile porte l\'identifiant de la commande', () {
      final p = orderSalePayload(id: 'x', shopId: 's', orderId: 'cmd', date: DateTime(2026, 12, 18), quantity: 1, buyPrice: 1, sellPrice: 2, articleName: 'زول');
      expect(p['commande_id'], 'cmd');
      expect([p['livraison_payee_par'], p['frais_payes_par']], ['boutique', 'boutique']);
      final mixed = orderSalePayload(id: 'x', shopId: 's', deliveryPaidByClient: true, date: DateTime(2026, 12, 18), quantity: 1, buyPrice: 1, sellPrice: 2, articleName: 'زول');
      expect([mixed['livraison_payee_par'], mixed['frais_payes_par']], ['client', 'boutique'], reason: 'un payeur par montant');
      final read = OrderSale.fromPayload(mixed);
      expect([read.deliveryPaidByClient, read.costPaidByClient], [true, false]);
      final fromServer = OrderSale.fromJson({'id': 'a', 'livraison_payee_par': 'boutique', 'frais_payes_par': 'client', 'date_operation': '2026-12-18', 'quantite': 1, 'prix_achat': 1, 'prix_vente': 2});
      expect([fromServer.deliveryPaidByClient, fromServer.costPaidByClient], [false, true]);
      final legacy = OrderSale.fromJson({'id': 'a', 'date_operation': '2026-12-18', 'quantite': 1, 'prix_achat': 1, 'prix_vente': 2});
      expect([legacy.deliveryPaidByClient, legacy.costPaidByClient], [false, false], reason: 'ancienne donnée : à la charge de la boutique');
      expect(OrderSale.fromPayload(p).orderKey, 'cmd');
      expect(OrderSale.fromJson({'id': 'a', 'commande_id': 'cmd', 'date_operation': '2026-12-18', 'quantite': 1, 'prix_achat': 1, 'prix_vente': 2}).orderId, 'cmd');
    });

    test('lien WhatsApp : indicatif ajouté à un numéro local, numéro complet respecté', () {
      expect(whatsappUri('22 45 10 03', 'م').toString(), startsWith('https://wa.me/22222451003?text='));
      expect(whatsappUri('+222 22451003', 'م').toString(), startsWith('https://wa.me/22222451003?text='));
      expect(whatsappUri('0022222451003', 'م').toString(), startsWith('https://wa.me/22222451003?text='));
      expect(whatsappUri(null, 'م').toString(), startsWith('https://wa.me/?text='));
    });
  });

  group('périodes', () {
    final now = DateTime(2026, 12, 17, 23, 30);

    test('aujourd\'hui, ce mois, tout', () {
      expect(OrderPeriod.today().contains(DateTime(2026, 12, 17), now: now), isTrue);
      expect(OrderPeriod.today().contains(DateTime(2026, 12, 16), now: now), isFalse);
      expect(OrderPeriod.month().contains(DateTime(2026, 12, 1), now: now), isTrue);
      expect(OrderPeriod.month().contains(DateTime(2026, 11, 30), now: now), isFalse);
      expect(OrderPeriod.all.contains(DateTime(2020), now: now), isTrue);
    });

    test('période choisie : bornes incluses', () {
      final period = OrderPeriod.custom(DateTime(2026, 12, 10), DateTime(2026, 12, 15));
      expect(period.contains(DateTime(2026, 12, 10)), isTrue);
      expect(period.contains(DateTime(2026, 12, 15)), isTrue);
      expect(period.contains(DateTime(2026, 12, 16)), isFalse);
    });
  });

  group('charge utile et fusion hors ligne', () {
    Map<String, dynamic> payload(String id, {double quantity = 2, String? clientName = 'أم خالد'}) =>
        orderSalePayload(id: id, shopId: 'shop-1', date: DateTime(2026, 12, 17), quantity: quantity, buyPrice: 100, sellPrice: 150, articleName: ' زول ', clientName: clientName);

    test('les champs vides ne sont pas envoyés, les noms sont nettoyés', () {
      final p = payload('x', clientName: '   ');
      expect(p.containsKey('client'), isFalse);
      expect(p.containsKey('type_cout_id'), isFalse);
      expect(p['article'], {'nom': 'زول'});
      expect(p['date_operation'], '2026-12-17');
    });

    test('création, modification puis suppression en attente', () {
      final server = [excelRows[0], excelRows[1]];
      expect(mergePendingSales(server, [(delete: false, payload: payload('nouvelle'))]).map((s) => s.id), ['nouvelle', '1', '2']);

      final modified = mergePendingSales(server, [(delete: false, payload: payload('1', quantity: 9))]);
      expect(modified, hasLength(2));
      expect(modified.singleWhere((s) => s.id == '1').quantity, 9);
      expect(modified.singleWhere((s) => s.id == '1').pending, isTrue);

      expect(mergePendingSales(server, [(delete: false, payload: payload('n')), (delete: true, payload: {'id': 'n'}), (delete: true, payload: {'id': '2'})]).map((s) => s.id), ['1']);
    });
  });

  group('contrôleur sans réseau', () {
    late AppDatabase db;
    late _Shop shop;
    late _OfflineSync sync;
    late _Controller controller;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      shop = _Shop(client, db);
      sync = _OfflineSync(client, db, shop);
      controller = _Controller(client, db, shop, sync);
    });
    tearDown(() => db.close());

    test('une vente saisie est visible tout de suite, et après un redémarrage', () async {
      await controller.save(orderSalePayload(id: 'v1', shopId: 'shop-1', date: DateTime.now(), quantity: 3, buyPrice: 100, sellPrice: 160, articleName: 'زول', clientName: 'عائشة', clientPhone: '36 00 00 55'));
      expect(controller.sales.single.profit, 180);
      expect(controller.sales.single.pending, isTrue);
      expect((await db.pendingItems('shop-1')).single.kind, OutboxKind.orderSale);

      final restarted = _Controller(client, db, shop, sync);
      await restarted.load();
      expect(restarted.sales.single.id, 'v1');
    });

    test('la nouvelle cliente est proposée sans attendre la synchronisation, une seule fois', () async {
      for (final id in ['v1', 'v2']) {
        await controller.save(orderSalePayload(id: id, shopId: 'shop-1', date: DateTime.now(), quantity: 1, buyPrice: 1, sellPrice: 2, articleName: 'زول', clientName: 'عائشة', clientPhone: id == 'v1' ? '36 00 00 55' : '36000055'));
      }
      expect((await controller.loadCustomers()).map((c) => c.telephone), ['36 00 00 55']);
    });

    test('un produit saisi hors ligne est proposé avec ses prix pour la ligne suivante', () async {
      await controller.save(orderSalePayload(id: 'v1', shopId: 'shop-1', date: DateTime.now(), quantity: 1, buyPrice: 1700, sellPrice: 2500, articleName: 'زول'));
      expect(controller.articles.single, {'nom_fr': 'زول', 'prix_achat': 1700.0, 'prix_vente': 2500.0});
    });

    test('les données du serveur restent lisibles une fois le réseau coupé', () async {
      controller.remote = {
        'operations': [
          {'id': 's1', 'date_operation': '2026-12-16', 'quantite': 1, 'prix_achat': 2000, 'prix_vente': 4000, 'livraison': 1500, 'cout': 0, 'article_nom_ar': 'فيلة'},
        ],
        'depenses': [
          {'id': 'd1', 'montant': 300, 'date_depense': '2026-12-16', 'categorie_id': 'c1'},
        ],
      };
      await controller.load();
      final offline = _Controller(client, db, shop, sync);
      await offline.load();
      offline.period.value = OrderPeriod.all;
      expect(offline.summary.salesProfit, 500);
      expect(offline.summary.netProfit, 200);
    });

    test('une dépense en attente compte dans le bilan et peut être retirée', () async {
      await controller.addExpense(amount: 450, categoryId: 'glace', date: DateTime.now());
      expect(controller.expenses.single.pending, isTrue);
      expect(controller.summary.totalExpenses, 450);
      await controller.deleteExpense(controller.expenses.single);
      expect(controller.expenses, isEmpty);
      expect(await db.pendingItems('shop-1'), isEmpty);
    });
  });

  group('écrans', () {
    late AppDatabase db;
    late _ScreenController controller;

    setUp(() {
      Get.testMode = true;
      db = AppDatabase(NativeDatabase.memory());
      final shop = Get.put<ShopController>(_Shop(client, db));
      controller = _ScreenController(client, db, shop, _OfflineSync(client, db, shop));
    });
    tearDown(() async {
      Get.reset();
      await db.close();
    });

    Future<void> show(WidgetTester tester, Widget home, {String locale = 'ar'}) async {
      tester.view.physicalSize = const Size(360 * 3, 800 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        locale: Locale(locale),
        supportedLocales: const [Locale('ar'), Locale('fr')],
        localizationsDelegates: const [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        home: home,
      ));
      await tester.pumpAndSettle();
    }

    String text(WidgetTester tester, String key) => tester.widget<TextFormField>(find.byKey(Key(key))).controller!.text;

    testWidgets('saisie : le bénéfice se calcule en direct et la ligne part complète', (tester) async {
      await show(tester, OrderSaleFormPage(controller: controller));
      await tester.enterText(find.byKey(const Key('os-client-name')), 'يعلي');
      await tester.enterText(find.byKey(const Key('os-client-phone')), '36 30 52 89');
      await tester.enterText(find.byKey(const Key('os-article')), 'فيلة');
      await tester.enterText(find.byKey(const Key('os-quantity')), '1');
      await tester.enterText(find.byKey(const Key('os-buy')), '2000');
      await tester.enterText(find.byKey(const Key('os-sell')), '4000');
      await tester.enterText(find.byKey(const Key('os-delivery')), '1500');
      await tester.pump();
      // Par défaut la cliente paie la livraison : elle ne réduit pas le bénéfice.
      expect(find.descendant(of: find.byKey(const Key('os-profit')), matching: find.text('2,000 MRU')), findsOneWidget);
      expect(find.byKey(const Key('os-paid-by-hint')), findsOneWidget);
      // Payée par nous, elle se déduit.
      await tester.ensureVisible(find.byKey(const Key('os-paid-by-delivery')));
      await tester.tap(find.descendant(of: find.byKey(const Key('os-paid-by-delivery')), matching: find.text('نحن')));
      await tester.pump();
      expect(find.descendant(of: find.byKey(const Key('os-profit')), matching: find.text('500 MRU')), findsOneWidget);
      // Les frais ont leur propre payeur : payés par le client, ils ne changent rien ; payés par nous, ils se déduisent.
      await tester.enterText(find.byKey(const Key('os-cost')), '300');
      await tester.pump();
      expect(find.descendant(of: find.byKey(const Key('os-profit')), matching: find.text('500 MRU')), findsOneWidget);
      await tester.tap(find.descendant(of: find.byKey(const Key('os-paid-by-cost')), matching: find.text('نحن')));
      await tester.pump();
      expect(find.descendant(of: find.byKey(const Key('os-profit')), matching: find.text('200 MRU')), findsOneWidget);

      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      final sent = controller.saved.single;
      expect(sent['livraison_payee_par'], 'boutique');
      expect(sent['client'], {'nom': 'يعلي', 'telephone': '36 30 52 89'});
      expect(sent['article'], {'nom': 'فيلة'});
      expect(sent['livraison'], 1500);
      expect(sent['cout'], 300);
      expect(sent['frais_payes_par'], 'boutique', reason: 'les frais ont été mis à notre charge');
    });

    testWidgets('saisie : une commande de plusieurs types part en une ligne par type, avec la livraison une seule fois', (tester) async {
      SharedPreferences.setMockInitialValues({});
      Get.put(ThermalPrinterService(await SharedPreferences.getInstance()));
      controller.articles.add({'id': 'a1', 'nom_ar': 'كبارو', 'prix_achat': 2000, 'prix_vente': 2500});
      // Comme dans l'application : le formulaire s'ouvre au-dessus de la liste des ventes.
      await show(tester, Builder(builder: (context) => Scaffold(body: TextButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => OrderSaleFormPage(controller: controller))), child: const Text('ouvrir')))));
      await tester.tap(find.text('ouvrir'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('os-client-name')), 'أم خالد');
      await tester.enterText(find.byKey(const Key('os-client-phone')), '22 45 10 03');
      await tester.enterText(find.byKey(const Key('os-article')), 'سق صغير');
      await tester.enterText(find.byKey(const Key('os-quantity')), '5');
      await tester.enterText(find.byKey(const Key('os-buy')), '2000');
      await tester.enterText(find.byKey(const Key('os-sell')), '3000');

      await tester.ensureVisible(find.byKey(const Key('os-add-line')));
      await tester.tap(find.byKey(const Key('os-add-line')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'كبارو').last);
      await tester.pumpAndSettle();
      expect(text(tester, 'os-buy-1'), '2000', reason: 'les prix du produit sont proposés sur chaque ligne');
      await tester.enterText(find.byKey(const Key('os-quantity-1')), '4');
      await tester.enterText(find.byKey(const Key('os-delivery')), '1500');
      await tester.pump();

      // Totaux de la commande, livraison payée par la cliente (défaut) : (5×3000 + 4×2500) − (5×2000 + 4×2000) = 7000
      expect(find.descendant(of: find.byKey(const Key('os-profit')), matching: find.text('7,000 MRU')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('os-line-total-sell-1')), matching: find.text('10,000 MRU')), findsOneWidget);

      // Changer la quantité d'une ligne recalcule les totaux.
      await tester.enterText(find.byKey(const Key('os-quantity-1')), '6');
      await tester.pump();
      expect(find.descendant(of: find.byKey(const Key('os-profit')), matching: find.text('8,000 MRU')), findsOneWidget);

      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(controller.saved, hasLength(2));
      final [first, second] = controller.saved;
      expect(first['commande_id'], isNotNull);
      expect(second['commande_id'], first['commande_id']);
      expect(first['id'], isNot(second['id']));
      expect(first['livraison'], 1500);
      expect([first['livraison_payee_par'], first['frais_payes_par'], second['livraison_payee_par']], ['client', 'client', 'client']);
      expect(second['livraison'], 0, reason: 'la livraison de la commande n\'est comptée qu\'une fois');
      expect([first['article'], second['article']], [{'nom': 'سق صغير'}, {'id': 'a1', 'nom': 'كبارو'}]);
      expect(second['client'], first['client']);
      expect(find.text('وصل'), findsOneWidget, reason: 'le reçu est proposé, pas imposé');
      await tester.tap(find.text('وصل'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('os-receipt-total')), findsOneWidget);
      // 6 × 2 500 + 5 × 3 000 = 30 000, plus la livraison de 1 500 payée par la cliente.
      expect(tester.widget<Text>(find.byKey(const Key('os-receipt-total'))).data, '31,500 MRU');
    });

    testWidgets('saisie : une ligne ajoutée puis laissée vide est ignorée, une ligne se retire', (tester) async {
      await show(tester, OrderSaleFormPage(controller: controller));
      await tester.enterText(find.byKey(const Key('os-article')), 'زول');
      await tester.enterText(find.byKey(const Key('os-quantity')), '2');
      await tester.enterText(find.byKey(const Key('os-buy')), '1700');
      await tester.enterText(find.byKey(const Key('os-sell')), '2500');
      await tester.ensureVisible(find.byKey(const Key('os-add-line')));
      await tester.tap(find.byKey(const Key('os-add-line')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(controller.saved, hasLength(1));
    });

    testWidgets('saisie : une ligne ajoutée se retire', (tester) async {
      await show(tester, OrderSaleFormPage(controller: controller));
      await tester.ensureVisible(find.byKey(const Key('os-add-line')));
      await tester.tap(find.byKey(const Key('os-add-line')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('os-remove-line-1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('os-article-1')), findsNothing);
    });

    testWidgets('modification : toute la commande s\'ouvre ; une ligne retirée est supprimée', (tester) async {
      final order = [
        OrderSale(id: 'l1', orderId: 'cmd', date: DateTime(2026, 12, 18), quantity: 5, buyPrice: 2000, sellPrice: 3000, delivery: 1500, articleNameAr: 'سق صغير'),
        OrderSale(id: 'l2', orderId: 'cmd', date: DateTime(2026, 12, 18), quantity: 4, buyPrice: 2000, sellPrice: 2500, articleNameAr: 'كبارو'),
      ];
      controller.sales.assignAll(order);
      await show(tester, OrderSaleFormPage(controller: controller, sale: order[1]));
      expect(text(tester, 'os-article'), 'سق صغير');
      expect(text(tester, 'os-article-1'), 'كبارو');
      expect(text(tester, 'os-delivery'), '1500');

      await tester.tap(find.byKey(const Key('os-remove-line-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(controller.saved.single['id'], 'l1');
      expect(controller.saved.single['commande_id'], 'cmd');
      expect(controller.deleted, ['l2']);
    });

    testWidgets('liste : une commande de trois types est une seule carte, avec son total et son reçu', (tester) async {
      SharedPreferences.setMockInitialValues({});
      Get.put(ThermalPrinterService(await SharedPreferences.getInstance()));
      controller.sales.assignAll([
        OrderSale(id: 'l1', orderId: 'cmd', date: DateTime(2026, 12, 18), quantity: 5, buyPrice: 2000, sellPrice: 3000, delivery: 1500, clientNameAr: 'أم خالد', articleNameAr: 'سق صغير'),
        OrderSale(id: 'l2', orderId: 'cmd', date: DateTime(2026, 12, 18), quantity: 4, buyPrice: 2000, sellPrice: 2500, clientNameAr: 'أم خالد', articleNameAr: 'كبارو'),
        OrderSale(id: 'l3', orderId: 'cmd', date: DateTime(2026, 12, 18), quantity: 2, buyPrice: 1700, sellPrice: 2500, clientNameAr: 'أم خالد', articleNameAr: 'زول'),
      ]);
      await show(tester, OrderSalesPage(controller: controller));
      expect(find.byType(Card), findsOneWidget);
      expect(find.text('30,000 MRU'), findsOneWidget);
      expect(find.text('+7,100 MRU'), findsOneWidget);
      for (final name in ['سق صغير', 'كبارو', 'زول']) {
        expect(find.textContaining(name), findsOneWidget);
      }

      await tester.tap(find.byKey(const Key('os-card-receipt')));
      await tester.pumpAndSettle();
      expect(find.textContaining('×'), findsNWidgets(4), reason: 'trois produits et la livraison');
      expect(find.textContaining('مجاني'), findsOneWidget, reason: 'livraison payée par la boutique : offerte');
      expect(tester.widget<Text>(find.byKey(const Key('os-receipt-total'))).data, '30,000 MRU');
      expect(find.text('2,000 MRU'), findsNothing, reason: 'jamais de prix d\'achat sur le reçu');
      expect(find.byIcon(Icons.chat), findsOneWidget, reason: 'envoi par WhatsApp');
      expect(find.byIcon(Icons.print_outlined), findsOneWidget, reason: 'impression');
      expect(tester.takeException(), isNull);
    });

    testWidgets('saisie : rien ne part sans produit, quantité ni prix', (tester) async {
      await show(tester, OrderSaleFormPage(controller: controller));
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(controller.saved, isEmpty);
    });

    testWidgets('saisie : une cliente connue et un produit connu se choisissent en un toucher', (tester) async {
      controller.customers = [const LocalCustomer(id: 'c1', boutiqueId: 'shop-1', nomAr: 'أم خالد', telephone: '22 45 10 03', solde: 0)];
      controller.articles.add({'id': 'a1', 'nom_ar': 'كبارو', 'prix_achat': 2000, 'prix_vente': 2500});
      await show(tester, OrderSaleFormPage(controller: controller));

      await tester.tap(find.text('أم خالد · \u206622 45 10 03\u2069'));
      await tester.pumpAndSettle();
      expect(text(tester, 'os-client-phone'), '22 45 10 03');

      await tester.tap(find.widgetWithText(ChoiceChip, 'كبارو'));
      await tester.pumpAndSettle();
      expect(text(tester, 'os-buy'), '2000');
      expect(text(tester, 'os-sell'), '2500');

      await tester.enterText(find.byKey(const Key('os-quantity')), '4');
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(controller.saved.single['client'], {'id': 'c1', 'nom': 'أم خالد', 'telephone': '22 45 10 03'});
      expect(controller.saved.single['article'], {'id': 'a1', 'nom': 'كبارو'});
    });

    testWidgets('saisie : « enregistrer + autre » garde la cliente et vide la ligne', (tester) async {
      await show(tester, OrderSaleFormPage(controller: controller));
      await tester.enterText(find.byKey(const Key('os-client-name')), 'أم خالد');
      await tester.enterText(find.byKey(const Key('os-article')), 'زول');
      await tester.enterText(find.byKey(const Key('os-quantity')), '٢');
      await tester.enterText(find.byKey(const Key('os-buy')), '1700');
      await tester.enterText(find.byKey(const Key('os-sell')), '2500');
      await tester.tap(find.text('حفظ وإضافة أخرى'));
      await tester.pumpAndSettle();

      expect(controller.saved.single['quantite'], 2, reason: 'les chiffres arabes sont acceptés');
      expect(text(tester, 'os-client-name'), 'أم خالد');
      expect(text(tester, 'os-article'), isEmpty);
      expect(text(tester, 'os-quantity'), isEmpty);
      expect(text(tester, 'os-sell'), isEmpty);
    });

    testWidgets('modification : la ligne est préremplie et garde son identifiant', (tester) async {
      await show(tester, OrderSaleFormPage(controller: controller, sale: excelRows[3]));
      expect(text(tester, 'os-delivery'), '1500');
      await tester.enterText(find.byKey(const Key('os-sell')), '4500');
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(controller.saved.single['id'], '4');
      expect(controller.saved.single['prix_vente'], 4500);
      expect(controller.saved.single['date_operation'], '2026-12-16');
    });

    for (final locale in ['ar', 'fr']) {
      testWidgets('bilan ($locale) : les chiffres de la feuille « الملخص », sans débordement', (tester) async {
        controller.sales.assignAll(excelRows);
        controller.expenseCategories.add({'id': 'glace', 'nom_ar': 'الثلج', 'nom_fr': 'Glace'});
        controller.expenses.add(OrderExpense(id: 'e1', amount: 1100, date: DateTime(2026, 12, 15), categoryId: 'glace'));
        await show(tester, Scaffold(body: OrderSummaryPage(controller: controller)), locale: locale);
        void expectLine(String key, String value) => expect(find.descendant(of: find.byKey(Key(key)), matching: find.text(value)), findsOneWidget, reason: key);
        expectLine('os-sum-quantity', '12');
        expectLine('os-sum-buy', '23,400 MRU');
        expectLine('os-sum-sell', '34,000 MRU');
        expectLine('os-sum-delivery', '1,500 MRU');
        expectLine('os-sum-costs', '0 MRU');
        expectLine('os-sum-profit', '9,100 MRU');
        await tester.scrollUntilVisible(find.byKey(const Key('os-sum-net')), 200, scrollable: find.byType(Scrollable).last);
        expect(tester.widget<Text>(find.byKey(const Key('os-sum-net'))).data, '8,000 MRU');
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('bilan : la livraison payée par les clientes est à part et ne réduit pas le bénéfice', (tester) async {
      controller.sales.assignAll([
        OrderSale(id: 'a', date: DateTime(2026, 12, 18), quantity: 1, buyPrice: 2000, sellPrice: 4000, delivery: 1500, deliveryPaidByClient: true, articleNameAr: 'فيلة'),
        OrderSale(id: 'b', date: DateTime(2026, 12, 18), quantity: 1, buyPrice: 1000, sellPrice: 3000, delivery: 500, articleNameAr: 'زول'),
      ]);
      await show(tester, Scaffold(body: OrderSummaryPage(controller: controller)));
      expect(find.descendant(of: find.byKey(const Key('os-sum-client-fees')), matching: find.text('1,500 MRU')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('os-sum-delivery')), matching: find.text('500 MRU')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('os-sum-profit')), matching: find.text('3,500 MRU')), findsOneWidget, reason: '(4 000 − 2 000) + (3 000 − 1 000 − 500)');
    });

    testWidgets('modification : le payeur enregistré est celui qui s\'affiche', (tester) async {
      await show(tester, OrderSaleFormPage(controller: controller, sale: excelRows[3]));
      expect(tester.widget<SegmentedButton<bool>>(find.byKey(const Key('os-paid-by-delivery'))).selected, {false}, reason: 'ancienne vente : à la charge de la boutique');
    });

    testWidgets('modification : une commande dont la cliente paie les frais l\'affiche', (tester) async {
      await show(tester, OrderSaleFormPage(controller: controller, sale: OrderSale(id: 'z', date: DateTime(2026, 12, 18), quantity: 1, buyPrice: 1, sellPrice: 2, deliveryPaidByClient: true, delivery: 100, cost: 50, articleNameAr: 'زول')));
      expect(tester.widget<SegmentedButton<bool>>(find.byKey(const Key('os-paid-by-delivery'))).selected, {true});
      expect(tester.widget<SegmentedButton<bool>>(find.byKey(const Key('os-paid-by-cost'))).selected, {false}, reason: 'un payeur par montant');
    });

    testWidgets('ventes : liste puis tableau aux douze colonnes de la feuille', (tester) async {
      controller.sales.assignAll(excelRows);
      await show(tester, OrderSalesPage(controller: controller));
      expect(find.text('+5,000 MRU'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const Key('os-view-toggle')));
      await tester.pumpAndSettle();
      final table = tester.widget<DataTable>(find.byType(DataTable));
      expect(table.columns.map((c) => (c.label as Text).data), [
        'اسم الزبون', 'رقم الزبون', 'النوع', 'الكمية', 'سعر الشراء', 'سعر البيع', 'إجمالي الشراء', 'إجمالي البيع', 'التوصيل', 'التكاليف', 'نوع التكلفة', 'الربح الصافي',
      ]);
      expect(table.rows, hasLength(4));
      expect(tester.takeException(), isNull);
    });

    testWidgets('ventes : recherche par cliente', (tester) async {
      controller.sales.assignAll(excelRows);
      await show(tester, OrderSalesPage(controller: controller));
      await tester.enterText(find.byType(TextField), 'يعلي');
      await tester.pumpAndSettle();
      expect(find.byType(Card), findsOneWidget);
    });
  });
}
