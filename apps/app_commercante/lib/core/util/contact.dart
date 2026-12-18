import 'package:url_launcher/url_launcher.dart';

/// Lien WhatsApp avec un message pré-rempli (vers un numéro, ou la liste des conversations si le numéro manque).
Uri whatsappUri(String? phone, String message) {
  var digits = (phone ?? '').replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.startsWith('00')) digits = digits.substring(2);
  // Un numéro local (8 chiffres) n'est pas joignable sans indicatif : même règle que le serveur (222).
  if (digits.length == 8) digits = '222$digits';
  final text = Uri.encodeComponent(message);
  return digits.length >= 8 ? Uri.parse('https://wa.me/$digits?text=$text') : Uri.parse('https://wa.me/?text=$text');
}

Future<bool> openWhatsapp(String? phone, String message) => launchUrl(whatsappUri(phone, message), mode: LaunchMode.externalApplication);

Future<bool> callPhone(String phone) => launchUrl(Uri(scheme: 'tel', path: phone));

Future<bool> openUrl(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
