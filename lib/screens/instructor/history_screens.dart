import 'package:flutter/material.dart';
import 'package:corsi/widgets/caae_title.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../models/course_models.dart';
import '../../models/grade_models.dart';
import '../../models/reference_models.dart';
import '../../providers/auth_provider.dart';
import '../../services/course_service.dart';
import '../../services/grade_service.dart';
import '../../services/notification_service.dart';
import '../../services/reference_service.dart';
import '../../services/user_service.dart';
import '../../theme.dart';
import '../../utils/web_back.dart';
import '../../widgets/status_card.dart';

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
        title: const CaaeTitle(Text('Insegnamento')),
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
            ..._lessonsByCourse(widget.userId),
            if (external.isNotEmpty) ...[
              const SizedBox(height: 24),
              const Text('Insegnamento esterno', style: sectionTitleStyle),
              const SizedBox(height: 10),
              _updatesCard(external.reversed.toList(), showType: false),
            ],
          ],
        ),
      ),
    );
  }
}

/// Lezioni confermate: una card per corso, un modulo per riga (al tap le
/// lezioni). Ore dello stesso giorno, sottomodulo e tipo in una riga sola.
/// Contano le ore degli ultimi 365 giorni; le più vecchie restano attenuate.
List<Widget> _lessonsByCourse(String instructorId) {
  final byCourse = GradeService().getConfirmedLessonsByCourse(instructorId);
  final cutoff = DateTime.now().subtract(const Duration(days: 365));
  final courses = CourseService();
  final refs = ReferenceService();
  final fmt = DateFormat('dd/MM/yyyy');
  final entries = byCourse.entries.toList()
    ..sort((a, b) => b.value.first.date.compareTo(a.value.first.date));

  Widget lessonRows(List<ConfirmedLesson> ls) {
    // Le lezioni arrivano dalla più recente: l'ordine dei gruppi lo segue.
    final groups = <String, List<ConfirmedLesson>>{};
    for (final l in ls) {
      groups.putIfAbsent('${l.date}|${l.code}|${l.type}', () => []).add(l);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 0, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final g in groups.values)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${fmt.format(g.first.date)} · '
                    '${g.first.type == 'pratica' ? 'Pratica' : 'Teoria'} · ${g.length} h',
                    style: mainTextStyle.copyWith(
                        color: g.first.date.isAfter(cutoff) ? kText : kTextDim),
                  ),
                  Text(
                    g.first.topic.isEmpty || g.first.topic == g.first.code
                        ? g.first.code
                        : '${g.first.code} ${g.first.topic}',
                    style: dimTextStyle,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  if (entries.isEmpty) {
    return const [
      SizedBox(height: 16),
      Text('Nessuna lezione confermata', style: dimTextStyle),
    ];
  }
  Widget moduleTile(
    int m,
    List<ConfirmedLesson> ls,
    Map<int, String> moduleNames, {
    bool historical = false,
  }) {
    final rec = ls.where((l) => l.date.isAfter(cutoff)).length;
    return ExpansionTile(
      // Niente linee dell'ExpansionTile: le righe le separa il Divider.
      shape: const Border(),
      collapsedShape: const Border(),
      tilePadding: const EdgeInsets.fromLTRB(14, 2, 10, 2),
      iconColor: kTextDim,
      collapsedIconColor: kTextDim,
      title: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: moduleDot(m),
                ),
                TextSpan(
                  text: m == 0
                      ? 'Altro'
                      : 'M${refs.moduleLabel(m)} ${moduleNames[m] ?? ''}',
                ),
              ]),
              style: mainTextStyle.copyWith(
                  color: historical ? kTextDim : kText),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${historical ? ls.length : rec} h',
            style: mainTextStyle.copyWith(
              color: !historical && rec > 0 ? kAccent : kTextDim,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [lessonRows(ls)],
    );
  }

  Map<int, String> namesFor(Course? course) {
    final type = course == null
        ? null
        : refs.getEffectiveCourseType(course.courseTypeId,
            course.extensionTypeId, course.mamlCombinationId);
    return {
      for (final m in type?.modules ?? <ModuleInfo>[]) m.number: m.name
    };
  }

  Map<int, List<ConfirmedLesson>> groupMod(List<ConfirmedLesson> ls) {
    final out = <int, List<ConfirmedLesson>>{};
    for (final l in ls) {
      out.putIfAbsent(l.module, () => []).add(l);
    }
    return out;
  }

  final active = <MapEntry<String, List<ConfirmedLesson>>>[];
  final archived = <MapEntry<String, List<ConfirmedLesson>>>[];
  for (final e in entries) {
    if (e.value.any((l) => l.date.isAfter(cutoff))) {
      active.add(e);
    } else {
      archived.add(e);
    }
  }

  List<Widget> activeSection(MapEntry<String, List<ConfirmedLesson>> e) {
    final course = courses.findById(e.key);
    final moduleNames = namesFor(course);
    final recent = e.value.where((l) => l.date.isAfter(cutoff)).length;
    final byModule = groupMod(e.value);
    final modules = byModule.keys.toList()..sort();
    final recentMods = [
      for (final m in modules)
        if (byModule[m]!.any((l) => l.date.isAfter(cutoff))) m,
    ];
    final olderMods = [
      for (final m in modules)
        if (!byModule[m]!.any((l) => l.date.isAfter(cutoff))) m,
    ];
    final olderModsHours =
        olderMods.fold<int>(0, (s, m) => s + byModule[m]!.length);
    return [
      const SizedBox(height: 24),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
              child: Text(course?.title ?? 'Corso', style: sectionTitleStyle)),
          const SizedBox(width: 8),
          Text(
            '$recent h',
            style: sectionTitleStyle.copyWith(color: kAccent),
          ),
        ],
      ),
      const SizedBox(height: 10),
      PlainCard(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final m in recentMods) ...[
              if (m != recentMods.first) rowDivider,
              moduleTile(m, byModule[m]!, moduleNames),
            ],
            if (olderMods.isNotEmpty) ...[
              if (recentMods.isNotEmpty) rowDivider,
              ExpansionTile(
                shape: const Border(),
                collapsedShape: const Border(),
                tilePadding: const EdgeInsets.fromLTRB(14, 2, 10, 2),
                iconColor: kTextDim,
                collapsedIconColor: kTextDim,
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Oltre i 365 giorni (${olderMods.length} moduli)',
                        style: dimTextStyle.copyWith(fontSize: 13),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text('$olderModsHours h', style: dimTextStyle),
                  ],
                ),
                children: [
                  Container(
                    color: kSurface.withValues(alpha: 0.45),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final m in olderMods) ...[
                          rowDivider,
                          moduleTile(m, byModule[m]!, moduleNames,
                              historical: true),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    ];
  }

  return [
    for (final e in active) ...activeSection(e),
    if (archived.isNotEmpty) ...[
      const SizedBox(height: 24),
      const Text('Oltre i 365 giorni', style: sectionTitleStyle),
      const SizedBox(height: 10),
      PlainCard(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final e in archived) ...[
              if (e != archived.first) rowDivider,
              Builder(builder: (_) {
                final course = courses.findById(e.key);
                final moduleNames = namesFor(course);
                final byModule = groupMod(e.value);
                final modules = byModule.keys.toList()..sort();
                return ExpansionTile(
                  shape: const Border(),
                  collapsedShape: const Border(),
                  tilePadding: const EdgeInsets.fromLTRB(14, 2, 10, 2),
                  iconColor: kTextDim,
                  collapsedIconColor: kTextDim,
                  title: Row(
                    children: [
                      Expanded(
                        child: Text(
                          course?.title ?? 'Corso',
                          style: mainTextStyle.copyWith(color: kTextDim),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text('${e.value.length} h', style: dimTextStyle),
                    ],
                  ),
                  children: [
                    Container(
                      color: kSurface.withValues(alpha: 0.45),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final m in modules) ...[
                            rowDivider,
                            moduleTile(m, byModule[m]!, moduleNames,
                                historical: true),
                          ],
                        ],
                      ),
                    ),
                  ],
                );
              }),
            ],
          ],
        ),
      ),
    ],
  ];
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
    final updates =
        _gradeService.getUpdatesForInstructor(widget.userId).reversed.toList();
    final cutoff = DateTime.now().subtract(const Duration(days: 730));
    final recent = [
      for (final u in updates)
        if (u.isPending || u.date.isAfter(cutoff)) u,
    ];
    final older = [
      for (final u in updates)
        if (!u.isPending && !u.date.isAfter(cutoff)) u,
    ];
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
            const SizedBox(height: 24),
            const Text('Ultimi 2 anni', style: sectionTitleStyle),
            const SizedBox(height: 10),
            if (recent.isEmpty)
              const Text('Nessuna registrazione negli ultimi 2 anni',
                  style: dimTextStyle)
            else
              _updatesCard(recent),
            if (older.isNotEmpty) ...[
              const SizedBox(height: 16),
              PlainCard(
                padding: EdgeInsets.zero,
                child: ExpansionTile(
                  shape: const Border(),
                  collapsedShape: const Border(),
                  tilePadding: const EdgeInsets.fromLTRB(14, 2, 10, 2),
                  iconColor: kTextDim,
                  collapsedIconColor: kTextDim,
                  title: Text(
                    'Oltre i 2 anni (${older.length})',
                    style: dimTextStyle.copyWith(fontSize: 13),
                  ),
                  children: [
                    Container(
                      color: kSurface.withValues(alpha: 0.45),
                      child: _updateRows(older, muted: true),
                    ),
                  ],
                ),
              ),
            ],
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

