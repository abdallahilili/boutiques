import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/locale/locale_controller.dart';
import '../../core/session/shop_controller.dart';
import '../../core/widgets/shop_logo.dart';
import '../../l10n/app_localizations.dart';
import '../settings/settings_pages.dart';

/// Logo de la boutique dans la barre du haut : menu de la langue et du profil de la boutique.
class ShopMenu extends StatelessWidget {
  const ShopMenu({super.key});

  static const _profile = 'profil';

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final shop = Get.find<ShopController>();
    final locale = Get.find<LocaleController>();
    return PopupMenuButton<String>(
      icon: const ShopLogoAvatar(radius: 18),
      position: PopupMenuPosition.under,
      onSelected: (value) {
        if (value == _profile) {
          Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ShopProfilePage()));
        } else {
          locale.setLocale(Locale(value));
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem<String>(enabled: false, child: Text(l10n.language)),
        for (final (code, label) in [('ar', l10n.arabic), ('fr', l10n.french)])
          CheckedPopupMenuItem<String>(value: code, checked: locale.locale.value.languageCode == code, child: Text(label)),
        // Comme dans les paramètres : le profil n'est proposé qu'à qui peut le modifier.
        if (shop.can('parametres.gerer')) ...[
          const PopupMenuDivider(),
          PopupMenuItem<String>(value: _profile, child: ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.storefront_outlined), title: Text(l10n.shopProfile))),
        ],
      ],
    );
  }
}
