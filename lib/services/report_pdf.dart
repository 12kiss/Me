import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pdf;

import 'workshop.dart' show checkAddress, shownSeal;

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
    this.address = '',
    this.lines = const [],
    this.totals,
    this.conduct = '',
    this.remark = '',
    this.motto = '',
    this.logo,
    this.stamp,
    this.national = '',
    this.seal,
  });

  /// Le numéro donné par le ministère, quand l'école l'a noté.
  final String national;

  /// Le code qui permet de contrôler ce bulletin sur colombeapp.com.
  final String? seal;
  final String school, student, klass, term, summary, validated;
  final String address, conduct, remark, motto;
  final Uint8List? logo;

  /// Seulement quand la direction imprime.
  final Uint8List? stamp;

  /// Une ligne par matière ; vide sur un ancien bulletin.
  final List<ReportLine> lines;

  /// Travaux, examen, total et moyenne de la dernière ligne du tableau.
  final ReportLine? totals;

  /// « Nom, le 3/1/2027 » quand un parent a signé.
  final String? signed;
  final Uint8List? photo;
}

/// Une matière sur le bulletin, déjà écrite comme elle s'imprime.
typedef ReportLine = ({
  String subject,
  String work,
  String exam,
  String total,
  String percent,
  String average,
  String remark,
});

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
String latin(String text) => text
    .replaceAll('’', "'")
    .replaceAll('—', '-')
    .replaceAll('œ', 'oe')
    .replaceAll(RegExp(r'[^\x20-\xFF\n]'), '?');

/// Un bulletin A4, prêt à imprimer et à photocopier.
Future<Uint8List> reportPdf(ReportSheet sheet) => reportsPdf([sheet]);

/// Toute une classe dans un seul fichier, un élève par feuille.
Future<Uint8List> reportsPdf(List<ReportSheet> sheets) {
  final document = pdf.Document(title: 'Bulletin', creator: 'COLOMBE');
  for (final sheet in sheets) {
    _addReport(document, sheet);
  }
  return document.save();
}

