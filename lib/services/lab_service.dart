import 'dart:math' as math;

import '../models/course_models.dart';
import '../models/lab_models.dart';
import '../models/reference_models.dart';
import 'gh_db_service.dart';
import 'reference_service.dart';

class LabTaskRef {
  final CourseTypeInfo? courseType;
  final ModuleInfo module;
  final SubmoduleInfo submodule;
  final PracticalTask task;

  const LabTaskRef({
    this.courseType,
    required this.module,
    required this.submodule,
    required this.task,
  });
}

/// Voce di task nella navigazione per moduli: uno o più corsi (varianti) che
/// condividono lo stesso task nello stesso modulo.
class LabTaskGroup {
  final ModuleInfo module;
  final SubmoduleInfo submodule;
  final PracticalTask task;
  final List<({LabTaskRef ref, LabPlan? plan})> variants;

  const LabTaskGroup({
    required this.module,
    required this.submodule,
    required this.task,
    required this.variants,
  });
}

class LabTaskUsage {
  final LabTaskRef taskRef;
  final LabPlan plan;
  final int stations;
  final double rawQta;
  final String per;
  final double qtyForTask;

  const LabTaskUsage({
    required this.taskRef,
    required this.plan,
    required this.stations,
    required this.rawQta,
    required this.per,
    required this.qtyForTask,
  });
}

class LabItemNeed {
  final LabItem item;
  final double fabbisogno;
  final double giacenza;
  final double mancanza;
  final List<LabTaskUsage> usages;
  final bool missingFromCatalog;

  const LabItemNeed({
    required this.item,
    required this.fabbisogno,
    required this.giacenza,
    required this.mancanza,
    required this.usages,
    this.missingFromCatalog = false,
  });

  bool get isMissing => mancanza > 0;
}

class LabCourseNeed {
  final Course course;
  final CourseTypeInfo? courseType;
  final int attendeeCount;
  final int totalTasksCount;
  final int plannedTasksCount;
  final int draftPlansCount;
  final int typicalPerPostazione;
  final int typicalStations;
  final int minStations;
  final int maxStations;
  final List<LabTaskRef> missingPlanTasks;
  final List<LabItemNeed> items;

  const LabCourseNeed({
    required this.course,
    required this.courseType,
    required this.attendeeCount,
    required this.totalTasksCount,
    required this.plannedTasksCount,
    required this.draftPlansCount,
    required this.typicalPerPostazione,
    required this.typicalStations,
    required this.minStations,
    required this.maxStations,
    required this.missingPlanTasks,
    required this.items,
  });

  List<LabItemNeed> get missingItems =>
      items.where((i) => i.mancanza > 0).toList();

  int get missingItemsCount => items.where((i) => i.mancanza > 0).length;

  List<LabItemNeed> itemsForCategory(LabCategory category) => [
        for (final i in items)
          if (i.item.categoria == category) i,
      ];

  ({int total, int missing}) categoryStats(LabCategory category) {
    var total = 0;
    var missing = 0;
    for (final i in items) {
      if (i.item.categoria == category) {
        total++;
        if (i.isMissing) missing++;
      }
    }
    return (total: total, missing: missing);
  }
}

class LabCategoryStock {
  final LabCategory category;
  final int itemCount;
  /// Voci con giacenza > 0 (le unità sono miste: niente somma delle quantità).
  final int inStock;

  const LabCategoryStock({
    required this.category,
    required this.itemCount,
    required this.inStock,
  });
}

class LabCourseCoverage {
  final LabCourseNeed need;
  final int totalItems;
  final int coveredItems;
  final int missingItems;

  const LabCourseCoverage({
    required this.need,
    required this.totalItems,
    required this.coveredItems,
    required this.missingItems,
  });

  Course get course => need.course;

  /// Rapporto 0..1 di voci del fabbisogno coperte dalla giacenza; `null` se il corso non prevede materiali.
  double? get coverageRatio => totalItems == 0 ? null : coveredItems / totalItems;

  int? get coveragePercent =>
      coverageRatio == null ? null : (coverageRatio! * 100).round();
}

class LabShortageSummary {
  final LabItem item;
  final double totalMissing;
  final int courseCount;
  final bool missingFromCatalog;

  const LabShortageSummary({
    required this.item,
    required this.totalMissing,
    required this.courseCount,
    this.missingFromCatalog = false,
  });
}

