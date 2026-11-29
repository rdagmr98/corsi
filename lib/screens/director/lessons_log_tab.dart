import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import '../../models/course_models.dart';
import '../../models/reference_models.dart';
import '../../models/schedule_models.dart';
import '../../models/user_models.dart';
import '../../services/attendance_service.dart';
import '../../services/course_service.dart';
import '../../services/reference_service.dart';
import '../../services/schedule_service.dart';
import '../../services/user_service.dart';
import '../../theme.dart';

enum _LogStatusFilter { all, onlyLessons, allPresent, withAbsences, onlyRecoveries }

/// Recupero raggruppato per data+modulo+tipo+sottomodulo: più frequentatori
/// che recuperano la stessa cosa nello stesso giorno appaiono in un'unica riga.
class _RecoveryEntry {
  final String key;
  final DateTime date;
  final int moduleNumber;
  final String? type; // 'teoria' | 'pratica' | null
  final String? submoduleCode;
  final List<AppUser> attendees;
  final List<AttendanceRecord> records;

  const _RecoveryEntry({
    required this.key,
    required this.date,
    required this.moduleNumber,
    required this.type,
    required this.submoduleCode,
    required this.attendees,
    required this.records,
  });
}

/// Voce dello storico unificato: una lezione reale oppure un recupero.
class _LogEntry {
  final ScheduledLesson? lesson;
  final _RecoveryEntry? recovery;

  _LogEntry.lesson(ScheduledLesson l)
      : lesson = l,
        recovery = null;
  _LogEntry.recovery(_RecoveryEntry r)
      : lesson = null,
        recovery = r;

  DateTime get date => lesson?.date ?? recovery!.date;
}

/// Gruppo giornaliero dello storico (lezioni e recuperi della stessa data).
class _DayGroup {
  final DateTime date;
  final String key;
  final List<_LogEntry> entries;

  const _DayGroup({
    required this.date,
    required this.key,
    required this.entries,
  });
}

class DirectorLessonsLogTab extends ConsumerStatefulWidget {
  final String userId;
  /// Se valorizzato (es. admin), usa questi corsi al posto di quelli del direttore.
  final List<Course>? coursesOverride;
  /// Blocca il selettore su un corso (es. dettaglio corso admin).
  final String? fixedCourseId;

  const DirectorLessonsLogTab({
    super.key,
    required this.userId,
    this.coursesOverride,
    this.fixedCourseId,
  });

  @override
  ConsumerState<DirectorLessonsLogTab> createState() => _DirectorLessonsLogTabState();
}

class _DirectorLessonsLogTabState extends ConsumerState<DirectorLessonsLogTab> {
  final _courseService = CourseService();
  final _refService = ReferenceService();
  final _scheduleService = ScheduleService();
  final _attendanceService = AttendanceService();
  final _userService = UserService();
  final _searchCtrl = TextEditingController();

  List<Course> _courses = [];
  Course? _selected;
  CourseTypeInfo? _typeInfo;
  List<ScheduledLesson> _allLessons = [];
  Map<String, int> _ordinals = {};
  List<AppUser> _attendees = [];
  List<AppUser> _instructors = [];
  final Map<String, String> _instructorNameById = {};
  Map<String, List<AppUser>> _absenteesByLesson = {};
  Map<int, String> _moduleNameByNumber = {};
  Map<String, String> _subNameByNormCode = {};
  Map<String, SubmoduleInfo> _subInfoByNormCode = {};
  List<_RecoveryEntry> _allRecoveries = [];
  Map<String, String> _recoveryTaskLabels = {};

