import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:image/image.dart' as img;

/// Une transformation des couleurs : 4 lignes de 5 nombres.
typedef Tones = List<double>;

const Tones plainTones = [
  1,
  0,
  0,
  0,
  0,
  0,
  1,
  0,
  0,
  0,
  0,
  0,
  1,
  0,
  0,
  0,
  0,
  0,
  1,
  0,
];

/// [first] puis [then], en une seule transformation.
Tones mixTones(Tones first, Tones then) => [
  for (var row = 0; row < 4; row++)
    for (var column = 0; column < 5; column++)
      () {
        var sum = column == 4 ? then[row * 5 + 4] : 0.0;
        for (var k = 0; k < 4; k++) {
          sum += then[row * 5 + k] * first[k * 5 + column];
        }
        return sum;
      }(),
];

/// Entre rien (0) et tout l'effet (1).
Tones fadeTones(Tones tones, double amount) => [
  for (var i = 0; i < 20; i++)
    plainTones[i] + (tones[i] - plainTones[i]) * amount,
];

Tones gainTones(double r, double g, double b, [double lift = 0]) => [
  r, 0, 0, 0, lift, //
  0, g, 0, 0, lift, //
  0, 0, b, 0, lift, //
  0, 0, 0, 1, 0,
];

Tones contrastTones(double value) =>
    gainTones(value, value, value, 127.5 * (1 - value));

Tones colorTones(double value) {
  const r = .2126, g = .7152, b = .0722;
  final x = 1 - value;
  return [
    r * x + value, g * x, b * x, 0, 0, //
    r * x, g * x + value, b * x, 0, 0, //
    r * x, g * x, b * x + value, 0, 0, //
    0, 0, 0, 1, 0,
  ];
}

Tones _stack(List<Tones> all) => all.reduce(mixTones);

/// Un filtre prêt à l'emploi.
class PhotoFilter {
  const PhotoFilter(this.name, this.tones, [this.vignette = 0]);
  final String name;
  final Tones tones;
  final double vignette;

  static final all = [
    const PhotoFilter('Normal', plainTones),
    PhotoFilter(
      'Éclat',
      _stack([colorTones(1.22), contrastTones(1.1), gainTones(1, 1, 1, 6)]),
    ),
    PhotoFilter(
      'Portrait',
      _stack([
        contrastTones(.94),
        gainTones(1.05, 1.01, .97, 8),
        colorTones(1.04),
      ]),
    ),
    PhotoFilter(
      'Doux',
      _stack([contrastTones(.84), colorTones(.9), gainTones(1, 1, 1, 12)]),
    ),
    PhotoFilter(
      'Doré',
      _stack([gainTones(1.1, 1.02, .84, 2), colorTones(1.1)]),
      .12,
    ),
    PhotoFilter(
      'Matin',
      _stack([gainTones(.95, 1.02, 1.12, 5), contrastTones(1.04)]),
    ),
    PhotoFilter(
      'Cinéma',
      _stack([
        contrastTones(1.14),
        colorTones(.86),
        const [
          1.05, 0, 0, 0, 4, //
          0, 1, .02, 0, 0, //
          0, .06, .94, 0, 7, //
          0, 0, 0, 1, 0,
        ],
      ]),
      .28,
    ),
    PhotoFilter(
      'Pellicule',
      _stack([
        colorTones(.82),
        gainTones(.92, .88, .8, 22),
        contrastTones(1.02),
      ]),
      .18,
    ),
    PhotoFilter(
      'Profond',
      _stack([contrastTones(1.28), colorTones(1.08), gainTones(1, 1, 1, -8)]),
      .3,
    ),
    PhotoFilter('Noir et blanc', _stack([colorTones(0), contrastTones(1.08)])),
    PhotoFilter(
      'Studio',
      _stack([colorTones(0), contrastTones(1.38), gainTones(1, 1, 1, 4)]),
      .34,
    ),
    PhotoFilter(
      'Sépia',
      _stack([colorTones(0), gainTones(1.06, .95, .77, 10)]),
      .16,
    ),
  ];
}

