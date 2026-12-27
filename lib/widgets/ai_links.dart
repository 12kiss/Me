import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../utils/ui_helpers.dart';
import 'nuit.dart';

/// Un lien trouvé sur Internet par COLOMBE IA.
typedef AiLink = ({String title, String url});

final _marked = RegExp(r'\[([^\]\[]{1,200})\]\((https?://[^\s)]+)\)');
// Pendant que la réponse arrive, un lien commencé reste caché.
final _begun = RegExp(r'\[[^\]\[]{0,200}(\](\((h[^\s)]*)?)?)?$');

/// Les liens écrits dans une réponse, sans doublon.
List<AiLink> linksIn(String text) {
  final seen = <String>{};
  return [
    for (final match in _marked.allMatches(text))
      if (seen.add(match[2]!)) (title: match[1]!.trim(), url: match[2]!),
  ];
}

List<AiLink> readLinks(Object? value) => [
  if (value is List)
    for (final item in value)
      if (item is Map &&
          (Uri.tryParse('${item['url']}')?.isScheme('https') == true ||
              Uri.tryParse('${item['url']}')?.isScheme('http') == true))
        (title: '${item['title'] ?? ''}'.trim(), url: '${item['url']}'),
];

String siteName(String url) =>
    (Uri.tryParse(url)?.host ?? '').replaceFirst(RegExp(r'^(www|m)\.'), '');

bool isVideo(String url) => const [
  'youtube.com',
  'youtu.be',
  'vimeo.com',
  'dailymotion.com',
].any((site) => siteName(url) == site || siteName(url).endsWith('.$site'));

Future<void> openLink(BuildContext context, String url) async {
  var opened = false;
  try {
    opened = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {
    // Le message ci-dessous suffit.
  }
  if (!opened && context.mounted) {
    showMsg(context, 'Ce lien ne s’ouvre pas sur cet appareil.', isError: true);
  }
}

/// Une réponse où les vrais liens se touchent. [known] : les adresses vérifiées ;
/// null quand le serveur a déjà retiré les autres.
class AnswerText extends StatefulWidget {
  const AnswerText(this.text, {super.key, this.known, this.live = false});
  final String text;
  final Set<String>? known;
  final bool live;

  @override
  State<AnswerText> createState() => _AnswerTextState();
}

class _AnswerTextState extends State<AnswerText> {
  final _taps = <TapGestureRecognizer>[];

  void _clear() {
    for (final tap in _taps) {
      tap.dispose();
    }
    _taps.clear();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _clear();
    final text = widget.live
        ? widget.text.replaceFirst(_begun, '')
        : widget.text;
    final spans = <InlineSpan>[];
    var from = 0;
    for (final match in _marked.allMatches(text)) {
      spans.add(TextSpan(text: text.substring(from, match.start)));
      from = match.end;
      final url = match[2]!;
      if (widget.known?.contains(url) ?? !widget.live) {
        final tap = TapGestureRecognizer()
          ..onTap = () => openLink(context, url);
        _taps.add(tap);
        spans.add(
          TextSpan(
            text: match[1],
            recognizer: tap,
            style: const TextStyle(
              color: Nuit.aqua,
              fontWeight: FontWeight.w700,
              decoration: TextDecoration.underline,
              decorationColor: Nuit.aqua,
            ),
          ),
        );
      } else {
        spans.add(TextSpan(text: match[1]));
      }
    }
    spans.add(TextSpan(text: text.substring(from)));
    return SelectableText.rich(
      TextSpan(children: spans),
      style: const TextStyle(color: Colors.white),
    );
  }
}

/// Les liens en cartes, et la suite de la recherche sur Google et YouTube.
class LinkCards extends StatelessWidget {
  const LinkCards(this.links, {super.key, this.subject = ''});
  final List<AiLink> links;
  final String subject;

  /// Le sujet, sans « cherche en ligne » ni « trouve-moi ».
  static String cleanSubject(String question) {
    final short = question
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceFirst(
          RegExp(
            r'^\s*(cherche|recherche|trouve|donne)(-moi|-nous| moi)?( en ligne| sur internet| sur google)?\s*:?\s*',
            caseSensitive: false,
          ),
          '',
        )
        .trim();
    return short.length > 90 ? short.substring(0, 90) : short;
  }

  @override
  Widget build(BuildContext context) {
    final more = cleanSubject(subject);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 10),
        for (final (i, link) in links.indexed)
          GlowRow(
            icon: isVideo(link.url)
                ? Icons.play_circle_fill_rounded
                : Icons.public_rounded,
            color: isVideo(link.url) ? Nuit.rouge : Nuit.at(i),
            title: link.title.isEmpty ? siteName(link.url) : link.title,
            subtitle: siteName(link.url),
            trailing: const Icon(Icons.open_in_new_rounded, size: 18),
            onTap: () => openLink(context, link.url),
          ),
        if (more.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              ActionChip(
                avatar: const Icon(Icons.search_rounded, size: 18),
                label: const Text('Plus sur Google'),
                onPressed: () => openLink(
                  context,
                  Uri.https('www.google.com', '/search', {
                    'q': more,
                    'safe': 'active',
                  }).toString(),
                ),
              ),
              ActionChip(
                avatar: const Icon(Icons.play_arrow_rounded, size: 18),
                label: const Text('Plus sur YouTube'),
                onPressed: () => openLink(
                  context,
                  Uri.https('www.youtube.com', '/results', {
                    'search_query': more,
                  }).toString(),
                ),
              ),
            ],
          ),
        const SizedBox(height: 4),
        const Text(
          'Trouvé sur Internet. COLOMBE ne contrôle pas ces sites.',
          style: TextStyle(fontSize: 11.5, color: Nuit.soft),
        ),
      ],
    );
  }
}
