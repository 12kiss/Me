import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pdf;

/// Ce qui est écrit sur un bulletin.
class ReportSheet {
  const ReportSheet({
    required this.school,
    required this.student,
    required this.summary,
    required this.validated,
    this.klass = '',
    this.term = '',
    this.signed,
    this.photo,
  });
  final String school, student, klass, term, summary, validated;

  /// « Nom, le 3/1/2027 » quand un parent a signé.
  final String? signed;
  final Uint8List? photo;
}

/// Le portrait en gris, avec des noirs et des blancs francs : il reste net
/// après une photocopie, même sur une vieille machine.
Uint8List? copyPhoto(Uint8List jpeg) {
  final image = img.decodeImage(jpeg);
  if (image == null) return null;
  final small = image.width > 480 ? img.copyResize(image, width: 480) : image;
  final gray = img.normalize(img.grayscale(small), min: 22, max: 246);
  return img.encodeJpg(img.adjustColor(gray, contrast: 1.04), quality: 90);
}

// La police du PDF connaît seulement les lettres d'Europe de l'Ouest.
String _latin(String text) => text
    .replaceAll('’', "'")
    .replaceAll('—', '-')
    .replaceAll('œ', 'oe')
    .replaceAll(RegExp(r'[^\x20-\xFF\n]'), '?');

/// Un bulletin A4, prêt à imprimer et à photocopier.
Future<Uint8List> reportPdf(ReportSheet sheet) async {
  final photo = sheet.photo == null ? null : copyPhoto(sheet.photo!);
  const bold = pdf.TextStyle(fontWeight: pdf.FontWeight.bold);
  final thin = pdf.Border.all(width: .8);
  pdf.Widget line(String label, String value) => pdf.Padding(
    padding: const pdf.EdgeInsets.only(bottom: 9),
    child: pdf.Row(
      crossAxisAlignment: pdf.CrossAxisAlignment.start,
      children: [
        pdf.SizedBox(width: 74, child: pdf.Text(_latin(label))),
        pdf.Expanded(
          child: pdf.Text(_latin(value.isEmpty ? '-' : value), style: bold),
        ),
      ],
    ),
  );
  final results = [
    for (final part in sheet.summary.split(RegExp(r' · |\n')))
      if (part.trim().isNotEmpty)
        () {
          final at = part.indexOf(' : ');
          return at < 0
              ? ('Observation', part.trim())
              : (part.substring(0, at).trim(), part.substring(at + 3).trim());
        }(),
  ];
  pdf.Widget cell(String text, {bool strong = false}) => pdf.Padding(
    padding: const pdf.EdgeInsets.symmetric(horizontal: 9, vertical: 7),
    child: pdf.Text(_latin(text), style: strong ? bold : null),
  );
  pdf.Widget box(String title, String text) => pdf.Expanded(
    child: pdf.Container(
      height: 92,
      padding: const pdf.EdgeInsets.all(8),
      decoration: pdf.BoxDecoration(border: thin),
      child: pdf.Column(
        crossAxisAlignment: pdf.CrossAxisAlignment.start,
        children: [
          pdf.Text(_latin(title), style: bold),
          pdf.SizedBox(height: 5),
          pdf.Text(_latin(text), style: const pdf.TextStyle(fontSize: 9.5)),
        ],
      ),
    ),
  );

  final document = pdf.Document(title: 'Bulletin', creator: 'COLOMBE');
  document.addPage(
    pdf.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pdf.EdgeInsets.all(42),
      footer: (_) => pdf.Text(
        'COLOMBE - colombeapp.com',
        style: const pdf.TextStyle(fontSize: 8.5),
      ),
      build: (_) => [
        pdf.Text(
          _latin(sheet.school),
          style: const pdf.TextStyle(
            fontSize: 19,
            fontWeight: pdf.FontWeight.bold,
          ),
        ),
        pdf.SizedBox(height: 3),
        pdf.Text('Bulletin scolaire', style: const pdf.TextStyle(fontSize: 14)),
        pdf.SizedBox(height: 8),
        pdf.Container(height: 1.6, color: PdfColors.black),
        pdf.SizedBox(height: 18),
        pdf.Row(
          crossAxisAlignment: pdf.CrossAxisAlignment.start,
          children: [
            pdf.Expanded(
              child: pdf.Column(
                crossAxisAlignment: pdf.CrossAxisAlignment.start,
                children: [
                  line('Élève', sheet.student),
                  line('Classe', sheet.klass),
                  line('Période', sheet.term),
                  line('Validé le', sheet.validated),
                ],
              ),
            ),
            pdf.SizedBox(width: 18),
            // Le format d'identité : 3 cm sur 4 cm.
            pdf.Container(
              width: 3 * PdfPageFormat.cm,
              height: 4 * PdfPageFormat.cm,
              foregroundDecoration: pdf.BoxDecoration(border: thin),
              alignment: pdf.Alignment.center,
              child: photo == null
                  ? pdf.Text('Photo')
                  : pdf.ClipRect(
                      child: pdf.Image(
                        pdf.MemoryImage(photo),
                        width: 3 * PdfPageFormat.cm,
                        height: 4 * PdfPageFormat.cm,
                        fit: pdf.BoxFit.cover,
                      ),
                    ),
            ),
          ],
        ),
        pdf.SizedBox(height: 18),
        pdf.Table(
          border: pdf.TableBorder.all(width: .8),
          columnWidths: const {
            0: pdf.FlexColumnWidth(2),
            1: pdf.FlexColumnWidth(3),
          },
          children: [
            pdf.TableRow(
              children: [
                cell('Résultat', strong: true),
                cell('Valeur', strong: true),
              ],
            ),
            for (final (label, value) in results)
              pdf.TableRow(children: [cell(label), cell(value)]),
          ],
        ),
        pdf.SizedBox(height: 26),
        pdf.Row(
          crossAxisAlignment: pdf.CrossAxisAlignment.start,
          children: [
            box('La direction', 'Signature et cachet'),
            pdf.SizedBox(width: 12),
            box(
              'Le parent',
              sheet.signed == null
                  ? 'Signature'
                  : 'Signé dans COLOMBE par ${sheet.signed}',
            ),
          ],
        ),
      ],
    ),
  );
  return document.save();
}