class LabMostUsedItem {
  final LabItem item;
  final int planCount;
  final bool missingFromCatalog;

  const LabMostUsedItem({
    required this.item,
    required this.planCount,
    this.missingFromCatalog = false,
  });
}

class LabSummary {
  final List<LabCategoryStock> categories;
  final List<LabCourseCoverage> courses;
  final List<LabShortageSummary> topShortages;
  final List<LabMostUsedItem> mostUsedItems;

  const LabSummary({
    required this.categories,
    required this.courses,
    required this.topShortages,
    required this.mostUsedItems,
  });
}

class LabService {
  LabService({
    Future<void> Function(bool Function(Map<String, dynamic> doc) edit)? editDoc,
    Map<String, dynamic> Function()? readDoc,
    List<CourseTypeInfo> Function()? readCourseTypes,
  })  : _editDoc = editDoc,
        _readDoc = readDoc,
        _readCourseTypes = readCourseTypes;

  final _db = GhDbService();
  final Future<void> Function(bool Function(Map<String, dynamic> doc) edit)?
      _editDoc;
  final Map<String, dynamic> Function()? _readDoc;
  final List<CourseTypeInfo> Function()? _readCourseTypes;

  Map<String, dynamic> get _doc => _readDoc != null ? _readDoc() : _db.laboratorio;

  List<CourseTypeInfo> get _courseTypes =>
      _readCourseTypes != null ? _readCourseTypes() : ReferenceService().getCourseTypes();

  Future<void> _editLaboratorio(bool Function(Map<String, dynamic> doc) edit) =>
      (_editDoc ?? _db.editLaboratorio)(edit);

  static final _rng = math.Random.secure();

