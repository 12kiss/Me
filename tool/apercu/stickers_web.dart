// Photographie les stickers et une position, sur fond sombre et clair.
import 'package:colombe/services/place_reader.dart';
import 'package:colombe/widgets/colombe_gif.dart';
import 'package:colombe/widgets/message_bubble.dart';
import 'package:colombe/widgets/nuit.dart';
import 'package:colombe/services/theme_service.dart';
import 'package:material_ui/material_ui.dart';

void main() => runApp(
  MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: colombeTheme(),
    home: Material(
      child: Row(
        children: [
          for (final color in [
            const Color(0xFF090D18),
            const Color(0xFFF1F4FB),
          ])
            Expanded(
              child: ColoredBox(
                color: color,
                child: Wrap(
                  children: [
                    for (final s in ColombeGif.stickers)
                      ColombeGifView(s, size: 122),
                    Container(
                      margin: const EdgeInsets.all(12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        gradient: Nuit.bulle,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: MessageContent(
                        mine: true,
                        me: 'a',
                        message: {
                          'id': 'p',
                          'body': const Place(1.5593, 30.2524).message,
                          'created_at': '2026-12-30T01:00:00Z',
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  ),
);
