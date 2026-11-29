import 'package:flutter/material.dart';
import 'package:corsi/widgets/caae_title.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../providers/auth_provider.dart';
import '../../theme.dart';
import '../../widgets/change_password_dialog.dart';
import '../../widgets/notification_panel_widget.dart';
import 'courses_tab.dart';
import 'users_tab.dart';
import 'currency_tab.dart';
import 'amc_tab.dart';
import 'course_types_tab.dart';
import '../director/lessons_log_tab.dart';
import '../shared/kpi_course_tab.dart';
import '../shared/material_tab.dart';
import '../../services/backup_service.dart';
import '../../services/course_service.dart';
import '../../services/gh_db_service.dart';
import '../../services/grade_service.dart';
import '../../services/maml_scan_service.dart';
import '../../utils/file_download.dart';
import '../../utils/snackbar.dart';

class MasterShell extends ConsumerStatefulWidget {
  const MasterShell({super.key});

  @override
  ConsumerState<MasterShell> createState() => _MasterShellState();
}

class _MasterShellState extends ConsumerState<MasterShell> {
  int _tab = 0;
  final _courseService = CourseService();
  final _backup = BackupService();
  bool _backingUp = false;

  Future<void> _downloadBackup(String by) async {
    setState(() => _backingUp = true);
    try {
      final b = await _backup.build(by);
      await downloadBytes(b.bytes, b.name, mimeType: 'application/zip');
      await _backup.markDone(by);
      showAppInfo('Backup scaricato: salvalo nella cartella corsi del file server');
    } catch (e) {
      showAppError('Backup non riuscito: $e');
    }
    if (mounted) setState(() => _backingUp = false);
  }

  Future<void> _restoreBackup() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        title: const Text('Ripristina da backup', style: TextStyle(color: kText)),
        content: const Text(
            'Ricrea dal file di backup i dati mancanti: corsi, utenti, lezioni, '
            'presenze, voti, certificati. I dati presenti non vengono modificati né cancellati.',
            style: TextStyle(color: kTextDim)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Scegli il file'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final bytes = await pickBytesFile();
    if (bytes == null) return;
    try {
      showAppInfo(await _backup.restore(bytes));
    } catch (e) {
      showAppError('Ripristino non riuscito: $e');
    }
    if (mounted) setState(() {});
  }

