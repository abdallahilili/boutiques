import 'package:flutter/material.dart';

import '../../core/util/format.dart';
import '../../l10n/app_localizations.dart';
import '../reports/domain/report_models.dart';

/// Grande carte du chiffre d'affaires, avec le choix de la période.
class RevenueCard extends StatelessWidget {
  const RevenueCard({super.key, required this.period, required this.amount, required this.salesCount, required this.loading, required this.failed, required this.onSelect, required this.onRetry, required this.hidden, required this.onToggleHidden});

  final ReportPeriod period;

  /// Montant déjà mis en forme ; null tant qu'il n'est pas connu.
  final String? amount;
  final int? salesCount;
  final bool loading;
  final bool failed;
  final ValueChanged<ReportPeriodKind> onSelect;
  final VoidCallback onRetry;
  final bool hidden;
  final VoidCallback onToggleHidden;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final locale = Localizations.localeOf(context);
    final dates = period.start == period.end ? formatDate(period.start, locale) : '${formatDate(period.start, locale)} – ${formatDate(period.end, locale)}';
    final labels = {
      ReportPeriodKind.today: l10n.periodToday,
      ReportPeriodKind.week: l10n.periodWeek,
      ReportPeriodKind.month: l10n.periodMonth,
      ReportPeriodKind.custom: l10n.periodCustom,
    };

    return Card(
      elevation: 3,
      color: scheme.primary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.payments_outlined, color: scheme.onPrimary),
            const SizedBox(width: 8),
            Expanded(child: Text(l10n.revenue, style: theme.textTheme.titleSmall?.copyWith(color: scheme.onPrimary))),
            IconButton(
              tooltip: hidden ? l10n.showAmount : l10n.hideAmount,
              visualDensity: VisualDensity.compact,
              onPressed: onToggleHidden,
              icon: AnimatedSwitcher(
                duration: _animation,
                transitionBuilder: (child, animation) => RotationTransition(turns: Tween(begin: 0.75, end: 1.0).animate(animation), child: ScaleTransition(scale: animation, child: child)),
                child: Icon(hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined, key: ValueKey(hidden), color: scheme.onPrimary),
              ),
            ),
          ]),
          SizedBox(
            height: 36,
            // Le montant et les points se remplacent en fondu, en glissant vers le haut.
            child: AnimatedSwitcher(
              duration: _animation,
              transitionBuilder: (child, animation) => FadeTransition(opacity: animation, child: SlideTransition(position: Tween(begin: const Offset(0, 0.5), end: Offset.zero).animate(animation), child: child)),
              layoutBuilder: (current, previous) => Stack(alignment: AlignmentDirectional.centerStart, children: [...previous, ?current]),
              child: _amount(context, l10n),
            ),
          ),
          Wrap(spacing: 12, children: [
            Text(dates, textDirection: TextDirection.ltr, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onPrimary)),
            if (salesCount != null) Text('${l10n.salesCount} : $salesCount', style: theme.textTheme.bodySmall?.copyWith(color: scheme.onPrimary)),
          ]),
          const SizedBox(height: 10),
          // Les quatre choix tiennent sur une ligne : ils rétrécissent ensemble sur un écran étroit.
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Row(spacing: 6, children: [
            for (final entry in labels.entries)
              ChoiceChip(
                label: Text(entry.value),
                selected: period.kind == entry.key,
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
                labelPadding: const EdgeInsets.symmetric(horizontal: 2),
                color: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? scheme.onPrimary : scheme.primary),
                labelStyle: theme.textTheme.labelSmall?.copyWith(letterSpacing: 0, color: period.kind == entry.key ? scheme.primary : scheme.onPrimary),
                side: BorderSide(color: scheme.onPrimary.withValues(alpha: 0.6)),
                shape: const StadiumBorder(),
                onSelected: (_) => onSelect(entry.key),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  static const _animation = Duration(milliseconds: 280);

  Widget _amount(BuildContext context, AppLocalizations l10n) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onPrimary;
    final style = theme.textTheme.headlineSmall?.copyWith(color: color, fontWeight: FontWeight.bold);
    if (failed) return TextButton.icon(key: const ValueKey('erreur'), onPressed: onRetry, style: TextButton.styleFrom(foregroundColor: color), icon: const Icon(Icons.refresh), label: Text(l10n.networkError));
    if (hidden) return Text('••••••', key: const ValueKey('masque'), textDirection: TextDirection.ltr, style: style?.copyWith(letterSpacing: 4));
    if (loading || amount == null) return SizedBox(key: const ValueKey('chargement'), width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: color));
    // Un très grand montant rétrécit au lieu de sortir de la carte.
    return FittedBox(key: const ValueKey('montant'), fit: BoxFit.scaleDown, child: Text(amount!, textDirection: TextDirection.ltr, style: style));
  }
}

/// Carte d'un indicateur : pastille d'icône, grand chiffre et titre.
/// [centered] pour les rangées étroites de trois cartes.
class StatCard extends StatelessWidget {
  const StatCard({super.key, required this.label, required this.value, required this.icon, this.color, this.onTap, this.centered = false});

  final String label;
  final String value;
  final IconData icon;
  final Color? color;
  final VoidCallback? onTap;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = color ?? scheme.primary;
    final align = centered ? TextAlign.center : TextAlign.start;
    return Card(
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: scheme.outlineVariant)),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: centered ? 8 : 14, vertical: 14),
          child: Column(crossAxisAlignment: centered ? CrossAxisAlignment.center : CrossAxisAlignment.start, children: [
            CircleAvatar(radius: 18, backgroundColor: accent.withValues(alpha: 0.14), child: Icon(icon, size: 20, color: accent)),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: centered ? Alignment.center : AlignmentDirectional.centerStart,
                child: Text(value, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
              ),
            ),
            const SizedBox(height: 2),
            Text(label, textAlign: align, style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant)),
          ]),
        ),
      ),
    );
  }
}