/// Totale in testa alla pagina: ore fatte, stato GO/NO GO e minimo richiesto.
Widget _total(
  double hours,
  double required,
  String period,
  String? detail,
  bool grace,
) {
  final ok = hours >= required || grace; // in OJT la currency resta GO
  final color = ok ? kAccent : kError;
  return PlainCard(
    accent: color,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '${_fmt(hours)} h',
              style: TextStyle(
                  color: color,
                  fontSize: 32,
                  fontWeight: FontWeight.w700,
                  height: 1.1),
            ),
            const SizedBox(width: 10),
            GoBadge(ok ? 'GO' : 'NO GO', color),
          ],
        ),
        const SizedBox(height: 8),
        thinBar(hours / required, color),
        const SizedBox(height: 8),
        Text('Minimo ${_fmt(required)} h $period', style: dimTextStyle),
        if (detail != null) Text(detail, style: dimTextStyle),
      ],
    ),
  );
}

/// Registrazioni in una card, una per riga: descrizione, data (e tipo se
/// [showType] e non è un aggiornamento professionale), ore a destra.
Widget _updatesCard(List<InstructorUpdate> updates, {bool showType = true}) =>
    PlainCard(
      padding: EdgeInsets.zero,
      child: _updateRows(updates, showType: showType),
    );

