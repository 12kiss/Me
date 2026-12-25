import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'nuit.dart';

/// Faire glisser un message vers la droite pour y répondre.
class SwipeToReply extends StatefulWidget {
  const SwipeToReply({super.key, required this.child, required this.onReply});
  final Widget child;
  final VoidCallback? onReply;

  @override
  State<SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<SwipeToReply> {
  static const _trigger = 52.0;
  double _x = 0;
  bool _dragging = false;

  void _end() {
    if (_x >= _trigger) widget.onReply?.call();
    setState(() {
      _x = 0;
      _dragging = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onReply == null) return widget.child;
    return GestureDetector(
      onHorizontalDragUpdate: (details) {
        final next = (_x + details.delta.dx).clamp(0.0, 76.0);
        if (_x < _trigger && next >= _trigger) HapticFeedback.selectionClick();
        setState(() {
          _dragging = true;
          _x = next;
        });
      },
      onHorizontalDragEnd: (_) => _end(),
      onHorizontalDragCancel: () => setState(() {
        _x = 0;
        _dragging = false;
      }),
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          if (_x > 0)
            Opacity(
              opacity: (_x / _trigger).clamp(0.0, 1.0),
              child: const Padding(
                padding: EdgeInsets.only(left: 6),
                child: Icon(Icons.reply_rounded, color: Nuit.cyan),
              ),
            ),
          AnimatedContainer(
            duration: Duration(milliseconds: _dragging ? 0 : 180),
            curve: Curves.easeOut,
            transform: Matrix4.translationValues(_x, 0, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

/// Un nouveau message monte doucement à sa place.
class BubbleEntrance extends StatelessWidget {
  const BubbleEntrance({super.key, required this.animate, required this.child});
  final bool animate;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: animate ? 0 : 1, end: 1),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220),
    curve: Curves.easeOutCubic,
    builder: (_, t, child) => Opacity(
      opacity: t,
      child: Transform.translate(offset: Offset(0, 14 * (1 - t)), child: child),
    ),
    child: child,
  );
}

/// Les trois points pendant que l'autre personne écrit.
class TypingDots extends StatefulWidget {
  const TypingDots({super.key, required this.color});
  final Color color;

  @override
  State<TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<TypingDots>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'écrit…',
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        color: Color.lerp(Nuit.panel, widget.color, .4),
        border: Border.all(color: widget.color.withValues(alpha: .7)),
        borderRadius: BorderRadius.circular(18),
      ),
      child: AnimatedBuilder(
        animation: _clock,
        builder: (_, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Container(
                width: 7,
                height: 7,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(
                    alpha: ((_clock.value * 3 - i) % 3) < 1 ? .95 : .35,
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

const _emojis = [
  '😀', '😂', '🤣', '😊', '😍', '😘', '😎', '🤔', //
  '😅', '😢', '😭', '😡', '😮', '🥳', '😴', '🤗',
  '👍', '👎', '👏', '🙏', '💪', '👋', '🤝', '👌',
  '❤️', '🔥', '⭐', '🎉', '🎂', '🎁', '📚', '📝',
  '✨', '✅', '💡', '🕊️', '🌿', '⚽', '🎵', '☀️',
];

/// Les emojis à la place du clavier, sans quitter la discussion.
class EmojiTray extends StatelessWidget {
  const EmojiTray({super.key, required this.onPick});
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 200,
    child: GridView.extent(
      maxCrossAxisExtent: 52,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      children: [
        for (final emoji in _emojis)
          IconButton(
            tooltip: emoji,
            onPressed: () => onPick(emoji),
            icon: Text(emoji, style: const TextStyle(fontSize: 25)),
          ),
      ],
    ),
  );
}
