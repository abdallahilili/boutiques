import 'dart:convert';

import 'package:app_commercante/core/db/app_database.dart';
import 'package:app_commercante/core/session/shop_controller.dart';
import 'package:app_commercante/core/types/database_types.dart';
import 'package:app_commercante/features/home/dashboard_cards.dart';
import 'package:app_commercante/features/home/home_page.dart';
import 'package:app_commercante/l10n/app_localizations.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _TestShop extends ShopController {
  _TestShop(super.client, super.db) {
    active.value = BoutiquesRow(id: 'shop-1', commercanteId: 'c1', slug: 's', codeBoutique: 'X', devise: 'MRU', langueParDefaut: 'fr', fuseauHoraire: 'Africa/Nouakchott', statut: StatutBoutique.values.first, modeGestion: ModeGestionBoutique.pos, parametres: const {}, creeLe: DateTime(2026), modifieLe: DateTime(2026));
  }

  @override
  String get shopId => 'shop-1';

  @override
  bool can(String permission) => active.value != null;
}

void main() {
  late AppDatabase db;
  final periods = <Map<String, dynamic>>[];

  setUp(() {
    Get.testMode = true;
    SharedPreferences.setMockInitialValues({});
    periods.clear();
    db = AppDatabase(NativeDatabase.memory());
  });
  tearDown(() async {
    Get.reset();
    await db.close();
  });

  Future<void> show(WidgetTester tester, {required Locale locale, required bool financials}) async {
    tester.view.physicalSize = const Size(320 * 3, 900 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final client = SupabaseClient(
      'http://localhost:54321',
      'cle-publique-de-test',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        Object body;
        if (request.url.path.endsWith('rapport_synthese')) {
          periods.add(jsonDecode(request.body) as Map<String, dynamic>);
          body = {'chiffre_affaires': 1234567890 + periods.length, 'nb_ventes': 4};
        } else {
          body = {if (financials) ...{'ca_jour': 6200, 'ca_semaine': 6200, 'ca_mois': 6200, 'impayes': 16900}, 'nb_ventes_jour': 1, 'ruptures': 8, 'sous_seuil': 1, 'commandes_a_traiter': 5};
        }
        return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'}, request: request);
      }),
    );
    Get.put<SupabaseClient>(client);
    Get.put<ShopController>(_TestShop(client, db));
    await tester.pumpWidget(MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('ar'), Locale('fr')],
      localizationsDelegates: const [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      home: const Scaffold(body: DashboardTab()),
    ));
    await tester.pumpAndSettle();
  }

  for (final locale in [const Locale('fr'), const Locale('ar')]) {
    testWidgets('accueil (${locale.languageCode}) sur petit écran : une carte de chiffre d\'affaires, trois cartes en ligne, sans débordement', (tester) async {
      await show(tester, locale: locale, financials: true);
      expect(tester.takeException(), isNull);
      expect(find.byType(RevenueCard), findsOneWidget);
      expect(find.text('1,234,567,891 MRU'), findsOneWidget);
      final tops = [for (var i = 0; i < 3; i++) tester.getTopLeft(find.byType(StatCard).at(i)).dy];
      expect(tops.toSet(), hasLength(1), reason: 'les trois premiers indicateurs sont sur la même ligne');
      expect(find.byType(StatCard), findsNWidgets(5));
    });
  }

  testWidgets('choisir « 7 jours » recharge le montant pour cette période', (tester) async {
    await show(tester, locale: const Locale('fr'), financials: true);
    expect(periods.single['p_debut'], periods.single['p_fin']);

    await tester.tap(find.text('7 jours'));
    await tester.pumpAndSettle();
    final week = periods.last;
    expect(DateTime.parse(week['p_fin'] as String).difference(DateTime.parse(week['p_debut'] as String)).inDays, 6);
    expect(find.text('1,234,567,892 MRU'), findsOneWidget);
  });

  testWidgets('l\'œil masque le chiffre d\'affaires et le choix est mémorisé', (tester) async {
    await show(tester, locale: const Locale('fr'), financials: true);

    await tester.tap(find.byIcon(Icons.visibility_outlined));
    await tester.pumpAndSettle();
    expect(find.text('1,234,567,891 MRU'), findsNothing);
    expect(find.text('••••••'), findsOneWidget);
    expect((await SharedPreferences.getInstance()).getBool('ca_masque'), isTrue);

    await tester.tap(find.byIcon(Icons.visibility_off_outlined));
    await tester.pumpAndSettle();
    expect(find.text('1,234,567,891 MRU'), findsOneWidget);
  });

  testWidgets('montant masqué à l\'ouverture précédente : il le reste', (tester) async {
    SharedPreferences.setMockInitialValues({'ca_masque': true});
    await show(tester, locale: const Locale('fr'), financials: true);
    expect(find.text('••••••'), findsOneWidget);
    expect(find.text('1,234,567,891 MRU'), findsNothing);
  });

  testWidgets('sans accès aux finances : ni chiffre d\'affaires ni impayés', (tester) async {
    await show(tester, locale: const Locale('fr'), financials: false);
    expect(find.byType(RevenueCard), findsNothing);
    expect(find.byType(StatCard), findsNWidgets(4));
    expect(periods, isEmpty);
  });
}
