import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';

import '../models/reference_models.dart';
import '../utils/file_download.dart';

/// Tabelle criteri AMC (teoria e pratica) dell'Annesso MTOE 3.6 nel
/// formato dell'originale, da incollare nell'MTOE in caso di variazioni.
/// Template: `tools/build_amc_docx_template.py`. Le colonne seguono le
/// qualifiche di `amcRules` (la pratica esclude le `theoryOnly`): griglia e
/// righe di intestazione 2-4 del template si ricostruiscono a ogni export.
class AmcDocxExport {
  static const templateAsset = 'assets/templates/amc_criteria_blank.docx';

  static const _on =
      '<w:tcBorders><w:top w:val="single" w:sz="4" w:space="0" w:color="FFFFFF"/>'
      '<w:left w:val="single" w:sz="4" w:space="0" w:color="FFFFFF"/>'
      '<w:bottom w:val="single" w:sz="4" w:space="0" w:color="FFFFFF"/>'
      '<w:right w:val="single" w:sz="4" w:space="0" w:color="FFFFFF"/></w:tcBorders>'
      '<w:shd w:val="clear" w:color="000000" w:fill="000000"/>';
  static const _off =
      '<w:tcBorders><w:top w:val="nil"/><w:left w:val="nil"/>'
      '<w:bottom w:val="single" w:sz="4" w:space="0" w:color="auto"/>'
      '<w:right w:val="single" w:sz="4" w:space="0" w:color="auto"/></w:tcBorders>'
      '<w:shd w:val="clear" w:color="auto" w:fill="auto"/>';
  static const _border =
      '<w:tcBorders><w:top w:val="single" w:sz="4" w:space="0" w:color="auto"/>'
      '<w:left w:val="single" w:sz="4" w:space="0" w:color="auto"/>'
      '<w:bottom w:val="single" w:sz="4" w:space="0" w:color="auto"/>'
      '<w:right w:val="single" w:sz="4" w:space="0" w:color="auto"/></w:tcBorders>';
  static const _rPr =
      '<w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:cs="Calibri"/>'
      '<w:color w:val="000000"/><w:sz w:val="16"/><w:szCs w:val="16"/></w:rPr>';
  static const _esc = HtmlEscape(HtmlEscapeMode.element);

  static String fillDocument(String xml, List<AmcQualification> quals,
      Map<String, List<String>> theory, Map<String, List<String>> practice) {
    xml = _fillTable(xml, '@@T_CODE@@', quals, theory);
    return _fillTable(xml, '@@P_CODE@@',
        quals.where((q) => !q.theoryOnly).toList(), practice);
  }

  /// Intestazione a tre righe per colonna; null = cella fusa con quella sopra.
  /// «Categoria B1.3» + «AW169» → [Categoria, B1.3, AW169];
  /// «Laurea ingegneria» + «Ing. meccanica» → [Laurea ingegneria, -, Meccanica];
  /// «Altro» + «Istruttore SV» → [Istruttore SV, -, -].
  static List<List<String?>> heads(List<AmcQualification> cols) {
    final t = [
      for (final q in cols)
        if (q.group.startsWith('Categoria '))
          () {
            final c = q.group.substring('Categoria '.length);
            return <String?>['Categoria', c, q.label == c ? null : q.label];
          }()
        else if (q.group == 'Altro' || q.group.isEmpty)
          <String?>[q.label, null, null]
        else
          <String?>[q.group, null, _cap(q.label.replaceFirst('Ing. ', ''))],
    ];
    // una cella vuota sotto un blocco che altrove ha un'etichetta non si
    // può fondere: le si dà il proprio nome
    for (var i = 0; i < t.length; i++) {
      if (t[i][2] == null &&
          t.any((o) => o[0] == t[i][0] && o[1] == t[i][1] && o[2] != null)) {
        t[i][2] = cols[i].label;
      }
    }
    return t;
  }

