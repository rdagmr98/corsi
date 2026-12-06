import 'package:flutter/material.dart';
import 'package:corsi/widgets/caae_title.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../providers/auth_provider.dart';
import '../../services/maml_scan_service.dart';
import '../../theme.dart';
import '../../widgets/change_password_dialog.dart';
import '../../widgets/maml_scan_panel.dart';
import '../../widgets/maml_viewer.dart';
import '../../widgets/notification_panel_widget.dart';
import '../../widgets/push_banner.dart';
import 'home_screen.dart';
import '../../widgets/account_switch_button.dart';

class InstructorShell extends ConsumerStatefulWidget {
  const InstructorShell({super.key});

  @override
  ConsumerState<InstructorShell> createState() => _InstructorShellState();
}

class _InstructorShellState extends ConsumerState<InstructorShell> {
  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final user = auth.currentUser;
    final userId = user?.id ?? '';
    final unreadCount = auth.unreadCount;
    final displayName =
        (user?.fullName.isNotEmpty ?? false) ? user!.fullName : 'Corsi SMAM';

    return Scaffold(
      backgroundColor: kBg,
      appBar: AppBar(
        backgroundColor: kSurface,
        title: CaaeTitle(Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Istruttore',
              style: TextStyle(
                  color: kAccent, fontSize: 11, fontWeight: FontWeight.w600),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                displayName,
                style: const TextStyle(
                  color: kText,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        )),
        actions: [
          IconButton(
            tooltip: 'Notifiche',
            onPressed: () => showNotifications(context, userId),
            icon: Badge.count(
              isLabelVisible: unreadCount > 0,
              count: unreadCount,
              backgroundColor: kError,
              textColor: Colors.white,
              child: const Icon(Icons.notifications_outlined, color: kText),
            ),
          ),
          const AccountSwitchButton(),
          PopupMenuButton<String>(
            tooltip: 'Menu account',
            icon: const Icon(Icons.account_circle_outlined, color: kText),
            onSelected: (v) async {
              switch (v) {
                case 'maml':
                  final name = user?.fullName ?? '';
                  void scan() => showMamlScanSheet(context,
                      userId: userId, viewerId: userId, name: name);
                  final rec = MamlScanService().record(userId);
                  final file = (rec['approved'] ?? rec['pending']) as Map?;
                  if (file == null) {
                    scan();
                  } else {
                    showMamlViewer(context, file,
                        title: 'MAML · $name', onManage: scan);
                  }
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
                value: 'maml',
                child: Row(
                  children: [
                    Icon(Icons.badge_outlined, color: kTextDim, size: 20),
                    SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        'MAML',
                        style: TextStyle(color: kText, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'password',
                child: Row(
                  children: [
                    Icon(Icons.lock_reset, color: kTextDim, size: 20),
                    SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        'Cambia password',
                        style: TextStyle(color: kText, fontSize: 13),
                      ),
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
                      child: Text(
                        'Esci',
                        style: TextStyle(color: kText, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuDivider(),
              PopupMenuItem(enabled: false, child: SmamCredit(row: true)),
            ],
          ),
        ],
      ),
      // Una sola schermata (currency, oggi, prossime lezioni), come AVES Tecnici.
      // Laboratorio a sinistra, materiale didattico a destra.
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            FloatingActionButton(
              heroTag: null,
              backgroundColor: kPrimary,
              foregroundColor: Colors.white,
              tooltip: 'Piani di laboratorio',
              onPressed: () => context.go('/instructor/laboratorio'),
              child: const Icon(Icons.handyman_outlined),
            ),
            FloatingActionButton(
              heroTag: null,
              backgroundColor: kPrimary,
              foregroundColor: Colors.white,
              tooltip: 'Materiale didattico',
              onPressed: () => context.go('/instructor/materiale'),
              child: const Icon(Icons.menu_book_outlined),
            ),
          ],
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
