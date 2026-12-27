/// Les widgets de COLOMBE : ceux de Flutter, avec un [Text] qui parle la langue
/// choisie. Ce qu'une personne a écrit (message, nom, titre) passe par
/// [Text.user] : on ne traduit jamais ses mots.
library;

import 'package:material_ui/material_ui.dart' as m;

import 'services/language_service.dart';

export 'package:material_ui/material_ui.dart' hide Text;

export 'services/language_service.dart' show tr;

class Text extends m.StatelessWidget {
  const Text(
    String this.data, {
    super.key,
    this.style,
    this.textAlign,
    this.textDirection,
    this.softWrap,
    this.overflow,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
  }) : span = null,
       user = false;

  const Text.user(
    String this.data, {
    super.key,
    this.style,
    this.textAlign,
    this.textDirection,
    this.softWrap,
    this.overflow,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
  }) : span = null,
       user = true;

  const Text.rich(
    m.InlineSpan this.span, {
    super.key,
    this.style,
    this.textAlign,
    this.textDirection,
    this.softWrap,
    this.overflow,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
    this.user = false,
  }) : data = null;

  final String? data, semanticsLabel;
  final m.InlineSpan? span;
  final bool user;
  final m.TextStyle? style;
  final m.TextAlign? textAlign;
  final m.TextDirection? textDirection;
  final bool? softWrap;
  final m.TextOverflow? overflow;
  final m.TextScaler? textScaler;
  final int? maxLines;

  static m.InlineSpan _said(m.BuildContext context, m.InlineSpan span) =>
      span is! m.TextSpan
      ? span
      : m.TextSpan(
          text: span.text == null ? null : translate(context, span.text!),
          style: span.style,
          recognizer: span.recognizer,
          semanticsLabel: span.semanticsLabel,
          children: [
            for (final child in span.children ?? const <m.InlineSpan>[])
              _said(context, child),
          ],
        );

  @override
  m.Widget build(m.BuildContext context) => span != null
      ? m.Text.rich(
          user ? span! : _said(context, span!),
          style: style,
          textAlign: textAlign,
          textDirection: textDirection,
          softWrap: softWrap,
          overflow: overflow,
          textScaler: textScaler,
          maxLines: maxLines,
          semanticsLabel: semanticsLabel,
        )
      : m.Text(
          user ? data! : translate(context, data!),
          style: style,
          textAlign: textAlign,
          textDirection: textDirection,
          softWrap: softWrap,
          overflow: overflow,
          textScaler: textScaler,
          maxLines: maxLines,
          semanticsLabel: semanticsLabel,
        );
}
