import 'package:flutter/material.dart';
import 'package:corsi/widgets/caae_title.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../models/grade_models.dart';
import '../../providers/auth_provider.dart';
import '../../services/grade_service.dart';
import '../../services/notification_service.dart';
import '../../services/user_service.dart';
import '../../theme.dart';
import '../../utils/web_back.dart';
import '../../widgets/instructor_lessons_by_course.dart';

/// Storico insegnamento (dalla card currency della home): lezioni confermate
/// per corso e modulo, più le ore di insegnamento esterno registrate.
class TeachingHistoryScreen extends ConsumerStatefulWidget {
  final String userId;
  const TeachingHistoryScreen({super.key, required this.userId});

  @override
  ConsumerState<TeachingHistoryScreen> createState() =>
      _TeachingHistoryScreenState();
}

class _TeachingHistoryScreenState extends ConsumerState<TeachingHistoryScreen> {
  final _gradeService = GradeService();

  @override
  Widget build(BuildContext context) {
    final lessonH =
        _gradeService.getConfirmedLessonHoursRollingYear(widget.userId);
    final manualH =
        _gradeService.getManualTeachingHoursRollingYear(widget.userId);
    final external = _gradeService
        .getUpdatesForInstructor(widget.userId)
        .where((u) => u.isTeaching)
        .toList();
    return Scaffold(
      backgroundColor: kBg,
      appBar: AppBar(
        backgroundColor: kSurface,
        leading: const BackButton(onPressed: webBack),
        title: const CaaeTitle(Text('Ore di insegnamento')),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await ref.read(authProvider).reloadDb();
          setState(() {});
        },
        color: kPrimary,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            _total(
              lessonH + manualH,
              6,
              'negli ultimi 365 giorni',
              manualH > 0
                  ? '${_fmt(lessonH)} h a calendario + ${_fmt(manualH)} h esterne'
                  : null,
              _grace(widget.userId).teach,
            ),
            const SizedBox(height: 18),
            InstructorLessonsByCourse(instructorId: widget.userId),
            if (external.isNotEmpty) ...[
              const SizedBox(height: 20),
              const Text(
                'Insegnamento esterno',
                style: TextStyle(
                  color: kText,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 10),
              for (final u in external.reversed) _updateTile(u),
            ],
          ],
        ),
      ),
    );
  }
}

/// Storico aggiornamenti (dalla card currency della home) con l'invio di
/// nuove registrazioni al direttore.
class UpdatesHistoryScreen extends ConsumerStatefulWidget {
  final String userId;
  const UpdatesHistoryScreen({super.key, required this.userId});

  @override
  ConsumerState<UpdatesHistoryScreen> createState() =>
      _UpdatesHistoryScreenState();
}

class _UpdatesHistoryScreenState extends ConsumerState<UpdatesHistoryScreen> {
  final _gradeService = GradeService();
  final _userService = UserService();
  final _notifService = NotificationService();

  Future<void> _reload() async {
    await ref.read(authProvider).reloadDb();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final profH =
        _gradeService.getProfessionalUpdateHoursLast2Years(widget.userId);
    final updates = _gradeService.getUpdatesForInstructor(widget.userId);
    return Scaffold(
      backgroundColor: kBg,
      appBar: AppBar(
        backgroundColor: kSurface,
        leading: const BackButton(onPressed: webBack),
        title: const CaaeTitle(Text('Aggiornamenti')),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddUpdateDialog,
        backgroundColor: kPrimary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('Aggiungi'),
      ),
      body: RefreshIndicator(
        onRefresh: _reload,
        color: kPrimary,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            _total(
              profH,
              35,
              'di aggiornamento negli ultimi 2 anni',
              null,
              _grace(widget.userId).prof,
            ),
            const SizedBox(height: 20),
            const Text(
              'Registrazioni',
              style: TextStyle(
                color: kText,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            if (updates.isEmpty)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
                decoration: BoxDecoration(
                  color: kSurface,
                  borderRadius: BorderRadius.circular(kCardRadius),
                  border: Border.all(color: kBorder),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.history_outlined, color: kTextDim, size: 20),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Nessun record',
                        style: TextStyle(color: kTextDim, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              )
            else
              for (final u in updates.reversed) _updateTile(u),
          ],
        ),
      ),
    );
  }