  static String _cap(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  static String _cell(String? text, int span, int w,
      {bool restart = false, bool rot = false}) {
    final b = StringBuffer('<w:tc><w:tcPr><w:tcW w:w="${span * w}" w:type="dxa"/>');
    if (span > 1) b.write('<w:gridSpan w:val="$span"/>');
    if (text == null) {
      b.write('<w:vMerge/>');
    } else if (restart) {
      b.write('<w:vMerge w:val="restart"/>');
    }
    b.write(_border);
    if (rot) b.write('<w:textDirection w:val="btLr"/>');
    b.write('<w:vAlign w:val="center"/></w:tcPr>'
        '<w:p><w:pPr><w:jc w:val="center"/>$_rPr</w:pPr>');
    if (text != null) b.write('<w:r>$_rPr<w:t>${_esc.convert(text)}</w:t></w:r>');
    b.write('</w:p></w:tc>');
    return b.toString();
  }

  static List<String> _cells(String row) => [
        for (final m
            in RegExp(r'<w:tc>.*?</w:tc>', dotAll: true).allMatches(row))
          m[0]!
      ];

  static String _pre(String row) => row.substring(0, row.indexOf('<w:tc>'));

  /// Ricostruisce colonne e intestazione della tabella che contiene [marker]
  /// e sostituisce la riga prototipo con una riga per codice.
  static String _fillTable(String xml, String marker,
      List<AmcQualification> cols, Map<String, List<String>> rules) {
    final at = xml.indexOf(marker);
    final ts = xml.lastIndexOf('<w:tbl>', at);
    final te = xml.indexOf('</w:tbl>', at) + '</w:tbl>'.length;
    var tbl = xml.substring(ts, te);
    final n = cols.length;

    final grid = [
      for (final m in RegExp(r'<w:gridCol w:w="(\d+)"/>').allMatches(tbl))
        int.parse(m[1]!)
    ];
    final lead = grid.first;
    final w = (grid.reduce((a, b) => a + b) - lead) ~/ n;
    tbl = tbl.replaceFirst(
        RegExp(r'<w:tblGrid>.*?</w:tblGrid>', dotAll: true),
        '<w:tblGrid><w:gridCol w:w="$lead"/>'
        '${'<w:gridCol w:w="$w"/>' * n}</w:tblGrid>');

    final rows = [
      for (final m
          in RegExp(r'<w:tr>.*?</w:tr>', dotAll: true).allMatches(tbl))
        m[0]!
    ];
    assert(rows.length == 6, 'template: 5 righe di intestazione + prototipo');
    final rowsStart = tbl.indexOf(rows.first);
    final rowsEnd = tbl.indexOf(rows.last) + rows.last.length;
    final out = StringBuffer()
      ..write(rows[0]
          .replaceFirst(RegExp(r'gridSpan w:val="\d+"'), 'gridSpan w:val="${n + 1}"'));

    final c1 = _cells(rows[1]);
    out.write('${_pre(rows[1])}${c1[0]}${c1[1].replaceFirst(RegExp(r'<w:tcW w:w="\d+"'), '<w:tcW w:w="${n * w}"').replaceFirst(RegExp(r'gridSpan w:val="\d+"'), 'gridSpan w:val="$n"')}</w:tr>');

    final h = heads(cols);
    for (var r = 0; r < 3; r++) {
      final row = rows[2 + r];
      out.write('${_pre(row)}${_cells(row).first}');
      bool same(int a, int b) {
        for (var k = 0; k <= r; k++) {
          if (h[a][k] != h[b][k]) return false;
        }
        return true;
      }

      for (var i = 0; i < n;) {
        var j = i + 1;
        while (j < n && same(i, j)) {
          j++;
        }
        final text = h[i][r];
        out.write(_cell(text, j - i, w,
            restart: text != null && r < 2 && h[i][r + 1] == null,
            rot: text != null && j - i == 1));
        i = j;
      }
      out.write('</w:tr>');
    }

    final proto = _cells(rows[5]);
    final data = proto[1]
        .replaceFirst(RegExp(r'<w:tcW w:w="\d+"'), '<w:tcW w:w="$w"')
        .split('@@B@@');
    final cell = data[1].split('@@V@@');
    final head = _pre(rows[5]) + proto[0];
    for (final e in rules.entries) {
      final q = e.value.toSet();
      out.write(head.replaceFirst(marker, _esc.convert(e.key)));
      for (final c in cols) {
        final on = q.contains(c.id);
        out
          ..write(data[0])
          ..write(on ? _on : _off)
          ..write(cell[0])
          ..write(on ? '1' : ' ')
          ..write(cell[1]);
      }
      out.write('</w:tr>');
    }
    tbl = tbl.replaceRange(rowsStart, rowsEnd, out.toString());
    return xml.replaceRange(ts, te, tbl);
  }

  static Uint8List _rezip(Uint8List template, String Function(String) fill) {
    final out = Archive();
    for (final f in ZipDecoder().decodeBytes(template).files) {
      if (!f.isFile) continue;
      var content = f.content as List<int>;
      if (f.name == 'word/document.xml') {
        content = utf8.encode(fill(utf8.decode(content)));
      }
      out.addFile(ArchiveFile(f.name, content.length, content));
    }
    return Uint8List.fromList(ZipEncoder().encode(out)!);
  }

  static Uint8List buildBytes(
          Uint8List template,
          List<AmcQualification> quals,
          Map<String, List<String>> theory,
          Map<String, List<String>> practice) =>
      _rezip(template, (x) => fillDocument(x, quals, theory, practice));

  static const _docxMime =
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document';

  static Future<void> download(List<AmcQualification> quals,
      Map<String, List<String>> theory,
      Map<String, List<String>> practice) async {
    final tpl = (await rootBundle.load(templateAsset)).buffer.asUint8List();
    final date = DateFormat('yyyy-MM-dd').format(DateTime.now());
    await downloadBytes(buildBytes(tpl, quals, theory, practice),
        'MTOE_3.6.4_criteri_assegnazione_$date.docx',
        mimeType: _docxMime);
  }
}
