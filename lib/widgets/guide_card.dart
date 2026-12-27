import 'package:material_ui/material_ui.dart';

import '../services/guides.dart';
import 'nuit.dart';
import 'status_video.dart';

/// Un guide dans une réponse de l'assistant : les étapes en images, et la vidéo.
class GuideCard extends StatelessWidget {
  const GuideCard(this.id, {super.key, this.height = 300});
  final String id;
  final double height;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Guide>>(
    future: Guide.all(),
    builder: (context, found) {
      final guide = found.data?.where((g) => g.id == id).firstOrNull;
      if (guide == null) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          Text(
            guide.title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: height,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: guide.steps.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, step) => Semantics(
                button: true,
                label: 'Étape ${step + 1} : ${guide.steps[step]}',
                child: GestureDetector(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => GuideStepsPage(guide, first: step),
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: SizedBox(
                      width: height / 2,
                      child: GuideImage(guide, step),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => GuideVideoPage(guide)),
            ),
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('Voir la vidéo'),
          ),
        ],
      );
    },
  );
}

/// L'image d'une étape. Sans réseau, le texte de l'étape la remplace.
class GuideImage extends StatelessWidget {
  const GuideImage(this.guide, this.step, {super.key});
  final Guide guide;
  final int step;

  @override
  Widget build(BuildContext context) => Image.network(
    guide.image(step),
    fit: BoxFit.contain,
    excludeFromSemantics: true,
    loadingBuilder: (_, child, progress) => progress == null
        ? child
        : const ColoredBox(
            color: Nuit.panel,
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          ),
    errorBuilder: (_, _, _) => ColoredBox(
      color: Nuit.panel,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            '${step + 1}. ${guide.steps[step]}',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    ),
  );
}

/// Les étapes en grand, une par une.
class GuideStepsPage extends StatefulWidget {
  const GuideStepsPage(this.guide, {super.key, this.first = 0});
  final Guide guide;
  final int first;

  @override
  State<GuideStepsPage> createState() => _GuideStepsPageState();
}

class _GuideStepsPageState extends State<GuideStepsPage> {
  late final _pages = PageController(initialPage: widget.first);
  late int _step = widget.first;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int step) => _pages.animateToPage(
    step,
    duration: const Duration(milliseconds: 260),
    curve: Curves.easeOut,
  );

  @override
  Widget build(BuildContext context) {
    final count = widget.guide.steps.length;
    return Scaffold(
      appBar: AppBar(title: Text(widget.guide.title)),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: PageView.builder(
                controller: _pages,
                itemCount: count,
                onPageChanged: (step) => setState(() => _step = step),
                itemBuilder: (_, step) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: GuideImage(widget.guide, step),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Étape précédente',
                    onPressed: _step == 0 ? null : () => _go(_step - 1),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  Expanded(
                    child: Text(
                      '${_step + 1} sur $count',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Nuit.soft),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Étape suivante',
                    onPressed: _step == count - 1 ? null : () => _go(_step + 1),
                    icon: const Icon(Icons.arrow_forward_rounded),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// La vidéo d'un guide. À la fin, on peut la revoir.
class GuideVideoPage extends StatefulWidget {
  const GuideVideoPage(this.guide, {super.key});
  final Guide guide;

  @override
  State<GuideVideoPage> createState() => _GuideVideoPageState();
}

class _GuideVideoPageState extends State<GuideVideoPage> {
  int _turn = 0;
  double _progress = 0;
  bool _done = false;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.guide.title)),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: StatusVideo(
              key: ValueKey(_turn),
              url: widget.guide.video,
              onProgress: (value) => setState(() => _progress = value),
              onDone: () => setState(() => _done = true),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
            child: _done
                ? FilledButton.icon(
                    onPressed: () => setState(() {
                      _turn++;
                      _progress = 0;
                      _done = false;
                    }),
                    icon: const Icon(Icons.replay_rounded),
                    label: const Text('Revoir'),
                  )
                : LinearProgressIndicator(value: _progress.clamp(0, 1)),
          ),
        ],
      ),
    ),
  );
}

/// Tous les guides de COLOMBE.
class GuidesPage extends StatelessWidget {
  const GuidesPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Guides en images')),
    body: FutureBuilder<List<Guide>>(
      future: Guide.all(),
      builder: (context, found) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          for (final (i, guide) in (found.data ?? const <Guide>[]).indexed)
            GlowRow(
              icon: Icons.play_circle_rounded,
              color: Nuit.at(i),
              title: guide.title,
              subtitle: '${guide.steps.length} étapes, images et vidéo',
              onTap: () => showModalBottomSheet<void>(
                context: context,
                showDragHandle: true,
                isScrollControlled: true,
                builder: (_) => SafeArea(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
                    child: GuideCard(guide.id, height: 420),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
