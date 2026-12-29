import 'dart:convert';
import 'dart:typed_data';

/// Un zip sans compression : c'est tout ce qu'Excel demande.
Uint8List _zip(List<(String, List<int>)> files) {
  final out = BytesBuilder(), index = BytesBuilder();
  void numbers(BytesBuilder to, List<(int, int)> values) {
    for (final (value, bytes) in values) {
      for (var i = 0; i < bytes; i++) {
        to.addByte((value >> (8 * i)) & 0xFF);
      }
    }
  }

  for (final (path, bytes) in files) {
    final name = utf8.encode(path), at = out.length;
    var crc = 0xFFFFFFFF;
    for (final b in bytes) {
      crc ^= b;
      for (var i = 0; i < 8; i++) {
        crc = crc.isOdd ? (crc >> 1) ^ 0xEDB88320 : crc >> 1;
      }
    }
    // Version, réglages, méthode, heure, jour (1/1/1980), contrôle, tailles.
    final same = [
      (20, 2),
      (0x0800, 2),
      (0, 2),
      (0, 2),
      (0x21, 2),
      (crc ^ 0xFFFFFFFF, 4),
      (bytes.length, 4),
      (bytes.length, 4),
      (name.length, 2),
      (0, 2),
    ];
    numbers(out, [(0x04034B50, 4), ...same]);
    out
      ..add(name)
      ..add(bytes);
    numbers(index, [
      (0x02014B50, 4),
      (20, 2),
      ...same,
      (0, 2),
      (0, 2),
      (0, 2),
      (0, 4),
      (at, 4),
    ]);
    index.add(name);
  }
  final start = out.length;
  out.add(index.toBytes());
  numbers(out, [
    (0x06054B50, 4),
    (0, 2),
    (0, 2),
    (files.length, 2),
    (files.length, 2),
    (index.length, 4),
    (start, 4),
    (0, 2),
  ]);
  return out.toBytes();
}

String _escape(String text) => text
    .replaceAll(RegExp('[\x00-\x08\x0B\x0C\x0E-\x1F]'), '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String _column(int i) => i < 26
    ? String.fromCharCode(65 + i)
    : '${_column(i ~/ 26 - 1)}${_column(i % 26)}';

/// Un vrai fichier Excel : la première ligne porte les titres. Un nombre reste
/// un nombre ; tout le reste est du texte, jamais une formule.
Uint8List xlsx(String name, List<List<Object?>> rows) {
  final sheet = StringBuffer(
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
    '<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><cols>',
  );
  final width = rows.isEmpty ? 1 : rows.first.length;
  for (var c = 0; c < width; c++) {
    var most = 8;
    for (final row in rows) {
      if (c < row.length && '${row[c] ?? ''}'.length > most) {
        most = '${row[c]}'.length;
      }
    }
    sheet.write(
      '<col min="${c + 1}" max="${c + 1}" width="${most > 48 ? 50 : most + 2}" customWidth="1"/>',
    );
  }
  sheet.write('</cols><sheetData>');
  for (final (r, row) in rows.indexed) {
    sheet.write('<row r="${r + 1}">');
    for (final (c, value) in row.indexed) {
      if (value == null || value == '') continue;
      final style = r == 0 ? ' s="1"' : '';
      sheet.write(
        value is num
            ? '<c r="${_column(c)}${r + 1}"$style><v>$value</v></c>'
            : '<c r="${_column(c)}${r + 1}"$style t="inlineStr"><is><t xml:space="preserve">${_escape('$value')}</t></is></c>',
      );
    }
    sheet.write('</row>');
  }
  sheet.write('</sheetData></worksheet>');
  // Excel refuse certains signes et plus de 31 lettres dans le nom d'une feuille.
  final clean = name.replaceAll(RegExp(r'[\[\]:*?/\\]'), ' ').trim();
  final title = clean.isEmpty
      ? 'COLOMBE'
      : clean.length > 31
      ? clean.substring(0, 31)
      : clean;
  const head = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
  const office = 'http://schemas.openxmlformats.org';
  final files = <(String, List<int>)>[];
  void file(String path, String text) => files.add((path, utf8.encode(text)));

  file(
    '[Content_Types].xml',
    '$head<Types xmlns="$office/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>',
  );
  file(
    '_rels/.rels',
    '$head<Relationships xmlns="$office/package/2006/relationships"><Relationship Id="rId1" Type="$office/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>',
  );
  file(
    'xl/workbook.xml',
    '$head<workbook xmlns="$office/spreadsheetml/2006/main" xmlns:r="$office/officeDocument/2006/relationships"><sheets><sheet name="${_escape(title)}" sheetId="1" r:id="rId1"/></sheets></workbook>',
  );
  file(
    'xl/_rels/workbook.xml.rels',
    '$head<Relationships xmlns="$office/package/2006/relationships"><Relationship Id="rId1" Type="$office/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="$office/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>',
  );
  file(
    'xl/styles.xml',
    '$head<styleSheet xmlns="$office/spreadsheetml/2006/main"><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts><fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border/></borders><cellStyleXfs count="1"><xf/></cellStyleXfs><cellXfs count="2"><xf fontId="0" fillId="0" borderId="0" xfId="0"/><xf fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>',
  );
  file('xl/worksheets/sheet1.xml', sheet.toString());
  return _zip(files);
}

const xlsxType =
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
