import 'package:app_commercante/core/db/app_database.dart';
import 'package:app_commercante/core/session/shop_controller.dart';
import 'package:app_commercante/features/notifications/notification_bell.dart';
import 'package:app_commercante/l10n/app_localizations.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _TestShop extends ShopController {
  _TestShop(super.client, super.db);

  @override
  String get userId => 'user-1';
}

void main() {
  late AppDatabase db;
  final requests = <Uri>[];

  setUp(() {
    Get.testMode = true;
    requests.clear();
    db = AppDatabase(NativeDatabase.memory());
  });
  tearDown(() async {
    Get.reset();
    await db.close();
  });

  Future<void> show(WidgetTester tester, {required int unread}) async {
    final client = SupabaseClient(
      'http://localhost:54321',
      'cle-publique-de-test',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        requests.add(request.url);
        return http.Response('', 200, headers: {'content-range': '*/$unread'}, request: request);
      }),
    );
    Get.put<SupabaseClient>(client);
    Get.put<ShopController>(_TestShop(client, db));
    await tester.pumpWidget(MaterialApp(
      supportedLocales: const [Locale('fr')],
      localizationsDelegates: const [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      home: Scaffold(appBar: AppBar(actions: const [NotificationBell(live: false)])),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('la cloche affiche le nombre de notifications non lues de l\'utilisatrice', (tester) async {
    await show(tester, unread: 3);
    expect(find.text('3'), findsOneWidget);
    expect(requests.single.queryParameters, containsPair('utilisateur_id', 'eq.user-1'));
    expect(requests.single.queryParameters, containsPair('lu_le', 'is.null'));
  });

  testWidgets('aucune pastille quand tout est lu', (tester) async {
    await show(tester, unread: 0);
    expect(find.text('0'), findsNothing);
    expect(find.byIcon(Icons.notifications_outlined), findsOneWidget);
  });
}
