import 'package:flutter/material.dart';
import 'package:corsi/widgets/caae_title.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../providers/auth_provider.dart';
import '../../services/course_service.dart';
import '../../services/questionnaire_service.dart';
import '../../theme.dart';
import '../../widgets/change_password_dialog.dart';
import '../../widgets/notification_panel_widget.dart';
import '../../widgets/push_banner.dart';
import 'attendee_home_screen.dart';

class AttendeeShell extends ConsumerStatefulWidget {
  const AttendeeShell({super.key});

  @override
  ConsumerState<AttendeeShell> createState() => _AttendeeShellState();
}

class _AttendeeShellState extends ConsumerState<AttendeeShell> {
  /// Questionari aperti e non compilati: una riga se è uno solo, altrimenti
  /// un unico banner che si apre al tap (con 8 righe la home finiva sotto).
  Widget _questionnaireBanners(String userId) {
    final courses = CourseService().getCoursesForAttendee(userId);
    final pending = QuestionnaireService()
        .pendingFor(userId, courses.map((c) => c.id))
        .toList();
    if (pending.isEmpty) return const SizedBox.shrink();
    final tiles = [
      for (final q in pending)
        ListTile(
          dense: true,
          leading: const Icon(Icons.rate_review_outlined, color: kWarning),
          title: const Text(
            'Questionario di qualità percepita',
            style: TextStyle(
              color: kText,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: Text(
            QuestionnaireService.moduleLabel(
              courses.firstWhere((c) => c.id == q.courseId),
              q.module,
            ),
            style: TextStyle(
              color: kText.withValues(alpha: 0.78),
              fontSize: 12,
            ),
          ),
          trailing: const Icon(Icons.chevron_right_rounded, color: kWarning),
          onTap: () => context.go(
            '/attendee/questionario/${Uri.encodeComponent(q.courseId)}/${q.module}',
          ),
        ),
    ];
    return Material(
      color: kWarning.withValues(alpha: 0.14),
      child: Container(
        decoration: const BoxDecoration(
          border: Border(
            left: BorderSide(color: kWarning, width: 4),
            bottom: BorderSide(color: kBorder),
          ),
        ),
        child: tiles.length == 1
            ? tiles.first
            : ExpansionTile(
                dense: true,
                shape: const Border(),
                collapsedShape: const Border(),
                leading:
                    const Icon(Icons.rate_review_outlined, color: kWarning),
                iconColor: kWarning,
                collapsedIconColor: kWarning,
                title: Text(
                  '${tiles.length} questionari di qualità percepita da compilare',
                  style: const TextStyle(
                    color: kText,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                children: [
                  // Aperto non deve spingere la home fuori schermo.
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height * 0.4,
                    ),
                    child: ListView(
                      shrinkWrap: true,
                      padding: EdgeInsets.zero,
                      children: tiles,
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ModalRoute.isCurrentOf(context); // al ritorno dal questionario il banner sparisce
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
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Frequentatore',
              style: TextStyle(
                color: kWarning,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                user?.fullName ?? '',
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
          PopupMenuButton<String>(
            tooltip: 'Menu account',
            icon: const Icon(Icons.account_circle_outlined, color: kText),
            onSelected: (v) async {
              switch (v) {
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
      // Materiale come per l'istruttore: pulsante tondo, non nel menu account.
      floatingActionButton: FloatingActionButton(
        heroTag: null,
        backgroundColor: kPrimary,
        foregroundColor: Colors.white,
        tooltip: 'Materiale didattico',
        onPressed: () => context.go('/attendee/materiale'),
        child: const Icon(Icons.menu_book_outlined),
      ),
      body: Column(
        children: [
          PushBanner(userId: userId),
          _questionnaireBanners(userId),
          Expanded(child: AttendeeHomeScreen(userId: userId)),
        ],
      ),
    );
  }
}
