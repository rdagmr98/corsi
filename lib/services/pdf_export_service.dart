import 'dart:math' as math;

import 'package:flutter/services.dart' show Uint8List, rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/course_models.dart';
import '../models/grade_models.dart';
import '../models/lab_models.dart';
import '../utils/pdf_download.dart';
import '../models/reference_models.dart';
import '../models/schedule_models.dart';
import '../models/user_models.dart';
import 'attendance_service.dart';
import 'conferimento.dart';
import 'currency_loss_service.dart' show daaOn, goOn;
import 'grade_service.dart';
import 'kpi_service.dart';
import 'lab_service.dart';

class PdfExportService {
  static final _dateFmt = DateFormat('dd/MM/yyyy');

  static Future<void> downloadCourseReport({
    required Course course,
    required CourseTypeInfo? typeInfo,
    required List<ScheduledLesson> lessons,
    required List<AppUser> attendees,
    required List<AppUser> instructors,
    required GradeService gradeService,
    required AttendanceService attendanceService,
    List<AppUser> directors = const [],
    String? filename,
  }) async =>
      downloadPdf(
          await courseReportPdf(
            course: course,
            typeInfo: typeInfo,
            lessons: lessons,
            attendees: attendees,
            instructors: instructors,
            gradeService: gradeService,
            attendanceService: attendanceService,
            directors: directors,
          ),
          filename ?? '${course.title.replaceAll(' ', '_')}_report.pdf');

  /// Registro del corso (lezioni, istruttori, voti, presenze): archivio alla
  /// chiusura e PDF del backup settimanale.
  static Future<Uint8List> courseReportPdf({
    required Course course,
    required CourseTypeInfo? typeInfo,
    required List<ScheduledLesson> lessons,
    required List<AppUser> attendees,
    required List<AppUser> instructors,
    required GradeService gradeService,
    required AttendanceService attendanceService,
    List<AppUser> directors = const [],
  }) async {
    final doc = pw.Document(title: _pdfSafe('Archivio ${course.title}'));
    final confirmedLessons = lessons
        .where((l) => l.confirmed && l.timeSlot > 0)
        .toList()
      ..sort((a, b) {
        final dc = a.date.compareTo(b.date);
        return dc != 0 ? dc : a.timeSlot.compareTo(b.timeSlot);
      });

    final instructorMap = {for (final i in instructors) i.id: i};
    final modules = typeInfo?.modules ?? [];
    final modMap = {for (final m in modules) m.number: m};

    // Istruttori che hanno davvero insegnato nel corso (ogni slot = 1 h),
    // non tutti quelli dell'app.
    final taught = <String, ({int t, int p})>{};
    for (final l in confirmedLessons) {
      for (final id in {l.instructorId, l.instructorId2}) {
        if (id == null || !instructorMap.containsKey(id)) continue;
        final h = taught[id] ?? (t: 0, p: 0);
        taught[id] = l.isTheory ? (t: h.t + 1, p: h.p) : (t: h.t, p: h.p + 1);
      }
    }
    int byName(AppUser a, AppUser b) =>
        a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase());
    final teachers = instructors.where((i) => taught.containsKey(i.id)).toList()
      ..sort(byName);
    final roster = [...attendees]..sort(byName);

    final logo = pw.MemoryImage(
        (await rootBundle.load('assets/images/smam_logo.png')).buffer.asUint8List());
    final footer = _footer(course.title);

    _addLessonsPages(doc, confirmedLessons, modMap, instructorMap, footer);
    _addInstructorsPage(doc, course, confirmedLessons, teachers, taught, gradeService, footer);
    _addGradesPages(doc, course, roster, modules, gradeService, footer);
    _addGradeDetailPages(doc, course, roster, modMap, gradeService, footer);
    _addAttendancePage(doc, course, roster, modules, lessons, attendanceService, footer);
    // Copertina per ultima, inserita in testa: il suo indice elenca i
    // segnalibri delle sezioni appena impaginate (solo quelle presenti).
    doc.addPage(
        _coverPage(course, typeInfo, confirmedLessons, roster, directors,
            teachers, logo, footer, doc.document.outline.outlines.toList()),
        index: 0);

