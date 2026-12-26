/// Le répertoire de l'appareil : application Android, ou Chrome sur Android.
library;

export 'contacts_reader_io.dart'
    if (dart.library.js_interop) 'contacts_reader_web.dart';
