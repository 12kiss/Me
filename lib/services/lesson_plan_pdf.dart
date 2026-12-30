import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pdf;

import 'report_pdf.dart' show latin;

/// La fiche de préparation, en tableau, comme à l'école.
Future<Uint8List> lessonPlanPdf((String, Map<String, dynamic>) job) {
  final (school, plan) = job;
  const bold = pdf.TextStyle(fontWeight: pdf.FontWeight.bold);
  String t(Object? value) => latin(value?.toString() ?? '');
  pdf.Widget line(String label, Object? value) => pdf.Padding(
    padding: const pdf.EdgeInsets.only(bottom: 5),
    child: pdf.Row(
      crossAxisAlignment: pdf.CrossAxisAlignment.start,
      children: [
        pdf.SizedBox(width: 105, child: pdf.Text(latin(label), style: bold)),
        pdf.Expanded(
          child: pdf.Text(t(value).isEmpty ? '................' : t(value)),
        ),
      ],
    ),
  );
  pdf.TableRow row(List<String> cells, {bool head = false}) => pdf.TableRow(
    repeat: head,
    decoration: head ? const pdf.BoxDecoration(color: PdfColors.grey200) : null,
    children: [
      for (final (i, cell) in cells.indexed)
        pdf.Padding(
          padding: const pdf.EdgeInsets.all(5),
          child: pdf.Text(
            latin(cell),
            style: pdf.TextStyle(
              fontSize: 9.5,
              fontWeight: head || i == 0 ? pdf.FontWeight.bold : null,
            ),
          ),
        ),
    ],
  );
  final document = pdf.Document(title: 'Fiche', creator: 'COLOMBE');
  document.addPage(
    pdf.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pdf.EdgeInsets.all(34),
      maxPages: 30,
      footer: (_) => pdf.Text(
        'COLOMBE - colombeapp.com',
        style: const pdf.TextStyle(fontSize: 8.5),
      ),
      build: (_) => [
        pdf.Text('Fiche de préparation', style: bold.copyWith(fontSize: 17)),
        pdf.SizedBox(height: 10),
        if (school.isNotEmpty) line('École', school),
        line('Matière', plan['subject']),
        line('Sujet', plan['title']),
        line('Classe', plan['level']),
        line('Durée', '${plan['minutes']} minutes'),
        line('Référence', plan['reference']),
        line('Objectif', plan['objective']),
        line('Matériel', plan['material']),
        pdf.SizedBox(height: 8),
        pdf.Table(
          border: pdf.TableBorder.all(width: .7),
          columnWidths: const {
            0: pdf.FlexColumnWidth(1.4),
            1: pdf.FlexColumnWidth(2.7),
            2: pdf.FlexColumnWidth(2.4),
            3: pdf.FlexColumnWidth(2.2),
          },
          children: [
            row(['Étape', 'Enseignant', 'Élèves', 'Tableau'], head: true),
            for (final s in plan['steps'] as List)
              row([
                '${s['name']}\n${s['minutes']} min',
                '${s['teacher']}',
                '${s['pupils']}',
                '${s['board']}',
              ]),
          ],
        ),
        pdf.SizedBox(height: 10),
        line('À domicile', plan['homework']),
      ],
    ),
  );
  return document.save();
}