    return doc.save();
  }

  /// Programma settimanale A4 portrait (1 pagina): DATA (2 righe) / ORARIO /
  /// Sottomodulo / Istruttore (1 o 2 nomi). Niente tabella frequentatori.
  static Future<void> downloadWeeklySchedule({
    required Course course,
    required CourseTypeInfo? typeInfo,
    required DateTime weekStart,
    required List<ScheduledLesson> weekLessons,
    required List<SlotNote> weekNotes,
    required Map<String, AppUser> instructors,
    required List<AppUser> directors,
    required Map<String, String> subNames,
    List<AppUser> attendees = const [], // compat call-site; non stampati
  }) async {
    final weekEnd = weekStart.add(const Duration(days: 6));
    final weekdayFmt = DateFormat('EEEE', 'it');
    final dateOnlyFmt = DateFormat('dd/MM/yyyy');
    final slots = typeInfo?.schedule.mondayThursday ?? const <TimeSlot>[];
    final regular = weekLessons.where((l) => l.timeSlot > 0).toList();
    final recovery = weekLessons.where((l) => l.timeSlot == 0).toList();

    String lessonTopic(ScheduledLesson l) {
      final nc = l.submoduleCode;
      final name = subNames[nc];
      if (name != null && name.isNotEmpty) {
        return _pdfSafe('$nc - $name');
      }
      return _pdfSafe(l.topic.isNotEmpty ? l.topic : nc);
    }

    String personLabel(String? id) {
      if (id == null) return '';
      final u = instructors[id];
      if (u == null) return '';
      return _pdfSafe(u.fullName);
    }

    String instructorLabel(ScheduledLesson l) {
      final a = personLabel(l.instructorId);
      final b = personLabel(l.instructorId2);
      if (a.isEmpty) return b;
      if (b.isEmpty) return a;
      return '$a\n$b';
    }

    final dayGroups =
        <({String weekday, String date, List<List<String>> rows})>[];
    for (var i = 0; i < 5; i++) {
      final day = weekStart.add(Duration(days: i));
      final daySlots = typeInfo?.schedule.slotsForWeekday(day.weekday) ?? slots;
      final rows = <List<String>>[];
      for (final slot in daySlots) {
        if (day.weekday == DateTime.friday && slot.slot > 3) continue;
        final lesson = regular
            .where((l) =>
                l.date.year == day.year &&
                l.date.month == day.month &&
                l.date.day == day.day &&
                l.timeSlot == slot.slot)
            .firstOrNull;
        final note = weekNotes
            .where((n) =>
                n.date.year == day.year &&
                n.date.month == day.month &&
                n.date.day == day.day &&
                n.timeSlot == slot.slot)
            .firstOrNull;
        rows.add([
          '${slot.start} - ${slot.end}',
          lesson != null ? lessonTopic(lesson) : _pdfSafe(note?.text ?? ''),
          lesson != null ? instructorLabel(lesson) : '',
        ]);
      }
      for (final rec in recovery.where((l) =>
          l.date.year == day.year &&
          l.date.month == day.month &&
          l.date.day == day.day)) {
        rows.add(['Recupero', lessonTopic(rec), instructorLabel(rec)]);
      }
      if (rows.isEmpty) continue;
      dayGroups.add((
        weekday: _pdfSafe(weekdayFmt.format(day)),
        date: dateOnlyFmt.format(day),
        rows: rows,
      ));
    }

    final directorNames = directors.map((d) => d.fullName).join(' / ');

    final logoData = await rootBundle.load('assets/images/smam_logo.png');
    final logo = pw.MemoryImage(logoData.buffer.asUint8List());

    const borderColor = PdfColors.grey700;
    const headerBg = PdfColors.grey300;
    const dayBg = PdfColors.grey100;
    final totalRows = dayGroups.fold<int>(0, (n, g) => n + g.rows.length);
    const usableForRows = 841.89 - 52 - 160;
    final rowH = totalRows == 0
        ? 22.0
        : (usableForRows / totalRows).clamp(14.0, 24.0);
    const bodyFs = 10.0;
    const dayW = 78.0;
    const orarioW = 78.0;
    const istrFlex = 2;
    const subFlex = 4;

    double adaptiveFs(String text, {double base = bodyFs}) {
      final lines = text.split('\n');
      final longest = lines.fold<int>(0, (m, s) => s.length > m ? s.length : m);
      if (lines.length > 1 || longest > 48) return (base - 2.5).clamp(7.0, base);
      if (longest > 36) return (base - 1.5).clamp(7.5, base);
      return base;
    }

    pw.Widget slotCell(
      String text, {
      bool bold = false,
      PdfColor? fill,
      int maxLines = 2,
      pw.Alignment align = pw.Alignment.centerLeft,
    }) {
      final safe = _pdfSafe(text);
      return pw.Container(
        alignment: align,
        padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 1),
        color: fill,
        child: pw.Text(
          safe,
          maxLines: maxLines,
          softWrap: true,
          overflow: pw.TextOverflow.clip,
          style: pw.TextStyle(
            fontSize: adaptiveFs(safe),
            fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
            lineSpacing: 1,
          ),
        ),
      );
    }

    pw.Widget dayBlock(
        ({String weekday, String date, List<List<String>> rows}) g) {
      final h = rowH * g.rows.length;
      return pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Container(
            width: dayW,
            height: h,
            alignment: pw.Alignment.center,
            padding: const pw.EdgeInsets.symmetric(horizontal: 2, vertical: 2),
            decoration: pw.BoxDecoration(
              color: dayBg,
              border: pw.Border.all(color: borderColor, width: 0.5),
            ),
            child: pw.Column(
              mainAxisAlignment: pw.MainAxisAlignment.center,
              children: [
                pw.Text(
                  g.weekday,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                      fontSize: bodyFs - 0.5, fontWeight: pw.FontWeight.bold),
                ),
                pw.SizedBox(height: 2),
                pw.Text(
                  g.date,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                      fontSize: bodyFs - 0.5, fontWeight: pw.FontWeight.bold),
                ),
              ],
            ),
          ),
          pw.Expanded(
            child: pw.Column(
              children: [
                for (var i = 0; i < g.rows.length; i++)
                  pw.Container(
                    height: rowH,
                    decoration: pw.BoxDecoration(
                      border: pw.Border(
                        top: i == 0
                            ? const pw.BorderSide(
                                color: borderColor, width: 0.5)
                            : pw.BorderSide.none,
                        right: const pw.BorderSide(
                            color: borderColor, width: 0.5),
                        bottom: const pw.BorderSide(
                            color: borderColor, width: 0.5),
                      ),
                    ),
                    child: pw.Row(
                      children: [
                        pw.Container(
                          width: orarioW,
                          decoration: const pw.BoxDecoration(
                            border: pw.Border(
                              right: pw.BorderSide(
                                  color: borderColor, width: 0.5),
                            ),
                          ),
                          child: slotCell(g.rows[i][0], maxLines: 1),
                        ),
                        pw.Expanded(
                          flex: subFlex,
                          child: pw.Container(
                            decoration: const pw.BoxDecoration(
                              border: pw.Border(
                                right: pw.BorderSide(
                                    color: borderColor, width: 0.5),
                              ),
                            ),
                            child: slotCell(g.rows[i][1]),
                          ),
                        ),
                        pw.Expanded(
                          flex: istrFlex,
                          child: slotCell(
                            g.rows[i][2],
                            maxLines: g.rows[i][2].contains('\n') ? 2 : 1,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
    }

    final typeLine = _courseTypeLine(typeInfo);
    final directorLine = _pdfSafe(
      'Direttore del corso: ${directorNames.isEmpty ? '-' : directorNames}',
    );

    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(26, 24, 26, 24),
        build: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.center,
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.Image(logo, width: 46, height: 46),
                pw.SizedBox(width: 12),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'CENTRO ADDESTRATIVO AVIAZIONE ESERCITO',
                      style: pw.TextStyle(
                          fontSize: 12.5, fontWeight: pw.FontWeight.bold),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      'PROGRAMMA SETTIMANALE',
                      style: pw.TextStyle(
                          fontSize: 10.5,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.grey700),
                    ),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 12),
            pw.Text(
              _pdfSafe(course.title),
              textAlign: pw.TextAlign.center,
              style:
                  pw.TextStyle(fontSize: 13.5, fontWeight: pw.FontWeight.bold),
            ),
            if (typeLine != null) ...[
              pw.SizedBox(height: 2),
              pw.Text(
                typeLine,
                textAlign: pw.TextAlign.center,
                style: const pw.TextStyle(
                    fontSize: 9.5, color: PdfColors.grey700),
              ),
            ],
            pw.SizedBox(height: 5),
            pw.Text(
              directorLine,
              textAlign: pw.TextAlign.center,
              style:
                  pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 12),
            pw.Container(
              decoration: pw.BoxDecoration(
                color: headerBg,
                border: pw.Border.all(color: borderColor, width: 0.5),
              ),
              child: pw.Row(
                children: [
                  pw.Container(
                    width: dayW,
                    decoration: const pw.BoxDecoration(
                      border: pw.Border(
                        right: pw.BorderSide(color: borderColor, width: 0.5),
                      ),
                    ),
                    child: slotCell('DATA', bold: true, fill: headerBg),
                  ),
                  pw.Container(
                    width: orarioW,
                    decoration: const pw.BoxDecoration(
                      border: pw.Border(
                        right: pw.BorderSide(color: borderColor, width: 0.5),
                      ),
                    ),
                    child: slotCell('ORARIO', bold: true, fill: headerBg),
                  ),
                  pw.Expanded(
                    flex: subFlex,
                    child: pw.Container(
                      decoration: const pw.BoxDecoration(
                        border: pw.Border(
                          right:
                              pw.BorderSide(color: borderColor, width: 0.5),
                        ),
                      ),
                      child:
                          slotCell('Sottomodulo', bold: true, fill: headerBg),
                    ),
                  ),
                  pw.Expanded(
                    flex: istrFlex,
                    child:
                        slotCell('Istruttore', bold: true, fill: headerBg),
                  ),
                ],
              ),
            ),
            ...dayGroups.map(dayBlock),
            pw.Spacer(),
            pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  pw.Text('IL COMANDANTE',
                      style: pw.TextStyle(
                          fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
                  pw.Text('(Accountable Manager)',
                      style: const pw.TextStyle(
                          fontSize: 8.5, color: PdfColors.grey600)),
                  pw.SizedBox(height: 26),
                  pw.Text('____________________________',
                      style: const pw.TextStyle(fontSize: 10)),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    final bytes = await doc.save();
    final weekLabel =
        '${DateFormat('ddMM').format(weekStart)}-${DateFormat('ddMM').format(weekEnd)}';
    final safeTitle = course.title.replaceAll(RegExp(r'[^\w\-]+'), '_');
    await downloadPdf(bytes, '${safeTitle}_programma_$weekLabel.pdf');
  }

  /// Evita "TB1 - TB1 - Nome" se il name del tipo include già il codice.
  static String? _courseTypeLine(CourseTypeInfo? t) {
    if (t == null) return null;
    final code = t.code.trim();
    var name = t.name.trim();
    if (code.isEmpty && name.isEmpty) return null;
    if (code.isNotEmpty && name.isNotEmpty) {
      final lower = name.toLowerCase();
      final c = code.toLowerCase();
      for (final p in ['$c - ', '$c – ', '$c — ', '$c-', '$c ']) {
        if (lower.startsWith(p)) {
          name = name.substring(p.length).trim();
          break;
        }
      }
      if (name.isEmpty || name.toLowerCase() == c) return _pdfSafe(code);
      return _pdfSafe('$code - $name');
    }
    return _pdfSafe(code.isNotEmpty ? code : name);
  }

  // ── Cover page ─────────────────────────────────────────────────────────────

  /// Piè di pagina comune: corso, data di generazione, pagina X di Y.
  static pw.Widget Function(pw.Context) _footer(String title) {
    final when = _dateFmt.format(DateTime.now());
    final style = pw.TextStyle(fontSize: 7.5, color: PdfColors.grey600);
    return (ctx) => pw.Container(
          margin: const pw.EdgeInsets.only(top: 8),
          padding: const pw.EdgeInsets.only(top: 4),
          decoration: const pw.BoxDecoration(
              border: pw.Border(top: pw.BorderSide(color: PdfColors.grey400, width: 0.3))),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(_pdfSafe('$title - documento di archiviazione del $when'),
                  style: style),
              pw.Text('Pag. ${ctx.pageNumber} di ${ctx.pagesCount}', style: style),
            ],
          ),
        );
  }

  static pw.MultiPage _coverPage(
    Course course,
    CourseTypeInfo? typeInfo,
    List<ScheduledLesson> confirmed,
    List<AppUser> attendees,
    List<AppUser> directors,
    List<AppUser> teachers,
    pw.MemoryImage logo,
    pw.Widget Function(pw.Context) footer,
    List<PdfOutline> toc,
  ) {
    final start = course.startDate ?? (confirmed.isEmpty ? null : confirmed.first.date);
    final end = course.endDate ?? (confirmed.isEmpty ? null : confirmed.last.date);
    final hT = confirmed.where((l) => l.isTheory).length;
    final typeLine = _courseTypeLine(typeInfo);
    return pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(40),
      footer: footer,
      build: (ctx) => [
        pw.Row(children: [
          pw.Image(logo, width: 46, height: 46),
          pw.SizedBox(width: 12),
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text('SMAM - GESTIONE CORSI',
                style: pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
            pw.Text('Documento di archiviazione del corso',
                style: pw.TextStyle(fontSize: 9, color: PdfColors.grey600)),
          ]),
        ]),
        pw.SizedBox(height: 18),
        pw.Text(_pdfSafe(course.title),
            style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold)),
        if (typeLine != null)
          pw.Text(typeLine, style: pw.TextStyle(fontSize: 12, color: PdfColors.grey700)),
        pw.Divider(thickness: 0.5),
        pw.SizedBox(height: 6),
        _kv('Periodo', start == null
            ? 'da definire'
            : '${_dateFmt.format(start)} - ${end == null ? 'in corso' : _dateFmt.format(end)}'),
        if (directors.isNotEmpty)
          _kv(directors.length == 1 ? 'Direttore del corso' : 'Direttori del corso',
              directors.map((d) => d.fullName).join(', ')),
        if (typeInfo != null)
          _kv('Ore previste',
              '${typeInfo.totalHours} h (${typeInfo.totalTheoryHours} h teoria, '
                  '${typeInfo.totalPracticalHours} h pratica)'),
        _kv('Ore svolte',
            '${confirmed.length} h ($hT h teoria, ${confirmed.length - hT} h pratica)'),
        _kv('Frequentatori', '${attendees.length}'),
        _kv('Istruttori impiegati', '${teachers.length}'),
        pw.SizedBox(height: 16),
        if (toc.isNotEmpty) ...[
          _sectionHeader('INDICE'),
          for (final o in toc)
            pw.Link(
              destination: o.anchor!,
              child: pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 4),
                child: pw.Row(children: [
                  pw.Text(o.title!,
                      style: const pw.TextStyle(fontSize: 10, color: PdfColors.blue800)),
                  pw.SizedBox(width: 6),
                  pw.Expanded(
                    child: pw.Divider(
                        borderStyle: pw.BorderStyle.dotted, thickness: 0.4),
                  ),
                  pw.SizedBox(width: 6),
                  // Numero di pagina scritto al salvataggio, quando la
                  // copertina è già in testa.
                  pw.SizedBox(
                    width: 24,
                    child: pw.DelayedWidget(
                      build: (_) => pw.Text(o.page ?? '',
                          textAlign: pw.TextAlign.right,
                          style: const pw.TextStyle(fontSize: 10)),
                    ),
                  ),
                ]),
              ),
            ),
          pw.SizedBox(height: 16),
        ],
        if (attendees.isNotEmpty) ...[
          _sectionHeader('FREQUENTATORI'),
          _dataTable(
            ['N.', 'Cognome e nome'],
            [
              for (var i = 0; i < attendees.length; i++) ['${i + 1}', attendees[i].fullName],
            ],
            colWidths: [24, 400],
          ),
          pw.SizedBox(height: 16),
        ],
        pw.Container(
          padding: const pw.EdgeInsets.all(8),
          decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey400, width: 0.5)),
          child: pw.Text(
            'Conservare questo documento e il file dati del corso (.json, '
            'ricaricabile nell\'app con "Importa archivio") per almeno 20 anni '
            'dal termine del corso (AER(EP).P-147, 147.A.125).',
            style: const pw.TextStyle(fontSize: 8.5),
          ),
        ),
        pw.SizedBox(height: 36),
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.end, children: [
          pw.Column(children: [
            pw.Text('IL DIRETTORE DEL CORSO',
                style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 34),
            pw.Container(width: 200, height: 0.5, color: PdfColors.black),
            if (directors.isNotEmpty) ...[
              pw.SizedBox(height: 3),
              pw.Text(_pdfSafe(directors.first.fullName),
                  style: const pw.TextStyle(fontSize: 9)),
            ],
          ]),
        ]),
      ],
    );
  }

  // ── Confirmed lessons ──────────────────────────────────────────────────────

  static void _addLessonsPages(
    pw.Document doc,
    List<ScheduledLesson> lessons,
    Map<int, ModuleInfo> modMap,
    Map<String, AppUser> instructorMap,
    pw.Widget Function(pw.Context) footer,
  ) {
    if (lessons.isEmpty) return;

    const headers = ['Data', 'Ora', 'T/P', 'Mod.', 'Sottomodulo / Argomento', 'Istruttore'];
    final rows = lessons.map((l) {
      final mod = modMap[l.moduleNumber];
      final names = [
        if (instructorMap[l.instructorId] != null)
          instructorMap[l.instructorId]!.fullName,
        if (instructorMap[l.instructorId2] != null)
          instructorMap[l.instructorId2]!.fullName,
      ];
      return [
        _dateFmt.format(l.date),
        '${l.timeSlot}',
        l.isTheory ? 'T' : 'P',
        'M${mod?.displayCode ?? l.moduleNumber}',
        '${l.submoduleCode}: ${l.topic}',
        names.isEmpty ? '-' : names.join('\n'),
      ];
    }).toList();

    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(32),
      maxPages: _maxPages,
      header: (_) => _sectionHeader('LEZIONI SVOLTE (${lessons.length})'),
      footer: footer,
      build: (ctx) => [
        _mark('Lezioni svolte (${lessons.length})'),
        _dataTable(headers, rows, colWidths: [58, 26, 26, 34, 0, -1]),
      ],
    ));
  }

  // ── Grades per student ─────────────────────────────────────────────────────

  static void _addGradesPages(
    pw.Document doc,
    Course course,
    List<AppUser> attendees,
    List<ModuleInfo> modules,
    GradeService gradeService,
    pw.Widget Function(pw.Context) footer,
  ) {
    if (attendees.isEmpty || modules.isEmpty) return;

    final modsWithGrades = modules.where((m) {
      return attendees.any((a) =>
          gradeService.getGradesForAttendee(course.id, a.id)
              .any((g) => g.moduleNumber == m.number));
    }).toList();

    if (modsWithGrades.isEmpty) return;

    // One row per attendee; columns: name + per-module score (best) + graduation score
    final headers = [
      'Frequentatore',
      ...modsWithGrades.map((m) => 'M${m.displayCode}'),
      'Media',
    ];

    final rows = attendees.map((a) {
      final summary = gradeService.getAttendeeSummary(course.id, a.id);
      final modCols = modsWithGrades.map((m) {
        final ms = summary[m.number];
        if (ms == null || !ms.hasGrades) return '—';
        return ms.weightedAverage.toStringAsFixed(1);
      }).toList();
      final grad = gradeService.getGraduationScore(course.id, a.id);
      return [a.fullName, ...modCols, grad > 0 ? grad.toStringAsFixed(1) : '—'];
    }).toList();

    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(32),
      maxPages: _maxPages,
      header: (_) => _sectionHeader('VALUTAZIONI PER FREQUENTATORE (media per modulo)'),
      footer: footer,
      build: (ctx) => [_mark('Valutazioni per frequentatore'), _dataTable(headers, rows)],
    ));
  }

  // ── Attendance summary ─────────────────────────────────────────────────────

  static void _addAttendancePage(
    pw.Document doc,
    Course course,
    List<AppUser> attendees,
    List<ModuleInfo> modules,
    List<ScheduledLesson> allLessons,
    AttendanceService attendanceService,
    pw.Widget Function(pw.Context) footer,
  ) {
    if (attendees.isEmpty) return;

    final modsWithData = modules.where((m) => m.totalHours > 0).toList();
    // Ore previste nell'intestazione, nelle celle solo ore non recuperate e %:
    // con 20 moduli "16/160 (10%)" andava a capo a ogni cifra.
    final coursePlanned = modsWithData.fold(0, (s, m) => s + m.totalHours);
    final headers = [
      'Frequentatore',
      ...modsWithData.map((m) => 'M${m.displayCode}\n${m.totalHours} h'),
      'Totale\n$coursePlanned h',
    ];
    String pct(int h, int of) => '${of > 0 ? (h * 100 / of).round() : 0}%';

    final rows = attendees.map((a) {
      final stats = attendanceService.computePerModuleStats(
          course.id, a.id, allLessons, modules: modules);
      int totalAbsent = 0;
      int totalUnrec = 0;
      final modCols = modsWithData.map((m) {
        final s = stats[m.number];
        if (s == null || s['absent'] == 0) return '0';
        final unrec = s['unrecovered'] ?? 0;
        totalAbsent += s['absent'] ?? 0;
        totalUnrec += unrec;
        return unrec > 0
            ? '$unrec\n${pct(unrec, s['total'] ?? m.totalHours)}'
            : '${s['absent']}r';
      }).toList();
      return [
        a.fullName,
        ...modCols,
        totalAbsent > 0 ? '$totalUnrec\n${pct(totalUnrec, coursePlanned)}' : '0',
      ];
    }).toList();

    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(32),
      maxPages: _maxPages,
      header: (_) => _sectionHeader(
          'ASSENZE PER FREQUENTATORE (ore non recuperate e % sulle ore previste; "r" = tutte recuperate)'),
      footer: footer,
      build: (ctx) => [_mark('Assenze per frequentatore'), _dataTable(headers, rows)],
    ));
  }

  // ── Istruttori impiegati, ore svolte nel corso e currency ─────────────────

  /// Currency di [u] giorno per giorno da [from] a [to] (stessa regola
  /// dell'app, `goOn`): periodi NO GO e ore insegnate nel corso in quei periodi.
  static String currencyDuring(AppUser u, DateTime from, DateTime to,
      GradeService gs, List<ScheduledLesson> confirmed) {
    final ev = gs.currencyEvents(u.id);
    final lastOjt = gs.lastOjtDate(u.id);
    final gaps = <(DateTime, DateTime)>[];
    DateTime? start;
    var prev = from;
    for (var d = from; !d.isAfter(to); d = DateTime(d.year, d.month, d.day + 1)) {
      if (!goOn(d, teach: ev.teach, prof: ev.prof, user: u, lastOjt: lastOjt)) {
        start ??= d;
      } else if (start != null) {
        gaps.add((start, prev));
        start = null;
      }
      prev = d;
    }
    if (start != null) gaps.add((start, to));
    final mine = confirmed
        .where((l) => l.instructorId == u.id || l.instructorId2 == u.id)
        .toList();
    final daaKo = {
      for (final l in mine)
        if (l.moduleNumber == 10 && !daaOn(u, l.date)) _dateFmt.format(l.date),
    };
    final lines = [
      ...gaps.map((g) {
        final day = DateTime(g.$2.year, g.$2.month, g.$2.day + 1);
        final n = mine
            .where((l) => !l.date.isBefore(g.$1) && l.date.isBefore(day))
            .length;
        final span = g.$1 == g.$2
            ? 'il ${_dateFmt.format(g.$1)}'
            : 'dal ${_dateFmt.format(g.$1)} al ${_dateFmt.format(g.$2)}';
        return 'NO GO $span (ore insegnate nel corso: $n)';
      }),
      if (daaKo.isNotEmpty)
        'DAAA scaduto nelle lezioni del modulo 10 del ${daaKo.join(', ')}',
    ];
    return lines.isEmpty ? 'GO per tutto il periodo del corso' : lines.join('\n');
  }

  static void _addInstructorsPage(
    pw.Document doc,
    Course course,
    List<ScheduledLesson> confirmed,
    List<AppUser> teachers,
    Map<String, ({int t, int p})> taught,
    GradeService gradeService,
    pw.Widget Function(pw.Context) footer,
  ) {
    if (teachers.isEmpty) return;
    DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);
    final today = day(DateTime.now());
    final from = day(course.startDate ?? confirmed.first.date);
    var to = day(course.endDate ?? confirmed.last.date);
    if (to.isAfter(today)) to = today;
    final rows = teachers.map((i) {
      final h = taught[i.id]!;
      return [
        i.fullName,
        '${h.t}',
        '${h.p}',
        '${h.t + h.p}',
        currencyDuring(i, from, to, gradeService, confirmed),
      ];
    }).toList();

    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      maxPages: _maxPages,
      header: (_) => _sectionHeader('ISTRUTTORI IMPIEGATI NEL CORSO'),
      footer: footer,
      build: (ctx) => [
        _mark('Istruttori impiegati e currency'),
        _dataTable(
          ['Istruttore', 'Ore teoria', 'Ore pratica', 'Ore totali',
            'Currency nel periodo del corso (6 h insegnamento in 12 mesi, 35 h aggiornamento in 24 mesi)'],
          rows,
          colWidths: [-1, 44, 44, 44, 0],
        ),
      ],
    ));
  }

  // ── Dettaglio di ogni prova (accertamenti, esami, recuperi) ──────────────

  static void _addGradeDetailPages(
    pw.Document doc,
    Course course,
    List<AppUser> attendees,
    Map<int, ModuleInfo> modMap,
    GradeService gradeService,
    pw.Widget Function(pw.Context) footer,
  ) {
    final rows = <List<String>>[];
    for (final a in attendees) {
      final grades = [...gradeService.getGradesForAttendee(course.id, a.id)]
        ..sort((x, y) {
          final m = x.moduleNumber.compareTo(y.moduleNumber);
          if (m != 0) return m;
          final t = x.type.compareTo(y.type);
          if (t != 0) return t;
          final n = x.accertamentoNumber.compareTo(y.accertamentoNumber);
          return n != 0 ? n : x.date.compareTo(y.date);
        });
      for (var i = 0; i < grades.length; i++) {
        final g = grades[i];
        final type = AssessmentTypeExt.fromString(g.type);
        rows.add([
          i == 0 ? a.fullName : '',
          'M${modMap[g.moduleNumber]?.displayCode ?? g.moduleNumber}',
          type == AssessmentType.esame ? type.label : '${type.label} ${g.accertamentoNumber}',
          _dateFmt.format(g.date),
          g.score.toStringAsFixed(1),
          g.notes ?? '',
        ]);
      }
    }
    if (rows.isEmpty) return;

    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      maxPages: _maxPages,
      header: (_) => _sectionHeader('DETTAGLIO PROVE (tutti i tentativi, recuperi compresi)'),
      footer: footer,
      build: (ctx) => [
        _mark('Dettaglio prove'),
        _dataTable(['Frequentatore', 'Mod.', 'Prova', 'Data', 'Voto', 'Note'], rows,
            colWidths: [-1, 38, 78, 54, 30, 0]),
      ],
    ));
  }

  // ── Fascicolo istruttore: moduli MTOE-IS compilati dalla scheda ──
  // Codici e layout sono quelli del facsimile nel MTOE (test/facsimili_test.dart
  // li stampa vuoti): non cambiarli senza rifare il manuale.

  // Niente gradi nell'app: li hanno solo AM, TM, QM, EM e deputy nelle firme.
  static String _who(AppUser? u) => u?.fullName ?? '';

  static String _day(Object? ymd) {
    final d = DateTime.tryParse('${ymd ?? ''}');
    return d == null ? '' : _dateFmt.format(d);
  }

  static String _h(double? h) => h == null
      ? ''
      : h == h.roundToDouble()
          ? h.toStringAsFixed(0)
          : h.toStringAsFixed(1);

  /// Materie del registro conferimenti (`amc.json` → `conferimenti[uid]`), [k] = teoria | pratica.
  static String _materie(Map? c, String k) => ((c?[k] as List?) ?? const []).join(', ');

  /// Affiancamento in corso nello stesso formato delle voci di `ojtHistory`.
  static Map<String, dynamic> currentOjt(AppUser u) => {
        'kind': u.ojtKind,
        'at': u.ojtAt?.toIso8601String().substring(0, 10),
        'end_at': u.ojtEndAt?.toIso8601String().substring(0, 10),
        'tutor_id': u.ojtTutorId,
        'periods': u.ojtPeriods,
        'note': u.ojtNote,
      };

  static Future<pw.MemoryImage> _stemma() async => pw.MemoryImage(
      (await rootBundle.load('assets/images/caae_stemma.png')).buffer.asUint8List());

  static const _line = pw.BorderSide(color: PdfColors.grey700, width: 0.5);

  /// Testata dei moduli MTOE, uguale a quella del manuale e della stampa IETP: stemma piccolo, ente, manuale e
  /// titolo; a destra codice, app e pagina. Serif come il manuale.
  static pw.Widget _formHeadBox(
    pw.MemoryImage stemma,
    String code,
    String title,
    String pageText,
  ) {
    final serif = pw.Font.times(), serifB = pw.Font.timesBold();
    const grey = PdfColors.grey700;
    return pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 10),
      child: pw.Table(
        border: const pw.TableBorder(
            left: _line, top: _line, right: _line, bottom: _line, verticalInside: _line),
        columnWidths: const {
          0: pw.FixedColumnWidth(46),
          1: pw.FlexColumnWidth(),
          2: pw.FixedColumnWidth(92),
        },
        defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
        children: [
          pw.TableRow(children: [
            pw.Padding(padding: const pw.EdgeInsets.all(4), child: pw.Image(stemma, height: 36)),
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Text("CENTRO ADDESTRATIVO AVIAZIONE DELL'ESERCITO",
                    style: pw.TextStyle(font: serifB, fontSize: 8.5)),
                pw.Text('Maintenance Training Organisation Exposition',
                    style: pw.TextStyle(font: serif, fontSize: 7.5, color: grey)),
                pw.SizedBox(height: 2),
                pw.Text(_pdfSafe(title), style: pw.TextStyle(font: serifB, fontSize: 12.5)),
              ]),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.all(4),
              child: pw.Column(children: [
                pw.Text(code, style: pw.TextStyle(font: serifB, fontSize: 10.5)),
                pw.Text('Corsi SMAM', style: pw.TextStyle(font: serif, fontSize: 7, color: grey)),
                pw.Text(pageText, style: pw.TextStyle(font: serif, fontSize: 7.5)),
              ]),
            ),
          ]),
        ],
      ),
    );
  }

  static pw.Widget _formHead(pw.MemoryImage stemma, String code, String title, pw.Context ctx) =>
      _formHeadBox(stemma, code, title, 'Pag. ${ctx.pageNumber} di ${ctx.pagesCount}');

  /// Barra di sezione del modulo.
  static pw.Widget _bar(String t) => pw.Container(
        width: double.infinity,
        margin: const pw.EdgeInsets.only(top: 7),
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        decoration: pw.BoxDecoration(
            color: PdfColors.grey200, border: pw.Border.all(color: PdfColors.grey700, width: 0.5)),
        child: pw.Text(_pdfSafe(t.toUpperCase()),
            style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold)),
      );

  /// Riga di campi affiancati: etichetta piccola sopra, valore (testo o widget) sotto.
  static pw.Widget _fields(List<(String, Object)> f, [List<double>? flex]) => pw.Table(
        border: const pw.TableBorder(left: _line, right: _line, bottom: _line, verticalInside: _line),
        columnWidths: {for (var i = 0; i < f.length; i++) i: pw.FlexColumnWidth(flex?[i] ?? 1)},
        children: [
          pw.TableRow(children: [
            for (final (k, v) in f)
              pw.Padding(
                padding: const pw.EdgeInsets.fromLTRB(4, 2, 4, 3),
                child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                  pw.Text(_pdfSafe(k),
                      style: const pw.TextStyle(fontSize: 6.5, color: PdfColors.grey700)),
                  pw.ConstrainedBox(
                    constraints: const pw.BoxConstraints(minHeight: 13),
                    child: v is pw.Widget
                        ? v
                        : pw.Text(_pdfSafe('$v'), style: const pw.TextStyle(fontSize: 9.5)),
                  ),
                ]),
              ),
          ]),
        ],
      );

  /// Tabella del modulo sotto una [_bar]; senza righe ne lascia una vuota.
  static pw.Widget _formTable(List<String> head, List<List<String>> rows, List<double> flex) =>
      pw.Table(
        border: const pw.TableBorder(
            left: _line, right: _line, bottom: _line, horizontalInside: _line, verticalInside: _line),
        columnWidths: {for (var i = 0; i < flex.length; i++) i: pw.FlexColumnWidth(flex[i])},
        children: [
          pw.TableRow(children: [for (final h in head) _cell(h, bold: true, size: 7)]),
          for (final r in rows) pw.TableRow(children: [for (final v in r) _cell(v, size: 8.5)]),
          if (rows.isEmpty)
            pw.TableRow(children: [for (final _ in head) pw.SizedBox(height: 15)]),
        ],
      );

  static pw.Widget _check(bool on, String label) =>
      pw.Row(mainAxisSize: pw.MainAxisSize.min, children: [
        pw.Container(
          width: 8,
          height: 8,
          alignment: pw.Alignment.center,
          decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.6)),
          child: on
              ? pw.Text('X', style: pw.TextStyle(fontSize: 6, fontWeight: pw.FontWeight.bold))
              : null,
        ),
        pw.SizedBox(width: 3),
        pw.Text(_pdfSafe(label), style: const pw.TextStyle(fontSize: 9.5)),
        pw.SizedBox(width: 12),
      ]);

  static pw.Widget get _firma => pw.SizedBox(height: 22);

  static pw.MultiPage _formPage(String code, pw.MemoryImage stemma, String title, String who,
          List<pw.Widget> body) =>
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        maxPages: _maxPages, // il registro QU-02 ha centinaia di righe
        margin: const pw.EdgeInsets.fromLTRB(36, 30, 36, 30),
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        header: (ctx) => _formHead(stemma, code, title, ctx),
        // Vuoto (facsimile del MTOE) niente piede: chi e quando sono della stampa compilata.
        footer: (ctx) => who.isEmpty
            ? pw.SizedBox()
            : pw.Text(_pdfSafe('$code - $who - stampato il ${_dateFmt.format(DateTime.now())}'),
                style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey600)),
        build: (ctx) => body,
      );

  static String _file(String n) => n.replaceAll(RegExp(r'[^A-Za-z0-9_.-]+'), '_');

  /// MTOE-IS-04 stato di servizio. [go], [teach], [upd] null = facsimile vuoto.
  static Future<Uint8List> serviceRecordPdf({
    required AppUser u,
    required List<AmcQualification> quals,
    required Map<String, AppUser> users,
    bool? go,
    double? teach,
    double? upd,
    Map? conferimento,
  }) async {
    final stemma = await _stemma();
    bool isLic(AmcQualification q) => q.group.startsWith('Categoria ');
    // Una sola licenza MAML: più categorie, ognuna con i suoi type rating.
    final lic = <String, List<String>>{};
    for (final q in quals.where(isLic)) {
      final cat = q.group.substring('Categoria '.length);
      (lic[cat] ??= []).addAll([if (q.label != cat) q.label]);
    }
    final titoli = quals.where((q) => !isLic(q) && q.id != 'nam').map((q) => q.label).toList();
    final ojts = [...u.ojtHistory, if (u.ojtAt != null) currentOjt(u)];
    final dec = conferimento?['decorrenza'];
    // Compilato: solo le voci con un dato (si tiene in digitale, si stampa su
    // richiesta). Facsimile del MTOE: tutte le voci, vuote.
    final filled = go != null || teach != null || upd != null;
    List<pw.Widget> section(String title, List<(String, String, double)> f) {
      final k = filled ? f.where((e) => e.$2.isNotEmpty).toList() : f;
      if (k.isEmpty) return const [];
      return [_bar(title), _fields([for (final e in k) (e.$1, e.$2)], [for (final e in k) e.$3])];
    }

    final doc = pw.Document(title: _pdfSafe('MTOE-IS-04 ${u.fullName}'));
    doc.addPage(_formPage('MTOE-IS-04', stemma, "Stato di servizio dell'istruttore", _who(u), [
      _bar('Istruttore'),
      _fields([
        ('Cognome e nome', _who(u)),
        (
          'Qualifiche',
          [
            'Tecnico Istruttore',
            if (quals.any((q) => q.id == 'nam')) 'Istruttore di Normativa Aeronautica Militare',
          ].join(', ')
        ),
      ], [2, 3]),
      ...section('Licenza MAML', [
        ('Numero', u.mamlNumber ?? '', 1.3),
        ('Categorie', lic.keys.join(', '), 1.2),
        (
          'Abilitazioni per tipo',
          [for (final e in lic.entries) if (e.value.isNotEmpty) '${e.key}: ${e.value.join(', ')}']
              .join('; '),
          4
        ),
      ]),
      if (!filled || titoli.isNotEmpty) ...[
        _bar('Titoli di studio e corsi di formazione'),
        _formTable(['N.', 'Titolo o corso'], [
          for (var k = 0; k < titoli.length; k++) ['${k + 1}', titoli[k]],
        ], [
          0.4,
          9.6
        ]),
      ],
      ...section("Abilitazione all'insegnamento (MTOE-IS-03)", [
        ('Decorrenza', _day(dec), 1),
        ('Presa visione', _day(u.confAcks['$dec']), 1),
        ('Teoria', _materie(conferimento, 'teoria'), 4),
        ('Pratica', _materie(conferimento, 'pratica'), 2.5),
      ]),
      if (!filled || ojts.isNotEmpty) _bar('Affiancamenti (MTOE-IS-01, MTOE-IS-02)'),
      if (!filled || ojts.isNotEmpty) _formTable(['N.', 'Tipo', 'Inizio', 'Fine', 'Tutor'], [
        for (var k = 0; k < ojts.length; k++)
          [
            '${k + 1}',
            AppUser.ojtKindLabel(ojts[k]['kind'] as String?) ?? 'Affiancamento',
            _day(ojts[k]['at']),
            ojts[k]['end_at'] == null ? 'in corso' : _day(ojts[k]['end_at']),
            _who(users[ojts[k]['tutor_id']]),
          ],
      ], [
        0.4,
        3,
        1.3,
        1.3,
        4
      ]),
      _bar('Currency alla data di stampa'),
      _fields([
        ('Ore di lezione, ultimi 12 mesi', _h(teach)),
        ('Ore di aggiornamento, ultimi 24 mesi', _h(upd)),
        (
          'Stato',
          go == null
              ? pw.Row(children: [_check(false, 'GO'), _check(false, 'NO GO')])
              : pw.Container(
                  padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  color: _bandFill[go ? KpiBand.ottimo : KpiBand.nonAccettabile],
                  child: pw.Text(go ? 'GO' : 'NO GO',
                      style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold)),
                )
        ),
      ]),
      _bar('Firma'),
      _fields([('Luogo e data', _firma), ('Il Training Manager', _firma)], [1, 2]),
    ]));
    return doc.save();
  }

  static Future<void> downloadServiceRecord({
    required AppUser u,
    required GradeService gradeService,
    required List<AmcQualification> quals,
    required Map<String, AppUser> users,
    Map? conferimento,
  }) async =>
      downloadPdf(
          await serviceRecordPdf(
            u: u,
            quals: quals,
            users: users,
            go: gradeService.isGo(u),
            teach: gradeService.getTeachingHoursRollingYear(u.id),
            upd: gradeService.getProfessionalUpdateHoursLast2Years(u.id),
            conferimento: conferimento,
          ),
          _file('MTOE-IS-04_${u.cognome}_${u.nome}.pdf'));

  /// MTOE-IS-01 (integrale) o MTOE-IS-02 (ad hoc) da [rec]: l'affiancamento in
  /// corso ([currentOjt]) o una voce di `ojtHistory`.
  static Future<Uint8List> ojtRecordPdf({
    required AppUser u,
    required Map<String, dynamic> rec,
    required Map<String, AppUser> users,
    Map? conferimento,
  }) async {
    final stemma = await _stemma();
    final integrale = rec['kind'] != 'ripristino';
    final periods = [
      for (final p in (rec['periods'] as List? ?? const [])) Map<String, dynamic>.from(p as Map),
    ]..sort((a, b) => '${a['data']}'.compareTo('${b['data']}'));
    List<List<String>> rows(String fase) {
      var k = 0;
      return [
        for (final p in periods.where((p) => p['fase'] == fase))
          ['${++k}', '${p['argomento'] ?? ''}', '${p['n'] ?? ''}', _day(p['data']), _who(users[p['by']])],
      ];
    }

    String tot(String fase, String unit) {
      final n = periods
          .where((p) => p['fase'] == fase)
          .fold(0, (s, p) => s + ((p['n'] as num?)?.toInt() ?? 0));
      return n == 0 ? '' : ' - $n $unit';
    }

    final at = _day(rec['at']);
    final end = rec['end_at'] == null ? (at.isEmpty ? '' : 'in corso') : _day(rec['end_at']);
    final note = '${rec['note'] ?? ''}'.trim();
    const flex = [0.4, 6.0, 0.9, 1.3, 2.6];
    final code = integrale ? 'MTOE-IS-01' : 'MTOE-IS-02';
    final doc = pw.Document(title: _pdfSafe('$code ${u.fullName}'));
    doc.addPage(_formPage(code, stemma, integrale ? 'Affiancamento integrale' : 'Affiancamento ad hoc',
        _who(u), [
      _bar('Affiancamento'),
      _fields([('Istruttore', _who(u)), ('Tutor', _who(users[rec['tutor_id']])), ('Inizio', at), ('Fine', end)],
          [3, 3, 1.2, 1.2]),
      if (!integrale)
        _fields([
          ('Materie assegnate', _materie(conferimento, 'teoria')),
          ('MAML', [u.licenza, u.mamlNumber].whereType<String>().where((s) => s.trim().isNotEmpty).join(' n. ')),
        ], [5, 2]),
      if (note.isNotEmpty) _fields([('Motivo e note', note)]),
      _bar(integrale ? 'Teoria, con il Training Manager${tot('teoria', 'periodi')}' : 'Fase A, teoria${tot('teoria', 'periodi')}'),
      _formTable(['N.', 'Argomento', 'Periodi', 'Data', 'Convalida'], rows('teoria'), flex),
      _bar(integrale ? 'Pratica, con il tutor${tot('pratica', 'volte')}' : 'Fase B, pratica${tot('pratica', 'volte')}'),
      _formTable(['N.', 'Attività', 'Volte', 'Data', 'Convalida'], rows('pratica'), flex),
      _bar('Training Manager'),
      _fields([('Dispone il', at), ("Chiude l'affiancamento il", end == 'in corso' ? '' : end)]),
    ]));
    return doc.save();
  }

  static Future<void> downloadOjtRecord({
    required AppUser u,
    required Map<String, dynamic> rec,
    required Map<String, AppUser> users,
    Map? conferimento,
  }) async =>
      downloadPdf(await ojtRecordPdf(u: u, rec: rec, users: users, conferimento: conferimento),
          _file('${rec['kind'] == 'ripristino' ? 'MTOE-IS-02' : 'MTOE-IS-01'}_${u.cognome}_${rec['at'] ?? ''}.pdf'));

  /// MTOE-IS-03 conferimento: una pagina per istruttore. [firmaTm]/[firmaAm]
  /// sono testo libero (qui sì il grado), vuoti = qualifica generica.
  static Future<Uint8List> conferimentoPdf(List<ConferimentoData> items,
      {String decorrenza = '', String firmaTm = '', String firmaAm = ''}) async {
    final stemma = await _stemma();
    pw.Widget firma(String t) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [pw.Text(_pdfSafe(t), style: const pw.TextStyle(fontSize: 9)), _firma]);
    final doc = pw.Document(title: 'MTOE-IS-03');
    for (final d in items) {
      final who = Conferimento.formatName(d);
      final teoria = Conferimento.byModule(d.theoryCodes);
      final pratica = Conferimento.byModule(d.practiceCodes);
      final mods = {...teoria.keys, ...pratica.keys}.toList()..sort(Conferimento.compareCode);
      final nT = d.theoryCodes.length, nP = d.practiceCodes.length;
      doc.addPage(_formPage('MTOE-IS-03', stemma, "Conferimento dell'abilitazione all'insegnamento", who, [
        _bar('Istruttore'),
        _fields([
          ('Cognome e nome', who),
          ('Licenza MAML n.', who.isEmpty ? '' : d.mamlNumber ?? '-'),
          ('Qualifica', who.isEmpty ? '' : Conferimento.formatQualifica(d.qualifications)),
        ], [2, 1.6, 3.4]),
        _bar(nT + nP == 0 ? 'Sottomoduli assegnati' : 'Sottomoduli assegnati - teoria $nT, pratica $nP'),
        _formTable(['Modulo', 'Teoria', 'Pratica'], [
          for (final m in mods)
            [
              '$m ${Conferimento.moduleNames[m] ?? ''}'.trim(),
              (teoria[m] ?? const []).join(', '),
              (pratica[m] ?? const []).join(', '),
            ],
        ], [
          3.2,
          4.4,
          2.4
        ]),
        _bar('Validità'),
        _fields([
          ('Decorrenza', decorrenza),
          ('Condizioni', 'Currency e aggiornamento in corso; decade con revoca o nuovo conferimento'),
        ], [1, 5]),
        _bar('Firme'),
        _fields([
          ('Propone', firma(firmaTm.isEmpty ? Conferimento.defaultTm : firmaTm)),
          ('Conferisce', firma(firmaAm.isEmpty ? Conferimento.defaultAm : firmaAm)),
          ("Presa visione dell'istruttore", 'in app Corsi SMAM'),
        ]),
      ]));
    }
    return doc.save();
  }

  static Future<void> downloadConferimenti(List<ConferimentoData> items,
          {String decorrenza = '', String firmaTm = '', String firmaAm = ''}) async =>
      downloadPdf(
          await conferimentoPdf(items, decorrenza: decorrenza, firmaTm: firmaTm, firmaAm: firmaAm),
          _file(items.length == 1
              ? 'MTOE-IS-03_${items.first.cognome}_${items.first.nome}.pdf'
              : 'MTOE-IS-03_${DateFormat('yyyy-MM-dd').format(DateTime.now())}.pdf'));

  /// MTOE-QU-02 registro del materiale didattico: righe [corso, sottomodulo,
  /// rev., data, SHA-256], una per PDF pubblicato. Senza righe = facsimile.
  static Future<Uint8List> materialRegisterPdf(List<List<String>> rows,
      {String who = '', List<List<String>> planRows = const []}) async {
    final stemma = await _stemma();
    final doc = pw.Document(title: 'MTOE-QU-02');
    doc.addPage(_formPage('MTOE-QU-02', stemma, 'Registro del materiale didattico', who, [
      _bar('Materiale pubblicato su Corsi SMAM'),
      _formTable(['Corso', 'Sottomodulo', 'Rev.', 'Data', 'Impronta SHA-256'], [
        for (final r in rows)
          [...r.take(4), r[4].replaceAllMapped(RegExp(r'.{32}'), (m) => '${m[0]} ').trim()],
      ], [
        0.8,
        3.6,
        0.55,
        1,
        3.4
      ]),
      pw.Padding(
        padding: const pw.EdgeInsets.only(top: 3),
        child: pw.Text(
            _pdfSafe("L'impronta identifica il file: ricalcolata sul PDF scaricato da Corsi SMAM "
                'deve coincidere con quella registrata.'),
            style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700)),
      ),
      if (planRows.isNotEmpty) ...[
        _bar('Piani di laboratorio (data module)'),
        _formTable(['Data module', 'Task', 'Rev.', 'Data', 'Stato'], planRows,
            [2.6, 4.2, 0.55, 1, 1]),
      ],
      _bar('Approvazione'),
      _fields([('Luogo e data', _firma), ('Il Training Manager', _firma)]),
    ]));
    return doc.save();
  }

  static Future<void> downloadMaterialRegister(List<List<String>> rows,
          {String who = '', List<List<String>> planRows = const []}) async =>
      downloadPdf(await materialRegisterPdf(rows, who: who, planRows: planRows),
          'MTOE-QU-02_${DateFormat('yyyy-MM-dd').format(DateTime.now())}.pdf');

  /// Richiesta di approvvigionamento materiali di laboratorio per un corso:
  /// stampa A4 con la testata istituzionale con stemma CAAE, corso, data,
  /// numero frequentatori e tabella delle sole mancanze.
  static Future<Uint8List> labProcurementPdf(
    LabCourseNeed need, {
    DateTime? date,
  }) async {
    final stemma = await _stemma();
    final d = date ?? DateTime.now();
    final missing = need.missingItems;
    final rows = <List<String>>[
      for (var i = 0; i < missing.length; i++)
        [
          '${i + 1}',
          missing[i].item.nome,
          missing[i].item.categoria.label,
          '${fmtLabNum(missing[i].fabbisogno)} ${missing[i].item.unita}',
          '${fmtLabNum(missing[i].giacenza)} ${missing[i].item.unita}',
          '${fmtLabNum(missing[i].mancanza)} ${missing[i].item.unita}',
        ],
    ];
    final typeLabel = need.courseType == null
        ? need.course.courseTypeId
        : '${need.courseType!.code} - ${need.courseType!.name}';
    final coverage = '${need.plannedTasksCount}/${need.totalTasksCount} task con piano'
        '${need.missingPlanTasks.isEmpty ? '' : ' (${need.missingPlanTasks.length} senza piano)'}';
    final doc = pw.Document(title: _pdfSafe('Richiesta approvvigionamento ${need.course.title}'));
    doc.addPage(_formPage(
      'LABORATORIO',
      stemma,
      'Richiesta di approvvigionamento laboratorio',
      need.course.title,
      [
        _bar('Dati del corso'),
        _fields([
          ('Corso', need.course.title),
          ('Tipo corso', typeLabel),
          ('Data richiesta', _dateFmt.format(d)),
          ('Frequentatori', '${need.attendeeCount}'),
        ], [2.6, 2.4, 1.1, 0.9]),
        _fields([
          ('Copertura piani di laboratorio', coverage),
          ('Postazioni tipiche', '${need.typicalStations} (${need.typicalPerPostazione} freq./post.)'),
          ('Voci mancanti', '${missing.length}'),
        ], [2.5, 2.0, 1.0]),
        _bar('Materiali da approvvigionare (solo mancanze)'),
        _formTable(
          ['N.', 'Articolo', 'Categoria', 'Fabbisogno', 'Giacenza', 'Mancanza'],
          rows,
          [0.45, 4.2, 1.25, 0.95, 0.95, 0.95],
        ),
        if (missing.isEmpty)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 4),
            child: pw.Text(
              _pdfSafe('Nessuna mancanza rilevata per i piani attualmente inseriti.'),
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
            ),
          ),
        _bar('Approvazione'),
        _fields([('Luogo e data', _firma), ('Il Training Manager', _firma)]),
      ],
    ));
    return doc.save();
  }

  static Future<void> downloadLabProcurement(LabCourseNeed need, {DateTime? date}) async {
    final d = date ?? DateTime.now();
    await downloadPdf(
      await labProcurementPdf(need, date: d),
      _file('Richiesta_approvvigionamento_${need.course.title}_${DateFormat('yyyy-MM-dd').format(d)}.pdf'),
    );
  }

  // ── Piani di laboratorio (Data Module IETP / S1000D) e Fabbisogno completo ──

  static String _fmtLabAgg(String agg) {
    final d = DateTime.tryParse(agg.trim());
    if (d != null) return _dateFmt.format(d);
    return agg.trim().isEmpty ? '-' : agg.trim();
  }

  static String _labTaskTitle(PracticalTask task) =>
      task.name.trim().isNotEmpty ? task.name.trim() : 'Task ${task.programTaskId}';

  static pw.Widget _labEmptyNote(String text) => pw.Container(
        width: double.infinity,
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        decoration: const pw.BoxDecoration(
          border: pw.Border(left: _line, right: _line, bottom: _line),
        ),
        child: pw.Text(
          _pdfSafe(text),
          style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700),
        ),
      );

  static double _measureHeight(pw.Context ctx, double maxWidth, pw.Widget widget) =>
      pw.Widget.measure(
        widget,
        context: ctx,
        constraints: pw.BoxConstraints(maxWidth: maxWidth),
      ).y;

  static double _labBodyHeight(
    pw.Context ctx,
    double maxWidth, {
    required pw.EdgeInsets margin,
    required pw.Widget Function() sampleHeader,
    required pw.Widget Function() sampleFooter,
  }) {
    final headerH = _measureHeight(ctx, maxWidth, sampleHeader());
    final footerH = _measureHeight(ctx, maxWidth, sampleFooter());
    return PdfPageFormat.a4.height - margin.vertical - headerH - footerH - 2.0;
  }

  static pw.Widget _labKeepTogether(
    pw.Context ctx,
    double maxWidth,
    double bodyHeight,
    pw.Widget Function() build,
  ) {
    final h = _measureHeight(ctx, maxWidth, build());
    final w = build();
    return h <= bodyHeight ? pw.Inseparable(child: w) : w;
  }

  /// Sezione con barra del titolo (+ eventuale nota) e tabella:
  /// - se l'intera sezione entra in una pagina, usa [pw.Inseparable] così va
  ///   tutta alla pagina successiva se non c'è spazio;
  /// - se supera una pagina, garantisce con [pw.NewPage] che barra, eventuale
  ///   nota, intestazione colonne e almeno le prime righe stiano insieme, poi
  ///   la tabella si spezza ripetendo l'intestazione colonne in cima.
  static List<pw.Widget> _labTableSection({
    required pw.Context ctx,
    required double maxWidth,
    required double bodyHeight,
    required pw.Widget Function() buildHead,
    required int rowCount,
    pw.TableRow Function()? buildHeaderRow,
    required pw.TableRow Function(int index) buildRow,
    pw.Widget Function()? buildEmpty,
    required pw.TableBorder border,
    required Map<int, pw.TableColumnWidth> columnWidths,
    pw.TableCellVerticalAlignment defaultVerticalAlignment =
        pw.TableCellVerticalAlignment.middle,
    int minRowsTogether = 2,
  }) {
    if (rowCount == 0) {
      return [
        pw.Inseparable(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              buildHead(),
              if (buildEmpty != null) buildEmpty(),
            ],
          ),
        ),
      ];
    }

    pw.Table makeTable(int count) => pw.Table(
          border: border,
          columnWidths: columnWidths,
          defaultVerticalAlignment: defaultVerticalAlignment,
          children: [
            if (buildHeaderRow != null) buildHeaderRow(),
            for (var i = 0; i < count; i++) buildRow(i),
          ],
        );

    double sectionH(int count) =>
        _measureHeight(ctx, maxWidth, buildHead()) +
        _measureHeight(ctx, maxWidth, makeTable(count));

    final totalH = sectionH(rowCount);
    if (totalH <= bodyHeight) {
      return [
        pw.Inseparable(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              buildHead(),
              makeTable(rowCount),
            ],
          ),
        ),
      ];
    }

    var k = math.min(minRowsTogether, rowCount);
    var minStartH = sectionH(k);
    while (k > 1 && minStartH > bodyHeight) {
      k--;
      minStartH = sectionH(k);
    }
    final guard = math.min(minStartH + 1.5, bodyHeight);
    return [
      if (minStartH <= bodyHeight) pw.NewPage(freeSpace: guard),
      buildHead(),
      makeTable(rowCount),
    ];
  }

  static pw.Widget _labFooterBox(String leftText, String pageText) =>
      pw.Container(
        margin: const pw.EdgeInsets.only(top: 6),
        padding: const pw.EdgeInsets.only(top: 4),
        decoration: const pw.BoxDecoration(
          border: pw.Border(
            top: pw.BorderSide(color: PdfColors.grey400, width: 0.4),
          ),
        ),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              _pdfSafe(leftText),
              style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey600),
            ),
            pw.Text(
              pageText,
              style: pw.TextStyle(
                fontSize: 7,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.grey700,
              ),
            ),
          ],
        ),
      );

  static pw.Widget _labPlanFooterBox(String dmc, String pageText) =>
      pw.Container(
        margin: const pw.EdgeInsets.only(top: 6),
        padding: const pw.EdgeInsets.only(top: 4),
        decoration: const pw.BoxDecoration(
          border: pw.Border(
            top: pw.BorderSide(color: PdfColors.grey400, width: 0.4),
          ),
        ),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.Text(
              _pdfSafe(dmc),
              style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700),
            ),
            pw.SizedBox(width: 8),
            pw.Expanded(
              child: pw.Text(
                _pdfSafe(
                  'Documento didattico - non sostituisce la pubblicazione tecnica del sistema',
                ),
                textAlign: pw.TextAlign.center,
                style:
                    const pw.TextStyle(fontSize: 7, color: PdfColors.grey600),
              ),
            ),
            pw.SizedBox(width: 8),
            pw.Text(
              pageText,
              style: pw.TextStyle(
                fontSize: 7,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.grey700,
              ),
            ),
          ],
        ),
      );

  static List<pw.Widget> _labMaterialSection({
    required pw.Context ctx,
    required double maxWidth,
    required double bodyHeight,
    required String title,
    required List<(LabMaterial, LabItem?)> entries,
    required String emptyMessage,
  }) {
    const zebra = pw.BoxDecoration(color: PdfColors.grey50);
    const headBg = pw.BoxDecoration(color: PdfColors.grey200);
    return _labTableSection(
      ctx: ctx,
      maxWidth: maxWidth,
      bodyHeight: bodyHeight,
      buildHead: () => _bar(title),
      rowCount: entries.length,
      buildHeaderRow: () => pw.TableRow(
        repeat: true,
        decoration: headBg,
        children: [
          _cell('N.', bold: true, size: 7.5, center: true),
          _cell('Denominazione', bold: true, size: 7.5),
          _cell('Quantità', bold: true, size: 7.5, center: true),
          _cell('Assegnazione', bold: true, size: 7.5),
        ],
      ),
      buildRow: (i) {
        final (mat, item) = entries[i];
        final baseName = item?.nome.trim().isNotEmpty == true
            ? item!.nome.trim()
            : 'Articolo non trovato (${mat.item})';
        final label = item?.categoria == LabCategory.strumento
            ? '$baseName (strumento)'
            : baseName;
        final qty = '${fmtLabNum(mat.qta)} ${item?.unita ?? 'pz'}';
        final per = mat.isPerFrequentatore
            ? 'Per frequentatore'
            : 'Per postazione';
        return pw.TableRow(
          decoration: i.isOdd ? zebra : null,
          children: [
            _cell('${i + 1}', size: 8.5, center: true),
            _cell(label, size: 8.5),
            _cell(qty, size: 8.5, center: true),
            _cell(per, size: 8.5),
          ],
        );
      },
      buildEmpty: () => _labEmptyNote(emptyMessage),
      border: const pw.TableBorder(
        left: _line,
        right: _line,
        bottom: _line,
        horizontalInside: _line,
        verticalInside: _line,
      ),
      columnWidths: const {
        0: pw.FixedColumnWidth(26),
        1: pw.FlexColumnWidth(4.2),
        2: pw.FixedColumnWidth(68),
        3: pw.FixedColumnWidth(92),
      },
    );
  }

  static pw.Widget _labDmIdentificationBar({
    required String dmc,
    required String title,
    required LabPlan plan,
  }) {
    final revStr = plan.rev.toString().padLeft(2, '0');
    final aggStr = _fmtLabAgg(plan.agg);
    final statusFill = plan.bozza
        ? const PdfColor.fromInt(0xFFFDE68A)
        : const PdfColor.fromInt(0xFFD3EFDF);
    final statusBorder =
        plan.bozza ? PdfColors.red700 : PdfColors.green800;
    final statusText = plan.bozza ? PdfColors.red900 : PdfColors.green900;

    return pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 8),
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: pw.BoxDecoration(
        color: PdfColors.grey100,
        border: pw.Border.all(color: PdfColors.grey700, width: 0.7),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Expanded(
                child: pw.Text(
                  _pdfSafe('DMC: $dmc'),
                  style: pw.TextStyle(
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
              pw.SizedBox(width: 8),
              pw.Container(
                padding:
                    const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: pw.BoxDecoration(
                  color: statusFill,
                  border: pw.Border.all(color: statusBorder, width: 0.9),
                ),
                child: pw.Text(
                  plan.bozza ? 'BOZZA' : 'APPROVATO',
                  style: pw.TextStyle(
                    fontSize: 8.5,
                    fontWeight: pw.FontWeight.bold,
                    color: statusText,
                  ),
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 3),
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Text(
                  _pdfSafe(title),
                  style: pw.TextStyle(
                    fontSize: 9.5,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
              pw.SizedBox(width: 10),
              pw.Text(
                _pdfSafe('Rev. $revStr  |  Agg. $aggStr'),
                style: const pw.TextStyle(
                    fontSize: 8, color: PdfColors.grey700),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static void _addLabPlanPages(
    pw.Document doc, {
    required pw.MemoryImage stemma,
    required LabTaskRef taskRef,
    required LabPlan plan,
    required Map<String, LabItem> itemsMap,
    String? outlineAnchor,
  }) {
    final t = taskRef.task;
    final m = taskRef.module;
    final s = taskRef.submodule;
    final dmc = LabService.dataModuleCode(taskRef, rev: plan.rev);
    final taskTitle = 'Task ${t.programTaskId} - ${_labTaskTitle(t)}';
    final courseTypeLabel = _courseTypeLine(taskRef.courseType) ?? '-';
    final effectivePerPost = plan.perPostazione < 1 ? 1 : plan.perPostazione;
    final perPostLabel = effectivePerPost == 1
        ? '1 frequentatore per postazione'
        : '$effectivePerPost frequentatori per postazione';

    final supportEntries = <(LabMaterial, LabItem?)>[];
    final consumableEntries = <(LabMaterial, LabItem?)>[];
    final componentEntries = <(LabMaterial, LabItem?)>[];
    for (final mat in plan.materiali) {
      final item = itemsMap[mat.item];
      final cat = item?.categoria ?? LabCategory.attrezzo;
      switch (cat) {
        case LabCategory.attrezzo:
        case LabCategory.strumento:
          supportEntries.add((mat, item));
        case LabCategory.consumabile:
          consumableEntries.add((mat, item));
        case LabCategory.componente:
          componentEntries.add((mat, item));
      }
    }

    final safetyText = plan.sicurezza.trim().isNotEmpty
        ? plan.sicurezza.trim()
        : 'Attenersi alle prescrizioni di sicurezza e ai DPI previsti dalla pubblicazione tecnica del sistema.';

    const pageMargin = pw.EdgeInsets.fromLTRB(36, 30, 36, 30);
    final maxWidth = PdfPageFormat.a4.width - pageMargin.horizontal;

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: pageMargin,
        maxPages: _maxPages,
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        header: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            _formHead(stemma, 'IETP-LAB', 'Piano di laboratorio', ctx),
            _labDmIdentificationBar(dmc: dmc, title: taskTitle, plan: plan),
          ],
        ),
        footer: (ctx) =>
            _labPlanFooterBox(dmc, 'Pagina ${ctx.pageNumber} di ${ctx.pagesCount}'),
        build: (ctx) {
          final bodyH = _labBodyHeight(
            ctx,
            maxWidth,
            margin: pageMargin,
            sampleHeader: () => pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                _formHeadBox(
                    stemma, 'IETP-LAB', 'Piano di laboratorio', 'Pag. 99 di 99'),
                _labDmIdentificationBar(dmc: dmc, title: taskTitle, plan: plan),
              ],
            ),
            sampleFooter: () => _labPlanFooterBox(dmc, 'Pagina 99 di 99'),
          );

          return [
            if (outlineAnchor != null)
              pw.Outline(
                name: outlineAnchor,
                title: _pdfSafe('$dmc - $taskTitle'),
              ),
            _labKeepTogether(
              ctx,
              maxWidth,
              bodyH,
              () => pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  _bar('1. Identificazione e applicabilità'),
                  _fields([
                    ('Tipo corso', courseTypeLabel),
                    ('Modulo', 'M${m.displayCode} - ${m.name}'),
                  ], [1.4, 2.6]),
                  _fields([
                    ('Sottomodulo', '${s.code} - ${s.name}'),
                    ('Task n.', '${t.programTaskId} - ${_labTaskTitle(t)}'),
                    ('Ore previste', '${fmtLabNum(t.plannedHours)} h'),
                  ], [2.2, 2.3, 0.8]),
                  if (plan.obiettivo.trim().isNotEmpty)
                    _fields([('Obiettivo didattico', plan.obiettivo.trim())]),
                ],
              ),
            ),
            _labKeepTogether(
              ctx,
              maxWidth,
              bodyH,
              () => pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  _bar('2. Condizioni preliminari'),
                  _fields([
                    ('Postazione', perPostLabel),
                    ('Tempo previsto', '${fmtLabNum(t.plannedHours)} h'),
                    ('Documentazione', 'Pubblicazione tecnica del sistema'),
                  ], [1.6, 0.9, 2.2]),
                ],
              ),
            ),
            ..._labMaterialSection(
              ctx: ctx,
              maxWidth: maxWidth,
              bodyHeight: bodyH,
              title: '3. Attrezzature di supporto',
              entries: supportEntries,
              emptyMessage:
                  'Nessuna attrezzatura o strumento di supporto previsto.',
            ),
            ..._labMaterialSection(
              ctx: ctx,
              maxWidth: maxWidth,
              bodyHeight: bodyH,
              title: '4. Consumabili',
              entries: consumableEntries,
              emptyMessage: 'Nessun materiale consumabile previsto.',
            ),
            ..._labMaterialSection(
              ctx: ctx,
              maxWidth: maxWidth,
              bodyHeight: bodyH,
              title: '5. Componenti, mockup e simulacri',
              entries: componentEntries,
              emptyMessage:
                  'Nessun componente, mockup o simulacro previsto.',
            ),
            _labKeepTogether(
              ctx,
              maxWidth,
              bodyH,
              () => pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  _bar('6. Sicurezza'),
                  pw.Container(
                    margin: const pw.EdgeInsets.only(top: 4),
                    padding: const pw.EdgeInsets.all(8),
                    decoration: pw.BoxDecoration(
                      color: const PdfColor.fromInt(0xFFFEF2F2),
                      border: pw.Border.all(color: PdfColors.red700, width: 1.5),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'AVVERTENZA',
                          style: pw.TextStyle(
                            fontSize: 9.5,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColors.red700,
                          ),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Text(
                          _pdfSafe(safetyText),
                          softWrap: true,
                          style:
                              const pw.TextStyle(fontSize: 9, lineSpacing: 1.5),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            ..._labTableSection(
              ctx: ctx,
              maxWidth: maxWidth,
              bodyHeight: bodyH,
              buildHead: () => _bar('7. Procedura'),
              rowCount: plan.passi.length,
              buildEmpty: () =>
                  _labEmptyNote('Nessun passo operativo definito.'),
              buildHeaderRow: () => pw.TableRow(
                repeat: true,
                decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                children: [
                  _cell('N.', bold: true, size: 7.5, center: true),
                  _cell('Descrizione operazione', bold: true, size: 7.5),
                  _cell('Eseg.', bold: true, size: 7.5, center: true),
                ],
              ),
              buildRow: (i) => pw.TableRow(
                decoration: i.isOdd
                    ? const pw.BoxDecoration(color: PdfColors.grey50)
                    : null,
                children: [
                  pw.Container(
                    alignment: pw.Alignment.topCenter,
                    padding: const pw.EdgeInsets.symmetric(
                        horizontal: 4, vertical: 5),
                    child: pw.Text(
                      '${i + 1}.',
                      style: pw.TextStyle(
                        fontSize: 9,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(
                        horizontal: 6, vertical: 5),
                    child: pw.Text(
                      _pdfSafe(plan.passi[i]),
                      softWrap: true,
                      style:
                          const pw.TextStyle(fontSize: 9, lineSpacing: 1.5),
                    ),
                  ),
                  pw.Container(
                    alignment: pw.Alignment.center,
                    padding: const pw.EdgeInsets.symmetric(vertical: 5),
                    child: pw.Container(
                      width: 11,
                      height: 11,
                      decoration: pw.BoxDecoration(
                        border: pw.Border.all(
                          color: PdfColors.grey800,
                          width: 0.8,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              border: const pw.TableBorder(
                left: _line,
                right: _line,
                bottom: _line,
                horizontalInside: _line,
                verticalInside: _line,
              ),
              columnWidths: const {
                0: pw.FixedColumnWidth(26),
                1: pw.FlexColumnWidth(),
                2: pw.FixedColumnWidth(34),
              },
            ),
            _labKeepTogether(
              ctx,
              maxWidth,
              bodyH,
              () => pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  _bar('8. Requisiti dopo il lavoro'),
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(
                        horizontal: 6, vertical: 5),
                    decoration: const pw.BoxDecoration(
                      border:
                          pw.Border(left: _line, right: _line, bottom: _line),
                    ),
                    child: pw.Text(
                      _pdfSafe(
                        'Al termine dell\'attività pratica procedere alla registrazione sul libretto dei task pratici del frequentatore e alla valutazione a cura del Tecnico Istruttore.',
                      ),
                      style:
                          const pw.TextStyle(fontSize: 8.5, lineSpacing: 1.4),
                    ),
                  ),
                  _fields(
                    [('Tecnico Istruttore', _firma), ('Data', _firma)],
                    [2, 1],
                  ),
                ],
              ),
            ),
          ];
        },
      ),
    );
  }

  /// Piano di laboratorio come Data Module IETP (stile S1000D, in italiano).
  static Future<Uint8List> labPlanPdf({
    required LabTaskRef taskRef,
    required LabPlan plan,
    Map<String, LabItem> itemsMap = const {},
  }) async {
    final stemma = await _stemma();
    final dmc = LabService.dataModuleCode(taskRef, rev: plan.rev);
    final doc = pw.Document(title: _pdfSafe(dmc));
    _addLabPlanPages(
      doc,
      stemma: stemma,
      taskRef: taskRef,
      plan: plan,
      itemsMap: itemsMap,
    );
    return doc.save();
  }

  static Future<void> downloadLabPlan({
    required LabTaskRef taskRef,
    required LabPlan plan,
    Map<String, LabItem> itemsMap = const {},
  }) async {
    final dmc = LabService.dataModuleCode(taskRef, rev: plan.rev);
    await downloadPdf(
      await labPlanPdf(taskRef: taskRef, plan: plan, itemsMap: itemsMap),
      _file('$dmc.pdf'),
    );
  }

  /// Manuale completo dei piani di laboratorio per un tipo corso: copertina,
  /// indice dei data module (con stato e pagina) e ogni data module su pagina nuova.
  static Future<Uint8List> labManualPdf({
    required CourseTypeInfo courseType,
    required Map<String, LabPlan> piani,
    Map<String, LabItem> itemsMap = const {},
    bool includeDrafts = false,
    DateTime? date,
  }) async {
    final stemma = await _stemma();
    final d = date ?? DateTime.now();
    final tasks = LabService.tasksForCourseType(courseType);
    final doc = pw.Document(
      title: _pdfSafe('Piani di laboratorio - ${courseType.name}'),
    );

    final indexEntries = <({
      String dmc,
      String title,
      String rev,
      String status,
      bool isDraft,
      bool isMissing,
      String? anchor,
    })>[];

    var includedCount = 0;
    for (var i = 0; i < tasks.length; i++) {
      final ref = tasks[i];
      final plan = piani['${ref.task.id}'];
      final title = 'Task ${ref.task.programTaskId} - ${_labTaskTitle(ref.task)}';

      if (plan == null) {
        indexEntries.add((
          dmc: LabService.dataModuleCode(ref, rev: 0),
          title: title,
          rev: '-',
          status: 'Piano non redatto',
          isDraft: false,
          isMissing: true,
          anchor: null,
        ));
        continue;
      }

      final dmc = LabService.dataModuleCode(ref, rev: plan.rev);
      final revStr = plan.rev.toString().padLeft(2, '0');
      if (plan.bozza && !includeDrafts) {
        indexEntries.add((
          dmc: dmc,
          title: title,
          rev: revStr,
          status: 'Bozza (non incluso)',
          isDraft: true,
          isMissing: true,
          anchor: null,
        ));
        continue;
      }

      final anchor = 'dm_${i}_${ref.task.id}';
      includedCount++;
      _addLabPlanPages(
        doc,
        stemma: stemma,
        taskRef: ref,
        plan: plan,
        itemsMap: itemsMap,
        outlineAnchor: anchor,
      );
      indexEntries.add((
        dmc: dmc,
        title: title,
        rev: revStr,
        status: plan.bozza ? 'BOZZA' : 'Approvato',
        isDraft: plan.bozza,
        isMissing: false,
        anchor: anchor,
      ));
    }

    final outlinesByAnchor = <String, PdfOutline>{
      for (final o in doc.document.outline.outlines)
        if (o.anchor != null) o.anchor!: o,
    };

    final courseTypeLabel = _courseTypeLine(courseType) ?? courseType.code;
    const manualMargin = pw.EdgeInsets.fromLTRB(36, 30, 36, 30);
    final manualWidth = PdfPageFormat.a4.width - manualMargin.horizontal;
    final manualFooterLeft =
        'Piani di laboratorio - ${courseType.code} - ${_dateFmt.format(d)}';
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: manualMargin,
        maxPages: _maxPages,
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        header: (ctx) =>
            _formHead(stemma, 'IETP-LAB', 'Manuale dei piani di laboratorio', ctx),
        footer: (ctx) => _labFooterBox(
            manualFooterLeft, 'Pagina ${ctx.pageNumber} di ${ctx.pagesCount}'),
        build: (ctx) {
          final bodyH = _labBodyHeight(
            ctx,
            manualWidth,
            margin: manualMargin,
            sampleHeader: () => _formHeadBox(stemma, 'IETP-LAB',
                'Manuale dei piani di laboratorio', 'Pag. 99 di 99'),
            sampleFooter: () =>
                _labFooterBox(manualFooterLeft, 'Pagina 99 di 99'),
          );
          return [
            _labKeepTogether(
              ctx,
              manualWidth,
              bodyH,
              () => pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  pw.SizedBox(height: 6),
                  pw.Text(
                    _pdfSafe('Piani di laboratorio - ${courseType.name}'),
                    style: pw.TextStyle(
                        fontSize: 16, fontWeight: pw.FontWeight.bold),
                  ),
                  pw.SizedBox(height: 6),
                  _fields([
                    ('Tipo corso', courseTypeLabel),
                    ('Data di stampa', _dateFmt.format(d)),
                    ('Data module inclusi', '$includedCount'),
                  ], [2.4, 1.1, 1.1]),
                  _fields([
                    (
                      'Copertura e ambito',
                      '$includedCount data module su ${tasks.length} task pratici del programma (${includeDrafts ? 'inclusi piani in bozza' : 'solo piani approvati'})',
                    ),
                  ]),
                ],
              ),
            ),
            ..._labTableSection(
              ctx: ctx,
              maxWidth: manualWidth,
              bodyHeight: bodyH,
              buildHead: () => _bar('Indice dei data module'),
              rowCount: indexEntries.length,
              buildEmpty: () => _labEmptyNote(
                  'Nessun task pratico definito per questo tipo corso.'),
              buildHeaderRow: () => pw.TableRow(
                repeat: true,
                decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                children: [
                  _cell('DMC', bold: true, size: 7.5),
                  _cell('Titolo', bold: true, size: 7.5),
                  _cell('Rev.', bold: true, size: 7.5, center: true),
                  _cell('Stato', bold: true, size: 7.5, center: true),
                  _cell('Pag.', bold: true, size: 7.5, center: true),
                ],
              ),
              buildRow: (i) {
                final e = indexEntries[i];
                final outline =
                    e.anchor == null ? null : outlinesByAnchor[e.anchor!];
                final statusFill = e.isMissing
                    ? null
                    : (e.isDraft
                        ? const PdfColor.fromInt(0xFFFDE68A)
                        : const PdfColor.fromInt(0xFFD3EFDF));
                final dmcCell = outline?.anchor != null
                    ? pw.Link(
                        destination: outline!.anchor!,
                        child: pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(
                              horizontal: 4, vertical: 3),
                          child: pw.Text(
                            _pdfSafe(e.dmc),
                            style: const pw.TextStyle(
                              fontSize: 7.5,
                              color: PdfColors.blue800,
                            ),
                          ),
                        ),
                      )
                    : _cell(e.dmc, size: 7.5);
                final pageCell = outline != null && outline.anchor != null
                    ? pw.Link(
                        destination: outline.anchor!,
                        child: pw.Container(
                          alignment: pw.Alignment.centerRight,
                          padding: const pw.EdgeInsets.symmetric(
                              horizontal: 5, vertical: 3),
                          child: pw.DelayedWidget(
                            build: (_) => pw.Text(
                              outline.page ?? '',
                              textAlign: pw.TextAlign.right,
                              style: const pw.TextStyle(fontSize: 8),
                            ),
                          ),
                        ),
                      )
                    : _cell('-', size: 8, center: true);

                return pw.TableRow(
                  decoration: i.isOdd
                      ? const pw.BoxDecoration(color: PdfColors.grey50)
                      : null,
                  children: [
                    dmcCell,
                    _cell(e.title, size: 8),
                    _cell(e.rev, size: 8, center: true),
                    _cell(
                      e.status,
                      size: 7.5,
                      bold: !e.isMissing && e.isDraft,
                      fill: statusFill,
                      center: true,
                    ),
                    pageCell,
                  ],
                );
              },
              border: const pw.TableBorder(
                left: _line,
                right: _line,
                bottom: _line,
                horizontalInside: _line,
                verticalInside: _line,
              ),
              columnWidths: const {
                0: pw.FlexColumnWidth(2.6),
                1: pw.FlexColumnWidth(3.4),
                2: pw.FixedColumnWidth(32),
                3: pw.FlexColumnWidth(1.5),
                4: pw.FixedColumnWidth(34),
              },
            ),
          ];
        },
      ),
      index: 0,
    );

    return doc.save();
  }

  static Future<void> downloadLabManual({
    required CourseTypeInfo courseType,
    required Map<String, LabPlan> piani,
    Map<String, LabItem> itemsMap = const {},
    bool includeDrafts = false,
    DateTime? date,
  }) async {
    final d = date ?? DateTime.now();
    await downloadPdf(
      await labManualPdf(
        courseType: courseType,
        piani: piani,
        itemsMap: itemsMap,
        includeDrafts: includeDrafts,
        date: d,
      ),
      _file(
        'Piani_laboratorio_${courseType.code}_${DateFormat('yyyy-MM-dd').format(d)}.pdf',
      ),
    );
  }

  /// Fabbisogno completo di laboratorio di un corso (da allegare a giustificativo
  /// di acquisto o riesame di direzione), basato su [LabService.computeCourseNeed].
  static Future<Uint8List> labNeedsReportPdf(
    LabCourseNeed need, {
    String notes = '',
    DateTime? date,
  }) async {
    final stemma = await _stemma();
    final d = date ?? DateTime.now();
    final course = need.course;
    final typeLabel =
        _courseTypeLine(need.courseType) ?? need.course.courseTypeId;
    final startStr =
        course.startDate == null ? 'Da definire' : _dateFmt.format(course.startDate!);
    final endStr =
        course.endDate == null ? 'Da definire' : _dateFmt.format(course.endDate!);
    final stationsStr = need.minStations != need.maxStations
        ? '${need.typicalStations} tipiche (da ${need.minStations} a ${need.maxStations} nei task, ${need.typicalPerPostazione}/post.)'
        : '${need.typicalStations} (${need.typicalPerPostazione} freq./post.)';
    final coverageStr = need.draftPlansCount > 0
        ? '${need.plannedTasksCount}/${need.totalTasksCount} task con piano (${need.draftPlansCount} in bozza)'
        : '${need.plannedTasksCount}/${need.totalTasksCount} task con piano';

    pw.Widget numCell(String text, {bool bold = false, PdfColor? fill, PdfColor? color}) =>
        pw.Container(
          color: fill,
          padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
            _pdfSafe(text),
            textAlign: pw.TextAlign.right,
            style: pw.TextStyle(
              fontSize: 8.5,
              fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
              color: color,
            ),
          ),
        );

    final doc = pw.Document(
      title: _pdfSafe('Fabbisogno di laboratorio ${course.title}'),
    );
    const reportMargin = pw.EdgeInsets.fromLTRB(36, 30, 36, 30);
    final reportWidth = PdfPageFormat.a4.width - reportMargin.horizontal;
    final reportFooterLeft =
        'Fabbisogno di laboratorio - ${course.title} - stampato il ${_dateFmt.format(d)}';
    final noteParas = notes.trim().isEmpty
        ? const <String>[]
        : notes.trim().replaceAll('\r\n', '\n').split('\n');

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: reportMargin,
        maxPages: _maxPages,
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        header: (ctx) => _formHead(
          stemma,
          'LABORATORIO',
          'Fabbisogno di laboratorio del corso',
          ctx,
        ),
        footer: (ctx) => _labFooterBox(
            reportFooterLeft, 'Pagina ${ctx.pageNumber} di ${ctx.pagesCount}'),
        build: (ctx) {
          final bodyH = _labBodyHeight(
            ctx,
            reportWidth,
            margin: reportMargin,
            sampleHeader: () => _formHeadBox(stemma, 'LABORATORIO',
                'Fabbisogno di laboratorio del corso', 'Pag. 99 di 99'),
            sampleFooter: () =>
                _labFooterBox(reportFooterLeft, 'Pagina 99 di 99'),
          );

          return [
            _labKeepTogether(
              ctx,
              reportWidth,
              bodyH,
              () => pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  _bar('Dati del corso'),
                  _fields([
                    ('Corso', course.title),
                    ('Tipo corso', typeLabel),
                    ('Data stampa', _dateFmt.format(d)),
                  ], [2.4, 2.2, 1.0]),
                  _fields([
                    ('Data inizio', startStr),
                    ('Data fine', endStr),
                    ('Frequentatori', '${need.attendeeCount}'),
                    ('Postazioni', stationsStr),
                  ], [1.0, 1.0, 0.9, 2.2]),
                  _fields([
                    ('Copertura piani di laboratorio', coverageStr),
                    (
                      'Voci totali / da approvvigionare',
                      '${need.items.length} / ${need.missingItemsCount}'
                    ),
                  ], [2.5, 1.8]),
                ],
              ),
            ),
            _labKeepTogether(
              ctx,
              reportWidth,
              bodyH,
              () => pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  _bar('Sintesi per categoria'),
                  pw.Table(
                    border: const pw.TableBorder(
                      left: _line,
                      right: _line,
                      bottom: _line,
                      horizontalInside: _line,
                      verticalInside: _line,
                    ),
                    columnWidths: const {
                      0: pw.FlexColumnWidth(2.6),
                      1: pw.FlexColumnWidth(1.2),
                      2: pw.FlexColumnWidth(1.4),
                    },
                    children: [
                      pw.TableRow(
                        decoration:
                            const pw.BoxDecoration(color: PdfColors.grey200),
                        children: [
                          _cell('Categoria', bold: true, size: 7.5),
                          _cell('Voci totali',
                              bold: true, size: 7.5, center: true),
                          _cell('Voci da approvvigionare',
                              bold: true, size: 7.5, center: true),
                        ],
                      ),
                      for (final cat in LabCategory.values)
                        () {
                          final st = need.categoryStats(cat);
                          return pw.TableRow(
                            children: [
                              _cell(cat.pluralLabel, size: 8.5),
                              _cell('${st.total}', size: 8.5, center: true),
                              _cell(
                                '${st.missing}',
                                size: 8.5,
                                bold: st.missing > 0,
                                center: true,
                              ),
                            ],
                          );
                        }(),
                      pw.TableRow(
                        decoration:
                            const pw.BoxDecoration(color: PdfColors.grey100),
                        children: [
                          _cell('Totale complessivo', bold: true, size: 8.5),
                          _cell('${need.items.length}',
                              bold: true, size: 8.5, center: true),
                          _cell(
                            '${need.missingItemsCount}',
                            bold: true,
                            size: 8.5,
                            center: true,
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
            for (final cat in LabCategory.values)
              ...() {
                final catItems = need.itemsForCategory(cat);
                return _labTableSection(
                  ctx: ctx,
                  maxWidth: reportWidth,
                  bodyHeight: bodyH,
                  buildHead: () =>
                      _bar('${cat.groupLabel} (${catItems.length})'),
                  rowCount: catItems.length,
                  buildEmpty: () => _labEmptyNote(
                      'Nessuna voce prevista per questa categoria.'),
                  buildHeaderRow: () => pw.TableRow(
                    repeat: true,
                    decoration:
                        const pw.BoxDecoration(color: PdfColors.grey200),
                    children: [
                      _cell('Articolo', bold: true, size: 7.5),
                      _cell('Unità', bold: true, size: 7.5, center: true),
                      _cell('Fabbisogno', bold: true, size: 7.5, center: true),
                      _cell('Giacenza', bold: true, size: 7.5, center: true),
                      _cell('Mancanza', bold: true, size: 7.5, center: true),
                      _cell('Task che lo usano', bold: true, size: 7.5),
                    ],
                  ),
                  buildRow: (i) {
                    final r = catItems[i];
                    final taskIds = [
                      for (final u in r.usages) '${u.taskRef.task.programTaskId}',
                    ].join(', ');
                    final missing = r.isMissing;
                    return pw.TableRow(
                      decoration: i.isOdd
                          ? const pw.BoxDecoration(color: PdfColors.grey50)
                          : null,
                      children: [
                        _cell(r.item.nome, size: 8.5),
                        _cell(r.item.unita, size: 8, center: true),
                        numCell(fmtLabNum(r.fabbisogno)),
                        numCell(fmtLabNum(r.giacenza)),
                        numCell(
                          missing ? fmtLabNum(r.mancanza) : '0',
                          bold: missing,
                          fill: missing
                              ? const PdfColor.fromInt(0xFFFEE2E2)
                              : null,
                          color: missing ? PdfColors.red900 : null,
                        ),
                        _cell(taskIds.isEmpty ? '-' : taskIds, size: 8),
                      ],
                    );
                  },
                  border: const pw.TableBorder(
                    left: _line,
                    right: _line,
                    bottom: _line,
                    horizontalInside: _line,
                    verticalInside: _line,
                  ),
                  columnWidths: const {
                    0: pw.FlexColumnWidth(3.4),
                    1: pw.FixedColumnWidth(36),
                    2: pw.FixedColumnWidth(56),
                    3: pw.FixedColumnWidth(50),
                    4: pw.FixedColumnWidth(54),
                    5: pw.FlexColumnWidth(1.8),
                  },
                );
              }(),
            if (need.missingPlanTasks.isNotEmpty)
              ..._labTableSection(
                ctx: ctx,
                maxWidth: reportWidth,
                bodyHeight: bodyH,
                buildHead: () => pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    _bar(
                      'Task pratici senza piano (${need.missingPlanTasks.length})',
                    ),
                    pw.Container(
                      width: double.infinity,
                      padding: const pw.EdgeInsets.symmetric(
                          horizontal: 6, vertical: 4),
                      decoration: const pw.BoxDecoration(
                        color: PdfColor.fromInt(0xFFFFFBEB),
                        border: pw.Border(
                            left: _line, right: _line, bottom: _line),
                      ),
                      child: pw.Text(
                        _pdfSafe(
                          'Nota: fabbisogno non calcolato per questi task in quanto privi di piano di laboratorio.',
                        ),
                        style: pw.TextStyle(
                          fontSize: 8.5,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.amber900,
                        ),
                      ),
                    ),
                  ],
                ),
                rowCount: need.missingPlanTasks.length,
                buildHeaderRow: () => pw.TableRow(
                  repeat: true,
                  decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                  children: [
                    _cell('Mod.', bold: true, size: 7.5, center: true),
                    _cell('Sottomod.', bold: true, size: 7.5, center: true),
                    _cell('Task', bold: true, size: 7.5, center: true),
                    _cell('Denominazione', bold: true, size: 7.5),
                    _cell('Ore', bold: true, size: 7.5, center: true),
                  ],
                ),
                buildRow: (i) {
                  final r = need.missingPlanTasks[i];
                  return pw.TableRow(
                    decoration: i.isOdd
                        ? const pw.BoxDecoration(color: PdfColors.grey50)
                        : null,
                    children: [
                      _cell('M${r.module.displayCode}', size: 8, center: true),
                      _cell(r.submodule.code, size: 8, center: true),
                      _cell('Task ${r.task.programTaskId}',
                          size: 8, center: true),
                      _cell(_labTaskTitle(r.task), size: 8),
                      _cell('${fmtLabNum(r.task.plannedHours)} h',
                          size: 8, center: true),
                    ],
                  );
                },
                border: const pw.TableBorder(
                  left: _line,
                  right: _line,
                  bottom: _line,
                  horizontalInside: _line,
                  verticalInside: _line,
                ),
                columnWidths: const {
                  0: pw.FixedColumnWidth(44),
                  1: pw.FixedColumnWidth(54),
                  2: pw.FixedColumnWidth(48),
                  3: pw.FlexColumnWidth(),
                  4: pw.FixedColumnWidth(38),
                },
                defaultVerticalAlignment: pw.TableCellVerticalAlignment.top,
              ),
            ..._labTableSection(
              ctx: ctx,
              maxWidth: reportWidth,
              bodyHeight: bodyH,
              buildHead: () => _bar('Motivazione / note'),
              rowCount: noteParas.length,
              buildEmpty: () =>
                  _labEmptyNote('Nessuna nota o motivazione inserita.'),
              buildRow: (i) {
                final para = noteParas[i];
                return pw.TableRow(
                  children: [
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(
                          horizontal: 6, vertical: 3),
                      child: pw.Text(
                        _pdfSafe(para.isEmpty ? ' ' : para),
                        softWrap: true,
                        style:
                            const pw.TextStyle(fontSize: 9, lineSpacing: 1.4),
                      ),
                    ),
                  ],
                );
              },
              border: const pw.TableBorder(
                left: _line,
                right: _line,
                bottom: _line,
              ),
              columnWidths: const {0: pw.FlexColumnWidth()},
              defaultVerticalAlignment: pw.TableCellVerticalAlignment.top,
              minRowsTogether: 1,
            ),
            _labKeepTogether(
              ctx,
              reportWidth,
              bodyH,
              () => pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  _bar('Approvazione'),
                  _fields([('Training Manager', _firma), ('Data', _firma)],
                      [2, 1]),
                ],
              ),
            ),
          ];
        },
      ),
    );
    return doc.save();
  }

  static Future<void> downloadLabNeedsReport(
    LabCourseNeed need, {
    String notes = '',
    DateTime? date,
  }) async {
    final d = date ?? DateTime.now();
    await downloadPdf(
      await labNeedsReportPdf(need, notes: notes, date: d),
      _file(
        'Fabbisogno_laboratorio_${need.course.title}_${DateFormat('yyyy-MM-dd').format(d)}.pdf',
      ),
    );
  }

  /// Inventario fisico di laboratorio: elenco raggruppato per categoria con
  /// colonna Giacenza a sistema e colonne vuote Contata / Differenza da
  /// compilare a mano, e firme in fondo.
  static Future<Uint8List> labInventoryPdf(
    List<LabItem> items, {
    DateTime? date,
  }) async {
    final stemma = await _stemma();
    final d = date ?? DateTime.now();
    const invMargin = pw.EdgeInsets.fromLTRB(36, 30, 36, 30);
    final invWidth = PdfPageFormat.a4.width - invMargin.horizontal;
    final footerLeft =
        'Inventario di laboratorio - stampato il ${_dateFmt.format(d)}';

    final byCat = {
      for (final cat in LabCategory.values)
        cat: [
          for (final it in items)
            if (it.categoria == cat) it,
        ]..sort((a, b) => a.nome.toLowerCase().compareTo(b.nome.toLowerCase())),
    };

    pw.Widget numCell(String text) => pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
            _pdfSafe(text),
            textAlign: pw.TextAlign.right,
            style: const pw.TextStyle(fontSize: 8.5),
          ),
        );

    final doc = pw.Document(
      title: _pdfSafe('Inventario di laboratorio ${_dateFmt.format(d)}'),
    );

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: invMargin,
        maxPages: _maxPages,
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        header: (ctx) => _formHead(
          stemma,
          'LABORATORIO',
          'Inventario fisico di laboratorio',
          ctx,
        ),
        footer: (ctx) => _labFooterBox(
          footerLeft,
          'Pagina ${ctx.pageNumber} di ${ctx.pagesCount}',
        ),
        build: (ctx) {
          final bodyH = _labBodyHeight(
            ctx,
            invWidth,
            margin: invMargin,
            sampleHeader: () => _formHeadBox(
              stemma,
              'LABORATORIO',
              'Inventario fisico di laboratorio',
              'Pag. 99 di 99',
            ),
            sampleFooter: () => _labFooterBox(footerLeft, 'Pagina 99 di 99'),
          );

          return [
            _labKeepTogether(
              ctx,
              invWidth,
              bodyH,
              () => pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  _bar('Dati inventario'),
                  _fields([
                    ('Data stampa', _dateFmt.format(d)),
                    ('Voci in elenco', '${items.length}'),
                  ], [1, 1]),
                ],
              ),
            ),
            for (final cat in LabCategory.values)
              ...() {
                final catItems = byCat[cat]!;
                return _labTableSection(
                  ctx: ctx,
                  maxWidth: invWidth,
                  bodyHeight: bodyH,
                  buildHead: () =>
                      _bar('${cat.groupLabel} (${catItems.length})'),
                  rowCount: catItems.length,
                  buildEmpty: () =>
                      _labEmptyNote('Nessuna voce in questa categoria.'),
                  buildHeaderRow: () => pw.TableRow(
                    repeat: true,
                    decoration:
                        const pw.BoxDecoration(color: PdfColors.grey200),
                    children: [
                      _cell('Voce', bold: true, size: 7.5),
                      _cell('Unità', bold: true, size: 7.5, center: true),
                      _cell('Giacenza a sistema',
                          bold: true, size: 7.5, center: true),
                      _cell('Contata', bold: true, size: 7.5, center: true),
                      _cell('Differenza', bold: true, size: 7.5, center: true),
                    ],
                  ),
                  buildRow: (i) {
                    final it = catItems[i];
                    return pw.TableRow(
                      decoration: i.isOdd
                          ? const pw.BoxDecoration(color: PdfColors.grey50)
                          : null,
                      children: [
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(
                              horizontal: 4, vertical: 4.5),
                          child: pw.Text(
                            _pdfSafe(it.nome),
                            style: const pw.TextStyle(fontSize: 8.5),
                          ),
                        ),
                        _cell(it.unita, size: 8, center: true),
                        numCell(fmtLabNum(it.giacenza)),
                        pw.SizedBox(height: 16),
                        pw.SizedBox(height: 16),
                      ],
                    );
                  },
                  border: const pw.TableBorder(
                    left: _line,
                    right: _line,
                    bottom: _line,
                    horizontalInside: _line,
                    verticalInside: _line,
                  ),
                  columnWidths: const {
                    0: pw.FlexColumnWidth(3.5),
                    1: pw.FixedColumnWidth(40),
                    2: pw.FixedColumnWidth(84),
                    3: pw.FixedColumnWidth(72),
                    4: pw.FixedColumnWidth(72),
                  },
                );
              }(),
            _labKeepTogether(
              ctx,
              invWidth,
              bodyH,
              () => pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  _bar('Firme'),
                  _fields(
                    [('Training Manager', _firma), ('Data', _firma)],
                    [2, 1],
                  ),
                ],
              ),
            ),
          ];
        },
      ),
    );
    return doc.save();
  }

  static Future<void> downloadLabInventory(
    List<LabItem> items, {
    DateTime? date,
  }) async {
    final d = date ?? DateTime.now();
    await downloadPdf(
      await labInventoryPdf(items, date: d),
      _file('Inventario_laboratorio_${DateFormat('yyyy-MM-dd').format(d)}.pdf'),
    );
  }

  static const _bandFill = {
    KpiBand.nonAccettabile: PdfColor.fromInt(0xFFF8D7D3),
    KpiBand.buono: PdfColor.fromInt(0xFFFBEAC4),
    KpiBand.ottimo: PdfColor.fromInt(0xFFD3EFDF),
  };

  /// Firma senza ripetere la carica già scritta nell'etichetta del campo.
  static String _signer(String t) {
    final l = t.trim().split('\n');
    return (l.first.toUpperCase().contains('MANAGER') ? l.skip(1) : l).join('\n').trim();
  }

  /// MTOE-QU-01 Indicatori di prestazione (MTOE 3.3). Con [data] vuoto genera
  /// il facsimile per il manuale; con l'analisi del periodo il modulo compilato:
  /// fascia raggiunta evidenziata e dettaglio per corso e modulo.
  static Future<Uint8List> qu01Pdf([KpiQu01Data data = const KpiQu01Data()]) async {
    final stemma = await _stemma();
    final an = data.analysis;
    // ponytail: righe stimate a ~100 caratteri, basta perché il testo precompilato non esca dal campo.
    final righe = data.analisiAzioni.split('\n').fold(0, (n, l) => n + 1 + l.length ~/ 100);
    final analisiH = (righe * 11 + 8).clamp(70, 400).toDouble();
    pw.Widget firma(String t) {
      final n = _signer(t);
      return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        if (n.isNotEmpty) pw.Text(_pdfSafe(n), style: const pw.TextStyle(fontSize: 8.5)),
        _firma,
      ]);
    }

    // Risultato di un indicatore: valore, nota, fascia.
    (String, String, KpiBand?) result(KpiIndicator k) {
      if (an == null) return ('', '', null);
      final r = an.result(k);
      return (r.text, r.note, r.band);
    }

    final indicators = pw.Table(
      border: const pw.TableBorder(
          left: _line, right: _line, bottom: _line, horizontalInside: _line, verticalInside: _line),
      columnWidths: {
        for (final (i, f) in [0.5, 3.6, 1.3, 1.3, 1.2, 2.7].indexed) i: pw.FlexColumnWidth(f)
      },
      defaultVerticalAlignment: pw.TableCellVerticalAlignment.full,
      children: [
        pw.TableRow(children: [
          for (final h in ['Cod.', 'Indicatore e calcolo', 'Non accettabile', 'Buono', 'Ottimo', 'Valore ed esito'])
            _cell(h, bold: true, size: 7),
        ]),
        for (final k in KpiIndicator.values)
          () {
            final (v, note, b) = result(k);
            return pw.TableRow(children: [
              _cell(k.name, size: 8.5),
              _cell(k.title, size: 8.5),
              for (final x in KpiBand.values)
                _cell(k.threshold(x), size: 8.5, bold: b == x, fill: b == x ? _bandFill[x] : null),
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                  if (v.isNotEmpty)
                    pw.Text(_pdfSafe(b == null ? v : '$v  ${b.label}'),
                        style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold)),
                  if (note.isNotEmpty)
                    pw.Text(_pdfSafe(note),
                        style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700)),
                ]),
              ),
            ]);
          }(),
      ],
    );

    // Dettaglio: una riga per corso (totali) e una per modulo, celle colorate per fascia.
    pw.Widget val(String t, KpiBand? b, {bool bold = false}) =>
        _cell(t, size: 8, bold: bold, fill: b == null ? null : _bandFill[b]);
    String nv(double? v, int count) => v == null ? '-' : '${itNum(v, 2)} ($count)';
    String fails(int k, int tot, double? p) => p == null ? '-' : '$k/$tot  ${itNum(p, 1)}%';
    final detail = an == null || an.courses.isEmpty
        ? null
        : pw.Table(
            border: const pw.TableBorder(
                left: _line, right: _line, bottom: _line, horizontalInside: _line, verticalInside: _line),
            columnWidths: {
              for (final (i, w) in [3.6, 1.2, 1.5, 1.5, 1.7].indexed) i: pw.FlexColumnWidth(w)
            },
            defaultVerticalAlignment: pw.TableCellVerticalAlignment.full,
            children: [
              pw.TableRow(children: [
                for (final h in [
                  'Corso e modulo',
                  'a) Scostamento (gg)',
                  'b) Indice qualità (questionari)',
                  'c) Media voti (voti)',
                  'd) Esami insufficienti',
                ])
                  _cell(h, bold: true, size: 7),
              ]),
              for (final c in an.courses) ...[
                pw.TableRow(decoration: const pw.BoxDecoration(color: PdfColors.grey100), children: [
                  _cell(c.course.title, bold: true, size: 8.5),
                  val(c.delayDays == null ? '-' : '${c.delayDays}', KpiIndicator.a.band(c.delayDays),
                      bold: true),
                  val(nv(c.iq, c.responses.length), KpiIndicator.b.band(c.iq), bold: true),
                  val(nv(c.avg, c.scores.length), KpiIndicator.c.band(c.avg), bold: true),
                  val(fails(c.fails, c.exams, c.failPct), KpiIndicator.d.band(c.failPct), bold: true),
                ]),
                for (final m in c.modules)
                  pw.TableRow(children: [
                    _cell('${m.code}  ${m.info.name}', size: 8),
                    _cell('', size: 8),
                    val(nv(m.iq, m.responses.length), KpiIndicator.b.band(m.iq)),
                    val(nv(m.avg, m.scores.length), KpiIndicator.c.band(m.avg)),
                    val(fails(m.fails, m.exams, m.failPct), KpiIndicator.d.band(m.failPct)),
                  ]),
              ],
            ],
          );

    final who = data.semestre.trim();
    final doc = pw.Document(title: _pdfSafe(who.isEmpty ? 'MTOE-QU-01' : 'MTOE-QU-01 $who'));
    doc.addPage(_formPage('MTOE-QU-01', stemma, 'Indicatori di prestazione', who, [
      _bar('Periodo e ambito'),
      _fields([
        ('Semestre e anno', data.semestre),
        ('Corsi considerati', data.corsi),
      ], [2, 5]),
      _bar('Indicatori di prestazione (MTOE 3.3)'),
      indicators,
      if (detail != null) ...[
        _bar('Dettaglio per corso e modulo (fascia raggiunta in colore)'),
        detail,
      ],
      _bar("Analisi e azioni proposte (un valore non accettabile apre un'azione correttiva, MTOE 3.4)"),
      _fields([
        (
          'Analisi delle cause e azioni correttive o preventive',
          // Campo compilabile: le note si scrivono anche nel PDF scaricato, prima delle firme digitali.
          pw.TextField(
            name: 'analisi_azioni',
            child: pw.SizedBox(width: double.infinity, height: analisiH),
            fieldFlags: {PdfFieldFlags.multiline},
            value: data.analisiAzioni.isEmpty ? null : _pdfSafe(data.analisiAzioni),
            textStyle: const pw.TextStyle(fontSize: 9),
          ),
        ),
      ]),
      _bar('Firme'),
      _fields([
        ('Il Training Manager', firma(data.firmaTm)),
        ("L'Examination Manager", firma(data.firmaEm)),
        ('Visto il Quality Manager', firma(data.firmaQm)),
      ]),
    ]));
    return doc.save();
  }

  static Future<void> downloadQu01(KpiQu01Data data) async {
    final tag = data.semestre.trim().isEmpty
        ? DateFormat('yyyy-MM-dd').format(DateTime.now())
        : data.semestre.trim();
    await downloadPdf(await qu01Pdf(data), _file('MTOE-QU-01_$tag.pdf'));
  }

  // ── MTOE-AL-04: matrici come la Certifying Staff List di AVES Tecnici ──
  static const _navy = PdfColor.fromInt(0xFF1F3A5F);
  static const _thin = pw.BorderSide(color: PdfColor.fromInt(0xFFCFD6E0), width: 0.5);
  static const _strong = pw.BorderSide(color: _navy, width: 1);

  static const _headBg = pw.BoxDecoration(color: PdfColor.fromInt(0xFFE8EDF4));
  static const _zebra = pw.BoxDecoration(color: PdfColor.fromInt(0xFFF4F6F9));
  static const _gridBorder = pw.TableBorder(
      left: _thin, right: _thin, top: _strong, bottom: _strong,
      horizontalInside: _thin, verticalInside: _thin);

  static pw.Widget _hc(String t, {bool left = false}) => pw.Container(
      alignment: left ? pw.Alignment.bottomLeft : pw.Alignment.bottomCenter,
      padding: pw.EdgeInsets.symmetric(horizontal: left ? 4 : 1, vertical: 4),
      child: pw.Text(_pdfSafe(t),
          style: pw.TextStyle(
              fontSize: left ? 7.5 : 6.5, fontWeight: pw.FontWeight.bold, color: _navy)));

  /// Righe: (etichetta, valore per colonna: '#' = quadratino pieno, altro = testo).
  /// [rotate] = intestazioni delle colonne in verticale.
  static pw.Widget _matrix(String head, List<String> cols,
      List<(String, Map<String, String>)> rows,
      {bool rotate = false, double nameW = 170}) {
    // A4 orizzontale: 782 pt utili meno la colonna dei nomi
    final w = cols.isEmpty ? 24.0 : ((782 - nameW) / cols.length).clamp(14.0, 26.0);
    pw.Widget mark(String v) => switch (v) {
          '' => pw.SizedBox(height: 12),
          '#' => pw.Center(
              child: pw.Container(
                  width: 8,
                  height: 8,
                  decoration: pw.BoxDecoration(
                      color: _navy, borderRadius: pw.BorderRadius.circular(0.8)))),
          _ => pw.Center(
              child: pw.Text(v, style: const pw.TextStyle(fontSize: 6.5, color: _navy))),
        };
    return _keep(rows.length * 14.0 + (rotate ? 80 : 26), pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 10),
      child: pw.Table(
        tableWidth: pw.TableWidth.min,
        border: _gridBorder,
        defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
        columnWidths: {
          0: pw.FixedColumnWidth(nameW),
          for (var i = 0; i < cols.length; i++) i + 1: pw.FixedColumnWidth(w),
        },
        children: [
          pw.TableRow(
            repeat: true,
            decoration: _headBg,
            children: [
              _hc(head, left: true),
              for (final c in cols)
                rotate
                    ? pw.Container(
                        height: 72,
                        alignment: pw.Alignment.bottomCenter,
                        padding: const pw.EdgeInsets.only(bottom: 3),
                        child: pw.Transform.rotateBox(
                            angle: 1.5708,
                            unconstrained: true,
                            child: pw.Text(_pdfSafe(c),
                                style: pw.TextStyle(
                                    fontSize: 6.5, fontWeight: pw.FontWeight.bold, color: _navy))))
                    : _hc(c),
            ],
          ),
          for (var r = 0; r < rows.length; r++)
            pw.TableRow(
              decoration: r.isOdd ? _zebra : null,
              children: [
                _nameCell(rows[r].$1),
                for (final c in cols) mark(rows[r].$2[c] ?? ''),
              ],
            ),
        ],
      ),
    ));
  }

  /// Tabella che sta in una pagina: non si spezza (Stack non è divisibile tra pagine), così
  /// l'intestazione non resta sola in fondo alla pagina. Più alta di una pagina: si spezza.
  // ponytail: altezza stimata a righe da 14 pt; misurarla davvero se le righe vanno a capo spesso
  static pw.Widget _keep(double estH, pw.Widget table) =>
      estH < 420 ? pw.Stack(children: [table]) : table;

  /// «COGNOME Nome»: le parole iniziali tutte maiuscole (il cognome) in grassetto, come nella CSL.
  static List<pw.TextSpan> _nameSpans(String name) {
    final words = _pdfSafe(name).split(' ');
    final n = words.takeWhile((w) => w.isNotEmpty && w == w.toUpperCase()).length;
    return [
      pw.TextSpan(text: words.take(n).join(' '), style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
      if (n < words.length) pw.TextSpan(text: '${n > 0 ? ' ' : ''}${words.skip(n).join(' ')}'),
    ];
  }

  static pw.Widget _nameCell(String name) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        child: pw.RichText(
            maxLines: 2,
            text: pw.TextSpan(style: const pw.TextStyle(fontSize: 8), children: _nameSpans(name))),
      );

  /// MTOE-AL-04 Personale insegnante (MTOE 1.5, 3.6), A4 orizzontale come la Certifying Staff List:
  /// quadro d'insieme persone x moduli, una tabella per modulo con i sottomoduli, la stessa
  /// vista per sottomodulo (come la scheda AMC dell'app) e i criteri AMC.
  /// [theory]/[practice] = griglie AMC codice -> uid; [people] uid -> «COGNOME Nome»;
  /// [rulesTheory]/[rulesPractice] = criteri codice -> id qualifica, colonne nell'ordine di [quals].
  static Future<Uint8List> al04Pdf({
    required Map<String, List<String>> theory,
    required Map<String, List<String>> practice,
    required Map<String, String> people,
    Map<String, List<String>> rulesTheory = const {},
    Map<String, List<String>> rulesPractice = const {},
    List<AmcQualification> quals = const [],
    Map<String, String> names = const {},
    String filterInfo = '',
  }) async {
    final stemma = await _stemma();
    String mod(String code) => code.split('.').first.toUpperCase();
    // nelle tabelle di un modulo basta il numero del sottomodulo: 5.12 -> 12
    String sub(String code) => code.substring(code.indexOf('.') + 1);
    String modName(String m) => 'M$m ${Conferimento.moduleNames[m] ?? ''}'.trim();
    List<String> sorted(Iterable<String> c) => c.toList()..sort(Conferimento.compareCode);
    List<String> byName(Iterable<String> uids) => uids.where(people.containsKey).toList()
      ..sort((a, b) => people[a]!.compareTo(people[b]!));

    // specchio: per ogni sottomodulo (codice intero, 5.12) gli istruttori qualificati; «nessuno» in rosso
    pw.Widget mirror(String m, List<String> codes, Map<String, List<String>> grid) => _keep(
        codes.length * 20.0 + 24,
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 8),
          child: pw.Table(
            border: _gridBorder,
            defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
            columnWidths: const {
              0: pw.FixedColumnWidth(34),
              1: pw.FixedColumnWidth(200),
              2: pw.FlexColumnWidth(),
              3: pw.FixedColumnWidth(22),
            },
            children: [
              pw.TableRow(repeat: true, decoration: _headBg, children: [
                _hc('N.'),
                _hc(modName(m), left: true),
                _hc('Istruttori qualificati', left: true),
                _hc('Tot.'),
              ]),
              for (var r = 0; r < codes.length; r++)
                () {
                  final who = byName(grid[codes[r]] ?? const []);
                  pw.Widget pad(pw.Widget w) => pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2.5), child: w);
                  const st = pw.TextStyle(fontSize: 7.5);
                  return pw.TableRow(decoration: r.isOdd ? _zebra : null, children: [
                    pw.Center(child: pw.Text(codes[r], style: st)),
                    pad(pw.Text(_pdfSafe(names[codes[r]] ?? ''), style: st)),
                    pad(who.isEmpty
                        ? pw.Text('nessuno', style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.red700))
                        // un nome per elemento: non va a capo tra cognome e nome
                        : pw.Wrap(spacing: 12, runSpacing: 1.5, children: [
                            for (final u in who)
                              pw.RichText(text: pw.TextSpan(style: st, children: _nameSpans(people[u]!))),
                          ])),
                    pw.Center(child: pw.Text('${who.length}', style: st)),
                  ]);
                }(),
            ],
          ),
        ));

    List<pw.Widget> section(String what, Map<String, List<String>> grid, Map<String, List<String>> rules) {
      final codes = sorted(grid.keys);
      final mods = sorted({for (final c in codes) mod(c)});
      final perMod = {for (final m in mods) m: codes.where((c) => mod(c) == m).toList()};
      final qualified = {for (final c in codes) c: grid[c]!.toSet()};
      // nello specchio anche i sottomodulo senza istruttori (presenti solo nei criteri)
      final all = sorted({...codes, ...rules.keys});
      // quadro d'insieme: pieno = tutti i sottomoduli del modulo, altrimenti quanti
      final overview = [
        for (final u in byName({for (final l in grid.values) ...l}))
          (people[u]!, {
            for (final m in mods)
              m: () {
                final n = perMod[m]!.where((c) => qualified[c]!.contains(u)).length;
                return n == 0 ? '' : n == perMod[m]!.length ? '#' : '$n/${perMod[m]!.length}';
              }(),
          }),
      ];
      return [
        _bar('$what - quadro d\'insieme per modulo'),
        pw.SizedBox(height: 4),
        _matrix('Istruttore', [for (final m in mods) m], overview),
        pw.NewPage(),
        _bar('$what - sottomoduli conferiti a ciascun istruttore'),
        pw.SizedBox(height: 4),
        for (final m in mods)
          _matrix(modName(m), [for (final c in perMod[m]!) sub(c)], [
            for (final u in byName({for (final c in perMod[m]!) ...grid[c]!}))
              (people[u]!, {
                for (final c in perMod[m]!) if (qualified[c]!.contains(u)) sub(c): '#',
              }),
          ]),
        pw.NewPage(),
        _bar('$what - istruttori qualificati per sottomodulo'),
        pw.SizedBox(height: 4),
        for (final m in sorted({for (final c in all) mod(c)}))
          mirror(m, all.where((c) => mod(c) == m).toList(), grid),
      ];
    }

    List<pw.Widget> criteria(String what, Map<String, List<String>> rules) {
      final used = {for (final l in rules.values) ...l};
      final qs = quals.where((q) => used.contains(q.id)).toList();
      return [
        pw.NewPage(),
        _bar('Criteri di qualificazione - $what: titolo o licenza che abilita al sottomodulo'),
        pw.SizedBox(height: 4),
        _matrix('Sottomodulo', [for (final q in qs) '${q.group.replaceFirst('Categoria ', '')} ${q.label}'.trim()], [
          for (final c in sorted(rules.keys))
            ('$c ${names[c] ?? ''}'.trim(), {
              for (final q in qs) if (rules[c]!.contains(q.id)) '${q.group.replaceFirst('Categoria ', '')} ${q.label}'.trim(): '#',
            }),
        ], rotate: true, nameW: 190),
      ];
    }

    final doc = pw.Document(title: 'MTOE-AL-04');
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.fromLTRB(30, 24, 30, 22),
      header: (ctx) => _formHead(stemma, 'MTOE-AL-04', 'Personale insegnante ed esaminatore', ctx),
      footer: (ctx) => pw.Text(
          _pdfSafe('Quadratino pieno = qualificato secondo i criteri AMC; n/N = sottomoduli del modulo. '
              '${filterInfo.isEmpty ? '' : '$filterInfo. '}Aggiornato al ${_dateFmt.format(DateTime.now())}. '
              'Contiene dati personali.'),
          style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey600)),
      build: (ctx) => [
        ...section('Teoria', theory, rulesTheory),
        if (practice.isNotEmpty) ...[pw.NewPage(), ...section('Pratica', practice, rulesPractice)],
        if (rulesTheory.isNotEmpty) ...criteria('teoria', rulesTheory),
        if (rulesPractice.isNotEmpty) ...criteria('pratica', rulesPractice),
      ],
    ));
    return doc.save();
  }


  // ── Helpers ────────────────────────────────────────────────────────────────

  /// Helvetica/WinAnsi: en/em dash e simili → ☒. Accenti IT (Latin-1) OK.
  static String _pdfSafe(String s) {
    final mapped = s
        .replaceAll('\u2012', '-') // figure dash
        .replaceAll('\u2013', '-') // en dash
        .replaceAll('\u2014', '-') // em dash
        .replaceAll('\u2015', '-') // horizontal bar
        .replaceAll('\u2212', '-') // minus
        .replaceAll('\u2018', "'")
        .replaceAll('\u2019', "'")
        .replaceAll('\u201C', '"')
        .replaceAll('\u201D', '"')
        .replaceAll('\u2022', '-')
        .replaceAll('\u2023', '-')
        .replaceAll('\u00B7', '-')
        .replaceAll('\u2026', '...')
        .replaceAll('\u00A0', ' ')
        .replaceAll(RegExp(r'[\u2000-\u200B\uFEFF]'), ' ');
    // Drop anything outside WinAnsi-safe Latin-1 printable range.
    return mapped.replaceAllMapped(
      RegExp(r'[^\x09\x0A\x0D\x20-\x7E\xA0-\xFF]'),
      (_) => '',
    );
  }

  /// Segnalibro invisibile a inizio sezione: pannello dei lettori PDF e
  /// indice cliccabile in copertina.
  static pw.Widget _mark(String title) => pw.Outline(name: title, title: title);

  static pw.Widget _sectionHeader(String title) => pw.Column(children: [
        pw.Text(_pdfSafe(title),
            style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
        pw.Divider(thickness: 0.5),
        pw.SizedBox(height: 4),
      ]);

  static pw.Widget _kv(String k, String v) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 4),
        child: pw.Row(children: [
          pw.SizedBox(
              width: 180,
              child: pw.Text(_pdfSafe(k),
                  style: pw.TextStyle(
                      fontSize: 10, color: PdfColors.grey600))),
          pw.Expanded(
              child: pw.Text(_pdfSafe(v), style: const pw.TextStyle(fontSize: 10))),
        ]),
      );

  /// Tabelle lunghe dell'archivio: un corso intero supera le 20 pagine di default.
  static const _maxPages = 1000;

  /// Tabella dell'archivio. [colWidths]: punti fissi, 0 = lo spazio che resta,
  /// -1 = larga quanto il testo più lungo (nomi su una riga). Senza
  /// [colWidths]: nomi nella prima colonna, totale nell'ultima, numeri centrati.
  static pw.Widget _dataTable(
    List<String> headers,
    List<List<String>> rows, {
    List<double>? colWidths,
  }) {
    pw.TableColumnWidth colWidth(int i) {
      final w = colWidths == null
          ? (i == 0 || i == headers.length - 1 ? -1.0 : 0.0)
          : i < colWidths.length
              ? colWidths[i]
              : 0.0;
      if (w < 0) return const pw.IntrinsicColumnWidth();
      if (w == 0) return const pw.FlexColumnWidth();
      return pw.FixedColumnWidth(w);
    }

    final center = colWidths == null;

    final colWidthMap = {
      for (var i = 0; i < headers.length; i++) i: colWidth(i),
    };

    return pw.Table(
      columnWidths: colWidthMap,
      border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.3),
      children: [
        pw.TableRow(
          repeat: true,
          decoration: const pw.BoxDecoration(color: PdfColors.grey200),
          children: [
            for (var i = 0; i < headers.length; i++)
              _cell(headers[i], bold: true, size: 8.5, center: center && i > 0),
          ],
        ),
        ...rows.asMap().entries.map((entry) {
          final even = entry.key.isEven;
          return pw.TableRow(
            decoration: pw.BoxDecoration(
                color: even ? PdfColors.white : PdfColors.grey50),
            children: [
              for (var i = 0; i < entry.value.length; i++)
                _cell(entry.value[i], size: 8.5, center: center && i > 0),
            ],
          );
        }),
      ],
    );
  }

  static pw.Widget _cell(String text,
          {bool bold = false, double size = 9, PdfColor? fill, bool center = false}) =>
      pw.Container(
        color: fill,
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        child: pw.Text(
          _pdfSafe(text),
          textAlign: center ? pw.TextAlign.center : null,
          style: pw.TextStyle(
            fontSize: size,
            fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          ),
        ),
      );

  // ── MTOE-ES-04/05: certificato di riconoscimento, modello AER(EP).P-147 Appendix III ──
  /// Ristampa dal registro (record di `CertificateService`).
  static Future<void> downloadCertificate(Map<String, dynamic> c, Map<String, String> org) async =>
      downloadPdf(
          await certificatePdf(
            course: c['type'] == 'ES-04',
            number: c['number'] as String,
            date: DateTime.parse(c['issued_at'] as String),
            fullName: c['name'] as String? ?? '',
            birth: c['birth'] as String? ?? '',
            courseTitle: c['course_title'] as String? ?? '',
            modules: [
              for (final m in c['modules'] as List)
                (m['code'] as String, m['title'] as String, DateTime.parse(m['date'] as String)),
            ],
            address: org['address'] ?? '',
            approval: org['approval'] ?? '',
          ),
          _file('MTOE-${c['type']}_${(c['number'] as String).replaceAll('/', '-')}.pdf'));

  static const _certNavy = PdfColor.fromInt(0xFF1F3A7A);

  /// [course] true = ES-04 (corso completo), false = ES-05 (esami di modulo).
  /// [address] e [approval] vengono dai dati MTO in corsi-data, non dal codice.
  static Future<Uint8List> certificatePdf({
    required bool course,
    required String number,
    required DateTime date,
    required String fullName,
    required String birth,
    required String courseTitle,
    required List<(String, String, DateTime)> modules,
    String address = '',
    String approval = '',
  }) async {
    final stemma = await _stemma();
    final daaa = pw.MemoryImage(
        (await rootBundle.load('assets/images/daaa.png')).buffer.asUint8List());
    final r = pw.Font.times(), b = pw.Font.timesBold(), i = pw.Font.timesItalic();
    final en = DateFormat('d MMMM yyyy', 'en_US');
    pw.Widget c(String s, pw.Font f, double size, {double top = 0}) => pw.Padding(
        padding: pw.EdgeInsets.only(top: top),
        child: pw.Text(_pdfSafe(s), textAlign: pw.TextAlign.center,
            style: pw.TextStyle(font: f, fontSize: size)));
    pw.Widget small(String s, {double top = 0}) => pw.Padding(
        padding: pw.EdgeInsets.only(top: top),
        child: pw.Text(_pdfSafe(s),
            style: pw.TextStyle(font: i, fontSize: 8.5, lineSpacing: 3)));
    final flag = pw.Row(mainAxisSize: pw.MainAxisSize.min, children: [
      for (final col in const [0xFF009246, 0xFFFFFFFF, 0xFFCE2B37])
        pw.Container(width: 18, height: 34, color: PdfColor.fromInt(col)),
    ]);
    final code = course ? 'MTOE-ES-04' : 'MTOE-ES-05';
    final cell = pw.TextStyle(font: r, fontSize: 9.5);
    final doc = pw.Document(title: '$code $number');
    doc.addPage(pw.Page(
      pageTheme: pw.PageTheme(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(52, 28, 52, 58),
        buildBackground: (ctx) => pw.FullPage(
          ignoreMargins: true,
          child: pw.CustomPaint(painter: (g, size) {
            // cornice blu doppia e linee rossa e verde in basso a sinistra, come il modello del Centro
            g
              ..setStrokeColor(_certNavy)
              ..setLineWidth(3)
              ..drawRect(8, 8, size.x - 16, size.y - 16)
              ..strokePath()
              ..setLineWidth(0.6)
              ..drawRect(13, 13, size.x - 26, size.y - 26)
              ..strokePath();
            for (final (col, x, top, bottom, right) in const [
              (0xFFCE2B37, 38.0, 250.0, 48.0, 565.0),
              (0xFF009246, 31.0, 236.0, 40.0, 553.0),
            ]) {
              g
                ..setStrokeColor(PdfColor.fromInt(col))
                ..setLineWidth(2.5)
                ..moveTo(x, top)
                ..lineTo(x, bottom)
                ..lineTo(right, bottom)
                ..strokePath();
            }
          }),
        ),
      ),
      build: (ctx) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Image(stemma, height: 70),
          flag,
          pw.Image(daaa, height: 64),
        ]),
        c('CERTIFICATE OF RECOGNITION', b, 22, top: 8),
        c(course
            ? 'AER(EP).P-147 APPROVED BASIC TRAINING COURSE'
            : 'AER(EP).P-147 APPROVED BASIC EXAMINATION', i, 15, top: 8),
        small('This Certificate of Recognition is issued to:', top: 10),
        c(fullName, r, 16, top: 4),
        c(birth, r, 11.5, top: 4),
        small('By', top: 4),
        c('MAINTENANCE TRAINING ORGANISATION', r, 13.5, top: 2),
        c('CENTRO ADDESTRATIVO AVIAZIONE ESERCITO', r, 13.5, top: 5),
        if (address.isNotEmpty) c(address, r, 13.5, top: 5),
        if (approval.isNotEmpty) c(approval, i, 10.5, top: 8),
        small('a Maintenance Training Organisation approved to provide training and conduct '
            'examinations within its approval schedule and in accordance with the requirements '
            'of AER(EP).P-147/EMAR 147.', top: 10),
        small(course
            ? 'This certificate confirms that the above named person successfully passed the approved '
                'basic training course stated below and the related examinations in compliance with '
                'the AER(EP).P-147/EMAR 147 requirements:'
            : 'This certificate confirms that the above named person successfully passed the approved '
                'basic examination stated below in compliance with the AER(EP).P-147/EMAR 147 requirements:',
            top: 6),
        c(course ? 'BASIC TRAINING COURSE' : 'BASIC EXAMINATION', i, 15, top: 8),
        c(courseTitle, i, 13, top: 2),
        pw.Padding(
          padding: const pw.EdgeInsets.fromLTRB(14, 8, 14, 0),
          child: pw.Table(
            border: const pw.TableBorder(
                top: pw.BorderSide(width: 0.8), bottom: pw.BorderSide(width: 0.8),
                horizontalInside: pw.BorderSide(width: 0.3, color: PdfColors.grey500)),
            columnWidths: const {
              0: pw.FixedColumnWidth(70), 1: pw.FlexColumnWidth(), 2: pw.FixedColumnWidth(110)},
            children: [
              pw.TableRow(children: [
                for (final h in ['AER(EP).P-66 Module', 'Title', 'Examination passed'])
                  pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 2.5, horizontal: 3),
                      child: pw.Text(h, style: pw.TextStyle(font: i, fontSize: 9))),
              ]),
              for (final (label, name, d) in modules)
                pw.TableRow(children: [
                  for (final s in [label, name, en.format(d)])
                    pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 2, horizontal: 3),
                        child: pw.Text(_pdfSafe(s), style: cell)),
                ]),
            ],
          ),
        ),
        pw.Spacer(),
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text('Certificate Number: $number', style: pw.TextStyle(font: i, fontSize: 13)),
            pw.SizedBox(height: 6),
            pw.Text('Date: ${en.format(date)}', style: pw.TextStyle(font: i, fontSize: 13)),
          ])),
          // spazio per la firma digitale dell'Accountable Manager
          pw.SizedBox(width: 200, height: 70, child: pw.Text('ACCOUNTABLE MANAGER',
              textAlign: pw.TextAlign.center, style: pw.TextStyle(font: r, fontSize: 12))),
        ]),
        pw.SizedBox(height: 6),
        pw.Text(code, textAlign: pw.TextAlign.right,
            style: pw.TextStyle(font: r, fontSize: 6.5, color: PdfColors.grey600)),
      ]),
    ));
    return doc.save();
  }
}