Widget _updateRows(
  List<InstructorUpdate> updates, {
  bool showType = true,
  bool muted = false,
}) {
  String? typeLabel(InstructorUpdate u) => u.isCurrencyLoss
      ? 'Perdita currency'
      : u.isOjt
          ? 'Affiancamento'
          : u.isTeaching
              ? 'Insegnamento'
              : null;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final u in updates) ...[
        if (muted || u != updates.first) rowDivider,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      u.description,
                      style: mainTextStyle.copyWith(
                          color: muted ? kTextDim : kText),
                    ),
                    Text.rich(
                      TextSpan(children: [
                        TextSpan(text: DateFormat('dd/MM/yyyy').format(u.date)),
                        if (showType && typeLabel(u) != null) ...[
                          const TextSpan(text: ' · '),
                          TextSpan(
                            text: typeLabel(u)!,
                            style: TextStyle(
                              color: u.isCurrencyLoss
                                  ? kError
                                  : (muted ? kTextDim : kPrimary),
                            ),
                          ),
                        ],
                      ]),
                      style: dimTextStyle,
                    ),
                    if (u.isPending)
                      Text('In attesa di convalida',
                          style: dimTextStyle.copyWith(color: kWarning)),
                  ],
                ),
              ),
              if (!u.isCurrencyLoss && !u.isOjt) ...[
                const SizedBox(width: 10),
                Text(
                  '${_fmt(u.hours)} h',
                  style: mainTextStyle.copyWith(
                    color: muted
                        ? kTextDim
                        : (u.isTeaching ? kPrimary : kAccent),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    ],
  );
}
