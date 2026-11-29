import 'package:flutter/material.dart';
import 'package:corsi/widgets/caae_title.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../providers/auth_provider.dart';
import '../../theme.dart';
import '../../widgets/change_password_dialog.dart';
import '../../widgets/maml_scan_panel.dart';
import '../../widgets/maml_viewer.dart';
import '../../widgets/notification_panel_widget.dart';
import '../../widgets/push_banner.dart';
import 'home_screen.dart';

class InstructorShell extends ConsumerStatefulWidget {
  const InstructorShell({super.key});

  @override
  ConsumerState<InstructorShell> createState() => _InstructorShellState();
}

class _InstructorShellState extends ConsumerState<InstructorShell> {
  void _openNotifications(BuildContext context, String userId) {
    showModalBottomSheet(
      context: context,
      backgroundColor: kSurface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.6,
        maxChildSize: 0.95,
        expand: false,
        builder: (_, __) => NotificationPanelWidget(userId: userId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final user = auth.currentUser;
    final userId = user?.id ?? '';
    final unreadCount = auth.unreadCount;

    return Scaffold(
      backgroundColor: kBg,
      appBar: AppBar(
        backgroundColor: kSurface,
        title: CaaeTitle(Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Istruttore',
                style: TextStyle(color: kAccent, fontSize: 11)),
            Text(user?.fullName ?? '',
                style: const TextStyle(color: kText, fontSize: 15)),
          ],
        )),
        actions: [
          IconButton(
            icon: const Icon(Icons.menu_book_outlined, color: kTextDim),
            tooltip: 'Materiale didattico',
            onPressed: () => context.go('/instructor/materiale'),
          ),
          Stack(
            clipBehavior: Clip.none,
            children: [
              IconButton(
                icon: const Icon(Icons.notifications_outlined, color: kTextDim),
                tooltip: 'Notifiche',
                onPressed: () => _openNotifications(context, userId),
              ),
              if (unreadCount > 0)
                Positioned(
                  top: 6,
                  right: 6,
                  child: Container(
                    width: 16,
                    height: 16,
                    decoration: const BoxDecoration(
                        color: kError, shape: BoxShape.circle),
                    child: Center(
                        child: Text('$unreadCount',
                            style: const TextStyle(
                                color: Colors.white, fontSize: 9))),
                  ),
                ),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.lock_reset, color: kTextDim),
            tooltip: 'Cambia password',
            onPressed: () => showDialog(
              context: context,
              builder: (_) => const ChangePasswordDialog(),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.logout, color: kTextDim),
            onPressed: () async {
              await ref.read(authProvider).signOut();
              if (mounted) context.go('/login');
            },
          ),
        ],
      ),
      // Una sola schermata (currency, oggi, prossime lezioni), come AVES Tecnici.
      floatingActionButton: MamlButton(
        userId: userId,
        name: user?.fullName ?? '',
        fab: true,
        onMissing: () => showMamlScanSheet(
          context,
          userId: userId,
          viewerId: userId,
          name: user?.fullName ?? '',
        ),
        onManage: () => showMamlScanSheet(
          context,
          userId: userId,
          viewerId: userId,
          name: user?.fullName ?? '',
        ),
      ),
      body: Column(
        children: [
          PushBanner(userId: userId),
          Expanded(child: InstructorHomeScreen(userId: userId)),
        ],
      ),
    );
  }
}
