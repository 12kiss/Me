import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('navigator')
external JSObject get _navigator;

/// Seulement Chrome sur Android pour le moment.
bool get canReadContacts => _navigator.has('contacts');

/// Le navigateur montre le répertoire : la personne choisit qui elle partage.
Future<List<(String, String)>?> readContacts() async {
  final contacts = _navigator.getProperty<JSObject>('contacts'.toJS);
  final chosen = await contacts
      .callMethod<JSPromise<JSArray<JSObject>>>(
        'select'.toJS,
        ['name'.toJS, 'tel'.toJS].toJS,
        {'multiple': true}.jsify(),
      )
      .toDart;
  List<String> texts(JSObject row, String key) => [
    for (final value
        in row.getProperty<JSArray<JSString>?>(key.toJS)?.toDart ??
            const <JSString>[])
      value.toDart,
  ];
  final rows = [
    for (final row in chosen.toDart)
      for (final phone in texts(row, 'tel'))
        (texts(row, 'name').firstOrNull ?? phone, phone),
  ];
  return rows.isEmpty ? null : rows;
}
