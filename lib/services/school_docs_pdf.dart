import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pdf;

import 'report_pdf.dart' show latin;

/// L'école, comme elle se présente en haut de chaque papier.
typedef SchoolHead = ({
  String name,
  String motto,
  String address,
  String approval,
  Uint8List? logo,
  Uint8List? stamp,
});

typedef PupilCard = ({
  String name,
  String number,
  String klass,
  String born,
  Uint8List? photo,
});

const _bold = pdf.TextStyle(fontWeight: pdf.FontWeight.bold);

pdf.Widget _head(SchoolHead school) => pdf.Column(
  crossAxisAlignment: pdf.CrossAxisAlignment.stretch,
  children: [
    pdf.Row(
      children: [
        if (school.logo != null) ...[
          pdf.Image(
            pdf.MemoryImage(school.logo!),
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
                latin(school.name),
                style: const pdf.TextStyle(
                  fontSize: 18,
                  fontWeight: pdf.FontWeight.bold,
                ),
              ),
              for (final line in [
                school.motto,
                school.address,
                school.approval,
              ])
                if (line.isNotEmpty) pdf.Text(latin(line)),
            ],
          ),
        ),
      ],
    ),
    pdf.SizedBox(height: 8),
    pdf.Container(height: 1.4, color: PdfColors.black),
    pdf.SizedBox(height: 16),
  ],
);

pdf.Widget _foot() => pdf.Text(
  'COLOMBE - colombeapp.com',
  style: const pdf.TextStyle(fontSize: 8.5),
);

