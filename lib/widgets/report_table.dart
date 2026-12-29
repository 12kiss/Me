import '../ui.dart';

import '../services/campus.dart';
import '../services/grades.dart';
import 'nuit.dart';

/// Les matières d'un bulletin : travaux, examen, total et moyenne de la classe.
class ReportTable extends StatelessWidget {
  const ReportTable(this.lines, {super.key, this.ink = Nuit.fort});
  final List<Line> lines;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final soft = ink.withValues(alpha: .68);
    Widget cell(String text, {bool strong = false, bool low = false}) =>
        SizedBox(
          width: 62,
          child: Text.user(
            text,
            textAlign: TextAlign.right,
            style: TextStyle(
              color: low ? Nuit.rouge : ink,
              fontWeight: strong ? FontWeight.w800 : FontWeight.w500,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        );
    Widget head(String text) => SizedBox(
      width: 62,
      child: Text(
        text,
        textAlign: TextAlign.right,
        style: TextStyle(color: soft, fontSize: 12),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Matière',
                style: TextStyle(color: soft, fontSize: 12),
              ),
            ),
            head('Travaux'),
            head('Examen'),
            head('Total'),
          ],
        ),
        Divider(height: 14, color: ink.withValues(alpha: .2)),
        for (final line in lines)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text.user(
                        line['subject'].toString(),
                        style: TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    cell(points(line['work_score'])),
                    cell(points(line['exam_score'])),
                    cell(
                      points(line['total']),
                      strong: true,
                      low: (num.tryParse('${line['percent']}') ?? 100) < 50,
                    ),
                  ],
                ),
                Text(
                  line['total_max'] == null
                      ? 'Aucune note'
                      : 'sur ${points(line['total_max'])} · classe : ${points(line['class_percent'])} %${line['credits'] == null ? '' : ' · ${points(line['credits'])} ${tr('crédits')}'}',
                  style: TextStyle(color: soft, fontSize: 12),
                ),
                if ((line['remark'] ?? '').toString().isNotEmpty)
                  Text.user(
                    '« ${line['remark']} »',
                    style: TextStyle(
                      color: ink,
                      fontSize: 13,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
