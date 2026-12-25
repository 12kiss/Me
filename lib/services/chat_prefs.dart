import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Rangement personnel des discussions, gardé sur cet appareil et par compte :
/// brouillons, discussions épinglées, non lues ou masquées, messages supprimés pour soi.
class ChatPrefs extends ChangeNotifier {
  ChatPrefs._(this._user);
  final String _user;

  static ChatPrefs? _current;
  static ChatPrefs of(String user) =>
      _current?._user == user ? _current! : _current = ChatPrefs._(user)
        .._load();

  @visibleForTesting
  static void reset() => _current = null;

  final Set<String> _pinned = {};
  final Set<String> _unread = {};
  final Map<String, String> _drafts = {};
  final Map<String, DateTime> _hidden = {};
  final Map<String, Set<String>> _gone = {};
  final _ready = <Future<void>>[];

  String get _key => 'colombe_chat_prefs_$_user';

  /// Terminé quand les choix gardés sur l'appareil sont relus.
  Future<void> get ready => Future.wait(_ready);

  void _load() => _ready.add(_read());

  Future<void> _read() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null) return;
      final data = jsonDecode(raw) as Map;
      _pinned.addAll([for (final x in data['pinned'] as List) '$x']);
      _unread.addAll([for (final x in data['unread'] as List) '$x']);
      (data['drafts'] as Map).forEach(
        (k, v) => _drafts.putIfAbsent('$k', () => '$v'),
      );
      (data['hidden'] as Map).forEach((k, v) {
        final at = DateTime.tryParse('$v');
        if (at != null) _hidden['$k'] = at;
      });
      (data['gone'] as Map).forEach(
        (k, v) => _gone['$k'] = {for (final x in v as List) '$x'},
      );
      notifyListeners();
    } catch (_) {
      // Un rangement illisible ne doit jamais empêcher de lire ses messages.
    }
  }

  Future<void> _save() async {
    notifyListeners();
    await ready;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode({
        'pinned': [..._pinned],
        'unread': [..._unread],
        'drafts': _drafts,
        'hidden': {
          for (final e in _hidden.entries) e.key: e.value.toIso8601String(),
        },
        'gone': {
          for (final e in _gone.entries) e.key: [...e.value],
        },
      }),
    );
  }

  bool isPinned(String chat) => _pinned.contains(chat);
  Future<void> togglePin(String chat) {
    if (!_pinned.remove(chat)) _pinned.add(chat);
    return _save();
  }

  bool isUnread(String chat) => _unread.contains(chat);
  Future<void> setUnread(String chat, bool on) async {
    if (on ? _unread.add(chat) : _unread.remove(chat)) await _save();
  }

  String draft(String chat) => _drafts[chat] ?? '';
  Future<void> setDraft(String chat, String text) async {
    if (text.trim().isEmpty
        ? !_drafts.containsKey(chat)
        : draft(chat) == text) {
      return;
    }
    text.trim().isEmpty ? _drafts.remove(chat) : _drafts[chat] = text;
    await _save();
  }

  /// Une discussion masquée revient dès qu'un message plus récent arrive.
  bool isHidden(String chat, DateTime? lastAt) {
    final at = _hidden[chat];
    return at != null && (lastAt == null || !lastAt.isAfter(at));
  }

  Future<void> hide(String chat, DateTime? lastAt) {
    _hidden[chat] = (lastAt ?? DateTime.now()).toUtc();
    return _save();
  }

  Future<void> unhide(String chat) async {
    if (_hidden.remove(chat) != null) await _save();
  }

  bool isGone(String chat, String message) =>
      _gone[chat]?.contains(message) ?? false;
  Future<void> setGone(String chat, String message, bool on) {
    final ids = _gone.putIfAbsent(chat, () => {});
    on ? ids.add(message) : ids.remove(message);
    if (ids.isEmpty) _gone.remove(chat);
    return _save();
  }
}
