import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/routing/app_pages.dart';
import '../../core/session/shop_controller.dart';
import '../../core/types/database_types.dart';
import '../../l10n/app_localizations.dart';

/// Cloche de la barre du haut : nombre de notifications non lues (commandes, demandes, annonces
/// de l'administration), mis à jour en direct.
class NotificationBell extends StatefulWidget {
  const NotificationBell({super.key, this.live = true});

  /// Écoute en temps réel et interrogation périodique (désactivées dans les tests).
  final bool live;

  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell> {
  final _client = Get.find<SupabaseClient>();
  final _userId = Get.find<ShopController>().userId;
  RealtimeChannel? _channel;
  Timer? _poll;
  int _unread = 0;

  @override
  void initState() {
    super.initState();
    _refresh();
    if (!widget.live) return;
    _channel = _client
        .channel('notifications-$_userId')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: Tables.notifications,
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'utilisateur_id', value: _userId),
          callback: (_) => _refresh(),
        )
        .subscribe();
    // Repli si le temps réel est coupé.
    _poll = Timer.periodic(const Duration(seconds: 60), (_) => _refresh());
  }

  @override
  void dispose() {
    _poll?.cancel();
    if (_channel != null) _client.removeChannel(_channel!);
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final count = await _client.from(Tables.notifications).count().eq('utilisateur_id', _userId).isFilter('lu_le', null);
      if (mounted) setState(() => _unread = count);
    } catch (_) {
      // Hors ligne : on garde le dernier nombre connu.
    }
  }

  Future<void> _open() async {
    await Get.toNamed<void>(Routes.notifications);
    await _refresh();
  }

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: AppLocalizations.of(context).menuNotifications,
        onPressed: _open,
        icon: Badge.count(count: _unread, isLabelVisible: _unread > 0, child: const Icon(Icons.notifications_outlined)),
      );
}
