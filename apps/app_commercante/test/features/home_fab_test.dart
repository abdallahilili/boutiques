import 'package:app_commercante/core/db/app_database.dart';
import 'package:app_commercante/core/session/shop_controller.dart';
import 'package:app_commercante/core/sync/sync_service.dart';
import 'package:app_commercante/features/catalog/presentation/products_page.dart';
import 'package:app_commercante/features/stock/presentation/stock_page.dart';
import 'package:app_commercante/l10n/app_localizations.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Sans flux drift pour le stock : sa fermeture ne se termine pas dans le temps simulé des tests.
class _Db extends AppDatabase {
  _Db() : super(NativeDatabase.memory());

  @override
  Stream<List<LocalVariant>> watchVariants(String boutiqueId, {String? query, String? categoryId, bool lowStockOnly = false}) => Stream.value(const []);
}

class _FakeConnectivity implements Connectivity {
  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged => const Stream.empty();

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => [ConnectivityResult.wifi];
}

class _TestShop extends ShopController {
  _TestShop(super.client, super.db);

  @override
  String get shopId => 'shop-1';

  @override
  bool can(String permission) {
    active.value; // lecture observable, comme le vrai contrôleur (exigée par Obx)
    return true;
  }

  @override
  bool get readOnly => false;
}

void main() {
  late AppDatabase db;
  setUp(() => db = _Db());
  tearDown(() async {
    Get.reset();
    await db.close();
  });

  testWidgets('accueil : on peut ouvrir une page alors que Produits et Stock ont chacun un bouton flottant', (tester) async {
    Get.testMode = true;
    final client = SupabaseClient('http://localhost:54321', 'cle-publique-de-test', authOptions: const AuthClientOptions(autoRefreshToken: false));
    final shop = _TestShop(client, db);
    Get.put<AppDatabase>(db);
    Get.put<ShopController>(shop);
    Get.put(SyncService(client, db, shop, connectivity: _FakeConnectivity()));

    await tester.pumpWidget(const MaterialApp(
      supportedLocales: [Locale('fr')],
      localizationsDelegates: [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      // Comme la coque de l'accueil : les onglets restent tous montés.
      home: IndexedStack(children: [ProductsPage(), StockPage()]),
    ));
    await tester.pumpAndSettle();

    Navigator.of(tester.element(find.byType(IndexedStack))).push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Démonte la page et laisse s'écouler les minuteurs de fermeture des flux.
    await tester.pumpWidget(const SizedBox());
    await Get.delete<SyncService>(force: true); // service : suppression forcée ; onClose arrête le minuteur périodique
    await tester.pump(const Duration(seconds: 1));
  });
}
