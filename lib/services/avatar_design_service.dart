import '../config/supabase_config.dart';

class AvatarDesignService {
  static Future<Map<String, int>> load() async {
    try {
      final rows = await supabase.from('profiles').select('id, avatar_design');
      return {
        for (final row in rows)
          if (row['id'] != null && row['avatar_design'] is int)
            row['id'].toString(): row['avatar_design'] as int,
      };
    } catch (_) {
      // Older databases can continue displaying profile photos.
      return {};
    }
  }

  static Future<void> save(int? design) async {
    final id = supabase.auth.currentUser?.id;
    if (id == null) throw StateError('Session requise');
    await supabase
        .from('profiles')
        .update({'avatar_design': design})
        .eq('id', id);
  }
}
