import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../config/supabase_config.dart';
import '../ui.dart';
import '../widgets/lesson_audio.dart';
import '../widgets/nuit.dart';
import '../widgets/school_reads.dart';
import '../widgets/school_spaces.dart';

typedef _Row = Map<String, dynamic>;

/// Toutes mes leçons audio. La liste reste dans l'appareil : elle s'ouvre sans
/// Internet, avec les leçons déjà gardées.
class AudioLessonsPage extends StatefulWidget {
  const AudioLessonsPage({super.key, this.fetch});

  /// Remplacé dans les essais.
  final Future<List<Map<String, dynamic>>> Function()? fetch;

  @override
  State<AudioLessonsPage> createState() => _AudioLessonsPageState();
}

class _AudioLessonsPageState extends State<AudioLessonsPage> {
  List<_Row>? _rows;
  bool _offline = false;

  String get _key =>
      'colombe_lecons_audio_${widget.fetch != null ? 'essai' : supabase.auth.currentUser?.id}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<List<_Row>> _ask() async {
    final found = await supabase
        .from('school_lessons')
        .select(
          'id, title, audio_path, audio_ms, audio_size, school_modules(school_courses(title))',
        )
        .eq('published', true)
        .not('audio_path', 'is', null)
        .order('created_at', ascending: false)
        .limit(300);
    return [
      for (final row in found)
        {
          ...row,
          'course':
              ((row['school_modules'] as Map?)?['school_courses']
                  as Map?)?['title'] ??
              '',
        }..remove('school_modules'),
    ];
  }

  Future<void> _load() async {
    final store = await SharedPreferences.getInstance();
    try {
      final rows = await (widget.fetch ?? _ask)();
      await store.setString(_key, jsonEncode(rows));
      if (mounted) {
        setState(() {
          _rows = rows;
          _offline = false;
        });
      }
    } catch (_) {
      final kept = store.getString(_key);
      if (mounted) {
        setState(() {
          _offline = true;
          _rows = kept == null
              ? []
              : [for (final r in jsonDecode(kept) as List) _Row.from(r as Map)];
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return SpacePage(
      title: 'Leçons audio',
      child: rows == null
          ? const Padding(
              padding: EdgeInsets.all(48),
              child: Center(child: CircularProgressIndicator()),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_offline)
                  GlowRow(
                    icon: Icons.wifi_off_rounded,
                    color: Nuit.orange,
                    title: 'Sans Internet',
                    subtitle: 'Les leçons gardées dans l’appareil marchent.',
                    onTap: _load,
                  ),
                if (rows.isEmpty)
                  const SchoolEmpty(
                    Icons.headphones_rounded,
                    'Aucune leçon audio',
                    'Un professeur enregistre sa voix dans une leçon de son cours : elle arrive ici.',
                  ),
                for (final row in rows)
                  if (lessonSound(row, 'audio_path') case final sound?)
                    LessonAudio(
                      sound,
                      title: [
                        if ('${row['course']}'.isNotEmpty) row['course'],
                        row['title'],
                      ].join(' · '),
                    ),
              ],
            ),
    );
  }
}