/// Les cartes d'une classe, au format d'une carte bancaire, à découper.
Future<Uint8List> cardsPdf((SchoolHead, String, List<PupilCard>) job) {
  final (school, year, cards) = job;
  final document = pdf.Document(title: 'Cartes', creator: 'COLOMBE');
  pdf.Widget card(PupilCard c) => pdf.Container(
    width: 85.6 * PdfPageFormat.mm,
    height: 54 * PdfPageFormat.mm,
    decoration: pdf.BoxDecoration(border: pdf.Border.all(width: .6)),
    child: pdf.Column(
      crossAxisAlignment: pdf.CrossAxisAlignment.stretch,
      children: [
        pdf.Container(
          height: 34,
          color: const PdfColor.fromInt(0xFF1E3A8A),
          padding: const pdf.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: pdf.Row(
            children: [
              if (school.logo != null) ...[
                pdf.Container(
                  width: 26,
                  height: 26,
                  color: PdfColors.white,
                  child: pdf.Image(
                    pdf.MemoryImage(school.logo!),
                    fit: pdf.BoxFit.contain,
                  ),
                ),
                pdf.SizedBox(width: 6),
              ],
              pdf.Expanded(
                child: pdf.Column(
                  mainAxisAlignment: pdf.MainAxisAlignment.center,
                  crossAxisAlignment: pdf.CrossAxisAlignment.start,
                  children: [
                    pdf.Text(
                      latin(school.name),
                      maxLines: 1,
                      style: const pdf.TextStyle(
                        fontSize: 10,
                        color: PdfColors.white,
                        fontWeight: pdf.FontWeight.bold,
                      ),
                    ),
                    pdf.Text(
                      latin('Carte d’élève  $year'),
                      style: const pdf.TextStyle(
                        fontSize: 8,
                        color: PdfColors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        pdf.Expanded(
          child: pdf.Padding(
            padding: const pdf.EdgeInsets.all(8),
            child: pdf.Row(
              crossAxisAlignment: pdf.CrossAxisAlignment.start,
              children: [
                pdf.Container(
                  width: 60,
                  height: 80,
                  foregroundDecoration: pdf.BoxDecoration(
                    border: pdf.Border.all(width: .5),
                  ),
                  alignment: pdf.Alignment.center,
                  child: c.photo == null
                      ? pdf.Text('Photo')
                      : pdf.Image(
                          pdf.MemoryImage(c.photo!),
                          width: 60,
                          height: 80,
                          fit: pdf.BoxFit.cover,
                        ),
                ),
                pdf.SizedBox(width: 9),
                pdf.Expanded(
                  child: pdf.Column(
                    crossAxisAlignment: pdf.CrossAxisAlignment.start,
                    children: [
                      pdf.Text(
                        latin(c.name),
                        maxLines: 2,
                        style: const pdf.TextStyle(
                          fontSize: 11,
                          fontWeight: pdf.FontWeight.bold,
                        ),
                      ),
                      pdf.SizedBox(height: 5),
                      for (final (label, value) in [
                        ('Classe', c.klass),
                        ('Matricule', c.number),
                        ('Né(e) le', c.born),
                      ])
                        if (value.isNotEmpty)
                          pdf.Text(
                            latin('$label : $value'),
                            maxLines: 1,
                            style: const pdf.TextStyle(fontSize: 8.5),
                          ),
                    ],
                  ),
                ),
                // Le code porte seulement le matricule, rien d'autre.
                if (c.number.isNotEmpty)
                  pdf.Align(
                    alignment: pdf.Alignment.bottomRight,
                    child: pdf.BarcodeWidget(
                      barcode: pdf.Barcode.qrCode(),
                      data: c.number,
                      width: 38,
                      height: 38,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
  document.addPage(
    pdf.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pdf.EdgeInsets.all(30),
      build: (_) => [
        pdf.Wrap(
          spacing: 12,
          runSpacing: 10,
          children: [for (final c in cards) card(c)],
        ),
      ],
    ),
  );
  return document.save();
}

/// Une attestation signée et cachetée, prête à remettre à la famille.
Future<Uint8List> attestationPdf(
  (SchoolHead, {String title, String body, String made}) job,
) {
  final (school, :title, :body, :made) = job;
  final document = pdf.Document(title: title, creator: 'COLOMBE');
  document.addPage(
    pdf.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pdf.EdgeInsets.all(48),
      build: (_) => pdf.Column(
        crossAxisAlignment: pdf.CrossAxisAlignment.stretch,
        children: [
          _head(school),
          pdf.SizedBox(height: 40),
          pdf.Text(
            latin(title.toUpperCase()),
            textAlign: pdf.TextAlign.center,
            style: const pdf.TextStyle(
              fontSize: 17,
              fontWeight: pdf.FontWeight.bold,
            ),
          ),
          pdf.SizedBox(height: 34),
          pdf.Text(
            latin(body),
            style: const pdf.TextStyle(fontSize: 12.5, lineSpacing: 6),
          ),
          pdf.SizedBox(height: 46),
          pdf.Align(
            alignment: pdf.Alignment.centerRight,
            child: pdf.SizedBox(
              width: 220,
              child: pdf.Column(
                crossAxisAlignment: pdf.CrossAxisAlignment.start,
                children: [
                  pdf.Text(latin(made)),
                  pdf.SizedBox(height: 6),
                  pdf.Text('La direction', style: _bold),
                  pdf.SizedBox(height: 8),
                  if (school.stamp != null)
                    pdf.Image(
                      pdf.MemoryImage(school.stamp!),
                      width: 130,
                      height: 110,
                      fit: pdf.BoxFit.contain,
                    )
                  else
                    pdf.SizedBox(height: 90),
                ],
              ),
            ),
          ),
          pdf.Spacer(),
          _foot(),
        ],
      ),
    ),
  );
  return document.save();
}

/// Un tableau qui continue sur autant de pages qu'il faut : liste, palmarès.
Future<Uint8List> tablePdf(
  (
    SchoolHead, {
    String title,
    String note,
    List<String> columns,
    List<double> widths,
    List<List<String>> rows,
  })
  job,
) {
  final (school, :title, :note, :columns, :widths, :rows) = job;
  final document = pdf.Document(title: title, creator: 'COLOMBE');
  pdf.TableRow line(List<String> cells, {bool head = false}) => pdf.TableRow(
    repeat: head,
    decoration: head ? const pdf.BoxDecoration(color: PdfColors.grey200) : null,
    children: [
      for (final cell in cells)
        pdf.Padding(
          padding: const pdf.EdgeInsets.symmetric(horizontal: 5, vertical: 4.5),
          child: pdf.Text(
            latin(cell),
            style: pdf.TextStyle(
              fontSize: 10,
              fontWeight: head ? pdf.FontWeight.bold : null,
            ),
          ),
        ),
    ],
  );
  document.addPage(
    pdf.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pdf.EdgeInsets.all(36),
      maxPages: 200,
      footer: (context) => pdf.Row(
        mainAxisAlignment: pdf.MainAxisAlignment.spaceBetween,
        children: [
          _foot(),
          pdf.Text('${context.pageNumber} / ${context.pagesCount}'),
        ],
      ),
      build: (_) => [
        _head(school),
        pdf.Text(
          latin(title),
          style: const pdf.TextStyle(
            fontSize: 14,
            fontWeight: pdf.FontWeight.bold,
          ),
        ),
        pdf.SizedBox(height: 10),
        pdf.Table(
          border: pdf.TableBorder.all(width: .6),
          columnWidths: {
            for (final (i, w) in widths.indexed) i: pdf.FlexColumnWidth(w),
          },
          children: [
            line(columns, head: true),
            for (final row in rows) line(row),
          ],
        ),
        if (note.isNotEmpty) ...[
          pdf.SizedBox(height: 16),
          pdf.Row(
            crossAxisAlignment: pdf.CrossAxisAlignment.start,
            children: [
              pdf.Expanded(
                child: pdf.Text(
                  latin(note),
                  style: const pdf.TextStyle(lineSpacing: 4),
                ),
              ),
              pdf.SizedBox(
                width: 190,
                height: 120,
                child: pdf.Column(
                  crossAxisAlignment: pdf.CrossAxisAlignment.start,
                  children: [
                    pdf.Text('La direction', style: _bold),
                    if (school.stamp != null)
                      pdf.Expanded(
                        child: pdf.Image(
                          pdf.MemoryImage(school.stamp!),
                          fit: pdf.BoxFit.contain,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ],
    ),
  );
  return document.save();
}