  String _search = '';
  DateTime? _fDateFrom;
  DateTime? _fDateTo;
  int? _fModule;
  String? _fSubmodule;
  String? _fTaskId;
  String? _fInstructorId;
  String? _fType; // null | 'teoria' | 'pratica'
  _LogStatusFilter _fStatus = _LogStatusFilter.all;
  String? _fAbsentId;
  String? _fRecoveringId;
  bool _showAdvancedFilters = false;
  final Set<String> _collapsedDays = {};

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() {
      final q = _searchCtrl.text.trim().toLowerCase();
      if (q != _search) setState(() => _search = q);
    });
    _load();
  }

  @override
  void didUpdateWidget(covariant DirectorLessonsLogTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldIds = oldWidget.coursesOverride?.map((c) => c.id).toList();
    final newIds = widget.coursesOverride?.map((c) => c.id).toList();
    final coursesChanged = oldIds?.length != newIds?.length ||
        (oldIds != null &&
            newIds != null &&
            List.generate(oldIds.length, (i) => oldIds[i] != newIds[i]).any((d) => d));
    if (widget.fixedCourseId != oldWidget.fixedCourseId || coursesChanged) {
      _load();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _load() {
    _courses = widget.coursesOverride ?? _courseService.getCoursesForDirector(widget.userId);
    if (widget.fixedCourseId != null) {
      Course? fixed;
      for (final c in _courses) {
        if (c.id == widget.fixedCourseId) {
          fixed = c;
          break;
        }
      }
      _selected = fixed ?? (_courses.isNotEmpty ? _courses.first : null);
    } else if (_selected != null) {
      _selected = _courses.where((c) => c.id == _selected!.id).firstOrNull ??
          (_courses.isNotEmpty ? _courses.first : null);
    } else if (_courses.isNotEmpty) {
      _selected = _courses.first;
    }
    _refresh();
  }

  void _refresh() {
    if (_selected == null) return;
    setState(() {
      final course = _selected!;
      _typeInfo = _refService.getEffectiveCourseType(
          course.courseTypeId, course.extensionTypeId, course.mamlCombinationId);
      _moduleNameByNumber = {
        for (final m in _typeInfo?.modules ?? const <ModuleInfo>[]) m.number: m.name,
      };
      _subNameByNormCode = {};
      _subInfoByNormCode = {};
      for (final m in _typeInfo?.modules ?? const <ModuleInfo>[]) {
        for (final s in m.submodules) {
          final nc = _normSub(s.code);
          _subNameByNormCode[nc] = s.name;
          _subInfoByNormCode[nc] = s;
        }
      }

      _allLessons = _scheduleService.getLessonsForCourse(course.id)
          .where((l) => l.confirmed && l.timeSlot > 0)
          .toList();
      _ordinals = ScheduleService.ordinals(_allLessons, _ordKey);
      _attendees = _userService.getAllUsers()
          .where((u) => course.attendeeIds.contains(u.id))
          .toList()
        ..sort((a, b) => a.cognome.toLowerCase().compareTo(b.cognome.toLowerCase()));

      final usedInstructorIds = <String>{
        for (final l in _allLessons) ...[
          if (l.instructorId != null && l.instructorId!.isNotEmpty) l.instructorId!,
          if (l.instructorId2 != null && l.instructorId2!.isNotEmpty) l.instructorId2!,
        ],
      };
      final allInstructors = _userService.getInstructors();
      _instructorNameById
        ..clear()
        ..addEntries(allInstructors.map((i) => MapEntry(i.id, i.fullName)));
      _instructors = allInstructors.where((i) => usedInstructorIds.contains(i.id)).toList()
        ..sort((a, b) => a.cognome.toLowerCase().compareTo(b.cognome.toLowerCase()));

      // Precalcola assenti per lezione in un solo passaggio sui record validati.
      final attendeeById = {for (final a in _attendees) a.id: a};
      final absMap = <String, List<AppUser>>{};
      for (final r in _attendanceService.getAllRecords()) {
        if (r.courseId == course.id && !r.present) {
          final u = attendeeById[r.attendeeId];
          if (u != null) absMap.putIfAbsent(r.scheduleId, () => []).add(u);
        }
      }
      for (final list in absMap.values) {
        list.sort((a, b) => a.cognome.toLowerCase().compareTo(b.cognome.toLowerCase()));
      }
      _absenteesByLesson = absMap;

      // Precalcola recuperi raggruppati ed eventuali task abbinati FIFO.
      _allRecoveries = _buildRecoveryEntries(course.id);
      final taskLabels = <String, String>{};
      final pairCache = <String, Map<String, ScheduledLesson>>{};
      for (final r in _allRecoveries) {
        if (r.type != 'pratica') continue;
        final labels = <String>{};
        for (final rec in r.records) {
          final byRec = pairCache.putIfAbsent(
            rec.attendeeId,
            () => _attendanceService.pairRecoveriesToAbsenceLessons(
                course.id, rec.attendeeId, _allLessons),
          );
          final label = _refService.taskLabelFor(_typeInfo, byRec[rec.id]?.taskId);
          if (label != null) labels.add(label);
        }
        if (labels.isNotEmpty) taskLabels[r.key] = labels.join(' · ');
      }
      _recoveryTaskLabels = taskLabels;
      _collapsedDays.clear();
    });
  }

  String _normSub(String code) => ScheduleService.normalizeSubCode(code);

  DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  void _clearFilters() {
    _searchCtrl.clear();
    setState(() {
      _search = '';
      _fDateFrom = null;
      _fDateTo = null;
      _fModule = null;
      _fSubmodule = null;
      _fTaskId = null;
      _fInstructorId = null;
      _fType = null;
      _fStatus = _LogStatusFilter.all;
      _fAbsentId = null;
      _fRecoveringId = null;
    });
  }

  int get _advancedFilterCount =>
      (_fSubmodule != null ? 1 : 0) +
      (_fTaskId != null ? 1 : 0) +
      (_fAbsentId != null ? 1 : 0) +
      (_fRecoveringId != null ? 1 : 0);

  bool get _hasFilters =>
      _search.isNotEmpty ||
      _fDateFrom != null ||
      _fDateTo != null ||
      _fModule != null ||
      _fInstructorId != null ||
      _fType != null ||
      _fStatus != _LogStatusFilter.all ||
      _advancedFilterCount > 0;

  ModuleInfo? get _selectedModuleInfo {
    if (_fModule == null) return null;
    for (final m in _typeInfo?.modules ?? const <ModuleInfo>[]) {
      if (m.number == _fModule) return m;
    }
    return null;
  }

  List<SubmoduleInfo> get _submodulesForFilter => _selectedModuleInfo?.submodules ?? const [];

  List<PracticalTask> get _tasksForFilter {
    final allModules = _typeInfo?.modules ?? const <ModuleInfo>[];
    final filteredModules = _fModule != null
        ? allModules.where((m) => m.number == _fModule).toList()
        : allModules;
    final tasks = <PracticalTask>[];
    final seen = <int>{};
    for (final m in filteredModules) {
      final subs = _fSubmodule != null
          ? m.submodules.where((s) => _normSub(s.code) == _fSubmodule).toList()
          : m.submodules;
      for (final s in subs) {
        for (final t in s.practicalTasks) {
          if (seen.add(t.id)) tasks.add(t);
        }
      }
    }
    return tasks;
  }

  PracticalTask? _findTask(dynamic taskId) => _refService.findTask(_typeInfo, taskId);

  /// Contatore ore: per task se la pratica ne ha uno nel programma, altrimenti
  /// per sottomodulo e tipo (stesso criterio del monte ore in `_lessonRow`).
  String _ordKey(ScheduledLesson l) {
    final isPratica = l.type == 'pratica';
    if (isPratica && l.taskId != null && _findTask(l.taskId) != null) return 'task|${l.taskId}';
    return '${isPratica ? 'P' : 'T'}|${_normSub(l.submoduleCode)}';
  }

  String _moduleLabel(int number) {
    for (final m in _typeInfo?.modules ?? const <ModuleInfo>[]) {
      if (m.number == number) return m.displayCode;
    }
    return '$number';
  }

  String _subName(String code) => _subNameByNormCode[_normSub(code)] ?? '';

  SubmoduleInfo? _subInfo(String code) => _subInfoByNormCode[_normSub(code)];

  List<AppUser> _absentees(ScheduledLesson l) => _absenteesByLesson[l.id] ?? const [];

  bool _isOverPlan(ScheduledLesson l) {
    final isPratica = l.type == 'pratica';
    final subInfo = _subInfo(l.submoduleCode);
    final task = (isPratica && l.taskId != null) ? _findTask(l.taskId) : null;
    final num totalHours = task != null
        ? task.plannedHours
        : (subInfo == null ? 0 : (isPratica ? subInfo.practicalHours : subInfo.theoryHours));
    return totalHours > 0 && (_ordinals[l.id] ?? 0) > totalHours;
  }

  String _instructorDisplay(ScheduledLesson l) {
    final names = <String>[
      if (l.instructorId != null && l.instructorId!.isNotEmpty)
        _instructorNameById[l.instructorId] ?? '—',
      if (l.instructorId2 != null && l.instructorId2!.isNotEmpty)
        _instructorNameById[l.instructorId2] ?? '—',
    ];
    return names.isEmpty ? '— Da assegnare —' : names.join(', ');
  }

  bool _matchesSearchLesson(ScheduledLesson l) {
    if (_search.isEmpty) return true;
    final taskLabel = l.type == 'pratica' ? _refService.taskLabelFor(_typeInfo, l.taskId) : null;
    final absentees = _absentees(l);
    final haystack = [
      'm${_moduleLabel(l.moduleNumber)}',
      _moduleNameByNumber[l.moduleNumber] ?? '',
      l.submoduleCode,
      _subName(l.submoduleCode),
      l.topic,
      if (taskLabel != null) taskLabel,
      _instructorDisplay(l),
      for (final a in absentees) a.fullName,
    ].join(' ').toLowerCase();
    return haystack.contains(_search);
  }

  bool _matchesSearchRecovery(_RecoveryEntry r) {
    if (_search.isEmpty) return true;
    final taskLabel = _recoveryTaskLabels[r.key];
    final haystack = [
      'recupero',
      'm${_moduleLabel(r.moduleNumber)}',
      _moduleNameByNumber[r.moduleNumber] ?? '',
      r.submoduleCode ?? '',
      if (r.submoduleCode != null) _subName(r.submoduleCode!),
      if (taskLabel != null) taskLabel,
      for (final a in r.attendees) a.fullName,
    ].join(' ').toLowerCase();
    return haystack.contains(_search);
  }

  List<ScheduledLesson> get _filtered {
    final fromDay = _fDateFrom == null ? null : _dateOnly(_fDateFrom!);
    final toDay = _fDateTo == null ? null : _dateOnly(_fDateTo!);

    var list = _allLessons.where((l) {
      final d = _dateOnly(l.date);
      if (fromDay != null && d.isBefore(fromDay)) return false;
      if (toDay != null && d.isAfter(toDay)) return false;
      if (_fModule != null && l.moduleNumber != _fModule) return false;
      if (_fSubmodule != null && _normSub(l.submoduleCode) != _fSubmodule) return false;
      if (_fTaskId != null && l.taskId?.toString() != _fTaskId) return false;
      if (_fInstructorId != null &&
          l.instructorId != _fInstructorId &&
          l.instructorId2 != _fInstructorId) {
        return false;
      }
      if (_fType == 'teoria' && !l.isTheory) return false;
      if (_fType == 'pratica' && l.isTheory) return false;
      switch (_fStatus) {
        case _LogStatusFilter.all:
        case _LogStatusFilter.onlyLessons:
          break;
        case _LogStatusFilter.allPresent:
          if (_absentees(l).isNotEmpty) return false;
        case _LogStatusFilter.withAbsences:
          if (_absentees(l).isEmpty) return false;
        case _LogStatusFilter.onlyRecoveries:
          if (!_isOverPlan(l)) return false;
      }
      if (_fAbsentId != null && !_absentees(l).any((a) => a.id == _fAbsentId)) {
        return false;
      }
      return _matchesSearchLesson(l);
    }).toList();

    if (_fRecoveringId != null && _selected != null) {
      final stats = _attendanceService.computePerModuleStats(
          _selected!.id, _fRecoveringId!, _allLessons, modules: _typeInfo?.modules);
      final modsInRecupero = {
        for (final e in stats.entries) if ((e.value['toRecover'] ?? 0) > 0) e.key,
      };
      list = list.where((l) => modsInRecupero.contains(l.moduleNumber)).toList();
    }

    list.sort((a, b) {
      final c = b.date.compareTo(a.date);
      return c != 0 ? c : a.timeSlot.compareTo(b.timeSlot);
    });
    return list;
  }

  List<_RecoveryEntry> _buildRecoveryEntries(String courseId) {
    final records = _attendanceService.getRecoveriesForCourse(courseId);
    final groups = <String, List<AttendanceRecord>>{};
    for (final r in records) {
      final d = r.recoveryDate;
      if (d == null || r.recoveredModule == null) continue;
      final subKey = r.recoveredSubmodule != null ? _normSub(r.recoveredSubmodule!) : '';
      final key =
          '${d.toIso8601String().split('T').first}|${r.recoveredModule}|${r.recoveredType ?? ''}|$subKey';
      groups.putIfAbsent(key, () => []).add(r);
    }
    return groups.entries.map((entry) {
      final g = entry.value;
      final first = g.first;
      final ids = g.map((r) => r.attendeeId).toSet();
      final attendees = _attendees.where((a) => ids.contains(a.id)).toList()
        ..sort((a, b) => a.cognome.toLowerCase().compareTo(b.cognome.toLowerCase()));
      return _RecoveryEntry(
        key: entry.key,
        date: first.recoveryDate!,
        moduleNumber: first.recoveredModule!,
        type: first.recoveredType,
        submoduleCode: first.recoveredSubmodule,
        attendees: attendees,
        records: g,
      );
    }).toList();
  }

  List<_RecoveryEntry> get _filteredRecoveries {
    if (_fTaskId != null || _fInstructorId != null || _fAbsentId != null) return const [];
    if (_fStatus == _LogStatusFilter.onlyLessons ||
        _fStatus == _LogStatusFilter.allPresent ||
        _fStatus == _LogStatusFilter.withAbsences) {
      return const [];
    }
    final fromDay = _fDateFrom == null ? null : _dateOnly(_fDateFrom!);
    final toDay = _fDateTo == null ? null : _dateOnly(_fDateTo!);
    return _allRecoveries.where((r) {
      final d = _dateOnly(r.date);
      if (fromDay != null && d.isBefore(fromDay)) return false;
      if (toDay != null && d.isAfter(toDay)) return false;
      if (_fModule != null && r.moduleNumber != _fModule) return false;
      if (_fSubmodule != null &&
          (r.submoduleCode == null || _normSub(r.submoduleCode!) != _fSubmodule)) {
        return false;
      }
      if (_fType != null && r.type != _fType) return false;
      if (_fRecoveringId != null && !r.attendees.any((a) => a.id == _fRecoveringId)) {
        return false;
      }
      return _matchesSearchRecovery(r);
    }).toList();
  }

  List<_DayGroup> get _dayGroups {
    final byDay = <String, ({DateTime date, List<_LogEntry> entries})>{};
    final keyFmt = DateFormat('yyyy-MM-dd');

    void addEntry(_LogEntry e) {
      final d = _dateOnly(e.date);
      final k = keyFmt.format(d);
      byDay.putIfAbsent(k, () => (date: d, entries: <_LogEntry>[])).entries.add(e);
    }

    for (final l in _filtered) {
      addEntry(_LogEntry.lesson(l));
    }
    for (final r in _filteredRecoveries) {
      addEntry(_LogEntry.recovery(r));
    }

    final groups = <_DayGroup>[
      for (final e in byDay.entries)
        _DayGroup(
          date: e.value.date,
          key: e.key,
          entries: e.value.entries
            ..sort((a, b) {
              // Dentro il giorno: prima le lezioni in ordine 1ª..Nª ora, poi i recuperi.
              final aIsRec = a.recovery != null;
              final bIsRec = b.recovery != null;
              if (aIsRec != bIsRec) return aIsRec ? 1 : -1;
              if (!aIsRec) {
                return a.lesson!.timeSlot.compareTo(b.lesson!.timeSlot);
              }
              final mc = a.recovery!.moduleNumber.compareTo(b.recovery!.moduleNumber);
              if (mc != 0) return mc;
              return (a.recovery!.submoduleCode ?? '').compareTo(b.recovery!.submoduleCode ?? '');
            }),
        ),
    ]..sort((a, b) => b.date.compareTo(a.date));

    return groups;
  }

  String _formatDayTitle(DateTime date) {
    try {
      final s = DateFormat('EEEE d MMMM yyyy', 'it').format(date);
      return s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
    } catch (_) {
      return DateFormat('dd/MM/yyyy').format(date);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_courses.isEmpty) {
      return const Center(child: Text('Nessun corso assegnato', style: TextStyle(color: kTextDim)));
    }
    final groups = _dayGroups;
    final totalEntries = groups.fold<int>(0, (s, g) => s + g.entries.length);
    final allCollapsed =
        groups.isNotEmpty && groups.every((g) => _collapsedDays.contains(g.key));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeader(context, totalEntries, groups, allCollapsed),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: _filterBar(),
        ),
        const SizedBox(height: 12),
        const Divider(height: 1, color: kBorder),
        Expanded(
          child: groups.isEmpty
              ? const Center(
                  child: Text('Nessuna lezione trovata', style: TextStyle(color: kTextDim)))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
                  itemCount: groups.length,
                  itemBuilder: (_, i) => _dayGroupCard(groups[i]),
                ),
        ),
      ],
    );
  }

  Widget _buildHeader(
    BuildContext context,
    int totalEntries,
    List<_DayGroup> groups,
    bool allCollapsed,
  ) {
    final summaryText =
        '$totalEntries ${totalEntries == 1 ? 'voce' : 'voci'} · '
        '${groups.length} ${groups.length == 1 ? 'giorno' : 'giorni'}';
    final toggleBtn = groups.length > 1
        ? TextButton.icon(
            onPressed: () => setState(() {
              if (allCollapsed) {
                _collapsedDays.clear();
              } else {
                _collapsedDays
                  ..clear()
                  ..addAll(groups.map((g) => g.key));
              }
            }),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            ),
            icon: Icon(allCollapsed ? Icons.unfold_more : Icons.unfold_less, size: 16),
            label: Text(allCollapsed ? 'Espandi tutto' : 'Comprimi tutto',
                style: const TextStyle(fontSize: 12)),
          )
        : null;

    // Dentro il dialog di dettaglio corso (`fixedCourseId != null`) il titolo corso
    // è già nell'intestazione del dialog: mostriamo solo riepilogo e controllo compatto.
    if (widget.fixedCourseId != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                summaryText,
                style: const TextStyle(color: kTextDim, fontSize: 12),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (toggleBtn != null) toggleBtn,
          ],
        ),
      );
    }

    final courseSubtitle = [
      if (_selected != null) _selected!.title,
      if (_typeInfo != null && _typeInfo!.code.isNotEmpty) _typeInfo!.code,
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Storico lezioni',
                  style: Theme.of(context).textTheme.titleLarge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (courseSubtitle.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      courseSubtitle,
                      style: const TextStyle(color: kTextDim, fontSize: 12),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            flex: 0,
            child: Text(
              summaryText,
              style: const TextStyle(color: kTextDim, fontSize: 12),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (toggleBtn != null) ...[
            const SizedBox(width: 8),
            toggleBtn,
          ],
        ],
      ),
    );
  }

  /// Filtro con etichetta Text sopra il campo (mai InputDecoration.labelText).
  Widget _labeled(String label, Widget child, {double? width, int flex = 1}) {
    final col = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: kTextDim,
            fontSize: 11,
            fontWeight: FontWeight.w500,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),
        child,
      ],
    );
    return width != null ? SizedBox(width: width, child: col) : Expanded(flex: flex, child: col);
  }

  Widget _dropdown<T>({
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?>? onChanged,
  }) {
    return InputDecorator(
      decoration: const InputDecoration(
        isDense: true,
        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          isDense: true,
          dropdownColor: kSurface,
          style: const TextStyle(color: kText, fontSize: 12),
          icon: const Icon(Icons.keyboard_arrow_down, size: 18, color: kTextDim),
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }

  Widget _dateButton(
    String label,
    DateTime? value,
    ValueChanged<DateTime?> onChanged, {
    double? width,
  }) {
    final active = value != null;
    return _labeled(
      label,
      Material(
        color: const Color(0xFF183148),
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: value ?? DateTime.now(),
              firstDate: DateTime(2020),
              lastDate: DateTime(2100),
            );
            if (picked != null) onChanged(picked);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: active ? kPrimary : kBorder),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.calendar_today_outlined,
                  size: 14,
                  color: active ? kPrimary : kTextDim,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    active ? DateFormat('dd/MM/yyyy').format(value) : 'Tutte',
                    style: TextStyle(
                      color: active ? kText : kTextDim,
                      fontSize: 12,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (active) ...[
                  const SizedBox(width: 2),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => onChanged(null),
                    child: const Padding(
                      padding: EdgeInsets.all(2),
                      child: Icon(Icons.close, size: 14, color: kTextDim),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      width: width,
    );
  }

  Widget _typeToggle() {
    Widget pill(String label, String? val, Color accent) {
      final selected = _fType == val;
      return InkWell(
        onTap: () => setState(() => _fType = val),
        borderRadius: BorderRadius.circular(9),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? accent.withValues(alpha: 0.22) : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            border: selected ? Border.all(color: accent, width: 1.2) : null,
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: selected ? Colors.white : kTextDim,
              fontSize: 11.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: const Color(0xFF183148),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _fType != null ? kPrimary : kBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          pill('Tutti', null, kPrimary),
          pill('Teoria', 'teoria', kPrimary),
          pill('Pratica', 'pratica', kAccent),
        ],
      ),
    );
  }

  Widget _searchField() {
    return TextField(
      controller: _searchCtrl,
      style: const TextStyle(color: kText, fontSize: 12),
      decoration: InputDecoration(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        hintText: 'Sottomodulo, argomento, task, istruttore, frequentatore…',
        prefixIcon: const Icon(Icons.search, size: 17, color: kTextDim),
        prefixIconConstraints: const BoxConstraints(minWidth: 34, minHeight: 34),
        suffixIcon: _search.isEmpty
            ? null
            : IconButton(
                icon: const Icon(Icons.clear, size: 16, color: kTextDim),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                onPressed: _searchCtrl.clear,
              ),
      ),
    );
  }

  Widget _courseDropdown() {
    return _dropdown<String>(
      value: _selected?.id ?? _courses.first.id,
      items: _courses
          .map((c) => DropdownMenuItem(
                value: c.id,
                child: Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              ))
          .toList(),
      onChanged: (id) {
        if (id == null || id == _selected?.id) return;
        setState(() => _selected = _courses.firstWhere((c) => c.id == id));
        _clearFilters();
        _refresh();
      },
    );
  }

  Widget _moduleDropdown() {
    return _dropdown<int?>(
      value: _fModule,
      items: [
        const DropdownMenuItem(
            value: null, child: Text('— Tutti —', overflow: TextOverflow.ellipsis)),
        ...(_typeInfo?.modules ?? const <ModuleInfo>[]).map((m) => DropdownMenuItem(
              value: m.number,
              child: Text('M${m.displayCode} – ${m.name}',
                  maxLines: 1, overflow: TextOverflow.ellipsis),
            )),
      ],
      onChanged: (v) => setState(() {
        _fModule = v;
        _fSubmodule = null;
        _fTaskId = null;
      }),
    );
  }

  Widget _instructorDropdown() {
    return _dropdown<String?>(
      value: _fInstructorId,
      items: [
        const DropdownMenuItem(
            value: null, child: Text('— Tutti —', overflow: TextOverflow.ellipsis)),
        ..._instructors.map((i) => DropdownMenuItem(
              value: i.id,
              child: Text(i.fullName, maxLines: 1, overflow: TextOverflow.ellipsis),
            )),
      ],
      onChanged: (v) => setState(() => _fInstructorId = v),
    );
  }

  Widget _statusDropdown() {
    return _dropdown<_LogStatusFilter>(
      value: _fStatus,
      items: const [
        DropdownMenuItem(
            value: _LogStatusFilter.all,
            child: Text('— Tutti —', overflow: TextOverflow.ellipsis)),
        DropdownMenuItem(
            value: _LogStatusFilter.onlyLessons,
            child: Text('Solo lezioni', overflow: TextOverflow.ellipsis)),
        DropdownMenuItem(
            value: _LogStatusFilter.allPresent,
            child: Text('Tutti presenti', overflow: TextOverflow.ellipsis)),
        DropdownMenuItem(
            value: _LogStatusFilter.withAbsences,
            child: Text('Con assenti', overflow: TextOverflow.ellipsis)),
        DropdownMenuItem(
            value: _LogStatusFilter.onlyRecoveries,
            child: Text('Solo recuperi', overflow: TextOverflow.ellipsis)),
      ],
      onChanged: (v) {
        if (v != null) setState(() => _fStatus = v);
      },
    );
  }

  Widget _advancedToggleBtn() {
    final advCount = _advancedFilterCount;
    final highlighted = _showAdvancedFilters || advCount > 0;
    return Material(
      color: highlighted ? kPrimary.withValues(alpha: 0.14) : const Color(0xFF183148),
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => setState(() => _showAdvancedFilters = !_showAdvancedFilters),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: highlighted ? kPrimary : kBorder),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.tune, size: 15, color: highlighted ? kPrimary : kTextDim),
              const SizedBox(width: 6),
              Text(
                advCount > 0 ? 'Altri filtri ($advCount)' : 'Altri filtri',
                style: TextStyle(
                  color: highlighted ? kText : kTextDim,
                  fontSize: 12,
                  fontWeight: highlighted ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
              const SizedBox(width: 2),
              Icon(
                _showAdvancedFilters ? Icons.expand_less : Icons.expand_more,
                size: 16,
                color: highlighted ? kPrimary : kTextDim,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _resetBtn() {
    final active = _hasFilters;
    return TextButton.icon(
      onPressed: active ? _clearFilters : null,
      style: TextButton.styleFrom(
        foregroundColor: kPrimary,
        disabledForegroundColor: kTextDim.withValues(alpha: 0.45),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      icon: const Icon(Icons.filter_alt_off, size: 16),
      label: const Text('Azzera', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }

  Widget _advancedFiltersRow(bool wide) {
    final subField = _dropdown<String?>(
      value: _fSubmodule,
      items: [
        const DropdownMenuItem(
            value: null, child: Text('— Tutti —', overflow: TextOverflow.ellipsis)),
        ..._submodulesForFilter.map((s) => DropdownMenuItem(
              value: _normSub(s.code),
              child: Text('${s.code} – ${s.name}', maxLines: 1, overflow: TextOverflow.ellipsis),
            )),
      ],
      onChanged: _fModule == null
          ? null
          : (v) => setState(() {
                _fSubmodule = v;
                _fTaskId = null;
              }),
    );

    final taskField = _dropdown<String?>(
      value: _fTaskId,
      items: [
        const DropdownMenuItem(
            value: null, child: Text('— Tutti —', overflow: TextOverflow.ellipsis)),
        ..._tasksForFilter.map((t) => DropdownMenuItem(
              value: t.id.toString(),
              child: Text(
                t.name.isNotEmpty
                    ? 'Task ${t.programTaskId}: ${t.name}'
                    : 'Task ${t.programTaskId}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            )),
      ],
      onChanged: (v) => setState(() => _fTaskId = v),
    );

    final absentField = _dropdown<String?>(
      value: _fAbsentId,
      items: [
        const DropdownMenuItem(
            value: null, child: Text('— Nessuno —', overflow: TextOverflow.ellipsis)),
        ..._attendees.map((a) => DropdownMenuItem(
              value: a.id,
              child: Text(a.fullName, maxLines: 1, overflow: TextOverflow.ellipsis),
            )),
      ],
      onChanged: (v) => setState(() => _fAbsentId = v),
    );

    final recoveringField = _dropdown<String?>(
      value: _fRecoveringId,
      items: [
        const DropdownMenuItem(
            value: null, child: Text('— Nessuno —', overflow: TextOverflow.ellipsis)),
        ..._attendees.map((a) => DropdownMenuItem(
              value: a.id,
              child: Text(a.fullName, maxLines: 1, overflow: TextOverflow.ellipsis),
            )),
      ],
      onChanged: (v) => setState(() => _fRecoveringId = v),
    );

    if (wide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: 12,
        children: [
          _labeled('Sottomodulo', subField),
          _labeled('ID Task', taskField),
          _labeled('Frequentatore assente', absentField),
          _labeled('Frequentatore in recupero', recoveringField),
        ],
      );
    }
    return Wrap(
      spacing: 12,
      runSpacing: 10,
      children: [
        _labeled('Sottomodulo', subField, width: 220),
        _labeled('ID Task', taskField, width: 220),
        _labeled('Frequentatore assente', absentField, width: 220),
        _labeled('Frequentatore in recupero', recoveringField, width: 220),
      ],
    );
  }

  Widget _filterBar() {
    final showCourse = widget.fixedCourseId == null && _courses.length > 1;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kBorder),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 960;
          final dateW = constraints.maxWidth >= 1060 ? 156.0 : 144.0;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Riga 1: ricerca + corso/modulo + intervallo date.
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 12,
                  children: [
                    _labeled('Cerca', _searchField(), flex: showCourse ? 3 : 4),
                    if (showCourse) _labeled('Corso', _courseDropdown(), flex: 2),
                    _labeled('Modulo', _moduleDropdown(), flex: 3),
                    _dateButton('Dal', _fDateFrom, (d) => setState(() => _fDateFrom = d),
                        width: dateW),
                    _dateButton('Al', _fDateTo, (d) => setState(() => _fDateTo = d),
                        width: dateW),
                  ],
                )
              else
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  children: [
                    _labeled('Cerca', _searchField(), width: 260),
                    if (showCourse) _labeled('Corso', _courseDropdown(), width: 190),
                    _labeled('Modulo', _moduleDropdown(), width: 240),
                    _dateButton('Dal', _fDateFrom, (d) => setState(() => _fDateFrom = d),
                        width: 152),
                    _dateButton('Al', _fDateTo, (d) => setState(() => _fDateTo = d),
                        width: 152),
                  ],
                ),
              const SizedBox(height: 10),
              // Riga 2: istruttore, tipo T/P, stato, filtri avanzati e pulsante Azzera.
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 12,
                  children: [
                    _labeled('Istruttore', _instructorDropdown(), flex: 3),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Tipo',
                          style: TextStyle(
                            color: kTextDim,
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        _typeToggle(),
                      ],
                    ),
                    _labeled('Stato', _statusDropdown(), flex: 2),
                    _advancedToggleBtn(),
                    _resetBtn(),
                  ],
                )
              else
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  children: [
                    _labeled('Istruttore', _instructorDropdown(), width: 220),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Tipo',
                          style: TextStyle(
                            color: kTextDim,
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 4),
                        _typeToggle(),
                      ],
                    ),
                    _labeled('Stato', _statusDropdown(), width: 180),
                    _advancedToggleBtn(),
                    _resetBtn(),
                  ],
                ),
              if (_showAdvancedFilters) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Divider(height: 1, color: kBorder),
                ),
                _advancedFiltersRow(wide),
              ],
            ],
          );
        },
      ),
    );
  }

  String _fmtHours(num h) => h == h.truncate() ? '${h.toInt()}' : '$h';

  // Colonne fisse condivise da lezioni e recuperi dentro il giorno, così restano allineate.
  static const double _slotW = 96, _leadW = 158, _instrW = 190, _statusW = 210;

  Widget _chip(String text, Color color, {double size = 10}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: color, fontSize: size, fontWeight: FontWeight.bold),
        ),
      );

  Widget _typeChip(bool isPratica) => _chip(isPratica ? 'P' : 'T', isPratica ? kAccent : kPrimary);

  /// "M.. · codice   Nome sottomodulo" su una riga sola.
  Widget _subLine(int module, String? code) => Text.rich(
        TextSpan(children: [
          TextSpan(
            text: code != null ? 'M${_moduleLabel(module)} · $code' : 'M${_moduleLabel(module)}',
            style: const TextStyle(color: kText, fontSize: 12, fontWeight: FontWeight.w600),
          ),
          if (code != null && _subName(code).isNotEmpty)
            TextSpan(text: '   ${_subName(code)}', style: const TextStyle(color: kTextDim, fontSize: 11)),
        ]),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );

  Widget _sideText(String text, Color color) => Tooltip(
        message: text,
        child: Text(
          text,
          style: TextStyle(color: color, fontSize: 11),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );

  Widget _dayGroupCard(_DayGroup group) {
    final now = DateTime.now();
    final isToday =
        group.date.year == now.year && group.date.month == now.month && group.date.day == now.day;
    final expanded = !_collapsedDays.contains(group.key);

    var lessonCount = 0;
    var recoveryCount = 0;
    var absenceCount = 0;
    final modules = <String>{};
    for (final e in group.entries) {
      if (e.lesson != null) {
        lessonCount++;
        modules.add('M${_moduleLabel(e.lesson!.moduleNumber)}');
        absenceCount += _absentees(e.lesson!).length;
      } else if (e.recovery != null) {
        recoveryCount++;
        modules.add('M${_moduleLabel(e.recovery!.moduleNumber)}');
      }
    }

    final countLabel = [
      if (lessonCount > 0) '$lessonCount ${lessonCount == 1 ? 'ora' : 'ore'}',
      if (recoveryCount > 0) '$recoveryCount ${recoveryCount == 1 ? 'recupero' : 'recuperi'}',
    ].join(' · ');

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: kCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isToday ? kPrimary.withValues(alpha: 0.65) : kBorder,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: kSurface,
            child: InkWell(
              onTap: () => setState(() {
                if (!_collapsedDays.remove(group.key)) {
                  _collapsedDays.add(group.key);
                }
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                child: Row(
                  children: [
                    Icon(
                      Icons.calendar_today_outlined,
                      size: 14,
                      color: isToday ? kPrimary : kTextDim,
                    ),
                    const SizedBox(width: 8),
                    if (isToday) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: kPrimary,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          'OGGI',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            flex: 3,
                            child: Text(
                              _formatDayTitle(group.date),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: kText,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (modules.isNotEmpty) ...[
                            const SizedBox(width: 10),
                            Flexible(
                              flex: 2,
                              child: Text(
                                modules.join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: kTextDim,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    if (countLabel.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: kCard,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: kBorder),
                        ),
                        child: Text(
                          countLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: kTextDim,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    if (absenceCount > 0) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: kWarning.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: kWarning.withValues(alpha: 0.45)),
                        ),
                        child: Text(
                          '$absenceCount ${absenceCount == 1 ? 'assenza' : 'assenze'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: kWarning,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(width: 6),
                    Icon(
                      expanded ? Icons.expand_less : Icons.expand_more,
                      color: kTextDim,
                      size: 18,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (expanded) ...[
            const Divider(height: 1, color: kBorder),
            for (var i = 0; i < group.entries.length; i++) ...[
              if (i > 0) Divider(height: 1, color: kBorder.withValues(alpha: 0.5)),
              if (group.entries[i].lesson != null)
                _lessonRow(group.entries[i].lesson!)
              else
                _recoveryRow(group.entries[i].recovery!),
            ],
          ],
        ],
      ),
    );
  }

  Widget _slotCell(ScheduledLesson l) {
    final slotTime = _typeInfo?.schedule
        .slotsForWeekday(l.date.weekday)
        .where((t) => t.slot == l.timeSlot)
        .firstOrNull;
    final label = '${l.timeSlot}ª ora';
    return SizedBox(
      width: _slotW,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(color: kText, fontSize: 11.5, fontWeight: FontWeight.w600),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (slotTime != null)
            Text(
              '${slotTime.start}–${slotTime.end}',
              style: const TextStyle(color: kTextDim, fontSize: 10),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
    );
  }

  Widget _lessonRow(ScheduledLesson l) {
    final absentees = _absentees(l);
    final isPratica = l.type == 'pratica';
    final subInfo = _subInfo(l.submoduleCode);
    final task = (isPratica && l.taskId != null) ? _findTask(l.taskId) : null;
    final taskLabel = isPratica ? _refService.taskLabelFor(_typeInfo, l.taskId) : null;
    final num totalHours = task != null
        ? task.plannedHours
        : (subInfo == null ? 0 : (isPratica ? subInfo.practicalHours : subInfo.theoryHours));
    // n-esima ora della lezione in ordine cronologico; oltre il piano è un recupero.
    final ord = _ordinals[l.id] ?? 0;
    final over = totalHours > 0 && ord > totalHours;
    final accentBar =
        absentees.isNotEmpty ? kWarning : moduleColor(l.moduleNumber).withValues(alpha: 0.75);
    final instructorText = _instructorDisplay(l);
    final statusWidget = absentees.isEmpty
        ? _sideText('Tutti presenti', kAccent)
        : _sideText('Assenti: ${absentees.map((a) => a.cognome).join(', ')}', kWarning);

    return Container(
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: accentBar, width: 3)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: LayoutBuilder(
        builder: (context, c) {
          final wide = c.maxWidth >= 860;
          final leadWidget = SizedBox(
            width: _leadW,
            child: Row(
              children: [
                _typeChip(isPratica),
                if (totalHours > 0) ...[
                  const SizedBox(width: 6),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                      decoration: BoxDecoration(
                        color: kSurface,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: kBorder),
                      ),
                      child: Text(
                        '${over ? _fmtHours(totalHours) : ord}/${_fmtHours(totalHours)}h${over ? ' (rec.)' : ''}',
                        style: const TextStyle(
                            color: kTextDim, fontSize: 10, fontWeight: FontWeight.w600),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          );

          final subjectWidget = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _subLine(l.moduleNumber, l.submoduleCode),
              if (taskLabel != null)
                Text(
                  taskLabel,
                  style: const TextStyle(color: kTextDim, fontSize: 11),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          );

          if (wide) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _slotCell(l),
                const SizedBox(width: 8),
                leadWidget,
                const SizedBox(width: 8),
                Expanded(child: subjectWidget),
                const SizedBox(width: 12),
                SizedBox(width: _instrW, child: _sideText(instructorText, kTextDim)),
                const SizedBox(width: 12),
                SizedBox(width: _statusW, child: statusWidget),
              ],
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  _slotCell(l),
                  const SizedBox(width: 8),
                  leadWidget,
                  const SizedBox(width: 8),
                  Expanded(child: subjectWidget),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(child: _sideText(instructorText, kTextDim)),
                  const SizedBox(width: 12),
                  Expanded(child: statusWidget),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _recoveryRow(_RecoveryEntry r) {
    final isPratica = r.type == 'pratica';
    final taskLabel = _recoveryTaskLabels[r.key];
    final recByText = 'Recuperato da: ${r.attendees.map((a) => a.cognome).join(', ')}';

    return Container(
      decoration: const BoxDecoration(
        border: Border(left: BorderSide(color: kPrimary, width: 3)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: LayoutBuilder(
        builder: (context, c) {
          final wide = c.maxWidth >= 860;
          final slotWidget = const SizedBox(
            width: _slotW,
            child: Row(
              children: [
                Icon(Icons.replay, size: 13, color: kPrimary),
                SizedBox(width: 4),
                Flexible(
                  child: Text(
                    'Rec.',
                    style: TextStyle(color: kPrimary, fontSize: 11.5, fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          );

          final leadWidget = SizedBox(
            width: _leadW,
            child: Row(
              children: [
                Flexible(child: _chip('RECUPERO', kPrimary, size: 9.5)),
                if (r.type != null) ...[const SizedBox(width: 6), _typeChip(isPratica)],
              ],
            ),
          );

          final subjectWidget = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _subLine(r.moduleNumber, r.submoduleCode),
              if (taskLabel != null)
                Text(
                  taskLabel,
                  style: const TextStyle(color: kAccent, fontSize: 11),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          );

          if (wide) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                slotWidget,
                const SizedBox(width: 8),
                leadWidget,
                const SizedBox(width: 8),
                Expanded(child: subjectWidget),
                const SizedBox(width: 12),
                SizedBox(
                  width: _instrW + _statusW + 12,
                  child: _sideText(recByText, kPrimary),
                ),
              ],
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  slotWidget,
                  const SizedBox(width: 8),
                  leadWidget,
                  const SizedBox(width: 8),
                  Expanded(child: subjectWidget),
                ],
              ),
              const SizedBox(height: 6),
              _sideText(recByText, kPrimary),
            ],
          );
        },
      ),
    );
  }
}
