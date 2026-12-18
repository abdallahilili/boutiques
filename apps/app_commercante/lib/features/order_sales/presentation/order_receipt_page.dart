import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/session/shop_controller.dart';
import '../../../core/util/format.dart';
import '../../../l10n/app_localizations.dart';
import '../../pos/presentation/receipt_page.dart' show InvoiceActions;
import '../domain/order_sale.dart';

/// Reçu facultatif d'une commande : à imprimer (A4 ou ticket Bluetooth), à partager en PDF ou à envoyer par WhatsApp.
/// Il ne montre que les produits, quantités et prix de vente.
class OrderReceiptPage extends StatelessWidget {
  const OrderReceiptPage({super.key, required this.group});

  final OrderGroup group;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final shop = Get.find<ShopController>();
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    final active = shop.active.value;
    final settings = active?.parametres is Map ? (active!.parametres as Map).cast<String, dynamic>() : const <String, dynamic>{};
    final invoice = group.receipt(
      shop: {'nom_ar': active?.nomAr, 'nom_fr': active?.nomFr, 'adresse': active?.adresse, 'telephone': active?.telephone, 'pied_page_ar': settings['pied_page_ar'], 'pied_page_fr': settings['pied_page_fr']},
      currency: shop.currency,
      decimals: shop.decimals,
    );
    String money(double v) => formatMoney(v, currency: invoice.currency, decimals: invoice.decimals);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.osReceipt)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (invoice.customerName != null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.person_outline),
            title: Text(invoice.customerName!),
            subtitle: invoice.customerPhone == null ? null : Text(ltrIsolate(invoice.customerPhone!)),
          ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(children: [
              for (final (i, line) in invoice.lines.indexed)
                Padding(
                  key: Key('os-receipt-line-$i'),
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(children: [
                    Expanded(child: Text('${formatQuantity(line.quantity)} × ${localName(line.labelAr, line.labelFr, arabic: arabic)}')),
                    Text(money(line.total), textDirection: TextDirection.ltr),
                  ]),
                ),
              const Divider(),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text(l10n.total, style: const TextStyle(fontWeight: FontWeight.bold)),
                Text(money(invoice.total), key: const Key('os-receipt-total'), textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.bold)),
              ]),
            ]),
          ),
        ),
        const SizedBox(height: 16),
        InvoiceActions(invoice: invoice, customerPhone: invoice.customerPhone),
      ]),
    );
  }
}