/// Tous les choix faits sur une photo. La photo de départ n'est jamais changée.
@immutable
class PhotoEdit {
  const PhotoEdit({
    this.filter = 0,
    this.strength = 1,
    this.light = 0,
    this.contrast = 0,
    this.color = 0,
    this.warmth = 0,
    this.vignette = 0,
    this.auto,
    this.turns = 0,
    this.mirror = false,
    this.ratio,
    this.zoom = 1,
    this.center = const Offset(.5, .5),
  });

  final int filter;

  /// 0 à 1 pour la force ; -1 à 1 pour les réglages.
  final double strength, light, contrast, color, warmth, vignette;

  /// La correction calculée par « Améliorer ».
  final Tones? auto;
  final int turns;
  final bool mirror;

  /// Largeur sur hauteur ; null garde la forme de la photo.
  final double? ratio;
  final double zoom;
  final Offset center;

  PhotoEdit copy({
    int? filter,
    double? strength,
    double? light,
    double? contrast,
    double? color,
    double? warmth,
    double? vignette,
    Tones? Function()? auto,
    int? turns,
    bool? mirror,
    double? Function()? ratio,
    double? zoom,
    Offset? center,
  }) => PhotoEdit(
    filter: filter ?? this.filter,
    strength: strength ?? this.strength,
    light: light ?? this.light,
    contrast: contrast ?? this.contrast,
    color: color ?? this.color,
    warmth: warmth ?? this.warmth,
    vignette: vignette ?? this.vignette,
    auto: auto == null ? this.auto : auto(),
    turns: turns ?? this.turns,
    mirror: mirror ?? this.mirror,
    ratio: ratio == null ? this.ratio : ratio(),
    zoom: zoom ?? this.zoom,
    center: center ?? this.center,
  );

  Tones get tones => _stack([
    auto ?? plainTones,
    if (warmth != 0)
      gainTones(1 + warmth * .16, 1 + warmth * .02, 1 - warmth * .16),
    if (light != 0)
      gainTones(1 + light * .3, 1 + light * .3, 1 + light * .3, light * 22),
    if (contrast != 0) contrastTones(1 + contrast * .5),
    if (color != 0) colorTones(1 + color * (color > 0 ? .8 : 1)),
    fadeTones(PhotoFilter.all[filter].tones, strength),
    plainTones,
  ]);

  double get shade =>
      (PhotoFilter.all[filter].vignette * strength + vignette).clamp(0.0, 1.0);

  Size turned(Size photo) => turns.isOdd ? photo.flipped : photo;

  /// La partie gardée, dans la photo déjà tournée.
  Rect frame(Size photo) {
    final whole = turned(photo);
    final shape = ratio ?? whole.width / whole.height;
    var width = whole.width, height = width / shape;
    if (height > whole.height) {
      height = whole.height;
      width = height * shape;
    }
    width /= zoom;
    height /= zoom;
    final x = (center.dx * whole.width - width / 2).clamp(
      0.0,
      math.max(0.0, whole.width - width),
    );
    final y = (center.dy * whole.height - height / 2).clamp(
      0.0,
      math.max(0.0, whole.height - height),
    );
    return Rect.fromLTWH(x.toDouble(), y.toDouble(), width, height);
  }

  /// Le même dessin sert à l'aperçu et à la photo finale.
  void paint(
    Canvas canvas,
    Size size,
    ui.Image photo, {
    FilterQuality quality = FilterQuality.medium,
  }) {
    final source = Size(photo.width.toDouble(), photo.height.toDouble());
    final part = frame(source), whole = turned(source);
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..scale(size.width / part.width, size.height / part.height)
      ..translate(-part.left, -part.top);
    if (mirror) {
      canvas
        ..translate(whole.width, 0)
        ..scale(-1, 1);
    }
    canvas
      ..translate(whole.width / 2, whole.height / 2)
      ..rotate(turns * math.pi / 2)
      ..translate(-source.width / 2, -source.height / 2)
      ..drawImage(
        photo,
        Offset.zero,
        Paint()
          ..filterQuality = quality
          ..colorFilter = ui.ColorFilter.matrix(tones),
      )
      ..restore();
    if (shade > 0) {
      final area = Offset.zero & size;
      canvas.drawRect(
        area,
        Paint()
          ..shader = RadialGradient(
            radius: .78,
            colors: [
              const Color(0x00000000),
              const Color(0x00000000),
              Color.fromRGBO(0, 0, 0, shade * .72),
            ],
            stops: const [0, .5, 1],
          ).createShader(area),
      );
    }
  }
}