  Future<void> _showAddUpdateDialog() async {
    String type = 'professional';
    final descCtrl = TextEditingController();
    final hoursCtrl = TextEditingController();
    DateTime date = DateTime.now();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          backgroundColor: kCard,
          title: const Text('Aggiungi aggiornamento',
              style: TextStyle(color: kText)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Tipo',
                    style: TextStyle(color: kTextDim, fontSize: 12)),
                const SizedBox(height: 4),
                DropdownButtonFormField<String>(
                  value: type,
                  isExpanded: true,
                  dropdownColor: kSurface,
                  style: const TextStyle(color: kText, fontSize: 13),
                  items: const [
                    DropdownMenuItem(
                        value: 'professional',
                        child: Text('Aggiornamento professionale')),
                    DropdownMenuItem(
                        value: 'teaching', child: Text('Insegnamento esterno')),
                  ],
                  onChanged: (v) => setDialog(() => type = v!),
                ),
                const SizedBox(height: 12),
                const Text('Descrizione',
                    style: TextStyle(color: kTextDim, fontSize: 12)),
                const SizedBox(height: 4),
                TextField(
                  controller: descCtrl,
                  style: const TextStyle(color: kText, fontSize: 13),
                  decoration: const InputDecoration(
                    hintText: 'Es. Corso sicurezza volo',
                    hintStyle: TextStyle(color: kTextDim),
                  ),
                ),
                const SizedBox(height: 12),
                const Text('Ore',
                    style: TextStyle(color: kTextDim, fontSize: 12)),
                const SizedBox(height: 4),
                TextField(
                  controller: hoursCtrl,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: kText, fontSize: 13),
                  decoration: const InputDecoration(
                    hintText: '0',
                    hintStyle: TextStyle(color: kTextDim),
                  ),
                ),
                const SizedBox(height: 12),
                const Text('Data',
                    style: TextStyle(color: kTextDim, fontSize: 12)),
                const SizedBox(height: 4),
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: date,
                      firstDate: DateTime(2020),
                      lastDate: DateTime.now(),
                    );
                    if (picked != null) setDialog(() => date = picked);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: kSurface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: kBorder),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.calendar_today_outlined,
                            color: kPrimary, size: 16),
                        const SizedBox(width: 8),
                        Text(
                          DateFormat('dd/MM/yyyy').format(date),
                          style: const TextStyle(
                            color: kText,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Annulla', style: TextStyle(color: kTextDim)),
            ),
            ElevatedButton(
              onPressed: () async {
                final desc = descCtrl.text.trim();
                final hours =
                    double.tryParse(hoursCtrl.text.replaceAll(',', '.')) ?? 0;
                if (desc.isEmpty || hours <= 0) return;
                Navigator.pop(ctx);
                await _gradeService.addPendingUpdate(
                  instructorId: widget.userId,
                  type: type,
                  hours: hours,
                  description: desc,
                  date: date,
                );
                final me = _userService.findById(widget.userId);
                await _notifService.notifyUpdateSubmitted(
                  instructorName: me?.fullName ?? widget.userId,
                  updateDescription: desc,
                );
                _reload();
              },
              child: const Text('Invia'),
            ),
          ],
        ),
      ),
    );
  }
}

({bool teach, bool prof}) _grace(String userId) {
  final me = UserService().findById(userId);
  return me == null ? (teach: false, prof: false) : GradeService().ojtGrace(me);
}

String _fmt(double h) =>
    h == h.roundToDouble() ? h.toStringAsFixed(0) : h.toStringAsFixed(1);

/// Totale in testa alla pagina: ore fatte sul minimo e barra di avanzamento.
Widget _total(
  double hours,
  double required,
  String period,
  String? detail,
  bool grace,
) {
  final ok = hours >= required || grace; // in OJT la currency resta GO
  final color = ok ? kAccent : kError;
  return Card(
    color: kCard,
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(kCardRadius),
      side: BorderSide(color: color.withValues(alpha: 0.45)),
    ),
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.alphaBlend(color.withValues(alpha: 0.14), kCard),
            kCard,
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(height: kAccentBarHeight, color: color),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '${_fmt(hours)} h',
                          style: TextStyle(
                            color: color,
                            fontSize: 32,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.6,
                            height: 1.05,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: color.withValues(alpha: 0.6)),
                      ),
                      child: Text(
                        ok ? 'GO' : 'NO GO',
                        style: TextStyle(
                          color: color,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Minimo ${_fmt(required)} h $period',
                  style: const TextStyle(
                    color: kText,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (detail != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    style: TextStyle(
                      color: kText.withValues(alpha: 0.78),
                      fontSize: 12,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: (hours / required).clamp(0.0, 1.0),
                    backgroundColor: kSurface,
                    color: color,
                    minHeight: 7,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

Widget _updateTile(InstructorUpdate u) {
  final IconData icon;
  final Color iconColor;
  final String typeTag;
  if (u.isCurrencyLoss) {
    icon = Icons.event_busy;
    iconColor = kError;
    typeTag = 'Perdita currency';
  } else if (u.isOjt) {
    icon = Icons.how_to_reg;
    iconColor = kWarning;
    typeTag = 'Affiancamento';
  } else if (u.isTeaching) {
    icon = Icons.school;
    iconColor = kPrimary;
    typeTag = 'Insegnamento';
  } else {
    icon = Icons.update;
    iconColor = kAccent;
    typeTag = 'Aggiornamento';
  }

  final borderColor =
      u.isPending ? kWarning.withValues(alpha: 0.55) : iconColor.withValues(alpha: 0.35);

  return Card(
    color: kCard,
    margin: const EdgeInsets.only(bottom: 8),
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: borderColor),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(height: 3, color: u.isPending ? kWarning : iconColor),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: iconColor, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      u.description,
                      style: const TextStyle(
                        color: kText,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          DateFormat('dd/MM/yyyy').format(u.date),
                          style: TextStyle(
                            color: kText.withValues(alpha: 0.78),
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: iconColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            typeTag,
                            style: TextStyle(
                              color: iconColor,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (u.isPending)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: kWarning.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: kWarning.withValues(alpha: 0.55)),
                  ),
                  child: const Text(
                    'In attesa',
                    style: TextStyle(
                      color: kWarning,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                )
              else if (!u.isCurrencyLoss && !u.isOjt)
                Text(
                  '${_fmt(u.hours)} h',
                  style: TextStyle(
                    color: iconColor,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
