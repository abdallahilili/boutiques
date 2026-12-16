import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/locale/locale_controller.dart';
import '../../core/theme/theme_controller.dart';
import '../../core/widgets/color_picker.dart';
import '../../core/widgets/common.dart';
import '../../l10n/app_localizations.dart';

/// Apparence de l'application sur cet appareil : mode clair / sombre, langue et couleur principale.
/// Les choix ne s'appliquent qu'à l'enregistrement ; quitter la page les abandonne.
class AppearancePage extends StatefulWidget {
  const AppearancePage({super.key});

  @override
  State<AppearancePage> createState() => _AppearancePageState();
}

class _AppearancePageState extends State<AppearancePage> {
  final _theme = Get.find<ThemeController>();
  final _locale = Get.find<LocaleController>();
  late ThemeMode _mode = _theme.mode.value;
  late String _language = _locale.locale.value.languageCode;
  late Color _color = _theme.seed.value;

  Future<void> _save() async {
    await _theme.setMode(_mode);
    if (_color.toARGB32() == ThemeController.defaultSeed.toARGB32()) {
      await _theme.resetSeed();
    } else {
      await _theme.setSeed(_color);
    }
    await _locale.setLocale(Locale(_language));
    // Message dans la langue qui vient d'être choisie.
    showMessage(lookupAppLocalizations(Locale(_language)).saved);
    if (mounted) await Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final title = Theme.of(context).textTheme.titleMedium;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.appearance)),
      bottomNavigationBar: SafeArea(
        child: Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 12), child: FilledButton(onPressed: _save, child: Text(l10n.save))),
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(l10n.themeModeTitle, style: title),
        const SizedBox(height: 8),
        SegmentedButton<ThemeMode>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: ThemeMode.system, icon: const Icon(Icons.brightness_auto_outlined), label: Text(l10n.themeSystem)),
            ButtonSegment(value: ThemeMode.light, icon: const Icon(Icons.light_mode_outlined), label: Text(l10n.themeLight)),
            ButtonSegment(value: ThemeMode.dark, icon: const Icon(Icons.dark_mode_outlined), label: Text(l10n.themeDark)),
          ],
          selected: {_mode},
          onSelectionChanged: (s) => setState(() => _mode = s.first),
        ),
        const SizedBox(height: 24),
        Text(l10n.language, style: title),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: 'ar', label: Text(l10n.arabic)),
            ButtonSegment(value: 'fr', label: Text(l10n.french)),
          ],
          selected: {_language},
          onSelectionChanged: (s) => setState(() => _language = s.first),
        ),
        const SizedBox(height: 24),
        Text(l10n.appColor, style: title),
        const SizedBox(height: 4),
        Text(l10n.appColorHint, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 12),
        ColorPicker(
          color: _color,
          presets: ThemeController.presets,
          onChanged: (c) => setState(() => _color = c),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => setState(() => _color = ThemeController.defaultSeed),
            icon: const Icon(Icons.restart_alt),
            label: Text(l10n.resetColor),
          ),
        ),
      ]),
    );
  }
}