  Widget _backupBanner(String by) {
    final last = _backup.lastAt;
    return Container(
      width: double.infinity,
      color: kWarning.withValues(alpha: 0.15),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          const Icon(Icons.backup_outlined, color: kWarning, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              last == null
                  ? 'Nessun backup scaricato. Scaricalo e salvalo nella cartella corsi del file server.'
                  : 'Ultimo backup il ${DateFormat('dd/MM/yyyy').format(last)}'
                      '${_backup.lastBy.isEmpty ? '' : ' (${_backup.lastBy})'}: '
                      'scarica quello della settimana e salvalo nella cartella corsi del file server.',
              style: const TextStyle(color: kText, fontSize: 13),
            ),
          ),
          const SizedBox(width: 10),
          TextButton.icon(
            onPressed: _backingUp ? null : () => _downloadBackup(by),
            icon: const Icon(Icons.download, size: 18),
            label: Text(_backingUp ? 'Preparazione…' : 'Scarica backup'),
          ),
        ],
      ),
    );
  }

  // Tre gruppi (corsi, personale, configurazione): il primo di ogni gruppo
  // ha uno stacco sopra.
  static const _tabs = [
    (Icons.school, 'Corsi', false),
    (Icons.history, 'Storico', false),
    (Icons.insights, 'Analisi', false),
    (Icons.menu_book, 'Materiale', false),
    (Icons.people, 'Utenti', true),
    (Icons.verified_user, 'Stati servizio', false),
    (Icons.table_chart, 'Tabella AMC', false),
    (Icons.tune, 'Tipi Corso', true),
  ];

  static final _dbChanged = Listenable.merge(
      [GhDbService().changes, GhDbService.pendingSaves]);

  /// Cose da fare segnalate sulla voce: reset password chiesti, aggiornamenti
  /// e MAML da validare.
  static int _todo(String tab) => switch (tab) {
        'Utenti' => GhDbService()
            .users
            .where((u) => u['password_reset_requested_at'] != null)
            .length,
        'Stati servizio' => GradeService().getPendingUpdates().length +
            MamlScanService().pendingRecords().length,
        _ => 0,
      };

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
    final unreadCount = auth.unreadCount;
    return Scaffold(
      backgroundColor: kBg,
      body: Row(
        children: [
          NavigationRail(
            backgroundColor: kSurface,
            selectedIndex: _tab,
            onDestinationSelected: (i) => setState(() => _tab = i),
            labelType: NavigationRailLabelType.all,
            scrollable: true,
            selectedIconTheme: const IconThemeData(color: kPrimary),
            selectedLabelTextStyle: const TextStyle(color: kPrimary, fontSize: 11),
            unselectedIconTheme: const IconThemeData(color: kTextDim),
            unselectedLabelTextStyle: const TextStyle(color: kTextDim, fontSize: 11),
            leading: Column(
              children: [
                const SizedBox(height: 16),
                Image.asset(caaeStemma, height: 44),
                const SizedBox(height: 4),
                Text(
                  'Admin',
                  style: const TextStyle(color: kPrimary, fontSize: 10, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(
                  user?.fullName ?? '',
                  style: const TextStyle(color: kTextDim, fontSize: 9),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                ),
                const SizedBox(height: 12),
              ],
            ),
            trailing: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.notifications_outlined, color: kTextDim),
                        tooltip: 'Notifiche',
                        onPressed: () => _openNotifications(context, user?.id ?? ''),
                      ),
                      if (unreadCount > 0)
                        Positioned(
                          top: 4, right: 4,
                          child: Container(
                            width: 16, height: 16,
                            decoration: const BoxDecoration(color: kError, shape: BoxShape.circle),
                            child: Center(child: Text('$unreadCount', style: const TextStyle(color: Colors.white, fontSize: 9))),
                          ),
                        ),
                    ],
                  ),
                  PopupMenuButton<String>(
                    color: kSurface,
                    tooltip: 'Account e backup',
                    icon: const Icon(Icons.account_circle_outlined, color: kTextDim),
                    onSelected: (v) async {
                      switch (v) {
                        case 'backup':
                          _downloadBackup(user?.fullName ?? '');
                        case 'restore':
                          _restoreBackup();
                        case 'password':
                          showDialog(context: context, builder: (_) => const ChangePasswordDialog());
                        case 'logout':
                          await ref.read(authProvider).signOut();
                          if (mounted) context.go('/login');
                      }
                    },
                    itemBuilder: (_) => [
                      for (final (v, icon, label) in [
                        ('backup', Icons.backup_outlined, 'Scarica backup (dati e registri)'),
                        ('restore', Icons.settings_backup_restore, 'Ripristina da backup'),
                        ('password', Icons.lock_reset, 'Cambia password'),
                        ('logout', Icons.logout, 'Esci'),
                      ])
                        PopupMenuItem(
                          value: v,
                          enabled: v != 'backup' || !_backingUp,
                          child: ListTile(
                            dense: true,
                            leading: Icon(icon, color: kTextDim),
                            title: Text(label, style: const TextStyle(color: kText)),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            destinations: [
              for (final (icon, label, gap) in _tabs)
                NavigationRailDestination(
                  padding: EdgeInsets.only(top: gap ? 16 : 0),
                  // Solo il badge si aggiorna dopo un salvataggio o un reload.
                  icon: ListenableBuilder(
                    listenable: _dbChanged,
                    builder: (_, __) {
                      final n = _todo(label);
                      return Badge.count(
                          count: n, isLabelVisible: n > 0, child: Icon(icon));
                    },
                  ),
                  label: Text(label),
                ),
            ],
          ),
          const VerticalDivider(width: 1, color: kBorder),
          Expanded(
            child: Column(
              children: [
                if (_backup.due) _backupBanner(user?.fullName ?? ''),
                Expanded(
                  child: switch (_tabs[_tab].$2) {
                    'Corsi' => const CoursesTab(),
                    'Storico' => DirectorLessonsLogTab(
                        userId: user?.id ?? '',
                        coursesOverride: _courseService.getAllCourses(),
                      ),
                    'Utenti' => const UsersTab(),
                    'Stati servizio' => const CurrencyTab(),
                    'Analisi' => const KpiCourseTab(showAllCourses: true),
                    'Tabella AMC' => const AmcTab(),
                    'Tipi Corso' => const CourseTypesTab(),
                    'Materiale' =>
                      MaterialTab(tm: user?.isAdminMaster == true ? user : null),
                    _ => const SizedBox(),
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