/// Ouvre la photo, déjà dans le bon sens, sans dépasser [side].
Future<ui.Image> openPhoto(Uint8List bytes, {int side = 2400}) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (width, height) {
      final scale = math.min(1.0, side / math.max(width, height));
      return ui.TargetImageSize(
        width: math.max(1, (width * scale).round()),
        height: math.max(1, (height * scale).round()),
      );
    },
  );
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

/// « Améliorer » : ouvre les noirs et les blancs, sans jamais exagérer.
Tones improveTones(Uint8List rgba) {
  final count = List.filled(256, 0);
  var total = 0;
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    count[(rgba[i] * 54 + rgba[i + 1] * 183 + rgba[i + 2] * 19) >> 8]++;
    total++;
  }
  if (total == 0) return plainTones;
  int edge(Iterable<int> levels) {
    var seen = 0;
    for (final level in levels) {
      seen += count[level];
      if (seen * 100 >= total) return level;
    }
    return levels.last;
  }

  final low = edge(Iterable.generate(256));
  final high = edge(Iterable.generate(256, (i) => 255 - i));
  if (high <= low) return plainTones;
  final gain = (250 / (high - low)).clamp(1.0, 1.5);
  final middle = (low + high) / 2;
  final lift = (127.5 - middle).clamp(-40.0, 40.0) * .7 + middle * (1 - gain);
  return mixTones(gainTones(gain, gain, gain, lift), colorTones(1.08));
}

Future<Tones> improvePhoto(ui.Image photo) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    photo,
    Rect.fromLTWH(0, 0, photo.width.toDouble(), photo.height.toDouble()),
    const Rect.fromLTWH(0, 0, 96, 96),
    Paint()..filterQuality = FilterQuality.medium,
  );
  final picture = recorder.endRecording();
  final small = await picture.toImage(96, 96);
  picture.dispose();
  final data = await small.toByteData(format: ui.ImageByteFormat.rawRgba);
  small.dispose();
  return data == null ? plainTones : improveTones(data.buffer.asUint8List());
}

/// La photo finie, en JPEG.
Future<Uint8List> renderPhoto(
  ui.Image photo,
  PhotoEdit edit, {
  int side = 2400,
}) async {
  final part = edit.frame(
    Size(photo.width.toDouble(), photo.height.toDouble()),
  );
  final scale = math.min(1.0, side / math.max(part.width, part.height));
  final width = math.max(1, (part.width * scale).round());
  final height = math.max(1, (part.height * scale).round());
  final recorder = ui.PictureRecorder();
  edit.paint(
    Canvas(recorder),
    Size(width.toDouble(), height.toDouble()),
    photo,
    quality: FilterQuality.high,
  );
  final picture = recorder.endRecording();
  final done = await picture.toImage(width, height);
  picture.dispose();
  final data = await done.toByteData(format: ui.ImageByteFormat.rawRgba);
  done.dispose();
  if (data == null) throw StateError('photo');
  return compute(_jpeg, (
    pixels: data.buffer.asUint8List(),
    width: width,
    height: height,
  ));
}

Uint8List _jpeg(({Uint8List pixels, int width, int height}) source) =>
    img.encodeJpg(
      img.Image.fromBytes(
        width: source.width,
        height: source.height,
        bytes: source.pixels.buffer,
        bytesOffset: source.pixels.offsetInBytes,
        numChannels: 4,
      ).convert(numChannels: 3),
      quality: 92,
    );
