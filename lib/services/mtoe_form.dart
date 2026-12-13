import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:intl/intl.dart' show DateFormat;

/// Contenuto di un modulo MTOE compilato (IS-03, IS-04): lo stesso testo esce
/// in PDF (`PdfExportService.formsPdf`) e in Word ([formsDocx]).
class FormSpec {
  final String code, title, who;
  final List<FormBlock> body;
  const FormSpec(this.code, this.title, this.who, this.body);
}

sealed class FormBlock {
  const FormBlock();
}

/// Barra di sezione.
class FormBar extends FormBlock {
  final String text;
  const FormBar(this.text);
}

/// Campi affiancati: valore String, [FormGo] o [FormSign].
class FormFields extends FormBlock {
  final List<(String, Object)> fields;
  final List<double>? flex;
  const FormFields(this.fields, [this.flex]);
}

class FormTable extends FormBlock {
  final List<String> head;
  final List<List<String>> rows;
  final List<double> flex;
  const FormTable(this.head, this.rows, this.flex);
}

/// Stato di currency; null = caselle GO / NO GO da barrare.
class FormGo {
  final bool? go;
  const FormGo(this.go);
}

/// Spazio per la firma, con il gruppo firma sopra.
class FormSign {
  final String caption;
  const FormSign([this.caption = '']);
}

// ── Word: WordprocessingML minimo, A4 con margini 2 cm ──
const _width = 9638; // twip utili

String _run(String t, {bool b = false, double sz = 9.5, String? color}) =>
    '<w:r><w:rPr><w:rFonts w:ascii="Arial" w:hAnsi="Arial" w:cs="Arial"/>${b ? '<w:b/>' : ''}'
    '${color == null ? '' : '<w:color w:val="$color"/>'}<w:sz w:val="${(sz * 2).round()}"/></w:rPr>'
    '<w:t xml:space="preserve">${t.split('\n').map(const HtmlEscape(HtmlEscapeMode.element).convert).join('</w:t><w:br/><w:t xml:space="preserve">')}</w:t></w:r>';

String _p(String t, {bool b = false, double sz = 9.5, String? color, String? fill, int before = 0}) =>
    '<w:p><w:pPr><w:spacing w:before="$before" w:after="0"/>'
    '${fill == null ? '' : '<w:shd w:val="clear" w:color="auto" w:fill="$fill"/>'}</w:pPr>'
    '${t.isEmpty ? '' : _run(t, b: b, sz: sz, color: color)}</w:p>';

String _table(List<double> flex, List<List<String>> rows) {
  final tot = flex.fold(0.0, (a, b) => a + b);
  final ws = [for (final f in flex) (_width * f / tot).round()];
  final line = ['top', 'left', 'bottom', 'right', 'insideH', 'insideV']
      .map((e) => '<w:$e w:val="single" w:sz="4" w:color="616161"/>')
      .join();
  return '<w:tbl><w:tblPr><w:tblW w:w="$_width" w:type="dxa"/><w:tblLayout w:type="fixed"/>'
      '<w:tblBorders>$line</w:tblBorders></w:tblPr>'
      '<w:tblGrid>${ws.map((w) => '<w:gridCol w:w="$w"/>').join()}</w:tblGrid>'
      '${rows.map((r) => '<w:tr>${[
            for (var i = 0; i < r.length; i++)
              '<w:tc><w:tcPr><w:tcW w:w="${ws[i]}" w:type="dxa"/></w:tcPr>${r[i]}</w:tc>'
          ].join()}</w:tr>').join()}</w:tbl>';
}

String _value(Object v) => switch (v) {
      FormGo(go: final bool go) =>
        _p(go ? 'GO' : 'NO GO', b: true, fill: go ? 'C8E6C9' : 'FFCDD2'),
      FormGo() => _p('☐ GO     ☐ NO GO'),
      FormSign(:final caption) => '${caption.isEmpty ? '' : _p(caption, sz: 9)}${_p('')}${_p('')}',
      _ => _p('$v'),
    };

String _block(FormBlock b) => switch (b) {
      FormBar(:final text) => _p(text.toUpperCase(), b: true, sz: 7.5, fill: 'EEEEEE', before: 140),
      FormFields(:final fields, :final flex) => _table(flex ?? [for (final _ in fields) 1.0], [
          [for (final (k, v) in fields) '${_p(k, sz: 6.5, color: '616161')}${_value(v)}']
        ]),
      FormTable(:final head, :final rows, :final flex) => _table(flex, [
          [for (final h in head) _p(h, b: true, sz: 7)],
          for (final r in rows) [for (final v in r) _p(v, sz: 8.5)],
          if (rows.isEmpty) [for (final _ in head) _p('')],
        ]),
    };

// ponytail: testata senza stemma (c'è solo nel PDF); aggiungerlo vuole media + relazioni.
String _head(FormSpec f) => _table([5, 1.6], [
      [
        '${_p("CENTRO ADDESTRATIVO AVIAZIONE DELL'ESERCITO", b: true, sz: 8.5)}'
            '${_p('Maintenance Training Organisation Exposition', sz: 7.5, color: '757575')}'
            '${_p(f.title, b: true, sz: 12.5)}',
        '${_p(f.code, b: true, sz: 10.5)}${_p('Corsi SMAM', sz: 7, color: '757575')}',
      ]
    ]);

/// Moduli in un solo .docx, uno per pagina.
Uint8List formsDocx(List<FormSpec> forms) {
  final day = DateFormat('dd/MM/yyyy').format(DateTime.now());
  final body = StringBuffer();
  for (var i = 0; i < forms.length; i++) {
    final f = forms[i];
    if (i > 0) body.write('<w:p><w:r><w:br w:type="page"/></w:r></w:p>');
    body
      ..write(_head(f))
      ..writeAll(f.body.map(_block))
      ..write(_p(f.who.isEmpty ? '' : '${f.code} - ${f.who} - stampato il $day',
          sz: 7, color: '757575', before: 120));
  }
  const xml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
  final parts = {
    '[Content_Types].xml': '$xml<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>',
    '_rels/.rels': '$xml<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>',
    'word/document.xml': '$xml<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>$body'
        '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="850" w:right="1134" w:bottom="850" w:left="1134" w:header="425" w:footer="425" w:gutter="0"/></w:sectPr>'
        '</w:body></w:document>',
  };
  final a = Archive();
  parts.forEach((n, s) {
    final b = utf8.encode(s);
    a.addFile(ArchiveFile(n, b.length, b));
  });
  return Uint8List.fromList(ZipEncoder().encode(a)!);
}
