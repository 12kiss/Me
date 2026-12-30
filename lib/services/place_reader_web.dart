import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('navigator')
external JSObject get _navigator;

bool get canReadPlace => _navigator.has('geolocation');

/// Le navigateur demande lui-même l'accord de la personne.
Future<(double, double)?> readPlace() {
  final done = Completer<(double, double)?>();
  _navigator
      .getProperty<JSObject>('geolocation'.toJS)
      .callMethod<JSAny?>(
        'getCurrentPosition'.toJS,
        ((JSObject found) {
          final at = found.getProperty<JSObject>('coords'.toJS);
          done.complete((
            at.getProperty<JSNumber>('latitude'.toJS).toDartDouble,
            at.getProperty<JSNumber>('longitude'.toJS).toDartDouble,
          ));
        }).toJS,
        ((JSObject problem) {
          // 1 : la personne a refusé.
          problem.getProperty<JSNumber>('code'.toJS).toDartInt == 1
              ? done.complete(null)
              : done.completeError(StateError('none'));
        }).toJS,
        {
          'enableHighAccuracy': true,
          'timeout': 25000,
          'maximumAge': 60000,
        }.jsify(),
      );
  return done.future;
}