  static String newUuid() {
    final b = List<int>.generate(16, (_) => _rng.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    String hex(int v) => v.toRadixString(16).padLeft(2, '0');
    final s = [for (final x in b) hex(x)].join();
    return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20)}';
  }

  List<LabItem> getItems() {
    final raw = _doc['items'] as List? ?? const [];
    final list = [
      for (final r in raw)
        if (r is Map) LabItem.fromJson(Map<String, dynamic>.from(r)),
    ];
    list.sort((a, b) => a.nome.toLowerCase().compareTo(b.nome.toLowerCase()));
    return list;
  }

  Map<String, LabItem> getItemsMap() => {for (final i in getItems()) i.id: i};

  Map<String, LabPlan> getPiani() {
    final raw = _doc['piani'] as Map? ?? const {};
    return {
      for (final e in raw.entries)
        if (e.value is Map)
          '${e.key}': LabPlan.fromJson(Map<String, dynamic>.from(e.value as Map)),
    };
  }

  LabPlan? getPlan(int taskId) => getPiani()['$taskId'];

  static Map<String, int> countItemPlans(
    Map<String, LabPlan> piani, {
    bool includeDrafts = true,
  }) {
    final counts = <String, int>{};
    for (final p in piani.values) {
      if (!includeDrafts && p.bozza) continue;
      final usedInPlan = {
        for (final m in p.materiali)
          if (m.item.trim().isNotEmpty) m.item,
      };
      for (final id in usedInPlan) {
        counts[id] = (counts[id] ?? 0) + 1;
      }
    }
    return counts;
  }

  Map<String, int> itemUsageCounts({bool includeDrafts = true}) =>
      countItemPlans(getPiani(), includeDrafts: includeDrafts);

  int planCountForItem(String itemId, {bool includeDrafts = true}) =>
      itemUsageCounts(includeDrafts: includeDrafts)[itemId] ?? 0;

  bool isItemInUse(String itemId, {bool includeDrafts = true}) =>
      planCountForItem(itemId, includeDrafts: includeDrafts) > 0;

  LabTaskRef? findTaskById(int taskId, [CourseTypeInfo? preferredType]) {
    if (preferredType != null) {
      for (final m in preferredType.modules) {
        for (final s in m.submodules) {
          for (final t in s.practicalTasks) {
            if (t.id == taskId) {
              return LabTaskRef(
                courseType: preferredType,
                module: m,
                submodule: s,
                task: t,
              );
            }
          }
        }
      }
    }
    for (final ct in _courseTypes) {
      for (final m in ct.modules) {
        for (final s in m.submodules) {
          for (final t in s.practicalTasks) {
            if (t.id == taskId) {
              return LabTaskRef(
                courseType: ct,
                module: m,
                submodule: s,
                task: t,
              );
            }
          }
        }
      }
    }
    return null;
  }

  /// Mappa itemId → elenco dei task (con eventuale stato del piano) che lo usano.
  Map<String, List<({LabTaskRef ref, LabPlan plan})>> itemUsagesByItem({
    bool includeDrafts = true,
  }) {
    final piani = getPiani();
    final out = <String, List<({LabTaskRef ref, LabPlan plan})>>{};
    final seen = <int>{};
    for (final ct in _courseTypes) {
      for (final m in ct.modules) {
        for (final s in m.submodules) {
          for (final t in s.practicalTasks) {
            if (!seen.add(t.id)) continue;
            final plan = piani['${t.id}'];
            if (plan == null || (!includeDrafts && plan.bozza)) continue;
            final ref = LabTaskRef(
              courseType: ct,
              module: m,
              submodule: s,
              task: t,
            );
            final usedIds = {for (final mat in plan.materiali) mat.item};
            for (final id in usedIds) {
              out.putIfAbsent(id, () => []).add((ref: ref, plan: plan));
            }
          }
        }
      }
    }
    return out;
  }

  List<LabTaskRef> tasksUsingItem(String itemId, {bool includeDrafts = true}) {
    final piani = getPiani();
    final matchingIds = <int>{};
    for (final e in piani.entries) {
      if (!includeDrafts && e.value.bozza) continue;
      if (e.value.materiali.any((m) => m.item == itemId)) {
        final tid = int.tryParse(e.key);
        if (tid != null) matchingIds.add(tid);
      }
    }
    if (matchingIds.isEmpty) return const [];
    final out = <LabTaskRef>[];
    final seen = <int>{};
    for (final ct in _courseTypes) {
      for (final m in ct.modules) {
        for (final s in m.submodules) {
          for (final t in s.practicalTasks) {
            if (matchingIds.contains(t.id) && seen.add(t.id)) {
              out.add(LabTaskRef(
                courseType: ct,
                module: m,
                submodule: s,
                task: t,
              ));
            }
          }
        }
      }
    }
    return out;
  }

  List<({LabTaskRef ref, LabPlan plan})> allPlannedTasks({
    bool includeDrafts = true,
  }) {
    final piani = getPiani();
    final out = <({LabTaskRef ref, LabPlan plan})>[];
    final seen = <int>{};
    for (final ct in _courseTypes) {
      for (final m in ct.modules) {
        for (final s in m.submodules) {
          for (final t in s.practicalTasks) {
            final plan = piani['${t.id}'];
            if (plan != null &&
                (includeDrafts || !plan.bozza) &&
                seen.add(t.id)) {
              out.add((
                ref: LabTaskRef(
                  courseType: ct,
                  module: m,
                  submodule: s,
                  task: t,
                ),
                plan: plan,
              ));
            }
          }
        }
      }
    }
    return out;
  }

  Future<LabItem> saveItem(LabItem item) async =>
      (await saveItems([item])).single;

  /// Salva più dotazioni in un'unica chiamata `_editLaboratorio`, facendo
  /// merge per `id` (aggiorna le esistenti, aggiunge le nuove) ed eliminando
  /// eventuali voci in [deleteIds].
  Future<List<LabItem>> saveItems(
    List<LabItem> items, {
    Iterable<String> deleteIds = const [],
  }) async {
    final toDelete = {
      for (final id in deleteIds)
        if (id.trim().isNotEmpty) id.trim(),
    };
    final normalized = [
      for (final it in items)
        it.copyWith(id: it.id.trim().isEmpty ? newUuid() : it.id.trim()),
    ];
    if (normalized.isEmpty && toDelete.isEmpty) return const [];

    await _editLaboratorio((doc) {
      final piani = doc['piani'] as Map? ?? const {};
      for (final delId in toDelete) {
        var usedIn = 0;
        for (final v in piani.values) {
          if (v is! Map) continue;
          final mats = v['materiali'] as List? ?? const [];
          if (mats.any((m) => m is Map && m['item'] == delId)) {
            usedIn++;
          }
        }
        if (usedIn > 0) {
          throw StateError(
            'Impossibile eliminare: articolo usato in $usedIn ${usedIn == 1 ? 'piano' : 'piani'}.',
          );
        }
      }

      final existing = [
        for (final r in doc['items'] as List? ?? const [])
          if (r is Map) Map<String, dynamic>.from(r),
      ];
      final beforeLen = existing.length;
      if (toDelete.isNotEmpty) {
        existing.removeWhere((e) => toDelete.contains(e['id']));
      }
      var changed = existing.length != beforeLen;

      for (final next in normalized) {
        final idx = existing.indexWhere((e) => e['id'] == next.id);
        final json = next.toJson();
        if (idx >= 0) {
          final prev = existing[idx];
          for (final e in prev.entries) {
            if (!LabItem.knownKeys.contains(e.key) && !json.containsKey(e.key)) {
              json[e.key] = e.value;
            }
          }
          existing[idx] = json;
        } else {
          existing.add(json);
        }
        changed = true;
      }
      if (!changed) return false;
      doc['items'] = existing;
      return true;
    });
    return normalized;
  }

  Future<void> deleteItem(String itemId) async {
    await _editLaboratorio((doc) {
      final piani = doc['piani'] as Map? ?? const {};
      var usedIn = 0;
      for (final v in piani.values) {
        if (v is! Map) continue;
        final mats = v['materiali'] as List? ?? const [];
        if (mats.any((m) => m is Map && m['item'] == itemId)) {
          usedIn++;
        }
      }
      if (usedIn > 0) {
        throw StateError(
            'Impossibile eliminare: articolo usato in $usedIn ${usedIn == 1 ? 'piano' : 'piani'}.');
      }
      final items = [
        for (final r in doc['items'] as List? ?? const [])
          if (r is Map) Map<String, dynamic>.from(r),
      ];
      final before = items.length;
      items.removeWhere((e) => e['id'] == itemId);
      if (items.length == before) return false;
      doc['items'] = items;
      return true;
    });
  }

  static String _today() {
    final now = DateTime.now();
    return '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  /// [newRev] false = modifica senza nuova revisione: restano rev e data.
  /// Se [rev] è specificato (>= 0), sovrascrive [newRev]; la data diventa oggi
  /// solo se la revisione cambia o il piano è nuovo, altrimenti resta quella di prima.
  Future<LabPlan> savePlan(
    int taskId,
    LabPlan draft, {
    bool newRev = true,
    int? rev,
  }) async {
    late LabPlan saved;
    await _editLaboratorio((doc) {
      final piani = Map<String, dynamic>.from(doc['piani'] as Map? ?? const {});
      final key = '$taskId';
      final rawPrev = piani[key];
      final prev = rawPrev is Map ? rawPrev : null;
      final prevRev = prev != null ? ((prev['rev'] as num?)?.toInt() ?? 0) : 0;
      final prevAgg = prev != null ? prev['agg'] as String? : null;
      // Primo salvataggio = rev. 0, come il registro del materiale.
      final nextRev = rev != null
          ? (rev < 0 ? 0 : rev)
          : (prev != null && newRev ? prevRev + 1 : prevRev);
      final changed = prev == null || nextRev != prevRev;
      saved = draft.copyWith(
        perPostazione: draft.perPostazione < 1 ? 1 : draft.perPostazione,
        rev: nextRev,
        agg: changed || prevAgg == null ? _today() : prevAgg,
      );
      piani[key] = saved.toJson();
      doc['piani'] = piani;
      return true;
    });
    return saved;
  }

  /// Approva in un solo salvataggio le bozze dei task indicati; [newRev] alza
  /// revisione e data di ciascuna. Restituisce quante ne ha approvate.
  Future<int> approvePlans(Iterable<int> taskIds, {required bool newRev}) async {
    var n = 0;
    final ids = {for (final id in taskIds) '$id'};
    await _editLaboratorio((doc) {
      n = 0;
      final piani = Map<String, dynamic>.from(doc['piani'] as Map? ?? const {});
      for (final k in ids) {
        final p = piani[k];
        if (p is! Map || p['bozza'] != true) continue;
        piani[k] = {
          ...Map<String, dynamic>.from(p),
          'bozza': false,
          if (newRev) 'rev': ((p['rev'] as num?)?.toInt() ?? 0) + 1,
          if (newRev) 'agg': _today(),
        };
        n++;
      }
      doc['piani'] = piani;
      return n > 0;
    });
    return n;
  }

  /// Massimo di frequentatori per istruttore nella pratica: le classi più
  /// grandi si dividono in gruppi che si alternano sulle stesse postazioni.
  static const maxPracticeGroup = 15;

  /// Arrotondamento per eccesso delle postazioni, con `perPostazione` minimo 1.
  static int computeStations(int attendeeCount, int perPostazione) {
    if (attendeeCount <= 0) return 0;
    final step = perPostazione < 1 ? 1 : perPostazione;
    return (attendeeCount + step - 1) ~/ step;
  }

  /// Elenco ordinato (modulo / sottomodulo / task) dei task pratici di [courseType].
  static List<LabTaskRef> tasksForCourseType(CourseTypeInfo courseType) => [
        for (final m in courseType.modules)
          for (final s in m.submodules)
            for (final t in s.practicalTasks)
              LabTaskRef(
                courseType: courseType,
                module: m,
                submodule: s,
                task: t,
              ),
      ];

  /// Raggruppa i task pratici di [courseTypes] per modulo ([ModuleInfo.displayCode])
  /// nell'ordine della biblioteca. Task con lo stesso nome nello stesso modulo
  /// su più tipi corso vengono uniti in un'unica riga, ordinati per sottomodulo e
  /// numero (`programTaskId`).
  static List<(ModuleInfo, List<LabTaskGroup>)> groupTasksByModule(
    List<CourseTypeInfo> courseTypes,
    Map<String, LabPlan> piani, {
    bool Function(LabTaskRef ref, LabPlan? plan)? where,
  }) {
    final seenTaskIds = <int>{};
    final mods = <String,
        (ModuleInfo, Map<String, List<({LabTaskRef ref, LabPlan? plan})>>)>{};

    for (final ct in courseTypes) {
      for (final m in ct.modules) {
        for (final s in m.submodules) {
          for (final t in s.practicalTasks) {
            if (!seenTaskIds.add(t.id)) continue;
            final ref = LabTaskRef(
              courseType: ct,
              module: m,
              submodule: s,
              task: t,
            );
            final plan = piani['${t.id}'];
            if (where != null && !where(ref, plan)) continue;

            final modEntry = mods.putIfAbsent(
              m.displayCode,
              () => (m, <String, List<({LabTaskRef ref, LabPlan? plan})>>{}),
            );
            final buckets = modEntry.$2;
            final normName =
                t.name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
            var key = normName.isEmpty ? 'id:${t.id}' : normName;
            if (normName.isNotEmpty &&
                (buckets[key]?.any((v) => v.ref.courseType?.id == ct.id) ??
                    false)) {
              key = '$normName#${t.id}';
            }
            buckets.putIfAbsent(key, () => []).add((ref: ref, plan: plan));
          }
        }
      }
    }

    final result = <(ModuleInfo, List<LabTaskGroup>)>[];
    for (final (m, buckets) in mods.values) {
      final groups = <LabTaskGroup>[];
      for (final list in buckets.values) {
        final rep = list.reduce((a, b) {
          final sc =
              compareMaterialCode(a.ref.submodule.code, b.ref.submodule.code);
          if (sc != 0) return sc <= 0 ? a : b;
          final pc =
              a.ref.task.programTaskId.compareTo(b.ref.task.programTaskId);
          return pc <= 0 ? a : b;
        });
        groups.add(LabTaskGroup(
          module: rep.ref.module,
          submodule: rep.ref.submodule,
          task: rep.ref.task,
          variants: list,
        ));
      }
      groups.sort((a, b) {
        final sc = compareMaterialCode(a.submodule.code, b.submodule.code);
        if (sc != 0) return sc;
        final pc = a.task.programTaskId.compareTo(b.task.programTaskId);
        if (pc != 0) return pc;
        return a.task.id.compareTo(b.task.id);
      });
      result.add((m, groups));
    }
    result.sort((a, b) => compareMaterialCode(a.$1.displayCode, b.$1.displayCode));
    return result;
  }

  /// Codice identificativo del data module (DMC) in stile S1000D:
  /// `DMC-SMAM-<CODICE TIPO CORSO>-<sottomodulo con trattini>-T<programTaskId 2 cifre>-<rev 2 cifre>`.
  static String dataModuleCode(LabTaskRef taskRef, {int rev = 1}) {
    final rawCourse =
        (taskRef.courseType?.code ?? taskRef.courseType?.id ?? 'SMAM')
            .trim()
            .toUpperCase();
    final courseCode =
        rawCourse.isEmpty ? 'SMAM' : rawCourse.replaceAll(RegExp(r'\s+'), '-');
    final subCode = taskRef.submodule.code
        .trim()
        .replaceAll('.', '-')
        .replaceAll(RegExp(r'\s+'), '-')
        .toUpperCase();
    final taskPart = 'T${taskRef.task.programTaskId.toString().padLeft(2, '0')}';
    final revPart = (rev < 0 ? 0 : rev).toString().padLeft(2, '0');
    return 'DMC-SMAM-$courseCode-$subCode-$taskPart-$revPart';
  }

  static ({LabItem item, bool missing}) _resolveCatalogItem(
    String id,
    Map<String, LabItem> itemsMap,
    Map<String, ({LabItem item, bool missing})> cache,
  ) =>
      cache.putIfAbsent(id, () {
        final found = itemsMap[id];
        if (found != null) return (item: found, missing: false);
        return (
          item: LabItem(
            id: id,
            nome: 'Articolo non in catalogo ($id)',
            categoria: LabCategory.attrezzo,
          ),
          missing: true,
        );
      });

  /// Calcolo puro e testabile del fabbisogno di laboratorio di un corso.
  static LabCourseNeed computeCourseNeed({
    required Course course,
    required CourseTypeInfo? courseType,
    required List<LabItem> items,
    required Map<String, LabPlan> piani,
    bool includeDrafts = true,
  }) {
    final n = course.attendeeIds.length;
    // Gruppi da massimo 15 che si alternano: postazioni e riusabili per un
    // gruppo, i consumabili per tutti i gruppi.
    final group = math.min(n, maxPracticeGroup);
    final groups = n == 0 ? 0 : (n + maxPracticeGroup - 1) ~/ maxPracticeGroup;
    final itemsMap = {for (final i in items) i.id: i};
    final missingPlanTasks = <LabTaskRef>[];
    final usagesByItem = <String, List<LabTaskUsage>>{};
    final needByItem = <String, double>{};
    final catalogCache = <String, ({LabItem item, bool missing})>{};
    final perPostCounts = <int, int>{};

    var totalTasks = 0;
    var plannedTasks = 0;
    var draftPlans = 0;
    int? minSt;
    int? maxSt;

    ({LabItem item, bool missing}) resolveItem(String id) =>
        _resolveCatalogItem(id, itemsMap, catalogCache);

    for (final m in courseType?.modules ?? const <ModuleInfo>[]) {
      for (final s in m.submodules) {
        for (final t in s.practicalTasks) {
          totalTasks++;
          final taskRef = LabTaskRef(
            courseType: courseType,
            module: m,
            submodule: s,
            task: t,
          );
          final rawPlan = piani['${t.id}'];
          final plan =
              (rawPlan != null && !includeDrafts && rawPlan.bozza)
                  ? null
                  : rawPlan;
          if (plan == null) {
            missingPlanTasks.add(taskRef);
            continue;
          }
          plannedTasks++;
          if (plan.bozza) draftPlans++;
          final effectivePerPost = plan.perPostazione < 1 ? 1 : plan.perPostazione;
          perPostCounts[effectivePerPost] =
              (perPostCounts[effectivePerPost] ?? 0) + 1;
          final stations = computeStations(group, effectivePerPost);
          minSt = minSt == null ? stations : math.min(minSt, stations);
          maxSt = maxSt == null ? stations : math.max(maxSt, stations);

          // Somma eventuali righe duplicate dello stesso articolo nello stesso task.
          final taskTotals = <String, double>{};
          final taskSampleMat = <String, LabMaterial>{};
          for (final mat in plan.materiali) {
            final consumable = resolveItem(mat.item).item.categoria.isConsumable;
            final mult = mat.isPerFrequentatore
                ? (consumable ? n : group)
                : (consumable ? stations * groups : stations);
            final qty = mat.qta * mult;
            taskTotals[mat.item] = (taskTotals[mat.item] ?? 0) + qty;
            taskSampleMat.putIfAbsent(mat.item, () => mat);
          }

          for (final entry in taskTotals.entries) {
            final itemId = entry.key;
            final taskQty = entry.value;
            final resolved = resolveItem(itemId);
            final sample = taskSampleMat[itemId]!;

            usagesByItem.putIfAbsent(itemId, () => []).add(LabTaskUsage(
                  taskRef: taskRef,
                  plan: plan,
                  stations: stations,
                  rawQta: sample.qta,
                  per: sample.per,
                  qtyForTask: taskQty,
                ));

            if (resolved.item.categoria.isConsumable) {
              needByItem[itemId] = (needByItem[itemId] ?? 0) + taskQty;
            } else {
              needByItem[itemId] = math.max(needByItem[itemId] ?? 0, taskQty);
            }
          }
        }
      }
    }

    var typicalPerPost = 2;
    var bestFreq = -1;
    for (final e in perPostCounts.entries) {
      if (e.value > bestFreq || (e.value == bestFreq && e.key < typicalPerPost)) {
        bestFreq = e.value;
        typicalPerPost = e.key;
      }
    }
    final typicalStations = computeStations(group, typicalPerPost);

    final resultItems = <LabItemNeed>[
      for (final e in needByItem.entries)
        () {
          final resolved = resolveItem(e.key);
          final fab = e.value;
          final giac = resolved.item.giacenza;
          final manc = math.max(0.0, fab - giac);
          return LabItemNeed(
            item: resolved.item,
            fabbisogno: fab,
            giacenza: giac,
            mancanza: manc,
            usages: usagesByItem[e.key] ?? const [],
            missingFromCatalog: resolved.missing,
          );
        }(),
    ]..sort((a, b) {
        final am = a.mancanza > 0 ? 0 : 1;
        final bm = b.mancanza > 0 ? 0 : 1;
        if (am != bm) return am.compareTo(bm);
        if (a.mancanza != b.mancanza) return b.mancanza.compareTo(a.mancanza);
        if (a.fabbisogno != b.fabbisogno) {
          return b.fabbisogno.compareTo(a.fabbisogno);
        }
        return a.item.nome.toLowerCase().compareTo(b.item.nome.toLowerCase());
      });

    return LabCourseNeed(
      course: course,
      courseType: courseType,
      attendeeCount: n,
      totalTasksCount: totalTasks,
      plannedTasksCount: plannedTasks,
      draftPlansCount: draftPlans,
      typicalPerPostazione: typicalPerPost,
      typicalStations: typicalStations,
      minStations: minSt ?? typicalStations,
      maxStations: maxSt ?? typicalStations,
      missingPlanTasks: missingPlanTasks,
      items: resultItems,
    );
  }

  LabCourseNeed courseNeed(Course course, {bool includeDrafts = true}) {
    final effectiveType = ReferenceService().getEffectiveCourseType(
      course.courseTypeId,
      course.extensionTypeId,
      course.mamlCombinationId,
    );
    return computeCourseNeed(
      course: course,
      courseType: effectiveType,
      items: getItems(),
      piani: getPiani(),
      includeDrafts: includeDrafts,
    );
  }

  /// Calcolo puro e testabile dei dati di sintesi (consistenze, copertura corsi
  /// attivi/programmati, carenze aggregate e articoli più usati nei piani).
  static LabSummary computeSummary({
    required List<LabItem> items,
    required Map<String, LabPlan> piani,
    required List<Course> courses,
    required CourseTypeInfo? Function(Course course) courseTypeFor,
    bool includeDrafts = true,
    int topLimit = 10,
  }) {
    // 1) Consistenza per categoria
    final catCounts = {for (final c in LabCategory.values) c: 0};
    final catInStock = {for (final c in LabCategory.values) c: 0};
    for (final it in items) {
      catCounts[it.categoria] = catCounts[it.categoria]! + 1;
      if (it.giacenza > 0) catInStock[it.categoria] = catInStock[it.categoria]! + 1;
    }
    final categories = [
      for (final c in LabCategory.values)
        LabCategoryStock(
          category: c,
          itemCount: catCounts[c]!,
          inStock: catInStock[c]!,
        ),
    ];

    // 2) Copertura dei corsi attivi o programmati (riusa computeCourseNeed)
    final openCourses = [
      for (final c in courses)
        if (c.courseStatus == CourseStatus.active ||
            c.courseStatus == CourseStatus.planning)
          c,
    ];
    final coverages = <LabCourseCoverage>[];
    final shortageTotals = <String, double>{};
    final shortageCourses = <String, int>{};
    final shortageItems = <String, ({LabItem item, bool missing})>{};

    for (final c in openCourses) {
      final need = computeCourseNeed(
        course: c,
        courseType: courseTypeFor(c),
        items: items,
        piani: piani,
        includeDrafts: includeDrafts,
      );
      final totalItems = need.items.length;
      final missingItems = need.missingItemsCount;
      final coveredItems = totalItems - missingItems;
      coverages.add(LabCourseCoverage(
        need: need,
        totalItems: totalItems,
        coveredItems: coveredItems,
        missingItems: missingItems,
      ));

      // 3) Aggregazione carenze sui corsi attivi e programmati
      for (final r in need.items) {
        if (!r.isMissing) continue;
        final id = r.item.id;
        shortageTotals[id] = roundLabQty((shortageTotals[id] ?? 0) + r.mancanza);
        shortageCourses[id] = (shortageCourses[id] ?? 0) + 1;
        shortageItems[id] = (item: r.item, missing: r.missingFromCatalog);
      }
    }

    coverages.sort((a, b) {
      final aActive = a.course.courseStatus == CourseStatus.active ? 0 : 1;
      final bActive = b.course.courseStatus == CourseStatus.active ? 0 : 1;
      if (aActive != bActive) return aActive.compareTo(bActive);
      final aCov = a.coverageRatio ?? 2.0;
      final bCov = b.coverageRatio ?? 2.0;
      final cCov = aCov.compareTo(bCov);
      if (cCov != 0) return cCov;
      if (a.missingItems != b.missingItems) {
        return b.missingItems.compareTo(a.missingItems);
      }
      return a.course.title.toLowerCase().compareTo(b.course.title.toLowerCase());
    });

    final shortages = [
      for (final e in shortageTotals.entries)
        LabShortageSummary(
          item: shortageItems[e.key]!.item,
          totalMissing: e.value,
          courseCount: shortageCourses[e.key]!,
          missingFromCatalog: shortageItems[e.key]!.missing,
        ),
    ]..sort((a, b) {
        final cmp = b.totalMissing.compareTo(a.totalMissing);
        if (cmp != 0) return cmp;
        final cc = b.courseCount.compareTo(a.courseCount);
        if (cc != 0) return cc;
        return a.item.nome.toLowerCase().compareTo(b.item.nome.toLowerCase());
      });

    // 4) Articoli più usati nei piani
    final itemsMap = {for (final i in items) i.id: i};
    final cache = <String, ({LabItem item, bool missing})>{};
    final planCounts = countItemPlans(piani, includeDrafts: includeDrafts);
    final mostUsed = [
      for (final e in planCounts.entries)
        () {
          final resolved = _resolveCatalogItem(e.key, itemsMap, cache);
          return LabMostUsedItem(
            item: resolved.item,
            planCount: e.value,
            missingFromCatalog: resolved.missing,
          );
        }(),
    ]..sort((a, b) {
        final cmp = b.planCount.compareTo(a.planCount);
        if (cmp != 0) return cmp;
        return a.item.nome.toLowerCase().compareTo(b.item.nome.toLowerCase());
      });

    final limit = topLimit < 0 ? 0 : topLimit;
    return LabSummary(
      categories: categories,
      courses: coverages,
      topShortages: shortages.take(limit).toList(),
      mostUsedItems: mostUsed.take(limit).toList(),
    );
  }

  LabSummary summary({
    required List<Course> courses,
    CourseTypeInfo? Function(Course course)? courseTypeFor,
    bool includeDrafts = true,
    int topLimit = 10,
  }) {
    final ref = ReferenceService();
    return computeSummary(
      items: getItems(),
      piani: getPiani(),
      courses: courses,
      courseTypeFor: courseTypeFor ??
          (c) => ref.getEffectiveCourseType(
                c.courseTypeId,
                c.extensionTypeId,
                c.mamlCombinationId,
              ),
      includeDrafts: includeDrafts,
      topLimit: topLimit,
    );
  }
}
