import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pdf;

import 'report_pdf.dart' show latin;

typedef AccessCard = ({
  String name,
  String number,
  String klass,
  String pupil,
  String parent,
});

/// Les codes d'une classe, à découper : un pour l'élève, un pour ses parents.
Future<Uint8List> accessPdf((String, List<AccessCard>) job) {
  final (school, cards) = job;
  final document = pdf.Document(title: 'Codes COLOMBE', creator: 'COLOMBE');
  const bold = pdf.TextStyle(fontWeight: pdf.FontWeight.bold);
  pdf.Widget code(String who, String value) => pdf.Row(
    children: [
      pdf.SizedBox(width: 62, child: pdf.Text(latin(who))),
      pdf.Text(
        value,
        style: pdf.TextStyle(
          font: pdf.Font.courierBold(),
          fontSize: 14,
          letterSpacing: 1,
        ),
      ),
    ],
  );
  pdf.Widget card(AccessCard c) => pdf.Container(
    width: 250,
    height: 122,
    padding: const pdf.EdgeInsets.all(10),
    decoration: pdf.BoxDecoration(
      border: pdf.Border.all(width: .7, style: pdf.BorderStyle.dashed),
    ),
    child: pdf.Column(
      crossAxisAlignment: pdf.CrossAxisAlignment.start,
      children: [
        pdf.Text(latin(school), style: const pdf.TextStyle(fontSize: 9)),
        pdf.SizedBox(height: 2),
        pdf.Text(latin(c.name), style: bold, maxLines: 1),
        pdf.Text(
          latin('${c.klass} - ${c.number}'),
          style: const pdf.TextStyle(fontSize: 9),
        ),
        pdf.SizedBox(height: 6),
        if (c.pupil.isNotEmpty) code('Élève', c.pupil),
        code('Parents', c.parent),
        pdf.Spacer(),
        pdf.Text(
          latin('colombeapp.com > École > J’ai un code'),
          style: const pdf.TextStyle(fontSize: 8.5),
        ),
      ],
    ),
  );
  document.addPage(
    pdf.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pdf.EdgeInsets.all(38),
      build: (_) => [
        pdf.Wrap(
          spacing: 14,
          runSpacing: 14,
          children: [for (final c in cards) card(c)],
        ),
      ],
    ),
  );
  return document.save();
}
