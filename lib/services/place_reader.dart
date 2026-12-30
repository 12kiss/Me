import 'place_reader_io.dart'
    if (dart.library.js_interop) 'place_reader_web.dart'
    as reader;

/// Où je suis, lu une seule fois quand je le demande.
class Place {
  const Place(this.lat, this.lng);
  final double lat, lng;

  static bool get available => reader.canReadPlace;

  /// Null quand la personne refuse. « off » : la localisation est coupée.
  static Future<Place?> read() async {
    final found = await reader.readPlace();
    return found == null ? null : Place(found.$1, found.$2);
  }

  String get _at => '${lat.toStringAsFixed(5)}/${lng.toStringAsFixed(5)}';

  String get link =>
      'https://www.openstreetmap.org/?mlat=${lat.toStringAsFixed(5)}&mlon=${lng.toStringAsFixed(5)}#map=17/$_at';

  /// Un message ordinaire : une ancienne version de COLOMBE montre le lien.
  String get message => '📍 Ma position\n$link';

  static final _shape = RegExp(
    r'^📍 [^\n]{1,40}\nhttps://www\.openstreetmap\.org/\?mlat=(-?\d{1,2}\.\d{1,8})&mlon=(-?\d{1,3}\.\d{1,8})#map=\d{1,2}/[-\d./]+$',
  );

  static Place? of(String body) {
    final found = _shape.firstMatch(body);
    if (found == null) return null;
    final lat = double.parse(found[1]!), lng = double.parse(found[2]!);
    return lat.abs() > 90 || lng.abs() > 180 ? null : Place(lat, lng);
  }
}
