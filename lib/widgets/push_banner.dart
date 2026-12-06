import 'package:flutter/material.dart';
import '../config/gh_config.dart';
import '../services/notification_service.dart';
import '../services/web_notification_service.dart';
import '../theme.dart';
import 'status_card.dart';

/// Invita ad attivare le notifiche ad app chiusa finché questo browser non è
/// sottoscritto: il permesso va chiesto da un tocco (iPhone e Chrome bloccano
/// la richiesta automatica al login) e può essere già concesso da un'altra app
/// sulla stessa origine `rdagmr98.github.io` senza alcuna sottoscrizione qui.
class PushBanner extends StatefulWidget {
  const PushBanner({super.key, required this.userId});
  final String userId;

  @override
  State<PushBanner> createState() => _PushBannerState();
}

class _PushBannerState extends State<PushBanner> {
  bool _hidden = false;
  bool _busy = false;

  Future<void> _enable() async {
    setState(() => _busy = true);
    await NotificationService().registerPushSubscription(widget.userId);
    if (!mounted) return;
    setState(() => _busy = false);
    final err = WebNotificationService.lastError;
    if (WebNotificationService.pushActive.value == true || err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(err == null
            ? 'Notifiche attivate'
            : 'Notifiche non attivate: $err'),
      ));
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: WebNotificationService.pushActive,
        builder: (context, active, _) => _banner(active),
      );

  Widget _banner(bool? active) {
    final permission = WebNotificationService.permission;
    final install = WebNotificationService.needsHomeScreen;
    if (_hidden ||
        active != false ||
        !GhConfig.pushEnabled ||
        (permission == 'unsupported' && !install)) {
      return const SizedBox.shrink();
    }
    final denied = permission == 'denied';
    return NoticeCard(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      icon: denied || install
          ? Icons.notifications_off_outlined
          : Icons.notifications_active_outlined,
      color: kPrimary,
      title: install
          ? 'Notifiche su iPhone'
          : denied
              ? 'Notifiche bloccate'
              : 'Notifiche',
      text: install
          ? "Condividi → Aggiungi alla schermata Home, poi apri l'app da lì"
          : denied
              ? 'Riattivale dalle impostazioni del sito nel browser'
              : permission == 'granted'
                  ? 'Non ancora attive su questo dispositivo'
                  : 'Lezioni e avvisi anche ad app chiusa',
      action: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!denied && !install)
            _busy
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                : TextButton(
                    onPressed: _enable,
                    child:
                        Text(permission == 'granted' ? 'Attiva' : 'Consenti'),
                  ),
          IconButton(
            tooltip: 'Nascondi',
            icon: const Icon(Icons.close, size: 18, color: kTextDim),
            onPressed: () => setState(() => _hidden = true),
          ),
        ],
      ),
    );
  }
}
