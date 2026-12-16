import 'package:app_commercante/core/db/app_database.dart';
import 'package:app_commercante/core/locale/locale_controller.dart';
import 'package:app_commercante/core/session/shop_controller.dart';
import 'package:app_commercante/features/home/shop_menu.dart';
import 'package:app_commercante/l10n/app_localizations.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _TestShop extends ShopController {
  _TestShop(super.client, super.db, {required this.canManage});

  final bool canManage;

  @override
  bool can(String permission) => canManage;
}

void main() {
  late AppDatabase db;
  late LocaleController locale;

  setUp(() async {
    Get.testMode = true;
    SharedPreferences.setMockInitialValues({});
    locale = Get.put(LocaleController(await SharedPreferences.getInstance()));
    db = AppDatabase(NativeDatabase.memory());
  });
  tearDown(() async {
    Get.reset();
    await db.close();
  });

  Future<void> openMenu(WidgetTester tester, {required bool canManage}) async {
    final client = SupabaseClient('http://localhost:54321', 'cle-publique-de-test', authOptions: const AuthClientOptions(autoRefreshToken: false));
    Get.put<ShopController>(_TestShop(client, db, canManage: canManage));
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: LocaleController.supported,
      localizationsDelegates: const [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      home: Scaffold(appBar: AppBar(leading: const ShopMenu())),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ShopMenu));
    await tester.pumpAndSettle();
  }

  testWidgets('le logo ouvre le menu : langue et profil de la boutique', (tester) async {
    await openMenu(tester, canManage: true);
    expect(find.text('العربية'), findsOneWidget);
    expect(find.text('ملف المتجر'), findsOneWidget);

    await tester.tap(find.text('Français'));
    await tester.pumpAndSettle();
    expect(locale.locale.value.languageCode, 'fr');
  });

  testWidgets('sans permission, le profil de la boutique n\'est pas proposé', (tester) async {
    await openMenu(tester, canManage: false);
    expect(find.text('Français'), findsOneWidget);
    expect(find.text('ملف المتجر'), findsNothing);
  });
}
