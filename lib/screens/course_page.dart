import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../services/colombe_ai_service.dart';
import '../services/course.dart';
import '../services/lesson.dart';
import '../utils/ui_helpers.dart';
import '../widgets/nuit.dart';
import 'ai_assistant_page.dart';
import 'lesson_page.dart';

/// Le plan d'un cours. Chaque chapitre s'ouvre en leçon, avec des dessins et une question.
class CoursePage extends StatefulWidget {
  const CoursePage(this.course, {super.key});
  final Course course;

  @override
  State<CoursePage> createState() => _CoursePageState();
}

class _CoursePageState extends State<CoursePage> {
  int? _busy;
  Course get _course => widget.course;

  Future<void> _open(int chapter) async {
    if (_busy != null) return;
    final user = supabase.auth.currentUser?.id ?? '';
    setState(() => _busy = chapter);
    try {
      var lesson = _course.lesson(chapter);
      if (lesson == null) {
        final part = _course.chapters[chapter];
        final data = await ColombeAiService.lesson(
          subject: _course.subject,
          topic: '${part.title}. ${part.goal}',
          level: _course.level,
          course: '${_course.title}, chapitre ${chapter + 1}',
        );
        lesson = Lesson.read(_course.subject, data);
        _course.lessons[chapter] = data;
        await _course.keep(user);
      }
      if (!mounted) return;
      final finished = await Navigator.push<bool>(
        context,
        MaterialPageRoute(builder: (_) => LessonView(lesson!)),
      );
      if (finished == true) {
        _course.done.add(chapter);
        await _course.keep(user);
      }
    } catch (error) {
      if (mounted) {
        showMsg(
          context,
          error is FunctionException && error.status == 429
              ? 'Tu as utilisé tes 30 demandes du jour. Ton cours t’attend demain.'
              : 'Le chapitre n’a pas pu être préparé. Vérifie Internet, puis réessaie.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final next = _course.next;
    return Scaffold(
      appBar: AppBar(title: Text(_course.subject)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
        children: [
          Text(
            _course.title,
            style: const TextStyle(
              fontSize: 27,
              height: 1.15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _course.aim,
            style: const TextStyle(color: Nuit.aqua, fontSize: 16, height: 1.4),
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              minHeight: 8,
              value: _course.done.length / _course.chapters.length,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${_course.done.length} chapitre${_course.done.length > 1 ? 's' : ''} sur ${_course.chapters.length} · ${_course.level}',
            style: const TextStyle(color: Nuit.soft),
          ),
          const SizedBox(height: 14),
          for (final (i, chapter) in _course.chapters.indexed)
            GlowRow(
              icon: _course.done.contains(i)
                  ? Icons.check_circle_rounded
                  : Icons.auto_stories_rounded,
              color: _course.done.contains(i) ? Nuit.vert : Nuit.at(i),
              title: '${i + 1}. ${chapter.title}',
              subtitle: _busy == i ? 'COLOMBE prépare…' : chapter.goal,
              trailing: _busy == i
                  ? const SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    )
                  : null,
              onTap: _busy == null ? () => _open(i) : null,
            ),
          const SizedBox(height: 14),
          EnvolButton(
            label: next == null
                ? 'Cours terminé, bravo !'
                : _course.done.isEmpty
                ? 'Commencer le cours'
                : 'Continuer',
            busy: _busy != null,
            onPressed: next == null ? null : () => _open(next),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => AiAssistantPage(
                  question:
                      'Cherche en ligne des cours et des vidéos gratuits : ${_course.title} (${_course.subject}, ${_course.level})',
                ),
              ),
            ),
            icon: const Icon(Icons.travel_explore_rounded),
            label: const Text('Cours et vidéos sur Internet'),
          ),
          const SizedBox(height: 12),
          const Text(
            'Préparé par une intelligence artificielle : vérifie avec ton professeur ou un livre. Ce cours ne donne pas de diplôme.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Nuit.soft),
          ),
        ],
      ),
    );
  }
}
