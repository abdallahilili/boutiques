import 'package:app_commercante/app.dart';
import 'package:app_commercante/core/locale/locale_controller.dart';
import 'package:app_commercante/core/routing/app_pages.dart';
import 'package:app_commercante/core/theme/theme_controller.dart';
import 'package:app_commercante/features/auth/data/auth_repository.dart';
import 'package:app_commercante/features/auth/presentation/auth_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SignedOut implements AuthRepository {
  @override
  bool get isSignedIn => false;

  @override
  Future<void> signIn({required String phone, required String pin}) async {}

  @override
  Future<void> signOut() async {}
}

void main() {
  tearDown(Get.reset);

  testWidgets('changer de langue s\'applique sans redémarrer l\'application', (tester) async {
    Get.testMode = true;
    Get.locale = null;
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    Get.put(LocaleController(prefs));
    Get.put(ThemeController(prefs));
    Get.put(AuthController(_SignedOut(), onSignedIn: () {}, onSignedOut: () {}));

    await tester.pumpWidget(const BoutiquesApp(initialRoute: Routes.login));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Français'));
    await tester.pumpAndSettle();
    expect(find.text('Se connecter'), findsOneWidget);
  });
}
