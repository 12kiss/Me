import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import 'calendar.dart';

/// Tout ce qui change pendant que l'application est ouverte : l'école, le
/// calendrier, les groupes et les statuts. La base n'envoie à chacun que les
/// lignes qu'il a déjà le droit de lire. Une seule ligne ouverte pour tout.
class Live {
  static final school = ValueNotifier(0);
  static final groups = ValueNotifier(0);
  static final statuses = ValueNotifier(0);

  static const _school = [
    'school_items',
    'school_attendance',
    'school_submissions',
    'school_report_cards',
    'school_memberships',
    'school_membership_requests',
    'school_enrollments',
    'school_parent_links',
    'school_fees',
    'school_fee_payments',
    'school_payments',
    'school_subscriptions',
    'school_photos',
    'school_faculties',
    'school_courses',
    'school_modules',
    'school_lessons',
    'school_lesson_progress',
    'school_library',
    'school_live_sessions',
    'school_assessments',
    'school_roll_calls',
    'school_timetable',
    'school_decisions',
    'school_cash',
    'school_fee_discounts',
  ];

  static RealtimeChannel? _channel;
  static final _waiting = <ValueNotifier<int>, Timer>{};
  static DateTime _left = DateTime.now();

  /// Dix lignes qui changent ensemble ne font qu'une seule lecture.
  static void _soon(ValueNotifier<int> what) {
    _waiting[what]?.cancel();
    _waiting[what] = Timer(const Duration(milliseconds: 600), () {
      _waiting.remove(what);
      what.value++;
      if (what == school) CalendarService.changes.value++;
    });
  }

  static void start() {
    final me = supabase.auth.currentUser?.id;
    if (me == null || _channel != null) return;
    var channel = supabase.channel('colombe_direct_$me');
    for (final (table, what) in [
      for (final name in _school) (name, school),
      ('school_events', CalendarService.changes),
      ('conversation_members', groups),
      ('statuses', statuses),
    ]) {
      channel = channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: table,
        callback: (_) => _soon(what),
      );
    }
    var before = false;
    _channel = channel.subscribe((status, [_]) {
      if (status != RealtimeSubscribeStatus.subscribed) return;
      // Après une coupure, on relit ce qui a pu changer pendant ce temps.
      if (before) refresh();
      before = true;
    });
  }

  static void refresh() {
    for (final what in [school, groups, statuses]) {
      _soon(what);
    }
  }

  static void leave() => _left = DateTime.now();

  static void back() {
    if (DateTime.now().difference(_left) > const Duration(minutes: 1)) {
      refresh();
    }
  }

  static Future<void> stop() async {
    final channel = _channel;
    _channel = null;
    for (final timer in _waiting.values) {
      timer.cancel();
    }
    _waiting.clear();
    if (channel != null) await supabase.removeChannel(channel);
  }
}
