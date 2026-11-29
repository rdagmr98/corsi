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
        title: const CaaeTitle(Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Istruttore',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: kAccent, fontSize: 11)),
            Text('Corsi SMAM',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: kText, fontSize: 15, fontWeight: FontWeight.w600)),
          ],
        )),
        actions: [
          IconButton(
            tooltip: 'Notifiche',
            onPressed: () => _openNotifications(context, userId),
            icon: Badge.count(
              isLabelVisible: unreadCount > 0,
              count: unreadCount,
              backgroundColor: kError,
              textColor: Colors.white,
              child: const Icon(Icons.notifications_outlined, color: kTextDim),
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Menu account',
            icon: const Icon(Icons.account_circle_outlined, color: kTextDim),
            onSelected: (v) async {
              switch (v) {
                case 'materiale':
                  context.go('/instructor/materiale');
                case 'password':
                  showDialog(
                    context: context,
                    builder: (_) => const ChangePasswordDialog(),
                  );
                case 'logout':
                  await ref.read(authProvider).signOut();
                  if (!context.mounted) return;
                  context.go('/login');
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'materiale',
                child: Row(
                  children: [
                    Icon(Icons.menu_book_outlined, color: kTextDim, size: 20),
                    SizedBox(width: 12),
                    Flexible(
                      child: Text('Materiale didattico',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: kText, fontSize: 13)),
                    ),
                  ],
                ),
              ),
              PopupMenuDivider(),
              PopupMenuItem(
                value: 'password',
                child: Row(
                  children: [
                    Icon(Icons.lock_reset, color: kTextDim, size: 20),
                    SizedBox(width: 12),
                    Flexible(
                      child: Text('Cambia password',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: kText, fontSize: 13)),
                    ),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'logout',
                child: Row(
                  children: [
                    Icon(Icons.logout, color: kError, size: 20),
                    SizedBox(width: 12),
                    Flexible(
                      child: Text('Esci',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: kText, fontSize: 13)),
                    ),
                  ],
                ),
              ),
            ],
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
