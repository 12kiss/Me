import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../config/supabase_config.dart';
import 'contact_service.dart';

typedef WeatherPlace = ({String id, String name, String country});

/// Le ciel d'une heure, en mots simples et en dessin.
({String icon, String words}) skyOf(String? code) {
  final name = (code ?? '').replaceAll(
    RegExp('_(day|night|polartwilight)'),
    '',
  );
  final night = (code ?? '').endsWith('_night');
  if (name.contains('thunder')) return (icon: '⛈️', words: 'Orage');
  if (name.contains('snow')) return (icon: '🌨️', words: 'Neige');
  if (name.contains('sleet')) return (icon: '🌨️', words: 'Neige fondue');
  if (name.startsWith('heavyrain')) return (icon: '🌧️', words: 'Forte pluie');
  if (name.startsWith('lightrain')) return (icon: '🌦️', words: 'Petite pluie');
  if (name.startsWith('rain')) return (icon: '🌧️', words: 'Pluie');
  return switch (name) {
    'clearsky' =>
      night
          ? (icon: '🌙', words: 'Ciel dégagé')
          : (icon: '☀️', words: 'Grand soleil'),
    'fair' =>
      night
          ? (icon: '🌙', words: 'Belle nuit')
          : (icon: '🌤️', words: 'Beau temps'),
    'partlycloudy' => (icon: '⛅', words: 'Quelques nuages'),
    'cloudy' => (icon: '☁️', words: 'Nuageux'),
    'fog' => (icon: '🌫️', words: 'Brouillard'),
    _ => (icon: '🌡️', words: 'Dehors'),
  };
}

/// La prévision d'une ville, heure par heure.
class Weather {
  const Weather(this.place, this.name, this.hours);

  factory Weather.fromMap(Map<dynamic, dynamic> row) =>
      Weather(row['place'].toString(), row['name'].toString(), [
        for (final hour in (row['hours'] as List?) ?? const [])
          if (hour is Map && hour['c'] is num)
            (
              at: DateTime.parse(hour['t'].toString()).toLocal(),
              degrees: (hour['c'] as num).toDouble(),
              sky: hour['s']?.toString(),
              rain: (hour['r'] as num?)?.toDouble() ?? 0,
            ),
      ]);

  final String place, name;
  final List<({DateTime at, double degrees, String? sky, double rain})> hours;

  /// L'heure en cours, ou null si la copie est trop vieille pour être vraie.
  ({DateTime at, double degrees, String? sky, double rain})? at(DateTime now) {
    final past = hours.where((hour) => !hour.at.isAfter(now)).lastOrNull;
    if (past != null) {
      return now.difference(past.at) < const Duration(hours: 2) ? past : null;
    }
    final next = hours.firstOrNull;
    return next != null && next.at.difference(now) < const Duration(hours: 1)
        ? next
        : null;
  }

  /// Le minimum et le maximum du reste de la journée.
  ({int low, int high})? range(DateTime now) {
    final end = DateTime(now.year, now.month, now.day + 1);
    final rest = [
      for (final hour in hours)
        if (hour.at.isAfter(now.subtract(const Duration(hours: 1))) &&
            hour.at.isBefore(end))
          hour.degrees,
    ]..sort();
    return rest.length < 2
        ? null
        : (low: rest.first.round(), high: rest.last.round());
  }

  /// La prochaine pluie d'aujourd'hui, si elle n'est pas déjà là.
  DateTime? rain(DateTime now) {
    if ((at(now)?.rain ?? 0) >= .2) return null;
    final end = DateTime(now.year, now.month, now.day + 1);
    return hours
        .where(
          (hour) =>
              hour.at.isAfter(now) && hour.at.isBefore(end) && hour.rain >= .2,
        )
        .firstOrNull
        ?.at;
  }
}

/// La météo d'une ville choisie. L'appareil ne donne jamais sa position.
class WeatherService {
  const WeatherService();
  static const _placeKey = 'colombe_weather_place';
  static const _copyKey = 'colombe_weather_copy';

  Future<List<WeatherPlace>> places() async => [
    for (final row
        in await supabase
            .from('weather_places')
            .select('id, name, country')
            .order('name', ascending: true))
      (
        id: row['id'].toString(),
        name: row['name'].toString(),
        country: row['country'].toString(),
      ),
  ];

  /// La ville choisie, sinon celle que la personne a déjà donnée à COLOMBE.
  Future<String?> place() async {
    final prefs = await SharedPreferences.getInstance();
    final chosen = prefs.getString(_placeKey);
    if (chosen != null) return chosen;
    try {
      final listing = await ContactService.myListing();
      final city = _key(listing.city ?? '');
      if (city.isEmpty) return null;
      final found = (await places())
          .where((p) => _key(p.name) == city && p.country == listing.country)
          .firstOrNull;
      if (found != null) await prefs.setString(_placeKey, found.id);
      return found?.id;
    } catch (_) {
      return null;
    }
  }

  static String _key(String text) => text
      .toLowerCase()
      .replaceAll(RegExp('[éèêë]'), 'e')
      .replaceAll(RegExp('[^a-z]'), '');

  Future<void> choose(String place) async =>
      (await SharedPreferences.getInstance()).setString(_placeKey, place);

  /// Null quand le service n'est pas allumé ou ne répond pas.
  Future<({bool off, Weather? weather})> load(String place) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final answer =
          (await supabase.functions
                  .invoke('colombe-meteo', body: {'place': place})
                  .timeout(const Duration(seconds: 20)))
              .data;
      if (answer is Map && answer['off'] == true) {
        return (off: true, weather: null);
      }
      if (answer is Map && answer['hours'] is List) {
        await prefs.setString(_copyKey, jsonEncode(answer));
        return (off: false, weather: Weather.fromMap(answer));
      }
    } catch (_) {
      // Sans réseau, la dernière copie contient encore les heures à venir.
    }
    final copy = prefs.getString(_copyKey);
    if (copy == null) return (off: false, weather: null);
    final saved = jsonDecode(copy) as Map;
    return (
      off: false,
      weather: saved['place'] == place ? Weather.fromMap(saved) : null,
    );
  }
}
