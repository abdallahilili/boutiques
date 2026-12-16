import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/session/shop_controller.dart';
import '../../core/types/database_types.dart';
import '../../core/util/format.dart';
import '../reports/data/reports_service.dart';
import '../reports/domain/report_models.dart';

/// Indicateurs de l'accueil. Les montants sont nuls pour les rôles sans « rapports.financiers ».
class DashboardStats {
  const DashboardStats({
    this.revenueToday,
    this.revenueWeek,
    this.revenueMonth,
    this.unpaid,
    required this.salesToday,
    required this.outOfStock,
    required this.lowStock,
    required this.ordersToProcess,
  });

  final double? revenueToday;
  final double? revenueWeek;
  final double? revenueMonth;
  final double? unpaid;
  final int salesToday;
  final int outOfStock;
  final int lowStock;
  final int ordersToProcess;

  bool get hasFinancials => revenueToday != null;

  factory DashboardStats.fromJson(Map<String, dynamic> json) {
    double? money(String key) => json[key] == null ? null : asDouble(json[key]);
    int count(String key) => asDouble(json[key]).toInt();
    return DashboardStats(
      revenueToday: money('ca_jour'),
      revenueWeek: money('ca_semaine'),
      revenueMonth: money('ca_mois'),
      unpaid: money('impayes'),
      salesToday: count('nb_ventes_jour'),
      outOfStock: count('ruptures'),
      lowStock: count('sous_seuil'),
      ordersToProcess: count('commandes_a_traiter'),
    );
  }
}

class HomeController extends GetxController {
  HomeController(this._client, this._shop);

  final SupabaseClient _client;
  final ShopController _shop;

  final stats = Rxn<DashboardStats>();
  final loading = false.obs;
  final error = Rxn<Object>();

  /// Chiffre d'affaires de la période choisie (même calcul que la page Rapports, avoirs déduits).
  late final _reports = ReportsService(_client);
  final period = ReportPeriod.of(ReportPeriodKind.today, DateTime.now()).obs;
  final revenue = Rxn<ReportSummary>();
  final revenueLoading = false.obs;
  final revenueError = Rxn<Object>();
  int _revenueRequest = 0;

  /// Montant du chiffre d'affaires masqué (à l'abri des regards), mémorisé sur l'appareil.
  static const _hiddenKey = 'ca_masque';
  final amountHidden = false.obs;

  @override
  void onInit() {
    super.onInit();
    SharedPreferences.getInstance().then((prefs) => amountHidden.value = prefs.getBool(_hiddenKey) ?? false);
  }

  Future<void> toggleAmount() async {
    amountHidden.toggle();
    await (await SharedPreferences.getInstance()).setBool(_hiddenKey, amountHidden.value);
  }

  Future<void> selectPeriod(ReportPeriodKind kind, {DateTime? start, DateTime? end}) {
    period.value = ReportPeriod.of(kind, DateTime.now(), customStart: start, customEnd: end);
    revenue.value = null;
    return loadRevenue();
  }

  Future<void> loadRevenue() async {
    // Si la période change pendant le chargement, seule la dernière réponse compte.
    final request = ++_revenueRequest;
    revenueLoading.value = true;
    revenueError.value = null;
    try {
      // « Aujourd'hui », « 7 jours » et « Ce mois » suivent la date du jour (application restée ouverte).
      final current = period.value.kind == ReportPeriodKind.custom ? period.value : ReportPeriod.of(period.value.kind, DateTime.now());
      final summary = await _reports.summary(_shop.shopId, current);
      if (request != _revenueRequest) return;
      period.value = current;
      revenue.value = summary;
    } catch (e) {
      if (request == _revenueRequest) revenueError.value = e;
    } finally {
      if (request == _revenueRequest) revenueLoading.value = false;
    }
  }

  Future<void> load() async {
    if (loading.value || _shop.active.value == null) return;
    loading.value = true;
    error.value = null;
    try {
      final json = await _client.rpc(Rpc.tableauDeBord, params: {'p_boutique_id': _shop.shopId}) as Map<String, dynamic>;
      stats.value = DashboardStats.fromJson(json);
      if (stats.value!.hasFinancials) await loadRevenue();
    } catch (e) {
      error.value = e;
    } finally {
      loading.value = false;
    }
  }
}