void _addReport(pdf.Document document, ReportSheet sheet) {
  final photo = sheet.photo == null ? null : copyPhoto(sheet.photo!);
  const bold = pdf.TextStyle(fontWeight: pdf.FontWeight.bold);
  final thin = pdf.Border.all(width: .8);
  pdf.Widget line(String label, String value) => pdf.Padding(
    padding: const pdf.EdgeInsets.only(bottom: 9),
    child: pdf.Row(
      crossAxisAlignment: pdf.CrossAxisAlignment.start,
      children: [
        pdf.SizedBox(width: 74, child: pdf.Text(latin(label))),
        pdf.Expanded(
          child: pdf.Text(latin(value.isEmpty ? '-' : value), style: bold),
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
    child: pdf.Text(latin(text), style: strong ? bold : null),
  );
  pdf.Widget box(String title, String text, [Uint8List? seal]) => pdf.Expanded(
    child: pdf.Container(
      height: 92,
      padding: const pdf.EdgeInsets.all(8),
      decoration: pdf.BoxDecoration(border: thin),
      child: pdf.Column(
        crossAxisAlignment: pdf.CrossAxisAlignment.start,
        children: [
          pdf.Text(latin(title), style: bold),
          pdf.SizedBox(height: 5),
          if (seal == null)
            pdf.Text(latin(text), style: const pdf.TextStyle(fontSize: 9.5))
          else
            pdf.Expanded(
              child: pdf.Image(pdf.MemoryImage(seal), fit: pdf.BoxFit.contain),
            ),
        ],
      ),
    ),
  );

  pdf.Widget mark(String text, {bool strong = false}) => pdf.Padding(
    padding: const pdf.EdgeInsets.symmetric(horizontal: 5, vertical: 5),
    child: pdf.Text(
      latin(text),
      textAlign: pdf.TextAlign.right,
      style: pdf.TextStyle(
        fontSize: 9.5,
        fontWeight: strong ? pdf.FontWeight.bold : null,
      ),
    ),
  );
  pdf.Widget words(String text, {bool strong = false}) => pdf.Padding(
    padding: const pdf.EdgeInsets.symmetric(horizontal: 5, vertical: 5),
    child: pdf.Text(
      latin(text),
      style: pdf.TextStyle(
        fontSize: 9.5,
        fontWeight: strong ? pdf.FontWeight.bold : null,
      ),
    ),
  );
  pdf.TableRow marks(ReportLine l, {bool strong = false, bool head = false}) =>
      pdf.TableRow(
        repeat: head,
        decoration: head || strong
            ? const pdf.BoxDecoration(color: PdfColors.grey200)
            : null,
        children: [
          words(l.subject, strong: true),
          mark(l.work, strong: strong || head),
          mark(l.exam, strong: strong || head),
          mark(l.total, strong: true),
          mark(l.percent, strong: strong || head),
          mark(l.average, strong: strong || head),
          words(l.remark, strong: head),
        ],
      );
  document.addPage(
    pdf.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pdf.EdgeInsets.all(42),
      footer: (_) => pdf.Text(
        'COLOMBE - colombeapp.com',
        style: const pdf.TextStyle(fontSize: 8.5),
      ),
      build: (_) => [
        pdf.Row(
          children: [
            if (sheet.logo != null) ...[
              pdf.Image(
                pdf.MemoryImage(sheet.logo!),
                width: 54,
                height: 54,
                fit: pdf.BoxFit.contain,
              ),
              pdf.SizedBox(width: 12),
            ],
            pdf.Expanded(
              child: pdf.Column(
                crossAxisAlignment: pdf.CrossAxisAlignment.start,
                children: [
                  pdf.Text(
                    latin(sheet.school),
                    style: const pdf.TextStyle(
                      fontSize: 19,
                      fontWeight: pdf.FontWeight.bold,
                    ),
                  ),
                  if (sheet.motto.isNotEmpty) pdf.Text(latin(sheet.motto)),
                  if (sheet.address.isNotEmpty) pdf.Text(latin(sheet.address)),
                ],
              ),
            ),
          ],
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
                  if (sheet.national.isNotEmpty)
                    line('N° national', sheet.national),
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
        if (sheet.lines.isNotEmpty) ...[
          pdf.Table(
            border: pdf.TableBorder.all(width: .8),
            columnWidths: const {
              0: pdf.FlexColumnWidth(2.5),
              1: pdf.FlexColumnWidth(1.45),
              2: pdf.FlexColumnWidth(1.45),
              3: pdf.FlexColumnWidth(1.6),
              4: pdf.FlexColumnWidth(1),
              5: pdf.FlexColumnWidth(1),
              6: pdf.FlexColumnWidth(2.8),
            },
            children: [
              marks((
                subject: 'Matière',
                work: 'Travaux',
                exam: 'Examen',
                total: 'Total',
                percent: '%',
                average: 'Classe %',
                remark: 'Appréciation',
              ), head: true),
              for (final line in sheet.lines) marks(line),
              if (sheet.totals != null) marks(sheet.totals!, strong: true),
            ],
          ),
          pdf.SizedBox(height: 14),
        ],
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
            if (sheet.conduct.isNotEmpty)
              pdf.TableRow(children: [cell('Conduite'), cell(sheet.conduct)]),
            if (sheet.remark.isNotEmpty)
              pdf.TableRow(children: [cell('Avis'), cell(sheet.remark)]),
          ],
        ),
        pdf.SizedBox(height: 26),
        pdf.Row(
          crossAxisAlignment: pdf.CrossAxisAlignment.start,
          children: [
            box('La direction', 'Signature et cachet', sheet.stamp),
            pdf.SizedBox(width: 12),
            box(
              'Le parent',
              sheet.signed == null
                  ? 'Signature'
                  : 'Signé dans COLOMBE par ${sheet.signed}',
            ),
          ],
        ),
        if (sheet.seal case final seal?) ...[
          pdf.SizedBox(height: 14),
          pdf.Row(
            children: [
              pdf.BarcodeWidget(
                barcode: pdf.Barcode.qrCode(),
                data: '$checkAddress$seal',
                width: 62,
                height: 62,
              ),
              pdf.SizedBox(width: 10),
              pdf.Expanded(
                child: pdf.Text(
                  latin(
                    'Pour vérifier ce bulletin, scannez ce code ou écrivez-le sur colombeapp.com/#verifier\n${shownSeal(seal)}',
                  ),
                  style: const pdf.TextStyle(fontSize: 8.5, lineSpacing: 2),
                ),
              ),
            ],
          ),
        ],
      ],
    ),
  );
}
