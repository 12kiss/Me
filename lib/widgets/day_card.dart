import 'dart:async';

import '../ui.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../screens/calendar_page.dart';
import '../services/calendar.dart';
import '../services/school_day.dart';
import '../services/school_hours.dart';
import '../services/weather.dart';
import 'nuit.dart';
import 'school_strip.dart';

/// « Belle journée » : le temps dehors, l'école, et tout le calendrier du jour.
/// S'ouvre seule quand il y a quelque chose, et se relit à chaque changement.
class DayCard extends StatefulWidget {
  const DayCard({
    super.key,
    required this.user,
    this.name = '',
    this.unread = 0,
    required this.onCalendar,
    this.onDashboard,
    this.onSchool,
    this.service = const CalendarService(),
    this.weather = const WeatherService(),
    this.now = DateTime.now,
  });
  final String user, name;
  final int unread;
  final VoidCallback onCalendar;
  final VoidCallback? onDashboard, onSchool;
  final CalendarService service;
  final WeatherService weather;
  final DateTime Function() now;

  @override
  State<DayCard> createState() => DayCardState();
}

class DayCardState extends State<DayCard>
    with AutomaticKeepAliveClientMixin, WidgetsBindingObserver {
  CalendarData? _data;
  Weather? _weather;

  /// Vrai quand le service météo répond mais qu'aucune ville n'est choisie.
  bool _askCity = false;

  /// Null : la carte décide seule. Sinon, c'est le choix de la personne.
  bool? _open;
  bool _all = false;
  Timer? _tick;
  DateTime _read = DateTime(2000), _asked = DateTime(2000);

  @override
  bool get wantKeepAlive => true;

  String get _key => 'colombe_day_closed_${widget.user}';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    CalendarService.changes.addListener(_load);
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => _beat());
    unawaited(_start());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    CalendarService.changes.removeListener(_load);
    _tick?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        widget.now().difference(_read) > const Duration(minutes: 2)) {
      unawaited(_load());
      unawaited(_loadWeather());
    }
  }

  Future<void> _start() async {
    final closed = (await SharedPreferences.getInstance()).getString(_key);
    if (!mounted) return;
    if (closed == dateKey(widget.now())) _open = false;
    unawaited(_load());
    unawaited(_loadWeather());
  }

  /// L'heure avance : « dans 25 min » aussi. Les données, un peu moins souvent.
  void _beat() {
    if (!mounted) return;
    final now = widget.now();
    if (dateKey(now) != dateKey(_read) && _read.year > 2000) {
      // Un nouveau jour : la carte revient, même si elle était fermée hier.
      _open = null;
      _all = false;
      unawaited(_load());
    } else if (now.difference(_read) > const Duration(minutes: 15)) {
      unawaited(_load());
    }
    if (now.difference(_asked) > const Duration(minutes: 30)) {
      unawaited(_loadWeather());
    }
    setState(() {});
  }

  Future<void> _load() async {
    final now = widget.now();
    _read = now;
    try {
      final data = await widget.service.load(DateTime(now.year, now.month));
      if (mounted) setState(() => _data = data);
    } catch (_) {
      // Première ouverture sans réseau : la carte attendra.
    }
  }

  Future<void> _loadWeather() async {
    _asked = widget.now();
    final place = await widget.weather.place();
    final answer = await widget.weather.load(place ?? 'bunia');
    if (!mounted) return;
    setState(() {
      _askCity = place == null && answer.weather != null;
      _weather = place == null ? null : answer.weather;
    });
  }

  Future<void> _chooseCity() async {
    List<WeatherPlace> places;
    try {
      places = await widget.weather.places();
    } catch (_) {
      return;
    }
    if (!mounted) return;
    final chosen = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _CitySheet(places),
    );
    if (chosen == null) return;
    await widget.weather.choose(chosen);
    await _loadWeather();
  }

  /// Le menu « Ma journée » ouvre ou ferme la carte.
  void toggle() => _set(!_shown);

  void _set(bool open) {
    setState(() => _open = open);
    unawaited(
      SharedPreferences.getInstance().then(
        (prefs) => open
            ? prefs.remove(_key)
            : prefs.setString(_key, dateKey(widget.now())),
      ),
    );
  }

  bool get _shown {
    if (_open != null) return _open!;
    final data = _data, now = widget.now();
    return _weather?.at(now) != null ||
        data != null &&
            (data.on(now).isNotEmpty ||
                data.school(now).isNotEmpty ||
                data.coming(now).isNotEmpty);
  }

  Future<void> _check(CalendarEntry entry) async {
    try {
      await widget.service.check(entry.task!, entry.start, !entry.done);
      await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('Vérifie Internet, puis réessaie.')),
        );
      }
    }
  }

  Widget _row(CalendarEntry entry, DateTime now, {bool date = false}) {
    final look = calendarLook(entry.kind);
    final state = entryState(entry, entry.late(now));
    final past =
        entry.done ||
        !date &&
            !entry.allDay &&
            entry.kind != CalendarKind.homework &&
            entry.kind != CalendarKind.task &&
            (entry.end ?? entry.start.add(const Duration(hours: 1))).isBefore(
              now,
            );
    final spans =
        entry.kind == CalendarKind.event &&
        dateKey(entry.start) != dateKey(now);
    final when = date
        ? '${entry.start.day.toString().padLeft(2, '0')}/${entry.start.month.toString().padLeft(2, '0')}'
        : entry.allDay || spans
        ? 'Journée'
        : hourOf(entry.start);
    return InkWell(
      onTap: widget.onCalendar,
      borderRadius: BorderRadius.circular(10),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            Icon(look.icon, size: 20, color: Nuit.tint(look.color, .32)),
            const SizedBox(width: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 46),
              child: Text(
                when,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                [
                  entry.title,
                  if (entry.kind != CalendarKind.task &&
                      entry.kind != CalendarKind.event &&
                      entry.subject.isNotEmpty)
                    entry.subject,
                ].join(' · '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: past ? Nuit.soft : Nuit.text,
                  decoration: entry.done && entry.kind == CalendarKind.task
                      ? TextDecoration.lineThrough
                      : null,
                ),
              ),
            ),
            if (state != null)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(
                  state.text,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: Nuit.tint(state.color, .45),
                  ),
                ),
              ),
            if (entry.task != null)
              IconButton(
                tooltip: tr(entry.done ? 'Remettre à faire' : 'C’est fait'),
                onPressed: () => _check(entry),
                icon: Icon(
                  entry.done
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: entry.done ? Nuit.vert : Nuit.soft,
                ),
              ),
          ],
        ),
      ),
    );
  }

  static String _date(DateTime day) =>
      '${tr(SchoolHours.days[day.weekday - 1])} ${day.day.toString().padLeft(2, '0')}/${day.month.toString().padLeft(2, '0')}';

  /// Un événement qui arrive : sa date en évidence, puis l'heure et l'attente.
  Widget _event(CalendarEntry entry, DateTime now) {
    final look = calendarLook(entry.kind);
    final day = entry.start;
    final days = DateTime.utc(
      day.year,
      day.month,
      day.day,
    ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
    final end = entry.end;
    return InkWell(
      onTap: widget.onCalendar,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Container(
              width: 62,
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(
                gradient: Nuit.plein(look.color),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text.user(
                _date(day).replaceFirst(' ', '\n'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  height: 1.2,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.user(
                    entry.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text.user(
                    [
                      tr(days == 1 ? 'Demain' : 'Dans $days jours'),
                      if (!entry.allDay) hourOf(day),
                      if (end != null && dateKey(end) != dateKey(day))
                        '→ ${_date(end)}',
                    ].join(' · '),
                    style: const TextStyle(color: Nuit.soft, fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sky(DateTime now) {
    final weather = _weather, hour = weather?.at(now);
    if (weather == null || hour == null) {
      return _askCity
          ? TextButton.icon(
              onPressed: _chooseCity,
              icon: const Icon(Icons.place_outlined),
              label: const Text('Voir la température : choisir ma ville'),
            )
          : const SizedBox.shrink();
    }
    final sky = skyOf(hour.sky);
    final range = weather.range(now), rain = weather.rain(now);
    return Semantics(
      button: true,
      label: tr(
        'Dehors à ${weather.name} : ${hour.degrees.round()} degrés, ${sky.words}. Changer de ville.',
      ),
      excludeSemantics: true,
      child: InkWell(
        onTap: _chooseCity,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Text(sky.icon, style: const TextStyle(fontSize: 32)),
              const SizedBox(width: 10),
              Text(
                '${hour.degrees.round()}°',
                style: const TextStyle(
                  fontSize: 32,
                  height: 1,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${sky.words} à ${weather.name}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      [
                        if (rain != null) 'Pluie possible vers ${rain.hour} h',
                        if (range != null)
                          'de ${range.low}° à ${range.high}° aujourd’hui',
                      ].join(' · '),
                      style: const TextStyle(fontSize: 13, color: Nuit.soft),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (!_shown) return const SizedBox.shrink();
    final now = widget.now(), data = _data;
    final today = data?.on(now) ?? const <CalendarEntry>[];
    // Courte au départ, pour laisser voir les discussions. D'abord ce qui reste à faire ou à vivre, dans l'ordre de l'heure.
    final sorted = [
      ...today.where((entry) => !entry.done),
      ...today.where((entry) => entry.done),
    ];
    final shown = _all ? sorted : sorted.take(3).toList();
    final soon = [
      for (final entry
          in data?.between(
                DateTime(now.year, now.month, now.day + 1),
                DateTime(now.year, now.month, now.day + 8),
              ) ??
              const <CalendarEntry>[])
        if (entry.kind == CalendarKind.homework && !entry.done) entry,
    ];
    final coming = data?.coming(now) ?? const <CalendarEntry>[];
    final hello = '${now.hour < 18 ? 'Bonjour' : 'Bonsoir'} ${widget.name}'
        .trim();
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 4, 14, 8),
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: Nuit.card,
        border: Border.all(color: Nuit.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  hello,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                tooltip: tr('Fermer jusqu’à demain'),
                visualDensity: VisualDensity.compact,
                onPressed: () => _set(false),
                icon: const Icon(Icons.close_rounded, size: 20),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            children: [
              Text(
                now.hour < 18 ? 'Belle journée à toi.' : 'Belle soirée à toi.',
              ),
              Text.user(_date(now), style: const TextStyle(color: Nuit.soft)),
            ],
          ),
          _sky(now),
          if (widget.unread > 0)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                '💬 ${widget.unread} discussion${widget.unread > 1 ? 's' : ''} non lue${widget.unread > 1 ? 's' : ''}',
              ),
            ),
          if (data != null)
            for (final day in data.school(now)) SchoolStrip(day, now: now),
          const SizedBox(height: 4),
          if (data != null && today.isEmpty)
            const Text(
              'Rien de prévu aujourd’hui.',
              style: TextStyle(color: Nuit.soft),
            ),
          for (final entry in shown) _row(entry, now),
          if (coming.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.only(top: 6, bottom: 2),
              child: Text(
                'Événements à venir',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            for (final entry in _all ? coming : coming.take(2))
              _event(entry, now),
          ],
          if (soon.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'À rendre bientôt',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            for (final entry in _all ? soon : soon.take(1))
              _row(entry, now, date: true),
          ],
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (_all ||
                  sorted.length > 3 ||
                  soon.length > 1 ||
                  coming.length > 2 ||
                  widget.onDashboard != null)
                ActionChip(
                  label: Text(_all ? 'Réduire' : 'Tout voir'),
                  onPressed: () => setState(() => _all = !_all),
                ),
              ActionChip(
                avatar: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Ajouter'),
                onPressed: widget.onCalendar,
              ),
              if (_all && widget.onDashboard != null)
                ActionChip(
                  label: const Text('Mon tableau de bord'),
                  onPressed: widget.onDashboard,
                ),
              if (_all && widget.onSchool != null)
                ActionChip(
                  label: const Text('Voir mon école'),
                  onPressed: widget.onSchool,
                ),
            ],
          ),
          if (_weather?.at(now) != null)
            InkWell(
              onTap: () => launchUrl(
                Uri.parse('https://api.met.no/'),
                mode: LaunchMode.externalApplication,
              ),
              child: const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Météo : données MET Norway, CC BY 4.0',
                  style: TextStyle(fontSize: 11.5, color: Nuit.soft),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CitySheet extends StatefulWidget {
  const _CitySheet(this.places);
  final List<WeatherPlace> places;

  @override
  State<_CitySheet> createState() => _CitySheetState();
}

class _CitySheetState extends State<_CitySheet> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final found = [
      for (final place in widget.places)
        if (place.name.toLowerCase().contains(_search.trim().toLowerCase()))
          place,
    ];
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .6,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  onChanged: (value) => setState(() => _search = value),
                  decoration: InputDecoration(
                    labelText: tr('Ta ville, ou la plus proche'),
                    prefixIcon: const Icon(Icons.search_rounded),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  children: [
                    for (final place in found)
                      ListTile(
                        leading: const Icon(Icons.place_outlined),
                        title: Text.user(place.name),
                        trailing: Text(place.country),
                        onTap: () => Navigator.pop(context, place.id),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
