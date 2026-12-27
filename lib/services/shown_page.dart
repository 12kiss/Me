import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

/// La taille du plus gros message que l'assistant accepte, lue dans sa réponse de connexion.
int largestMessage(String sdp) {
  final said = RegExp(
    r'^a=max-message-size:(\d+)',
    multiLine: true,
  ).firstMatch(sdp);
  final size = int.tryParse(said?.group(1) ?? '') ?? 65536;
  // Zéro veut dire « sans limite » ; les appareils n'envoient pas plus de 256 Ko.
  return size == 0 ? 256000 : min(size, 256000);
}

/// Montrer une image pendant une conversation. [ask] : la phrase qui l'accompagne.
Map<String, dynamic> showEvent(String id, Uint8List jpeg, String ask) => {
  'type': 'conversation.item.create',
  'item': {
    'id': id,
    'type': 'message',
    'role': 'user',
    'content': [
      {'type': 'input_text', 'text': ask},
      {
        'type': 'input_image',
        'image_url': 'data:image/jpeg;base64,${base64Encode(jpeg)}',
      },
    ],
  },
};

/// Réduit une image jusqu'à [maxBytes], en gardant le texte aussi lisible que possible.
Future<Uint8List> fitImage(Uint8List source, int maxBytes) async {
  if (!kIsWeb) {
    // Hors de l'affichage : cela marche aussi quand une autre application est devant.
    final done = await compute(_fitEncoded, (
      source: source,
      maxBytes: maxBytes,
    ));
    if (done != null) return done;
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(source);
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (width, height) {
      final scale = min(1, 1400 / max(width, height));
      return ui.TargetImageSize(
        width: max(1, (width * scale).round()),
        height: max(1, (height * scale).round()),
      );
    },
  );
  final frame = (await codec.getNextFrame()).image;
  final width = frame.width, height = frame.height;
  final pixels = await frame.toByteData(format: ui.ImageByteFormat.rawRgba);
  frame.dispose();
  codec.dispose();
  if (pixels == null) throw StateError('image');
  return compute(fitPixels, (
    pixels: pixels.buffer.asUint8List(),
    width: width,
    height: height,
    maxBytes: maxBytes,
  ));
}

Uint8List fitPixels(
  ({Uint8List pixels, int width, int height, int maxBytes}) source,
) {
  final image = img.Image.fromBytes(
    width: source.width,
    height: source.height,
    bytes: source.pixels.buffer,
    bytesOffset: source.pixels.offsetInBytes,
    numChannels: 4,
  );
  return _fit(image.convert(numChannels: 3), source.maxBytes);
}

Uint8List? _fitEncoded(({Uint8List source, int maxBytes}) work) {
  try {
    final image = img.decodeImage(work.source);
    if (image == null) return null;
    return _fit(
      img.bakeOrientation(image).convert(numChannels: 3),
      work.maxBytes,
    );
  } catch (_) {
    return null;
  }
}

Uint8List _fit(img.Image image, int maxBytes) {
  late Uint8List jpeg;
  for (final side in const [1400, 1150, 950, 760, 600, 420]) {
    final largest = max(image.width, image.height);
    if (largest > side) {
      image = img.copyResize(
        image,
        width: max(1, image.width * side ~/ largest),
        height: max(1, image.height * side ~/ largest),
        interpolation: img.Interpolation.average,
      );
    }
    for (final quality in const [72, 52, 36]) {
      jpeg = img.encodeJpg(image, quality: quality);
      if (jpeg.length <= maxBytes) return jpeg;
    }
  }
  return jpeg;
}

/// Ce que l'écran partagé montre en ce moment.
Future<Uint8List> lookAt(MediaStream screen) async {
  final frame = await screen.getVideoTracks().first.captureFrame().timeout(
    const Duration(seconds: 6),
  );
  final bytes = Uint8List.fromList(frame.asUint8List());
  if (!kIsWeb) {
    // L'image de l'écran ne reste pas dans l'appareil.
    try {
      await File('${(await getTemporaryDirectory()).path}/captureFrame.png')
          .delete();
    } catch (_) {
      // Déjà effacée.
    }
  }
  return bytes;
}

/// Un PDF ouvert, montré page par page.
class ShownPdf {
  ShownPdf._(this.name, this._document);
  final String name;
  final PdfDocument _document;

  static Future<ShownPdf> open(String name, Uint8List bytes) async {
    await pdfrxFlutterInitialize();
    final document = await PdfDocument.openData(bytes, sourceName: name);
    if (document.pages.isEmpty) throw const FormatException('pdf');
    return ShownPdf._(name, document);
  }

  int get count => _document.pages.length;

  /// L'image de la page [number], et son texte quand le PDF en contient.
  Future<({Uint8List picture, String text})> page(int number) async {
    final page = _document.pages[number - 1];
    final scale = 1500 / max(page.width, page.height);
    final width = (page.width * scale).round();
    final height = (page.height * scale).round();
    final drawn = await page.render(
      width: width,
      height: height,
      fullWidth: width.toDouble(),
      fullHeight: height.toDouble(),
      backgroundColor: 0xFFFFFFFF,
    );
    if (drawn == null) throw const FormatException('pdf');
    final Uint8List picture;
    try {
      picture = await compute(_encodePage, (
        pixels: Uint8List.fromList(drawn.pixels),
        width: drawn.width,
        height: drawn.height,
      ));
    } finally {
      drawn.dispose();
    }
    var text = '';
    try {
      text = (await page.loadText())?.fullText.trim() ?? '';
    } catch (_) {
      // Une page scannée n'a pas de texte : l'image suffit.
    }
    return (
      picture: picture,
      text: text.length > 5000 ? text.substring(0, 5000) : text,
    );
  }

  Future<void> close() => _document.dispose();
}

Uint8List _encodePage(({Uint8List pixels, int width, int height}) page) =>
    img.encodeJpg(
      img.Image.fromBytes(
        width: page.width,
        height: page.height,
        bytes: page.pixels.buffer,
        numChannels: 4,
        order: img.ChannelOrder.bgra,
      ).convert(numChannels: 3),
      quality: 88,
    );
